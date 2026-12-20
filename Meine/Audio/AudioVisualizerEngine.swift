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

    var id: String { rawValue }

    var title: String {
        switch self {
        case .audioTunnel: return "Đường hầm âm thanh"
        case .prismBars: return "Thanh lăng trụ"
        case .mirrorHorizon: return "Chân trời gương"
        case .neonSkyline: return "Đường chân trời neon"
        case .liquidEQ: return "EQ chất lỏng"
        case .floatingCapsules: return "Viên nang nổi"
        case .solarHalo: return "Quầng sáng mặt trời"
        case .laserOscilloscope: return "Dao động ký laser"
        case .lissajousCurve: return "Đồ thị Lissajous"
        case .dnaHelix: return "Xoắn DNA"
        case .auroraRibbon: return "Sóng cực quang"
        case .pulseRings: return "Vòng tròn xung nhịp"
        case .nebulaParticles: return "Tinh vân hạt sáng"
        case .matrixLED: return "Ma trận LED"
        case .vinylSpectrum: return "Đĩa than quang phổ"
        case .duneWaves: return "Sóng cát Sahara"
        case .crystalShards: return "Tinh thể lăng kính"
        case .bassFireworks: return "Pháo hoa nhịp bass"
        case .sonarRadar: return "Radar sóng âm"
        case .cyberColumns: return "Cột đối xứng Cyber"
        case .harmonicSilk: return "Dải lụa Harmonic"
        case .blackHole: return "Hố đen vũ trụ"
        case .orbitRings: return "Quỹ đạo hành tinh"
        case .classicVU: return "Đồng hồ VU cổ điển"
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
        }
    }

    var defaultPalette: AudioVisualizerPalette {
        switch self {
        case .audioTunnel, .cyberColumns, .sonarRadar, .laserOscilloscope:
            return .neonCyber
        case .mirrorHorizon, .solarHalo, .duneWaves, .bassFireworks:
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

    var nextPreset: AudioVisualizerPreset {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .audioTunnel }
        return all[(idx + 1) % all.count]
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
                highlight: Color(hex: "#B8FBFF"),
                ambient: Color(hex: "#071422")
            )
        case .warmSunset:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#FF9E00"),
                secondary: Color(hex: "#FF4D6D"),
                tertiary: Color(hex: "#C9184A"),
                highlight: Color(hex: "#FFE184"),
                ambient: Color(hex: "#1E0B10")
            )
        case .aurora:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#00F5D4"),
                secondary: Color(hex: "#00BBF9"),
                tertiary: Color(hex: "#9B5DE5"),
                highlight: Color(hex: "#C7FFED"),
                ambient: Color(hex: "#071A1E")
            )
        case .goldNoir:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#F5D076"),
                secondary: Color(hex: "#D4AF37"),
                tertiary: Color(hex: "#9A6721"),
                highlight: Color(hex: "#FFF4CC"),
                ambient: Color(hex: "#18130A")
            )
        case .emerald:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#10B981"),
                secondary: Color(hex: "#34D399"),
                tertiary: Color(hex: "#06B6D4"),
                highlight: Color(hex: "#D1FAE5"),
                ambient: Color(hex: "#051914")
            )
        case .synthwavePink:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#FF007F"),
                secondary: Color(hex: "#9D4EDD"),
                tertiary: Color(hex: "#4CC9F0"),
                highlight: Color(hex: "#FFB3D9"),
                ambient: Color(hex: "#190721")
            )
        case .frostIce:
            return ResolvedVisualizerColors(
                primary: Color(hex: "#90E0EF"),
                secondary: Color(hex: "#00B4D8"),
                tertiary: Color(hex: "#4895EF"),
                highlight: Color(hex: "#ECFEFF"),
                ambient: Color(hex: "#071324")
            )
        case .albumAuto:
            let boosted = Self.boostForOLED(accentColors)
            return ResolvedVisualizerColors(
                primary: boosted[0],
                secondary: boosted[1],
                tertiary: boosted[2],
                highlight: boosted[3],
                ambient: boosted[2].opacity(0.22)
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
                let shiftedHue = (h + CGFloat(i) * (source.count < 3 ? 0.11 : 0.0)).truncatingRemainder(dividingBy: 1.0)
                let minBri: CGFloat = i == 3 ? 0.94 : 0.72
                let minSat: CGFloat = i == 3 ? 0.25 : 0.62
                let finalSat = i == 3 ? min(s, 0.42) : max(s, minSat)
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

    var spectrumStops: [Color] { [tertiary, secondary, primary, highlight] }
    var gradientColors: [Color] { [primary, secondary, tertiary] }

    func color(at fraction: Double) -> Color {
        interpolatedColor(at: fraction)
    }

    /// Smooth continuous interpolation across primary -> secondary -> tertiary -> primary for zero color banding.
    func interpolatedColor(at fraction: Double) -> Color {
        let f = min(max(fraction, 0.0), 1.0)
        if f < 0.5 {
            return Self.lerp(primary, secondary, t: f * 2.0)
        } else {
            return Self.lerp(secondary, tertiary, t: (f - 0.5) * 2.0)
        }
    }

    func warmSpectrumColor(at fraction: Double) -> Color {
        let f = min(max(fraction, 0.0), 1.0)
        if f < 0.34 {
            return Self.lerp(highlight, primary, t: f / 0.34)
        } else if f < 0.68 {
            return Self.lerp(primary, secondary, t: (f - 0.34) / 0.34)
        } else {
            return Self.lerp(secondary, tertiary, t: (f - 0.68) / 0.32)
        }
    }

    private static func lerp(_ a: Color, _ b: Color, t: Double) -> Color {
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

private struct VisualizerPulseRing {
    var radius: Double
    var alpha: Double
    var speed: Double
    var hueSlot: Int
}

private struct VisualizerSpark {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
    var life: Double
    var maxLife: Double
    var colorSlot: Int
}

private struct VisualizerStar {
    var angle: Double
    var depth: Double
    var speed: Double
    var size: Double
    var colorSlot: Int
}

private final class AudioVisualizerRuntimeState {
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

    var pulseRings: [VisualizerPulseRing]
    var sparks: [VisualizerSpark]
    var stars: [VisualizerStar]
    private var rngState: UInt64 = 0x5EED_C0DE_91A7_4421
    private var lastBurstPhase: Double = -10.0

    init() {
        bins = [Float](repeating: 0.06, count: Self.binCount)
        peaks = [Float](repeating: 0.06, count: Self.binCount)
        peakHold = [Float](repeating: 0.0, count: Self.binCount)
        waveform = [Float](repeating: 0.0, count: Self.waveCount)
        waveformRight = [Float](repeating: 0.0, count: Self.waveCount)

        pulseRings = (0..<10).map { i in
            VisualizerPulseRing(radius: Double(i) * 0.12, alpha: 0.0, speed: 0.42, hueSlot: i % 3)
        }
        sparks = (0..<48).map { i in
            VisualizerSpark(x: 0, y: 0, vx: 0, vy: 0, life: 0, maxLife: 1.0, colorSlot: i % 3)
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
            let v = 0.22
                + 0.52 * exp(-pow((f - 0.22) * 3.4, 2.0))
                + 0.36 * exp(-pow((f - 0.58) * 4.5, 2.0))
                + 0.24 * sin(f * 14.0 + 0.6) * sin(f * 14.0 + 0.6)
            let clamped = Float(min(max(v, 0.08), 0.96))
            bins[i] = clamped
            peaks[i] = min(1.0, clamped + 0.12)
        }
        for i in 0..<Self.waveCount {
            let t = Double(i) / Double(Self.waveCount - 1)
            let wL = sin(t * .pi * 6.0) * 0.55 + sin(t * .pi * 14.0 + 0.9) * 0.25
            let wR = cos(t * .pi * 4.0 + 0.4) * 0.50 + sin(t * .pi * 10.0) * 0.22
            waveform[i] = Float(wL)
            waveformRight[i] = Float(wR)
        }
        for i in 0..<pulseRings.count {
            pulseRings[i].radius = 0.12 + Double(i) * 0.11
            pulseRings[i].alpha = max(0.0, 0.9 - Double(i) * 0.11)
        }
        for i in 0..<sparks.count {
            let a = Double(i) / Double(sparks.count) * .pi * 2.0
            let r = 0.12 + Double(i % 7) * 0.045
            sparks[i].x = cos(a) * r
            sparks[i].y = sin(a) * r
            sparks[i].vx = cos(a) * 0.42
            sparks[i].vy = sin(a) * 0.42
            sparks[i].life = 0.55
            sparks[i].maxLife = 1.0
        }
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
            dt = min(max(now - lastUpdateTime, 1.0 / 120.0), 0.08)
        }
        lastUpdateTime = now

        let stepScale = dt * 60.0
        if isPlaying {
            phase += dt * (1.25 + overallEnergy * 1.4)
            vinylAngle += dt * (1.85 + bassEnergy * 0.65)
            radarAngle = (radarAngle + dt * (1.35 + midEnergy * 0.55)).truncatingRemainder(dividingBy: .pi * 2.0)
        }

        // Frame-rate independent attack/release coefficients
        let attackAlpha = Float(1.0 - pow(1.0 - 0.44, stepScale))
        let releaseAlpha = Float(1.0 - pow(1.0 - 0.14, stepScale))
        let peakDrop = Float(0.0085 * stepScale)

        let srcCount = rawSpectrum.count
        var bassSum: Double = 0
        var midSum: Double = 0
        var trebleSum: Double = 0

        for i in 0..<Self.binCount {
            let target: Float
            if !isPlaying {
                target = 0.04
            } else if srcCount >= 2 {
                let pos = Double(i) / Double(Self.binCount - 1) * Double(srcCount - 1)
                let i0 = min(Int(pos), srcCount - 1)
                let i1 = min(i0 + 1, srcCount - 1)
                let frac = pos - Double(i0)
                // Smooth cosine interpolation across 16-band DSP meter -> 64 crisp bins
                let mu = (1.0 - cos(frac * .pi)) * 0.5
                let interp = Double(rawSpectrum[i0]) * (1.0 - mu) + Double(rawSpectrum[i1]) * mu
                let harmonicMicro = 1.0 + 0.06 * sin(phase * 3.1 + Double(i) * 0.55)
                target = Float(min(max(interp * harmonicMicro, 0.03), 1.0))
            } else {
                // Organic standby pulse if tap is momentarily silent while playing
                let f = Double(i) / Double(Self.binCount - 1)
                let synth = 0.14 + 0.22 * abs(sin(phase * 2.1 + f * 5.0)) * (1.0 - f * 0.45)
                target = Float(min(max(synth, 0.04), 0.85))
            }

            let prev = bins[i]
            let coeff = target > prev ? attackAlpha : releaseAlpha
            let next = prev + (target - prev) * coeff
            bins[i] = next

            if next >= peaks[i] {
                peaks[i] = next
                peakHold[i] = 0.26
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

        bassEnergy = bassSum / 14.0
        midEnergy = midSum / 26.0
        trebleEnergy = trebleSum / 24.0
        overallEnergy = bassEnergy * 0.45 + midEnergy * 0.35 + trebleEnergy * 0.20

        let bassDelta = bassEnergy - smoothedBass
        smoothedBass += bassDelta * min(1.0, dt * 6.5)

        let isTransient = isPlaying && bassDelta > 0.065 && bassEnergy > 0.32 && (phase - lastBurstPhase) > 0.28
        if isTransient {
            beatFlash = min(1.0, beatFlash + 0.65)
            lastBurstPhase = phase
            spawnPulseRing()
            spawnFireworkBurst()
        } else {
            beatFlash = max(0.0, beatFlash - dt * 2.8)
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
            let amp = isPlaying ? (0.18 + overallEnergy * 0.85) : 0.03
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

        // Update pulse rings
        for i in 0..<pulseRings.count {
            if pulseRings[i].alpha > 0.005 {
                pulseRings[i].radius += dt * (pulseRings[i].speed + bassEnergy * 0.45)
                pulseRings[i].alpha = max(0.0, pulseRings[i].alpha - dt * 0.58)
            }
        }

        // Update sparks (bass fireworks)
        for i in 0..<sparks.count {
            if sparks[i].life > 0 {
                sparks[i].life = max(0, sparks[i].life - dt)
                sparks[i].x += sparks[i].vx * dt
                sparks[i].y += sparks[i].vy * dt
                sparks[i].vx *= pow(0.96, stepScale)
                sparks[i].vy = sparks[i].vy * pow(0.96, stepScale) + 0.16 * dt
            }
        }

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
            radius: 0.06,
            alpha: 0.95,
            speed: 0.34 + bassEnergy * 0.35,
            hueSlot: Int(phase * 3.0) % 3
        )
    }

    private func spawnFireworkBurst() {
        let originX = (nextUnitRandom() - 0.5) * 0.38
        let originY = (nextUnitRandom() - 0.5) * 0.28 - 0.05
        var spawned = 0
        for i in 0..<sparks.count where sparks[i].life <= 0.02 {
            let angle = (Double(spawned) / 14.0) * .pi * 2.0 + (nextUnitRandom() - 0.5) * 0.25
            let speed = 0.24 + nextUnitRandom() * 0.42 + bassEnergy * 0.35
            sparks[i] = VisualizerSpark(
                x: originX,
                y: originY,
                vx: cos(angle) * speed,
                vy: sin(angle) * speed,
                life: 0.65 + nextUnitRandom() * 0.45,
                maxLife: 1.1,
                colorSlot: (spawned + Int(phase * 5.0)) % 3
            )
            spawned += 1
            if spawned >= 14 { break }
        }
    }
}

// MARK: - ThermalGovernor-Throttled AudioVisualizerCanvasView

struct AudioVisualizerCanvasView: View {
    var preset: AudioVisualizerPreset
    var palette: AudioVisualizerPalette
    var isPlaying: Bool
    var accentColors: [Color] = []
    var spectrumProvider: () -> [Float]
    var waveformProvider: (() -> [Float])? = nil

    @Environment(\.scenePhase) private var scenePhase
    @State private var runtime = AudioVisualizerRuntimeState()

    private var targetInterval: TimeInterval {
        switch ThermalGovernor.shared.tier {
        case .nominal: return 1.0 / 60.0
        case .moderate: return 1.0 / 30.0
        case .throttled: return 1.0 / 20.0
        case .critical: return 1.0 / 12.0
        }
    }

    var body: some View {
        let activeTick = isPlaying && scenePhase == .active
        let tier = ThermalGovernor.shared.tier
        let allowGlow = (tier == .nominal || tier == .moderate)
        let resolvedColors = palette.resolve(accentColors: accentColors)

        TimelineView(.animation(minimumInterval: targetInterval, paused: !activeTick)) { timeline in
            Canvas { context, size in
                guard size.width > 4, size.height > 4 else { return }
                let now = timeline.date.timeIntervalSinceReferenceDate
                if activeTick {
                    runtime.step(
                        now: now,
                        isPlaying: true,
                        rawSpectrum: spectrumProvider(),
                        rawWaveform: waveformProvider?()
                    )
                } else if runtime.lastUpdateTime == 0 {
                    runtime.seedStaticPreview()
                    runtime.lastUpdateTime = now
                }
                AudioVisualizerRenderer.render(
                    preset: preset,
                    context: &context,
                    size: size,
                    state: runtime,
                    colors: resolvedColors,
                    allowGlow: allowGlow
                )
            }
        }
        .background(Color(hex: "#03040A"))
    }
}

// MARK: - Lightweight Static Thumbnail Preview for 24-Preset Grid Picker

struct AudioVisualizerPresetThumbnail: View {
    let preset: AudioVisualizerPreset
    let palette: AudioVisualizerPalette
    var accentColors: [Color] = []

    @State private var previewState: AudioVisualizerRuntimeState = {
        let s = AudioVisualizerRuntimeState()
        s.seedStaticPreview()
        return s
    }()

    var body: some View {
        let colors = palette.resolve(accentColors: accentColors)
        Canvas { context, size in
            guard size.width > 4, size.height > 4 else { return }
            AudioVisualizerRenderer.render(
                preset: preset,
                context: &context,
                size: size,
                state: previewState,
                colors: colors,
                allowGlow: true
            )
        }
        .background(Color(hex: "#03040A"))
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
        allowGlow: Bool
    ) {
        drawOLEDBase(context: &context, size: size, state: state, colors: colors)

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
        }
    }

    // MARK: - Optical Bloom, Periodic Sampling & Spline Primitives

    private static func drawOLEDBase(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors
    ) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(hex: "#020308"),
                    colors.ambient.opacity(0.65),
                    Color(hex: "#03040A")
                ]),
                startPoint: CGPoint(x: size.width * 0.5, y: 0),
                endPoint: CGPoint(x: size.width * 0.5, y: size.height)
            )
        )
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.48)
        let maxR = max(size.width, size.height) * (0.64 + state.bassEnergy * 0.16)
        let glowAlpha = 0.18 + state.overallEnergy * 0.16 + state.beatFlash * 0.08
        context.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [
                    colors.primary.opacity(glowAlpha),
                    colors.secondary.opacity(glowAlpha * 0.42),
                    colors.tertiary.opacity(glowAlpha * 0.20),
                    Color.clear
                ]),
                center: center,
                startRadius: 4,
                endRadius: maxR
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
            with: .color(color.opacity(0.88)),
            style: StrokeStyle(lineWidth: lineWidth * 1.35, lineCap: .round, lineJoin: .round)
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

    // 1. Đường hầm âm thanh — Blazing chromatic wireframe hyperspace vortex + central optical singularity
    private static func drawAudioTunnel(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = hypot(cx, cy) * 1.22
        let ringCount = 18
        let sides = 10
        let scroll = (state.phase * 0.78).truncatingRemainder(dividingBy: 1.0)

        // Subtle background deep-space star streaks
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 42)

        // Build all perspective polygon rings once so bloom + crisp core share identical paths
        struct RingSpec {
            let path: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
        }
        var rings: [RingSpec] = []
        rings.reserveCapacity(ringCount)
        var railPoints: [[CGPoint]] = Array(repeating: [], count: sides)

        for rIdx in 0..<ringCount {
            let norm = (Double(rIdx) + scroll) / Double(ringCount)
            let persp = pow(norm, 2.35)
            let energy = periodicSample(state.bins, u: Double(rIdx) / Double(ringCount))
            let radius = maxR * (0.032 + persp * (0.98 + state.bassEnergy * 0.24))
            let twist = state.phase * 0.24 + (1.0 - norm) * (1.55 + state.midEnergy * 0.95)

            var poly = Path()
            for s in 0...sides {
                let idx = s % sides
                let u = Double(idx) / Double(sides)
                let binBoost = periodicSample(state.bins, u: u + Double(rIdx) * 0.04)
                let angle = u * .pi * 2.0 + twist
                let wobble = 1.0 + binBoost * 0.14 * norm
                let pt = CGPoint(x: cx + cos(angle) * radius * wobble, y: cy + sin(angle) * radius * wobble)
                if s < sides { railPoints[idx].append(pt) }
                if s == 0 { poly.move(to: pt) } else { poly.addLine(to: pt) }
            }
            poly.closeSubpath()
            let hueShift = (norm * 1.15 + state.phase * 0.08).truncatingRemainder(dividingBy: 1.0)
            let ringColor = colors.interpolatedColor(at: hueShift)
            let alpha = min(1.0, 0.18 + pow(norm, 0.72) * 0.82)
            let lw = CGFloat(0.9 + norm * (2.6 + energy * 1.5))
            rings.append(RingSpec(path: poly, color: ringColor, alpha: alpha, lw: lw))
        }

        // Twisted radial depth rails connecting polygon vertices
        var railPaths: [(Path, Color)] = []
        for s in 0..<sides {
            let rail = smoothOpenPath(points: railPoints[s])
            let col = colors.interpolatedColor(at: Double(s) / Double(sides))
            railPaths.append((rail, col))
        }

        // Single-pass Metal Gaussian additive bloom for entire vortex
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.92) { layer in
            for (rail, col) in railPaths {
                layer.stroke(rail, with: .color(col.opacity(0.45)), lineWidth: 2.2)
            }
            for ring in rings {
                layer.stroke(
                    ring.path,
                    with: .color(ring.color.opacity(ring.alpha * 0.95)),
                    style: StrokeStyle(lineWidth: ring.lw * 2.4, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Crisp luminous rails + white-hot core rings
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (rail, col) in railPaths {
                layer.stroke(rail, with: .color(col.opacity(0.36)), lineWidth: 1.0)
            }
            for ring in rings {
                layer.stroke(
                    ring.path,
                    with: .color(ring.color.opacity(ring.alpha)),
                    style: StrokeStyle(lineWidth: ring.lw * 1.1, lineCap: .round, lineJoin: .round)
                )
                layer.stroke(
                    ring.path,
                    with: .color(Color.white.opacity(ring.alpha * 0.82)),
                    style: StrokeStyle(lineWidth: max(0.65, ring.lw * 0.38), lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Blazing central singularity star core
        let coreR = min(Double(size.width), Double(size.height)) * (0.048 + state.bassEnergy * 0.036 + state.beatFlash * 0.025)
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: coreR,
            color: colors.primary,
            intensity: 0.95 + state.bassEnergy * 0.45
        )
    }

    // 2. Thanh lăng trụ — Luminous glass spectrum prisms + glowing peak caps + perspective synth grid + mirror floor
    private static func drawPrismBars(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.62
        let barCount = 34
        let padX = w * 0.045
        let usableW = w - padX * 2
        let step = usableW / Double(barCount)
        let barW = max(3.2, step * 0.66)
        let maxBarH = h * 0.40

        // Starry atmospheric sky above horizon
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 48, maxYFraction: 0.60)

        // Glowing 3D perspective synth grid below horizon
        var grid = Path()
        let scrollOffset = (state.phase * 0.45).truncatingRemainder(dividingBy: 1.0)
        for row in 0..<9 {
            let t = (Double(row) + scrollOffset) / 9.0
            let y = horizonY + pow(t, 2.0) * (h - horizonY)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        let vpX = w * 0.5
        for col in -10...10 {
            let xTop = vpX + Double(col) * (w * 0.048)
            let xBot = vpX + Double(col) * (w * 0.195)
            grid.move(to: CGPoint(x: xTop, y: horizonY))
            grid.addLine(to: CGPoint(x: xBot, y: h))
        }
        context.stroke(
            grid,
            with: .linearGradient(
                Gradient(colors: [colors.primary.opacity(0.42), colors.tertiary.opacity(0.18), Color.clear]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            ),
            lineWidth: 0.9
        )

        struct BarSpec {
            let rect: CGRect
            let path: Path
            let capRect: CGRect
            let reflRect: CGRect
            let col: Color
            let topCol: Color
            let val: Double
        }
        var bars: [BarSpec] = []
        bars.reserveCapacity(barCount)
        for i in 0..<barCount {
            let u = Double(i) / Double(barCount - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.82))
            let val = Double(state.bins[binIdx])
            let peakVal = Double(state.peaks[binIdx])
            let bh = max(8.0, val * maxBarH)
            let x = padX + Double(i) * step + (step - barW) * 0.5
            let barRect = CGRect(x: x, y: horizonY - bh, width: barW, height: bh)
            let rounded = Path(roundedRect: barRect, cornerRadius: CGFloat(barW * 0.36))
            let peakY = horizonY - max(8.0, peakVal * maxBarH) - 6.5
            let capRect = CGRect(x: x, y: peakY, width: barW, height: 3.2)
            let reflH = bh * 0.48
            let reflRect = CGRect(x: x, y: horizonY + 3.0, width: barW, height: reflH)
            let col = colors.interpolatedColor(at: u)
            let topCol = colors.warmSpectrumColor(at: u * 0.7)
            bars.append(BarSpec(rect: barRect, path: rounded, capRect: capRect, reflRect: reflRect, col: col, topCol: topCol, val: val))
        }

        // Metal additive bloom behind bars + peak caps + horizon laser seam
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.85) { layer in
            for b in bars {
                layer.fill(b.path, with: .color(b.col.opacity(0.62 + b.val * 0.32)))
                layer.fill(Path(roundedRect: b.capRect, cornerRadius: 1.6), with: .color(Color.white.opacity(0.95)))
            }
            var seam = Path()
            seam.move(to: CGPoint(x: 0, y: horizonY))
            seam.addLine(to: CGPoint(x: w, y: horizonY))
            layer.stroke(seam, with: .color(colors.highlight.opacity(0.9)), lineWidth: 4.0)
        }

        // Mirror floor reflection (soft vertical falloff)
        for b in bars {
            let reflPath = Path(roundedRect: b.reflRect, cornerRadius: CGFloat(barW * 0.32))
            context.fill(
                reflPath,
                with: .linearGradient(
                    Gradient(colors: [b.col.opacity(0.40), b.col.opacity(0.10), Color.clear]),
                    startPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.minY),
                    endPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.maxY)
                )
            )
        }

        // Crisp glass-neon bars + inner white specular filament + glowing peak caps
        for b in bars {
            context.fill(
                b.path,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.95), b.topCol, b.col, colors.tertiary.opacity(0.75)]),
                    startPoint: CGPoint(x: b.rect.midX, y: b.rect.minY),
                    endPoint: CGPoint(x: b.rect.midX, y: b.rect.maxY)
                )
            )
            // Inner vertical glass highlight streak
            let innerW = max(1.0, barW * 0.24)
            let innerRect = CGRect(x: b.rect.midX - innerW * 0.5, y: b.rect.minY + 2, width: innerW, height: max(2, b.rect.height - 4))
            context.fill(
                Path(roundedRect: innerRect, cornerRadius: CGFloat(innerW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.78), Color.white.opacity(0.10)]),
                    startPoint: CGPoint(x: innerRect.midX, y: innerRect.minY),
                    endPoint: CGPoint(x: innerRect.midX, y: innerRect.maxY)
                )
            )
            context.fill(Path(roundedRect: b.capRect, cornerRadius: 1.6), with: .color(Color.white.opacity(0.96)))
        }

        // Crisp razor horizon beam
        var horizonBeam = Path()
        horizonBeam.move(to: CGPoint(x: 0, y: horizonY))
        horizonBeam.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(
            horizonBeam,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.primary, Color.white, colors.secondary, Color.clear]),
                startPoint: CGPoint(x: 0, y: horizonY),
                endPoint: CGPoint(x: w, y: horizonY)
            ),
            lineWidth: 1.8
        )
    }

    // 3. Chân trời gương — Symmetric blazing frequency mountain + optical center horizon flare + rising golden embers
    private static func drawMirrorHorizon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let midY = h * 0.50
        let totalBars = 56
        let padX = w * 0.035
        let step = (w - padX * 2) / Double(totalBars)
        let barW = max(2.2, step * 0.60)
        let maxHalfH = h * 0.35

        drawFloatingEmbers(context: &context, size: size, state: state, colors: colors, count: 28, originYFraction: 0.52)

        struct MirrorBar {
            let topRect: CGRect
            let botRect: CGRect
            let color: Color
            let val: Double
        }
        var bars: [MirrorBar] = []
        bars.reserveCapacity(totalBars)
        for i in 0..<totalBars {
            let u = Double(i) / Double(totalBars - 1)
            let mirrorDist = abs(u - 0.5) * 2.0
            let val = periodicSample(state.bins, u: mirrorDist * 0.5)
            let bell = 0.25 + 0.92 * pow(cos(mirrorDist * .pi * 0.46), 1.35)
            let bh = max(5.0, val * maxHalfH * bell)
            let x = padX + Double(i) * step + (step - barW) * 0.5
            let topRect = CGRect(x: x, y: midY - bh - 2.0, width: barW, height: bh)
            let botRect = CGRect(x: x, y: midY + 2.0, width: barW, height: bh * 0.80)
            let col = colors.warmSpectrumColor(at: mirrorDist)
            bars.append(MirrorBar(topRect: topRect, botRect: botRect, color: col, val: val))
        }

        // Single-pass additive optical bloom for bars + blazing horizon line
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 15.0, opacity: 0.90) { layer in
            for b in bars {
                layer.fill(Path(roundedRect: b.topRect, cornerRadius: CGFloat(barW * 0.5)), with: .color(b.color.opacity(0.75)))
                layer.fill(Path(roundedRect: b.botRect, cornerRadius: CGFloat(barW * 0.5)), with: .color(b.color.opacity(0.32)))
            }
            var hLine = Path()
            hLine.move(to: CGPoint(x: padX * 0.4, y: midY))
            hLine.addLine(to: CGPoint(x: w - padX * 0.4, y: midY))
            layer.stroke(hLine, with: .color(colors.highlight), lineWidth: 5.5)
        }

        // Crisp upper luminous bars + lower smooth mirror reflection
        for b in bars {
            context.fill(
                Path(roundedRect: b.topRect, cornerRadius: CGFloat(barW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.95), colors.highlight, b.color, colors.tertiary.opacity(0.85)]),
                    startPoint: CGPoint(x: b.topRect.midX, y: b.topRect.minY),
                    endPoint: CGPoint(x: b.topRect.midX, y: b.topRect.maxY)
                )
            )
            context.fill(
                Path(roundedRect: b.botRect, cornerRadius: CGFloat(barW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [b.color.opacity(0.68), b.color.opacity(0.18), Color.clear]),
                    startPoint: CGPoint(x: b.botRect.midX, y: b.botRect.minY),
                    endPoint: CGPoint(x: b.botRect.midX, y: b.botRect.maxY)
                )
            )
        }

        // Razor-white horizon energy line + center optical flare
        var line = Path()
        line.move(to: CGPoint(x: 0, y: midY))
        line.addLine(to: CGPoint(x: w, y: midY))
        context.stroke(
            line,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.primary, Color.white, colors.primary, Color.clear]),
                startPoint: CGPoint(x: 0, y: midY),
                endPoint: CGPoint(x: w, y: midY)
            ),
            lineWidth: 2.0
        )
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: w * 0.5, y: midY),
            radius: min(w, h) * (0.04 + state.bassEnergy * 0.03),
            color: colors.highlight,
            intensity: 0.85 + state.bassEnergy * 0.5
        )
    }

    // 4. Đường chân trời neon — Twilight starry sky + glowing sliced synth sun + lit neon skyscrapers + water reflection
    private static func drawNeonSkyline(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.57
        let sunR = min(w, h) * (0.23 + state.bassEnergy * 0.032)
        let sunCenter = CGPoint(x: w * 0.5, y: horizonY - sunR * 0.36)

        // Twilight sky gradient + stars above horizon
        let skyRect = CGRect(x: 0, y: 0, width: w, height: horizonY)
        context.fill(
            Path(skyRect),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#060414"), Color(hex: "#19072B"), colors.secondary.opacity(0.32)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: horizonY)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 60, maxYFraction: 0.53)

        // Retro glowing sliced sun (clipped to above horizon)
        let sunRect = CGRect(x: Double(sunCenter.x) - sunR, y: Double(sunCenter.y) - sunR, width: sunR * 2, height: sunR * 2)
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 24.0, opacity: 0.85) { layer in
            layer.clip(to: Path(skyRect))
            layer.fill(
                Path(ellipseIn: sunRect),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#FFF3B0"), colors.primary, colors.secondary]),
                    startPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) - sunR)),
                    endPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) + sunR))
                )
            )
        }
        context.drawLayer { layer in
            layer.clip(to: Path(skyRect))
            layer.fill(
                Path(ellipseIn: sunRect),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#FFF8D0"), Color(hex: "#FF9E2C"), colors.primary, colors.secondary]),
                    startPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) - sunR)),
                    endPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) + sunR))
                )
            )
            // Classic synthwave horizontal scanline slices across lower sun
            for slice in 0..<7 {
                let frac = Double(slice) / 7.0
                let cutY = Double(sunCenter.y) + sunR * (0.04 + frac * 0.78)
                let cutH = 1.8 + pow(frac, 1.3) * 5.2
                let cutRect = CGRect(x: Double(sunCenter.x) - sunR - 2, y: cutY, width: sunR * 2 + 4, height: cutH)
                layer.fill(Path(cutRect), with: .color(Color(hex: "#140622").opacity(0.92)))
            }
        }

        // Water sun reflection below horizon
        let waterRect = CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)
        context.fill(
            Path(waterRect),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#120624"), Color(hex: "#04050C")]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )
        for r in 0..<14 {
            let frac = Double(r) / 13.0
            let y = horizonY + 5.0 + pow(frac, 1.55) * (h - horizonY - 12.0)
            let span = sunR * (1.55 - frac * 1.15) * (0.85 + 0.15 * sin(state.phase * 2.8 + Double(r)))
            let drift = sin(state.phase * 2.2 + Double(r) * 1.3) * (6.0 + frac * 16.0)
            let barH = 2.2 + frac * 2.8
            let reflRect = CGRect(x: w * 0.5 - span * 0.5 + drift, y: y, width: max(8, span), height: barH)
            context.fill(
                Path(roundedRect: reflRect, cornerRadius: CGFloat(barH * 0.5)),
                with: .color(colors.primary.opacity((1.0 - frac * 0.72) * 0.42))
            )
        }

        // FFT-driven cyberpunk skyline buildings with lit neon windows & glowing outlines
        let buildingCount = 24
        let bStep = w / Double(buildingCount)
        struct BuildingSpec {
            let rect: CGRect
            let outline: Color
            let energy: Double
            let index: Int
        }
        var buildings: [BuildingSpec] = []
        buildings.reserveCapacity(buildingCount)
        for i in 0..<buildingCount {
            let u = Double(i) / Double(buildingCount - 1)
            let distCenter = abs(u - 0.5) * 2.0
            let energy = periodicSample(state.bins, u: u)
            // Keep center slightly lower so the glowing sun shines dramatically between towers
            let baseTall = 0.055 + pow(distCenter, 1.25) * 0.19
            let energyH = energy * h * (0.14 + distCenter * 0.12)
            let bh = max(16.0, h * baseTall + energyH)
            let x = Double(i) * bStep + 1.2
            let bw = max(5.0, bStep - 2.4)
            let rect = CGRect(x: x, y: horizonY - bh, width: bw, height: bh)
            let outline = i % 2 == 0 ? colors.primary : colors.tertiary
            buildings.append(BuildingSpec(rect: rect, outline: outline, energy: energy, index: i))
        }

        // Neon glow bloom for skyline rims + water reflections
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 10.0, opacity: 0.85) { layer in
            for b in buildings {
                layer.stroke(Path(b.rect), with: .color(b.outline.opacity(0.85)), lineWidth: 2.0)
            }
            var hBeam = Path()
            hBeam.move(to: CGPoint(x: 0, y: horizonY))
            hBeam.addLine(to: CGPoint(x: w, y: horizonY))
            layer.stroke(hBeam, with: .color(colors.tertiary), lineWidth: 4.5)
        }

        for b in buildings {
            // Silhouette tower body
            context.fill(
                Path(b.rect),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#0D0B1F"), Color(hex: "#050610")]),
                    startPoint: CGPoint(x: b.rect.midX, y: b.rect.minY),
                    endPoint: CGPoint(x: b.rect.midX, y: b.rect.maxY)
                )
            )
            context.stroke(Path(b.rect), with: .color(b.outline.opacity(0.88)), lineWidth: 1.1)

            // Luminous rooftop trim
            let roofRect = CGRect(x: b.rect.minX, y: b.rect.minY, width: b.rect.width, height: 2.4)
            context.fill(Path(roofRect), with: .color(Color.white.opacity(0.92)))

            // Tiny illuminated neon window rows
            let cols = max(1, min(3, Int(b.rect.width / 5.5)))
            let rows = max(2, min(10, Int(b.rect.height / 11.0)))
            let winW = max(1.8, (b.rect.width - Double(cols + 1) * 2.2) / Double(cols))
            for r in 0..<rows {
                for c in 0..<cols {
                    let seed = (b.index * 31 + r * 17 + c * 13) % 11
                    if seed < 6 {
                        let wx = b.rect.minX + 2.2 + Double(c) * (winW + 2.2)
                        let wy = b.rect.minY + 6.5 + Double(r) * 9.5
                        if wy + 4.0 < horizonY - 3.0 {
                            let winAlpha = 0.25 + b.energy * 0.65
                            let winCol = seed % 2 == 0 ? colors.tertiary : colors.highlight
                            context.fill(Path(CGRect(x: wx, y: wy, width: winW, height: 3.2)), with: .color(winCol.opacity(winAlpha)))
                        }
                    }
                }
            }

            // Shimmering skyline reflection in dark water
            let reflH = b.rect.height * 0.52
            let reflRect = CGRect(x: b.rect.minX, y: horizonY + 3.0, width: b.rect.width, height: reflH)
            context.fill(
                Path(reflRect),
                with: .linearGradient(
                    Gradient(colors: [b.outline.opacity(0.38), b.outline.opacity(0.08), Color.clear]),
                    startPoint: CGPoint(x: reflRect.midX, y: reflRect.minY),
                    endPoint: CGPoint(x: reflRect.midX, y: reflRect.maxY)
                )
            )
        }

        // Electric cyan-white horizon laser line
        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: horizonY))
        hLine.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(hLine, with: .color(Color.white.opacity(0.92)), lineWidth: 1.4)
    }

    // 5. EQ chất lỏng — 4 ultra-smooth luminous liquid ribbons + iridescent glass bubbles + crest glints
    private static func drawLiquidEQ(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let baseY = h * 0.65
        let layerColors: [Color] = [colors.tertiary, colors.secondary, colors.primary, colors.highlight]

        struct WaveSpec {
            let curve: Path
            let filled: Path
            let color: Color
            let peakPoint: CGPoint
            let idx: Int
        }
        var waves: [WaveSpec] = []
        for layer in 0..<4 {
            let pointsCount = 24
            var pts: [CGPoint] = []
            pts.reserveCapacity(pointsCount)
            let phaseShift = Double(layer) * 1.42
            let ampScale = h * (0.31 - Double(layer) * 0.036)
            let yOff = Double(layer) * 14.0
            var highestPt = CGPoint(x: w * 0.5, y: baseY)

            for i in 0..<pointsCount {
                let u = Double(i) / Double(pointsCount - 1)
                let env = pow(sin(u * .pi), 0.72)
                let val = periodicSample(state.bins, u: u + Double(layer) * 0.09)
                let harmonic = sin(u * .pi * (2.6 + Double(layer) * 0.55) + state.phase * (1.6 + Double(layer) * 0.35) + phaseShift) * 0.18
                let y = baseY + yOff - max(0.02, (val * 0.90 + 0.14 + harmonic)) * ampScale * (0.18 + 0.82 * env)
                let pt = CGPoint(x: u * w, y: y)
                pts.append(pt)
                if pt.y < highestPt.y { highestPt = pt }
            }
            let curve = smoothOpenPath(points: pts)
            var filled = curve
            filled.addLine(to: CGPoint(x: w, y: h))
            filled.addLine(to: CGPoint(x: 0, y: h))
            filled.closeSubpath()
            waves.append(WaveSpec(curve: curve, filled: filled, color: layerColors[layer], peakPoint: highestPt, idx: layer))
        }

        // Translucent volumetric fills
        for wv in waves {
            context.fill(
                wv.filled,
                with: .linearGradient(
                    Gradient(colors: [wv.color.opacity(0.42), wv.color.opacity(0.14), Color.clear]),
                    startPoint: CGPoint(x: w * 0.5, y: baseY - h * 0.32),
                    endPoint: CGPoint(x: w * 0.5, y: h)
                )
            )
        }

        // Metal additive Gaussian bloom on liquid wave crests
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.92) { layer in
            for wv in waves {
                layer.stroke(
                    wv.curve,
                    with: .color(wv.color.opacity(0.95)),
                    style: StrokeStyle(lineWidth: wv.idx == 3 ? 4.2 : 3.2, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Crisp liquid specular crest lines + white-hot edge highlight
        for wv in waves {
            strokeNeon(
                context: &context,
                path: wv.curve,
                color: wv.color,
                lineWidth: wv.idx == 3 ? 2.2 : 1.7,
                allowGlow: false,
                whiteCore: wv.idx >= 2 ? 0.85 : 0.45
            )
        }

        // Rising iridescent soap/glass bubbles with specular crescent highlights
        for b in 0..<24 {
            let seed = Double(b)
            let u = ((seed * 0.167 + sin(state.phase * 0.42 + seed) * 0.045) + 1.0).truncatingRemainder(dividingBy: 1.0)
            let rise = (state.phase * (0.12 + Double(b % 5) * 0.032) + seed * 0.23).truncatingRemainder(dividingBy: 1.0)
            let bx = w * (0.06 + u * 0.88)
            let by = baseY + h * 0.06 - rise * (h * 0.56)
            let r = 3.0 + Double(b % 5) * 2.1 + state.trebleEnergy * 3.8
            let alpha = sin(rise * .pi) * 0.78
            let rect = CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)
            let tint = colors.interpolatedColor(at: u)
            context.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(colors: [Color.clear, tint.opacity(alpha * 0.24), colors.highlight.opacity(alpha * 0.48)]),
                    center: CGPoint(x: bx, y: by),
                    startRadius: CGFloat(r * 0.15),
                    endRadius: CGFloat(r)
                )
            )
            context.stroke(Path(ellipseIn: rect), with: .color(colors.highlight.opacity(alpha * 0.88)), lineWidth: 1.0)
            // Tiny glass highlight crescent dot in top-left of bubble
            let specR = max(1.0, r * 0.24)
            let specRect = CGRect(x: bx - r * 0.45 - specR, y: by - r * 0.45 - specR, width: specR * 2, height: specR * 2)
            context.fill(Path(ellipseIn: specRect), with: .color(Color.white.opacity(alpha * 0.92)))
        }

        // 4-point star sparkles on highest wave crests
        if let frontWave = waves.last {
            drawOpticalFlare(
                context: &context,
                center: frontWave.peakPoint,
                radius: 7.0 + state.trebleEnergy * 6.0,
                color: colors.highlight,
                intensity: 0.75 + state.trebleEnergy * 0.5
            )
        }
    }

    // 6. Viên nang nổi — Glowing 3D luminous pills surfing a double-harmonic silk wave + glass floor bounce
    private static func drawFloatingCapsules(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let count = 32
        let padX = w * 0.045
        let step = (w - padX * 2) / Double(count)
        let capW = max(3.6, step * 0.56)

        // Subtle glass-floor ambient bounce glow at bottom
        let floorY = h * 0.82
        context.fill(
            Path(CGRect(x: 0, y: h * 0.68, width: w, height: h * 0.32)),
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.primary.opacity(0.10 + state.bassEnergy * 0.08), colors.secondary.opacity(0.06)]),
                startPoint: CGPoint(x: w * 0.5, y: h * 0.68),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // Guiding smooth glowing silk wave
        var guidePts: [CGPoint] = []
        for i in 0...40 {
            let u = Double(i) / 40.0
            let x = padX + u * (w - padX * 2)
            let y = h * 0.48 + sin(u * .pi * 2.4 + state.phase * 1.45) * h * 0.11
            guidePts.append(CGPoint(x: x, y: y))
        }
        let guideSpline = smoothOpenPath(points: guidePts)

        struct CapsuleSpec {
            let rect: CGRect
            let path: Path
            let color: Color
            let topColor: Color
            let val: Double
            let x: Double
        }
        var capsules: [CapsuleSpec] = []
        capsules.reserveCapacity(count)
        for i in 0..<count {
            let u = Double(i) / Double(count - 1)
            let val = periodicSample(state.bins, u: u)
            let x = padX + Double(i) * step + (step - capW) * 0.5
            let crestY = h * 0.48 + sin(u * .pi * 2.4 + state.phase * 1.45) * h * 0.11
            let capH = max(capW * 1.6, 18.0 + val * h * 0.38)
            let rect = CGRect(x: x, y: crestY - capH * 0.5, width: capW, height: capH)
            let path = Path(roundedRect: rect, cornerRadius: CGFloat(capW * 0.5))
            let col = colors.warmSpectrumColor(at: u)
            let topCol = colors.interpolatedColor(at: max(0.0, u - 0.15))
            capsules.append(CapsuleSpec(rect: rect, path: path, color: col, topColor: topCol, val: val, x: x + capW * 0.5))
        }

        // Metal additive bloom behind all floating capsules & guiding ribbon
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.90) { layer in
            layer.stroke(guideSpline, with: .color(colors.primary.opacity(0.65)), lineWidth: 3.0)
            for cap in capsules {
                layer.fill(cap.path, with: .color(cap.color.opacity(0.70 + cap.val * 0.30)))
            }
        }

        context.stroke(
            guideSpline,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.highlight.opacity(0.55), colors.primary.opacity(0.55), Color.clear]),
                startPoint: CGPoint(x: padX, y: h * 0.48),
                endPoint: CGPoint(x: w - padX, y: h * 0.48)
            ),
            lineWidth: 1.4
        )

        // Crisp 3D glowing pills + white specular core + faint floor reflection dot
        for cap in capsules {
            context.fill(
                cap.path,
                with: .linearGradient(
                    Gradient(colors: [Color.white.opacity(0.95), cap.topColor, cap.color, colors.tertiary.opacity(0.85)]),
                    startPoint: CGPoint(x: cap.rect.midX, y: cap.rect.minY),
                    endPoint: CGPoint(x: cap.rect.midX, y: cap.rect.maxY)
                )
            )
            // Specular highlight rod inside each capsule
            let coreW = max(1.0, capW * 0.28)
            let coreRect = CGRect(x: cap.rect.midX - coreW * 0.5, y: cap.rect.minY + capW * 0.35, width: coreW, height: max(2.0, cap.rect.height - capW * 0.7))
            context.fill(Path(roundedRect: coreRect, cornerRadius: CGFloat(coreW * 0.5)), with: .color(Color.white.opacity(0.75)))

            // Soft reflection bounce on floor
            let bounceR = capW * (1.2 + cap.val * 1.6)
            let bounceRect = CGRect(x: cap.x - bounceR, y: floorY - bounceR * 0.25, width: bounceR * 2, height: bounceR * 0.5)
            context.fill(Path(ellipseIn: bounceRect), with: .color(cap.color.opacity(0.14 + cap.val * 0.16)))
        }
    }

    // 7. Quầng sáng mặt trời — Periodic seamless molten solar corona + radial energy aura + optical bloom
    private static func drawSolarHalo(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let baseR = min(Double(size.width), Double(size.height)) * (0.16 + state.bassEnergy * 0.045)
        let rayCount = 72

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 55)

        // Seamless periodic corona ring spline
        var coronaPts: [CGPoint] = []
        coronaPts.reserveCapacity(rayCount)
        for i in 0..<rayCount {
            let u = Double(i) / Double(rayCount)
            let angle = u * .pi * 2.0 + state.phase * 0.16
            let val = periodicSample(state.bins, u: u)
            let r = baseR * (1.18 + val * 1.15)
            coronaPts.append(CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r))
        }
        let coronaCurve = smoothClosedPath(points: coronaPts)

        // Additive Metal bloom pass for sun + rays + corona ribbon
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 18.0, opacity: 0.94) { layer in
            layer.stroke(coronaCurve, with: .color(colors.primary.opacity(0.85)), lineWidth: 5.0)
            for i in 0..<rayCount {
                let u = Double(i) / Double(rayCount)
                let angle = u * .pi * 2.0 + state.phase * 0.16
                let val = periodicSample(state.bins, u: u)
                let rayLen = baseR * (0.28 + val * 1.55)
                var ray = Path()
                ray.move(to: CGPoint(x: cx + cos(angle) * baseR, y: cy + sin(angle) * baseR))
                ray.addLine(to: CGPoint(x: cx + cos(angle) * (baseR + rayLen), y: cy + sin(angle) * (baseR + rayLen)))
                layer.stroke(ray, with: .color(colors.warmSpectrumColor(at: val).opacity(0.85)), style: StrokeStyle(lineWidth: CGFloat(2.4 + val * 3.0), lineCap: .round))
            }
            let sunRect = CGRect(x: cx - baseR * 1.15, y: cy - baseR * 1.15, width: baseR * 2.3, height: baseR * 2.3)
            layer.fill(Path(ellipseIn: sunRect), with: .color(colors.highlight))
        }

        // Crisp corona rays
        for i in 0..<rayCount {
            let u = Double(i) / Double(rayCount)
            let angle = u * .pi * 2.0 + state.phase * 0.16
            let val = periodicSample(state.bins, u: u)
            let rayLen = baseR * (0.25 + val * 1.50)
            let inner = CGPoint(x: cx + cos(angle) * (baseR * 1.01), y: cy + sin(angle) * (baseR * 1.01))
            let outer = CGPoint(x: cx + cos(angle) * (baseR + rayLen), y: cy + sin(angle) * (baseR + rayLen))
            var ray = Path()
            ray.move(to: inner); ray.addLine(to: outer)
            let col = colors.warmSpectrumColor(at: 1.0 - val * 0.8)
            context.stroke(
                ray,
                with: .linearGradient(
                    Gradient(colors: [Color.white, colors.highlight, col, Color.clear]),
                    startPoint: inner,
                    endPoint: outer
                ),
                style: StrokeStyle(lineWidth: CGFloat(1.6 + val * 2.4), lineCap: .round)
            )
        }

        strokeNeon(context: &context, path: coronaCurve, color: colors.highlight, lineWidth: 1.6, allowGlow: false, whiteCore: 0.72)

        // Blazing molten solar core
        let coreRect = CGRect(x: cx - baseR, y: cy - baseR, width: baseR * 2, height: baseR * 2)
        context.fill(
            Path(ellipseIn: coreRect),
            with: .radialGradient(
                Gradient(colors: [Color.white, colors.highlight, colors.primary, colors.secondary.opacity(0.9)]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 1,
                endRadius: CGFloat(baseR)
            )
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
        context.stroke(grid, with: .color(colors.primary.opacity(0.10)), lineWidth: 0.7)

        let traces: [(offset: Double, amp: Double, color: Color, right: Bool, lw: CGFloat)] = [
            (-h * 0.11, h * 0.22, colors.tertiary, true, 1.5),
            (h * 0.11, h * 0.22, colors.secondary, false, 1.6),
            (0.0, h * 0.30, colors.primary, false, 2.3)
        ]

        let n = AudioVisualizerRuntimeState.waveCount
        var paths: [(Path, Color, CGFloat, CGPoint)] = []
        for (tIdx, trace) in traces.enumerated() {
            var pts: [CGPoint] = []
            pts.reserveCapacity(n)
            for i in 0..<n {
                let u = Double(i) / Double(n - 1)
                let sample = Double(trace.right ? state.waveformRight[i] : state.waveform[i])
                let harmonic = tIdx == 1 ? sin(u * .pi * 10.0 + state.phase * 4.2) * 0.14 * state.trebleEnergy : 0.0
                pts.append(CGPoint(x: u * w, y: midY + trace.offset + (sample + harmonic) * trace.amp))
            }
            let scanIdx = Int(((state.phase * 0.35).truncatingRemainder(dividingBy: 1.0)) * Double(n - 1))
            paths.append((smoothOpenPath(points: pts), trace.color, trace.lw, pts[min(n - 1, max(0, scanIdx))]))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.94) { layer in
            for (p, col, lw, _) in paths {
                layer.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: lw * 2.8, lineCap: .round, lineJoin: .round))
            }
        }

        for (idx, item) in paths.enumerated() {
            strokeNeon(context: &context, path: item.0, color: item.1, lineWidth: item.2, allowGlow: false, whiteCore: idx == 2 ? 0.92 : 0.65)
        }
        if let mainHead = paths.last {
            drawOpticalFlare(context: &context, center: mainHead.3, radius: 7.5 + state.bassEnergy * 5.0, color: colors.primary, intensity: 1.0)
        }
    }

    // 9. Đồ thị Lissajous — 6-layer phosphor-trail 3D stereo plasma ribbons + blazing star flares
    private static func drawLissajousCurve(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let radius = min(Double(size.width), Double(size.height)) * (0.35 + state.bassEnergy * 0.075)
        let steps = 160
        let aFreq = 3.0
        let bFreq = 2.0
        let delta = state.phase * 0.82 + state.midEnergy * 1.25

        struct RibbonSpec {
            let path: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
        }
        var ribbons: [RibbonSpec] = []
        let ribbonCount = 6
        for ribbon in 0..<ribbonCount {
            let frac = Double(ribbon) / Double(ribbonCount - 1)
            let rScale = 1.0 - frac * 0.22
            let phaseOff = Double(ribbon) * 0.16
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps)
            for i in 0..<steps {
                let u = Double(i) / Double(steps)
                let t = u * .pi * 2.0
                let mod = 1.0 + (periodicSample(state.bins, u: u) - 0.25) * 0.22
                let x = cx + sin(aFreq * t + delta + phaseOff) * radius * rScale * mod
                let y = cy + sin(bFreq * t + phaseOff * 0.65) * radius * rScale * mod
                pts.append(CGPoint(x: x, y: y))
            }
            let path = smoothClosedPath(points: pts)
            let col = colors.interpolatedColor(at: frac)
            let alpha = 1.0 - frac * 0.68
            let lw = CGFloat(2.4 - frac * 1.1)
            ribbons.append(RibbonSpec(path: path, color: col, alpha: alpha, lw: lw))
        }

        // Rich additive Metal bloom pass for entire stereo Lissajous web
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 16.0, opacity: 0.95) { layer in
            for r in ribbons {
                layer.stroke(r.path, with: .color(r.color.opacity(r.alpha)), style: StrokeStyle(lineWidth: r.lw * 2.8, lineCap: .round, lineJoin: .round))
            }
        }

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, r) in ribbons.reversed().enumerated() {
                let isHero = idx == ribbons.count - 1
                strokeNeon(
                    context: &layer,
                    path: r.path,
                    color: r.color.opacity(r.alpha),
                    lineWidth: r.lw,
                    allowGlow: false,
                    whiteCore: isHero ? 0.92 : 0.48
                )
            }
        }

        // Blazing optical star flares gliding along harmonic crests
        for k in 0..<6 {
            let t = state.phase * 1.15 + Double(k) * (.pi / 3.0)
            let nx = cx + sin(aFreq * t + delta) * radius
            let ny = cy + sin(bFreq * t) * radius
            let flareCol = colors.interpolatedColor(at: Double(k) / 5.0)
            drawOpticalFlare(
                context: &context,
                center: CGPoint(x: nx, y: ny),
                radius: 5.5 + state.bassEnergy * 5.0,
                color: flareCol,
                intensity: 0.85 + state.trebleEnergy * 0.45
            )
        }
    }

    // 10. Xoắn DNA — Rotating 3D double-helix with luminous base-pair rungs, glass spheres, and bloom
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
        let rungs = 26
        let topY = h * 0.13
        let botY = h * 0.87
        let maxAmp = min(w * 0.34, 150.0) * (0.85 + state.bassEnergy * 0.28)

        var ptsA: [CGPoint] = []
        var ptsB: [CGPoint] = []
        struct RungSpec {
            let pA: CGPoint
            let pB: CGPoint
            let depth: Double
            let val: Double
        }
        var rungSpecs: [RungSpec] = []
        for i in 0..<rungs {
            let frac = Double(i) / Double(rungs - 1)
            let y = topY + frac * (botY - topY)
            let theta = frac * .pi * 3.4 + state.phase * 2.0
            let binVal = periodicSample(state.bins, u: frac)
            let amp = maxAmp * (0.70 + binVal * 0.48)
            let pA = CGPoint(x: cx + sin(theta) * amp, y: y)
            let pB = CGPoint(x: cx - sin(theta) * amp, y: y)
            ptsA.append(pA)
            ptsB.append(pB)
            rungSpecs.append(RungSpec(pA: pA, pB: pB, depth: cos(theta), val: binVal))
        }
        let strandA = smoothOpenPath(points: ptsA)
        let strandB = smoothOpenPath(points: ptsB)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.90) { layer in
            for r in rungSpecs {
                var line = Path(); line.move(to: r.pA); line.addLine(to: r.pB)
                layer.stroke(line, with: .color(colors.highlight.opacity(0.65)), lineWidth: CGFloat(2.0 + r.val * 2.5))
            }
            layer.stroke(strandA, with: .color(colors.primary), lineWidth: 5.5)
            layer.stroke(strandB, with: .color(colors.secondary), lineWidth: 5.5)
        }

        for r in rungSpecs {
            var rung = Path(); rung.move(to: r.pA); rung.addLine(to: r.pB)
            context.stroke(
                rung,
                with: .linearGradient(
                    Gradient(colors: [colors.primary, Color.white.opacity(0.9), colors.secondary]),
                    startPoint: r.pA,
                    endPoint: r.pB
                ),
                style: StrokeStyle(lineWidth: CGFloat(1.3 + r.val * 2.2), lineCap: .round)
            )
            let rA = 3.2 + (r.depth + 1.0) * 2.6 + r.val * 2.0
            let rB = 3.2 + (1.0 - r.depth) * 2.6 + r.val * 2.0
            context.fill(
                Path(ellipseIn: CGRect(x: Double(r.pA.x) - rA, y: Double(r.pA.y) - rA, width: rA * 2, height: rA * 2)),
                with: .radialGradient(Gradient(colors: [.white, colors.primary]), center: r.pA, startRadius: 0.5, endRadius: CGFloat(rA))
            )
            context.fill(
                Path(ellipseIn: CGRect(x: Double(r.pB.x) - rB, y: Double(r.pB.y) - rB, width: rB * 2, height: rB * 2)),
                with: .radialGradient(Gradient(colors: [.white, colors.secondary]), center: r.pB, startRadius: 0.5, endRadius: CGFloat(rB))
            )
        }

        strokeNeon(context: &context, path: strandA, color: colors.primary, lineWidth: 2.2, allowGlow: false, whiteCore: 0.85)
        strokeNeon(context: &context, path: strandB, color: colors.secondary, lineWidth: 2.2, allowGlow: false, whiteCore: 0.85)
    }

    // 11. Sóng cực quang — Luminous flowing Arctic aurora curtains over starry night sky
    private static func drawAuroraRibbon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 70)

        let ribbons = 3
        let cols = 44
        var ridges: [(Path, Color)] = []

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for r in 0..<ribbons {
                let baseY = h * (0.44 + Double(r) * 0.11)
                let colW = w / Double(cols)
                var ridgePts: [CGPoint] = []
                let tint = r == 0 ? colors.primary : (r == 1 ? colors.secondary : colors.tertiary)

                for c in 0..<cols {
                    let u = Double(c) / Double(cols - 1)
                    let energy = periodicSample(state.bins, u: u + Double(r) * 0.14)
                    let sway = sin(u * .pi * 2.8 + state.phase * (1.1 + Double(r) * 0.32) + Double(r) * 1.45)
                        + 0.35 * cos(u * .pi * 5.2 - state.phase * 0.8)
                    let curtainH = h * (0.18 + energy * 0.36)
                    let bottomY = baseY + sway * h * 0.065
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

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.88) { layer in
            for (ridge, tint) in ridges {
                layer.stroke(ridge, with: .color(tint.opacity(0.85)), lineWidth: 5.0)
            }
        }
        for (ridge, tint) in ridges {
            strokeNeon(context: &context, path: ridge, color: tint, lineWidth: 1.6, allowGlow: false, whiteCore: 0.72)
        }
    }

    // 12. Vòng tròn xung nhịp — Periodic beat-reactive plasma shockwaves + radiant pulse core
    private static func drawPulseRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = hypot(cx, cy) * 0.90

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 40)

        var ringPaths: [(Path, Color, CGFloat)] = []
        let segs = 72
        for k in 0..<5 {
            let frac = Double(k + 1) / 5.0
            let baseR = maxR * (0.13 + frac * 0.62)
            var pts: [CGPoint] = []
            pts.reserveCapacity(segs)
            for s in 0..<segs {
                let u = Double(s) / Double(segs)
                let angle = u * .pi * 2.0 + state.phase * (0.18 * (k % 2 == 0 ? 1 : -1))
                let val = periodicSample(state.bins, u: u + Double(k) * 0.12)
                let r = baseR * (1.0 + val * 0.14)
                pts.append(CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r))
            }
            let col = colors.interpolatedColor(at: frac)
            ringPaths.append((smoothClosedPath(points: pts), col.opacity(0.45 + (1.0 - frac) * 0.55), CGFloat(1.4 + state.bassEnergy * 2.2)))
        }
        for ring in state.pulseRings where ring.alpha > 0.01 {
            let r = ring.radius * maxR
            let col = ring.hueSlot == 0 ? colors.highlight : (ring.hueSlot == 1 ? colors.primary : colors.secondary)
            ringPaths.append((Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), col.opacity(ring.alpha), 2.4))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.92) { layer in
            for (path, col, lw) in ringPaths {
                layer.stroke(path, with: .color(col), lineWidth: lw * 2.5)
            }
        }
        for (path, col, lw) in ringPaths {
            strokeNeon(context: &context, path: path, color: col, lineWidth: lw, allowGlow: false, whiteCore: 0.78)
        }

        let coreR = maxR * (0.068 + state.bassEnergy * 0.055 + state.beatFlash * 0.03)
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: coreR,
            color: colors.primary,
            intensity: 0.95 + state.beatFlash * 0.45
        )
    }

    // 13. Tinh vân hạt sáng — Deep cosmic nebula glow clouds + 3D warp star streaks with additive optical bloom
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

        // Additive bloom warp streaks + bright stars
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 10.0, opacity: 0.85) { layer in
            for (idx, star) in state.stars.enumerated() {
                let invZ = 1.0 / max(0.08, star.depth)
                let r = min(maxR * 1.12, invZ * maxR * 0.14)
                let boost = periodicSample(state.bins, u: Double(idx) / Double(state.stars.count))
                let angle = star.angle + state.phase * 0.10
                let px = cx + cos(angle) * r
                let py = cy + sin(angle) * r
                let tailR = max(0.0, r - (16.0 + boost * 48.0) * (1.0 - star.depth))
                var streak = Path()
                streak.move(to: CGPoint(x: cx + cos(angle) * tailR, y: cy + sin(angle) * tailR))
                streak.addLine(to: CGPoint(x: px, y: py))
                let col = colors.interpolatedColor(at: Double(idx % 12) / 11.0)
                let alpha = min(1.0, (1.0 - star.depth) * 1.25)
                layer.stroke(streak, with: .color(col.opacity(alpha)), style: StrokeStyle(lineWidth: CGFloat(star.size * 1.8), lineCap: .round))
            }
        }

        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, star) in state.stars.enumerated() {
                let invZ = 1.0 / max(0.08, star.depth)
                let r = min(maxR * 1.12, invZ * maxR * 0.14)
                let boost = periodicSample(state.bins, u: Double(idx) / Double(state.stars.count))
                let angle = star.angle + state.phase * 0.10
                let px = cx + cos(angle) * r
                let py = cy + sin(angle) * r
                let tailR = max(0.0, r - (14.0 + boost * 44.0) * (1.0 - star.depth))
                let tx = cx + cos(angle) * tailR
                let ty = cy + sin(angle) * tailR
                let col = colors.interpolatedColor(at: Double(idx % 12) / 11.0)
                let alpha = min(1.0, (1.0 - star.depth) * 1.25)

                var streak = Path()
                streak.move(to: CGPoint(x: tx, y: ty))
                streak.addLine(to: CGPoint(x: px, y: py))
                layer.stroke(
                    streak,
                    with: .linearGradient(Gradient(colors: [Color.clear, col.opacity(alpha), Color.white.opacity(alpha)]), startPoint: CGPoint(x: tx, y: ty), endPoint: CGPoint(x: px, y: py)),
                    style: StrokeStyle(lineWidth: CGFloat(star.size * 0.9), lineCap: .round)
                )
                let dotR = star.size * (0.65 + (1.0 - star.depth) * 1.45 + boost * 1.1)
                layer.fill(Path(ellipseIn: CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)), with: .color(Color.white.opacity(alpha)))
            }
        }

        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: min(Double(size.width), Double(size.height)) * (0.032 + state.bassEnergy * 0.025),
            color: colors.primary,
            intensity: 0.78 + state.bassEnergy * 0.45
        )
    }

    // 14. Ma trận LED — Studio backlit LED matrix with bloomed active cells + glowing peak caps + mirror reflection
    private static func drawMatrixLED(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cols = 18
        let rows = 18
        let padX = w * 0.06
        let padY = h * 0.17
        let gridW = w - padX * 2
        let gridH = h * 0.56
        let cellW = gridW / Double(cols)
        let cellH = gridH / Double(rows)
        let gapX = max(2.2, cellW * 0.22)
        let gapY = max(2.2, cellH * 0.25)

        struct LitCell {
            let path: Path
            let color: Color
            let isPeak: Bool
        }
        var litCells: [LitCell] = []
        litCells.reserveCapacity(cols * rows)

        for c in 0..<cols {
            let u = Double(c) / Double(cols - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.85))
            let level = Double(state.bins[binIdx])
            let peak = Double(state.peaks[binIdx])
            let litRows = Int((level * Double(rows)).rounded())
            let peakRow = min(rows - 1, max(0, Int((peak * Double(rows)).rounded())))

            for r in 0..<rows {
                let frac = Double(r) / Double(rows - 1)
                let x = padX + Double(c) * cellW + gapX * 0.5
                let y = padY + Double(rows - 1 - r) * cellH + gapY * 0.5
                let rect = CGRect(x: x, y: y, width: max(2.0, cellW - gapX), height: max(2.0, cellH - gapY))
                let path = Path(roundedRect: rect, cornerRadius: 2.6)
                let rowColor = colors.warmSpectrumColor(at: 1.0 - frac)

                if r < litRows {
                    litCells.append(LitCell(path: path, color: rowColor, isPeak: r == litRows - 1))
                } else if r == peakRow && peak > 0.06 {
                    litCells.append(LitCell(path: path, color: Color.white, isPeak: true))
                } else {
                    context.fill(path, with: .color(Color.white.opacity(0.048)))
                }
            }
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 11.0, opacity: 0.88) { layer in
            for cell in litCells {
                layer.fill(cell.path, with: .color(cell.color.opacity(cell.isPeak ? 1.0 : 0.72)))
            }
        }
        for cell in litCells {
            context.fill(cell.path, with: .color(cell.color))
            if cell.isPeak {
                context.stroke(cell.path, with: .color(Color.white.opacity(0.85)), lineWidth: 0.9)
            }
        }

        // Subtle console floor mirror reflection beneath the LED bank
        let baseFloorY = padY + gridH + 8.0
        for c in 0..<cols {
            let u = Double(c) / Double(cols - 1)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1) * 0.85))
            let level = Double(state.bins[binIdx])
            let x = padX + Double(c) * cellW + gapX * 0.5
            let reflH = max(4.0, level * h * 0.14)
            let reflRect = CGRect(x: x, y: baseFloorY, width: max(2.0, cellW - gapX), height: reflH)
            context.fill(
                Path(roundedRect: reflRect, cornerRadius: 2.2),
                with: .linearGradient(
                    Gradient(colors: [colors.primary.opacity(0.32), Color.clear]),
                    startPoint: CGPoint(x: reflRect.midX, y: reflRect.minY),
                    endPoint: CGPoint(x: reflRect.midX, y: reflRect.maxY)
                )
            )
        }
    }

    // 15. Đĩa than quang phổ — Metallic vinyl disc + periodic zero-seam glowing radial spectrum + iridescent sheen
    private static func drawVinylSpectrum(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let discR = min(Double(size.width), Double(size.height)) * 0.255
        let spikes = 72

        // Periodic seamless smooth outer aura contour + radial bars
        var auraPts: [CGPoint] = []
        auraPts.reserveCapacity(spikes)
        var spikeSpecs: [(CGPoint, CGPoint, Color, Double)] = []
        spikeSpecs.reserveCapacity(spikes)
        for i in 0..<spikes {
            let u = Double(i) / Double(spikes)
            let angle = u * .pi * 2.0 + state.vinylAngle * 0.18
            let val = periodicSample(state.bins, u: u)
            let len = discR * (0.08 + val * 0.66)
            let p0 = CGPoint(x: cx + cos(angle) * (discR * 1.03), y: cy + sin(angle) * (discR * 1.03))
            let p1 = CGPoint(x: cx + cos(angle) * (discR * 1.03 + len), y: cy + sin(angle) * (discR * 1.03 + len))
            auraPts.append(CGPoint(x: cx + cos(angle) * (discR * 1.05 + len * 1.06), y: cy + sin(angle) * (discR * 1.05 + len * 1.06)))
            let col = colors.interpolatedColor(at: u)
            spikeSpecs.append((p0, p1, col, val))
        }
        let auraPath = smoothClosedPath(points: auraPts)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.90) { layer in
            layer.stroke(auraPath, with: .color(colors.primary.opacity(0.65)), lineWidth: 3.5)
            for (p0, p1, col, val) in spikeSpecs {
                var ray = Path(); ray.move(to: p0); ray.addLine(to: p1)
                layer.stroke(ray, with: .color(col.opacity(0.85)), style: StrokeStyle(lineWidth: CGFloat(2.4 + val * 1.8), lineCap: .round))
            }
        }

        for (p0, p1, col, val) in spikeSpecs {
            var spike = Path(); spike.move(to: p0); spike.addLine(to: p1)
            context.stroke(
                spike,
                with: .linearGradient(Gradient(colors: [col, colors.highlight, Color.white.opacity(0.9)]), startPoint: p0, endPoint: p1),
                style: StrokeStyle(lineWidth: CGFloat(1.9 + val * 1.2), lineCap: .round)
            )
        }
        context.stroke(auraPath, with: .color(colors.highlight.opacity(0.42)), lineWidth: 1.0)

        // Matte obsidian audiophile vinyl body
        let discRect = CGRect(x: cx - discR, y: cy - discR, width: discR * 2, height: discR * 2)
        context.fill(
            Path(ellipseIn: discRect),
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#1F222E"), Color(hex: "#08090E"), Color(hex: "#141722"), Color(hex: "#0A0B10")]),
                center: CGPoint(x: cx, y: cy),
                startRadius: CGFloat(discR * 0.25),
                endRadius: CGFloat(discR)
            )
        )
        // Micro-grooves
        for g in 1...11 {
            let gr = discR * (0.37 + Double(g) * 0.055)
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - gr, y: cy - gr, width: gr * 2, height: gr * 2)),
                with: .color(Color.white.opacity(g % 3 == 0 ? 0.11 : 0.05)),
                lineWidth: 0.7
            )
        }
        // Rotating dual iridescent light-sheen wedges on vinyl surface
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for sheen in 0..<2 {
                let a0 = state.vinylAngle + Double(sheen) * .pi
                var arc = Path()
                arc.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(discR * 0.67), startAngle: .radians(a0), endAngle: .radians(a0 + 0.52), clockwise: false)
                layer.stroke(arc, with: .color(colors.highlight.opacity(0.22)), style: StrokeStyle(lineWidth: CGFloat(discR * 0.42), lineCap: .butt))
            }
        }
        strokeNeon(context: &context, path: Path(ellipseIn: discRect), color: colors.primary, lineWidth: 1.5, allowGlow: false, whiteCore: 0.45)

        // Center record label + metallic spindle ring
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
        context.stroke(Path(ellipseIn: labelRect), with: .color(Color.white.opacity(0.75)), lineWidth: 1.2)
        let spindleR = discR * 0.065
        context.fill(Path(ellipseIn: CGRect(x: cx - spindleR, y: cy - spindleR, width: spindleR * 2, height: spindleR * 2)), with: .color(Color(hex: "#04050A")))
    }

    // 16. Sóng cát Sahara — Smooth twilight desert waveform dunes under starry sky with warm horizon haze
    private static func drawDuneWaves(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 55, maxYFraction: 0.48)
        drawFloatingEmbers(context: &context, size: size, state: state, colors: colors, count: 20, originYFraction: 0.62)

        let layers = 6
        let samples = 36
        var ridges: [(Path, Path, Color, Double, Int)] = []

        for l in 0..<layers {
            let frac = Double(l) / Double(layers - 1)
            let baseY = h * (0.36 + frac * 0.44)
            let amp = h * (0.07 + (1.0 - frac * 0.42) * 0.14)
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

    // 17. Tinh thể lăng kính — Periodic holographic diamond crystal lotus with specular facets & bloom
    private static func drawCrystalShards(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let baseR = min(Double(size.width), Double(size.height)) * 0.14
        let shardCount = 16

        struct ShardSpec {
            let leftFacet: Path
            let rightFacet: Path
            let outline: Path
            let col: Color
            let val: Double
        }
        var shards: [ShardSpec] = []
        shards.reserveCapacity(shardCount)
        for i in 0..<shardCount {
            let u = Double(i) / Double(shardCount)
            let angle = u * .pi * 2.0 + state.phase * 0.20
            let spread = (.pi / Double(shardCount)) * 0.82
            let val = periodicSample(state.bins, u: u)
            let tipR = baseR * (1.60 + val * 2.10 + state.trebleEnergy * 0.45)
            let midR = baseR * (0.94 + val * 0.55)

            let inner = CGPoint(x: cx + cos(angle) * (baseR * 0.28), y: cy + sin(angle) * (baseR * 0.28))
            let left = CGPoint(x: cx + cos(angle - spread) * midR, y: cy + sin(angle - spread) * midR)
            let tip = CGPoint(x: cx + cos(angle) * tipR, y: cy + sin(angle) * tipR)
            let right = CGPoint(x: cx + cos(angle + spread) * midR, y: cy + sin(angle + spread) * midR)

            var lf = Path(); lf.move(to: inner); lf.addLine(to: left); lf.addLine(to: tip); lf.closeSubpath()
            var rf = Path(); rf.move(to: inner); rf.addLine(to: tip); rf.addLine(to: right); rf.closeSubpath()
            var out = Path(); out.move(to: inner); out.addLine(to: left); out.addLine(to: tip); out.addLine(to: right); out.closeSubpath()
            shards.append(ShardSpec(leftFacet: lf, rightFacet: rf, outline: out, col: colors.interpolatedColor(at: u), val: val))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.90) { layer in
            for sh in shards {
                layer.stroke(sh.outline, with: .color(sh.col.opacity(0.9)), lineWidth: 2.8)
            }
        }
        for sh in shards {
            context.fill(sh.leftFacet, with: .color(sh.col.opacity(0.32 + sh.val * 0.40)))
            context.fill(sh.rightFacet, with: .color(colors.tertiary.opacity(0.24 + sh.val * 0.30)))
            strokeNeon(context: &context, path: sh.outline, color: sh.col, lineWidth: 1.2, allowGlow: false, whiteCore: 0.85)
        }
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: baseR * 0.52, color: colors.highlight, intensity: 0.95 + state.bassEnergy * 0.4)
    }

    // 18. Pháo hoa nhịp bass — Blooming radial chrysanthemum fireworks + ballistic spark trails + optical flashes
    private static func drawBassFireworks(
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
        let scale = min(w, h)

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 48)

        let petals = 32
        var petalPaths: [(Path, Color, Double, CGPoint)] = []
        for i in 0..<petals {
            let u = Double(i) / Double(petals)
            let a = u * .pi * 2.0 + state.phase * 0.28
            let val = periodicSample(state.bins, u: u)
            let r0 = scale * 0.045
            let r1 = scale * (0.14 + val * 0.30 + state.beatFlash * 0.10)
            let p0 = CGPoint(x: cx + cos(a) * r0, y: cy + sin(a) * r0)
            let p1 = CGPoint(x: cx + cos(a) * r1, y: cy + sin(a) * r1)
            var arc = Path(); arc.move(to: p0); arc.addLine(to: p1)
            petalPaths.append((arc, colors.warmSpectrumColor(at: u), val, p1))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.95) { layer in
            for (arc, col, val, _) in petalPaths {
                layer.stroke(arc, with: .color(col.opacity(0.65 + val * 0.35)), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
            }
            for s in state.sparks where s.life > 0.01 {
                let ratio = min(1.0, s.life / max(0.1, s.maxLife))
                let px = cx + s.x * scale
                let py = cy + s.y * scale
                let tx = cx + (s.x - s.vx * 0.085) * scale
                let ty = cy + (s.y - s.vy * 0.085) * scale
                let col = s.colorSlot == 0 ? colors.highlight : (s.colorSlot == 1 ? colors.primary : colors.secondary)
                var trail = Path(); trail.move(to: CGPoint(x: tx, y: ty)); trail.addLine(to: CGPoint(x: px, y: py))
                layer.stroke(trail, with: .color(col.opacity(ratio)), style: StrokeStyle(lineWidth: CGFloat(2.5 + ratio * 2.4), lineCap: .round))
            }
        }

        for (arc, col, val, tip) in petalPaths {
            strokeNeon(context: &context, path: arc, color: col.opacity(0.45 + val * 0.55), lineWidth: 1.7, allowGlow: false, whiteCore: 0.78)
            let r = 1.6 + val * 2.4
            context.fill(Path(ellipseIn: CGRect(x: Double(tip.x) - r, y: Double(tip.y) - r, width: r * 2, height: r * 2)), with: .color(Color.white.opacity(0.85)))
        }
        for s in state.sparks where s.life > 0.01 {
            let ratio = min(1.0, s.life / max(0.1, s.maxLife))
            let px = cx + s.x * scale
            let py = cy + s.y * scale
            let tx = cx + (s.x - s.vx * 0.085) * scale
            let ty = cy + (s.y - s.vy * 0.085) * scale
            let col = s.colorSlot == 0 ? colors.highlight : (s.colorSlot == 1 ? colors.primary : colors.secondary)
            var trail = Path(); trail.move(to: CGPoint(x: tx, y: ty)); trail.addLine(to: CGPoint(x: px, y: py))
            strokeNeon(context: &context, path: trail, color: col.opacity(ratio), lineWidth: CGFloat(1.4 + ratio * 1.4), allowGlow: false, whiteCore: 0.9)
            let dotR = 2.0 + ratio * 2.6
            context.fill(Path(ellipseIn: CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)), with: .color(Color.white.opacity(ratio)))
        }
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: scale * (0.036 + state.beatFlash * 0.03), color: colors.highlight, intensity: 0.85 + state.beatFlash * 0.55)
    }

    // 19. Radar sóng âm — Luminous sweeping tactical sonar + glowing polar echo blips & ping halos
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

        for k in 1...4 {
            let r = maxR * Double(k) / 4.0
            context.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(colors.primary.opacity(0.24)), lineWidth: 1.0)
        }
        var cross = Path()
        cross.move(to: CGPoint(x: cx - maxR, y: cy)); cross.addLine(to: CGPoint(x: cx + maxR, y: cy))
        cross.move(to: CGPoint(x: cx, y: cy - maxR)); cross.addLine(to: CGPoint(x: cx, y: cy + maxR))
        context.stroke(cross, with: .color(colors.primary.opacity(0.18)), lineWidth: 0.85)

        let sweep = state.radarAngle
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for slice in 0..<18 {
                let frac = Double(slice) / 18.0
                let a1 = sweep - frac * 1.05
                let a0 = a1 - 0.075
                var wedge = Path()
                wedge.move(to: CGPoint(x: cx, y: cy))
                wedge.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(maxR), startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                wedge.closeSubpath()
                layer.fill(wedge, with: .color(colors.primary.opacity(pow(1.0 - frac, 1.8) * 0.24)))
            }
        }

        var beam = Path()
        beam.move(to: CGPoint(x: cx, y: cy))
        beam.addLine(to: CGPoint(x: cx + cos(sweep) * maxR, y: cy + sin(sweep) * maxR))

        let blipCount = 36
        var blips: [(CGPoint, Double, Double, Color)] = []
        for i in 0..<blipCount {
            let u = Double(i) / Double(blipCount)
            let a = u * .pi * 2.0
            var diff = (sweep - a).truncatingRemainder(dividingBy: .pi * 2.0)
            if diff < 0 { diff += .pi * 2.0 }
            let afterglow = max(0.12, pow(max(0.0, 1.0 - diff / (.pi * 1.55)), 1.4))
            let val = periodicSample(state.bins, u: u)
            let r = maxR * (0.18 + val * 0.78)
            let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
            let br = 2.4 + val * 4.4 * afterglow
            blips.append((pt, br, afterglow, afterglow > 0.72 ? colors.highlight : colors.primary))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 11.0, opacity: 0.90) { layer in
            layer.stroke(beam, with: .color(colors.highlight), lineWidth: 5.0)
            for (pt, br, ag, col) in blips {
                layer.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - br * 1.4, y: Double(pt.y) - br * 1.4, width: br * 2.8, height: br * 2.8)), with: .color(col.opacity(ag)))
            }
        }

        strokeNeon(context: &context, path: beam, color: colors.highlight, lineWidth: 2.0, allowGlow: false, whiteCore: 0.95)
        for (pt, br, ag, col) in blips {
            context.fill(Path(ellipseIn: CGRect(x: Double(pt.x) - br, y: Double(pt.y) - br, width: br * 2, height: br * 2)), with: .color(col.opacity(ag)))
            if ag > 0.75 {
                let ringR = br * (1.8 + (1.0 - ag) * 5.0)
                context.stroke(Path(ellipseIn: CGRect(x: Double(pt.x) - ringR, y: Double(pt.y) - ringR, width: ringR * 2, height: ringR * 2)), with: .color(Color.white.opacity(ag * 0.7)), lineWidth: 1.0)
            }
        }
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: 5.0, color: colors.primary, intensity: 0.9)
    }

    // 20. Cột đối xứng Cyber — Precision mirrored holographic stereo wings + luminous center power spine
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
        let rows = 22
        let padY = h * 0.14
        let usableH = h - padY * 2
        let rowStep = usableH / Double(rows)
        let barH = max(3.5, rowStep * 0.54)
        let maxHalfW = w * 0.43

        var spine = Path()
        spine.move(to: CGPoint(x: cx, y: padY - 14))
        spine.addLine(to: CGPoint(x: cx, y: h - padY + 14))

        var wingRects: [(CGRect, CGRect, Color, Color)] = []
        for r in 0..<rows {
            let u = Double(r) / Double(rows - 1)
            let valL = periodicSample(state.bins, u: u)
            let valR = periodicSample(state.bins, u: (u + 0.04).truncatingRemainder(dividingBy: 1.0))
            let lenL = max(10.0, valL * maxHalfW)
            let lenR = max(10.0, valR * maxHalfW)
            let y = padY + Double(r) * rowStep + (rowStep - barH) * 0.5
            let leftRect = CGRect(x: cx - 7.0 - lenL, y: y, width: lenL, height: barH)
            let rightRect = CGRect(x: cx + 7.0, y: y, width: lenR, height: barH)
            wingRects.append((leftRect, rightRect, colors.interpolatedColor(at: u * 0.5), colors.interpolatedColor(at: 0.5 + u * 0.5)))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 12.0, opacity: 0.88) { layer in
            layer.stroke(spine, with: .color(colors.highlight), lineWidth: 5.0)
            for (lr, rr, cL, cR) in wingRects {
                layer.fill(Path(roundedRect: lr, cornerRadius: CGFloat(barH * 0.5)), with: .color(cL.opacity(0.75)))
                layer.fill(Path(roundedRect: rr, cornerRadius: CGFloat(barH * 0.5)), with: .color(cR.opacity(0.75)))
            }
        }

        strokeNeon(context: &context, path: spine, color: colors.highlight, lineWidth: 1.8, allowGlow: false, whiteCore: 0.95)
        for (lr, rr, cL, cR) in wingRects {
            context.fill(
                Path(roundedRect: lr, cornerRadius: CGFloat(barH * 0.5)),
                with: .linearGradient(Gradient(colors: [Color.white, colors.highlight, cL, colors.tertiary.opacity(0.8)]), startPoint: CGPoint(x: lr.minX, y: lr.midY), endPoint: CGPoint(x: lr.maxX, y: lr.midY))
            )
            context.fill(
                Path(roundedRect: rr, cornerRadius: CGFloat(barH * 0.5)),
                with: .linearGradient(Gradient(colors: [colors.tertiary.opacity(0.8), cR, colors.highlight, Color.white]), startPoint: CGPoint(x: rr.minX, y: rr.midY), endPoint: CGPoint(x: rr.maxX, y: rr.midY))
            )
        }
    }

    // 21. Dải lụa Harmonic — 11 silky overlapping interference spline ribbons with additive sheen & bloom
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
        let ribbonCount = 11
        let steps = 54

        var ribbons: [(Path, Color, CGFloat, Double)] = []
        for r in 0..<ribbonCount {
            let frac = Double(r) / Double(ribbonCount - 1)
            let energy = periodicSample(state.bins, u: frac)
            let freq = 1.5 + frac * 3.1
            let speed = 1.2 + Double(r % 3) * 0.48
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps + 1)
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let env = pow(sin(u * .pi), 0.85)
                let y = midY + sin(u * .pi * freq + state.phase * speed + frac * 3.0)
                    * cos(u * .pi * 1.4 - state.phase * 0.72 + frac * 1.8)
                    * h * (0.14 + energy * 0.30) * env
                pts.append(CGPoint(x: u * w, y: y))
            }
            let col = colors.interpolatedColor(at: frac)
            ribbons.append((smoothOpenPath(points: pts), col, CGFloat(1.1 + energy * 1.5), 0.48 + energy * 0.52))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.90) { layer in
            for (path, col, lw, alpha) in ribbons {
                layer.stroke(path, with: .color(col.opacity(alpha)), lineWidth: lw * 2.6)
            }
        }
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (idx, item) in ribbons.enumerated() {
                strokeNeon(context: &layer, path: item.0, color: item.1.opacity(item.3), lineWidth: item.2, allowGlow: false, whiteCore: idx % 3 == 0 ? 0.82 : 0.42)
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
        let coreR = minDim * (0.155 + state.bassEnergy * 0.022)
        let tilt = -0.16 // Cinematic subtle oblique tilt

        // 1. Deep cosmic starfield + subtle floating plasma embers
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 80)
        drawFloatingEmbers(context: &context, size: size, state: state, colors: colors, count: 16, originYFraction: 0.78)

        // Helper to transform tilted disk coordinates cleanly
        let cosT = cos(tilt)
        let sinT = sin(tilt)
        @inline(__always)
        func tiltedPoint(localX: Double, localY: Double) -> CGPoint {
            CGPoint(x: cx + localX * cosT - localY * sinT, y: cy + localX * sinT + localY * cosT)
        }

        // 2. Build Upper & Lower Gravitational-Lensed Einstein Plasma Arches (bending light from behind the black hole over its poles!)
        var einsteinUpperPaths: [(Path, Color, CGFloat)] = []
        var einsteinLowerPaths: [(Path, Color, CGFloat)] = []
        let archSegs = 48
        for layer in 0..<4 {
            let frac = Double(layer) / 3.0
            let archRx = coreR * (1.28 + frac * 0.55 + state.midEnergy * 0.14)
            let archRyTop = coreR * (1.16 + frac * 0.42 + state.bassEnergy * 0.14)
            let archRyBot = coreR * (1.06 + frac * 0.24 + state.bassEnergy * 0.08)

            var topPts: [CGPoint] = []
            var botPts: [CGPoint] = []
            topPts.reserveCapacity(archSegs + 1)
            botPts.reserveCapacity(archSegs + 1)
            for s in 0...archSegs {
                let u = Double(s) / Double(archSegs)
                let a = Double.pi + u * Double.pi // left (-pi) over top (-pi/2) to right (0)
                let flare = periodicSample(state.bins, u: u) * coreR * 0.12 * sin(u * .pi)
                let lx = cos(a) * (archRx + flare)
                let lyTop = sin(a) * (archRyTop + flare * 1.15)
                topPts.append(tiltedPoint(localX: lx, localY: lyTop))

                let aBot = u * Double.pi // right (0) under bottom (+pi/2) to left (+pi)
                let lxBot = cos(aBot) * (archRx * 0.94 + flare * 0.6)
                let lyBot = sin(aBot) * (archRyBot + flare * 0.6)
                botPts.append(tiltedPoint(localX: lxBot, localY: lyBot))
            }
            let col = colors.warmSpectrumColor(at: frac * 0.85)
            einsteinUpperPaths.append((smoothOpenPath(points: topPts), col.opacity(0.88 - frac * 0.45), CGFloat(3.4 - frac * 0.7)))
            einsteinLowerPaths.append((smoothOpenPath(points: botPts), col.opacity(0.62 - frac * 0.32), CGFloat(2.4 - frac * 0.5)))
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

    // 23. Quỹ đạo hành tinh — Starry cosmos + blazing central sun + 6 tilted 3D glowing orbits & luminous moons
    private static func drawOrbitRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = min(Double(size.width), Double(size.height)) * 0.41
        let ringCount = 6

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 72)

        struct OrbitSpec {
            let path: Path
            let satPos: CGPoint
            let tailPath: Path
            let col: Color
            let lw: CGFloat
            let satR: Double
        }
        var orbits: [OrbitSpec] = []
        for r in 0..<ringCount {
            let frac = Double(r + 1) / Double(ringCount)
            let rx = maxR * (0.28 + frac * 0.72)
            let ry = rx * (0.32 + Double(r % 2) * 0.15)
            let tilt = -0.52 + Double(r) * 0.26 + sin(state.phase * 0.38 + Double(r)) * 0.08
            let cosT = cos(tilt)
            let sinT = sin(tilt)
            let energy = periodicSample(state.bins, u: frac)

            var pts: [CGPoint] = []
            for s in 0..<64 {
                let a = (Double(s) / 64.0) * .pi * 2.0
                let ex = cos(a) * rx * (1.0 + energy * 0.07)
                let ey = sin(a) * ry * (1.0 + energy * 0.07)
                pts.append(CGPoint(x: cx + ex * cosT - ey * sinT, y: cy + ex * sinT + ey * cosT))
            }
            let satA = state.phase * (1.05 + Double(ringCount - r) * 0.22) + Double(r) * 1.35
            var tailPts: [CGPoint] = []
            for k in 0...10 {
                let a = satA - Double(k) * 0.055
                let ex = cos(a) * rx * (1.0 + energy * 0.07)
                let ey = sin(a) * ry * (1.0 + energy * 0.07)
                tailPts.append(CGPoint(x: cx + ex * cosT - ey * sinT, y: cy + ex * sinT + ey * cosT))
            }
            let col = colors.interpolatedColor(at: frac)
            orbits.append(OrbitSpec(
                path: smoothClosedPath(points: pts),
                satPos: tailPts[0],
                tailPath: smoothOpenPath(points: tailPts),
                col: col,
                lw: CGFloat(1.2 + energy * 1.4),
                satR: 3.8 + energy * 4.2
            ))
        }

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.90) { layer in
            for o in orbits {
                layer.stroke(o.path, with: .color(o.col.opacity(0.70)), lineWidth: o.lw * 2.4)
                layer.stroke(o.tailPath, with: .color(colors.highlight), lineWidth: 4.5)
            }
        }
        for o in orbits {
            strokeNeon(context: &context, path: o.path, color: o.col.opacity(0.75), lineWidth: o.lw, allowGlow: false, whiteCore: 0.45)
            strokeNeon(context: &context, path: o.tailPath, color: colors.highlight, lineWidth: 2.0, allowGlow: false, whiteCore: 0.92)
            drawOpticalFlare(context: &context, center: o.satPos, radius: o.satR, color: o.col, intensity: 0.9)
        }

        let starR = maxR * (0.14 + state.bassEnergy * 0.045)
        drawOpticalFlare(context: &context, center: CGPoint(x: cx, y: cy), radius: starR * 1.15, color: colors.primary, intensity: 1.1 + state.bassEnergy * 0.35)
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
            .foregroundStyle(colors.highlight.opacity(0.88))
        context.draw(text, at: CGPoint(x: rect.minX + 36, y: rect.minY + 18))

        let vuLabel = Text("VU")
            .font(.system(size: 14, weight: .heavy, design: .serif))
            .foregroundStyle(colors.primary.opacity(0.95))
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
}

// MARK: - OLED Full-Screen Audio Visualizer Experience

struct AudioVisualizerFullScreenView: View {
    var trackTitle: String
    var trackArtist: String? = nil
    var artworkImage: UIImage? = nil
    var accentColors: [Color] = []
    var isPlaying: Bool
    var currentTime: Double = 0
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
    @State private var showHUD: Bool = true
    @State private var showPresetGrid: Bool = false
    @State private var showPalettePicker: Bool = false
    @State private var showLyricOverlay: Bool = true
    @State private var autoCycleEnabled: Bool = false

    private var activeLyricText: String? {
        guard showLyricOverlay, !lyrics.isEmpty else { return nil }
        let idx = LyricParser.activeLineIndex(in: lyrics, at: currentTime)
        guard idx >= 0, idx < lyrics.count else { return nil }
        let txt = lyrics[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return txt.isEmpty ? nil : txt
    }

    var body: some View {
        let resolved = palette.resolve(accentColors: accentColors)

        ZStack {
            // Full-bleed dark OLED visualizer canvas
            AudioVisualizerCanvasView(
                preset: preset,
                palette: palette,
                isPlaying: isPlaying,
                accentColors: accentColors,
                spectrumProvider: spectrumProvider,
                waveformProvider: waveformProvider
            )
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                    if showPalettePicker {
                        showPalettePicker = false
                    } else {
                        showHUD.toggle()
                    }
                }
            }

            // Optional toggleable synced current lyric line overlay
            if let lyricLine = activeLyricText {
                VStack {
                    Spacer()
                    Text(lyricLine)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.black.opacity(0.46))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(resolved.primary.opacity(0.32), lineWidth: 0.8)
                                )
                        )
                        .padding(.horizontal, 24)
                        .padding(.bottom, showHUD ? 176 : 44)
                        .animation(.easeInOut(duration: 0.22), value: lyricLine)
                }
                .allowsHitTesting(false)
            }

            // Floating HUD (Top pill + Bottom preset strip & transport)
            if showHUD {
                VStack(spacing: 0) {
                    topFloatingPill(resolved: resolved)
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    Spacer()

                    if showPalettePicker {
                        paletteStrip(resolved: resolved)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    bottomHUD(resolved: resolved)
                        .padding(.bottom, 14)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!showHUD)
        .sheet(isPresented: $showPresetGrid) {
            AudioVisualizerGridPickerSheet(
                selectedPreset: $preset,
                palette: palette,
                accentColors: accentColors
            )
        }
        .task(id: "\(autoCycleEnabled)-\(isPlaying)") {
            guard autoCycleEnabled && isPlaying else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, autoCycleEnabled, isPlaying else { break }
                withAnimation(.easeInOut(duration: 0.3)) {
                    preset = preset.nextPreset
                }
            }
        }
    }

    // MARK: - Top Floating Pill

    private func topFloatingPill(resolved: ResolvedVisualizerColors) -> some View {
        HStack(spacing: 10) {
            Group {
                if let artworkImage {
                    Image(uiImage: artworkImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    ZStack {
                        LinearGradient(
                            colors: [resolved.primary, resolved.tertiary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 36, height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(trackTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let artist = trackArtist, !artist.isEmpty {
                    Text(artist)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if !lyrics.isEmpty {
                Button {
                    HapticTap.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showLyricOverlay.toggle()
                    }
                } label: {
                    Image(systemName: showLyricOverlay ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(showLyricOverlay ? resolved.primary : .white.opacity(0.7))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showLyricOverlay ? "Ẩn lời bài hát" : "Hiện lời bài hát")
            }

            // "24" Grid Preset Selector Button
            Button {
                HapticTap.light()
                showPresetGrid = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("24")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 36)
                .background(resolved.primary.opacity(0.26), in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(resolved.primary.opacity(0.65), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chọn trong 24 hiệu ứng sóng nhạc")

            // Close Button
            Button {
                HapticTap.light()
                onDismiss?()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Đóng trình phát sóng nhạc")
        }
        .padding(.leading, 8)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .background(
            Capsule(style: .continuous)
                .fill(Color.black.opacity(0.58))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                )
        )
    }

    // MARK: - Inline Palette Picker Strip

    private func paletteStrip(resolved: ResolvedVisualizerColors) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AudioVisualizerPalette.allCases) { item in
                    let cols = item.resolve(accentColors: accentColors)
                    let selected = palette == item
                    Button {
                        HapticTap.selection()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            palette = item
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [cols.primary, cols.secondary],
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
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
        }
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black.opacity(0.66))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(resolved.primary.opacity(0.28), lineWidth: 0.8)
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
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    preset = item
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: item.symbol)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(selected ? .black : resolved.primary.opacity(0.9))
                                    Text(item.title)
                                        .font(.caption.weight(selected ? .bold : .medium))
                                        .foregroundStyle(selected ? .black : .white.opacity(0.88))
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(selected ? Color.white : Color.black.opacity(0.46))
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(
                                            selected ? resolved.primary.opacity(0.75) : Color.white.opacity(0.16),
                                            lineWidth: selected ? 1.2 : 0.75
                                        )
                                )
                                .shadow(color: selected ? resolved.primary.opacity(0.45) : .clear, radius: 8)
                            }
                            .buttonStyle(.plain)
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .onAppear {
                    proxy.scrollTo(preset, anchor: .center)
                }
                .onChange(of: preset) { _, newValue in
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }

            // Transport Bar: Palette, Previous, Glowing Play/Pause, Next, Auto-Cycle
            HStack(spacing: 22) {
                Button {
                    HapticTap.selection()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        showPalettePicker.toggle()
                    }
                } label: {
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(showPalettePicker ? resolved.primary : .white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .background(
                            Circle()
                                .fill(showPalettePicker ? resolved.primary.opacity(0.22) : Color.white.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bảng màu sóng nhạc")

                Button {
                    HapticTap.light()
                    onPrevious()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bài trước")

                // Glowing Play/Pause ring button
                Button {
                    HapticTap.medium()
                    onTogglePlay()
                } label: {
                    ZStack {
                        Circle()
                            .stroke(
                                AngularGradient(
                                    colors: [resolved.primary, resolved.secondary, resolved.tertiary, resolved.primary],
                                    center: .center
                                ),
                                lineWidth: 3.0
                            )
                            .frame(width: 64, height: 64)
                            .shadow(color: resolved.primary.opacity(0.65), radius: 12)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 54, height: 54)

                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.black)
                            .offset(x: isPlaying ? 0 : 1.5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isPlaying ? "Tạm dừng" : "Phát")

                Button {
                    HapticTap.light()
                    onNext()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bài kế tiếp")

                Button {
                    HapticTap.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        autoCycleEnabled.toggle()
                    }
                } label: {
                    Image(systemName: autoCycleEnabled ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(autoCycleEnabled ? resolved.primary : .white.opacity(0.85))
                        .frame(width: 44, height: 44)
                        .background(
                            Circle()
                                .fill(autoCycleEnabled ? resolved.primary.opacity(0.22) : Color.white.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(autoCycleEnabled ? "Tắt tự động đổi hiệu ứng" : "Bật tự động đổi hiệu ứng")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.black.opacity(0.56))
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                    )
            )
        }
    }
}

// MARK: - 3-Column Visual Grid Picker Sheet (All 24 Presets)

struct AudioVisualizerGridPickerSheet: View {
    @Binding var selectedPreset: AudioVisualizerPreset
    var palette: AudioVisualizerPalette
    var accentColors: [Color] = []

    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        let resolved = palette.resolve(accentColors: accentColors)
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(Array(AudioVisualizerPreset.allCases.enumerated()), id: \.element.id) { index, item in
                        let isSelected = item == selectedPreset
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
                                        accentColors: accentColors
                                    )
                                    .frame(height: 82)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(
                                                isSelected ? resolved.primary : Color.white.opacity(0.12),
                                                lineWidth: isSelected ? 2.0 : 0.8
                                            )
                                    )

                                    HStack(spacing: 3) {
                                        Text("\(index + 1)")
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11, weight: .bold))
                                        }
                                    }
                                    .foregroundStyle(isSelected ? .black : .white.opacity(0.85))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(isSelected ? resolved.primary : Color.black.opacity(0.62))
                                    )
                                    .padding(5)
                                }

                                Text(item.title)
                                    .font(.caption2.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? .white : .white.opacity(0.82))
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .frame(minHeight: 28, alignment: .top)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(Color(hex: "#080A10").ignoresSafeArea())
            .navigationTitle("24 Hiệu ứng sóng nhạc")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }
}
