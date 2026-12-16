import AudioToolbox
import AVFoundation
import CommonCrypto
import Foundation
import Observation
import Speech
import Synchronization
import UIKit

// MARK: - Live Audio-to-Subtitle Engine (Zero-Mic Stream Lookahead + Internal Tap + Cloud/Local AI + Speech VAD)

enum LiveSTTLanguage: String, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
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
        case .auto: return "Tự động"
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

    var localeIdentifier: String {
        switch self {
        case .auto: return "en-US"
        default: return rawValue
        }
    }

    var whisperCode: String {
        switch self {
        case .auto: return ""
        default: return String(rawValue.split(separator: "-").first ?? Substring(rawValue))
        }
    }

    var translationPromptName: String {
        switch self {
        case .auto: return "ngôn ngữ gốc (tự nhận diện)"
        default: return title
        }
    }
}

enum LiveSTTMode: String, Sendable {
    case internalAudioTap
    case streamLookahead
    case whisperLocalFile

    var badge: String {
        switch self {
        case .internalAudioTap: return "Âm thanh nội bộ"
        case .streamLookahead: return "Tách luồng sớm AI"
        case .whisperLocalFile: return "Whisper AI"
        }
    }
}

enum LiveSTTRecognitionEngine: String, CaseIterable, Identifiable, Sendable {
    case autoBest
    case cloudAI
    case localAI
    case appleSpeech

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoBest: return "Tự động (AI)"
        case .cloudAI: return "AI Đám mây"
        case .localAI: return "AI Cục bộ"
        case .appleSpeech: return "Apple Speech"
        }
    }

    var symbol: String {
        switch self {
        case .autoBest: return "sparkles"
        case .cloudAI: return "cloud.fill"
        case .localAI: return "cpu.fill"
        case .appleSpeech: return "waveform"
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
        if aiConfig.provider == .localOnDevice {
            return true
        }
        if aiConfig.provider.isTTSOnly {
            return false
        }
        let base = aiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = aiConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = aiConfig.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !model.isEmpty else { return false }
        if AIModelCapability.classify(modelID: model, providerKind: aiConfig.provider) == .speech {
            return false
        }
        let isLocal = aiConfig.provider.isLocal
            || base.lowercased().contains("localhost")
            || base.lowercased().contains("127.0.0.1")
            || base.lowercased().contains(".local")
        return !key.isEmpty || isLocal || aiConfig.provider == .antigravity
    }

    /// True only when the configured AI endpoint can actually accept audio transcription payloads.
    /// Excludes `.localOnDevice` (handled by `.localAI`), `.claude` (HTTP 415), TTS-only providers, and text-only DeepSeek endpoints.
    var hasConfiguredCloudAudioAI: Bool {
        if aiConfig.provider == .localOnDevice || aiConfig.provider == .claude || aiConfig.provider.isTTSOnly {
            return false
        }
        let lowerBase = aiConfig.baseURL.lowercased()
        let lowerModel = aiConfig.model.lowercased()
        if lowerBase.contains("api.deepseek.com") || lowerModel.hasPrefix("deepseek-") {
            return false
        }
        return hasConfiguredAI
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

// MARK: - Speech-Band Formant Energy Gate (300–3400 Hz)

enum SpeechBandEnergyAnalyzer {
    /// Computes human speech-band (`300–3400 Hz`) RMS on `16 kHz` mono PCM using a 2nd-order bandpass biquad
    /// centered at `1100 Hz` (`Q = 0.65`), rejecting low-frequency explosion rumble and high-frequency hiss.
    nonisolated static func speechBandRMS(samples16k: [Float]) -> Float {
        guard samples16k.count >= 320 else { return 0 }
        // RBJ bandpass (constant 0 dB peak gain) @ fs = 16000 Hz, f0 = 1100 Hz, Q = 0.65
        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * 0.65)
        let a0 = 1.0 + alpha
        let b0 = Float(alpha / a0)
        let b2 = Float(-alpha / a0)
        let a1 = Float((-2.0 * cosW0) / a0)
        let a2 = Float((1.0 - alpha) / a0)

        var x1: Float = 0
        var x2: Float = 0
        var y1: Float = 0
        var y2: Float = 0
        var sumSq: Float = 0
        var peakWindowSq: Float = 0
        var winSq: Float = 0
        var winCount = 0
        let shortWin = 3_200 // 200ms active syllable energy check

        for x0 in samples16k {
            let s = x0.isFinite ? x0 : 0
            let y0 = b0 * s + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = s
            y2 = y1
            y1 = y0
            let sq = y0 * y0
            sumSq += sq
            winSq += sq
            winCount += 1
            if winCount >= shortWin {
                let meanSq = winSq / Float(winCount)
                if meanSq > peakWindowSq { peakWindowSq = meanSq }
                winSq = 0
                winCount = 0
            }
        }
        if winCount >= 800 {
            let meanSq = winSq / Float(winCount)
            if meanSq > peakWindowSq { peakWindowSq = meanSq }
        }
        let globalRMS = sqrt(sumSq / Float(samples16k.count))
        let syllableRMS = sqrt(peakWindowSq)
        return max(globalRMS, syllableRMS * 0.72)
    }

    nonisolated static func containsLikelySpeech(samples16k: [Float]) -> Bool {
        speechBandRMS(samples16k: samples16k) >= 0.0038
    }

    /// Computes per-20ms (`320`-sample) speech-band (`300–3400 Hz`) RMS envelope for natural silence-valley slicing.
    nonisolated static func frameEnvelope20ms(samples16k: [Float]) -> [Float] {
        let frameSize = 320
        let numFrames = samples16k.count / frameSize
        guard numFrames > 0 else { return [] }

        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let cosW0 = cos(w0)
        let sinW0 = sin(w0)
        let alpha = sinW0 / (2.0 * 0.65)
        let a0 = 1.0 + alpha
        let b0 = Float(alpha / a0)
        let b2 = Float(-alpha / a0)
        let a1 = Float((-2.0 * cosW0) / a0)
        let a2 = Float((1.0 - alpha) / a0)

        var x1: Float = 0
        var x2: Float = 0
        var y1: Float = 0
        var y2: Float = 0
        var env = [Float](repeating: 0, count: numFrames)

        for f in 0..<numFrames {
            let base = f * frameSize
            var sumSq: Float = 0
            for k in 0..<frameSize {
                let raw = samples16k[base + k]
                let s = raw.isFinite ? raw : 0
                let y0 = b0 * s + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1
                x1 = s
                y2 = y1
                y1 = y0
                sumSq += y0 * y0
            }
            env[f] = sqrt(sumSq / Float(frameSize))
        }
        return env
    }
}

// MARK: - Stage 2 VAD Speech-Boundary Slicer (`220–350ms` Silence Valleys -> `1.2s–4.6s` Utterance Windows)

struct SlicedLookaheadUtterance: Sendable {
    let start: Double
    let end: Double
    let samples16k: [Float]
    let hasLeadingOverlap: Bool
}

struct VADSpeechBoundarySlicer: Sendable {
    private var carrySamples: [Float] = []
    private var carryStart: Double = 0
    private var isInitialized = false
    private var carryHasOverlap = false

    private static let sampleRate: Double = 16_000.0
    private static let frameSamples: Int = 320      // 20ms
    private static let minWindowFrames: Int = 60    // 1.20s
    private static let maxWindowFrames: Int = 230   // 4.60s
    private static let overlapSamples: Int = 4_800  // 300ms overlap on continuous monologue split

    mutating func reset() {
        carrySamples.removeAll(keepingCapacity: false)
        carryStart = 0
        isInitialized = false
        carryHasOverlap = false
    }

    mutating func ingest(samples16k: [Float], chunkStart: Double) -> [SlicedLookaheadUtterance] {
        guard !samples16k.isEmpty else { return [] }
        var emitted: [SlicedLookaheadUtterance] = []

        let expectedNextStart = carryStart + Double(carrySamples.count) / Self.sampleRate
        if !isInitialized || abs(chunkStart - expectedNextStart) > 0.35 {
            emitted.append(contentsOf: flushRemaining())
            carrySamples = samples16k
            carryStart = max(0, chunkStart)
            isInitialized = true
            carryHasOverlap = false
        } else {
            carrySamples.append(contentsOf: samples16k)
        }

        emitted.append(contentsOf: sliceAvailableWindows())
        return emitted
    }

    mutating func flushRemaining() -> [SlicedLookaheadUtterance] {
        defer {
            carrySamples.removeAll(keepingCapacity: true)
            isInitialized = false
            carryHasOverlap = false
        }
        guard isInitialized, carrySamples.count >= 4_000 else { return [] }
        guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: carrySamples) else { return [] }
        let start = carryStart
        let end = start + Double(carrySamples.count) / Self.sampleRate
        return [SlicedLookaheadUtterance(
            start: start,
            end: end,
            samples16k: carrySamples,
            hasLeadingOverlap: carryHasOverlap
        )]
    }

    private mutating func sliceAvailableWindows() -> [SlicedLookaheadUtterance] {
        var out: [SlicedLookaheadUtterance] = []
        while carrySamples.count >= 12_800 {
            let env = SpeechBandEnergyAnalyzer.frameEnvelope20ms(samples16k: carrySamples)
            guard env.count >= 24 else { break }

            let sortedEnv = env.sorted()
            let p20 = sortedEnv[min(sortedEnv.count - 1, max(0, sortedEnv.count / 5))]
            let localFloor = min(0.024, max(0.0012, p20))
            let speechThresh = max(0.0032, localFloor * 1.70)
            let valleyThresh = max(0.0026, localFloor * 1.35)

            guard let firstSpeechFrame = env.firstIndex(where: { $0 >= speechThresh }) else {
                // Pure dead air / steady BGM: retain 120ms pre-roll tail only
                let keepSamples = min(carrySamples.count, 1_920)
                let dropSamples = carrySamples.count - keepSamples
                if dropSamples > 0 {
                    carrySamples.removeFirst(dropSamples)
                    carryStart += Double(dropSamples) / Self.sampleRate
                    carryHasOverlap = false
                }
                break
            }

            // Trim leading silence (>120ms = 6 frames) before speech onset when not holding a 300ms monologue overlap
            if !carryHasOverlap && firstSpeechFrame > 6 {
                let trimSamples = (firstSpeechFrame - 6) * Self.frameSamples
                carrySamples.removeFirst(trimSamples)
                carryStart += Double(trimSamples) / Self.sampleRate
                continue
            }

            let totalFrames = carrySamples.count / Self.frameSamples

            // 1) Short isolated shout/exclamation (0.25s..1.2s) followed by >= 440ms (22 frames) clear silence
            if totalFrames >= 36 {
                var lastEarlySpeech = -1
                let earlyScanEnd = min(Self.minWindowFrames - 1, totalFrames - 1)
                if earlyScanEnd >= 12 {
                    for f in 0...earlyScanEnd where env[f] >= speechThresh {
                        lastEarlySpeech = f
                    }
                }
                if lastEarlySpeech >= 12 && lastEarlySpeech + 22 <= min(totalFrames, Self.minWindowFrames + 16) {
                    var quietRun = true
                    for q in (lastEarlySpeech + 1)..<(lastEarlySpeech + 22) {
                        if env[q] > valleyThresh {
                            quietRun = false
                            break
                        }
                    }
                    if quietRun {
                        let cutFrame = min(totalFrames, lastEarlySpeech + 11)
                        let cutSamples = max(4_000, cutFrame * Self.frameSamples)
                        let winSamples = Array(carrySamples[0..<cutSamples])
                        let winStart = carryStart
                        let winEnd = winStart + Double(cutSamples) / Self.sampleRate
                        out.append(SlicedLookaheadUtterance(
                            start: winStart,
                            end: winEnd,
                            samples16k: winSamples,
                            hasLeadingOverlap: carryHasOverlap
                        ))
                        carrySamples.removeFirst(cutSamples)
                        carryStart = winEnd
                        carryHasOverlap = false
                        continue
                    }
                }
            }

            guard totalFrames >= Self.minWindowFrames else { break }

            // 2) Natural silence valley (`220–350ms` = 11..17 frames <= valleyThresh) within `[1.2s .. 4.6s]`
            let searchUpper = min(totalFrames, Self.maxWindowFrames)
            var foundValleyRange: (start: Int, end: Int)? = nil
            var runStart: Int? = nil
            for f in (Self.minWindowFrames - 6)..<searchUpper {
                if env[f] <= valleyThresh {
                    if runStart == nil { runStart = f }
                    if let rs = runStart, (f - rs + 1) >= 11 && f >= Self.minWindowFrames {
                        // Extend up to 350ms (17 frames) to center cut inside the pause
                        var rEnd = f + 1
                        let maxExtend = min(searchUpper, rs + 17)
                        while rEnd < maxExtend && env[rEnd] <= valleyThresh {
                            rEnd += 1
                        }
                        foundValleyRange = (rs, rEnd)
                        break
                    }
                } else {
                    runStart = nil
                }
            }

            if let valley = foundValleyRange {
                let midFrame = max(Self.minWindowFrames, (valley.start + valley.end) / 2)
                let cutSamples = min(carrySamples.count, midFrame * Self.frameSamples)
                let winSamples = Array(carrySamples[0..<cutSamples])
                let winStart = carryStart
                let winEnd = winStart + Double(cutSamples) / Self.sampleRate
                out.append(SlicedLookaheadUtterance(
                    start: winStart,
                    end: winEnd,
                    samples16k: winSamples,
                    hasLeadingOverlap: carryHasOverlap
                ))
                carrySamples.removeFirst(cutSamples)
                carryStart = winEnd
                carryHasOverlap = false
                continue
            }

            // 3) Continuous monologue >= 4.6s without full pause: split at deepest 220ms energy dip in [3.2s .. 4.6s] with 300ms overlap
            if totalFrames >= Self.maxWindowFrames {
                let dipLen = 11 // 220ms
                let minSearchStart = 160 // 3.20s
                let minSearchEnd = Self.maxWindowFrames - dipLen
                var bestStart = 205
                var bestSum = Float.greatestFiniteMagnitude
                if minSearchStart <= minSearchEnd {
                    for s in minSearchStart...minSearchEnd {
                        var sum: Float = 0
                        for k in 0..<dipLen { sum += env[s + k] }
                        if sum < bestSum {
                            bestSum = sum
                            bestStart = s
                        }
                    }
                }
                let cutFrame = bestStart + (dipLen / 2)
                let cutSamples = min(carrySamples.count, cutFrame * Self.frameSamples)
                let winSamples = Array(carrySamples[0..<cutSamples])
                let winStart = carryStart
                let winEnd = winStart + Double(cutSamples) / Self.sampleRate
                out.append(SlicedLookaheadUtterance(
                    start: winStart,
                    end: winEnd,
                    samples16k: winSamples,
                    hasLeadingOverlap: carryHasOverlap
                ))
                let advanceSamples = max(16_000, cutSamples - Self.overlapSamples)
                carrySamples.removeFirst(advanceSamples)
                carryStart += Double(advanceSamples) / Self.sampleRate
                carryHasOverlap = true
                continue
            }

            break
        }
        return out
    }
}

/// Bounded producer-consumer buffer decoupling Stage-1 Audio Prefetch/Decode + Stage-2 VAD Slicing from Stage-3 STT/Translation.
private actor LookaheadUtteranceBuffer {
    private var queue: [SlicedLookaheadUtterance] = []
    private var totalBufferedSeconds: Double = 0
    private let maxBufferedSeconds: Double = 26.0

    func clear() {
        queue.removeAll(keepingCapacity: true)
        totalBufferedSeconds = 0
    }

    func pruneOutside(playhead: Double) {
        queue.removeAll { $0.end < playhead - 1.2 || $0.start > playhead + 28.0 }
        totalBufferedSeconds = queue.reduce(0) { $0 + max(0, $1.end - $1.start) }
    }

    func hasCapacity() -> Bool {
        totalBufferedSeconds < maxBufferedSeconds && queue.count < 14
    }

    func enqueue(_ windows: [SlicedLookaheadUtterance]) {
        guard !windows.isEmpty else { return }
        for w in windows {
            queue.append(w)
            totalBufferedSeconds += max(0, w.end - w.start)
        }
        queue.sort { $0.start < $1.start }
    }

    func popNext(playhead: Double) -> SlicedLookaheadUtterance? {
        while let first = queue.first {
            queue.removeFirst()
            totalBufferedSeconds = max(0, totalBufferedSeconds - max(0, first.end - first.start))
            if first.end >= playhead - 1.2 {
                return first
            }
        }
        return nil
    }

    var isEmpty: Bool { queue.isEmpty }
}

// MARK: - Ahead-of-Playhead Stream Audio Extractor (HLS Post-Ad-Strip TS/fMP4/AAC + Local MP4)

actor StreamLookaheadAudioExtractor {
    private let session: URLSession
    private var aesKeyCache: [String: Data] = [:]
    private var initMapCache: [String: Data] = [:]
    private var cachedVariantTable: ResolvedHLSSegmentTable? = nil
    private var cachedVariantMasterKey: String = ""
    private var lastPlaylistRefreshAt: Date = .distantPast

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 3
        cfg.networkServiceType = .responsiveData
        self.session = URLSession(configuration: cfg)
    }

    func reset() {
        cachedVariantTable = nil
        cachedVariantMasterKey = ""
        lastPlaylistRefreshAt = .distantPast
        if aesKeyCache.count > 16 { aesKeyCache.removeAll() }
        if initMapCache.count > 8 { initMapCache.removeAll() }
    }

    /// Resolves the active post-ad-strip HLS segment table for `streamURL`, preferring a dedicated audio-only
    /// or lowest-bandwidth variant from the Master Playlist so lookahead uses minimal bandwidth (<64-192 kbps).
    func resolveHLSTable(for streamURL: URL) async -> ResolvedHLSSegmentTable? {
        let masterKey = streamURL.absoluteString
        if let choice = MeineHLSResourceLoader.shared.preferredLookaheadChoice(forStreamURL: streamURL) {
            if let existing = MeineHLSResourceLoader.shared.segmentTable(forStreamURL: choice.url) {
                let needsLiveRefresh = !existing.isVOD && Date().timeIntervalSince(existing.updatedAt) >= 4.0
                if !needsLiveRefresh { return existing }
            }
            if let cached = cachedVariantTable, cachedVariantMasterKey == masterKey {
                let needsLiveRefresh = !cached.isVOD && Date().timeIntervalSince(lastPlaylistRefreshAt) >= 4.0
                if !needsLiveRefresh { return cached }
            }
            if let fetched = await fetchAndBuildTable(
                playlistURL: choice.url,
                inheritedFrom: streamURL,
                isAudioOnly: choice.isAudioOnly,
                isSingleHighBitrateMuxed: choice.isSingleHighBitrateMuxed
            ) {
                cachedVariantTable = fetched
                cachedVariantMasterKey = masterKey
                lastPlaylistRefreshAt = Date()
                MeineHLSResourceLoader.shared.recordSegmentTable(fetched, aliasKeys: [choice.url.absoluteString])
                return fetched
            }
        }

        if let direct = MeineHLSResourceLoader.shared.segmentTable(forStreamURL: streamURL) {
            let needsLiveRefresh = !direct.isVOD && Date().timeIntervalSince(direct.updatedAt) >= 4.0
            if !needsLiveRefresh { return direct }
        }

        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: streamURL) ?? streamURL
        guard let scheme = realURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return MeineHLSResourceLoader.shared.segmentTable(forStreamURL: streamURL)
        }
        return await fetchAndBuildTable(
            playlistURL: realURL,
            inheritedFrom: streamURL,
            isAudioOnly: false,
            isSingleHighBitrateMuxed: false
        )
    }

    private func fetchAndBuildTable(
        playlistURL: URL,
        inheritedFrom rootURL: URL,
        isAudioOnly: Bool,
        isSingleHighBitrateMuxed: Bool
    ) async -> ResolvedHLSSegmentTable? {
        let headers = mergedHeaders(for: playlistURL, fallbackURL: rootURL)
        guard let (data, resp) = try? await fetchBytes(url: playlistURL, headers: headers, byteRange: nil),
              let rawText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return nil
        }
        let effectiveBase = (resp as? HTTPURLResponse)?.url ?? playlistURL
        if HLSAdCleaner.isMasterPlaylist(rawText) {
            guard let choice = HLSPlaylistSegmentTableParser.pickLookaheadVariant(fromMaster: rawText, baseURL: effectiveBase) else {
                return nil
            }
            MeineHLSResourceLoader.shared.recordMasterLookaheadChoice(
                masterURL: rootURL,
                choice: choice,
                aliasKeys: [playlistURL.absoluteString, effectiveBase.absoluteString]
            )
            return await fetchAndBuildTable(
                playlistURL: choice.url,
                inheritedFrom: effectiveBase,
                isAudioOnly: choice.isAudioOnly,
                isSingleHighBitrateMuxed: choice.isSingleHighBitrateMuxed
            )
        }
        let cleaned = HLSAdCleaner.cleanMediaPlaylist(rawText, baseURL: effectiveBase)
        return HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: cleaned.cleanedPlaylist,
            rawPreCleanPlaylist: rawText,
            playlistURL: effectiveBase,
            baseURL: effectiveBase,
            headers: headers,
            isAudioOnly: isAudioOnly,
            isSingleHighBitrateMuxed: isSingleHighBitrateMuxed
        )
    }

    /// Fetches, decrypts (`AES-128`), and decodes a single HLS segment into `16 kHz` mono `Float32` PCM.
    func extractHLSSegmentPCM16k(
        segment: ResolvedHLSSegment,
        tableHeaders: [String: String]
    ) async -> [Float]? {
        if let method = segment.keyMethod?.uppercased(), method != "NONE" && method != "AES-128" {
            // Unsupported DRM / SAMPLE-AES FairPlay
            return nil
        }
        let segHeaders = MeineHLSResourceLoader.segmentSafeHeaders(
            from: mergedHeaders(for: segment.url, explicit: tableHeaders),
            for: segment.url
        )
        let rangeTuple: (offset: Int64, length: Int64)? = {
            if let off = segment.byteRangeOffset, let len = segment.byteRangeLength, len > 0 {
                return (off, len)
            }
            return nil
        }()
        guard let (rawData, _) = try? await fetchBytes(url: segment.url, headers: segHeaders, byteRange: rangeTuple),
              !rawData.isEmpty else {
            return nil
        }

        let payloadData: Data
        if segment.keyMethod?.uppercased() == "AES-128", let keyURL = segment.keyURL {
            guard let keyBytes = await fetchAESKey(url: keyURL, tableHeaders: tableHeaders),
                  keyBytes.count == kCCKeySizeAES128 else {
                return nil
            }
            let iv = segment.explicitIV ?? Self.implicitHLSIV(for: segment.rawMediaSequence)
            guard let decrypted = Self.decryptAES128CBC(cipher: rawData, key: keyBytes, iv: iv),
                  !decrypted.isEmpty else {
                return nil
            }
            payloadData = decrypted
        } else {
            payloadData = rawData
        }

        // 1) Fragmented MP4 / CMAF (`.m4s` with `#EXT-X-MAP`)
        if let mapURL = segment.initMapURL {
            let mapRange: (offset: Int64, length: Int64)? = {
                if let off = segment.initMapByteRangeOffset, let len = segment.initMapByteRangeLength, len > 0 {
                    return (off, len)
                }
                return nil
            }()
            if let initData = await fetchInitMap(url: mapURL, byteRange: mapRange, tableHeaders: tableHeaders) {
                var combined = Data(capacity: initData.count + payloadData.count)
                combined.append(initData)
                combined.append(payloadData)
                if let fmp4Samples = await Self.decodeFMP4SegmentTo16kMono(combinedMP4Data: combined) {
                    return fmp4Samples
                }
            }
        }

        // 2) MPEG-TS (`188B` / `192B` packets, including PNG/JPG/HTML-disguised segments)
        let tsCandidate: Data
        if let tsOff = LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: payloadData) {
            tsCandidate = tsOff > 0 ? payloadData.subdata(in: tsOff..<payloadData.count) : payloadData
        } else if payloadData.first == 0x47 {
            tsCandidate = payloadData
        } else {
            tsCandidate = Data()
        }
        if !tsCandidate.isEmpty,
           let demuxed = Self.demuxMPEGTSAudioElementaryStream(tsData: tsCandidate),
           let pcm = Self.decodeElementaryAudioTo16kMono(data: demuxed.data, fileExtension: demuxed.fileExtension) {
            return pcm
        }

        // 3) Packed Audio HLS (`.aac` / `.mp3` / `.ac3` with optional leading `ID3` timestamp tag)
        let strippedPacked = Self.stripLeadingID3Tag(from: payloadData)
        let extHint = Self.inferPackedAudioExtension(data: strippedPacked, url: segment.url)
        if let pcm = Self.decodeElementaryAudioTo16kMono(data: strippedPacked, fileExtension: extHint) {
            return pcm
        }

        // 4) Standalone MP4 segment fallback (self-initializing `ftyp` + `moov`/`moof`)
        return await Self.decodeFMP4SegmentTo16kMono(combinedMP4Data: payloadData)
    }

    /// Slices `[startSeconds .. startSeconds + durationSeconds]` directly from a local media file at `16 kHz` mono.
    nonisolated static func extractLocalFileWindowPCM16k(
        fileURL: URL,
        startSeconds: Double,
        durationSeconds: Double
    ) async -> [Float]? {
        guard fileURL.isFileURL, durationSeconds > 0.1 else { return nil }
        let asset = AVURLAsset(url: fileURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        let safeStart = max(0, startSeconds)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: safeStart, preferredTimescale: 600),
            duration: CMTime(seconds: durationSeconds, preferredTimescale: 600)
        )
        return readMonoFloatSamples(reader: reader, track: track, sampleRate: 16_000, maxSeconds: durationSeconds + 0.5)
    }

    // MARK: - Private Networking & Caching

    private func mergedHeaders(for url: URL, fallbackURL: URL? = nil, explicit: [String: String] = [:]) -> [String: String] {
        var out = CloudHTTPAuthRegistry.shared.headers(for: url)
        if out.isEmpty, let fallbackURL {
            out = CloudHTTPAuthRegistry.shared.headers(for: fallbackURL)
        }
        for (k, v) in explicit where !v.isEmpty {
            out[k] = v
        }
        return out
    }

    private func fetchBytes(
        url: URL,
        headers: [String: String],
        byteRange: (offset: Int64, length: Int64)?
    ) async throws -> (Data, URLResponse) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        for (k, v) in headers where !v.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }
        if let byteRange, byteRange.length > 0 {
            let endInclusive = byteRange.offset + byteRange.length - 1
            req.setValue("bytes=\(byteRange.offset)-\(endInclusive)", forHTTPHeaderField: "Range")
        }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw URLError(.badServerResponse)
        }
        return (data, resp)
    }

    private func fetchAESKey(url: URL, tableHeaders: [String: String]) async -> Data? {
        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        let cacheKey = realURL.absoluteString
        if let hit = aesKeyCache[cacheKey] { return hit }
        let headers = mergedHeaders(for: realURL, explicit: tableHeaders)
        guard let (data, _) = try? await fetchBytes(url: realURL, headers: headers, byteRange: nil),
              data.count == kCCKeySizeAES128 else {
            return nil
        }
        aesKeyCache[cacheKey] = data
        return data
    }

    private func fetchInitMap(
        url: URL,
        byteRange: (offset: Int64, length: Int64)?,
        tableHeaders: [String: String]
    ) async -> Data? {
        let realURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        let rangeKey = byteRange.map { "@\($0.offset)+\($0.length)" } ?? ""
        let cacheKey = realURL.absoluteString + rangeKey
        if let hit = initMapCache[cacheKey] { return hit }
        let headers = MeineHLSResourceLoader.segmentSafeHeaders(
            from: mergedHeaders(for: realURL, explicit: tableHeaders),
            for: realURL
        )
        guard let (data, _) = try? await fetchBytes(url: realURL, headers: headers, byteRange: byteRange),
              !data.isEmpty else {
            return nil
        }
        initMapCache[cacheKey] = data
        return data
    }

    // MARK: - AES-128 CBC, MPEG-TS 188B Demuxer & CoreAudio / fMP4 Decoders

    nonisolated static func implicitHLSIV(for mediaSequence: UInt64) -> Data {
        var iv = Data(repeating: 0, count: 16)
        var be = mediaSequence.bigEndian
        withUnsafeBytes(of: &be) { src in
            iv.replaceSubrange(8..<16, with: src)
        }
        return iv
    }

    nonisolated static func decryptAES128CBC(cipher: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128, !cipher.isEmpty else {
            return nil
        }
        let outCap = cipher.count + kCCBlockSizeAES128
        var out = Data(count: outCap)
        var moved: Int = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            cipher.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, cipher.count,
                            outBuf.baseAddress, outCap,
                            &moved
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess, moved > 0, moved <= out.count else { return nil }
        out.count = moved
        return out
    }

    /// Two-pass MPEG-TS (`188B` / `192B`) PAT -> PMT -> PES audio elementary stream demuxer.
    nonisolated static func demuxMPEGTSAudioElementaryStream(
        tsData: Data
    ) -> (data: Data, fileExtension: String)? {
        let count = tsData.count
        guard count >= 188 else { return nil }
        return tsData.withUnsafeBytes { rawBuf -> (Data, String)? in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }

            // Detect 188-byte TS vs 192-byte M2TS stride
            var stride = 188
            var startOffset = 0
            if count >= 576 && base[4] == 0x47 && base[196] == 0x47 && base[388] == 0x47 {
                stride = 192
                startOffset = 4
            } else {
                var sync = -1
                let scanLimit = min(count - 376, 752)
                if scanLimit >= 0 {
                    for i in 0...scanLimit where base[i] == 0x47 && base[i + 188] == 0x47 {
                        sync = i
                        break
                    }
                }
                guard sync >= 0 else { return nil }
                startOffset = sync
            }

            // Pass 1: Locate PAT (PID 0x0000) -> PMT PID -> first audio elementary PID + codec extension
            var pmtPID: UInt16? = nil
            var audioPID: UInt16? = nil
            var audioExt: String = "aac"
            var pmtAccum: [UInt8] = []
            var pmtExpectedLen: Int = 0

            func parsePMTSection(_ sec: [UInt8]) {
                guard sec.count >= 12, sec[0] == 0x02 else { return }
                let sectionLen = (Int(sec[1] & 0x0F) << 8) | Int(sec[2])
                let progInfoLen = (Int(sec[10] & 0x0F) << 8) | Int(sec[11])
                let endPos = min(sec.count, 3 + sectionLen - 4)
                var pos = 12 + progInfoLen
                while pos + 5 <= endPos {
                    let st = sec[pos]
                    let pid = (UInt16(sec[pos + 1] & 0x1F) << 8) | UInt16(sec[pos + 2])
                    let esInfoLen = (Int(sec[pos + 3] & 0x0F) << 8) | Int(sec[pos + 4])
                    switch st {
                    case 0x0F: // ADTS AAC
                        audioPID = pid
                        audioExt = "aac"
                        return
                    case 0x03, 0x04: // MPEG-1 / MPEG-2 Audio (MP3)
                        audioPID = pid
                        audioExt = "mp3"
                        return
                    case 0x81, 0x06: // AC-3 / Private PES audio
                        if audioPID == nil {
                            audioPID = pid
                            audioExt = "ac3"
                        }
                    default:
                        break
                    }
                    pos += 5 + esInfoLen
                }
            }

            var pktStart = startOffset
            while pktStart + 188 <= count && audioPID == nil {
                let pkt = base.advanced(by: pktStart)
                if pkt[0] != 0x47 {
                    pktStart += 1
                    continue
                }
                let b1 = pkt[1]
                let b2 = pkt[2]
                let b3 = pkt[3]
                if (b1 & 0x80) == 0 {
                    let pusi = (b1 & 0x40) != 0
                    let pid = (UInt16(b1 & 0x1F) << 8) | UInt16(b2)
                    let afc = (b3 >> 4) & 0x03
                    if (afc & 0x01) != 0 {
                        var payOff = 4
                        if (afc & 0x02) != 0 && payOff < 188 {
                            payOff += 1 + Int(pkt[payOff])
                        }
                        if payOff < 188 {
                            if pid == 0x0000 && pmtPID == nil {
                                var secOff = payOff
                                if pusi {
                                    secOff += 1 + Int(pkt[secOff])
                                }
                                if secOff + 8 <= 188 && pkt[secOff] == 0x00 {
                                    let secLen = (Int(pkt[secOff + 1] & 0x0F) << 8) | Int(pkt[secOff + 2])
                                    let entriesEnd = min(188, secOff + 3 + secLen - 4)
                                    var pos = secOff + 8
                                    while pos + 4 <= entriesEnd {
                                        let progNum = (UInt16(pkt[pos]) << 8) | UInt16(pkt[pos + 1])
                                        let entryPID = (UInt16(pkt[pos + 2] & 0x1F) << 8) | UInt16(pkt[pos + 3])
                                        if progNum != 0 {
                                            pmtPID = entryPID
                                            break
                                        }
                                        pos += 4
                                    }
                                }
                            } else if let targetPMT = pmtPID, pid == targetPMT {
                                if pusi {
                                    let secOff = payOff + 1 + Int(pkt[payOff])
                                    if secOff + 3 <= 188 && pkt[secOff] == 0x02 {
                                        let secLen = (Int(pkt[secOff + 1] & 0x0F) << 8) | Int(pkt[secOff + 2])
                                        pmtExpectedLen = 3 + secLen
                                        pmtAccum = Array(UnsafeBufferPointer(start: pkt.advanced(by: secOff), count: 188 - secOff))
                                    }
                                } else if !pmtAccum.isEmpty {
                                    pmtAccum.append(contentsOf: UnsafeBufferPointer(start: pkt.advanced(by: payOff), count: 188 - payOff))
                                }
                                if pmtExpectedLen > 0 && pmtAccum.count >= pmtExpectedLen {
                                    parsePMTSection(pmtAccum)
                                    pmtAccum.removeAll()
                                }
                            }
                        }
                    }
                }
                pktStart += stride
            }

            // Fallback: if segment omitted PAT/PMT, scan for audio PES stream_id (0xC0..0xDF) + ADTS syncword (0xFF 0xF0)
            if audioPID == nil {
                var scan = startOffset
                while scan + 188 <= count {
                    let pkt = base.advanced(by: scan)
                    if pkt[0] == 0x47 && (pkt[1] & 0x80) == 0 && (pkt[1] & 0x40) != 0 {
                        let pid = (UInt16(pkt[1] & 0x1F) << 8) | UInt16(pkt[2])
                        let afc = (pkt[3] >> 4) & 0x03
                        if pid > 0x001F && pid != 0x1FFF && (afc & 0x01) != 0 {
                            var payOff = 4
                            if (afc & 0x02) != 0 && payOff < 188 {
                                payOff += 1 + Int(pkt[payOff])
                            }
                            if payOff + 14 <= 188
                                && pkt[payOff] == 0x00 && pkt[payOff + 1] == 0x00 && pkt[payOff + 2] == 0x01
                                && pkt[payOff + 3] >= 0xC0 && pkt[payOff + 3] <= 0xDF {
                                let hdrLen = Int(pkt[payOff + 8])
                                let esOff = payOff + 9 + hdrLen
                                if esOff + 2 <= 188 {
                                    audioPID = pid
                                    audioExt = (pkt[esOff] == 0xFF && (pkt[esOff + 1] & 0xF0) == 0xF0) ? "aac" : "mp3"
                                    break
                                }
                            }
                        }
                    }
                    scan += stride
                }
            }

            guard let targetAudioPID = audioPID else { return nil }

            // Pass 2: Reassemble PES packets for `targetAudioPID` and strip 9+N byte PES headers
            var elementary = Data()
            elementary.reserveCapacity(count / 6)
            var currentPES: [UInt8] = []
            currentPES.reserveCapacity(8192)

            func flushCurrentPES() {
                guard !currentPES.isEmpty else { return }
                defer { currentPES.removeAll(keepingCapacity: true) }
                if currentPES.count >= 9
                    && currentPES[0] == 0x00
                    && currentPES[1] == 0x00
                    && currentPES[2] == 0x01 {
                    let sid = currentPES[3]
                    if sid == 0xBD || (sid >= 0xC0 && sid <= 0xDF) {
                        let hdrDataLen = Int(currentPES[8])
                        let esStart = 9 + hdrDataLen
                        if esStart < currentPES.count {
                            currentPES.withUnsafeBufferPointer { buf in
                                if let p = buf.baseAddress {
                                    elementary.append(p.advanced(by: esStart), count: currentPES.count - esStart)
                                }
                            }
                        }
                        return
                    }
                }
                currentPES.withUnsafeBufferPointer { buf in
                    if let p = buf.baseAddress {
                        elementary.append(p, count: currentPES.count)
                    }
                }
            }

            pktStart = startOffset
            while pktStart + 188 <= count {
                let pkt = base.advanced(by: pktStart)
                if pkt[0] != 0x47 {
                    pktStart += 1
                    continue
                }
                let b1 = pkt[1]
                let b2 = pkt[2]
                let b3 = pkt[3]
                if (b1 & 0x80) == 0 {
                    let pid = (UInt16(b1 & 0x1F) << 8) | UInt16(b2)
                    if pid == targetAudioPID {
                        let pusi = (b1 & 0x40) != 0
                        let afc = (b3 >> 4) & 0x03
                        if (afc & 0x01) != 0 {
                            var payOff = 4
                            if (afc & 0x02) != 0 && payOff < 188 {
                                payOff += 1 + Int(pkt[payOff])
                            }
                            if payOff < 188 {
                                if pusi {
                                    flushCurrentPES()
                                }
                                currentPES.append(contentsOf: UnsafeBufferPointer(start: pkt.advanced(by: payOff), count: 188 - payOff))
                            }
                        }
                    }
                }
                pktStart += stride
            }
            flushCurrentPES()
            guard elementary.count >= 64 else { return nil }
            return (elementary, audioExt)
        }
    }

    nonisolated static func stripLeadingID3Tag(from data: Data) -> Data {
        var cur = data
        while cur.count >= 10 {
            let isID3 = cur.withUnsafeBytes { raw -> Int? in
                guard let p = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
                guard p[0] == 0x49 && p[1] == 0x44 && p[2] == 0x33 else { return nil }
                let flags = p[5]
                let footer = (flags & 0x10) != 0 ? 10 : 0
                let sz = (Int(p[6] & 0x7F) << 21)
                    | (Int(p[7] & 0x7F) << 14)
                    | (Int(p[8] & 0x7F) << 7)
                    | Int(p[9] & 0x7F)
                let total = 10 + sz + footer
                return total < cur.count ? total : nil
            }
            if let skip = isID3, skip > 0 {
                cur = cur.subdata(in: skip..<cur.count)
            } else {
                break
            }
        }
        return cur
    }

    nonisolated static func inferPackedAudioExtension(data: Data, url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "mp3" || ext == "ac3" || ext == "ec3" || ext == "aac" || ext == "m4a" {
            return ext == "ec3" ? "ac3" : ext
        }
        if data.count >= 2 {
            let b0 = data[data.startIndex]
            let b1 = data[data.index(after: data.startIndex)]
            if b0 == 0x0B && b1 == 0x77 { return "ac3" }
            if b0 == 0xFF && (b1 & 0xF6) == 0xF0 { return "aac" }
            if b0 == 0xFF && (b1 & 0xE0) == 0xE0 { return "mp3" }
        }
        return "aac"
    }

    private final class InMemoryAudioBufferBox {
        let data: Data
        init(_ data: Data) { self.data = data }
    }

    private nonisolated static func fileTypeHint(forExtension ext: String) -> AudioFileTypeID {
        switch ext.lowercased() {
        case "aac": return kAudioFileAAC_ADTSType
        case "mp3": return kAudioFileMP3Type
        case "ac3", "ec3": return kAudioFileAC3Type
        case "m4a": return kAudioFileM4AType
        case "mp4", "m4s": return kAudioFileMPEG4Type
        case "wav": return kAudioFileWAVEType
        default: return 0
        }
    }

    private nonisolated static func readExtAudioFileTo16kMono(_ extFile: ExtAudioFileRef) -> [Float]? {
        var clientFormat = AudioStreamBasicDescription(
            mSampleRate: 16_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4,
            mFramesPerPacket: 1,
            mBytesPerFrame: 4,
            mChannelsPerFrame: 1,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        let propStatus = ExtAudioFileSetProperty(
            extFile,
            kExtAudioFileProperty_ClientDataFormat,
            UInt32(MemoryLayout<AudioStreamBasicDescription>.size),
            &clientFormat
        )
        guard propStatus == noErr else { return nil }

        var samples: [Float] = []
        samples.reserveCapacity(16_000 * 6)
        let chunkFrames: UInt32 = 4096
        var chunk = [Float](repeating: 0, count: Int(chunkFrames))
        let maxSamples = 16_000 * 30

        while samples.count < maxSamples {
            var framesToRead = chunkFrames
            let readStatus: OSStatus = chunk.withUnsafeMutableBytes { rawBuf in
                let audioBuf = AudioBuffer(
                    mNumberChannels: 1,
                    mDataByteSize: framesToRead * 4,
                    mData: rawBuf.baseAddress
                )
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: audioBuf)
                return ExtAudioFileRead(extFile, &framesToRead, &list)
            }
            if readStatus != noErr || framesToRead == 0 {
                break
            }
            samples.append(contentsOf: chunk[0..<Int(framesToRead)])
        }
        return samples.isEmpty ? nil : samples
    }

    /// Zero-disk-churn in-memory CoreAudio decoder via `AudioFileOpenWithCallbacks` + `ExtAudioFileWrapAudioFileID`.
    private nonisolated static func decodeAudioInMemoryViaCallbacks(
        data: Data,
        fileExtension: String
    ) -> [Float]? {
        guard data.count >= 64 else { return nil }
        let box = InMemoryAudioBufferBox(data)
        return withExtendedLifetime(box) { () -> [Float]? in
            let clientPtr = Unmanaged.passUnretained(box).toOpaque()
            let readProc: AudioFile_ReadProc = { inClientData, inPosition, requestCount, buffer, actualCount in
                let memBox = Unmanaged<InMemoryAudioBufferBox>.fromOpaque(inClientData).takeUnretainedValue()
                let total = Int64(memBox.data.count)
                if inPosition < 0 || inPosition >= total {
                    actualCount.pointee = 0
                    return noErr
                }
                let available = Int(min(Int64(requestCount), total - inPosition))
                if available > 0 {
                    memBox.data.withUnsafeBytes { raw in
                        if let base = raw.baseAddress {
                            memcpy(buffer, base.advanced(by: Int(inPosition)), available)
                        }
                    }
                }
                actualCount.pointee = UInt32(available)
                return noErr
            }
            let getSizeProc: AudioFile_GetSizeProc = { inClientData in
                let memBox = Unmanaged<InMemoryAudioBufferBox>.fromOpaque(inClientData).takeUnretainedValue()
                return Int64(memBox.data.count)
            }

            let hint = fileTypeHint(forExtension: fileExtension)
            var audioFileRef: AudioFileID?
            var openStatus = AudioFileOpenWithCallbacks(
                clientPtr,
                readProc,
                nil,
                getSizeProc,
                nil,
                hint,
                &audioFileRef
            )
            if openStatus != noErr && hint != 0 {
                openStatus = AudioFileOpenWithCallbacks(
                    clientPtr,
                    readProc,
                    nil,
                    getSizeProc,
                    nil,
                    0,
                    &audioFileRef
                )
            }
            guard openStatus == noErr, let audioFile = audioFileRef else {
                return nil
            }
            var extRef: ExtAudioFileRef?
            guard ExtAudioFileWrapAudioFileID(audioFile, false, &extRef) == noErr,
                  let extFile = extRef else {
                AudioFileClose(audioFile)
                return nil
            }
            let decoded = readExtAudioFileTo16kMono(extFile)
            ExtAudioFileDispose(extFile)
            AudioFileClose(audioFile)
            return decoded
        }
    }

    /// Decodes elementary ADTS `.aac`, `.mp3`, or `.ac3` bytes into `16 kHz` mono `Float32` in-memory via `AudioFileOpenWithCallbacks`,
    /// falling back to a temp file only for containers `AudioFile` rejects.
    nonisolated static func decodeElementaryAudioTo16kMono(
        data: Data,
        fileExtension: String
    ) -> [Float]? {
        guard data.count >= 64 else { return nil }
        if let inMemory = decodeAudioInMemoryViaCallbacks(data: data, fileExtension: fileExtension) {
            return inMemory
        }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-stt-es-\(UUID().uuidString).\(fileExtension)")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        do {
            try data.write(to: tmpURL, options: .atomic)
        } catch {
            return nil
        }

        var extRef: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(tmpURL as CFURL, &extRef) == noErr,
              let extFile = extRef else {
            return nil
        }
        defer { ExtAudioFileDispose(extFile) }
        return readExtAudioFileTo16kMono(extFile)
    }

    /// Decodes an fMP4 (`init.mp4 + segment.m4s`) buffer to `16 kHz` mono `Float32` (trying in-memory `AudioFileOpenWithCallbacks`
    /// first, then falling back to `AVAssetReader` for fragmented `moof`/`tfdt` streams).
    /// CRITICAL: Leave `reader.timeRange` open because fMP4 `tfdt` base media decode time starts at `T > 0`!
    nonisolated static func decodeFMP4SegmentTo16kMono(combinedMP4Data: Data) async -> [Float]? {
        guard combinedMP4Data.count >= 128 else { return nil }
        if let inMemory = decodeAudioInMemoryViaCallbacks(data: combinedMP4Data, fileExtension: "mp4") {
            return inMemory
        }
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-stt-fmp4-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        do {
            try combinedMP4Data.write(to: tmpURL, options: .atomic)
        } catch {
            return nil
        }
        let asset = AVURLAsset(url: tmpURL)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let reader = try? AVAssetReader(asset: asset) else {
            return nil
        }
        return readMonoFloatSamples(reader: reader, track: track, sampleRate: 16_000, maxSeconds: 30.0)
    }

    nonisolated fileprivate static func readMonoFloatSamples(
        reader: AVAssetReader,
        track: AVAssetTrack,
        sampleRate: Double,
        maxSeconds: Double
    ) -> [Float]? {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }

        let maxCount = max(1, Int(sampleRate * maxSeconds))
        var samples: [Float] = []
        samples.reserveCapacity(min(maxCount, Int(sampleRate * 12)))

        while let sb = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(sb) {
                var length = 0
                var dataPtr: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(
                    block,
                    atOffset: 0,
                    lengthAtOffsetOut: nil,
                    totalLengthOut: &length,
                    dataPointerOut: &dataPtr
                )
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
            }
            CMSampleBufferInvalidate(sb)
            if samples.count >= maxCount { break }
        }
        reader.cancelReading()
        return samples.isEmpty ? nil : samples
    }
}

// MARK: - Off-RT Serial Audio Pump for Internal MTAudioProcessingTap (Remote MP4 / Cloud Direct Streams)

private final class SpeechRequestFeeder: @unchecked Sendable {
    private let lock = NSLock()
    private let drainQueue = DispatchQueue(label: "meine.live-stt.drain", qos: .userInitiated)
    private var drainTimer: DispatchSourceTimer?
    private weak var boundRing: SpeechAudioRingBuffer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var utteranceWindowCallback: (@Sendable ([Float], Double, UInt64) -> Void)?
    private var utteranceBuffer: [Float] = []
    private var preRollBuffer: [Float] = []
    private var utteranceSpeechSamples: Int = 0
    private var utteranceSilenceMs: Double = 0
    private var utteranceAccumSeconds: Double = 0
    private var nextUtteranceSeqID: UInt64 = 0

    // Continuous 2nd-order 300–3400 Hz RBJ bandpass biquad state (f0 = 1100 Hz, Q = 0.65 @ 16 kHz) + adaptive noise floor
    private var bqX1: Float = 0
    private var bqX2: Float = 0
    private var bqY1: Float = 0
    private var bqY2: Float = 0
    private var noiseFloor: Float = 0.0016

    private static let bqB0: Float = {
        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let alpha = sin(w0) / (2.0 * 0.65)
        return Float(alpha / (1.0 + alpha))
    }()
    private static let bqB2: Float = -bqB0
    private static let bqA1: Float = {
        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let alpha = sin(w0) / (2.0 * 0.65)
        return Float((-2.0 * cos(w0)) / (1.0 + alpha))
    }()
    private static let bqA2: Float = {
        let w0 = 2.0 * Double.pi * 1100.0 / 16_000.0
        let alpha = sin(w0) / (2.0 * 0.65)
        return Float((1.0 - alpha) / (1.0 + alpha))
    }()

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
    private let isDrainingActive = Atomic<Bool>(false)

    func setRequest(_ req: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = req
        lock.unlock()
    }

    func setUtteranceCallback(_ cb: (@Sendable ([Float], Double, UInt64) -> Void)?) {
        lock.lock()
        utteranceWindowCallback = cb
        utteranceBuffer.removeAll(keepingCapacity: true)
        preRollBuffer.removeAll(keepingCapacity: true)
        utteranceSpeechSamples = 0
        utteranceSilenceMs = 0
        utteranceAccumSeconds = 0
        nextUtteranceSeqID = 0
        lock.unlock()
    }

    func setPlaybackActive(_ active: Bool) {
        isPlaybackActiveFlag.store(active, ordering: .relaxed)
    }

    var msSinceLastVoice: Double {
        let last = lastVoiceTimestampNs.load(ordering: .relaxed)
        guard last > 0 else { return 0 }
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= last else { return 0 }
        return Double(now - last) / 1_000_000.0
    }

    func startDraining(ring: SpeechAudioRingBuffer) {
        stopDraining()
        lock.lock()
        boundRing = ring
        utteranceBuffer.removeAll(keepingCapacity: true)
        preRollBuffer.removeAll(keepingCapacity: true)
        utteranceSpeechSamples = 0
        utteranceSilenceMs = 0
        utteranceAccumSeconds = 0
        bqX1 = 0; bqX2 = 0; bqY1 = 0; bqY2 = 0
        noiseFloor = 0.0016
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

    func stopDraining() {
        isDrainingActive.store(false, ordering: .relaxed)
        lock.lock()
        let oldTimer = drainTimer
        drainTimer = nil
        boundRing = nil
        utteranceWindowCallback = nil
        utteranceBuffer.removeAll(keepingCapacity: false)
        preRollBuffer.removeAll(keepingCapacity: false)
        utteranceSpeechSamples = 0
        lock.unlock()
        oldTimer?.cancel()
    }

    private func computeChunkSpeechBandRMS(count: Int) -> Float {
        guard count > 0 else { return 0 }
        let b0 = Self.bqB0
        let b2 = Self.bqB2
        let a1 = Self.bqA1
        let a2 = Self.bqA2
        var x1 = bqX1
        var x2 = bqX2
        var y1 = bqY1
        var y2 = bqY2
        var sumSq: Float = 0
        for i in 0..<count {
            let raw = downsampledScratch[i]
            let s = raw.isFinite ? raw : 0
            let y0 = b0 * s + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = s
            y2 = y1
            y1 = y0
            sumSq += y0 * y0
        }
        bqX1 = x1
        bqX2 = x2
        bqY1 = y1
        bqY2 = y2
        return sqrt(sumSq / Float(count))
    }

    private func feedUtteranceChunkerIfActive(
        samples: ArraySlice<Float>,
        isSpeech: Bool,
        chunkMs: Double
    ) {
        lock.lock()
        let cb = utteranceWindowCallback
        lock.unlock()
        guard let cb else { return }

        var readyWindow: ([Float], Double, UInt64)? = nil
        lock.lock()
        if isSpeech {
            if utteranceBuffer.isEmpty && !preRollBuffer.isEmpty {
                utteranceBuffer.append(contentsOf: preRollBuffer)
                preRollBuffer.removeAll(keepingCapacity: true)
            }
            utteranceBuffer.append(contentsOf: samples)
            utteranceSpeechSamples += samples.count
            utteranceSilenceMs = 0
            utteranceAccumSeconds = Double(utteranceBuffer.count) / targetSampleRate
            if utteranceBuffer.count >= 57_600 { // 3.6s max utterance chunk for low-latency Cloud/Local AI
                let dur = Double(utteranceBuffer.count) / targetSampleRate
                nextUtteranceSeqID &+= 1
                readyWindow = (utteranceBuffer, dur, nextUtteranceSeqID)
                utteranceBuffer = Array(utteranceBuffer.suffix(3_200)) // 200ms overlap
                utteranceSpeechSamples = utteranceBuffer.count
                utteranceAccumSeconds = Double(utteranceBuffer.count) / targetSampleRate
            }
        } else {
            preRollBuffer.append(contentsOf: samples)
            if preRollBuffer.count > 1_920 { // Keep 120ms pre-onset lead-in for crisp short words ("Wait!", "George!", "No!")
                preRollBuffer.removeFirst(preRollBuffer.count - 1_920)
            }
            if !utteranceBuffer.isEmpty {
                if utteranceSilenceMs < 480 {
                    utteranceBuffer.append(contentsOf: samples)
                }
                utteranceSilenceMs += chunkMs
                if utteranceSilenceMs >= 380 {
                    if utteranceBuffer.count >= 4_000 && utteranceSpeechSamples >= 2_200 {
                        // Capture all >= 250ms utterances (4,000 samples @ 16kHz) cleanly!
                        let dur = Double(utteranceBuffer.count) / targetSampleRate
                        nextUtteranceSeqID &+= 1
                        readyWindow = (utteranceBuffer, dur, nextUtteranceSeqID)
                    }
                    utteranceBuffer.removeAll(keepingCapacity: true)
                    utteranceSpeechSamples = 0
                    utteranceSilenceMs = 0
                    utteranceAccumSeconds = 0
                }
            }
        }
        lock.unlock()
        if let (win, dur, seq) = readyWindow {
            cb(win, dur, seq)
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
        guard isPlaybackActiveFlag.load(ordering: .relaxed) else { return }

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

        let speechBandRMS = computeChunkSpeechBandRMS(count: outCount)
        let threshold = max(0.0028, noiseFloor * 1.75)
        let isSpeech = speechBandRMS > threshold
        if speechBandRMS <= noiseFloor {
            noiseFloor = max(0.0008, noiseFloor * 0.88 + speechBandRMS * 0.12)
        } else if !isSpeech {
            noiseFloor = min(0.035, noiseFloor * 0.94 + speechBandRMS * 0.06)
        } else {
            noiseFloor = min(0.035, noiseFloor * 0.995 + min(speechBandRMS, noiseFloor * 2.2) * 0.005)
        }

        let chunkMs = (Double(outCount) / targetSampleRate) * 1000.0
        let slice = downsampledScratch[0..<outCount]
        if isSpeech {
            SharedRecentVoiceBuffer.shared.record(slice: slice)
        }
        feedUtteranceChunkerIfActive(samples: slice, isSpeech: isSpeech, chunkMs: chunkMs)

        if isSpeech {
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
}

// MARK: - MainActor Observable LiveAudioSubtitleEngine (100% Zero-Mic, PiP-Safe)

@MainActor
@Observable
final class LiveAudioSubtitleEngine {
    private enum CueTranslationState: Equatable, Sendable {
        case notNeeded
        case pending
        case inFlight
        case tier1Ready
        case finalReady
        case failed
    }

    private struct DualTextLiveCue: Sendable {
        let stableUID: String
        var start: Double
        var end: Double
        var originalText: String
        var translatedText: String?
        var state: CueTranslationState
    }

    var isRunning = false
    var isExtractingWhisper = false
    var mode: LiveSTTMode = .internalAudioTap
    var language: LiveSTTLanguage = .auto
    var recognitionEngine: LiveSTTRecognitionEngine = .autoBest
    var autoTranslateToVietnamese: Bool = true {
        didSet {
            if autoTranslateToVietnamese != oldValue {
                handleAutoTranslateToggled(from: oldValue, to: autoTranslateToVietnamese)
            }
        }
    }
    var translationEngine: LiveSTTTranslationEngine = .aiHybrid
    var isUsingAIForCurrentCaption = false
    var statusMessage: String? = nil
    var liveText: String = ""
    var translatedLiveText: String = ""
    var generatedCues: [SubtitleCue] = []

    var displayCaption: (primary: String, secondary: String?)? {
        let orig = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty else { return nil }
        if autoTranslateToVietnamese && language != .vietnamese && !Self.isLikelyVietnameseText(orig) {
            let vi = translatedLiveText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vi.isEmpty {
                if vi.hasPrefix("[Chưa dịch]") {
                    return (primary: vi, secondary: nil)
                }
                return (primary: vi, secondary: orig)
            }
            if liveTranslationFailed {
                return (primary: "[Chưa dịch] \(orig)", secondary: nil)
            }
            if liveTranslationInFlight && !liveTranslationFlashWaitExpired {
                if let held = heldTranslatedCaption, !held.primary.isEmpty {
                    return held
                }
                return nil
            }
        }
        return (primary: orig, secondary: nil)
    }

    /// Stable speakable caption contract for `SubtitleTTSDriver` (Track C):
    /// - `id` is a monotonic utterance/cue key that NEVER changes when Tier-2 LLM refines Tier-1 translation in place.
    /// - Returns `nil` while foreign speech is still awaiting Vietnamese translation or if translation failed (`[Chưa dịch]`).
    var currentSpeakableCaption: (id: String, text: String)? {
        let orig = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !orig.isEmpty,
              !activeSpeakableID.isEmpty,
              isCurrentLiveCaptionCommitted else {
            return nil
        }
        let candidate: String
        if autoTranslateToVietnamese && language != .vietnamese && !Self.isLikelyVietnameseText(orig) {
            let vi = translatedLiveText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !vi.isEmpty, !vi.hasPrefix("[Chưa dịch]") else {
                return nil
            }
            candidate = vi
        } else {
            guard !orig.hasPrefix("[Chưa dịch]") else {
                return nil
            }
            candidate = orig
        }
        guard candidate.unicodeScalars.contains(where: { CharacterSet.alphanumerics.contains($0) }) else {
            return nil
        }
        return (id: activeSpeakableID, text: candidate)
    }

    @ObservationIgnored private let feeder = SpeechRequestFeeder()
    @ObservationIgnored private let lookaheadExtractor = StreamLookaheadAudioExtractor()
    @ObservationIgnored private let lookaheadBuffer = LookaheadUtteranceBuffer()
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var activeRequest: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var activeTask: SFSpeechRecognitionTask?
    @ObservationIgnored private var rotationTask: Task<Void, Never>?
    @ObservationIgnored private var watchdogTask: Task<Void, Never>?
    @ObservationIgnored private var lookaheadProducerTask: Task<Void, Never>?
    @ObservationIgnored private var lookaheadConsumerTask: Task<Void, Never>?
    @ObservationIgnored private var lookaheadBatchFlushTask: Task<Void, Never>?
    @ObservationIgnored private var backfillTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var playheadSyncTask: Task<Void, Never>?
    @ObservationIgnored private var captionTTLTask: Task<Void, Never>?
    @ObservationIgnored private var fastTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var aiTranslateTask: Task<Void, Never>?
    @ObservationIgnored private var flashWaitGuardTask: Task<Void, Never>?
    @ObservationIgnored private var applePauseCommitTask: Task<Void, Never>?

    @ObservationIgnored private var dualCues: [DualTextLiveCue] = []
    @ObservationIgnored private var nextDualCueCounter: UInt64 = 0
    @ObservationIgnored private var pendingBatchCueUIDs: [String] = []
    @ObservationIgnored private var inFlightTranslationUIDs: Set<String> = []
    @ObservationIgnored private var lastLookaheadOriginalText: String = ""

    @ObservationIgnored private var activeSpeakableID: String = ""
    @ObservationIgnored private var nextTapSpeakableCounter: UInt64 = 0
    @ObservationIgnored private var isCurrentLiveCaptionCommitted: Bool = false
    @ObservationIgnored private var lastCommittedTapUtteranceSeqID: UInt64 = 0
    @ObservationIgnored private var activeTapDualCueUID: String? = nil
    @ObservationIgnored private var committedAppleUTF16Offset: Int = 0

    @ObservationIgnored private var liveTranslationInFlight: Bool = false
    @ObservationIgnored private var liveTranslationFlashWaitExpired: Bool = false
    @ObservationIgnored private var liveTranslationFailed: Bool = false
    @ObservationIgnored private var heldTranslatedCaption: (primary: String, secondary: String?)? = nil

    @ObservationIgnored private var processedLookaheadKeys: Set<String> = []
    @ObservationIgnored private var lastTranslatedSource: String = ""
    @ObservationIgnored private var sessionToken: UInt64 = 0
    @ObservationIgnored private var windowToken: UInt64 = 0
    @ObservationIgnored private var windowStartedAt: Date = .distantPast
    @ObservationIgnored private var consecutiveErrorCount: Int = 0
    @ObservationIgnored private var consecutiveCloudSTTFailures: Int = 0
    @ObservationIgnored private var consecutiveSenseVoiceFailures: Int = 0
    @ObservationIgnored private var didAttemptFallbackSpeechAuth: Bool = false
    @ObservationIgnored private var translationSeqID: UInt64 = 0
    @ObservationIgnored private var lastAppliedAISeqID: UInt64 = 0
    @ObservationIgnored private var recentTranslationHistory: [(source: String, translated: String)] = []
    @ObservationIgnored private var timeProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var playingProvider: (@MainActor () -> Bool)?
    @ObservationIgnored private var bufferingProvider: (@MainActor () -> Bool)?
    @ObservationIgnored private var rateProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var bufferedEndProvider: (@MainActor () -> Double)?
    @ObservationIgnored private var translationContextProvider: (@MainActor () -> LiveSTTTranslationContext)?
    @ObservationIgnored var allowMicrophoneFallback: Bool = false
    @ObservationIgnored var sessionOwner: AudioSessionOwner = .cinema
    @ObservationIgnored private weak var boundDSP: CinemaAudioDSPProcessor?
    @ObservationIgnored private var notificationObservers: [NSObjectProtocol] = []

    init() {}

    func setPlaybackActive(_ playing: Bool) {
        feeder.setPlaybackActive(playing)
    }

    func setTranslationContextProvider(_ provider: (@MainActor () -> LiveSTTTranslationContext)?) {
        translationContextProvider = provider
    }

    func resetForNewMedia(dsp: CinemaAudioDSPProcessor?) {
        stop(dsp: dsp)
        dualCues.removeAll()
        generatedCues = []
        recentTranslationHistory = []
        processedLookaheadKeys.removeAll()
        pendingBatchCueUIDs.removeAll()
        inFlightTranslationUIDs.removeAll()
        lastLookaheadOriginalText = ""
        heldTranslatedCaption = nil
        statusMessage = nil
        Task {
            await lookaheadExtractor.reset()
            await lookaheadBuffer.clear()
        }
    }

    // MARK: - Pure Testable Helpers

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

    nonisolated static func resolveEffectiveRecognitionEngine(
        preferred: LiveSTTRecognitionEngine,
        hasConfiguredAI: Bool,
        hasLocalSenseVoice: Bool
    ) -> LiveSTTRecognitionEngine {
        switch preferred {
        case .autoBest:
            if hasConfiguredAI { return .cloudAI }
            if hasLocalSenseVoice { return .localAI }
            return .appleSpeech
        case .cloudAI:
            if hasConfiguredAI { return .cloudAI }
            return hasLocalSenseVoice ? .localAI : .appleSpeech
        case .localAI:
            if hasLocalSenseVoice { return .localAI }
            return hasConfiguredAI ? .cloudAI : .appleSpeech
        case .appleSpeech:
            return .appleSpeech
        }
    }

    nonisolated static func backoffDelaySeconds(consecutiveErrors: Int) -> Double {
        switch consecutiveErrors {
        case ...1: return 0.4
        case 2: return 1.2
        default: return 3.0
        }
    }

    private nonisolated static let uniqueVietnameseCharacters = Set<Character>(
        "ăắằẳẵặấầẩẫậđếềểễệốồổỗộơớờởỡợưứừửữựảẻỉỏủỷạẹịọụỵỹĂẮẰẲẴẶẤẦẨẪẬĐẾỀỂỄỆỐỒỔỖỘƠỚỜỞỠỢƯỨỪỬỮỰẢẺỈỎỦỶẠẸỊỌỤỴỸ"
    )

    private nonisolated static let coreVietnameseWords: Set<String> = [
        "không", "những", "được", "người", "chúng", "nhưng", "trong", "mình",
        "của", "với", "này", "đang", "phải", "thế", "chưa", "biết", "rồi"
    ]

    /// Fast `0ms` heuristic detecting whether transcribed speech is already in Vietnamese.
    nonisolated static func isLikelyVietnameseText(_ raw: String) -> Bool {
        let trimmed = raw.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            // Reject CJK, Kana, Hangul, Thai scripts immediately
            if (0x3040...0x30FF).contains(v)
                || (0x3400...0x9FFF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
                || (0x0E00...0x0E7F).contains(v) {
                return false
            }
        }
        if trimmed.contains(where: { uniqueVietnameseCharacters.contains($0) }) {
            return true
        }
        let words = trimmed.lowercased()
            .components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }
        var hits = 0
        for w in words where coreVietnameseWords.contains(w) {
            hits += 1
            if hits >= 2 { return true }
        }
        return false
    }

    /// Deduplicates repeated boundary words/characters produced by 300ms monologue overlap slicing.
    nonisolated static func deduplicateOverlapPrefix(previousText: String, newText: String) -> String {
        let prev = previousText.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prev.isEmpty, !next.isEmpty else { return next }

        let prevWords = prev.split(whereSeparator: \.isWhitespace)
        let nextWords = next.split(whereSeparator: \.isWhitespace)
        if prevWords.count >= 2 && nextWords.count >= 2 {
            func normWord(_ s: Substring) -> String {
                s.trimmingCharacters(in: .punctuationCharacters).lowercased()
            }
            let maxOverlap = min(4, min(prevWords.count, nextWords.count - 1))
            if maxOverlap >= 1 {
                for k in stride(from: maxOverlap, through: 1, by: -1) {
                    var match = true
                    for i in 0..<k {
                        let pw = normWord(prevWords[prevWords.count - k + i])
                        let nw = normWord(nextWords[i])
                        if pw.isEmpty || pw != nw {
                            match = false
                            break
                        }
                    }
                    if match {
                        // Require >= 4 chars on single-word overlap so common articles ("a", "I") aren't over-trimmed
                        if k == 1 && normWord(nextWords[0]).count < 4 { continue }
                        let trimmedWords = nextWords.dropFirst(k)
                        let joined = trimmedWords.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !joined.isEmpty { return joined }
                    }
                }
            }
        } else {
            // Unspaced CJK suffix-prefix overlap check (2..6 characters)
            let pChars = Array(prev.trimmingCharacters(in: .punctuationCharacters))
            let nChars = Array(next)
            let maxK = min(6, min(pChars.count, nChars.count - 1))
            if maxK >= 2 {
                for k in stride(from: maxK, through: 2, by: -1) {
                    if Array(pChars.suffix(k)) == Array(nChars.prefix(k)) {
                        let rest = String(nChars.dropFirst(k)).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !rest.isEmpty { return rest }
                    }
                }
            }
        }
        return next
    }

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
            writeLE16(1, at: 20)
            writeLE16(1, at: 22)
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

        if let lastIdx = out.indices.last, out[lastIdx].start <= safeTime {
            if out[lastIdx].text == clean && abs(safeTime - out[lastIdx].start) < dur {
                out[lastIdx].end = max(out[lastIdx].end, safeTime + dur)
                return out
            }
            if out[lastIdx].end > safeTime && safeTime > out[lastIdx].start {
                out[lastIdx].end = max(out[lastIdx].start + 0.35, safeTime)
            }
            let nextID = (out.last?.id ?? 0) + 1
            out.append(SubtitleCue(id: nextID, start: safeTime, end: safeTime + dur, text: clean))
            return out
        }

        // Out-of-order / seek lookahead insertion: maintain sorted `start` invariant for O(log N) lookup
        let end = safeTime + dur
        var low = 0
        var high = out.count
        while low < high {
            let mid = (low + high) >> 1
            if out[mid].start < safeTime {
                low = mid + 1
            } else {
                high = mid
            }
        }
        if low > 0 && out[low - 1].text == clean && abs(safeTime - out[low - 1].start) < dur {
            out[low - 1].end = max(out[low - 1].end, end)
            return out
        }
        if low < out.count && out[low].text == clean && abs(out[low].start - safeTime) < 0.8 {
            out[low].end = max(out[low].end, end)
            return out
        }
        if low > 0 && out[low - 1].end > safeTime {
            out[low - 1].end = max(out[low - 1].start + 0.35, safeTime)
        }
        let clampedEnd = (low < out.count && out[low].start > safeTime) ? min(end, out[low].start) : end
        out.insert(SubtitleCue(id: out.count + 1, start: safeTime, end: max(safeTime + 0.45, clampedEnd), text: clean), at: low)
        for idx in out.indices {
            out[idx] = SubtitleCue(id: idx + 1, start: out[idx].start, end: out[idx].end, text: out[idx].text)
        }
        return out
    }

    /// O(log N) binary search for the active cue at `currentTime`.
    nonisolated static func findActiveCue(in sortedCues: [SubtitleCue], at currentTime: Double) -> SubtitleCue? {
        guard !sortedCues.isEmpty else { return nil }
        var low = 0
        var high = sortedCues.count - 1
        var candidateIdx = -1
        while low <= high {
            let mid = (low + high) >> 1
            if sortedCues[mid].start <= currentTime + 0.08 {
                candidateIdx = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidateIdx >= 0 else { return nil }
        let cue = sortedCues[candidateIdx]
        if currentTime <= cue.end + 0.22 {
            return cue
        }
        return nil
    }

    private static func findActiveDualCueIndex(in sortedCues: [DualTextLiveCue], at currentTime: Double) -> Int? {
        guard !sortedCues.isEmpty else { return nil }
        var low = 0
        var high = sortedCues.count - 1
        var candidateIdx = -1
        while low <= high {
            let mid = (low + high) >> 1
            if sortedCues[mid].start <= currentTime + 0.08 {
                candidateIdx = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidateIdx >= 0 else { return nil }
        if currentTime <= sortedCues[candidateIdx].end + 0.22 {
            return candidateIdx
        }
        return nil
    }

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
        case .auto, .japanese, .english, .korean, .chinese:
            return true
        default:
            return false
        }
    }

    nonisolated static func isLikelyHLSStreamURL(_ url: URL?) -> Bool {
        guard let url, !url.isFileURL else { return false }
        if HLSAdCleaner.isHLSURL(url) || MeineHLSResourceLoader.isCustomHLSScheme(url) {
            return true
        }
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "meine-abyss" {
            return true
        }
        let host = (url.host ?? "").lowercased()
        if host == "127.0.0.1" || host == "localhost" {
            let pathLower = url.path.lowercased()
            if pathLower.contains(".m3u8")
                || pathLower.contains("/playlist")
                || pathLower.contains("/master")
                || pathLower.contains("/hls/") {
                return true
            }
        }
        return false
    }

    static func isEffectiveHLSStream(_ url: URL?) -> Bool {
        guard let url, !url.isFileURL else { return false }
        return isLikelyHLSStreamURL(url)
            || MeineHLSResourceLoader.shared.segmentTable(forStreamURL: url) != nil
    }

    // MARK: - Dual `(originalText, translatedText)` Storage & Reactive Backfill

    private func projectedCueText(for dual: DualTextLiveCue) -> String {
        if autoTranslateToVietnamese && language != .vietnamese && !Self.isLikelyVietnameseText(dual.originalText) {
            if let vi = dual.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines), !vi.isEmpty {
                return vi
            }
            if dual.state == .failed {
                return "[Chưa dịch] \(dual.originalText)"
            }
        }
        return dual.originalText
    }

    private func rebuildGeneratedCuesFromDual() {
        generatedCues = dualCues.enumerated().map { idx, dual in
            SubtitleCue(
                id: idx + 1,
                start: dual.start,
                end: dual.end,
                text: projectedCueText(for: dual)
            )
        }
    }

    @discardableResult
    private func upsertDualCue(
        start: Double,
        end: Double,
        originalText: String,
        translatedText: String?,
        state: CueTranslationState
    ) -> String {
        let cleanOrig = originalText
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOrig.isEmpty else { return "" }
        let cleanTrans = translatedText?
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let safeStart = max(0, start)
        let safeEnd = max(safeStart + 0.8, end)
        let dur = safeEnd - safeStart

        // Binary search insertion position in `dualCues`
        var low = 0
        var high = dualCues.count
        while low < high {
            let mid = (low + high) >> 1
            if dualCues[mid].start < safeStart {
                low = mid + 1
            } else {
                high = mid
            }
        }

        if low > 0 && dualCues[low - 1].originalText == cleanOrig && abs(safeStart - dualCues[low - 1].start) < max(1.2, dur) {
            dualCues[low - 1].end = max(dualCues[low - 1].end, safeEnd)
            if let cleanTrans, !cleanTrans.isEmpty {
                dualCues[low - 1].translatedText = cleanTrans
                dualCues[low - 1].state = state
            }
            rebuildGeneratedCuesFromDual()
            return dualCues[low - 1].stableUID
        }
        if low < dualCues.count && dualCues[low].originalText == cleanOrig && abs(dualCues[low].start - safeStart) < 0.85 {
            dualCues[low].end = max(dualCues[low].end, safeEnd)
            if let cleanTrans, !cleanTrans.isEmpty {
                dualCues[low].translatedText = cleanTrans
                dualCues[low].state = state
            }
            rebuildGeneratedCuesFromDual()
            return dualCues[low].stableUID
        }

        if low > 0 && dualCues[low - 1].end > safeStart {
            dualCues[low - 1].end = max(dualCues[low - 1].start + 0.35, safeStart)
        }
        let clampedEnd = (low < dualCues.count && dualCues[low].start > safeStart)
            ? max(safeStart + 0.45, min(safeEnd, dualCues[low].start))
            : safeEnd

        nextDualCueCounter &+= 1
        let uid = "stt-cue-\(nextDualCueCounter)"
        let entry = DualTextLiveCue(
            stableUID: uid,
            start: safeStart,
            end: clampedEnd,
            originalText: cleanOrig,
            translatedText: (cleanTrans?.isEmpty == false) ? cleanTrans : nil,
            state: state
        )
        dualCues.insert(entry, at: low)
        rebuildGeneratedCuesFromDual()
        return uid
    }

    private func updateDualCueTranslation(
        stableUID: String,
        translatedText: String?,
        state: CueTranslationState,
        isAI: Bool
    ) {
        guard let idx = dualCues.firstIndex(where: { $0.stableUID == stableUID }) else { return }
        if let t = translatedText?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            dualCues[idx].translatedText = t
        }
        dualCues[idx].state = state
        rebuildGeneratedCuesFromDual()

        if mode == .streamLookahead, isRunning {
            let now = timeProvider?() ?? dualCues[idx].start
            syncPlayhead(at: now)
        } else if mode == .internalAudioTap, activeTapDualCueUID == stableUID {
            if let vi = dualCues[idx].translatedText, !vi.isEmpty {
                translatedLiveText = vi
                liveTranslationInFlight = false
                liveTranslationFailed = false
                isUsingAIForCurrentCaption = isAI
                heldTranslatedCaption = (primary: vi, secondary: dualCues[idx].originalText)
            } else if state == .failed {
                liveTranslationInFlight = false
                liveTranslationFailed = true
                translatedLiveText = "[Chưa dịch] \(dualCues[idx].originalText)"
            }
        }
    }

    private func handleAutoTranslateToggled(from oldValue: Bool, to newValue: Bool) {
        guard !oldValue && newValue else {
            // Transitioned ON -> OFF: restore original language immediately
            fastTranslateTask?.cancel()
            aiTranslateTask?.cancel()
            backfillTranslateTask?.cancel()
            flashWaitGuardTask?.cancel()
            liveTranslationInFlight = false
            liveTranslationFailed = false
            translatedLiveText = ""
            isUsingAIForCurrentCaption = false
            rebuildGeneratedCuesFromDual()
            if mode == .streamLookahead, isRunning {
                syncPlayhead(at: timeProvider?() ?? 0)
            }
            return
        }

        // Retroactive Toggle-ON Backfill (`false -> true`):
        // 1) Immediately project any already-translated cues
        rebuildGeneratedCuesFromDual()
        let playhead = max(0, timeProvider?() ?? 0)
        if mode == .streamLookahead, isRunning {
            syncPlayhead(at: playhead)
        }

        // 2) Immediately trigger translation of current `liveText` if active & foreign
        let currentOrig = liveText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !currentOrig.isEmpty && language != .vietnamese && !Self.isLikelyVietnameseText(currentOrig)
            && translatedLiveText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if mode == .internalAudioTap {
                scheduleLiveTranslation(
                    for: currentOrig,
                    isFinal: isCurrentLiveCaptionCommitted,
                    associatedCueUID: activeTapDualCueUID
                )
            }
        }

        // 3) Batch-translate all untranslated cues in `dualCues` with `end >= playhead - 2.0s` in place!
        guard language != .vietnamese else { return }
        let targetUIDs = dualCues
            .filter { cue in
                cue.end >= playhead - 2.0
                    && (cue.translatedText?.isEmpty != false)
                    && !Self.isLikelyVietnameseText(cue.originalText)
                    && !inFlightTranslationUIDs.contains(cue.stableUID)
            }
            .map(\.stableUID)

        guard !targetUIDs.isEmpty else { return }
        let token = sessionToken
        backfillTranslateTask?.cancel()
        backfillTranslateTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.backfillUntranslatedCuesInPlace(cueUIDs: targetUIDs, token: token)
        }
    }

    private func backfillUntranslatedCuesInPlace(cueUIDs: [String], token: UInt64) async {
        let now = max(0, timeProvider?() ?? 0)
        var urgentUIDs: [String] = []
        var batchUIDs: [String] = []
        for uid in cueUIDs {
            guard let cue = dualCues.first(where: { $0.stableUID == uid }),
                  cue.translatedText == nil else { continue }
            if cue.start - now < 2.8 {
                urgentUIDs.append(uid)
            } else {
                batchUIDs.append(uid)
            }
        }

        for uid in urgentUIDs {
            if Task.isCancelled || (isRunning && sessionToken != token) { return }
            await translateUrgentCueTwoTier(cueUID: uid, token: token)
        }

        var idx = 0
        while idx < batchUIDs.count {
            if Task.isCancelled || (isRunning && sessionToken != token) { return }
            let end = min(batchUIDs.count, idx + 4)
            let chunk = Array(batchUIDs[idx..<end])
            idx = end
            await translateCueBatchInPlace(cueUIDs: chunk, token: token)
        }
    }

    // MARK: - Unified Zero-Mic Entrypoint (HLS Lookahead + MIME-Sniffed HLS + Local MP4 + Direct MP4 Internal Tap)

    func startLiveSubtitles(
        streamURL: URL?,
        isUsingVLC: Bool = false,
        dsp: CinemaAudioDSPProcessor?,
        isPlaying: (@MainActor () -> Bool)? = nil,
        isBuffering: (@MainActor () -> Bool)? = nil,
        playbackRate: (@MainActor () -> Double)? = nil,
        bufferedEnd: (@MainActor () -> Double)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        stop(dsp: dsp)
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        bufferingProvider = isBuffering
        rateProvider = playbackRate
        bufferedEndProvider = bufferedEnd

        let isLocalFile = streamURL?.isFileURL ?? false
        let isHLS = Self.isEffectiveHLSStream(streamURL)

        // VLC on raw MKV/AVI non-HLS streams: NEVER activate iOS Microphone (.playAndRecord), keeping full movie volume!
        if isUsingVLC && !isHLS && !isLocalFile {
            isRunning = false
            statusMessage = "Luồng VLC (MKV/AVI) không dùng Micro để giữ 100% âm lượng phim — hãy dùng Dịch Hardsub OCR hoặc nạp .SRT"
            return
        }

        // HLS (both AVPlayer & VLC, including MIME-sniffed `#EXTM3U` streams!) or Local File: run 3-Stage Pipelined Stream Lookahead
        if let streamURL, (isHLS || isLocalFile) {
            await startStreamLookahead(streamURL: streamURL, isHLS: isHLS)
            return
        }

        // Remote Cloud / Direct MP4 in AVPlayer: use zero-Range real-time internal `MTAudioProcessingTap`
        if let dsp {
            await startInternalAudioTap(
                dsp: dsp,
                streamURL: streamURL,
                isPlaying: isPlaying,
                getCurrentTime: getCurrentTime
            )
        } else {
            statusMessage = "Luồng hiện tại không hỗ trợ tách âm nội bộ"
        }
    }

    // MARK: - Decoupled 3-Stage Producer–Slicer–Consumer Stream Lookahead (`HLS` & `Local MP4`)

    private func startStreamLookahead(streamURL: URL, isHLS: Bool) async {
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredCloudAudioAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )

        consecutiveCloudSTTFailures = 0
        consecutiveSenseVoiceFailures = 0
        didAttemptFallbackSpeechAuth = false

        if effRec == .appleSpeech {
            guard await ensureSpeechAuthorization() else {
                statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
                return
            }
            let loc = Locale(identifier: language.localeIdentifier)
            let primaryRec = SFSpeechRecognizer(locale: loc)
            let fallbackRec = (primaryRec?.isAvailable == true) ? primaryRec : SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
            guard let rec = fallbackRec, rec.isAvailable else {
                statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
                return
            }
            rec.defaultTaskHint = .dictation
            recognizer = rec
        } else if SFSpeechRecognizer.authorizationStatus() == .authorized {
            let loc = Locale(identifier: language.localeIdentifier)
            if let rec = SFSpeechRecognizer(locale: loc), rec.isAvailable {
                rec.defaultTaskHint = .dictation
                recognizer = rec
            }
        }

        mode = .streamLookahead
        isRunning = true
        consecutiveErrorCount = 0
        sessionToken &+= 1
        let token = sessionToken
        await lookaheadBuffer.clear()

        let engineLabel: String = {
            switch effRec {
            case .cloudAI: return "AI Đám mây"
            case .localAI: return "SenseVoice AI Cục bộ"
            case .appleSpeech, .autoBest: return "Apple Speech"
            }
        }()
        statusMessage = "Đang nghe thoại → phụ đề · \(engineLabel) (\(language.title))…"

        startPlayheadSyncLoop(token: token)
        lookaheadProducerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runLookaheadProducerLoop(token: token, streamURL: streamURL, isHLS: isHLS)
        }
        lookaheadConsumerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runLookaheadConsumerLoop(token: token)
        }
    }

    private func startPlayheadSyncLoop(token: UInt64) {
        playheadSyncTask?.cancel()
        playheadSyncTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.sessionToken == token, self.isRunning else { break }
                let now = self.timeProvider?() ?? 0
                self.syncPlayhead(at: now)
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Synchronizes `liveText` / `translatedLiveText` / `activeSpeakableID` strictly to the video playhead (`O(log N)`).
    func syncPlayhead(at currentTime: Double) {
        guard mode == .streamLookahead, isRunning else { return }
        if let idx = Self.findActiveDualCueIndex(in: dualCues, at: currentTime) {
            let active = dualCues[idx]
            if activeSpeakableID != active.stableUID { activeSpeakableID = active.stableUID }
            if !isCurrentLiveCaptionCommitted { isCurrentLiveCaptionCommitted = true }
            if liveText != active.originalText { liveText = active.originalText }

            if autoTranslateToVietnamese && language != .vietnamese && !Self.isLikelyVietnameseText(active.originalText) {
                if let vi = active.translatedText, !vi.isEmpty {
                    if translatedLiveText != vi { translatedLiveText = vi }
                    if liveTranslationInFlight { liveTranslationInFlight = false }
                    if liveTranslationFailed { liveTranslationFailed = false }
                    if heldTranslatedCaption?.primary != vi || heldTranslatedCaption?.secondary != active.originalText {
                        heldTranslatedCaption = (primary: vi, secondary: active.originalText)
                    }
                } else if active.state == .failed {
                    let failedText = "[Chưa dịch] \(active.originalText)"
                    if translatedLiveText != failedText { translatedLiveText = failedText }
                    if liveTranslationInFlight { liveTranslationInFlight = false }
                    if !liveTranslationFailed { liveTranslationFailed = true }
                } else {
                    if !translatedLiveText.isEmpty { translatedLiveText = "" }
                    if !liveTranslationInFlight { liveTranslationInFlight = true }
                    if liveTranslationFailed { liveTranslationFailed = false }
                    // Urgent rescue: if playhead reached an untranslated cue that wasn't already translating, trigger Tier-1 immediately
                    if !inFlightTranslationUIDs.contains(active.stableUID) {
                        let uid = active.stableUID
                        let token = sessionToken
                        Task { @MainActor [weak self] in
                            await self?.translateUrgentCueTwoTier(cueUID: uid, token: token)
                        }
                    }
                }
            } else {
                if !translatedLiveText.isEmpty { translatedLiveText = "" }
                if liveTranslationInFlight { liveTranslationInFlight = false }
                if liveTranslationFailed { liveTranslationFailed = false }
            }
        } else if !liveText.isEmpty || !activeSpeakableID.isEmpty || isCurrentLiveCaptionCommitted {
            if !liveText.isEmpty { liveText = "" }
            if !translatedLiveText.isEmpty { translatedLiveText = "" }
            if !activeSpeakableID.isEmpty { activeSpeakableID = "" }
            if isCurrentLiveCaptionCommitted { isCurrentLiveCaptionCommitted = false }
            if liveTranslationInFlight { liveTranslationInFlight = false }
            if liveTranslationFailed { liveTranslationFailed = false }
        }
    }

    /// Stage 1 + Stage 2: Ahead-of-Playhead Audio Prefetcher (`[now - 0.5s .. now + 22s]`, up to 2 concurrent HLS segments)
    /// feeding `VADSpeechBoundarySlicer` into `LookaheadUtteranceBuffer` without waiting for STT or translation.
    private func runLookaheadProducerLoop(token: UInt64, streamURL: URL, isHLS: Bool) async {
        var slicer = VADSpeechBoundarySlicer()
        var lastObservedTime: Double = -999

        while !Task.isCancelled && sessionToken == token && isRunning {
            let now = max(0, timeProvider?() ?? 0)
            if abs(now - lastObservedTime) > 12.0 {
                // User scrubbed to a new region: flush stale lookahead audio & refocus around new playhead immediately
                slicer.reset()
                await lookaheadBuffer.pruneOutside(playhead: now)
                lastLookaheadOriginalText = ""
            }
            lastObservedTime = now

            guard await lookaheadBuffer.hasCapacity() else {
                try? await Task.sleep(for: .milliseconds(120))
                continue
            }

            let rate = max(0.75, min(2.5, rateProvider?() ?? 1.0))
            let horizonSeconds = max(22.0, 16.0 * rate)

            if isHLS {
                guard let table = await lookaheadExtractor.resolveHLSTable(for: streamURL) else {
                    try? await Task.sleep(for: .milliseconds(380))
                    continue
                }
                let isBuffering = bufferingProvider?() ?? false
                let bufferedEnd = bufferedEndProvider?() ?? (now + 12.0)
                let effectiveHorizon: Double
                if table.isSingleHighBitrateMuxed {
                    if isBuffering && (bufferedEnd - now < 3.0) {
                        try? await Task.sleep(for: .milliseconds(300))
                        continue
                    }
                    effectiveHorizon = min(max(12.0, 12.0 * min(rate, 1.5)), horizonSeconds)
                } else {
                    effectiveHorizon = horizonSeconds
                }

                let candidates = table.segments.filter { seg in
                    seg.cleanEnd >= now - 0.5 && seg.cleanStart <= now + effectiveHorizon
                }
                var toDownload: [ResolvedHLSSegment] = []
                for seg in candidates {
                    let key = "seg:\(seg.index):\(Int(seg.cleanStart * 10))"
                    if processedLookaheadKeys.contains(key) { continue }
                    // Skip segments fully covered by existing cues (e.g. after backward scrub into already-transcribed region)
                    let alreadyCovered = dualCues.contains { $0.start <= seg.cleanEnd && $0.end >= seg.cleanStart + 0.3 }
                    if alreadyCovered {
                        processedLookaheadKeys.insert(key)
                        continue
                    }
                    toDownload.append(seg)
                    if toDownload.count >= 2 { break }
                }

                guard !toDownload.isEmpty else {
                    let tail = slicer.flushRemaining()
                    if !tail.isEmpty {
                        await lookaheadBuffer.enqueue(tail)
                    }
                    try? await Task.sleep(for: .milliseconds(220))
                    continue
                }

                for seg in toDownload {
                    processedLookaheadKeys.insert("seg:\(seg.index):\(Int(seg.cleanStart * 10))")
                }

                let extractor = lookaheadExtractor
                let headers = table.headers
                let downloaded = await withTaskGroup(of: (Int, ResolvedHLSSegment, [Float]?).self) { group -> [(Int, ResolvedHLSSegment, [Float]?)] in
                    for (orderIdx, seg) in toDownload.enumerated() {
                        group.addTask {
                            let pcm = await extractor.extractHLSSegmentPCM16k(segment: seg, tableHeaders: headers)
                            return (orderIdx, seg, pcm)
                        }
                    }
                    var collected: [(Int, ResolvedHLSSegment, [Float]?)] = []
                    collected.reserveCapacity(toDownload.count)
                    for await item in group {
                        collected.append(item)
                    }
                    collected.sort { $0.0 < $1.0 }
                    return collected
                }

                guard !Task.isCancelled, sessionToken == token, isRunning else { return }
                var slicedBatch: [SlicedLookaheadUtterance] = []
                for (_, seg, pcmOpt) in downloaded {
                    if let pcm = pcmOpt, !pcm.isEmpty {
                        let windows = slicer.ingest(samples16k: pcm, chunkStart: seg.cleanStart)
                        slicedBatch.append(contentsOf: windows)
                    } else {
                        let flushed = slicer.flushRemaining()
                        slicedBatch.append(contentsOf: flushed)
                    }
                }
                // If playhead is close (< 4.0s) and slicer is holding the first segment's speech without a full valley yet,
                // flush when no immediately adjacent unprocessed segment follows so initial dialogue appears promptly.
                if slicedBatch.isEmpty, let firstSeg = toDownload.first, firstSeg.cleanStart - now < 2.2 {
                    let nextUnprocessedExists = candidates.contains { seg in
                        seg.cleanStart >= (toDownload.last?.cleanEnd ?? 0) - 0.1
                            && !processedLookaheadKeys.contains("seg:\(seg.index):\(Int(seg.cleanStart * 10))")
                    }
                    if !nextUnprocessedExists {
                        slicedBatch.append(contentsOf: slicer.flushRemaining())
                    }
                }
                if !slicedBatch.isEmpty {
                    await lookaheadBuffer.enqueue(slicedBatch)
                }
            } else {
                // Local MP4 / MOV file: slice 6.0s windows ahead of playhead in `[now - 0.5 .. now + 22s]`
                let step: Double = 6.0
                let baseSlot = max(0, Int(floor(max(0, now - 0.5) / step)))
                let maxSlot = Int(floor((now + horizonSeconds) / step))
                var nextSlot: Int? = nil
                if baseSlot <= maxSlot {
                    for slot in baseSlot...maxSlot {
                        let key = "file:\(slot)"
                        if !processedLookaheadKeys.contains(key) {
                            nextSlot = slot
                            break
                        }
                    }
                }
                guard let slot = nextSlot else {
                    let tail = slicer.flushRemaining()
                    if !tail.isEmpty {
                        await lookaheadBuffer.enqueue(tail)
                    }
                    try? await Task.sleep(for: .milliseconds(260))
                    continue
                }
                processedLookaheadKeys.insert("file:\(slot)")
                let winStart = Double(slot) * step
                if let pcm = await StreamLookaheadAudioExtractor.extractLocalFileWindowPCM16k(
                    fileURL: streamURL,
                    startSeconds: winStart,
                    durationSeconds: step
                ), !pcm.isEmpty {
                    var windows = slicer.ingest(samples16k: pcm, chunkStart: winStart)
                    if windows.isEmpty && winStart - now < 2.5 {
                        windows.append(contentsOf: slicer.flushRemaining())
                    }
                    if !windows.isEmpty {
                        await lookaheadBuffer.enqueue(windows)
                    }
                } else {
                    let tail = slicer.flushRemaining()
                    if !tail.isEmpty {
                        await lookaheadBuffer.enqueue(tail)
                    }
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
        }
    }

    /// Stage 3 Consumer: Pops VAD-sliced utterance windows (`windowEnd >= now - 1.2s`), runs STT + Horizon-Gated Two-Tier Translation.
    private func runLookaheadConsumerLoop(token: UInt64) async {
        while !Task.isCancelled && sessionToken == token && isRunning {
            let now = max(0, timeProvider?() ?? 0)
            guard let window = await lookaheadBuffer.popNext(playhead: now) else {
                if !pendingBatchCueUIDs.isEmpty {
                    await flushPendingComfortableBatch(token: token)
                }
                try? await Task.sleep(for: .milliseconds(75))
                continue
            }

            await processLookaheadUtteranceWindow(token: token, window: window)

            let currentNow = max(0, timeProvider?() ?? 0)
            let earliestPendingStart = pendingBatchCueUIDs.compactMap { uid in
                dualCues.first(where: { $0.stableUID == uid })?.start
            }.min() ?? .greatestFiniteMagnitude
            let bufferEmpty = await lookaheadBuffer.isEmpty
            if pendingBatchCueUIDs.count >= 4
                || (pendingBatchCueUIDs.count >= 2 && bufferEmpty)
                || (earliestPendingStart - currentNow < 3.4 && !pendingBatchCueUIDs.isEmpty) {
                await flushPendingComfortableBatch(token: token)
            }
        }
    }

    private func processLookaheadUtteranceWindow(
        token: UInt64,
        window: SlicedLookaheadUtterance
    ) async {
        let samples16k = window.samples16k
        let windowStart = window.start
        let windowEnd = window.end
        guard sessionToken == token, isRunning, samples16k.count >= 2_400 else { return }

        // Gate 1: Speech-band formant energy check (300–3400 Hz)
        guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: samples16k) else {
            return
        }
        SharedRecentVoiceBuffer.shared.record(slice: samples16k.suffix(min(28_800, samples16k.count)))

        let nowBeforeVAD = max(0, timeProvider?() ?? 0)
        guard windowEnd >= nowBeforeVAD - 1.2 else { return }
        let isUrgentWindow = (windowStart - nowBeforeVAD) < 3.2

        // Gate 2: Single-pass Silero VAD (run AT MOST ONCE per window — never repeated inside SenseVoice!)
        if let vad = await LocalAIRuntimeEngine.shared.detectVoiceActivitySilero(
            samples16kMono: samples16k,
            highPriority: isUrgentWindow
        ), !vad.hasSpeech && vad.maxProbability < 0.30 {
            return
        }

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredCloudAudioAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )
        let shouldTranslateVi = autoTranslateToVietnamese && language != .vietnamese

        // 1) Cloud AI Multimodal / Whisper
        if effRec == .cloudAI && ctx.hasConfiguredCloudAudioAI && consecutiveCloudSTTFailures < 3 {
            let lowerBase = ctx.aiConfig.baseURL.lowercased()
            let isOneShotMultimodal = ctx.aiConfig.provider == .gemini
                || ctx.aiConfig.provider == .antigravity
                || lowerBase.contains("generativelanguage.googleapis.com")
                || lowerBase.contains("cloudcode-pa.googleapis.com")
                || lowerBase.contains("openrouter.ai")

            let wav = await Task.detached(priority: .userInitiated) {
                Self.buildWAVData(monoSamples: samples16k, sampleRate: 16_000)
            }.value

            do {
                let segs = try await AIGatewayClient.shared.transcribeAudioClipSegments(
                    wavData: wav,
                    language: language.whisperCode,
                    translateToVietnamese: isOneShotMultimodal && shouldTranslateVi,
                    movieTitle: ctx.movieTitle,
                    context: ctx.storyContext,
                    using: ctx.aiConfig
                )
                guard sessionToken == token, isRunning else { return }
                consecutiveCloudSTTFailures = 0
                if !segs.isEmpty {
                    for (segIdx, seg) in segs.enumerated() {
                        let segText = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !segText.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(segText) else { continue }

                        var rawOrig = (seg.originalText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                            ? seg.originalText!.trimmingCharacters(in: .whitespacesAndNewlines)
                            : segText
                        if window.hasLeadingOverlap && segIdx == 0 {
                            rawOrig = Self.deduplicateOverlapPrefix(previousText: lastLookaheadOriginalText, newText: rawOrig)
                        }
                        lastLookaheadOriginalText = rawOrig

                        let absStart = max(windowStart, windowStart + max(0, seg.start))
                        let rawEnd = absStart + max(1.1, min(windowEnd - absStart + 0.6, seg.end - seg.start))

                        let alreadyTranslated = seg.isTranslatedToVietnamese
                            && (seg.originalText != nil || Self.isLikelyVietnameseText(segText))
                        if alreadyTranslated {
                            isUsingAIForCurrentCaption = true
                            _ = insertLookaheadCueWithClamp(
                                token: token,
                                start: absStart,
                                end: rawEnd,
                                originalText: rawOrig,
                                preTranslatedVi: segText
                            )
                            if rawOrig != segText {
                                recordTranslationHistory(source: rawOrig, translated: segText)
                            }
                        } else {
                            await registerAndRouteLookaheadCueTranslation(
                                token: token,
                                start: absStart,
                                end: rawEnd,
                                originalText: rawOrig
                            )
                        }
                    }
                    syncPlayhead(at: timeProvider?() ?? windowStart)
                    return
                }
            } catch {
                guard sessionToken == token, isRunning else { return }
                consecutiveCloudSTTFailures += 1
                if consecutiveCloudSTTFailures >= 3 {
                    let nextLabel = canUseSenseVoiceForCurrentLanguage ? "SenseVoice AI Cục bộ" : "Apple Speech"
                    statusMessage = "AI Đám mây không hỗ trợ nghe audio · Tự chuyển \(nextLabel) (\(language.title))"
                }
            }
        }

        // 2) Local SenseVoice ONNX (`alreadyVADChecked: true` eliminates double Silero VAD!)
        // Respect explicit `.appleSpeech`, and ONLY return when SenseVoice actually returns text so nil falls through to Apple Speech.
        if effRec != .appleSpeech && canUseSenseVoiceForCurrentLanguage {
            if var rawText = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                samples16kMono: samples16k,
                languageCode: language.rawValue,
                alreadyVADChecked: true,
                highPriority: isUrgentWindow
            )?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawText.isEmpty,
               !AIGatewayClient.isLikelyHallucinatedTranscript(rawText) {
                guard sessionToken == token, isRunning else { return }
                consecutiveSenseVoiceFailures = 0
                if window.hasLeadingOverlap {
                    rawText = Self.deduplicateOverlapPrefix(previousText: lastLookaheadOriginalText, newText: rawText)
                }
                lastLookaheadOriginalText = rawText
                let rawEnd = max(windowStart + 1.2, windowEnd)
                await registerAndRouteLookaheadCueTranslation(
                    token: token,
                    start: windowStart,
                    end: rawEnd,
                    originalText: rawText
                )
                syncPlayhead(at: timeProvider?() ?? windowStart)
                return
            }
            consecutiveSenseVoiceFailures += 1
        }

        // 3) Apple On-Device Speech Framework (`shouldReportPartialResults = true`, `>= 0.45s` segment pause splitting, partial rescue on timeout)
        if let rec = await resolveFallbackSpeechRecognizer(token: token), rec.isAvailable {
            let recognized = await Self.recognizePCMWindowWithAppleSpeech(recognizer: rec, samples16k: samples16k)
            guard sessionToken == token, isRunning else { return }
            for (itemIdx, item) in recognized.enumerated() {
                var clean = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                if window.hasLeadingOverlap && itemIdx == 0 {
                    clean = Self.deduplicateOverlapPrefix(previousText: lastLookaheadOriginalText, newText: clean)
                }
                lastLookaheadOriginalText = clean
                let absStart = windowStart + max(0, item.start)
                let rawEnd = absStart + max(1.1, item.duration)
                await registerAndRouteLookaheadCueTranslation(
                    token: token,
                    start: absStart,
                    end: rawEnd,
                    originalText: clean
                )
            }
            syncPlayhead(at: timeProvider?() ?? windowStart)
        }
    }

    private func resolveFallbackSpeechRecognizer(token: UInt64) async -> SFSpeechRecognizer? {
        if let existing = recognizer, existing.isAvailable {
            return existing
        }
        if SFSpeechRecognizer.authorizationStatus() != .authorized {
            guard !didAttemptFallbackSpeechAuth else { return nil }
            didAttemptFallbackSpeechAuth = true
            let granted = await ensureSpeechAuthorization()
            guard granted, sessionToken == token, isRunning else {
                if !granted && sessionToken == token {
                    statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
                }
                return nil
            }
        }
        let loc = Locale(identifier: language.localeIdentifier)
        let primary = SFSpeechRecognizer(locale: loc)
        let picked = (primary?.isAvailable == true) ? primary : SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        if let picked, picked.isAvailable {
            picked.defaultTaskHint = .dictation
            recognizer = picked
            return picked
        }
        return nil
    }

    private func insertLookaheadCueWithClamp(
        token: UInt64,
        start: Double,
        end: Double,
        originalText: String,
        preTranslatedVi: String?
    ) -> String {
        let now = max(0, timeProvider?() ?? 0)
        // Late-completion clamp: if STT finishes near/slightly after `cue.start`, ensure `cue.end >= max(now, cue.start) + 1.85`!
        let clampedEnd: Double
        if now >= start - 0.15 {
            clampedEnd = max(end, max(now, start) + 1.85)
        } else {
            clampedEnd = max(start + 1.0, end)
        }

        let state: CueTranslationState
        let trans: String?
        if let preTranslatedVi, !preTranslatedVi.isEmpty {
            trans = preTranslatedVi
            state = .finalReady
        } else if language == .vietnamese || Self.isLikelyVietnameseText(originalText) {
            trans = originalText
            state = .notNeeded
        } else if autoTranslateToVietnamese {
            trans = nil
            state = .inFlight
        } else {
            trans = nil
            state = .pending
        }
        _ = token
        return upsertDualCue(
            start: start,
            end: clampedEnd,
            originalText: originalText,
            translatedText: trans,
            state: state
        )
    }

    /// Horizon-Gated Two-Tier Translation Router (`H2.2`):
    /// - Already Vietnamese (`0ms`) -> immediate display without translation.
    /// - `cue.start - playhead < 2.8s` -> fast Tier-1 Google Web (`<250ms` + immediate LLM fallback), then optional in-place Tier-2 LLM refinement on `.aiHybrid`.
    /// - `cue.start - playhead >= 2.8s` -> batches `2–4` cues directly through configured translator.
    private func registerAndRouteLookaheadCueTranslation(
        token: UInt64,
        start: Double,
        end: Double,
        originalText: String
    ) async {
        let uid = insertLookaheadCueWithClamp(
            token: token,
            start: start,
            end: end,
            originalText: originalText,
            preTranslatedVi: nil
        )
        guard !uid.isEmpty else { return }
        guard autoTranslateToVietnamese && language != .vietnamese && !Self.isLikelyVietnameseText(originalText) else {
            return
        }

        let now = max(0, timeProvider?() ?? 0)
        let leadSeconds = start - now
        if leadSeconds < 2.8 {
            Task { @MainActor [weak self] in
                await self?.translateUrgentCueTwoTier(cueUID: uid, token: token)
            }
        } else {
            pendingBatchCueUIDs.append(uid)
            scheduleBatchCoalesceFlush(token: token)
        }
    }

    private func scheduleBatchCoalesceFlush(token: UInt64) {
        guard lookaheadBatchFlushTask == nil else { return }
        lookaheadBatchFlushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard let self else { return }
            self.lookaheadBatchFlushTask = nil
            guard !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }
            if !self.pendingBatchCueUIDs.isEmpty {
                await self.flushPendingComfortableBatch(token: token)
            }
        }
    }

    private func flushPendingComfortableBatch(token: UInt64) async {
        lookaheadBatchFlushTask?.cancel()
        lookaheadBatchFlushTask = nil
        guard !pendingBatchCueUIDs.isEmpty else { return }
        while !pendingBatchCueUIDs.isEmpty {
            let takeCount = min(4, pendingBatchCueUIDs.count)
            let batch = Array(pendingBatchCueUIDs.prefix(takeCount))
            pendingBatchCueUIDs.removeFirst(takeCount)
            await translateCueBatchInPlace(cueUIDs: batch, token: token)
        }
    }

    /// Urgent (`< 2.8s` lead time) Two-Tier Translation:
    /// Tier 1: Fast Google Web (`< 250ms`), falling back immediately to LLM `translateLiveSubtitle` if Google fails/429s.
    /// Tier 2: Optional background LLM in-place refinement when `.aiHybrid` (or primary LLM when `.ai` if Google failed).
    private func translateUrgentCueTwoTier(cueUID: String, token: UInt64) async {
        guard !inFlightTranslationUIDs.contains(cueUID),
              let cue = dualCues.first(where: { $0.stableUID == cueUID }) else { return }
        let phrase = cue.originalText
        guard !Self.isLikelyVietnameseText(phrase) else {
            updateDualCueTranslation(stableUID: cueUID, translatedText: phrase, state: .notNeeded, isAI: false)
            return
        }

        inFlightTranslationUIDs.insert(cueUID)
        defer { inFlightTranslationUIDs.remove(cueUID) }

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effTrans = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )
        let promptLang = language.translationPromptName

        // Tier 1: Fast Google Web (<250ms) so urgent subtitle lands before/on playhead
        var tier1Succeeded = false
        if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
           let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
           !first.isEmpty {
            guard !Task.isCancelled else { return }
            tier1Succeeded = true
            let nextState: CueTranslationState = (effTrans == .aiHybrid && ctx.hasConfiguredAI) ? .tier1Ready : .finalReady
            updateDualCueTranslation(stableUID: cueUID, translatedText: first, state: nextState, isAI: false)
            if nextState == .finalReady {
                recordTranslationHistory(source: phrase, translated: first)
                return
            }
        }

        // Tier 2 (or immediate fallback if Google Web failed/429'd!): LLM contextual translation
        if ctx.hasConfiguredAI && (!tier1Succeeded || effTrans == .aiHybrid || effTrans == .ai) {
            let historySnap = recentTranslationHistory
            if let aiVi = try? await AIGatewayClient.shared.translateLiveSubtitle(
                phrase: phrase,
                sourceLanguage: promptLang,
                movieTitle: ctx.movieTitle,
                context: ctx.storyContext,
                recentHistory: historySnap,
                using: ctx.aiConfig
            ) {
                let clean = aiVi.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !Task.isCancelled {
                    isUsingAIForCurrentCaption = true
                    updateDualCueTranslation(stableUID: cueUID, translatedText: clean, state: .finalReady, isAI: true)
                    recordTranslationHistory(source: phrase, translated: clean)
                    return
                }
            }
        }

        _ = token
        if !tier1Succeeded {
            updateDualCueTranslation(stableUID: cueUID, translatedText: nil, state: .failed, isAI: false)
        }
    }

    /// Comfortable Lookahead (`>= 2.8s` lead time) Batched Translation (2–4 cues per request).
    private func translateCueBatchInPlace(cueUIDs: [String], token: UInt64) async {
        let validPairs: [(uid: String, orig: String)] = cueUIDs.compactMap { uid in
            guard !inFlightTranslationUIDs.contains(uid),
                  let cue = dualCues.first(where: { $0.stableUID == uid }),
                  cue.translatedText == nil else { return nil }
            return (uid, cue.originalText)
        }
        guard !validPairs.isEmpty else { return }
        if validPairs.count == 1 {
            // Check if single remaining cue became urgent; otherwise still translate cleanly
            let uid = validPairs[0].uid
            if let cue = dualCues.first(where: { $0.stableUID == uid }),
               cue.start - max(0, timeProvider?() ?? 0) < 2.8 {
                await translateUrgentCueTwoTier(cueUID: uid, token: token)
                return
            }
        }

        for pair in validPairs { inFlightTranslationUIDs.insert(pair.uid) }
        defer { for pair in validPairs { inFlightTranslationUIDs.remove(pair.uid) } }

        let originals = validPairs.map(\.orig)
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effTrans = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )

        if (effTrans == .ai || effTrans == .aiHybrid) && ctx.hasConfiguredAI {
            var storyCtx = ctx.storyContext ?? StoryAIContext(storyID: "cinema-live:\(ctx.movieTitle)")
            if storyCtx.genrePrompt.isEmpty && !ctx.movieTitle.isEmpty {
                storyCtx.genrePrompt = "Phụ đề phim điện ảnh / anime: \(ctx.movieTitle). Ngắn gọn, tự nhiên, đúng khẩu ngữ nhân vật."
            }
            let prevCtx: String? = recentTranslationHistory.isEmpty
                ? nil
                : recentTranslationHistory.suffix(4).map { "\($0.source) -> \($0.translated)" }.joined(separator: "\n")

            if let aiBatch = try? await AIGatewayClient.shared.translate(
                segments: originals,
                context: storyCtx,
                previousContext: prevCtx,
                using: ctx.aiConfig,
                targetLanguageName: "tiếng Việt"
            ), aiBatch.count == validPairs.count {
                guard !Task.isCancelled else { return }
                var allNonEmpty = true
                for (i, pair) in validPairs.enumerated() {
                    let clean = aiBatch[i].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        isUsingAIForCurrentCaption = true
                        updateDualCueTranslation(stableUID: pair.uid, translatedText: clean, state: .finalReady, isAI: true)
                        recordTranslationHistory(source: pair.orig, translated: clean)
                    } else {
                        allNonEmpty = false
                    }
                }
                if allNonEmpty { return }
            }
        }

        // Google Web batch (primary for `.googleFast` or fallback when LLM batch fails)
        let remainingPairs = validPairs.filter { pair in
            dualCues.first(where: { $0.stableUID == pair.uid })?.translatedText == nil
        }
        guard !remainingPairs.isEmpty else { return }
        let remOriginals = remainingPairs.map(\.orig)

        if let googleBatch = try? await NonAITranslator.translateGoogleWeb(remOriginals, targetLang: "vi"),
           googleBatch.count == remainingPairs.count {
            guard !Task.isCancelled else { return }
            for (i, pair) in remainingPairs.enumerated() {
                let clean = googleBatch[i].trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    updateDualCueTranslation(stableUID: pair.uid, translatedText: clean, state: .finalReady, isAI: false)
                    recordTranslationHistory(source: pair.orig, translated: clean)
                } else {
                    updateDualCueTranslation(stableUID: pair.uid, translatedText: nil, state: .failed, isAI: false)
                }
            }
            return
        }

        // Last-resort fallback if `.googleFast` failed/429'd and AI is configured
        if effTrans == .googleFast && ctx.hasConfiguredAI {
            for pair in remainingPairs {
                if Task.isCancelled { return }
                if let aiVi = try? await AIGatewayClient.shared.translateLiveSubtitle(
                    phrase: pair.orig,
                    sourceLanguage: language.translationPromptName,
                    movieTitle: ctx.movieTitle,
                    context: ctx.storyContext,
                    recentHistory: recentTranslationHistory,
                    using: ctx.aiConfig
                ) {
                    let clean = aiVi.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        updateDualCueTranslation(stableUID: pair.uid, translatedText: clean, state: .finalReady, isAI: true)
                        recordTranslationHistory(source: pair.orig, translated: clean)
                        continue
                    }
                }
                updateDualCueTranslation(stableUID: pair.uid, translatedText: nil, state: .failed, isAI: false)
            }
            return
        }

        for pair in remainingPairs {
            updateDualCueTranslation(stableUID: pair.uid, translatedText: nil, state: .failed, isAI: false)
        }
    }

    // MARK: - Apple Speech Lookahead Recognition (`shouldReportPartialResults = true` + `>= 0.45s` Pause Splitting)

    private struct AppleSpeechSegmentSnap: Sendable {
        let substring: String
        let timestamp: Double
        let duration: Double
        let utf16Location: Int
        let utf16Length: Int
    }

    private final class LatestAppleSpeechSnapshotBox: @unchecked Sendable {
        private let lock = NSLock()
        private var formatted: String = ""
        private var segments: [AppleSpeechSegmentSnap] = []

        func update(formatted: String, segments: [AppleSpeechSegmentSnap]) {
            guard !formatted.isEmpty else { return }
            lock.lock()
            self.formatted = formatted
            self.segments = segments
            lock.unlock()
        }

        func load() -> (formatted: String, segments: [AppleSpeechSegmentSnap]) {
            lock.lock()
            let res = (formatted, segments)
            lock.unlock()
            return res
        }
    }

    private nonisolated static func splitAppleSpeechTimedCues(
        formatted: String,
        segments: [AppleSpeechSegmentSnap],
        fallbackDuration: Double,
        pauseThreshold: Double = 0.45
    ) -> [(start: Double, duration: Double, text: String)] {
        let trimmedAll = formatted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedAll.isEmpty else { return [] }
        guard !segments.isEmpty else {
            return [(0, max(1.1, fallbackDuration), trimmedAll)]
        }

        let ns = formatted as NSString
        let totalUTF16 = ns.length
        var results: [(start: Double, duration: Double, text: String)] = []

        var groupStartIdx = 0
        func flushGroup(upToInclusive endIdx: Int) {
            guard groupStartIdx <= endIdx, endIdx < segments.count else { return }
            let firstSeg = segments[groupStartIdx]
            let lastSeg = segments[endIdx]
            let startSec = max(0, firstSeg.timestamp)
            let lastEndSec = max(startSec + 0.5, lastSeg.timestamp + max(0.25, lastSeg.duration))

            let textSlice: String
            let rStart = firstSeg.utf16Location
            let rEnd = lastSeg.utf16Location + lastSeg.utf16Length
            if rStart >= 0 && rEnd > rStart && rEnd <= totalUTF16 {
                textSlice = ns.substring(with: NSRange(location: rStart, length: rEnd - rStart))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                textSlice = segments[groupStartIdx...endIdx]
                    .map(\.substring)
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !textSlice.isEmpty {
                results.append((startSec, max(1.0, lastEndSec - startSec), textSlice))
            }
        }

        for idx in 1..<segments.count {
            let prev = segments[idx - 1]
            let cur = segments[idx]
            let prevEnd = prev.timestamp + max(0.08, prev.duration)
            let gap = cur.timestamp - prevEnd
            if gap >= pauseThreshold {
                flushGroup(upToInclusive: idx - 1)
                groupStartIdx = idx
            }
        }
        flushGroup(upToInclusive: segments.count - 1)
        return results.isEmpty ? [(0, max(1.1, fallbackDuration), trimmedAll)] : results
    }

    private nonisolated static func recognizePCMWindowWithAppleSpeech(
        recognizer: SFSpeechRecognizer,
        samples16k: [Float]
    ) async -> [(start: Double, duration: Double, text: String)] {
        guard let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let pcm = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(samples16k.count)) else {
            return []
        }
        pcm.frameLength = AVAudioFrameCount(samples16k.count)
        if let ch = pcm.floatChannelData?[0] {
            samples16k.withUnsafeBufferPointer { buf in
                if let base = buf.baseAddress {
                    ch.update(from: base, count: samples16k.count)
                }
            }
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
        req.append(pcm)
        req.endAudio()

        let windowDur = Double(samples16k.count) / 16_000.0
        let latestBox = LatestAppleSpeechSnapshotBox()

        return await withCheckedContinuation { cont in
            let resumed = Atomic<Bool>(false)
            let task = recognizer.recognitionTask(with: req) { result, error in
                if let result {
                    let text = result.bestTranscription.formattedString
                    let snaps = result.bestTranscription.segments.map { seg in
                        AppleSpeechSegmentSnap(
                            substring: seg.substring,
                            timestamp: seg.timestamp,
                            duration: seg.duration,
                            utf16Location: seg.substringRange.location,
                            utf16Length: seg.substringRange.length
                        )
                    }
                    latestBox.update(formatted: text, segments: snaps)
                    if result.isFinal {
                        if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                            let cues = Self.splitAppleSpeechTimedCues(
                                formatted: text,
                                segments: snaps,
                                fallbackDuration: windowDur,
                                pauseThreshold: 0.45
                            )
                            cont.resume(returning: cues)
                        }
                        return
                    }
                }
                if error != nil {
                    if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                        let partial = latestBox.load()
                        let cues = Self.splitAppleSpeechTimedCues(
                            formatted: partial.formatted,
                            segments: partial.segments,
                            fallbackDuration: windowDur,
                            pauseThreshold: 0.45
                        )
                        cont.resume(returning: cues)
                    }
                }
            }
            Task {
                try? await Task.sleep(for: .milliseconds(4800))
                if resumed.compareExchange(expected: false, desired: true, ordering: .acquiringAndReleasing).exchanged {
                    task.cancel()
                    let partial = latestBox.load()
                    let cues = Self.splitAppleSpeechTimedCues(
                        formatted: partial.formatted,
                        segments: partial.segments,
                        fallbackDuration: windowDur,
                        pauseThreshold: 0.45
                    )
                    cont.resume(returning: cues)
                }
            }
        }
    }

    // MARK: - Live AVPlayer Internal PCM Tap STT (Zero Microphone — Direct/Cloud MP4 Streams)

    func startInternalAudioTap(
        dsp: CinemaAudioDSPProcessor,
        streamURL: URL? = nil,
        isPlaying: (@MainActor () -> Bool)? = nil,
        getCurrentTime: @escaping @MainActor () -> Double
    ) async {
        // Automatically promote HLS (including MIME-sniffed `#EXTM3U`!) or Local MP4 to Ahead-of-Playhead Stream Extractor!
        if let streamURL, (Self.isEffectiveHLSStream(streamURL) || streamURL.isFileURL) {
            await startLiveSubtitles(
                streamURL: streamURL,
                isUsingVLC: false,
                dsp: dsp,
                isPlaying: isPlaying,
                getCurrentTime: getCurrentTime
            )
            return
        }

        stop(dsp: dsp)
        mode = .internalAudioTap
        boundDSP = dsp
        timeProvider = getCurrentTime
        playingProvider = isPlaying
        feeder.setPlaybackActive(isPlaying?() ?? true)

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effRec = Self.resolveEffectiveRecognitionEngine(
            preferred: recognitionEngine,
            hasConfiguredAI: ctx.hasConfiguredCloudAudioAI,
            hasLocalSenseVoice: canUseSenseVoiceForCurrentLanguage
        )

        consecutiveCloudSTTFailures = 0
        consecutiveSenseVoiceFailures = 0
        didAttemptFallbackSpeechAuth = false

        if effRec == .cloudAI && ctx.hasConfiguredCloudAudioAI {
            isRunning = true
            consecutiveErrorCount = 0
            statusMessage = "AI Đám mây · Đang nghe thoại (\(language.title))…"
            sessionToken &+= 1
            let token = sessionToken
            dsp.setSpeechCaptureEnabled(true)
            attachCloudAIInternalTapStream(token: token)
            feeder.startDraining(ring: dsp.speechRing)
            installAudioSessionObservers()
            startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
            return
        }

        if effRec == .localAI && canUseSenseVoiceForCurrentLanguage {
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
            startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
            return
        }

        guard await ensureSpeechAuthorization() else {
            statusMessage = "Chưa cấp quyền Nhận dạng giọng nói trong Cài đặt iOS"
            return
        }
        let loc = Locale(identifier: language.localeIdentifier)
        let primaryRec = SFSpeechRecognizer(locale: loc)
        let fallbackRec = (primaryRec?.isAvailable == true) ? primaryRec : SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let rec = fallbackRec, rec.isAvailable else {
            statusMessage = "Nhận dạng giọng nói \(language.title) tạm không khả dụng"
            return
        }
        rec.defaultTaskHint = .dictation
        recognizer = rec
        isRunning = true
        consecutiveErrorCount = 0
        let onDeviceTag = rec.supportsOnDeviceRecognition ? " · On-Device" : ""
        statusMessage = "Đang nghe thoại (\(language.title)\(onDeviceTag))…"
        sessionToken &+= 1
        let token = sessionToken

        dsp.setSpeechCaptureEnabled(true)
        feeder.startDraining(ring: dsp.speechRing)
        installAudioSessionObservers()

        beginRecognitionWindow(token: token, gracefulClosePrevious: false)
        startSessionRotationLoop(token: token)
        startTapHealthWatchdog(token: token, dsp: dsp, fallbackStreamURL: streamURL)
    }

    private func attachSenseVoiceLiveStream(token: UInt64) {
        let langCode = language.rawValue
        feeder.setUtteranceCallback { [weak self] window, utteranceDur, seqID in
            guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: window) else { return }
            Task {
                let capturedTime: Double = await MainActor.run { [weak self] in
                    max(0, (self?.timeProvider?() ?? 0) - utteranceDur * 0.7)
                }
                guard let text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                    samples16kMono: window,
                    languageCode: langCode,
                    alreadyVADChecked: false,
                    highPriority: true
                ), !text.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(text) else {
                    await MainActor.run { [weak self] in
                        guard let self, self.sessionToken == token, self.isRunning, self.mode == .internalAudioTap else { return }
                        self.consecutiveSenseVoiceFailures += 1
                        if self.consecutiveSenseVoiceFailures >= 3 {
                            Task { @MainActor [weak self] in
                                await self?.fallbackInternalTapToOfflineSTT(token: token, allowSenseVoice: false, reason: "SenseVoice tạm không nhận được thoại")
                            }
                        }
                    }
                    return
                }
                await MainActor.run { [weak self] in
                    guard let self, self.sessionToken == token, self.isRunning else { return }
                    self.consecutiveSenseVoiceFailures = 0
                    self.handleOrderedInternalTapUtterance(
                        seqID: seqID,
                        capturedTime: capturedTime,
                        duration: max(1.6, utteranceDur),
                        originalText: text,
                        preTranslatedVi: nil,
                        isFromAI: false
                    )
                }
            }
        }
    }

    private func attachCloudAIInternalTapStream(token: UInt64) {
        let whisperLang = language.whisperCode
        feeder.setUtteranceCallback { [weak self] window, utteranceDur, seqID in
            guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: window) else { return }
            Task {
                if let vad = await LocalAIRuntimeEngine.shared.detectVoiceActivitySilero(
                    samples16kMono: window,
                    highPriority: true
                ), !vad.hasSpeech && vad.maxProbability < 0.30 {
                    return
                }
                let (ctx, shouldTrans, nowTime): (LiveSTTTranslationContext, Bool, Double) = await MainActor.run { [weak self] in
                    guard let self else { return (LiveSTTTranslationContext(), false, 0) }
                    let c = self.translationContextProvider?() ?? LiveSTTTranslationContext()
                    let tr = self.autoTranslateToVietnamese && self.language != .vietnamese
                    let t = max(0, (self.timeProvider?() ?? 0) - utteranceDur * 0.7)
                    return (c, tr, t)
                }
                guard ctx.hasConfiguredCloudAudioAI else {
                    await MainActor.run { [weak self] in
                        Task { @MainActor [weak self] in
                            await self?.fallbackInternalTapToOfflineSTT(token: token, allowSenseVoice: true, reason: "AI Đám mây chưa hỗ trợ nghe audio")
                        }
                    }
                    return
                }

                let lowerBase = ctx.aiConfig.baseURL.lowercased()
                let isOneShotMultimodal = ctx.aiConfig.provider == .gemini
                    || ctx.aiConfig.provider == .antigravity
                    || lowerBase.contains("generativelanguage.googleapis.com")
                    || lowerBase.contains("cloudcode-pa.googleapis.com")
                    || lowerBase.contains("openrouter.ai")

                let wav = Self.buildWAVData(monoSamples: window, sampleRate: 16_000)
                let segs: [AIGatewayClient.TranscribedAudioSegment]
                do {
                    segs = try await AIGatewayClient.shared.transcribeAudioClipSegments(
                        wavData: wav,
                        language: whisperLang,
                        translateToVietnamese: isOneShotMultimodal && shouldTrans,
                        movieTitle: ctx.movieTitle,
                        context: ctx.storyContext,
                        using: ctx.aiConfig
                    )
                } catch {
                    await MainActor.run { [weak self] in
                        guard let self, self.sessionToken == token, self.isRunning, self.mode == .internalAudioTap else { return }
                        self.consecutiveCloudSTTFailures += 1
                        if self.consecutiveCloudSTTFailures >= 2 {
                            Task { @MainActor [weak self] in
                                await self?.fallbackInternalTapToOfflineSTT(token: token, allowSenseVoice: true, reason: "AI Đám mây không hỗ trợ nghe audio")
                            }
                        }
                    }
                    return
                }
                guard !segs.isEmpty else { return }

                let validSegs = segs.filter {
                    let t = $0.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    return !t.isEmpty && !AIGatewayClient.isLikelyHallucinatedTranscript(t)
                }
                guard !validSegs.isEmpty else { return }

                let joinedText = validSegs
                    .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .joined(separator: " ")
                let joinedOrig = validSegs
                    .map {
                        let o = ($0.originalText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        return o.isEmpty ? $0.text.trimmingCharacters(in: .whitespacesAndNewlines) : o
                    }
                    .joined(separator: " ")
                let didTranslateAll = validSegs.allSatisfy {
                    $0.isTranslatedToVietnamese && ($0.originalText != nil || Self.isLikelyVietnameseText($0.text))
                }

                await MainActor.run { [weak self] in
                    guard let self, self.sessionToken == token, self.isRunning else { return }
                    self.consecutiveCloudSTTFailures = 0
                    self.handleOrderedInternalTapUtterance(
                        seqID: seqID,
                        capturedTime: nowTime,
                        duration: max(1.8, utteranceDur),
                        originalText: joinedOrig,
                        preTranslatedVi: didTranslateAll ? joinedText : nil,
                        isFromAI: didTranslateAll
                    )
                }
            }
        }
    }

    private func fallbackInternalTapToOfflineSTT(token: UInt64, allowSenseVoice: Bool, reason: String) async {
        guard sessionToken == token, isRunning, mode == .internalAudioTap else { return }
        if allowSenseVoice && canUseSenseVoiceForCurrentLanguage {
            feeder.setUtteranceCallback(nil)
            consecutiveSenseVoiceFailures = 0
            statusMessage = "\(reason) · Tự chuyển SenseVoice AI (\(language.title))…"
            attachSenseVoiceLiveStream(token: token)
            return
        }
        guard recognizer == nil else { return }
        guard let rec = await resolveFallbackSpeechRecognizer(token: token), rec.isAvailable else {
            return
        }
        guard sessionToken == token, isRunning, mode == .internalAudioTap else { return }
        feeder.setUtteranceCallback(nil)
        let onDeviceTag = rec.supportsOnDeviceRecognition ? " · On-Device" : ""
        statusMessage = "\(reason) · Tự chuyển Apple Speech (\(language.title)\(onDeviceTag))…"
        beginRecognitionWindow(token: token, gracefulClosePrevious: false)
        startSessionRotationLoop(token: token)
    }

    /// Ordered `utteranceSeqID` gate for internal-tap STT:
    /// Always records the cue on the timeline, but never allows an older slow task (`seqID < lastCommittedTapUtteranceSeqID`)
    /// to overwrite a newer utterance on the live caption HUD!
    private func handleOrderedInternalTapUtterance(
        seqID: UInt64,
        capturedTime: Double,
        duration: Double,
        originalText: String,
        preTranslatedVi: String?,
        isFromAI: Bool
    ) {
        let trimmedOrig = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedOrig.isEmpty else { return }

        let isAlreadyVi = language == .vietnamese || Self.isLikelyVietnameseText(trimmedOrig)
        let effectivePreVi = isAlreadyVi ? trimmedOrig : preTranslatedVi
        let initialState: CueTranslationState = {
            if isAlreadyVi { return .notNeeded }
            if let v = effectivePreVi, !v.isEmpty { return .finalReady }
            return autoTranslateToVietnamese ? .inFlight : .pending
        }()

        let uid = upsertDualCue(
            start: capturedTime,
            end: capturedTime + max(1.6, duration),
            originalText: trimmedOrig,
            translatedText: effectivePreVi,
            state: initialState
        )
        if let v = effectivePreVi, !v.isEmpty, !isAlreadyVi {
            recordTranslationHistory(source: trimmedOrig, translated: v)
        }

        // If out-of-order older utterance arrived late, translate its timeline cue silently in background without clobbering newer HUD!
        guard seqID >= lastCommittedTapUtteranceSeqID else {
            if initialState == .inFlight, !uid.isEmpty {
                let token = sessionToken
                Task { @MainActor [weak self] in
                    await self?.translateUrgentCueTwoTier(cueUID: uid, token: token)
                }
            }
            return
        }

        lastCommittedTapUtteranceSeqID = seqID
        nextTapSpeakableCounter &+= 1
        activeSpeakableID = "tap-utt-\(nextTapSpeakableCounter)"
        isCurrentLiveCaptionCommitted = true
        activeTapDualCueUID = uid.isEmpty ? nil : uid

        // Preserve previous translated caption for <450ms flash suppression before switching `liveText`
        if !translatedLiveText.isEmpty && !translatedLiveText.hasPrefix("[Chưa dịch]") {
            heldTranslatedCaption = (primary: translatedLiveText, secondary: liveText)
        }

        liveText = trimmedOrig
        scheduleCaptionTTL(token: sessionToken)

        if let v = effectivePreVi, !v.isEmpty {
            if isAlreadyVi {
                translatedLiveText = ""
                isUsingAIForCurrentCaption = false
            } else {
                translatedLiveText = v
                isUsingAIForCurrentCaption = isFromAI
                heldTranslatedCaption = (primary: v, secondary: trimmedOrig)
            }
            liveTranslationInFlight = false
            liveTranslationFailed = false
            return
        }

        guard autoTranslateToVietnamese && language != .vietnamese else {
            translatedLiveText = ""
            liveTranslationInFlight = false
            liveTranslationFailed = false
            isUsingAIForCurrentCaption = false
            return
        }

        translatedLiveText = ""
        liveTranslationFailed = false
        armLiveTranslationFlashGuard(token: sessionToken)
        lastTranslatedSource = trimmedOrig
        scheduleLiveTranslation(for: trimmedOrig, isFinal: true, associatedCueUID: uid.isEmpty ? nil : uid)
    }

    private func armLiveTranslationFlashGuard(token: UInt64) {
        liveTranslationInFlight = true
        liveTranslationFlashWaitExpired = false
        flashWaitGuardTask?.cancel()
        flashWaitGuardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, !Task.isCancelled, self.sessionToken == token else { return }
            if self.liveTranslationInFlight {
                self.liveTranslationFlashWaitExpired = true
            }
        }
    }

    // MARK: - Local File Whisper / AI / SenseVoice Offline SRT Extraction

    func transcribeLocalFileWithWhisper(url: URL, config: AIGatewayConfig) async -> [SubtitleCue] {
        guard url.isFileURL else {
            statusMessage = "Trích xuất phụ đề offline hỗ trợ tệp đã tải về"
            return []
        }
        isExtractingWhisper = true
        defer { isExtractingWhisper = false }
        let hasCloudKey = !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || config.provider == .antigravity
        let useSenseVoice = canUseSenseVoiceForCurrentLanguage && (!hasCloudKey || config.provider.isLocal)
        statusMessage = useSenseVoice ? "Đang tạo phụ đề bằng SenseVoice AI Cục bộ…" : "Đang tạo phụ đề bằng AI…"

        guard let samples = await Self.extractPCMMonoSamples(from: url, targetSampleRate: 16_000, maxSeconds: 180),
              !samples.isEmpty else {
            statusMessage = "Không đọc được track âm thanh từ tệp"
            return []
        }

        if useSenseVoice {
            var slicer = VADSpeechBoundarySlicer()
            var windows = slicer.ingest(samples16k: samples, chunkStart: 0)
            windows.append(contentsOf: slicer.flushRemaining())
            var cues: [SubtitleCue] = []
            let langCode = language.rawValue
            var prevOrig = ""
            for win in windows where !Task.isCancelled {
                guard SpeechBandEnergyAnalyzer.containsLikelySpeech(samples16k: win.samples16k) else { continue }
                if var text = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
                    samples16kMono: win.samples16k,
                    languageCode: langCode
                ), !text.isEmpty, !AIGatewayClient.isLikelyHallucinatedTranscript(text) {
                    if win.hasLeadingOverlap {
                        text = Self.deduplicateOverlapPrefix(previousText: prevOrig, newText: text)
                    }
                    prevOrig = text
                    cues.append(SubtitleCue(
                        id: cues.count + 1,
                        start: win.start,
                        end: max(win.start + 1.1, win.end),
                        text: text
                    ))
                }
            }
            if cues.isEmpty {
                statusMessage = "SenseVoice không phát hiện lời thoại trong đoạn đầu"
            } else {
                let ctx = translationContextProvider?() ?? LiveSTTTranslationContext(aiConfig: config)
                let shouldTranslate = autoTranslateToVietnamese && language != .vietnamese
                var translatedTexts: [String]? = nil
                if shouldTranslate {
                    let rawTexts = cues.map(\.text)
                    if ctx.hasConfiguredAI {
                        translatedTexts = try? await AIGatewayClient.shared.translate(
                            segments: rawTexts,
                            context: ctx.storyContext ?? .empty(storyID: ctx.movieTitle),
                            using: ctx.aiConfig
                        )
                    }
                    if translatedTexts == nil {
                        translatedTexts = try? await OnDeviceLocalTextAIEngine.shared.translateBatch(
                            segments: rawTexts,
                            targetLanguageName: "tiếng Việt",
                            sourceLanguageHint: langCode,
                            context: ctx.storyContext
                        )
                    }
                }

                var finalCues: [SubtitleCue] = []
                var finalDuals: [DualTextLiveCue] = []
                finalCues.reserveCapacity(cues.count)
                finalDuals.reserveCapacity(cues.count)
                for (idx, c) in cues.enumerated() {
                    let tr: String? = {
                        guard let arr = translatedTexts, arr.indices.contains(idx) else { return nil }
                        let t = arr[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                        return t.isEmpty ? nil : t
                    }()
                    finalCues.append(
                        SubtitleCue(
                            id: c.id,
                            start: c.start,
                            end: c.end,
                            text: tr ?? c.text
                        )
                    )
                    finalDuals.append(
                        DualTextLiveCue(
                            stableUID: "offline-\(idx + 1)",
                            start: c.start,
                            end: c.end,
                            originalText: c.text,
                            translatedText: tr,
                            state: tr != nil ? .finalReady : .pending
                        )
                    )
                }
                dualCues = finalDuals
                generatedCues = finalCues
                statusMessage = "SenseVoice AI đã tạo \(finalCues.count) câu phụ đề offline"
            }
            return generatedCues
        }

        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext(aiConfig: config)
        let shouldTranslate = autoTranslateToVietnamese && language != .vietnamese
        let wav = await Task.detached(priority: .userInitiated) {
            Self.buildWAVData(monoSamples: samples, sampleRate: 16_000)
        }.value
        do {
            let segs = try await AIGatewayClient.shared.transcribeAudioClipSegments(
                wavData: wav,
                language: language.whisperCode,
                translateToVietnamese: shouldTranslate,
                movieTitle: ctx.movieTitle,
                context: ctx.storyContext,
                using: config
            )
            let cues = segs.enumerated().map { idx, seg in
                SubtitleCue(
                    id: idx + 1,
                    start: max(0, seg.start),
                    end: max(seg.start + 1.0, seg.end),
                    text: seg.text
                )
            }
            if !cues.isEmpty {
                dualCues = segs.enumerated().map { idx, seg in
                    DualTextLiveCue(
                        stableUID: "offline-\(idx + 1)",
                        start: max(0, seg.start),
                        end: max(seg.start + 1.0, seg.end),
                        originalText: seg.originalText ?? seg.text,
                        translatedText: seg.isTranslatedToVietnamese ? seg.text : nil,
                        state: seg.isTranslatedToVietnamese ? .finalReady : .pending
                    )
                }
                generatedCues = cues
                statusMessage = "AI đã tạo \(cues.count) câu phụ đề"
                return cues
            }
            let srt = try await AIGatewayClient.shared.transcribeAudio(wavData: wav, language: language.whisperCode, using: config)
            let parsed = SubtitleParser.parse(srt)
            if parsed.isEmpty {
                statusMessage = "AI không nhận được lời thoại"
            } else {
                generatedCues = parsed
                statusMessage = "AI đã tạo \(parsed.count) câu phụ đề"
            }
            return parsed
        } catch {
            statusMessage = "Lỗi AI: \(error.localizedDescription)"
            return []
        }
    }

    func stop(dsp: CinemaAudioDSPProcessor?) {
        sessionToken &+= 1
        windowToken &+= 1
        dsp?.setSpeechCaptureEnabled(false)
        boundDSP?.setSpeechCaptureEnabled(false)
        feeder.stopDraining()
        lookaheadProducerTask?.cancel()
        lookaheadProducerTask = nil
        lookaheadConsumerTask?.cancel()
        lookaheadConsumerTask = nil
        lookaheadBatchFlushTask?.cancel()
        lookaheadBatchFlushTask = nil
        backfillTranslateTask?.cancel()
        backfillTranslateTask = nil
        playheadSyncTask?.cancel()
        playheadSyncTask = nil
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
        flashWaitGuardTask?.cancel()
        flashWaitGuardTask = nil
        applePauseCommitTask?.cancel()
        applePauseCommitTask = nil
        removeAudioSessionObservers()

        pendingBatchCueUIDs.removeAll()
        inFlightTranslationUIDs.removeAll()

        feeder.setRequest(nil)
        activeRequest?.endAudio()
        activeRequest = nil
        activeTask?.cancel()
        activeTask = nil
        recognizer = nil
        isRunning = false
        isUsingAIForCurrentCaption = false
        consecutiveErrorCount = 0
        lastCommittedTapUtteranceSeqID = 0
        activeTapDualCueUID = nil
        activeSpeakableID = ""
        isCurrentLiveCaptionCommitted = false
        committedAppleUTF16Offset = 0
        liveTranslationInFlight = false
        liveTranslationFlashWaitExpired = false
        liveTranslationFailed = false
        heldTranslatedCaption = nil
        liveText = ""
        translatedLiveText = ""
        lastTranslatedSource = ""
    }

    // MARK: - Tap-Health Watchdog (Zero-Mic Automatic Promotion to Stream Lookahead if Tap Delivers 0 Frames)

    private func startTapHealthWatchdog(token: UInt64, dsp: CinemaAudioDSPProcessor, fallbackStreamURL: URL?) {
        watchdogTask?.cancel()
        let startFrames = dsp.speechFramesCaptured
        watchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(2400))
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning, self.mode == .internalAudioTap else { return }
            let playing = self.playingProvider?() ?? true
            guard playing else { return }
            if dsp.speechFramesCaptured == startFrames {
                if let url = fallbackStreamURL, (Self.isEffectiveHLSStream(url) || url.isFileURL) {
                    let tp = self.timeProvider ?? { 0 }
                    let pp = self.playingProvider
                    let bp = self.bufferingProvider
                    let rp = self.rateProvider
                    let bep = self.bufferedEndProvider
                    self.stop(dsp: dsp)
                    self.timeProvider = tp
                    self.playingProvider = pp
                    self.bufferingProvider = bp
                    self.rateProvider = rp
                    self.bufferedEndProvider = bep
                    await self.startStreamLookahead(streamURL: url, isHLS: !url.isFileURL)
                } else {
                    self.statusMessage = "Luồng này mã hóa âm thanh cứng (không dùng Micro để giữ âm lượng gốc) — gợi ý bật Dịch Hardsub OCR"
                }
            }
        }
    }

    // MARK: - Audio Session Interruption Observer (Never Switches Away From `.playback`!)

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
                    if self.mode == .internalAudioTap, self.recognizer != nil {
                        self.beginRecognitionWindow(token: self.sessionToken, gracefulClosePrevious: true)
                    }
                }
            }
        }
        notificationObservers = [intrObs]
    }

    private func removeAudioSessionObservers() {
        let nc = NotificationCenter.default
        for obs in notificationObservers {
            nc.removeObserver(obs)
        }
        notificationObservers.removeAll()
    }

    // MARK: - Internal Tap Apple Speech Window Rotation & Incremental `>= 0.65s` Pause Clause Commits

    private func beginRecognitionWindow(token: UInt64, gracefulClosePrevious: Bool) {
        guard token == sessionToken, isRunning, let recognizer else { return }

        windowToken &+= 1
        let wToken = windowToken
        windowStartedAt = Date()
        committedAppleUTF16Offset = 0
        applePauseCommitTask?.cancel()
        applePauseCommitTask = nil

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
            let segSnaps: [AppleSpeechSegmentSnap] = result?.bestTranscription.segments.map { seg in
                AppleSpeechSegmentSnap(
                    substring: seg.substring,
                    timestamp: seg.timestamp,
                    duration: seg.duration,
                    utf16Location: seg.substringRange.location,
                    utf16Length: seg.substringRange.length
                )
            } ?? []
            let isFinal = result?.isFinal ?? false
            let hasError = error != nil

            Task { @MainActor [weak self] in
                guard let self,
                      self.sessionToken == token,
                      self.windowToken == wToken,
                      self.isRunning else { return }

                if !transcript.isEmpty {
                    self.consecutiveErrorCount = 0
                    self.processAppleSpeechInternalTapPartial(
                        fullTranscript: transcript,
                        segments: segSnaps,
                        isFinal: isFinal,
                        token: token,
                        windowToken: wToken
                    )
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

    /// Incrementally commits completed clauses on `>= 0.65s` `SFTranscriptionSegment` pauses (and post-voice silence >= 650ms)
    /// instead of accumulating 48 seconds of `suffix(96)` text.
    private func processAppleSpeechInternalTapPartial(
        fullTranscript: String,
        segments: [AppleSpeechSegmentSnap],
        isFinal: Bool,
        token: UInt64,
        windowToken wToken: UInt64
    ) {
        let ns = fullTranscript as NSString
        let totalLen = ns.length
        if committedAppleUTF16Offset > totalLen {
            // Apple Speech revised an earlier token shorter than our offset: clamp safely to nearest segment start
            committedAppleUTF16Offset = 0
        }

        // 1) Check for internal segment pauses >= 0.65s after `committedAppleUTF16Offset`
        if segments.count >= 2 {
            for i in 1..<segments.count {
                let prev = segments[i - 1]
                let cur = segments[i]
                let prevEndUTF16 = prev.utf16Location + prev.utf16Length
                guard prevEndUTF16 > committedAppleUTF16Offset, prevEndUTF16 <= totalLen else { continue }
                let prevEndSec = prev.timestamp + max(0.08, prev.duration)
                if cur.timestamp - prevEndSec >= 0.65 {
                    let clause = ns.substring(
                        with: NSRange(location: committedAppleUTF16Offset, length: prevEndUTF16 - committedAppleUTF16Offset)
                    ).trimmingCharacters(in: .whitespacesAndNewlines)
                    committedAppleUTF16Offset = min(totalLen, cur.utf16Location)
                    if !clause.isEmpty {
                        handleTranscriptUpdate(clause, isFinal: true)
                    }
                }
            }
        }

        // 2) Remaining uncommitted active clause
        guard committedAppleUTF16Offset < totalLen else {
            applePauseCommitTask?.cancel()
            applePauseCommitTask = nil
            return
        }
        let activeClause = ns.substring(from: committedAppleUTF16Offset)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !activeClause.isEmpty else { return }

        if isFinal {
            applePauseCommitTask?.cancel()
            applePauseCommitTask = nil
            committedAppleUTF16Offset = totalLen
            handleTranscriptUpdate(activeClause, isFinal: true)
            return
        }

        handleTranscriptUpdate(activeClause, isFinal: false)

        // 3) Schedule >= 650ms post-speech pause commit so trailing clause commits promptly when speaker pauses
        let snapshotLen = totalLen
        let snapshotClause = activeClause
        applePauseCommitTask?.cancel()
        applePauseCommitTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(660))
            guard let self,
                  !Task.isCancelled,
                  self.sessionToken == token,
                  self.windowToken == wToken,
                  self.isRunning else { return }
            if self.feeder.msSinceLastVoice >= 620 && self.committedAppleUTF16Offset < snapshotLen {
                self.committedAppleUTF16Offset = snapshotLen
                self.handleTranscriptUpdate(snapshotClause, isFinal: true)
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
                let naturalPause = age >= 28 && self.feeder.msSinceLastVoice >= 650
                if naturalPause || age >= 46 {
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
            self.activeSpeakableID = ""
            self.isCurrentLiveCaptionCommitted = false
            self.liveTranslationInFlight = false
            self.liveTranslationFailed = false
            self.heldTranslatedCaption = nil
        }
    }

    private func handleTranscriptUpdate(_ transcript: String, isFinal: Bool) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let displaySlice: String = {
            if trimmed.count <= 140 { return trimmed }
            let tail = trimmed.suffix(140)
            if let spaceIdx = tail.firstIndex(where: { $0 == " " || $0 == "、" || $0 == "。" || $0 == "," || $0 == "." }) {
                let after = tail[tail.index(after: spaceIdx)...].trimmingCharacters(in: .whitespaces)
                if !after.isEmpty { return after }
            }
            return String(tail)
        }()

        let isNewPhrase = (displaySlice != liveText)
        if isNewPhrase && !translatedLiveText.isEmpty && !translatedLiveText.hasPrefix("[Chưa dịch]") {
            heldTranslatedCaption = (primary: translatedLiveText, secondary: liveText)
        }

        liveText = displaySlice
        scheduleCaptionTTL(token: sessionToken)

        let isAlreadyVi = language == .vietnamese || Self.isLikelyVietnameseText(displaySlice)
        var committedUID: String? = nil

        if isFinal {
            nextTapSpeakableCounter &+= 1
            activeSpeakableID = "tap-utt-\(nextTapSpeakableCounter)"
            isCurrentLiveCaptionCommitted = true

            let nowTime = max(0, (timeProvider?() ?? 0) - 0.6)
            let hasMatchingCurrentVi = (displaySlice == lastTranslatedSource)
                && !translatedLiveText.isEmpty
                && !translatedLiveText.hasPrefix("[Chưa dịch]")
            let preVi: String? = isAlreadyVi ? displaySlice : (hasMatchingCurrentVi ? translatedLiveText : nil)
            let state: CueTranslationState = isAlreadyVi
                ? .notNeeded
                : (preVi != nil ? .finalReady : (autoTranslateToVietnamese ? .inFlight : .pending))
            let uid = upsertDualCue(
                start: nowTime,
                end: nowTime + 2.6,
                originalText: displaySlice,
                translatedText: preVi,
                state: state
            )
            committedUID = uid.isEmpty ? nil : uid
            activeTapDualCueUID = committedUID
        } else {
            isCurrentLiveCaptionCommitted = false
        }

        guard autoTranslateToVietnamese && !isAlreadyVi else {
            translatedLiveText = ""
            liveTranslationInFlight = false
            liveTranslationFailed = false
            isUsingAIForCurrentCaption = false
            return
        }

        if displaySlice == lastTranslatedSource && !translatedLiveText.isEmpty && !isFinal {
            return
        }
        if isNewPhrase {
            translatedLiveText = ""
            liveTranslationFailed = false
            armLiveTranslationFlashGuard(token: sessionToken)
        }
        lastTranslatedSource = displaySlice
        scheduleLiveTranslation(for: displaySlice, isFinal: isFinal, associatedCueUID: committedUID)
    }

    private func scheduleLiveTranslation(
        for phrase: String,
        isFinal: Bool,
        associatedCueUID: String?
    ) {
        translationSeqID &+= 1
        let seqID = translationSeqID
        let token = sessionToken
        let ctx = translationContextProvider?() ?? LiveSTTTranslationContext()
        let effectiveEngine = Self.resolveEffectiveTranslationEngine(
            preferred: translationEngine,
            hasConfiguredAI: ctx.hasConfiguredAI
        )
        let sourceLangPrompt = language.translationPromptName
        let historySnap = recentTranslationHistory

        fastTranslateTask?.cancel()
        aiTranslateTask?.cancel()

        // Always run fast Tier-1 Google Web (<250ms) first in `.internalAudioTap` so caption lands without raw-English flash,
        // falling back immediately to LLM `translateLiveSubtitle` if Google Web fails/429s!
        let tier1DebounceMs: Int = isFinal ? 0 : 110
        fastTranslateTask = Task { @MainActor [weak self] in
            if tier1DebounceMs > 0 {
                try? await Task.sleep(for: .milliseconds(tier1DebounceMs))
            }
            guard let self, !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }

            var tier1Succeeded = false
            if let hits = try? await NonAITranslator.translateGoogleWeb([phrase], targetLang: "vi"),
               let first = hits.first?.trimmingCharacters(in: .whitespacesAndNewlines),
               !first.isEmpty {
                guard !Task.isCancelled, self.sessionToken == token else { return }
                tier1Succeeded = true
                if seqID >= self.lastAppliedAISeqID && self.liveText == phrase {
                    self.translatedLiveText = first
                    self.liveTranslationInFlight = false
                    self.liveTranslationFailed = false
                    self.isUsingAIForCurrentCaption = false
                    self.heldTranslatedCaption = (primary: first, secondary: phrase)
                }
                if let uid = associatedCueUID {
                    let state: CueTranslationState = (effectiveEngine == .googleFast || !ctx.hasConfiguredAI) ? .finalReady : .tier1Ready
                    self.updateDualCueTranslation(stableUID: uid, translatedText: first, state: state, isAI: false)
                }
                if (effectiveEngine == .googleFast || !ctx.hasConfiguredAI) && isFinal {
                    self.recordTranslationHistory(source: phrase, translated: first)
                }
            }

            // Tier-2 LLM refinement (for `.aiHybrid` / `.ai`) OR immediate LLM fallback when Google Web failed/429'd!
            let shouldRunLLM = ctx.hasConfiguredAI && (!tier1Succeeded || effectiveEngine == .ai || effectiveEngine == .aiHybrid)
            if !shouldRunLLM {
                if !tier1Succeeded {
                    if self.liveText == phrase {
                        self.liveTranslationInFlight = false
                        self.liveTranslationFailed = true
                        self.translatedLiveText = "[Chưa dịch] \(phrase)"
                    }
                    if let uid = associatedCueUID {
                        self.updateDualCueTranslation(stableUID: uid, translatedText: nil, state: .failed, isAI: false)
                    }
                }
                return
            }

            let looksCompleteClause = isFinal
                || phrase.hasSuffix(".") || phrase.hasSuffix("?") || phrase.hasSuffix("!")
                || phrase.hasSuffix("。") || phrase.hasSuffix("？") || phrase.hasSuffix("！")
                || phrase.count >= 28
            let llmExtraDelayMs: Int = (!tier1Succeeded || isFinal) ? 0 : (looksCompleteClause ? 180 : 380)
            if llmExtraDelayMs > 0 {
                try? await Task.sleep(for: .milliseconds(llmExtraDelayMs))
            }
            guard !Task.isCancelled, self.sessionToken == token, self.isRunning else { return }

            do {
                let translated = try await AIGatewayClient.shared.translateLiveSubtitle(
                    phrase: phrase,
                    sourceLanguage: sourceLangPrompt,
                    movieTitle: ctx.movieTitle,
                    context: ctx.storyContext,
                    recentHistory: historySnap,
                    using: ctx.aiConfig
                )
                let clean = translated.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !Task.isCancelled, self.sessionToken == token, !clean.isEmpty else {
                    if !tier1Succeeded {
                        if self.liveText == phrase {
                            self.liveTranslationInFlight = false
                            self.liveTranslationFailed = true
                            self.translatedLiveText = "[Chưa dịch] \(phrase)"
                        }
                        if let uid = associatedCueUID {
                            self.updateDualCueTranslation(stableUID: uid, translatedText: nil, state: .failed, isAI: false)
                        }
                    }
                    return
                }
                if seqID >= self.lastAppliedAISeqID {
                    self.lastAppliedAISeqID = seqID
                    if self.liveText == phrase {
                        self.translatedLiveText = clean
                        self.liveTranslationInFlight = false
                        self.liveTranslationFailed = false
                        self.isUsingAIForCurrentCaption = true
                        self.heldTranslatedCaption = (primary: clean, secondary: phrase)
                    }
                }
                if isFinal || looksCompleteClause {
                    self.recordTranslationHistory(source: phrase, translated: clean)
                }
                if let uid = associatedCueUID {
                    self.updateDualCueTranslation(stableUID: uid, translatedText: clean, state: .finalReady, isAI: true)
                }
            } catch {
                guard !Task.isCancelled, self.sessionToken == token else { return }
                if !tier1Succeeded {
                    if self.liveText == phrase {
                        self.liveTranslationInFlight = false
                        self.liveTranslationFailed = true
                        self.translatedLiveText = "[Chưa dịch] \(phrase)"
                    }
                    if let uid = associatedCueUID {
                        self.updateDualCueTranslation(stableUID: uid, translatedText: nil, state: .failed, isAI: false)
                    }
                }
            }
        }
    }

    private func recordTranslationHistory(source: String, translated: String) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty, !t.hasPrefix("[Chưa dịch]") else { return }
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
        return StreamLookaheadAudioExtractor.readMonoFloatSamples(
            reader: reader,
            track: track,
            sampleRate: targetSampleRate,
            maxSeconds: maxSeconds
        )
    }
}
