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
        case .mirrorHorizon: return "Xa lộ Neon 3D"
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
    var fireworkEngine = AudioVisualizerFireworkEngine()
    var stars: [VisualizerStar]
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

        // Plane 2: Unified spatial foreground depth-of-field parallax + optical framing (skipping hardware faceplates)
        if preset != .classicVU && preset != .matrixLED {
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
        context.fill(
            Path(rect),
            with: .linearGradient(
                Gradient(colors: [
                    Color(hex: "#020308"),
                    colors.ambient.opacity(0.72),
                    Color(hex: "#03040A")
                ]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: h)
            )
        )

        // Drifting dual-pole volumetric nebula light wells for genuine background depth
        let maxR = max(w, h) * (0.62 + state.bassEnergy * 0.16)
        let glowAlpha = 0.17 + state.overallEnergy * 0.15 + state.beatFlash * 0.08
        let orbitA = state.phase * 0.16
        let pole1 = CGPoint(
            x: w * (0.50 + cos(orbitA) * 0.14),
            y: h * (0.44 + sin(orbitA * 0.8) * 0.08)
        )
        let pole2 = CGPoint(
            x: w * (0.50 - cos(orbitA * 0.9) * 0.16),
            y: h * (0.56 - sin(orbitA * 0.7) * 0.09)
        )
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [
                        colors.primary.opacity(glowAlpha),
                        colors.tertiary.opacity(glowAlpha * 0.34),
                        Color.clear
                    ]),
                    center: pole1,
                    startRadius: 4,
                    endRadius: CGFloat(maxR)
                )
            )
            layer.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [
                        colors.secondary.opacity(glowAlpha * 0.72),
                        colors.ambient.opacity(glowAlpha * 0.22),
                        Color.clear
                    ]),
                    center: pole2,
                    startRadius: 4,
                    endRadius: CGFloat(maxR * 0.85)
                )
            )

            // Subtle anamorphic horizontal focal sweep reacting to bass hits
            let sweepAlpha = 0.05 + state.beatFlash * 0.14 + state.midEnergy * 0.06
            let sweepH = max(24.0, h * (0.10 + state.bassEnergy * 0.06))
            let sweepRect = CGRect(x: 0, y: h * 0.50 - sweepH * 0.5, width: w, height: sweepH)
            layer.fill(
                Path(sweepRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color.clear,
                        colors.primary.opacity(sweepAlpha),
                        colors.highlight.opacity(sweepAlpha * 0.9),
                        colors.secondary.opacity(sweepAlpha),
                        Color.clear
                    ]),
                    startPoint: CGPoint(x: 0, y: h * 0.50),
                    endPoint: CGPoint(x: w, y: h * 0.50)
                )
            )
        }
    }

    /// Unified foreground spatial cohesion pass: parallax bokeh depth-of-field dust, cinematic optical vignette & beat perimeter aura.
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
        let rect = CGRect(origin: .zero, size: size)

        // 1. Foreground parallax light motes (larger, softer & faster than distant stars for 3-plane depth)
        let isCompactThumb = minDim < 140
        let moteCount = isCompactThumb ? 6 : (allowGlow ? 16 : 8)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for i in 0..<moteCount {
                let fi = Double(i)
                let seedA = sin(fi * 73.13 + 19.7) * 43758.5453
                let seedB = sin(fi * 149.9 + 53.1) * 43758.5453
                let baseU = seedA - floor(seedA)
                let baseV = seedB - floor(seedB)
                // Parallax drift speed scales with depth layer (near camera moves noticeably faster)
                let depthLayer = 0.55 + Double(i % 3) * 0.25
                let driftX = sin(state.phase * (0.34 * depthLayer) + fi * 1.9) * (w * 0.06 * depthLayer)
                let driftY = ((baseV - state.phase * 0.028 * depthLayer).truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
                let px = baseU * w + driftX
                let py = driftY * h
                let pulse = 0.45 + 0.55 * sin(state.phase * 1.4 + fi * 2.3)
                let r = (isCompactThumb ? 1.8 : 3.2) * depthLayer * (1.0 + state.trebleEnergy * 0.45 + state.beatFlash * 0.28)
                let alpha = (0.09 + state.overallEnergy * 0.12) * pulse * sin(driftY * .pi)
                let col = i % 3 == 0 ? colors.highlight : (i % 3 == 1 ? colors.primary : colors.secondary)
                let bokehRect = CGRect(x: px - r * 2.4, y: py - r * 2.4, width: r * 4.8, height: r * 4.8)
                layer.fill(
                    Path(ellipseIn: bokehRect),
                    with: .radialGradient(
                        Gradient(colors: [col.opacity(alpha * 1.5), col.opacity(alpha * 0.35), Color.clear]),
                        center: CGPoint(x: px, y: py),
                        startRadius: 0.4,
                        endRadius: CGFloat(r * 2.4)
                    )
                )
            }

            // 2. Subtle beat-coupled perimeter breathing glow binding screen edges to the rhythm
            if allowGlow && !isCompactThumb {
                let edgeAlpha = 0.04 + state.bassEnergy * 0.08 + state.beatFlash * 0.11
                let bandH = h * 0.14
                layer.fill(
                    Path(CGRect(x: 0, y: 0, width: w, height: bandH)),
                    with: .linearGradient(
                        Gradient(colors: [colors.primary.opacity(edgeAlpha), Color.clear]),
                        startPoint: CGPoint(x: w * 0.5, y: 0),
                        endPoint: CGPoint(x: w * 0.5, y: bandH)
                    )
                )
                layer.fill(
                    Path(CGRect(x: 0, y: h - bandH, width: w, height: bandH)),
                    with: .linearGradient(
                        Gradient(colors: [Color.clear, colors.secondary.opacity(edgeAlpha)]),
                        startPoint: CGPoint(x: w * 0.5, y: h - bandH),
                        endPoint: CGPoint(x: w * 0.5, y: h)
                    )
                )
            }
        }

        // 3. Soft cinematic optical vignette framing the depth center
        if !isCompactThumb {
            context.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color.clear,
                        Color.clear,
                        Color.black.opacity(0.36)
                    ]),
                    center: CGPoint(x: w * 0.5, y: h * 0.5),
                    startRadius: CGFloat(minDim * 0.30),
                    endRadius: CGFloat(hypot(w, h) * 0.56)
                )
            )
        }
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
                layer.stroke(rail, with: .color(col.opacity(0.50)), lineWidth: 2.4)
            }
            for ring in rings {
                layer.stroke(
                    ring.path,
                    with: .color(ring.color.opacity(ring.alpha * 0.95)),
                    style: StrokeStyle(lineWidth: ring.lw * 2.4, lineCap: .round, lineJoin: .round)
                )
            }
        }

        // Crisp luminous rails + white-hot core rings + travelling rail energy pulses binding core to outer walls
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for (rail, col) in railPaths {
                layer.stroke(rail, with: .color(col.opacity(0.42)), lineWidth: 1.15)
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
            // Outward harmonic light packets racing along the 10 tunnel rails from singularity to foreground
            for s in 0..<sides {
                let pts = railPoints[s]
                guard pts.count >= 4 else { continue }
                let packetU = ((state.phase * 0.85 + Double(s) * 0.19).truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
                let fIdx = packetU * Double(pts.count - 1)
                let i0 = min(pts.count - 2, max(0, Int(fIdx)))
                let frac = fIdx - Double(i0)
                let p0 = pts[i0]
                let p1 = pts[i0 + 1]
                let px = Double(p0.x) + (Double(p1.x) - Double(p0.x)) * frac
                let py = Double(p0.y) + (Double(p1.y) - Double(p0.y)) * frac
                let pR = 2.0 + packetU * (3.2 + state.bassEnergy * 2.5)
                let col = colors.interpolatedColor(at: Double(s) / Double(sides))
                layer.fill(
                    Path(ellipseIn: CGRect(x: px - pR * 1.8, y: py - pR * 1.8, width: pR * 3.6, height: pR * 3.6)),
                    with: .color(col.opacity(0.42 * packetU))
                )
                layer.fill(
                    Path(ellipseIn: CGRect(x: px - pR * 0.65, y: py - pR * 0.65, width: pR * 1.3, height: pR * 1.3)),
                    with: .color(Color.white.opacity(0.92 * packetU))
                )
            }
            // Foreground hyperspace speed needles rushing past the edges
            let needleCount = 16
            for n in 0..<needleCount {
                let u = Double(n) / Double(needleCount)
                let angle = u * .pi * 2.0 + state.phase * 0.08
                let prog = (state.phase * (0.95 + Double(n % 3) * 0.22) + u * 4.3).truncatingRemainder(dividingBy: 1.0)
                let rStart = maxR * (0.14 + pow(prog, 2.2) * 0.86)
                let rEnd = rStart + maxR * (0.04 + prog * (0.12 + state.bassEnergy * 0.08))
                var needle = Path()
                needle.move(to: CGPoint(x: cx + cos(angle) * rStart, y: cy + sin(angle) * rStart))
                needle.addLine(to: CGPoint(x: cx + cos(angle) * rEnd, y: cy + sin(angle) * rEnd))
                let col = colors.interpolatedColor(at: u)
                layer.stroke(
                    needle,
                    with: .color(col.opacity(sin(prog * .pi) * (0.35 + state.trebleEnergy * 0.35))),
                    style: StrokeStyle(lineWidth: CGFloat(0.8 + prog * 1.4), lineCap: .round)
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

    // 2. Thanh lăng trụ — Luminous glass spectrum prisms + connected harmonic crest ribbon + parallax ghost wave + mirror floor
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

        // Distant parallax ghost spectrum silhouette behind the main glass prisms for genuine stage depth
        var ghostPts: [CGPoint] = []
        ghostPts.reserveCapacity(barCount)
        for i in 0..<barCount {
            let u = Double(i) / Double(barCount - 1)
            let ghostVal = periodicSample(state.bins, u: u + 0.14)
            let gx = padX + u * usableW
            let gy = horizonY - (14.0 + ghostVal * maxBarH * 0.68) - sin(u * .pi * 3.0 + state.phase * 0.9) * 8.0
            ghostPts.append(CGPoint(x: gx, y: gy))
        }
        let ghostWave = smoothOpenPath(points: ghostPts)
        var ghostFill = ghostWave
        ghostFill.addLine(to: CGPoint(x: w - padX, y: horizonY))
        ghostFill.addLine(to: CGPoint(x: padX, y: horizonY))
        ghostFill.closeSubpath()
        context.fill(
            ghostFill,
            with: .linearGradient(
                Gradient(colors: [colors.tertiary.opacity(0.24), colors.secondary.opacity(0.08), Color.clear]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY - maxBarH * 0.72),
                endPoint: CGPoint(x: w * 0.5, y: horizonY)
            )
        )
        context.stroke(ghostWave, with: .color(colors.tertiary.opacity(0.32)), lineWidth: 1.1)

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
            let tipPoint: CGPoint
            let reflTipPoint: CGPoint
        }
        var bars: [BarSpec] = []
        bars.reserveCapacity(barCount)
        var crestPts: [CGPoint] = []
        var reflCrestPts: [CGPoint] = []
        crestPts.reserveCapacity(barCount)
        reflCrestPts.reserveCapacity(barCount)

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
            let tipPt = CGPoint(x: barRect.midX, y: CGFloat(peakY + 1.6))
            let reflTipPt = CGPoint(x: barRect.midX, y: CGFloat(horizonY + 3.0 + reflH))
            crestPts.append(tipPt)
            reflCrestPts.append(reflTipPt)
            bars.append(BarSpec(rect: barRect, path: rounded, capRect: capRect, reflRect: reflRect, col: col, topCol: topCol, val: val, tipPoint: tipPt, reflTipPoint: reflTipPt))
        }

        // Continuous luminous harmonic crest ribbon weaving across all 34 prism peaks
        let crestRibbon = smoothOpenPath(points: crestPts)
        let reflRibbon = smoothOpenPath(points: reflCrestPts)
        var ribbonCurtain = crestRibbon
        ribbonCurtain.addLine(to: CGPoint(x: bars.last?.rect.midX ?? CGFloat(w), y: CGFloat(horizonY)))
        ribbonCurtain.addLine(to: CGPoint(x: bars.first?.rect.midX ?? 0, y: CGFloat(horizonY)))
        ribbonCurtain.closeSubpath()

        context.fill(
            ribbonCurtain,
            with: .linearGradient(
                Gradient(colors: [colors.primary.opacity(0.16), colors.secondary.opacity(0.06), Color.clear]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY - maxBarH),
                endPoint: CGPoint(x: w * 0.5, y: horizonY)
            )
        )

        // Metal additive bloom behind bars + peak caps + continuous crest ribbon + horizon laser seam
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.85) { layer in
            layer.stroke(crestRibbon, with: .color(colors.highlight.opacity(0.85)), lineWidth: 3.2)
            for b in bars {
                layer.fill(b.path, with: .color(b.col.opacity(0.62 + b.val * 0.32)))
                layer.fill(Path(roundedRect: b.capRect, cornerRadius: 1.6), with: .color(Color.white.opacity(0.95)))
            }
            var seam = Path()
            seam.move(to: CGPoint(x: 0, y: horizonY))
            seam.addLine(to: CGPoint(x: w, y: horizonY))
            layer.stroke(seam, with: .color(colors.highlight.opacity(0.9)), lineWidth: 4.0)
        }

        // Mirror floor reflection (soft vertical falloff + reflected harmonic crest)
        for b in bars {
            let reflPath = Path(roundedRect: b.reflRect, cornerRadius: CGFloat(barW * 0.32))
            context.fill(
                reflPath,
                with: .linearGradient(
                    Gradient(colors: [b.col.opacity(0.42), b.col.opacity(0.12), Color.clear]),
                    startPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.minY),
                    endPoint: CGPoint(x: b.reflRect.midX, y: b.reflRect.maxY)
                )
            )
        }
        context.stroke(
            reflRibbon,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.primary.opacity(0.28), colors.secondary.opacity(0.28), Color.clear]),
                startPoint: CGPoint(x: padX, y: horizonY),
                endPoint: CGPoint(x: w - padX, y: horizonY)
            ),
            lineWidth: 1.1
        )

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

        // Crisp unified harmonic energy crest line tying every peak cap together
        context.stroke(
            crestRibbon,
            with: .linearGradient(
                Gradient(colors: [colors.primary.opacity(0.82), Color.white.opacity(0.95), colors.secondary.opacity(0.82)]),
                startPoint: CGPoint(x: padX, y: horizonY - maxBarH * 0.5),
                endPoint: CGPoint(x: w - padX, y: horizonY - maxBarH * 0.5)
            ),
            style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round)
        )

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

    // 3. Xa lộ Neon 3D — Outrun 3D perspective scrolling neon laser grid highway + twin audio-driven wireframe mountain ranges + horizon flare
    private static func drawMirrorHorizon(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let w = Double(size.width)
        let h = Double(size.height)
        let horizonY = h * 0.50
        let cx = w * 0.5

        // Deep vapor-violet sky gradient + stars
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: horizonY + 2)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#050212"), Color(hex: "#160728"), colors.secondary.opacity(0.28)]),
                startPoint: CGPoint(x: cx, y: 0),
                endPoint: CGPoint(x: cx, y: horizonY)
            )
        )
        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 55, maxYFraction: 0.46)

        // Dark reflective laser-highway ground plane below horizon
        context.fill(
            Path(CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)),
            with: .linearGradient(
                Gradient(colors: [colors.tertiary.opacity(0.22), Color(hex: "#070312"), Color(hex: "#020208")]),
                startPoint: CGPoint(x: cx, y: horizonY),
                endPoint: CGPoint(x: cx, y: h)
            )
        )

        // 1. Twin audio-reactive polygonal mountain ranges flanking the central highway pass
        let mPts = 32
        var mountainRidge: [CGPoint] = []
        mountainRidge.reserveCapacity(mPts + 1)
        for i in 0...mPts {
            let u = Double(i) / Double(mPts)
            let distFromRoad = abs(u - 0.5) * 2.0 // 0 at road center, 1 at edges
            let valleyFactor = min(1.0, max(0.0, (distFromRoad - 0.14) / 0.86))
            let val = periodicSample(state.bins, u: distFromRoad * 0.65)
            let crag = 0.55 + 0.45 * abs(sin(Double(i) * 1.9 + 0.4))
            let peakH = valleyFactor * (14.0 + val * h * 0.30 * crag)
            mountainRidge.append(CGPoint(x: u * w, y: horizonY - peakH))
        }
        var mFill = Path()
        mFill.move(to: CGPoint(x: 0, y: horizonY))
        for pt in mountainRidge { mFill.addLine(to: pt) }
        mFill.addLine(to: CGPoint(x: w, y: horizonY))
        mFill.closeSubpath()

        var mWire = Path()
        for (idx, pt) in mountainRidge.enumerated() {
            if idx == 0 { mWire.move(to: pt) } else { mWire.addLine(to: pt) }
        }
        // Subtle polygonal ridge struts inside mountain silhouette
        var mStruts = Path()
        for idx in stride(from: 2, to: mountainRidge.count - 1, by: 2) {
            let pt = mountainRidge[idx]
            if Double(pt.y) < horizonY - 8.0 {
                mStruts.move(to: pt)
                mStruts.addLine(to: CGPoint(x: pt.x + (Double(pt.x) < cx ? 10 : -10), y: horizonY))
            }
        }

        // 2. 3D Perspective Laser Grid Floor rushing toward viewer!
        var gridLines = Path()
        let radialCount = 16
        for i in -radialCount/2...radialCount/2 {
            let frac = Double(i) / Double(radialCount / 2)
            let topX = cx + frac * w * 0.08
            let botX = cx + frac * w * 1.45
            gridLines.move(to: CGPoint(x: topX, y: horizonY))
            gridLines.addLine(to: CGPoint(x: botX, y: h))
        }
        let scrollOffset = (state.phase * 0.62).truncatingRemainder(dividingBy: 1.0)
        let depthRows = 12
        for r in 0..<depthRows {
            let raw = (Double(r) + scrollOffset) / Double(depthRows)
            let persp = pow(raw, 2.35)
            let y = horizonY + persp * (h - horizonY)
            gridLines.move(to: CGPoint(x: 0, y: y))
            gridLines.addLine(to: CGPoint(x: w, y: y))
        }

        // Glowing central highway racing lane rails
        var roadRails = Path()
        roadRails.move(to: CGPoint(x: cx - w * 0.025, y: horizonY))
        roadRails.addLine(to: CGPoint(x: cx - w * 0.24, y: h))
        roadRails.move(to: CGPoint(x: cx + w * 0.025, y: horizonY))
        roadRails.addLine(to: CGPoint(x: cx + w * 0.24, y: h))

        var horizonLine = Path()
        horizonLine.move(to: CGPoint(x: 0, y: horizonY))
        horizonLine.addLine(to: CGPoint(x: w, y: horizonY))

        // Additive Metal bloom pass
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 13.0, opacity: 0.92) { layer in
            layer.stroke(mWire, with: .color(colors.secondary.opacity(0.9)), lineWidth: 4.5)
            layer.stroke(roadRails, with: .color(colors.primary), lineWidth: 5.5)
            layer.stroke(horizonLine, with: .color(colors.highlight), lineWidth: 6.0)
        }

        // Crisp mountain fill + neon wireframe edges
        context.fill(
            mFill,
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#180A2E"), Color(hex: "#070312")]),
                startPoint: CGPoint(x: cx, y: horizonY - h * 0.26),
                endPoint: CGPoint(x: cx, y: horizonY)
            )
        )
        context.stroke(mStruts, with: .color(colors.secondary.opacity(0.28)), lineWidth: 0.8)
        strokeNeon(context: &context, path: mWire, color: colors.secondary, lineWidth: 1.8, allowGlow: false, whiteCore: 0.78)

        // Crisp 3D floor grid & glowing road rails
        context.stroke(gridLines, with: .color(colors.primary.opacity(0.42 + state.bassEnergy * 0.28)), lineWidth: 1.05)
        strokeNeon(context: &context, path: roadRails, color: colors.primary, lineWidth: 2.2, allowGlow: false, whiteCore: 0.85)

        // Animated dashed center highway divider racing toward camera
        for d in 0..<7 {
            let t0 = ((Double(d) + scrollOffset) / 7.0)
            let t1 = min(1.0, t0 + 0.055)
            let y0 = horizonY + pow(t0, 2.35) * (h - horizonY)
            let y1 = horizonY + pow(t1, 2.35) * (h - horizonY)
            var dash = Path()
            dash.move(to: CGPoint(x: cx, y: y0))
            dash.addLine(to: CGPoint(x: cx, y: y1))
            context.stroke(dash, with: .color(colors.highlight.opacity(0.4 + t0 * 0.6)), style: StrokeStyle(lineWidth: CGFloat(1.2 + t0 * 3.0), lineCap: .round))
        }

        // Razor horizon line + vanishing-point optical flare
        strokeNeon(context: &context, path: horizonLine, color: colors.highlight, lineWidth: 1.8, allowGlow: false, whiteCore: 0.95)
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: horizonY),
            radius: min(w, h) * (0.06 + state.bassEnergy * 0.05 + state.beatFlash * 0.04),
            color: colors.highlight,
            intensity: 1.0 + state.bassEnergy * 0.45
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

        // Sweeping twilight searchlight cones behind skyline reacting to mid/treble energy
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for beam in 0..<2 {
                let bx = beam == 0 ? w * 0.24 : w * 0.76
                let swing = sin(state.phase * (0.42 + Double(beam) * 0.14) + Double(beam) * 1.9) * (w * 0.22)
                let topX = bx + swing
                let spread = w * (0.06 + state.midEnergy * 0.04)
                var cone = Path()
                cone.move(to: CGPoint(x: bx - 4, y: horizonY))
                cone.addLine(to: CGPoint(x: topX - spread, y: 0))
                cone.addLine(to: CGPoint(x: topX + spread, y: 0))
                cone.addLine(to: CGPoint(x: bx + 4, y: horizonY))
                cone.closeSubpath()
                let coneCol = beam == 0 ? colors.primary : colors.tertiary
                layer.fill(
                    cone,
                    with: .linearGradient(
                        Gradient(colors: [coneCol.opacity(0.18 + state.midEnergy * 0.14), coneCol.opacity(0.04), Color.clear]),
                        startPoint: CGPoint(x: bx, y: horizonY),
                        endPoint: CGPoint(x: topX, y: 0)
                    )
                )
            }
        }

        // Distant background parallax city skyline tier for architectural depth
        let farCount = 18
        let farStep = w / Double(farCount)
        for i in 0..<farCount {
            let u = Double(i) / Double(farCount - 1)
            let distCenter = abs(u - 0.5) * 2.0
            let farEnergy = periodicSample(state.bins, u: u + 0.22)
            let farH = max(24.0, h * (0.09 + pow(distCenter, 0.9) * 0.17) + farEnergy * h * 0.08)
            let fx = Double(i) * farStep - 2.0
            let fw = farStep + 3.0
            let farRect = CGRect(x: fx, y: horizonY - farH, width: fw, height: farH)
            context.fill(
                Path(farRect),
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#191032").opacity(0.82), Color(hex: "#0A071A").opacity(0.95)]),
                    startPoint: CGPoint(x: farRect.midX, y: farRect.minY),
                    endPoint: CGPoint(x: farRect.midX, y: farRect.maxY)
                )
            )
            context.stroke(Path(farRect), with: .color(colors.secondary.opacity(0.24)), lineWidth: 0.7)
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

        // Luminous atmospheric horizon mist tying towers & water together
        let mistH = h * 0.09
        context.fill(
            Path(CGRect(x: 0, y: horizonY - mistH * 0.65, width: w, height: mistH)),
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.primary.opacity(0.16 + state.bassEnergy * 0.12), Color.clear]),
                startPoint: CGPoint(x: w * 0.5, y: horizonY - mistH * 0.65),
                endPoint: CGPoint(x: w * 0.5, y: horizonY + mistH * 0.35)
            )
        )

        // Electric cyan-white horizon laser line
        var hLine = Path()
        hLine.move(to: CGPoint(x: 0, y: horizonY))
        hLine.addLine(to: CGPoint(x: w, y: horizonY))
        context.stroke(hLine, with: .color(Color.white.opacity(0.92)), lineWidth: 1.4)
    }

    // 5. EQ chất lỏng — 4 ultra-smooth luminous liquid ribbons + underwater caustic light shafts + iridescent glass bubbles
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

        // Subsurface volumetric caustic light shafts descending from crests into the deep water
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for shaft in 0..<5 {
                let u = (Double(shaft) + 0.5) / 5.0
                let sway = sin(state.phase * 0.7 + Double(shaft) * 1.4) * (w * 0.04)
                let topX = u * w + sway
                let botX = topX + (u - 0.5) * (w * 0.14)
                let shaftW = w * (0.045 + state.bassEnergy * 0.025)
                var ray = Path()
                ray.move(to: CGPoint(x: topX - shaftW * 0.5, y: baseY - h * 0.14))
                ray.addLine(to: CGPoint(x: topX + shaftW * 0.5, y: baseY - h * 0.14))
                ray.addLine(to: CGPoint(x: botX + shaftW * 1.35, y: h))
                ray.addLine(to: CGPoint(x: botX - shaftW * 1.35, y: h))
                ray.closeSubpath()
                let col = colors.interpolatedColor(at: u)
                layer.fill(
                    ray,
                    with: .linearGradient(
                        Gradient(colors: [Color.clear, col.opacity(0.11 + state.midEnergy * 0.08), Color.clear]),
                        startPoint: CGPoint(x: topX, y: baseY - h * 0.14),
                        endPoint: CGPoint(x: botX, y: h)
                    )
                )
            }
            // Delicate harmonic energy chord connecting all 4 wave layer crests across depth
            if waves.count >= 2 {
                let crestChain = smoothOpenPath(points: waves.map(\.peakPoint))
                layer.stroke(
                    crestChain,
                    with: .color(colors.highlight.opacity(0.28 + state.trebleEnergy * 0.25)),
                    style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: [4, 5])
                )
            }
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

    // 6. Viên nang nổi — Glowing 3D luminous pills + parallax ghost swarm + harmonic tension filaments + tethered glass floor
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

        // Background depth-recessed parallax ghost capsules (phase-shifted & softer for 3D swarm depth)
        let ghostCount = 24
        let ghostStep = (w - padX * 2) / Double(ghostCount)
        let ghostW = max(2.4, ghostStep * 0.42)
        for i in 0..<ghostCount {
            let u = Double(i) / Double(ghostCount - 1)
            let val = periodicSample(state.bins, u: u + 0.18)
            let gx = padX + Double(i) * ghostStep + (ghostStep - ghostW) * 0.5
            let gy = h * 0.44 + cos(u * .pi * 2.1 - state.phase * 0.95) * h * 0.12
            let gh = max(ghostW * 1.4, 14.0 + val * h * 0.24)
            let gRect = CGRect(x: gx, y: gy - gh * 0.5, width: ghostW, height: gh)
            let gCol = colors.interpolatedColor(at: 1.0 - u)
            context.fill(
                Path(roundedRect: gRect, cornerRadius: CGFloat(ghostW * 0.5)),
                with: .color(gCol.opacity(0.14 + val * 0.12))
            )
        }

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
        var upperEnvelopePts: [CGPoint] = []
        var lowerEnvelopePts: [CGPoint] = []
        upperEnvelopePts.reserveCapacity(count)
        lowerEnvelopePts.reserveCapacity(count)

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
            upperEnvelopePts.append(CGPoint(x: x + capW * 0.5, y: Double(rect.minY)))
            lowerEnvelopePts.append(CGPoint(x: x + capW * 0.5, y: Double(rect.maxY)))
            capsules.append(CapsuleSpec(rect: rect, path: path, color: col, topColor: topCol, val: val, x: x + capW * 0.5))
        }

        // Harmonic upper & lower tension filaments binding all floating pills into one kinetic sculpture
        let upperTension = smoothOpenPath(points: upperEnvelopePts)
        let lowerTension = smoothOpenPath(points: lowerEnvelopePts)

        // Metal additive bloom behind all floating capsules, guiding ribbon & tension filaments
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.90) { layer in
            layer.stroke(guideSpline, with: .color(colors.primary.opacity(0.65)), lineWidth: 3.0)
            layer.stroke(upperTension, with: .color(colors.highlight.opacity(0.55)), lineWidth: 2.2)
            layer.stroke(lowerTension, with: .color(colors.secondary.opacity(0.45)), lineWidth: 2.0)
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
        context.stroke(
            upperTension,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.highlight.opacity(0.55), colors.primary.opacity(0.65), Color.clear]),
                startPoint: CGPoint(x: padX, y: h * 0.32),
                endPoint: CGPoint(x: w - padX, y: h * 0.32)
            ),
            lineWidth: 1.0
        )
        context.stroke(
            lowerTension,
            with: .linearGradient(
                Gradient(colors: [Color.clear, colors.secondary.opacity(0.45), colors.tertiary.opacity(0.45), Color.clear]),
                startPoint: CGPoint(x: padX, y: h * 0.64),
                endPoint: CGPoint(x: w - padX, y: h * 0.64)
            ),
            lineWidth: 0.9
        )

        // Crisp 3D glowing pills + white specular core + delicate vertical floor tether + bounce ellipse
        for cap in capsules {
            // Luminous tether thread connecting floating capsule down to its reflection ripple on the floor
            let capBottomY = Double(cap.rect.maxY)
            if capBottomY < floorY - 6 {
                var tether = Path()
                tether.move(to: CGPoint(x: cap.x, y: capBottomY))
                tether.addLine(to: CGPoint(x: cap.x, y: floorY))
                context.stroke(
                    tether,
                    with: .linearGradient(
                        Gradient(colors: [cap.color.opacity(0.24 + cap.val * 0.22), Color.clear, cap.color.opacity(0.18)]),
                        startPoint: CGPoint(x: cap.x, y: capBottomY),
                        endPoint: CGPoint(x: cap.x, y: floorY)
                    ),
                    lineWidth: 0.75
                )
            }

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
            context.fill(Path(ellipseIn: bounceRect), with: .color(cap.color.opacity(0.16 + cap.val * 0.18)))
        }
    }

    // 7. Nhật thực hào quang — Total Solar Eclipse: obsidian lunar disc + Baily's Bead diamond-ring flare + harmonic resonance orbit & prominence arches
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
        let moonR = min(w, h) * (0.215 + state.bassEnergy * 0.022)

        drawDeepSpaceStars(context: &context, size: size, state: state, colors: colors, count: 65)

        // Outer silky elliptical eclipse corona streamers (equatorial solar wind wings)
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            for streamer in 0..<2 {
                let sign = streamer == 0 ? 1.0 : -1.0
                let wingW = moonR * (2.6 + state.overallEnergy * 0.95)
                let wingH = moonR * (1.28 + state.midEnergy * 0.35)
                let rect = CGRect(x: cx + sign * moonR * 0.12 - wingW * 0.5, y: cy - wingH * 0.5, width: wingW, height: wingH)
                layer.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(
                        Gradient(colors: [colors.highlight.opacity(0.32), colors.primary.opacity(0.18), Color.clear]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: CGFloat(moonR * 0.9),
                        endRadius: CGFloat(wingW * 0.55)
                    )
                )
            }
        }

        // Dynamic radial corona wisps + 6 twisting magnetic solar prominence arches
        let rayCount = 80
        var coronaRays: [(Path, Color, Double)] = []
        coronaRays.reserveCapacity(rayCount)
        for i in 0..<rayCount {
            let u = Double(i) / Double(rayCount)
            let angle = u * .pi * 2.0 + state.phase * 0.09
            let val = periodicSample(state.bins, u: u)
            // Equatorial butterfly wing bias like a real total solar eclipse corona!
            let wingBias = 0.55 + 0.65 * abs(cos(angle - 0.18))
            let len = moonR * (0.20 + val * 1.15) * wingBias
            let p0 = CGPoint(x: cx + cos(angle) * (moonR * 0.98), y: cy + sin(angle) * (moonR * 0.98))
            let p1 = CGPoint(x: cx + cos(angle) * (moonR + len), y: cy + sin(angle) * (moonR + len))
            var ray = Path(); ray.move(to: p0); ray.addLine(to: p1)
            coronaRays.append((ray, colors.warmSpectrumColor(at: 1.0 - val * 0.75), val))
        }

        // Magnetic prominence plasma loops arching out from the lunar limb + outer harmonic constellation links
        var loops: [(Path, Color)] = []
        var prominenceApices: [CGPoint] = []
        for k in 0..<6 {
            let baseA = Double(k) / 6.0 * .pi * 2.0 + state.phase * 0.14
            let span = 0.24 + state.midEnergy * 0.12
            let val = periodicSample(state.bins, u: Double(k) / 6.0)
            let archH = moonR * (1.26 + val * 0.62)
            let p0 = CGPoint(x: cx + cos(baseA - span) * moonR, y: cy + sin(baseA - span) * moonR)
            let p1 = CGPoint(x: cx + cos(baseA + span) * moonR, y: cy + sin(baseA + span) * moonR)
            let ctrl = CGPoint(x: cx + cos(baseA) * archH, y: cy + sin(baseA) * archH)
            let apexR = (moonR + archH) * 0.5
            prominenceApices.append(CGPoint(x: cx + cos(baseA) * apexR, y: cy + sin(baseA) * apexR))
            var arch = Path()
            arch.move(to: p0)
            arch.addQuadCurve(to: p1, control: ctrl)
            loops.append((arch, k % 2 == 0 ? colors.secondary : colors.primary))
        }

        // Outer harmonic celestial resonance ring + constellation chords connecting eclipse arches to deep orbit
        let orbitR = moonR * (1.72 + state.overallEnergy * 0.26)
        var orbitPts: [CGPoint] = []
        let orbitNodes = 12
        orbitPts.reserveCapacity(orbitNodes)
        for n in 0..<orbitNodes {
            let u = Double(n) / Double(orbitNodes)
            let angle = u * .pi * 2.0 - state.phase * 0.07
            let val = periodicSample(state.bins, u: u)
            let rr = orbitR * (0.94 + val * 0.18)
            orbitPts.append(CGPoint(x: cx + cos(angle) * rr, y: cy + sin(angle) * rr))
        }
        let harmonicOrbitPath = smoothClosedPath(points: orbitPts)

        let rimRect = CGRect(x: cx - moonR, y: cy - moonR, width: moonR * 2, height: moonR * 2)
        let rimPath = Path(ellipseIn: rimRect)

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 18.0, opacity: 0.95) { layer in
            layer.stroke(rimPath, with: .color(colors.highlight), lineWidth: 7.5)
            layer.stroke(harmonicOrbitPath, with: .color(colors.primary.opacity(0.45)), lineWidth: 2.2)
            for (ray, col, val) in coronaRays {
                layer.stroke(ray, with: .color(col.opacity(0.68 + val * 0.30)), style: StrokeStyle(lineWidth: CGFloat(1.8 + val * 2.2), lineCap: .round))
            }
            for (loop, col) in loops {
                layer.stroke(loop, with: .color(col.opacity(0.92)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
            }
        }

        // Render outer harmonic orbit ring + linking constellation chords to prominence apices
        context.drawLayer { layer in
            layer.blendMode = .plusLighter
            layer.stroke(harmonicOrbitPath, with: .color(colors.highlight.opacity(0.28 + state.trebleEnergy * 0.25)), lineWidth: 1.0)
            for (k, apex) in prominenceApices.enumerated() {
                let targetIdx = (k * 2) % orbitPts.count
                let target = orbitPts[targetIdx]
                var chord = Path()
                chord.move(to: apex)
                chord.addLine(to: target)
                layer.stroke(
                    chord,
                    with: .linearGradient(
                        Gradient(colors: [colors.primary.opacity(0.38), colors.highlight.opacity(0.18)]),
                        startPoint: apex,
                        endPoint: target
                    ),
                    lineWidth: 0.85
                )
            }
            for (n, pt) in orbitPts.enumerated() {
                let nr = 1.6 + (n % 2 == 0 ? 1.2 : 0.4) + state.trebleEnergy * 1.4
                layer.fill(
                    Path(ellipseIn: CGRect(x: Double(pt.x) - nr, y: Double(pt.y) - nr, width: nr * 2, height: nr * 2)),
                    with: .color(Color.white.opacity(0.65))
                )
            }
        }

        for (ray, col, val) in coronaRays {
            context.stroke(ray, with: .color(col.opacity(0.45 + val * 0.50)), style: StrokeStyle(lineWidth: CGFloat(1.1 + val * 1.6), lineCap: .round))
        }
        for (loop, col) in loops {
            strokeNeon(context: &context, path: loop, color: col, lineWidth: 1.7, allowGlow: false, whiteCore: 0.70)
        }

        // Pitch-black occulting Moon disc with subtle dark-side earthshine rim
        context.fill(
            rimPath,
            with: .radialGradient(
                Gradient(colors: [Color(hex: "#020205"), Color(hex: "#04050B"), Color(hex: "#0B0D18")]),
                center: CGPoint(x: cx - moonR * 0.18, y: cy + moonR * 0.18),
                startRadius: 2,
                endRadius: CGFloat(moonR)
            )
        )
        strokeNeon(context: &context, path: rimPath, color: colors.highlight, lineWidth: 2.0, allowGlow: false, whiteCore: 0.95)

        // Iconic Baily's Bead "Diamond Ring" flare perched at 2 o'clock on the eclipse rim!
        let beadAngle = -.pi * 0.22 + sin(state.phase * 0.45) * 0.08
        let beadPt = CGPoint(x: cx + cos(beadAngle) * moonR, y: cy + sin(beadAngle) * moonR)
        drawOpticalFlare(
            context: &context,
            center: beadPt,
            radius: moonR * (0.36 + state.bassEnergy * 0.22 + state.beatFlash * 0.16),
            color: colors.highlight,
            intensity: 1.25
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

    // 9. Đồ thị Lissajous — Polar stereo phase graticule + live L/R audio-modulated 3D plasma knot & orbital harmonic flares
    private static func drawLissajousCurve(
        context: inout GraphicsContext,
        size: CGSize,
        state: AudioVisualizerRuntimeState,
        colors: ResolvedVisualizerColors,
        allowGlow: Bool
    ) {
        let cx = Double(size.width) * 0.5
        let cy = Double(size.height) * 0.5
        let baseR = min(Double(size.width), Double(size.height)) * (0.35 + state.bassEnergy * 0.075)
        let steps = 160
        let aFreq = 3.0
        let bFreq = 2.0
        let delta = state.phase * 0.78 + state.midEnergy * 1.35

        // Subtle engraved polar phase-scope reticle
        let scopeR = baseR * 1.14
        for ring in 1...3 {
            let rr = scopeR * Double(ring) / 3.0
            context.stroke(
                Path(ellipseIn: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2)),
                with: .color(colors.primary.opacity(ring == 3 ? 0.16 : 0.09)),
                lineWidth: ring == 3 ? 1.0 : 0.7
            )
        }
        var axes = Path()
        axes.move(to: CGPoint(x: cx - scopeR, y: cy)); axes.addLine(to: CGPoint(x: cx + scopeR, y: cy))
        axes.move(to: CGPoint(x: cx, y: cy - scopeR)); axes.addLine(to: CGPoint(x: cx, y: cy + scopeR))
        let diag = scopeR * 0.7071
        axes.move(to: CGPoint(x: cx - diag, y: cy - diag)); axes.addLine(to: CGPoint(x: cx + diag, y: cy + diag))
        axes.move(to: CGPoint(x: cx - diag, y: cy + diag)); axes.addLine(to: CGPoint(x: cx + diag, y: cy - diag))
        context.stroke(axes, with: .color(colors.highlight.opacity(0.08)), lineWidth: 0.65)

        let wfL = state.waveform
        let wfR = state.waveformRight
        let hasLiveStereo = !wfL.isEmpty && wfL.count == wfR.count

        struct RibbonSpec {
            let path: Path
            let color: Color
            let alpha: Double
            let lw: CGFloat
        }
        var ribbons: [RibbonSpec] = []
        let ribbonCount = 7
        for ribbon in 0..<ribbonCount {
            let frac = Double(ribbon) / Double(ribbonCount - 1)
            let rScale = 1.04 - frac * 0.28
            let phaseOff = Double(ribbon) * 0.14
            var pts: [CGPoint] = []
            pts.reserveCapacity(steps)
            for i in 0..<steps {
                let u = Double(i) / Double(steps)
                let t = u * .pi * 2.0
                let binMod = (periodicSample(state.bins, u: u) - 0.22) * 0.24
                let stereoX: Double
                let stereoY: Double
                if hasLiveStereo {
                    let wi = (i * wfL.count) / steps
                    stereoX = Double(wfL[min(wfL.count - 1, wi)]) * 0.28
                    stereoY = Double(wfR[min(wfR.count - 1, wi)]) * 0.28
                } else {
                    stereoX = 0
                    stereoY = 0
                }
                let x = cx + (sin(aFreq * t + delta + phaseOff) * (1.0 + binMod) + stereoX) * baseR * rScale
                let y = cy + (sin(bFreq * t + phaseOff * 0.68) * (1.0 + binMod) + stereoY) * baseR * rScale
                pts.append(CGPoint(x: x, y: y))
            }
            let path = smoothClosedPath(points: pts)
            let col = colors.interpolatedColor(at: frac)
            let alpha = 1.0 - frac * 0.65
            let lw = CGFloat(2.5 - frac * 1.15)
            ribbons.append(RibbonSpec(path: path, color: col, alpha: alpha, lw: lw))
        }

        // Translucent silk-plasma veil inside the hero harmonic knot
        if let hero = ribbons.first {
            context.drawLayer { layer in
                layer.blendMode = .plusLighter
                layer.fill(
                    hero.path,
                    with: .radialGradient(
                        Gradient(colors: [
                            colors.highlight.opacity(0.14 + state.bassEnergy * 0.14),
                            colors.primary.opacity(0.08 + state.midEnergy * 0.08),
                            Color.clear
                        ]),
                        center: CGPoint(x: cx, y: cy),
                        startRadius: 4,
                        endRadius: CGFloat(baseR * 1.05)
                    )
                )
            }
        }

        // Rich additive Metal bloom pass for entire stereo Lissajous web
        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 17.0, opacity: 0.96) { layer in
            for r in ribbons {
                layer.stroke(r.path, with: .color(r.color.opacity(r.alpha)), style: StrokeStyle(lineWidth: r.lw * 2.9, lineCap: .round, lineJoin: .round))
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
                    whiteCore: isHero ? 0.94 : 0.45
                )
            }
        }

        // Blazing optical star flares gliding along harmonic crests + central phase core
        drawOpticalFlare(
            context: &context,
            center: CGPoint(x: cx, y: cy),
            radius: 7.0 + state.bassEnergy * 7.5,
            color: colors.highlight,
            intensity: 0.55 + state.bassEnergy * 0.45
        )
        for k in 0..<6 {
            let t = state.phase * 1.12 + Double(k) * (.pi / 3.0)
            let nx = cx + sin(aFreq * t + delta) * baseR * 1.02
            let ny = cy + sin(bFreq * t) * baseR * 1.02
            let flareCol = colors.interpolatedColor(at: Double(k) / 5.0)
            drawOpticalFlare(
                context: &context,
                center: CGPoint(x: nx, y: ny),
                radius: 5.5 + state.bassEnergy * 5.2,
                color: flareCol,
                intensity: 0.88 + state.trebleEnergy * 0.45
            )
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

        // Polar twilight sky
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: lakeY + 2)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#030714"), Color(hex: "#071824"), Color(hex: "#0A1E2C")]),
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
                let tint = r == 0 ? colors.primary : (r == 1 ? colors.secondary : colors.tertiary)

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

        drawBloomPass(context: &context, size: size, allowGlow: allowGlow, radius: 14.0, opacity: 0.88) { layer in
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
                Gradient(colors: [Color(hex: "#061822"), Color(hex: "#030A12")]),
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
                let tint = c % 2 == 0 ? colors.primary : colors.secondary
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

        // Dark rainy twilight sky -> glossy midnight water plane
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: waterHorizonY)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#040712"), Color(hex: "#0B162C"), colors.tertiary.opacity(0.22)]),
                startPoint: CGPoint(x: w * 0.5, y: 0),
                endPoint: CGPoint(x: w * 0.5, y: waterHorizonY)
            )
        )
        context.fill(
            Path(CGRect(x: 0, y: waterHorizonY, width: w, height: h - waterHorizonY)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#081426"), Color(hex: "#030710")]),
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

        // Desert night-to-amber horizon sky
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: h)),
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#080614"), Color(hex: "#1D1028"), colors.primary.opacity(0.24), Color(hex: "#0A0708")]),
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
            case 0: return colors.primary
            case 1: return colors.secondary
            case 2: return colors.tertiary
            default: return Color(hex: "#FFD97D")
            }
        }

        // 1. Deep midnight-to-indigo festival sky + dynamic detonation sky-glow
        context.fill(
            Path(CGRect(x: 0, y: 0, width: w, height: horizonY + 2)),
            with: .linearGradient(
                Gradient(colors: [
                    Color(hex: "#030510"),
                    Color(hex: "#081026"),
                    Color(hex: "#121836")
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
                Gradient(colors: [Color(hex: "#0A1228"), Color(hex: "#03060E")]),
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
                withAnimation(MeineMotion.drawerSpring) {
                    if showPalettePicker {
                        showPalettePicker = false
                    } else {
                        showHUD.toggle()
                    }
                }
            }

            // Album-art coupled ambient depth wash: gently bleeds track artwork tones into the 3D stage
            if let artworkImage {
                Image(uiImage: artworkImage)
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(1.18)
                    .blur(radius: 56)
                    .saturation(1.22)
                    .opacity(0.17)
                    .blendMode(.screen)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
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
                        .contentTransition(.opacity)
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
                        .animation(MeineMotion.quickState, value: lyricLine)
                        .animation(MeineMotion.drawerSpring, value: showHUD)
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
                withAnimation(MeineMotion.revealCurve) {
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
                    withAnimation(MeineMotion.quickState) {
                        showLyricOverlay.toggle()
                    }
                } label: {
                    Image(systemName: showLyricOverlay ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(showLyricOverlay ? resolved.primary : .white.opacity(0.7))
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.10), in: Circle())
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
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
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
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
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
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
                        withAnimation(MeineMotion.quickState) {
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
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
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
                                withAnimation(MeineMotion.pillSpring) {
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
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.95))
                            .id(item)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .onAppear {
                    proxy.scrollTo(preset, anchor: .center)
                }
                .onChange(of: preset) { _, newValue in
                    withAnimation(MeineMotion.drawerSpring) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }

            // Transport Bar: Palette, Previous, Glowing Play/Pause, Next, Auto-Cycle
            HStack(spacing: 22) {
                Button {
                    HapticTap.selection()
                    withAnimation(MeineMotion.pillSpring) {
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
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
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
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.90))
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
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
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
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.90))
                .accessibilityLabel("Bài kế tiếp")

                Button {
                    HapticTap.selection()
                    withAnimation(MeineMotion.quickState) {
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
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.92))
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
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.94))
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
