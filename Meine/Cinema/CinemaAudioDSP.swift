import AVFoundation
import Foundation
import MediaToolbox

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

    private let lock = NSLock()
    private var mode: CinemaAudioMode = .standard
    private var volumeBoost: Double = 1.0
    private var sampleRate: Double = 48_000
    private var dirty = true

    private var lowShelf = BiquadBank()
    private var midPeak = BiquadBank()
    private var highShelf = BiquadBank()
    private var nightEnv: Double = 0.0
    private var scratchFrame: [Double] = Array(repeating: 0, count: maxChannels)

    func update(mode: CinemaAudioMode, volumeBoost: Double) {
        lock.lock()
        self.mode = mode
        self.volumeBoost = min(max(volumeBoost, 1.0), 2.0)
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
        self.dirty = true
        lock.unlock()
    }

    private func rebuildFiltersLocked() {
        let sr = sampleRate
        switch mode {
        case .standard:
            lowShelf.configureLowShelf(freq: 100, gainDB: 0, sampleRate: sr)
            midPeak.configurePeaking(freq: 2200, q: 1.0, gainDB: 0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 9500, gainDB: 0, sampleRate: sr)
        case .dialogueBoost:
            // Cut muddy low-end rumble and lift vocal intelligibility band (1-4 kHz)
            lowShelf.configureLowShelf(freq: 130, gainDB: -3.5, sampleRate: sr)
            midPeak.configurePeaking(freq: 2300, q: 0.9, gainDB: 5.5, sampleRate: sr)
            highShelf.configureHighShelf(freq: 8500, gainDB: 1.5, sampleRate: sr)
        case .cinemaSurround:
            // Warm cinematic theater response
            lowShelf.configureLowShelf(freq: 90, gainDB: 4.0, sampleRate: sr)
            midPeak.configurePeaking(freq: 1800, q: 1.1, gainDB: 1.2, sampleRate: sr)
            highShelf.configureHighShelf(freq: 10_000, gainDB: 3.0, sampleRate: sr)
        case .actionBass:
            // Deep punchy sub-bass impact for explosions & action scores
            lowShelf.configureLowShelf(freq: 95, gainDB: 6.0, sampleRate: sr)
            midPeak.configurePeaking(freq: 2500, q: 1.0, gainDB: 1.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 11_000, gainDB: 2.0, sampleRate: sr)
        case .nightMode:
            // Lift quiet dialogue while dynamic compressor tames sudden explosions
            lowShelf.configureLowShelf(freq: 110, gainDB: -4.5, sampleRate: sr)
            midPeak.configurePeaking(freq: 2200, q: 0.95, gainDB: 4.0, sampleRate: sr)
            highShelf.configureHighShelf(freq: 9000, gainDB: -1.5, sampleRate: sr)
        }
        dirty = false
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
        let boost = volumeBoost
        let sr = sampleRate
        if activeMode == .standard && boost <= 1.005 { return }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode

        for i in 0..<frameCount {
            var l = highShelf.process(midPeak.process(lowShelf.process(Double(left[i]), channel: 0), channel: 0), channel: 0)
            var r: Double
            if let right {
                r = highShelf.process(midPeak.process(lowShelf.process(Double(right[i]), channel: 1), channel: 1), channel: 1)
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
        let boost = volumeBoost
        let sr = sampleRate
        if activeMode == .standard && boost <= 1.005 { return }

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
                let eq = highShelf.process(midPeak.process(lowShelf.process(sample, channel: c), channel: c), channel: c)
                scratchFrame[c] = eq
                let a = abs(eq)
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
        let boost = volumeBoost
        let sr = sampleRate
        if activeMode == .standard && boost <= 1.005 { return }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode
        let procCh = min(channels, Self.maxChannels)

        for i in 0..<frameCount {
            let base = i * channels
            var peak = 0.0
            for c in 0..<procCh {
                let sample = Double(buffer[base + c])
                let eq = highShelf.process(midPeak.process(lowShelf.process(sample, channel: c), channel: c), channel: c)
                scratchFrame[c] = eq
                let a = abs(eq)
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
        let limit = 0.96
        if abs(x) <= 0.85 { return x }
        return limit * tanh(x / limit)
    }

    /// Creates an AVMutableAudioMix backed by MTAudioProcessingTap for live AVPlayer Cinema DSP.
    func makeAudioMix(for track: AVAssetTrack) -> AVMutableAudioMix? {
        final class TapBox {
            let processor: CinemaAudioDSPProcessor
            var sampleRate: Double = 48_000
            var isInterleaved: Bool = false
            var isFloat32: Bool = false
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
                box.isFloat32 = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 && asbd.mBitsPerChannel == 32
                box.processor.prepare(sampleRate: box.sampleRate)
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
                guard status == noErr, numberFramesOut.pointee > 0 else { return }
                let box = Unmanaged<TapBox>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                guard box.isFloat32 else { return }
                let count = Int(numberFramesOut.pointee)
                let abl = UnsafeMutableAudioBufferListPointer(bufferListInOut)
                if box.isInterleaved {
                    guard let first = abl.first, let data = first.mData else { return }
                    let ptr = data.assumingMemoryBound(to: Float.self)
                    box.processor.processInterleaved(buffer: ptr, frameCount: count, channels: box.channelCount, sampleRate: box.sampleRate)
                } else {
                    box.processor.processPlanar(bufferList: abl, frameCount: count, sampleRate: box.sampleRate)
                }
            }
        )

        var tap: Unmanaged<MTAudioProcessingTap>?
        let err = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard err == noErr, let createdTap = tap?.takeRetainedValue() else {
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
        try? session.setCategory(.playback, mode: desiredMode, options: [])
    }
}
