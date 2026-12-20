import AVFoundation
import Foundation
import Observation

/// Live Movie Subtitle Dubbing Driver supporting Offline `AVSpeechSynthesizer` and AI Gateway TTS
/// with 3-cue lookahead prefetching, automatic adaptive catch-up speed, and ducking callbacks.
@MainActor
@Observable
final class SubtitleTTSDriver {
    var isEnabled: Bool = false
    var useAI: Bool = false
    var baseRate: Double = 1.0
    var duckingGain: Float = 0.25
    var offlineVoiceID: String = ""
    var isSpeaking: Bool = false
    var lastError: String? = nil

    @ObservationIgnored var onDuckingChanged: (@MainActor (Float) -> Void)?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let delegateProxy = SpeechDelegateProxy()
    @ObservationIgnored private var audioPlayer: AVAudioPlayer?
    @ObservationIgnored private var aiSpeakTask: Task<Void, Never>?
    @ObservationIgnored private var activeGeneration: Int = 0
    @ObservationIgnored private var activeUtteranceID: ObjectIdentifier? = nil
    @ObservationIgnored private var activeAudioPlayerID: ObjectIdentifier? = nil
    @ObservationIgnored private var lastSpokenCueID: Int? = nil

    // Bounded LRU cache (max 24 audio clips) + in-flight dedup for AI lookahead prefetching
    @ObservationIgnored private var aiAudioCache: [String: Data] = [:]
    @ObservationIgnored private var aiAudioOrder: [String] = []
    @ObservationIgnored private var prefetchTasks: [String: Task<Void, Never>] = [:]

    init() {
        delegateProxy.onUtteranceEnded = { [weak self] uid in
            self?.handleUtteranceEnded(uid)
        }
        delegateProxy.onAudioPlayerEnded = { [weak self] pid in
            self?.handleAudioPlayerEnded(pid)
        }
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = delegateProxy
    }

    // MARK: - Pure Testable Helpers

    /// Strips SSA/ASS override blocks (`{\...}`), HTML/SRT tags (`<i>`, `<font...>`), and line breaks.
    nonisolated static func stripSubtitleMarkup(_ raw: String) -> String {
        let pre = raw
            .replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\n", with: " ")
        var out = ""
        out.reserveCapacity(pre.count)
        var inCurly = false
        var inAngle = false
        var lastWasSpace = true
        for ch in pre {
            if inCurly {
                if ch == "}" { inCurly = false }
                continue
            }
            if inAngle {
                if ch == ">" { inAngle = false }
                continue
            }
            if ch == "{" {
                inCurly = true
                continue
            }
            if ch == "<" {
                inAngle = true
                continue
            }
            if ch.isWhitespace || ch.isNewline {
                if !lastWasSpace {
                    out.append(" ")
                    lastWasSpace = true
                }
            } else {
                out.append(ch)
                lastWasSpace = false
            }
        }
        if out.last == " " { out.removeLast() }
        return out
    }

    /// Returns `true` only when stripped subtitle text contains actual verbal letters/digits and is not an untranslated error tag.
    nonisolated static func hasSpeakableVerbalContent(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("[Chưa dịch]") else { return false }
        return trimmed.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) })
    }

    /// Computes speech rate (clamped `0.5...2.0`) speeding up gently if a long cue would overrun its window.
    nonisolated static func adaptiveRate(baseRate: Double, text: String, durationSeconds: Double) -> Double {
        let clampedBase = min(2.0, max(0.5, baseRate))
        guard durationSeconds > 0.4, !text.isEmpty else { return clampedBase }
        let estimated = max(0.5, Double(text.count) / (15.0 * clampedBase))
        let window = durationSeconds * 0.92
        if estimated > window && window > 0.2 {
            let ratio = estimated / window
            return min(2.0, max(0.5, clampedBase * ratio))
        }
        return clampedBase
    }

    // MARK: - Playback Tick & Lifecycle Controls

    func update(
        currentTime: Double,
        cues: [SubtitleCue],
        translatedMap: [Int: String],
        displayMode: SubtitleDisplayMode,
        isPlaying: Bool,
        aiConfig: AIGatewayConfig?
    ) {
        if !isEnabled {
            if isSpeaking || aiSpeakTask != nil { stop() }
            return
        }
        guard !cues.isEmpty else { return }
        if !isPlaying {
            if isSpeaking || aiSpeakTask != nil { pause() }
            return
        }

        guard let idx = activeCueIndex(at: currentTime, in: cues) else { return }
        let cue = cues[idx]

        // Always prefetch up to 3 upcoming cues at low priority when using AI TTS
        if useAI, let cfg = aiConfig {
            prefetchUpcoming(from: idx + 1, cues: cues, translatedMap: translatedMap, displayMode: displayMode, config: cfg)
        }

        guard cue.id != lastSpokenCueID else { return }
        lastSpokenCueID = cue.id

        let chosenRaw = chosenText(for: cue, translatedMap: translatedMap, displayMode: displayMode)
        let clean = Self.stripSubtitleMarkup(chosenRaw)
        guard Self.hasSpeakableVerbalContent(clean) else { return }

        let remainingWindow = max(0.5, cue.end - currentTime)
        let rate = Self.adaptiveRate(baseRate: baseRate, text: clean, durationSeconds: remainingWindow)

        stopCurrentAudioOnly(restoreDuck: false)
        activeGeneration &+= 1
        let gen = activeGeneration
        isSpeaking = true
        lastError = nil
        onDuckingChanged?(duckingGain)

        if useAI, let cfg = aiConfig {
            speakAIOrFallback(
                cueID: cue.id,
                text: clean,
                rate: rate,
                config: cfg,
                generation: gen
            )
        } else {
            speakOffline(text: clean, rate: rate, generation: gen)
        }
    }

    @ObservationIgnored private var lastSpokenLiveKey: String? = nil

    /// Speaks a live streaming caption (from Live Audio STT or Live Hardsub OCR) using AI or Offline TTS.
    func speakLiveCaption(
        key: String,
        text: String,
        estimatedDuration: Double = 3.2,
        isPlaying: Bool,
        aiConfig: AIGatewayConfig?
    ) {
        if !isEnabled {
            if isSpeaking || aiSpeakTask != nil { stop() }
            return
        }
        if !isPlaying {
            if isSpeaking || aiSpeakTask != nil { pause() }
            return
        }
        let clean = Self.stripSubtitleMarkup(text)
        guard Self.hasSpeakableVerbalContent(clean), key != lastSpokenLiveKey else { return }
        lastSpokenLiveKey = key

        let rate = Self.adaptiveRate(baseRate: baseRate, text: clean, durationSeconds: max(0.8, estimatedDuration))
        stopCurrentAudioOnly(restoreDuck: false)
        activeGeneration &+= 1
        let gen = activeGeneration
        isSpeaking = true
        lastError = nil
        onDuckingChanged?(duckingGain)

        if useAI, let cfg = aiConfig {
            speakAIOrFallback(
                cueID: key.hashValue,
                text: clean,
                rate: rate,
                config: cfg,
                generation: gen
            )
        } else {
            speakOffline(text: clean, rate: rate, generation: gen)
        }
    }

    func handleSeek() {
        lastSpokenCueID = nil
        lastSpokenLiveKey = nil
        stopCurrentAudioOnly(restoreDuck: true)
    }

    func pause() {
        stopCurrentAudioOnly(restoreDuck: true)
    }

    func stop() {
        lastSpokenCueID = nil
        lastSpokenLiveKey = nil
        for (_, task) in prefetchTasks { task.cancel() }
        prefetchTasks.removeAll()
        stopCurrentAudioOnly(restoreDuck: true)
    }

    // MARK: - Internals

    private func activeCueIndex(at t: Double, in cues: [SubtitleCue]) -> Int? {
        var lo = 0
        var hi = cues.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let c = cues[mid]
            if t < c.start {
                hi = mid - 1
            } else if t > c.end {
                lo = mid + 1
            } else {
                return mid
            }
        }
        return nil
    }

    private func chosenText(for cue: SubtitleCue, translatedMap: [Int: String], displayMode: SubtitleDisplayMode) -> String {
        switch displayMode {
        case .original:
            return cue.text
        case .translated, .bilingual:
            if let trans = translatedMap[cue.id], !trans.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return trans
            }
            return cue.text
        }
    }

    private func resolveLocalGenderMatchedConfig(_ baseConfig: AIGatewayConfig) async -> AIGatewayConfig {
        guard baseConfig.provider == .localOnDevice else { return baseConfig }
        let genderInstalled = LocalAIModelManager.shared.installedPackIDs.contains("voice-gender-q8")
        guard genderInstalled else { return baseConfig }
        let recent = SharedRecentVoiceBuffer.shared.recentSnapshot(maxAgeSeconds: 4.5)
        guard recent.count >= 6_400,
              let classified = await LocalAIRuntimeEngine.shared.classifyVoiceGender(samples16kMono: recent),
              classified.confidence >= 0.63 else {
            return baseConfig
        }
        let lowerModel = baseConfig.model.lowercased()
        let lowerBase = baseConfig.baseURL.lowercased()
        var updated = baseConfig
        if lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices") || lowerBase.contains("meine-voices") {
            let installedPacks = LocalAIModelManager.shared.installedVoicePackIDs
            let targetPack = classified.isFemale ? "voice-tiktok-vi" : "voice-nomadland-vi"
            if installedPacks.contains(targetPack) {
                updated.ttsVoiceID = LocalAIModelCatalog.meineVoiceToken(for: targetPack)
            }
            return updated
        }
        if lowerModel.contains("korva") || lowerBase.contains("korva") {
            let installedKorva = LocalAIModelManager.shared.installedKorvaVoiceIDs
            let pool = classified.isFemale
                ? ["ngoc_huyen", "khanh_vy", "bao_kim", "phuong_linh", "quynh_nhu"]
                : ["hoang_nam", "thanh_phong", "gia_bao", "quang_huy", "huu_dat"]
            if let matched = pool.first(where: { installedKorva.contains($0) }) {
                updated.ttsVoiceID = "korva:\(matched)"
            }
            return updated
        }
        if lowerModel.contains("vieneu") || lowerBase.contains("vieneu") {
            updated.ttsVoiceID = classified.isFemale ? "Ái Hân" : "Adam"
            return updated
        }
        let installedTTSVN = LocalAIModelManager.shared.installedTTSVNVoiceIDs
        let femaleCandidates = ["ngoc_huyen_new", "ban_mai", "my_tam", "thanh_phuong", "mai_phuong", "phuong_trang"]
        let maleCandidates = ["viet_thao", "minh_quang", "tran_thanh", "ngoc_ngan", "manh_dung", "minh_khang", "tai_an"]
        let pool = classified.isFemale ? femaleCandidates : maleCandidates
        if let matched = pool.first(where: { installedTTSVN.contains($0) }) {
            updated.ttsVoiceID = matched
        }
        return updated
    }

    private func speakAIOrFallback(
        cueID: Int,
        text: String,
        rate: Double,
        config: AIGatewayConfig,
        generation: Int
    ) {
        guard Self.hasSpeakableVerbalContent(text) else {
            finishCurrentSpeechIfNeeded()
            return
        }
        let key = cacheKey(cueID: cueID, config: config)
        if let cached = aiAudioCache[key] {
            if playAudioBytes(cached, rate: rate, generation: generation) {
                return
            }
        }

        aiSpeakTask = Task {
            let effectiveCfg = await self.resolveLocalGenderMatchedConfig(config)
            guard !Task.isCancelled, self.activeGeneration == generation else { return }
            let effectiveKey = self.cacheKey(cueID: cueID, config: effectiveCfg)
            if let cachedGendered = self.aiAudioCache[effectiveKey],
               self.playAudioBytes(cachedGendered, rate: rate, generation: generation) {
                return
            }
            // Cancel any queued low-priority prefetch for this exact key so our highPriority=true call runs ahead immediately
            self.prefetchTasks.removeValue(forKey: effectiveKey)?.cancel()
            if effectiveKey != key {
                self.prefetchTasks.removeValue(forKey: key)?.cancel()
            }

            func synthesizeOnce() async throws -> Data {
                try await AIGatewayClient.shared.synthesizeSpeech(
                    text: text,
                    speed: 1.0,
                    pitch: 1.0,
                    using: effectiveCfg,
                    highPriority: true
                )
            }

            do {
                let data: Data
                do {
                    data = try await synthesizeOnce()
                } catch {
                    if Task.isCancelled || self.activeGeneration != generation
                        || error is CancellationError || (error as? URLError)?.code == .cancelled {
                        return
                    }
                    let msg = error.localizedDescription
                    if msg.contains("trống") {
                        self.finishCurrentSpeechIfNeeded()
                        return
                    }
                    // Retry once if Local ONNX WKWebView bridge was cold or restarting
                    guard effectiveCfg.provider == .localOnDevice else {
                        throw error
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                    guard !Task.isCancelled, self.activeGeneration == generation else { return }
                    data = try await synthesizeOnce()
                }

                guard !Task.isCancelled, self.activeGeneration == generation else { return }
                self.storeCache(key: effectiveKey, data: data)
                if !self.playAudioBytes(data, rate: rate, generation: generation) {
                    self.finishCurrentSpeechIfNeeded()
                }
            } catch {
                if Task.isCancelled || self.activeGeneration != generation
                    || error is CancellationError || (error as? URLError)?.code == .cancelled {
                    return
                }
                let msg = error.localizedDescription
                if !msg.contains("trống") {
                    self.lastError = msg
                }
                // Never silently fall back to robotic AVSpeechSynthesizer when Local AI or explicit AI dubbing is active
                self.finishCurrentSpeechIfNeeded()
            }
        }
    }

    private func playAudioBytes(_ data: Data, rate: Double, generation: Int) -> Bool {
        guard activeGeneration == generation, !data.isEmpty else { return false }
        do {
            let player: AVAudioPlayer
            if let direct = try? AVAudioPlayer(data: data) {
                player = direct
            } else {
                player = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            }
            let clampedRate = Float(min(2.0, max(0.5, rate)))
            player.delegate = delegateProxy
            player.enableRate = true
            player.rate = clampedRate
            player.volume = 1.0
            player.prepareToPlay()
            player.rate = clampedRate
            let pid = ObjectIdentifier(player)
            activeAudioPlayerID = pid
            activeUtteranceID = nil
            guard player.play() else {
                activeAudioPlayerID = nil
                return false
            }
            audioPlayer = player
            return true
        } catch {
            activeAudioPlayerID = nil
            return false
        }
    }

    private func speakOffline(text: String, rate: Double, generation: Int) {
        guard activeGeneration == generation else { return }
        let utterance = AVSpeechUtterance(string: text)
        if !offlineVoiceID.isEmpty, let voice = AVSpeechSynthesisVoice(identifier: offlineVoiceID) {
            utterance.voice = voice
        } else if let vnVoice = AppModel.availableOfflineVoices(preferredLanguagePrefix: "vi").first {
            utterance.voice = vnVoice
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        }
        let targetAVRate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, targetAVRate))
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        activeUtteranceID = ObjectIdentifier(utterance)
        activeAudioPlayerID = nil
        synthesizer.speak(utterance)
    }

    private func handleUtteranceEnded(_ uid: ObjectIdentifier) {
        guard activeUtteranceID == uid else { return }
        activeUtteranceID = nil
        finishCurrentSpeechIfNeeded()
    }

    private func handleAudioPlayerEnded(_ pid: ObjectIdentifier) {
        guard activeAudioPlayerID == pid else { return }
        activeAudioPlayerID = nil
        finishCurrentSpeechIfNeeded()
    }

    private func finishCurrentSpeechIfNeeded() {
        isSpeaking = false
        onDuckingChanged?(1.0)
    }

    private func stopCurrentAudioOnly(restoreDuck: Bool) {
        activeGeneration &+= 1
        activeUtteranceID = nil
        activeAudioPlayerID = nil
        aiSpeakTask?.cancel()
        aiSpeakTask = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        if let audioPlayer, audioPlayer.isPlaying {
            audioPlayer.stop()
        }
        audioPlayer = nil
        isSpeaking = false
        if restoreDuck {
            onDuckingChanged?(1.0)
        }
    }

    private func prefetchUpcoming(
        from startIdx: Int,
        cues: [SubtitleCue],
        translatedMap: [Int: String],
        displayMode: SubtitleDisplayMode,
        config: AIGatewayConfig
    ) {
        guard startIdx < cues.count else { return }
        let upper = min(cues.count, startIdx + 3)
        for i in startIdx..<upper {
            let cue = cues[i]
            let raw = chosenText(for: cue, translatedMap: translatedMap, displayMode: displayMode)
            let clean = Self.stripSubtitleMarkup(raw)
            guard Self.hasSpeakableVerbalContent(clean) else { continue }
            let key = cacheKey(cueID: cue.id, config: config)
            if aiAudioCache[key] != nil || prefetchTasks[key] != nil { continue }

            prefetchTasks[key] = Task {
                defer { self.prefetchTasks.removeValue(forKey: key) }
                guard let data = try? await AIGatewayClient.shared.synthesizeSpeech(
                    text: clean,
                    speed: 1.0,
                    pitch: 1.0,
                    using: config,
                    highPriority: false
                ), !Task.isCancelled else { return }
                self.storeCache(key: key, data: data)
            }
        }
    }

    private func cacheKey(cueID: Int, config: AIGatewayConfig) -> String {
        "\(cueID)|\(config.provider.rawValue)|\(config.model)|\(config.ttsVoiceID)"
    }

    private func storeCache(key: String, data: Data) {
        if aiAudioCache[key] == nil {
            aiAudioOrder.append(key)
        }
        aiAudioCache[key] = data
        while aiAudioOrder.count > 24 {
            let oldest = aiAudioOrder.removeFirst()
            aiAudioCache.removeValue(forKey: oldest)
        }
    }
}

private final class SpeechDelegateProxy: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate, @unchecked Sendable {
    @MainActor var onUtteranceEnded: (@MainActor (ObjectIdentifier) -> Void)?
    @MainActor var onAudioPlayerEnded: (@MainActor (ObjectIdentifier) -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let uid = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.onUtteranceEnded?(uid)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let uid = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.onUtteranceEnded?(uid)
        }
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let pid = ObjectIdentifier(player)
        Task { @MainActor [weak self] in
            self?.onAudioPlayerEnded?(pid)
        }
    }
}
