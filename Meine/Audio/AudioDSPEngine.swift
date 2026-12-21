import Accelerate
import AVFoundation
import Foundation
import MediaToolbox
import os

// MARK: - Inline Fixed-Size 10-Band EQ Storage (Zero Heap / Zero ARC on Audio Thread)

struct EQGains10: Equatable, Sendable {
    var b0: Float = 0; var b1: Float = 0; var b2: Float = 0; var b3: Float = 0; var b4: Float = 0
    var b5: Float = 0; var b6: Float = 0; var b7: Float = 0; var b8: Float = 0; var b9: Float = 0

    init() {}

    init(_ array: [Float]) {
        if array.indices.contains(0) { b0 = array[0] }
        if array.indices.contains(1) { b1 = array[1] }
        if array.indices.contains(2) { b2 = array[2] }
        if array.indices.contains(3) { b3 = array[3] }
        if array.indices.contains(4) { b4 = array[4] }
        if array.indices.contains(5) { b5 = array[5] }
        if array.indices.contains(6) { b6 = array[6] }
        if array.indices.contains(7) { b7 = array[7] }
        if array.indices.contains(8) { b8 = array[8] }
        if array.indices.contains(9) { b9 = array[9] }
    }

    subscript(index: Int) -> Float {
        get {
            switch index {
            case 0: return b0; case 1: return b1; case 2: return b2; case 3: return b3; case 4: return b4
            case 5: return b5; case 6: return b6; case 7: return b7; case 8: return b8; case 9: return b9
            default: return 0
            }
        }
        set {
            switch index {
            case 0: b0 = newValue; case 1: b1 = newValue; case 2: b2 = newValue; case 3: b3 = newValue; case 4: b4 = newValue
            case 5: b5 = newValue; case 6: b6 = newValue; case 7: b7 = newValue; case 8: b8 = newValue; case 9: b9 = newValue
            default: break
            }
        }
    }

    var hasAnyActive: Bool {
        abs(b0) > 0.1 || abs(b1) > 0.1 || abs(b2) > 0.1 || abs(b3) > 0.1 || abs(b4) > 0.1
            || abs(b5) > 0.1 || abs(b6) > 0.1 || abs(b7) > 0.1 || abs(b8) > 0.1 || abs(b9) > 0.1
    }
}

// MARK: - Pure Value-Type DSP Parameter Snapshot (Zero Heap Allocations)

struct AudioDSPParameters: Equatable, Sendable {
    var eqGains: EQGains10 = EQGains10()
    var bassBoostDB: Float = 0
    var spatialMode: SpatialAudioMode = .normal
    var vibeMode: AudioVibeMode = .none
    var spokenPreset: SpokenWordDSPPreset = .off
    var smartVoiceBoost: Bool = false
    var timePitchHeadroom: Float = 1.0
    var reverbMix: Float = 0           // 0.0 ... 0.80
    var outputGain: Float = 1.0        // ReplayGain * sleepFade * duck * crossfade
    var ambientLayer: AmbientBeatLayer = .none
    var ambientLevel: Float = 0.35     // 0.0 ... 1.0
    var stereoWidth: Float = 1.0       // 0.5 ... 1.8
    var vocalRemovalStrength: Float = 0 // 0.0 (off) ... 1.0 (full karaoke beat-only)
    var vocalRemovalPreserveBass: Bool = true
    var userPreampDB: Float = 0         // -12.0 ... +12.0 dB
    var volumeBoost: Float = 1.0        // 1.0 (100%) ... 3.0 (300%)

    init(
        eqGains: [Float] = [],
        bassBoostDB: Float = 0,
        spatialMode: SpatialAudioMode = .normal,
        vibeMode: AudioVibeMode = .none,
        spokenPreset: SpokenWordDSPPreset = .off,
        smartVoiceBoost: Bool = false,
        timePitchHeadroom: Float = 1.0,
        reverbMix: Float = 0,
        outputGain: Float = 1.0,
        ambientLayer: AmbientBeatLayer = .none,
        ambientLevel: Float = 0.35,
        stereoWidth: Float = 1.0,
        vocalRemovalStrength: Float = 0,
        vocalRemovalPreserveBass: Bool = true,
        userPreampDB: Float = 0,
        volumeBoost: Float = 1.0
    ) {
        self.eqGains = EQGains10(eqGains)
        self.bassBoostDB = bassBoostDB
        self.spatialMode = spatialMode
        self.vibeMode = vibeMode
        self.spokenPreset = spokenPreset
        self.smartVoiceBoost = smartVoiceBoost
        self.timePitchHeadroom = timePitchHeadroom
        self.reverbMix = reverbMix
        self.outputGain = outputGain
        self.ambientLayer = ambientLayer
        self.ambientLevel = ambientLevel
        self.stereoWidth = stereoWidth
        self.vocalRemovalStrength = min(max(vocalRemovalStrength, 0), 1)
        self.vocalRemovalPreserveBass = vocalRemovalPreserveBass
        self.userPreampDB = min(max(userPreampDB, -12), 12)
        self.volumeBoost = min(max(volumeBoost, 1.0), 3.0)
    }

    var hasActiveEQ: Bool {
        bassBoostDB > 0.1 || eqGains.hasAnyActive
    }

    var isAnyEffectActive: Bool {
        hasActiveEQ
            || spatialMode != .normal
            || vibeMode != .none
            || spokenPreset != .off
            || smartVoiceBoost
            || reverbMix > 0.01
            || ambientLayer != .none
            || abs(stereoWidth - 1.0) > 0.02
            || vocalRemovalStrength > 0.01
            || abs(userPreampDB) > 0.05
            || volumeBoost > 1.01
    }
}

// MARK: - 64-Bit Double-Precision RBJ Direct Form II Transposed Biquad Filter (Zero Low-End Grit)

struct BiquadFilter {
    private var b0: Double = 1
    private var b1: Double = 0
    private var b2: Double = 0
    private var a1: Double = 0
    private var a2: Double = 0
    private var z1: Double = 0
    private var z2: Double = 0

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

    mutating func configureBandPass(sampleRate: Double, frequency: Double, q: Double = 0.65) {
        guard sampleRate > 1000 else { setIdentity(); return }
        let f = min(max(frequency, 60), sampleRate * 0.44)
        let w0 = 2.0 * Double.pi * f / sampleRate
        let cosW0 = cos(w0)
        let alpha = sin(w0) / (2.0 * max(q, 0.20))
        applyNormalized(b0: alpha, b1: 0, b2: -alpha, a0: 1.0 + alpha, a1: -2.0 * cosW0, a2: 1.0 - alpha)
    }

    private mutating func applyNormalized(b0: Double, b1: Double, b2: Double, a0: Double, a1: Double, a2: Double) {
        guard abs(a0) > 1e-12 else { setIdentity(); return }
        self.b0 = b0 / a0
        self.b1 = b1 / a0
        self.b2 = b2 / a0
        self.a1 = a1 / a0
        self.a2 = a2 / a0
    }

    @inline(__always)
    mutating func process(_ xFloat: Float) -> Float {
        let x = Double(xFloat)
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        if !y.isFinite {
            z1 = 0; z2 = 0
            return 0
        }
        return Float(y)
    }
}

// MARK: - Studio Mastering 5ms Sliding-Window Lookahead Peak Limiter (O(1) Zero-Malloc, Zero Fuzz / Zero Pumping!)

final class LookaheadStereoLimiter {
    private let delayCap = 1024 // Covers 5.0ms up to 192 kHz (960 samples) with zero heap allocations
    private let bufL: UnsafeMutablePointer<Float>
    private let bufR: UnsafeMutablePointer<Float>
    // Fixed-size monotonic-decreasing deque computing exact sliding-window max over the 5ms lookahead in O(1)!
    private let dqIdx: UnsafeMutablePointer<Int64>
    private let dqVal: UnsafeMutablePointer<Float>
    private var dqHead: Int = 0
    private var dqTail: Int = 0
    private var sampleCounter: Int64 = 0

    private var writeIdx = 0
    private var activeDelay = 0
    private var configuredSR: Double = 0
    private var gainSmoothed: Float = 1.0
    private var attackCoeff: Float = 0.98
    private var releaseCoeff: Float = 0.99984

    init() {
        bufL = .allocate(capacity: delayCap)
        bufR = .allocate(capacity: delayCap)
        dqIdx = .allocate(capacity: delayCap)
        dqVal = .allocate(capacity: delayCap)
        bufL.initialize(repeating: 0, count: delayCap)
        bufR.initialize(repeating: 0, count: delayCap)
        dqIdx.initialize(repeating: 0, count: delayCap)
        dqVal.initialize(repeating: 0, count: delayCap)
        configure(sampleRate: 44_100)
    }

    deinit {
        bufL.deallocate()
        bufR.deallocate()
        dqIdx.deallocate()
        dqVal.deallocate()
    }

    func reset() {
        bufL.initialize(repeating: 0, count: delayCap)
        bufR.initialize(repeating: 0, count: delayCap)
        writeIdx = 0
        dqHead = 0
        dqTail = 0
        sampleCounter = 0
        gainSmoothed = 1.0
    }

    func configure(sampleRate: Double) {
        let sr = min(max(8000, sampleRate), 192_000)
        guard abs(sr - configuredSR) > 10 || activeDelay == 0 else { return }
        configuredSR = sr
        activeDelay = min(delayCap - 8, max(32, Int(sr * 0.005))) // 5.0ms mastering lookahead
        // Attack reaches >98.9% of target attenuation cleanly across the exact 5ms lookahead window (zero overshoot, zero click!)
        attackCoeff = Float(exp(-4.6 / Double(max(16, activeDelay))))
        releaseCoeff = Float(exp(-1.0 / max(1.0, sr * 0.140))) // 140ms smooth musical release (eliminates 60Hz bass intermodulation!)
    }

    /// Processes a stereo sample pair through a transparent -0.5 dBFS 5ms sliding-window mastering limiter.
    /// Completely linear (unity 1.0x, zero harmonic coloration!) whenever peaks stay below 0.944 (-0.5 dBFS).
    @inline(__always)
    func process(left: inout Float, right: inout Float) {
        let inL = left.isFinite ? left : 0
        let inR = right.isFinite ? right : 0

        // Read 5ms lookahead-delayed audio
        var readIdx = writeIdx - activeDelay
        if readIdx < 0 { readIdx += delayCap }
        let delL = bufL[readIdx]
        let delR = bufR[readIdx]

        bufL[writeIdx] = inL
        bufR[writeIdx] = inR
        writeIdx += 1
        if writeIdx >= delayCap { writeIdx = 0 }

        // Push current stereo peak into O(1) monotonic sliding-window max deque (window = activeDelay + 1 samples)
        let peak = max(abs(inL), abs(inR))
        let nowIdx = sampleCounter
        sampleCounter &+= 1
        let expireBefore = nowIdx - Int64(activeDelay)

        while dqHead != dqTail && dqIdx[dqHead] < expireBefore {
            dqHead += 1
            if dqHead >= delayCap { dqHead = 0 }
        }
        while dqHead != dqTail {
            var last = dqTail - 1
            if last < 0 { last += delayCap }
            if dqVal[last] <= peak {
                dqTail = last
            } else {
                break
            }
        }
        dqIdx[dqTail] = nowIdx
        dqVal[dqTail] = peak
        dqTail += 1
        if dqTail >= delayCap { dqTail = 0 }

        let windowPeak = dqVal[dqHead]
        let ceiling: Float = 0.944 // -0.5 dBFS mastering true-peak ceiling
        let targetGain: Float = windowPeak > ceiling ? (ceiling / max(windowPeak, 1e-6)) : 1.0

        if targetGain < gainSmoothed {
            gainSmoothed = targetGain + attackCoeff * (gainSmoothed - targetGain)
        } else {
            gainSmoothed = targetGain + releaseCoeff * (gainSmoothed - targetGain)
        }

        // Strict peak safety guard on the delayed output sample (protects even sudden 10x bursts cleanly without tanh fuzz)
        let delPeak = max(abs(delL), abs(delR))
        var appliedGain = gainSmoothed
        if delPeak * appliedGain > 0.985 {
            appliedGain = 0.985 / max(delPeak, 1e-6)
            gainSmoothed = min(gainSmoothed, appliedGain)
        }

        left = delL * appliedGain
        right = delR * appliedGain
    }
}

// MARK: - Studio 8-Comb / 4-Allpass Jezar Freeverb Stereo Concert Hall (Zero-Malloc, 180Hz Clean Wet-Send HPF!)

final class StereoHallReverb {
    private static let maxRateScale: Double = 192_000.0 / 44_100.0
    // Full 8 prime-tuned Freeverb combs eliminate metallic 4-comb ringing for a truly silky symphony hall!
    private static let baseCombs: [Int] = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617]
    private static let baseAllpass: [Int] = [556, 441, 341, 225]
    private static let baseSpread: Int = 23

    private final class CombLine {
        let buffer: UnsafeMutablePointer<Float>
        let capacity: Int
        var activeSize: Int
        var index: Int = 0
        var filterStore: Float = 0

        init(capacity: Int, initialSize: Int) {
            let cap = max(32, capacity)
            self.capacity = cap
            self.activeSize = min(cap, max(16, initialSize))
            self.buffer = .allocate(capacity: cap)
            self.buffer.initialize(repeating: 0, count: cap)
        }

        deinit { buffer.deallocate() }

        func resizeActive(_ newSize: Int) {
            activeSize = min(capacity, max(16, newSize))
            if index >= activeSize { index = 0 }
        }

        func clear() {
            buffer.initialize(repeating: 0, count: capacity)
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
            if index >= activeSize { index = 0 }
            return output
        }
    }

    private final class AllpassLine {
        let buffer: UnsafeMutablePointer<Float>
        let capacity: Int
        var activeSize: Int
        var index: Int = 0

        init(capacity: Int, initialSize: Int) {
            let cap = max(16, capacity)
            self.capacity = cap
            self.activeSize = min(cap, max(8, initialSize))
            self.buffer = .allocate(capacity: cap)
            self.buffer.initialize(repeating: 0, count: cap)
        }

        deinit { buffer.deallocate() }

        func resizeActive(_ newSize: Int) {
            activeSize = min(capacity, max(8, newSize))
            if index >= activeSize { index = 0 }
        }

        func clear() {
            buffer.initialize(repeating: 0, count: capacity)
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
            if index >= activeSize { index = 0 }
            return output
        }
    }

    private var sampleRate: Double = 0
    private let combsL: [CombLine]
    private let combsR: [CombLine]
    private let allpassL: [AllpassLine]
    private let allpassR: [AllpassLine]
    private let preDelayCap: Int
    private let preDelayL: UnsafeMutablePointer<Float>
    private let preDelayR: UnsafeMutablePointer<Float>
    private var preDelayActive: Int
    private var preDelayIdx: Int = 0
    // 180Hz high-pass + 6.5kHz warm air-absorption low-pass on reverb wet send
    private var sendHpfStateL: Float = 0
    private var sendHpfStateR: Float = 0
    private var sendHpfAlpha: Float = 0.025
    private var sendLpfStateL: Float = 0
    private var sendLpfStateR: Float = 0
    private var sendLpfAlpha: Float = 0.60

    init(sampleRate: Double = 44_100) {
        let maxSpread = Int(ceil(Double(Self.baseSpread) * Self.maxRateScale)) + 8
        self.combsL = Self.baseCombs.map { base in
            CombLine(capacity: Int(ceil(Double(base) * Self.maxRateScale)) + 16, initialSize: base)
        }
        self.combsR = Self.baseCombs.map { base in
            CombLine(capacity: Int(ceil(Double(base) * Self.maxRateScale)) + maxSpread + 16, initialSize: base + Self.baseSpread)
        }
        self.allpassL = Self.baseAllpass.map { base in
            AllpassLine(capacity: Int(ceil(Double(base) * Self.maxRateScale)) + 16, initialSize: base)
        }
        self.allpassR = Self.baseAllpass.map { base in
            AllpassLine(capacity: Int(ceil(Double(base) * Self.maxRateScale)) + maxSpread + 16, initialSize: base + Self.baseSpread)
        }
        self.preDelayCap = Int(ceil(192_000.0 * 0.024)) + 16
        self.preDelayL = .allocate(capacity: preDelayCap)
        self.preDelayR = .allocate(capacity: preDelayCap)
        self.preDelayL.initialize(repeating: 0, count: preDelayCap)
        self.preDelayR.initialize(repeating: 0, count: preDelayCap)
        self.preDelayActive = max(16, Int(44_100.0 * 0.022))
        ensureSampleRate(sampleRate)
    }

    deinit {
        preDelayL.deallocate()
        preDelayR.deallocate()
    }

    /// Adjusts active delay lengths for any sample rate up to 192 kHz with ZERO heap allocations!
    func ensureSampleRate(_ sr: Double) {
        let clamped = min(max(8000, sr), 192_000)
        guard abs(clamped - sampleRate) > 10 else { return }
        sampleRate = clamped
        let scale = clamped / 44_100.0
        let spread = max(12, Int(Double(Self.baseSpread) * scale))
        for i in 0..<Self.baseCombs.count {
            let sz = Int(Double(Self.baseCombs[i]) * scale)
            combsL[i].resizeActive(sz)
            combsR[i].resizeActive(sz + spread)
        }
        for i in 0..<Self.baseAllpass.count {
            let sz = Int(Double(Self.baseAllpass[i]) * scale)
            allpassL[i].resizeActive(sz)
            allpassR[i].resizeActive(sz + spread)
        }
        preDelayActive = min(preDelayCap, max(16, Int(clamped * 0.022)))
        if preDelayIdx >= preDelayActive { preDelayIdx = 0 }
        sendHpfAlpha = Float(1.0 - exp(-2.0 * Double.pi * 180.0 / clamped))
        sendLpfAlpha = Float(1.0 - exp(-2.0 * Double.pi * 6500.0 / clamped))
    }

    func reset() {
        for c in combsL { c.clear() }
        for c in combsR { c.clear() }
        for a in allpassL { a.clear() }
        for a in allpassR { a.clear() }
        preDelayL.initialize(repeating: 0, count: preDelayCap)
        preDelayR.initialize(repeating: 0, count: preDelayCap)
        preDelayIdx = 0
        sendHpfStateL = 0
        sendHpfStateR = 0
        sendLpfStateL = 0
        sendLpfStateR = 0
    }

    @inline(__always)
    func process(left: inout Float, right: inout Float, wetMix: Float, roomFeedback: Float = 0.84, damping: Float = 0.38) {
        let dryL = left
        let dryR = right

        let pdL = preDelayL[preDelayIdx]
        let pdR = preDelayR[preDelayIdx]
        preDelayL[preDelayIdx] = dryL
        preDelayR[preDelayIdx] = dryR
        preDelayIdx += 1
        if preDelayIdx >= preDelayActive { preDelayIdx = 0 }

        // 180Hz HPF + 6.5kHz warm LPF on wet send: crystal-clear vocals, zero boomy sub-bass or harsh sibilance!
        sendHpfStateL += sendHpfAlpha * (pdL - sendHpfStateL)
        sendHpfStateR += sendHpfAlpha * (pdR - sendHpfStateR)
        let hpL = pdL - sendHpfStateL
        let hpR = pdR - sendHpfStateR
        sendLpfStateL += sendLpfAlpha * (hpL - sendLpfStateL)
        sendLpfStateR += sendLpfAlpha * (hpR - sendLpfStateR)

        let inL = (sendLpfStateL * 0.72 + sendLpfStateR * 0.28) * 0.115
        let inR = (sendLpfStateR * 0.72 + sendLpfStateL * 0.28) * 0.115
        let damp2 = 1.0 - damping

        var accL: Float = 0
        var accR: Float = 0
        for i in 0..<8 {
            accL += combsL[i].process(inL, feedback: roomFeedback, damp1: damping, damp2: damp2)
            accR += combsR[i].process(inR, feedback: roomFeedback, damp1: damping, damp2: damp2)
        }
        for i in 0..<4 {
            accL = allpassL[i].process(accL)
            accR = allpassR[i].process(accR)
        }

        let wetMid = (accL + accR) * 0.5
        let wetSide = (accL - accR) * 0.68
        let wL = wetMid + wetSide
        let wR = wetMid - wetSide

        let wet = min(max(wetMix, 0), 0.76)
        let dry = 1.0 - wet * 0.34
        left = dryL * dry + wL * wet * 1.05
        right = dryR * dry + wR * wet * 1.05
    }
}

// MARK: - Stereo-Preserving 360° Binaural 8D Processor (Lush Wide Orbit + Fractional Haas ITD + Pinna Shadow)

final class Binaural8DProcessor {
    private let delayCap = 256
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
        phase += (2.0 * Double.pi) / (9.0 * max(sampleRate, 8000))
        if phase >= 2.0 * Double.pi { phase -= 2.0 * Double.pi }

        let azimuth = Float(sin(phase))       // -1 (Left) ... +1 (Right)
        let frontBack = Float(cos(phase))     // +1 (Front) ... -1 (Behind head)

        // Stereo-preserving constant-power orbit (keeps lush instrument separation instead of collapsing to mono!)
        let theta = (Double(azimuth) * 0.82 + 1.0) * 0.25 * Double.pi
        let gainL = Float(cos(theta))
        let gainR = Float(sin(theta))
        let srcL = left * 0.76 + right * 0.24
        let srcR = right * 0.76 + left * 0.24
        let pannedL = srcL * gainL * 1.08
        let pannedR = srcR * gainR * 1.08

        delayL[writeIdx] = pannedL
        delayR[writeIdx] = pannedR

        let maxDelaySamples = min(Float(delayCap - 4), Float(0.00044 * sampleRate))
        let dL = max(0, azimuth) * maxDelaySamples
        let dR = max(0, -azimuth) * maxDelaySamples

        let itdL = readDelayed(delayL, delaySamples: dL)
        let itdR = readDelayed(delayR, delaySamples: dR)

        writeIdx += 1
        if writeIdx >= delayCap { writeIdx = 0 }

        // Smooth natural pinna high-frequency shadow when virtual stage rotates behind the head
        let behindAmount = max(0, -frontBack)
        let alpha = max(0.36, 1.0 - behindAmount * 0.52)
        shadowL += alpha * (itdL - shadowL)
        shadowR += alpha * (itdR - shadowR)

        let rearScale: Float = 1.0 - behindAmount * 0.08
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

// MARK: - Continuous-Envelope Procedural Ambient & Beat Synth (Rain / Vinyl / Lo-Fi / Drill 808 / Club)

final class ProceduralBeatSynth {
    private var prngState: UInt64 = 0x9E3779B97F4A7C15
    private var rainLPF_L: Float = 0
    private var rainLPF_R: Float = 0
    private var rainHPF_L: Float = 0
    private var rainHPF_R: Float = 0
    private var vinylHPF: Float = 0

    // Continuous voice state (survives across 16th-note boundaries so Drill 808 glides sustain naturally!)
    private var stepAccumulator: Double = 0
    private var currentStep: Int = -1
    private var kickEnv: Float = 0
    private var kickPhase: Double = 0
    private var kickFreq: Double = 55
    private var sub808Env: Float = 0
    private var sub808Phase: Double = 0
    private var sub808Freq: Double = 49
    private var sub808TargetFreq: Double = 49
    private var snareEnv: Float = 0
    private var snarePhase: Double = 0
    private var hatEnv: Float = 0

    func reset() {
        rainLPF_L = 0; rainLPF_R = 0; rainHPF_L = 0; rainHPF_R = 0
        vinylHPF = 0
        stepAccumulator = 0
        currentStep = -1
        kickEnv = 0; kickPhase = 0; kickFreq = 55
        sub808Env = 0; sub808Phase = 0; sub808Freq = 49; sub808TargetFreq = 49
        snareEnv = 0; snarePhase = 0; hatEnv = 0
    }

    @inline(__always)
    private func nextWhite() -> Float {
        prngState = prngState &* 6364136223846793005 &+ 1442695040888963407
        let bits = Int32(truncatingIfNeeded: prngState >> 33)
        return Float(bits) / Float(Int32.max)
    }

    @inline(__always)
    func sample(layer: AmbientBeatLayer, sampleRate: Double) -> (Float, Float) {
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
        let samplesPerStep = (60.0 / bpm / 4.0) * sr
        let triggerNewStep: Bool
        if currentStep < 0 {
            currentStep = 0
            stepAccumulator = 0
            triggerNewStep = true
        } else {
            stepAccumulator += 1.0
            if stepAccumulator >= samplesPerStep {
                stepAccumulator -= samplesPerStep
                currentStep = (currentStep + 1) % 16
                triggerNewStep = true
            } else {
                triggerNewStep = false
            }
        }

        if triggerNewStep {
            let s = currentStep
            switch style {
            case 0: // Lo-Fi Boom-Bap (82 BPM)
                if s == 0 || s == 7 || s == 10 { kickEnv = 0.72; kickFreq = 148 }
                if s == 4 || s == 12 { snareEnv = 0.44 }
                if s % 2 == 0 { hatEnv = 0.20 }
            case 1: // UK/NY Drill (140 BPM syncopated 3-3-2 + sustaining gliding 808!)
                if s == 0 || s == 3 || s == 10 {
                    kickEnv = 0.70; kickFreq = 155
                    sub808Env = 0.52
                    sub808Freq = s == 10 ? 52.0 : 48.0
                    sub808TargetFreq = s == 10 ? 74.0 : 48.0
                }
                if s == 6 || s == 14 { snareEnv = 0.48 }
                if s == 0 || s == 3 || s == 6 || s == 8 || s == 11 || s == 14 || s == 15 { hatEnv = 0.24 }
            default: // Club / Remix 4-on-the-floor (124 BPM)
                if s % 4 == 0 { kickEnv = 0.76; kickFreq = 162 }
                if s == 4 || s == 12 { snareEnv = 0.46 }
                if s % 2 == 1 { hatEnv = 0.24 }
            }
        }

        let invSR = 1.0 / sr
        var kick: Float = 0
        if kickEnv > 0.0005 {
            kickPhase += 2.0 * Double.pi * kickFreq * invSR
            if kickPhase > 2.0 * Double.pi { kickPhase -= 2.0 * Double.pi }
            kick = Float(sin(kickPhase)) * kickEnv
            kickFreq = max(46.0, kickFreq - (kickFreq - 46.0) * min(1.0, 42.0 * invSR))
            kickEnv *= Float(exp(-22.0 * invSR))
        }

        var sub808: Float = 0
        if sub808Env > 0.0005 {
            sub808Freq += (sub808TargetFreq - sub808Freq) * min(1.0, 9.0 * invSR)
            sub808Phase += 2.0 * Double.pi * sub808Freq * invSR
            if sub808Phase > 2.0 * Double.pi { sub808Phase -= 2.0 * Double.pi }
            sub808 = Float(tanh(sin(sub808Phase) * 1.45)) * sub808Env
            sub808Env *= Float(exp(-3.8 * invSR))
        }

        var snare: Float = 0
        if snareEnv > 0.0005 {
            snarePhase += 2.0 * Double.pi * 190.0 * invSR
            if snarePhase > 2.0 * Double.pi { snarePhase -= 2.0 * Double.pi }
            snare = (nextWhite() * 0.65 + Float(sin(snarePhase)) * 0.35) * snareEnv
            snareEnv *= Float(exp(-30.0 * invSR))
        }

        var hat: Float = 0
        if hatEnv > 0.0005 {
            let w = nextWhite()
            vinylHPF += 0.55 * (w - vinylHPF)
            hat = (w - vinylHPF) * hatEnv
            hatEnv *= Float(exp(-80.0 * invSR))
        }

        let l = kick + sub808 + snare * 0.92 + hat * 1.08
        let r = kick + sub808 + snare * 1.08 + hat * 0.92
        return (l, r)
    }
}

// MARK: - Zero-Allocation STFT Phase-Coherence Vocal Remover (Karaoke Beat-Only DSP)

/// Real-time & offline stereo vocal suppressor using 1024-pt real FFT (75% root-Hann overlap-add, ~23 ms latency).
/// Computes per-bin L/R phase-amplitude coherence `Re(L·conj(R)) / (0.5*(|L|²+|R|²))` with temporal smoothing
/// and frequency-band weighting so dead-center vocals are suppressed cleanly while punchy bass/kick (`<140 Hz`),
/// panned stereo instruments, and high-frequency shimmer remain intact. Automatically bypasses mono inputs.
final class SpectralVocalRemover: @unchecked Sendable {
    static let fftSize = 1024
    static let halfSize = 512
    static let hopSize = 256
    private static let log2n: vDSP_Length = 10
    private static let ringCap = 2048
    private static let ringMask = 2047

    private let fftSetup: FFTSetup?
    private let window: UnsafeMutablePointer<Float>
    private let inRingL: UnsafeMutablePointer<Float>
    private let inRingR: UnsafeMutablePointer<Float>
    private let outRingL: UnsafeMutablePointer<Float>
    private let outRingR: UnsafeMutablePointer<Float>
    private let timeL: UnsafeMutablePointer<Float>
    private let timeR: UnsafeMutablePointer<Float>
    private let realL: UnsafeMutablePointer<Float>
    private let imagL: UnsafeMutablePointer<Float>
    private let realR: UnsafeMutablePointer<Float>
    private let imagR: UnsafeMutablePointer<Float>
    private let prevMask: UnsafeMutablePointer<Float>
    private let bandWeight: UnsafeMutablePointer<Float>

    private var inWritePos: Int = 1024
    private var outReadPos: Int = 0
    private var samplesSinceHop: Int = 0
    private var configuredSampleRate: Double = 0
    private var configuredPreserveBass: Bool = true
    private var smoothedStrength: Float = 0
    private var smoothedSideRatio: Float = 0.25
    private var monoGuardGain: Float = 1.0
    private(set) var isEffectivelyMono: Bool = false

    init() {
        let n = Self.fftSize
        let h = Self.halfSize
        let cap = Self.ringCap
        fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        window = .allocate(capacity: n)
        for i in 0..<n {
            let hann = 0.5 * (1.0 - cos(2.0 * Float.pi * Float(i) / Float(n)))
            window[i] = sqrt(max(0, hann))
        }
        inRingL = .allocate(capacity: cap)
        inRingR = .allocate(capacity: cap)
        outRingL = .allocate(capacity: cap)
        outRingR = .allocate(capacity: cap)
        timeL = .allocate(capacity: n)
        timeR = .allocate(capacity: n)
        realL = .allocate(capacity: h)
        imagL = .allocate(capacity: h)
        realR = .allocate(capacity: h)
        imagR = .allocate(capacity: h)
        prevMask = .allocate(capacity: h)
        bandWeight = .allocate(capacity: h)
        reset()
    }

    deinit {
        if let fftSetup { vDSP_destroy_fftsetup(fftSetup) }
        window.deallocate()
        inRingL.deallocate()
        inRingR.deallocate()
        outRingL.deallocate()
        outRingR.deallocate()
        timeL.deallocate()
        timeR.deallocate()
        realL.deallocate()
        imagL.deallocate()
        realR.deallocate()
        imagR.deallocate()
        prevMask.deallocate()
        bandWeight.deallocate()
    }

    func reset() {
        inRingL.initialize(repeating: 0, count: Self.ringCap)
        inRingR.initialize(repeating: 0, count: Self.ringCap)
        outRingL.initialize(repeating: 0, count: Self.ringCap)
        outRingR.initialize(repeating: 0, count: Self.ringCap)
        prevMask.initialize(repeating: 0, count: Self.halfSize)
        inWritePos = Self.fftSize
        outReadPos = 0
        samplesSinceHop = 0
        smoothedStrength = 0
        smoothedSideRatio = 0.25
        monoGuardGain = 1.0
        isEffectivelyMono = false
    }

    private func rebuildBandWeights(sampleRate: Double, preserveBass: Bool) {
        configuredSampleRate = sampleRate
        configuredPreserveBass = preserveBass
        let lowCut: Double = preserveBass ? 140.0 : 80.0
        let lowFull: Double = preserveBass ? 240.0 : 140.0
        let highFull: Double = 4400.0
        let highTail: Double = 8200.0
        let binHz = sampleRate / Double(Self.fftSize)
        bandWeight[0] = 0
        for k in 1..<Self.halfSize {
            let f = Double(k) * binHz
            let w: Double
            if f <= lowCut {
                w = 0.0
            } else if f < lowFull {
                let t = (f - lowCut) / (lowFull - lowCut)
                w = 0.5 - 0.5 * cos(Double.pi * t)
            } else if f <= highFull {
                w = 1.0
            } else if f < highTail {
                let t = (f - highFull) / (highTail - highFull)
                w = 1.0 - 0.65 * (0.5 - 0.5 * cos(Double.pi * t))
            } else {
                w = 0.15
            }
            bandWeight[k] = Float(w)
        }
    }

    /// Processes stereo buffers in-place. Zero heap allocations; safe for real-time CoreAudio threads.
    func processInPlace(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        sampleRate: Double,
        strength: Float,
        preserveBass: Bool,
        isMonoInput: Bool = false
    ) {
        let target = isMonoInput ? Float(0) : min(max(strength, 0), 1)
        if isMonoInput {
            isEffectivelyMono = true
            return
        }
        guard target > 0.005 || smoothedStrength > 0.002, fftSetup != nil else {
            return
        }
        let sr = min(max(8000, sampleRate), 192_000)
        if abs(sr - configuredSampleRate) > 10 || preserveBass != configuredPreserveBass {
            rebuildBandWeights(sampleRate: sr, preserveBass: preserveBass)
        }
        let fadeAlpha = Float(min(0.05, 1.0 - exp(-1.0 / max(1.0, sr * 0.025))))
        for i in 0..<frameCount {
            smoothedStrength += fadeAlpha * (target - smoothedStrength)
            let wIdx = inWritePos & Self.ringMask
            let dryIdx = (inWritePos &- Self.fftSize) & Self.ringMask
            let dryL = inRingL[dryIdx]
            let dryR = inRingR[dryIdx]
            inRingL[wIdx] = left[i]
            inRingR[wIdx] = right[i]
            inWritePos &+= 1

            let rIdx = outReadPos & Self.ringMask
            let wetL = outRingL[rIdx]
            let wetR = outRingR[rIdx]
            outRingL[rIdx] = 0
            outRingR[rIdx] = 0
            outReadPos &+= 1

            // Blend smoothly toward processed signal during engagement/disengagement
            let mix = min(1.0, smoothedStrength * 8.0)
            left[i] = dryL + (wetL - dryL) * mix
            right[i] = dryR + (wetR - dryR) * mix

            samplesSinceHop += 1
            if samplesSinceHop >= Self.hopSize {
                samplesSinceHop = 0
                processSTFTFrame()
            }
        }
    }

    private func processSTFTFrame() {
        guard let setup = fftSetup else { return }
        let n = Self.fftSize
        let h = Self.halfSize
        let baseIn = inWritePos &- n
        for j in 0..<n {
            let idx = (baseIn &+ j) & Self.ringMask
            let w = window[j]
            timeL[j] = inRingL[idx] * w
            timeR[j] = inRingR[idx] * w
        }

        var splitL = DSPSplitComplex(realp: realL, imagp: imagL)
        var splitR = DSPSplitComplex(realp: realR, imagp: imagR)
        timeL.withMemoryRebound(to: DSPComplex.self, capacity: h) { ptr in
            vDSP_ctoz(ptr, 2, &splitL, 1, vDSP_Length(h))
        }
        timeR.withMemoryRebound(to: DSPComplex.self, capacity: h) { ptr in
            vDSP_ctoz(ptr, 2, &splitR, 1, vDSP_Length(h))
        }

        vDSP_fft_zrip(setup, &splitL, 1, Self.log2n, FFTDirection(kFFTDirection_Forward))
        vDSP_fft_zrip(setup, &splitR, 1, Self.log2n, FFTDirection(kFFTDirection_Forward))

        // Measure vocal-band stereo separation so mono tracks are never silenced
        var midEnergy: Float = 0
        var sideEnergy: Float = 0
        for k in 1..<h {
            let bw = bandWeight[k]
            guard bw >= 0.8 else { continue }
            let mRe = 0.5 * (realL[k] + realR[k])
            let mIm = 0.5 * (imagL[k] + imagR[k])
            let sRe = 0.5 * (realL[k] - realR[k])
            let sIm = 0.5 * (imagL[k] - imagR[k])
            midEnergy += mRe * mRe + mIm * mIm
            sideEnergy += sRe * sRe + sIm * sIm
        }
        if midEnergy > 1e-4 {
            let ratio = sqrt(sideEnergy / (midEnergy + 1e-12))
            let alpha: Float = ratio < smoothedSideRatio ? 0.012 : 0.22
            smoothedSideRatio += alpha * (ratio - smoothedSideRatio)
            let looksMono = smoothedSideRatio < 0.008
            isEffectivelyMono = looksMono
            let targetGuard: Float = looksMono ? 0.0 : 1.0
            monoGuardGain += (looksMono ? 0.08 : 0.25) * (targetGuard - monoGuardGain)
        }

        let effStrength = min(max(smoothedStrength * monoGuardGain, 0), 1)
        // Leave DC (realp[0]) and Nyquist (imagp[0]) untouched
        for k in 1..<h {
            let bw = bandWeight[k]
            guard bw > 0.001, effStrength > 0.001 else { continue }
            let lRe = realL[k]; let lIm = imagL[k]
            let rRe = realR[k]; let rIm = imagR[k]
            let crossRe = lRe * rRe + lIm * rIm
            let powAvg = 0.5 * (lRe * lRe + lIm * lIm + rRe * rRe + rIm * rIm)
            let coherence = max(0, min(1, crossRe / (powAvg + 1e-12)))
            let rawMask = powf(coherence, 1.65)
            // Temporal smoothing removes metallic/underwater musical noise
            let smoothMask = prevMask[k] * 0.50 + rawMask * 0.50
            prevMask[k] = smoothMask

            let att = min(0.985, effStrength * bw * smoothMask)
            let midGain = 1.0 - att
            let sideGain = 1.0 + 0.16 * att

            let mRe = 0.5 * (lRe + rRe) * midGain
            let mIm = 0.5 * (lIm + rIm) * midGain
            let sRe = 0.5 * (lRe - rRe) * sideGain
            let sIm = 0.5 * (lIm - rIm) * sideGain
            realL[k] = mRe + sRe
            imagL[k] = mIm + sIm
            realR[k] = mRe - sRe
            imagR[k] = mIm - sIm
        }

        vDSP_fft_zrip(setup, &splitL, 1, Self.log2n, FFTDirection(kFFTDirection_Inverse))
        vDSP_fft_zrip(setup, &splitR, 1, Self.log2n, FFTDirection(kFFTDirection_Inverse))

        timeL.withMemoryRebound(to: DSPComplex.self, capacity: h) { ptr in
            vDSP_ztoc(&splitL, 1, ptr, 2, vDSP_Length(h))
        }
        timeR.withMemoryRebound(to: DSPComplex.self, capacity: h) { ptr in
            vDSP_ztoc(&splitR, 1, ptr, 2, vDSP_Length(h))
        }

        // Exact COLA unity gain: 1 / (2*N from vDSP_fft_zrip * 2.0 from 75% Hann overlap)
        var scale = 1.0 / Float(4 * n)
        vDSP_vsmul(timeL, 1, &scale, timeL, 1, vDSP_Length(n))
        vDSP_vsmul(timeR, 1, &scale, timeR, 1, vDSP_Length(n))
        vDSP_vmul(timeL, 1, window, 1, timeL, 1, vDSP_Length(n))
        vDSP_vmul(timeR, 1, window, 1, timeR, 1, vDSP_Length(n))

        let baseOut = outReadPos
        for j in 0..<n {
            let idx = (baseOut &+ j) & Self.ringMask
            outRingL[idx] += timeL[j]
            outRingR[idx] += timeR[j]
        }
    }
}

// MARK: - Unified Lock-Free Real-Time Audio DSP Processor (Nanosecond Lock Hold, Zero Audio-Thread Malloc!)

final class MeineAudioDSPProcessor: @unchecked Sendable {
    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private var sharedParams = AudioDSPParameters()
    private var pendingReset: Bool = false
    private var pending8DPhase: Double? = nil

    // Audio-thread-owned DSP state (ONLY mutated on audio thread or in offline render!)
    private var appliedParams = AudioDSPParameters()
    private var hasConfiguredOnce = false
    private var configuredSampleRate: Double = 44_100
    private var eqL: [BiquadFilter] = Array(repeating: BiquadFilter(), count: 10)
    private var eqR: [BiquadFilter] = Array(repeating: BiquadFilter(), count: 10)
    private var eqActiveMask: UInt16 = 0
    private var subsonicHpfL = BiquadFilter()
    private var subsonicHpfR = BiquadFilter()
    private var bassShelfL = BiquadFilter()
    private var bassShelfR = BiquadFilter()
    private var bassPunchL = BiquadFilter()
    private var bassPunchR = BiquadFilter()

    private var vibeFilter1L = BiquadFilter()
    private var vibeFilter1R = BiquadFilter()
    private var vibeFilter2L = BiquadFilter()
    private var vibeFilter2R = BiquadFilter()
    private var vibeFilter3L = BiquadFilter()
    private var vibeFilter3R = BiquadFilter()

    private var spokenFilter1L = BiquadFilter()
    private var spokenFilter1R = BiquadFilter()
    private var spokenFilter2L = BiquadFilter()
    private var spokenFilter2R = BiquadFilter()
    private var spokenFilter3L = BiquadFilter()
    private var spokenFilter3R = BiquadFilter()
    private var voiceSidechainBP = BiquadFilter()
    private var speechEnv: Float = 0
    private var noiseFloorEnv: Float = 0.0025
    private var voiceBoostGain: Float = 1.0

    private let hallReverb = StereoHallReverb(sampleRate: 44_100)
    private let spatial8D = Binaural8DProcessor()
    private let beatSynth = ProceduralBeatSynth()
    private let vocalRemover = SpectralVocalRemover()
    private let limiter = LookaheadStereoLimiter()
    private var vibePhase: Double = 0
    private var autoPreampTarget: Float = 1.0
    private var smoothedPreamp: Float = 1.0
    private var smoothedGain: Float = 1.0
    private var smoothedReverb: Float = 0.0
    private var smoothedAmbient: Float = 0.0
    private var smoothedWidth: Float = 1.0
    private var smootherInitialized: Bool = false
    private var lastMonoDetected: Bool = false

    // Live 16-bar visual spectrum levels (legacy compatible) + real 32-band vDSP FFT + 64-sample stereo waveform & VU
    private let meterCount = 16
    private let meterBars: UnsafeMutablePointer<Float>
    private let localMeterScratch: UnsafeMutablePointer<Float>
    private let fftSize = 512
    private let fftHalf = 256
    private let fftLog2n: vDSP_Length = 9
    private let fftSetup: FFTSetup?
    private let fftWindow: UnsafeMutablePointer<Float>
    private let fftRing: UnsafeMutablePointer<Float>
    private var fftWriteCursor: Int = 0
    private var fftSamplesSinceHop: Int = 0
    private let fftTempWindowed: UnsafeMutablePointer<Float>
    private let fftReal: UnsafeMutablePointer<Float>
    private let fftImag: UnsafeMutablePointer<Float>
    private let fftMagnitudes: UnsafeMutablePointer<Float>
    private let fftBandCount = 32
    private let fftBands: UnsafeMutablePointer<Float>
    private let localFFTBandScratch: UnsafeMutablePointer<Float>
    private let waveformCount = 64
    private let waveformLeft: UnsafeMutablePointer<Float>
    private let waveformRight: UnsafeMutablePointer<Float>
    private let localWaveL: UnsafeMutablePointer<Float>
    private let localWaveR: UnsafeMutablePointer<Float>
    private var vuLeft: Float = 0.0
    private var vuRight: Float = 0.0
    private var localVULeft: Float = 0.0
    private var localVURight: Float = 0.0
    private var lastMeterUpdateHostTime: CFAbsoluteTime = 0

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock())
        meterBars = .allocate(capacity: meterCount)
        meterBars.initialize(repeating: 0.08, count: meterCount)
        localMeterScratch = .allocate(capacity: meterCount)
        localMeterScratch.initialize(repeating: 0.08, count: meterCount)

        fftSetup = vDSP_create_fftsetup(fftLog2n, FFTRadix(kFFTRadix2))
        fftWindow = .allocate(capacity: fftSize)
        vDSP_hann_window(fftWindow, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        fftRing = .allocate(capacity: fftSize)
        fftRing.initialize(repeating: 0, count: fftSize)
        fftTempWindowed = .allocate(capacity: fftSize)
        fftTempWindowed.initialize(repeating: 0, count: fftSize)
        fftReal = .allocate(capacity: fftHalf)
        fftReal.initialize(repeating: 0, count: fftHalf)
        fftImag = .allocate(capacity: fftHalf)
        fftImag.initialize(repeating: 0, count: fftHalf)
        fftMagnitudes = .allocate(capacity: fftHalf)
        fftMagnitudes.initialize(repeating: 0, count: fftHalf)

        fftBands = .allocate(capacity: fftBandCount)
        fftBands.initialize(repeating: 0.05, count: fftBandCount)
        localFFTBandScratch = .allocate(capacity: fftBandCount)
        localFFTBandScratch.initialize(repeating: 0.05, count: fftBandCount)

        waveformLeft = .allocate(capacity: waveformCount)
        waveformLeft.initialize(repeating: 0, count: waveformCount)
        waveformRight = .allocate(capacity: waveformCount)
        waveformRight.initialize(repeating: 0, count: waveformCount)
        localWaveL = .allocate(capacity: waveformCount)
        localWaveL.initialize(repeating: 0, count: waveformCount)
        localWaveR = .allocate(capacity: waveformCount)
        localWaveR.initialize(repeating: 0, count: waveformCount)
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
        lock.deallocate()
        meterBars.deallocate()
        localMeterScratch.deallocate()
        fftWindow.deallocate()
        fftRing.deallocate()
        fftTempWindowed.deallocate()
        fftReal.deallocate()
        fftImag.deallocate()
        fftMagnitudes.deallocate()
        fftBands.deallocate()
        localFFTBandScratch.deallocate()
        waveformLeft.deallocate()
        waveformRight.deallocate()
        localWaveL.deallocate()
        localWaveR.deallocate()
    }

    func updateParameters(_ newParams: AudioDSPParameters) {
        os_unfair_lock_lock(lock)
        sharedParams = newParams
        os_unfair_lock_unlock(lock)
    }

    func currentParameters() -> AudioDSPParameters {
        os_unfair_lock_lock(lock)
        let copy = sharedParams
        os_unfair_lock_unlock(lock)
        return copy
    }

    /// Computes automatic headroom preamp attenuation (in dB, <= 0) above a 6 dB audiophile knee
    /// so single effects keep full dynamic punch while heavy stacked boosts (EQ + Bass + Drill) stay distortion-free.
    static func autoHeadroomPreampDB(for p: AudioDSPParameters) -> Double {
        var maxEQBoost: Double = 0
        for i in 0..<10 {
            let g = Double(p.eqGains[i])
            if g > maxEQBoost { maxEQBoost = g }
        }
        let bassDB = Double(min(max(p.bassBoostDB, 0), 12))
        let vibeBoostDB: Double
        switch p.vibeMode {
        case .none: vibeBoostDB = 0
        case .lofi: vibeBoostDB = 1.5
        case .remix: vibeBoostDB = 4.8
        case .drill: vibeBoostDB = 6.8
        case .bassBoosted: vibeBoostDB = 5.8
        case .vinahouse: vibeBoostDB = 6.2
        case .phonk: vibeBoostDB = 6.6
        case .vocalStudio: vibeBoostDB = 3.6
        case .cinemaDolby: vibeBoostDB = 4.2
        case .vintageRadio: vibeBoostDB = 2.0
        }
        let widthDB: Double = p.stereoWidth > 1.05 ? Double(p.stereoWidth - 1.0) * 3.0 : 0
        let totalPositiveBoost = maxEQBoost + bassDB * 0.85 + vibeBoostDB * 0.85 + widthDB
        guard totalPositiveBoost > 6.0 else { return 0 }
        return -min(9.5, (totalPositiveBoost - 6.0) * 0.55)
    }

    /// Schedules a safe filter-state reset to run on the audio thread on the next render slice.
    func resetState() {
        os_unfair_lock_lock(lock)
        pendingReset = true
        os_unfair_lock_unlock(lock)
    }

    func set8DPhase(_ radians: Double) {
        os_unfair_lock_lock(lock)
        pending8DPhase = radians
        os_unfair_lock_unlock(lock)
    }

    func snapshotSpectrumBars() -> [Float] {
        var out = [Float](repeating: 0.08, count: meterCount)
        os_unfair_lock_lock(lock)
        for i in 0..<meterCount {
            out[i] = meterBars[i]
        }
        os_unfair_lock_unlock(lock)
        return out
    }

    /// Real 32-band log-spaced vDSP FFT spectrum snapshot (`0.0...1.0`) for full-screen Audio Visualizers.
    func snapshotFFTSpectrum32() -> [Float] {
        var out = [Float](repeating: 0.05, count: fftBandCount)
        os_unfair_lock_lock(lock)
        for i in 0..<fftBandCount {
            out[i] = fftBands[i]
        }
        os_unfair_lock_unlock(lock)
        return out
    }

    /// Stereo oscilloscope waveform (64 samples L/R) + stereo VU meter levels for Lissajous / Oscilloscope / VU visualizers.
    func snapshotStereoWaveformAndVU() -> (left: [Float], right: [Float], vuLeft: Float, vuRight: Float, isLiveTap: Bool) {
        var outL = [Float](repeating: 0, count: waveformCount)
        var outR = [Float](repeating: 0, count: waveformCount)
        let vl: Float
        let vr: Float
        let lastHost: CFAbsoluteTime
        os_unfair_lock_lock(lock)
        for i in 0..<waveformCount {
            outL[i] = waveformLeft[i]
            outR[i] = waveformRight[i]
        }
        vl = vuLeft
        vr = vuRight
        lastHost = lastMeterUpdateHostTime
        os_unfair_lock_unlock(lock)
        let isLive = lastHost > 0 && (CFAbsoluteTimeGetCurrent() - lastHost) < 0.28
        return (outL, outR, vl, vr, isLive)
    }

    /// Zero-allocation vocal/mid-band energy snapshot (`meterBars[3...9]`) + live tap freshness (`< 0.28s`).
    func snapshotVocalEnergy() -> (energy: Float, isLiveTap: Bool) {
        var sum: Float = 0
        let lastHost: CFAbsoluteTime
        os_unfair_lock_lock(lock)
        for i in 3...9 {
            sum += meterBars[i]
        }
        lastHost = lastMeterUpdateHostTime
        os_unfair_lock_unlock(lock)
        let avg = min(max(sum / 7.0, 0), 1)
        let isLive = lastHost > 0 && (CFAbsoluteTimeGetCurrent() - lastHost) < 0.28
        return (avg, isLive)
    }

    func snapshotMonoDetected() -> Bool {
        os_unfair_lock_lock(lock)
        let val = lastMonoDetected
        os_unfair_lock_unlock(lock)
        return val
    }

    private func resetFiltersOnAudioThread() {
        for i in 0..<10 {
            eqL[i].reset(); eqR[i].reset()
        }
        subsonicHpfL.reset(); subsonicHpfR.reset()
        bassShelfL.reset(); bassShelfR.reset()
        bassPunchL.reset(); bassPunchR.reset()
        vibeFilter1L.reset(); vibeFilter1R.reset()
        vibeFilter2L.reset(); vibeFilter2R.reset()
        vibeFilter3L.reset(); vibeFilter3R.reset()
        spokenFilter1L.reset(); spokenFilter1R.reset()
        spokenFilter2L.reset(); spokenFilter2R.reset()
        spokenFilter3L.reset(); spokenFilter3R.reset()
        voiceSidechainBP.reset()
        speechEnv = 0
        noiseFloorEnv = 0.0025
        voiceBoostGain = 1.0
        hallReverb.reset()
        spatial8D.reset()
        beatSynth.reset()
        vocalRemover.reset()
        limiter.reset()
        vibePhase = 0
        smootherInitialized = false
        hasConfiguredOnce = false
    }

    private func reconfigureFiltersIfNeeded(for p: AudioDSPParameters, sampleRate: Double) {
        let sr = min(max(8000, sampleRate), 192_000)
        let srChanged = abs(sr - configuredSampleRate) > 10
        guard !hasConfiguredOnce || p != appliedParams || srChanged else { return }
        hasConfiguredOnce = true
        appliedParams = p
        configuredSampleRate = sr

        hallReverb.ensureSampleRate(sr)
        limiter.configure(sampleRate: sr)
        subsonicHpfL.configureHighPass(sampleRate: sr, frequency: 24, q: 0.707)
        subsonicHpfR.configureHighPass(sampleRate: sr, frequency: 24, q: 0.707)
        // 220-4200Hz speech-band sidechain detector (centered at 1150Hz, Q = 0.62)
        voiceSidechainBP.configureBandPass(sampleRate: sr, frequency: 1150, q: 0.62)

        let preampDB = Self.autoHeadroomPreampDB(for: p)
        autoPreampTarget = Float(pow(10.0, preampDB / 20.0)) * min(max(p.timePitchHeadroom, 0.50), 1.0)

        let freqs = AudioEQBands.frequencies
        var mask: UInt16 = 0
        for i in 0..<10 {
            let g = Double(p.eqGains[i])
            if abs(g) > 0.05 { mask |= (1 << i) }
            let freq = Double(freqs[i])
            if i == 0 {
                eqL[i].configureLowShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.85)
                eqR[i].configureLowShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.85)
            } else if i == 9 {
                eqL[i].configureHighShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.85)
                eqR[i].configureHighShelf(sampleRate: sr, frequency: freq, gainDB: g, slope: 0.85)
            } else {
                eqL[i].configurePeaking(sampleRate: sr, frequency: freq, gainDB: g, q: 1.15)
                eqR[i].configurePeaking(sampleRate: sr, frequency: freq, gainDB: g, q: 1.15)
            }
        }
        eqActiveMask = mask

        let bassDB = Double(min(max(p.bassBoostDB, 0), 12))
        bassShelfL.configureLowShelf(sampleRate: sr, frequency: 96, gainDB: bassDB, slope: 0.84)
        bassShelfR.configureLowShelf(sampleRate: sr, frequency: 96, gainDB: bassDB, slope: 0.84)
        bassPunchL.configurePeaking(sampleRate: sr, frequency: 140, gainDB: bassDB * 0.14, q: 1.05)
        bassPunchR.configurePeaking(sampleRate: sr, frequency: 140, gainDB: bassDB * 0.14, q: 1.05)

        switch p.vibeMode {
        case .none:
            vibeFilter1L.setIdentity(); vibeFilter1R.setIdentity()
            vibeFilter2L.setIdentity(); vibeFilter2R.setIdentity()
            vibeFilter3L.setIdentity(); vibeFilter3R.setIdentity()
        case .lofi:
            vibeFilter1L.configureHighPass(sampleRate: sr, frequency: 85, q: 0.68)
            vibeFilter1R.configureHighPass(sampleRate: sr, frequency: 85, q: 0.68)
            vibeFilter2L.configureLowPass(sampleRate: sr, frequency: 5800, q: 0.65)
            vibeFilter2R.configureLowPass(sampleRate: sr, frequency: 5800, q: 0.65)
            vibeFilter3L.configurePeaking(sampleRate: sr, frequency: 520, gainDB: 1.8, q: 0.85)
            vibeFilter3R.configurePeaking(sampleRate: sr, frequency: 520, gainDB: 1.8, q: 0.85)
        case .remix:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 78, gainDB: 4.8, slope: 0.85)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 78, gainDB: 4.8, slope: 0.85)
            vibeFilter2L.configureHighShelf(sampleRate: sr, frequency: 10500, gainDB: 3.0, slope: 0.82)
            vibeFilter2R.configureHighShelf(sampleRate: sr, frequency: 10500, gainDB: 3.0, slope: 0.82)
            vibeFilter3L.configurePeaking(sampleRate: sr, frequency: 2400, gainDB: 1.4, q: 1.15)
            vibeFilter3R.configurePeaking(sampleRate: sr, frequency: 2400, gainDB: 1.4, q: 1.15)
        case .drill:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 96, gainDB: 8.2, slope: 0.88)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 96, gainDB: 8.2, slope: 0.88)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 290, gainDB: -3.0, q: 1.0)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 290, gainDB: -3.0, q: 1.0)
            vibeFilter3L.configureHighShelf(sampleRate: sr, frequency: 9500, gainDB: 3.2, slope: 0.82)
            vibeFilter3R.configureHighShelf(sampleRate: sr, frequency: 9500, gainDB: 3.2, slope: 0.82)
        case .bassBoosted:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 92, gainDB: 5.8, slope: 0.85)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 92, gainDB: 5.8, slope: 0.85)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 145, gainDB: 1.8, q: 1.05)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 145, gainDB: 1.8, q: 1.05)
            vibeFilter3L.setIdentity(); vibeFilter3R.setIdentity()
        case .vinahouse:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 88, gainDB: 6.2, slope: 0.86)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 88, gainDB: 6.2, slope: 0.86)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 420, gainDB: -2.6, q: 1.05)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 420, gainDB: -2.6, q: 1.05)
            vibeFilter3L.configureHighShelf(sampleRate: sr, frequency: 10800, gainDB: 3.4, slope: 0.82)
            vibeFilter3R.configureHighShelf(sampleRate: sr, frequency: 10800, gainDB: 3.4, slope: 0.82)
        case .phonk:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 82, gainDB: 7.4, slope: 0.88)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 82, gainDB: 7.4, slope: 0.88)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 1650, gainDB: 3.2, q: 1.20)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 1650, gainDB: 3.2, q: 1.20)
            vibeFilter3L.configureLowPass(sampleRate: sr, frequency: 8200, q: 0.70)
            vibeFilter3R.configureLowPass(sampleRate: sr, frequency: 8200, q: 0.70)
        case .vocalStudio:
            vibeFilter1L.configurePeaking(sampleRate: sr, frequency: 185, gainDB: -2.6, q: 0.95)
            vibeFilter1R.configurePeaking(sampleRate: sr, frequency: 185, gainDB: -2.6, q: 0.95)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 2900, gainDB: 3.8, q: 1.05)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 2900, gainDB: 3.8, q: 1.05)
            vibeFilter3L.configureHighShelf(sampleRate: sr, frequency: 11500, gainDB: 2.8, slope: 0.80)
            vibeFilter3R.configureHighShelf(sampleRate: sr, frequency: 11500, gainDB: 2.8, slope: 0.80)
        case .cinemaDolby:
            vibeFilter1L.configureLowShelf(sampleRate: sr, frequency: 85, gainDB: 4.0, slope: 0.84)
            vibeFilter1R.configureLowShelf(sampleRate: sr, frequency: 85, gainDB: 4.0, slope: 0.84)
            vibeFilter2L.configurePeaking(sampleRate: sr, frequency: 3400, gainDB: 2.0, q: 1.10)
            vibeFilter2R.configurePeaking(sampleRate: sr, frequency: 3400, gainDB: 2.0, q: 1.10)
            vibeFilter3L.configureHighShelf(sampleRate: sr, frequency: 12000, gainDB: 2.2, slope: 0.82)
            vibeFilter3R.configureHighShelf(sampleRate: sr, frequency: 12000, gainDB: 2.2, slope: 0.82)
        case .vintageRadio:
            vibeFilter1L.configureHighPass(sampleRate: sr, frequency: 260, q: 0.72)
            vibeFilter1R.configureHighPass(sampleRate: sr, frequency: 260, q: 0.72)
            vibeFilter2L.configureLowPass(sampleRate: sr, frequency: 3600, q: 0.72)
            vibeFilter2R.configureLowPass(sampleRate: sr, frequency: 3600, q: 0.72)
            vibeFilter3L.configurePeaking(sampleRate: sr, frequency: 1200, gainDB: 2.4, q: 0.90)
            vibeFilter3R.configurePeaking(sampleRate: sr, frequency: 1200, gainDB: 2.4, q: 0.90)
        }

        switch p.spokenPreset {
        case .off:
            spokenFilter1L.setIdentity(); spokenFilter1R.setIdentity()
            spokenFilter2L.setIdentity(); spokenFilter2R.setIdentity()
            spokenFilter3L.setIdentity(); spokenFilter3R.setIdentity()
        case .voiceClarity:
            spokenFilter1L.configureHighPass(sampleRate: sr, frequency: 95, q: 0.71)
            spokenFilter1R.configureHighPass(sampleRate: sr, frequency: 95, q: 0.71)
            spokenFilter2L.configurePeaking(sampleRate: sr, frequency: 310, gainDB: -2.2, q: 1.05)
            spokenFilter2R.configurePeaking(sampleRate: sr, frequency: 310, gainDB: -2.2, q: 1.05)
            spokenFilter3L.configurePeaking(sampleRate: sr, frequency: 2650, gainDB: 3.6, q: 1.00)
            spokenFilter3R.configurePeaking(sampleRate: sr, frequency: 2650, gainDB: 3.6, q: 1.00)
        case .warmNight:
            spokenFilter1L.configureHighPass(sampleRate: sr, frequency: 70, q: 0.68)
            spokenFilter1R.configureHighPass(sampleRate: sr, frequency: 70, q: 0.68)
            spokenFilter2L.configurePeaking(sampleRate: sr, frequency: 210, gainDB: 1.8, q: 0.90)
            spokenFilter2R.configurePeaking(sampleRate: sr, frequency: 210, gainDB: 1.8, q: 0.90)
            spokenFilter3L.configureLowPass(sampleRate: sr, frequency: 6500, q: 0.68)
            spokenFilter3R.configureLowPass(sampleRate: sr, frequency: 6500, q: 0.68)
        case .radioBroadcast:
            spokenFilter1L.configureHighPass(sampleRate: sr, frequency: 105, q: 0.72)
            spokenFilter1R.configureHighPass(sampleRate: sr, frequency: 105, q: 0.72)
            spokenFilter2L.configurePeaking(sampleRate: sr, frequency: 165, gainDB: 2.2, q: 0.95)
            spokenFilter2R.configurePeaking(sampleRate: sr, frequency: 165, gainDB: 2.2, q: 0.95)
            spokenFilter3L.configurePeaking(sampleRate: sr, frequency: 2950, gainDB: 3.2, q: 1.05)
            spokenFilter3R.configurePeaking(sampleRate: sr, frequency: 2950, gainDB: 3.2, q: 1.05)
        case .asmrWhisper:
            spokenFilter1L.configureHighPass(sampleRate: sr, frequency: 45, q: 0.70)
            spokenFilter1R.configureHighPass(sampleRate: sr, frequency: 45, q: 0.70)
            spokenFilter2L.configurePeaking(sampleRate: sr, frequency: 240, gainDB: -1.2, q: 1.0)
            spokenFilter2R.configurePeaking(sampleRate: sr, frequency: 240, gainDB: -1.2, q: 1.0)
            spokenFilter3L.configureHighShelf(sampleRate: sr, frequency: 4200, gainDB: 2.4, slope: 0.80)
            spokenFilter3R.configureHighShelf(sampleRate: sr, frequency: 4200, gainDB: 2.4, slope: 0.80)
        }
    }

    func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frameCount: Int,
        sampleRate: Double,
        isMonoInput: Bool = false
    ) {
        guard frameCount > 0 else { return }

        os_unfair_lock_lock(lock)
        let p = sharedParams
        let doReset = pendingReset
        pendingReset = false
        let newPhase = pending8DPhase
        pending8DPhase = nil
        os_unfair_lock_unlock(lock)

        if doReset { resetFiltersOnAudioThread() }
        if let newPhase { spatial8D.setPhase(newPhase) }
        reconfigureFiltersIfNeeded(for: p, sampleRate: sampleRate)

        // Run phase-coherence vocal remover BEFORE spatial/reverb/EQ so L/R phase alignment is preserved!
        if p.vocalRemovalStrength > 0.005 || isMonoInput {
            vocalRemover.processInPlace(
                left: left,
                right: right,
                frameCount: frameCount,
                sampleRate: sampleRate,
                strength: p.vocalRemovalStrength,
                preserveBass: p.vocalRemovalPreserveBass,
                isMonoInput: isMonoInput
            )
            os_unfair_lock_lock(lock)
            lastMonoDetected = isMonoInput || vocalRemover.isEffectivelyMono
            os_unfair_lock_unlock(lock)
        } else {
            vocalRemover.processInPlace(
                left: left,
                right: right,
                frameCount: frameCount,
                sampleRate: sampleRate,
                strength: 0,
                preserveBass: p.vocalRemovalPreserveBass,
                isMonoInput: false
            )
            os_unfair_lock_lock(lock)
            lastMonoDetected = false
            os_unfair_lock_unlock(lock)
        }

        let eqMask = eqActiveMask
        let useEQ = eqMask != 0
        let useBass = p.bassBoostDB > 0.05
        let useVibe = p.vibeMode != .none
        let useSpokenEQ = p.spokenPreset != .off
        let useVoiceBoost = p.smartVoiceBoost || p.spokenPreset == .radioBroadcast
        let useSubsonicGuard = useEQ || useBass || useVibe || useSpokenEQ
        let use8D = p.spatialMode == .eightD
        let targetReverb: Float = {
            var mix = p.reverbMix
            switch p.spatialMode {
            case .normal: break
            case .eightD: mix = max(mix, 0.14)
            case .concertHall: mix = max(mix, 0.42)
            case .stadiumLive: mix = max(mix, 0.54)
            case .intimateStudio: mix = max(mix, 0.18)
            }
            if p.vibeMode == .cinemaDolby {
                mix = max(mix, 0.22)
            }
            return min(mix, 0.76)
        }()
        let targetAmbient: Float = p.ambientLayer != .none ? p.ambientLevel : 0
        let targetPreamp = autoPreampTarget
        let userPreampLinear = Float(pow(10.0, Double(min(max(p.userPreampDB, -12), 12)) / 20.0))
        let userBoostLinear = min(max(p.volumeBoost, 1.0), 3.0)
        let targetAmpDrive = userPreampLinear * userBoostLinear
        let targetGain = p.outputGain
        let targetWidth: Float = {
            var w = p.stereoWidth
            if p.spokenPreset == .asmrWhisper { w = max(w, 1.18) }
            if p.vibeMode == .remix { w = max(w, 1.28) }
            else if p.vibeMode == .vinahouse { w = max(w, 1.32) }
            else if p.vibeMode == .cinemaDolby { w = max(w, 1.42) }
            else if p.vibeMode == .vintageRadio { w = min(w, 0.55) }
            if p.spatialMode == .stadiumLive { w = max(w, 1.34) }
            return w
        }()
        let sr = max(sampleRate, 8000)

        if !smootherInitialized {
            smoothedPreamp = targetPreamp
            smoothedGain = targetGain
            smoothedReverb = targetReverb
            smoothedAmbient = targetAmbient
            smoothedWidth = targetWidth
            smootherInitialized = true
        }

        let smoothAlpha = Float(min(0.08, 1.0 - exp(-1.0 / max(1.0, sr * 0.015))))
        let envAttack = Float(1.0 - exp(-1.0 / max(1.0, sr * 0.012)))
        let envRelease = Float(1.0 - exp(-1.0 / max(1.0, sr * 0.180)))
        let floorRise = Float(1.0 - exp(-1.0 / max(1.0, sr * 2.200)))
        let gainAttack = Float(1.0 - exp(-1.0 / max(1.0, sr * 0.035)))
        let gainRelease = Float(1.0 - exp(-1.0 / max(1.0, sr * 0.240)))
        let maxBoostGain: Float = p.spokenPreset == .radioBroadcast && p.smartVoiceBoost ? 2.60 : 2.35
        let ampActive = abs(targetAmpDrive - 1.0) > 0.01
        let ampBoosting = targetAmpDrive > 1.01

        var energyAcc: Float = 0
        var lowAcc: Float = 0
        var highAcc: Float = 0
        var prevSample: Float = 0

        @inline(__always)
        func applyLoudnessAmplifier(_ sample: Float, drive: Float) -> Float {
            let driven = sample * drive
            guard drive > 1.01 else { return driven }
            let mag = abs(driven)
            let knee: Float = 0.54
            let ceiling: Float = 0.94
            if mag <= knee {
                return driven
            }
            let headroom = ceiling - knee
            let shaped = knee + headroom * tanh((mag - knee) / headroom)
            return driven >= 0 ? shaped : -shaped
        }

        for i in 0..<frameCount {
            smoothedPreamp += smoothAlpha * (targetPreamp - smoothedPreamp)
            smoothedGain += smoothAlpha * (targetGain - smoothedGain)
            smoothedReverb += smoothAlpha * (targetReverb - smoothedReverb)
            smoothedAmbient += smoothAlpha * (targetAmbient - smoothedAmbient)
            smoothedWidth += smoothAlpha * (targetWidth - smoothedWidth)

            var l = left[i] * smoothedPreamp
            var r = right[i] * smoothedPreamp

            if useSubsonicGuard {
                l = subsonicHpfL.process(l)
                r = subsonicHpfR.process(r)
            }

            if useEQ {
                for b in 0..<10 where (eqMask & (1 << b)) != 0 {
                    l = eqL[b].process(l)
                    r = eqR[b].process(r)
                }
            }

            if useBass {
                l = bassPunchL.process(bassShelfL.process(l))
                r = bassPunchR.process(bassShelfR.process(r))
            }

            if useVibe {
                l = vibeFilter3L.process(vibeFilter2L.process(vibeFilter1L.process(l)))
                r = vibeFilter3R.process(vibeFilter2R.process(vibeFilter1R.process(r)))
            }

            if useSpokenEQ {
                l = spokenFilter3L.process(spokenFilter2L.process(spokenFilter1L.process(l)))
                r = spokenFilter3R.process(spokenFilter2R.process(spokenFilter1R.process(r)))
            }

            if useVoiceBoost {
                let midSpeech = abs(voiceSidechainBP.process((l + r) * 0.5))
                if midSpeech > speechEnv {
                    speechEnv += envAttack * (midSpeech - speechEnv)
                } else {
                    speechEnv += envRelease * (midSpeech - speechEnv)
                }
                if speechEnv < noiseFloorEnv {
                    noiseFloorEnv = max(0.0008, speechEnv)
                } else {
                    noiseFloorEnv = min(0.024, noiseFloorEnv + floorRise * (speechEnv - noiseFloorEnv))
                }
                let gateOpen = speechEnv > max(0.0036, noiseFloorEnv * 2.45)
                let desiredBoost: Float
                if gateOpen {
                    let targetLevel: Float = 0.175
                    if speechEnv < targetLevel {
                        desiredBoost = min(maxBoostGain, max(1.0, pow(targetLevel / max(speechEnv, 0.004), 0.52)))
                    } else {
                        desiredBoost = 1.0
                    }
                } else {
                    // Noise-floor gate closed during pauses -> relax smoothly to unity so background hiss NEVER pumps up!
                    desiredBoost = 1.0
                }
                if desiredBoost > voiceBoostGain {
                    voiceBoostGain += gainAttack * (desiredBoost - voiceBoostGain)
                } else {
                    voiceBoostGain += gainRelease * (desiredBoost - voiceBoostGain)
                }
                l *= voiceBoostGain
                r *= voiceBoostGain
            } else if abs(voiceBoostGain - 1.0) > 0.002 {
                voiceBoostGain += gainRelease * (1.0 - voiceBoostGain)
                l *= voiceBoostGain
                r *= voiceBoostGain
            }

            if abs(smoothedWidth - 1.0) > 0.01 {
                let m = (l + r) * 0.5
                let s = (l - r) * 0.5 * smoothedWidth
                l = m + s
                r = m - s
            }

            if use8D {
                spatial8D.process(left: &l, right: &r, sampleRate: sr)
            }

            if smoothedReverb > 0.005 {
                let fb: Float = {
                    switch p.spatialMode {
                    case .stadiumLive: return 0.87
                    case .concertHall: return 0.84
                    case .intimateStudio: return 0.70
                    default: return 0.80
                    }
                }()
                let damp: Float = p.spatialMode == .intimateStudio ? 0.50 : 0.38
                hallReverb.process(left: &l, right: &r, wetMix: smoothedReverb, roomFeedback: fb, damping: damp)
            }

            if smoothedAmbient > 0.005 && p.ambientLayer != .none {
                let (aL, aR) = beatSynth.sample(layer: p.ambientLayer, sampleRate: sr)
                l += aL * smoothedAmbient * 0.55
                r += aR * smoothedAmbient * 0.55
            }

            if ampActive {
                l = applyLoudnessAmplifier(l, drive: targetAmpDrive)
                r = applyLoudnessAmplifier(r, drive: targetAmpDrive)
            }

            l *= smoothedGain
            r *= smoothedGain

            if ampBoosting {
                // Keep output safely below digital 0 dBFS without the 140ms peak limiter pulling loudness back down!
                l = max(-0.985, min(0.985, l))
                r = max(-0.985, min(0.985, r))
            } else {
                limiter.process(left: &l, right: &r)
            }

            left[i] = l
            right[i] = r

            vibePhase += 1.0 / sr
            if vibePhase >= 1000.0 { vibePhase -= 1000.0 }

            let mono = (l + r) * 0.5
            energyAcc += mono * mono
            let diff = mono - prevSample
            highAcc += diff * diff
            lowAcc += (mono + prevSample) * (mono + prevSample) * 0.25
            prevSample = mono

            fftRing[fftWriteCursor] = mono
            fftWriteCursor += 1
            if fftWriteCursor >= fftSize { fftWriteCursor = 0 }
            fftSamplesSinceHop += 1
        }

        // Capture downsampled 64-point stereo oscilloscope + stereo VU RMS
        var sumSqL: Float = 0
        var sumSqR: Float = 0
        let waveStep = max(1, frameCount / waveformCount)
        for w in 0..<waveformCount {
            let idx = min(w * waveStep, frameCount - 1)
            let sl = left[idx]
            let srVal = right[idx]
            localWaveL[w] = sl
            localWaveR[w] = srVal
            sumSqL += sl * sl
            sumSqR += srVal * srVal
        }
        let targetVUL = min(1.0, sqrt(sumSqL / Float(waveformCount)) * 2.3)
        let targetVUR = min(1.0, sqrt(sumSqR / Float(waveformCount)) * 2.3)
        localVULeft = targetVUL > localVULeft ? (localVULeft * 0.35 + targetVUL * 0.65) : (localVULeft * 0.82 + targetVUL * 0.18)
        localVURight = targetVUR > localVURight ? (localVURight * 0.35 + targetVUR * 0.65) : (localVURight * 0.82 + targetVUR * 0.18)

        // Real 512-pt vDSP FFT -> 32 log-spaced bands (zero heap allocations on render thread)
        if let setup = fftSetup, fftSamplesSinceHop >= 256 {
            fftSamplesSinceHop = 0
            let start = fftWriteCursor
            for i in 0..<fftSize {
                let idx = (start + i) & (fftSize - 1)
                fftTempWindowed[i] = fftRing[idx] * fftWindow[i]
            }
            var split = DSPSplitComplex(realp: fftReal, imagp: fftImag)
            fftTempWindowed.withMemoryRebound(to: DSPComplex.self, capacity: fftHalf) { complexPtr in
                vDSP_ctoz(complexPtr, 2, &split, 1, vDSP_Length(fftHalf))
            }
            vDSP_fft_zrip(setup, &split, 1, fftLog2n, FFTDirection(FFT_FORWARD))
            vDSP_zvabs(&split, 1, fftMagnitudes, 1, vDSP_Length(fftHalf))

            let scale: Float = 1.0 / Float(fftSize)
            let maxBin = Float(fftHalf - 1)
            let logRatio = log2f(maxBin / 1.0)
            for b in 0..<fftBandCount {
                let f0 = Float(b) / Float(fftBandCount)
                let f1 = Float(b + 1) / Float(fftBandCount)
                let binStart = max(1, min(fftHalf - 1, Int(powf(2.0, f0 * logRatio))))
                let binEnd = max(binStart + 1, min(fftHalf, Int(powf(2.0, f1 * logRatio)) + 1))
                var peakMag: Float = 0
                for k in binStart..<binEnd {
                    let m = fftMagnitudes[k] * scale
                    if m > peakMag { peakMag = m }
                }
                // Log dB compression (-58 dB ... -4 dB -> 0.04 ... 1.0) + gentle treble tilt
                let db = 20.0 * log10f(max(peakMag, 1e-6))
                let tilt = Float(b) * 0.25
                let norm = min(1.0, max(0.04, (db + 58.0 + tilt) / 54.0))
                let prev = localFFTBandScratch[b]
                let alpha: Float = norm > prev ? 0.55 : 0.22
                localFFTBandScratch[b] = prev * (1.0 - alpha) + norm * alpha
            }
            for b in 0..<meterCount {
                localMeterScratch[b] = (localFFTBandScratch[b * 2] + localFFTBandScratch[b * 2 + 1]) * 0.5
            }
        } else {
            let invN = 1.0 / Float(max(1, frameCount))
            let rms = min(1.0, sqrt(energyAcc * invN) * 2.6)
            let low = min(1.0, sqrt(lowAcc * invN) * 2.4)
            let high = min(1.0, sqrt(highAcc * invN) * 3.8)
            for b in 0..<meterCount {
                let frac = Float(b) / Float(meterCount - 1)
                let shape = (1.0 - frac) * low + frac * high
                let target = min(1.0, max(0.06, shape * 0.65 + rms * 0.35))
                localMeterScratch[b] = localMeterScratch[b] * 0.80 + target * 0.20
            }
        }

        let nowHost = CFAbsoluteTimeGetCurrent()
        os_unfair_lock_lock(lock)
        for b in 0..<meterCount {
            meterBars[b] = localMeterScratch[b]
        }
        for b in 0..<fftBandCount {
            fftBands[b] = localFFTBandScratch[b]
        }
        for w in 0..<waveformCount {
            waveformLeft[w] = localWaveL[w]
            waveformRight[w] = localWaveR[w]
        }
        vuLeft = localVULeft
        vuRight = localVURight
        lastMeterUpdateHostTime = nowHost
        os_unfair_lock_unlock(lock)
    }

    /// Processes an AudioBufferList using caller-owned scratch buffers (per-tap isolation + strict byte-size bounds check).
    func processAudioBufferList(
        _ bufferList: UnsafeMutablePointer<AudioBufferList>,
        frameCount: Int,
        sampleRate: Double,
        isInterleaved: Bool,
        channels: Int,
        scratchL: UnsafeMutablePointer<Float>,
        scratchR: UnsafeMutablePointer<Float>,
        scratchCap: Int
    ) {
        guard frameCount > 0 else { return }
        let abl = UnsafeMutableAudioBufferListPointer(bufferList)
        guard !abl.isEmpty else { return }

        if !isInterleaved && abl.count >= 2,
           let lRaw = abl[0].mData, let rRaw = abl[1].mData {
            let maxL = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
            let maxR = Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size
            let safeCount = min(frameCount, min(maxL, maxR))
            guard safeCount > 0 else { return }
            let lPtr = lRaw.assumingMemoryBound(to: Float.self)
            let rPtr = rRaw.assumingMemoryBound(to: Float.self)
            processStereo(left: lPtr, right: rPtr, frameCount: safeCount, sampleRate: sampleRate)
            return
        }

        if isInterleaved && channels >= 2, let raw = abl[0].mData {
            let maxFrames = Int(abl[0].mDataByteSize) / (MemoryLayout<Float>.size * channels)
            let safeCount = min(frameCount, maxFrames)
            guard safeCount > 0 else { return }
            let interleaved = raw.assumingMemoryBound(to: Float.self)
            var offset = 0
            while offset < safeCount {
                let chunk = min(scratchCap, safeCount - offset)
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

        if let raw = abl[0].mData {
            let maxFrames = Int(abl[0].mDataByteSize) / MemoryLayout<Float>.size
            let safeCount = min(frameCount, maxFrames)
            guard safeCount > 0 else { return }
            let mono = raw.assumingMemoryBound(to: Float.self)
            var offset = 0
            while offset < safeCount {
                let chunk = min(scratchCap, safeCount - offset)
                for i in 0..<chunk {
                    let s = mono[offset + i]
                    scratchL[i] = s
                    scratchR[i] = s
                }
                processStereo(left: scratchL, right: scratchR, frameCount: chunk, sampleRate: sampleRate, isMonoInput: true)
                for i in 0..<chunk {
                    mono[offset + i] = (scratchL[i] + scratchR[i]) * 0.5
                }
                offset += chunk
            }
        }
    }
}

// MARK: - Verified Real-Time MTAudioProcessingTap Bridge for AVPlayer Streaming

enum StreamingAudioTapBridge {
    /// Observable handle verifying whether CoreAudio ACTUALLY executed our tap callback on live Float32 PCM!
    final class TapHandle: @unchecked Sendable {
        private let lock: UnsafeMutablePointer<os_unfair_lock>
        private var processedCount: Int64 = 0

        init() {
            lock = .allocate(capacity: 1)
            lock.initialize(to: os_unfair_lock())
        }

        deinit { lock.deallocate() }

        func recordProcessed(_ frames: Int) {
            os_unfair_lock_lock(lock)
            processedCount &+= Int64(frames)
            os_unfair_lock_unlock(lock)
        }

        var hasProcessedAudio: Bool {
            os_unfair_lock_lock(lock)
            let ok = processedCount > 0
            os_unfair_lock_unlock(lock)
            return ok
        }
    }

    private final class TapBox {
        let processor: MeineAudioDSPProcessor
        let handle: TapHandle
        let scratchCap = 4096
        let scratchL: UnsafeMutablePointer<Float>
        let scratchR: UnsafeMutablePointer<Float>
        var sampleRate: Double = 44_100
        var isFloat32: Bool = false
        var isInterleaved: Bool = false
        var channels: Int = 2
        var isPrepared: Bool = false

        init(processor: MeineAudioDSPProcessor, handle: TapHandle) {
            self.processor = processor
            self.handle = handle
            self.scratchL = .allocate(capacity: scratchCap)
            self.scratchR = .allocate(capacity: scratchCap)
            self.scratchL.initialize(repeating: 0, count: scratchCap)
            self.scratchR.initialize(repeating: 0, count: scratchCap)
        }

        deinit {
            scratchL.deallocate()
            scratchR.deallocate()
        }
    }

    static func prepareAudioMix(for asset: AVURLAsset, processor: MeineAudioDSPProcessor) async -> (mix: AVMutableAudioMix, handle: TapHandle)? {
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first else {
            return nil
        }
        return makeAudioMix(for: audioTrack, processor: processor)
    }

    private static func makeAudioMix(for track: AVAssetTrack, processor: MeineAudioDSPProcessor) -> (mix: AVMutableAudioMix, handle: TapHandle)? {
        let handle = TapHandle()
        let box = TapBox(processor: processor, handle: handle)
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
                box.handle.recordProcessed(Int(framesRead))
                box.processor.processAudioBufferList(
                    bufferListInOut,
                    frameCount: Int(framesRead),
                    sampleRate: box.sampleRate,
                    isInterleaved: box.isInterleaved,
                    channels: box.channels,
                    scratchL: box.scratchL,
                    scratchR: box.scratchR,
                    scratchCap: box.scratchCap
                )
            }
        )

        var tapOut: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tapOut
        )
        guard status == noErr, let tap = tapOut else {
            Unmanaged<TapBox>.fromOpaque(clientInfo).release()
            return nil
        }

        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return (mix, handle)
    }
}

// MARK: - Zero-Dispatch Dual-Deck Ring-Buffer Core (Instant Crossfader + Seamless Deck B Loop + A-B Trim!)

final class AudioRingBufferCore: @unchecked Sendable {
    let sampleRate: Double
    private(set) var fileSampleRate: Double
    private(set) var totalFrames: AVAudioFramePosition
    private(set) var duration: Double
    let processor: MeineAudioDSPProcessor

    private let lock: UnsafeMutablePointer<os_unfair_lock>
    private let ringCap: Int
    // Separate Deck A & Deck B stereo ring buffers so DJ crossfader mixes at RENDER TIME with 0ms latency!
    private var ringAL: UnsafeMutablePointer<Float>
    private var ringAR: UnsafeMutablePointer<Float>
    private let ringFrameStep: UnsafeMutablePointer<Int32>
    private var ringAHasVariableStep: Bool = false
    private var ringBL: UnsafeMutablePointer<Float>
    private var ringBR: UnsafeMutablePointer<Float>
    private var readPosA: Int = 0
    private var writePosA: Int = 0
    private var availA: Int = 0
    private var readPosB: Int = 0
    private var writePosB: Int = 0
    private var availB: Int = 0

    private var isPlayingFlag: Bool = false
    private var eofDecodedA: Bool = false
    private var eofDecodedB: Bool = false
    private var didFinishFlag: Bool = false
    private var currentPlayedFrame: AVAudioFramePosition = 0
    private var seekGeneration: UInt64 = 0
    private var pendingSeekSeconds: Double? = nil
    private var closed: Bool = false
    private var trimSilenceEnabled: Bool = false
    private var silentHoldFrames: Int = 0

    // Optional A–B trim loop bounds (expressed in processingFormat frames)
    private var loopStartFrame: AVAudioFramePosition = 0
    private var loopEndFrame: AVAudioFramePosition = 0
    private var loopEnabled: Bool = false

    // Deck A/B render-time gains + Deck B pending swap command (handled on persistent decode thread)
    private var deckAGain: Float = 1.0
    private var deckBGain: Float = 0.0
    private var hasDeckB: Bool = false
    private var deckBReady: Bool = false
    private var deckBLoopEnabled: Bool = true
    private var pendingDeckBChange: Bool = false
    private var pendingDeckBURL: URL? = nil
    private var pendingDeckBOffsetSec: Double = 0
    private var deckBOffsetSec: Double = 0
    private var deckBFileSampleRate: Double = 44_100
    private var deckBProcSampleRate: Double = 44_100
    private var deckBDuration: Double = 0
    private var deckBFileLength: AVAudioFramePosition = 0
    private var pendingPromoteDeckBFile: Bool = false

    // DJ Automix S-curve equal-power crossfade + two-sided 160 Hz bass-swap state
    private var automixActive: Bool = false
    private var automixHoldDeckB: Bool = false
    private var automixElapsedFrames: Int64 = 0
    private var automixPostMixFramesB: Int64 = 0
    private var automixTotalFrames: Int64 = 1
    private var automixProgressP: Double = 0
    private var automixCompletedFlag: Bool = false
    private var automixGainA: Float = 1.0
    private var automixGainB: Float = 1.0
    private var automixOutHpfL: Float = 0
    private var automixOutHpfR: Float = 0
    private var automixInHpfL: Float = 0
    private var automixInHpfR: Float = 0

    // Persistent decode thread woken via wait-free DispatchSemaphore.signal() (ZERO GCD dispatch on audio thread!)
    private let wakeSemaphore = DispatchSemaphore(value: 0)
    private var fileA: AVAudioFile
    private var fileB: AVAudioFile?
    private var deckBScratch: AVAudioPCMBuffer?
    private var deckBCarryL: Float = 0
    private var deckBCarryR: Float = 0
    private var deckBHasCarry: Bool = false
    private var deckBFracCursor: Double = 0
    private var deckBValidFrames: Int = 0
    // Decode-worker-only remainder from deckBScratch preserved across Deck B -> Deck A promotion (zero dropped frames)
    private var promotedCarrySample: (Float, Float)? = nil
    private var promotedCarryBuffer: AVAudioPCMBuffer? = nil
    private var promotedCarryOffset: Int = 0
    private var promotedCarryEnd: Int = 0

    /// Pure S-curve equal-power crossfade + two-sided 160 Hz bass-swap curve for DJ Automix (`progress` in `0...1`).
    /// `bassA`/`bassB` represent full-bass retention (`1.0` = full bass, `0.0` = low end rolled off at 160 Hz).
    @inline(__always)
    static func automixCurve(progress: Double) -> (fadeA: Float, fadeB: Float, bassA: Float, bassB: Float) {
        let p = min(max(progress, 0.0), 1.0)
        let s = 0.5 - 0.5 * cos(Double.pi * p)
        let angle = s * Double.pi * 0.5
        let fadeA = Float(cos(angle))
        let fadeB = Float(sin(angle))

        let bassA: Float
        if p <= 0.40 {
            bassA = 1.0
        } else if p >= 0.55 {
            bassA = 0.0
        } else {
            bassA = Float(1.0 - (p - 0.40) / 0.15)
        }

        let bassB: Float
        if p <= 0.45 {
            bassB = 0.0
        } else if p >= 0.60 {
            bassB = 1.0
        } else {
            bassB = Float((p - 0.45) / 0.15)
        }
        return (fadeA, fadeB, bassA, bassB)
    }

    init(url: URL, processor: MeineAudioDSPProcessor, exactDuration: Double? = nil, trimSilence: Bool = false) throws {
        let f = try AVAudioFile(forReading: url)
        guard f.length > 0 else {
            throw NSError(domain: "MeineAudio", code: -1, userInfo: [NSLocalizedDescriptionKey: "Tệp âm thanh trống"])
        }
        self.fileA = f
        self.trimSilenceEnabled = trimSilence
        let procSR = max(8000, f.processingFormat.sampleRate)
        let rawFileSR = f.fileFormat.sampleRate > 0 ? max(8000, f.fileFormat.sampleRate) : procSR
        self.sampleRate = procSR
        self.fileSampleRate = rawFileSR
        let fileEstimatedDuration = Double(f.length) / rawFileSR
        if let exactDuration, exactDuration.isFinite, exactDuration > 0.5 {
            self.duration = exactDuration
        } else {
            self.duration = max(0.1, fileEstimatedDuration)
        }
        self.totalFrames = max(1, AVAudioFramePosition((self.duration * procSR).rounded()))
        self.processor = processor

        // 6.0s ring buffer guarantees >2.0s wall-clock cushion even at 3.0x AVAudioUnitTimePitch playback!
        self.ringCap = max(131_072, Int(self.sampleRate * 6.0))
        self.ringAL = .allocate(capacity: ringCap)
        self.ringAR = .allocate(capacity: ringCap)
        self.ringFrameStep = .allocate(capacity: ringCap)
        self.ringBL = .allocate(capacity: ringCap)
        self.ringBR = .allocate(capacity: ringCap)
        self.ringAL.initialize(repeating: 0, count: ringCap)
        self.ringAR.initialize(repeating: 0, count: ringCap)
        self.ringFrameStep.initialize(repeating: 1, count: ringCap)
        self.ringBL.initialize(repeating: 0, count: ringCap)
        self.ringBR.initialize(repeating: 0, count: ringCap)

        self.lock = .allocate(capacity: 1)
        self.lock.initialize(to: os_unfair_lock())
    }

    deinit {
        ringAL.deallocate()
        ringAR.deallocate()
        ringFrameStep.deallocate()
        ringBL.deallocate()
        ringBR.deallocate()
        lock.deallocate()
    }

    func setTrimSilence(_ enabled: Bool) {
        os_unfair_lock_lock(lock)
        trimSilenceEnabled = enabled
        if !enabled { silentHoldFrames = 0 }
        os_unfair_lock_unlock(lock)
    }

    func hasBufferedFrames(_ minFrames: Int = 1024) -> Bool {
        os_unfair_lock_lock(lock)
        let ready = availA >= minFrames || eofDecodedA
        os_unfair_lock_unlock(lock)
        return ready
    }

    private func fileFramePosition(forSeconds seconds: Double) -> AVAudioFramePosition {
        os_unfair_lock_lock(lock)
        let dur = duration
        let fSR = fileSampleRate
        os_unfair_lock_unlock(lock)
        let clamped = min(max(0, seconds), max(dur - 0.02, 0))
        let maxFileFrame = max(0, fileA.length - 1)
        let fileDur = Double(fileA.length) / max(8000, fSR)
        // If AVAudioFile.length matches real duration closely, map directly via fileSampleRate;
        // on VBR MP3 where fileA.length diverges from AVURLAsset duration, map proportionally so seeks hit the right section!
        if abs(fileDur - dur) > 1.5 && dur > 1.0 {
            let ratio = clamped / dur
            return min(max(0, AVAudioFramePosition((ratio * Double(fileA.length)).rounded())), maxFileFrame)
        }
        return min(max(0, AVAudioFramePosition((clamped * max(8000, fSR)).rounded())), maxFileFrame)
    }

    /// Prefills initial ~0.5s synchronously (call OFF MainActor) and launches the persistent decode loop.
    func startDecodeWorker(initialSeconds: Double) {
        os_unfair_lock_lock(lock)
        let dur = duration
        let tf = totalFrames
        let clamped = min(max(0, initialSeconds), max(dur - 0.02, 0))
        let startProcFrame = min(max(0, AVAudioFramePosition((clamped * sampleRate).rounded())), max(0, tf - 1))
        readPosA = 0; writePosA = 0; availA = 0
        readPosB = 0; writePosB = 0; availB = 0
        eofDecodedA = false
        eofDecodedB = false
        didFinishFlag = false
        currentPlayedFrame = startProcFrame
        os_unfair_lock_unlock(lock)

        fileA.framePosition = fileFramePosition(forSeconds: clamped)
        let chunkFrames: AVAudioFrameCount = 4096
        if let pcmA = AVAudioPCMBuffer(pcmFormat: fileA.processingFormat, frameCapacity: chunkFrames) {
            fillDeckA(using: pcmA, maxFrames: Int(sampleRate * 0.5))
        }

        // Launch ONE persistent background decode loop woken via wait-free semaphore signals
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.runDecodeLoop()
        }
        wakeSemaphore.signal()
    }

    func setPlaying(_ flag: Bool) {
        os_unfair_lock_lock(lock)
        isPlayingFlag = flag
        os_unfair_lock_unlock(lock)
        if flag { wakeSemaphore.signal() }
    }

    func close() {
        os_unfair_lock_lock(lock)
        closed = true
        isPlayingFlag = false
        os_unfair_lock_unlock(lock)
        wakeSemaphore.signal()
    }

    private func resetAutomixStateLocked(clearDeckB: Bool) {
        automixActive = false
        automixHoldDeckB = false
        automixCompletedFlag = false
        automixElapsedFrames = 0
        automixPostMixFramesB = 0
        automixProgressP = 0
        automixGainA = 1.0
        automixGainB = 1.0
        automixOutHpfL = 0
        automixOutHpfR = 0
        automixInHpfL = 0
        automixInHpfR = 0
        if clearDeckB {
            deckAGain = 1.0
            deckBGain = 0.0
            hasDeckB = false
            deckBReady = false
            deckBFileLength = 0
            deckBLoopEnabled = true
            deckBOffsetSec = 0
            eofDecodedB = false
            pendingDeckBURL = nil
            pendingDeckBChange = true
            readPosB = 0; writePosB = 0; availB = 0
        }
    }

    func seek(to seconds: Double) {
        let clamped = min(max(0, seconds), max(effectiveDuration() - 0.02, 0))
        let targetProcFrame = max(0, AVAudioFramePosition((clamped * sampleRate).rounded()))
        os_unfair_lock_lock(lock)
        seekGeneration &+= 1
        pendingSeekSeconds = clamped
        readPosA = 0; writePosA = 0; availA = 0
        eofDecodedA = false
        didFinishFlag = false
        if automixActive || automixHoldDeckB {
            resetAutomixStateLocked(clearDeckB: true)
        }
        currentPlayedFrame = targetProcFrame
        os_unfair_lock_unlock(lock)
        wakeSemaphore.signal()
    }

    func setLoopRegion(start: Double, end: Double, enabled: Bool) {
        os_unfair_lock_lock(lock)
        let tf = totalFrames
        let sFrame = min(max(0, AVAudioFramePosition(start * sampleRate)), max(0, tf - 1))
        let eFrame = min(max(sFrame + 1024, AVAudioFramePosition(end * sampleRate)), tf)
        loopStartFrame = sFrame
        loopEndFrame = eFrame
        loopEnabled = enabled
        os_unfair_lock_unlock(lock)
    }

    func configureDeckB(url: URL?, gainA: Float, gainB: Float, offsetSeconds: Double) {
        os_unfair_lock_lock(lock)
        resetAutomixStateLocked(clearDeckB: false)
        deckAGain = min(max(gainA, 0), 1.5)
        deckBGain = min(max(gainB, 0), 1.5)
        deckBLoopEnabled = true
        pendingDeckBURL = url
        pendingDeckBOffsetSec = max(0, offsetSeconds)
        deckBOffsetSec = max(0, offsetSeconds)
        pendingDeckBChange = true
        hasDeckB = (url != nil)
        deckBReady = false
        deckBFileLength = 0
        eofDecodedB = false
        readPosB = 0; writePosB = 0; availB = 0
        os_unfair_lock_unlock(lock)
        wakeSemaphore.signal()
    }

    func updateDeckMixGains(gainA: Float, gainB: Float) {
        os_unfair_lock_lock(lock)
        deckAGain = min(max(gainA, 0), 1.5)
        deckBGain = min(max(gainB, 0), 1.5)
        os_unfair_lock_unlock(lock)
    }

    /// Starts a smooth S-curve equal-power DJ Automix crossfade + two-sided 160 Hz bass-swap into `nextURL`
    /// over `durationSeconds`. Waits for Deck B frames to buffer before advancing the mix curve.
    func beginAutomix(
        nextURL: URL,
        durationSeconds: Double,
        deckBOffsetSeconds: Double = 0,
        deckBGain: Float = 1.0,
        deckAGain: Float = 1.0
    ) {
        let totalMixFrames = max(512, Int64(max(0.04, durationSeconds) * sampleRate))
        let safeOffset = max(0, deckBOffsetSeconds)
        os_unfair_lock_lock(lock)
        pendingDeckBURL = nextURL
        pendingDeckBOffsetSec = safeOffset
        deckBOffsetSec = safeOffset
        deckBLoopEnabled = false
        pendingDeckBChange = true
        hasDeckB = true
        deckBReady = false
        deckBFileLength = 0
        eofDecodedB = false
        readPosB = 0; writePosB = 0; availB = 0
        automixActive = true
        automixHoldDeckB = false
        automixElapsedFrames = 0
        automixPostMixFramesB = 0
        automixTotalFrames = totalMixFrames
        automixProgressP = 0
        automixCompletedFlag = false
        automixGainA = min(max(deckAGain, 0.25), 2.5)
        automixGainB = min(max(deckBGain, 0.25), 2.5)
        automixOutHpfL = 0
        automixOutHpfR = 0
        automixInHpfL = 0
        automixInHpfR = 0
        os_unfair_lock_unlock(lock)
        wakeSemaphore.signal()
    }

    func cancelAutomix() {
        os_unfair_lock_lock(lock)
        if automixActive || automixHoldDeckB || automixCompletedFlag {
            resetAutomixStateLocked(clearDeckB: true)
        }
        os_unfair_lock_unlock(lock)
        wakeSemaphore.signal()
    }

    func hasActiveAutomix() -> Bool {
        os_unfair_lock_lock(lock)
        let active = (automixActive || automixHoldDeckB) && hasDeckB
        os_unfair_lock_unlock(lock)
        return active
    }

    func automixProgress() -> Double? {
        os_unfair_lock_lock(lock)
        let active = automixActive || automixHoldDeckB
        let p = automixHoldDeckB ? 1.0 : min(1.0, automixProgressP)
        os_unfair_lock_unlock(lock)
        return active ? p : nil
    }

    /// Consumes a completed AutoMix transition. When Deck B's processing sample rate matches the engine rate,
    /// promotes Deck B into Deck A in place with zero glitch (`promoted == true`). When sample rates differ,
    /// returns `promoted == false` while holding Deck B active so audio never snaps back to Deck A before reload.
    func consumeAutomixCompleted() -> (completed: Bool, elapsedSeconds: Double, promoted: Bool) {
        os_unfair_lock_lock(lock)
        guard automixCompletedFlag else {
            os_unfair_lock_unlock(lock)
            return (false, 0, false)
        }
        let elapsed = deckBOffsetSec + Double(automixElapsedFrames + automixPostMixFramesB) / sampleRate
        let canPromote = hasDeckB
            && deckBReady
            && deckBFileLength > 0
            && !pendingDeckBChange
            && !pendingPromoteDeckBFile
            && abs(deckBProcSampleRate - sampleRate) < 1.0

        if canPromote {
            swap(&ringAL, &ringBL)
            swap(&ringAR, &ringBR)
            readPosA = readPosB
            writePosA = writePosB
            availA = availB
            readPosB = 0
            writePosB = 0
            availB = 0
            eofDecodedA = eofDecodedB
            eofDecodedB = false
            didFinishFlag = false
            if ringAHasVariableStep {
                ringFrameStep.initialize(repeating: 1, count: ringCap)
                ringAHasVariableStep = false
            }
            fileSampleRate = max(8000, deckBFileSampleRate)
            let newDur = max(0.1, deckBDuration)
            duration = newDur
            let newTotal = max(1, AVAudioFramePosition((newDur * sampleRate).rounded()))
            totalFrames = newTotal
            currentPlayedFrame = min(max(0, AVAudioFramePosition((elapsed * sampleRate).rounded())), max(0, newTotal - 1))
            deckAGain = 1.0
            deckBGain = 0.0
            resetAutomixStateLocked(clearDeckB: false)
            hasDeckB = false
            deckBReady = false
            deckBFileLength = 0
            deckBLoopEnabled = true
            deckBOffsetSec = 0
            pendingPromoteDeckBFile = true
            seekGeneration &+= 1
            os_unfair_lock_unlock(lock)
            wakeSemaphore.signal()
            return (true, elapsed, true)
        }

        // Cannot promote in place (e.g. different sample rate): keep holding Deck B until caller stops/reloads.
        automixCompletedFlag = false
        automixActive = false
        if hasDeckB && !(eofDecodedB && availB == 0) {
            automixHoldDeckB = true
        }
        os_unfair_lock_unlock(lock)
        return (true, elapsed, false)
    }

    func effectiveDuration() -> Double {
        os_unfair_lock_lock(lock)
        let f = currentPlayedFrame
        let dur = duration
        os_unfair_lock_unlock(lock)
        return max(dur, Double(f) / sampleRate)
    }

    func currentSeconds(latencyCompensationSeconds: Double = 0) -> Double {
        os_unfair_lock_lock(lock)
        let f = currentPlayedFrame
        let dur = duration
        let playingNow = isPlayingFlag
        os_unfair_lock_unlock(lock)
        let rawSec = Double(f) / sampleRate
        let compensated = playingNow ? max(0, rawSec - max(0, latencyCompensationSeconds)) : rawSec
        return min(max(dur, rawSec), compensated)
    }

    func consumeDidFinish() -> Bool {
        os_unfair_lock_lock(lock)
        let done = didFinishFlag
        if done { didFinishFlag = false }
        os_unfair_lock_unlock(lock)
        return done
    }

    // MARK: - Persistent Background Decode Worker

    private func runDecodeLoop() {
        let chunkFrames: AVAudioFrameCount = 4096
        guard var pcmA = AVAudioPCMBuffer(pcmFormat: fileA.processingFormat, frameCapacity: chunkFrames) else { return }

        while true {
            os_unfair_lock_lock(lock)
            let isClosed = closed
            let promoteDeckBFile = pendingPromoteDeckBFile
            pendingPromoteDeckBFile = false
            let seekSec = pendingSeekSeconds
            pendingSeekSeconds = nil
            let deckBChange = pendingDeckBChange
            pendingDeckBChange = false
            let nextDeckBURL = pendingDeckBURL
            let nextDeckBOffset = pendingDeckBOffsetSec
            let nextDeckBLoop = deckBLoopEnabled
            let prioritizeDeckB = deckBChange || automixActive || automixHoldDeckB
            os_unfair_lock_unlock(lock)

            if isClosed { break }

            if promoteDeckBFile {
                if let fb = fileB {
                    fileA = fb
                    fileB = nil
                    let oldFmt = pcmA.format
                    let newFmt = fb.processingFormat
                    let formatChanged = oldFmt.channelCount != newFmt.channelCount
                        || abs(oldFmt.sampleRate - newFmt.sampleRate) > 0.5
                        || oldFmt.isInterleaved != newFmt.isInterleaved
                        || oldFmt.commonFormat != newFmt.commonFormat
                    if formatChanged, let fresh = AVAudioPCMBuffer(pcmFormat: newFmt, frameCapacity: chunkFrames) {
                        pcmA = fresh
                    }
                }
                if seekSec == nil, let scratch = deckBScratch {
                    let totalWindow = (deckBHasCarry ? 1 : 0) + deckBValidFrames
                    let cursorIdx = Int(deckBFracCursor)
                    let carrySkip = deckBHasCarry ? 1 : 0
                    let startInScratch = max(0, cursorIdx - carrySkip)
                    if cursorIdx < totalWindow {
                        promotedCarrySample = (deckBHasCarry && cursorIdx == 0) ? (deckBCarryL, deckBCarryR) : nil
                        promotedCarryBuffer = startInScratch < deckBValidFrames ? scratch : nil
                        promotedCarryOffset = startInScratch
                        promotedCarryEnd = deckBValidFrames
                    } else {
                        promotedCarrySample = nil
                        promotedCarryBuffer = nil
                    }
                } else {
                    promotedCarrySample = nil
                    promotedCarryBuffer = nil
                }
                deckBScratch = nil
                deckBValidFrames = 0
                deckBFracCursor = 0
                deckBCarryL = 0
                deckBCarryR = 0
                deckBHasCarry = false
            }

            if deckBChange {
                applyDeckBChangeOnWorker(url: nextDeckBURL, offsetSeconds: nextDeckBOffset, loopEnabled: nextDeckBLoop)
            }

            if let seekSec {
                promotedCarrySample = nil
                promotedCarryBuffer = nil
                promotedCarryOffset = 0
                promotedCarryEnd = 0
                fileA.framePosition = fileFramePosition(forSeconds: seekSec)
                if let fb = fileB, fb.length > 0 {
                    let fbSR = fb.fileFormat.sampleRate > 0 ? fb.fileFormat.sampleRate : fb.processingFormat.sampleRate
                    let bStart = AVAudioFramePosition((seekSec + nextDeckBOffset) * fbSR) % fb.length
                    fb.framePosition = max(0, bStart)
                    deckBValidFrames = 0
                    deckBFracCursor = 0
                    deckBHasCarry = false
                }
            }

            if prioritizeDeckB {
                fillDeckB()
                if flushPromotedCarryIntoDeckA() {
                    fillDeckA(using: pcmA, maxFrames: nil)
                }
            } else {
                if flushPromotedCarryIntoDeckA() {
                    fillDeckA(using: pcmA, maxFrames: nil)
                }
                fillDeckB()
            }

            os_unfair_lock_lock(lock)
            let hasImmediateWork = closed || pendingSeekSeconds != nil || pendingDeckBChange || pendingPromoteDeckBFile
            let idlePaused = !hasImmediateWork && !isPlayingFlag
            os_unfair_lock_unlock(lock)

            if hasImmediateWork { continue }
            if idlePaused {
                wakeSemaphore.wait()
            } else {
                _ = wakeSemaphore.wait(timeout: .now() + .milliseconds(120))
            }
        }
    }

    private func flushPromotedCarryIntoDeckA() -> Bool {
        guard promotedCarrySample != nil || promotedCarryBuffer != nil else { return true }
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        guard !closed, pendingSeekSeconds == nil, !pendingPromoteDeckBFile else { return false }
        var freeA = ringCap - availA
        if let s = promotedCarrySample {
            guard freeA > 0 else { return false }
            ringAL[writePosA] = s.0
            ringAR[writePosA] = s.1
            ringFrameStep[writePosA] = 1
            writePosA += 1
            if writePosA >= ringCap { writePosA = 0 }
            availA += 1
            freeA -= 1
            promotedCarrySample = nil
        }
        if let buf = promotedCarryBuffer, let ch = buf.floatChannelData {
            let remaining = promotedCarryEnd - promotedCarryOffset
            if remaining <= 0 {
                promotedCarryBuffer = nil
                return true
            }
            guard freeA > 0 else { return false }
            let n = min(freeA, remaining)
            let srcL = ch[0]
            let srcR = buf.format.channelCount > 1 ? ch[1] : ch[0]
            for i in 0..<n {
                let idx = promotedCarryOffset + i
                ringAL[writePosA] = srcL[idx]
                ringAR[writePosA] = srcR[idx]
                ringFrameStep[writePosA] = 1
                writePosA += 1
                if writePosA >= ringCap { writePosA = 0 }
            }
            availA += n
            promotedCarryOffset += n
            if promotedCarryOffset >= promotedCarryEnd {
                promotedCarryBuffer = nil
            }
        }
        return promotedCarrySample == nil && promotedCarryBuffer == nil
    }

    private func applyDeckBChangeOnWorker(url: URL?, offsetSeconds: Double, loopEnabled: Bool) {
        deckBScratch = nil
        deckBValidFrames = 0
        deckBFracCursor = 0
        deckBCarryL = 0
        deckBCarryR = 0
        deckBHasCarry = false
        guard let url, let opened = try? AVAudioFile(forReading: url), opened.length > 0 else {
            fileB = nil
            os_unfair_lock_lock(lock)
            hasDeckB = false
            deckBReady = false
            deckBFileLength = 0
            eofDecodedB = false
            if automixActive || automixHoldDeckB {
                resetAutomixStateLocked(clearDeckB: false)
                deckAGain = 1.0
                deckBGain = 0.0
            }
            os_unfair_lock_unlock(lock)
            return
        }
        let fbProcSR = max(8000, opened.processingFormat.sampleRate)
        let fbSR = opened.fileFormat.sampleRate > 0 ? max(8000, opened.fileFormat.sampleRate) : fbProcSR
        let rawTarget = AVAudioFramePosition(max(0, offsetSeconds) * fbSR)
        let bStart: AVAudioFramePosition
        if loopEnabled {
            bStart = rawTarget % opened.length
        } else {
            bStart = min(max(0, rawTarget), max(0, opened.length - 1))
        }
        opened.framePosition = max(0, bStart)
        fileB = opened
        deckBScratch = AVAudioPCMBuffer(pcmFormat: opened.processingFormat, frameCapacity: 8192)
        os_unfair_lock_lock(lock)
        if !pendingDeckBChange {
            deckBFileSampleRate = fbSR
            deckBProcSampleRate = fbProcSR
            deckBDuration = max(0.1, Double(opened.length) / fbSR)
            deckBFileLength = opened.length
            eofDecodedB = false
            deckBReady = true
        }
        os_unfair_lock_unlock(lock)
    }

    private func fillDeckA(using pcm: AVAudioPCMBuffer, maxFrames: Int?) {
        let chunkFrames: AVAudioFrameCount = 4096
        var decodedTotal = 0

        while true {
            os_unfair_lock_lock(lock)
            let stopNow = closed || pendingSeekSeconds != nil || pendingPromoteDeckBFile
            let freeA = ringCap - availA
            let isLoop = loopEnabled
            let lStart = loopStartFrame
            let lEnd = loopEndFrame
            let gen = seekGeneration
            os_unfair_lock_unlock(lock)

            if stopNow || freeA < Int(chunkFrames) { return }
            if let limit = maxFrames, decodedTotal >= limit { return }

            let toRead: AVAudioFrameCount
            if isLoop {
                let loopStartFile = min(fileFramePosition(forSeconds: Double(lStart) / sampleRate), max(0, fileA.length - 1))
                let loopEndFile = max(loopStartFile + 1, min(fileFramePosition(forSeconds: Double(lEnd) / sampleRate), fileA.length))
                let remaining = loopEndFile - fileA.framePosition
                if remaining <= 0 {
                    if loopStartFile >= fileA.length - 1 { return }
                    fileA.framePosition = loopStartFile
                    continue
                }
                toRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkFrames), remaining))
            } else {
                // Decode directly until true codec EOF so underestimated VBR MP3 fileA.length NEVER truncates playback!
                toRead = chunkFrames
            }

            pcm.frameLength = 0
            do {
                try fileA.read(into: pcm, frameCount: toRead)
            } catch {
                os_unfair_lock_lock(lock)
                if seekGeneration == gen && !pendingPromoteDeckBFile { eofDecodedA = true }
                os_unfair_lock_unlock(lock)
                return
            }

            let count = Int(pcm.frameLength)
            guard count > 0, let channels = pcm.floatChannelData else {
                if isLoop {
                    let loopStartFile = fileFramePosition(forSeconds: Double(lStart) / sampleRate)
                    fileA.framePosition = min(loopStartFile, max(0, fileA.length - 1))
                    continue
                }
                os_unfair_lock_lock(lock)
                if seekGeneration == gen && !pendingPromoteDeckBFile { eofDecodedA = true }
                os_unfair_lock_unlock(lock)
                return
            }

            let srcL = channels[0]
            let srcR = pcm.format.channelCount > 1 ? channels[1] : channels[0]

            os_unfair_lock_lock(lock)
            guard !closed, seekGeneration == gen, !pendingPromoteDeckBFile else {
                os_unfair_lock_unlock(lock)
                return
            }
            let doTrim = trimSilenceEnabled && !isLoop && !automixActive && !automixHoldDeckB
            if !doTrim {
                silentHoldFrames = 0
                for i in 0..<count {
                    ringAL[writePosA] = srcL[i]
                    ringAR[writePosA] = srcR[i]
                    ringFrameStep[writePosA] = 1
                    writePosA += 1
                    if writePosA >= ringCap { writePosA = 0 }
                }
                availA += count
            } else {
                let minNaturalPause = Int(sampleRate * 0.11) // Preserve 110ms natural breathing pause
                var written = 0
                var i = 0
                while i < count {
                    let blockEnd = min(count, i + 256)
                    var peak: Float = 0
                    for k in i..<blockEnd {
                        let p = max(abs(srcL[k]), abs(srcR[k]))
                        if p > peak { peak = p }
                    }
                    let blockLen = blockEnd - i
                    if peak < 0.0085 {
                        if silentHoldFrames < minNaturalPause {
                            silentHoldFrames += blockLen
                            for k in i..<blockEnd {
                                ringAL[writePosA] = srcL[k]
                                ringAR[writePosA] = srcR[k]
                                ringFrameStep[writePosA] = 1
                                writePosA += 1
                                if writePosA >= ringCap { writePosA = 0 }
                                written += 1
                            }
                        } else {
                            // Compress deep dead-air pause 4x faster while recording exact source-frame step (4)
                            var k = i
                            while k < blockEnd {
                                let step = min(4, blockEnd - k)
                                if step != 1 { ringAHasVariableStep = true }
                                ringAL[writePosA] = srcL[k] * 0.85
                                ringAR[writePosA] = srcR[k] * 0.85
                                ringFrameStep[writePosA] = Int32(step)
                                writePosA += 1
                                if writePosA >= ringCap { writePosA = 0 }
                                written += 1
                                k += step
                            }
                        }
                    } else {
                        silentHoldFrames = 0
                        for k in i..<blockEnd {
                            ringAL[writePosA] = srcL[k]
                            ringAR[writePosA] = srcR[k]
                            ringFrameStep[writePosA] = 1
                            writePosA += 1
                            if writePosA >= ringCap { writePosA = 0 }
                            written += 1
                        }
                    }
                    i = blockEnd
                }
                availA += written
            }
            os_unfair_lock_unlock(lock)
            decodedTotal += count
        }
    }

    /// Smooth linear-interpolated Deck B decoder with 1-sample boundary carry (wraps at EOF only when `deckBLoopEnabled`).
    private func fillDeckB() {
        guard let fb = fileB, let pcmB = deckBScratch, fb.length >= 2 else { return }
        let ratio = fb.processingFormat.sampleRate / sampleRate
        let outChunk = 2048

        while true {
            os_unfair_lock_lock(lock)
            let stopNow = closed || pendingDeckBChange || pendingPromoteDeckBFile || eofDecodedB
            let freeB = ringCap - availB
            let loopB = deckBLoopEnabled && !automixActive && !automixHoldDeckB
            os_unfair_lock_unlock(lock)
            if stopNow || freeB < outChunk { return }

            var written = 0
            while written < outChunk {
                var totalWindow = (deckBHasCarry ? 1 : 0) + deckBValidFrames
                if Int(deckBFracCursor) + 1 >= totalWindow {
                    if deckBValidFrames > 0, let chPrev = pcmB.floatChannelData {
                        let lastIdx = deckBValidFrames - 1
                        deckBCarryL = chPrev[0][lastIdx]
                        deckBCarryR = (pcmB.format.channelCount > 1 ? chPrev[1] : chPrev[0])[lastIdx]
                        deckBFracCursor = max(0, deckBFracCursor - Double(max(1, totalWindow - 1)))
                        deckBHasCarry = true
                    } else {
                        deckBFracCursor = 0
                        deckBHasCarry = false
                    }

                    if fb.framePosition >= fb.length {
                        if loopB {
                            fb.framePosition = 0
                        } else {
                            os_unfair_lock_lock(lock)
                            if !pendingDeckBChange && !pendingPromoteDeckBFile {
                                eofDecodedB = true
                            }
                            os_unfair_lock_unlock(lock)
                            return
                        }
                    }
                    let remain = fb.length - fb.framePosition
                    let toRead = AVAudioFrameCount(min(AVAudioFramePosition(pcmB.frameCapacity), max(1, remain)))
                    pcmB.frameLength = 0
                    if (try? fb.read(into: pcmB, frameCount: toRead)) == nil || pcmB.frameLength == 0 {
                        if loopB {
                            fb.framePosition = 0
                            deckBValidFrames = 0
                            deckBFracCursor = 0
                            deckBHasCarry = false
                        } else {
                            deckBValidFrames = 0
                            os_unfair_lock_lock(lock)
                            if !pendingDeckBChange && !pendingPromoteDeckBFile {
                                eofDecodedB = true
                            }
                            os_unfair_lock_unlock(lock)
                        }
                        return
                    }
                    deckBValidFrames = Int(pcmB.frameLength)
                    totalWindow = (deckBHasCarry ? 1 : 0) + deckBValidFrames
                    if totalWindow < 2 {
                        continue
                    }
                    if Int(deckBFracCursor) + 1 >= totalWindow {
                        deckBFracCursor = 0
                    }
                }

                guard let chB = pcmB.floatChannelData, totalWindow >= 2 else { return }
                let bSrcL = chB[0]
                let bSrcR = pcmB.format.channelCount > 1 ? chB[1] : chB[0]
                let hasCarry = deckBHasCarry
                let carryL = deckBCarryL
                let carryR = deckBCarryR

                os_unfair_lock_lock(lock)
                guard !closed, !pendingDeckBChange, !pendingPromoteDeckBFile else {
                    os_unfair_lock_unlock(lock)
                    return
                }
                while written < outChunk && Int(deckBFracCursor) + 1 < totalWindow {
                    let i0 = Int(deckBFracCursor)
                    let i1 = i0 + 1
                    let frac = Float(deckBFracCursor - Double(i0))
                    let s0L = hasCarry ? (i0 == 0 ? carryL : bSrcL[i0 - 1]) : bSrcL[i0]
                    let s1L = hasCarry ? bSrcL[i1 - 1] : bSrcL[i1]
                    let s0R = hasCarry ? (i0 == 0 ? carryR : bSrcR[i0 - 1]) : bSrcR[i0]
                    let s1R = hasCarry ? bSrcR[i1 - 1] : bSrcR[i1]
                    ringBL[writePosB] = s0L * (1.0 - frac) + s1L * frac
                    ringBR[writePosB] = s0R * (1.0 - frac) + s1R * frac
                    writePosB += 1
                    if writePosB >= ringCap { writePosB = 0 }
                    availB += 1
                    written += 1
                    deckBFracCursor += ratio
                }
                os_unfair_lock_unlock(lock)
            }
        }
    }

    // MARK: - Real-Time CoreAudio Render Callback (Zero Allocations, Zero GCD Dispatch, Instant Crossfader!)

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

        let holdingDeckB = automixHoldDeckB && hasDeckB
        let isAutomix = !holdingDeckB && automixActive && hasDeckB
        let gA = deckAGain
        let gB = deckBGain
        let mixB = hasDeckB && (isAutomix || holdingDeckB || gB > 0.002)
        var sourceFramesConsumedA: Int64 = 0
        var needsRefillA = false
        var needsRefillB = false

        if holdingDeckB {
            // Post-mix hold: keep Deck B at full matched gain until promoted or reloaded (never snap back to Deck A).
            let gHold = automixGainB
            let toCopyB = min(frameCount, availB)
            for i in 0..<toCopyB {
                outL[i] = ringBL[readPosB] * gHold
                outR[i] = ringBR[readPosB] * gHold
                readPosB += 1
                if readPosB >= ringCap { readPosB = 0 }
            }
            availB -= toCopyB
            automixPostMixFramesB += Int64(toCopyB)
            if toCopyB < frameCount {
                (outL + toCopyB).initialize(repeating: 0, count: frameCount - toCopyB)
                (outR + toCopyB).initialize(repeating: 0, count: frameCount - toCopyB)
            }
            needsRefillB = availB < (ringCap / 2) && !eofDecodedB
            if eofDecodedB && availB == 0 && toCopyB == 0 {
                didFinishFlag = true
                isPlayingFlag = false
            }
        } else if isAutomix {
            let sr = max(8000.0, sampleRate)
            let hpfAlpha = Float(1.0 - exp(-2.0 * Double.pi * 160.0 / sr))
            let toCopyA = min(frameCount, availA)
            let gMixA = automixGainA
            let gMixB = automixGainB

            if availB < frameCount && !eofDecodedB {
                // Pre-fill guard: hold Deck A at unity (fadeA=1, fadeB=0) until Deck B has enough frames buffered.
                for i in 0..<toCopyA {
                    let aL = ringAL[readPosA] * gMixA
                    let aR = ringAR[readPosA] * gMixA
                    sourceFramesConsumedA += Int64(ringFrameStep[readPosA])
                    readPosA += 1
                    if readPosA >= ringCap { readPosA = 0 }
                    // Pre-warm outgoing 160 Hz bass-swap filter state before the curve starts.
                    automixOutHpfL += hpfAlpha * (aL - automixOutHpfL)
                    automixOutHpfR += hpfAlpha * (aR - automixOutHpfR)
                    outL[i] = aL
                    outR[i] = aR
                }
                availA -= toCopyA
                if toCopyA < frameCount {
                    (outL + toCopyA).initialize(repeating: 0, count: frameCount - toCopyA)
                    (outR + toCopyA).initialize(repeating: 0, count: frameCount - toCopyA)
                }
                needsRefillA = availA < (ringCap / 2) && !eofDecodedA
                needsRefillB = true
            } else {
                let toCopyB = min(frameCount, availB)
                var dp = 1.0 / Double(max(1, automixTotalFrames))
                if eofDecodedA {
                    let remP = max(0.0, 1.0 - automixProgressP)
                    let span = max(1, availA > 0 ? availA : toCopyB)
                    dp = max(dp, remP / Double(span))
                }
                let pStart = automixProgressP

                for i in 0..<frameCount {
                    let p = min(1.0, pStart + dp * Double(i))
                    let curve = Self.automixCurve(progress: p)

                    var aL: Float = 0
                    var aR: Float = 0
                    if i < toCopyA {
                        aL = ringAL[readPosA] * gMixA
                        aR = ringAR[readPosA] * gMixA
                        sourceFramesConsumedA += Int64(ringFrameStep[readPosA])
                        readPosA += 1
                        if readPosA >= ringCap { readPosA = 0 }
                        automixOutHpfL += hpfAlpha * (aL - automixOutHpfL)
                        automixOutHpfR += hpfAlpha * (aR - automixOutHpfR)
                        let cutA = 1.0 - curve.bassA
                        if cutA > 0.0001 {
                            aL -= automixOutHpfL * cutA
                            aR -= automixOutHpfR * cutA
                        }
                    }

                    var bL: Float = 0
                    var bR: Float = 0
                    if i < toCopyB {
                        bL = ringBL[readPosB] * gMixB
                        bR = ringBR[readPosB] * gMixB
                        readPosB += 1
                        if readPosB >= ringCap { readPosB = 0 }
                        automixInHpfL += hpfAlpha * (bL - automixInHpfL)
                        automixInHpfR += hpfAlpha * (bR - automixInHpfR)
                        let cutB = 1.0 - curve.bassB
                        if cutB > 0.0001 {
                            bL -= automixInHpfL * cutB
                            bR -= automixInHpfR * cutB
                        }
                    }

                    outL[i] = aL * curve.fadeA + bL * curve.fadeB
                    outR[i] = aR * curve.fadeA + bR * curve.fadeB
                }
                availA -= toCopyA
                availB -= toCopyB

                if toCopyB > 0 {
                    automixElapsedFrames += Int64(toCopyB)
                    automixProgressP = min(1.0, pStart + dp * Double(toCopyB))
                }
                let mixReachedEnd = automixProgressP >= 1.0 || automixElapsedFrames >= automixTotalFrames
                let deckARanDry = eofDecodedA && availA == 0
                if mixReachedEnd || deckARanDry {
                    automixCompletedFlag = true
                    automixActive = false
                    automixProgressP = 1.0
                    if availB > 0 || !eofDecodedB {
                        automixHoldDeckB = true
                        automixPostMixFramesB = 0
                    } else if deckARanDry && toCopyA == 0 && toCopyB == 0 {
                        didFinishFlag = true
                        isPlayingFlag = false
                    }
                } else if eofDecodedB && toCopyB == 0 {
                    automixCompletedFlag = true
                    automixActive = false
                    automixHoldDeckB = false
                }
                needsRefillA = !automixHoldDeckB && availA < (ringCap / 2) && !eofDecodedA
                needsRefillB = availB < (ringCap / 2) && !eofDecodedB
            }
        } else {
            let toCopyA = min(frameCount, availA)
            for i in 0..<toCopyA {
                outL[i] = ringAL[readPosA] * gA
                outR[i] = ringAR[readPosA] * gA
                sourceFramesConsumedA += Int64(ringFrameStep[readPosA])
                readPosA += 1
                if readPosA >= ringCap { readPosA = 0 }
            }
            availA -= toCopyA

            if toCopyA < frameCount {
                (outL + toCopyA).initialize(repeating: 0, count: frameCount - toCopyA)
                (outR + toCopyA).initialize(repeating: 0, count: frameCount - toCopyA)
            }

            if mixB {
                let toCopyB = min(frameCount, availB)
                for i in 0..<toCopyB {
                    outL[i] += ringBL[readPosB] * gB
                    outR[i] += ringBR[readPosB] * gB
                    readPosB += 1
                    if readPosB >= ringCap { readPosB = 0 }
                }
                availB -= toCopyB
                needsRefillB = availB < (ringCap / 2) && !eofDecodedB
            }
            needsRefillA = availA < (ringCap / 2) && !eofDecodedA
            if eofDecodedA && availA == 0 && toCopyA == 0 {
                didFinishFlag = true
                isPlayingFlag = false
            }
        }

        if loopEnabled && loopEndFrame > loopStartFrame {
            currentPlayedFrame += AVAudioFramePosition(sourceFramesConsumedA)
            if currentPlayedFrame >= loopEndFrame {
                currentPlayedFrame = loopStartFrame + ((currentPlayedFrame - loopStartFrame) % max(1, loopEndFrame - loopStartFrame))
            }
        } else {
            currentPlayedFrame += AVAudioFramePosition(sourceFramesConsumedA)
        }
        os_unfair_lock_unlock(lock)

        // Always process DSP while active so reverb tails decay naturally and ambient beats never stutter on seek!
        processor.processStereo(left: outL, right: outR, frameCount: frameCount, sampleRate: sampleRate)

        if needsRefillA || needsRefillB {
            wakeSemaphore.signal()
        }
    }
}
