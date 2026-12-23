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

    /// Subtle offline harmonic chord (Hz) used ONLY while downloading or when completely offline.
    var fallbackChordHz: [Double] {
        switch self {
        case .romantic: return [220.0, 277.18, 329.63, 415.30]
        case .comedy: return [261.63, 329.63, 392.00, 493.88]
        case .emotional: return [196.00, 246.94, 293.66, 369.99]
        case .sad: return [174.61, 207.65, 261.63, 311.13]
        case .detective: return [146.83, 174.61, 220.00, 261.63]
        case .thriller: return [130.81, 155.56, 185.00, 233.08]
        case .mystery: return [164.81, 196.00, 246.94, 311.13]
        case .horror: return [110.00, 116.54, 155.56, 220.00]
        case .deep: return [130.81, 196.00, 246.94, 293.66]
        case .gentle: return [220.00, 261.63, 329.63, 392.00]
        case .bright: return [293.66, 369.99, 440.00, 554.37]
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
    static let releaseBaseURL = "https://github.com/MayMayne/Meine-iOS/releases/download/meine-novel-bgm-v1"

    static let tracks: [NovelBGMTrack] = [
        // 1. Lãng mạn
        NovelBGMTrack(id: "bgm_romantic_1", genre: .romantic, title: "Cảm Hứng Lãng Mạn", fileName: "bgm_romantic_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_romantic_2", genre: .romantic, title: "Điệu Waltz Dưới Ánh Trăng", fileName: "bgm_romantic_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_romantic_3", genre: .romantic, title: "Đêm Dịu Êm Thành Venice", fileName: "bgm_romantic_3.m4a", durationSeconds: 68.0),

        // 2. Hài hước
        NovelBGMTrack(id: "bgm_comedy_1", genre: .comedy, title: "Nghịch Ngợm Vui Nhộn", fileName: "bgm_comedy_1.m4a", durationSeconds: 42.7),
        NovelBGMTrack(id: "bgm_comedy_2", genre: .comedy, title: "Rắc Rối Đáng Yêu", fileName: "bgm_comedy_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_comedy_3", genre: .comedy, title: "Bước Nhảy Hóm Hỉnh", fileName: "bgm_comedy_3.m4a", durationSeconds: 68.0),

        // 3. Tình cảm
        NovelBGMTrack(id: "bgm_emotional_1", genre: .emotional, title: "Khúc Piano Dịu Dàng", fileName: "bgm_emotional_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_emotional_2", genre: .emotional, title: "Bên Nhau Bình Yên", fileName: "bgm_emotional_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_emotional_3", genre: .emotional, title: "Chuyện Tình Kể Lại", fileName: "bgm_emotional_3.m4a", durationSeconds: 68.0),

        // 4. Buồn
        NovelBGMTrack(id: "bgm_sad_1", genre: .sad, title: "Hoài Niệm Mưa Rơi", fileName: "bgm_sad_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_sad_2", genre: .sad, title: "Độc Thoại Cô Đơn", fileName: "bgm_sad_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_sad_3", genre: .sad, title: "Hành Trình Lạnh Giá", fileName: "bgm_sad_3.m4a", durationSeconds: 68.0),

        // 5. Trinh thám
        NovelBGMTrack(id: "bgm_detective_1", genre: .detective, title: "Phố Khuya 3 Giờ Sáng", fileName: "bgm_detective_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_detective_2", genre: .detective, title: "Dấu Vết Trong Đêm Noir", fileName: "bgm_detective_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_detective_3", genre: .detective, title: "Phi Vụ Bí Mật", fileName: "bgm_detective_3.m4a", durationSeconds: 68.0),

        // 6. Giật gân
        NovelBGMTrack(id: "bgm_thriller_1", genre: .thriller, title: "Căng Thẳng Leo Thang", fileName: "bgm_thriller_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_thriller_2", genre: .thriller, title: "Truy Đuổi Nghẹt Thở", fileName: "bgm_thriller_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_thriller_3", genre: .thriller, title: "Nguy Hiểm Rình Rập", fileName: "bgm_thriller_3.m4a", durationSeconds: 68.0),

        // 7. Bí Ẩn
        NovelBGMTrack(id: "bgm_mystery_1", genre: .mystery, title: "Bí Mật Trên Gác Mái", fileName: "bgm_mystery_1.m4a", durationSeconds: 66.3),
        NovelBGMTrack(id: "bgm_mystery_2", genre: .mystery, title: "Sự Thật Bị Chôn Giấu", fileName: "bgm_mystery_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_mystery_3", genre: .mystery, title: "Ánh Sáng Kỳ Bí", fileName: "bgm_mystery_3.m4a", durationSeconds: 68.0),

        // 8. Kinh dị
        NovelBGMTrack(id: "bgm_horror_1", genre: .horror, title: "Hành Lang Tối Đen", fileName: "bgm_horror_1.m4a", durationSeconds: 46.9),
        NovelBGMTrack(id: "bgm_horror_2", genre: .horror, title: "Tiếng Bước Chân Nửa Đêm", fileName: "bgm_horror_2.m4a", durationSeconds: 55.0),
        NovelBGMTrack(id: "bgm_horror_3", genre: .horror, title: "Rùng Rợn Kinh Hoàng", fileName: "bgm_horror_3.m4a", durationSeconds: 68.0),

        // 9. Sâu lắng
        NovelBGMTrack(id: "bgm_deep_1", genre: .deep, title: "Trầm Lắng Nội Tâm", fileName: "bgm_deep_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_deep_2", genre: .deep, title: "Dòng Sông Tĩnh Lặng", fileName: "bgm_deep_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_deep_3", genre: .deep, title: "Bình Yên Sâu Thẳm", fileName: "bgm_deep_3.m4a", durationSeconds: 68.0),

        // 10. Nhẹ nhàng
        NovelBGMTrack(id: "bgm_gentle_1", genre: .gentle, title: "Giai Điệu Kalimba Êm Dịu", fileName: "bgm_gentle_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_gentle_2", genre: .gentle, title: "Thư Giãn Đọc Sách", fileName: "bgm_gentle_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_gentle_3", genre: .gentle, title: "Bản Ballad Nhẹ Nhàng", fileName: "bgm_gentle_3.m4a", durationSeconds: 68.0),

        // 11. Tươi sáng
        NovelBGMTrack(id: "bgm_bright_1", genre: .bright, title: "Đón Ánh Nắng Mai", fileName: "bgm_bright_1.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_bright_2", genre: .bright, title: "Ukulele Rạng Rỡ", fileName: "bgm_bright_2.m4a", durationSeconds: 68.0),
        NovelBGMTrack(id: "bgm_bright_3", genre: .bright, title: "Nắng Sớm Phố Đông", fileName: "bgm_bright_3.m4a", durationSeconds: 68.0),
    ]

    static func tracks(for genre: NovelBGMGenre) -> [NovelBGMTrack] {
        tracks.filter { $0.genre == genre }
    }

    static func track(id: String) -> NovelBGMTrack? {
        tracks.first { $0.id == id }
    }
}

/// Seamless looping instrumental background music mixer for Novel TTS reading.
/// Downloads CC0-1.0 tracks on demand into Application Support cache, loops smoothly with fade-in/out,
/// auto-ducks gently under spoken TTS voices, and provides an instant offline warm ambient fallback.
@MainActor
final class NovelBackgroundMusicEngine: ObservableObject {
    static let shared = NovelBackgroundMusicEngine()

    private enum Keys {
        static let enabled = "meine.novel.bgm.enabled"
        static let genre = "meine.novel.bgm.genre"
        static let trackID = "meine.novel.bgm.trackID"
        static let volume = "meine.novel.bgm.volume"
        static let autoDuck = "meine.novel.bgm.autoDuck"
    }

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.enabled)
            if !isEnabled {
                stop(fadeDuration: 0.35)
            } else if isTTSSessionActive {
                playCurrentTrackIfEnabled(ducked: isTTSSpeaking)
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
                playCurrentTrackIfEnabled(ducked: isTTSSpeaking && !isPreviewing)
            }
        }
    }

    @Published var volume: Double {
        didSet {
            let clamped = max(0.05, min(0.75, volume))
            if abs(clamped - volume) > 0.0001 {
                volume = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Keys.volume)
            applyCurrentVolume(fadeDuration: 0.15)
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

    private var player: AVAudioPlayer?
    private var downloadTask: Task<Void, Never>?
    private var previewAutoStopTask: Task<Void, Never>?
    private var isTTSSessionActive = false
    private var isTTSSpeaking = false
    private var activeLoadedTrackID: String?
    private var activeIsFallback = false

    private init() {
        let ud = UserDefaults.standard
        self.isEnabled = ud.bool(forKey: Keys.enabled)
        let savedGenre = ud.string(forKey: Keys.genre).flatMap(NovelBGMGenre.init(rawValue:)) ?? .gentle
        self.selectedGenre = savedGenre
        let fallbackTrack = NovelBGMCatalog.tracks(for: savedGenre).first?.id ?? "bgm_gentle_1"
        let savedTrack = ud.string(forKey: Keys.trackID) ?? fallbackTrack
        self.selectedTrackID = NovelBGMCatalog.track(id: savedTrack) != nil ? savedTrack : fallbackTrack
        let savedVol = ud.object(forKey: Keys.volume) as? Double ?? 0.24
        self.volume = max(0.05, min(0.75, savedVol))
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
        return base.appendingPathComponent("MeineNovelBGM", isDirectory: true)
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
        isTTSSpeaking = true
        isPreviewing = false
        previewAutoStopTask?.cancel()
        playCurrentTrackIfEnabled(ducked: true)
    }

    func notifyTTSSpeakingChanged(_ speaking: Bool) {
        isTTSSpeaking = speaking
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
        guard let currentPlayer = player else {
            isPlaying = false
            return
        }
        if fadeDuration > 0.05 && currentPlayer.isPlaying {
            currentPlayer.setVolume(0, fadeDuration: fadeDuration)
            let pToStop = currentPlayer
            player = nil
            activeLoadedTrackID = nil
            isPlaying = false
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(fadeDuration * 1_000_000_000))
                pToStop.stop()
            }
        } else {
            currentPlayer.stop()
            player = nil
            activeLoadedTrackID = nil
            isPlaying = false
        }
    }

    func clearCache() {
        stop(fadeDuration: 0)
        try? FileManager.default.removeItem(at: Self.cacheDirectoryURL)
        cachedTrackIDs = []
    }

    private func effectiveTargetVolume(ducked: Bool) -> Float {
        let base = Float(max(0.05, min(0.75, volume)))
        if ducked && autoDuckUnderSpeech {
            return max(0.03, base * 0.62)
        }
        return base
    }

    private func applyCurrentVolume(fadeDuration: TimeInterval) {
        guard let player else { return }
        let target = effectiveTargetVolume(ducked: isTTSSpeaking && !isPreviewing)
        player.setVolume(target, fadeDuration: fadeDuration)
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
        if activeLoadedTrackID == track.id, !activeIsFallback, let existing = player {
            if !existing.isPlaying {
                existing.volume = 0
                existing.play()
            }
            existing.setVolume(effectiveTargetVolume(ducked: ducked), fadeDuration: 0.4)
            isPlaying = true
            return
        }

        if Self.isTrackCachedOnDisk(track) {
            playLocalFile(Self.cachedFileURL(for: track), trackID: track.id, isFallback: false, ducked: ducked)
            return
        }

        // Immediate gentle offline ambient pad while downloading (~820 KB) so playback starts without silence.
        if let padData = Self.makeWarmAmbientPadWAV(chordHz: track.genre.fallbackChordHz) {
            playAudioData(padData, trackID: track.id, isFallback: true, ducked: ducked)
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
                self.playLocalFile(localURL, trackID: track.id, isFallback: false, ducked: self.isTTSSpeaking && !self.isPreviewing)
            } catch {
                guard !Task.isCancelled else { return }
                self.downloadingTrackID = nil
                self.lastError = "Đang dùng nhạc nền ngoại tuyến"
            }
        }
    }

    private func playLocalFile(_ url: URL, trackID: String, isFallback: Bool, ducked: Bool) {
        do {
            let newPlayer = try AVAudioPlayer(contentsOf: url)
            swapPlayer(newPlayer, trackID: trackID, isFallback: isFallback, ducked: ducked)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func playAudioData(_ data: Data, trackID: String, isFallback: Bool, ducked: Bool) {
        do {
            let newPlayer = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            swapPlayer(newPlayer, trackID: trackID, isFallback: isFallback, ducked: ducked)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func swapPlayer(_ newPlayer: AVAudioPlayer, trackID: String, isFallback: Bool, ducked: Bool) {
        let oldPlayer = player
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
        player = newPlayer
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

    /// Generates a seamless 8-second stereo warm harmonic pad loop (22.05 kHz PCM-16 WAV) for instant offline playback.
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

        // Lock every tone to integer cycles over 8s for click-free loop boundaries.
        let quantized = chordHz.map { hz -> Double in
            max(1.0, (hz * durationSec).rounded()) / durationSec
        }
        let invCount = 1.0 / Double(quantized.count)
        let twoPi = 2.0 * Double.pi

        for i in 0..<frameCount {
            let t = Double(i) / Double(sr)
            let breathL = 0.78 + 0.22 * sin(twoPi * 0.125 * t)
            let breathR = 0.78 + 0.22 * cos(twoPi * 0.125 * t)
            var sumL = 0.0
            var sumR = 0.0
            for (idx, f) in quantized.enumerated() {
                let phase = twoPi * f * t
                let detune = twoPi * (f + (idx.isMultiple(of: 2) ? 0.125 : -0.125)) * t
                let tone = sin(phase) * 0.72 + sin(phase * 2.0) * 0.18 + sin(phase * 0.5) * 0.10
                let toneR = sin(detune) * 0.72 + sin(detune * 2.0) * 0.18 + sin(detune * 0.5) * 0.10
                sumL += tone
                sumR += toneR
            }
            let sampleL = max(-0.9, min(0.9, sumL * invCount * breathL * 0.22))
            let sampleR = max(-0.9, min(0.9, sumR * invCount * breathR * 0.22))
            appendLE(Int16(sampleL * 32_767.0))
            appendLE(Int16(sampleR * 32_767.0))
        }
        return wav
    }
}
