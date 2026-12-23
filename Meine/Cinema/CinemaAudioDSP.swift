import AVFoundation
import Foundation
import MediaToolbox
import os

// MARK: - Lock-Free SPSC Float32 Ring Buffer (Zero Allocation on CoreAudio Real-Time Thread)

/// Pre-allocated lock-free single-producer / single-consumer ring buffer for streaming raw mono PCM
/// from `MTAudioProcessingTap` into the background Live Audio-to-Subtitle worker without locks or heap allocations.
final class SpeechAudioRingBuffer: @unchecked Sendable {
    let capacity: Int
    private let mask: Int
    private let storage: UnsafeMutablePointer<Float>
    private let writeCursor = CompatAtomic<Int>(0)
    private let readCursor = CompatAtomic<Int>(0)
    private let framesWrittenCounter = CompatAtomic<UInt64>(0)
    private let sampleRateHz = CompatAtomic<Int>(48_000)

    /// Capacity is rounded up to a power of two (default 262,144 samples ~= 5.4s @ 48kHz).
    init(powerOfTwoCapacity: Int = 262_144) {
        var cap = 1024
        while cap < powerOfTwoCapacity && cap < (1 << 20) { cap <<= 1 }
        self.capacity = cap
        self.mask = cap - 1
        self.storage = UnsafeMutablePointer<Float>.allocate(capacity: cap)
        self.storage.initialize(repeating: 0, count: cap)
    }

    deinit {
        storage.deinitialize(count: capacity)
        storage.deallocate()
    }

    var framesWritten: UInt64 {
        framesWrittenCounter.load(ordering: .relaxed)
    }

    var availableToRead: Int {
        let w = writeCursor.load(ordering: .acquiring)
        let r = readCursor.load(ordering: .relaxed)
        let diff = w &- r
        return max(0, min(diff, capacity))
    }

    var currentSampleRate: Double {
        Double(max(8_000, sampleRateHz.load(ordering: .relaxed)))
    }

    func reset() {
        let w = writeCursor.load(ordering: .acquiring)
        readCursor.store(w, ordering: .releasing)
        framesWrittenCounter.store(0, ordering: .relaxed)
    }

    /// Producer-only (CoreAudio RT thread): records incoming sample rate & begins a contiguous batch write.
    @inline(__always)
    func beginWrite(sampleRate: Double) -> Int {
        if sampleRate >= 8_000 && sampleRate <= 192_000 {
            sampleRateHz.store(Int(sampleRate.rounded()), ordering: .relaxed)
        }
        return writeCursor.load(ordering: .relaxed)
    }

    @inline(__always)
    func putSample(_ sample: Float, at cursor: inout Int) {
        storage[cursor & mask] = sample
        cursor &+= 1
    }

    @inline(__always)
    func commitWrite(newCursor: Int, count: Int) {
        guard count > 0 else { return }
        writeCursor.store(newCursor, ordering: .releasing)
        _ = framesWrittenCounter.wrappingAdd(UInt64(count), ordering: .relaxed)
    }

    /// Convenience producer write for tests & batch feeds.
    func write(samples: [Float], sampleRate: Double) {
        guard !samples.isEmpty else { return }
        var cur = beginWrite(sampleRate: sampleRate)
        for s in samples {
            putSample(s, at: &cur)
        }
        commitWrite(newCursor: cur, count: samples.count)
    }

    /// Consumer-only (serial STT drain queue): reads up to `maxCount` samples into reusable scratch storage.
    func read(into destination: inout [Float], maxCount: Int) -> (count: Int, sampleRate: Double) {
        guard maxCount > 0 else { return (0, currentSampleRate) }
        let w = writeCursor.load(ordering: .acquiring)
        var r = readCursor.load(ordering: .relaxed)
        let diff = w &- r
        if diff <= 0 {
            return (0, currentSampleRate)
        }
        // If producer lapped the consumer, advance read pointer cleanly to newest tail.
        if diff > capacity {
            r = w &- capacity
        }
        let toRead = min(w &- r, maxCount)
        if destination.count < toRead {
            destination = [Float](repeating: 0, count: toRead)
        }
        for i in 0..<toRead {
            destination[i] = storage[(r &+ i) & mask]
        }
        readCursor.store(r &+ toRead, ordering: .releasing)
        return (toRead, currentSampleRate)
    }
}

// MARK: - Real-Time Multi-Channel Cinema Audio EQ, Dialogue Clarity, Night Compressor & Volume Boost Limiter

/// Real-time-safe multi-channel (up to 8ch / 7.1) DSP processor for Cinema playback.
/// Uses pre-allocated fixed-size filter state buffers and non-blocking `lock.try()` so the CoreAudio
/// real-time thread NEVER allocates memory or suffers priority inversion.
final class CinemaAudioDSPProcessor: @unchecked Sendable {
    private static let maxChannels = 8

    private struct BiquadBank {
        var b0: Double = 1
        var b1: Double = 0
        var b2: Double = 0
        var a1: Double = 0
        var a2: Double = 0
        var z1: [Double] = Array(repeating: 0, count: maxChannels)
        var z2: [Double] = Array(repeating: 0, count: maxChannels)

        mutating func reset() {
            for c in 0..<maxChannels {
                z1[c] = 0
                z2[c] = 0
            }
        }

        mutating func configureLowShelf(freq: Double, gainDB: Double, sampleRate: Double) {
            guard abs(gainDB) > 0.05, sampleRate > 1000 else {
                b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
                return
            }
            let a = pow(10.0, gainDB / 40.0)
            let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.42) / sampleRate
            let cosw = cos(w0)
            let sinw = sin(w0)
            let alpha = sinw / 2.0 * sqrt(2.0)
            let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

            let bb0 = a * ((a + 1.0) - (a - 1.0) * cosw + twoSqrtAAlpha)
            let bb1 = 2.0 * a * ((a - 1.0) - (a + 1.0) * cosw)
            let bb2 = a * ((a + 1.0) - (a - 1.0) * cosw - twoSqrtAAlpha)
            let aa0 = (a + 1.0) + (a - 1.0) * cosw + twoSqrtAAlpha
            let aa1 = -2.0 * ((a - 1.0) + (a + 1.0) * cosw)
            let aa2 = (a + 1.0) + (a - 1.0) * cosw - twoSqrtAAlpha

            b0 = bb0 / aa0
            b1 = bb1 / aa0
            b2 = bb2 / aa0
            a1 = aa1 / aa0
            a2 = aa2 / aa0
        }

        mutating func configurePeaking(freq: Double, q: Double, gainDB: Double, sampleRate: Double) {
            guard abs(gainDB) > 0.05, sampleRate > 1000 else {
                b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
                return
            }
            let a = pow(10.0, gainDB / 40.0)
            let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.42) / sampleRate
            let cosw = cos(w0)
            let sinw = sin(w0)
            let alpha = sinw / (2.0 * max(0.3, q))

            let bb0 = 1.0 + alpha * a
            let bb1 = -2.0 * cosw
            let bb2 = 1.0 - alpha * a
            let aa0 = 1.0 + alpha / a
            let aa1 = -2.0 * cosw
            let aa2 = 1.0 - alpha / a

            b0 = bb0 / aa0
            b1 = bb1 / aa0
            b2 = bb2 / aa0
            a1 = aa1 / aa0
            a2 = aa2 / aa0
        }

        mutating func configureHighShelf(freq: Double, gainDB: Double, sampleRate: Double) {
            guard abs(gainDB) > 0.05, sampleRate > 1000 else {
                b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0
                return
            }
            let a = pow(10.0, gainDB / 40.0)
            let w0 = 2.0 * Double.pi * min(freq, sampleRate * 0.42) / sampleRate
            let cosw = cos(w0)
            let sinw = sin(w0)
            let alpha = sinw / 2.0 * sqrt(2.0)
            let twoSqrtAAlpha = 2.0 * sqrt(a) * alpha

            let bb0 = a * ((a + 1.0) + (a - 1.0) * cosw + twoSqrtAAlpha)
            let bb1 = -2.0 * a * ((a - 1.0) + (a + 1.0) * cosw)
            let bb2 = a * ((a + 1.0) + (a - 1.0) * cosw - twoSqrtAAlpha)
            let aa0 = (a + 1.0) - (a - 1.0) * cosw + twoSqrtAAlpha
            let aa1 = 2.0 * ((a - 1.0) - (a + 1.0) * cosw)
            let aa2 = (a + 1.0) - (a - 1.0) * cosw - twoSqrtAAlpha

            b0 = bb0 / aa0
            b1 = bb1 / aa0
            b2 = bb2 / aa0
            a1 = aa1 / aa0
            a2 = aa2 / aa0
        }

        @inline(__always)
        mutating func process(_ x: Double, channel c: Int) -> Double {
            let y = b0 * x + z1[c]
            z1[c] = b1 * x - a1 * y + z2[c]
            z2[c] = b2 * x - a2 * y
            return y
        }
    }

    private static let delayBufferSize = 2048
    private static let delayBufferMask = delayBufferSize - 1

    private let lock = NSLock()
    private var mode: CinemaAudioMode = .standard
    private var volumeBoost: Double = 1.0
    private var preampDB: Double = 0.0
    private var sampleRate: Double = 48_000
    private var dirty = true

    private var lowShelf = BiquadBank()
    private var midPeak = BiquadBank()
    private var highShelf = BiquadBank()
    private var nightEnv: Double = 0.0
    private var scratchFrame: [Double] = Array(repeating: 0, count: maxChannels)

    // Pre-allocated RT-safe feedforward delay ring buffers for Dolby Atmos / Wide 3D Spatial early reflections
    private var delayL: [Double] = Array(repeating: 0, count: delayBufferSize)
    private var delayR: [Double] = Array(repeating: 0, count: delayBufferSize)
    private var delayWriteIdx: Int = 0
    private var midGain: Double = 1.0
    private var sideGain: Double = 1.0
    private var tap1Samples: Int = 432
    private var tap2Samples: Int = 768
    private var tap3Samples: Int = 1248
    private var tap1Gain: Double = 0.0
    private var tap2Gain: Double = 0.0
    private var tap3Gain: Double = 0.0
    private var surroundChannelGain: Double = 1.0

    let speechRing = SpeechAudioRingBuffer()
    private let speechCaptureEnabled = CompatAtomic<Bool>(false)

    func setSpeechCaptureEnabled(_ enabled: Bool) {
        if enabled {
            speechRing.reset()
        }
        speechCaptureEnabled.store(enabled, ordering: .releasing)
    }

    var speechFramesCaptured: UInt64 {
        speechRing.framesWritten
    }

    /// Zero-allocation, lock-free PRE-DSP speech downmix into `speechRing`.
    /// Supports Float32 & Int16 (interleaved & planar) and Center-weighted 5.1/7.1 dialogue extraction (`0.6*C + 0.2*L + 0.2*R`).
    func captureSpeechPreDSP(
        bufferList: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        isInterleaved: Bool,
        isFloat32: Bool,
        isInt16: Bool,
        channels: Int,
        sampleRate: Double
    ) {
        guard frameCount > 0, channels >= 1,
              speechCaptureEnabled.load(ordering: .acquiring) else { return }
        guard isFloat32 || isInt16 else { return }

        var cur = speechRing.beginWrite(sampleRate: sampleRate)

        if isFloat32 {
            if isInterleaved {
                guard let ptr = bufferList.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
                if channels == 1 {
                    for i in 0..<frameCount {
                        speechRing.putSample(ptr[i], at: &cur)
                    }
                } else if channels >= 5 {
                    for i in 0..<frameCount {
                        let base = i * channels
                        let s = 0.20 * ptr[base] + 0.20 * ptr[base + 1] + 0.60 * ptr[base + 2]
                        speechRing.putSample(s, at: &cur)
                    }
                } else if channels == 2 {
                    for i in 0..<frameCount {
                        let base = i * 2
                        speechRing.putSample(0.5 * (ptr[base] + ptr[base + 1]), at: &cur)
                    }
                } else {
                    let inv = 1.0 / Float(channels)
                    for i in 0..<frameCount {
                        let base = i * channels
                        var sum: Float = 0
                        for c in 0..<channels { sum += ptr[base + c] }
                        speechRing.putSample(sum * inv, at: &cur)
                    }
                }
            } else {
                let chCount = min(bufferList.count, channels)
                guard chCount >= 1 else { return }
                if chCount == 1, let p0 = bufferList[0].mData?.assumingMemoryBound(to: Float.self) {
                    for i in 0..<frameCount {
                        speechRing.putSample(p0[i], at: &cur)
                    }
                } else if chCount >= 5,
                          let pL = bufferList[0].mData?.assumingMemoryBound(to: Float.self),
                          let pR = bufferList[1].mData?.assumingMemoryBound(to: Float.self),
                          let pC = bufferList[2].mData?.assumingMemoryBound(to: Float.self) {
                    for i in 0..<frameCount {
                        speechRing.putSample(0.20 * pL[i] + 0.20 * pR[i] + 0.60 * pC[i], at: &cur)
                    }
                } else if chCount >= 2,
                          let pL = bufferList[0].mData?.assumingMemoryBound(to: Float.self),
                          let pR = bufferList[1].mData?.assumingMemoryBound(to: Float.self) {
                    for i in 0..<frameCount {
                        speechRing.putSample(0.5 * (pL[i] + pR[i]), at: &cur)
                    }
                } else {
                    return
                }
            }
        } else {
            let scale: Float = 1.0 / 32768.0
            if isInterleaved {
                guard let ptr = bufferList.first?.mData?.assumingMemoryBound(to: Int16.self) else { return }
                if channels == 1 {
                    for i in 0..<frameCount {
                        speechRing.putSample(Float(ptr[i]) * scale, at: &cur)
                    }
                } else if channels >= 5 {
                    for i in 0..<frameCount {
                        let base = i * channels
                        let s = (0.20 * Float(ptr[base]) + 0.20 * Float(ptr[base + 1]) + 0.60 * Float(ptr[base + 2])) * scale
                        speechRing.putSample(s, at: &cur)
                    }
                } else if channels == 2 {
                    for i in 0..<frameCount {
                        let base = i * 2
                        speechRing.putSample(0.5 * (Float(ptr[base]) + Float(ptr[base + 1])) * scale, at: &cur)
                    }
                } else {
                    let inv = scale / Float(channels)
                    for i in 0..<frameCount {
                        let base = i * channels
                        var sum: Float = 0
                        for c in 0..<channels { sum += Float(ptr[base + c]) }
                        speechRing.putSample(sum * inv, at: &cur)
                    }
                }
            } else {
                let chCount = min(bufferList.count, channels)
                guard chCount >= 1 else { return }
                if chCount == 1, let p0 = bufferList[0].mData?.assumingMemoryBound(to: Int16.self) {
                    for i in 0..<frameCount {
                        speechRing.putSample(Float(p0[i]) * scale, at: &cur)
                    }
                } else if chCount >= 5,
                          let pL = bufferList[0].mData?.assumingMemoryBound(to: Int16.self),
                          let pR = bufferList[1].mData?.assumingMemoryBound(to: Int16.self),
                          let pC = bufferList[2].mData?.assumingMemoryBound(to: Int16.self) {
                    for i in 0..<frameCount {
                        let s = (0.20 * Float(pL[i]) + 0.20 * Float(pR[i]) + 0.60 * Float(pC[i])) * scale
                        speechRing.putSample(s, at: &cur)
                    }
                } else if chCount >= 2,
                          let pL = bufferList[0].mData?.assumingMemoryBound(to: Int16.self),
                          let pR = bufferList[1].mData?.assumingMemoryBound(to: Int16.self) {
                    for i in 0..<frameCount {
                        speechRing.putSample(0.5 * (Float(pL[i]) + Float(pR[i])) * scale, at: &cur)
                    }
                } else {
                    return
                }
            }
        }

        speechRing.commitWrite(newCursor: cur, count: frameCount)
    }

    /// Computes total linear amplifier gain from volume boost (`1.0...3.0`) and preamp (`-12...+12 dB`).
    nonisolated static func effectiveAmplifierGain(volumeBoost: Double, preampDB: Double) -> Double {
        let clampedBoost = min(max(volumeBoost, 1.0), 3.0)
        let clampedPreamp = min(max(preampDB, -12.0), 12.0)
        return clampedBoost * pow(10.0, clampedPreamp / 20.0)
    }

    func update(mode: CinemaAudioMode, volumeBoost: Double, preampDB: Double = 0.0) {
        lock.lock()
        self.mode = mode
        self.volumeBoost = min(max(volumeBoost, 1.0), 3.0)
        self.preampDB = min(max(preampDB, -12.0), 12.0)
        self.dirty = true
        lock.unlock()
    }

    func prepare(sampleRate: Double) {
        lock.lock()
        self.sampleRate = sampleRate > 8000 ? sampleRate : 48_000
        self.lowShelf.reset()
        self.midPeak.reset()
        self.highShelf.reset()
        self.nightEnv = 0.0
        for i in 0..<Self.delayBufferSize {
            delayL[i] = 0
            delayR[i] = 0
        }
        delayWriteIdx = 0
        self.dirty = true
        lock.unlock()
    }

    private func clampDelaySamples(_ ms: Double, sampleRate sr: Double) -> Int {
        min(Self.delayBufferSize - 2, max(16, Int((ms * sr / 1000.0).rounded())))
    }

    private func rebuildFiltersLocked() {
        let sr = sampleRate
        midGain = 1.0
        sideGain = 1.0
        tap1Gain = 0.0
        tap2Gain = 0.0
        tap3Gain = 0.0
        surroundChannelGain = 1.0

        switch mode {
        case .standard:
            lowShelf.configureLowShelf(freq: 100, gainDB: 0, sampleRate: sr)
            midPeak.configurePeaking(freq: 2200, q: 1.0, gainDB: 0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 9500, gainDB: 0, sampleRate: sr)

        case .dolbyAtmos:
            // Spatial Atmos virtualization: deep controlled sub, anchored center voice, wide overhead height air + Haas taps
            lowShelf.configureLowShelf(freq: 68, gainDB: 4.5, sampleRate: sr)
            midPeak.configurePeaking(freq: 2600, q: 0.95, gainDB: 2.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 10_500, gainDB: 3.8, sampleRate: sr)
            midGain = 1.04
            sideGain = 1.48
            tap1Samples = clampDelaySamples(9.0, sampleRate: sr)
            tap2Samples = clampDelaySamples(16.5, sampleRate: sr)
            tap3Samples = clampDelaySamples(24.0, sampleRate: sr)
            tap1Gain = 0.13
            tap2Gain = -0.08
            tap3Gain = 0.05
            surroundChannelGain = 1.22

        case .dolbyCinema:
            // Theatrical Dolby X-curve warmth with cohesive stage width and rich dialogue body
            lowShelf.configureLowShelf(freq: 78, gainDB: 4.2, sampleRate: sr)
            midPeak.configurePeaking(freq: 1900, q: 1.0, gainDB: 1.8, sampleRate: sr)
            highShelf.configureHighShelf(freq: 9200, gainDB: 2.4, sampleRate: sr)
            midGain = 1.02
            sideGain = 1.24
            tap1Samples = clampDelaySamples(12.0, sampleRate: sr)
            tap2Samples = clampDelaySamples(21.0, sampleRate: sr)
            tap1Gain = 0.07
            tap2Gain = -0.04
            surroundChannelGain = 1.14

        case .wideSpatial:
            // Expansive 3D wide hall / IMAX soundstage with multi-tap early reflections
            lowShelf.configureLowShelf(freq: 85, gainDB: 2.4, sampleRate: sr)
            midPeak.configurePeaking(freq: 2100, q: 1.05, gainDB: 1.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 11_000, gainDB: 3.5, sampleRate: sr)
            midGain = 0.98
            sideGain = 1.65
            tap1Samples = clampDelaySamples(11.0, sampleRate: sr)
            tap2Samples = clampDelaySamples(19.5, sampleRate: sr)
            tap3Samples = clampDelaySamples(29.0, sampleRate: sr)
            tap1Gain = 0.16
            tap2Gain = -0.11
            tap3Gain = 0.08
            surroundChannelGain = 1.26

        case .cinemaSurround:
            // Warm cinematic theater response with gentle surround width
            lowShelf.configureLowShelf(freq: 90, gainDB: 4.0, sampleRate: sr)
            midPeak.configurePeaking(freq: 1800, q: 1.1, gainDB: 1.2, sampleRate: sr)
            highShelf.configureHighShelf(freq: 10_000, gainDB: 3.0, sampleRate: sr)
            midGain = 1.0
            sideGain = 1.25
            tap1Samples = clampDelaySamples(13.0, sampleRate: sr)
            tap1Gain = 0.07
            surroundChannelGain = 1.15

        case .dialogueBoost:
            // Cut muddy low-end rumble and lift vocal intelligibility band (1-4 kHz)
            lowShelf.configureLowShelf(freq: 130, gainDB: -3.5, sampleRate: sr)
            midPeak.configurePeaking(freq: 2300, q: 0.9, gainDB: 5.5, sampleRate: sr)
            highShelf.configureHighShelf(freq: 8500, gainDB: 1.5, sampleRate: sr)
            midGain = 1.12
            sideGain = 0.88

        case .actionBass:
            // Deep punchy sub-bass impact for explosions & action scores
            lowShelf.configureLowShelf(freq: 95, gainDB: 6.0, sampleRate: sr)
            midPeak.configurePeaking(freq: 2500, q: 1.0, gainDB: 1.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 11_000, gainDB: 2.0, sampleRate: sr)
            sideGain = 1.15

        case .nightMode:
            // Lift quiet dialogue while dynamic compressor tames sudden explosions
            lowShelf.configureLowShelf(freq: 110, gainDB: -4.5, sampleRate: sr)
            midPeak.configurePeaking(freq: 2200, q: 0.95, gainDB: 4.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 9000, gainDB: -1.5, sampleRate: sr)
        }
        dirty = false
    }

    /// Zero-allocation spatial Mid/Side matrix + decorrelated feedforward early reflections.
    @inline(__always)
    private func applySpatialPair(l: inout Double, r: inout Double) {
        let needsMS = abs(sideGain - 1.0) > 0.005 || abs(midGain - 1.0) > 0.005
        let needsTaps = abs(tap1Gain) > 0.001 || abs(tap2Gain) > 0.001 || abs(tap3Gain) > 0.001
        guard needsMS || needsTaps else { return }

        let idx = delayWriteIdx
        let inL = l
        let inR = r

        if needsMS {
            let m = 0.5 * (l + r) * midGain
            let s = 0.5 * (l - r) * sideGain
            l = m + s
            r = m - s
        }

        if needsTaps {
            let r1 = (idx - tap1Samples) & Self.delayBufferMask
            let r2 = (idx - tap2Samples) & Self.delayBufferMask
            let r3 = (idx - tap3Samples) & Self.delayBufferMask

            // Cross-channel decorrelated early reflections create vivid width without hollow comb-filtering at center
            let reflL = delayR[r1] * tap1Gain + delayL[r2] * tap2Gain + delayR[r3] * tap3Gain
            let reflR = delayL[r1] * tap1Gain + delayR[r2] * tap2Gain + delayL[r3] * tap3Gain
            l += reflL
            r += reflR

            delayL[idx] = inL
            delayR[idx] = inR
            delayWriteIdx = (idx + 1) & Self.delayBufferMask
        }
    }

    /// Processes stereo (or mono) Float32 audio buffers in-place with zero heap allocations and non-blocking RT lock.
    func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>?,
        frameCount: Int,
        sampleRate incomingRate: Double
    ) {
        guard frameCount > 0 else { return }
        guard lock.try() else { return }
        defer { lock.unlock() }

        if incomingRate > 8000 && abs(incomingRate - sampleRate) > 1.0 {
            sampleRate = incomingRate
            dirty = true
        }
        if dirty { rebuildFiltersLocked() }

        let activeMode = mode
        let boost = Self.effectiveAmplifierGain(volumeBoost: volumeBoost, preampDB: preampDB)
        let sr = sampleRate
        if activeMode == .standard && abs(boost - 1.0) <= 0.005 { return }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode

        for i in 0..<frameCount {
            var l = highShelf.process(midPeak.process(lowShelf.process(Double(left[i]), channel: 0), channel: 0), channel: 0)
            var r: Double
            if let right {
                r = highShelf.process(midPeak.process(lowShelf.process(Double(right[i]), channel: 1), channel: 1), channel: 1)
                applySpatialPair(l: &l, r: &r)
            } else {
                r = l
            }

            if isNight {
                let peak = max(abs(l), abs(r))
                let gain = nightGain(peak: peak, attack: attack, release: release)
                l *= gain
                r *= gain
            }

            left[i] = Float(softLimit(l * boost))
            if let right {
                right[i] = Float(softLimit(r * boost))
            }
        }
    }

    /// Processes planar multi-channel (1...8 ch, including 5.1/7.1 Center dialogue channel) Float32 buffers in-place.
    func processPlanar(
        bufferList: UnsafeMutableAudioBufferListPointer,
        frameCount: Int,
        sampleRate incomingRate: Double
    ) {
        let chCount = min(bufferList.count, Self.maxChannels)
        guard frameCount > 0, chCount >= 1 else { return }
        if chCount <= 2 {
            guard let lData = bufferList[0].mData else { return }
            let lPtr = lData.assumingMemoryBound(to: Float.self)
            let rPtr = chCount > 1 ? bufferList[1].mData?.assumingMemoryBound(to: Float.self) : nil
            processStereo(left: lPtr, right: rPtr, frameCount: frameCount, sampleRate: incomingRate)
            return
        }

        guard lock.try() else { return }
        defer { lock.unlock() }

        if incomingRate > 8000 && abs(incomingRate - sampleRate) > 1.0 {
            sampleRate = incomingRate
            dirty = true
        }
        if dirty { rebuildFiltersLocked() }

        let activeMode = mode
        let boost = Self.effectiveAmplifierGain(volumeBoost: volumeBoost, preampDB: preampDB)
        let sr = sampleRate
        if activeMode == .standard && abs(boost - 1.0) <= 0.005 { return }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode

        for i in 0..<frameCount {
            var peak = 0.0
            for c in 0..<chCount {
                guard let raw = bufferList[c].mData else {
                    scratchFrame[c] = 0
                    continue
                }
                let sample = Double(raw.assumingMemoryBound(to: Float.self)[i])
                var eq = highShelf.process(midPeak.process(lowShelf.process(sample, channel: c), channel: c), channel: c)
                // Boost dedicated surround channels (Ls/Rs/Lb/Rb) in 5.1/7.1 spatial modes while keeping Center (2) & LFE (3) crisp
                if c >= 4 {
                    eq *= surroundChannelGain
                }
                scratchFrame[c] = eq
            }

            if chCount >= 2 {
                var fl = scratchFrame[0]
                var fr = scratchFrame[1]
                applySpatialPair(l: &fl, r: &fr)
                scratchFrame[0] = fl
                scratchFrame[1] = fr
            }

            for c in 0..<chCount {
                let a = abs(scratchFrame[c])
                if a > peak { peak = a }
            }

            let gain = isNight ? nightGain(peak: peak, attack: attack, release: release) : 1.0
            let totalGain = gain * boost
            for c in 0..<chCount {
                guard let raw = bufferList[c].mData else { continue }
                raw.assumingMemoryBound(to: Float.self)[i] = Float(softLimit(scratchFrame[c] * totalGain))
            }
        }
    }

    /// Processes interleaved multi-channel (1...8 ch) Float32 audio buffers in-place with zero allocations.
    func processInterleaved(
        buffer: UnsafeMutablePointer<Float>,
        frameCount: Int,
        channels: Int,
        sampleRate incomingRate: Double
    ) {
        guard frameCount > 0, channels >= 1 else { return }
        if channels == 1 {
            processStereo(left: buffer, right: nil, frameCount: frameCount, sampleRate: incomingRate)
            return
        }
        guard lock.try() else { return }
        defer { lock.unlock() }

        if incomingRate > 8000 && abs(incomingRate - sampleRate) > 1.0 {
            sampleRate = incomingRate
            dirty = true
        }
        if dirty { rebuildFiltersLocked() }
        let activeMode = mode
        let boost = Self.effectiveAmplifierGain(volumeBoost: volumeBoost, preampDB: preampDB)
        let sr = sampleRate
        if activeMode == .standard && abs(boost - 1.0) <= 0.005 { return }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode
        let procCh = min(channels, Self.maxChannels)

        for i in 0..<frameCount {
            let base = i * channels
            var peak = 0.0
            for c in 0..<procCh {
                let sample = Double(buffer[base + c])
                var eq = highShelf.process(midPeak.process(lowShelf.process(sample, channel: c), channel: c), channel: c)
                if c >= 4 {
                    eq *= surroundChannelGain
                }
                scratchFrame[c] = eq
            }

            if procCh >= 2 {
                var fl = scratchFrame[0]
                var fr = scratchFrame[1]
                applySpatialPair(l: &fl, r: &fr)
                scratchFrame[0] = fl
                scratchFrame[1] = fr
            }

            for c in 0..<procCh {
                let a = abs(scratchFrame[c])
                if a > peak { peak = a }
            }

            let gain = isNight ? nightGain(peak: peak, attack: attack, release: release) : 1.0
            let totalGain = gain * boost
            for c in 0..<procCh {
                buffer[base + c] = Float(softLimit(scratchFrame[c] * totalGain))
            }
        }
    }

    @inline(__always)
    private func nightGain(peak: Double, attack: Double, release: Double) -> Double {
        let coeff = peak > nightEnv ? attack : release
        nightEnv = coeff * nightEnv + (1.0 - coeff) * peak
        let threshold = 0.22
        let makeup = 1.45
        if nightEnv > threshold {
            return pow(nightEnv / threshold, -0.75) * makeup
        }
        return makeup
    }

    @inline(__always)
    private func softLimit(_ x: Double) -> Double {
        if !x.isFinite { return 0 }
        let mag = abs(x)
        let knee = 0.56
        let ceiling = 0.96
        if mag <= knee { return x }
        let headroom = ceiling - knee
        let shaped = knee + headroom * tanh((mag - knee) / headroom)
        return x >= 0 ? shaped : -shaped
    }

    /// Creates an AVMutableAudioMix backed by MTAudioProcessingTap for live AVPlayer Cinema DSP.
    func makeAudioMix(for track: AVAssetTrack) -> AVMutableAudioMix? {
        final class TapBox {
            let processor: CinemaAudioDSPProcessor
            var sampleRate: Double = 48_000
            var isInterleaved: Bool = false
            var isFloat32: Bool = false
            var isInt16: Bool = false
            var isPrepared: Bool = false
            var channelCount: Int = 2
            init(_ p: CinemaAudioDSPProcessor) { self.processor = p }
        }

        let box = TapBox(self)
        let unmanaged = Unmanaged.passRetained(box)

        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: unmanaged.toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let ptr = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<TapBox>.fromOpaque(ptr).release()
            },
            prepare: { tap, _, processingFormat in
                let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                let asbd = processingFormat.pointee
                box.sampleRate = asbd.mSampleRate > 0 ? asbd.mSampleRate : 48_000
                box.channelCount = Int(max(1, asbd.mChannelsPerFrame))
                box.isInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) == 0
                let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
                box.isFloat32 = isFloat && asbd.mBitsPerChannel == 32
                box.isInt16 = !isFloat && (asbd.mFormatFlags & kAudioFormatFlagIsSignedInteger) != 0 && asbd.mBitsPerChannel == 16
                box.isPrepared = true
                box.processor.prepare(sampleRate: box.sampleRate)
            },
            unprepare: { tap in
                let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                box.isPrepared = false
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
                guard status == noErr, numberFramesOut.pointee > 0 else { return }
                let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                guard box.isPrepared else { return }
                let count = Int(numberFramesOut.pointee)
                let abl = UnsafeMutableAudioBufferListPointer(bufferListInOut)

                // Capture clean PRE-DSP dialogue (before Atmos Haas delays, bass boost, or soft limiter!)
                box.processor.captureSpeechPreDSP(
                    bufferList: abl,
                    frameCount: count,
                    isInterleaved: box.isInterleaved,
                    isFloat32: box.isFloat32,
                    isInt16: box.isInt16,
                    channels: box.channelCount,
                    sampleRate: box.sampleRate
                )

                guard box.isFloat32 else { return }
                if box.isInterleaved {
                    guard let first = abl.first, let data = first.mData else { return }
                    let ptr = data.assumingMemoryBound(to: Float.self)
                    box.processor.processInterleaved(buffer: ptr, frameCount: count, channels: box.channelCount, sampleRate: box.sampleRate)
                } else {
                    box.processor.processPlanar(bufferList: abl, frameCount: count, sampleRate: box.sampleRate)
                }
            }
        )

        var tap: MTAudioProcessingTap?
        let err = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard err == noErr, let createdTap = tap else {
            unmanaged.release()
            return nil
        }

        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = createdTap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
    }

    static func applyAudioSessionTuning(for mode: CinemaAudioMode) {
        let session = AVAudioSession.sharedInstance()
        let desiredMode: AVAudioSession.Mode = (mode == .dialogueBoost) ? .spokenAudio : .moviePlayback
        // Do not clobber `.playAndRecord` while live microphone STT is actively capturing audio.
        if session.category != .playAndRecord {
            try? session.setCategory(.playback, mode: desiredMode, options: [])
        }
        if #available(iOS 15.0, *) {
            try? session.setSupportsMultichannelContent(mode.prefersMultichannelSpatial)
        }
        try? session.setActive(true)
    }
}
