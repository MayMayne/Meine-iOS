import AVFoundation
import Foundation
import MediaToolbox
import os

// MARK: - Flat Real-Time DSP Parameter Snapshot

struct AudioDSPParameters: Equatable, Sendable {
    var eqGains: [Float] = Array(repeating: 0, count: 10)
    var bassBoostDB: Float = 0
    var spatialMode: SpatialAudioMode = .normal
    var vibeMode: AudioVibeMode = .none
    var reverbMix: Float = 0           // 0.0 ... 0.80
    var outputGain: Float = 1.0        // ReplayGain * sleepFade * duck * crossfade
    var ambientLayer: AmbientBeatLayer = .none
    var ambientLevel: Float = 0.35     // 0.0 ... 1.0
    var stereoWidth: Float = 1.0       // 0.5 ... 1.8

    var hasActiveEQ: Bool {
        bassBoostDB > 0.1 || eqGains.contains { abs($0) > 0.1 }
    }

    var isAnyEffectActive: Bool {
        hasActiveEQ
            || spatialMode != .normal
            || vibeMode != .none
            || reverbMix > 0.01
            || ambientLayer != .none
            || abs(stereoWidth - 1.0) > 0.02
    }
}

// MARK: - RBJ Direct Form II Transposed Biquad Filter

struct BiquadFilter {
    private var b0: Float = 1
    private var b1: Float = 0
    private var b2: Float = 0
    private var a1: Float = 0
    private var a2: Float = 0
    private var z1: Float = 0
    private var z2: Float = 0

    mutating func reset() {
        z1 = 0
        z2 = 0
    }

    mutating func setIdentity() {
        b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
    }

    mutating func configurePeaking(sampleRate: Double, frequency: Double, gainDB: Double, q: Double = 1.15) {
        guard abs(gainDB) > 0.05, sampleRate > 1000 else {
            setIdentity()
            return
        }
        let f = min(max(frequency, 20), sampleRate * 0.44)
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * max(q, 0.25))

        let nb0 = 1.0 + alpha * a
        let nb1 = -2.0 * cosW0
        let nb2 = 1.0 - alpha * a
        let na0 = 1.0 + alpha / a
        let na1 = -2.0 * cosW0
        let na2 = 1.0 - alpha / a
        applyNormalized(b0: nb0, b1: nb1, b2: nb2, a0: na0, a1: na1, a2: na2)
    }

    mutating func configureLowShelf(sampleRate: Double, frequency: Double, gainDB: Double, slope: Double = 0.85) {
        guard abs(gainDB) > 0.05, sampleRate > 1000 else {
            setIdentity()
            return
        }
        let f = min(max(frequency, 20), sampleRate * 0.44)
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((a + 1.0 / a) * (1.0 / max(slope, 0.2) - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

        let nb0 = a * ((a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha)
        let nb1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosW0)
        let nb2 = a * ((a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha)
        let na0 = (a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha
        let na1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosW0)
        let na2 = (a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha
        applyNormalized(b0: nb0, b1: nb1, b2: nb2, a0: na0, a1: na1, a2: na2)
    }

    mutating func configureHighShelf(sampleRate: Double, frequency: Double, gainDB: Double, slope: Double = 0.85) {
        guard abs(gainDB) > 0.05, sampleRate > 1000 else {
            setIdentity()
            return
        }
        let f = min(max(frequency, 20), sampleRate * 0.44)
        let a = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / 2.0 * sqrt((a + 1.0 / a) * (1.0 / max(slope, 0.2) - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

        let nb0 = a * ((a + 1.0) + (a - 1.0) * cosW0 + twoSqrtAAlpha)
        let nb1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosW0)
        let nb2 = a * ((a + 1.0) + (a - 1.0) * cosW0 - twoSqrtAAlpha)
        let na0 = (a + 1.0) - (a - 1.0) * cosW0 + twoSqrtAAlpha
        let na1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosW0)
        let na2 = (a + 1.0) - (a - 1.0) * cosW0 - twoSqrtAAlpha
        applyNormalized(b0: nb0, b1: nb1, b2: nb2, a0: na0, a1: na1, a2: na2)
    }

    mutating func configureLowPass(sampleRate: Double, frequency: Double, q: Double = 0.707) {
        guard sampleRate > 1000 else { setIdentity(); return }
        let f = min(max(frequency, 60), sampleRate * 0.44)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * max(q, 0.25))
        let nb0 = (1.0 - cosW0) * 0.5
        let nb1 = 1.0 - cosW0
        let nb2 = (1.0 - cosW0) * 0.5
        let na0 = 1.0 + alpha
        let na1 = -2.0 * cosW0
        let na2 = 1.0 - alpha
        applyNormalized(b0: nb0, b1: nb1, b2: nb2, a0: na0, a1: na1, a2: na2)
    }

    mutating func configureHighPass(sampleRate: Double, frequency: Double, q: Double = 0.707) {
        guard sampleRate > 1000 else { setIdentity(); return }
        let f = min(max(frequency, 20), sampleRate * 0.44)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * max(q, 0.25))
        let nb0 = (1.0 + cosW0) * 0.5
        let nb1 = -(1.0 + cosW0)
        let nb2 = (1.0 + cosW0) * 0.5
        let na0 = 1.0 + alpha
        let na1 = -2.0 * cosW0
        let na2 = 1.0 - alpha
        applyNormalized(b0: nb0, b1: nb1, b2: nb2, a0: na0, a1: na1, a2: na2)
    }

    private mutating func applyNormalized(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
        guard abs(a0) > 1e-9 else { setIdentity(); return }
        self.b0 = Float(b0 / a0)
        self.b1 = Float(b1 / a0)
        self.b2 = Float(b2 / a0)
        self.a1 = Float(a1 / a0)
        self.a2 = Float(a2 / a0)
    }

    @inline(__always)
    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        if !y.isFinite {
            z1 = 0; z2 = 0
            return 0
        }
        return y
    }
}

// MARK: - Zero-Allocation Stereo Schroeder / Freeverb Concert Hall

final class StereoHallReverb {
    private final class CombLine {
        let buffer: UnsafeMutablePointer<Float>
        let size: Int
        var index: Int = 0
        var filterStore: Float = 0

        init(size: Int) {
            let safe = max(16, size)
            self.size = safe
            self.buffer = .allocate(capacity: safe)
            self.buffer.initialize(repeating: 0, count: safe)
        }

        deinit {
            buffer.deallocate()
        }

        func clear() {
            buffer.initialize(repeating: 0, count: size)
            index = 0
            filterStore = 0
        }

        @inline(__always)
        func process(_ input: Float, feedback: Float, damp1: Float, damp2: Float) -> Float {
            let output = buffer[index]
            filterStore = (output * damp2) + (filterStore * damp1)
            if !filterStore.isFinite { filterStore = 0 }
            buffer[index] = input + (filterStore * feedback)
            index += 1
            if index >= size { index = 0 }
            return output
        }
    }

    private final class AllpassLine {
        let buffer: UnsafeMutablePointer<Float>
        let size: Int
        var index: Int = 0

        init(size: Int) {
            let safe = max(8, size)
            self.size = safe
            self.buffer = .allocate(capacity: safe)
            self.buffer.initialize(repeating: 0, count: safe)
        }

        deinit {
            buffer.deallocate()
        }

        func clear() {
            buffer.initialize(repeating: 0, count: size)
            index = 0
        }

        @inline(__always)
        func process(_ input: Float) -> Float {
            let bufOut = buffer[index]
            let output = -input + bufOut
            var nextVal = input + (bufOut * 0.5)
            if !nextVal.isFinite { nextVal = 0 }
            buffer[index] = nextVal
            index += 1
            if index >= size { index = 0 }
            return output
        }
    }

    private var sampleRate: Double
    private var combsL: [CombLine] = []
    private var combsR: [CombLine] = []
    private var allpassL: [AllpassLine] = []
    private var allpassR: [AllpassLine] = []
    private var preDelayL: UnsafeMutablePointer<Float>
    private var preDelayR: UnsafeMutablePointer<Float>
    private var preDelaySize: Int
    private var preDelayIdx: Int = 0

    init(sampleRate: Double = 44_100) {
        self.sampleRate = max(8000, sampleRate)
        self.preDelaySize = max(16, Int(self.sampleRate * 0.018))
        self.preDelayL = .allocate(capacity: preDelaySize)
        self.preDelayR = .allocate(capacity: preDelaySize)
        self.preDelayL.initialize(repeating: 0, count: preDelaySize)
        self.preDelayR.initialize(repeating: 0, count: preDelaySize)
        buildLines(for: self.sampleRate)
    }

    deinit {
        preDelayL.deallocate()
        preDelayR.deallocate()
    }

    func ensureSampleRate(_ sr: Double) {
        let clamped = max(8000, sr)
        guard abs(clamped - sampleRate) > 10 else { return }
        sampleRate = clamped
        preDelayL.deallocate()
        preDelayR.deallocate()
        preDelaySize = max(16, Int(sampleRate * 0.018))
        preDelayL = .allocate(capacity: preDelaySize)
        preDelayR = .allocate(capacity: preDelaySize)
        preDelayL.initialize(repeating: 0, count: preDelaySize)
        preDelayR.initialize(repeating: 0, count: preDelaySize)
        preDelayIdx = 0
        buildLines(for: sampleRate)
    }

    private func buildLines(for sr: Double) {
        let scale = sr / 44_100.0
        let spread = max(12, Int(23.0 * scale))
        let baseCombs = [1116, 1277, 1422, 1617].map { Int(Double($0) * scale) }
        let baseAllpass = [556, 441].map { Int(Double($0) * scale) }
        combsL = baseCombs.map { CombLine(size: $0) }
        combsR = baseCombs.map { CombLine(size: $0 + spread) }
        allpassL = baseAllpass.map { AllpassLine(size: $0) }
        allpassR = baseAllpass.map { AllpassLine(size: $0 + spread) }
    }

    func reset() {
        for c in combsL { c.clear() }
        for c in combsR { c.clear() }
        for a in allpassL { a.clear() }
        for a in allpassR { a.clear() }
        preDelayL.initialize(repeating: 0, count: preDelaySize)
        preDelayR.initialize(repeating: 0, count: preDelaySize)
        preDelayIdx = 0
    }

    @inline(__always)
    func process(left: inout Float, right: inout Float, wetMix: Float, roomFeedback: Float = 0.84, damping: Float = 0.26) {
        let dryL = left
        let dryR = right

        let pdL = preDelayL[preDelayIdx]
        let pdR = preDelayR[preDelayIdx]
        preDelayL[preDelayIdx] = dryL
        preDelayR[preDelayIdx] = dryR
        preDelayIdx += 1
        if preDelayIdx >= preDelaySize { preDelayIdx = 0 }

        // Cross-fed diffuse hall input
        let inL = (pdL * 0.72 + pdR * 0.28) * 0.26
        let inR = (pdR * 0.72 + pdL * 0.28) * 0.26
        let damp2 = 1.0 - damping

        var accL: Float = 0
        var accR: Float = 0
        for i in 0..<combsL.count {
            accL += combsL[i].process(inL, feedback: roomFeedback, damp1: damping, damp2: damp2)
            accR += combsR[i].process(inR, feedback: roomFeedback, damp1: damping, damp2: damp2)
        }
        for i in 0..<allpassL.count {
            accL = allpassL[i].process(accL)
            accR = allpassR[i].process(accR)
        }

        // Stereo width enhancement on wet hall reflections
        let wetMid = (accL + accR) * 0.5
        let wetSide = (accL - accR) * 0.68
        let wL = wetMid + wetSide
        let wR = wetMid - wetSide

        let wet = min(max(wetMix, 0), 0.85)
        let dry = 1.0 - wet * 0.32
        left = dryL * dry + wL * wet * 1.45
        right = dryR * dry + wR * wet * 1.45
    }
}

// MARK: - True 360° Binaural 8D Processor (Constant-Power Orbit + Haas ITD + Rear Head-Shadow LPF)

final class Binaural8DProcessor {
    private let delayCap = 128
    private let delayL: UnsafeMutablePointer<Float>
    private let delayR: UnsafeMutablePointer<Float>
    private var writeIdx = 0
    private var phase: Double = 0
    private var shadowL: Float = 0
    private var shadowR: Float = 0

    init() {
        delayL = .allocate(capacity: delayCap)
        delayR = .allocate(capacity: delayCap)
        delayL.initialize(repeating: 0, count: delayCap)
        delayR.initialize(repeating: 0, count: delayCap)
    }

    deinit {
        delayL.deallocate()
        delayR.deallocate()
    }

    func reset() {
        delayL.initialize(repeating: 0, count: delayCap)
        delayR.initialize(repeating: 0, count: delayCap)
        writeIdx = 0
        shadowL = 0
        shadowR = 0
    }

    func setPhase(_ radians: Double) {
        phase = radians
    }

    @inline(__always)
    func process(left: inout Float, right: inout Float, sampleRate: Double) {
        // 1 full 360° orbit around the listener's head every 7.5 seconds
        phase += (2.0 * Double.pi) / (7.5 * max(sampleRate, 8000))
        if phase >= 2.0 * Double.pi { phase -= 2.0 * Double.pi }

        let azimuth = Float(sin(phase))       // -1 (Left) ... +1 (Right)
        let frontBack = Float(cos(phase))     // +1 (Front) ... -1 (Behind head)

        // Stereo-preserving cross-pan so the ENTIRE song orbits from ear to ear cleanly
        let mid = (left + right) * 0.5
        let side = (left - right) * 0.5
        let theta = (Double(azimuth) * 0.90 + 1.0) * 0.25 * Double.pi
        let gainL = Float(cos(theta))
        let gainR = Float(sin(theta))

        let pannedL = (mid * 1.15 + side * 0.42) * gainL * 1.32
        let pannedR = (mid * 1.15 - side * 0.42) * gainR * 1.32

        // Interaural Time Difference (ITD Haas effect: far ear delayed up to 0.62 ms)
        delayL[writeIdx] = pannedL
        delayR[writeIdx] = pannedR

        let maxDelaySamples = min(Float(delayCap - 4), Float(0.00062 * sampleRate))
        let dL = max(0, azimuth) * maxDelaySamples
        let dR = max(0, -azimuth) * maxDelaySamples

        let itdL = readDelayed(delayL, delaySamples: dL)
        let itdR = readDelayed(delayR, delaySamples: dR)

        writeIdx += 1
        if writeIdx >= delayCap { writeIdx = 0 }

        // Rear head-shadow occlusion: highs soften subtly when circling behind the head
        let behindAmount = max(0, -frontBack) // 0 in front, 1 directly behind
        let alpha = max(0.18, 1.0 - behindAmount * 0.72)
        shadowL += alpha * (itdL - shadowL)
        shadowR += alpha * (itdR - shadowR)

        let rearScale: Float = 1.0 - behindAmount * 0.14
        left = shadowL * rearScale
        right = shadowR * rearScale
    }

    @inline(__always)
    private func readDelayed(_ buf: UnsafeMutablePointer<Float>, delaySamples: Float) -> Float {
        let intDelay = Int(delaySamples)
        let frac = delaySamples - Float(intDelay)
        var i0 = writeIdx - intDelay
        if i0 < 0 { i0 += delayCap }
        var i1 = i0 - 1
        if i1 < 0 { i1 += delayCap }
        return buf[i0] * (1.0 - frac) + buf[i1] * frac
    }
}

// MARK: - Real-Time Procedural Ambient & Beat Layer Generator (Rain / Vinyl / Lo-Fi / Drill / Club)

final class ProceduralBeatSynth {
    private var prngState: UInt64 = 0x9E3779B97F4A7C15
    private var rainLPF_L: Float = 0
    private var rainLPF_R: Float = 0
    private var rainHPF_L: Float = 0
    private var rainHPF_R: Float = 0
    private var vinylHPF: Float = 0
    private var sampleCounter: UInt64 = 0

    func reset() {
        rainLPF_L = 0; rainLPF_R = 0; rainHPF_L = 0; rainHPF_R = 0
        vinylHPF = 0
        sampleCounter = 0
    }

    @inline(__always)
    private func nextWhite() -> Float {
        prngState = prngState &* 6364136223846793005 &+ 1442695040888963407
        let bits = Int32(truncatingIfNeeded: prngState >> 33)
        return Float(bits) / Float(Int32.max)
    }

    @inline(__always)
    func sample(layer: AmbientBeatLayer, sampleRate: Double) -> (Float, Float) {
        sampleCounter &+= 1
        let sr = max(sampleRate, 8000)

        switch layer {
        case .none:
            return (0, 0)

        case .rain:
            let nL = nextWhite()
            let nR = nextWhite()
            rainLPF_L += 0.14 * (nL - rainLPF_L)
            rainLPF_R += 0.14 * (nR - rainLPF_R)
            rainHPF_L += 0.015 * (rainLPF_L - rainHPF_L)
            rainHPF_R += 0.015 * (rainLPF_R - rainHPF_R)
            let drop = (prngState & 0xFFF) == 0 ? nextWhite() * 0.25 : 0
            return ((rainLPF_L - rainHPF_L) * 0.42 + drop, (rainLPF_R - rainHPF_R) * 0.42 - drop * 0.5)

        case .vinylCrackle:
            let w = nextWhite()
            vinylHPF += 0.35 * (w - vinylHPF)
            let hiss = (w - vinylHPF) * 0.055
            let roll = prngState & 0x3FFF
            let crackle: Float = roll < 9 ? (nextWhite() * 0.52) : 0
            return (hiss + crackle, hiss + crackle * 0.85)

        case .lofiBeat:
            return synthPattern(bpm: 82.0, style: 0, sr: sr)

        case .drillBeat:
            return synthPattern(bpm: 140.0, style: 1, sr: sr)

        case .clubBeat:
            return synthPattern(bpm: 124.0, style: 2, sr: sr)
        }
    }

    @inline(__always)
    private func synthPattern(bpm: Double, style: Int, sr: Double) -> (Float, Float) {
        let t = Double(sampleCounter) / sr
        let beatDur = 60.0 / bpm
        let stepDur = beatDur / 4.0 // 16th-note grid
        let stepPos = t / stepDur
        let stepIdx = Int(stepPos) % 16
        let stepFrac = stepPos - floor(stepPos)
        let localT = stepFrac * stepDur

        var kick: Float = 0
        var snare: Float = 0
        var hat: Float = 0
        var sub808: Float = 0

        let kickHit: Bool
        let snareHit: Bool
        let hatHit: Bool

        switch style {
        case 0: // Lo-Fi Boom-Bap (82 BPM)
            kickHit = (stepIdx == 0 || stepIdx == 7 || stepIdx == 10)
            snareHit = (stepIdx == 4 || stepIdx == 12)
            hatHit = (stepIdx % 2 == 0)
        case 1: // UK/NY Drill (140 BPM syncopated 3-3-2)
            kickHit = (stepIdx == 0 || stepIdx == 3 || stepIdx == 10)
            snareHit = (stepIdx == 6 || stepIdx == 14)
            hatHit = (stepIdx == 0 || stepIdx == 3 || stepIdx == 6 || stepIdx == 8 || stepIdx == 11 || stepIdx == 14 || stepIdx == 15)
        default: // Club / Remix 4-on-the-floor (124 BPM)
            kickHit = (stepIdx % 4 == 0)
            snareHit = (stepIdx == 4 || stepIdx == 12)
            hatHit = (stepIdx % 2 == 1)
        }

        if kickHit && localT < 0.14 {
            let env = Float(exp(-localT * 24.0))
            let freq = 48.0 + 115.0 * exp(-localT * 42.0)
            kick = Float(sin(2.0 * Double.pi * freq * localT)) * env * 0.72
        }
        if style == 1 && (stepIdx == 0 || stepIdx == 3 || stepIdx == 10) && localT < stepDur * 2.2 {
            // Deep gliding Drill 808 sub
            let env = Float(exp(-localT * 4.5))
            let glideFreq = stepIdx == 10 ? (55.0 + 18.0 * min(localT * 6.0, 1.0)) : 49.0
            sub808 = Float(tanh(sin(2.0 * Double.pi * glideFreq * localT) * 1.45)) * env * 0.48
        }
        if snareHit && localT < 0.11 {
            let env = Float(exp(-localT * 32.0))
            let noise = nextWhite()
            let tone = Float(sin(2.0 * Double.pi * 190.0 * localT)) * 0.35
            snare = (noise * 0.65 + tone) * env * 0.45
        }
        if hatHit && localT < 0.045 {
            let env = Float(exp(-localT * 85.0))
            let w = nextWhite()
            vinylHPF += 0.55 * (w - vinylHPF)
            hat = (w - vinylHPF) * env * 0.24
        }

        let l = kick + sub808 + snare * 0.92 + hat * 1.08
        let r = kick + sub808 + snare * 1.08 + hat * 0.92
        return (l, r)
    }
}

// MARK: - Unified Lock-Free Real-Time Audio DSP Processor (Shared by AVPlayer Tap + AVAudioEngine + Offline Export)

final class MeineAudioDSPProcessor: @unchecked Sendable {
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private var params = AudioDSPParameters()
    private var paramsDirty = true
    private var configuredSampleRate: Double = 44_100

    // Pre-allocated DSP filter banks (zero allocations on audio thread)
    private var eqL: [BiquadFilter] = Array(repeating: BiquadFilter(), count: 10)
    private var eqR: [BiquadFilter] = Array(repeating: BiquadFilter(), count: 10)
    private var eqActiveMask: UInt16 = 0
    private var bassShelfL = BiquadFilter()
    private var bassShelfR = BiquadFilter()
    private var bassPunchL = BiquadFilter()
    private var bassPunchR = BiquadFilter()

    // Vibe FX biquads (Lo-Fi / Remix / Drill / Bass+)
    private var vibeFilter1L = BiquadFilter()
    private var vibeFilter1R = BiquadFilter()
    private var vibeFilter2L = BiquadFilter()
    private var vibeFilter2R = BiquadFilter()
    private var vibeFilter3L = BiquadFilter()
    private var vibeFilter3R = BiquadFilter()

    private let hallReverb = StereoHallReverb(sampleRate: 44_100)
    private let spatial8D = Binaural8DProcessor()
    private let beatSynth = ProceduralBeatSynth()
    private var vibePhase: Double = 0
    private var lofiNoiseSeed: UInt64 = 0xA5A5F0F012345678

    // Scratch buffers for interleaved PCM conversion (zero heap allocations on render thread)
    private let scratchCap = 4096
    private let scratchL: UnsafeMutablePointer<Float>
    private let scratchR: UnsafeMutablePointer<Float>

    // Live 16-bar visual spectrum levels (updated from render thread, read by EverPlay UI)
    private let meterBars: UnsafeMutablePointer<Float>
    private let meterCount = 16

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        scratchL = .allocate(capacity: scratchCap)
        scratchR = .allocate(capacity: scratchCap)
        scratchL.initialize(repeating: 0, count: scratchCap)
        scratchR.initialize(repeating: 0, count: scratchCap)
        meterBars = .allocate(capacity: meterCount)
        meterBars.initialize(repeating: 0.08, count: meterCount)
    }

    deinit {
        lock.deallocate()
        scratchL.deallocate()
        scratchR.deallocate()
        meterBars.deallocate()
    }

    func updateParameters(_ newParams: AudioDSPParameters) {
        os_unfair_lock_lock(lock)
        if params != newParams {
            params = newParams
            paramsDirty = true
        }
        os_unfair_lock_unlock(lock)
    }

    func currentParameters() -> AudioDSPParameters {
        os_unfair_lock_lock(lock)
        let copy = params
        os_unfair_lock_unlock(lock)
        return copy
    }

    func resetState() {
        os_unfair_lock_lock(lock)
        for i in 0..<10 {
            eqL[i].reset(); eqR[i].reset()
        }
        bassShelfL.reset(); bassShelfR.reset()
        bassPunchL.reset(); bassPunchR.reset()
        vibeFilter1L.reset(); vibeFilter1R.reset()
        vibeFilter2L.reset(); vibeFilter2R.reset()
        vibeFilter3L.reset(); vibeFilter3R.reset()
        hallReverb.reset()
        spatial8D.reset()
        beatSynth.reset()
        vibePhase = 0
        paramsDirty = true
        os_unfair_lock_unlock(lock)
    }

    func set8DPhase(_ radians: Double) {
        os_unfair_lock_lock(lock)
        spatial8D.setPhase(radians)
        os_unfair_lock_unlock(lock)
    }

    /// Reads 16 normalized spectrum bar heights [0.05 ... 1.0] for real-time audio visualization.
    func snapshotSpectrumBars() -> [Float] {
        var out = [Float](repeating: 0.08, count: meterCount)
        os_unfair_lock_lock(lock)
        for i in 0..<meterCount {
            out[i] = meterBars[i]
        }
        os_unfair_lock_unlock(lock)
        return out
    }

    private func reconfigureFiltersIfNeeded(for p: AudioDSPParameters, sampleRate: Double) {
        let sr = max(8000, sampleRate)
        let srChanged = abs(sr - configuredSampleRate) > 10
        guard paramsDirty || srChanged else { return }
        configuredSampleRate = sr
        paramsDirty = false

        hallReverb.ensureSampleRate(sr)

        // 10-Band EQ (32 Hz LowShelf, 64..8k Hz Peaking, 16 kHz HighShelf)
        let freqs = AudioEQBands.frequencies
        var mask: UInt16 = 0
        for i in 0..<10 {
            let g = Double(p.eqGains.indices.contains(i) ? p.eqGains[i] : 0)
            if abs(g) > 0.05 { mask |= (1 << i) }
            let freq = Double(freqs[i])
            if i == 0 {
                eqL[i].configureLowShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.9)
                eqR[i].configureLowShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.9)
            } else if i == 9 {
                eqL[i].configureHighShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.9)
                eqR[i].configureHighShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.9)
            } else {
                eqL[i].configurePeaking(sampleRate: sr, frequency: freq, gainDB: g, q: 1.15)
                eqR[i].configurePeaking(sampleRate: sr, frequency: freq, gainDB: g, q: 1.15)
            }
        }
        eqActiveMask = mask

        // Dedicated Low-Shelf Bass Boost (110 Hz corner gives full shelf gain across 40-80 Hz sub-bass!)
        let bassDB = Double(min(max(p.bassBoostDB, 0), 12))
        bassShelfL.configureLowShelf(sampleRate: sr, frequency: 110, gainDB: bassDB, slope: 0.9)
        bassShelfR.configureLowShelf(sampleRate: sr, frequency: 110, gainDB: bassDB, slope: 0.9)
        bassPunchL.configurePeaking(sampleRate: sr, frequency: 140, gainDB: bassDB * 0.25, q: 1.0)
        bassPunchR.configurePeaking(sampleRate: sr, frequency: 140, gainDB: bassDB * 0.25, q: 1.0)

        // Sound Vibe FX Filter Chain
        switch p.vibeMode {
        case .none:
            vibeFilter1L.setIdentity(); vibeFilter1R.setIdentity()
            vibeFilter2L.setIdentity(); vibeFilter2R.setIdentity()
            vibeFilter3L.setIdentity(); vibeFilter3R.setIdentity()
        case .lofi:
            // Vintage tape high-pass (115 Hz) + warm low-pass (3.4 kHz) + cozy mid bump (650 Hz)
            vibeFilter1L.configureHighPass(sampleRate: sr, frequency: 115, q: 0.72)
            vibeFilter1R.configureHighPass(sampleRate: sr, frequency: 115, q: 0.72)
            vibeFilter2L.configureLowPass(sampleRate: sr, frequency: 3400, q: 0.78)
            vibeFilter2R.configureLowPass(sampleRate: sr, frequency: 3400, q: 0.78)
            vibeFilter3L.configurePeaking(sampleRate: sr, frequency: 650, gainDB: 2.8, q: 0.9)
            vibeFilter3R.configurePeaking(sampleRate: sr, frequency: 650, gainDB: 2.8, q: 0.9)
        case .remix:
            // Club sub-bass punch (100 Hz corner -> full 50-80 Hz kick) + crisp air (8.5 kHz) + vocal snap (2.8 kHz)
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 100, gainDB: 6.5, slope: 0.9)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 100, gainDB: 6.5, slope: 0.9)
            vibeFilter2L.configureHighShelf(sampleRate: sr, frequency: 8500, gainDB: 4.5, slope: 0.85)
            vibeFilter2R.configureHighShelf(sampleRate: sr, frequency: 8500, gainDB: 4.5, slope: 0.85)
            vibeFilter3L.configurePeaking(sampleRate: sr, frequency: 2800, gainDB: 2.2, q: 1.2)
            vibeFilter3R.configurePeaking(sampleRate: sr, frequency: 2800, gainDB: 2.2, q: 1.2)
        case .drill:
            // Massive 808 sub shelf (105 Hz corner -> full +9 dB @ 45-70 Hz) + 340 Hz mud scoop + 10 kHz hi-hat air
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 105, gainDB: 9.5, slope: 0.95)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 105, gainDB: 9.5, slope: 0.95)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 340, gainDB: -3.5, q: 1.0)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 340, gainDB: -3.5, q: 1.0)
            vibeFilter3L.configureHighShelf(sampleRate: sr, frequency: 10000, gainDB: 5.5, slope: 0.85)
            vibeFilter3R.configureHighShelf(sampleRate: sr, frequency: 10000, gainDB: 5.5, slope: 0.85)
        case .bassBoosted:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 110, gainDB: 8.5, slope: 0.9)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 110, gainDB: 8.5, slope: 0.9)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 155, gainDB: 3.5, q: 1.0)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 155, gainDB: 3.5, q: 1.0)
            vibeFilter3L.setIdentity(); vibeFilter3R.setIdentity()
        }
    }

    /// Processes stereo non-interleaved Float32 buffers in-place with ZERO heap allocations.
    func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        sampleRate: Double
    ) {
        guard frameCount > 0 else { return }
        os_unfair_lock_lock(lock)
        let p = params
        reconfigureFiltersIfNeeded(for: p, sampleRate: sampleRate)

        let eqMask = eqActiveMask
        let useEQ = eqMask != 0
        let useBass = p.bassBoostDB > 0.05
        let useVibe = p.vibeMode != .none
        let use8D = p.spatialMode == .eightD
        let effectiveReverb: Float = {
            if p.spatialMode == .concertHall {
                return max(p.reverbMix, 0.44)
            } else if p.spatialMode == .eightD {
                return max(p.reverbMix, 0.16)
            }
            return p.reverbMix
        }()
        let useReverb = effectiveReverb > 0.01
        let useAmbient = p.ambientLayer != .none && p.ambientLevel > 0.01
        let gain = p.outputGain
        let width: Float = p.vibeMode == .remix ? max(p.stereoWidth, 1.45) : p.stereoWidth
        let sr = max(sampleRate, 8000)

        var energyAcc: Float = 0
        var lowAcc: Float = 0
        var highAcc: Float = 0
        var prevSample: Float = 0

        for i in 0..<frameCount {
            var l = left[i]
            var r = right[i]

            // 1. 10-Band Equalizer
            if useEQ {
                for b in 0..<10 where (eqMask & (1 << b)) != 0 {
                    l = eqL[b].process(l)
                    r = eqR[b].process(r)
                }
            }

            // 2. Dedicated Low-Shelf Bass Boost
            if useBass {
                l = bassPunchL.process(bassShelfL.process(l))
                r = bassPunchR.process(bassShelfR.process(r))
            }

            // 3. Sound Vibe FX (Lo-Fi / Remix / Drill / Bass+)
            if useVibe {
                l = vibeFilter3L.process(vibeFilter2L.process(vibeFilter1L.process(l)))
                r = vibeFilter3R.process(vibeFilter2R.process(vibeFilter1R.process(r)))

                switch p.vibeMode {
                case .lofi:
                    // Analog tape warmth + subtle cozy vinyl crackle
                    l = tanh(l * 1.32) / 1.18
                    r = tanh(r * 1.32) / 1.18
                    lofiNoiseSeed = lofiNoiseSeed &* 6364136223846793005 &+ 1
                    let tick = (lofiNoiseSeed & 0x3FFF) < 5
                    if tick {
                        let pop = Float(Int32(truncatingIfNeeded: lofiNoiseSeed >> 33)) / Float(Int32.max) * 0.055
                        l += pop; r += pop * 0.8
                    }
                case .remix:
                    // Gentle 124 BPM club sidechain breathing envelope
                    vibePhase += (124.0 / 60.0) / sr
                    if vibePhase >= 1.0 { vibePhase -= 1.0 }
                    let pump = Float(0.86 + 0.14 * min(1.0, vibePhase * 3.5))
                    l *= pump; r *= pump
                case .drill:
                    // Punchy asymmetric tube grit on 808 peaks
                    l = tanh(l * 1.48) * 0.88
                    r = tanh(r * 1.48) * 0.88
                case .bassBoosted, .none:
                    break
                }
            }

            // 4. Stereo Width (Mid / Side matrix)
            if abs(width - 1.0) > 0.02 {
                let m = (l + r) * 0.5
                let s = (l - r) * 0.5 * width
                l = m + s
                r = m - s
            }

            // 5. True 360° 8D Binaural Orbit (Cross-Pan + Haas ITD + Rear Head-Shadow)
            if use8D {
                spatial8D.process(left: &l, right: &r, sampleRate: sr)
            }

            // 6. Real Stereo Schroeder / Freeverb Concert Hall & Slowed+Reverb
            if useReverb {
                let fb: Float = p.spatialMode == .concertHall ? 0.86 : 0.82
                hallReverb.process(left: &l, right: &r, wetMix: effectiveReverb, roomFeedback: fb, damping: 0.25)
            }

            // 7. Procedural Ambient / Beat Mix Layer (Rain / Vinyl / Lo-Fi / Drill / Club)
            if useAmbient {
                let (aL, aR) = beatSynth.sample(layer: p.ambientLayer, sampleRate: sr)
                l += aL * p.ambientLevel
                r += aR * p.ambientLevel
            }

            // 8. Output Gain + Soft Master Limiter (prevents harsh digital clipping when stacking FX)
            l *= gain
            r *= gain
            if abs(l) > 0.92 { l = 0.92 * tanh(l / 0.92) }
            if abs(r) > 0.92 { r = 0.92 * tanh(r / 0.92) }

            left[i] = l
            right[i] = r

            // Fast visual energy accumulator for EverPlay spectrum
            let mono = (l + r) * 0.5
            energyAcc += mono * mono
            let diff = mono - prevSample
            highAcc += diff * diff
            lowAcc += (mono + prevSample) * (mono + prevSample) * 0.25
            prevSample = mono
        }

        // Update 16 smoothed spectrum bars with zero allocations
        let invN = 1.0 / Float(max(1, frameCount))
        let rms = min(1.0, sqrt(energyAcc * invN) * 2.6)
        let low = min(1.0, sqrt(lowAcc * invN) * 2.4)
        let high = min(1.0, sqrt(highAcc * invN) * 3.8)
        for b in 0..<meterCount {
            let frac = Float(b) / Float(meterCount - 1)
            let eqBoost = p.eqGains.indices.contains(b * 10 / meterCount)
                ? max(0.65, 1.0 + p.eqGains[b * 10 / meterCount] * 0.04)
                : 1.0
            let shape = (1.0 - frac) * low + frac * high
            let wave = 0.72 + 0.28 * sin(Float(vibePhase * 12.0) + Float(b) * 0.85)
            let target = min(1.0, max(0.08, (shape * 0.65 + rms * 0.35) * eqBoost * wave))
            meterBars[b] = meterBars[b] * 0.70 + target * 0.30
        }

        os_unfair_lock_unlock(lock)
    }

    /// Processes an AudioBufferList (non-interleaved stereo/mono OR interleaved Float32 stereo).
    func processAudioBufferList(
        _ bufferList: UnsafeMutablePointer<AudioBufferList>,
        frameCount: Int,
        sampleRate: Double,
        isInterleaved: Bool,
        channels: Int
    ) {
        guard frameCount > 0 else { return }
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        guard !abl.isEmpty else { return }

        if !isInterleaved && abl.count >= 2,
           let lRaw = abl[0].mData, let rRaw = abl[1].mData {
            let lPtr = lRaw.assumingMemoryBound(to: Float.self)
            let rPtr = rRaw.assumingMemoryBound(to: Float.self)
            processStereo(left: lPtr, right: rPtr, frameCount: frameCount, sampleRate: sampleRate)
            return
        }

        if isInterleaved && channels >= 2, let raw = abl[0].mData {
            let interleaved = raw.assumingMemoryBound(to: Float.self)
            var offset = 0
            while offset < frameCount {
                let chunk = min(scratchCap, frameCount - offset)
                for i in 0..<chunk {
                    let base = (offset + i) * channels
                    scratchL[i] = interleaved[base]
                    scratchR[i] = interleaved[base + 1]
                }
                processStereo(left: scratchL, right: scratchR, frameCount: chunk, sampleRate: sampleRate)
                for i in 0..<chunk {
                    let base = (offset + i) * channels
                    interleaved[base] = scratchL[i]
                    interleaved[base + 1] = scratchR[i]
                }
                offset += chunk
            }
            return
        }

        // Mono fallback: duplicate into scratchL/R, process, and write mono sum back
        if let raw = abl[0].mData {
            let mono = raw.assumingMemoryBound(to: Float.self)
            var offset = 0
            while offset < frameCount {
                let chunk = min(scratchCap, frameCount - offset)
                for i in 0..<chunk {
                    let s = mono[offset + i]
                    scratchL[i] = s
                    scratchR[i] = s
                }
                processStereo(left: scratchL, right: scratchR, frameCount: chunk, sampleRate: sampleRate)
                for i in 0..<chunk {
                    mono[offset + i] = (scratchL[i] + scratchR[i]) * 0.5
                }
                offset += chunk
            }
        }
    }
}

// MARK: - Real-Time MTAudioProcessingTap Bridge for AVPlayer Streaming (0ms Instant DSP!)

enum StreamingAudioTapBridge {
    private final class TapBox {
        let processor: MeineAudioDSPProcessor
        var sampleRate: Double = 44_100
        var isFloat32: Bool = false
        var isInterleaved: Bool = false
        var channels: Int = 2
        var isPrepared: Bool = false

        init(processor: MeineAudioDSPProcessor) {
            self.processor = processor
        }
    }

    static func attachTap(to playerItem: AVPlayerItem, processor: MeineAudioDSPProcessor) async -> Bool {
        guard let tracks = try? await playerItem.asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first else {
            return false
        }
        guard let mix = makeAudioMix(for: audioTrack, processor: processor) else {
            return false
        }
        await MainActor.run {
            playerItem.audioMix = mix
        }
        return true
    }

    private static func makeAudioMix(for track: AVAssetTrack, processor: MeineAudioDSPProcessor) -> AVMutableAudioMix? {
        let box = TapBox(processor: processor)
        let clientInfo = Unmanaged.passRetained(box).toOpaque()

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: clientInfo,
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapBox>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let box = Unmanaged<TapBox>.fromOpaque(storage).takeUnretainedValue()
                let asbd = processingFormat.pointee
                box.sampleRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 44_100
                box.channels = max(1, Int(asbd.mChannelsPerFrame))
                let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
                let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
                box.isFloat32 = isFloat && asbd.mBitsPerChannel == 32
                box.isInterleaved = !isNonInterleaved
                box.isPrepared = true
            },
            unprepare: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let box = Unmanaged<TapBox>.fromOpaque(storage).takeUnretainedValue()
                box.isPrepared = false
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                var framesRead: CMItemCount = 0
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    &framesRead
                )
                numberFramesOut.pointee = framesRead
                guard status == noErr, framesRead > 0 else { return }
                let storage = MTAudioProcessingTapGetStorage(tap)
                let box = Unmanaged<TapBox>.fromOpaque(storage).takeUnretainedValue()
                guard box.isPrepared, box.isFloat32 else { return }
                box.processor.processAudioBufferList(
                    bufferListInOut,
                    frameCount: Int(framesRead),
                    sampleRate: box.sampleRate,
                    isInterleaved: box.isInterleaved,
                    channels: box.channels
                )
            }
        )

        var tapOut: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )
        guard status == noErr, let tap = tapOut?.takeRetainedValue() else {
            Unmanaged<TapBox>.fromOpaque(clientInfo).release()
            return nil
        }

        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }
}

// MARK: - Ring-Buffer AVAudioSourceNode Core (Zero-Crash Local DSP + Live Dual-Deck Mixer + Loop Trim!)

final class AudioRingBufferCore: @unchecked Sendable {
    let sampleRate: Double
    let totalFrames: AVAudioFramePosition
    let duration: Double
    let processor: MeineAudioDSPProcessor

    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let ringCap: Int
    private let ringL: UnsafeMutablePointer<Float>
    private let ringR: UnsafeMutablePointer<Float>
    private var readPos: Int = 0
    private var writePos: Int = 0
    private var available: Int = 0

    private var isPlayingFlag: Bool = false
    private var eofDecoded: Bool = false
    private var didFinishFlag: Bool = false
    private var currentPlayedFrame: AVAudioFramePosition = 0
    private var seekGeneration: UInt64 = 0
    private var closed: Bool = false
    private var fillScheduled: Bool = false

    // Optional A–B trim loop bounds (used by Cut/Splice Studio preview)
    private var loopStartFrame: AVAudioFramePosition = 0
    private var loopEndFrame: AVAudioFramePosition = 0
    private var loopEnabled: Bool = false

    // Optional Deck B live mix layer (second track blended in real time!)
    private var deckBFile: AVAudioFile?
    private var deckBGain: Float = 0
    private var deckAGain: Float = 1.0
    private var deckBOffsetSec: Double = 0
    private var deckBPosition: Double = 0

    private let decodeQueue = DispatchQueue(label: "meine.audio.ring.decode", qos: .userInitiated)
    private let fileA: AVAudioFile

    init(url: URL, processor: MeineAudioDSPProcessor) throws {
        let f = try AVAudioFile(forReading: url)
        guard f.length > 0 else {
            throw NSError(domain: "MeineAudio", code: -1, userInfo: [NSLocalizedDescriptionKey: "Tệp âm thanh trống"])
        }
        self.fileA = f
        self.sampleRate = max(8000, f.processingFormat.sampleRate)
        self.totalFrames = f.length
        self.duration = Double(f.length) / self.sampleRate
        self.processor = processor

        // ~3.5 seconds stereo Float32 ring buffer
        self.ringCap = max(65_536, Int(self.sampleRate * 3.5))
        self.ringL = .allocate(capacity: ringCap)
        self.ringR = .allocate(capacity: ringCap)
        self.ringL.initialize(repeating: 0, count: ringCap)
        self.ringR.initialize(repeating: 0, count: ringCap)

        self.lock = .allocate(capacity: 1)
        self.lock.initialize(to: os_unfair_lock())
    }

    deinit {
        ringL.deallocate()
        ringR.deallocate()
        lock.deallocate()
    }

    func setPlaying(_ flag: Bool) {
        os_unfair_lock_lock(lock)
        isPlayingFlag = flag
        os_unfair_lock_unlock(lock)
        if flag { scheduleFill() }
    }

    func close() {
        os_unfair_lock_lock(lock)
        closed = true
        isPlayingFlag = false
        os_unfair_lock_unlock(lock)
    }

    func seek(to seconds: Double) {
        let clamped = min(max(0, seconds), max(duration - 0.02, 0))
        let targetFrame = min(max(0, AVAudioFramePosition(clamped * sampleRate)), max(0, totalFrames - 1))
        os_unfair_lock_lock(lock)
        seekGeneration &+= 1
        let gen = seekGeneration
        readPos = 0
        writePos = 0
        available = 0
        eofDecoded = false
        didFinishFlag = false
        currentPlayedFrame = targetFrame
        os_unfair_lock_unlock(lock)

        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.resetFilePosition(targetFrame, expectedGen: gen)
            self.fillRingBuffer(expectedGen: gen)
        }
    }

    func setLoopRegion(start: Double, end: Double, enabled: Bool) {
        let sFrame = min(max(0, AVAudioFramePosition(start * sampleRate)), max(0, totalFrames - 1))
        let eFrame = min(max(sFrame + 1024, AVAudioFramePosition(end * sampleRate)), totalFrames)
        os_unfair_lock_lock(lock)
        loopStartFrame = sFrame
        loopEndFrame = eFrame
        loopEnabled = enabled
        os_unfair_lock_unlock(lock)
    }

    func configureDeckB(url: URL?, gainA: Float, gainB: Float, offsetSeconds: Double) {
        let openedB: AVAudioFile? = url.flatMap { try? AVAudioFile(forReading: $0) }
        decodeQueue.async { [weak self] in
            guard let self else { return }
            os_unfair_lock_lock(self.lock)
            self.deckAGain = min(max(gainA, 0), 1.5)
            self.deckBGain = min(max(gainB, 0), 1.5)
            self.deckBOffsetSec = max(0, offsetSeconds)
            if url == nil {
                self.deckBFile = nil
            } else if let openedB {
                self.deckBFile = openedB
                self.deckBPosition = max(0, offsetSeconds * openedB.processingFormat.sampleRate)
            }
            os_unfair_lock_unlock(self.lock)
        }
    }

    func updateDeckMixGains(gainA: Float, gainB: Float) {
        os_unfair_lock_lock(lock)
        deckAGain = min(max(gainA, 0), 1.5)
        deckBGain = min(max(gainB, 0), 1.5)
        os_unfair_lock_unlock(lock)
    }

    func currentSeconds() -> Double {
        os_unfair_lock_lock(lock)
        let f = currentPlayedFrame
        os_unfair_lock_unlock(lock)
        return min(duration, Double(f) / sampleRate)
    }

    func consumeDidFinish() -> Bool {
        os_unfair_lock_lock(lock)
        let done = didFinishFlag
        if done { didFinishFlag = false }
        os_unfair_lock_unlock(lock)
        return done
    }

    /// Synchronous initial prefill (~0.25s) so playback starts on sample 0 with zero stutter.
    func prefillInitial(at seconds: Double) {
        let clamped = min(max(0, seconds), max(duration - 0.02, 0))
        let targetFrame = min(max(0, AVAudioFramePosition(clamped * sampleRate)), max(0, totalFrames - 1))
        os_unfair_lock_lock(lock)
        seekGeneration &+= 1
        let gen = seekGeneration
        readPos = 0
        writePos = 0
        available = 0
        eofDecoded = false
        didFinishFlag = false
        currentPlayedFrame = targetFrame
        os_unfair_lock_unlock(lock)

        decodeQueue.sync {
            resetFilePosition(targetFrame, expectedGen: gen)
            fillRingBuffer(expectedGen: gen, maxFramesToDecode: Int(sampleRate * 0.5))
        }
        scheduleFill()
    }

    private func resetFilePosition(_ frame: AVAudioFramePosition, expectedGen: UInt64) {
        os_unfair_lock_lock(lock)
        let valid = !closed && seekGeneration == expectedGen
        let bFile = deckBFile
        let bOff = deckBOffsetSec
        os_unfair_lock_unlock(lock)
        guard valid else { return }
        fileA.framePosition = frame
        if let bFile, bFile.length > 0 {
            let bTarget = AVAudioFramePosition((Double(frame) / sampleRate + bOff) * bFile.processingFormat.sampleRate) % bFile.length
            bFile.framePosition = max(0, bTarget)
        }
    }

    private func scheduleFill() {
        os_unfair_lock_lock(lock)
        if closed || fillScheduled {
            os_unfair_lock_unlock(lock)
            return
        }
        fillScheduled = true
        let gen = seekGeneration
        os_unfair_lock_unlock(lock)
        decodeQueue.async { [weak self] in
            guard let self else { return }
            self.fillRingBuffer(expectedGen: gen)
            os_unfair_lock_lock(self.lock)
            self.fillScheduled = false
            os_unfair_lock_unlock(self.lock)
        }
    }

    private func fillRingBuffer(expectedGen: UInt64, maxFramesToDecode: Int? = nil) {
        let chunkFrames: AVAudioFrameCount = 4096
        guard let pcm = AVAudioPCMBuffer(pcmFormat: fileA.processingFormat, frameCapacity: chunkFrames) else { return }
        var decodedTotal = 0

        while true {
            os_unfair_lock_lock(lock)
            let stillValid = !closed && seekGeneration == expectedGen
            let freeSpace = ringCap - available
            let isLoop = loopEnabled
            let lStart = loopStartFrame
            let lEnd = loopEndFrame
            let gainA = deckAGain
            let gainB = deckBGain
            let bFile = deckBFile
            os_unfair_lock_unlock(lock)

            guard stillValid else { return }
            if freeSpace < Int(chunkFrames) { return }
            if let limit = maxFramesToDecode, decodedTotal >= limit { return }

            let activeEnd = isLoop ? min(lEnd, fileA.length) : fileA.length
            let remaining = activeEnd - fileA.framePosition
            if remaining <= 0 {
                if isLoop {
                    fileA.framePosition = min(lStart, max(0, fileA.length - 1))
                    continue
                } else {
                    os_unfair_lock_lock(lock)
                    if seekGeneration == expectedGen { eofDecoded = true }
                    os_unfair_lock_unlock(lock)
                    return
                }
            }

            let toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkFrames), remaining))
            pcm.frameLength = 0
            do {
                try fileA.read(into: pcm, frameCount: toRead)
            } catch {
                os_unfair_lock_lock(lock)
                if seekGeneration == expectedGen { eofDecoded = true }
                os_unfair_lock_unlock(lock)
                return
            }

            let count = Int(pcm.frameLength)
            guard count > 0, let channels = pcm.floatChannelData else {
                os_unfair_lock_lock(lock)
                if seekGeneration == expectedGen { eofDecoded = true }
                os_unfair_lock_unlock(lock)
                return
            }

            let chCount = Int(pcm.format.channelCount)
            let srcL = channels[0]
            let srcR = chCount > 1 ? channels[1] : channels[0]

            // Optional Deck B live blend (auto-looping & rate-matched)
            var bL: [Float]? = nil
            var bR: [Float]? = nil
            if let bFile, gainB > 0.005, bFile.length > 0 {
                let ratio = bFile.processingFormat.sampleRate / sampleRate
                let neededB = max(1, Int(ceil(Double(count) * ratio)) + 2)
                if let pcmB = AVAudioPCMBuffer(pcmFormat: bFile.processingFormat, frameCapacity: AVAudioFrameCount(neededB)) {
                    var tmpL = [Float](repeating: 0, count: count)
                    var tmpR = [Float](repeating: 0, count: count)
                    if bFile.framePosition >= bFile.length - 1 { bFile.framePosition = 0 }
                    let availB = min(AVAudioFramePosition(neededB), bFile.length - bFile.framePosition)
                    if availB > 0 {
                        try? bFile.read(into: pcmB, frameCount: AVAudioFrameCount(availB))
                        if let chB = pcmB.floatChannelData, pcmB.frameLength > 0 {
                            let bLen = Int(pcmB.frameLength)
                            let bSrcL = chB[0]
                            let bSrcR = pcmB.format.channelCount > 1 ? chB[1] : chB[0]
                            for i in 0..<count {
                                let idx = min(bLen - 1, Int(Double(i) * ratio))
                                tmpL[i] = bSrcL[idx] * gainB
                                tmpR[i] = bSrcR[idx] * gainB
                            }
                            bL = tmpL; bR = tmpR
                        }
                    }
                }
            }

            os_unfair_lock_lock(lock)
            guard !closed, seekGeneration == expectedGen else {
                os_unfair_lock_unlock(lock)
                return
            }
            for i in 0..<count {
                var sL = srcL[i] * gainA
                var sR = srcR[i] * gainA
                if let bL, let bR {
                    sL += bL[i]
                    sR += bR[i]
                }
                ringL[writePos] = sL
                ringR[writePos] = sR
                writePos += 1
                if writePos >= ringCap { writePos = 0 }
            }
            available += count
            os_unfair_lock_unlock(lock)

            decodedTotal += count
        }
    }

    /// Real-time CoreAudio render callback invoked by AVAudioSourceNode. Zero allocations!
    func render(frameCount: Int, audioBufferList: UnsafeMutablePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
        guard abl.count >= 2,
              let outLRaw = abl[0].mData,
              let outRRaw = abl[1].mData else { return }
        let outL = outLRaw.assumingMemoryBound(to: Float.self)
        let outR = outRRaw.assumingMemoryBound(to: Float.self)

        os_unfair_lock_lock(lock)
        let active = isPlayingFlag && !closed
        if !active {
            os_unfair_lock_unlock(lock)
            outL.initialize(repeating: 0, count: frameCount)
            outR.initialize(repeating: 0, count: frameCount)
            return
        }

        let toCopy = min(frameCount, available)
        for i in 0..<toCopy {
            outL[i] = ringL[readPos]
            outR[i] = ringR[readPos]
            readPos += 1
            if readPos >= ringCap { readPos = 0 }
        }
        available -= toCopy
        if loopEnabled && loopEndFrame > loopStartFrame {
            currentPlayedFrame += AVAudioFramePosition(toCopy)
            if currentPlayedFrame >= loopEndFrame {
                currentPlayedFrame = loopStartFrame + ((currentPlayedFrame - loopStartFrame) % max(1, loopEndFrame - loopStartFrame))
            }
        } else {
            currentPlayedFrame = min(totalFrames, currentPlayedFrame + AVAudioFramePosition(toCopy))
        }

        let needsRefill = available < (ringCap / 2) && !eofDecoded
        let finishedNow = eofDecoded && available == 0 && toCopy == 0
        if finishedNow {
            didFinishFlag = true
            isPlayingFlag = false
        }
        os_unfair_lock_unlock(lock)

        if toCopy < frameCount {
            (outL + toCopy).initialize(repeating: 0, count: frameCount - toCopy)
            (outR + toCopy).initialize(repeating: 0, count: frameCount - toCopy)
        }

        if toCopy > 0 {
            processor.processStereo(left: outL, right: outR, frameCount: frameCount, sampleRate: sampleRate)
        }

        if needsRefill {
            scheduleFill()
        }
    }
}
