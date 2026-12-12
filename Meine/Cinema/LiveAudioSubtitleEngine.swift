import AVFoundation
import Foundation
import Observation
import Speech
import Synchronization
import UIKit

// MARK: - Live Audio-to-Subtitle Speech-to-Text Engine (Lock-Free Ring Tap + VAD + Mic Fallback + AI Translation + Whisper)

enum LiveSTTLanguage: String, CaseIterable, Identifiable, Sendable {
    case japanese = "ja-JP"
    case english = "en-US"
    case korean = "ko-KR"
    case chinese = "zh-CN"
    case vietnamese = "vi-VN"
    case french = "fr-FR"
    case spanish = "es-ES"
    case thai = "th-TH"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .japanese: return "Nhật"
        case .english: return "Anh"
        case .korean: return "Hàn"
        case .chinese: return "Trung"
        case .vietnamese: return "Việt"
        case .french: return "Pháp"
        case .spanish: return "Tây Ban Nha"
        case .thai: return "Thái"
        }
    }
}

enum LiveSTTMode: String, Sendable {
    case internalAudioTap
    case microphoneFallback
    case whisperLocalFile

    var badge: String {
        switch self {
        case .internalAudioTap: return "Âm thanh nội bộ"
        case .microphoneFallback: return "Micro (VLC)"
        case .whisperLocalFile: return "Whisper AI"
        }
    }
}

enum LiveSTTTranslationEngine: String, CaseIterable, Identifiable, Sendable {
    case aiHybrid
    case ai
    case googleFast

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiHybrid: return "AI + Nhanh"
        case .ai: return "AI Ngữ cảnh"
        case .googleFast: return "Google Nhanh"
        }
    }

    var symbol: String {
        switch self {
        case .aiHybrid: return "sparkles"
        case .ai: return "brain.head.profile"
        case .googleFast: return "bolt.fill"
        }
    }
}

struct LiveSTTTranslationContext: Sendable {
    var movieTitle: String = ""
    var aiConfig: AIGatewayConfig = .empty
    var storyContext: StoryAIContext? = nil

    var hasConfiguredAI: Bool {
        let base = aiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = aiConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = aiConfig.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocal = aiConfig.provider.isLocal
            || base.lowercased().contains("localhost")
            || base.lowercased().contains("127.0.0.1")
            || base.lowercased().contains(".local")
        return !base.isEmpty && !model.isEmpty && (!key.isEmpty || isLocal || aiConfig.provider == .antigravity)
    }
}

/// Lock-guarded recent 1.8s 16kHz mono speech snapshot shared with `SubtitleTTSDriver` for on-device `voice-gender-q8` speaker matching.
final class SharedRecentVoiceBuffer: @unchecked Sendable {
    static let shared = SharedRecentVoiceBuffer()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var updatedAt: Date = .distantPast
    private let maxSamples = 28_800 // 1.8s @ 16kHz

    func record(slice: ArraySlice<Float>) {
        guard !slice.isEmpty else { return }
        lock.lock()
        samples.append(contentsOf: slice)
        if samples.count > maxSamples {
            samples.removeFirst(samples.count - maxSamples)
        }
        updatedAt = Date()
        lock.unlock()
    }

    func recentSnapshot(maxAgeSeconds: TimeInterval = 4.5) -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        guard Date().timeIntervalSince(updatedAt) <= maxAgeSeconds, samples.count >= 6_400 else {
            return []
        }
        return samples
    }
}

/// Off-RT serial audio pump: drains `SpeechAudioRingBuffer` every 40ms on a dedicated serial queue,
/// downsamples cleanly to 16kHz mono, gates on playback state & RMS+hangover VAD, and feeds Apple Speech or SenseVoice ONNX.
private final class SpeechRequestFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private let drainQueue = DispatchQueue(label: "meine.live-stt.drain", qos: .userInitiated)
    private var drainTimer: DispatchSourceTimer?
    private weak var boundRing: SpeechAudioRingBuffer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var senseVoiceWindowCallback: (@Sendable ([Float]) -> Void)?
    private var senseVoiceBuffer: [Float] = []
    private var senseVoiceSilenceMs: Double = 0

    // Reusable off-RT buffers (zero per-tick heap allocations)
    private let targetSampleRate: Double = 16_000
    private let targetFormat: AVAudioFormat? = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )
    private var rawScratch: [Float] = [Float](repeating: 0, count: 8192)
    private var downsampledScratch: [Float] = [Float](repeating: 0, count: 4096)
    private var vadHangoverRemainingMs: Double = 0
    private let isPlaybackActiveFlag = Atomic<Bool>(true)
    private let lastVoiceTimestampNs = Atomic<UInt64>(0)

    func setRequest(_ req: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = req
        lock.unlock()
    }

    func setSenseVoiceCallback(_ cb: (@Sendable ([Float]) -> Void)?) {
        lock.lock()
        senseVoiceWindowCallback = cb
        senseVoiceBuffer.removeAll(keepingCapacity: true)
        senseVoiceSilenceMs = 0
        lock.unlock()
    }

    func setPlaybackActive(_ active: Bool) {
        isPlaybackActiveFlag.store(active, ordering: .relaxed)
    }

    /// Milliseconds elapsed since VAD last detected dialogue energy.
    var msSinceLastVoice: Double {
        let last = lastVoiceTimestampNs.load(ordering: .relaxed)
        guard last > 0 else { return 0 }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= last else { return 0 }
        return Double(now - last) / 1_000_000.0
    }

    private let isDrainingActive = Atomic<Bool>(false)

    func startDraining(ring: SpeechAudioRingBuffer) {
        stopDraining()
        lock.lock()
        boundRing = ring
        senseVoiceBuffer.removeAll(keepingCapacity: true)
        senseVoiceSilenceMs = 0
        lock.unlock()
        isDrainingActive.store(true, ordering: .relaxed)
        vadHangoverRemainingMs = 1_200
        lastVoiceTimestampNs.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)

        let timer = DispatchSource.makeTimerSource(queue: drainQueue)
        timer.schedule(deadline: .now() + .milliseconds(40), repeating: .milliseconds(40), leeway: .milliseconds(8))
        timer.setEventHandler { [weak self] in
            self?.drainOnce()
        }
        lock.lock()
        drainTimer = timer
        lock.unlock()
        timer.resume()
    }

    /// Non-blocking drain teardown (safe to call synchronously on MainActor during swipe or willResignActive!).
    func stopDraining() {
        isDrainingActive.store(false, ordering: .relaxed)
        lock.lock()
        let oldTimer = drainTimer
        drainTimer = nil
        boundRing = nil
        senseVoiceWindowCallback = nil
        senseVoiceBuffer.removeAll(keepingCapacity: false)
        lock.unlock()
        oldTimer?.cancel()
    }

    private func feedSenseVoiceIfActive(samples: ArraySlice<Float>, rms: Float, chunkMs: Double) {
        lock.lock()
        let cb = senseVoiceWindowCallback
        lock.unlock()
        guard let cb else { return }

        var readyWindow: [Float]? = nil
        lock.lock()
        if rms > 0.0045 {
            senseVoiceBuffer.append(contentsOf: samples)
            senseVoiceSilenceMs = 0
            if senseVoiceBuffer.count >= 51_200 { // 3.2s max utterance chunk
                readyWindow = senseVoiceBuffer
                senseVoiceBuffer = Array(senseVoiceBuffer.suffix(3_200))
            }
        } else if !senseVoiceBuffer.isEmpty {
            senseVoiceBuffer.append(contentsOf: samples)
            senseVoiceSilenceMs += chunkMs
            if senseVoiceSilenceMs >= 340 && senseVoiceBuffer.count >= 12_800 {
                readyWindow = senseVoiceBuffer
                senseVoiceBuffer.removeAll(keepingCapacity: true)
                senseVoiceSilenceMs = 0
            } else if senseVoiceSilenceMs >= 900 {
                senseVoiceBuffer.removeAll(keepingCapacity: true)
                senseVoiceSilenceMs = 0
            }
        }
        lock.unlock()
        if let readyWindow {
            cb(readyWindow)
        }
    }

    private func drainOnce() {
        guard isDrainingActive.load(ordering: .relaxed) else { return }
        lock.lock()
        let ring = boundRing
        lock.unlock()
        guard let ring else { return }
        let (count, sr) = ring.read(into: &rawScratch, maxCount: 8192)
        guard count > 0, sr >= 8_000 else { return }

        // Pause gate: discard buffered audio while video is paused so Apple Speech never stalls or hallucinates.
        guard isPlaybackActiveFlag.load(ordering: .relaxed) else { return }

        // Downsample linearly to 16kHz mono (optimal for Apple Speech & SenseVoice ONNX).
        let outCount: Int
        if abs(sr - targetSampleRate) < 100 {
            outCount = min(count, downsampledScratch.count)
            for i in 0..<outCount {
                downsampledScratch[i] = rawScratch[i]
            }
        } else {
            let ratio = sr / targetSampleRate
            let projected = max(1, Int(Double(count) / ratio))
            outCount = min(projected, downsampledScratch.count)
            let maxIdx = count - 1
            for i in 0..<outCount {
                let srcPos = Double(i) * ratio
                let idx0 = min(maxIdx, Int(srcPos))
                let idx1 = min(maxIdx, idx0 + 1)
                let frac = Float(srcPos - Double(idx0))
                downsampledScratch[i] = rawScratch[idx0] * (1.0 - frac) + rawScratch[idx1] * frac
            }
        }
        guard outCount > 0 else { return }

        var sumSq: Float = 0
        for i in 0..<outCount {
            let s = downsampledScratch[i]
            sumSq += s * s
        }
        let rms = sqrt(sumSq / Float(outCount))
        let chunkMs = (Double(outCount) / targetSampleRate) * 1000.0
        let slice = downsampledScratch[0..<outCount]
        if rms > 0.0045 {
            SharedRecentVoiceBuffer.shared.record(slice: slice)
        }
        feedSenseVoiceIfActive(samples: slice, rms: rms, chunkMs: chunkMs)

        if rms > 0.0045 {
            vadHangoverRemainingMs = 1_200
            lastVoiceTimestampNs.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
        } else if vadHangoverRemainingMs > 0 {
            vadHangoverRemainingMs = max(0, vadHangoverRemainingMs - chunkMs)
        } else {
            return
        }

        lock.lock()
        let activeReq = request
        lock.unlock()
        guard let activeReq, let fmt = targetFormat,
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(outCount)) else {
            return
        }
        pcm.frameLength = AVAudioFrameCount(outCount)
        if let ch = pcm.floatChannelData?[0] {
            downsampledScratch.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    ch.update(from: base, count: outCount)
                }
            }
        }
        activeReq.append(pcm)
    }

    func append(pcmBuffer: AVAudioPCMBuffer) {
        guard isPlaybackActiveFlag.load(ordering: .relaxed) else { return }
        if let ch = pcmBuffer.floatChannelData?[0] {
            let n = Int(pcmBuffer.frameLength)
            if n > 0 {
                let sr = max(8_000, pcmBuffer.format.sampleRate)
                let ratio = sr / targetSampleRate
                let outCount = max(1, min(4096, Int(Double(n) / ratio)))
                var down = [Float](repeating: 0, count: outCount)
                var sumSq: Float = 0
                for i in 0..<outCount {
                    let idx = min(n - 1, Int(Double(i) * ratio))
                    let s = ch[idx]
                    down[i] = s
                    sumSq += s * s
                }
                let rms = sqrt(sumSq / Float(outCount))
                if rms > 0.0045 {
                    lastVoiceTimestampNs.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
                    SharedRecentVoiceBuffer.shared.record(slice: down[0..<outCount])
                }
                let chunkMs = (Double(outCount) / targetSampleRate) * 1000.0
                feedSenseVoiceIfActive(samples: down[0..<outCount], rms: rms, chunkMs: chunkMs)
            }
        }
        lock.lock()
        let activeReq = request
        lock.unlock()
        activeReq?.append(pcmBuffer)
    }
}

@MainActor
@Observable
final class LiveAudioSubtitleEngine {
    var isRunning = false
    var isExtractingWhisper = false
    var mode: LiveSTTMode = .internalAudioTap
    var language: LiveSTTLanguage = .japanese
    var autoTranslateToVietnamese = false
    var translationEngine: LiveSTTTranslationEngine = .aiHybrid
    var isUsingAIForCurrentCaption = false
    var statusMessage: String? = nil
    var liveText: String = ""
    var translatedLiveText: String = ""
    var generatedCues: [SubtitleCue] = []

    var displayCaption: (primary: String, secondary: String?)? {
        let orig = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return nil }
        if autoTranslateToVietnamese && language != .vietnamese {
            let vi = translatedLiveText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vi.isEmpty {
                return (primary: vi, secondary: orig)
            }
        }
        return (primary: orig, secondary: nil)
    }

    @ObservationIgnored private let feeder = SpeechRequestFeeder()
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var activeTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var rotationTask: Task<Void, Never>?
    @ObservationIgnored private var watchdogTask: Task<Void, Never>?
    @ObservationIgnored private var captionTTLTask: Task<Void, Never>?
    @ObservationIgnored private var fastTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var aiTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var micEngine: AVAudioEngine?
    @ObservationIgnored private var lastTranslatedSource: String = ""
    @ObservationIgnored private var sessionToken: UInt64 = 0
    @ObservationIgnored private var windowToken: UInt64 = 0
    @ObservationIgnored private var windowStartedAt: Date = .distantPast
    @ObservationIgnored private var consecutiveErrorCount: Int = 0
    @ObservationIgnored private var translationSeqID: UInt64 = 0
    @ObservationIgnored private var lastAppliedAISeqID: UInt64 = 0
    @ObservationIgnored private var recentTranslationHistory: [(source: String, translated: String)] = []
    @ObservationIgnored private var timeProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var playingProvider: (@MainActor () -> Bool)?
    @ObservationIgnored private var translationContextProvider: (@MainActor () -> LiveSTTTranslationContext)?
    @ObservationIgnored var allowMicrophoneFallback: Bool = true
    @ObservationIgnored var sessionOwner: AudioSessionOwner = .cinema
    @ObservationIgnored private weak var boundDSP: CinemaAudioDSPProcessor?
    @ObservationIgnored private var usedMicrophoneAudioSession = false
    @ObservationIgnored private var notificationObservers: [NSObjectProtocol] = []
    @ObservationIgnored private nonisolated(unsafe) var resignObserver: NSObjectProtocol?

    init() {
        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Synchronously release .playAndRecord Mic session BEFORE entering background/PiP so Video PiP is never blocked!
            MainActor.assumeIsolated {
                guard let self, self.usedMicrophoneAudioSession || self.micEngine != nil else { return }
                self.stop(dsp: self.boundDSP)
            }
        }
    }

    deinit {
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    /// Updates playback state gate from CinemaPlayerView's play/pause transitions.
    func setPlaybackActive(_ playing: Bool) {
        feeder.setPlaybackActive(playing)
    }

    /// Configures live translation context provider (AI config + story glossary/pronouns + movie title).
    func setTranslationContextProvider(_ provider: (@MainActor () -> LiveSTTTranslationContext)?) {
        translationContextProvider = provider
    }

    /// Resets session & accumulated cues when switching to a new movie/episode.
    func resetForNewMedia(dsp: CinemaAudioDSPProcessor?) {
        stop(dsp: dsp)
        generatedCues = []
        recentTranslationHistory = []
        statusMessage = nil
    }

    // MARK: - Pure Testable Helpers

    /// Selects the effective translation path based on user preference and whether an AI provider is configured.
    nonisolated static func resolveEffectiveTranslationEngine(
        preferred: LiveSTTTranslationEngine,
        hasConfiguredAI: Bool
    ) -> LiveSTTTranslationEngine {
        switch preferred {
        case .googleFast:
            return .googleFast
        case .ai:
            return hasConfiguredAI ? .ai : .googleFast
        case .aiHybrid:
            return hasConfiguredAI ? .aiHybrid : .googleFast
        }
    }

    /// Computes bounded exponential backoff delay (seconds) for recognition recovery.
    nonisolated static func backoffDelaySeconds(consecutiveErrors: Int) -> Double {
        switch consecutiveErrors {
        case ...1: return 0.4
        case 2: return 1.2
        default: return 3.0
        }
    }

    /// Builds a valid 16-bit mono PCM WAV buffer in a single contiguous allocation (zero per-sample Data allocs).
    nonisolated static func buildWAVData(monoSamples: [Float], sampleRate: Int = 16_000) -> Data {
        let safeRate = max(8_000, sampleRate)
        let pcmByteCount = monoSamples.count * 2
        let totalSize = 44 + pcmByteCount
        var wav = Data(count: totalSize)
        wav.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            func writeASCII(_ s: StaticString, at offset: Int) {
                s.withUTF8Buffer { bytes in
                    base.advanced(by: offset).copyMemory(from: bytes.baseAddress!, byteCount: bytes.count)
                }
            }
            func writeLE32(_ value: UInt32, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { src in
                    base.advanced(by: offset).copyMemory(from: src.baseAddress!, byteCount: 4)
                }
            }
            func writeLE16(_ value: UInt16, at offset: Int) {
                var le = value.littleEndian
                withUnsafeBytes(of: &le) { src in
                    base.advanced(by: offset).copyMemory(from: src.baseAddress!, byteCount: 2)
                }
            }

            writeASCII("RIFF", at: 0)
            writeLE32(UInt32(36 + pcmByteCount), at: 4)
            writeASCII("WAVE", at: 8)
            writeASCII("fmt ", at: 12)
            writeLE32(16, at: 16)
            writeLE16(1, at: 20) // PCM
            writeLE16(1, at: 22) // Mono
            writeLE32(UInt32(safeRate), at: 24)
            writeLE32(UInt32(safeRate * 2), at: 28)
            writeLE16(2, at: 32)
            writeLE16(16, at: 34)
            writeASCII("data", at: 36)
            writeLE32(UInt32(pcmByteCount), at: 40)

            let pcmPtr = base.advanced(by: 44).assumingMemoryBound(to: Int16.self)
            for i in 0..<monoSamples.count {
                let s = monoSamples[i]
                let clamped = max(-1.0, min(1.0, s.isFinite ? s : 0))
                pcmPtr[i] = Int16((clamped * Float(Int16.max)).rounded()).littleEndian
            }
        }
        return wav
    }

    static func mergeLiveCue(
        existing: [SubtitleCue],
        text: String,
        at time: Double,
        minDuration: Double = 2.6
    ) -> [SubtitleCue] {
        let clean = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return existing }

        var out = existing
        let safeTime = max(0, time)
        let dur = max(0.8, minDuration)

        if let lastIdx = out.indices.last {
            if out[lastIdx].text == clean && abs(safeTime - out[lastIdx].start) < dur {
                out[lastIdx].end = max(out[lastIdx].end, safeTime + dur)
                return out
            }
            if out[lastIdx].end > safeTime && safeTime > out[lastIdx].start {
                out[lastIdx].end = max(out[lastIdx].start + 0.35, safeTime)
            }
        }
        let nextID = (out.last?.id ?? 0) + 1
        out.append(SubtitleCue(id: nextID, start: safeTime, end: safeTime + dur, text: clean))
        return out
    }

    /// Exports accumulated live cues as standard UTF-8 `.srt` text.
    nonisolated static func formatSRT(cues: [SubtitleCue]) -> String {
        func stamp(_ seconds: Double) -> String {
            let safe = max(0, seconds)
            let totalMs = Int((safe * 1000.0).rounded())
            let hrs = totalMs / 3_600_000
            let mins = (totalMs % 3_600_000) / 60_000
            let secs = (totalMs % 60_000) / 1000
            let ms = totalMs % 1000
            return String(format: "%02d:%02d:%02d,%03d", hrs, mins, secs, ms)
        }
        return cues.enumerated().map { idx, cue in
            "\(idx + 1)\n\(stamp(cue.start)) --> \(stamp(cue.end))\n\(cue.text)"
        }.joined(separator: "\n\n")
    }

    func exportGeneratedSRT() -> String {
        Self.formatSRT(cues: generatedCues)
    }

    private var canUseSenseVoiceForCurrentLanguage: Bool {
        guard LocalAIModelManager.shared.installedPackIDs.contains("sensevoice-stt-int8") else {
            return false
        }
        switch language {
        case .japanese, .english, .korean, .chinese:
            return true
        default:
            return false
        }
    }

    private func attachSenseVoiceLiveStream(token: UInt64) {
        let langCode = language.rawValue
        feeder.setSenseVoiceCallback { [weak self] window in
            Task {
                guard let text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                    samples16kMono: window,
                    languageCode: langCode
                ), !text.isEmpty else {
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self, self.sessionToken == token, self.isRunning else { return }
                    self.handleTranscriptUpdate(text, isFinal: true)
                }
            }
        }
    }

    // MARK: - Live AVPlayer Internal PCM Tap STT (Zero Microphone Needed)

    func startInternalAudioTap(
        dsp: CinemaAudioDSPProcessor,
        isPlaying: (@MainActor () -> Bool)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        mode = .internalAudioTap
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        feeder.setPlaybackActive(isPlaying?() ?? true)

        if canUseSenseVoiceForCurrentLanguage {
            isRunning = true
            consecutiveErrorCount = 0
            let vadTag = LocalAIModelManager.shared.installedPackIDs.contains("silero-vad-onnx") ? " + Silero VAD" : ""
            statusMessage = "SenseVoice AI Cục bộ\(vadTag) (\(language.title))…"
            sessionToken &+= 1
            let token = sessionToken
            dsp.setSpeechCaptureEnabled(true)
            attachSenseVoiceLiveStream(token: token)
            feeder.startDraining(ring: dsp.speechRing)
            installAudioSessionObservers()
            startTapHealthWatchdog(token: token, dsp: dsp)
            return
        }

        guard await ensureSpeechAuthorization() else {
            statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
            return
        }
        let loc = Locale(identifier: language.rawValue)
        guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
            statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
            return
        }
        rec.defaultTaskHint = .dictation
        recognizer = rec
        isRunning = true
        consecutiveErrorCount = 0
        let onDeviceTag = rec.supportsOnDeviceRecognition ? " · On-Device" : ""
        statusMessage = "Đang nghe âm thanh gốc (\(language.title)\(onDeviceTag))…"
        sessionToken &+= 1
        let token = sessionToken

        dsp.setSpeechCaptureEnabled(true)
        feeder.startDraining(ring: dsp.speechRing)
        installAudioSessionObservers()

        beginRecognitionWindow(token: token, gracefulClosePrevious: false)
        startSessionRotationLoop(token: token)
        startTapHealthWatchdog(token: token, dsp: dsp)
    }

    // MARK: - Live VLC / HLS Microphone Fallback STT

    func startMicrophoneFallback(
        dsp: CinemaAudioDSPProcessor?,
        isPlaying: (@MainActor () -> Bool)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        mode = .microphoneFallback
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        feeder.setPlaybackActive(isPlaying?() ?? true)

        let useSenseVoice = canUseSenseVoiceForCurrentLanguage
        if !useSenseVoice {
            guard await ensureSpeechAuthorization() else {
                statusMessage = "Chưa cấp quyền Nhận dạng giọng nói"
                return
            }
        }
        let micOK = await ensureMicrophoneAuthorization()
        guard micOK else {
            statusMessage = "Chưa cấp quyền Micro cho luồng này"
            return
        }
        if !useSenseVoice {
            let loc = Locale(identifier: language.rawValue)
            guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
                statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
                return
            }
            rec.defaultTaskHint = .dictation
            recognizer = rec
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            usedMicrophoneAudioSession = true

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0 && format.channelCount > 0 else {
                stop(dsp: dsp)
                statusMessage = "Micro chưa sẵn sàng (tần số mẫu 0 Hz)"
                return
            }
            let localFeeder = feeder
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { buf, _ in
                localFeeder.append(pcmBuffer: buf)
            }
            engine.prepare()
            try engine.start()
            micEngine = engine
            isRunning = true
            consecutiveErrorCount = 0

            let headphoneHint = Self.isHeadphoneOutputActive() ? " (đang cắm tai nghe — Micro khó nghe loa)" : ""
            sessionToken &+= 1
            let token = sessionToken
            installAudioSessionObservers()
            if useSenseVoice {
                statusMessage = "SenseVoice AI qua Micro (\(language.title))\(headphoneHint)"
                attachSenseVoiceLiveStream(token: token)
            } else {
                statusMessage = "Đang nghe qua Micro (\(language.title))\(headphoneHint)"
                beginRecognitionWindow(token: token, gracefulClosePrevious: false)
                startSessionRotationLoop(token: token)
            }
        } catch {
            stop(dsp: dsp)
            statusMessage = "Không khởi tạo được Micro: \(error.localizedDescription)"
        }
    }

    // MARK: - Local File Whisper / SenseVoice Offline SRT Extraction

    func transcribeLocalFileWithWhisper(url: URL, config: AIGatewayConfig) async -> [SubtitleCue] {
        guard url.isFileURL else {
            statusMessage = "Trích xuất phụ đề hỗ trợ tệp ngoại tuyến / đã tải về"
            return []
        }
        isExtractingWhisper = true
        defer { isExtractingWhisper = false }
        let useSenseVoice = canUseSenseVoiceForCurrentLanguage
            && (config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || config.provider.isLocal)
        statusMessage = useSenseVoice ? "Đang tạo phụ đề bằng SenseVoice AI Cục bộ…" : "Đang tách âm thanh sang Whisper…"

        guard let samples = await Self.extractPCMMonoSamples(from: url, targetSampleRate: 16_000, maxSeconds: 180),
              !samples.isEmpty else {
            statusMessage = "Không đọc được track âm thanh từ tệp"
            return []
        }

        if useSenseVoice {
            var cues: [SubtitleCue] = []
            let chunkSamples = 4 * 16_000 // 4.0s chunks
            var offset = 0
            let langCode = language.rawValue
            while offset < samples.count && !Task.isCancelled {
                let end = min(samples.count, offset + chunkSamples)
                let slice = Array(samples[offset..<end])
                let startSec = Double(offset) / 16_000.0
                let durSec = Double(end - offset) / 16_000.0
                if let text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(samples16kMono: slice, languageCode: langCode),
                   !text.isEmpty {
                    cues.append(SubtitleCue(id: cues.count + 1, start: startSec, end: startSec + max(1.0, durSec), text: text))
                }
                offset = end
            }
            if cues.isEmpty {
                statusMessage = "SenseVoice không phát hiện lời thoại trong đoạn đầu"
            } else {
                generatedCues = cues
                statusMessage = "SenseVoice AI đã tạo \(cues.count) câu phụ đề offline"
            }
            return cues
        }

        let wav = await Task.detached(priority: .userInitiated) {
            Self.buildWAVData(monoSamples: samples, sampleRate: 16_000)
        }.value
        do {
            let srt = try await AIGatewayClient.shared.transcribeAudio(wavData: wav, language: language.rawValue, using: config)
            let cues = SubtitleParser.parse(srt)
            if cues.isEmpty {
                statusMessage = "Whisper không nhận được lời thoại"
            } else {
                generatedCues = cues
                statusMessage = "Whisper đã tạo \(cues.count) câu phụ đề"
            }
            return cues
        } catch {
            statusMessage = "Lỗi Whisper: \(error.localizedDescription)"
            return []
        }
    }

    func stop(dsp: CinemaAudioDSPProcessor?) {
        sessionToken &+= 1
        windowToken &+= 1
        dsp?.setSpeechCaptureEnabled(false)
        boundDSP?.setSpeechCaptureEnabled(false)
        feeder.stopDraining()
        rotationTask?.cancel()
        rotationTask = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        captionTTLTask?.cancel()
        captionTTLTask = nil
        fastTranslateTask?.cancel()
        fastTranslateTask = nil
        aiTranslateTask?.cancel()
        aiTranslateTask = nil
        removeAudioSessionObservers()

        if let engine = micEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            micEngine = nil
        }
        feeder.setRequest(nil)
        activeRequest?.endAudio()
        activeRequest = nil
        activeTask?.cancel()
        activeTask = nil
        recognizer = nil
        isRunning = false
        isUsingAIForCurrentCaption = false
        consecutiveErrorCount = 0
        liveText = ""
        translatedLiveText = ""
        lastTranslatedSource = ""

        if usedMicrophoneAudioSession {
            usedMicrophoneAudioSession = false
            AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: sessionOwner)
        }
    }

    // MARK: - Tap-Health Watchdog (HLS / Unsupported Audio Tap Auto-Fallback)

    private func startTapHealthWatchdog(token: UInt64, dsp: CinemaAudioDSPProcessor) {
        watchdogTask?.cancel()
        let startFrames = dsp.speechFramesCaptured
        watchdogTask = Task { @MainActor [weak self] in
            // Give AVPlayer 2.5s of active playback to deliver PCM frames into MTAudioProcessingTap.
            try? await Task.sleep(for: .milliseconds(2500))
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning, self.mode == .internalAudioTap else { return }
            let playing = self.playingProvider?() ?? true
            guard playing else { return }
            if dsp.speechFramesCaptured == startFrames {
                if !self.allowMicrophoneFallback {
                    self.statusMessage = "Đang bật Thuyết minh — không dùng Micro để tránh vòng lặp tiếng"
                } else if Self.isHeadphoneOutputActive() {
                    self.statusMessage = "Luồng HLS không hỗ trợ tách âm nội bộ — hãy rút tai nghe để dùng Micro hoặc nạp phụ đề"
                } else {
                    self.statusMessage = "Luồng không xuất PCM nội bộ — tự động chuyển sang Micro…"
                    let tp = self.timeProvider ?? { 0 }
                    let pp = self.playingProvider
                    await self.startMicrophoneFallback(dsp: dsp, isPlaying: pp, getCurrentTime: tp)
                }
            }
        }
    }

    private static func isHeadphoneOutputActive() -> Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        for out in outputs {
            switch out.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                return true
            default:
                continue
            }
        }
        return false
    }

    // MARK: - Audio Session Interruption & Route Observers

    private func installAudioSessionObservers() {
        removeAudioSessionObservers()
        let nc = NotificationCenter.default
        let intrObs = nc.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            let typeRaw = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber)?.uintValue
            let optRaw = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? NSNumber)?.uintValue ?? 0
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                if type == .began {
                    self.feeder.setPlaybackActive(false)
                } else if type == .ended {
                    let shouldResume = AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume)
                    self.feeder.setPlaybackActive(shouldResume || (self.playingProvider?() ?? true))
                    if self.mode == .microphoneFallback, let engine = self.micEngine, !engine.isRunning {
                        try? engine.start()
                    }
                    self.beginRecognitionWindow(token: self.sessionToken, gracefulClosePrevious: true)
                }
            }
        }
        let routeObs = nc.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning, self.mode == .microphoneFallback else { return }
                if Self.isHeadphoneOutputActive() {
                    self.statusMessage = "Đang dùng Micro (\(self.language.title)) — đang cắm tai nghe nên khó thu loa"
                } else {
                    self.statusMessage = "Đang nghe qua Micro (\(self.language.title))…"
                }
            }
        }
        notificationObservers = [intrObs, routeObs]
    }

    private func removeAudioSessionObservers() {
        let nc = NotificationCenter.default
        for obs in notificationObservers {
            nc.removeObserver(obs)
        }
        notificationObservers.removeAll()
    }

    // MARK: - Internal Session & Smooth Window Rotation (Per-Window Token Isolation)

    private func beginRecognitionWindow(token: UInt64, gracefulClosePrevious: Bool) {
        guard token == sessionToken, isRunning, let recognizer else { return }

        // Increment per-window token BEFORE closing previous task so its late cancellation error is 100% ignored!
        windowToken &+= 1
        let wToken = windowToken
        windowStartedAt = Date()

        let previousRequest = activeRequest
        let previousTask = activeTask
        activeRequest = nil
        activeTask = nil

        if gracefulClosePrevious {
            previousRequest?.endAudio()
            previousTask?.finish()
        } else {
            previousRequest?.endAudio()
            previousTask?.cancel()
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        if #available(iOS 16.0, *) {
            req.addsPunctuation = true
        }
        activeRequest = req
        feeder.setRequest(req)

        activeTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self else { return }
            let transcript = result?.bestTranscription.formattedString ?? ""
            let isFinal = result?.isFinal ?? false
            let hasError = error != nil
            Task { @MainActor [weak self] in
                guard let self,
                      self.sessionToken == token,
                      self.windowToken == wToken,
                      self.isRunning else { return }

                if !transcript.isEmpty {
                    self.consecutiveErrorCount = 0
                    self.handleTranscriptUpdate(transcript, isFinal: isFinal)
                }

                if isFinal {
                    self.consecutiveErrorCount = 0
                    try? await Task.sleep(for: .milliseconds(120))
                    guard self.sessionToken == token,
                          self.windowToken == wToken,
                          self.isRunning else { return }
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: false)
                } else if hasError {
                    self.consecutiveErrorCount += 1
                    let delaySec = Self.backoffDelaySeconds(consecutiveErrors: self.consecutiveErrorCount)
                    try? await Task.sleep(for: .milliseconds(Int(delaySec * 1000)))
                    guard self.sessionToken == token,
                          self.windowToken == wToken,
                          self.isRunning else { return }
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: false)
                }
            }
        }
    }

    private func startSessionRotationLoop(token: UInt64) {
        rotationTask?.cancel()
        rotationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { break }
                if let playing = self.playingProvider?() {
                    self.feeder.setPlaybackActive(playing)
                }
                let age = Date().timeIntervalSince(self.windowStartedAt)
                // Prefer rotating on a natural silence pause between 32s and 48s; hard-rotate before Apple's 60s cutoff.
                let naturalPause = age >= 32 && self.feeder.msSinceLastVoice >= 650
                if naturalPause || age >= 48 {
                    self.beginRecognitionWindow(token: token, gracefulClosePrevious: true)
                }
            }
        }
    }

    private func scheduleCaptionTTL(token: UInt64) {
        captionTTLTask?.cancel()
        captionTTLTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(4500))
            guard let self, !Task.isCancelled, self.sessionToken == token else { return }
            self.liveText = ""
            self.translatedLiveText = ""
        }
    }

    private func handleTranscriptUpdate(_ transcript: String, isFinal: Bool) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Keep the latest ~2 clauses so captions fit neatly across two lines
        let displaySlice: String = {
            if trimmed.count <= 96 { return trimmed }
            let tail = trimmed.suffix(96)
            if let spaceIdx = tail.firstIndex(where: { $0 == " " || $0 == "、" || $0 == "。" || $0 == "," || $0 == "." }) {
                let after = tail[tail.index(after: spaceIdx)...].trimmingCharacters(in: .whitespaces)
                if !after.isEmpty { return after }
            }
            return String(tail)
        }()

        liveText = displaySlice
        scheduleCaptionTTL(token: sessionToken)

        if isFinal {
            let nowTime = timeProvider?() ?? 0
            let cueText = (autoTranslateToVietnamese && language != .vietnamese && !translatedLiveText.isEmpty)
                ? translatedLiveText
                : displaySlice
            generatedCues = Self.mergeLiveCue(existing: generatedCues, text: cueText, at: nowTime)
        }

        guard autoTranslateToVietnamese && language != .vietnamese else {
            translatedLiveText = ""
            isUsingAIForCurrentCaption = false
            return
        }
        guard displaySlice != lastTranslatedSource || isFinal else { return }
        lastTranslatedSource = displaySlice
        scheduleLiveTranslation(for: displaySlice, isFinal: isFinal)
    }

    private func scheduleLiveTranslation(for phrase: String, isFinal: Bool) {
        translationSeqID &+= 1
        let seqID = translationSeqID
        let token = sessionToken
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effectiveEngine = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )
        let sourceLangTitle = language.title
        let historySnap = recentTranslationHistory

        fastTranslateTask?.cancel()
        if effectiveEngine == .googleFast || effectiveEngine == .aiHybrid {
            let debounceMs: Int = isFinal ? 30 : 140
            fastTranslateTask = Task { @MainActor [weak self] in
                if debounceMs > 0 {
                    try? await Task.sleep(for: .milliseconds(debounceMs))
                }
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }
                if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
                   let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !first.isEmpty {
                    // Never overwrite a newer AI refinement with a slower Google draft!
                    guard !Task.isCancelled, self.sessionToken == token, seqID >= self.lastAppliedAISeqID else { return }
                    self.translatedLiveText = first
                    self.isUsingAIForCurrentCaption = false
                    if effectiveEngine == .googleFast && isFinal {
                        self.recordTranslationHistory(source: phrase, translated: first)
                    }
                }
            }
        }

        aiTranslateTask?.cancel()
        if effectiveEngine == .ai || effectiveEngine == .aiHybrid {
            let looksCompleteClause = isFinal
                || phrase.hasSuffix(".") || phrase.hasSuffix("?") || phrase.hasSuffix("!")
                || phrase.hasSuffix("。") || phrase.hasSuffix("？") || phrase.hasSuffix("！")
                || phrase.count >= 28
            let aiDebounceMs: Int = isFinal ? 40 : (looksCompleteClause ? 280 : 520)

            aiTranslateTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(aiDebounceMs))
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }
                do {
                    let translated = try await AIGatewayClient.shared.translateLiveSubtitle(
                        phrase: phrase,
                        sourceLanguage: sourceLangTitle,
                        movieTitle: ctx.movieTitle,
                        context: ctx.storyContext,
                        recentHistory: historySnap,
                        using: ctx.aiConfig
                    )
                    let clean = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !Task.isCancelled,
                          self.sessionToken == token,
                          !clean.isEmpty,
                          seqID >= self.lastAppliedAISeqID else { return }
                    self.lastAppliedAISeqID = seqID
                    self.translatedLiveText = clean
                    self.isUsingAIForCurrentCaption = true
                    if isFinal || looksCompleteClause {
                        self.recordTranslationHistory(source: phrase, translated: clean)
                    }
                    if isFinal {
                        let nowTime = self.timeProvider?() ?? 0
                        self.generatedCues = Self.mergeLiveCue(existing: self.generatedCues, text: clean, at: nowTime)
                    }
                } catch {
                    // In pure `.ai` mode, gracefully fall back to Google if AI hits a temporary rate-limit/timeout
                    if effectiveEngine == .ai,
                       let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
                       let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !first.isEmpty,
                       !Task.isCancelled, self.sessionToken == token, seqID >= self.lastAppliedAISeqID {
                        self.translatedLiveText = first
                        self.isUsingAIForCurrentCaption = false
                    }
                }
            }
        }
    }

    private func recordTranslationHistory(source: String, translated: String) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty else { return }
        if recentTranslationHistory.last?.source == s {
            recentTranslationHistory[recentTranslationHistory.count - 1] = (s, t)
        } else {
            recentTranslationHistory.append((s, t))
            if recentTranslationHistory.count > 6 {
                recentTranslationHistory.removeFirst(recentTranslationHistory.count - 6)
            }
        }
    }

    private func ensureSpeechAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status == .authorized)
            }
        }
    }

    private func ensureMicrophoneAuthorization() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    private nonisolated static func extractPCMMonoSamples(
        from url: URL,
        targetSampleRate: Double,
        maxSeconds: Double
    ) async -> [Float]? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        if maxSeconds > 0 {
            reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: maxSeconds, preferredTimescale: 600))
        }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: targetSampleRate,
            AVNumberOfChannelsKey: 1
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        var samples: [Float] = []
        samples.reserveCapacity(Int(targetSampleRate * 30))
        let maxCount = Int(targetSampleRate * maxSeconds)
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            var length = 0
            var dataPtr: UnsafeMutablePointer<Int8>?
            CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPtr)
            if let dataPtr, length >= 4 {
                let floatCount = length / MemoryLayout<Float>.size
                dataPtr.withMemoryRebound(to: Float.self, capacity: floatCount) { fPtr in
                    let remain = maxCount - samples.count
                    if remain > 0 {
                        let take = min(remain, floatCount)
                        samples.append(contentsOf: UnsafeBufferPointer(start: fPtr, count: take))
                    }
                }
            }
            CMSampleBufferInvalidate(sampleBuffer)
            if samples.count >= maxCount { break }
        }
        return samples
    }
}
