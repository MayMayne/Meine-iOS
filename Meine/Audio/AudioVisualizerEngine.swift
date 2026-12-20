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
        let f = min(max(fraction, 0.0), 1.0)
        if f < 0.33 {
            return primary
        } else if f < 0.67 {
            return secondary
        } else {
            return tertiary
        }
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
        let allowGlow = ThermalGovernor.shared.allowsMultiPassGlowShadows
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
        .background(Color(hex: "#040508"))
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
                allowGlow: false
            )
        }
        .background(Color(hex: "#040508"))
    }
}

// MARK: - 24 Distinct Pure-SwiftUI Canvas Visualizers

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

    private static func drawOLEDBase(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors
    ) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(rect), with: .color(Color(hex: "#040508")))
        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let maxR = max(size.width, size.height) * (0.58 + state.bassEnergy * 0.16)
        let glowAlpha = 0.14 + state.overallEnergy * 0.14
        let grad = Gradient(colors: [
            colors.primary.opacity(glowAlpha),
            colors.tertiary.opacity(glowAlpha * 0.45),
            Color.clear
        ])
        context.fill(
            Path(rect),
            with: .radialGradient(grad, center: center, startRadius: 8, endRadius: maxR)
        )
    }

    private static func strokeNeon(
        context: inout GraphicsContext,
        path: Path,
        color: Color,
        lineWidth: CGFloat,
        allowGlow: Bool
    ) {
        if allowGlow {
            context.stroke(
                path,
                with: .color(color.opacity(0.20)),
                style: StrokeStyle(lineWidth: lineWidth * 3.4, lineCap: .round, lineJoin: .round)
            )
        }
        context.stroke(
            path,
            with: .color(color.opacity(0.55)),
            style: StrokeStyle(lineWidth: lineWidth * 1.7, lineCap: .round, lineJoin: .round)
        )
        context.stroke(
            path,
            with: .color(color),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        )
    }

    // 1. Đường hầm âm thanh — 3D perspective wireframe neon vortex tunnel pulsing with bass
    private static func drawAudioTunnel(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = hypot(cx, cy) * 1.15
        let ringCount = 16
        let sides = 10
        let scroll = (state.phase * 0.85).truncatingRemainder(dividingBy: 1.0)

        // Radial guide rails into vanishing point
        var railPath = Path()
        for s in 0..<sides {
            let a = (Double(s) / Double(sides)) * .pi * 2.0 + state.phase * 0.25
            let innerR = maxR * 0.04
            railPath.move(to: CGPoint(x: cx + cos(a) * innerR, y: cy + sin(a) * innerR))
            railPath.addLine(to: CGPoint(x: cx + cos(a) * maxR, y: cy + sin(a) * maxR))
        }
        context.stroke(railPath, with: .color(colors.tertiary.opacity(0.26)), lineWidth: 1.0)

        for rIdx in 0..<ringCount {
            let norm = (Double(rIdx) + scroll) / Double(ringCount)
            let persp = pow(norm, 2.25)
            let binIdx = (rIdx * 3) % AudioVisualizerRuntimeState.binCount
            let energy = Double(state.bins[binIdx])
            let radius = maxR * (0.04 + persp * (0.96 + state.bassEnergy * 0.22))
            let twist = state.phase * 0.25 + (1.0 - norm) * (1.2 + state.midEnergy * 0.8)

            var poly = Path()
            for s in 0...sides {
                let idx = s % sides
                let binBoost = Double(state.bins[(idx * 5 + rIdx) % AudioVisualizerRuntimeState.binCount])
                let angle = (Double(idx) / Double(sides)) * .pi * 2.0 + twist
                let wobble = 1.0 + binBoost * 0.16 * norm
                let px = cx + cos(angle) * radius * wobble
                let py = cy + sin(angle) * radius * wobble
                if s == 0 { poly.move(to: CGPoint(x: px, y: py)) } else { poly.addLine(to: CGPoint(x: px, y: py)) }
            }
            let ringColor = rIdx % 2 == 0 ? colors.primary : colors.secondary
            let alpha = min(1.0, 0.16 + norm * 0.84)
            let lw = CGFloat(0.9 + norm * (2.2 + energy * 1.4))
            strokeNeon(context: &context, path: poly, color: ringColor.opacity(alpha), lineWidth: lw, allowGlow: allowGlow && norm > 0.45)
        }
    }

    // 2. Thanh lăng trụ — Gradient spectrum bars + falling peak caps + perspective floor reflection grid
    private static func drawPrismBars(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.64
        let barCount = 32
        let padX = w * 0.06
        let usableW = w - padX * 2
        let step = usableW / Double(barCount)
        let barW = max(3.0, step * 0.64)
        let maxBarH = h * 0.40

        // Perspective synth floor grid below horizon
        var grid = Path()
        for row in 0..<8 {
            let t = Double(row) / 7.0
            let y = horizonY + pow(t, 1.85) * (h - horizonY)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        let vpX = w * 0.5
        for col in -8...8 {
            let xTop = vpX + Double(col) * (w * 0.055)
            let xBot = vpX + Double(col) * (w * 0.18)
            grid.move(to: CGPoint(x: xTop, y: horizonY))
            grid.addLine(to: CGPoint(x: xBot, y: h))
        }
        context.stroke(grid, with: .color(colors.tertiary.opacity(0.24)), lineWidth: 0.9)

        let barGradient = Gradient(colors: [colors.highlight, colors.primary, colors.secondary, colors.tertiary])

        for i in 0..<barCount {
            let binIdx = (i * AudioVisualizerRuntimeState.binCount) / barCount
            let val = Double(state.bins[binIdx])
            let peakVal = Double(state.peaks[binIdx])
            let bh = max(6.0, val * maxBarH)
            let x = padX + Double(i) * step + (step - barW) * 0.5
            let barRect = CGRect(x: x, y: horizonY - bh, width: barW, height: bh)
            let rounded = Path(roundedRect: barRect, cornerRadius: CGFloat(barW * 0.35))

            context.fill(
                rounded,
                with: .linearGradient(
                    barGradient,
                    startPoint: CGPoint(x: x, y: horizonY - maxBarH),
                    endPoint: CGPoint(x: x, y: horizonY)
                )
            )
            if allowGlow {
                context.stroke(rounded, with: .color(colors.primary.opacity(0.32)), lineWidth: 1.4)
            }

            // Falling glowing peak cap
            let peakY = horizonY - max(6.0, peakVal * maxBarH) - 6.0
            let capRect = CGRect(x: x, y: peakY, width: barW, height: 3.2)
            context.fill(Path(roundedRect: capRect, cornerRadius: 1.6), with: .color(colors.highlight))

            // Floor reflection
            let reflH = bh * 0.42
            let reflRect = CGRect(x: x, y: horizonY + 3.0, width: barW, height: reflH)
            let reflPath = Path(roundedRect: reflRect, cornerRadius: CGFloat(barW * 0.3))
            context.fill(
                reflPath,
                with: .linearGradient(
                    Gradient(colors: [colors.secondary.opacity(0.34), Color.clear]),
                    startPoint: CGPoint(x: x, y: horizonY + 3.0),
                    endPoint: CGPoint(x: x, y: horizonY + 3.0 + reflH)
                )
            )
        }
    }

    // 3. Chân trời gương — Symmetric warm-gradient frequency bars reflected vertically across horizon
    private static func drawMirrorHorizon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let midY = h * 0.5
        let halfCount = 24
        let padX = w * 0.05
        let totalBars = halfCount * 2
        let step = (w - padX * 2) / Double(totalBars)
        let barW = max(2.5, step * 0.58)
        let maxHalfH = h * 0.33

        // Glowing horizon hairline
        var line = Path()
        line.move(to: CGPoint(x: padX * 0.5, y: midY))
        line.addLine(to: CGPoint(x: w - padX * 0.5, y: midY))
        strokeNeon(context: &context, path: line, color: colors.highlight.opacity(0.85), lineWidth: 1.2, allowGlow: allowGlow)

        for i in 0..<totalBars {
            let mirrorDist = abs(Double(i) - Double(totalBars - 1) * 0.5) / (Double(totalBars) * 0.5)
            let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(mirrorDist * Double(AudioVisualizerRuntimeState.binCount - 1)))
            let val = Double(state.bins[binIdx])
            let bh = max(5.0, val * maxHalfH * (1.1 - mirrorDist * 0.25))
            let x = padX + Double(i) * step + (step - barW) * 0.5

            let topRect = CGRect(x: x, y: midY - bh - 2.0, width: barW, height: bh)
            let botRect = CGRect(x: x, y: midY + 2.0, width: barW, height: bh * 0.78)

            context.fill(
                Path(roundedRect: topRect, cornerRadius: CGFloat(barW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [colors.highlight, colors.primary, colors.secondary]),
                    startPoint: CGPoint(x: x, y: midY - bh),
                    endPoint: CGPoint(x: x, y: midY)
                )
            )
            context.fill(
                Path(roundedRect: botRect, cornerRadius: CGFloat(barW * 0.5)),
                with: .linearGradient(
                    Gradient(colors: [colors.secondary.opacity(0.65), colors.tertiary.opacity(0.18), Color.clear]),
                    startPoint: CGPoint(x: x, y: midY + 2.0),
                    endPoint: CGPoint(x: x, y: midY + 2.0 + bh * 0.78)
                )
            )
        }
    }

    // 4. Đường chân trời neon — Synthwave retro sun + glowing skyline buildings driven by FFT + water reflection
    private static func drawNeonSkyline(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.58
        let sunR = min(w, h) * (0.21 + state.bassEnergy * 0.03)
        let sunCenter = CGPoint(x: w * 0.5, y: horizonY - sunR * 0.42)

        // Retro striped sun
        let sunRect = CGRect(x: Double(sunCenter.x) - sunR, y: Double(sunCenter.y) - sunR, width: sunR * 2, height: sunR * 2)
        context.fill(
            Path(ellipseIn: sunRect),
            with: .linearGradient(
                Gradient(colors: [colors.highlight, colors.primary, colors.secondary]),
                startPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) - sunR)),
                endPoint: CGPoint(x: sunCenter.x, y: CGFloat(Double(sunCenter.y) + sunR))
            )
        )
        // Horizontal synthwave sun cutouts
        for slice in 0..<6 {
            let frac = Double(slice) / 6.0
            let cutY = Double(sunCenter.y) + sunR * (0.08 + frac * 0.82)
            let cutH = 2.0 + frac * 4.5
            let cutRect = CGRect(x: Double(sunCenter.x) - sunR - 2, y: cutY, width: sunR * 2 + 4, height: cutH)
            context.fill(Path(cutRect), with: .color(Color(hex: "#040508")))
        }

        // Skyline buildings driven by FFT
        let buildingCount = 22
        let bStep = w / Double(buildingCount)
        for i in 0..<buildingCount {
            let bin = (i * 2 + 4) % AudioVisualizerRuntimeState.binCount
            let distCenter = abs(Double(i) / Double(buildingCount - 1) - 0.5) * 2.0
            let baseTall = 0.10 + distCenter * 0.14
            let energyH = Double(state.bins[bin]) * h * 0.24
            let bh = max(14.0, h * baseTall + energyH)
            let x = Double(i) * bStep + 1.5
            let bw = max(4.0, bStep - 3.0)
            let rect = CGRect(x: x, y: horizonY - bh, width: bw, height: bh)
            context.fill(Path(rect), with: .color(Color(hex: "#090B14")))
            context.stroke(Path(rect), with: .color((i % 2 == 0 ? colors.primary : colors.secondary).opacity(0.75)), lineWidth: 1.0)

            // Tiny lit neon rooftop accent
            let roofRect = CGRect(x: x, y: horizonY - bh, width: bw, height: 2.5)
            context.fill(Path(roofRect), with: .color(colors.highlight))

            // Water reflection shimmer below horizon
            let reflH = bh * 0.48
            let reflRect = CGRect(x: x, y: horizonY + 3.0, width: bw, height: reflH)
            context.fill(
                Path(reflRect),
                with: .linearGradient(
                    Gradient(colors: [(i % 2 == 0 ? colors.primary : colors.secondary).opacity(0.32), Color.clear]),
                    startPoint: CGPoint(x: x, y: horizonY + 3.0),
                    endPoint: CGPoint(x: x, y: horizonY + 3.0 + reflH)
                )
            )
        }

        // Water shimmer ripples
        var ripple = Path()
        for r in 0..<10 {
            let frac = Double(r) / 9.0
            let y = horizonY + 8.0 + pow(frac, 1.6) * (h - horizonY - 12.0)
            let drift = sin(state.phase * 2.4 + Double(r) * 1.1) * 18.0
            let span = (0.28 + (1.0 - frac) * 0.45) * w
            ripple.move(to: CGPoint(x: w * 0.5 - span * 0.5 + drift, y: y))
            ripple.addLine(to: CGPoint(x: w * 0.5 + span * 0.5 + drift, y: y))
        }
        strokeNeon(context: &context, path: ripple, color: colors.primary.opacity(0.42), lineWidth: 1.0, allowGlow: allowGlow)
    }

    // 5. EQ chất lỏng — Multi-layered smooth Bezier glowing wave mountain curves + floating bubbles
    private static func drawLiquidEQ(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let baseY = h * 0.66
        let layerColors: [Color] = [colors.tertiary, colors.secondary, colors.primary]

        for layer in 0..<3 {
            let pointsCount = 18
            var pts: [CGPoint] = []
            pts.reserveCapacity(pointsCount)
            let phaseShift = Double(layer) * 1.35
            let ampScale = h * (0.28 - Double(layer) * 0.045)
            let yOff = Double(layer) * 18.0

            for i in 0..<pointsCount {
                let u = Double(i) / Double(pointsCount - 1)
                let env = sin(u * .pi)
                let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, (i * 3 + layer * 7) % AudioVisualizerRuntimeState.binCount)
                let val = Double(state.bins[binIdx])
                let wave = sin(u * .pi * 3.0 + state.phase * (1.8 + Double(layer) * 0.4) + phaseShift) * 0.16
                let y = baseY + yOff - max(0.0, (val * 0.85 + 0.15 + wave)) * ampScale * (0.25 + 0.75 * env)
                pts.append(CGPoint(x: u * w, y: y))
            }

            var curve = Path()
            if let first = pts.first {
                curve.move(to: first)
                for idx in 1..<pts.count {
                    let prev = pts[idx - 1]
                    let curr = pts[idx]
                    let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                    curve.addQuadCurve(to: mid, control: prev)
                }
                if let last = pts.last { curve.addLine(to: last) }
            }

            var filled = curve
            filled.addLine(to: CGPoint(x: w, y: h))
            filled.addLine(to: CGPoint(x: 0, y: h))
            filled.closeSubpath()

            let col = layerColors[layer]
            context.fill(
                filled,
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.45), col.opacity(0.05)]),
                    startPoint: CGPoint(x: w * 0.5, y: baseY - ampScale),
                    endPoint: CGPoint(x: w * 0.5, y: h)
                )
            )
            strokeNeon(context: &context, path: curve, color: col.opacity(0.92), lineWidth: 2.0, allowGlow: allowGlow)
        }

        // Floating luminous bubbles rising on mid/treble energy
        for b in 0..<18 {
            let seed = Double(b)
            let u = ((seed * 0.173 + sin(state.phase * 0.35 + seed) * 0.04) + 1.0).truncatingRemainder(dividingBy: 1.0)
            let rise = (state.phase * (0.14 + Double(b % 4) * 0.04) + seed * 0.27).truncatingRemainder(dividingBy: 1.0)
            let bx = w * (0.08 + u * 0.84)
            let by = baseY - rise * (h * 0.45)
            let r = 2.5 + Double(b % 5) * 1.4 + state.trebleEnergy * 3.5
            let alpha = sin(rise * .pi) * 0.65
            let rect = CGRect(x: bx - r, y: by - r, width: r * 2, height: r * 2)
            context.stroke(Path(ellipseIn: rect), with: .color(colors.highlight.opacity(alpha)), lineWidth: 1.1)
            context.fill(Path(ellipseIn: rect), with: .color(colors.primary.opacity(alpha * 0.25)))
        }
    }

    // 6. Viên nang nổi — Rounded glowing capsules floating along a sine-crest spline curve
    private static func drawFloatingCapsules(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let count = 26
        let padX = w * 0.06
        let step = (w - padX * 2) / Double(count)
        let capW = max(4.0, step * 0.54)

        // Subtle guiding sine spline
        var spline = Path()
        for i in 0...60 {
            let u = Double(i) / 60.0
            let x = padX + u * (w - padX * 2)
            let y = h * 0.5 + sin(u * .pi * 2.5 + state.phase * 1.6) * h * 0.12
            if i == 0 { spline.move(to: CGPoint(x: x, y: y)) } else { spline.addLine(to: CGPoint(x: x, y: y)) }
        }
        context.stroke(spline, with: .color(colors.tertiary.opacity(0.32)), lineWidth: 1.4)

        for i in 0..<count {
            let u = Double(i) / Double(count - 1)
            let binIdx = (i * 2 + 2) % AudioVisualizerRuntimeState.binCount
            let val = Double(state.bins[binIdx])
            let x = padX + Double(i) * step + (step - capW) * 0.5
            let crestY = h * 0.5 + sin(u * .pi * 2.5 + state.phase * 1.6) * h * 0.12
            let capH = max(capW * 1.5, 16.0 + val * h * 0.34)
            let rect = CGRect(x: x, y: crestY - capH * 0.5, width: capW, height: capH)
            let capPath = Path(roundedRect: rect, cornerRadius: CGFloat(capW * 0.5))

            let c = colors.color(at: u)
            context.fill(
                capPath,
                with: .linearGradient(
                    Gradient(colors: [colors.highlight, c, colors.tertiary.opacity(0.75)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.minX, y: rect.maxY)
                )
            )
            if allowGlow {
                context.stroke(capPath, with: .color(c.opacity(0.45)), lineWidth: 2.2)
            }
        }
    }

    // 7. Quầng sáng mặt trời — Radiant sun corona rays + concentric energy aura
    private static func drawSolarHalo(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let baseR = min(Double(size.width), Double(size.height)) * (0.16 + state.bassEnergy * 0.05)
        let rayCount = 64

        // Concentric outer energy aura rings
        for ring in 1...3 {
            let r = baseR * (1.25 + Double(ring) * 0.38 + state.overallEnergy * 0.22)
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(colors.secondary.opacity(0.28 / Double(ring))),
                lineWidth: CGFloat(1.6 + state.bassEnergy * 1.5)
            )
        }

        // Corona rays
        for i in 0..<rayCount {
            let angle = (Double(i) / Double(rayCount)) * .pi * 2.0 + state.phase * 0.18
            let val = Double(state.bins[i])
            let rayLen = baseR * (0.24 + val * 1.55)
            let inner = CGPoint(x: cx + cos(angle) * (baseR * 1.02), y: cy + sin(angle) * (baseR * 1.02))
            let outer = CGPoint(x: cx + cos(angle) * (baseR + rayLen), y: cy + sin(angle) * (baseR + rayLen))
            var ray = Path()
            ray.move(to: inner)
            ray.addLine(to: outer)
            let col = i % 2 == 0 ? colors.primary : colors.secondary
            context.stroke(
                ray,
                with: .linearGradient(
                    Gradient(colors: [colors.highlight, col, col.opacity(0.05)]),
                    startPoint: inner,
                    endPoint: outer
                ),
                style: StrokeStyle(lineWidth: CGFloat(2.2 + val * 2.6), lineCap: .round)
            )
        }

        // Glowing solar core
        let coreRect = CGRect(x: cx - baseR, y: cy - baseR, width: baseR * 2, height: baseR * 2)
        context.fill(
            Path(ellipseIn: coreRect),
            with: .radialGradient(
                Gradient(colors: [colors.highlight, colors.primary, colors.secondary.opacity(0.85), Color.clear]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 2,
                endRadius: CGFloat(baseR * 1.25)
            )
        )
        if allowGlow {
            context.stroke(Path(ellipseIn: coreRect), with: .color(colors.highlight.opacity(0.85)), lineWidth: 2.0)
        }
    }

    // 8. Dao động ký laser — Multi-trace glowing phosphor waveform lines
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

        // Subtle CRT reticle grid
        var grid = Path()
        for c in 1..<8 {
            let x = w * Double(c) / 8.0
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: h))
        }
        for r in 1..<6 {
            let y = h * Double(r) / 6.0
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: w, y: y))
        }
        context.stroke(grid, with: .color(colors.primary.opacity(0.11)), lineWidth: 0.7)

        let traces: [(offset: Double, amp: Double, color: Color, right: Bool)] = [
            (-h * 0.10, h * 0.22, colors.tertiary.opacity(0.85), true),
            (h * 0.10, h * 0.22, colors.secondary.opacity(0.90), false),
            (0.0, h * 0.28, colors.primary, false)
        ]

        let n = AudioVisualizerRuntimeState.waveCount
        for (tIdx, trace) in traces.enumerated() {
            var path = Path()
            for i in 0..<n {
                let u = Double(i) / Double(n - 1)
                let sample = Double(trace.right ? state.waveformRight[i] : state.waveform[i])
                let harmonic = tIdx == 1 ? sin(u * .pi * 12.0 + state.phase * 4.5) * 0.15 * state.trebleEnergy : 0.0
                let x = u * w
                let y = midY + trace.offset + (sample + harmonic) * trace.amp
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            strokeNeon(context: &context, path: path, color: trace.color, lineWidth: tIdx == 2 ? 2.2 : 1.4, allowGlow: allowGlow)
        }
    }

    // 9. Đồ thị Lissajous — 3D stereo phase Lissajous glowing ribbons with bright hot nodes
    private static func drawLissajousCurve(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let radius = min(Double(size.width), Double(size.height)) * (0.32 + state.bassEnergy * 0.08)
        let steps = 180
        let aFreq = 3.0
        let bFreq = 2.0
        let delta = state.phase * 0.9 + state.midEnergy * 1.4

        for ribbon in 0..<3 {
            var path = Path()
            let rScale = 1.0 - Double(ribbon) * 0.14
            let phaseOff = Double(ribbon) * 0.35
            for i in 0...steps {
                let t = (Double(i) / Double(steps)) * .pi * 2.0
                let wIdx = i % AudioVisualizerRuntimeState.waveCount
                let mod = 1.0 + Double(state.waveform[wIdx]) * 0.18
                let x = cx + sin(aFreq * t + delta + phaseOff) * radius * rScale * mod
                let y = cy + sin(bFreq * t + phaseOff * 0.7) * radius * rScale * mod
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            let col = ribbon == 0 ? colors.primary : (ribbon == 1 ? colors.secondary : colors.tertiary)
            strokeNeon(context: &context, path: path, color: col, lineWidth: ribbon == 0 ? 2.2 : 1.3, allowGlow: allowGlow && ribbon < 2)
        }

        // Bright hot nodes gliding along the curve
        for k in 0..<6 {
            let t = state.phase * 1.5 + Double(k) * (.pi / 3.0)
            let nx = cx + sin(aFreq * t + delta) * radius
            let ny = cy + sin(bFreq * t) * radius
            let nr = 4.0 + state.bassEnergy * 4.5
            let nodeRect = CGRect(x: nx - nr, y: ny - nr, width: nr * 2, height: nr * 2)
            context.fill(Path(ellipseIn: nodeRect), with: .color(colors.highlight))
            if allowGlow {
                let halo = nodeRect.insetBy(dx: -nr, dy: -nr)
                context.fill(Path(ellipseIn: halo), with: .color(colors.primary.opacity(0.32)))
            }
        }
    }

    // 10. Xoắn DNA — Rotating double-helix glowing rungs pulsing with mid/bass frequencies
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
        let rungs = 24
        let topY = h * 0.15
        let botY = h * 0.85
        let maxAmp = min(w * 0.32, 145.0) * (0.85 + state.bassEnergy * 0.30)

        var strandA = Path()
        var strandB = Path()

        for i in 0..<rungs {
            let frac = Double(i) / Double(rungs - 1)
            let y = topY + frac * (botY - topY)
            let theta = frac * .pi * 3.4 + state.phase * 2.1
            let binVal = Double(state.bins[(i * 2 + 4) % AudioVisualizerRuntimeState.binCount])
            let amp = maxAmp * (0.72 + binVal * 0.48)
            let xA = cx + sin(theta) * amp
            let xB = cx - sin(theta) * amp
            let depth = cos(theta) // -1..1 for 3D perspective sizing

            if i == 0 {
                strandA.move(to: CGPoint(x: xA, y: y))
                strandB.move(to: CGPoint(x: xB, y: y))
            } else {
                strandA.addLine(to: CGPoint(x: xA, y: y))
                strandB.addLine(to: CGPoint(x: xB, y: y))
            }

            // Base-pair glowing rung
            var rung = Path()
            rung.move(to: CGPoint(x: xA, y: y))
            rung.addLine(to: CGPoint(x: xB, y: y))
            context.stroke(
                rung,
                with: .linearGradient(
                    Gradient(colors: [colors.primary, colors.highlight, colors.secondary]),
                    startPoint: CGPoint(x: xA, y: y),
                    endPoint: CGPoint(x: xB, y: y)
                ),
                style: StrokeStyle(lineWidth: CGFloat(1.4 + binVal * 2.4), lineCap: .round)
            )

            // 3D depth-scaled strand nodes
            let rA = 3.2 + (depth + 1.0) * 2.4 + binVal * 2.0
            let rB = 3.2 + (1.0 - depth) * 2.4 + binVal * 2.0
            context.fill(Path(ellipseIn: CGRect(x: xA - rA, y: y - rA, width: rA * 2, height: rA * 2)), with: .color(colors.primary))
            context.fill(Path(ellipseIn: CGRect(x: xB - rB, y: y - rB, width: rB * 2, height: rB * 2)), with: .color(colors.secondary))
        }

        strokeNeon(context: &context, path: strandA, color: colors.primary, lineWidth: 2.0, allowGlow: allowGlow)
        strokeNeon(context: &context, path: strandB, color: colors.secondary, lineWidth: 2.0, allowGlow: allowGlow)
    }

    // 11. Sóng cực quang — Flowing vertical northern-lights curtains
    private static func drawAuroraRibbon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let ribbons = 3
        let cols = 36

        for r in 0..<ribbons {
            let baseY = h * (0.42 + Double(r) * 0.12)
            let colW = w / Double(cols)
            for c in 0..<cols {
                let u = Double(c) / Double(cols - 1)
                let binIdx = (c + r * 9) % AudioVisualizerRuntimeState.binCount
                let energy = Double(state.bins[binIdx])
                let sway = sin(u * .pi * 3.0 + state.phase * (1.2 + Double(r) * 0.35) + Double(r) * 1.4)
                let curtainH = h * (0.16 + energy * 0.34)
                let topY = baseY + sway * h * 0.08 - curtainH * 0.72
                let rect = CGRect(x: Double(c) * colW, y: topY, width: colW + 1.2, height: curtainH)
                let tint = r == 0 ? colors.primary : (r == 1 ? colors.secondary : colors.tertiary)
                let alpha = (0.20 + energy * 0.45) * (0.55 + 0.45 * sin(u * .pi))
                context.fill(
                    Path(rect),
                    with: .linearGradient(
                        Gradient(colors: [Color.clear, tint.opacity(alpha), colors.highlight.opacity(alpha * 0.9), Color.clear]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                    )
                )
            }
            if allowGlow {
                var ridge = Path()
                for c in 0..<cols {
                    let u = Double(c) / Double(cols - 1)
                    let sway = sin(u * .pi * 3.0 + state.phase * (1.2 + Double(r) * 0.35) + Double(r) * 1.4)
                    let x = u * w
                    let y = baseY + sway * h * 0.08
                    if c == 0 { ridge.move(to: CGPoint(x: x, y: y)) } else { ridge.addLine(to: CGPoint(x: x, y: y)) }
                }
                context.stroke(ridge, with: .color(colors.highlight.opacity(0.32)), lineWidth: 1.5)
            }
        }
    }

    // 12. Vòng tròn xung nhịp — Concentric expanding beat-reactive rings
    private static func drawPulseRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = hypot(cx, cy) * 0.92

        // Continuous bass-modulated base rings
        for k in 0..<5 {
            let frac = Double(k + 1) / 5.0
            let bin = (k * 8 + 2) % AudioVisualizerRuntimeState.binCount
            let r = maxR * (0.12 + frac * 0.65 + Double(state.bins[bin]) * 0.09)
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            let col = k % 2 == 0 ? colors.primary : colors.secondary
            strokeNeon(context: &context, path: Path(ellipseIn: rect), color: col.opacity(0.35 + (1.0 - frac) * 0.55), lineWidth: CGFloat(1.4 + Double(state.bins[bin]) * 2.4), allowGlow: allowGlow)
        }

        // Transient beat-spawned expanding shockwaves
        for ring in state.pulseRings where ring.alpha > 0.01 {
            let r = ring.radius * maxR
            let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
            let col = ring.hueSlot == 0 ? colors.highlight : (ring.hueSlot == 1 ? colors.primary : colors.secondary)
            strokeNeon(context: &context, path: Path(ellipseIn: rect), color: col.opacity(ring.alpha), lineWidth: 2.4, allowGlow: allowGlow)
        }

        // Core pulse orb
        let coreR = maxR * (0.075 + state.bassEnergy * 0.055 + state.beatFlash * 0.03)
        let coreRect = CGRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2)
        context.fill(
            Path(ellipseIn: coreRect),
            with: .radialGradient(
                Gradient(colors: [colors.highlight, colors.primary, colors.tertiary.opacity(0.2)]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 1,
                endRadius: CGFloat(coreR)
            )
        )
    }

    // 13. Tinh vân hạt sáng — Radial starfield/particle burst driven by FFT energy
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

        for (idx, star) in state.stars.enumerated() {
            let invZ = 1.0 / max(0.08, star.depth)
            let r = min(maxR * 1.1, invZ * maxR * 0.14)
            let bin = idx % AudioVisualizerRuntimeState.binCount
            let boost = Double(state.bins[bin])
            let angle = star.angle + state.phase * 0.08
            let px = cx + cos(angle) * r
            let py = cy + sin(angle) * r

            let tailR = max(0.0, r - (12.0 + boost * 36.0) * (1.0 - star.depth))
            let tx = cx + cos(angle) * tailR
            let ty = cy + sin(angle) * tailR

            let col = star.colorSlot == 0 ? colors.primary : (star.colorSlot == 1 ? colors.secondary : colors.highlight)
            let alpha = min(1.0, (1.0 - star.depth) * 1.25)

            var streak = Path()
            streak.move(to: CGPoint(x: tx, y: ty))
            streak.addLine(to: CGPoint(x: px, y: py))
            context.stroke(streak, with: .color(col.opacity(alpha * 0.55)), style: StrokeStyle(lineWidth: CGFloat(star.size * 0.85), lineCap: .round))

            let dotR = star.size * (0.7 + (1.0 - star.depth) * 1.6 + boost * 1.2)
            let dotRect = CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)
            context.fill(Path(ellipseIn: dotRect), with: .color(col.opacity(alpha)))
            if allowGlow && star.depth < 0.35 {
                let halo = dotRect.insetBy(dx: -dotR, dy: -dotR)
                context.fill(Path(ellipseIn: halo), with: .color(col.opacity(alpha * 0.22)))
            }
        }
    }

    // 14. Ma trận LED — Segmented retro hi-fi LED block equalizer with peak hold
    private static func drawMatrixLED(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let cols = 16
        let rows = 18
        let padX = w * 0.07
        let padY = h * 0.18
        let gridW = w - padX * 2
        let gridH = h - padY * 2
        let cellW = gridW / Double(cols)
        let cellH = gridH / Double(rows)
        let gapX = max(2.0, cellW * 0.22)
        let gapY = max(2.0, cellH * 0.24)

        for c in 0..<cols {
            let binIdx = (c * AudioVisualizerRuntimeState.binCount) / cols
            let level = Double(state.bins[binIdx])
            let peak = Double(state.peaks[binIdx])
            let litRows = Int((level * Double(rows)).rounded())
            let peakRow = min(rows - 1, max(0, Int((peak * Double(rows)).rounded())))

            for r in 0..<rows {
                let frac = Double(r) / Double(rows - 1)
                let x = padX + Double(c) * cellW + gapX * 0.5
                let y = padY + Double(rows - 1 - r) * cellH + gapY * 0.5
                let rect = CGRect(x: x, y: y, width: max(2.0, cellW - gapX), height: max(2.0, cellH - gapY))
                let path = Path(roundedRect: rect, cornerRadius: 2.2)

                let rowColor: Color = frac > 0.80 ? colors.highlight : (frac > 0.50 ? colors.secondary : colors.primary)
                if r < litRows {
                    context.fill(path, with: .color(rowColor))
                    if allowGlow && r >= litRows - 2 {
                        context.stroke(path, with: .color(rowColor.opacity(0.42)), lineWidth: 1.4)
                    }
                } else if r == peakRow && peak > 0.06 {
                    context.fill(path, with: .color(colors.highlight))
                } else {
                    context.fill(path, with: .color(Color.white.opacity(0.055)))
                }
            }
        }
    }

    // 15. Đĩa than quang phổ — Spinning vinyl grooves ringed by radial spectrum spikes
    private static func drawVinylSpectrum(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let discR = min(Double(size.width), Double(size.height)) * 0.26

        // Radial spectrum spikes around vinyl perimeter
        let spikes = 64
        for i in 0..<spikes {
            let angle = (Double(i) / Double(spikes)) * .pi * 2.0 + state.vinylAngle * 0.22
            let val = Double(state.bins[i])
            let len = discR * (0.08 + val * 0.62)
            let p0 = CGPoint(x: cx + cos(angle) * (discR * 1.03), y: cy + sin(angle) * (discR * 1.03))
            let p1 = CGPoint(x: cx + cos(angle) * (discR * 1.03 + len), y: cy + sin(angle) * (discR * 1.03 + len))
            var spike = Path()
            spike.move(to: p0)
            spike.addLine(to: p1)
            let col = i % 2 == 0 ? colors.primary : colors.secondary
            context.stroke(spike, with: .color(col.opacity(0.55 + val * 0.45)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
        }

        // Matte obsidian vinyl body
        let discRect = CGRect(x: cx - discR, y: cy - discR, width: discR * 2, height: discR * 2)
        context.fill(
            Path(ellipseIn: discRect),
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#1A1C24"), Color(hex: "#090A0F"), Color(hex: "#151720")]),
                center: CGPoint(x: cx, y: cy),
                startRadius: CGFloat(discR * 0.28),
                endRadius: CGFloat(discR)
            )
        )
        context.stroke(Path(ellipseIn: discRect), with: .color(colors.primary.opacity(0.65)), lineWidth: 1.6)

        // Concentric micro-grooves + rotating specular arc
        for g in 1...7 {
            let gr = discR * (0.38 + Double(g) * 0.08)
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - gr, y: cy - gr, width: gr * 2, height: gr * 2)),
                with: .color(Color.white.opacity(0.08)),
                lineWidth: 0.75
            )
        }
        for sheen in 0..<2 {
            let a0 = state.vinylAngle + Double(sheen) * .pi
            var arc = Path()
            arc.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(discR * 0.68), startAngle: .radians(a0), endAngle: .radians(a0 + 0.55), clockwise: false)
            context.stroke(arc, with: .color(colors.highlight.opacity(0.24)), style: StrokeStyle(lineWidth: CGFloat(discR * 0.24), lineCap: .butt))
        }

        // Center record label + spindle hole
        let labelR = discR * 0.34
        let labelRect = CGRect(x: cx - labelR, y: cy - labelR, width: labelR * 2, height: labelR * 2)
        context.fill(
            Path(ellipseIn: labelRect),
            with: .linearGradient(
                Gradient(colors: [colors.primary, colors.secondary]),
                startPoint: CGPoint(x: labelRect.minX, y: labelRect.minY),
                endPoint: CGPoint(x: labelRect.maxX, y: labelRect.maxY)
            )
        )
        if allowGlow {
            context.stroke(Path(ellipseIn: labelRect), with: .color(colors.highlight.opacity(0.8)), lineWidth: 1.2)
        }
        let spindleR = discR * 0.06
        context.fill(Path(ellipseIn: CGRect(x: cx - spindleR, y: cy - spindleR, width: spindleR * 2, height: spindleR * 2)), with: .color(Color(hex: "#040508")))
    }

    // 16. Sóng cát Sahara — Layered warm desert waveform ridges
    private static func drawDuneWaves(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let layers = 6
        let samples = 40

        for l in 0..<layers {
            let frac = Double(l) / Double(layers - 1)
            let baseY = h * (0.34 + frac * 0.44)
            let amp = h * (0.06 + (1.0 - frac * 0.45) * 0.14)
            var ridge = Path()
            for s in 0...samples {
                let u = Double(s) / Double(samples)
                let binIdx = min(AudioVisualizerRuntimeState.binCount - 1, Int(u * Double(AudioVisualizerRuntimeState.binCount - 1)))
                let energy = Double(state.bins[binIdx])
                let swell = sin(u * .pi * (2.2 + Double(l) * 0.45) + state.phase * (0.7 + Double(l) * 0.18) + Double(l) * 1.1)
                let y = baseY - (energy * 0.65 + (swell * 0.5 + 0.5) * 0.35) * amp
                let pt = CGPoint(x: u * w, y: y)
                if s == 0 { ridge.move(to: pt) } else { ridge.addLine(to: pt) }
            }
            var fillPath = ridge
            fillPath.addLine(to: CGPoint(x: w, y: h))
            fillPath.addLine(to: CGPoint(x: 0, y: h))
            fillPath.closeSubpath()

            let col = l % 2 == 0 ? colors.primary : colors.secondary
            context.fill(
                fillPath,
                with: .linearGradient(
                    Gradient(colors: [col.opacity(0.28 + frac * 0.25), Color(hex: "#070609").opacity(0.92)]),
                    startPoint: CGPoint(x: w * 0.5, y: baseY - amp),
                    endPoint: CGPoint(x: w * 0.5, y: h)
                )
            )
            strokeNeon(context: &context, path: ridge, color: (l == layers - 1 ? colors.highlight : col).opacity(0.85), lineWidth: 1.5, allowGlow: allowGlow && l >= layers - 2)
        }
    }

    // 17. Tinh thể lăng kính — Faceted geometric radial shards scaling with treble/bass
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

        for i in 0..<shardCount {
            let angle = (Double(i) / Double(shardCount)) * .pi * 2.0 + state.phase * 0.22
            let spread = (.pi / Double(shardCount)) * 0.78
            let bin = (i * 4) % AudioVisualizerRuntimeState.binCount
            let val = Double(state.bins[bin])
            let tipR = baseR * (1.55 + val * 2.15 + state.trebleEnergy * 0.45)
            let midR = baseR * (0.92 + val * 0.55)

            let inner = CGPoint(x: cx + cos(angle) * (baseR * 0.35), y: cy + sin(angle) * (baseR * 0.35))
            let left = CGPoint(x: cx + cos(angle - spread) * midR, y: cy + sin(angle - spread) * midR)
            let tip = CGPoint(x: cx + cos(angle) * tipR, y: cy + sin(angle) * tipR)
            let right = CGPoint(x: cx + cos(angle + spread) * midR, y: cy + sin(angle + spread) * midR)

            var leftFacet = Path()
            leftFacet.move(to: inner); leftFacet.addLine(to: left); leftFacet.addLine(to: tip); leftFacet.closeSubpath()

            var rightFacet = Path()
            rightFacet.move(to: inner); rightFacet.addLine(to: tip); rightFacet.addLine(to: right); rightFacet.closeSubpath()

            let col = i % 2 == 0 ? colors.primary : colors.secondary
            context.fill(leftFacet, with: .color(col.opacity(0.28 + val * 0.38)))
            context.fill(rightFacet, with: .color(colors.tertiary.opacity(0.22 + val * 0.30)))

            var outline = Path()
            outline.move(to: inner); outline.addLine(to: left); outline.addLine(to: tip); outline.addLine(to: right); outline.closeSubpath()
            strokeNeon(context: &context, path: outline, color: colors.highlight.opacity(0.75), lineWidth: 1.1, allowGlow: allowGlow && i % 2 == 0)
        }
    }

    // 18. Pháo hoa nhịp bass — Radial spark arcs erupting on bass transients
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

        // Central bass bloom burst
        let petals = 24
        for i in 0..<petals {
            let a = (Double(i) / Double(petals)) * .pi * 2.0 + state.phase * 0.35
            let val = Double(state.bins[(i * 2 + 2) % AudioVisualizerRuntimeState.binCount])
            let r0 = scale * 0.05
            let r1 = scale * (0.12 + val * 0.28 + state.beatFlash * 0.10)
            var arc = Path()
            arc.move(to: CGPoint(x: cx + cos(a) * r0, y: cy + sin(a) * r0))
            arc.addLine(to: CGPoint(x: cx + cos(a) * r1, y: cy + sin(a) * r1))
            let col = i % 3 == 0 ? colors.highlight : (i % 3 == 1 ? colors.primary : colors.secondary)
            context.stroke(arc, with: .color(col.opacity(0.35 + val * 0.65)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
        }

        // Ballistic transient spark trails
        for s in state.sparks where s.life > 0.01 {
            let ratio = min(1.0, s.life / max(0.1, s.maxLife))
            let px = cx + s.x * scale
            let py = cy + s.y * scale
            let tx = cx + (s.x - s.vx * 0.07) * scale
            let ty = cy + (s.y - s.vy * 0.07) * scale
            let col = s.colorSlot == 0 ? colors.highlight : (s.colorSlot == 1 ? colors.primary : colors.secondary)
            var trail = Path()
            trail.move(to: CGPoint(x: tx, y: ty))
            trail.addLine(to: CGPoint(x: px, y: py))
            strokeNeon(context: &context, path: trail, color: col.opacity(ratio), lineWidth: CGFloat(1.5 + ratio * 1.8), allowGlow: allowGlow)
            let dotR = 2.0 + ratio * 2.8
            context.fill(Path(ellipseIn: CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)), with: .color(colors.highlight.opacity(ratio)))
        }
    }

    // 19. Radar sóng âm — Sweeping radar beam lighting up radial frequency blips
    private static func drawSonarRadar(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = min(Double(size.width), Double(size.height)) * 0.40

        // Concentric radar rings + crosshairs
        for k in 1...4 {
            let r = maxR * Double(k) / 4.0
            context.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(colors.primary.opacity(0.24)), lineWidth: 1.0)
        }
        var cross = Path()
        cross.move(to: CGPoint(x: cx - maxR, y: cy)); cross.addLine(to: CGPoint(x: cx + maxR, y: cy))
        cross.move(to: CGPoint(x: cx, y: cy - maxR)); cross.addLine(to: CGPoint(x: cx, y: cy + maxR))
        context.stroke(cross, with: .color(colors.primary.opacity(0.18)), lineWidth: 0.9)

        // Sweeping luminous wedge
        let sweep = state.radarAngle
        for slice in 0..<12 {
            let frac = Double(slice) / 12.0
            let a1 = sweep - frac * 0.85
            let a0 = a1 - 0.08
            var wedge = Path()
            wedge.move(to: CGPoint(x: cx, y: cy))
            wedge.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(maxR), startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
            wedge.closeSubpath()
            context.fill(wedge, with: .color(colors.primary.opacity((1.0 - frac) * 0.22)))
        }

        // Leading radar beam
        var beam = Path()
        beam.move(to: CGPoint(x: cx, y: cy))
        beam.addLine(to: CGPoint(x: cx + cos(sweep) * maxR, y: cy + sin(sweep) * maxR))
        strokeNeon(context: &context, path: beam, color: colors.highlight, lineWidth: 2.0, allowGlow: allowGlow)

        // Polar frequency blips illuminated by the sweeping beam
        let blipCount = 32
        for i in 0..<blipCount {
            let a = (Double(i) / Double(blipCount)) * .pi * 2.0
            var diff = (sweep - a).truncatingRemainder(dividingBy: .pi * 2.0)
            if diff < 0 { diff += .pi * 2.0 }
            let afterglow = max(0.15, 1.0 - diff / (.pi * 1.45))
            let val = Double(state.bins[(i * 2) % AudioVisualizerRuntimeState.binCount])
            let r = maxR * (0.18 + val * 0.78)
            let bx = cx + cos(a) * r
            let by = cy + sin(a) * r
            let br = 2.5 + val * 4.2 * afterglow
            let col = afterglow > 0.75 ? colors.highlight : colors.primary
            context.fill(Path(ellipseIn: CGRect(x: bx - br, y: by - br, width: br * 2, height: br * 2)), with: .color(col.opacity(afterglow)))
        }
    }

    // 20. Cột đối xứng Cyber — Split dual-channel futuristic bars with scanline glow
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
        let rows = 20
        let padY = h * 0.16
        let usableH = h - padY * 2
        let rowStep = usableH / Double(rows)
        let barH = max(3.5, rowStep * 0.56)
        let maxHalfW = w * 0.42

        // Central cyber spine
        var spine = Path()
        spine.move(to: CGPoint(x: cx, y: padY - 12))
        spine.addLine(to: CGPoint(x: cx, y: h - padY + 12))
        strokeNeon(context: &context, path: spine, color: colors.highlight.opacity(0.8), lineWidth: 1.5, allowGlow: allowGlow)

        for r in 0..<rows {
            let binL = (r * 3) % AudioVisualizerRuntimeState.binCount
            let binR = (r * 3 + 1) % AudioVisualizerRuntimeState.binCount
            let valL = Double(state.bins[binL])
            let valR = Double(state.bins[binR])
            let lenL = max(8.0, valL * maxHalfW)
            let lenR = max(8.0, valR * maxHalfW)
            let y = padY + Double(r) * rowStep + (rowStep - barH) * 0.5

            let leftRect = CGRect(x: cx - 6.0 - lenL, y: y, width: lenL, height: barH)
            let rightRect = CGRect(x: cx + 6.0, y: y, width: lenR, height: barH)

            context.fill(
                Path(roundedRect: leftRect, cornerRadius: 2.0),
                with: .linearGradient(
                    Gradient(colors: [colors.highlight, colors.primary, colors.tertiary]),
                    startPoint: CGPoint(x: leftRect.minX, y: leftRect.midY),
                    endPoint: CGPoint(x: leftRect.maxX, y: leftRect.midY)
                )
            )
            context.fill(
                Path(roundedRect: rightRect, cornerRadius: 2.0),
                with: .linearGradient(
                    Gradient(colors: [colors.tertiary, colors.secondary, colors.highlight]),
                    startPoint: CGPoint(x: rightRect.minX, y: rightRect.midY),
                    endPoint: CGPoint(x: rightRect.maxX, y: rightRect.midY)
                )
            )
        }
    }

    // 21. Dải lụa Harmonic — Overlapping interference sine ribbons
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
        let ribbonCount = 9
        let steps = 72

        for r in 0..<ribbonCount {
            let frac = Double(r) / Double(ribbonCount - 1)
            let bin = (r * 6 + 4) % AudioVisualizerRuntimeState.binCount
            let energy = Double(state.bins[bin])
            let freq = 1.6 + frac * 3.4
            let speed = 1.3 + Double(r % 3) * 0.55
            var path = Path()
            for i in 0...steps {
                let u = Double(i) / Double(steps)
                let env = sin(u * .pi)
                let y = midY + sin(u * .pi * freq + state.phase * speed + frac * 3.2)
                    * cos(u * .pi * 1.5 - state.phase * 0.8 + frac * 1.7)
                    * h * (0.14 + energy * 0.28) * env
                let pt = CGPoint(x: u * w, y: y)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            let col = r % 3 == 0 ? colors.primary : (r % 3 == 1 ? colors.secondary : colors.tertiary)
            strokeNeon(context: &context, path: path, color: col.opacity(0.45 + energy * 0.50), lineWidth: CGFloat(1.1 + energy * 1.6), allowGlow: allowGlow && r % 2 == 0)
        }
    }

    // 22. Hố đen vũ trụ — Dark core with swirling accretion spectrum ring
    private static func drawBlackHole(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let coreR = min(Double(size.width), Double(size.height)) * (0.14 + state.bassEnergy * 0.025)

        // Tilted glowing accretion disk rings
        for ring in 0..<5 {
            let frac = Double(ring) / 4.0
            let rx = coreR * (1.85 + frac * 1.35 + state.midEnergy * 0.35)
            let ry = rx * 0.32
            var orbit = Path()
            for s in 0...64 {
                let t = (Double(s) / 64.0) * .pi * 2.0
                let wobble = Double(state.bins[(s + ring * 7) % AudioVisualizerRuntimeState.binCount]) * 10.0
                let px = cx + cos(t) * (rx + wobble)
                let py = cy + sin(t) * (ry + wobble * 0.35)
                if s == 0 { orbit.move(to: CGPoint(x: px, y: py)) } else { orbit.addLine(to: CGPoint(x: px, y: py)) }
            }
            let col = ring % 2 == 0 ? colors.primary : colors.secondary
            strokeNeon(context: &context, path: orbit, color: col.opacity(0.32 + (1.0 - frac) * 0.58), lineWidth: CGFloat(2.2 - frac * 0.8), allowGlow: allowGlow && ring < 3)
        }

        // Gravitational photon ring with radial spectrum flares
        var photonPath = Path()
        for i in 0...64 {
            let idx = i % 64
            let a = (Double(idx) / 64.0) * .pi * 2.0 - state.phase * 0.65
            let val = Double(state.bins[idx])
            let r = coreR * (1.14 + val * 0.42)
            let pt = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
            if i == 0 { photonPath.move(to: pt) } else { photonPath.addLine(to: pt) }
        }
        strokeNeon(context: &context, path: photonPath, color: colors.highlight, lineWidth: 2.2, allowGlow: allowGlow)

        // Absolute pitch-black event horizon core
        let holeRect = CGRect(x: cx - coreR, y: cy - coreR, width: coreR * 2, height: coreR * 2)
        context.fill(Path(ellipseIn: holeRect), with: .color(.black))
        context.stroke(Path(ellipseIn: holeRect), with: .color(colors.primary.opacity(0.9)), lineWidth: 1.8)
    }

    // 23. Quỹ đạo hành tinh — Tilted 3D elliptical audio-reactive orbital rings
    private static func drawOrbitRings(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let maxR = min(Double(size.width), Double(size.height)) * 0.39
        let ringCount = 5

        // Central star planet
        let starR = maxR * (0.14 + state.bassEnergy * 0.05)
        let starRect = CGRect(x: cx - starR, y: cy - starR, width: starR * 2, height: starR * 2)
        context.fill(
            Path(ellipseIn: starRect),
            with: .radialGradient(
                Gradient(colors: [colors.highlight, colors.primary, colors.tertiary]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 2,
                endRadius: CGFloat(starR)
            )
        )

        for r in 0..<ringCount {
            let frac = Double(r + 1) / Double(ringCount)
            let rx = maxR * (0.32 + frac * 0.68)
            let ry = rx * (0.34 + Double(r % 2) * 0.14)
            let tilt = -0.45 + Double(r) * 0.28 + sin(state.phase * 0.4 + Double(r)) * 0.08
            let cosT = cos(tilt)
            let sinT = sin(tilt)
            let bin = (r * 11 + 3) % AudioVisualizerRuntimeState.binCount
            let energy = Double(state.bins[bin])

            var ellipse = Path()
            for s in 0...64 {
                let a = (Double(s) / 64.0) * .pi * 2.0
                let ex = cos(a) * rx * (1.0 + energy * 0.08)
                let ey = sin(a) * ry * (1.0 + energy * 0.08)
                let px = cx + ex * cosT - ey * sinT
                let py = cy + ex * sinT + ey * cosT
                if s == 0 { ellipse.move(to: CGPoint(x: px, y: py)) } else { ellipse.addLine(to: CGPoint(x: px, y: py)) }
            }
            let col = r % 2 == 0 ? colors.primary : colors.secondary
            strokeNeon(context: &context, path: ellipse, color: col.opacity(0.65), lineWidth: CGFloat(1.3 + energy * 1.4), allowGlow: allowGlow && r % 2 == 0)

            // Orbiting glowing satellite
            let satA = state.phase * (1.1 + Double(ringCount - r) * 0.25) + Double(r) * 1.4
            let sx0 = cos(satA) * rx * (1.0 + energy * 0.08)
            let sy0 = sin(satA) * ry * (1.0 + energy * 0.08)
            let sx = cx + sx0 * cosT - sy0 * sinT
            let sy = cy + sx0 * sinT + sy0 * cosT
            let sr = 4.0 + energy * 4.5
            context.fill(Path(ellipseIn: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2)), with: .color(colors.highlight))
        }
    }

    // 24. Đồng hồ VU cổ điển — Dual stereo analog VU meter needles + warm scale illumination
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

        let meterW: Double = isWide ? min(w * 0.43, 300.0) : min(w * 0.84, 340.0)
        let meterH: Double = isWide ? min(h * 0.44, 210.0) : min(h * 0.26, 175.0)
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

        drawSingleVUMeter(context: &context, rect: rectL, label: "L · CH1", level: state.vuLeft, peak: state.vuLeftPeak, colors: colors, allowGlow: allowGlow)
        drawSingleVUMeter(context: &context, rect: rectR, label: "R · CH2", level: state.vuRight, peak: state.vuRightPeak, colors: colors, allowGlow: allowGlow)
    }

    private static func drawSingleVUMeter(
        context: inout GraphicsContext,
        rect: CGRect,
        label: String,
        level: Double,
        peak: Double,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let bezel = Path(roundedRect: rect, cornerRadius: 16)
        context.fill(
            bezel,
            with: .radialGradient(
                Gradient(colors: [
                    colors.primary.opacity(0.24),
                    colors.ambient.opacity(0.92),
                    Color(hex: "#0A0B0F")
                ]),
                center: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.35),
                startRadius: 8,
                endRadius: max(rect.width, rect.height) * 0.85
            )
        )
        context.stroke(bezel, with: .color(colors.primary.opacity(0.55)), lineWidth: 1.5)

        let pivot = CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.14)
        let arcR = min(Double(rect.width) * 0.44, Double(rect.height) * 0.92)
        let startA = -Double.pi * 0.76
        let endA = -Double.pi * 0.24
        let redStartA = startA + (endA - startA) * 0.72

        // Main dB arc
        var normalArc = Path()
        normalArc.addArc(center: pivot, radius: CGFloat(arcR), startAngle: .radians(startA), endAngle: .radians(redStartA), clockwise: false)
        context.stroke(normalArc, with: .color(colors.highlight.opacity(0.75)), lineWidth: 2.0)

        // Redline +0..+3dB arc
        var redArc = Path()
        redArc.addArc(center: pivot, radius: CGFloat(arcR), startAngle: .radians(redStartA), endAngle: .radians(endA), clockwise: false)
        context.stroke(redArc, with: .color(Color(hex: "#FF3B5C")), lineWidth: 3.0)

        // Scale ticks
        let ticks = 15
        for t in 0...ticks {
            let f = Double(t) / Double(ticks)
            let a = startA + f * (endA - startA)
            let isMajor = t % 3 == 0
            let r0 = arcR - (isMajor ? 11.0 : 6.0)
            let r1 = arcR + (isMajor ? 3.0 : 1.0)
            var tick = Path()
            tick.move(to: CGPoint(x: Double(pivot.x) + cos(a) * r0, y: Double(pivot.y) + sin(a) * r0))
            tick.addLine(to: CGPoint(x: Double(pivot.x) + cos(a) * r1, y: Double(pivot.y) + sin(a) * r1))
            let tickColor = f >= 0.72 ? Color(hex: "#FF3B5C") : colors.highlight.opacity(isMajor ? 0.9 : 0.45)
            context.stroke(tick, with: .color(tickColor), lineWidth: isMajor ? 1.6 : 1.0)
        }

        // Peak marker dot on scale
        let peakA = startA + min(max(peak, 0.0), 1.0) * (endA - startA)
        let pkX = Double(pivot.x) + cos(peakA) * (arcR + 7.0)
        let pkY = Double(pivot.y) + sin(peakA) * (arcR + 7.0)
        context.fill(Path(ellipseIn: CGRect(x: pkX - 2.6, y: pkY - 2.6, width: 5.2, height: 5.2)), with: .color(peak > 0.74 ? Color(hex: "#FF3B5C") : colors.primary))

        // Channel label
        let text = Text(label)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .foregroundStyle(colors.highlight.opacity(0.8))
        context.draw(text, at: CGPoint(x: rect.minX + 36, y: rect.minY + 18))

        let vuLabel = Text("VU")
            .font(.system(size: 13, weight: .heavy, design: .serif))
            .foregroundStyle(colors.primary.opacity(0.9))
        context.draw(vuLabel, at: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.12))

        // Analog physics needle clipped inside bezel
        let clampedLvl = min(max(level, 0.0), 1.02)
        let needleA = startA + clampedLvl * (endA - startA)
        let tipX = Double(pivot.x) + cos(needleA) * (arcR + 4.0)
        let tipY = Double(pivot.y) + sin(needleA) * (arcR + 4.0)
        let baseX = Double(pivot.x) + cos(needleA) * (arcR * 0.25)
        let baseY = Double(pivot.y) + sin(needleA) * (arcR * 0.25)

        var needle = Path()
        needle.move(to: CGPoint(x: baseX, y: baseY))
        needle.addLine(to: CGPoint(x: tipX, y: tipY))
        let needleColor = clampedLvl > 0.76 ? Color(hex: "#FF4D6D") : colors.highlight
        context.drawLayer { layer in
            layer.clip(to: bezel)
            strokeNeon(context: &layer, path: needle, color: needleColor, lineWidth: 2.0, allowGlow: allowGlow)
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
                                Text(item.title)
                                    .font(.caption.weight(selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .black : .white.opacity(0.84))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(
                                        Capsule(style: .continuous)
                                            .fill(selected ? Color.white : Color.white.opacity(0.12))
                                    )
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(Color.white.opacity(selected ? 0 : 0.12), lineWidth: 0.7)
                                    )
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
