import AVFoundation
import Foundation
import Observation
import Speech

// MARK: - Live Audio-to-Subtitle Speech-to-Text Engine (AVPlayer Internal Tap + Mic VLC Fallback + Whisper)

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

/// Thread-safe feeder forwarding Float32 mono audio buffers into the active `SFSpeechAudioBufferRecognitionRequest`.
private final class SpeechRequestFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var cachedFormat: AVAudioFormat?
    private var cachedSampleRate: Double = 0

    func setRequest(_ req: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = req
        lock.unlock()
    }

    func append(monoSamples: [Float], sampleRate: Double) {
        guard !monoSamples.isEmpty, sampleRate > 4000 else { return }
        lock.lock()
        let activeReq = request
        guard let activeReq else {
            lock.unlock()
            return
        }
        if cachedFormat == nil || abs(cachedSampleRate - sampleRate) > 1.0 {
            cachedFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)
            cachedSampleRate = sampleRate
        }
        let fmt = cachedFormat
        lock.unlock()

        guard let fmt,
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(monoSamples.count)) else {
            return
        }
        pcm.frameLength = AVAudioFrameCount(monoSamples.count)
        if let channel = pcm.floatChannelData?[0] {
            monoSamples.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    channel.update(from: base, count: monoSamples.count)
                }
            }
        }
        activeReq.append(pcm)
    }

    func append(pcmBuffer: AVAudioPCMBuffer) {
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
    @ObservationIgnored private var translateTask: Task<Void, Never>?
    @ObservationIgnored private var micEngine: AVAudioEngine?
    @ObservationIgnored private var lastTranslatedSource: String = ""
    @ObservationIgnored private var sessionToken: Int = 0
    @ObservationIgnored private var timeProvider: (@MainActor () -> Double)?

    // MARK: - Pure Testable Helpers

    static func buildWAVData(monoSamples: [Float], sampleRate: Int = 16_000) -> Data {
        let safeRate = max(8_000, sampleRate)
        let pcmByteCount = monoSamples.count * 2
        var wav = Data(capacity: 44 + pcmByteCount)
        func ascii(_ s: String) { wav.append(contentsOf: s.utf8) }
        func le32(_ v: UInt32) { var x = v.littleEndian; wav.append(Data(bytes: &x, count: 4)) }
        func le16(_ v: UInt16) { var x = v.littleEndian; wav.append(Data(bytes: &x, count: 2)) }

        ascii("RIFF")
        le32(UInt32(36 + pcmByteCount))
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1) // PCM
        le16(1) // Mono
        le32(UInt32(safeRate))
        le32(UInt32(safeRate * 2))
        le16(2)
        le16(16)
        ascii("data")
        le32(UInt32(pcmByteCount))

        for sample in monoSamples {
            let clamped = max(-1.0, min(1.0, sample.isFinite ? sample : 0))
            var int16 = Int16((clamped * Float(Int16.max)).rounded()).littleEndian
            wav.append(Data(bytes: &int16, count: 2))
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

    // MARK: - Live AVPlayer Internal PCM Tap STT (Zero Microphone Needed)

    func startInternalAudioTap(
        dsp: CinemaAudioDSPProcessor,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        mode = .internalAudioTap
        timeProvider = getCurrentTime
        guard await ensureSpeechAuthorization() else {
            statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
            return
        }
        let loc = Locale(identifier: language.rawValue)
        guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
            statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
            return
        }
        recognizer = rec
        isRunning = true
        statusMessage = "Đang nghe âm thanh gốc (\(language.title))…"
        sessionToken &+= 1
        let token = sessionToken

        let localFeeder = feeder
        dsp.setSpeechPCMSink { samples, sampleRate in
            localFeeder.append(monoSamples: samples, sampleRate: sampleRate)
        }

        beginRecognitionWindow(token: token)
        startSessionRotationLoop(token: token)
    }

    // MARK: - Live VLC Microphone Fallback STT

    func startMicrophoneFallback(
        dsp: CinemaAudioDSPProcessor?,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        mode = .microphoneFallback
        timeProvider = getCurrentTime
        guard await ensureSpeechAuthorization() else {
            statusMessage = "Chưa cấp quyền Nhận dạng giọng nói"
            return
        }
        let micOK = await ensureMicrophoneAuthorization()
        guard micOK else {
            statusMessage = "Chưa cấp quyền Micro cho luồng VLC"
            return
        }
        let loc = Locale(identifier: language.rawValue)
        guard let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable else {
            statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
            return
        }
        recognizer = rec

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers]
            )
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            let localFeeder = feeder
            input.installTap(onBus: 0, bufferSize: 2048, format: format) { buf, _ in
                localFeeder.append(pcmBuffer: buf)
            }
            engine.prepare()
            try engine.start()
            micEngine = engine
            isRunning = true
            statusMessage = "Đang nghe qua Micro (\(language.title))…"
            sessionToken &+= 1
            let token = sessionToken
            beginRecognitionWindow(token: token)
            startSessionRotationLoop(token: token)
        } catch {
            stop(dsp: dsp)
            statusMessage = "Không khởi tạo được Micro: \(error.localizedDescription)"
        }
    }

    // MARK: - Local File Whisper SRT Extraction

    func transcribeLocalFileWithWhisper(url: URL, config: AIGatewayConfig) async -> [SubtitleCue] {
        guard url.isFileURL else {
            statusMessage = "Whisper hỗ trợ tệp ngoại tuyến / đã tải về"
            return []
        }
        isExtractingWhisper = true
        defer { isExtractingWhisper = false }
        statusMessage = "Đang tách âm thanh sang Whisper…"

        guard let samples = await Self.extractPCMMonoSamples(from: url, targetSampleRate: 16_000, maxSeconds: 180),
              !samples.isEmpty else {
            statusMessage = "Không đọc được track âm thanh từ tệp"
            return []
        }
        let wav = Self.buildWAVData(monoSamples: samples, sampleRate: 16_000)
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
        dsp?.setSpeechPCMSink(nil)
        rotationTask?.cancel()
        rotationTask = nil
        translateTask?.cancel()
        translateTask = nil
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
        liveText = ""
        translatedLiveText = ""
        lastTranslatedSource = ""
    }

    // MARK: - Internal Session & Rotation

    private func beginRecognitionWindow(token: Int) {
        guard token == sessionToken, isRunning, let recognizer else { return }
        activeTask?.cancel()
        activeRequest?.endAudio()

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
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
                guard let self, self.sessionToken == token, self.isRunning else { return }
                if !transcript.isEmpty {
                    self.handleTranscriptUpdate(transcript, isFinal: isFinal)
                }
                if isFinal || hasError {
                    try? await Task.sleep(for: .milliseconds(160))
                    guard self.sessionToken == token, self.isRunning else { return }
                    self.beginRecognitionWindow(token: token)
                }
            }
        }
    }

    private func startSessionRotationLoop(token: Int) {
        rotationTask?.cancel()
        rotationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(45))
                guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { break }
                // Cleanly restart recognition before Apple's 60s on-device/server task limit cuts off audio
                self.beginRecognitionWindow(token: token)
            }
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
        if isFinal {
            let nowTime = timeProvider?() ?? 0
            generatedCues = Self.mergeLiveCue(existing: generatedCues, text: displaySlice, at: nowTime)
        }

        guard autoTranslateToVietnamese && language != .vietnamese else {
            translatedLiveText = ""
            return
        }
        guard displaySlice != lastTranslatedSource else { return }
        lastTranslatedSource = displaySlice
        scheduleLiveTranslation(for: displaySlice)
    }

    private func scheduleLiveTranslation(for phrase: String) {
        translateTask?.cancel()
        translateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard let self, !Task.isCancelled, self.isRunning else { return }
            if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
               let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
               !first.isEmpty {
                if !Task.isCancelled && self.liveText == phrase {
                    self.translatedLiveText = first
                }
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
