import AVFoundation
import Foundation
import SwiftUI

enum NovelBGMGenre: String, CaseIterable, Identifiable, Codable, Sendable {
    case romantic
    case comedy
    case emotional
    case sad
    case detective
    case thriller
    case mystery
    case horror
    case deep
    case gentle
    case bright

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .romantic: return "Lãng mạn"
        case .comedy: return "Hài hước"
        case .emotional: return "Tình cảm"
        case .sad: return "Buồn"
        case .detective: return "Trinh thám"
        case .thriller: return "Giật gân"
        case .mystery: return "Bí Ẩn"
        case .horror: return "Kinh dị"
        case .deep: return "Sâu lắng"
        case .gentle: return "Nhẹ nhàng"
        case .bright: return "Tươi sáng"
        }
    }

    var symbolName: String {
        switch self {
        case .romantic: return "heart.fill"
        case .comedy: return "face.smiling.fill"
        case .emotional: return "sparkles"
        case .sad: return "cloud.rain.fill"
        case .detective: return "magnifyingglass"
        case .thriller: return "bolt.fill"
        case .mystery: return "moon.stars.fill"
        case .horror: return "eye.fill"
        case .deep: return "water.waves"
        case .gentle: return "leaf.fill"
        case .bright: return "sun.max.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .romantic: return Color(red: 0.91, green: 0.36, blue: 0.56)
        case .comedy: return Color(red: 0.96, green: 0.64, blue: 0.16)
        case .emotional: return Color(red: 0.85, green: 0.45, blue: 0.68)
        case .sad: return Color(red: 0.36, green: 0.56, blue: 0.82)
        case .detective: return Color(red: 0.58, green: 0.48, blue: 0.36)
        case .thriller: return Color(red: 0.88, green: 0.28, blue: 0.24)
        case .mystery: return Color(red: 0.46, green: 0.38, blue: 0.84)
        case .horror: return Color(red: 0.62, green: 0.16, blue: 0.24)
        case .deep: return Color(red: 0.24, green: 0.52, blue: 0.68)
        case .gentle: return Color(red: 0.30, green: 0.69, blue: 0.53)
        case .bright: return Color(red: 0.95, green: 0.72, blue: 0.18)
        }
    }

    /// Warm low-register offline velvet chord (Hz, strictly below human speech formants)
    /// used ONLY while downloading or when completely offline.
    var fallbackChordHz: [Double] {
        switch self {
        case .romantic: return [110.00, 138.59, 164.81, 207.65]
        case .comedy: return [130.81, 164.81, 196.00, 246.94]
        case .emotional: return [98.00, 123.47, 146.83, 185.00]
        case .sad: return [110.00, 130.81, 164.81, 196.00]
        case .detective: return [98.00, 116.54, 146.83, 174.61]
        case .thriller: return [92.50, 110.00, 138.59, 164.81]
        case .mystery: return [110.00, 130.81, 164.81, 220.00]
        case .horror: return [82.41, 98.00, 123.47, 146.83]
        case .deep: return [98.00, 146.83, 196.00, 220.00]
        case .gentle: return [130.81, 164.81, 196.00, 220.00]
        case .bright: return [146.83, 185.00, 220.00, 261.63]
        }
    }
}

struct NovelBGMTrack: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let genre: NovelBGMGenre
    let title: String
    let fileName: String
    let durationSeconds: Double

    var remoteURL: URL {
        URL(string: "\(NovelBGMCatalog.releaseBaseURL)/\(fileName)")!
    }
}

enum NovelBGMCatalog {
    static let releaseBaseURL = "https://github.com/MayMayne/Meine-iOS/releases/download/meine-novel-bgm-v2"

    static let tracks: [NovelBGMTrack] = [
        // 1. Lãng mạn — Voice-first felt piano, acoustic guitar & harp beds
        NovelBGMTrack(id: "bgm_romantic_1", genre: .romantic, title: "Ánh Nến Dịu Êm", fileName: "bgm_romantic_1.m4a", durationSeconds: 58.2),
        NovelBGMTrack(id: "bgm_romantic_2", genre: .romantic, title: "Gió Đêm Ban Công", fileName: "bgm_romantic_2.m4a", durationSeconds: 60.0),
        NovelBGMTrack(id: "bgm_romantic_3", genre: .romantic, title: "Hương Hoa Dạ Thảo", fileName: "bgm_romantic_3.m4a", durationSeconds: 61.9),

        // 2. Hài hước — Cozy café acoustic guitar & warm kalimba (zero cartoon percussion)
        NovelBGMTrack(id: "bgm_comedy_1", genre: .comedy, title: "Quán Cà Phê Sáng", fileName: "bgm_comedy_1.m4a", durationSeconds: 70.2),
        NovelBGMTrack(id: "bgm_comedy_2", genre: .comedy, title: "Chuyện Nhỏ Vui Vẻ", fileName: "bgm_comedy_2.m4a", durationSeconds: 68.6),
        NovelBGMTrack(id: "bgm_comedy_3", genre: .comedy, title: "Nắng Góc Phố Nhỏ", fileName: "bgm_comedy_3.m4a", durationSeconds: 72.0),

        // 3. Tình cảm
        NovelBGMTrack(id: "bgm_emotional_1", genre: .emotional, title: "Khúc Piano Dịu Dàng", fileName: "bgm_emotional_1.m4a", durationSeconds: 61.9),
        NovelBGMTrack(id: "bgm_emotional_2", genre: .emotional, title: "Bên Nhau Bình Yên", fileName: "bgm_emotional_2.m4a", durationSeconds: 64.0),
        NovelBGMTrack(id: "bgm_emotional_3", genre: .emotional, title: "Chuyện Tình Kể Lại", fileName: "bgm_emotional_3.m4a", durationSeconds: 64.0),

        // 4. Buồn
        NovelBGMTrack(id: "bgm_sad_1", genre: .sad, title: "Hoài Niệm Mưa Rơi", fileName: "bgm_sad_1.m4a", durationSeconds: 68.6),
        NovelBGMTrack(id: "bgm_sad_2", genre: .sad, title: "Độc Thoại Đêm Khuya", fileName: "bgm_sad_2.m4a", durationSeconds: 71.1),
        NovelBGMTrack(id: "bgm_sad_3", genre: .sad, title: "Khoảng Lặng Mùa Đông", fileName: "bgm_sad_3.m4a", durationSeconds: 68.6),

        // 5. Trinh thám
        NovelBGMTrack(id: "bgm_detective_1", genre: .detective, title: "Phố Khuya Ba Giờ Sáng", fileName: "bgm_detective_1.m4a", durationSeconds: 58.2),
        NovelBGMTrack(id: "bgm_detective_2", genre: .detective, title: "Dấu Vết Trong Màn Sương", fileName: "bgm_detective_2.m4a", durationSeconds: 60.0),
        NovelBGMTrack(id: "bgm_detective_3", genre: .detective, title: "Hồ Sơ Chưa Khép", fileName: "bgm_detective_3.m4a", durationSeconds: 56.5),

        // 6. Giật gân
        NovelBGMTrack(id: "bgm_thriller_1", genre: .thriller, title: "Nhịp Thở Kịch Tính", fileName: "bgm_thriller_1.m4a", durationSeconds: 51.9),
        NovelBGMTrack(id: "bgm_thriller_2", genre: .thriller, title: "Bóng Đêm Rình Rập", fileName: "bgm_thriller_2.m4a", durationSeconds: 53.3),
        NovelBGMTrack(id: "bgm_thriller_3", genre: .thriller, title: "Phút Cận Kề", fileName: "bgm_thriller_3.m4a", durationSeconds: 50.5),

        // 7. Bí Ẩn
        NovelBGMTrack(id: "bgm_mystery_1", genre: .mystery, title: "Bí Mật Trên Gác Mái", fileName: "bgm_mystery_1.m4a", durationSeconds: 64.0),
        NovelBGMTrack(id: "bgm_mystery_2", genre: .mystery, title: "Sương Mù Cổ Tự", fileName: "bgm_mystery_2.m4a", durationSeconds: 66.2),
        NovelBGMTrack(id: "bgm_mystery_3", genre: .mystery, title: "Ánh Đèn Mờ Ảo", fileName: "bgm_mystery_3.m4a", durationSeconds: 64.0),

        // 8. Kinh dị
        NovelBGMTrack(id: "bgm_horror_1", genre: .horror, title: "Hành Lang Tối Đen", fileName: "bgm_horror_1.m4a", durationSeconds: 73.8),
        NovelBGMTrack(id: "bgm_horror_2", genre: .horror, title: "Đêm Rừng Hoang Vắng", fileName: "bgm_horror_2.m4a", durationSeconds: 76.8),
        NovelBGMTrack(id: "bgm_horror_3", genre: .horror, title: "Lời Thì Thầm Nửa Đêm", fileName: "bgm_horror_3.m4a", durationSeconds: 73.8),

        // 9. Sâu lắng
        NovelBGMTrack(id: "bgm_deep_1", genre: .deep, title: "Trầm Lắng Nội Tâm", fileName: "bgm_deep_1.m4a", durationSeconds: 68.6),
        NovelBGMTrack(id: "bgm_deep_2", genre: .deep, title: "Dòng Sông Tĩnh Lặng", fileName: "bgm_deep_2.m4a", durationSeconds: 66.2),
        NovelBGMTrack(id: "bgm_deep_3", genre: .deep, title: "Đêm Đọc Sách Yên Bình", fileName: "bgm_deep_3.m4a", durationSeconds: 68.6),

        // 10. Nhẹ nhàng
        NovelBGMTrack(id: "bgm_gentle_1", genre: .gentle, title: "Khúc Nhạc Đọc Truyện", fileName: "bgm_gentle_1.m4a", durationSeconds: 60.0),
        NovelBGMTrack(id: "bgm_gentle_2", genre: .gentle, title: "Giai Điệu Kalimba Êm Dịu", fileName: "bgm_gentle_2.m4a", durationSeconds: 58.2),
        NovelBGMTrack(id: "bgm_gentle_3", genre: .gentle, title: "Trà Chiều Tĩnh Tại", fileName: "bgm_gentle_3.m4a", durationSeconds: 61.9),

        // 11. Tươi sáng
        NovelBGMTrack(id: "bgm_bright_1", genre: .bright, title: "Đón Ánh Nắng Mai", fileName: "bgm_bright_1.m4a", durationSeconds: 50.5),
        NovelBGMTrack(id: "bgm_bright_2", genre: .bright, title: "Ban Mai Trong Trẻo", fileName: "bgm_bright_2.m4a", durationSeconds: 51.9),
        NovelBGMTrack(id: "bgm_bright_3", genre: .bright, title: "Gió Nhẹ Đồng Cỏ", fileName: "bgm_bright_3.m4a", durationSeconds: 73.8),
    ]

    static func tracks(for genre: NovelBGMGenre) -> [NovelBGMTrack] {
        tracks.filter { $0.genre == genre }
    }

    static func track(id: String) -> NovelBGMTrack? {
        tracks.first { $0.id == id }
    }
}

/// Voice-first audiobook background music engine for Novel TTS reading.
/// Streams studio-composed acoustic beds through an `AVAudioEngine` + 3-band vocal-pocket `AVAudioUnitEQ`
/// (HPF 70 Hz, midrange scoop -5 dB @ 1.55 kHz, warm LPF 4.2 kHz), perceptual volume scaling,
/// and real-time voice-activity auto-ducking (-9 dB under active narration, gentle swell on pauses).
@MainActor
final class NovelBackgroundMusicEngine: ObservableObject {
    static let shared = NovelBackgroundMusicEngine()

    private enum Keys {
        static let enabled = "meine.novel.bgm.enabled"
        static let genre = "meine.novel.bgm.genre"
        static let trackID = "meine.novel.bgm.trackID"
        static let volume = "meine.novel.bgm.volume"
        static let autoDuck = "meine.novel.bgm.autoDuck"
        static let migratedV2 = "meine.novel.bgm.migratedV2"
    }

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if !isEnabled {
                stop(fadeDuration: 0.35)
            } else if isTTSSessionActive {
                playCurrentTrackIfEnabled(ducked: isSpeechVoiceActive)
            }
        }
    }

    @Published var selectedGenre: NovelBGMGenre {
        didSet {
            UserDefaults.standard.set(selectedGenre.rawValue, forKey: Keys.genre)
            let genreTracks = NovelBGMCatalog.tracks(for: selectedGenre)
            if !genreTracks.contains(where: { $0.id == selectedTrackID }), let first = genreTracks.first {
                selectedTrackID = first.id
            }
        }
    }

    @Published var selectedTrackID: String {
        didSet {
            UserDefaults.standard.set(selectedTrackID, forKey: Keys.trackID)
            if let t = NovelBGMCatalog.track(id: selectedTrackID), t.genre != selectedGenre {
                selectedGenre = t.genre
            }
            if isEnabled && (isTTSSessionActive || isPreviewing) {
                playCurrentTrackIfEnabled(ducked: isSpeechVoiceActive && !isPreviewing)
            }
        }
    }

    @Published var volume: Double {
        didSet {
            let clamped = max(0.05, min(0.65, volume))
            if abs(clamped - volume) > 0.0001 {
                volume = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Keys.volume)
            applyCurrentVolume(fadeDuration: 0.16)
        }
    }

    @Published var autoDuckUnderSpeech: Bool {
        didSet {
            UserDefaults.standard.set(autoDuckUnderSpeech, forKey: Keys.autoDuck)
            applyCurrentVolume(fadeDuration: 0.25)
        }
    }

    @Published private(set) var isPlaying = false
    @Published private(set) var isPreviewing = false
    @Published private(set) var downloadingTrackID: String?
    @Published private(set) var cachedTrackIDs: Set<String> = []
    @Published private(set) var lastError: String?

    // Voice-first EQ audio graph (AVAudioPlayerNode -> 3-band Vocal-Pocket EQ -> MainMixer)
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var vocalPocketEQ: AVAudioUnitEQ?
    private var activeBuffer: AVAudioPCMBuffer?
    private var currentLinearGain: Float = 0.0
    private var volumeFadeTask: Task<Void, Never>?

    // Fallback AVAudioPlayer if AVAudioEngine fails to start on simulator/route change
    private var fallbackPlayer: AVAudioPlayer?

    private var downloadTask: Task<Void, Never>?
    private var previewAutoStopTask: Task<Void, Never>?
    private var isTTSSessionActive = false
    private var isSpeechVoiceActive = false
    private var activeLoadedTrackID: String?
    private var activeIsFallback = false

    private init() {
        let ud = UserDefaults.standard
        if !ud.bool(forKey: Keys.migratedV2) {
            // Remove legacy v1 cache directory (old stock tracks) cleanly once.
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            try? FileManager.default.removeItem(at: base.appendingPathComponent("MeineNovelBGM", isDirectory: true))
            ud.set(true, forKey: Keys.migratedV2)
        }
        self.isEnabled = ud.bool(forKey: Keys.enabled)
        let savedGenre = ud.string(forKey: Keys.genre).flatMap(NovelBGMGenre.init(rawValue:)) ?? .gentle
        self.selectedGenre = savedGenre
        let fallbackTrack = NovelBGMCatalog.tracks(for: savedGenre).first?.id ?? "bgm_gentle_1"
        let savedTrack = ud.string(forKey: Keys.trackID) ?? fallbackTrack
        self.selectedTrackID = NovelBGMCatalog.track(id: savedTrack) != nil ? savedTrack : fallbackTrack
        let savedVol = ud.object(forKey: Keys.volume) as? Double ?? 0.20
        self.volume = max(0.05, min(0.65, savedVol))
        self.autoDuckUnderSpeech = ud.object(forKey: Keys.autoDuck) as? Bool ?? true
        refreshCachedTrackIDs()
    }

    var currentTrack: NovelBGMTrack {
        NovelBGMCatalog.track(id: selectedTrackID)
            ?? NovelBGMCatalog.tracks(for: selectedGenre).first
            ?? NovelBGMCatalog.tracks[0]
    }

    nonisolated static var cacheDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MeineNovelBGM_v2", isDirectory: true)
    }

    nonisolated static func cachedFileURL(for track: NovelBGMTrack) -> URL {
        cacheDirectoryURL.appendingPathComponent(track.fileName)
    }

    nonisolated static func isTrackCachedOnDisk(_ track: NovelBGMTrack) -> Bool {
        let url = cachedFileURL(for: track)
        guard let sz = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return sz > 40_000
    }

    func refreshCachedTrackIDs() {
        var ids = Set<String>()
        for track in NovelBGMCatalog.tracks where Self.isTrackCachedOnDisk(track) {
            ids.insert(track.id)
        }
        cachedTrackIDs = ids
    }

    func notifyTTSSessionStarted() {
        isTTSSessionActive = true
        isSpeechVoiceActive = true
        isPreviewing = false
        previewAutoStopTask?.cancel()
        playCurrentTrackIfEnabled(ducked: true)
    }

    /// Real-time voice-activity ducking signal from the TTS playback loop:
    /// `true` while narrator clauses are actively speaking -> ducks smoothly by -9 dB;
    /// `false` during natural inter-paragraph pauses -> gently blooms up while session remains active.
    func notifyTTSSpeechActivity(_ active: Bool) {
        guard isTTSSessionActive, !isPreviewing else { return }
        if isSpeechVoiceActive == active { return }
        isSpeechVoiceActive = active
        applyCurrentVolume(fadeDuration: active ? 0.16 : 0.45)
    }

    func notifyTTSSpeakingChanged(_ speaking: Bool) {
        isSpeechVoiceActive = speaking
        if !speaking {
            isTTSSessionActive = false
            if !isPreviewing {
                stop(fadeDuration: 0.45)
            }
        } else {
            isTTSSessionActive = true
            isPreviewing = false
            previewAutoStopTask?.cancel()
            playCurrentTrackIfEnabled(ducked: true)
        }
    }

    /// Ensures exiting NovelReaderView never leaves a preview track playing in the background.
    func stopAllForReaderExit() {
        isTTSSessionActive = false
        isSpeechVoiceActive = false
        isPreviewing = false
        stop(fadeDuration: 0.25)
    }

    func togglePreview(for track: NovelBGMTrack) {
        if isPreviewing && selectedTrackID == track.id && isPlaying {
            stopPreview()
            return
        }
        selectedGenre = track.genre
        selectedTrackID = track.id
        isPreviewing = true
        previewAutoStopTask?.cancel()
        startTrack(track, ducked: false)
        previewAutoStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 14_000_000_000)
            guard !Task.isCancelled, let self, self.isPreviewing, !self.isTTSSessionActive else { return }
            self.stopPreview()
        }
    }

    func stopPreview() {
        previewAutoStopTask?.cancel()
        previewAutoStopTask = nil
        isPreviewing = false
        if !isTTSSessionActive || !isEnabled {
            stop(fadeDuration: 0.30)
        } else {
            applyCurrentVolume(fadeDuration: 0.25)
        }
    }

    func stop(fadeDuration: TimeInterval = 0.35) {
        downloadTask?.cancel()
        downloadTask = nil
        downloadingTrackID = nil
        previewAutoStopTask?.cancel()
        previewAutoStopTask = nil
        isPreviewing = false
        volumeFadeTask?.cancel()
        volumeFadeTask = nil

        if let engine = audioEngine, let node = playerNode, isPlaying {
            if fadeDuration > 0.05 {
                let capturedNode = node
                let capturedEngine = engine
                let startGain = currentLinearGain
                volumeFadeTask = Task { @MainActor [weak self] in
                    let steps = 10
                    let stepNs = UInt64((fadeDuration / Double(steps)) * 1_000_000_000)
                    for i in 1...steps {
                        if Task.isCancelled { return }
                        let frac = Float(steps - i) / Float(steps)
                        let g = startGain * frac
                        capturedNode.volume = g
                        self?.currentLinearGain = g
                        try? await Task.sleep(nanoseconds: stepNs)
                    }
                    capturedNode.stop()
                    capturedEngine.pause()
                }
            } else {
                node.volume = 0
                currentLinearGain = 0
                node.stop()
                engine.pause()
            }
            activeLoadedTrackID = nil
            isPlaying = false
        }

        if let fp = fallbackPlayer {
            if fadeDuration > 0.05 && fp.isPlaying {
                fp.setVolume(0, fadeDuration: fadeDuration)
                let pToStop = fp
                fallbackPlayer = nil
                activeLoadedTrackID = nil
                isPlaying = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(fadeDuration * 1_000_000_000))
                    pToStop.stop()
                }
            } else {
                fp.stop()
                fallbackPlayer = nil
                activeLoadedTrackID = nil
                isPlaying = false
            }
        } else if audioEngine == nil {
            isPlaying = false
        }
    }

    func clearCache() {
        stop(fadeDuration: 0)
        try? FileManager.default.removeItem(at: Self.cacheDirectoryURL)
        cachedTrackIDs = []
    }

    /// Perceptual audiobook gain mapping:
    /// - Slider `0.20` (default) -> quiet, warm studio bed well underneath `-19.5 dBFS` narrator TTS.
    /// - Active speech with `autoDuckUnderSpeech == true` ducks smoothly by ~`-9.1 dB` (`0.35×`).
    /// - Inter-paragraph pause gently rises to `0.78×` without ever jumping loud.
    nonisolated static func computeEffectiveLinearGain(
        sliderVolume: Double,
        isPreviewing: Bool,
        isSpeechActive: Bool,
        autoDuck: Bool
    ) -> Float {
        let clamped = max(0.05, min(0.65, sliderVolume))
        // Perceptual curve keeps low/mid settings silky quiet while retaining headroom at max.
        let perceptual = pow(clamped / 0.65, 1.55) * 0.46 + 0.025
        if isPreviewing {
            return Float(min(0.60, perceptual * 1.45))
        }
        if isSpeechActive && autoDuck {
            return Float(max(0.014, perceptual * 0.36))
        }
        return Float(max(0.022, perceptual * 0.78))
    }

    private func effectiveTargetVolume(ducked: Bool) -> Float {
        Self.computeEffectiveLinearGain(
            sliderVolume: volume,
            isPreviewing: isPreviewing,
            isSpeechActive: ducked,
            autoDuck: autoDuckUnderSpeech
        )
    }

    private func applyCurrentVolume(fadeDuration: TimeInterval) {
        let target = effectiveTargetVolume(ducked: isSpeechVoiceActive && !isPreviewing)
        if let fp = fallbackPlayer {
            fp.setVolume(target, fadeDuration: fadeDuration)
        }
        if let node = playerNode {
            rampEngineGain(node: node, to: target, duration: fadeDuration)
        }
    }

    private func rampEngineGain(node: AVAudioPlayerNode, to target: Float, duration: TimeInterval) {
        volumeFadeTask?.cancel()
        let start = currentLinearGain
        if duration <= 0.03 || abs(target - start) < 0.001 {
            node.volume = target
            currentLinearGain = target
            return
        }
        volumeFadeTask = Task { @MainActor [weak self] in
            let steps = max(4, min(18, Int((duration / 0.028).rounded())))
            let stepNs = UInt64((duration / Double(steps)) * 1_000_000_000)
            for i in 1...steps {
                if Task.isCancelled { return }
                let t = Float(i) / Float(steps)
                let smooth = t * t * (3.0 - 2.0 * t)
                let g = start + (target - start) * smooth
                node.volume = g
                self?.currentLinearGain = g
                try? await Task.sleep(nanoseconds: stepNs)
            }
            node.volume = target
            self?.currentLinearGain = target
        }
    }

    private func playCurrentTrackIfEnabled(ducked: Bool) {
        guard isEnabled else {
            stop(fadeDuration: 0.25)
            return
        }
        startTrack(currentTrack, ducked: ducked)
    }

    private func startTrack(_ track: NovelBGMTrack, ducked: Bool) {
        lastError = nil
        if activeLoadedTrackID == track.id, !activeIsFallback, isPlaying {
            applyCurrentVolume(fadeDuration: 0.35)
            return
        }

        if Self.isTrackCachedOnDisk(track) {
            playLocalFile(Self.cachedFileURL(for: track), trackID: track.id, isFallback: false, ducked: ducked)
            return
        }

        // Immediate ultra-warm low-register offline velvet pad while downloading (~700 KB).
        if let padData = Self.makeWarmAmbientPadWAV(chordHz: track.genre.fallbackChordHz) {
            playFallbackWAVData(padData, trackID: track.id, isFallback: true, ducked: ducked)
        }

        downloadTask?.cancel()
        downloadingTrackID = track.id
        downloadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let localURL = try await Self.downloadTrackToCache(track)
                guard !Task.isCancelled else { return }
                self.downloadingTrackID = nil
                self.cachedTrackIDs.insert(track.id)
                guard self.selectedTrackID == track.id,
                      (self.isEnabled && self.isTTSSessionActive) || self.isPreviewing else {
                    return
                }
                self.playLocalFile(localURL, trackID: track.id, isFallback: false, ducked: self.isSpeechVoiceActive && !self.isPreviewing)
            } catch {
                guard !Task.isCancelled else { return }
                self.downloadingTrackID = nil
                self.lastError = "Đang dùng nhạc nền ngoại tuyến"
            }
        }
    }

    private func ensureAudioGraph(for format: AVAudioFormat) throws -> (AVAudioEngine, AVAudioPlayerNode) {
        if let existingEngine = audioEngine, let existingNode = playerNode {
            if !existingEngine.isRunning {
                try existingEngine.start()
            }
            return (existingEngine, existingNode)
        }

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        // 3-band Voice-First Audiobook Vocal-Pocket EQ:
        // 0: HPF 70 Hz (remove sub-mud)
        // 1: Midrange vocal pocket scoop (-5.0 dB @ 1550 Hz, 1.4 oct) so Vietnamese narrator shines
        // 2: Warm LPF 4200 Hz (silky smooth highs, zero clash with consonant sibilants)
        let eq = AVAudioUnitEQ(numberOfBands: 3)
        eq.bands[0].filterType = .highPass
        eq.bands[0].frequency = 70.0
        eq.bands[0].bypass = false

        eq.bands[1].filterType = .parametric
        eq.bands[1].frequency = 1_550.0
        eq.bands[1].bandwidth = 1.4
        eq.bands[1].gain = -5.0
        eq.bands[1].bypass = false

        eq.bands[2].filterType = .lowPass
        eq.bands[2].frequency = 4_200.0
        eq.bands[2].bypass = false

        engine.attach(node)
        engine.attach(eq)
        engine.connect(node, to: eq, format: format)
        engine.connect(eq, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()

        self.audioEngine = engine
        self.playerNode = node
        self.vocalPocketEQ = eq
        return (engine, node)
    }

    private func playLocalFile(_ url: URL, trackID: String, isFallback: Bool, ducked: Bool) {
        // Stop any legacy fallback player cleanly
        if let fp = fallbackPlayer {
            fp.setVolume(0, fadeDuration: 0.25)
            let p = fp
            fallbackPlayer = nil
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 280_000_000)
                p.stop()
            }
        }

        do {
            let file = try AVAudioFile(forReading: url)
            let frameCapacity = AVAudioFrameCount(max(1, file.length))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCapacity) else {
                throw URLError(.cannotDecodeContentData)
            }
            try file.read(into: buffer)
            // Rebuild audio graph cleanly if sample rate / channels changed
            if let existingNode = playerNode,
               existingNode.outputFormat(forBus: 0).sampleRate != buffer.format.sampleRate ||
               existingNode.outputFormat(forBus: 0).channelCount != buffer.format.channelCount {
                existingNode.stop()
                audioEngine?.stop()
                audioEngine = nil
                playerNode = nil
                vocalPocketEQ = nil
            }
            let (_, node) = try ensureAudioGraph(for: buffer.format)
            node.stop()
            node.volume = 0
            currentLinearGain = 0
            activeBuffer = buffer
            node.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
            node.play()
            let target = effectiveTargetVolume(ducked: ducked)
            rampEngineGain(node: node, to: target, duration: 0.55)
            activeLoadedTrackID = trackID
            activeIsFallback = isFallback
            isPlaying = true
        } catch {
            // Safe fallback to plain AVAudioPlayer if engine cannot start on current route
            do {
                let newPlayer = try AVAudioPlayer(contentsOf: url)
                swapFallbackPlayer(newPlayer, trackID: trackID, isFallback: isFallback, ducked: ducked)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    private func playFallbackWAVData(_ data: Data, trackID: String, isFallback: Bool, ducked: Bool) {
        do {
            let newPlayer = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            swapFallbackPlayer(newPlayer, trackID: trackID, isFallback: isFallback, ducked: ducked)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func swapFallbackPlayer(_ newPlayer: AVAudioPlayer, trackID: String, isFallback: Bool, ducked: Bool) {
        if let node = playerNode {
            node.stop()
            audioEngine?.pause()
        }
        let oldPlayer = fallbackPlayer
        if let oldPlayer {
            oldPlayer.setVolume(0, fadeDuration: 0.35)
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 380_000_000)
                oldPlayer.stop()
            }
        }
        newPlayer.numberOfLoops = -1
        newPlayer.volume = 0
        newPlayer.prepareToPlay()
        newPlayer.play()
        newPlayer.setVolume(effectiveTargetVolume(ducked: ducked), fadeDuration: 0.50)
        fallbackPlayer = newPlayer
        activeLoadedTrackID = trackID
        activeIsFallback = isFallback
        isPlaying = true
    }

    private nonisolated static func downloadTrackToCache(_ track: NovelBGMTrack) async throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: cacheDirectoryURL, withIntermediateDirectories: true)
        let dest = cachedFileURL(for: track)
        if isTrackCachedOnDisk(track) {
            return dest
        }
        var request = URLRequest(url: track.remoteURL)
        request.timeoutInterval = 45
        let (tmpURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            try? fm.removeItem(at: tmpURL)
            throw URLError(.badServerResponse)
        }
        if fm.fileExists(atPath: dest.path) {
            try? fm.removeItem(at: dest)
        }
        try fm.moveItem(at: tmpURL, to: dest)
        return dest
    }

    /// Generates an ultra-soft, warm low-register stereo velvet pad loop (22.05 kHz PCM-16 WAV)
    /// filtered strictly below 450 Hz so it NEVER competes with narrator speech while downloading or offline.
    nonisolated static func makeWarmAmbientPadWAV(chordHz: [Double]) -> Data? {
        let sr = 22_050
        let durationSec = 8.0
        let frameCount = Int(Double(sr) * durationSec)
        guard frameCount > 0, !chordHz.isEmpty else { return nil }

        let bytesPerFrame = 4 // stereo 16-bit
        let dataSize = frameCount * bytesPerFrame
        var wav = Data(capacity: 44 + dataSize)

        func appendLE<T: FixedWidthInteger>(_ val: T) {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }

        wav.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36 + dataSize))
        wav.append(contentsOf: "WAVE".utf8)
        wav.append(contentsOf: "fmt ".utf8)
        appendLE(UInt32(16))
        appendLE(UInt16(1)) // PCM
        appendLE(UInt16(2)) // stereo
        appendLE(UInt32(sr))
        appendLE(UInt32(sr * bytesPerFrame))
        appendLE(UInt16(bytesPerFrame))
        appendLE(UInt16(16))
        wav.append(contentsOf: "data".utf8)
        appendLE(UInt32(dataSize))

        // Quantize to integer cycles over 8s for zero-click loop boundaries; keep warm below 350 Hz.
        let quantized = chordHz.map { hz -> Double in
            let low = hz > 320.0 ? hz * 0.5 : hz
            return max(1.0, (low * durationSec).rounded()) / durationSec
        }
        let invCount = 1.0 / Double(quantized.count)
        let twoPi = 2.0 * Double.pi
        // Gentle 1-pole low-pass (~420 Hz) for velvety warmth
        let alpha = 0.11
        var lpL = 0.0
        var lpR = 0.0

        for i in 0..<frameCount {
            let t = Double(i) / Double(sr)
            let breathL = 0.80 + 0.20 * sin(twoPi * 0.125 * t)
            let breathR = 0.80 + 0.20 * cos(twoPi * 0.125 * t)
            var sumL = 0.0
            var sumR = 0.0
            for (idx, f) in quantized.enumerated() {
                let phase = twoPi * f * t
                let detune = twoPi * (f + (idx.isMultiple(of: 2) ? 0.125 : -0.125)) * t
                // Pure warm fundamental + soft sub-octave (zero piercing upper harmonics)
                let toneL = sin(phase) * 0.82 + sin(phase * 0.5) * 0.18
                let toneR = sin(detune) * 0.82 + sin(detune * 0.5) * 0.18
                sumL += toneL
                sumR += toneR
            }
            let rawL = sumL * invCount * breathL * 0.16
            let rawR = sumR * invCount * breathR * 0.16
            lpL += alpha * (rawL - lpL)
            lpR += alpha * (rawR - lpR)
            let sampleL = max(-0.85, min(0.85, lpL))
            let sampleR = max(-0.85, min(0.85, lpR))
            appendLE(Int16(sampleL * 32_767.0))
            appendLE(Int16(sampleR * 32_767.0))
        }
        return wav
    }
}
