import SwiftUI
import UIKit

// MARK: - 24-Preset Audio Visualizer Presets & 8 Palettes

enum AudioVisualizerPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case audioTunnel
    case prismBars
    case mirrorHorizon
    case neonSkyline
    case liquidEQ
    case floatingCapsules
    case solarHalo
    case laserOscilloscope
    case lissajousCurve
    case dnaHelix
    case auroraRibbon
    case pulseRings
    case nebulaParticles
    case matrixLED
    case vinylSpectrum
    case duneWaves
    case crystalShards
    case bassFireworks
    case sonarRadar
    case cyberColumns
    case harmonicSilk
    case blackHole
    case orbitRings
    case classicVU
    case paperCut

    var id: String { rawValue }

    var title: String {
        switch self {
        case .audioTunnel: return "Đường hầm âm thanh"
        case .prismBars: return "Thanh lăng trụ"
        case .mirrorHorizon: return "Chân trời gương"
        case .neonSkyline: return "Đường chân trời neon"
        case .liquidEQ: return "EQ chất lỏng"
        case .floatingCapsules: return "Viên nang nổi"
        case .solarHalo: return "Nhật thực hào quang"
        case .laserOscilloscope: return "Dao động ký CRT"
        case .lissajousCurve: return "Đồ thị Lissajous"
        case .dnaHelix: return "Xoắn DNA"
        case .auroraRibbon: return "Cực quang Bắc Cực"
        case .pulseRings: return "Mưa rơi mặt nước"
        case .nebulaParticles: return "Tinh vân hạt sáng"
        case .matrixLED: return "Dàn Rack Hi-Fi LED"
        case .vinylSpectrum: return "Đĩa than Turntable"
        case .duneWaves: return "Đêm sa mạc Sahara"
        case .crystalShards: return "Lăng kính cầu vồng"
        case .bassFireworks: return "Pháo hoa bầu trời đêm"
        case .sonarRadar: return "Radar tàu ngầm"
        case .cyberColumns: return "Cột đối xứng Cyber"
        case .harmonicSilk: return "Dải lụa Harmonic"
        case .blackHole: return "Hố đen vũ trụ"
        case .orbitRings: return "Quỹ đạo hành tinh"
        case .classicVU: return "Đồng hồ VU cổ điển"
        case .paperCut: return "Giấy cắt Paper Cut"
        }
    }

    var symbol: String {
        switch self {
        case .audioTunnel: return "hurricane"
        case .prismBars: return "chart.bar.fill"
        case .mirrorHorizon: return "align.vertical.center.fill"
        case .neonSkyline: return "building.2.fill"
        case .liquidEQ: return "water.waves"
        case .floatingCapsules: return "capsule.portrait.fill"
        case .solarHalo: return "sun.max.fill"
        case .laserOscilloscope: return "waveform.path.ecg"
        case .lissajousCurve: return "infinity"
        case .dnaHelix: return "helix"
        case .auroraRibbon: return "wind"
        case .pulseRings: return "target"
        case .nebulaParticles: return "sparkles"
        case .matrixLED: return "square.grid.3x3.fill"
        case .vinylSpectrum: return "opticaldisc.fill"
        case .duneWaves: return "mountain.2.fill"
        case .crystalShards: return "rhombus.fill"
        case .bassFireworks: return "fireworks"
        case .sonarRadar: return "dot.radiowaves.left.and.right"
        case .cyberColumns: return "rectangle.split.2x1.fill"
        case .harmonicSilk: return "scribble.variable"
        case .blackHole: return "circle.circle.fill"
        case .orbitRings: return "globe.americas.fill"
        case .classicVU: return "gauge.with.needle.fill"
        case .paperCut: return "square.stack.3d.up.fill"
        }
    }

    var defaultPalette: AudioVisualizerPalette {
        switch self {
        case .audioTunnel, .cyberColumns, .sonarRadar, .laserOscilloscope:
            return .neonCyber
        case .mirrorHorizon, .solarHalo, .duneWaves, .bassFireworks, .paperCut:
            return .warmSunset
        case .auroraRibbon, .liquidEQ, .dnaHelix, .harmonicSilk:
            return .aurora
        case .classicVU, .blackHole, .vinylSpectrum:
            return .goldNoir
        case .matrixLED:
            return .emerald
        case .neonSkyline, .prismBars, .lissajousCurve, .pulseRings:
            return .synthwavePink
        case .crystalShards, .orbitRings, .floatingCapsules, .nebulaParticles:
            return .frostIce
        }
    }

    /// GPU Metal volumetric backdrop mode index matching `meineVisualizerAtmosphere` in MeineShaders.metal.
    var atmosphereStyle: Float {
        switch self {
        case .audioTunnel, .lissajousCurve, .solarHalo, .nebulaParticles, .blackHole, .orbitRings, .crystalShards:
            return 0
        case .prismBars, .mirrorHorizon, .cyberColumns:
            return 1
        case .neonSkyline, .auroraRibbon, .pulseRings, .duneWaves, .bassFireworks, .paperCut:
            return 2
        case .liquidEQ, .dnaHelix, .harmonicSilk:
            return 3
        case .floatingCapsules, .vinylSpectrum, .classicVU:
            return 4
        case .laserOscilloscope, .matrixLED, .sonarRadar:
            return 5
        }
    }

    /// GPU Metal dual-ring HDR optical bloom intensity calibrated per preset (restrained for razor-crisp OLED jewel contrast).
    var gpuBloomStrength: Float {
        switch self {
        case .lissajousCurve, .blackHole, .solarHalo, .bassFireworks:
            return 0.88
        case .audioTunnel, .prismBars, .mirrorHorizon, .liquidEQ, .floatingCapsules, .crystalShards, .auroraRibbon, .harmonicSilk:
            return 0.74
        case .neonSkyline, .laserOscilloscope, .dnaHelix, .pulseRings, .nebulaParticles, .cyberColumns, .orbitRings, .duneWaves, .sonarRadar:
            return 0.62
        case .matrixLED, .vinylSpectrum, .classicVU, .paperCut:
            return 0.38
        }
    }

    /// Subtle GPU anamorphic micro-prism edge dispersion (0 on hardware dials & Paper Cut for razor-crisp edges).
    var gpuChromaSplit: Float {
        switch self {
        case .audioTunnel, .prismBars, .mirrorHorizon, .lissajousCurve, .crystalShards, .cyberColumns, .blackHole:
            return 0.72
        case .neonSkyline, .liquidEQ, .floatingCapsules, .solarHalo, .dnaHelix, .auroraRibbon, .harmonicSilk, .nebulaParticles, .orbitRings, .bassFireworks:
            return 0.48
        case .laserOscilloscope, .pulseRings, .duneWaves, .sonarRadar:
            return 0.32
        case .matrixLED, .vinylSpectrum, .classicVU, .paperCut:
            return 0.0
        }
    }

    var nextPreset: AudioVisualizerPreset {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .audioTunnel }
        return all[(idx + 1) % all.count]
    }

    /// Art-directed 5-stop chromatic & 3-stop OLED atmospheric world bespoke to each of the 24 presets,
    /// gently harmonized with a 12% chromatic kiss from the playing track's artwork accent.
    func signatureWorld(accentColors: [Color] = []) -> ResolvedVisualizerColors {
        let base: ResolvedVisualizerColors
        switch self {
        case .audioTunnel:
            base = ResolvedVisualizerColors(
                stops: ("#FF6B4A", "#FF1E8E", "#9D4EDD", "#3B82F6", "#2CEBFF"),
                highlight: "#F4E8FF",
                bg: ("#060412", "#100926", "#040712"),
                glow: ("#8B4DFF", "#FF2A85")
            )
        case .prismBars:
            base = ResolvedVisualizerColors(
                stops: ("#1BFFCA", "#25D8FF", "#4D8EFF", "#A56EFF", "#FF57B9"),
                highlight: "#E6FDFF",
                bg: ("#030A14", "#061626", "#030B16"),
                glow: ("#1FE8FF", "#A56EFF")
            )
        case .mirrorHorizon:
            base = ResolvedVisualizerColors(
                stops: ("#FF6677", "#FFAE52", "#F2E054", "#6BE88E", "#59B8FF"),
                highlight: "#FFF6E6",
                bg: ("#0C090D", "#171115", "#07060A"),
                glow: ("#FF9259", "#62D8FF")
            )
        case .neonSkyline:
            base = ResolvedVisualizerColors(
                stops: ("#FF29A8", "#D946EF", "#6366F1", "#32F5FF", "#FFE5F7"),
                highlight: "#FFE8FA",
                bg: ("#12051E", "#220B35", "#0C0518"),
                glow: ("#FF29A8", "#2CEBFF")
            )
        case .liquidEQ:
            base = ResolvedVisualizerColors(
                stops: ("#FF3B9A", "#B85CFF", "#6E9EFF", "#2CF2FF", "#E6FDFF"),
                highlight: "#ECFEFF",
                bg: ("#040A18", "#09132B", "#1A0E34"),
                glow: ("#2CF2FF", "#7E3AF2")
            )
        case .floatingCapsules:
            base = ResolvedVisualizerColors(
                stops: ("#FFA93A", "#FFE08A", "#B8F2C8", "#58E6DF", "#C8F7FF"),
                highlight: "#FFF8E4",
                bg: ("#11110F", "#1B1915", "#0C0D0F"),
                glow: ("#FFB54D", "#5AE8E0")
            )
        case .solarHalo:
            base = ResolvedVisualizerColors(
                stops: ("#FFF3C4", "#FFBD4A", "#FF6B2B", "#C82858", "#581B4C"),
                highlight: "#FFF9E0",
                bg: ("#06040A", "#140912", "#040308"),
                glow: ("#FF9933", "#FF3B6B")
            )
        case .laserOscilloscope:
            base = ResolvedVisualizerColors(
                stops: ("#18FFA8", "#00E5FF", "#4D8EFF", "#9D5CFF", "#D8FFF0"),
                highlight: "#E3FFF5",
                bg: ("#030A0C", "#06171A", "#02080A"),
                glow: ("#10F5A0", "#00D4FF")
            )
        case .lissajousCurve:
            base = ResolvedVisualizerColors(
                stops: ("#5DF7FF", "#8FA8FF", "#CA7BFF", "#FF5CB8", "#FFF0FC"),
                highlight: "#F2FCFF",
                bg: ("#0C0612", "#160B22", "#08050D"),
                glow: ("#6CEEFF", "#D46BFF")
            )
        case .dnaHelix:
            base = ResolvedVisualizerColors(
                stops: ("#00F5D4", "#29D8FF", "#7C5CFF", "#FF3FA4", "#DDFDFF"),
                highlight: "#E6FFF9",
                bg: ("#040B16", "#091529", "#060816"),
                glow: ("#00F5D4", "#FF3FA4")
            )
        case .auroraRibbon:
            base = ResolvedVisualizerColors(
                stops: ("#22FFA8", "#00E5D4", "#38BDF8", "#A855F7", "#F472B6"),
                highlight: "#D9FFF0",
                bg: ("#030816", "#071A26", "#040B14"),
                glow: ("#18F5A6", "#9333EA")
            )
        case .pulseRings:
            base = ResolvedVisualizerColors(
                stops: ("#70F5FF", "#38BDF8", "#818CF8", "#E879F9", "#F0FDFF"),
                highlight: "#EBFCFF",
                bg: ("#040814", "#0B1730", "#030712"),
                glow: ("#38BDF8", "#C084FC")
            )
        case .nebulaParticles:
            base = ResolvedVisualizerColors(
                stops: ("#38E8FF", "#818CF8", "#D946EF", "#FF6B9E", "#FDE68A"),
                highlight: "#F5F3FF",
                bg: ("#050412", "#110B28", "#04040C"),
                glow: ("#818CF8", "#FF5DA2")
            )
        case .matrixLED:
            base = ResolvedVisualizerColors(
                stops: ("#10F09A", "#7CFF6B", "#FFC436", "#FF6B4A", "#FF3B5C"),
                highlight: "#E5FFF2",
                bg: ("#090B10", "#10141C", "#06080C"),
                glow: ("#10F09A", "#FFC436")
            )
        case .vinylSpectrum:
            base = ResolvedVisualizerColors(
                stops: ("#FFD166", "#FF8C42", "#FF4D6D", "#C084FC", "#FFF4CC"),
                highlight: "#FFF6DB",
                bg: ("#0D0B0A", "#171310", "#080708"),
                glow: ("#F5B74C", "#FF5C77")
            )
        case .duneWaves:
            base = ResolvedVisualizerColors(
                stops: ("#FFE699", "#FFA73B", "#F26444", "#B83B6E", "#5A2164"),
                highlight: "#FFF3CC",
                bg: ("#090616", "#1E102B", "#0A0609"),
                glow: ("#FF9E3B", "#C93B72")
            )
        case .crystalShards:
            base = ResolvedVisualizerColors(
                stops: ("#FF4D6D", "#FFB703", "#2EE59D", "#00D4FF", "#B54CFF"),
                highlight: "#F4FEFF",
                bg: ("#050712", "#0C1022", "#04050D"),
                glow: ("#5EEAD4", "#C084FC")
            )
        case .bassFireworks:
            base = ResolvedVisualizerColors(
                stops: ("#FFE07D", "#FF6B4A", "#FF3B8D", "#38D9FF", "#A78BFA"),
                highlight: "#FFF4CC",
                bg: ("#030612", "#09122B", "#040712"),
                glow: ("#FFD166", "#FF4D8D")
            )
        case .sonarRadar:
            base = ResolvedVisualizerColors(
                stops: ("#19FFB2", "#00E0C6", "#22D3EE", "#38BDF8", "#D6FFF0"),
                highlight: "#E0FFF5",
                bg: ("#020B0A", "#041A18", "#020808"),
                glow: ("#14F5A2", "#0EA5E9")
            )
        case .cyberColumns:
            base = ResolvedVisualizerColors(
                stops: ("#00F5FF", "#38BDF8", "#8B5CF6", "#FF2E93", "#E6FCFF"),
                highlight: "#E6FDFF",
                bg: ("#040814", "#0C1229", "#050510"),
                glow: ("#00F0FF", "#FF2A85")
            )
        case .harmonicSilk:
            base = ResolvedVisualizerColors(
                stops: ("#FF66B3", "#C084FC", "#60A5FA", "#2DD4BF", "#FFF1F8"),
                highlight: "#F5F0FF",
                bg: ("#060716", "#10102A", "#070614"),
                glow: ("#C084FC", "#2DD4BF")
            )
        case .blackHole:
            base = ResolvedVisualizerColors(
                stops: ("#FFF6DC", "#FFC86B", "#FF823A", "#D94626", "#6A1E1B"),
                highlight: "#FFF9E8",
                bg: ("#040307", "#10090E", "#030306"),
                glow: ("#FFB54C", "#E04A24")
            )
        case .orbitRings:
            base = ResolvedVisualizerColors(
                stops: ("#FFE699", "#67E8F9", "#60A5FA", "#A78BFA", "#F472B6"),
                highlight: "#F2FAFF",
                bg: ("#040614", "#0B112B", "#03050F"),
                glow: ("#60A5FA", "#F5C451")
            )
        case .classicVU:
            base = ResolvedVisualizerColors(
                stops: ("#FFE9A8", "#F5C451", "#D9822B", "#FF3B5C", "#FFF6DA"),
                highlight: "#FFF6DB",
                bg: ("#0E0B08", "#1B140C", "#090705"),
                glow: ("#F5C451", "#D97724")
            )
        case .paperCut:
            // Curated tactile 300gsm shadowbox cardstock palette: warm ivory-peach -> coral terracotta -> dusky rose -> sage teal -> midnight indigo
            base = ResolvedVisualizerColors(
                stops: ("#FFE7C4", "#F2A07B", "#C86B6B", "#507D82", "#1E2D45"),
                highlight: "#FFF7E6",
                bg: ("#17223B", "#2A3656", "#0D1526"),
                glow: ("#FFD8A8", "#E07A5F")
            )
        }
        return base.harmonized(withArtworkAccent: accentColors.first, amount: 0.11)
    }
}

enum AudioVisualizerPalette: String, CaseIterable, Identifiable, Codable, Sendable {
    case neonCyber
    case warmSunset
    case aurora
    case goldNoir
    case emerald
    case synthwavePink
    case frostIce
    case albumAuto

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neonCyber: return "Neon Cyber"
        case .warmSunset: return "Hoàng hôn ấm"
        case .aurora: return "Cực quang"
        case .goldNoir: return "Vàng đen"
        case .emerald: return "Ngọc lục bảo"
        case .synthwavePink: return "Hồng Synthwave"
        case .frostIce: return "Băng giá"
        case .albumAuto: return "Tự động theo bìa nhạc"
        }
    }

    var shortTitle: String {
        switch self {
        case .neonCyber: return "Cyber"
        case .warmSunset: return "Hoàng hôn"
        case .aurora: return "Cực quang"
        case .goldNoir: return "Vàng đen"
        case .emerald: return "Ngọc lục"
        case .synthwavePink: return "Synthwave"
        case .frostIce: return "Băng giá"
        case .albumAuto: return "Theo bìa"
        }
    }

    var nextPalette: AudioVisualizerPalette {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .neonCyber }
        return all[(idx + 1) % all.count]
    }

    func resolve(accentColors: [Color]) -> ResolvedVisualizerColors {
        switch self {
        case .neonCyber:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#00F0FF"),
                secondary: Color(hex: "#FF2A85"),
                tertiary: Color(hex: "#7B2CBF"),
                highlight: Color(hex: "#C4FCFF"),
                ambient: Color(hex: "#071422"),
                stop0: Color(hex: "#00F5FF"),
                stop1: Color(hex: "#38BDF8"),
                stop2: Color(hex: "#8B5CF6"),
                stop3: Color(hex: "#FF2A85"),
                stop4: Color(hex: "#FF75B5"),
                bgTop: Color(hex: "#040814"),
                bgMid: Color(hex: "#0A1228"),
                bgBot: Color(hex: "#050610"),
                glowA: Color(hex: "#00F0FF"),
                glowB: Color(hex: "#FF2A85")
            )
        case .warmSunset:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#FF9E00"),
                secondary: Color(hex: "#FF4D6D"),
                tertiary: Color(hex: "#C9184A"),
                highlight: Color(hex: "#FFE799"),
                ambient: Color(hex: "#1E0B10"),
                stop0: Color(hex: "#FFE082"),
                stop1: Color(hex: "#FF9E2C"),
                stop2: Color(hex: "#FF595E"),
                stop3: Color(hex: "#D92662"),
                stop4: Color(hex: "#7B2CBF"),
                bgTop: Color(hex: "#0F070C"),
                bgMid: Color(hex: "#1E0E17"),
                bgBot: Color(hex: "#09050A"),
                glowA: Color(hex: "#FF9E00"),
                glowB: Color(hex: "#FF3B6B")
            )
        case .aurora:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#00F5D4"),
                secondary: Color(hex: "#00BBF9"),
                tertiary: Color(hex: "#9B5DE5"),
                highlight: Color(hex: "#D4FFF3"),
                ambient: Color(hex: "#071A1E"),
                stop0: Color(hex: "#1BFFB8"),
                stop1: Color(hex: "#00E5FF"),
                stop2: Color(hex: "#4D8EFF"),
                stop3: Color(hex: "#A855F7"),
                stop4: Color(hex: "#F472B6"),
                bgTop: Color(hex: "#030A14"),
                bgMid: Color(hex: "#071A26"),
                bgBot: Color(hex: "#050B16"),
                glowA: Color(hex: "#00F5D4"),
                glowB: Color(hex: "#9B5DE5")
            )
        case .goldNoir:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#F5D076"),
                secondary: Color(hex: "#D4AF37"),
                tertiary: Color(hex: "#9A6721"),
                highlight: Color(hex: "#FFF6D6"),
                ambient: Color(hex: "#18130A"),
                stop0: Color(hex: "#FFF4CC"),
                stop1: Color(hex: "#FFD166"),
                stop2: Color(hex: "#E59A38"),
                stop3: Color(hex: "#C86D2A"),
                stop4: Color(hex: "#8F4A20"),
                bgTop: Color(hex: "#0D0B08"),
                bgMid: Color(hex: "#1A140D"),
                bgBot: Color(hex: "#080706"),
                glowA: Color(hex: "#F5D076"),
                glowB: Color(hex: "#C97A2B")
            )
        case .emerald:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#10F09A"),
                secondary: Color(hex: "#34D399"),
                tertiary: Color(hex: "#06B6D4"),
                highlight: Color(hex: "#D9FFF0"),
                ambient: Color(hex: "#051914"),
                stop0: Color(hex: "#A7F3D0"),
                stop1: Color(hex: "#34D399"),
                stop2: Color(hex: "#10B981"),
                stop3: Color(hex: "#06B6D4"),
                stop4: Color(hex: "#3B82F6"),
                bgTop: Color(hex: "#030D0B"),
                bgMid: Color(hex: "#061C17"),
                bgBot: Color(hex: "#030A0A"),
                glowA: Color(hex: "#10F09A"),
                glowB: Color(hex: "#06B6D4")
            )
        case .synthwavePink:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#FF29A8"),
                secondary: Color(hex: "#9D4EDD"),
                tertiary: Color(hex: "#4CC9F0"),
                highlight: Color(hex: "#FFD1EC"),
                ambient: Color(hex: "#190721"),
                stop0: Color(hex: "#FF6B4A"),
                stop1: Color(hex: "#FF29A8"),
                stop2: Color(hex: "#B54CFF"),
                stop3: Color(hex: "#4CC9F0"),
                stop4: Color(hex: "#9BF6FF"),
                bgTop: Color(hex: "#10041C"),
                bgMid: Color(hex: "#1E0930"),
                bgBot: Color(hex: "#090414"),
                glowA: Color(hex: "#FF29A8"),
                glowB: Color(hex: "#4CC9F0")
            )
        case .frostIce:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#8CEEFF"),
                secondary: Color(hex: "#00B4D8"),
                tertiary: Color(hex: "#4895EF"),
                highlight: Color(hex: "#F0FEFF"),
                ambient: Color(hex: "#071324"),
                stop0: Color(hex: "#E6FDFF"),
                stop1: Color(hex: "#90E0EF"),
                stop2: Color(hex: "#38BDF8"),
                stop3: Color(hex: "#6366F1"),
                stop4: Color(hex: "#C084FC"),
                bgTop: Color(hex: "#040A16"),
                bgMid: Color(hex: "#0A192F"),
                bgBot: Color(hex: "#040914"),
                glowA: Color(hex: "#7CEBFF"),
                glowB: Color(hex: "#6366F1")
            )
        case .albumAuto:
            let boosted = Self.boostForOLED(accentColors)
            let darkMid = ResolvedVisualizerColors.darkened(boosted[2], factor: 0.14)
            let darkTop = ResolvedVisualizerColors.darkened(boosted[0], factor: 0.08)
            return ResolvedVisualizerColors(
                primary: boosted[0],
                secondary: boosted[1],
                tertiary: boosted[2],
                highlight: boosted[3],
                ambient: boosted[2].opacity(0.24),
                stop0: boosted[0],
                stop1: ResolvedVisualizerColors.lerp(boosted[0], boosted[1], t: 0.5),
                stop2: boosted[1],
                stop3: boosted[2],
                stop4: boosted[3],
                bgTop: darkTop,
                bgMid: darkMid,
                bgBot: Color(hex: "#04050B"),
                glowA: boosted[0],
                glowB: boosted[1]
            )
        }
    }

    private static func boostForOLED(_ source: [Color]) -> [Color] {
        let fallback: [Color] = [
            Color(hex: "#38BDF8"),
            Color(hex: "#C084FC"),
            Color(hex: "#F472B6"),
            Color(hex: "#E0F2FE")
        ]
        guard !source.isEmpty else { return fallback }
        var out: [Color] = []
        out.reserveCapacity(4)
        for i in 0..<4 {
            let base = source[i % source.count]
            let ui = UIColor(base)
            var h: CGFloat = 0
            var s: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 1
            if ui.getHue(&h, saturation: &s, brightness: &b, alpha: &a) {
                let shiftedHue = (h + CGFloat(i) * (source.count < 3 ? 0.12 : 0.0)).truncatingRemainder(dividingBy: 1.0)
                let minBri: CGFloat = i == 3 ? 0.95 : 0.78
                let minSat: CGFloat = i == 3 ? 0.24 : 0.68
                let finalSat = i == 3 ? min(s, 0.40) : max(s, minSat)
                let finalBri = max(b, minBri)
                out.append(Color(hue: Double(shiftedHue), saturation: Double(finalSat), brightness: Double(finalBri)))
            } else {
                out.append(fallback[i])
            }
        }
        return out
    }
}

struct ResolvedVisualizerColors: Sendable {
    let primary: Color
    let secondary: Color
    let tertiary: Color
    let highlight: Color
    let ambient: Color
    let stop0: Color
    let stop1: Color
    let stop2: Color
    let stop3: Color
    let stop4: Color
    let bgTop: Color
    let bgMid: Color
    let bgBot: Color
    let glowA: Color
    let glowB: Color

    init(
        primary: Color,
        secondary: Color,
        tertiary: Color,
        highlight: Color,
        ambient: Color,
        stop0: Color? = nil,
        stop1: Color? = nil,
        stop2: Color? = nil,
        stop3: Color? = nil,
        stop4: Color? = nil,
        bgTop: Color? = nil,
        bgMid: Color? = nil,
        bgBot: Color? = nil,
        glowA: Color? = nil,
        glowB: Color? = nil
    ) {
        self.primary = primary
        self.secondary = secondary
        self.tertiary = tertiary
        self.highlight = highlight
        self.ambient = ambient
        self.stop0 = stop0 ?? primary
        self.stop1 = stop1 ?? Self.lerp(primary, secondary, t: 0.45)
        self.stop2 = stop2 ?? secondary
        self.stop3 = stop3 ?? tertiary
        self.stop4 = stop4 ?? highlight
        self.bgTop = bgTop ?? Color(hex: "#04050B")
        self.bgMid = bgMid ?? Color(hex: "#0A0C18")
        self.bgBot = bgBot ?? Color(hex: "#03040A")
        self.glowA = glowA ?? primary
        self.glowB = glowB ?? secondary
    }

    init(
        stops: (String, String, String, String, String),
        highlight: String,
        bg: (String, String, String),
        glow: (String, String)
    ) {
        let s0 = Color(hex: stops.0)
        let s1 = Color(hex: stops.1)
        let s2 = Color(hex: stops.2)
        let s3 = Color(hex: stops.3)
        let s4 = Color(hex: stops.4)
        let hl = Color(hex: highlight)
        let b0 = Color(hex: bg.0)
        let b1 = Color(hex: bg.1)
        let b2 = Color(hex: bg.2)
        let gA = Color(hex: glow.0)
        let gB = Color(hex: glow.1)
        self.init(
            primary: s0,
            secondary: s2,
            tertiary: s3,
            highlight: hl,
            ambient: b1,
            stop0: s0,
            stop1: s1,
            stop2: s2,
            stop3: s3,
            stop4: s4,
            bgTop: b0,
            bgMid: b1,
            bgBot: b2,
            glowA: gA,
            glowB: gB
        )
    }

    var spectrumStops: [Color] { [stop0, stop1, stop2, stop3, stop4] }
    var gradientColors: [Color] { [stop0, stop2, stop3] }

    func color(at fraction: Double) -> Color {
        spectrum5(at: fraction)
    }

    /// Rich continuous 5-stop chromatic progression (`stop0 -> stop1 -> stop2 -> stop3 -> stop4`).
    func spectrum5(at fraction: Double) -> Color {
        let f = min(max(fraction, 0.0), 1.0)
        if f < 0.25 {
            return Self.lerp(stop0, stop1, t: f * 4.0)
        } else if f < 0.50 {
            return Self.lerp(stop1, stop2, t: (f - 0.25) * 4.0)
        } else if f < 0.75 {
            return Self.lerp(stop2, stop3, t: (f - 0.50) * 4.0)
        } else {
            return Self.lerp(stop3, stop4, t: (f - 0.75) * 4.0)
        }
    }

    /// Smooth continuous interpolation across the 5-stop spectrum for zero color banding.
    func interpolatedColor(at fraction: Double) -> Color {
        spectrum5(at: fraction)
    }

    func warmSpectrumColor(at fraction: Double) -> Color {
        let f = min(max(fraction, 0.0), 1.0)
        if f < 0.26 {
            return Self.lerp(highlight, stop0, t: f / 0.26)
        } else if f < 0.58 {
            return Self.lerp(stop0, stop2, t: (f - 0.26) / 0.32)
        } else {
            return Self.lerp(stop2, stop3, t: (f - 0.58) / 0.42)
        }
    }

    /// Gently harmonizes atmospheric glow with the playing track's cover accent without muddying signature colors.
    func harmonized(withArtworkAccent accent: Color?, amount: Double) -> ResolvedVisualizerColors {
        guard let accent, amount > 0.001 else { return self }
        let k = min(max(amount, 0.0), 0.35)
        return ResolvedVisualizerColors(
            primary: primary,
            secondary: secondary,
            tertiary: tertiary,
            highlight: highlight,
            ambient: ambient,
            stop0: stop0,
            stop1: stop1,
            stop2: stop2,
            stop3: stop3,
            stop4: stop4,
            bgTop: bgTop,
            bgMid: Self.lerp(bgMid, Self.darkened(accent, factor: 0.14), t: k * 1.4),
            bgBot: bgBot,
            glowA: Self.lerp(glowA, accent, t: k),
            glowB: Self.lerp(glowB, accent, t: k * 0.85)
        )
    }

    static func darkened(_ color: Color, factor: Double) -> Color {
        let ui = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        let f = CGFloat(min(max(factor, 0.0), 1.0))
        return Color(red: Double(r * f), green: Double(g * f), blue: Double(b * f), opacity: 1.0)
    }

    static func lerp(_ a: Color, _ b: Color, t: Double) -> Color {
        let clamped = CGFloat(min(max(t, 0.0), 1.0))
        let ua = UIColor(a)
        let ub = UIColor(b)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 1
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 1
        ua.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        ub.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return Color(
            red: Double(r1 + (r2 - r1) * clamped),
            green: Double(g1 + (g2 - g1) * clamped),
            blue: Double(b1 + (b2 - b1) * clamped),
            opacity: Double(a1 + (a2 - a1) * clamped)
        )
    }
}

// MARK: - Zero-Allocation Per-Frame Temporal Signal State

// MARK: - Sky-Launching Ballistic Fireworks Simulation Engine (Pure & Unit-Testable)

enum FireworkShellKind: Int, CaseIterable, Sendable {
    case chrysanthemum = 0
    case goldenWillow = 1
    case saturnRing = 2
    case palmCrackle = 3
    case crossetteStrobe = 4
}

struct FireworkRocket: Sendable {
    var x: Double          // normalized 0...1 across canvas width
    var y: Double          // normalized 0...1 (1 = bottom, 0 = top)
    var vx: Double
    var vy: Double         // negative = rising upward into the sky
    var apexY: Double      // detonation altitude (0.14...0.44)
    var shellKind: FireworkShellKind
    var colorSlot: Int
    var trail: [CGPoint]   // normalized trail coordinates (newest last)
    var age: Double
}

struct FireworkParticle: Sendable {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
    var life: Double
    var maxLife: Double
    var colorSlot: Int
    var shellKind: FireworkShellKind
    var size: Double
    var twinkleSeed: Double
    var drag: Double
    var gravity: Double
}

struct FireworkSkyFlash: Sendable {
    var x: Double
    var y: Double
    var radius: Double
    var alpha: Double
    var colorSlot: Int
}

struct AudioVisualizerFireworkEngine: Sendable {
    var rockets: [FireworkRocket] = []
    var particles: [FireworkParticle] = []
    var flashes: [FireworkSkyFlash] = []
    private(set) var totalLaunches: Int = 0
    private(set) var totalDetonations: Int = 0
    private var launchCooldown: Double = 0.0
    private var ambientTimer: Double = 0.0
    private var shellCounter: Int = 0
    private var rng: UInt64 = 0x9E37_79B9_7F4A_7C15

    static let maxRockets = 7
    static let maxParticles = 240
    static let horizonYFraction: Double = 0.80

    private mutating func nextUnit() -> Double {
        rng ^= rng >> 12
        rng ^= rng << 25
        rng ^= rng >> 27
        let val = rng &* 2685821657736338717
        return Double(val >> 11) / Double(1 << 53)
    }

    mutating func launchRocket(energy: Double, forcedShell: FireworkShellKind? = nil) {
        guard rockets.count < Self.maxRockets else { return }
        let launchX = 0.14 + nextUnit() * 0.72
        let targetX = min(0.88, max(0.12, launchX + (nextUnit() - 0.5) * 0.16))
        let apexY = 0.16 + nextUnit() * 0.28
        let startY = Self.horizonYFraction + 0.01
        let riseDist = max(0.28, startY - apexY)
        let gravity = 0.38
        // Kinematic velocity so rocket gracefully arcs up and slows near apex
        let initialSpeedY = -sqrt(2.0 * gravity * riseDist * 1.12) * (0.94 + min(0.25, energy * 0.25))
        let estTime = max(0.55, abs(initialSpeedY) / gravity * 0.78)
        let vx = (targetX - launchX) / estTime
        let shell = forcedShell ?? FireworkShellKind.allCases[shellCounter % FireworkShellKind.allCases.count]
        shellCounter += 1
        let colorSlot = (shellCounter + Int(energy * 7.0)) % 4

        rockets.append(FireworkRocket(
            x: launchX,
            y: startY,
            vx: vx,
            vy: initialSpeedY,
            apexY: apexY,
            shellKind: shell,
            colorSlot: colorSlot,
            trail: [CGPoint(x: launchX, y: startY)],
            age: 0
        ))
        totalLaunches += 1
    }

    mutating func detonate(rocket: FireworkRocket, energy: Double) {
        totalDetonations += 1
        flashes.append(FireworkSkyFlash(
            x: rocket.x,
            y: rocket.y,
            radius: 0.11 + energy * 0.09,
            alpha: 0.92,
            colorSlot: rocket.colorSlot
        ))

        let energyScale = 0.85 + min(0.65, energy * 0.58)
        let burstCount: Int
        switch rocket.shellKind {
        case .chrysanthemum: burstCount = 46
        case .goldenWillow: burstCount = 42
        case .saturnRing: burstCount = 50
        case .palmCrackle: burstCount = 34
        case .crossetteStrobe: burstCount = 40
        }

        // Trim oldest particles if near budget
        if particles.count + burstCount > Self.maxParticles {
            let overflow = particles.count + burstCount - Self.maxParticles
            particles.removeFirst(min(overflow, particles.count))
        }

        let ringTilt = (nextUnit() - 0.5) * 0.65
        let cosT = cos(ringTilt)
        let sinT = sin(ringTilt)

        for i in 0..<burstCount {
            let frac = Double(i) / Double(burstCount)
            var vx: Double = 0
            var vy: Double = 0
            var maxLife: Double = 1.25
            var size: Double = 2.4
            var drag: Double = 0.962
            var gravity: Double = 0.19
            var cSlot = rocket.colorSlot

            switch rocket.shellKind {
            case .chrysanthemum:
                let angle = frac * .pi * 2.0 + (nextUnit() - 0.5) * 0.14
                let ringLayer = (i % 3 == 0) ? 0.56 : 1.0
                let spd = (0.20 + nextUnit() * 0.14) * ringLayer * energyScale
                vx = cos(angle) * spd
                vy = sin(angle) * spd
                maxLife = 1.15 + nextUnit() * 0.45
                size = i % 3 == 0 ? 2.0 : 2.8
                drag = 0.958
                gravity = 0.18
                if i % 3 == 0 { cSlot = (rocket.colorSlot + 1) % 4 }

            case .goldenWillow:
                let angle = frac * .pi * 2.0 + (nextUnit() - 0.5) * 0.18
                let spd = (0.14 + nextUnit() * 0.19) * energyScale
                vx = cos(angle) * spd
                vy = sin(angle) * spd * 0.88 - 0.04
                maxLife = 1.65 + nextUnit() * 0.55
                size = 2.2
                drag = 0.972
                gravity = 0.27
                cSlot = 3 // Warm gold highlight

            case .saturnRing:
                if i < 32 {
                    // Tilted 3D equatorial ring
                    let theta = (Double(i) / 32.0) * .pi * 2.0
                    let rx = cos(theta) * 0.30 * energyScale
                    let ry = sin(theta) * 0.105 * energyScale
                    vx = rx * cosT - ry * sinT
                    vy = rx * sinT + ry * cosT
                    maxLife = 1.32 + nextUnit() * 0.28
                    size = 2.6
                    drag = 0.964
                    gravity = 0.11
                    cSlot = (rocket.colorSlot + 1) % 4
                } else {
                    // Luminous inner planetary core
                    let angle = (Double(i - 32) / 18.0) * .pi * 2.0
                    let spd = (0.09 + nextUnit() * 0.07) * energyScale
                    vx = cos(angle) * spd
                    vy = sin(angle) * spd
                    maxLife = 1.10 + nextUnit() * 0.25
                    size = 3.0
                    drag = 0.955
                    gravity = 0.14
                    cSlot = rocket.colorSlot
                }

            case .palmCrackle:
                let fronds = 8
                let frondIdx = i % fronds
                let subIdx = i / fronds
                let baseAngle = (Double(frondIdx) / Double(fronds)) * .pi * 2.0 - .pi * 0.5
                let spread = (nextUnit() - 0.5) * 0.11
                let spd = (0.15 + Double(subIdx) * 0.055 + nextUnit() * 0.04) * energyScale
                vx = cos(baseAngle + spread) * spd
                vy = sin(baseAngle + spread) * spd - 0.05
                maxLife = 1.40 + nextUnit() * 0.40
                size = subIdx >= 3 ? 3.2 : 2.1
                drag = 0.968
                gravity = 0.26
                cSlot = subIdx >= 3 ? 3 : rocket.colorSlot

            case .crossetteStrobe:
                let angle = frac * .pi * 2.0
                let wave = 0.72 + 0.34 * sin(angle * 4.0)
                let spd = (0.21 * wave + nextUnit() * 0.08) * energyScale
                vx = cos(angle) * spd
                vy = sin(angle) * spd
                maxLife = 1.35 + nextUnit() * 0.45
                size = 2.9
                drag = 0.952
                gravity = 0.15
                cSlot = (rocket.colorSlot + (i % 2)) % 4
            }

            particles.append(FireworkParticle(
                x: rocket.x,
                y: rocket.y,
                vx: vx,
                vy: vy,
                life: maxLife,
                maxLife: maxLife,
                colorSlot: cSlot,
                shellKind: rocket.shellKind,
                size: size,
                twinkleSeed: nextUnit() * 100.0,
                drag: drag,
                gravity: gravity
            ))
        }
    }

    mutating func step(
        dt: Double,
        bass: Double,
        mid: Double,
        treble: Double,
        isBeat: Bool,
        isPlaying: Bool
    ) {
        let clampedDT = min(max(dt, 1.0 / 120.0), 0.08)
        let stepScale = clampedDT * 60.0
        let energy = bass * 0.55 + mid * 0.30 + treble * 0.15

        launchCooldown = max(0.0, launchCooldown - clampedDT)
        if isPlaying {
            ambientTimer += clampedDT
            if isBeat && launchCooldown <= 0.0 {
                launchRocket(energy: energy)
                if bass > 0.62 && rockets.count < Self.maxRockets {
                    launchRocket(energy: energy * 0.92)
                }
                launchCooldown = 0.34
                ambientTimer = 0.0
            } else if ambientTimer >= (0.85 - min(0.35, energy * 0.40)) && rockets.count < 3 {
                // Keep sky alive smoothly during melodic/vocal passages too
                launchRocket(energy: max(0.35, energy))
                ambientTimer = 0.0
                launchCooldown = 0.25
            }
        }

        // Advance rising rockets & trigger apex detonations
        var remainingRockets: [FireworkRocket] = []
        remainingRockets.reserveCapacity(rockets.count)
        for var r in rockets {
            r.age += clampedDT
            r.x += r.vx * clampedDT
            r.y += r.vy * clampedDT
            r.vy += 0.38 * clampedDT
            r.trail.append(CGPoint(x: r.x, y: r.y))
            if r.trail.count > 14 {
                r.trail.removeFirst(r.trail.count - 14)
            }
            if r.y <= r.apexY || r.vy >= -0.05 || r.age > 1.85 {
                detonate(rocket: r, energy: max(0.45, energy))
            } else {
                remainingRockets.append(r)
            }
        }
        rockets = remainingRockets

        // Advance burst particles with aerodynamic drag & gravity droop
        var liveParticles: [FireworkParticle] = []
        liveParticles.reserveCapacity(particles.count)
        for var p in particles {
            p.life -= clampedDT
            guard p.life > 0.01 else { continue }
            let dragPow = pow(p.drag, stepScale)
            p.vx *= dragPow
            p.vy = p.vy * dragPow + p.gravity * clampedDT
            p.x += p.vx * clampedDT
            p.y += p.vy * clampedDT
            if p.y < Self.horizonYFraction + 0.02 {
                liveParticles.append(p)
            }
        }
        particles = liveParticles

        // Decay sky flashes
        flashes = flashes.compactMap { f in
            let nextAlpha = f.alpha - clampedDT * 2.4
            guard nextAlpha > 0.01 else { return nil }
            return FireworkSkyFlash(
                x: f.x,
                y: f.y,
                radius: f.radius + clampedDT * 0.08,
                alpha: nextAlpha,
                colorSlot: f.colorSlot
            )
        }
    }

    mutating func seedPreview() {
        rockets.removeAll()
        particles.removeAll()
        flashes.removeAll()
        // 2 vibrant mid-air bursts + 2 soaring rockets for instant recognizable thumbnail
        let leftBurst = FireworkRocket(x: 0.30, y: 0.28, vx: 0, vy: 0, apexY: 0.28, shellKind: .chrysanthemum, colorSlot: 0, trail: [], age: 0.8)
        let rightBurst = FireworkRocket(x: 0.70, y: 0.34, vx: 0, vy: 0, apexY: 0.34, shellKind: .saturnRing, colorSlot: 1, trail: [], age: 0.8)
        detonate(rocket: leftBurst, energy: 0.88)
        detonate(rocket: rightBurst, energy: 0.82)
        // Advance particles slightly so they bloom gracefully outward
        for _ in 0..<18 {
            step(dt: 1.0 / 60.0, bass: 0.55, mid: 0.5, treble: 0.45, isBeat: false, isPlaying: false)
        }
        // Add 2 ascending rockets with golden trails rising from the horizon
        let r1 = FireworkRocket(
            x: 0.50, y: 0.54, vx: 0.02, vy: -0.42, apexY: 0.22,
            shellKind: .goldenWillow, colorSlot: 3,
            trail: (0..<10).map { i in
                let t = Double(i) / 9.0
                return CGPoint(x: 0.48 + t * 0.02, y: 0.79 - t * 0.25)
            },
            age: 0.42
        )
        let r2 = FireworkRocket(
            x: 0.18, y: 0.62, vx: 0.04, vy: -0.48, apexY: 0.26,
            shellKind: .palmCrackle, colorSlot: 2,
            trail: (0..<8).map { i in
                let t = Double(i) / 7.0
                return CGPoint(x: 0.15 + t * 0.03, y: 0.79 - t * 0.17)
            },
            age: 0.28
        )
        rockets = [r1, r2]
    }
}

private struct VisualizerPulseRing {
    var radius: Double
    var alpha: Double
    var speed: Double
    var hueSlot: Int
    var originX: Double = 0.5
    var originY: Double = 0.62
}

private struct VisualizerStar {
    var angle: Double
    var depth: Double
    var speed: Double
    var size: Double
    var colorSlot: Int
}

final class AudioVisualizerRuntimeState {
    static let binCount = 64
    static let waveCount = 128

    var bins: [Float]
    var peaks: [Float]
    var peakHold: [Float]
    var waveform: [Float]
    var waveformRight: [Float]

    var bassEnergy: Double = 0.08
    var midEnergy: Double = 0.08
    var trebleEnergy: Double = 0.08
    var overallEnergy: Double = 0.08
    var smoothedBass: Double = 0.08
    var beatFlash: Double = 0.0
    var phase: Double = 0.0
    var vinylAngle: Double = 0.0
    var radarAngle: Double = 0.0
    var vuLeft: Double = 0.05
    var vuRight: Double = 0.05
    var vuLeftPeak: Double = 0.05
    var vuRightPeak: Double = 0.05
    var lastUpdateTime: TimeInterval = 0

    // Perceptual Auto-Gain Control ceiling for crisp full-range visuals on quiet & loud masters
    var agcCeiling: Double = 0.44

    // Interactive touch resonance wave state (in view-local points)
    var touchPoint: CGPoint = .zero
    var touchStrength: Double = 0.0

    fileprivate var pulseRings: [VisualizerPulseRing]
    var fireworkEngine = AudioVisualizerFireworkEngine()
    fileprivate var stars: [VisualizerStar]
    private var rngState: UInt64 = 0x5EED_C0DE_91A7_4421
    private var lastBurstPhase: Double = -10.0

    init() {
        bins = [Float](repeating: 0.06, count: Self.binCount)
        peaks = [Float](repeating: 0.06, count: Self.binCount)
        peakHold = [Float](repeating: 0.0, count: Self.binCount)
        waveform = [Float](repeating: 0.0, count: Self.waveCount)
        waveformRight = [Float](repeating: 0.0, count: Self.waveCount)

        pulseRings = (0..<12).map { (i: Int) -> VisualizerPulseRing in
            let ox: Double = 0.18 + Double((i * 37) % 64) / 100.0
            let oy: Double = 0.56 + Double((i * 23) % 30) / 100.0
            return VisualizerPulseRing(
                radius: Double(i) * 0.10,
                alpha: 0.0,
                speed: 0.36,
                hueSlot: i % 3,
                originX: ox,
                originY: oy
            )
        }
        stars = (0..<64).map { i in
            let frac = Double(i) / 64.0
            return VisualizerStar(
                angle: frac * .pi * 2.0 + Double(i % 7) * 0.37,
                depth: Double((i * 19) % 100) / 100.0,
                speed: 0.22 + Double(i % 5) * 0.08,
                size: 1.2 + Double(i % 4) * 0.75,
                colorSlot: i % 3
            )
        }
    }

    func triggerTouch(at point: CGPoint, strength: Double = 1.0) {
        touchPoint = point
        touchStrength = min(max(strength, 0.0), 1.0)
    }

    private func nextUnitRandom() -> Double {
        rngState ^= rngState >> 12
        rngState ^= rngState << 25
        rngState ^= rngState >> 27
        let val = rngState &* 2685821657736338717
        return Double(val >> 11) / Double(1 << 53)
    }

    func seedStaticPreview() {
        phase = 2.4
        vinylAngle = 0.8
        radarAngle = 1.15
        bassEnergy = 0.68
        midEnergy = 0.56
        trebleEnergy = 0.44
        overallEnergy = 0.58
        beatFlash = 0.45
        vuLeft = 0.66
        vuRight = 0.58
        vuLeftPeak = 0.78
        vuRightPeak = 0.72
        for i in 0..<Self.binCount {
            let f = Double(i) / Double(Self.binCount - 1)
            let v = 0.14
                + 0.62 * exp(-pow((f - 0.18) * 3.8, 2.0))
                + 0.40 * exp(-pow((f - 0.52) * 4.8, 2.0))
                + 0.28 * pow(abs(sin(f * 15.5 + 0.5)), 1.6) * (1.0 - f * 0.38)
            let clamped = Float(min(max(v, 0.06), 0.96))
            bins[i] = clamped
            peaks[i] = min(1.0, clamped + 0.10)
        }
        for i in 0..<Self.waveCount {
            let t = Double(i) / Double(Self.waveCount - 1)
            let wL = sin(t * .pi * 6.0) * 0.55 + sin(t * .pi * 14.0 + 0.9) * 0.25
            let wR = cos(t * .pi * 4.0 + 0.4) * 0.50 + sin(t * .pi * 10.0) * 0.22
            waveform[i] = Float(wL)
            waveformRight[i] = Float(wR)
        }
        for i in 0..<pulseRings.count {
            pulseRings[i].radius = 0.08 + Double(i % 5) * 0.12
            pulseRings[i].alpha = max(0.0, 0.88 - Double(i % 5) * 0.16)
        }
        fireworkEngine.seedPreview()
    }

    func step(
        now: TimeInterval,
        isPlaying: Bool,
        rawSpectrum: [Float],
        rawWaveform: [Float]?
    ) {
        let dt: Double
        if lastUpdateTime <= 0 {
            dt = 1.0 / 60.0
        } else {
            let delta = now - lastUpdateTime
            if delta < 0.001 {
                return
            }
            dt = min(max(delta, 1.0 / 120.0), 0.08)
        }
        lastUpdateTime = now

        // Decay interactive touch resonance shockwave smoothly even when paused
        if touchStrength > 0.001 {
            touchStrength = max(0.0, touchStrength - dt * 1.45)
        }

        let stepScale = dt * 60.0
        if isPlaying {
            phase += dt * (1.28 + overallEnergy * 1.45)
            vinylAngle += dt * (1.85 + bassEnergy * 0.65)
            radarAngle = (radarAngle + dt * (1.35 + midEnergy * 0.55)).truncatingRemainder(dividingBy: .pi * 2.0)
        }

        // Frame-rate independent attack/release coefficients (razor-snappy transient attack, silky musical decay)
        let attackAlpha = Float(1.0 - pow(1.0 - 0.76, stepScale))
        let releaseAlpha = Float(1.0 - pow(1.0 - 0.19, stepScale))
        let peakDrop = Float(0.0105 * stepScale)

        let srcCount = rawSpectrum.count
        var framePeak: Double = 0.0
        if isPlaying && srcCount >= 2 {
            for s in rawSpectrum {
                let v = Double(s)
                if v > framePeak { framePeak = v }
            }
            // Fast upward AGC tracking, smooth downward recovery -> vivid dynamic contrast across quiet ballads & loud EDM
            if framePeak > agcCeiling {
                agcCeiling += (framePeak - agcCeiling) * min(1.0, dt * 5.4)
            } else {
                agcCeiling = max(0.15, agcCeiling - dt * 0.30)
            }
        }
        let invAGC = 1.0 / max(0.15, agcCeiling)

        // Precompute multi-band musical rhythm envelopes for streaming tracks without live PCM tap
        let kickPulse = pow(max(0.0, sin(phase * 2.15)), 5.0)
        let snarePulse = pow(max(0.0, sin(phase * 2.15 - .pi * 0.5)), 7.0)
        let swell = 0.5 + 0.5 * sin(phase * 0.55)

        var bassSum: Double = 0
        var midSum: Double = 0
        var trebleSum: Double = 0
        var fluxSum: Double = 0

        for i in 0..<Self.binCount {
            let f = Double(i) / Double(Self.binCount - 1)
            let target: Float
            if !isPlaying {
                target = 0.03
            } else if srcCount >= 2 && framePeak > 0.006 {
                let pos = f * Double(srcCount - 1)
                let i0 = min(Int(pos), srcCount - 1)
                let i1 = min(i0 + 1, srcCount - 1)
                let frac = pos - Double(i0)
                // Smooth cosine interpolation across DSP meter -> 64 crisp bins
                let mu = (1.0 - cos(frac * .pi)) * 0.5
                let interp = Double(rawSpectrum[i0]) * (1.0 - mu) + Double(rawSpectrum[i1]) * mu
                // Perceptual treble & sub-bass contour + high-contrast power curve so beats visibly pop!
                let perceptualTilt = 1.0 + f * 0.52 + (f < 0.22 ? 0.16 : 0.0)
                let normalized = min(1.0, max(0.0, interp * invAGC * perceptualTilt))
                let rawCurved = pow(normalized, 1.32)
                let prevVal = Double(bins[i])
                let upwardFlux = max(0.0, rawCurved - prevVal)
                fluxSum += upwardFlux
                let transientPunch = min(1.0, rawCurved + upwardFlux * 0.58)
                target = Float(min(max(transientPunch, 0.02), 1.0))
            } else {
                // Expressive high-contrast musical harmonic synthesizer when streaming without raw PCM tap
                let subBand = exp(-pow((f - 0.10) / 0.13, 2.0)) * (0.14 + 0.84 * kickPulse)
                let vocalCenter = 0.34 + 0.15 * sin(phase * 0.68)
                let vocalBand = exp(-pow((f - vocalCenter) / 0.16, 2.0)) * (0.15 + 0.64 * pow(abs(sin(phase * 1.48 + f * 7.8)), 1.4))
                let shimmerBand = exp(-pow((f - 0.70) / 0.15, 2.0)) * (0.06 + 0.62 * snarePulse + 0.30 * pow(abs(sin(phase * 3.4 + f * 19.0)), 2.6))
                let ridgeDetail = 0.64 + 0.36 * sin(f * 28.0 + phase * 2.5)
                let rawSynth = (subBand + vocalBand * (0.68 + 0.32 * swell) + shimmerBand) * ridgeDetail * (1.0 - f * 0.18)
                target = Float(min(max(pow(rawSynth, 1.12), 0.03), 1.0))
            }

            let prev = bins[i]
            let coeff = target > prev ? attackAlpha : releaseAlpha
            let next = prev + (target - prev) * coeff
            bins[i] = next

            if next >= peaks[i] {
                peaks[i] = next
                peakHold[i] = 0.30
            } else if peakHold[i] > 0 {
                peakHold[i] = max(0, peakHold[i] - Float(dt))
            } else {
                peaks[i] = max(next, peaks[i] - peakDrop)
            }

            if i < 14 {
                bassSum += Double(next)
            } else if i < 40 {
                midSum += Double(next)
            } else {
                trebleSum += Double(next)
            }
        }

        let prevOverall = overallEnergy
        bassEnergy = bassSum / 14.0
        midEnergy = midSum / 26.0
        trebleEnergy = trebleSum / 24.0
        overallEnergy = bassEnergy * 0.46 + midEnergy * 0.34 + trebleEnergy * 0.20

        let bassDelta = bassEnergy - smoothedBass
        smoothedBass += bassDelta * min(1.0, dt * 7.5)
        let overallDelta = overallEnergy - prevOverall
        let avgFlux = fluxSum / Double(Self.binCount)

        let isTransient = isPlaying
            && (phase - lastBurstPhase) > 0.20
            && ((bassDelta > 0.032 && bassEnergy > 0.22) || (overallDelta > 0.042 && overallEnergy > 0.25) || avgFlux > 0.055)
        if isTransient {
            let punch = min(1.0, 0.55 + max(bassDelta * 4.5, overallDelta * 3.8))
            beatFlash = min(1.0, max(beatFlash, punch))
            lastBurstPhase = phase
            spawnPulseRing()
        } else {
            beatFlash = max(0.0, beatFlash - dt * 3.1)
        }

        // Waveform update (real PCM samples if provided, otherwise phase-coherent harmonic synthesis from FFT)
        if let raw = rawWaveform, raw.count >= 8, isPlaying {
            let n = raw.count
            for i in 0..<Self.waveCount {
                let pos = Double(i) / Double(Self.waveCount - 1) * Double(n - 1)
                let idx0 = min(Int(pos), n - 1)
                let idx1 = min(idx0 + 1, n - 1)
                let frac = Float(pos - Double(idx0))
                let sample = raw[idx0] * (1.0 - frac) + raw[idx1] * frac
                waveform[i] = waveform[i] * 0.35 + sample * 0.65
                let rIdx = (idx0 + n / 4) % n
                waveformRight[i] = waveformRight[i] * 0.35 + raw[rIdx] * 0.65
            }
        } else {
            let amp = isPlaying ? (0.20 + overallEnergy * 0.85) : 0.03
            let b1 = Double(bins[4])
            let b2 = Double(bins[16])
            let b3 = Double(bins[34])
            let b4 = Double(bins[50])
            for i in 0..<Self.waveCount {
                let u = Double(i) / Double(Self.waveCount - 1)
                let env = sin(u * .pi)
                let sL = (sin(u * .pi * 4.0 + phase * 3.4) * (0.45 + b1 * 0.55)
                    + sin(u * .pi * 9.0 - phase * 5.2) * (0.25 * b2)
                    + sin(u * .pi * 17.0 + phase * 7.8) * (0.18 * b3)
                    + cos(u * .pi * 27.0 - phase * 9.5) * (0.12 * b4)) * amp * (0.35 + 0.65 * env)
                let sR = (cos(u * .pi * 4.0 + phase * 3.1 + 0.55) * (0.45 + b2 * 0.55)
                    + sin(u * .pi * 11.0 + phase * 4.7) * (0.24 * b3)
                    + sin(u * .pi * 19.0 - phase * 6.9) * (0.15 * b1)) * amp * (0.35 + 0.65 * env)
                waveform[i] = Float(min(max(sL, -1.0), 1.0))
                waveformRight[i] = Float(min(max(sR, -1.0), 1.0))
            }
        }

        // Stereo VU needle physics (damped analog ballistic needles)
        let targetL = isPlaying ? min(1.0, bassEnergy * 0.62 + midEnergy * 0.48 + Double(bins[8]) * 0.18) : 0.0
        let targetR = isPlaying ? min(1.0, bassEnergy * 0.54 + midEnergy * 0.42 + trebleEnergy * 0.36 + Double(bins[24]) * 0.14) : 0.0
        let vuCoeffL = targetL > vuLeft ? min(1.0, dt * 16.0) : min(1.0, dt * 5.2)
        let vuCoeffR = targetR > vuRight ? min(1.0, dt * 16.0) : min(1.0, dt * 5.2)
        vuLeft += (targetL - vuLeft) * vuCoeffL
        vuRight += (targetR - vuRight) * vuCoeffR
        vuLeftPeak = max(vuLeft, vuLeftPeak - dt * 0.25)
        vuRightPeak = max(vuRight, vuRightPeak - dt * 0.25)

        // Update perspective raindrop ripples
        for i in 0..<pulseRings.count {
            if pulseRings[i].alpha > 0.005 {
                pulseRings[i].radius += dt * (pulseRings[i].speed + bassEnergy * 0.38)
                pulseRings[i].alpha = max(0.0, pulseRings[i].alpha - dt * 0.52)
            }
        }
        if isPlaying && Int(phase * 10.0) % 7 == 0 && nextUnitRandom() < 0.18 {
            spawnPulseRing()
        }

        // Step sky-launching fireworks physics engine
        fireworkEngine.step(
            dt: dt,
            bass: bassEnergy,
            mid: midEnergy,
            treble: trebleEnergy,
            isBeat: isTransient,
            isPlaying: isPlaying
        )

        // Update nebula stars
        let warp = isPlaying ? (0.35 + bassEnergy * 1.65) : 0.0
        for i in 0..<stars.count {
            stars[i].depth -= dt * stars[i].speed * warp
            if stars[i].depth <= 0.02 {
                stars[i].depth = 1.0
                stars[i].angle = nextUnitRandom() * .pi * 2.0
            }
        }
    }

    private func spawnPulseRing() {
        var bestIdx = 0
        var lowestAlpha = pulseRings[0].alpha
        for i in 1..<pulseRings.count {
            if pulseRings[i].alpha < lowestAlpha {
                lowestAlpha = pulseRings[i].alpha
                bestIdx = i
            }
        }
        pulseRings[bestIdx] = VisualizerPulseRing(
            radius: 0.02,
            alpha: 0.96,
            speed: 0.28 + bassEnergy * 0.30,
            hueSlot: Int(phase * 3.0) % 3,
            originX: 0.14 + nextUnitRandom() * 0.72,
            originY: 0.52 + nextUnitRandom() * 0.36
        )
    }
}

// MARK: - ThermalGovernor-Throttled GPU Metal + Canvas AudioVisualizerCanvasView

struct AudioVisualizerCanvasView: View {
    var preset: AudioVisualizerPreset
    var palette: AudioVisualizerPalette
    var isPlaying: Bool
    var accentColors: [Color] = []
    var usePresetSignature: Bool = true
    var touchPoint: CGPoint = .zero
    var touchTick: Int = 0
    var spectrumProvider: () -> [Float]
    var waveformProvider: (() -> [Float])? = nil

    @Environment(\.scenePhase) private var scenePhase
    @State private var runtime = AudioVisualizerRuntimeState()
    @State private var shockwaveActive: Bool = false

    private var targetInterval: TimeInterval {
        switch ThermalGovernor.shared.tier {
        case .nominal: return 1.0 / 60.0
        case .moderate: return 1.0 / 30.0
        case .throttled: return 1.0 / 20.0
        case .critical: return 1.0 / 12.0
        }
    }

    private var resolvedColors: ResolvedVisualizerColors {
        usePresetSignature
            ? preset.signatureWorld(accentColors: accentColors)
            : palette.resolve(accentColors: accentColors)
    }

    var body: some View {
        let activeTick = scenePhase == .active && (isPlaying || shockwaveActive)
        let tier = ThermalGovernor.shared.tier
        let allowGlow = (tier == .nominal || tier == .moderate)
        let useMetalGPU = allowGlow && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let colors = resolvedColors

        if AudioVisualizerMetalPipelineHub.shared != nil {
            AudioVisualizerMetalView(
                preset: preset,
                palette: palette,
                isPlaying: isPlaying,
                isActiveScene: scenePhase == .active,
                accentColors: accentColors,
                usePresetSignature: usePresetSignature,
                touchPoint: touchPoint,
                touchTick: touchTick,
                spectrumProvider: spectrumProvider,
                waveformProvider: waveformProvider
            )
            .background(colors.bgBot)
        } else {
            TimelineView(.animation(minimumInterval: targetInterval, paused: !activeTick)) { timeline in
                let snap = stepAndSnapshot(now: timeline.date.timeIntervalSinceReferenceDate, activeTick: activeTick)
                let styleF = preset.atmosphereStyle
                let bloomF = preset.gpuBloomStrength
                let chromaF = preset.gpuChromaSplit

                ZStack {
                    if useMetalGPU {
                        if #available(iOS 17.0, *) {
                            Rectangle()
                                .fill(colors.bgMid)
                                .visualEffect { content, proxy in
                                    content.colorEffect(
                                        ShaderLibrary.meineVisualizerAtmosphere(
                                            .float2(Float(max(proxy.size.width, 2)), Float(max(proxy.size.height, 2))),
                                            .float(snap.phase),
                                            .float(snap.bass),
                                            .float(snap.mid),
                                            .float(styleF),
                                            .color(colors.bgTop),
                                            .color(colors.bgMid),
                                            .color(colors.bgBot),
                                            .color(colors.glowA),
                                            .color(colors.glowB)
                                        )
                                    )
                                }
                        } else {
                            LinearGradient(
                                colors: [colors.bgTop, colors.bgMid, colors.bgBot],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        }
                    }

                    Canvas { context, size in
                        guard size.width > 4, size.height > 4 else { return }
                        AudioVisualizerRenderer.render(
                            preset: preset,
                            context: &context,
                            size: size,
                            state: runtime,
                            colors: colors,
                            allowGlow: allowGlow,
                            drawBackdropBase: !useMetalGPU
                        )
                    }
                }
                .modifier(
                    VisualizerMetalOpticalFinishModifier(
                        enabled: useMetalGPU,
                        bloomStrength: bloomF,
                        chromaSplit: chromaF,
                        beatEnergy: snap.beat,
                        touchPoint: snap.touchPoint,
                        touchStrength: snap.touchStrength,
                        touchTint: colors.glowA
                    )
                )
            }
            .background(colors.bgBot)
            .compatOnChange(of: touchTick) {
                runtime.triggerTouch(at: touchPoint, strength: 1.0)
                if !isPlaying {
                    shockwaveActive = true
                }
            }
        }
    }

    private func stepAndSnapshot(now: TimeInterval, activeTick: Bool) -> VisualizerFrameSnapshot {
        if activeTick {
            runtime.step(
                now: now,
                isPlaying: isPlaying,
                rawSpectrum: isPlaying ? spectrumProvider() : [],
                rawWaveform: isPlaying ? waveformProvider?() : nil
            )
            if !isPlaying && shockwaveActive && runtime.touchStrength <= 0.004 {
                Task { @MainActor in
                    shockwaveActive = false
                }
            }
        } else if runtime.lastUpdateTime == 0 {
            runtime.seedStaticPreview()
            runtime.lastUpdateTime = now
        }
        return VisualizerFrameSnapshot(
            phase: Float(runtime.phase),
            bass: Float(runtime.bassEnergy),
            mid: Float(runtime.midEnergy),
            beat: Float(runtime.beatFlash),
            touchPoint: runtime.touchPoint,
            touchStrength: Float(runtime.touchStrength)
        )
    }
}

private struct VisualizerFrameSnapshot: Sendable {
    let phase: Float
    let bass: Float
    let mid: Float
    let beat: Float
    let touchPoint: CGPoint
    let touchStrength: Float
}

private struct VisualizerMetalOpticalFinishModifier: ViewModifier {
    let enabled: Bool
    let bloomStrength: Float
    let chromaSplit: Float
    let beatEnergy: Float
    let touchPoint: CGPoint
    let touchStrength: Float
    let touchTint: Color

    func body(content: Content) -> some View {
        let bloom = bloomStrength
        let chroma = chromaSplit
        let beat = beatEnergy
        let tPt = touchPoint
        let tStr = touchStrength
        let tint = touchTint
        if enabled {
            if #available(iOS 17.0, *) {
                content
                    .drawingGroup(opaque: false, colorMode: .extendedLinear)
                    .visualEffect { view, proxy in
                        view.layerEffect(
                            ShaderLibrary.meineVisualizerOpticalFinish(
                                .float2(Float(max(proxy.size.width, 2)), Float(max(proxy.size.height, 2))),
                                .float(bloom),
                                .float(chroma),
                                .float(beat),
                                .float2(Float(tPt.x), Float(tPt.y)),
                                .float(tStr),
                                .color(tint)
                            ),
                            maxSampleOffset: CGSize(width: 12, height: 12)
                        )
                    }
            } else {
                content
            }
        } else {
            content
        }
    }
}

// MARK: - Metal GPU Cached Thumbnail Preview for 24-Preset Grid Picker

struct AudioVisualizerPresetThumbnail: View {
    let preset: AudioVisualizerPreset
    let palette: AudioVisualizerPalette
    var accentColors: [Color] = []
    var usePresetSignature: Bool = true

    @State private var previewState: AudioVisualizerRuntimeState = {
        let s = AudioVisualizerRuntimeState()
        s.seedStaticPreview()
        return s
    }()

    var body: some View {
        let colors = usePresetSignature
            ? preset.signatureWorld(accentColors: accentColors)
            : palette.resolve(accentColors: accentColors)
        if let thumb = AudioVisualizerMetalPipelineHub.shared?.renderThumbnail(
            preset: preset,
            palette: palette,
            accentColors: accentColors,
            usePresetSignature: usePresetSignature
        ) {
            Image(uiImage: thumb)
                .resizable()
                .scaledToFill()
                .clipped()
                .background(colors.bgBot)
        } else {
            Canvas { context, size in
                guard size.width > 4, size.height > 4 else { return }
                AudioVisualizerRenderer.render(
                    preset: preset,
                    context: &context,
                    size: size,
                    state: previewState,
                    colors: colors,
                    allowGlow: true,
                    drawBackdropBase: true
                )
            }
            .background(colors.bgBot)
        }
    }
}

// MARK: - 24 Distinct High-Craft Metal-Bloomed SwiftUI Canvas Visualizers

private enum AudioVisualizerRenderer {

    static func render(
        preset: AudioVisualizerPreset,
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool,
        drawBackdropBase: Bool = true
    ) {
        if drawBackdropBase {
            drawOLEDBase(context: &context, size: size, state: state, colors: colors)
        }

        switch preset {
        case .audioTunnel:
            drawAudioTunnel(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .prismBars:
            drawPrismBars(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .mirrorHorizon:
            drawMirrorHorizon(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .neonSkyline:
            drawNeonSkyline(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .liquidEQ:
            drawLiquidEQ(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .floatingCapsules:
            drawFloatingCapsules(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .solarHalo:
            drawSolarHalo(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .laserOscilloscope:
            drawLaserOscilloscope(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .lissajousCurve:
            drawLissajousCurve(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .dnaHelix:
            drawDNAHelix(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .auroraRibbon:
            drawAuroraRibbon(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .pulseRings:
            drawPulseRings(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .nebulaParticles:
            drawNebulaParticles(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .matrixLED:
            drawMatrixLED(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .vinylSpectrum:
            drawVinylSpectrum(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .duneWaves:
            drawDuneWaves(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .crystalShards:
            drawCrystalShards(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .bassFireworks:
            drawBassFireworks(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .sonarRadar:
            drawSonarRadar(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .cyberColumns:
            drawCyberColumns(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .harmonicSilk:
            drawHarmonicSilk(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .blackHole:
            drawBlackHole(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .orbitRings:
            drawOrbitRings(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .classicVU:
            drawClassicVU(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        case .paperCut:
            drawPaperCut(context: &context, size: size, state: state, colors: colors, allowGlow: allowGlow)
        }

        // Clean, restrained OLED optical framing vignette when rendering standalone without GPU atmosphere vignette
        if drawBackdropBase && preset != .classicVU && preset != .matrixLED && preset != .paperCut {
            drawSpatialCohesionForeground(
                context: &context,
                size: size,
                state: state,
                colors: colors,
                allowGlow: allowGlow
            )
        }
    }

    // MARK: - Optical Bloom, Periodic Sampling & Spline Primitives

    private static func drawOLEDBase(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let rect = CGRect(origin: .zero, size: size)
        // Preset-calibrated 3-stop OLED atmospheric canvas (used on thumbnails & low-power fallback)
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    colors.bgTop,
                    colors.bgMid,
                    colors.bgBot
                ]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // Rich atmospheric light pool centered behind the visualizer subject
        let maxR = min(w, h) * (0.72 + state.bassEnergy * 0.12)
        let glowAlpha = 0.13 + state.overallEnergy * 0.10 + state.beatFlash * 0.05
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [
                        colors.glowA.opacity(glowAlpha),
                        colors.glowB.opacity(glowAlpha * 0.42),
                        Color.clear
                    ]),
                    center: CGPoint(x: w * 0.5, y: h * 0.52),
                    startRadius: 4,
                    endRadius: CGFloat(maxR)
                )
            )
        }
    }

    /// Restrained optical vignette framing the focal center without obscuring OLED contrast.
    private static func drawSpatialCohesionForeground(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let minDim = min(w, h)
        guard minDim >= 140 else { return }
        let rect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [
                    Color.clear,
                    Color.clear,
                    Color.black.opacity(0.32)
                ]),
                center: CGPoint(x: w * 0.5, y: h * 0.5),
                startRadius: CGFloat(minDim * 0.34),
                endRadius: CGFloat(hypot(w, h) * 0.58)
            )
        )
    }

    /// Seamless periodic mirrored FFT sampler: guarantees C1 continuity at 0° == 360° (eliminates circular wrap notches).
    private static func periodicSample(_ bins: [Float], u: Double) -> Double {
        let count = bins.count
        guard count > 2 else { return 0.1 }
        let wrapped = ((u.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let tri = wrapped <= 0.5 ? (wrapped * 2.0) : ((1.0 - wrapped) * 2.0)
        // Map lower 78% of bins (where rich musical energy lives) smoothly across the full perimeter
        let pos = tri * Double(count - 1) * 0.78
        let idx = min(count - 1, max(0, Int(pos)))
        let prev = max(0, idx - 1)
        let next = min(count - 1, idx + 1)
        let next2 = min(count - 1, idx + 2)
        let frac = pos - Double(idx)
        let mu = (1.0 - cos(frac * .pi)) * 0.5
        let s0 = Double(bins[prev]) * 0.22 + Double(bins[idx]) * 0.56 + Double(bins[next]) * 0.22
        let s1 = Double(bins[idx]) * 0.22 + Double(bins[next]) * 0.56 + Double(bins[next2]) * 0.22
        return s0 * (1.0 - mu) + s1 * mu
    }

    /// Smooth C1 closed quadratic spline through points — zero angular corners.
    private static func smoothClosedPath(points: [CGPoint]) -> Path {
        var path = Path()
        let n = points.count
        guard n >= 3 else { return path }
        let startMid = CGPoint(
            x: (points[n - 1].x + points[0].x) * 0.5,
            y: (points[n - 1].y + points[0].y) * 0.5
        )
        path.move(to: startMid)
        for i in 0..<n {
            let curr = points[i]
            let next = points[(i + 1) % n]
            let mid = CGPoint(x: (curr.x + next.x) * 0.5, y: (curr.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: curr)
        }
        path.closeSubpath()
        return path
    }

    /// Smooth C1 open quadratic spline through points.
    private static func smoothOpenPath(points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 2 else {
            if let last = points.last { path.addLine(to: last) }
            return path
        }
        for i in 1..<(points.count - 1) {
            let curr = points[i]
            let next = points[i + 1]
            let mid = CGPoint(x: (curr.x + next.x) * 0.5, y: (curr.y + next.y) * 0.5)
            path.addQuadCurve(to: mid, control: curr)
        }
        if let last = points.last {
            path.addLine(to: last)
        }
        return path
    }

    /// Single-pass Metal Gaussian additive bloom layer (scales blur radius gracefully for thumbnails vs full screen).
    private static func drawBloomPass(
        context: inout GraphicsContext,
        size: CGSize,
        allowGlow: Bool,
        radius: CGFloat,
        opacity: Double = 0.88,
        draw: (inout GraphicsContext) -> Void
    ) {
        guard allowGlow else { return }
        let minDim = min(size.width, size.height)
        let scaledRadius = max(2.2, radius * min(1.0, minDim / 340.0))
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.opacity = opacity
            layer.addFilter(.blur(radius: scaledRadius))
            draw(&layer)
        }
    }

    /// Dual-stage photographic optical bloom: wide velvety studio scatter + crisp inner electric neon halo.
    private static func drawDualBloomPass(
        context: inout GraphicsContext,
        size: CGSize,
        allowGlow: Bool,
        innerRadius: CGFloat = 8.5,
        outerRadius: CGFloat = 24.0,
        opacity: Double = 0.86,
        draw: (inout GraphicsContext) -> Void
    ) {
        guard allowGlow else { return }
        let minDim = min(size.width, size.height)
        let scale = min(1.0, minDim / 340.0)
        if minDim >= 180 {
            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.opacity = opacity * 0.58
                layer.addFilter(.blur(radius: max(5.0, outerRadius * scale)))
                draw(&layer)
            }
        }
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.opacity = opacity * 0.88
            layer.addFilter(.blur(radius: max(2.0, innerRadius * scale)))
            draw(&layer)
        }
    }

    /// Pure circular photographic incandescent light bloom (zero cartoon X-spikes — ideal for Lissajous, Portal Orb, Mirror Glare).
    private static func drawSoftPhotographicFlare(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        color: Color,
        intensity: Double = 1.0
    ) {
        let clamped = min(max(intensity, 0.0), 1.4)
        let outerR = max(4.0, radius * (3.2 + clamped * 0.7))
        let midR = max(2.0, radius * 1.15)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(ellipseIn: CGRect(x: Double(center.x) - outerR, y: Double(center.y) - outerR, width: outerR * 2, height: outerR * 2)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.95 * min(1.0, clamped)),
                        color.opacity(0.68 * min(1.0, clamped)),
                        color.opacity(0.22 * min(1.0, clamped)),
                        Color.clear
                    ]),
                    center: center,
                    startRadius: 0.5,
                    endRadius: CGFloat(outerR)
                )
            )
            layer.fill(
                Path(ellipseIn: CGRect(x: Double(center.x) - midR, y: Double(center.y) - midR, width: midR * 2, height: midR * 2)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(min(1.0, 0.98 * clamped)),
                        Color.white.opacity(0.55 * min(1.0, clamped)),
                        Color.clear
                    ]),
                    center: center,
                    startRadius: 0.2,
                    endRadius: CGFloat(midR)
                )
            )
        }
    }

    /// Incandescent plasma stroke: rich color halo + white-hot inner optical core filament.
    private static func strokeNeon(
        context: inout GraphicsContext,
        path: Path,
        color: Color,
        lineWidth: CGFloat,
        allowGlow: Bool,
        whiteCore: Double = 0.78
    ) {
        if allowGlow {
            context.stroke(
                path,
                with: .color(color.opacity(0.28)),
                style: StrokeStyle(lineWidth: lineWidth * 3.0, lineCap: .round, lineJoin: .round)
            )
        }
        context.stroke(
            path,
            with: .color(color.opacity(0.92)),
            style: StrokeStyle(lineWidth: lineWidth * 1.32, lineCap: .round, lineJoin: .round)
        )
        if whiteCore > 0.01 {
            context.stroke(
                path,
                with: .color(Color.white.opacity(whiteCore)),
                style: StrokeStyle(lineWidth: max(0.75, lineWidth * 0.44), lineCap: .round, lineJoin: .round)
            )
        }
    }

    /// 4-point optical star flare + radial plasma halo for singularities, Lissajous nodes, and crests.
    private static func drawOpticalFlare(
        context: inout GraphicsContext,
        center: CGPoint,
        radius: Double,
        color: Color,
        intensity: Double = 1.0
    ) {
        let clamped = min(max(intensity, 0.0), 1.4)
        let glowR = radius * (2.6 + clamped * 0.8)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            let outerRect = CGRect(x: Double(center.x) - glowR, y: Double(center.y) - glowR, width: glowR * 2, height: glowR * 2)
            layer.fill(
                Path(ellipseIn: outerRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.95 * min(1.0, clamped)),
                        color.opacity(0.72 * min(1.0, clamped)),
                        color.opacity(0.18 * min(1.0, clamped)),
                        Color.clear
                    ]),
                    center: center,
                    startRadius: 0.5,
                    endRadius: CGFloat(glowR)
                )
            )
            // Crisp anamorphic 4-point diffraction spikes
            let spikeH = radius * (2.9 + clamped * 0.9)
            let spikeV = radius * (1.85 + clamped * 0.5)
            var hSpike = Path()
            hSpike.move(to: CGPoint(x: Double(center.x) - spikeH, y: Double(center.y)))
            hSpike.addLine(to: CGPoint(x: Double(center.x) + spikeH, y: Double(center.y)))
            var vSpike = Path()
            vSpike.move(to: CGPoint(x: Double(center.x), y: Double(center.y) - spikeV))
            vSpike.addLine(to: CGPoint(x: Double(center.x), y: Double(center.y) + spikeV))
            layer.stroke(
                hSpike,
                with: .linearGradient(
                    Gradient(colors: [Color.clear, color.opacity(0.7), Color.white.opacity(0.95), color.opacity(0.7), Color.clear]),
                    startPoint: CGPoint(x: Double(center.x) - spikeH, y: Double(center.y)),
                    endPoint: CGPoint(x: Double(center.x) + spikeH, y: Double(center.y))
                ),
                style: StrokeStyle(lineWidth: CGFloat(max(1.0, radius * 0.34)), lineCap: .round)
            )
            layer.stroke(
                vSpike,
                with: .linearGradient(
                    Gradient(colors: [Color.clear, color.opacity(0.65), Color.white.opacity(0.9), color.opacity(0.65), Color.clear]),
                    startPoint: CGPoint(x: Double(center.x), y: Double(center.y) - spikeV),
                    endPoint: CGPoint(x: Double(center.x), y: Double(center.y) + spikeV)
                ),
                style: StrokeStyle(lineWidth: CGFloat(max(0.85, radius * 0.26)), lineCap: .round)
            )
        }
    }

    /// Deterministic twinkling deep-space starfield for atmospheric cosmic presets.
    private static func drawDeepSpaceStars(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        count: Int,
        maxYFraction: Double = 1.0
    ) {
        let w = Double(size.width)
        let h = Double(size.height) * maxYFraction
        for i in 0..<count {
            let fi = Double(i)
            let hx = (sin(fi * 127.1 + 311.7) * 43758.5453)
            let hy = (sin(fi * 269.5 + 183.3) * 43758.5453)
            let ux = hx - floor(hx)
            let uy = hy - floor(hy)
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(state.phase * (1.2 + Double(i % 5) * 0.35) + fi * 2.1))
            let r = 0.65 + Double(i % 4) * 0.42
            let px = ux * w
            let py = uy * h
            let tint: Color = i % 7 == 0 ? colors.primary : (i % 11 == 0 ? colors.highlight : .white)
            context.fill(
                Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                with: .color(tint.opacity(twinkle * 0.72))
            )
        }
    }

    /// Floating rising luminous bokeh embers reacting gently to bass & treble energy.
    private static func drawFloatingEmbers(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        count: Int,
        originYFraction: Double = 0.55
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for i in 0..<count {
                let fi = Double(i)
                let seedX = (sin(fi * 91.7 + 14.3) * 43758.5453)
                let baseU = seedX - floor(seedX)
                let rise = (state.phase * (0.09 + Double(i % 5) * 0.025) + fi * 0.173).truncatingRemainder(dividingBy: 1.0)
                let sway = sin(state.phase * 1.1 + fi * 1.7) * 16.0
                let px = w * (0.05 + baseU * 0.90) + sway
                let py = h * originYFraction - rise * h * (originYFraction * 0.92)
                let alpha = sin(rise * .pi) * (0.38 + state.trebleEnergy * 0.52)
                let r = 1.4 + Double(i % 4) * 0.95 + state.bassEnergy * 1.4
                let tint = colors.warmSpectrumColor(at: baseU)
                let rect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                layer.fill(Path(ellipseIn: rect), with: .color(tint.opacity(alpha * 0.55)))
                let core = CGRect(x: px - r * 0.45, y: py - r * 0.45, width: r * 0.9, height: r * 0.9)
                layer.fill(Path(ellipseIn: core), with: .color(Color.white.opacity(alpha * 0.85)))
            }
        }
    }

    // 1. Đường hầm âm thanh — 18-ring chromatic octagonal wireframe tunnel + 8 vertex spiderweb rails + blazing central portal orb
    private static func drawAudioTunnel(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let minDim = min(Double(size.width), Double(size.height))
        let maxR = hypot(cx, cy) * 1.12
        let ringCount = 18
        let sides = 8
        let scroll = (state.phase * 0.58).truncatingRemainder(dividingBy: 1.0)

        struct RingSpec {
            let path: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
            let norm: Double
        }
        var rings: [RingSpec] = []
        rings.reserveCapacity(ringCount)
        var railPoints: [[CGPoint]] = Array(repeating: [], count: sides)

        for rIdx in 0..<ringCount {
            let norm = (Double(rIdx) + scroll) / Double(ringCount)
            let persp = pow(norm, 2.38)
            let energy = periodicSample(state.bins, u: Double(rIdx) / Double(ringCount))
            let radius = maxR * (0.045 + persp * (0.98 + state.bassEnergy * 0.14))
            let twist = state.phase * 0.20 + (1.0 - norm) * (1.28 + state.midEnergy * 0.42)

            var poly = Path()
            for s in 0...sides {
                let idx = s % sides
                let u = Double(idx) / Double(sides)
                let binBoost = periodicSample(state.bins, u: u + Double(rIdx) * 0.04)
                let angle = u * .pi * 2.0 + twist
                let wobble = 1.0 + binBoost * 0.065 * norm
                let pt = CGPoint(x: cx + cos(angle) * radius * wobble, y: cy + sin(angle) * radius * wobble)
                if s < sides { railPoints[idx].append(pt) }
                if s == 0 { poly.move(to: pt) } else { poly.addLine(to: pt) }
            }
            poly.closeSubpath()

            // Depth-coded 5-stop chromatic progression: orchid inside -> electric cyan -> cobalt -> violet -> hot magenta -> coral outside
            let ringColor: Color
            if norm < 0.24 {
                let t = norm / 0.24
                ringColor = ResolvedVisualizerColors.lerp(colors.stop1.opacity(0.85), colors.stop4, t: t)
            } else {
                let t = (norm - 0.24) / 0.76
                ringColor = colors.spectrum5(at: 1.0 - t)
            }
            let alpha = min(1.0, 0.28 + pow(norm, 0.58) * 0.72)
            let lw = CGFloat(0.85 + norm * (2.05 + energy * 0.85))
            rings.append(RingSpec(path: poly, color: ringColor, alpha: alpha, lw: lw, norm: norm))
        }

        // Crisp continuous spiderweb vertex rails threading all 8 octagon corners into the vanishing point
        var railPaths: [(Path, Color)] = []
        for s in 0..<sides {
            var rail = Path()
            for (pIdx, pt) in railPoints[s].enumerated() {
                if pIdx == 0 { rail.move(to: pt) } else { rail.addLine(to: pt) }
            }
            let col = colors.spectrum5(at: Double(s) / Double(sides))
            railPaths.append((rail, col))
        }

        // Luminous velvety portal orb suspended in the tunnel's center vanishing point
        let orbR = minDim * (0.165 + state.bassEnergy * 0.036 + state.beatFlash * 0.020)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(ellipseIn: CGRect(x: cx - orbR * 1.45, y: cy - orbR * 1.45, width: orbR * 2.9, height: orbR * 2.9)),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.96),
                        colors.highlight.opacity(0.76),
                        colors.stop2.opacity(0.46),
                        colors.stop3.opacity(0.16),
                        Color.clear
                    ]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: 1,
                    endRadius: CGFloat(orbR * 1.45)
                )
            )
        }
        drawSoftPhotographicFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: orbR * 0.34,
            color: colors.stop2,
            intensity: 0.95 + state.bassEnergy * 0.25
        )

        // Dual-stage optical bloom (wide velvety scatter + crisp electric inner neon halo)
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 8.5, outerRadius: 22.0, opacity: 0.84) { layer in
            for (rail, col) in railPaths {
                layer.stroke(rail, with: .color(col.opacity(0.38)), lineWidth: 1.8)
            }
            for ring in rings {
                layer.stroke(
                    ring.path,
                    with: .color(ring.color.opacity(ring.alpha * 0.90)),
                    style: StrokeStyle(lineWidth: ring.lw * 2.1, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Razor-crisp polygon edges + hairline vertex spiderweb rails + subtle Meine hyperspace dust
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (rail, col) in railPaths {
                layer.stroke(rail, with: .color(col.opacity(0.44)), lineWidth: 0.9)
            }
            for ring in rings {
                layer.stroke(
                    ring.path,
                    with: .color(ring.color.opacity(ring.alpha)),
                    style: StrokeStyle(lineWidth: ring.lw, lineCap: .round, lineJoin: .round)
                )
                layer.stroke(
                    ring.path,
                    with: .color(Color.white.opacity(ring.alpha * 0.45)),
                    style: StrokeStyle(lineWidth: max(0.5, ring.lw * 0.30), lineCap: .round, lineJoin: .round)
                )
            }
            // Delicate Meine hyperspace micro-dust streaming down the 8 corner rails on treble energy
            for s in 0..<sides {
                let pts = railPoints[s]
                guard pts.count >= 4 else { continue }
                let streamPos = (state.phase * 0.85 + Double(s) * 0.37).truncatingRemainder(dividingBy: 1.0)
                let idx = min(pts.count - 1, max(1, Int(streamPos * Double(pts.count - 1))))
                let pt = pts[idx]
                let dr = 1.1 + streamPos * 1.8 + state.trebleEnergy * 1.1
                let dustAlpha = sin(streamPos * .pi) * (0.45 + state.trebleEnergy * 0.45)
                layer.fill(
                    Path(ellipseIn: CGRect(x: Double(pt.x) - dr, y: Double(pt.y) - dr, width: dr * 2, height: dr * 2)),
                    with: .color(Color.white.opacity(dustAlpha))
                )
            }
        }
    }

    // 2. Thanh lăng trụ — 36 luminous translucent glass spectrum bars + hovering peak capsules + crisp mirror reflection & 3D cyan floor grid
    private static func drawPrismBars(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.635
        let barCount = 36
        let padX = w * 0.036
        let usableW = w - padX * 2
        let step = usableW / Double(barCount)
        let barW = max(3.0, min(6.2, step * 0.58))
        let maxBarH = h * 0.27

        // Crisp 3D perspective cyan-teal floor grid receding cleanly into abyssal depth
        var grid = Path()
        let scrollOffset = (state.phase * 0.34).truncatingRemainder(dividingBy: 1.0)
        for row in 0..<9 {
            let t = (Double(row) + scrollOffset) / 9.0
            let y = horizonY + pow(t, 1.92) * (h - horizonY)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        let vpX = w * 0.5
        for col in -9...9 {
            let xTop = vpX + Double(col) * (w * 0.056)
            let xBot = vpX + Double(col) * (w * 0.172)
            grid.move(to: CGPoint(x: xTop, y: horizonY))
            grid.addLine(to: CGPoint(x: xBot, y: h))
        }
        context.stroke(
            grid,
            with: .linearGradient(
                Gradient(colors: [colors.stop1.opacity(0.42), colors.stop2.opacity(0.18), Color.clear]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            ),
            lineWidth: 0.78
        )

        struct BarSpec {
            let rect: CGRect
            let path: Path
            let capRect: CGRect
            let reflRect: CGRect
            let col: Color
            let tintTop: Color
            let val: Double
            let peakVal: Double
        }
        var bars: [BarSpec] = []
        bars.reserveCapacity(barCount)

        for i in 0..<barCount {
            let u = Double(i) / Double(barCount - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.86))
            let val = Double(state.bins[binIdx])
            let peakVal = Double(state.peaks[binIdx])
            let bh = max(5.5, val * maxBarH)
            let x = padX + Double(i) * step + (step - barW) * 0.5
            let barRect = CGRect(x: x, y: horizonY - bh, width: barW, height: bh)
            let rounded = Path(roundedRect: barRect, cornerRadius: CGFloat(barW * 0.45))
            let peakY = horizonY - max(5.5, peakVal * maxBarH) - 5.8
            let capRect = CGRect(x: x, y: peakY, width: barW, height: 2.8)
            let reflH = bh * 0.50
            let reflRect = CGRect(x: x, y: horizonY + 2.2, width: barW, height: reflH)
            let col = colors.spectrum5(at: u)
            let tintTop = ResolvedVisualizerColors.lerp(Color.white, col, t: 0.34)
            bars.append(BarSpec(rect: barRect, path: rounded, capRect: capRect, reflRect: reflRect, col: col, tintTop: tintTop, val: val, peakVal: peakVal))
        }

        // Dual-stage optical bloom behind translucent glass bars, floating peak capsules, and horizon line
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 9.0, outerRadius: 24.0, opacity: 0.84) { layer in
            for b in bars {
                layer.fill(b.path, with: .color(b.col.opacity(0.62 + b.val * 0.32)))
                layer.fill(Path(roundedRect: b.capRect, cornerRadius: 1.4), with: .color(b.col.opacity(0.95)))
            }
            var seam = Path()
            seam.move(to: CGPoint(x: 0, y: horizonY))
            seam.addLine(to: CGPoint(x: w, y: horizonY))
            layer.stroke(seam, with: .color(colors.highlight.opacity(0.85)), lineWidth: 3.4)
        }

        // Clean fading vertical mirror reflections below the horizon line
        for b in bars {
            let reflPath = Path(roundedRect: b.reflRect, cornerRadius: CGFloat(barW * 0.32))
            context.fill(
                reflPath,
                with: .linearGradient(
                    Gradient(colors: [b.col.opacity(0.36), b.col.opacity(0.11), Color.clear]),
                    startPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.minY),
                    endPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.maxY)
                )
            )
        }

        // Crisp translucent jewel glass bars + vertical white specular inner highlight + hovering neon peak capsule
        for b in bars {
            context.fill(
                b.path,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.96), b.tintTop, b.col.opacity(0.92), b.col.opacity(0.55)]),
                    startPoint: CGPoint(x: b.rect.midX, y: b.rect.minY),
                    endPoint: CGPoint(x: b.rect.midX, y: b.rect.maxY)
                )
            )
            let innerW = max(1.0, barW * 0.28)
            let innerRect = CGRect(x: b.rect.midX - innerW * 0.5, y: b.rect.minY + 1.4, width: innerW, height: max(2, b.rect.height - 3))
            context.fill(
                Path(roundedRect: innerRect, cornerRadius: CGFloat(innerW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.82), Color.white.opacity(0.10)]),
                    startPoint: CGPoint(x: innerRect.midX, y: innerRect.minY),
                    endPoint: CGPoint(x: innerRect.midX, y: innerRect.maxY)
                )
            )
            // Hovering luminous peak-hold capsule
            context.fill(
                Path(roundedRect: b.capRect, cornerRadius: 1.4),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.98), b.tintTop]),
                    startPoint: CGPoint(x: b.capRect.midX, y: b.capRect.minY),
                    endPoint: CGPoint(x: b.capRect.midX, y: b.capRect.maxY)
                )
            )
            // Delicate Meine spark lifting off energized peaks
            if b.val > 0.72 {
                let sparkLift = 10.0 + (state.phase * 28.0 + Double(b.rect.minX)).truncatingRemainder(dividingBy: 18.0)
                let sy = Double(b.capRect.minY) - sparkLift
                let sr = 1.2 + (b.val - 0.72) * 3.5
                context.fill(
                    Path(ellipseIn: CGRect(x: Double(b.rect.midX) - sr, y: sy - sr, width: sr * 2, height: sr * 2)),
                    with: .color(Color.white.opacity(0.75 * (1.0 - sparkLift / 30.0)))
                )
            }
        }

        // Razor incandescent horizon seam
        var horizonBeam = Path()
        horizonBeam.move(to: CGPoint(x: 0, y: horizonY))
        horizonBeam.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(
            horizonBeam,
            with: .linearGradient(
                Gradient(colors: [colors.stop0.opacity(0.45), colors.stop1.opacity(0.85), Color.white.opacity(0.96), colors.stop3.opacity(0.85), colors.stop4.opacity(0.45)]),
                startPoint: CGPoint(x: 0, y: horizonY),
                endPoint: CGPoint(x: w, y: horizonY)
            ),
            lineWidth: 1.45
        )
    }

    // 3. Chân trời gương — 45-bar symmetric center-peaking glass prism + blazing white central horizon glare + segmented glass reflections + golden bokeh dust
    private static func drawMirrorHorizon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w * 0.5
        let horizonY = h * 0.515
        let barCount = 45
        let centerIdx = barCount / 2
        let padX = w * 0.038
        let usableW = w - padX * 2
        let step = usableW / Double(barCount)
        let barW = max(2.6, min(5.4, step * 0.56))
        let maxBarH = h * 0.215

        // Delicate floating golden & mint bokeh specks drifting in the warm dark void above the spectrum
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for i in 0..<26 {
                let fi = Double(i)
                let seedX = (sin(fi * 73.1 + 19.7) * 43758.5453)
                let u = seedX - floor(seedX)
                let rise = (state.phase * (0.055 + Double(i % 4) * 0.018) + fi * 0.19).truncatingRemainder(dividingBy: 1.0)
                let dist = abs(u - 0.5) * 2.0
                let px = w * (0.08 + u * 0.84) + sin(state.phase * 0.9 + fi * 1.4) * 10.0
                let py = horizonY - 12.0 - rise * (h * 0.26)
                let alpha = sin(rise * .pi) * (0.34 + state.trebleEnergy * 0.42)
                let r = 1.2 + Double(i % 4) * 0.72
                let col = colors.spectrum5(at: dist)
                layer.fill(
                    Path(ellipseIn: CGRect(x: px - r * 1.8, y: py - r * 1.8, width: r * 3.6, height: r * 3.6)),
                    with: .color(col.opacity(alpha * 0.48))
                )
                layer.fill(
                    Path(ellipseIn: CGRect(x: px - r * 0.55, y: py - r * 0.55, width: r * 1.1, height: r * 1.1)),
                    with: .color(Color.white.opacity(alpha * 0.85))
                )
            }
        }

        struct MirrorBar {
            let rect: CGRect
            let path: Path
            let reflRect: CGRect
            let col: Color
            let midCol: Color
            let val: Double
            let dist: Double
        }
        var bars: [MirrorBar] = []
        bars.reserveCapacity(barCount)

        for i in 0..<barCount {
            let offset = abs(i - centerIdx)
            let dist = Double(offset) / Double(centerIdx) // 0 at center -> 1 at outer margins
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(dist * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.78))
            let rawVal = Double(state.bins[binIdx])
            // Natural symmetric cathedral envelope: tall sculptural center peaks tapering into twinkling sky-blue edge beads
            let arch = pow(max(0.08, 1.0 - dist * 0.74), 1.22)
            let sideTwist = i < centerIdx ? 1.0 : (0.94 + 0.08 * sin(state.phase * 2.2 + dist * 9.0))
            let effective = dist > 0.86 ? (0.05 + rawVal * 0.14) : (rawVal * arch * sideTwist)
            let bh = max(barW * 1.25, effective * maxBarH)
            let x = padX + Double(i) * step + (step - barW) * 0.5
            let barRect = CGRect(x: x, y: horizonY - bh, width: barW, height: bh)
            let rounded = Path(roundedRect: barRect, cornerRadius: CGFloat(barW * 0.5))
            let reflH = bh * 0.78
            let reflRect = CGRect(x: x, y: horizonY + 3.0, width: barW, height: reflH)
            let col = colors.spectrum5(at: dist)
            let midCol = ResolvedVisualizerColors.lerp(Color.white, col, t: 0.45)
            bars.append(MirrorBar(rect: barRect, path: rounded, reflRect: reflRect, col: col, midCol: midCol, val: effective, dist: dist))
        }

        // Wide warm dual-stage photographic bloom wrapping the symmetric prism
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 9.5, outerRadius: 28.0, opacity: 0.88) { layer in
            for b in bars {
                layer.fill(b.path, with: .color(b.col.opacity(0.68 + b.val * 0.30)))
            }
            var hBeam = Path()
            hBeam.move(to: CGPoint(x: padX, y: horizonY))
            hBeam.addLine(to: CGPoint(x: w - padX, y: horizonY))
            layer.stroke(hBeam, with: .color(colors.highlight.opacity(0.95)), lineWidth: 4.5)
        }

        // Segmented dark-glass mirror reflections below the horizon (subtle horizontal glass-slat gaps like IMG_5548)
        context.drawLayer { layer in
            for b in bars {
                let reflPath = Path(roundedRect: b.reflRect, cornerRadius: CGFloat(barW * 0.38))
                layer.fill(
                    reflPath,
                    with: .linearGradient(
                        Gradient(colors: [b.col.opacity(0.46), b.col.opacity(0.18), b.col.opacity(0.04), Color.clear]),
                        startPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.minY),
                        endPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.maxY)
                    )
                )
            }
            // Carve crisp architectural glass reflection gaps horizontally across the mirrored spectrum
            let gapBands: [(Double, Double)] = [(14.0, 2.2), (34.0, 2.8), (60.0, 3.2), (92.0, 3.6)]
            for (dy, bandH) in gapBands {
                let gy = horizonY + dy
                if gy < h {
                    layer.fill(
                        Path(CGRect(x: 0, y: gy, width: w, height: bandH)),
                        with: .color(colors.bgBot.opacity(0.58))
                    )
                }
            }
        }

        // Incandescent white-tipped upper prism bars + soft center specular highlights
        for b in bars {
            context.fill(
                b.path,
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.98),
                        b.midCol,
                        b.col.opacity(0.95),
                        b.col.opacity(0.72)
                    ]),
                    startPoint: CGPoint(x: b.rect.midX, y: b.rect.minY),
                    endPoint: CGPoint(x: b.rect.midX, y: b.rect.maxY)
                )
            )
            // Inner vertical incandescent filament on taller center-mid bars
            if b.rect.height > barW * 2.2 {
                let coreW = max(1.0, barW * 0.30)
                let coreRect = CGRect(x: b.rect.midX - coreW * 0.5, y: b.rect.minY + 1.5, width: coreW, height: b.rect.height * 0.65)
                context.fill(
                    Path(roundedRect: coreRect, cornerRadius: CGFloat(coreW * 0.5)),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.88), Color.white.opacity(0.06)]),
                        startPoint: CGPoint(x: coreRect.midX, y: coreRect.minY),
                        endPoint: CGPoint(x: coreRect.midX, y: coreRect.maxY)
                    )
                )
            }
        }

        // Razor golden-to-cyan horizon mirror seam + iconic blazing pure-white central specular glare hotspot
        var horizonBeam = Path()
        horizonBeam.move(to: CGPoint(x: padX * 0.5, y: horizonY))
        horizonBeam.addLine(to: CGPoint(x: w - padX * 0.5, y: horizonY))
        context.stroke(
            horizonBeam,
            with: .linearGradient(
                Gradient(colors: [
                    colors.stop4.opacity(0.45),
                    colors.stop2.opacity(0.85),
                    Color.white.opacity(0.98),
                    colors.stop2.opacity(0.85),
                    colors.stop4.opacity(0.45)
                ]),
                startPoint: CGPoint(x: padX * 0.5, y: horizonY),
                endPoint: CGPoint(x: w - padX * 0.5, y: horizonY)
            ),
            lineWidth: 1.5
        )

        // Blazing horizontal anamorphic specular glare centered right on the horizon seam
        let glareW = w * (0.28 + state.bassEnergy * 0.14 + state.beatFlash * 0.08)
        let glareH = 9.0 + state.bassEnergy * 5.0
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(ellipseIn: CGRect(x: cx - glareW * 0.5, y: horizonY - glareH * 0.5, width: glareW, height: glareH)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.98), colors.stop1.opacity(0.65), colors.stop0.opacity(0.18), Color.clear]),
                    center: CGPoint(x: cx, y: horizonY),
                    startRadius: 1,
                    endRadius: CGFloat(glareW * 0.5)
                )
            )
            let tightW = glareW * 0.24
            layer.fill(
                Path(ellipseIn: CGRect(x: cx - tightW * 0.5, y: horizonY - 2.6, width: tightW, height: 5.2)),
                with: .color(Color.white.opacity(0.96))
            )
        }
    }

    // 4. Đường chân trời neon — Royal plum starry sky + far indigo skyline + translucent pearl moon behind 13 magenta skyscrapers + venetian-blind water reflections
    private static func drawNeonSkyline(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.642
        let sunR = min(w, h) * (0.245 + state.bassEnergy * 0.016)
        let sunCenter = CGPoint(x: w * 0.5, y: horizonY - sunR * 0.04)

        // Translucent plum sky veil allowing GPU twilight atmosphere to breathe smoothly behind stars
        let skyRect = CGRect(x: 0, y: 0, width: w, height: horizonY)
        context.fill(
            Path(skyRect),
            with: .linearGradient(
                Gradient(colors: [colors.bgTop.opacity(0.55), colors.bgMid.opacity(0.48), colors.stop0.opacity(0.10)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: horizonY)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 52, maxYFraction: 0.56)

        // Mid-ground unstroked dark indigo-slate skyline silhouettes for rich architectural 3D depth
        let farProfile: [Double] = [0.13, 0.27, 0.21, 0.16, 0.23, 0.14, 0.19, 0.22, 0.15, 0.11, 0.24, 0.17, 0.22, 0.14]
        let farStep = w / Double(farProfile.count)
        for i in 0..<farProfile.count {
            let u = Double(i) / Double(farProfile.count - 1)
            let farEnergy = periodicSample(state.bins, u: u + 0.22)
            let farH = h * (farProfile[i] + farEnergy * 0.032)
            let farRect = CGRect(x: Double(i) * farStep - 1.0, y: horizonY - farH, width: farStep + 2.0, height: farH)
            context.fill(Path(farRect), with: .color(Color(hex: "#1B2246").opacity(0.58)))
        }

        // Translucent glowing pearl-lavender moon suspended behind the center skyscrapers
        let sunRect = CGRect(x: Double(sunCenter.x) - sunR, y: Double(sunCenter.y) - sunR, width: sunR * 2, height: sunR * 2)
        context.drawLayer { layer in
            layer.clip(to: Path(skyRect))
            layer.fill(
                Path(ellipseIn: sunRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.86),
                        colors.stop4.opacity(0.56),
                        colors.stop1.opacity(0.24),
                        Color.clear
                    ]),
                    center: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) - sunR * 0.35)),
                    startRadius: 2,
                    endRadius: CGFloat(sunR * 1.18)
                )
            )
        }

        // Reflective twilight water plane below horizon
        let waterRect = CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)
        context.fill(
            Path(waterRect),
            with: .linearGradient(
                Gradient(colors: [colors.bgMid.opacity(0.72), colors.bgBot.opacity(0.88)]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // 13 architecturally proportioned foreground skyscrapers (authentic varied silhouette like IMG_5550)
        let buildingProfile: [(relW: Double, baseH: Double, hasAntenna: Bool)] = [
            (0.82, 0.115, false),
            (0.92, 0.245, true),
            (1.10, 0.125, false),
            (0.96, 0.195, false),
            (1.22, 0.130, false),
            (0.86, 0.185, false),
            (1.08, 0.165, false),
            (0.74, 0.105, false),
            (0.88, 0.180, true),
            (1.16, 0.095, false),
            (0.86, 0.140, true),
            (0.92, 0.118, false),
            (1.02, 0.168, true)
        ]
        let totalRelW = buildingProfile.reduce(0.0) { $0 + $1.relW }
        struct BuildingSpec {
            let rect: CGRect
            let outline: Color
            let energy: Double
            let index: Int
            let hasAntenna: Bool
            let windows: [(CGRect, Color, Double)]
        }
        var buildings: [BuildingSpec] = []
        buildings.reserveCapacity(buildingProfile.count)
        var cursorX: Double = -4.0
        let spanW = w + 8.0
        for (i, spec) in buildingProfile.enumerated() {
            let u = Double(i) / Double(max(1, buildingProfile.count - 1))
            let energy = periodicSample(state.bins, u: u)
            let slotW = (spec.relW / totalRelW) * spanW
            let gap = max(2.0, slotW * 0.08)
            let bw = max(12.0, slotW - gap)
            let bh = max(28.0, h * (spec.baseH + energy * 0.072))
            let rect = CGRect(x: cursorX + gap * 0.5, y: horizonY - bh, width: bw, height: bh)
            cursorX += slotW

            // Precompute crisp 3x3px alternating cyan & hot-pink lit windows so reflection mirrors them identically!
            var wins: [(CGRect, Color, Double)] = []
            let cols = max(1, min(3, Int(bw / 11.5)))
            let rows = max(2, min(11, Int(bh / 15.0)))
            let winS = 3.0
            let colSpace = (bw - Double(cols) * winS) / Double(cols + 1)
            for r in 0..<rows {
                for c in 0..<cols {
                    let seed = (i * 31 + r * 17 + c * 13) % 10
                    if seed < 4 {
                        let wx = Double(rect.minX) + colSpace + Double(c) * (winS + colSpace)
                        let wy = Double(rect.minY) + 10.0 + Double(r) * 14.0
                        if wy + winS < horizonY - 5.0 {
                            let winCol = seed % 2 == 0 ? colors.stop3 : colors.stop0
                            let winAlpha = 0.58 + energy * 0.40
                            wins.append((CGRect(x: wx, y: wy, width: winS, height: winS), winCol, winAlpha))
                        }
                    }
                }
            }
            buildings.append(BuildingSpec(rect: rect, outline: colors.stop0, energy: energy, index: i, hasAntenna: spec.hasAntenna, windows: wins))
        }

        // Mirrored sliced hot-pink moon + mirrored wireframe towers + mirrored windows, cleanly cut by dark horizontal venetian-blind water bars
        context.drawLayer { layer in
            layer.clip(to: Path(waterRect))
            // Mirrored pink moon disc
            let mirrorMoonRect = CGRect(x: Double(sunCenter.x) - sunR, y: horizonY - sunR * 0.96, width: sunR * 2, height: sunR * 2)
            layer.fill(
                Path(ellipseIn: mirrorMoonRect),
                with: .linearGradient(
                    Gradient(colors: [colors.stop0.opacity(0.68), colors.stop1.opacity(0.32), Color.clear]),
                    startPoint: CGPoint(x: sunCenter.x, y: CGFloat(horizonY)),
                    endPoint: CGPoint(x: sunCenter.x, y: CGFloat(horizonY + sunR * 1.05))
                )
            )
            // Mirrored wireframe towers & windows
            for b in buildings {
                let reflH = b.rect.height * 0.88
                let reflRect = CGRect(x: b.rect.minX, y: horizonY + 1.0, width: b.rect.width, height: reflH)
                layer.stroke(
                    Path(reflRect),
                    with: .linearGradient(
                        Gradient(colors: [b.outline.opacity(0.46), b.outline.opacity(0.14), Color.clear]),
                        startPoint: CGPoint(x: reflRect.midX, y: reflRect.minY),
                        endPoint: CGPoint(x: reflRect.midX, y: reflRect.maxY)
                    ),
                    lineWidth: 0.95
                )
                for (wRect, wCol, wAlpha) in b.windows {
                    let distAbove = horizonY - Double(wRect.maxY)
                    let my = horizonY + distAbove * 0.88
                    if my < h {
                        let fade = max(0.0, 1.0 - distAbove / max(1.0, b.rect.height))
                        layer.fill(Path(CGRect(x: Double(wRect.minX), y: my, width: wRect.width, height: wRect.height)), with: .color(wCol.opacity(wAlpha * 0.42 * fade)))
                    }
                }
            }
            // Iconic venetian-blind dark horizontal water scanlines slicing moon & tower reflections
            let scanCount = 20
            for s in 0..<scanCount {
                let sf = Double(s) / Double(scanCount)
                let sy = horizonY + 3.5 + pow(sf, 1.24) * (h - horizonY)
                let barH = 1.6 + sf * 3.4
                layer.fill(Path(CGRect(x: 0, y: sy, width: w, height: barH)), with: .color(colors.bgBot.opacity(0.76)))
            }
        }

        // Dual-stage optical bloom on neon magenta skyline outlines + blazing cyan shoreline
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 7.5, outerRadius: 20.0, opacity: 0.78) { layer in
            for b in buildings {
                layer.stroke(Path(b.rect), with: .color(b.outline.opacity(0.84)), lineWidth: 2.0)
            }
            var hBeam = Path()
            hBeam.move(to: CGPoint(x: 0, y: horizonY))
            hBeam.addLine(to: CGPoint(x: w, y: horizonY))
            layer.stroke(hBeam, with: .color(colors.stop3), lineWidth: 3.6)
        }

        // Translucent smoked-glass tower bodies (letting moon softly glow through center towers!) + crisp neon outlines + beacons + windows
        for b in buildings {
            context.fill(
                Path(b.rect),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#0C071A").opacity(0.74), Color(hex: "#05040C").opacity(0.92)]),
                    startPoint: CGPoint(x: b.rect.midX, y: b.rect.minY),
                    endPoint: CGPoint(x: b.rect.midX, y: b.rect.maxY)
                )
            )
            context.stroke(Path(b.rect), with: .color(b.outline.opacity(0.96)), lineWidth: 1.2)

            if b.hasAntenna {
                let ax = Double(b.rect.midX)
                let topY = Double(b.rect.minY)
                let antH = 9.0 + b.energy * 5.0
                var ant = Path()
                ant.move(to: CGPoint(x: ax, y: topY))
                ant.addLine(to: CGPoint(x: ax, y: topY - antH))
                context.stroke(ant, with: .color(b.outline.opacity(0.90)), lineWidth: 1.1)
                let tipPt = CGPoint(x: ax, y: topY - antH)
                context.fill(Path(ellipseIn: CGRect(x: ax - 4.5, y: Double(tipPt.y) - 4.5, width: 9.0, height: 9.0)), with: .color(Color(hex: "#FF4D7A").opacity(0.35)))
                context.fill(Path(ellipseIn: CGRect(x: ax - 2.1, y: Double(tipPt.y) - 2.1, width: 4.2, height: 4.2)), with: .color(Color(hex: "#FF5A8A")))
            }

            for (wRect, wCol, wAlpha) in b.windows {
                context.fill(Path(wRect), with: .color(wCol.opacity(wAlpha)))
            }
        }

        // Electric cyan-white razor shoreline beam
        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: horizonY))
        hLine.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(hLine, with: .color(colors.stop3), lineWidth: 2.0)
        context.stroke(hLine, with: .color(Color.white.opacity(0.90)), lineWidth: 0.85)
    }

    // 5. EQ chất lỏng — 4 silky high-detail neon ocean waves + luminous cerulean-to-indigo submerged liquid body + crest pearls + 32 hollow glass bubbles
    private static func drawLiquidEQ(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let baseY = h * 0.725
        let layerColors: [Color] = [colors.stop0, colors.stop1, colors.stop2, colors.stop3]

        struct WaveSpec {
            let curve: Path
            let filled: Path
            let color: Color
            let points: [CGPoint]
            let idx: Int
        }
        var waves: [WaveSpec] = []
        let pointsCount = 44
        for layer in 0..<4 {
            var pts: [CGPoint] = []
            pts.reserveCapacity(pointsCount)
            let phaseShift = Double(layer) * 1.42
            let ampScale = h * (0.23 - Double(layer) * 0.015)
            let yOff = Double(layer) * 11.0

            for i in 0..<pointsCount {
                let u = Double(i) / Double(pointsCount - 1)
                // Graceful ocean-mountain arch peaking naturally toward the center like IMG_5551
                let centerArch = 0.24 + 0.76 * pow(sin(u * .pi), 1.12)
                let val = periodicSample(state.bins, u: abs(u - 0.5) * 1.65 + Double(layer) * 0.07)
                let fineWave = sin(u * .pi * (11.5 + Double(layer) * 2.2) + state.phase * (1.85 + Double(layer) * 0.32) + phaseShift) * 0.22
                let midSwell = cos(u * .pi * 5.2 - state.phase * 1.1 + phaseShift) * 0.16
                let amp = max(0.03, (val * 0.84 + 0.12 + fineWave + midSwell)) * ampScale * centerArch
                pts.append(CGPoint(x: u * w, y: baseY + yOff - amp))
            }
            let curve = smoothOpenPath(points: pts)
            var filled = curve
            filled.addLine(to: CGPoint(x: w, y: h))
            filled.addLine(to: CGPoint(x: 0, y: h))
            filled.closeSubpath()
            waves.append(WaveSpec(curve: curve, filled: filled, color: layerColors[layer], points: pts, idx: layer))
        }

        // Translucent submerged ocean layers: glowing cerulean under hero wave melting into rich royal indigo-violet down to bottom edge
        for wv in waves {
            if wv.idx == 3 {
                context.fill(
                    wv.filled,
                    with: .linearGradient(
                        Gradient(colors: [
                            colors.stop3.opacity(0.46),
                            colors.stop2.opacity(0.42),
                            colors.stop1.opacity(0.38),
                            colors.bgBot.opacity(0.82)
                        ]),
                        startPoint: CGPoint(x: w * 0.5, y: baseY - h * 0.20),
                        endPoint: CGPoint(x: w * 0.5, y: h)
                    )
                )
            } else {
                context.fill(
                    wv.filled,
                    with: .linearGradient(
                        Gradient(colors: [
                            wv.color.opacity(0.24),
                            colors.stop1.opacity(0.14),
                            Color.clear
                        ]),
                        startPoint: CGPoint(x: w * 0.5, y: baseY - h * 0.22),
                        endPoint: CGPoint(x: w * 0.5, y: h * 0.92)
                    )
                )
            }
        }

        // Dual-stage velvety optical bloom along the 4 overlapping ocean splines
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 8.5, outerRadius: 22.0, opacity: 0.88) { layer in
            for wv in waves {
                layer.stroke(
                    wv.curve,
                    with: .color(wv.color.opacity(wv.idx == 3 ? 0.98 : 0.82)),
                    style: StrokeStyle(lineWidth: wv.idx == 3 ? 3.8 : 2.3, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Razor-delicate luminous wave filaments
        for wv in waves {
            strokeNeon(
                context: &context,
                path: wv.curve,
                color: wv.color,
                lineWidth: wv.idx == 3 ? 2.1 : 1.35,
                allowGlow: false,
                whiteCore: wv.idx == 3 ? 0.92 : 0.42
            )
        }

        // Pinpoint glowing white pearls sitting cleanly on local wave crests
        for wIdx in [2, 3] {
            let wave = waves[wIdx]
            guard wave.points.count >= 5 else { continue }
            for i in 2..<(wave.points.count - 2) {
                let prev = wave.points[i - 1].y
                let curr = wave.points[i].y
                let next = wave.points[i + 1].y
                if curr < prev && curr <= next && (i % 2 == 0 || wIdx == 3) {
                    let pt = wave.points[i]
                    let pr = (wIdx == 3 ? 2.6 : 1.8) + state.trebleEnergy * 1.1
                    context.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - pr * 2.4, y: Double(pt.y) - pr * 2.4, width: pr * 4.8, height: pr * 4.8)), with: .color(wave.color.opacity(0.38)))
                    context.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - pr, y: Double(pt.y) - pr, width: pr * 2, height: pr * 2)), with: .color(Color.white.opacity(0.96)))
                }
            }
        }

        // 32 crisp hollow 1px glass bubbles with tiny upper-left white specular glints floating throughout the liquid body
        for b in 0..<32 {
            let seed = Double(b)
            let u = ((seed * 0.167 + sin(state.phase * 0.34 + seed) * 0.025) + 1.0).truncatingRemainder(dividingBy: 1.0)
            let rise = (state.phase * (0.065 + Double(b % 5) * 0.018) + seed * 0.29).truncatingRemainder(dividingBy: 1.0)
            let bx = w * (0.03 + u * 0.94)
            let by = h * 0.985 - rise * (h * 0.40)
            let r = 2.0 + Double(b % 5) * 1.05
            let alpha = sin(rise * .pi) * 0.62
            let rect = CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)
            context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha)), lineWidth: 0.85)
            let specR = max(0.7, r * 0.24)
            context.fill(
                Path(ellipseIn: CGRect(x: bx - r * 0.40 - specR, y: by - r * 0.40 - specR, width: specR * 2, height: specR * 2)),
                with: .color(Color.white.opacity(min(1.0, alpha * 1.25)))
            )
        }
    }

    // 6. Viên nang nổi — 28 plump glowing rounded studio pills riding a sweeping S-wave + creamy bloom + gold-to-cyan silk thread + blurred floor shimmer bar
    private static func drawFloatingCapsules(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let count = 28
        let padX = w * 0.055
        let usableW = w - padX * 2
        let step = usableW / Double(count)
        let capW = max(5.0, min(8.8, step * 0.62))
        let midY = h * 0.495

        // Sweeping S-wave spline weaving smoothly through all capsule centers
        var guidePts: [CGPoint] = []
        guidePts.reserveCapacity(45)
        for i in 0...44 {
            let u = Double(i) / 44.0
            let x = padX + u * usableW
            let y = midY - sin(u * .pi * 2.15 + state.phase * 1.15) * h * 0.056
            guidePts.append(CGPoint(x: x, y: y))
        }
        let guideSpline = smoothOpenPath(points: guidePts)

        struct CapsuleSpec {
            let rect: CGRect
            let path: Path
            let color: Color
            let creamTop: Color
            let val: Double
        }
        var capsules: [CapsuleSpec] = []
        capsules.reserveCapacity(count)

        for i in 0..<count {
            let u = Double(i) / Double(count - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.85))
            let val = Double(state.bins[binIdx])
            let x = padX + Double(i) * step + (step - capW) * 0.5
            let crestY = midY - sin(u * .pi * 2.15 + state.phase * 1.15) * h * 0.056
            // Sculptural left-to-right musical taper: lush bass pills on left -> airy luminous beads on right like IMG_5552
            let balance = 1.0 - u * 0.48
            let capH = max(capW * 1.38, 11.0 + val * h * 0.195 * balance)
            let rect = CGRect(x: x, y: crestY - capH * 0.5, width: capW, height: capH)
            let path = Path(roundedRect: rect, cornerRadius: CGFloat(capW * 0.5))
            let col = colors.spectrum5(at: u)
            let creamTop = ResolvedVisualizerColors.lerp(Color.white, col, t: 0.30)
            capsules.append(CapsuleSpec(rect: rect, path: path, color: col, creamTop: creamTop, val: val))
        }

        // Wide creamy studio dual-stage bloom wrapping the glowing capsules
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 10.0, outerRadius: 28.0, opacity: 0.88) { layer in
            layer.stroke(guideSpline, with: .color(colors.highlight.opacity(0.75)), lineWidth: 2.6)
            for cap in capsules {
                layer.fill(cap.path, with: .color(cap.color.opacity(0.68 + cap.val * 0.28)))
            }
        }

        // Plump incandescent studio glass capsules (creamy white-hot upper core melting into rich jewel base)
        for cap in capsules {
            context.fill(
                cap.path,
                with: .linearGradient(
                    Gradient(colors: [
                        Color.white.opacity(0.98),
                        cap.creamTop,
                        cap.color.opacity(0.92),
                        cap.color.opacity(0.62)
                    ]),
                    startPoint: CGPoint(x: cap.rect.midX, y: cap.rect.minY),
                    endPoint: CGPoint(x: cap.rect.midX, y: cap.rect.maxY)
                )
            )
            let coreW = max(1.3, capW * 0.30)
            let coreH = max(2.5, cap.rect.height - capW * 0.72)
            let coreRect = CGRect(x: cap.rect.midX - coreW * 0.5, y: cap.rect.minY + capW * 0.32, width: coreW, height: coreH)
            context.fill(
                Path(roundedRect: coreRect, cornerRadius: CGFloat(coreW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.84), Color.white.opacity(0.08)]),
                    startPoint: CGPoint(x: coreRect.midX, y: coreRect.minY),
                    endPoint: CGPoint(x: coreRect.midX, y: coreRect.maxY)
                )
            )
        }

        // Razor-delicate gold-to-cyan harmonic silk sine thread piercing cleanly across the capsules
        context.stroke(
            guideSpline,
            with: .linearGradient(
                Gradient(colors: [colors.stop0, colors.stop1, Color.white.opacity(0.95), colors.stop3, colors.stop4]),
                startPoint: CGPoint(x: padX, y: midY),
                endPoint: CGPoint(x: w - padX, y: midY)
            ),
            style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
        )

        // Subtle blurred horizontal chromatic studio floor reflection bar near y = 0.785
        let stripY = h * 0.782
        let stripRect = CGRect(x: padX * 0.65, y: stripY, width: w - padX * 1.3, height: 6.0)
        context.drawLayer { layer in
            if allowGlow {
                layer.addFilter(.blur(radius: 3.5))
            }
            layer.fill(
                Path(roundedRect: stripRect, cornerRadius: 3.0),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.clear,
                        colors.stop0.opacity(0.32),
                        colors.stop1.opacity(0.26),
                        colors.stop2.opacity(0.24),
                        colors.stop3.opacity(0.28),
                        colors.stop4.opacity(0.22),
                        Color.clear
                    ]),
                    startPoint: CGPoint(x: stripRect.minX, y: stripY),
                    endPoint: CGPoint(x: stripRect.maxX, y: stripY)
                )
            )
        }
    }

    // 7. Nhật thực hào quang — Compact total solar eclipse: obsidian lunar disc + silky equatorial corona + Baily's Bead diamond ring
    private static func drawSolarHalo(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w * 0.5
        let cy = h * 0.5
        let moonR = min(w, h) * (0.18 + state.bassEnergy * 0.016)

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 48)

        // Silky equatorial solar-wind corona wings
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for streamer in 0..<2 {
                let sign = streamer == 0 ? 1.0 : -1.0
                let wingW = moonR * (2.35 + state.overallEnergy * 0.65)
                let wingH = moonR * (1.22 + state.midEnergy * 0.24)
                let rect = CGRect(x: cx + sign * moonR * 0.10 - wingW * 0.5, y: cy - wingH * 0.5, width: wingW, height: wingH)
                layer.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(colors: [colors.highlight.opacity(0.26), colors.primary.opacity(0.14), Color.clear]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: CGFloat(moonR * 0.9),
                        endRadius: CGFloat(wingW * 0.55)
                    )
                )
            }
        }

        // Crisp fine radial corona wisps + 5 magnetic solar prominence arches
        let rayCount = 72
        var coronaRays: [(Path, Color, Double)] = []
        coronaRays.reserveCapacity(rayCount)
        for i in 0..<rayCount {
            let u = Double(i) / Double(rayCount)
            let angle = u * .pi * 2.0 + state.phase * 0.08
            let val = periodicSample(state.bins, u: u)
            let wingBias = 0.55 + 0.58 * abs(cos(angle - 0.18))
            let len = moonR * (0.16 + val * 0.82) * wingBias
            let p0 = CGPoint(x: cx + cos(angle) * (moonR * 0.98), y: cy + sin(angle) * (moonR * 0.98))
            let p1 = CGPoint(x: cx + cos(angle) * (moonR + len), y: cy + sin(angle) * (moonR + len))
            var ray = Path(); ray.move(to: p0); ray.addLine(to: p1)
            coronaRays.append((ray, colors.warmSpectrumColor(at: 1.0 - val * 0.72), val))
        }

        var loops: [(Path, Color)] = []
        for k in 0..<5 {
            let baseA = Double(k) / 5.0 * .pi * 2.0 + state.phase * 0.12
            let span = 0.22 + state.midEnergy * 0.08
            let val = periodicSample(state.bins, u: Double(k) / 5.0)
            let archH = moonR * (1.20 + val * 0.45)
            let p0 = CGPoint(x: cx + cos(baseA - span) * moonR, y: cy + sin(baseA - span) * moonR)
            let p1 = CGPoint(x: cx + cos(baseA + span) * moonR, y: cy + sin(baseA + span) * moonR)
            let ctrl = CGPoint(x: cx + cos(baseA) * archH, y: cy + sin(baseA) * archH)
            var arch = Path()
            arch.move(to: p0)
            arch.addQuadCurve(to: p1, control: ctrl)
            loops.append((arch, k % 2 == 0 ? colors.secondary : colors.primary))
        }

        let rimRect = CGRect(x: cx - moonR, y: cy - moonR, width: moonR * 2, height: moonR * 2)
        let rimPath = Path(ellipseIn: rimRect)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.86) { layer in
            layer.stroke(rimPath, with: .color(colors.highlight), lineWidth: 5.5)
            for (ray, col, val) in coronaRays {
                layer.stroke(ray, with: .color(col.opacity(0.60 + val * 0.30)), style: StrokeStyle(lineWidth: CGFloat(1.3 + val * 1.6), lineCap: .round))
            }
            for (loop, col) in loops {
                layer.stroke(loop, with: .color(col.opacity(0.85)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            }
        }

        for (ray, col, val) in coronaRays {
            context.stroke(ray, with: .color(col.opacity(0.42 + val * 0.48)), style: StrokeStyle(lineWidth: CGFloat(0.9 + val * 1.2), lineCap: .round))
        }
        for (loop, col) in loops {
            strokeNeon(context: &context, path: loop, color: col, lineWidth: 1.4, allowGlow: false, whiteCore: 0.65)
        }

        // Pitch-black occulting lunar sphere + crisp incandescent corona rim
        context.fill(
            rimPath,
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#020205"), Color(hex: "#04050B"), Color(hex: "#0A0C16")]),
                center: CGPoint(x: cx - moonR * 0.18, y: cy + moonR * 0.18),
                startRadius: 2,
                endRadius: CGFloat(moonR)
            )
        )
        strokeNeon(context: &context, path: rimPath, color: colors.highlight, lineWidth: 1.75, allowGlow: false, whiteCore: 0.94)

        // Iconic Baily's Bead "Diamond Ring" flare perched at 2 o'clock
        let beadAngle = -.pi * 0.22 + sin(state.phase * 0.42) * 0.06
        let beadPt = CGPoint(x: cx + cos(beadAngle) * moonR, y: cy + sin(beadAngle) * moonR)
        drawOpticalFlare(
            context: &context,
            center: beadPt,
            radius: moonR * (0.28 + state.bassEnergy * 0.16 + state.beatFlash * 0.12),
            color: colors.highlight,
            intensity: 1.1
        )
    }

    // 8. Dao động ký laser — Smooth phosphor spline oscilloscope + additive bloom + glowing scan head
    private static func drawLaserOscilloscope(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let midY = h * 0.5

        // Crisp subtle studio CRT reticle
        var grid = Path()
        for c in 1..<8 {
            let x = w * Double(c) / 8.0
            grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: h))
        }
        for r in 1..<6 {
            let y = h * Double(r) / 6.0
            grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y))
        }
        context.stroke(grid, with: .color(colors.primary.opacity(0.08)), lineWidth: 0.65)

        let traces: [(offset: Double, amp: Double, color: Color, right: Bool, lw: CGFloat)] = [
            (-h * 0.08, h * 0.15, colors.tertiary, true, 1.3),
            (h * 0.08, h * 0.15, colors.secondary, false, 1.4),
            (0.0, h * 0.21, colors.primary, false, 2.0)
        ]

        let n = AudioVisualizerRuntimeState.waveCount
        var paths: [(Path, Color, CGFloat, CGPoint)] = []
        for (tIdx, trace) in traces.enumerated() {
            var pts: [CGPoint] = []
            pts.reserveCapacity(n)
            for i in 0..<n {
                let u = Double(i) / Double(n - 1)
                let sample = Double(trace.right ? state.waveformRight[i] : state.waveform[i])
                let harmonic = tIdx == 1 ? sin(u * .pi * 10.0 + state.phase * 4.2) * 0.12 * state.trebleEnergy : 0.0
                pts.append(CGPoint(x: u * w, y: midY + trace.offset + (sample + harmonic) * trace.amp))
            }
            let scanIdx = Int(((state.phase * 0.35).truncatingRemainder(dividingBy: 1.0)) * Double(n - 1))
            paths.append((smoothOpenPath(points: pts), trace.color, trace.lw, pts[min(n - 1, max(0, scanIdx))]))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 10.0, opacity: 0.86) { layer in
            for (p, col, lw, _) in paths {
                layer.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: lw * 2.4, lineCap: .round, lineJoin: .round))
            }
        }

        for (idx, item) in paths.enumerated() {
            strokeNeon(context: &context, path: item.0, color: item.1, lineWidth: item.2, allowGlow: false, whiteCore: idx == 2 ? 0.90 : 0.55)
        }
        if let mainHead = paths.last {
            drawOpticalFlare(context: &context, center: mainHead.3, radius: 6.0 + state.bassEnergy * 4.0, color: colors.primary, intensity: 0.95)
        }
    }

    // 9. Đồ thị Lissajous — Sculptural 3D glowing neon plasma knot: 6 chromatic cyan-to-orchid ribbons + stereo audio micro-ripple + circular photographic intersection bloom hotspots
    private static func drawLissajousCurve(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let baseR = min(Double(size.width), Double(size.height)) * (0.275 + state.bassEnergy * 0.038)
        let steps = 168
        let aFreq = 3.0
        let bFreq = 2.0
        let delta = state.phase * 0.68 + state.midEnergy * 1.05

        let wfL = state.waveform
        let wfR = state.waveformRight
        let hasLiveStereo = !wfL.isEmpty && wfL.count == wfR.count

        struct RibbonSpec {
            let path: Path
            let startPt: CGPoint
            let endPt: CGPoint
            let c0: Color
            let c1: Color
            let c2: Color
            let alpha: Double
            let lw: CGFloat
            let points: [CGPoint]
        }
        var ribbons: [RibbonSpec] = []
        let ribbonCount = 6
        ribbons.reserveCapacity(ribbonCount)

        for ribbon in 0..<ribbonCount {
            let frac = Double(ribbon) / Double(ribbonCount - 1)
            let isHero = ribbon < 2
            let rScale = 1.02 - frac * 0.16
            let phaseOff = Double(ribbon) * 0.21
            let yPhaseOff = Double(ribbon) * 0.15
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps)
            for i in 0..<steps {
                let u = Double(i) / Double(steps)
                let t = u * .pi * 2.0
                let binMod = (periodicSample(state.bins, u: u + frac * 0.12) - 0.24) * 0.15
                let stereoX: Double
                let stereoY: Double
                if hasLiveStereo {
                    let wi = (i * wfL.count) / steps
                    stereoX = Double(wfL[min(wfL.count - 1, wi)]) * (isHero ? 0.16 : 0.10)
                    stereoY = Double(wfR[min(wfR.count - 1, wi)]) * (isHero ? 0.16 : 0.10)
                } else {
                    stereoX = 0
                    stereoY = 0
                }
                let x = cx + (sin(aFreq * t + delta + phaseOff) * (1.0 + binMod) + stereoX) * baseR * rScale
                let y = cy + (sin(bFreq * t + yPhaseOff) * (1.0 + binMod) + stereoY) * baseR * rScale
                pts.append(CGPoint(x: x, y: y))
            }
            let path = smoothClosedPath(points: pts)
            // Rotate chromatic sweep slightly per ribbon so every crossing shifts organically cyan -> periwinkle -> lavender -> rose-pink!
            let gradA = state.phase * 0.22 + Double(ribbon) * 0.55
            let startPt = CGPoint(x: cx - cos(gradA) * baseR, y: cy - sin(gradA) * baseR)
            let endPt = CGPoint(x: cx + cos(gradA) * baseR, y: cy + sin(gradA) * baseR)
            let c0 = colors.spectrum5(at: min(1.0, frac * 0.35))
            let c1 = colors.spectrum5(at: min(1.0, 0.35 + frac * 0.35))
            let c2 = colors.spectrum5(at: min(1.0, 0.72 + frac * 0.28))
            let alpha = isHero ? (0.96 - Double(ribbon) * 0.12) : (0.52 - frac * 0.28)
            let lw = CGFloat(isHero ? (2.35 - Double(ribbon) * 0.45) : (1.15 - frac * 0.45))
            ribbons.append(RibbonSpec(path: path, startPt: startPt, endPt: endPt, c0: c0, c1: c1, c2: c2, alpha: alpha, lw: lw, points: pts))
        }

        // Dual-stage photographic bloom wrapping the floating 3D neon knot
        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 9.0, outerRadius: 26.0, opacity: 0.90) { layer in
            for r in ribbons {
                layer.stroke(
                    r.path,
                    with: .linearGradient(
                        Gradient(colors: [r.c0.opacity(r.alpha), r.c1.opacity(r.alpha), r.c2.opacity(r.alpha)]),
                        startPoint: r.startPt,
                        endPoint: r.endPt
                    ),
                    style: StrokeStyle(lineWidth: r.lw * 2.6, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Crisp multi-layered luminous gossamer ribbons (ghost echoes behind, incandescent hero strands on top)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, r) in ribbons.reversed().enumerated() {
                let isHero = idx >= ribbons.count - 2
                layer.stroke(
                    r.path,
                    with: .linearGradient(
                        Gradient(colors: [r.c0.opacity(r.alpha), r.c1.opacity(r.alpha), r.c2.opacity(r.alpha)]),
                        startPoint: r.startPt,
                        endPoint: r.endPt
                    ),
                    style: StrokeStyle(lineWidth: r.lw * 1.25, lineCap: .round, lineJoin: .round)
                )
                if isHero {
                    layer.stroke(
                        r.path,
                        with: .color(Color.white.opacity(idx == ribbons.count - 1 ? 0.90 : 0.52)),
                        style: StrokeStyle(lineWidth: max(0.75, r.lw * 0.42), lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }

        // 3 pure circular photographic incandescent bloom hotspots (NO X-spikes — authentic IMG_5561 luxury!)
        if let heroPts = ribbons.first?.points, heroPts.count >= 12 {
            let hotspotParams: [(uOffset: Double, color: Color, radius: Double, intensity: Double)] = [
                (0.14, colors.stop0, 9.5 + state.bassEnergy * 5.2, 1.15),
                (0.56, colors.stop2, 8.8 + state.midEnergy * 4.8, 1.05),
                (0.83, colors.stop3, 5.4 + state.trebleEnergy * 3.4, 0.88)
            ]
            for hp in hotspotParams {
                let normU = (hp.uOffset + state.phase * 0.085).truncatingRemainder(dividingBy: 1.0)
                let idx = min(heroPts.count - 1, max(0, Int(normU * Double(heroPts.count))))
                drawSoftPhotographicFlare(
                    context: &context,
                    center: heroPts[idx],
                    radius: hp.radius,
                    color: hp.color,
                    intensity: hp.intensity + state.beatFlash * 0.18
                )
            }
        }
    }

    // 10. Xoắn DNA — True Z-depth-sorted bioluminescent 3D double helix with hydrogen-bond sparks & molecular bokeh
    private static func drawDNAHelix(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w * 0.5
        let rungs = 28
        let topY = h * 0.11
        let botY = h * 0.89
        let maxAmp = min(w * 0.34, 152.0) * (0.86 + state.bassEnergy * 0.26)

        // Bioluminescent cellular bokeh background dust
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 44)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for m in 0..<10 {
                let mf = Double(m) / 9.0
                let bx = cx + sin(state.phase * 0.42 + Double(m) * 1.9) * w * 0.34
                let by = topY + ((mf + state.phase * 0.04).truncatingRemainder(dividingBy: 1.0)) * (botY - topY)
                let br = 12.0 + Double(m % 4) * 7.0 + state.midEnergy * 8.0
                let bCol = colors.interpolatedColor(at: mf)
                layer.fill(
                    Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)),
                    with: .radialGradient(
                        Gradient(colors: [bCol.opacity(0.16), Color.clear]),
                        center: CGPoint(x: bx, y: by),
                        startRadius: 1,
                        endRadius: CGFloat(br)
                    )
                )
            }
        }

        struct HelixNode {
            let pos: CGPoint
            let z: Double // -1 (far back) ... +1 (front)
            let isStrandA: Bool
            let val: Double
            let col: Color
        }
        struct RungSpec {
            let pA: CGPoint
            let pB: CGPoint
            let zA: Double
            let val: Double
            let colA: Color
            let colB: Color
        }

        var ptsA: [CGPoint] = []
        var ptsB: [CGPoint] = []
        var rungSpecs: [RungSpec] = []
        var nodes: [HelixNode] = []
        for i in 0..<rungs {
            let frac = Double(i) / Double(rungs - 1)
            let y = topY + frac * (botY - topY)
            let theta = frac * .pi * 3.6 + state.phase * 1.9
            let binVal = periodicSample(state.bins, u: frac)
            let amp = maxAmp * (0.68 + binVal * 0.46)
            let zA = cos(theta)
            let zB = -zA
            let pA = CGPoint(x: cx + sin(theta) * amp * (1.0 + zA * 0.08), y: y)
            let pB = CGPoint(x: cx - sin(theta) * amp * (1.0 + zB * 0.08), y: y)
            let colA = colors.interpolatedColor(at: frac * 0.45)
            let colB = colors.interpolatedColor(at: 0.55 + frac * 0.45)
            ptsA.append(pA)
            ptsB.append(pB)
            rungSpecs.append(RungSpec(pA: pA, pB: pB, zA: zA, val: binVal, colA: colA, colB: colB))
            nodes.append(HelixNode(pos: pA, z: zA, isStrandA: true, val: binVal, col: colA))
            nodes.append(HelixNode(pos: pB, z: zB, isStrandA: false, val: binVal, col: colB))
        }
        let strandA = smoothOpenPath(points: ptsA)
        let strandB = smoothOpenPath(points: ptsB)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 15.0, opacity: 0.92) { layer in
            for r in rungSpecs {
                var line = Path(); line.move(to: r.pA); line.addLine(to: r.pB)
                layer.stroke(line, with: .color(colors.highlight.opacity(0.55 + r.val * 0.35)), lineWidth: CGFloat(2.2 + r.val * 2.6))
            }
            layer.stroke(strandA, with: .color(colors.primary), lineWidth: 6.0)
            layer.stroke(strandB, with: .color(colors.secondary), lineWidth: 6.0)
        }

        // Painter's depth order: far-side nodes (z < 0) first -> base-pair bridges -> backbone strands -> foreground nodes (z >= 0)
        for node in nodes where node.z < 0 {
            let depthScale = 0.55 + (node.z + 1.0) * 0.45
            let rad = (3.4 + node.val * 2.6) * depthScale
            context.fill(
                Path(ellipseIn: CGRect(x: Double(node.pos.x) - rad, y: Double(node.pos.y) - rad, width: rad * 2, height: rad * 2)),
                with: .radialGradient(Gradient(colors: [Color.white.opacity(0.65), node.col.opacity(0.60)]), center: node.pos, startRadius: 0.4, endRadius: CGFloat(rad))
            )
        }

        for r in rungSpecs {
            let midPt = CGPoint(x: (r.pA.x + r.pB.x) * 0.5, y: (r.pA.y + r.pB.y) * 0.5)
            var rung = Path(); rung.move(to: r.pA); rung.addLine(to: r.pB)
            let visibility = 0.42 + (1.0 - abs(r.zA)) * 0.58
            context.stroke(
                rung,
                with: .linearGradient(
                    Gradient(colors: [r.colA.opacity(visibility), Color.white.opacity(visibility * 0.95), r.colB.opacity(visibility)]),
                    startPoint: r.pA,
                    endPoint: r.pB
                ),
                style: StrokeStyle(lineWidth: CGFloat(1.3 + r.val * 2.4), lineCap: .round)
            )
            // Hydrogen-bond spark bead at bridge center on energetic beats
            if r.val > 0.24 {
                let sparkR = 1.8 + r.val * 3.0
                context.fill(
                    Path(ellipseIn: CGRect(x: Double(midPt.x) - sparkR, y: Double(midPt.y) - sparkR, width: sparkR * 2, height: sparkR * 2)),
                    with: .color(Color.white.opacity(0.75 * visibility))
                )
            }
        }

        strokeNeon(context: &context, path: strandA, color: colors.primary, lineWidth: 2.5, allowGlow: false, whiteCore: 0.88)
        strokeNeon(context: &context, path: strandB, color: colors.secondary, lineWidth: 2.5, allowGlow: false, whiteCore: 0.88)

        for node in nodes where node.z >= 0 {
            let depthScale = 0.85 + node.z * 0.52
            let rad = (4.2 + node.val * 3.2) * depthScale
            context.fill(
                Path(ellipseIn: CGRect(x: Double(node.pos.x) - rad, y: Double(node.pos.y) - rad, width: rad * 2, height: rad * 2)),
                with: .radialGradient(Gradient(colors: [.white, colors.highlight, node.col]), center: CGPoint(x: node.pos.x - CGFloat(rad * 0.22), y: node.pos.y - CGFloat(rad * 0.22)), startRadius: 0.5, endRadius: CGFloat(rad))
            )
            if node.z > 0.65 && node.val > 0.35 {
                drawOpticalFlare(context: &context, center: node.pos, radius: rad * 1.15, color: node.col, intensity: 0.68)
            }
        }
    }

    // 11. Cực quang Bắc Cực — Flowing Arctic aurora curtains over snow-dusted jagged mountain peaks + frozen glacial fjord reflection
    private static func drawAuroraRibbon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let lakeY = h * 0.74
        let lakeH = h - lakeY

        // Polar twilight sky veil letting GPU atmosphere breathe cleanly behind stars
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: lakeY + 2)),
            with: .linearGradient(
                Gradient(colors: [colors.bgTop.opacity(0.55), colors.bgMid.opacity(0.42), colors.stop0.opacity(0.08)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: lakeY)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 72, maxYFraction: 0.64)

        let ribbons = 3
        let cols = 44
        var ridges: [(Path, Color)] = []

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for r in 0..<ribbons {
                let baseY = h * (0.38 + Double(r) * 0.095)
                let colW = w / Double(cols)
                var ridgePts: [CGPoint] = []
                let tint = r == 0 ? colors.stop0 : (r == 1 ? colors.stop2 : colors.stop3)

                for c in 0..<cols {
                    let u = Double(c) / Double(cols - 1)
                    let energy = periodicSample(state.bins, u: u + Double(r) * 0.14)
                    let sway = sin(u * .pi * 2.8 + state.phase * (1.1 + Double(r) * 0.32) + Double(r) * 1.45)
                        + 0.35 * cos(u * .pi * 5.2 - state.phase * 0.8)
                    let curtainH = h * (0.18 + energy * 0.32)
                    let bottomY = baseY + sway * h * 0.055
                    let topY = bottomY - curtainH
                    ridgePts.append(CGPoint(x: u * w, y: bottomY))

                    let rect = CGRect(x: Double(c) * colW, y: topY, width: colW + 1.5, height: curtainH)
                    let shimmer = 0.72 + 0.28 * sin(u * 26.0 + state.phase * 2.6 + Double(r))
                    let alpha = (0.18 + energy * 0.46) * (0.42 + 0.58 * sin(u * .pi)) * shimmer
                    layer.fill(
                        Path(rect),
                        with: .linearGradient(
                            Gradient(colors: [Color.clear, tint.opacity(alpha * 0.55), tint.opacity(alpha), colors.highlight.opacity(alpha * 0.95), Color.clear]),
                            startPoint: CGPoint(x: rect.midX, y: rect.minY),
                            endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                        )
                    )
                }
                ridges.append((smoothOpenPath(points: ridgePts), tint))
            }
        }

        drawDualBloomPass(context: &context, size: size, allowGlow: allowGlow, innerRadius: 10.0, outerRadius: 24.0, opacity: 0.88) { layer in
            for (ridge, tint) in ridges {
                layer.stroke(ridge, with: .color(tint.opacity(0.85)), lineWidth: 5.0)
            }
        }
        for (ridge, tint) in ridges {
            strokeNeon(context: &context, path: ridge, color: tint, lineWidth: 1.6, allowGlow: false, whiteCore: 0.72)
        }

        // Frozen glacial fjord lake mirroring the aurora colors below
        context.fill(
            Path(CGRect(x: 0, y: lakeY, width: w, height: lakeH)),
            with: .linearGradient(
                Gradient(colors: [colors.bgMid.opacity(0.72), colors.bgBot.opacity(0.88)]),
                startPoint: CGPoint(x: w * 0.5, y: lakeY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )
        context.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: lakeY, width: w, height: lakeH)))
            layer.blendMode = .plusLighter
            for c in 0..<28 {
                let u = Double(c) / 27.0
                let energy = periodicSample(state.bins, u: u)
                let colW = w / 28.0
                let reflH = lakeH * (0.35 + energy * 0.58)
                let drift = sin(state.phase * 2.2 + u * 11.0) * 4.0
                let tint = c % 2 == 0 ? colors.stop0 : colors.stop3
                let rRect = CGRect(x: u * w + drift, y: lakeY + 2, width: colW * 0.95, height: reflH)
                layer.fill(
                    Path(rRect),
                    with: .linearGradient(
                        Gradient(colors: [tint.opacity(0.28 + energy * 0.24), Color.clear]),
                        startPoint: CGPoint(x: rRect.midX, y: rRect.minY),
                        endPoint: CGPoint(x: rRect.midX, y: rRect.maxY)
                    )
                )
            }
        }

        // Jagged Arctic mountain silhouette + faint icy moonlit snow ridges along the shoreline
        let peaks: [(Double, Double)] = [
            (0.00, 0.09), (0.10, 0.18), (0.18, 0.11), (0.29, 0.23),
            (0.39, 0.10), (0.50, 0.15), (0.63, 0.25), (0.74, 0.12),
            (0.86, 0.20), (0.94, 0.13), (1.00, 0.08)
        ]
        var mountain = Path()
        mountain.move(to: CGPoint(x: 0, y: lakeY + 1))
        for (px, ph) in peaks {
            mountain.addLine(to: CGPoint(x: px * w, y: lakeY - ph * h))
        }
        mountain.addLine(to: CGPoint(x: w, y: lakeY + 1))
        mountain.closeSubpath()
        context.fill(mountain, with: .color(Color(hex: "#050B14")))

        var ridgeLine = Path()
        for (idx, item) in peaks.enumerated() {
            let pt = CGPoint(x: item.0 * w, y: lakeY - item.1 * h)
            if idx == 0 { ridgeLine.move(to: pt) } else { ridgeLine.addLine(to: pt) }
        }
        context.stroke(ridgeLine, with: .color(colors.highlight.opacity(0.32)), lineWidth: 1.0)
    }

    // 12. Mưa rơi mặt nước — 3D tilted perspective midnight raindrop ripples + misty lakeside mountains + inter-ripple resonance chords
    private static func drawPulseRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let waterHorizonY = h * 0.44

        // Dark rainy twilight sky -> glossy midnight water plane (translucent over GPU twilight water shader)
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: waterHorizonY)),
            with: .linearGradient(
                Gradient(colors: [colors.bgTop.opacity(0.54), colors.bgMid.opacity(0.46), colors.stop2.opacity(0.16)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: waterHorizonY)
            )
        )
        context.fill(
            Path(CGRect(x: 0, y: waterHorizonY, width: w, height: h - waterHorizonY)),
            with: .linearGradient(
                Gradient(colors: [colors.bgMid.opacity(0.68), colors.bgBot.opacity(0.84)]),
                startPoint: CGPoint(x: w * 0.5, y: waterHorizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // Distant misty lakeside mountain ridge silhouette framing the horizon for real spatial depth
        var ridgePts: [CGPoint] = []
        let ridgeSteps = 18
        for i in 0...ridgeSteps {
            let u = Double(i) / Double(ridgeSteps)
            let peak = sin(u * .pi * 2.7 + 0.5) * 0.5 + sin(u * .pi * 5.2 + 1.4) * 0.25 + 0.65
            let elev = h * (0.045 + peak * 0.055) * (0.55 + 0.45 * sin(u * .pi))
            ridgePts.append(CGPoint(x: u * w, y: waterHorizonY - elev))
        }
        var ridgePath = smoothOpenPath(points: ridgePts)
        ridgePath.addLine(to: CGPoint(x: w, y: waterHorizonY))
        ridgePath.addLine(to: CGPoint(x: 0, y: waterHorizonY))
        ridgePath.closeSubpath()
        context.fill(
            ridgePath,
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#0A1328").opacity(0.92), Color(hex: "#050A16")]),
                startPoint: CGPoint(x: w * 0.5, y: waterHorizonY - h * 0.12),
                endPoint: CGPoint(x: w * 0.5, y: waterHorizonY)
            )
        )

        // Soft moonlit shimmer column receding from horizon across the lake surface
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for r in 0..<10 {
                let frac = Double(r) / 9.0
                let sy = waterHorizonY + 6.0 + pow(frac, 1.5) * (h - waterHorizonY - 14.0)
                let span = w * (0.12 + frac * 0.28) * (0.85 + 0.15 * sin(state.phase * 1.9 + Double(r)))
                let sway = sin(state.phase * 1.4 + Double(r) * 1.2) * (5.0 + frac * 12.0)
                let shimmerRect = CGRect(x: w * 0.5 - span * 0.5 + sway, y: sy, width: span, height: 1.8 + frac * 1.6)
                layer.fill(
                    Path(roundedRect: shimmerRect, cornerRadius: 1.5),
                    with: .color(colors.highlight.opacity((1.0 - frac * 0.65) * (0.12 + state.midEnergy * 0.14)))
                )
            }
        }

        // Subtle misty shoreline glow
        var horizon = Path()
        horizon.move(to: CGPoint(x: 0, y: waterHorizonY))
        horizon.addLine(to: CGPoint(x: w, y: waterHorizonY))
        context.stroke(horizon, with: .color(colors.highlight.opacity(0.26 + state.bassEnergy * 0.22)), lineWidth: 1.2)

        // Ambient angled silver rain streaks falling from the sky
        let rainCount = 26
        for i in 0..<rainCount {
            let u = Double(i) / Double(rainCount)
            let speed = 0.7 + Double(i % 5) * 0.25
            let progress = (state.phase * speed + u * 3.7).truncatingRemainder(dividingBy: 1.0)
            let rx = ((u + 0.05 * Double(i % 3)).truncatingRemainder(dividingBy: 1.0)) * w
            let ry = progress * (waterHorizonY + h * 0.22)
            let len = 14.0 + Double(i % 4) * 6.0 + state.trebleEnergy * 10.0
            var drop = Path()
            drop.move(to: CGPoint(x: rx, y: max(0, ry - len)))
            drop.addLine(to: CGPoint(x: rx - 2.0, y: ry))
            context.stroke(drop, with: .color(colors.highlight.opacity(0.22)), style: StrokeStyle(lineWidth: 1.0, lineCap: .round))
        }

        // Collect 3D perspective elliptical ripples + active splash droplets
        struct WaterRipple {
            let path: Path
            let innerPath: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
            let center: CGPoint
            let impactPt: CGPoint?
        }
        var ripples: [WaterRipple] = []
        let minDim = min(w, h)
        for ring in state.pulseRings where ring.alpha > 0.015 {
            let ox = ring.originX * w
            let oy = max(waterHorizonY + 12.0, ring.originY * h)
            // Perspective foreshortening: rings closer to horizon are flatter & smaller
            let depthFrac = min(1.0, max(0.15, (oy - waterHorizonY) / max(1.0, h - waterHorizonY)))
            let rx = ring.radius * minDim * (0.42 + depthFrac * 0.55)
            let ry = rx * (0.24 + depthFrac * 0.16)
            let col = ring.hueSlot == 0 ? colors.highlight : (ring.hueSlot == 1 ? colors.primary : colors.secondary)
            let outerP = Path(ellipseIn: CGRect(x: ox - rx, y: oy - ry, width: rx * 2, height: ry * 2))
            let innerP = Path(ellipseIn: CGRect(x: ox - rx * 0.62, y: oy - ry * 0.62, width: rx * 1.24, height: ry * 1.24))
            let impact: CGPoint? = ring.alpha > 0.72 ? CGPoint(x: ox, y: oy) : nil
            ripples.append(WaterRipple(path: outerP, innerPath: innerP, color: col, alpha: ring.alpha, lw: CGFloat(1.3 + depthFrac * 1.6), center: CGPoint(x: ox, y: oy), impactPt: impact))
        }

        // Audio-reactive ambient caustic wave across the middle of the lake
        var causticPts: [CGPoint] = []
        for i in 0...44 {
            let u = Double(i) / 44.0
            let val = periodicSample(state.bins, u: u)
            let cy = waterHorizonY + (h - waterHorizonY) * 0.45 + sin(u * .pi * 5.0 + state.phase * 2.2) * (6.0 + val * 18.0)
            causticPts.append(CGPoint(x: u * w, y: cy))
        }
        let causticPath = smoothOpenPath(points: causticPts)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 12.0, opacity: 0.90) { layer in
            layer.stroke(causticPath, with: .color(colors.primary.opacity(0.32)), lineWidth: 3.5)
            for r in ripples {
                layer.stroke(r.path, with: .color(r.color.opacity(r.alpha * 0.9)), lineWidth: r.lw * 2.6)
            }
        }

        // Inter-ripple luminous harmonic interference links connecting nearby water impacts
        if ripples.count >= 2 {
            let maxLinkDist = minDim * 0.42
            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                for i in 0..<ripples.count {
                    for j in (i + 1)..<ripples.count {
                        let a = ripples[i]
                        let b = ripples[j]
                        let d = hypot(Double(a.center.x - b.center.x), Double(a.center.y - b.center.y))
                        if d > 8.0 && d < maxLinkDist {
                            let prox = 1.0 - d / maxLinkDist
                            let linkAlpha = prox * min(a.alpha, b.alpha) * (0.34 + state.midEnergy * 0.25)
                            var chord = Path()
                            chord.move(to: a.center)
                            let mid = CGPoint(
                                x: (a.center.x + b.center.x) * 0.5,
                                y: (a.center.y + b.center.y) * 0.5 - CGFloat(prox * 10.0)
                            )
                            chord.addQuadCurve(to: b.center, control: mid)
                            layer.stroke(
                                chord,
                                with: .linearGradient(
                                    Gradient(colors: [a.color.opacity(linkAlpha), colors.highlight.opacity(linkAlpha * 1.2), b.color.opacity(linkAlpha)]),
                                    startPoint: a.center,
                                    endPoint: b.center
                                ),
                                lineWidth: 0.9
                            )
                        }
                    }
                }
            }
        }

        context.stroke(causticPath, with: .color(colors.primary.opacity(0.24)), lineWidth: 1.0)
        for r in ripples {
            strokeNeon(context: &context, path: r.path, color: r.color.opacity(r.alpha), lineWidth: r.lw, allowGlow: false, whiteCore: 0.75)
            context.stroke(r.innerPath, with: .color(r.color.opacity(r.alpha * 0.42)), lineWidth: max(0.8, r.lw * 0.55))
            // Fresh splash vertical rebound crown on beat impact!
            if let pt = r.impactPt {
                let crownH = 14.0 + state.bassEnergy * 18.0
                var splash = Path()
                splash.move(to: pt)
                splash.addLine(to: CGPoint(x: pt.x, y: pt.y - CGFloat(crownH)))
                context.stroke(splash, with: .color(Color.white.opacity(r.alpha)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                drawOpticalFlare(context: &context, center: pt, radius: 7.0, color: r.color, intensity: r.alpha)
            }
        }
    }

    // 13. Tinh vân hạt sáng — Deep cosmic nebula glow clouds + interconnected 3D constellation web + warp star streaks
    private static func drawNebulaParticles(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = hypot(cx, cy)
        let minDim = min(Double(size.width), Double(size.height))

        // Volumetric swirling cosmic nebula gas clouds
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for cloud in 0..<4 {
                let a = state.phase * 0.22 + Double(cloud) * (.pi * 0.5)
                let dist = maxR * (0.18 + Double(cloud % 2) * 0.14)
                let gx = cx + cos(a) * dist
                let gy = cy + sin(a) * dist
                let gr = maxR * (0.34 + state.bassEnergy * 0.16)
                let col = colors.interpolatedColor(at: Double(cloud) / 3.0)
                layer.fill(
                    Path(ellipseIn: CGRect(x: gx - gr, y: gy - gr, width: gr * 2, height: gr * 2)),
                    with: .radialGradient(
                        Gradient(colors: [col.opacity(0.24 + state.overallEnergy * 0.14), Color.clear]),
                        center: CGPoint(x: gx, y: gy),
                        startRadius: 4,
                        endRadius: CGFloat(gr)
                    )
                )
            }
        }

        // Precompute projected 3D star coordinates once so constellation web + bloom + streaks stay perfectly synchronized
        struct ProjectedStar {
            let head: CGPoint
            let tail: CGPoint
            let col: Color
            let alpha: Double
            let size: Double
            let depth: Double
            let boost: Double
        }
        var projected: [ProjectedStar] = []
        projected.reserveCapacity(state.stars.count)
        let starCount = max(1, state.stars.count)
        for (idx, star) in state.stars.enumerated() {
            let invZ = 1.0 / max(0.08, star.depth)
            let r = min(maxR * 1.12, invZ * maxR * 0.14)
            let boost = periodicSample(state.bins, u: Double(idx) / Double(starCount))
            let angle = star.angle + state.phase * 0.10
            let px = cx + cos(angle) * r
            let py = cy + sin(angle) * r
            let tailR = max(0.0, r - (15.0 + boost * 46.0) * (1.0 - star.depth))
            let tx = cx + cos(angle) * tailR
            let ty = cy + sin(angle) * tailR
            let col = colors.interpolatedColor(at: Double(idx % 12) / 11.0)
            let alpha = min(1.0, (1.0 - star.depth) * 1.25)
            projected.append(ProjectedStar(
                head: CGPoint(x: px, y: py),
                tail: CGPoint(x: tx, y: ty),
                col: col,
                alpha: alpha,
                size: star.size,
                depth: star.depth,
                boost: boost
            ))
        }

        // 3D Proximity Constellation Web — connects nearby stars in depth space with gossamer harmonic filaments
        let connectDist = minDim * (0.20 + state.midEnergy * 0.06)
        let maxWebStars = min(projected.count, 44)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for i in 0..<maxWebStars {
                let a = projected[i]
                guard a.alpha > 0.18 else { continue }
                var linksForNode = 0
                for j in (i + 1)..<maxWebStars {
                    let b = projected[j]
                    guard b.alpha > 0.18 else { continue }
                    // Prefer linking stars at similar Z-depth so the constellation reads as true 3D clusters
                    if abs(a.depth - b.depth) > 0.34 { continue }
                    let d = hypot(Double(a.head.x - b.head.x), Double(a.head.y - b.head.y))
                    if d > 6.0 && d < connectDist {
                        let prox = 1.0 - d / connectDist
                        let lineAlpha = prox * min(a.alpha, b.alpha) * (0.34 + state.overallEnergy * 0.28)
                        var filament = Path()
                        filament.move(to: a.head)
                        filament.addLine(to: b.head)
                        layer.stroke(
                            filament,
                            with: .linearGradient(
                                Gradient(colors: [a.col.opacity(lineAlpha), b.col.opacity(lineAlpha)]),
                                startPoint: a.head,
                                endPoint: b.head
                            ),
                            lineWidth: CGFloat(0.65 + prox * 0.75)
                        )
                        linksForNode += 1
                        if linksForNode >= 3 { break }
                    }
                }
            }
        }

        // Additive bloom warp streaks + bright stars
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 10.0, opacity: 0.85) { layer in
            for p in projected {
                var streak = Path()
                streak.move(to: p.tail)
                streak.addLine(to: p.head)
                layer.stroke(streak, with: .color(p.col.opacity(p.alpha)), style: StrokeStyle(lineWidth: CGFloat(p.size * 1.8), lineCap: .round))
            }
        }

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for p in projected {
                var streak = Path()
                streak.move(to: p.tail)
                streak.addLine(to: p.head)
                layer.stroke(
                    streak,
                    with: .linearGradient(Gradient(colors: [Color.clear, p.col.opacity(p.alpha), Color.white.opacity(p.alpha)]), startPoint: p.tail, endPoint: p.head),
                    style: StrokeStyle(lineWidth: CGFloat(p.size * 0.9), lineCap: .round)
                )
                let dotR = p.size * (0.65 + (1.0 - p.depth) * 1.45 + p.boost * 1.1)
                layer.fill(
                    Path(ellipseIn: CGRect(x: Double(p.head.x) - dotR, y: Double(p.head.y) - dotR, width: dotR * 2, height: dotR * 2)),
                    with: .color(Color.white.opacity(p.alpha))
                )
            }
        }

        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: minDim * (0.032 + state.bassEnergy * 0.025),
            color: colors.primary,
            intensity: 0.78 + state.bassEnergy * 0.45
        )
    }

    // 14. Dàn Rack Hi-Fi LED — Brushed dark studio rack faceplate + green/amber/crimson hardware LED blocks + rack screws & dB rail
    private static func drawMatrixLED(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)

        // Brushed dark studio rack-mount aluminum chassis
        let chassisRect = CGRect(x: w * 0.035, y: h * 0.11, width: w * 0.93, height: h * 0.78)
        let chassisPath = Path(roundedRect: chassisRect, cornerRadius: 14)
        context.fill(
            chassisPath,
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#181B22"), Color(hex: "#0A0C10"), Color(hex: "#14171E")]),
                startPoint: CGPoint(x: chassisRect.minX, y: chassisRect.minY),
                endPoint: CGPoint(x: chassisRect.maxX, y: chassisRect.maxY)
            )
        )
        context.stroke(chassisPath, with: .color(Color.white.opacity(0.14)), lineWidth: 1.2)

        // 4 corner anodized rack screws
        let screwOffset = 11.0
        for (sx, sy) in [
            (Double(chassisRect.minX) + screwOffset, Double(chassisRect.minY) + screwOffset),
            (Double(chassisRect.maxX) - screwOffset, Double(chassisRect.minY) + screwOffset),
            (Double(chassisRect.minX) + screwOffset, Double(chassisRect.maxY) - screwOffset),
            (Double(chassisRect.maxX) - screwOffset, Double(chassisRect.maxY) - screwOffset)
        ] {
            context.fill(Path(ellipseIn: CGRect(x: sx - 3.5, y: sy - 3.5, width: 7, height: 7)), with: .color(Color.white.opacity(0.18)))
            context.fill(Path(ellipseIn: CGRect(x: sx - 1.5, y: sy - 1.5, width: 3, height: 3)), with: .color(Color.black.opacity(0.65)))
        }

        // Recessed smoked acrylic LED display window
        let screenRect = chassisRect.insetBy(dx: 16, dy: 16)
        context.fill(Path(roundedRect: screenRect, cornerRadius: 8), with: .color(Color(hex: "#04060A")))
        context.stroke(Path(roundedRect: screenRect, cornerRadius: 8), with: .color(Color.white.opacity(0.10)), lineWidth: 0.9)

        let cols = 16
        let rows = 16
        let padX = Double(screenRect.minX) + 12.0
        let padY = Double(screenRect.minY) + 10.0
        let gridW = Double(screenRect.width) - 24.0
        let gridH = Double(screenRect.height) - 20.0
        let cellW = gridW / Double(cols)
        let cellH = gridH / Double(rows)
        let gapX = max(2.6, cellW * 0.22)
        let gapY = max(2.2, cellH * 0.28)

        // Classic hardware VU/RTA LED zone colors (0..55% emerald green, 55..80% amber gold, 80..100% crimson clip red)
        func hardwareLEDColor(rowFrac: Double) -> Color {
            if rowFrac < 0.56 {
                return Color(hex: "#10F09A")
            } else if rowFrac < 0.80 {
                return Color(hex: "#FFC436")
            } else {
                return Color(hex: "#FF3B5C")
            }
        }

        // Subtle horizontal dB guide ticks inside glass
        var dbLines = Path()
        for t in [0.25, 0.50, 0.75] {
            let y = padY + gridH * t
            dbLines.move(to: CGPoint(x: Double(screenRect.minX) + 4, y: y))
            dbLines.addLine(to: CGPoint(x: Double(screenRect.minX) + 9, y: y))
            dbLines.move(to: CGPoint(x: Double(screenRect.maxX) - 9, y: y))
            dbLines.addLine(to: CGPoint(x: Double(screenRect.maxX) - 4, y: y))
        }
        context.stroke(dbLines, with: .color(Color.white.opacity(0.24)), lineWidth: 0.9)

        struct LitCell {
            let path: Path
            let color: Color
            let isPeak: Bool
        }
        var litCells: [LitCell] = []
        litCells.reserveCapacity(cols * rows)

        for c in 0..<cols {
            let u = Double(c) / Double(cols - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.86))
            let level = Double(state.bins[binIdx])
            let peak = Double(state.peaks[binIdx])
            let litRows = Int((level * Double(rows)).rounded())
            let peakRow = min(rows - 1, max(0, Int((peak * Double(rows)).rounded())))

            for r in 0..<rows {
                let frac = Double(r) / Double(rows - 1)
                let x = padX + Double(c) * cellW + gapX * 0.5
                let y = padY + Double(rows - 1 - r) * cellH + gapY * 0.5
                let rect = CGRect(x: x, y: y, width: max(2.2, cellW - gapX), height: max(2.0, cellH - gapY))
                let path = Path(roundedRect: rect, cornerRadius: 2.0)
                let rowColor = hardwareLEDColor(rowFrac: frac)

                if r < litRows {
                    litCells.append(LitCell(path: path, color: rowColor, isPeak: r == litRows - 1))
                } else if r == peakRow && peak > 0.06 {
                    litCells.append(LitCell(path: path, color: Color.white, isPeak: true))
                } else {
                    context.fill(path, with: .color(rowColor.opacity(0.06)))
                }
            }
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 10.0, opacity: 0.90) { layer in
            for cell in litCells {
                layer.fill(cell.path, with: .color(cell.color.opacity(cell.isPeak ? 1.0 : 0.78)))
            }
        }
        for cell in litCells {
            context.fill(cell.path, with: .color(cell.color))
            if cell.isPeak {
                context.stroke(cell.path, with: .color(Color.white.opacity(0.88)), lineWidth: 0.9)
            }
        }
    }

    // 15. Đĩa than Turntable — Audiophile brushed-metal deck + spinning vinyl platter + articulated chrome S-tonearm & pulsing red stylus LED
    private static func drawVinylSpectrum(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let minDim = min(w, h)
        // Slightly left-offset platter so the tonearm deck sits authentically on the right
        let cx = w * 0.44
        let cy = h * 0.52
        let discR = minDim * 0.305

        // Brushed dark turntable plinth deck frame
        let plinthW = min(w * 0.90, minDim * 1.18)
        let plinthH = min(h * 0.84, minDim * 0.86)
        let plinthRect = CGRect(x: (w - plinthW) * 0.5, y: (h - plinthH) * 0.5, width: plinthW, height: plinthH)
        let plinthPath = Path(roundedRect: plinthRect, cornerRadius: 20)
        context.fill(
            plinthPath,
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#181B24"), Color(hex: "#0C0E14"), Color(hex: "#141720")]),
                startPoint: CGPoint(x: plinthRect.minX, y: plinthRect.minY),
                endPoint: CGPoint(x: plinthRect.maxX, y: plinthRect.maxY)
            )
        )
        context.stroke(plinthPath, with: .color(Color.white.opacity(0.12)), lineWidth: 1.2)

        // Glowing partial spectral EQ arc around the open left/top rim of the platter
        let arcBars = 42
        var arcSpecs: [(CGPoint, CGPoint, Color, Double)] = []
        arcSpecs.reserveCapacity(arcBars)
        for i in 0..<arcBars {
            let u = Double(i) / Double(arcBars - 1)
            let angle = .pi * 0.58 + u * .pi * 1.18 // Left/top/bottom-left sweep (keeps right side clean for tonearm)
            let val = periodicSample(state.bins, u: u)
            let len = discR * (0.06 + val * 0.36)
            let p0 = CGPoint(x: cx + cos(angle) * (discR * 1.07), y: cy + sin(angle) * (discR * 1.07))
            let p1 = CGPoint(x: cx + cos(angle) * (discR * 1.07 + len), y: cy + sin(angle) * (discR * 1.07 + len))
            arcSpecs.append((p0, p1, colors.interpolatedColor(at: u), val))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 11.0, opacity: 0.86) { layer in
            for (p0, p1, col, val) in arcSpecs {
                var ray = Path(); ray.move(to: p0); ray.addLine(to: p1)
                layer.stroke(ray, with: .color(col.opacity(0.85)), style: StrokeStyle(lineWidth: CGFloat(2.2 + val * 2.0), lineCap: .round))
            }
        }
        for (p0, p1, col, val) in arcSpecs {
            var spike = Path(); spike.move(to: p0); spike.addLine(to: p1)
            context.stroke(
                spike,
                with: .linearGradient(Gradient(colors: [col, colors.highlight]), startPoint: p0, endPoint: p1),
                style: StrokeStyle(lineWidth: CGFloat(1.9 + val * 1.2), lineCap: .round)
            )
        }

        // Machined silver strobe platter rim dots
        let rimR = discR * 1.035
        context.stroke(Path(ellipseIn: CGRect(x: cx - rimR, y: cy - rimR, width: rimR * 2, height: rimR * 2)), with: .color(Color.white.opacity(0.22)), lineWidth: 2.2)

        // Matte obsidian vinyl body + micro-grooves + iridescent rotating sheen
        let discRect = CGRect(x: cx - discR, y: cy - discR, width: discR * 2, height: discR * 2)
        context.fill(
            Path(ellipseIn: discRect),
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#202430"), Color(hex: "#08090E"), Color(hex: "#151824"), Color(hex: "#0A0B10")]),
                center: CGPoint(x: cx, y: cy),
                startRadius: CGFloat(discR * 0.25),
                endRadius: CGFloat(discR)
            )
        )
        for g in 1...12 {
            let gr = discR * (0.37 + Double(g) * 0.050)
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - gr, y: cy - gr, width: gr * 2, height: gr * 2)),
                with: .color(Color.white.opacity(g % 3 == 0 ? 0.12 : 0.05)),
                lineWidth: 0.7
            )
        }
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for sheen in 0..<2 {
                let a0 = state.vinylAngle + Double(sheen) * .pi
                var arc = Path()
                arc.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(discR * 0.67), startAngle: .radians(a0), endAngle: .radians(a0 + 0.55), clockwise: false)
                layer.stroke(arc, with: .color(colors.highlight.opacity(0.24)), style: StrokeStyle(lineWidth: CGFloat(discR * 0.42), lineCap: .butt))
            }
        }

        // Rotating center record label + marker stripe
        let labelR = discR * 0.34
        let labelRect = CGRect(x: cx - labelR, y: cy - labelR, width: labelR * 2, height: labelR * 2)
        context.fill(
            Path(ellipseIn: labelRect),
            with: .linearGradient(
                Gradient(colors: [colors.highlight, colors.primary, colors.secondary]),
                startPoint: CGPoint(x: labelRect.minX, y: labelRect.minY),
                endPoint: CGPoint(x: labelRect.maxX, y: labelRect.maxY)
            )
        )
        var labelMark = Path()
        labelMark.move(to: CGPoint(x: cx + cos(state.vinylAngle) * (labelR * 0.28), y: cy + sin(state.vinylAngle) * (labelR * 0.28)))
        labelMark.addLine(to: CGPoint(x: cx + cos(state.vinylAngle) * (labelR * 0.88), y: cy + sin(state.vinylAngle) * (labelR * 0.88)))
        context.stroke(labelMark, with: .color(Color.white.opacity(0.85)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
        let spindleR = discR * 0.065
        context.fill(Path(ellipseIn: CGRect(x: cx - spindleR, y: cy - spindleR, width: spindleR * 2, height: spindleR * 2)), with: .color(Color(hex: "#D6DCE8")))

        // Articulated Chrome S-Shaped Tonearm + Counterweight + Headshell Tracking the Vinyl Groove
        let pivotX = min(Double(plinthRect.maxX) - 26.0, cx + discR * 1.24)
        let pivotY = max(Double(plinthRect.minY) + 26.0, cy - discR * 0.68)
        let pivotR = minDim * 0.055
        context.fill(
            Path(ellipseIn: CGRect(x: pivotX - pivotR, y: pivotY - pivotR, width: pivotR * 2, height: pivotR * 2)),
            with: .radialGradient(Gradient(colors: [Color(hex: "#E2E8F0"), Color(hex: "#475569"), Color(hex: "#1E293B")]), center: CGPoint(x: pivotX - 2, y: pivotY - 2), startRadius: 1, endRadius: CGFloat(pivotR))
        )

        let sway = sin(state.phase * 1.6) * 0.02 + state.bassEnergy * 0.025
        let stylusX = cx + discR * (0.64 + sway)
        let stylusY = cy + discR * (0.34 - sway * 0.5)
        let elbow1 = CGPoint(x: pivotX - (pivotX - stylusX) * 0.12, y: pivotY + (stylusY - pivotY) * 0.52)
        let elbow2 = CGPoint(x: stylusX + (pivotX - stylusX) * 0.28, y: stylusY - 12.0)

        var armPath = Path()
        armPath.move(to: CGPoint(x: pivotX, y: pivotY))
        armPath.addCurve(to: CGPoint(x: stylusX, y: stylusY), control1: elbow1, control2: elbow2)
        context.stroke(armPath, with: .color(Color.black.opacity(0.55)), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
        context.stroke(
            armPath,
            with: .linearGradient(Gradient(colors: [Color(hex: "#F8FAFC"), Color(hex: "#94A3B8"), Color(hex: "#E2E8F0")]), startPoint: CGPoint(x: pivotX, y: pivotY), endPoint: CGPoint(x: stylusX, y: stylusY)),
            style: StrokeStyle(lineWidth: 3.6, lineCap: .round)
        )

        // Headshell cartridge + glowing beat-reactive red strobe LED
        let headRect = CGRect(x: stylusX - 7, y: stylusY - 5, width: 14, height: 10)
        context.fill(Path(roundedRect: headRect, cornerRadius: 3), with: .color(Color(hex: "#1E293B")))
        context.stroke(Path(roundedRect: headRect, cornerRadius: 3), with: .color(Color.white.opacity(0.65)), lineWidth: 1.0)
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: stylusX - 2, y: stylusY + 2),
            radius: 4.5 + state.bassEnergy * 4.0,
            color: Color(hex: "#FF3B5C"),
            intensity: 0.9 + state.beatFlash * 0.5
        )

        // Pitch fader & strobe power button on bottom-right of turntable deck
        let faderX = min(Double(plinthRect.maxX) - 24.0, pivotX)
        let faderTop = cy + discR * 0.15
        let faderH = discR * 0.72
        context.fill(Path(roundedRect: CGRect(x: faderX - 2, y: faderTop, width: 4, height: faderH), cornerRadius: 2), with: .color(Color.white.opacity(0.18)))
        let knobY = faderTop + faderH * (0.5 - state.midEnergy * 0.34)
        context.fill(Path(roundedRect: CGRect(x: faderX - 7, y: knobY - 4, width: 14, height: 8), cornerRadius: 2.5), with: .color(colors.primary))
    }

    // 16. Đêm sa mạc Sahara — Crescent moon + shooting star + twilight desert dunes + oasis silhouette
    private static func drawDuneWaves(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)

        // Desert night-to-amber horizon sky veil blending softly with GPU twilight shader
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: h)),
            with: .linearGradient(
                Gradient(colors: [colors.bgTop.opacity(0.56), colors.bgMid.opacity(0.48), colors.stop1.opacity(0.20), colors.bgBot.opacity(0.72)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: h * 0.65)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 60, maxYFraction: 0.46)

        // Glowing golden crescent moon in upper-right desert sky
        let moonR = min(w, h) * 0.085
        let moonC = CGPoint(x: w * 0.78, y: h * 0.22)
        context.fill(
            Path(ellipseIn: CGRect(x: Double(moonC.x) - moonR * 2.4, y: Double(moonC.y) - moonR * 2.4, width: moonR * 4.8, height: moonR * 4.8)),
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#FFE8A3").opacity(0.28 + state.trebleEnergy * 0.14), Color.clear]),
                center: moonC,
                startRadius: 2,
                endRadius: CGFloat(moonR * 2.4)
            )
        )
        context.drawLayer { layer in
            let fullMoon = Path(ellipseIn: CGRect(x: Double(moonC.x) - moonR, y: Double(moonC.y) - moonR, width: moonR * 2, height: moonR * 2))
            layer.fill(fullMoon, with: .color(Color(hex: "#FFF3C4")))
            let cutCenter = CGPoint(x: Double(moonC.x) + moonR * 0.36, y: Double(moonC.y) - moonR * 0.18)
            layer.blendMode = .destinationOut
            layer.fill(Path(ellipseIn: CGRect(x: Double(cutCenter.x) - moonR * 0.92, y: Double(cutCenter.y) - moonR * 0.92, width: moonR * 1.84, height: moonR * 1.84)), with: .color(.white))
        }

        // Occasional shooting star gliding across the desert sky
        let meteorCycle = (state.phase * 0.22).truncatingRemainder(dividingBy: 1.0)
        if meteorCycle < 0.32 {
            let t = meteorCycle / 0.32
            let mx = w * (0.14 + t * 0.38)
            let my = h * (0.11 + t * 0.15)
            var meteor = Path()
            meteor.move(to: CGPoint(x: mx - 32, y: my - 12))
            meteor.addLine(to: CGPoint(x: mx, y: my))
            context.stroke(
                meteor,
                with: .linearGradient(Gradient(colors: [Color.clear, Color.white.opacity((1.0 - t) * 0.85)]), startPoint: CGPoint(x: mx - 32, y: my - 12), endPoint: CGPoint(x: mx, y: my)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
            )
        }

        drawFloatingEmbers(context: &context, size: size, state: state, colors: colors, count: 18, originYFraction: 0.62)

        let layers = 6
        let samples = 36
        var ridges: [(Path, Path, Color, Double, Int)] = []

        for l in 0..<layers {
            let frac = Double(l) / Double(layers - 1)
            let baseY = h * (0.40 + frac * 0.42)
            let amp = h * (0.065 + (1.0 - frac * 0.42) * 0.13)
            var pts: [CGPoint] = []
            pts.reserveCapacity(samples + 1)
            for s in 0...samples {
                let u = Double(s) / Double(samples)
                let energy = periodicSample(state.bins, u: u + Double(l) * 0.11)
                let swell = sin(u * .pi * (2.0 + Double(l) * 0.35) + state.phase * (0.65 + Double(l) * 0.16) + Double(l) * 1.15)
                let y = baseY - (energy * 0.68 + (swell * 0.5 + 0.5) * 0.32) * amp
                pts.append(CGPoint(x: u * w, y: y))
            }
            let ridge = smoothOpenPath(points: pts)
            var fillPath = ridge
            fillPath.addLine(to: CGPoint(x: w, y: h))
            fillPath.addLine(to: CGPoint(x: 0, y: h))
            fillPath.closeSubpath()
            let col = colors.warmSpectrumColor(at: 1.0 - frac * 0.85)
            ridges.append((ridge, fillPath, col, baseY - amp, l))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 12.0, opacity: 0.85) { layer in
            for (ridge, _, col, _, idx) in ridges where idx >= 2 {
                layer.stroke(ridge, with: .color(col.opacity(0.9)), lineWidth: 3.8)
            }
        }
        for (ridge, fillPath, col, topY, idx) in ridges {
            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.32 + Double(idx) * 0.05), Color(hex: "#08060C").opacity(0.94)]),
                    startPoint: CGPoint(x: w * 0.5, y: topY),
                    endPoint: CGPoint(x: w * 0.5, y: h)
                )
            )
            strokeNeon(context: &context, path: ridge, color: col, lineWidth: idx == layers - 1 ? 2.0 : 1.4, allowGlow: false, whiteCore: idx >= layers - 2 ? 0.80 : 0.35)
        }
    }

    // 17. Lăng kính cầu vồng — Floating 3D optical glass prism splitting an incoming white laser beam into 7 spectral rainbow bands
    private static func drawCrystalShards(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w * 0.44
        let cy = h * 0.52
        let prismR = min(w, h) * (0.24 + state.bassEnergy * 0.035)
        let tilt = sin(state.phase * 0.65) * 0.08

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 42)

        // Equilateral optical glass prism vertices
        let topV = CGPoint(x: cx + sin(tilt) * prismR * 0.5, y: cy - prismR * 1.04)
        let leftV = CGPoint(x: cx - prismR * 1.02, y: cy + prismR * 0.78)
        let rightV = CGPoint(x: cx + prismR * 1.02, y: cy + prismR * 0.78)

        var prismPath = Path()
        prismPath.move(to: topV)
        prismPath.addLine(to: rightV)
        prismPath.addLine(to: leftV)
        prismPath.closeSubpath()

        // Entry point on left face & exit zone on right face
        let entryPt = CGPoint(x: (topV.x + leftV.x) * 0.5 + 4, y: (topV.y + leftV.y) * 0.5 + 4)
        let sourcePt = CGPoint(x: 0, y: Double(entryPt.y) + h * 0.10)

        // 7 Rainbow Dispersion Spectral Beams (ROYGBIV) driven by 7 octave bands!
        let rainbow: [Color] = [
            Color(hex: "#FF3B5C"),
            Color(hex: "#FF8A2B"),
            Color(hex: "#FFD93D"),
            Color(hex: "#2EE59D"),
            Color(hex: "#00D4FF"),
            Color(hex: "#5B7CFA"),
            Color(hex: "#B54CFF")
        ]

        struct RainbowBeam {
            let quad: Path
            let centerLine: Path
            let color: Color
            let energy: Double
        }
        var beams: [RainbowBeam] = []
        beams.reserveCapacity(rainbow.count)
        let exitTop = CGPoint(x: (topV.x * 0.56 + rightV.x * 0.44), y: (topV.y * 0.56 + rightV.y * 0.44))
        let exitBot = CGPoint(x: (topV.x * 0.30 + rightV.x * 0.70), y: (topV.y * 0.30 + rightV.y * 0.70))

        for i in 0..<rainbow.count {
            let f0 = Double(i) / Double(rainbow.count)
            let f1 = Double(i + 1) / Double(rainbow.count)
            let fm = (f0 + f1) * 0.5
            let val = periodicSample(state.bins, u: fm * 0.85)
            let spread = h * (0.28 + val * 0.24)
            let waveY = sin(state.phase * 2.8 + Double(i) * 0.7) * 8.0 * (0.3 + val)

            let s0 = CGPoint(x: Double(exitTop.x) + (Double(exitBot.x) - Double(exitTop.x)) * f0, y: Double(exitTop.y) + (Double(exitBot.y) - Double(exitTop.y)) * f0)
            let s1 = CGPoint(x: Double(exitTop.x) + (Double(exitBot.x) - Double(exitTop.x)) * f1, y: Double(exitTop.y) + (Double(exitBot.y) - Double(exitTop.y)) * f1)
            let sm = CGPoint(x: (s0.x + s1.x) * 0.5, y: (s0.y + s1.y) * 0.5)

            let e0 = CGPoint(x: w, y: cy - spread * 0.42 + f0 * spread * 1.42 + waveY)
            let e1 = CGPoint(x: w, y: cy - spread * 0.42 + f1 * spread * 1.42 + waveY)
            let em = CGPoint(x: w, y: (e0.y + e1.y) * 0.5)

            var quad = Path()
            quad.move(to: s0); quad.addLine(to: e0); quad.addLine(to: e1); quad.addLine(to: s1); quad.closeSubpath()
            var cLine = Path()
            cLine.move(to: sm); cLine.addLine(to: em)
            beams.append(RainbowBeam(quad: quad, centerLine: cLine, color: rainbow[i], energy: val))
        }

        // Incoming pure white laser beam + internal dispersion cone
        var incomingBeam = Path()
        incomingBeam.move(to: sourcePt)
        incomingBeam.addLine(to: entryPt)

        var internalCone = Path()
        internalCone.move(to: entryPt)
        internalCone.addLine(to: exitTop)
        internalCone.addLine(to: exitBot)
        internalCone.closeSubpath()

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 16.0, opacity: 0.94) { layer in
            layer.stroke(incomingBeam, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))
            for b in beams {
                layer.fill(b.quad, with: .color(b.color.opacity(0.42 + b.energy * 0.48)))
            }
            layer.stroke(prismPath, with: .color(colors.highlight.opacity(0.75)), lineWidth: 3.5)
        }

        // Crisp dispersion rainbow rays
        for b in beams {
            context.fill(
                b.quad,
                with: .linearGradient(
                    Gradient(colors: [b.color.opacity(0.68 + b.energy * 0.30), b.color.opacity(0.28 + b.energy * 0.40)]),
                    startPoint: exitTop,
                    endPoint: CGPoint(x: w, y: cy)
                )
            )
            context.stroke(b.centerLine, with: .color(Color.white.opacity(0.22 + b.energy * 0.55)), lineWidth: CGFloat(1.0 + b.energy * 1.8))
        }

        // Crisp incoming white beam
        strokeNeon(context: &context, path: incomingBeam, color: Color.white, lineWidth: 2.6, allowGlow: false, whiteCore: 1.0)

        // Internal refracted white-to-spectral prism scatter
        context.fill(
            internalCone,
            with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.72), colors.highlight.opacity(0.32), colors.primary.opacity(0.22)]),
                startPoint: entryPt,
                endPoint: exitBot
            )
        )

        // Glass prism facets + specular bevel highlights
        context.fill(
            prismPath,
            with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.18), colors.primary.opacity(0.10), Color.white.opacity(0.05)]),
                startPoint: topV,
                endPoint: rightV
            )
        )
        // Inner crystalline bevel line
        var innerBevel = Path()
        innerBevel.move(to: topV)
        innerBevel.addLine(to: CGPoint(x: cx, y: cy + prismR * 0.34))
        innerBevel.addLine(to: leftV)
        innerBevel.move(to: CGPoint(x: cx, y: cy + prismR * 0.34))
        innerBevel.addLine(to: rightV)
        context.stroke(innerBevel, with: .color(Color.white.opacity(0.20)), lineWidth: 1.0)
        strokeNeon(context: &context, path: prismPath, color: colors.highlight, lineWidth: 1.8, allowGlow: false, whiteCore: 0.90)

        drawOpticalFlare(context: &context, center: entryPt, radius: 9.0 + state.bassEnergy * 6.0, color: Color.white, intensity: 1.0)
    }

    // 18. Pháo hoa bầu trời đêm — Sky-launching ballistic rockets + 5 pyrotechnic shell shapes + night harbor skyline & bridge + real-time bay reflections
    private static func drawBassFireworks(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * AudioVisualizerFireworkEngine.horizonYFraction
        let waterH = max(12.0, h - horizonY)
        let scale = min(w, h)
        let fw = state.fireworkEngine

        func shellColor(_ slot: Int) -> Color {
            switch slot % 4 {
            case 0: return colors.stop1
            case 1: return colors.stop2
            case 2: return colors.stop3
            default: return colors.stop0
            }
        }

        // 1. Deep midnight-to-indigo festival sky veil blending seamlessly over GPU twilight atmosphere
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: horizonY + 2)),
            with: .linearGradient(
                Gradient(colors: [
                    colors.bgTop.opacity(0.56),
                    colors.bgMid.opacity(0.46),
                    colors.stop4.opacity(0.14)
                ]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: horizonY)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 65, maxYFraction: 0.72)

        // Detonation clouds / sky illumination flashes
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for flash in fw.flashes {
                let fx = flash.x * w
                let fy = flash.y * h
                let fr = flash.radius * scale * 1.45
                let col = shellColor(flash.colorSlot)
                layer.fill(
                    Path(ellipseIn: CGRect(x: fx - fr, y: fy - fr, width: fr * 2, height: fr * 2)),
                    with: .radialGradient(
                        Gradient(colors: [Color.white.opacity(flash.alpha * 0.55), col.opacity(flash.alpha * 0.32), Color.clear]),
                        center: CGPoint(x: fx, y: fy),
                        startRadius: 2,
                        endRadius: CGFloat(max(8, fr))
                    )
                )
            }
        }

        // 2. Additive bloom pass for all soaring rockets + bursting firework shells in the sky
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.94) { layer in
            for r in fw.rockets where r.trail.count >= 2 {
                var tPath = Path()
                let pts = r.trail.map { CGPoint(x: $0.x * w, y: $0.y * h) }
                tPath.move(to: pts[0])
                for pt in pts.dropFirst() { tPath.addLine(to: pt) }
                layer.stroke(tPath, with: .color(Color(hex: "#FFD97D").opacity(0.85)), style: StrokeStyle(lineWidth: 4.0, lineCap: .round))
                let head = pts.last!
                layer.fill(Path(ellipseIn: CGRect(x: Double(head.x) - 5, y: Double(head.y) - 5, width: 10, height: 10)), with: .color(Color.white))
            }
            for p in fw.particles {
                let ratio = min(1.0, p.life / max(0.08, p.maxLife))
                let px = p.x * w
                let py = p.y * h
                let tailScale = p.shellKind == .goldenWillow ? 0.14 : (p.shellKind == .palmCrackle ? 0.11 : 0.085)
                let tx = (p.x - p.vx * tailScale) * w
                let ty = (p.y - p.vy * tailScale) * h
                let col = shellColor(p.colorSlot)
                var streak = Path()
                streak.move(to: CGPoint(x: tx, y: ty))
                streak.addLine(to: CGPoint(x: px, y: py))
                layer.stroke(streak, with: .color(col.opacity(ratio * 0.92)), style: StrokeStyle(lineWidth: CGFloat(p.size * 1.45), lineCap: .round))
            }
        }

        // 3. Crisp rising firework rockets with golden spark tails
        for r in fw.rockets where r.trail.count >= 2 {
            let pts = r.trail.map { CGPoint(x: $0.x * w, y: $0.y * h) }
            let col = shellColor(r.colorSlot)
            for idx in 1..<pts.count {
                let frac = Double(idx) / Double(pts.count - 1)
                var seg = Path()
                seg.move(to: pts[idx - 1])
                seg.addLine(to: pts[idx])
                context.stroke(
                    seg,
                    with: .color(frac > 0.72 ? Color.white.opacity(frac) : Color(hex: "#FFC95C").opacity(frac * 0.85)),
                    style: StrokeStyle(lineWidth: CGFloat(0.9 + frac * 1.8), lineCap: .round)
                )
            }
            let head = pts.last!
            drawOpticalFlare(context: &context, center: head, radius: 5.5, color: col, intensity: 1.0)
        }

        // 4. Crisp pyrotechnic burst particles (Chrysanthemum / Golden Willow / Saturn Ring / Palm / Crossette Strobe)
        for p in fw.particles {
            let ratio = min(1.0, p.life / max(0.08, p.maxLife))
            let px = p.x * w
            let py = p.y * h
            let tailScale = p.shellKind == .goldenWillow ? 0.155 : (p.shellKind == .palmCrackle ? 0.12 : 0.085)
            let tx = (p.x - p.vx * tailScale) * w
            let ty = (p.y - p.vy * tailScale) * h
            let col = shellColor(p.colorSlot)

            let strobeMul: Double = {
                if p.shellKind == .crossetteStrobe || (p.shellKind == .palmCrackle && ratio < 0.45) {
                    return sin(state.phase * 22.0 + p.twinkleSeed) > -0.15 ? 1.0 : 0.25
                }
                return 1.0
            }()
            let alpha = ratio * strobeMul

            var streak = Path()
            streak.move(to: CGPoint(x: tx, y: ty))
            streak.addLine(to: CGPoint(x: px, y: py))
            context.stroke(
                streak,
                with: .linearGradient(
                    Gradient(colors: [Color.clear, col.opacity(alpha * 0.88), Color.white.opacity(alpha)]),
                    startPoint: CGPoint(x: tx, y: ty),
                    endPoint: CGPoint(x: px, y: py)
                ),
                style: StrokeStyle(lineWidth: CGFloat(max(1.0, p.size * 0.72 * ratio + 0.6)), lineCap: .round)
            )
            let headR = max(1.1, p.size * (0.55 + ratio * 0.60))
            context.fill(
                Path(ellipseIn: CGRect(x: px - headR, y: py - headR, width: headR * 2, height: headR * 2)),
                with: .color(Color.white.opacity(alpha * 0.95))
            )
        }

        // 5. Shimmering dark harbor water surface along bottom 20% mirroring sky rockets & bursts
        context.fill(
            Path(CGRect(x: 0, y: horizonY, width: w, height: waterH)),
            with: .linearGradient(
                Gradient(colors: [colors.bgMid.opacity(0.68), colors.bgBot.opacity(0.86)]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        context.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: horizonY, width: w, height: waterH)))
            layer.blendMode = .plusLighter

            // Reflect sky flashes into shimmering horizontal water bands
            for flash in fw.flashes {
                let fx = flash.x * w
                let reflSpan = w * (0.14 + flash.radius * 0.9)
                let col = shellColor(flash.colorSlot)
                for row in 0..<6 {
                    let rf = Double(row) / 5.0
                    let ry = horizonY + 3.0 + rf * (waterH - 6.0)
                    let wobble = sin(state.phase * 4.5 + Double(row) * 1.4 + flash.x * 12.0) * 6.0
                    let rw = reflSpan * (1.0 - rf * 0.45)
                    layer.fill(
                        Path(roundedRect: CGRect(x: fx - rw * 0.5 + wobble, y: ry, width: rw, height: 2.2), cornerRadius: 1.1),
                        with: .color(col.opacity(flash.alpha * (1.0 - rf * 0.65) * 0.42))
                    )
                }
            }

            // Reflect firework burst sparkles on water ripples
            for (idx, p) in fw.particles.enumerated() where idx % 2 == 0 {
                let ratio = min(1.0, p.life / max(0.08, p.maxLife))
                let distAbove = max(0.02, AudioVisualizerFireworkEngine.horizonYFraction - p.y)
                let ry = horizonY + min(waterH - 3.0, distAbove * h * 0.36)
                let wobble = sin(state.phase * 5.2 + p.twinkleSeed) * 5.0
                let rx = p.x * w + wobble
                let rw = 4.0 + ratio * 7.5
                let col = shellColor(p.colorSlot)
                layer.fill(
                    Path(roundedRect: CGRect(x: rx - rw * 0.5, y: ry, width: rw, height: 1.8), cornerRadius: 0.9),
                    with: .color(col.opacity(ratio * 0.34))
                )
            }

            // Reflect rising rocket plumes on water
            for r in fw.rockets {
                let rx = r.x * w
                let col = shellColor(r.colorSlot)
                layer.fill(
                    Path(roundedRect: CGRect(x: rx - 2.2, y: horizonY + 2, width: 4.4, height: waterH * 0.55), cornerRadius: 2),
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: "#FFD97D").opacity(0.45), col.opacity(0.18), Color.clear]),
                        startPoint: CGPoint(x: rx, y: horizonY),
                        endPoint: CGPoint(x: rx, y: horizonY + waterH * 0.55)
                    )
                )
            }
        }

        // 6. Panoramic harbor city silhouette + illuminated cable-stayed bridge along horizon
        let bCount = 26
        let bw = w / Double(bCount)
        var skyline = Path()
        skyline.move(to: CGPoint(x: 0, y: horizonY + 1))
        for i in 0..<bCount {
            let hash = sin(Double(i) * 2.17 + 0.8) * 0.5 + 0.5
            let isBayGap = (i >= 10 && i <= 16)
            let bH = isBayGap ? 2.0 : (8.0 + hash * 28.0)
            let x0 = Double(i) * bw
            skyline.addLine(to: CGPoint(x: x0, y: horizonY - bH))
            skyline.addLine(to: CGPoint(x: x0 + bw, y: horizonY - bH))
        }
        skyline.addLine(to: CGPoint(x: w, y: horizonY + 1))
        skyline.closeSubpath()
        context.fill(skyline, with: .color(Color(hex: "#060812")))

        // Cable-stayed bridge spanning the central bay gap
        let bridgeStart = w * 0.34
        let bridgeEnd = w * 0.66
        let pylon1X = w * 0.43
        let pylon2X = w * 0.57
        let pylonTopY = horizonY - 34.0
        var bridge = Path()
        bridge.move(to: CGPoint(x: bridgeStart, y: horizonY - 7))
        bridge.addLine(to: CGPoint(x: bridgeEnd, y: horizonY - 7))
        bridge.move(to: CGPoint(x: pylon1X, y: horizonY))
        bridge.addLine(to: CGPoint(x: pylon1X, y: pylonTopY))
        bridge.move(to: CGPoint(x: pylon2X, y: horizonY))
        bridge.addLine(to: CGPoint(x: pylon2X, y: pylonTopY))
        for c in 1...4 {
            let offset = Double(c) * (w * 0.022)
            bridge.move(to: CGPoint(x: pylon1X, y: pylonTopY + Double(c) * 3.5))
            bridge.addLine(to: CGPoint(x: pylon1X - offset, y: horizonY - 7))
            bridge.move(to: CGPoint(x: pylon1X, y: pylonTopY + Double(c) * 3.5))
            bridge.addLine(to: CGPoint(x: pylon1X + offset, y: horizonY - 7))
            bridge.move(to: CGPoint(x: pylon2X, y: pylonTopY + Double(c) * 3.5))
            bridge.addLine(to: CGPoint(x: pylon2X - offset, y: horizonY - 7))
            bridge.move(to: CGPoint(x: pylon2X, y: pylonTopY + Double(c) * 3.5))
            bridge.addLine(to: CGPoint(x: pylon2X + offset, y: horizonY - 7))
        }
        context.stroke(bridge, with: .color(colors.highlight.opacity(0.34 + state.bassEnergy * 0.28)), lineWidth: 1.0)

        // Subtle lit harbor promenade horizon line + warm city window dots
        var shoreLine = Path()
        shoreLine.move(to: CGPoint(x: 0, y: horizonY))
        shoreLine.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(shoreLine, with: .color(colors.highlight.opacity(0.28)), lineWidth: 1.0)
        for i in 0..<bCount where !(i >= 10 && i <= 16) {
            let wx = Double(i) * bw + bw * 0.35
            let wy = horizonY - 5.5 - Double((i * 7) % 12)
            context.fill(Path(CGRect(x: wx, y: wy, width: 2.0, height: 2.0)), with: .color(Color(hex: "#FFE394").opacity(0.45)))
        }
    }

    // 19. Radar tàu ngầm — Tactical submarine sonar bezel + 360° compass ticks + phosphor sweep + diamond target lock-on brackets
    private static func drawSonarRadar(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = min(Double(size.width), Double(size.height)) * 0.41

        // Machined outer dark submarine sonar bezel & tinted phosphor screen glass
        let outerR = maxR * 1.07
        context.fill(
            Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)),
            with: .radialGradient(
                Gradient(colors: [colors.primary.opacity(0.14), Color(hex: "#041412"), Color(hex: "#020A0A")]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 2,
                endRadius: CGFloat(outerR)
            )
        )
        context.stroke(
            Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)),
            with: .color(colors.primary.opacity(0.42)),
            lineWidth: 2.2
        )

        // 72 compass degree ticks around perimeter
        var ticks = Path()
        for deg in 0..<72 {
            let a = Double(deg) / 72.0 * .pi * 2.0
            let isMajor = deg % 9 == 0
            let inner = maxR * (isMajor ? 0.91 : 0.96)
            ticks.move(to: CGPoint(x: cx + cos(a) * inner, y: cy + sin(a) * inner))
            ticks.addLine(to: CGPoint(x: cx + cos(a) * maxR, y: cy + sin(a) * maxR))
        }
        context.stroke(ticks, with: .color(colors.primary.opacity(0.45)), lineWidth: 1.0)

        for k in 1...4 {
            let r = maxR * Double(k) / 4.0
            context.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(colors.primary.opacity(k == 4 ? 0.40 : 0.22)), lineWidth: k == 4 ? 1.3 : 0.9)
        }
        var cross = Path()
        cross.move(to: CGPoint(x: cx - maxR, y: cy)); cross.addLine(to: CGPoint(x: cx + maxR, y: cy))
        cross.move(to: CGPoint(x: cx, y: cy - maxR)); cross.addLine(to: CGPoint(x: cx, y: cy + maxR))
        // Diagonal 45° tactical bearings
        let diag = maxR * 0.7071
        cross.move(to: CGPoint(x: cx - diag, y: cy - diag)); cross.addLine(to: CGPoint(x: cx + diag, y: cy + diag))
        cross.move(to: CGPoint(x: cx - diag, y: cy + diag)); cross.addLine(to: CGPoint(x: cx + diag, y: cy - diag))
        context.stroke(cross, with: .color(colors.primary.opacity(0.16)), lineWidth: 0.75)

        let sweep = state.radarAngle
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for slice in 0..<22 {
                let frac = Double(slice) / 22.0
                let a1 = sweep - frac * 1.25
                let a0 = a1 - 0.07
                var wedge = Path()
                wedge.move(to: CGPoint(x: cx, y: cy))
                wedge.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(maxR), startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                wedge.closeSubpath()
                layer.fill(wedge, with: .color(colors.primary.opacity(pow(1.0 - frac, 1.7) * 0.28)))
            }
        }

        var beam = Path()
        beam.move(to: CGPoint(x: cx, y: cy))
        beam.addLine(to: CGPoint(x: cx + cos(sweep) * maxR, y: cy + sin(sweep) * maxR))

        let blipCount = 32
        var blips: [(pt: CGPoint, br: Double, ag: Double, val: Double, col: Color)] = []
        for i in 0..<blipCount {
            let u = Double(i) / Double(blipCount)
            let a = u * .pi * 2.0
            var diff = (sweep - a).truncatingRemainder(dividingBy: .pi * 2.0)
            if diff < 0 { diff += .pi * 2.0 }
            let afterglow = max(0.10, pow(max(0.0, 1.0 - diff / (.pi * 1.55)), 1.45))
            let val = periodicSample(state.bins, u: u)
            let r = maxR * (0.18 + val * 0.74)
            let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
            let br = 2.4 + val * 4.2 * afterglow
            blips.append((pt, br, afterglow, val, afterglow > 0.72 ? colors.highlight : colors.primary))
        }

        // Top 3 strongest echo targets get tactical diamond lock-on brackets
        let lockedTargets = blips.sorted { ($0.val * $0.ag) > ($1.val * $1.ag) }.prefix(3)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 11.0, opacity: 0.90) { layer in
            layer.stroke(beam, with: .color(colors.highlight), lineWidth: 5.0)
            for b in blips {
                layer.fill(Path(ellipseIn: CGRect(x: Double(b.pt.x) - b.br * 1.4, y: Double(b.pt.y) - b.br * 1.4, width: b.br * 2.8, height: b.br * 2.8)), with: .color(b.col.opacity(b.ag)))
            }
        }

        strokeNeon(context: &context, path: beam, color: colors.highlight, lineWidth: 2.0, allowGlow: false, whiteCore: 0.95)
        for b in blips {
            context.fill(Path(ellipseIn: CGRect(x: Double(b.pt.x) - b.br, y: Double(b.pt.y) - b.br, width: b.br * 2, height: b.br * 2)), with: .color(b.col.opacity(b.ag)))
        }
        for target in lockedTargets where target.val > 0.25 {
            let s = 8.5 + (1.0 - target.ag) * 4.0
            let tx = Double(target.pt.x), ty = Double(target.pt.y)
            var diamond = Path()
            diamond.move(to: CGPoint(x: tx, y: ty - s))
            diamond.addLine(to: CGPoint(x: tx + s, y: ty))
            diamond.addLine(to: CGPoint(x: tx, y: ty + s))
            diamond.addLine(to: CGPoint(x: tx - s, y: ty))
            diamond.closeSubpath()
            context.stroke(diamond, with: .color(colors.secondary.opacity(0.88)), lineWidth: 1.3)
        }
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: 5.0, color: colors.primary, intensity: 0.9)
    }

    // 20. Cột đối xứng Cyber — Holographic Wing Reactor: central pulsing diamond bass core, segmented neon plasma blades & floating peak diamonds
    private static func drawCyberColumns(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cx = w * 0.5
        let cy = h * 0.5
        let rows = 24
        let padY = h * 0.12
        let usableH = h - padY * 2
        let rowStep = usableH / Double(rows)
        let barH = max(3.6, rowStep * 0.54)
        let maxHalfW = w * 0.42

        // Subtle holographic cyber scan grid
        var grid = Path()
        for c in 1...7 {
            let gx = w * Double(c) / 8.0
            grid.move(to: CGPoint(x: gx, y: padY * 0.6))
            grid.addLine(to: CGPoint(x: gx, y: h - padY * 0.6))
        }
        context.stroke(grid, with: .color(colors.primary.opacity(0.07)), lineWidth: 0.7)

        var spine = Path()
        spine.move(to: CGPoint(x: cx, y: padY - 16))
        spine.addLine(to: CGPoint(x: cx, y: h - padY + 16))

        struct CyberWingRow {
            let leftRect: CGRect
            let rightRect: CGRect
            let tipL: CGPoint
            let tipR: CGPoint
            let cL: Color
            let cR: Color
            let energy: Double
        }
        var wingRows: [CyberWingRow] = []
        wingRows.reserveCapacity(rows)
        for r in 0..<rows {
            let u = Double(r) / Double(rows - 1)
            let centerWeight = 0.55 + 0.45 * sin(u * .pi)
            let valL = periodicSample(state.bins, u: u)
            let valR = periodicSample(state.bins, u: (u + 0.05).truncatingRemainder(dividingBy: 1.0))
            let lenL = max(12.0, valL * maxHalfW * centerWeight)
            let lenR = max(12.0, valR * maxHalfW * centerWeight)
            let y = padY + Double(r) * rowStep + (rowStep - barH) * 0.5
            let gap = 10.0 + (1.0 - abs(u - 0.5) * 2.0) * (10.0 + state.bassEnergy * 10.0)
            let leftRect = CGRect(x: cx - gap - lenL, y: y, width: lenL, height: barH)
            let rightRect = CGRect(x: cx + gap, y: y, width: lenR, height: barH)
            let tipGap = 6.0 + max(valL, valR) * 8.0
            let tipL = CGPoint(x: leftRect.minX - tipGap, y: leftRect.midY)
            let tipR = CGPoint(x: rightRect.maxX + tipGap, y: rightRect.midY)
            wingRows.append(CyberWingRow(
                leftRect: leftRect,
                rightRect: rightRect,
                tipL: tipL,
                tipR: tipR,
                cL: colors.interpolatedColor(at: u * 0.5),
                cR: colors.interpolatedColor(at: 0.5 + u * 0.5),
                energy: max(valL, valR)
            ))
        }

        // Central diamond reactor core
        let coreR = 14.0 + state.bassEnergy * 16.0
        var coreDiamond = Path()
        coreDiamond.move(to: CGPoint(x: cx, y: cy - coreR))
        coreDiamond.addLine(to: CGPoint(x: cx + coreR * 0.72, y: cy))
        coreDiamond.addLine(to: CGPoint(x: cx, y: cy + coreR))
        coreDiamond.addLine(to: CGPoint(x: cx - coreR * 0.72, y: cy))
        coreDiamond.closeSubpath()

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.92) { layer in
            layer.stroke(spine, with: .color(colors.highlight), lineWidth: 5.5)
            layer.fill(coreDiamond, with: .color(colors.highlight))
            for row in wingRows {
                layer.fill(Path(roundedRect: row.leftRect, cornerRadius: CGFloat(barH * 0.5)), with: .color(row.cL.opacity(0.82)))
                layer.fill(Path(roundedRect: row.rightRect, cornerRadius: CGFloat(barH * 0.5)), with: .color(row.cR.opacity(0.82)))
            }
        }

        strokeNeon(context: &context, path: spine, color: colors.highlight, lineWidth: 1.8, allowGlow: false, whiteCore: 0.96)
        for row in wingRows {
            let lPath = Path(roundedRect: row.leftRect, cornerRadius: CGFloat(barH * 0.5))
            let rPath = Path(roundedRect: row.rightRect, cornerRadius: CGFloat(barH * 0.5))
            context.fill(
                lPath,
                with: .linearGradient(Gradient(colors: [Color.white, colors.highlight, row.cL, colors.tertiary.opacity(0.8)]), startPoint: CGPoint(x: row.leftRect.minX, y: row.leftRect.midY), endPoint: CGPoint(x: row.leftRect.maxX, y: row.leftRect.midY))
            )
            context.fill(
                rPath,
                with: .linearGradient(Gradient(colors: [colors.tertiary.opacity(0.8), row.cR, colors.highlight, Color.white]), startPoint: CGPoint(x: row.rightRect.minX, y: row.rightRect.midY), endPoint: CGPoint(x: row.rightRect.maxX, y: row.rightRect.midY))
            )
            // Detached floating holographic peak diamonds at wing tips
            if row.energy > 0.14 {
                let d = 2.6 + row.energy * 2.8
                for (pt, col) in [(row.tipL, row.cL), (row.tipR, row.cR)] {
                    var dp = Path()
                    dp.move(to: CGPoint(x: Double(pt.x), y: Double(pt.y) - d))
                    dp.addLine(to: CGPoint(x: Double(pt.x) + d, y: Double(pt.y)))
                    dp.addLine(to: CGPoint(x: Double(pt.x), y: Double(pt.y) + d))
                    dp.addLine(to: CGPoint(x: Double(pt.x) - d, y: Double(pt.y)))
                    dp.closeSubpath()
                    context.fill(dp, with: .color(Color.white.opacity(0.92)))
                    context.stroke(dp, with: .color(col), lineWidth: 1.0)
                }
            }
        }

        context.fill(
            coreDiamond,
            with: .radialGradient(
                Gradient(colors: [.white, colors.highlight, colors.primary]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 1,
                endRadius: CGFloat(coreR)
            )
        )
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: coreR * 0.85, color: colors.primary, intensity: 0.95)
    }

    // 21. Dải lụa Harmonic — Iridescent 3D layered translucent silk veil ribbons with caustic light folds & drifting shimmer motes
    private static func drawHarmonicSilk(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let midY = h * 0.5
        let ribbonCount = 10
        let steps = 56

        var wavePoints: [[CGPoint]] = []
        wavePoints.reserveCapacity(ribbonCount)
        var ribbons: [(Path, Color, CGFloat, Double)] = []
        for r in 0..<ribbonCount {
            let frac = Double(r) / Double(ribbonCount - 1)
            let energy = periodicSample(state.bins, u: frac)
            let freq = 1.45 + frac * 2.85
            let speed = 1.15 + Double(r % 3) * 0.42
            let yBias = (frac - 0.5) * h * 0.14
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps + 1)
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let env = pow(sin(u * .pi), 0.78)
                let harmonic = sin(u * .pi * freq + state.phase * speed + frac * 2.8)
                    * cos(u * .pi * 1.35 - state.phase * 0.68 + frac * 1.7)
                    + 0.28 * sin(u * .pi * 4.2 - state.phase * 1.6 + frac * 4.0) * state.trebleEnergy
                let y = midY + yBias + harmonic * h * (0.15 + energy * 0.29) * env
                pts.append(CGPoint(x: u * w, y: y))
            }
            wavePoints.append(pts)
            let col = colors.interpolatedColor(at: frac)
            ribbons.append((smoothOpenPath(points: pts), col, CGFloat(1.15 + energy * 1.6), 0.52 + energy * 0.48))
        }

        // Translucent iridescent filled silk sheets stretched between adjacent harmonic wave curves!
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for r in 0..<(ribbonCount - 1) {
                let upper = wavePoints[r]
                let lower = wavePoints[r + 1]
                guard let first = upper.first else { continue }
                var veil = Path()
                veil.move(to: first)
                for p in upper.dropFirst() { veil.addLine(to: p) }
                for p in lower.reversed() { veil.addLine(to: p) }
                veil.closeSubpath()
                let frac = Double(r) / Double(ribbonCount - 2)
                let cA = colors.interpolatedColor(at: frac)
                let cB = colors.interpolatedColor(at: min(1.0, frac + 0.18))
                let veilOpacity = 0.085 + state.overallEnergy * 0.085
                layer.fill(
                    veil,
                    with: .linearGradient(
                        Gradient(colors: [cA.opacity(veilOpacity * 0.4), cA.opacity(veilOpacity), cB.opacity(veilOpacity), cB.opacity(veilOpacity * 0.4)]),
                        startPoint: CGPoint(x: 0, y: midY),
                        endPoint: CGPoint(x: w, y: midY)
                    )
                )
            }
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 15.0, opacity: 0.92) { layer in
            for (path, col, lw, alpha) in ribbons {
                layer.stroke(path, with: .color(col.opacity(alpha)), lineWidth: lw * 2.8)
            }
        }
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, item) in ribbons.enumerated() {
                strokeNeon(context: &layer, path: item.0, color: item.1.opacity(item.3), lineWidth: item.2, allowGlow: false, whiteCore: idx % 2 == 0 ? 0.85 : 0.42)
            }
            // Shimmering silk light motes gliding along hero folds
            for m in 0..<12 {
                let mf = Double(m) / 11.0
                let ri = m % ribbonCount
                let idx = min(steps, max(0, Int(((mf + state.phase * 0.08).truncatingRemainder(dividingBy: 1.0)) * Double(steps))))
                let pt = wavePoints[ri][idx]
                let rad = 2.0 + state.trebleEnergy * 3.0
                layer.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - rad, y: Double(pt.y) - rad, width: rad * 2, height: rad * 2)), with: .color(Color.white.opacity(0.75)))
            }
        }
    }

    // 22. Hố đen vũ trụ — Interstellar Gargantua: gravitational-lensed Einstein arches, seamless photon sphere, occluded accretion plasma & Doppler flare
    private static func drawBlackHole(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let minDim = min(Double(size.width), Double(size.height))
        let coreR = minDim * (0.128 + state.bassEnergy * 0.016)
        let tilt = -0.15 // Cinematic subtle oblique tilt

        // 1. Deep cosmic starfield + subtle floating plasma embers
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 64)
        drawFloatingEmbers(context: &context, size: size, state: state, colors: colors, count: 10, originYFraction: 0.78)

        // Helper to transform tilted disk coordinates cleanly
        let cosT = cos(tilt)
        let sinT = sin(tilt)
        @inline(__always)
        func tiltedPoint(localX: Double, localY: Double) -> CGPoint {
            CGPoint(x: cx + localX * cosT - localY * sinT, y: cy + localX * sinT + localY * cosT)
        }

        // 2. Build Upper & Lower Gravitational-Lensed Einstein Plasma Arches
        var einsteinUpperPaths: [(Path, Color, CGFloat)] = []
        var einsteinLowerPaths: [(Path, Color, CGFloat)] = []
        let archSegs = 48
        for layer in 0..<4 {
            let frac = Double(layer) / 3.0
            let archRx = coreR * (1.24 + frac * 0.44 + state.midEnergy * 0.10)
            let archRyTop = coreR * (1.14 + frac * 0.34 + state.bassEnergy * 0.10)
            let archRyBot = coreR * (1.05 + frac * 0.20 + state.bassEnergy * 0.06)

            var topPts: [CGPoint] = []
            var botPts: [CGPoint] = []
            topPts.reserveCapacity(archSegs + 1)
            botPts.reserveCapacity(archSegs + 1)
            for s in 0...archSegs {
                let u = Double(s) / Double(archSegs)
                let a = Double.pi + u * Double.pi
                let flare = periodicSample(state.bins, u: u) * coreR * 0.09 * sin(u * .pi)
                let lx = cos(a) * (archRx + flare)
                let lyTop = sin(a) * (archRyTop + flare * 1.1)
                topPts.append(tiltedPoint(localX: lx, localY: lyTop))

                let aBot = u * Double.pi
                let lxBot = cos(aBot) * (archRx * 0.94 + flare * 0.5)
                let lyBot = sin(aBot) * (archRyBot + flare * 0.5)
                botPts.append(tiltedPoint(localX: lxBot, localY: lyBot))
            }
            let col = colors.warmSpectrumColor(at: frac * 0.85)
            einsteinUpperPaths.append((smoothOpenPath(points: topPts), col.opacity(0.86 - frac * 0.44), CGFloat(2.4 - frac * 0.5)))
            einsteinLowerPaths.append((smoothOpenPath(points: botPts), col.opacity(0.58 - frac * 0.30), CGFloat(1.8 - frac * 0.4)))
        }

        // 3. Build Swirling Relativistic Accretion Disk split cleanly into BACK half (behind black sphere) & FRONT half (in front of black sphere!)
        struct DiskRibbon {
            let backPath: Path
            let frontPath: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
        }
        var diskRibbons: [DiskRibbon] = []
        let diskLayers = 8
        let halfSegs = 40
        for ring in 0..<diskLayers {
            let frac = Double(ring) / Double(diskLayers - 1)
            let rx = coreR * (1.42 + frac * 1.78 + state.overallEnergy * 0.25)
            let ry = rx * (0.24 + frac * 0.04)
            let spin = state.phase * (1.05 - frac * 0.55)

            var backPts: [CGPoint] = []
            var frontPts: [CGPoint] = []
            backPts.reserveCapacity(halfSegs + 1)
            frontPts.reserveCapacity(halfSegs + 1)

            for s in 0...halfSegs {
                let u = Double(s) / Double(halfSegs)
                // Back arc: pi .. 2*pi (sin <= 0, above horizon behind sphere)
                let tBack = Double.pi + u * Double.pi
                let waveBack = periodicSample(state.bins, u: u + spin * 0.08 + frac * 0.15)
                let drBack = waveBack * coreR * (0.14 + frac * 0.16)
                backPts.append(tiltedPoint(localX: cos(tBack) * (rx + drBack), localY: sin(tBack) * (ry + drBack * 0.26)))

                // Front arc: 0 .. pi (sin >= 0, crossing directly IN FRONT of the black sphere!)
                let tFront = u * Double.pi
                let waveFront = periodicSample(state.bins, u: u + spin * 0.08 + frac * 0.15)
                let drFront = waveFront * coreR * (0.14 + frac * 0.16)
                frontPts.append(tiltedPoint(localX: cos(tFront) * (rx + drFront), localY: sin(tFront) * (ry + drFront * 0.26)))
            }
            let col = colors.warmSpectrumColor(at: frac)
            let alpha = 0.95 - frac * 0.58
            let lw = CGFloat(3.4 - frac * 1.9 + state.bassEnergy * 1.1)
            diskRibbons.append(DiskRibbon(
                backPath: smoothOpenPath(points: backPts),
                frontPath: smoothOpenPath(points: frontPts),
                color: col,
                alpha: alpha,
                lw: lw
            ))
        }

        // 4. Seamless Periodic Photon Ring (100% smooth C1 loop — ZERO 4-o'clock notch!)
        var photonPts: [CGPoint] = []
        let photonSegs = 72
        photonPts.reserveCapacity(photonSegs)
        for i in 0..<photonSegs {
            let u = Double(i) / Double(photonSegs)
            let a = u * .pi * 2.0 - state.phase * 0.45
            let val = periodicSample(state.bins, u: u)
            let r = coreR * (1.035 + val * 0.115)
            photonPts.append(CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
        }
        let photonRing = smoothClosedPath(points: photonPts)

        // 5. Ambient Gravitational Glow Halo behind Gargantua
        let haloR = coreR * (3.1 + state.bassEnergy * 0.5)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(ellipseIn: CGRect(x: cx - haloR, y: cy - haloR * 0.68, width: haloR * 2, height: haloR * 1.36)),
                with: .radialGradient(
                    Gradient(colors: [colors.highlight.opacity(0.28), colors.primary.opacity(0.22), colors.secondary.opacity(0.10), Color.clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: CGFloat(coreR * 0.8),
                    endRadius: CGFloat(haloR)
                )
            )
        }

        // 6. PASS A (Behind Event Horizon): Metal Additive Bloom + Crisp Einstein Arches & Back Accretion Disk
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 18.0, opacity: 0.95) { layer in
            for (p, col, lw) in einsteinUpperPaths {
                layer.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: lw * 2.8, lineCap: .round))
            }
            for (p, col, lw) in einsteinLowerPaths {
                layer.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: lw * 2.4, lineCap: .round))
            }
            for d in diskRibbons {
                layer.stroke(d.backPath, with: .color(d.color.opacity(d.alpha)), style: StrokeStyle(lineWidth: d.lw * 2.8, lineCap: .round))
            }
            layer.stroke(photonRing, with: .color(colors.highlight), lineWidth: 6.5)
        }

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, item) in einsteinUpperPaths.enumerated() {
                strokeNeon(context: &layer, path: item.0, color: item.1, lineWidth: item.2 * 0.62, allowGlow: false, whiteCore: idx == 0 ? 0.90 : 0.40)
            }
            for item in einsteinLowerPaths {
                strokeNeon(context: &layer, path: item.0, color: item.1, lineWidth: item.2 * 0.55, allowGlow: false, whiteCore: 0.32)
            }
            for (idx, d) in diskRibbons.enumerated() {
                strokeNeon(context: &layer, path: d.backPath, color: d.color.opacity(d.alpha), lineWidth: d.lw * 0.65, allowGlow: false, whiteCore: idx < 2 ? 0.78 : 0.25)
            }
        }

        // 7. Pitch-Black Event Horizon Sphere (cleanly occludes back disk & arches!)
        let holeRect = CGRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2)
        context.fill(Path(ellipseIn: holeRect), with: .color(.black))

        // Razor-thin incandescent photon sphere edge clinging to the black shadow
        strokeNeon(context: &context, path: photonRing, color: colors.highlight, lineWidth: 1.65, allowGlow: false, whiteCore: 0.95)
        context.stroke(Path(ellipseIn: holeRect), with: .color(Color.white.opacity(0.75)), lineWidth: 1.1)

        // 8. PASS B (In Front of Event Horizon): Front Accretion Plasma Ribbon slicing heroically across the black core!
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.96) { layer in
            for d in diskRibbons {
                layer.stroke(d.frontPath, with: .color(d.color.opacity(min(1.0, d.alpha * 1.15))), style: StrokeStyle(lineWidth: d.lw * 3.0, lineCap: .round))
            }
        }
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, d) in diskRibbons.enumerated() {
                strokeNeon(
                    context: &layer,
                    path: d.frontPath,
                    color: d.color.opacity(min(1.0, d.alpha * 1.1)),
                    lineWidth: d.lw * 0.78,
                    allowGlow: false,
                    whiteCore: idx < 3 ? 0.92 : 0.35
                )
            }
        }

        // 9. Relativistic Doppler Beaming Flare on the approaching left wing of the accretion disk + orbiting glowing particles
        let dopplerPt = tiltedPoint(localX: -coreR * 1.48, localY: coreR * 0.08)
        drawOpticalFlare(
            context: &context,
            center: dopplerPt,
            radius: coreR * (0.34 + state.bassEnergy * 0.22),
            color: colors.highlight,
            intensity: 0.92 + state.bassEnergy * 0.45
        )
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for p in 0..<24 {
                let fp = Double(p)
                let orbitR = coreR * (1.38 + Double(p % 6) * 0.30)
                let angle = state.phase * (1.35 - Double(p % 5) * 0.16) + fp * 0.73
                let pt = tiltedPoint(localX: cos(angle) * orbitR, localY: sin(angle) * orbitR * 0.27)
                // Only draw particle if outside core or in front half
                let inFront = sin(angle) >= 0 || hypot(Double(pt.x) - cx, Double(pt.y) - cy) > coreR * 1.02
                guard inFront else { continue }
                let pr = 1.2 + Double(p % 3) * 0.85 + state.trebleEnergy * 1.1
                layer.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - pr, y: Double(pt.y) - pr, width: pr * 2, height: pr * 2)), with: .color(Color.white.opacity(0.88)))
            }
        }
    }

    // 23. Quỹ đạo hành tinh — 3D depth-occluded Celestial Astrolabe & Planetary Orrery (back arcs behind sun, front arcs in front!)
    private static func drawOrbitRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = min(Double(size.width), Double(size.height)) * 0.42
        let ringCount = 6

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 84)

        // Subtle engraved celestial astrolabe ring & compass ticks
        let astroR = maxR * 1.05
        context.stroke(
            Path(ellipseIn: CGRect(x: cx - astroR, y: cy - astroR, width: astroR * 2, height: astroR * 2)),
            with: .color(colors.highlight.opacity(0.14)),
            lineWidth: 0.9
        )
        var astroTicks = Path()
        for t in 0..<48 {
            let a = Double(t) / 48.0 * .pi * 2.0 + state.phase * 0.04
            let major = t % 6 == 0
            let r0 = astroR * (major ? 0.955 : 0.98)
            astroTicks.move(to: CGPoint(x: cx + cos(a) * r0, y: cy + sin(a) * r0))
            astroTicks.addLine(to: CGPoint(x: cx + cos(a) * astroR, y: cy + sin(a) * astroR))
        }
        context.stroke(astroTicks, with: .color(colors.highlight.opacity(0.18)), lineWidth: 0.85)

        struct OrbitSpec {
            let backPath: Path
            let frontPath: Path
            let satPos: CGPoint
            let satIsFront: Bool
            let tailPath: Path
            let col: Color
            let lw: CGFloat
            let satR: Double
            let hasRing: Bool
        }
        var orbits: [OrbitSpec] = []
        for r in 0..<ringCount {
            let frac = Double(r + 1) / Double(ringCount)
            let rx = maxR * (0.28 + frac * 0.72)
            let ry = rx * (0.30 + Double(r % 2) * 0.14)
            let tilt = -0.50 + Double(r) * 0.25 + sin(state.phase * 0.34 + Double(r)) * 0.07
            let cosT = cos(tilt)
            let sinT = sin(tilt)
            let energy = periodicSample(state.bins, u: frac)
            let scale = 1.0 + energy * 0.07

            func orbitPoint(_ angle: Double) -> CGPoint {
                let ex = cos(angle) * rx * scale
                let ey = sin(angle) * ry * scale
                return CGPoint(x: cx + ex * cosT - ey * sinT, y: cy + ex * sinT + ey * cosT)
            }

            // Back half (angle pi...2pi -> sin(a) <= 0, behind star) vs Front half (0...pi -> sin(a) >= 0, in front of star)
            var backPts: [CGPoint] = []
            var frontPts: [CGPoint] = []
            for s in 0...32 {
                let u = Double(s) / 32.0
                backPts.append(orbitPoint(.pi + u * .pi))
                frontPts.append(orbitPoint(u * .pi))
            }

            let satA = (state.phase * (1.02 + Double(ringCount - r) * 0.20) + Double(r) * 1.38).truncatingRemainder(dividingBy: .pi * 2.0)
            let normSatA = satA < 0 ? satA + .pi * 2.0 : satA
            let satIsFront = normSatA <= .pi
            var tailPts: [CGPoint] = []
            for k in 0...12 {
                tailPts.append(orbitPoint(normSatA - Double(k) * 0.055))
            }
            let col = colors.interpolatedColor(at: frac)
            orbits.append(OrbitSpec(
                backPath: smoothOpenPath(points: backPts),
                frontPath: smoothOpenPath(points: frontPts),
                satPos: tailPts[0],
                satIsFront: satIsFront,
                tailPath: smoothOpenPath(points: tailPts),
                col: col,
                lw: CGFloat(1.25 + energy * 1.45),
                satR: 4.2 + energy * 4.4,
                hasRing: r == 2 || r == 4
            ))
        }

        // 1) Back orbit halves + back planets (occluded behind central sun!)
        for o in orbits {
            context.stroke(o.backPath, with: .color(o.col.opacity(0.36)), lineWidth: o.lw * 0.85)
            if !o.satIsFront {
                context.stroke(o.tailPath, with: .color(colors.highlight.opacity(0.45)), lineWidth: 1.5)
                drawOpticalFlare(context: &context, center: o.satPos, radius: o.satR * 0.78, color: o.col, intensity: 0.60)
            }
        }

        // 2) Central radiant star sphere & corona
        let starR = maxR * (0.145 + state.bassEnergy * 0.048)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            let coronaR = starR * 2.6
            layer.fill(
                Path(ellipseIn: CGRect(x: cx - coronaR, y: cy - coronaR, width: coronaR * 2, height: coronaR * 2)),
                with: .radialGradient(
                    Gradient(colors: [colors.highlight.opacity(0.55), colors.primary.opacity(0.28), Color.clear]),
                    center: CGPoint(x: cx, y: cy),
                    startRadius: CGFloat(starR * 0.3),
                    endRadius: CGFloat(coronaR)
                )
            )
        }
        context.fill(
            Path(ellipseIn: CGRect(x: cx - starR, y: cy - starR, width: starR * 2, height: starR * 2)),
            with: .radialGradient(
                Gradient(colors: [.white, colors.highlight, colors.primary, colors.secondary.opacity(0.85)]),
                center: CGPoint(x: cx - starR * 0.2, y: cy - starR * 0.2),
                startRadius: 1,
                endRadius: CGFloat(starR)
            )
        )
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: starR * 1.25, color: colors.primary, intensity: 1.05 + state.bassEnergy * 0.35)

        // 3) Foreground orbit halves + front planets + Saturn-ring planets + additive bloom
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.90) { layer in
            for o in orbits {
                layer.stroke(o.frontPath, with: .color(o.col.opacity(0.82)), lineWidth: o.lw * 2.5)
                if o.satIsFront {
                    layer.stroke(o.tailPath, with: .color(colors.highlight), lineWidth: 4.5)
                }
            }
        }
        for o in orbits {
            strokeNeon(context: &context, path: o.frontPath, color: o.col.opacity(0.88), lineWidth: o.lw, allowGlow: false, whiteCore: 0.55)
            if o.satIsFront {
                strokeNeon(context: &context, path: o.tailPath, color: colors.highlight, lineWidth: 2.1, allowGlow: false, whiteCore: 0.94)
                if o.hasRing {
                    let ringRx = o.satR * 2.15
                    let ringRy = o.satR * 0.65
                    context.stroke(
                        Path(ellipseIn: CGRect(x: Double(o.satPos.x) - ringRx, y: Double(o.satPos.y) - ringRy, width: ringRx * 2, height: ringRy * 2)),
                        with: .color(colors.highlight.opacity(0.88)),
                        lineWidth: 1.3
                    )
                }
                drawOpticalFlare(context: &context, center: o.satPos, radius: o.satR, color: o.col, intensity: 0.98)
            }
        }
    }

    // 24. Đồng hồ VU cổ điển — Studio backlit dual-channel analog VU meters with warm glass glow & peak LEDs
    private static func drawClassicVU(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let isWide = w > h * 1.05

        let meterW: Double = isWide ? min(w * 0.43, 300.0) : min(w * 0.85, 344.0)
        let meterH: Double = isWide ? min(h * 0.46, 215.0) : min(h * 0.27, 182.0)
        let gap: Double = isWide ? min(w * 0.04, 24.0) : 18.0

        let rectL: CGRect
        let rectR: CGRect
        if isWide {
            let totalW = meterW * 2 + gap
            let x0 = (w - totalW) * 0.5
            let y0 = (h - meterH) * 0.5
            rectL = CGRect(x: x0, y: y0, width: meterW, height: meterH)
            rectR = CGRect(x: x0 + meterW + gap, y: y0, width: meterW, height: meterH)
        } else {
            let totalH = meterH * 2 + gap
            let x0 = (w - meterW) * 0.5
            let y0 = (h - totalH) * 0.5
            rectL = CGRect(x: x0, y: y0, width: meterW, height: meterH)
            rectR = CGRect(x: x0, y: y0 + meterH + gap, width: meterW, height: meterH)
        }

        drawSingleVUMeter(context: &context, size: size, rect: rectL, label: "L · CH1", level: state.vuLeft, peak: state.vuLeftPeak, colors: colors, allowGlow: allowGlow)
        drawSingleVUMeter(context: &context, size: size, rect: rectR, label: "R · CH2", level: state.vuRight, peak: state.vuRightPeak, colors: colors, allowGlow: allowGlow)
    }

    private static func drawSingleVUMeter(
        context: inout GraphicsContext,
        size: CGSize,
        rect: CGRect,
        label: String,
        level: Double,
        peak: Double,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let bezel = Path(roundedRect: rect, cornerRadius: 18)
        // Warm analog incandescent backlight face
        context.fill(
            bezel,
            with: .radialGradient(
                Gradient(colors: [
                    colors.highlight.opacity(0.28 + level * 0.14),
                    colors.primary.opacity(0.24),
                    colors.ambient.opacity(0.92),
                    Color(hex: "#08090F")
                ]),
                center: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.32),
                startRadius: 6,
                endRadius: max(rect.width, rect.height) * 0.82
            )
        )
        // Subtle studio top glass reflection highlight
        let glassRect = CGRect(x: rect.minX + 4, y: rect.minY + 3, width: rect.width - 8, height: rect.height * 0.34)
        context.fill(
            Path(roundedRect: glassRect, cornerRadius: 14),
            with: .linearGradient(
                Gradient(colors: [Color.white.opacity(0.11), Color.clear]),
                startPoint: CGPoint(x: glassRect.midX, y: glassRect.minY),
                endPoint: CGPoint(x: glassRect.midX, y: glassRect.maxY)
            )
        )
        context.stroke(bezel, with: .color(colors.primary.opacity(0.62)), lineWidth: 1.5)

        let pivot = CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.14)
        let arcR = min(Double(rect.width) * 0.44, Double(rect.height) * 0.92)
        let startA = -Double.pi * 0.76
        let endA = -Double.pi * 0.24
        let redStartA = startA + (endA - startA) * 0.72

        var normalArc = Path()
        normalArc.addArc(center: pivot, radius: CGFloat(arcR), startAngle: .radians(startA), endAngle: .radians(redStartA), clockwise: false)
        var redArc = Path()
        redArc.addArc(center: pivot, radius: CGFloat(arcR), startAngle: .radians(redStartA), endAngle: .radians(endA), clockwise: false)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 8.0, opacity: 0.75) { layer in
            layer.stroke(normalArc, with: .color(colors.highlight), lineWidth: 4.5)
            layer.stroke(redArc, with: .color(Color(hex: "#FF3B5C")), lineWidth: 5.5)
        }
        context.stroke(normalArc, with: .color(colors.highlight.opacity(0.88)), lineWidth: 2.0)
        context.stroke(redArc, with: .color(Color(hex: "#FF3B5C")), lineWidth: 3.2)

        let ticks = 15
        for t in 0...ticks {
            let f = Double(t) / Double(ticks)
            let a = startA + f * (endA - startA)
            let isMajor = t % 3 == 0
            let r0 = arcR - (isMajor ? 12.0 : 6.0)
            let r1 = arcR + (isMajor ? 3.5 : 1.0)
            var tick = Path()
            tick.move(to: CGPoint(x: Double(pivot.x) + cos(a) * r0, y: Double(pivot.y) + sin(a) * r0))
            tick.addLine(to: CGPoint(x: Double(pivot.x) + cos(a) * r1, y: Double(pivot.y) + sin(a) * r1))
            let tickColor = f >= 0.72 ? Color(hex: "#FF3B5C") : colors.highlight.opacity(isMajor ? 0.95 : 0.48)
            context.stroke(tick, with: .color(tickColor), lineWidth: isMajor ? 1.7 : 1.0)
        }

        // Peak LED indicator in top-right corner
        let peakHot = peak > 0.74
        let ledPt = CGPoint(x: rect.maxX - 18, y: rect.minY + 18)
        let ledRect = CGRect(x: ledPt.x - 4, y: ledPt.y - 4, width: 8, height: 8)
        context.fill(Path(ellipseIn: ledRect), with: .color(peakHot ? Color(hex: "#FF3B5C") : Color.white.opacity(0.16)))
        if peakHot {
            drawOpticalFlare(context: &context, center: ledPt, radius: 5.0, color: Color(hex: "#FF3B5C"), intensity: 1.0)
        }

        let peakA = startA + min(max(peak, 0.0), 1.0) * (endA - startA)
        let pkX = Double(pivot.x) + cos(peakA) * (arcR + 7.5)
        let pkY = Double(pivot.y) + sin(peakA) * (arcR + 7.5)
        context.fill(Path(ellipseIn: CGRect(x: pkX - 2.8, y: pkY - 2.8, width: 5.6, height: 5.6)), with: .color(peakHot ? Color(hex: "#FF3B5C") : colors.primary))

        let text = Text(label)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundColor(colors.highlight.opacity(0.88))
        context.draw(text, at: CGPoint(x: rect.minX + 36, y: rect.minY + 18))

        let vuLabel = Text("VU")
            .font(.system(size: 14, weight: .heavy, design: .serif))
            .foregroundColor(colors.primary.opacity(0.95))
        context.draw(vuLabel, at: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.14))

        // Illuminated damped analog needle clipped inside glass bezel
        let clampedLvl = min(max(level, 0.0), 1.02)
        let needleA = startA + clampedLvl * (endA - startA)
        let tipX = Double(pivot.x) + cos(needleA) * (arcR + 5.0)
        let tipY = Double(pivot.y) + sin(needleA) * (arcR + 5.0)
        let baseX = Double(pivot.x) + cos(needleA) * (arcR * 0.25)
        let baseY = Double(pivot.y) + sin(needleA) * (arcR * 0.25)

        var needle = Path()
        needle.move(to: CGPoint(x: baseX, y: baseY))
        needle.addLine(to: CGPoint(x: tipX, y: tipY))
        let needleColor = clampedLvl > 0.76 ? Color(hex: "#FF4D6D") : colors.highlight
        context.drawLayer { layer in
            layer.clip(to: bezel)
            strokeNeon(context: &layer, path: needle, color: needleColor, lineWidth: 2.1, allowGlow: allowGlow, whiteCore: 0.92)
        }
    }

    // MARK: 24. Layered 3D Paper Cut Diorama (Canvas Fallback)

    private static func drawPaperCut(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = size.width
        let h = size.height
        let t = Double(state.phase)
        let bass = Double(state.bassEnergy)
        let mid = Double(state.midEnergy)
        let treble = Double(state.trebleEnergy)
        let beat = Double(state.beatFlash)

        // 1. Warm backlit sky lightbox gradient
        let skyRect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(skyRect),
            with: .linearGradient(
                Gradient(colors: [colors.bgTop, colors.bgMid, colors.interpolatedColor(at: 0.1)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: h * 0.72)
            )
        )

        // 2. Backlit Sun / Moon Medallion + 3 concentric cut-paper rings
        let sunCenter = CGPoint(x: w * 0.5, y: h * 0.28 + CGFloat(bass * 6.0))
        let baseR = min(w, h) * CGFloat(0.11 + bass * 0.02 + beat * 0.01)
        for r in stride(from: 3, through: 1, by: -1) {
            let rr = baseR + CGFloat(r) * min(w, h) * 0.042
            let ringRect = CGRect(x: sunCenter.x - rr, y: sunCenter.y - rr, width: rr * 2, height: rr * 2)
            context.fill(Path(ellipseIn: ringRect), with: .color(colors.highlight.opacity(0.08 + Double(3 - r) * 0.04)))
            context.stroke(Path(ellipseIn: ringRect), with: .color(colors.highlight.opacity(0.24)), lineWidth: 1.2)
        }
        let sunRect = CGRect(x: sunCenter.x - baseR, y: sunCenter.y - baseR, width: baseR * 2, height: baseR * 2)
        context.fill(Path(ellipseIn: sunRect), with: .color(colors.highlight.opacity(0.95)))

        // 3. Six stacked cut-paper ridge layers with cast drop shadows & sunlit bevel edges
        let layerStops: [Double] = [0.05, 0.25, 0.45, 0.65, 0.84, 1.0]
        let steps = 42
        for i in 0..<6 {
            let fi = Double(i)
            let baseY = h * CGFloat(0.45 + fi * 0.088)
            var ridgePath = Path()
            ridgePath.move(to: CGPoint(x: -4, y: h + 4))
            var topEdge = Path()
            for s in 0...steps {
                let u = Double(s) / Double(steps)
                let x = CGFloat(u) * w
                let sym = abs(u - 0.5) * 1.9
                let bin = min(state.bins.count - 1, max(0, Int((max(0.04, 0.62 - fi * 0.10) + sym * 0.30) * Double(state.bins.count - 1))))
                let spec = state.bins.isEmpty ? 0.2 : Double(state.bins[bin])
                let bell = 0.42 + 0.58 * exp(-pow((u - 0.5) * 2.3, 2.0))
                let drift = t * (0.18 + fi * 0.05) * (i.isMultiple(of: 2) ? 1.0 : -1.0)
                let hill = sin(u * .pi * (1.7 + fi * 0.35) + fi * 1.7 + drift) * 14.0
                    + cos(u * .pi * (3.3 + fi * 0.4) - fi * 2.1 + drift * 0.6) * 7.0
                let lift = (spec * 28.0 + (i < 2 ? treble : (i < 4 ? mid : bass)) * 12.0) * bell
                let y = baseY - CGFloat(hill + lift)
                let pt = CGPoint(x: x, y: y)
                ridgePath.addLine(to: pt)
                if s == 0 { topEdge.move(to: pt) } else { topEdge.addLine(to: pt) }
            }
            ridgePath.addLine(to: CGPoint(x: w + 4, y: h + 4))
            ridgePath.closeSubpath()

            // Cast shadow onto rear paper layer
            context.drawLayer { shadowLayer in
                shadowLayer.addFilter(.shadow(color: .black.opacity(0.42), radius: 10 + CGFloat(i) * 1.5, x: 0, y: -4))
                shadowLayer.fill(ridgePath, with: .color(colors.interpolatedColor(at: layerStops[i]).opacity(0.96 - fi * 0.03)))
            }
            // Crisp backlit cardstock cut rim
            context.stroke(topEdge, with: .color(colors.highlight.opacity(0.32 - fi * 0.035)), lineWidth: 1.4)
        }
    }
}

// MARK: - OLED Full-Screen Audio Visualizer Experience

struct AudioVisualizerFullScreenView: View {
    var trackTitle: String
    var trackArtist: String? = nil
    var artworkImage: UIImage? = nil
    var accentColors: [Color] = []
    var isPlaying: Bool
    var currentTime: Double = 0
    var trackDuration: Double = 0
    var lyrics: [LyricLine] = []
    var spectrumProvider: () -> [Float]
    var waveformProvider: (() -> [Float])? = nil

    @Binding var preset: AudioVisualizerPreset
    @Binding var palette: AudioVisualizerPalette

    var onPrevious: () -> Void
    var onTogglePlay: () -> Void
    var onNext: () -> Void
    var onDismiss: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @AppStorage("meine.audio.vizUsePresetSignature") private var usePresetSignature: Bool = true
    @State private var showHUD: Bool = true
    @State private var showPresetGrid: Bool = false
    @State private var showPalettePicker: Bool = false
    @State private var showLyricOverlay: Bool = true
    @State private var autoCycleEnabled: Bool = false
    @State private var touchPoint: CGPoint = .zero
    @State private var touchTick: Int = 0
    @State private var lastDragRippleDate: TimeInterval = 0

    private var activeLyricText: String? {
        guard showLyricOverlay, !lyrics.isEmpty else { return nil }
        let idx = LyricParser.activeLineIndex(in: lyrics, at: currentTime)
        guard idx >= 0, idx < lyrics.count else { return nil }
        let txt = lyrics[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return txt.isEmpty ? nil : txt
    }

    private var playbackProgress: Double {
        guard trackDuration > 0.5 else { return 0.0 }
        return min(max(currentTime / trackDuration, 0.0), 1.0)
    }

    var body: some View {
        let resolved = usePresetSignature
            ? preset.signatureWorld(accentColors: accentColors)
            : palette.resolve(accentColors: accentColors)

        ZStack {
            // Full-bleed dark OLED visualizer canvas strictly bounded to viewport (never expands past screen width)
            resolved.bgBot
                .ignoresSafeArea()

            AudioVisualizerCanvasView(
                preset: preset,
                palette: palette,
                isPlaying: isPlaying,
                accentColors: accentColors,
                usePresetSignature: usePresetSignature,
                touchPoint: touchPoint,
                touchTick: touchTick,
                spectrumProvider: spectrumProvider,
                waveformProvider: waveformProvider
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        let now = Date.timeIntervalSinceReferenceDate
                        if now - lastDragRippleDate > 0.055 {
                            lastDragRippleDate = now
                            touchPoint = value.location
                            touchTick &+= 1
                        }
                    }
                    .onEnded { value in
                        let move = hypot(value.translation.width, value.translation.height)
                        touchPoint = value.location
                        touchTick &+= 1
                        if move < 12.0 {
                            withAnimation(MeineMotion.drawerSpring) {
                                if showPalettePicker {
                                    showPalettePicker = false
                                } else {
                                    showHUD.toggle()
                                }
                            }
                        }
                    }
            )

            // Airy shadow-floated synced current lyric line perched gracefully in the quiet upper sky
            if let lyricLine = activeLyricText {
                VStack {
                    Text(lyricLine)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.94))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.82), radius: 8, x: 0, y: 2)
                        .shadow(color: resolved.glowA.opacity(0.45), radius: 14, x: 0, y: 0)
                        .compatContentTransitionOpacity()
                        .padding(.horizontal, 28)
                        .padding(.top, showHUD ? 106 : 44)
                        .animation(MeineMotion.quickState, value: lyricLine)
                        .animation(MeineMotion.drawerSpring, value: showHUD)
                    Spacer()
                }
                .allowsHitTesting(false)
            }

            // Floating HUD (Frosted glass top card with progress rail + Bottom preset strip & transport)
            if showHUD {
                VStack(spacing: 0) {
                    topFloatingPill(resolved: resolved)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    Spacer()

                    if showPalettePicker {
                        paletteStrip(resolved: resolved)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    bottomHUD(resolved: resolved)
                        .padding(.bottom, 14)
                }
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .preferredColorScheme(.dark)
        .statusBarHidden(!showHUD)
        .sheet(isPresented: $showPresetGrid) {
            AudioVisualizerGridPickerSheet(
                selectedPreset: $preset,
                palette: palette,
                accentColors: accentColors,
                usePresetSignature: usePresetSignature
            )
        }
        .task(id: "\(autoCycleEnabled)-\(isPlaying)") {
            guard autoCycleEnabled && isPlaying else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, autoCycleEnabled, isPlaying else { break }
                withAnimation(MeineMotion.revealCurve) {
                    preset = preset.nextPreset
                }
            }
        }
    }

    // MARK: - Top Frosted Glass Card with Integrated Chromatic Progress Bar

    private func topFloatingPill(resolved: ResolvedVisualizerColors) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Group {
                    if let artworkImage {
                        Image(uiImage: artworkImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            LinearGradient(
                                colors: [resolved.stop0, resolved.stop2],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            Image(systemName: "music.note")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .frame(width: 38, height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                )

                VStack(alignment: .leading, spacing: 1) {
                    Text(trackTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let artist = trackArtist, !artist.isEmpty {
                        Text(artist)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.66))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                if !lyrics.isEmpty {
                    Button {
                        HapticTap.selection()
                        withAnimation(MeineMotion.quickState) {
                            showLyricOverlay.toggle()
                        }
                    } label: {
                        Image(systemName: showLyricOverlay ? "quote.bubble.fill" : "quote.bubble")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(showLyricOverlay ? resolved.stop0 : .white.opacity(0.72))
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.09), in: Circle())
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
                    .accessibilityLabel(showLyricOverlay ? "Ẩn lời bài hát" : "Hiện lời bài hát")
                }

                // "24" Grid Preset Selector Pill
                Button {
                    HapticTap.light()
                    showPresetGrid = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("\(AudioVisualizerPreset.allCases.count)")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Color.white.opacity(0.11), in: Capsule(style: .continuous))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8)
                    )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                .accessibilityLabel("Chọn trong \(AudioVisualizerPreset.allCases.count) hiệu ứng sóng nhạc")

                // Close Button
                Button {
                    HapticTap.light()
                    onDismiss?()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.11), in: Circle())
                        .overlay(
                            Circle()
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                        )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
                .accessibilityLabel("Đóng trình phát sóng nhạc")
            }

            // Razor-thin glowing playback progress rail tucked cleanly inside bottom of frosted card
            let progress = playbackProgress
            Canvas { ctx, sz in
                let railRect = CGRect(x: 0, y: 0, width: sz.width, height: sz.height)
                let r = sz.height * 0.5
                ctx.fill(Path(roundedRect: railRect, cornerRadius: r), with: .color(Color.white.opacity(0.15)))
                let fillW = max(progress > 0.001 ? sz.height * 2.2 : 0.0, sz.width * CGFloat(progress))
                if fillW > 0.5 {
                    let fillRect = CGRect(x: 0, y: 0, width: min(sz.width, fillW), height: sz.height)
                    ctx.fill(
                        Path(roundedRect: fillRect, cornerRadius: r),
                        with: .linearGradient(
                            Gradient(colors: [resolved.stop0, resolved.stop2, resolved.stop3]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: sz.width, y: 0)
                        )
                    )
                }
            }
            .frame(height: 3.2)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.black.opacity(0.46))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Inline Palette Picker Strip ("Màu gốc" Signature World + 8 Custom Palettes)

    private func paletteStrip(resolved: ResolvedVisualizerColors) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Signature per-preset world pill ("Màu gốc")
                Button {
                    HapticTap.selection()
                    withAnimation(MeineMotion.quickState) {
                        usePresetSignature = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [
                                        Color(hex: "#FF6B4A"),
                                        Color(hex: "#FF29A8"),
                                        Color(hex: "#9D4EDD"),
                                        Color(hex: "#2CEBFF"),
                                        Color(hex: "#1BFFCA"),
                                        Color(hex: "#FF6B4A")
                                    ],
                                    center: .center
                                )
                            )
                            .frame(width: 14, height: 14)
                        Text("Màu gốc")
                            .font(.caption.weight(usePresetSignature ? .bold : .medium))
                            .foregroundStyle(usePresetSignature ? .black : .white)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        Capsule(style: .continuous)
                            .fill(usePresetSignature ? Color.white : Color.white.opacity(0.12))
                    )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))

                ForEach(AudioVisualizerPalette.allCases) { item in
                    let cols = item.resolve(accentColors: accentColors)
                    let selected = !usePresetSignature && palette == item
                    Button {
                        HapticTap.selection()
                        withAnimation(MeineMotion.quickState) {
                            usePresetSignature = false
                            palette = item
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [cols.stop0, cols.stop2, cols.stop3],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 14, height: 14)
                            Text(item.shortTitle)
                                .font(.caption.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? .black : .white)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule(style: .continuous)
                                .fill(selected ? Color.white : Color.white.opacity(0.12))
                        )
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                }
            }
            .padding(.horizontal, 6)
        }
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.black.opacity(0.54))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(resolved.glowA.opacity(0.32), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Bottom Preset Pills & Transport Bar

    private func bottomHUD(resolved: ResolvedVisualizerColors) -> some View {
        VStack(spacing: 14) {
            // Centered horizontal preset pill bar
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AudioVisualizerPreset.allCases) { item in
                            let selected = item == preset
                            Button {
                                HapticTap.selection()
                                withAnimation(MeineMotion.pillSpring) {
                                    preset = item
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(selected ? .black : .white.opacity(0.84))
                                    Text(item.title)
                                        .font(.caption.weight(selected ? .bold : .medium))
                                        .foregroundStyle(selected ? .black : .white.opacity(0.88))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? Color.white : Color.white.opacity(0.10))
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            selected ? resolved.glowA.opacity(0.88) : Color.white.opacity(0.14),
                                            lineWidth: selected ? 1.4 : 0.75
                                        )
                                )
                                .shadow(color: selected ? resolved.glowA.opacity(0.55) : .clear, radius: 11)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.95))
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .onAppear {
                    proxy.scrollTo(preset, anchor: .center)
                }
                .compatOnChange(of: preset) { _, newValue in
                    withAnimation(MeineMotion.drawerSpring) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }

            // Transport Bar: Airy floating Palette, Previous, Play/Pause Ring, Next, Auto-Cycle
            HStack(spacing: 24) {
                Button {
                    HapticTap.selection()
                    withAnimation(MeineMotion.pillSpring) {
                        showPalettePicker.toggle()
                    }
                } label: {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(showPalettePicker ? resolved.glowA : .white.opacity(0.88))
                        .frame(width: 42, height: 42)
                        .background(
                            Circle()
                                .fill(showPalettePicker ? resolved.glowA.opacity(0.24) : Color.white.opacity(0.10))
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                                )
                        )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
                .accessibilityLabel("Bảng màu sóng nhạc")

                Button {
                    HapticTap.light()
                    onPrevious()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.90))
                .accessibilityLabel("Bài trước")

                // Sleek dark-glass Play/Pause ring with luminous chromatic rim & ambient radial halo
                Button {
                    HapticTap.medium()
                    onTogglePlay()
                } label: {
                    ZStack {
                        Circle()
                            .fill(resolved.glowA.opacity(0.18))
                            .frame(width: 68, height: 68)
                            .blur(radius: 12)

                        Circle()
                            .fill(Color.white.opacity(0.11))
                            .frame(width: 58, height: 58)
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [resolved.stop0.opacity(0.95), resolved.stop2.opacity(0.90), resolved.stop3.opacity(0.90)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.8
                                    )
                            )
                            .shadow(color: resolved.glowA.opacity(0.45), radius: 12)

                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 21, weight: .bold))
                            .foregroundStyle(.white)
                            .offset(x: isPlaying ? 0 : 1.5)
                    }
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
                .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát")

                Button {
                    HapticTap.light()
                    onNext()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.90))
                .accessibilityLabel("Bài kế tiếp")

                Button {
                    HapticTap.selection()
                    withAnimation(MeineMotion.quickState) {
                        autoCycleEnabled.toggle()
                    }
                } label: {
                    Image(systemName: autoCycleEnabled ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(autoCycleEnabled ? resolved.glowA : .white.opacity(0.88))
                        .frame(width: 42, height: 42)
                        .background(
                            Circle()
                                .fill(autoCycleEnabled ? resolved.glowA.opacity(0.24) : Color.white.opacity(0.10))
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                                )
                        )
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
                .accessibilityLabel(autoCycleEnabled ? "Tắt tự động đổi hiệu ứng" : "Bật tự động đổi hiệu ứng")
            }
            .padding(.top, 2)
        }
    }
}

// MARK: - 3-Column Visual Grid Picker Sheet (All 24 Presets)

struct AudioVisualizerGridPickerSheet: View {
    @Binding var selectedPreset: AudioVisualizerPreset
    var palette: AudioVisualizerPalette
    var accentColors: [Color] = []
    var usePresetSignature: Bool = true

    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(AudioVisualizerPreset.allCases.enumerated()), id: \.element.id) { index, item in
                        let isSelected = item == selectedPreset
                        let itemColors = usePresetSignature
                            ? item.signatureWorld(accentColors: accentColors)
                            : palette.resolve(accentColors: accentColors)
                        Button {
                            HapticTap.selection()
                            selectedPreset = item
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    AudioVisualizerPresetThumbnail(
                                        preset: item,
                                        palette: palette,
                                        accentColors: accentColors,
                                        usePresetSignature: usePresetSignature
                                    )
                                    .frame(height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? itemColors.glowA : Color.white.opacity(0.13),
                                                lineWidth: isSelected ? 2.0 : 0.8
                                            )
                                    )
                                    .shadow(color: isSelected ? itemColors.glowA.opacity(0.42) : .clear, radius: 8)

                                    HStack(spacing: 3) {
                                        Text("\(index + 1)")
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11, weight: .bold))
                                        }
                                    }
                                    .foregroundStyle(isSelected ? .black : .white.opacity(0.86))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isSelected ? itemColors.glowA : Color.black.opacity(0.62))
                                    )
                                    .padding(5)
                                }

                                Text(item.title)
                                    .font(.caption2.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? .white : .white.opacity(0.84))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(minHeight: 28, alignment: .top)
                            }
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
                    }
                }
                .padding(16)
            }
            .background(Color(hex: "#080A10").ignoresSafeArea())
            .navigationTitle("\(AudioVisualizerPreset.allCases.count) Hiệu ứng sóng nhạc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .compatPresentationDetents([.large])
    }
}
