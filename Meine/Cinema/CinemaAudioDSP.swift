import AVFoundation
import Foundation
import MediaToolbox

// MARK: - Real-Time 3-Band Cinema Audio EQ, Dialogue Clarity, Night Compressor & Volume Boost Limiter

/// Real-time-safe stereo DSP processor for Cinema playback (usable both inside MTAudioProcessingTap and unit tests).
final class CinemaAudioDSPProcessor: @unchecked Sendable {
    private struct Biquad {
        var b0: Double = 1
        var b1: Double = 0
        var b2: Double = 0
        var a1: Double = 0
        var a2: Double = 0
        var z1L: Double = 0
        var z2L: Double = 0
        var z1R: Double = 0
        var z2R: Double = 0

        mutating func reset() {
            z1L = 0; z2L = 0; z1R = 0; z2R = 0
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
        mutating func processL(_ x: Double) -> Double {
            let y = b0 * x + z1L
            z1L = b1 * x - a1 * y + z2L
            z2L = b2 * x - a2 * y
            return y
        }

        @inline(__always)
        mutating func processR(_ x: Double) -> Double {
            let y = b0 * x + z1R
            z1R = b1 * x - a1 * y + z2R
            z2R = b2 * x - a2 * y
            return y
        }
    }

    private let lock = NSLock()
    private var mode: CinemaAudioMode = .standard
    private var volumeBoost: Double = 1.0
    private var sampleRate: Double = 48_000
    private var dirty = true

    private var lowShelf = Biquad()
    private var midPeak = Biquad()
    private var highShelf = Biquad()
    private var nightEnv: Double = 0.0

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

    /// Processes stereo Float32 audio buffers in-place with zero heap allocations.
    func processStereo(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>?,
        frameCount: Int,
        sampleRate incomingRate: Double
    ) {
        guard frameCount > 0 else { return }
        lock.lock()
        if incomingRate > 8000 && abs(incomingRate - sampleRate) > 1.0 {
            sampleRate = incomingRate
            dirty = true
        }
        if dirty { rebuildFiltersLocked() }

        let activeMode = mode
        let boost = volumeBoost
        let sr = sampleRate

        // Fast bypass when completely neutral
        if activeMode == .standard && boost <= 1.005 {
            lock.unlock()
            return
        }

        // Smooth envelope constants for Night Mode dynamic range compression
        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode

        for i in 0..<frameCount {
            var l = Double(left[i])
            var r = right != nil ? Double(right![i]) : l

            l = highShelf.processL(midPeak.processL(lowShelf.processL(l)))
            if right != nil {
                r = highShelf.processR(midPeak.processR(lowShelf.processR(r)))
            } else {
                r = l
            }

            // Apply Night Mode DRC (boosts quiet dialogue, compresses loud peaks >= 0.25)
            if isNight {
                let peak = max(abs(l), abs(r))
                let coeff = peak > nightEnv ? attack : release
                nightEnv = coeff * nightEnv + (1.0 - coeff) * peak
                let threshold = 0.22
                let makeup = 1.45
                let gain: Double
                if nightEnv > threshold {
                    // 4:1 compression above threshold
                    let over = nightEnv / threshold
                    let compressed = pow(over, -0.75)
                    gain = compressed * makeup
                } else {
                    gain = makeup
                }
                l *= gain
                r *= gain
            }

            // Apply Volume Boost (1.0x .. 2.0x)
            l *= boost
            r *= boost

            // Gentle soft-clip mastering ceiling (guarantees zero harsh digital clipping & finite output)
            l = softLimit(l)
            r = softLimit(r)

            left[i] = Float(l)
            if let right {
                right[i] = Float(r)
            }
        }
        lock.unlock()
    }

    /// Processes interleaved Float32 audio buffers in-place.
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
        lock.lock()
        if incomingRate > 8000 && abs(incomingRate - sampleRate) > 1.0 {
            sampleRate = incomingRate
            dirty = true
        }
        if dirty { rebuildFiltersLocked() }
        let activeMode = mode
        let boost = volumeBoost
        let sr = sampleRate
        if activeMode == .standard && boost <= 1.005 {
            lock.unlock()
            return
        }

        let attack = exp(-1.0 / (0.008 * sr))
        let release = exp(-1.0 / (0.180 * sr))
        let isNight = activeMode == .nightMode

        for i in 0..<frameCount {
            let base = i * channels
            var l = Double(buffer[base])
            var r = Double(buffer[base + 1])

            l = highShelf.processL(midPeak.processL(lowShelf.processL(l)))
            r = highShelf.processR(midPeak.processR(lowShelf.processR(r)))

            if isNight {
                let peak = max(abs(l), abs(r))
                let coeff = peak > nightEnv ? attack : release
                nightEnv = coeff * nightEnv + (1.0 - coeff) * peak
                let threshold = 0.22
                let makeup = 1.45
                let gain = nightEnv > threshold ? pow(nightEnv / threshold, -0.75) * makeup : makeup
                l *= gain
                r *= gain
            }

            buffer[base] = Float(softLimit(l * boost))
            buffer[base + 1] = Float(softLimit(r * boost))
        }
        lock.unlock()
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
                    guard !abl.isEmpty, let lData = abl[0].mData else { return }
                    let lPtr = lData.assumingMemoryBound(to: Float.self)
                    let rPtr: UnsafeMutablePointer<Float>? = abl.count > 1 ? abl[1].mData?.assumingMemoryBound(to: Float.self) : nil
                    box.processor.processStereo(left: lPtr, right: rPtr, frameCount: count, sampleRate: box.sampleRate)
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
