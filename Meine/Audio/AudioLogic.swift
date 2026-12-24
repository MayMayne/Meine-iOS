import AVFoundation
import Compression
import CryptoKit
import Foundation
import SwiftUI

enum LyricAgentRole: String, Codable, Hashable, Equatable, Sendable {
    case primary
    case secondary
    case chorus
}

struct LyricLine: Identifiable, Hashable, Sendable {
    var id: Int
    var time: Double
    var endTime: Double?
    var text: String
    var words: [LyricWord]
    var translation: String?
    var agent: String?
    var agentRole: LyricAgentRole
    var backgroundLines: [LyricLine]

    init(
        id: Int,
        time: Double,
        endTime: Double?,
        text: String,
        words: [LyricWord],
        translation: String? = nil,
        agent: String? = nil,
        agentRole: LyricAgentRole = .primary,
        backgroundLines: [LyricLine] = []
    ) {
        self.id = id
        self.time = time
        self.endTime = endTime
        self.text = text
        self.words = words
        self.translation = translation
        self.agent = agent
        self.agentRole = agentRole
        self.backgroundLines = backgroundLines
    }
}

struct LyricWord: Hashable, Sendable {
    var time: Double
    var endTime: Double?
    var text: String
    var trailingSpace: Bool

    init(time: Double, endTime: Double?, text: String, trailingSpace: Bool = false) {
        self.time = time
        self.endTime = endTime
        self.text = text
        self.trailingSpace = trailingSpace
    }

    var displaySegment: String { trailingSpace ? (text + " ") : text }
}

enum LyricSyncMode: String, Codable, Equatable, Sendable {
    case unsynced
    case lineSynced
    case wordSynced

    var label: String {
        switch self {
        case .unsynced: return "Lời tĩnh"
        case .lineSynced: return "Theo câu"
        case .wordSynced: return "Từng chữ"
        }
    }
}

enum LyricFormat: String, Codable, Equatable, Sendable {
    case lrc, elrc, yrc, krc, qrc, ttml, srt, ass, plain

    var badge: String {
        switch self {
        case .lrc: return "LRC"
        case .elrc: return "ELRC"
        case .yrc: return "YRC"
        case .krc: return "KRC"
        case .qrc: return "QRC"
        case .ttml: return "TTML"
        case .srt: return "SRT"
        case .ass: return "ASS"
        case .plain: return "TEXT"
        }
    }

    func precisionBadge(syncMode: LyricSyncMode) -> String {
        if self == .plain || syncMode == .unsynced {
            return "TEXT"
        }
        switch self {
        case .ttml, .krc, .qrc, .yrc, .elrc:
            return syncMode == .wordSynced ? "\(badge) · TỪNG CHỮ" : "\(badge) · THEO CÂU"
        case .ass:
            return syncMode == .wordSynced ? "ASS · TỪNG CHỮ" : "ASS · THEO CÂU"
        case .lrc, .srt:
            return "\(badge) · THEO CÂU"
        case .plain:
            return "TEXT"
        }
    }

    var syncPriority: Int {
        switch self {
        case .ttml: return 7
        case .yrc, .qrc, .krc: return 6
        case .elrc: return 5
        case .lrc: return 4
        case .ass: return 3
        case .srt: return 2
        case .plain: return 0
        }
    }
}

enum SpatialAudioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case normal
    case eightD
    case concertHall
    case stadiumLive
    case intimateStudio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .normal: return "Bình thường"
        case .eightD: return "Âm thanh 8D"
        case .concertHall: return "Phòng hoà nhạc"
        case .stadiumLive: return "Sân vận động Live"
        case .intimateStudio: return "Phòng thu ấm"
        }
    }

    var shortLabel: String {
        switch self {
        case .normal: return "Gốc"
        case .eightD: return "8D"
        case .concertHall: return "HALL"
        case .stadiumLive: return "LIVE"
        case .intimateStudio: return "STUDIO"
        }
    }

    var symbol: String {
        switch self {
        case .normal: return "music.note"
        case .eightD: return "arrow.triangle.2.circlepath"
        case .concertHall: return "building.columns"
        case .stadiumLive: return "sportscourt"
        case .intimateStudio: return "mic.and.signal.meter"
        }
    }

    var reverbWetDryMix: Float {
        switch self {
        case .normal: return 0
        case .eightD: return 14
        case .concertHall: return 42
        case .stadiumLive: return 54
        case .intimateStudio: return 18
        }
    }
}

enum AudioSpeedPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case slowedReverb
    case slowed
    case normal
    case spedUp
    case nightcore

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slowedReverb: return "Slowed + reverb"
        case .slowed: return "Slowed"
        case .normal: return "Gốc"
        case .spedUp: return "Sped up"
        case .nightcore: return "Nightcore"
        }
    }

    /// Varispeed playback rate (shifts both tempo and pitch naturally like vinyl/tape).
    var varispeedRate: Float {
        switch self {
        case .slowedReverb: return 0.85
        case .slowed: return 0.85
        case .normal: return 1.0
        case .spedUp: return 1.18
        case .nightcore: return 1.28
        }
    }

    var extraReverbWetDry: Float {
        self == .slowedReverb ? 36 : 0
    }

    var requiresLocalEngineDSP: Bool {
        self == .slowedReverb
    }
}

enum AudioVibeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case lofi
    case remix
    case drill
    case bassBoosted
    case vinahouse
    case phonk
    case vocalStudio
    case cinemaDolby
    case vintageRadio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Nguyên bản"
        case .lofi: return "Lo-Fi Chill"
        case .remix: return "Remix Club"
        case .drill: return "Drill 808"
        case .bassBoosted: return "Bass Đậm"
        case .vinahouse: return "Vinahouse"
        case .phonk: return "Phonk Drift"
        case .vocalStudio: return "Vocal Sáng"
        case .cinemaDolby: return "Dolby Rạp"
        case .vintageRadio: return "Radio Cổ"
        }
    }

    var shortLabel: String {
        switch self {
        case .none: return "Gốc"
        case .lofi: return "LO-FI"
        case .remix: return "REMIX"
        case .drill: return "DRILL"
        case .bassBoosted: return "BASS+"
        case .vinahouse: return "VINA"
        case .phonk: return "PHONK"
        case .vocalStudio: return "VOCAL"
        case .cinemaDolby: return "DOLBY"
        case .vintageRadio: return "RADIO"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "Âm thanh trung thực nguyên bản"
        case .lofi: return "Ấm áp kiểu băng từ analog · lọc cao dịu mượt 5.8kHz"
        case .remix: return "Sub-bass gọn chắc · không gian stereo rộng · treble sáng"
        case .drill: return "808 siêu trầm sâu · gọt 290Hz gọn tiếng · hi-hat sắc nét"
        case .bassBoosted: return "Nâng dải trầm 96Hz chắc lực không ù vỡ tiếng"
        case .vinahouse: return "Kick đánh lực 65/125Hz · tách mid thoáng · stereo club rộng"
        case .phonk: return "Bass Memphis 808 nặng · nhấn cowbell 1.6kHz · chất băng tối"
        case .vocalStudio: return "Làm nổi giọng hát 2.9kHz · giảm ù 180Hz · thoáng âm acoustic"
        case .cinemaDolby: return "Âm trường rạp chiếu siêu rộng 1.42x + vang sâu điện ảnh"
        case .vintageRadio: return "Chất âm đài FM/AM cổ điển ấm áp (260Hz – 3.6kHz)"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "waveform"
        case .lofi: return "cup.and.saucer.fill"
        case .remix: return "sparkles"
        case .drill: return "bolt.fill"
        case .bassBoosted: return "speaker.wave.3.fill"
        case .vinahouse: return "dial.high.fill"
        case .phonk: return "flame.fill"
        case .vocalStudio: return "mic.fill"
        case .cinemaDolby: return "film.fill"
        case .vintageRadio: return "radio.fill"
        }
    }
}

enum AmbientBeatLayer: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case rain
    case vinylCrackle
    case lofiBeat
    case drillBeat
    case clubBeat

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Tắt lớp nền"
        case .rain: return "Mưa Lo-Fi"
        case .vinylCrackle: return "Đĩa than Vinyl"
        case .lofiBeat: return "Trống Lo-Fi 82 BPM"
        case .drillBeat: return "Trống Drill 140 BPM"
        case .clubBeat: return "Trống Club 124 BPM"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "speaker.slash"
        case .rain: return "cloud.rain.fill"
        case .vinylCrackle: return "opticaldisc"
        case .lofiBeat: return "metronome"
        case .drillBeat: return "bolt.circle.fill"
        case .clubBeat: return "music.quarternote.3"
        }
    }
}

enum SpokenWordDSPPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case off
    case voiceClarity
    case warmNight
    case radioBroadcast
    case asmrWhisper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Nguyên bản"
        case .voiceClarity: return "Giọng đọc rõ nét"
        case .warmNight: return "Đêm khuya ấm"
        case .radioBroadcast: return "Phát thanh Studio"
        case .asmrWhisper: return "ASMR · Thì thầm"
        }
    }

    var shortLabel: String {
        switch self {
        case .off: return "Gốc"
        case .voiceClarity: return "Rõ giọng"
        case .warmNight: return "Đêm ấm"
        case .radioBroadcast: return "Studio"
        case .asmrWhisper: return "ASMR"
        }
    }

    var subtitle: String {
        switch self {
        case .off: return "Âm thanh gốc"
        case .voiceClarity: return "Lọc ù trầm 95Hz · nâng độ rõ lời nói 2.6kHz"
        case .warmNight: return "Ấm dịu, nghe ban đêm"
        case .radioBroadcast: return "Đầm dày kiểu FM"
        case .asmrWhisper: return "Mở rộng không gian binaural · giữ trọn chi tiết nhỏ"
        }
    }

    var symbol: String {
        switch self {
        case .off: return "waveform"
        case .voiceClarity: return "person.wave.2.fill"
        case .warmNight: return "moon.stars.fill"
        case .radioBroadcast: return "dot.radiowaves.left.and.right"
        case .asmrWhisper: return "ear.fill"
        }
    }
}

struct SpokenAudioChapter: Identifiable, Equatable, Sendable {
    var id: Int
    var title: String
    var startSeconds: Double
    var endSeconds: Double
}

struct SpokenAudioBookmark: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var seconds: Double
    var note: String
    var createdAt: Date
}

enum SpokenAudioBookmarkStore {
    private static let storageKeyPrefix = "meine.spoken.bookmarks.v1."

    static func load(for mediaKey: String) -> [SpokenAudioBookmark] {
        guard !mediaKey.isEmpty,
              let data = UserDefaults.standard.data(forKey: storageKeyPrefix + mediaKey),
              let list = try? JSONDecoder().decode([SpokenAudioBookmark].self, from: data) else {
            return []
        }
        return list.sorted { $0.seconds < $1.seconds }
    }

    @discardableResult
    static func add(seconds: Double, note: String, for mediaKey: String) -> [SpokenAudioBookmark] {
        var list = load(for: mediaKey)
        let safeSec = max(0, seconds)
        if let dupIdx = list.firstIndex(where: { abs($0.seconds - safeSec) < 2.0 }) {
            list[dupIdx].note = note
            list[dupIdx].seconds = safeSec
        } else {
            list.append(SpokenAudioBookmark(
                id: UUID().uuidString,
                seconds: safeSec,
                note: note,
                createdAt: Date()
            ))
            if list.count > 24 {
                list.sort { $0.createdAt < $1.createdAt }
                list.removeFirst(list.count - 24)
            }
        }
        list.sort { $0.seconds < $1.seconds }
        save(list, for: mediaKey)
        return list
    }

    @discardableResult
    static func remove(id: String, for mediaKey: String) -> [SpokenAudioBookmark] {
        var list = load(for: mediaKey)
        list.removeAll { $0.id == id }
        save(list, for: mediaKey)
        return list
    }

    private static func save(_ list: [SpokenAudioBookmark], for mediaKey: String) {
        guard !mediaKey.isEmpty else { return }
        if list.isEmpty {
            UserDefaults.standard.removeObject(forKey: storageKeyPrefix + mediaKey)
        } else if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKeyPrefix + mediaKey)
        }
    }
}

enum AudioPlayerTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleMusic
    case vinyl
    case cdCrystal
    case airpods
    case musicPlayer
    case cassette
    case hifiSpeaker
    case spotify
    case lmp
    case everPlay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appleMusic: return "Cơ bản · Bìa Album"
        case .vinyl: return "Đĩa 1 · Đĩa Than"
        case .cdCrystal: return "Đĩa 2 · CD Pha Lê"
        case .airpods: return "AirPods Spatial"
        case .musicPlayer: return "Máy Phát Nhạc DAP"
        case .cassette: return "Băng Cassette"
        case .hifiSpeaker: return "Loa Hi-Fi Studio"
        case .spotify: return "Thẻ Lời Nổi"
        case .lmp: return "LMP Audiophile"
        case .everPlay: return "EverPlay Studio"
        }
    }

    var shortName: String {
        switch self {
        case .appleMusic: return "Bìa"
        case .vinyl: return "Đĩa 1"
        case .cdCrystal: return "Đĩa 2"
        case .airpods: return "AirPods"
        case .musicPlayer: return "Máy nhạc"
        case .cassette: return "Cassette"
        case .hifiSpeaker: return "Loa"
        case .spotify: return "Thẻ lời"
        case .lmp: return "LMP"
        case .everPlay: return "Studio"
        }
    }

    var subtitle: String {
        switch self {
        case .appleMusic: return "Bìa album tối giản, gọn gàng, co giãn mượt chuẩn iOS"
        case .vinyl: return "Đĩa than cổ điển xoay 120Hz kèm tay cần kim vật lý"
        case .cdCrystal: return "Đĩa CD/MiniDisc trong suốt ánh cầu vồng xoay mượt 120Hz"
        case .airpods: return "Hộp AirPods mở nắp động + sóng âm Spatial nhảy theo nhạc"
        case .musicPlayer: return "Máy nghe nhạc iPod / DAP kim loại kèm vòng xoay bấm thật"
        case .cassette: return "Băng từ Walkman 2 cuộn quay đồng bộ theo tiến độ bài hát"
        case .hifiSpeaker: return "Loa kiểm âm phòng thu có màng bass rung thật theo nhịp"
        case .spotify: return "Ảnh bìa kèm thẻ lời đồng bộ nổi ngay trên màn hình"
        case .lmp: return "Tối giản Audiophile · nhãn chuẩn âm thanh & câu hát hiện tại"
        case .everPlay: return "Cột sóng nhạc 16 dải thời gian thực & nút bật nhanh FX"
        }
    }

    var symbol: String {
        switch self {
        case .appleMusic: return "square.stack.fill"
        case .vinyl: return "opticaldisc.fill"
        case .cdCrystal: return "opticaldisc"
        case .airpods: return "airpodspro"
        case .musicPlayer: return "ipod"
        case .cassette: return "recordingtape"
        case .hifiSpeaker: return "hifispeaker.fill"
        case .spotify: return "text.quote"
        case .lmp: return "waveform.circle.fill"
        case .everPlay: return "slider.horizontal.below.square.filled.and.square"
        }
    }
}

struct AudioDiagnosticEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let category: String
    let message: String
}

enum AudioBackdropMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case blurredArtwork
    case bokehOrbs
    case nebulaMist
    case prismWave
    case auroraHalo
    case hollowGradient
    case fluidMesh
    case metallicSilk
    case solidHSB

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        if raw == "matrixRain" {
            self = .bokehOrbs
        } else if raw == "personalPhoto" {
            self = .blurredArtwork
        } else {
            self = AudioBackdropMode(rawValue: raw) ?? .blurredArtwork
        }
    }

    var symbol: String {
        switch self {
        case .blurredArtwork: return "photo.artframe"
        case .bokehOrbs: return "sparkle"
        case .nebulaMist: return "cloud.moon.fill"
        case .prismWave: return "waveform.path.ecg"
        case .auroraHalo: return "moon.stars.fill"
        case .hollowGradient: return "circle.dashed"
        case .fluidMesh: return "water.waves"
        case .metallicSilk: return "sparkles"
        case .solidHSB: return "paintpalette"
        }
    }

    var title: String {
        switch self {
        case .blurredArtwork: return "Bìa mờ"
        case .bokehOrbs: return "Đèn Bokeh"
        case .nebulaMist: return "Tinh Vân"
        case .prismWave: return "Sóng Kính"
        case .auroraHalo: return "Cực Quang"
        case .hollowGradient: return "Hollow"
        case .fluidMesh: return "Sóng màu"
        case .metallicSilk: return "Ánh Kim"
        case .solidHSB: return "Màu HSB"
        }
    }

    var usesPaletteTint: Bool {
        switch self {
        case .bokehOrbs, .nebulaMist, .prismWave, .auroraHalo, .hollowGradient:
            return true
        default:
            return false
        }
    }
}

enum LyricDisplayStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case standard
    case fullScreenFlow
    case appleVocalStage
    case karaokeNeonBounce
    case enhancedWordCascade
    case editorialCinemaWave
    case karaokeSweep
    case waveRipple
    case typewriterGlow
    case cometSweep
    case kineticFlip
    case liquidPulse
    case centerSpotlight
    case editorialWave
    case bilingualFocus

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = LyricDisplayStyle(rawValue: raw) ?? .standard
    }

    /// Styles shown in the effect picker strip (full-screen is an independent toggle that preserves ANY chosen effect!).
    static var effectStyles: [LyricDisplayStyle] {
        allCases.filter { $0 != .fullScreenFlow }
    }

    var isCenteredStyle: Bool {
        switch self {
        case .karaokeNeonBounce, .karaokeSweep, .waveRipple, .typewriterGlow, .cometSweep, .kineticFlip, .liquidPulse, .centerSpotlight:
            return true
        case .appleVocalStage, .enhancedWordCascade, .editorialCinemaWave, .standard, .fullScreenFlow, .editorialWave, .bilingualFocus:
            return false
        }
    }

    var title: String {
        switch self {
        case .standard: return "Cổ điển"
        case .fullScreenFlow: return "Toàn màn hình"
        case .appleVocalStage: return "Apple Vocal Stage"
        case .karaokeNeonBounce: return "Karaoke Neon Bounce"
        case .enhancedWordCascade: return "Word Cascade"
        case .editorialCinemaWave: return "Cinema Line Wave"
        case .karaokeSweep: return "Karaoke Quét"
        case .waveRipple: return "Sóng chữ"
        case .typewriterGlow: return "Đánh máy Neon"
        case .cometSweep: return "Sao băng"
        case .kineticFlip: return "Lật 3D"
        case .liquidPulse: return "Nhịp tim"
        case .centerSpotlight: return "Sân khấu"
        case .editorialWave: return "Tạp chí"
        case .bilingualFocus: return "Song ngữ"
        }
    }

    var symbol: String {
        switch self {
        case .standard: return "text.alignleft"
        case .fullScreenFlow: return "arrow.up.left.and.arrow.down.right"
        case .appleVocalStage: return "wand.and.rays"
        case .karaokeNeonBounce: return "wand.and.stars"
        case .enhancedWordCascade: return "text.word.spacing"
        case .editorialCinemaWave: return "waveform"
        case .karaokeSweep: return "sparkles.tv"
        case .waveRipple: return "waveform.path"
        case .typewriterGlow: return "character.cursor.ibeam"
        case .cometSweep: return "sparkle"
        case .kineticFlip: return "rectangle.portrait.rotate"
        case .liquidPulse: return "heart.fill"
        case .centerSpotlight: return "sun.max.fill"
        case .editorialWave: return "text.book.closed"
        case .bilingualFocus: return "character.book.closed"
        }
    }

    var detailDescription: String {
        switch self {
        case .standard:
            return "Spotify · Cổ điển: cuộn lời căn trái rõ nét, câu sắp hát sáng nhẹ, không nhòe hay quét giả."
        case .fullScreenFlow:
            return "Toàn màn hình: giữ nguyên hiệu ứng lời bạn chọn trên toàn màn hình không vướng thanh công cụ."
        case .appleVocalStage:
            return "Apple Music Sing (TTML từng chữ): quét ánh sáng mềm từng âm tiết, nâng nhẹ câu đang hát, song ca trái/phải và bè x-bg tinh tế."
        case .karaokeNeonBounce:
            return "QQ / NetEase / KuGou (KRC·QRC·YRC): quét hai tông màu từng âm tiết, nảy đàn hồi nhẹ và ngân rung tinh tế cho nốt kéo dài."
        case .enhancedWordCascade:
            return "Musixmatch · ELRC: từng từ sáng nổi sắc nét theo nhịp kèm thanh tiến độ mảnh mượt mà."
        case .editorialCinemaWave:
            return "Spotify / Apple Music (theo câu): xuất hiện êm ái không khung viền, chữ sắc nét, chiều sâu quang học dịu mắt cho LRC/TTML theo câu."
        case .karaokeSweep:
            return "Karaoke KTV: quét sáng mượt từng dòng từ trái sang phải (tự nối tuần tự khi xuống dòng, không cắt khối)."
        case .waveRipple:
            return "Sóng chữ: từng từ nhấp nhô nhẹ theo sóng sin mượt mà đồng bộ theo nhịp câu hát."
        case .typewriterGlow:
            return "Đánh máy MV: chữ câu đang hát hiện dần từng ký tự kèm con trỏ mảnh sắc nét."
        case .cometSweep:
            return "Sao băng: tia sáng lướt mượt qua từng từ đang hát để lại vệt nhấn ánh kim."
        case .kineticFlip:
            return "Lật 3D: các câu lời chuyển nghiêng 3D tinh tế rồi hạ phẳng sắc nét khi đến lượt hát."
        case .liquidPulse:
            return "Nhịp tim: câu hát tỏa sáng nhẹ theo nhịp điệu cùng dải sóng âm tối giản bên dưới."
        case .centerSpotlight:
            return "Sân khấu MV: tập trung câu đang hát giữa màn hình, câu kế tiếp hiện rõ để dễ hát theo."
        case .editorialWave:
            return "Tạp chí Serif: phông chữ có chân thanh lịch kèm vạch nhấn mảnh dọc bên trái."
        case .bilingualFocus:
            return "Song ngữ: tách rõ lời gốc và bản dịch (LRC song ngữ hoặc AI dịch) trên nền kính mờ nhẹ."
        }
    }

    var formatSuitabilityBadge: String {
        switch self {
        case .appleVocalStage:
            return "Apple · TTML"
        case .karaokeNeonBounce:
            return "QQ/NetEase · KRC·QRC·YRC"
        case .enhancedWordCascade:
            return "Musixmatch · ELRC"
        case .editorialCinemaWave:
            return "Spotify/Apple · Theo câu"
        case .karaokeSweep, .waveRipple, .liquidPulse, .cometSweep:
            return "Karaoke · Từng chữ"
        case .standard, .centerSpotlight, .editorialWave, .kineticFlip, .typewriterGlow:
            return "MV · Theo câu"
        case .bilingualFocus, .fullScreenFlow:
            return "Đa năng"
        }
    }

    static func signatureStyle(for format: LyricFormat, syncMode: LyricSyncMode) -> LyricDisplayStyle {
        switch syncMode {
        case .unsynced:
            return .standard
        case .wordSynced:
            switch format {
            case .ttml:
                return .appleVocalStage
            case .krc, .qrc, .yrc:
                return .karaokeNeonBounce
            case .elrc:
                return .enhancedWordCascade
            case .ass, .lrc:
                return .karaokeSweep
            default:
                return .appleVocalStage
            }
        case .lineSynced:
            switch format {
            case .ttml, .lrc, .elrc, .srt, .ass:
                return .editorialCinemaWave
            case .krc, .qrc, .yrc:
                return .centerSpotlight
            case .plain:
                return .standard
            }
        }
    }

    static func recommendedStyles(for format: LyricFormat, syncMode: LyricSyncMode) -> [LyricDisplayStyle] {
        let sig = signatureStyle(for: format, syncMode: syncMode)
        let candidates: [LyricDisplayStyle]
        if syncMode == .unsynced || format == .plain {
            candidates = [.standard, .editorialWave, .bilingualFocus]
        } else {
            switch format {
            case .ttml:
                candidates = syncMode == .wordSynced
                    ? [.appleVocalStage, .karaokeSweep, .waveRipple, .cometSweep, .bilingualFocus, .standard]
                    : [.editorialCinemaWave, .standard, .centerSpotlight, .editorialWave, .bilingualFocus, .karaokeSweep]
            case .krc, .qrc, .yrc:
                candidates = syncMode == .wordSynced
                    ? [.karaokeNeonBounce, .karaokeSweep, .appleVocalStage, .waveRipple, .cometSweep, .liquidPulse]
                    : [.centerSpotlight, .editorialCinemaWave, .standard, .karaokeSweep, .editorialWave]
            case .elrc:
                candidates = syncMode == .wordSynced
                    ? [.enhancedWordCascade, .appleVocalStage, .karaokeSweep, .cometSweep, .waveRipple, .typewriterGlow]
                    : [.editorialCinemaWave, .standard, .centerSpotlight, .typewriterGlow, .editorialWave]
            case .lrc, .srt, .ass:
                candidates = syncMode == .wordSynced
                    ? [.karaokeSweep, .appleVocalStage, .karaokeNeonBounce, .waveRipple, .cometSweep]
                    : [.editorialCinemaWave, .standard, .centerSpotlight, .editorialWave, .bilingualFocus, .karaokeSweep, .typewriterGlow]
            case .plain:
                candidates = [.standard, .editorialWave, .bilingualFocus]
            }
        }
        var out: [LyricDisplayStyle] = [sig]
        for style in candidates where !out.contains(style) {
            out.append(style)
        }
        return out
    }

    static func defaultStyle(for format: LyricFormat, syncMode: LyricSyncMode) -> LyricDisplayStyle {
        signatureStyle(for: format, syncMode: syncMode)
    }
}

extension LyricTextAlignment {
    var swiftUIAlignment: HorizontalAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var textAlignment: TextAlignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    var frameAlignment: Alignment {
        switch self {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }
}

enum LyricChibiMascot: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case gwen
    case shin
    case kurage
    case doraemon
    case mochi
    case usagi

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = (try? c.decode(String.self)) ?? "none"
        self = LyricChibiMascot(rawValue: raw) ?? .none
    }

    var title: String {
        switch self {
        case .none: return "Tắt"
        case .gwen: return "Gwen"
        case .shin: return "Shin"
        case .kurage: return "Sứa Chibi"
        case .doraemon: return "Doraemon"
        case .mochi: return "Mochi"
        case .usagi: return "Usagi"
        }
    }

    var assetName: String? {
        switch self {
        case .none: return nil
        case .gwen: return "ChibiGwen"
        case .shin: return "ChibiShin"
        case .kurage: return "ChibiKurage"
        case .doraemon: return "ChibiDoraemon"
        case .mochi: return "ChibiMochi"
        case .usagi: return "ChibiUsagi"
        }
    }

    var accentHex: String {
        switch self {
        case .none: return "#94A3B8"
        case .gwen: return "#38BDF8"
        case .shin: return "#EF4444"
        case .kurage: return "#818CF8"
        case .doraemon: return "#0EA5E9"
        case .mochi: return "#FB7185"
        case .usagi: return "#F472B6"
        }
    }

    var subtitle: String {
        switch self {
        case .none: return "Ẩn nhân vật"
        case .gwen: return "Kéo ánh sáng nhún nhảy"
        case .shin: return "Lắc lư tinh nghịch"
        case .kurage: return "Cô bé sứa dễ thương"
        case .doraemon: return "Mèo máy vui nhộn"
        case .mochi: return "Mèo Mochi nghe nhạc"
        case .usagi: return "Thỏ trắng nhảy nhót"
        }
    }
}

struct LyricEffectRGB: Equatable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    /// Relative luminance (WCAG 2.1).
    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    static func parse(hex: String) -> LyricEffectRGB? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let val = UInt64(cleaned, radix: 16) else { return nil }
        return LyricEffectRGB(
            r: Double((val >> 16) & 0xFF) / 255.0,
            g: Double((val >> 8) & 0xFF) / 255.0,
            b: Double(val & 0xFF) / 255.0
        )
    }

    var hexString: String {
        let ri = Int(round(min(max(r, 0), 1) * 255))
        let gi = Int(round(min(max(g, 0), 1) * 255))
        let bi = Int(round(min(max(b, 0), 1) * 255))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    /// Deepens overly pale colors when rendered over bright paper/light backdrops to preserve >= 4.5:1 legibility.
    func adaptedForLightBackdrop() -> LyricEffectRGB {
        let lum = relativeLuminance
        guard lum > 0.36 else { return self }
        // Pure neutral white / near-white becomes crisp charcoal ink on light surfaces
        let spread = max(r, g, b) - min(r, g, b)
        if spread < 0.08 && lum > 0.72 {
            return LyricEffectRGB(r: 0.11, g: 0.12, b: 0.15)
        }
        // Darken hue-preservingly until luminance is comfortably readable on light paper (~0.18–0.24)
        let factor = max(0.32, min(0.62, sqrt(0.18 / max(lum, 0.001))))
        return LyricEffectRGB(
            r: min(max(r * factor, 0), 1),
            g: min(max(g * factor, 0), 1),
            b: min(max(b * factor, 0), 1)
        )
    }
}

enum LyricEffectColorMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case artworkAuto
    case matchTheme
    case pureWhite
    case iceBlue
    case warmGold
    case roseQuartz
    case emeraldMint
    case softLavender
    case coralSunset
    case custom

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        self = LyricEffectColorMode(rawValue: raw) ?? .artworkAuto
    }

    var title: String {
        switch self {
        case .artworkAuto: return "Tự động"
        case .matchTheme: return "Chủ đề"
        case .pureWhite: return "Trắng"
        case .iceBlue: return "Xanh băng"
        case .warmGold: return "Vàng ấm"
        case .roseQuartz: return "Hồng phấn"
        case .emeraldMint: return "Ngọc bích"
        case .softLavender: return "Oải hương"
        case .coralSunset: return "Hoàng hôn"
        case .custom: return "Tùy chọn"
        }
    }

    /// Fixed swatch hex for curated presets (nil for dynamic `.artworkAuto`, `.matchTheme`, `.custom`).
    var swatchHex: String? {
        switch self {
        case .pureWhite: return "#FFFFFF"
        case .iceBlue: return "#7DD3FC"
        case .warmGold: return "#FCD34D"
        case .roseQuartz: return "#FDA4AF"
        case .emeraldMint: return "#6EE7B7"
        case .softLavender: return "#C4B5FD"
        case .coralSunset: return "#FB923C"
        case .artworkAuto, .matchTheme, .custom: return nil
        }
    }

    static func normalizeHex(_ raw: String, fallback: String = "#7DD3FC") -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            .uppercased()
        if cleaned.count == 6, UInt64(cleaned, radix: 16) != nil {
            return "#\(cleaned)"
        }
        return fallback
    }

    static func resolveRGB(
        mode: LyricEffectColorMode,
        customHex: String,
        themeAccentRGB: LyricEffectRGB,
        artworkRGB: LyricEffectRGB?,
        isLightBackdrop: Bool
    ) -> LyricEffectRGB {
        let base: LyricEffectRGB
        switch mode {
        case .artworkAuto:
            base = artworkRGB ?? themeAccentRGB
        case .matchTheme:
            base = themeAccentRGB
        case .custom:
            base = LyricEffectRGB.parse(hex: customHex) ?? LyricEffectRGB(r: 0.49, g: 0.83, b: 0.99)
        default:
            base = mode.swatchHex.flatMap(LyricEffectRGB.parse(hex:)) ?? themeAccentRGB
        }
        return isLightBackdrop ? base.adaptedForLightBackdrop() : base
    }
}

enum AudioEffectPalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case albumAuto
    case matrixEmerald
    case cyberViolet
    case champagneGold
    case iceCyan
    case rosePlasma

    var id: String { rawValue }

    var title: String {
        switch self {
        case .albumAuto: return "Theo bìa nhạc"
        case .matrixEmerald: return "Ngọc Lục Bảo"
        case .cyberViolet: return "Tím Hollow"
        case .champagneGold: return "Vàng Ánh Kim"
        case .iceCyan: return "Băng Lam"
        case .rosePlasma: return "Hồng Plasma"
        }
    }

    var primaryHex: String {
        switch self {
        case .albumAuto: return "#22D3EE"
        case .matrixEmerald: return "#00FF66"
        case .cyberViolet: return "#A855F7"
        case .champagneGold: return "#F5D08A"
        case .iceCyan: return "#38BDF8"
        case .rosePlasma: return "#F472B6"
        }
    }

    var secondaryHex: String {
        switch self {
        case .albumAuto: return "#6366F1"
        case .matrixEmerald: return "#10B981"
        case .cyberViolet: return "#EC4899"
        case .champagneGold: return "#D97706"
        case .iceCyan: return "#818CF8"
        case .rosePlasma: return "#C084FC"
        }
    }

    var tertiaryHex: String {
        switch self {
        case .albumAuto: return "#38BDF8"
        case .matrixEmerald: return "#A7F3D0"
        case .cyberViolet: return "#38BDF8"
        case .champagneGold: return "#FEF3C7"
        case .iceCyan: return "#E0F2FE"
        case .rosePlasma: return "#FB7185"
        }
    }
}

enum LyricTranslationLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case vi
    case en
    case ja
    case ko
    case zh

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vi: return "Tiếng Việt"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .zh: return "中文"
        }
    }

    var shortBadge: String {
        rawValue.uppercased()
    }

    var promptInstruction: String {
        switch self {
        case .vi: return "Dịch lời bài hát sang tiếng Việt tự nhiên, giàu chất thơ, ngắn gọn dễ hát và giữ đúng cảm xúc nguyên tác."
        case .en: return "Translate the song lyrics into natural, poetic, singable English preserving emotional nuance."
        case .ja: return "歌詞を自然で詩的な日本語に翻訳し、原曲の感情とリズム感を保ってください。"
        case .ko: return "가사를 자연스럽고 시적인 한국어로 번역하며 원곡의 감정을 유지하세요."
        case .zh: return "将歌词翻译成自然优美、富有诗意的中文，保留原曲情感与韵律。"
        }
    }
}

enum LyricCardAspect: String, CaseIterable, Identifiable, Sendable {
    case story9x16
    case post4x5
    case feed1x1
    case wide16x9

    var id: String { rawValue }
    var title: String {
        switch self {
        case .story9x16: return "9:16"
        case .post4x5: return "4:5"
        case .feed1x1: return "1:1"
        case .wide16x9: return "16:9"
        }
    }
    var subtitle: String {
        switch self {
        case .story9x16: return "Story / Reels"
        case .post4x5: return "Ảnh dọc IG"
        case .feed1x1: return "Vuông Feed"
        case .wide16x9: return "Ngang MV"
        }
    }
    /// Exact canonical design canvas (rendered @3x → 1080×1920, 1200×1500, 1260×1260, 1920×1080).
    var renderSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 360, height: 640)
        case .post4x5: return CGSize(width: 400, height: 500)
        case .feed1x1: return CGSize(width: 420, height: 420)
        case .wide16x9: return CGSize(width: 640, height: 360)
        }
    }
    var aspectRatio: CGFloat {
        renderSize.width / max(renderSize.height, 1)
    }
    /// Returns the exact proportional scale factor to fit `renderSize` inside a preview box with zero aspect distortion.
    func previewScale(fitting maxWidth: CGFloat, maxHeight: CGFloat) -> CGFloat {
        guard maxWidth > 0, maxHeight > 0 else { return 0.5 }
        let sx = maxWidth / renderSize.width
        let sy = maxHeight / renderSize.height
        return min(sx, sy, 1.0)
    }
}

enum LyricShareTemplate: String, CaseIterable, Identifiable, Sendable {
    case glassLyrics
    case vinylSleeve
    case polaroidFilm
    case editorialPoster
    case neonLyricsVideo
    case minimalistCard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .glassLyrics: return "Kính mờ"
        case .vinylSleeve: return "Đĩa than"
        case .polaroidFilm: return "Polaroid"
        case .editorialPoster: return "Tạp chí"
        case .neonLyricsVideo: return "MV Neon"
        case .minimalistCard: return "Tối giản"
        }
    }

    var symbol: String {
        switch self {
        case .glassLyrics: return "rectangle.on.rectangle"
        case .vinylSleeve: return "opticaldisc.fill"
        case .polaroidFilm: return "photo.artframe"
        case .editorialPoster: return "text.quote"
        case .neonLyricsVideo: return "sparkles.tv"
        case .minimalistCard: return "square.text.square"
        }
    }
}

enum LyricShareBackdropSource: String, CaseIterable, Identifiable, Sendable {
    case songCover
    case songBackdrop
    case customPhoto
    case solidColor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .songCover: return "Ảnh bìa"
        case .songBackdrop: return "Ảnh nền bài"
        case .customPhoto: return "Ảnh tự chọn"
        case .solidColor: return "Nền màu"
        }
    }

    var symbol: String {
        switch self {
        case .songCover: return "square.stack.fill"
        case .songBackdrop: return "photo.on.rectangle"
        case .customPhoto: return "photo.badge.plus"
        case .solidColor: return "paintpalette.fill"
        }
    }
}

enum LyricShareColorPreset: String, CaseIterable, Identifiable, Sendable {
    case obsidianNight
    case pearlOpal
    case sunsetAmber
    case midnightBlue
    case emeraldMist
    case roseVelvet
    case warmPaper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .obsidianNight: return "Obsidian"
        case .pearlOpal: return "Ánh Kim"
        case .sunsetAmber: return "Hoàng Hôn"
        case .midnightBlue: return "Đêm Lam"
        case .emeraldMist: return "Rừng Ngọc"
        case .roseVelvet: return "Hồng Nhung"
        case .warmPaper: return "Giấy Kem"
        }
    }

    var gradientHexes: [String] {
        switch self {
        case .obsidianNight: return ["#141722", "#0B0D14", "#1C2133"]
        case .pearlOpal: return ["#EDE8FA", "#D7CEF2", "#F7F3FF"]
        case .sunsetAmber: return ["#3D1429", "#A83B4A", "#E68A50"]
        case .midnightBlue: return ["#0A192F", "#1B3B6F", "#0D1B2A"]
        case .emeraldMist: return ["#09201E", "#134E4A", "#071716"]
        case .roseVelvet: return ["#2D1224", "#7C2D57", "#1F0D19"]
        case .warmPaper: return ["#F7F1E5", "#EFE5D1", "#E7D9BE"]
        }
    }

    var isLightSurface: Bool {
        self == .pearlOpal || self == .warmPaper
    }
}

struct LyricShareLine: Hashable, Identifiable, Sendable {
    var id: Int
    var original: String
    var translation: String?

    /// Builds a clean bilingual share entry from a `LyricLine`, honoring AI translation first, parsed `line.translation` (dual-timestamp LRC/TTML) second, and embedded newline bilingual LRC third.
    static func make(from line: LyricLine, aiTranslation: String?, includeTranslation: Bool) -> LyricShareLine {
        let primary = line.text.components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? line.text
        if includeTranslation {
            if let ai = aiTranslation?.trimmingCharacters(in: .whitespacesAndNewlines), !ai.isEmpty {
                return LyricShareLine(id: line.id, original: primary, translation: ai)
            }
            if let embedded = line.translation?.trimmingCharacters(in: .whitespacesAndNewlines), !embedded.isEmpty {
                return LyricShareLine(id: line.id, original: primary, translation: embedded)
            }
            let parts = line.text
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if parts.count >= 2 {
                return LyricShareLine(id: line.id, original: parts[0], translation: parts.dropFirst().joined(separator: " "))
            }
        }
        return LyricShareLine(id: line.id, original: primary, translation: nil)
    }
}

enum AudioLandscapeTemplate: String, Codable, CaseIterable, Identifiable, Sendable {
    case splitStudio
    case lyricVideoCinema
    case standByVinyl
    case cassetteDeckHiFi
    case magazinePoster
    case minimalFocus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .splitStudio: return "Studio 2 Cột"
        case .lyricVideoCinema: return "Lyrics Video"
        case .standByVinyl: return "Đĩa StandBy"
        case .cassetteDeckHiFi: return "Băng Hi-Fi"
        case .magazinePoster: return "Poster Tạp Chí"
        case .minimalFocus: return "Tối Giản Zen"
        }
    }

    var symbol: String {
        switch self {
        case .splitStudio: return "rectangle.split.2x1"
        case .lyricVideoCinema: return "sparkles.tv"
        case .standByVinyl: return "opticaldisc.fill"
        case .cassetteDeckHiFi: return "recordingtape"
        case .magazinePoster: return "photo.artframe"
        case .minimalFocus: return "text.aligncenter"
        }
    }

    var subtitle: String {
        switch self {
        case .splitStudio: return "Bìa nhạc & trình điều khiển bên trái, lời chạy mượt bên phải"
        case .lyricVideoCinema: return "Phong cách MV Lyrics toàn màn hình ngang, hiệu ứng chữ nổi bật"
        case .standByVinyl: return "Đĩa than lớn xoay cạnh trái kiểu iOS StandBy kèm lời trực tiếp"
        case .cassetteDeckHiFi: return "Máy băng Cassette ngang cổ điển với hai cuộn băng quay & sóng âm"
        case .magazinePoster: return "Bìa album toàn chiều cao bên trái, thẻ lời song ngữ kiểu tạp chí"
        case .minimalFocus: return "Không gian tĩnh lặng tập trung tối đa vào câu hát & bản dịch"
        }
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? ""
        self = AudioLandscapeTemplate(rawValue: raw) ?? .splitStudio
    }
}

enum AudioEQPreset: String, CaseIterable, Identifiable {
    case flat
    case bassBoost
    case vocal
    case acoustic
    case night
    case electronic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .flat: return "Phẳng"
        case .bassBoost: return "Bass sâu"
        case .vocal: return "Giọng hát"
        case .acoustic: return "Acoustic"
        case .night: return "Đêm khuya"
        case .electronic: return "Điện tử"
        }
    }

    /// 10-band gains corresponding to AudioEQBands.frequencies (32Hz...16kHz).
    var gains: [Float] {
        switch self {
        case .flat:       return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .bassBoost:  return [6, 5.5, 4, 2, 0, 0, 0.5, 1, 1.5, 1]
        case .vocal:      return [-2, -1, 0, 1.5, 3, 4.5, 4, 2.5, 1, 0]
        case .acoustic:   return [2, 2.5, 1.5, 0.5, 1, 1.5, 2.5, 3, 2, 1]
        case .night:      return [-3, -2, 0, 1, 2, 2, 1, -1, -2.5, -4]
        case .electronic: return [4.5, 4, 2, 0, -1, 1, 2.5, 4, 4.5, 3.5]
        }
    }
}

enum AudioFormatSupport {
    static let extendedVLCExtensions: Set<String> = [
        "ogg", "oga", "opus", "ape", "dsf", "dff", "wma", "wv", "mpc", "tta",
        "mka", "ac3", "eac3", "dts", "amr", "awb", "spx", "ra", "mid", "midi"
    ]

    static func requiresExtendedDecoder(_ url: URL?) -> Bool {
        guard let url else { return false }
        return extendedVLCExtensions.contains(url.pathExtension.lowercased())
    }

    static func requiresExtendedDecoder(badge: String?, url: URL?) -> Bool {
        if let ext = badge?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           extendedVLCExtensions.contains(ext) {
            return true
        }
        return requiresExtendedDecoder(url)
    }

    /// Provides AVURLAsset MIME type hints so extensionless streams (e.g. Google Drive `?id=...`) start immediately without probe stalls.
    static func mimeType(forBadge badge: String?, url: URL?) -> String? {
        if let url, HLSAdCleaner.isHLSURL(url) { return nil }
        let rawBadge = (badge ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let urlExt = url?.pathExtension.lowercased() ?? ""
        if urlExt == "m3u8" || rawBadge.contains("hls") { return nil }
        let ext: String = {
            if !urlExt.isEmpty && urlExt.count <= 5 { return urlExt }
            if rawBadge.contains("flac") || rawBadge.contains("lossless") || rawBadge.contains("hi-res") { return "flac" }
            if rawBadge.contains("mp3") || rawBadge.contains("320k") || rawBadge.contains("128k") { return "mp3" }
            if rawBadge.contains("m4a") || rawBadge.contains("alac") { return "m4a" }
            if rawBadge.contains("aac") { return "aac" }
            if rawBadge.contains("wav") { return "wav" }
            if rawBadge.contains("ogg") { return "ogg" }
            if rawBadge.contains("opus") { return "opus" }
            return rawBadge
        }()
        switch ext {
        case "m4a", "m4b", "m4r", "alac", "mp4": return "audio/mp4"
        case "mp3", "mp2": return "audio/mpeg"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "aiff", "aif", "aifc": return "audio/aiff"
        case "caf": return "audio/x-caf"
        case "ogg", "oga": return "audio/ogg"
        case "opus": return "audio/opus"
        case "wma": return "audio/x-ms-wma"
        case "amr": return "audio/amr"
        default: return nil
        }
    }

    static func preferredFileExtension(forBadge badge: String?, url: URL?) -> String {
        if let b = badge?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           LocalFolderScanner.audioExts.contains(b) {
            return b
        }
        if let ext = url?.pathExtension.lowercased(), LocalFolderScanner.audioExts.contains(ext) {
            return ext
        }
        return "m4a"
    }
}

/// Fast local disk audio cache + background prefetch queue so previously played or prefetched
/// network tracks start instantaneously (0ms) through AVAudioEngine with full 10-band EQ & ReplayGain.
actor AudioStreamCache {
    static let shared = AudioStreamCache()

    private struct InFlightEntry: Sendable {
        let token: UUID
        let task: Task<URL?, Never>
    }

    private let maxBytes: Int64 = 500 * 1024 * 1024 // 500 MB rolling audio cache
    private let maxConcurrentDownloads = 2
    private static let fallbackUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15"
    private static let standardMusicQualityTags = ["hires", "super", "flac", "lossless", "high", "320k", "standard", "128k", "low"]
    private static let ephemeralAuthQueryParams: Set<String> = [
        "token", "sig", "signature", "expires", "expire", "exp", "e",
        "key", "auth", "hdnts", "policy", "timestamp", "ts", "sign"
    ]

    private var cachedDirectoryURL: URL?
    private var inFlightTasks: [String: InFlightEntry] = [:]
    private var pinnedKeys: Set<String> = []
    private var activeDownloadCount = 0
    private var downloadWaiters: [CheckedContinuation<Void, Never>] = []

    private let downloadSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    private var directoryURL: URL {
        if let cachedDirectoryURL {
            return cachedDirectoryURL
        }
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        var dir = base.appendingPathComponent("meine-audio-cache", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        cachedDirectoryURL = dir
        return dir
    }

    /// Returns true if `raw` is a virtual upstream track scheme that requires resolution before HTTP download.
    nonisolated static func isVirtualTrackScheme(_ raw: String?) -> Bool {
        guard let raw, !raw.isEmpty else { return false }
        let low = raw.lowercased()
        return MeineMusicUpstreamEngine.isTrackScheme(raw)
            || VBookUpstreamEngine.isTrackScheme(raw)
            || low.hasPrefix("vbook://")
            || low.hasPrefix("hentaipark://")
    }

    /// Strips ephemeral signed/auth query parameters from `http(s)` URLs so rotated URLs map to the same cache key.
    nonisolated static func normalizedDirectURLString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = trimmed.lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://"),
              var comps = URLComponents(string: trimmed) else {
            return trimmed
        }
        if let items = comps.queryItems, !items.isEmpty {
            let filtered = items
                .filter { !ephemeralAuthQueryParams.contains($0.name.lowercased()) }
                .sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
            comps.queryItems = filtered.isEmpty ? nil : filtered
        }
        return comps.string ?? trimmed
    }

    /// Computes the deterministic SHA-256 cache key for a track across `meine-music://`, `vbook://`, `hentaipark://`,
    /// and direct `http(s)` URLs (checking both `streamURL` and `detailURL` and stripping ephemeral auth params).
    nonisolated static func canonicalCacheKey(for item: CatalogItem, qualityTag: String? = nil) -> String {
        let streamRaw = item.streamURL ?? ""
        let detailRaw = item.detailURL ?? ""
        let streamLow = streamRaw.lowercased()
        let detailLow = detailRaw.lowercased()
        let raw: String
        if MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(item.detailURL) {
            let q = qualityTag ?? UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? "high"
            raw = "meine-music|\(item.id)|\(q)"
        } else if streamLow.hasPrefix("vbook://") || VBookUpstreamEngine.isTrackScheme(item.streamURL)
                    || detailLow.hasPrefix("vbook://") || VBookUpstreamEngine.isTrackScheme(item.detailURL) {
            let ref = (streamLow.hasPrefix("vbook://") || VBookUpstreamEngine.isTrackScheme(item.streamURL)) ? streamRaw : detailRaw
            raw = "vbook|\(item.id)|\(ref)"
        } else if streamLow.hasPrefix("hentaipark://") || detailLow.hasPrefix("hentaipark://") {
            let ref = streamLow.hasPrefix("hentaipark://") ? streamRaw : detailRaw
            raw = "hentaipark|\(item.id)|\(ref)"
        } else if streamLow.hasPrefix("http://") || streamLow.hasPrefix("https://") {
            raw = "\(item.id)|\(normalizedDirectURLString(streamRaw))"
        } else {
            raw = "\(item.id)|\(streamRaw)"
        }
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func cacheKey(for item: CatalogItem, qualityTag: String? = nil) -> String {
        Self.canonicalCacheKey(for: item, qualityTag: qualityTag)
    }

    private func fileURL(cacheKey: String, ext: String) -> URL {
        directoryURL.appendingPathComponent("\(cacheKey).\(ext)")
    }

    private func existingFile(forKey key: String, candidateExts: [String]) -> URL? {
        let fm = FileManager.default
        for ext in candidateExts {
            let candidate = fileURL(cacheKey: key, ext: ext)
            if fm.fileExists(atPath: candidate.path),
               let attrs = try? fm.attributesOfItem(atPath: candidate.path),
               let size = attrs[.size] as? Int64, size > 4096 {
                try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: candidate.path)
                return candidate
            }
        }
        return nil
    }

    /// Pins active neighbor cache keys (e.g. `i-1`, `i`, `i+1`) so `evictIfNeeded()` never deletes them mid-session.
    func pin(keys: Set<String>) {
        pinnedKeys = keys
    }

    func cachedURL(for item: CatalogItem, qualityTag: String? = nil) -> URL? {
        let remote = item.streamURL.flatMap(MediaLocator.url)
        let preferredExt = AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: remote)
        var candidateExts = [preferredExt]
        for fallbackExt in ["mp3", "m4a", "flac", "aac", "wav", "ogg", "aiff", "caf"] where !candidateExts.contains(fallbackExt) {
            candidateExts.append(fallbackExt)
        }
        let primaryKey = cacheKey(for: item, qualityTag: qualityTag)
        if let hit = existingFile(forKey: primaryKey, candidateExts: candidateExts) {
            return hit
        }
        let isMeineMusic = MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(item.detailURL)
        if isMeineMusic {
            let primaryTag = (qualityTag ?? UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? "high").lowercased()
            for altTag in Self.standardMusicQualityTags where altTag != primaryTag {
                let altKey = cacheKey(for: item, qualityTag: altTag)
                if let hit = existingFile(forKey: altKey, candidateExts: candidateExts) {
                    return hit
                }
            }
        }
        return nil
    }

    private func acquireDownloadSlot() async {
        if activeDownloadCount < maxConcurrentDownloads {
            activeDownloadCount += 1
            return
        }
        await withCheckedContinuation { cont in
            downloadWaiters.append(cont)
        }
    }

    private func finishDownload(forKey key: String, token: UUID, result: URL?) {
        if !downloadWaiters.isEmpty {
            let next = downloadWaiters.removeFirst()
            next.resume()
        } else {
            activeDownloadCount = max(0, activeDownloadCount - 1)
        }
        if inFlightTasks[key]?.token == token {
            inFlightTasks.removeValue(forKey: key)
        }
        if result != nil {
            evictIfNeeded()
        }
    }

    /// Awaits a shared detached download without cancelling it when this caller's `Task` is cancelled.
    private nonisolated static func awaitDetached(_ task: Task<URL?, Never>) async -> URL? {
        if Task.isCancelled { return nil }
        final class ResumeOnce: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<URL?, Never>?
            private var finished = false
            private var pendingValue: URL?

            func install(_ cont: CheckedContinuation<URL?, Never>) {
                lock.lock()
                if finished {
                    let val = pendingValue
                    lock.unlock()
                    cont.resume(returning: val)
                } else {
                    continuation = cont
                    lock.unlock()
                }
            }

            func resume(_ value: URL?) {
                lock.lock()
                guard !finished else {
                    lock.unlock()
                    return
                }
                finished = true
                pendingValue = value
                let cont = continuation
                continuation = nil
                lock.unlock()
                cont?.resume(returning: value)
            }
        }
        let gate = ResumeOnce()
        let observer = Task.detached(priority: .utility) {
            let value = await task.value
            gate.resume(value)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                gate.install(cont)
            }
        } onCancel: {
            observer.cancel()
            gate.resume(nil)
        }
    }

    private nonisolated static func performDownload(
        baseCandidates: [URL],
        dir: URL,
        key: String,
        sourceIDKey: String?,
        titleHint: String,
        badgeHint: String?,
        session: URLSession
    ) async -> URL? {
        let maxCacheableBytes: Int64 = 90_000_000 // 90 MB hard cap protects multi-hour .m4b/.mp3 audiobooks
        for rawCandidate in baseCandidates {
            guard !Task.isCancelled else { return nil }
            var candidate = rawCandidate
            if CloudDriveResolver.isDeferredCloudURL(candidate) {
                let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: sourceIDKey)
                guard !Task.isCancelled, deferred.errorMessage == nil else { continue }
                candidate = deferred.url
            }
            if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) {
                let driveRes = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: candidate,
                    filenameHint: titleHint,
                    badgeHint: badgeHint
                )
                guard !Task.isCancelled, driveRes.errorMessage == nil else { continue }
                candidate = driveRes.url
            }
            guard !Task.isCancelled, !HLSAdCleaner.isHLSURL(candidate) else { continue }

            // Check NVMe export again after resolving deferred URLs.
            let resolvedSnapExt = CloudMediaChunkBuffer.shared.cachedSnapshot(for: candidate)?.detectedType?.fileExtension
                ?? AudioFormatSupport.preferredFileExtension(forBadge: badgeHint, url: candidate)
            let resolvedExportDest = dir.appendingPathComponent("\(key).\(resolvedSnapExt)")
            if await CloudMediaChunkBuffer.shared.exportCompleteLocalCopy(for: candidate, to: resolvedExportDest) {
                return resolvedExportDest
            }

            let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: candidate)
            let activeSession = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : session

            // Skip HEAD preflight to avoid burning single-use signed URLs; enforce size/type limits on GET response.
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 120
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(fallbackUserAgent, forHTTPHeaderField: "User-Agent")
            }

            do {
                let (tmpURL, response) = try await activeSession.download(for: req)
                if useSignedInDrive {
                    GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
                }
                defer { try? FileManager.default.removeItem(at: tmpURL) }
                guard !Task.isCancelled else { return nil }
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    continue
                }
                if http.expectedContentLength > maxCacheableBytes {
                    return nil
                }
                let downloadedSize = Int64((try? tmpURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                if downloadedSize > maxCacheableBytes || downloadedSize == 0 {
                    return nil
                }
                let contentEncoding = http.value(forHTTPHeaderField: "Content-Encoding")?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let isIdentityEncoding = (contentEncoding == nil || contentEncoding?.isEmpty == true || contentEncoding == "identity")
                if http.expectedContentLength > 0 && isIdentityEncoding && downloadedSize < http.expectedContentLength {
                    continue
                }
                if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
                   (ct.contains("text/html") || ct.contains("mpegurl") || ct.contains("x-mpegurl")) {
                    continue
                }
                var sniffedHead = Data()
                if let handle = try? FileHandle(forReadingFrom: tmpURL) {
                    sniffedHead = (try? handle.read(upToCount: 384)) ?? Data()
                    try? handle.close()
                    if let textHead = String(data: sniffedHead.prefix(64), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       textHead.lowercased().hasPrefix("<!doctype html") || textHead.lowercased().hasPrefix("<html") || textHead.hasPrefix("#EXTM3U") {
                        continue
                    }
                }
                guard !Task.isCancelled else { return nil }
                let realExt = CloudMediaTypeSniffer.infer(
                    dataPrefix: sniffedHead,
                    serverContentType: http.value(forHTTPHeaderField: "Content-Type"),
                    contentDisposition: http.value(forHTTPHeaderField: "Content-Disposition"),
                    filenameHint: titleHint,
                    badgeHint: badgeHint,
                    upstreamURL: candidate
                )?.fileExtension ?? AudioFormatSupport.preferredFileExtension(forBadge: badgeHint, url: candidate)
                let destination = dir.appendingPathComponent("\(key).\(realExt)")
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: tmpURL, to: destination)
                return destination
            } catch {
                continue
            }
        }
        return nil
    }

    /// Downloads remote audio track in background with shared non-cancelling detached tasks (max 2 concurrent),
    /// zero-byte materialization from `CloudMediaChunkBuffer`'s NVMe extent cache, deferred/Drive confirm resolution,
    /// and magic-byte extension sniffing. Hard-skips HLS `.m3u8` playlists and unresolved virtual track schemes.
    @discardableResult
    func cacheInBackground(item: CatalogItem, sourceIDKey: String? = nil, resolvedDirectURL: URL? = nil, qualityTag: String? = nil) async -> URL? {
        // Never attempt full-file background download on unbounded live radio or multi-hour (>90 min) audiobooks.
        if item.isLiveChannel { return nil }
        if let dur = item.duration, dur > 5_400 { return nil }
        if let existing = cachedURL(for: item, qualityTag: qualityTag) { return existing }
        let primaryURL: URL
        if let resolvedDirectURL {
            guard !resolvedDirectURL.isFileURL,
                  !HLSAdCleaner.isHLSURL(resolvedDirectURL),
                  !Self.isVirtualTrackScheme(resolvedDirectURL.absoluteString) else { return nil }
            primaryURL = resolvedDirectURL
        } else {
            guard let raw = item.streamURL,
                  !Self.isVirtualTrackScheme(raw),
                  let u = MediaLocator.url(for: raw),
                  !u.isFileURL,
                  !HLSAdCleaner.isHLSURL(u) else { return nil }
            primaryURL = u
        }
        let key = cacheKey(for: item, qualityTag: qualityTag)

        // Zero-network fast path: if the stream engine already cached 100% of this track in NVMe `.seg`, copy locally in <5ms.
        let snapType = CloudMediaChunkBuffer.shared.cachedSnapshot(for: primaryURL)?.detectedType
        let exportExt = snapType?.fileExtension ?? AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: primaryURL)
        let exportDest = fileURL(cacheKey: key, ext: exportExt)
        if await CloudMediaChunkBuffer.shared.exportCompleteLocalCopy(for: primaryURL, to: exportDest) {
            evictIfNeeded()
            return exportDest
        }

        if let existing = inFlightTasks[key] {
            return await Self.awaitDetached(existing.task)
        }

        let dir = directoryURL
        let baseCandidates: [URL] = [primaryURL] + item.mirrors.compactMap(MediaLocator.url).filter {
            !$0.isFileURL && $0 != primaryURL && !HLSAdCleaner.isHLSURL($0) && !Self.isVirtualTrackScheme($0.absoluteString)
        }
        let session = downloadSession
        let titleHint = item.title
        let badgeHint = item.badge
        let token = UUID()

        let downloadTask = Task.detached(priority: .utility) { [weak self] () -> URL? in
            guard let self else { return nil }
            await self.acquireDownloadSlot()
            let result: URL?
            if Task.isCancelled {
                result = nil
            } else {
                result = await Self.performDownload(
                    baseCandidates: baseCandidates,
                    dir: dir,
                    key: key,
                    sourceIDKey: sourceIDKey,
                    titleHint: titleHint,
                    badgeHint: badgeHint,
                    session: session
                )
            }
            await self.finishDownload(forKey: key, token: token, result: result)
            return result
        }
        inFlightTasks[key] = InFlightEntry(token: token, task: downloadTask)
        return await Self.awaitDetached(downloadTask)
    }

    /// Prefetches the next track's lyrics and (for non-rate-limited or pre-resolved links) caches audio in the background.
    func prefetchNext(item: CatalogItem, sourceIDKey: String? = nil, resolvedDirectURL: URL? = nil, qualityTag: String? = nil) async {
        guard !Task.isCancelled, !item.isLiveChannel else { return }
        if let dur = item.duration, dur > 5_400 { return }
        if let rawLyrics = item.lyricsURL, let lURL = MediaLocator.url(for: rawLyrics), !lURL.isFileURL {
            // Match `AudioPlayerView.fetchLyricData` canonical SHA-256 cache key.
            let key = "lyrics_\(StableHash.sha256Hex(of: lURL.absoluteString))"
            if await LRUDiskCache.shared.get(key: key) == nil {
                var target = lURL
                if CloudDriveResolver.isDeferredCloudURL(target) {
                    let d = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(target, sourceIDKey: sourceIDKey)
                    if d.errorMessage == nil { target = d.url }
                }
                var req = URLRequest(url: target)
                req.timeoutInterval = 14
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                if req.value(forHTTPHeaderField: "User-Agent") == nil {
                    req.setValue(Self.fallbackUserAgent, forHTTPHeaderField: "User-Agent")
                }
                let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: target)
                let session = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : MeineNetwork.apiSession
                if let (data, resp) = try? await session.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !data.isEmpty,
                   !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
                    if useSignedInDrive {
                        GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
                    }
                    let isHTML = !KRCBinaryDecoder.isBinaryKRC(data) && (
                        TextEncodingDecoder.decode(Data(data.prefix(240)))?.lowercased().contains("<html") == true
                        || TextEncodingDecoder.decode(Data(data.prefix(240)))?.lowercased().contains("<!doctype html") == true
                    )
                    if !isHTML {
                        try? await LRUDiskCache.shared.put(key: key, data: data)
                    }
                }
            }
        }
        guard !Task.isCancelled else { return }

        let targetURL: URL?
        if let resolvedDirectURL {
            guard !resolvedDirectURL.isFileURL,
                  !HLSAdCleaner.isHLSURL(resolvedDirectURL),
                  !Self.isVirtualTrackScheme(resolvedDirectURL.absoluteString) else { return }
            targetURL = resolvedDirectURL
        } else {
            // Skip unresolved virtual schemes unless the caller supplied a pre-resolved direct URL.
            if Self.isVirtualTrackScheme(item.streamURL) || Self.isVirtualTrackScheme(item.detailURL) {
                return
            }
            targetURL = item.streamURL.flatMap(MediaLocator.url)
        }

        // Avoid pre-downloading entire multi-track Google Drive albums in background (prevents 429 quota bans);
        // for Drive/Cloud next tracks, only run a lightweight 16 KB metadata prewarm.
        if let url = targetURL, !url.isFileURL {
            if HLSAdCleaner.isHLSURL(url) { return }
            if CloudDriveResolver.isDeferredCloudURL(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url) || CloudMediaTypeSniffer.isCloudHost(url) {
                if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
                    await CloudMediaChunkBuffer.shared.prewarm(url: url, filenameHint: item.title, badgeHint: item.badge)
                }
                return
            }
        } else {
            return
        }
        _ = await cacheInBackground(item: item, sourceIDKey: sourceIDKey, resolvedDirectURL: targetURL, qualityTag: qualityTag)
    }

    func usageBytes() -> Int {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return urls.reduce(0) { acc, u in
            acc + ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func clearAll() {
        for entry in inFlightTasks.values { entry.task.cancel() }
        inFlightTasks.removeAll()
        let fm = FileManager.default
        if let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) {
            for u in urls { try? fm.removeItem(at: u) }
        }
        // Clean up any legacy Caches/meine-audio-cache directory left from prior versions.
        if let cachesBase = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let legacyDir = cachesBase.appendingPathComponent("meine-audio-cache", isDirectory: true)
            if legacyDir != directoryURL, fm.fileExists(atPath: legacyDir.path) {
                try? fm.removeItem(at: legacyDir)
            }
        }
    }

    private func evictIfNeeded() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return
        }
        var rows: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in urls {
            let vals = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(vals?.fileSize ?? 0)
            total += sz
            rows.append((u, sz, vals?.contentModificationDate ?? .distantPast))
        }
        guard total > maxBytes else { return }
        rows.sort { $0.date < $1.date }
        for row in rows where total > maxBytes {
            let key = row.url.deletingPathExtension().lastPathComponent
            if pinnedKeys.contains(key) { continue }
            try? fm.removeItem(at: row.url)
            total -= row.size
        }
    }
}

/// Fast intro/outro cue point and gated ReplayGain analysis for seamless DJ Automix and loudness matching.
struct AudioCueAnalysis: Equatable, Sendable {
    let introCueSeconds: Double
    let outroCueSeconds: Double
    let replayGainLinear: Float
    let rms: Float
    let peak: Float
    let duration: Double
}

private final class AudioCueAnalysisCache: @unchecked Sendable {
    static let shared = AudioCueAnalysisCache()
    private struct Entry {
        let fileSize: Int64
        let modifiedAt: TimeInterval
        let analysis: AudioCueAnalysis
    }
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let maxEntries = 256

    func get(path: String, fileSize: Int64, modifiedAt: TimeInterval) -> AudioCueAnalysis? {
        lock.lock()
        defer { lock.unlock() }
        guard let e = entries[path], e.fileSize == fileSize, abs(e.modifiedAt - modifiedAt) < 0.001 else {
            return nil
        }
        return e.analysis
    }

    func set(path: String, fileSize: Int64, modifiedAt: TimeInterval, analysis: AudioCueAnalysis) {
        lock.lock()
        defer { lock.unlock() }
        if entries.count >= maxEntries && entries[path] == nil {
            entries.removeAll(keepingCapacity: true)
        }
        entries[path] = Entry(fileSize: fileSize, modifiedAt: modifiedAt, analysis: analysis)
    }
}

private func computeAudioWindowRMSPeak(
    channelData: UnsafePointer<UnsafeMutablePointer<Float>>,
    channelCount: Int,
    start: Int,
    end: Int
) -> (rms: Float, peak: Float) {
    let len = end - start
    guard channelCount > 0, len > 0 else { return (0, 0) }
    var sumSq: Double = 0
    var peak: Float = 0
    for c in 0..<channelCount {
        let ptr = channelData[c]
        for i in start..<end {
            let s = abs(ptr[i])
            if s > peak { peak = s }
            sumSq += Double(s) * Double(s)
        }
    }
    let total = Double(channelCount * len)
    return (Float(sqrt(sumSq / total)), peak)
}

private func measureGatedLoudness(file: AVAudioFile, buffer: AVAudioPCMBuffer) -> (rms: Float, peak: Float) {
    let totalFrames = file.length
    let chCount = Int(file.processingFormat.channelCount)
    guard totalFrames > 0, chCount > 0 else { return (0.24, 0.92) }
    let maxWindow: AVAudioFramePosition = min(32_768, AVAudioFramePosition(buffer.frameCapacity))
    let gateRMS = Float(pow(10.0, -50.0 / 20.0)) // -50 dBFS
    let fractions: [Double] = [0.20, 0.35, 0.50, 0.65, 0.80]
    var allRMS: [Float] = []
    var gatedRMS: [Float] = []
    var maxPeak: Float = 0

    for frac in fractions {
        let start = min(max(0, AVAudioFramePosition(Double(totalFrames) * frac)), max(0, totalFrames - 1))
        let count = AVAudioFrameCount(min(maxWindow, totalFrames - start))
        guard count > 0 else { continue }
        file.framePosition = start
        buffer.frameLength = 0
        guard (try? file.read(into: buffer, frameCount: count)) != nil,
              buffer.frameLength > 0,
              let chData = buffer.floatChannelData else { continue }
        let (rms, peak) = computeAudioWindowRMSPeak(
            channelData: chData,
            channelCount: chCount,
            start: 0,
            end: Int(buffer.frameLength)
        )
        if peak > maxPeak { maxPeak = peak }
        allRMS.append(rms)
        if rms >= gateRMS {
            gatedRMS.append(rms)
        }
    }

    let chosen = gatedRMS.isEmpty ? allRMS : gatedRMS
    guard !chosen.isEmpty else { return (0.24, 0.92) }
    let meanSq = chosen.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(chosen.count)
    let combinedRMS = Float(sqrt(meanSq))
    return (max(combinedRMS, 0.001), max(maxPeak, 0.001))
}

/// Measures gated RMS & peak loudness using 5 evenly distributed windows (20%, 35%, 50%, 65%, 80%, up to 32,768 frames each),
/// ignoring silent windows below -50 dBFS (falling back to all windows if the whole track is quiet).
func measureGatedLoudness(at url: URL) -> (rms: Float, peak: Float) {
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let fSize = (attrs?[.size] as? Int64) ?? 0
    let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    if let cached = AudioCueAnalysisCache.shared.get(path: url.path, fileSize: fSize, modifiedAt: mtime) {
        return (cached.rms, cached.peak)
    }
    guard let file = try? AVAudioFile(forReading: url),
          file.length > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768) else {
        return (0.24, 0.92)
    }
    return measureGatedLoudness(file: file, buffer: buffer)
}

/// Analyzes intro/outro silence cue points and gated ReplayGain factor for a local audio file, cached by `url.path`.
func analyzeAudioCuePoints(at url: URL) -> AudioCueAnalysis {
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let fSize = (attrs?[.size] as? Int64) ?? 0
    let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
    if let cached = AudioCueAnalysisCache.shared.get(path: url.path, fileSize: fSize, modifiedAt: mtime) {
        return cached
    }
    let chunkCap: AVAudioFrameCount = 32_768
    guard let file = try? AVAudioFile(forReading: url),
          file.length > 0,
          file.processingFormat.channelCount > 0,
          let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunkCap) else {
        return AudioCueAnalysis(introCueSeconds: 0, outroCueSeconds: 0, replayGainLinear: 1.0, rms: 0.24, peak: 0.92, duration: 0)
    }

    let procSR = max(8000.0, file.processingFormat.sampleRate)
    let fileSR = file.fileFormat.sampleRate > 0 ? max(8000.0, file.fileFormat.sampleRate) : procSR
    let totalFrames = file.length
    let duration = max(0.0, Double(totalFrames) / fileSR)
    let chCount = Int(file.processingFormat.channelCount)

    let loudness = measureGatedLoudness(file: file, buffer: buffer)
    let rawRG = ReplayGainDSP.linearGain(rms: loudness.rms, peak: loudness.peak)
    let replayGainLinear = min(max(rawRG, 0.35), 2.2)

    let winFrames = max(256, min(Int(fileSR * 0.05), 4096))
    let quietTrackThresh = Float(pow(10.0, -42.0 / 20.0))

    // Intro cue: first window exceeding -42 dBFS RMS minus 0.04s, clamped to 0...min(14.0, duration * 0.18).
    let maxIntroSec = min(14.0, duration * 0.18)
    let introThresh = Float(pow(10.0, -42.0 / 20.0))
    let introLimitFrame = min(totalFrames, AVAudioFramePosition((maxIntroSec * fileSR).rounded(.up)))
    var introCue: Double = 0
    if introLimitFrame > 0 && loudness.rms >= quietTrackThresh {
        var pos: AVAudioFramePosition = 0
        var foundIntro = false
        while pos < introLimitFrame && !foundIntro {
            let chunk = AVAudioFrameCount(min(AVAudioFramePosition(chunkCap), totalFrames - pos))
            guard chunk > 0 else { break }
            file.framePosition = pos
            buffer.frameLength = 0
            guard (try? file.read(into: buffer, frameCount: chunk)) != nil,
                  buffer.frameLength > 0,
                  let chData = buffer.floatChannelData else { break }
            let readLen = Int(buffer.frameLength)
            var offset = 0
            while offset < readLen {
                let end = min(readLen, offset + winFrames)
                let (rms, _) = computeAudioWindowRMSPeak(channelData: chData, channelCount: chCount, start: offset, end: end)
                if rms > introThresh {
                    let winStartSec = Double(pos + AVAudioFramePosition(offset)) / fileSR
                    introCue = min(maxIntroSec, max(0.0, winStartSec - 0.04))
                    foundIntro = true
                    break
                }
                offset = end
            }
            pos += AVAudioFramePosition(readLen)
        }
        if !foundIntro {
            introCue = max(0.0, maxIntroSec)
        }
    }

    // Outro cue: last window exceeding -38 dBFS RMS plus 0.15s, scanning backward from EOF up to min(24.0, duration * 0.30).
    let maxOutroScan = min(24.0, duration * 0.30)
    let outroThresh = Float(pow(10.0, -38.0 / 20.0))
    let scanStartFrame = max(0, totalFrames - AVAudioFramePosition((maxOutroScan * fileSR).rounded(.up)))
    var outroCue: Double = duration
    if scanStartFrame < totalFrames && loudness.rms >= quietTrackThresh {
        var blockEnd = totalFrames
        var foundOutro = false
        while blockEnd > scanStartFrame && !foundOutro {
            let blockStart = max(scanStartFrame, blockEnd - AVAudioFramePosition(chunkCap))
            let chunk = AVAudioFrameCount(blockEnd - blockStart)
            guard chunk > 0 else { break }
            file.framePosition = blockStart
            buffer.frameLength = 0
            guard (try? file.read(into: buffer, frameCount: chunk)) != nil,
                  buffer.frameLength > 0,
                  let chData = buffer.floatChannelData else { break }
            let readLen = Int(buffer.frameLength)
            var end = readLen
            while end > 0 {
                let start = max(0, end - winFrames)
                let (rms, _) = computeAudioWindowRMSPeak(channelData: chData, channelCount: chCount, start: start, end: end)
                if rms > outroThresh {
                    let winEndSec = Double(blockStart + AVAudioFramePosition(end)) / fileSR
                    outroCue = winEndSec + 0.15
                    foundOutro = true
                    break
                }
                end = start
            }
            blockEnd = blockStart
        }
        if !foundOutro {
            outroCue = (Double(scanStartFrame) / fileSR) + 0.15
        }
    }

    if duration > 1.0 {
        let minOutro = min(duration, introCue + 1.0)
        outroCue = min(duration, max(minOutro, outroCue))
    } else {
        outroCue = duration
    }

    let result = AudioCueAnalysis(
        introCueSeconds: introCue,
        outroCueSeconds: outroCue,
        replayGainLinear: replayGainLinear,
        rms: loudness.rms,
        peak: loudness.peak,
        duration: duration
    )
    AudioCueAnalysisCache.shared.set(path: url.path, fileSize: fSize, modifiedAt: mtime, analysis: result)
    return result
}

/// Decodes binary Kugou `.krc` files (`krc1` magic + 16-byte XOR key + zlib deflate payload).
enum KRCBinaryDecoder {
    static let magic: [UInt8] = [0x6B, 0x72, 0x63, 0x31] // "krc1"
    static let xorKey: [UInt8] = [64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105]

    static func isBinaryKRC(_ data: Data) -> Bool {
        guard data.count > 6 else { return false }
        let header = [UInt8](data.prefix(4))
        return header == magic
    }

    static func decodeIfBinaryKRC(_ data: Data) -> String? {
        guard isBinaryKRC(data) else { return nil }
        let payload = [UInt8](data.dropFirst(4))
        var decrypted = [UInt8](repeating: 0, count: payload.count)
        for i in 0..<payload.count {
            decrypted[i] = payload[i] ^ xorKey[i % xorKey.count]
        }

        // Standard Kugou KRC wraps a zlib stream (RFC 1950 header `0x78 ...`).
        // Apple's COMPRESSION_ZLIB expects raw RFC 1951 DEFLATE (without the 2-byte zlib header).
        var deflateCandidates: [Data] = []
        if decrypted.count >= 6 {
            let cmf = decrypted[0]
            let flg = decrypted[1]
            let isZlibHeader = (cmf & 0x0F) == 8 && ((Int(cmf) * 256 + Int(flg)) % 31 == 0)
            if isZlibHeader {
                let headerLen = (flg & 0x20) != 0 ? 6 : 2
                if decrypted.count > headerLen + 4 {
                    deflateCandidates.append(Data(decrypted[headerLen..<(decrypted.count - 4)]))
                }
                if decrypted.count > headerLen {
                    deflateCandidates.append(Data(decrypted[headerLen...]))
                }
            }
        }
        deflateCandidates.append(Data(decrypted))

        for candidate in deflateCandidates {
            if let inflated = inflateRawDeflate(candidate),
               let text = TextEncodingDecoder.decode(inflated),
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    /// Encodes plaintext KRC lyrics into standard binary `krc1` format (used for testing & verification).
    static func encodeBinaryKRC(_ text: String) -> Data? {
        guard let raw = text.data(using: .utf8),
              let deflated = ZIPStreamArchive.deflateRaw(raw) else { return nil }
        var zlibStream = Data([0x78, 0x9C])
        zlibStream.append(deflated)
        zlibStream.append(contentsOf: [0x00, 0x00, 0x00, 0x00])
        let bytes = [UInt8](zlibStream)
        var xored = [UInt8](repeating: 0, count: bytes.count)
        for i in 0..<bytes.count {
            xored[i] = bytes[i] ^ xorKey[i % xorKey.count]
        }
        var out = Data(magic)
        out.append(contentsOf: xored)
        return out
    }

    private static func inflateRawDeflate(_ compressed: Data) -> Data? {
        guard !compressed.isEmpty else { return nil }
        var capacity = max(compressed.count * 6, 4096)
        for _ in 0..<5 {
            var output = Data(count: capacity)
            let decodedCount: Int = compressed.withUnsafeBytes { srcPtr in
                guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return output.withUnsafeMutableBytes { dstPtr in
                    guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                output.count = decodedCount
                return output
            }
            if decodedCount == capacity && capacity < 16 * 1024 * 1024 {
                capacity *= 2
                continue
            }
            if decodedCount > 0 {
                output.count = decodedCount
                return output
            }
            break
        }
        return nil
    }
}

struct LyricParseResult: Equatable, Sendable {
    var lines: [LyricLine]
    var syncMode: LyricSyncMode
    var format: LyricFormat

    var isSynced: Bool { syncMode != .unsynced }
}

/// Multi-format time-synced lyrics parser respecting exact sync granularity:
/// - Line-synced (`theo câu`): `.lrc`, `.srt`, line-only `.ttml`, plain `.ass` (NEVER fabricates fake word timings!)
/// - Word-synced (`từng chữ` karaoke): `.elrc` (`<mm:ss.xx>`), word-span `.ttml`, NetEase `.yrc`, Kugou `.krc` (plaintext & binary `krc1`), QQ Music `.qrc`, and `.ass` `{\k}`/`{\kf}`/`{\ko}` karaoke.
enum LyricParser {
    private static let lyricifyLineDetectRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?:^|\n)\[\d+,\d+\]"#, options: [])
    private static let ttmlDetectTTRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?tt\b"#, options: [.caseInsensitive])
    private static let ttmlDetectPRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?p\b"#, options: [.caseInsensitive])
    private static let krcDetectRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[\d+,\d+\]\s*<\d+,\d+,\d+>"#, options: [])
    private static let yrcDetectRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[\d+,\d+\]\s*\(\d+,\d+,\d+\)"#, options: [])
    private static let qrcDetectRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[\d+,\d+\][^\(\r\n]+\(\d+,\d+(?:,\d+)?\)"#, options: [])
    private static let lrcOffsetRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"^\[offset\s*:\s*([+-]?\d+)\s*\]$"#, options: [.caseInsensitive])
    private static let lrcLineRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,6}))?\]"#, options: [])
    private static let lrcWordRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,6}))?>([^<]*)"#, options: [])
    private static let msLineRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#, options: [])
    private static let yrcWordRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^\(\r\n]*)"#, options: [])
    private static let krcWordRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(\d+),(\d+),\d+>([^<\r\n]*)"#, options: [])
    private static let krcLangRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"^\[language:([A-Za-z0-9+/=]+)\]$"#, options: [.caseInsensitive])
    private static let qrcXMLContentRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"LyricContent\s*=\s*"([^"]*)""#, options: [.dotMatchesLineSeparators])
    private static let qrcWordRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"([^\(\r\n]+)\((\d+),(\d+)(?:,\d+)?\)"#, options: [])
    private static let assKaraokeRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\{[^}]*\\[kK][fo]?(\d+)[^}]*\}([^{]*)"#, options: [])
    private static let assNonKaraokeTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\{(?![^}]*\\[kK][fo]?\d+)[^}]*\}"#, options: [])
    private static let assAllTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\{[^}]*\}"#, options: [])
    private static let ttmlTTOpenRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?tt\b([^>]*)"#, options: [.caseInsensitive])
    private static let ttmlAgentRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?agent\b([^>]*)/?>"#, options: [.caseInsensitive])
    private static let ttmlParagraphRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?p\b([^>]*)>(.*?)</(?:[A-Za-z0-9_]+:)?p>"#, options: [.dotMatchesLineSeparators, .caseInsensitive])
    private static let ttmlSpanRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<(?:[A-Za-z0-9_]+:)?span\b([^>]*)>(.*?)</(?:[A-Za-z0-9_]+:)?span>"#, options: [.dotMatchesLineSeparators, .caseInsensitive])
    private static let stripTagsRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: [])
    private static let xmlAttrRegexByKey: [String: NSRegularExpression] = {
        let keys = ["framerate", "tickrate", "timing", "id", "type", "begin", "end", "dur", "agent", "role"]
        var map: [String: NSRegularExpression] = [:]
        for key in keys {
            let pattern = #"(?:^|\s)(?:[A-Za-z0-9_]+:)?"# + NSRegularExpression.escapedPattern(for: key) + #"\s*=\s*["']([^"']+)["']"#
            if let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                map[key] = rx
            }
        }
        return map
    }()

    static func parse(_ raw: String) -> [LyricLine] {
        parseWithMode(raw).lines
    }

    static func parseData(_ data: Data, filenameHint: String? = nil, formatHint: LyricFormat? = nil) -> LyricParseResult {
        if KRCBinaryDecoder.isBinaryKRC(data), let decoded = KRCBinaryDecoder.decodeIfBinaryKRC(data) {
            return parseWithMode(decoded, formatHint: .krc)
        }
        guard let text = TextEncodingDecoder.decode(data) else {
            return LyricParseResult(lines: [], syncMode: .unsynced, format: .plain)
        }
        let hint = formatHint ?? filenameHint.flatMap(formatFromFilename)
        return parseWithMode(text, formatHint: hint)
    }

    static func formatFromFilename(_ name: String) -> LyricFormat? {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "ttml", "xml": return .ttml
        case "yrc": return .yrc
        case "krc": return .krc
        case "qrc": return .qrc
        case "elrc", "lrcx": return .elrc
        case "lrc": return .lrc
        case "ass", "ssa": return .ass
        case "srt", "vtt": return .srt
        default: return nil
        }
    }

    static func parseWithMode(_ raw: String, formatHint: LyricFormat? = nil) -> LyricParseResult {
        let strippedBOM = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        let trimmed = strippedBOM.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return LyricParseResult(lines: [], syncMode: .unsynced, format: .plain)
        }
        let headPrefix = String(trimmed.prefix(640))
        let headLower = headPrefix.lowercased()
        let isTTMLDocument = headLower.contains("<tt ")
            || headLower.contains("<tt>")
            || headLower.contains("<tt\n")
            || headLower.contains("<tt\r")
            || headLower.contains("http://www.w3.org/ns/ttml")
            || (ttmlDetectTTRegex?.firstMatch(in: headPrefix, range: NSRange(location: 0, length: (headPrefix as NSString).length)) != nil)
        if !isTTMLDocument && (headLower.contains("<!doctype html") || headLower.contains("<html") || headLower.contains("<head>")) {
            return LyricParseResult(lines: [], syncMode: .unsynced, format: .plain)
        }

        // 0) KPoe / LyricsPlus JSON (`{"lyrics": [{"time": ms, "duration": ms, "syllabus": [...]}]}`)
        if trimmed.hasPrefix("{") && trimmed.contains("\"lyrics\"") {
            let kpoe = parseKPoeLyricsJSON(trimmed)
            if !kpoe.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(kpoe)
                    ? (hasRealWordLevelSync(kpoe) ? .wordSynced : .lineSynced)
                    : .unsynced
                let fmt: LyricFormat = mode == .wordSynced ? .elrc : (mode == .lineSynced ? .lrc : .plain)
                return LyricParseResult(lines: kpoe, syncMode: mode, format: fmt)
            }
        }

        // 1) QQ Music QRC XML container (<Lyric_1 LyricContent="..." />)
        if trimmed.contains("LyricContent=") {
            if let extracted = extractQRCXMLContent(trimmed) {
                let qrc = parseQRC(extracted)
                if !qrc.isEmpty {
                    let mode: LyricSyncMode = hasRealAdvancingTimestamps(qrc)
                        ? (hasRealWordLevelSync(qrc) ? .wordSynced : .lineSynced)
                        : .unsynced
                    return LyricParseResult(lines: qrc, syncMode: mode, format: .qrc)
                }
            }
        }

        // 2) TTML (Apple Music / W3C Timed Text Markup Language, including XML namespace prefixes like <ttml:p>)
        if isTTMLDocument
            || trimmed.contains("<tt")
            || trimmed.contains("<p ")
            || trimmed.contains("<p>")
            || (ttmlDetectPRegex?.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil) {
            let ttml = parseTTML(trimmed)
            if !ttml.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(ttml)
                    ? (hasRealWordLevelSync(ttml) ? .wordSynced : .lineSynced)
                    : .unsynced
                return LyricParseResult(lines: ttml, syncMode: mode, format: .ttml)
            }
        }

        // 3) ASS / SSA (Advanced SubStation Alpha with optional {\k}/{\kf}/{\ko} karaoke)
        if trimmed.contains("[Events]") || trimmed.contains("Dialogue:") {
            let ass = parseASS(trimmed)
            if !ass.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(ass)
                    ? (hasRealWordLevelSync(ass) ? .wordSynced : .lineSynced)
                    : .unsynced
                return LyricParseResult(lines: ass, syncMode: mode, format: .ass)
            }
        }

        // 4) KRC plaintext ([startMs,durMs]<offsetMs,durMs,0>word)
        if formatHint == .krc || looksLikeKRC(trimmed) {
            let krc = parseKRC(trimmed)
            if !krc.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(krc)
                    ? (hasRealWordLevelSync(krc) ? .wordSynced : .lineSynced)
                    : .unsynced
                return LyricParseResult(lines: krc, syncMode: mode, format: .krc)
            }
        }

        // 5) YRC (NetEase Cloud Music: [startMs,durMs](wordStartMs,wordDurMs,0)word)
        if formatHint == .yrc || looksLikeYRC(trimmed) {
            let yrc = parseYRC(trimmed)
            if !yrc.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(yrc)
                    ? (hasRealWordLevelSync(yrc) ? .wordSynced : .lineSynced)
                    : .unsynced
                return LyricParseResult(lines: yrc, syncMode: mode, format: .yrc)
            }
        }

        // 6) QRC plaintext ([startMs,durMs]word(wordStartMs,wordDurMs))
        if formatHint == .qrc || looksLikeQRC(trimmed) {
            let qrc = parseQRC(trimmed)
            if !qrc.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(qrc)
                    ? (hasRealWordLevelSync(qrc) ? .wordSynced : .lineSynced)
                    : .unsynced
                return LyricParseResult(lines: qrc, syncMode: mode, format: .qrc)
            }
        }

        // 7) SRT / WebVTT (line-synced only)
        if trimmed.contains("-->") {
            let srt = parseSRT(trimmed)
            if !srt.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(srt) ? .lineSynced : .unsynced
                return LyricParseResult(lines: srt, syncMode: mode, format: .srt)
            }
        }

        // 7.5) LyricifyLines (`[type:LyricifyLines]` or `[startMs,endMs]text`, line-synced with end times)
        if headLower.contains("[type:lyricifylines]") || looksLikeLyricifyLines(trimmed) {
            let lyl = parseLyricifyLines(trimmed)
            if !lyl.isEmpty {
                let mode: LyricSyncMode = hasRealAdvancingTimestamps(lyl) ? .lineSynced : .unsynced
                return LyricParseResult(lines: lyl, syncMode: mode, format: mode == .lineSynced ? .lrc : .plain)
            }
        }

        // 8) Standard LRC (strictly line-synced) & Enhanced LRC (<mm:ss.xx> word-synced)
        let lrcResult = parseLRC(trimmed)
        if !lrcResult.lines.isEmpty {
            let mode: LyricSyncMode = hasRealAdvancingTimestamps(lrcResult.lines)
                ? (lrcResult.syncMode == .wordSynced && hasRealWordLevelSync(lrcResult.lines) ? .wordSynced : .lineSynced)
                : .unsynced
            return LyricParseResult(lines: lrcResult.lines, syncMode: mode, format: lrcResult.format)
        }

        // 9) Fallback: plain unsynced lyrics
        let plain = parsePlainText(trimmed)
        return LyricParseResult(lines: plain, syncMode: .unsynced, format: .plain)
    }

    /// Returns `true` only when parsed lines actually progress across real non-zero timestamps.
    /// Rejects static/unsynced Apple Music TTML (`type: "None"`) where every `<p>` has `begin="0.000s"`
    /// or all lines are frozen on a single timestamp, while still allowing short simultaneous duet fixtures.
    static func hasRealAdvancingTimestamps(_ lines: [LyricLine]) -> Bool {
        guard !lines.isEmpty else { return false }
        let zeroCount = lines.filter { $0.time <= 0.05 }.count
        // If >= 75% of lines are stuck at 0.0s (with >= 4 lines), treat as unsynced static text
        if lines.count >= 4 && Double(zeroCount) / Double(lines.count) >= 0.75 {
            return false
        }
        let nonZeroTimes = lines.map(\.time).filter { $0 > 0.05 }
        let maxLineEnd = lines.compactMap(\.endTime).max() ?? 0
        let maxWordTime = lines.flatMap(\.words).map { max($0.time, $0.endTime ?? $0.time) }.max() ?? 0
        let maxBgTime = lines.flatMap(\.backgroundLines).map { max($0.time, $0.endTime ?? $0.time) }.max() ?? 0
        let maxTimeline = max(nonZeroTimes.max() ?? 0, max(maxLineEnd, max(maxWordTime, maxBgTime)))

        if lines.count == 1 {
            return (nonZeroTimes.first != nil) || (hasRealWordLevelSync(lines) && maxTimeline >= 0.5)
        }
        guard !nonZeroTimes.isEmpty else {
            // All lines start at ~0.0s: only accept tiny 2-3 line snippets with real advancing word spans
            return lines.count <= 3 && hasRealWordLevelSync(lines) && maxTimeline >= 1.0
        }

        let distinctBuckets = Set(lines.map { Int(($0.time * 4.0).rounded()) })
        if distinctBuckets.count >= 2 {
            return maxTimeline >= 1.0
        }
        // Simultaneous duet (2-3 lines sharing the same start time) is valid when it has real advancing
        // word spans or non-trivial line duration (>= 0.5s) extending past 1.5s.
        if lines.count <= 3 && maxTimeline >= 1.5 {
            let hasDuration = lines.contains { ($0.endTime ?? $0.time) >= $0.time + 0.5 }
            return hasRealWordLevelSync(lines) || hasDuration
        }
        return false
    }

    /// Returns `true` only when parsed lines have genuine multi-word/syllable advancing timing (not 1 full sentence per `<span>`).
    static func hasRealWordLevelSync(_ lines: [LyricLine]) -> Bool {
        var multiWordLines = 0
        for line in lines where line.words.count >= 2 {
            if let first = line.words.first?.time, let last = line.words.last?.time, last > first + 0.04 {
                multiWordLines += 1
                if multiWordLines >= 2 { return true }
            }
        }
        return lines.count <= 3 && multiWordLines >= 1
    }

    /// Validates whether parsed synced lyrics plausibly match a playing track's duration and monotonic structure.
    static func isTimingCompatible(lines: [LyricLine], syncMode: LyricSyncMode, trackDuration: Double?) -> Bool {
        guard !lines.isEmpty else { return false }
        if syncMode == .unsynced { return true }
        guard hasRealAdvancingTimestamps(lines) else { return false }

        // Guard against wildly scrambled/duplicate timestamps (more than 60% stuck on the exact same timestamp)
        if lines.count >= 6 {
            var sameCount = 0
            for idx in 1..<lines.count {
                if abs(lines[idx].time - lines[idx - 1].time) < 0.01 {
                    sameCount += 1
                }
            }
            if Double(sameCount) / Double(lines.count - 1) > 0.60 {
                return false
            }
        }

        guard let dur = trackDuration, dur > 25.0 else { return true }
        let maxLineTime = lines.map(\.time).max() ?? 0
        // Lyrics extending >12s past the end of the track belong to a different version or extended remix
        if maxLineTime > dur + 12.0 {
            return false
        }
        // Multi-verse synced lyrics crammed into <22% of the song duration indicate corrupt/preview timing
        if lines.count >= 10 && maxLineTime < max(15.0, dur * 0.22) {
            return false
        }
        return true
    }

    // MARK: - Format Heuristics

    private static func looksLikeKRC(_ raw: String) -> Bool {
        krcDetectRegex?.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) != nil
    }

    private static func looksLikeYRC(_ raw: String) -> Bool {
        yrcDetectRegex?.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) != nil
    }

    private static func looksLikeQRC(_ raw: String) -> Bool {
        qrcDetectRegex?.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) != nil
    }

    private static func looksLikeLyricifyLines(_ raw: String) -> Bool {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        guard lyricifyLineDetectRegex?.firstMatch(in: normalized, range: NSRange(location: 0, length: (normalized as NSString).length)) != nil else {
            return false
        }
        return !looksLikeKRC(normalized) && !looksLikeYRC(normalized) && !looksLikeQRC(normalized)
    }

    // MARK: - Plain Unsynced Lyrics

    private static func parsePlainText(_ raw: String) -> [LyricLine] {
        let rows = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !($0.hasPrefix("[") && $0.hasSuffix("]")) }
        return rows.enumerated().map { idx, text in
            LyricLine(id: idx, time: Double(idx) * 3.0, endTime: Double(idx + 1) * 3.0, text: text, words: [])
        }
    }

    // MARK: - LRC (Line-Synced) & Enhanced LRC (Word-Synced)

    private static func parseLRC(_ raw: String) -> LyricParseResult {
        var lines: [LyricLine] = []
        var offsetSeconds: Double = 0.0
        var hasWordTags = false
        let offsetRegex = lrcOffsetRegex
        let lineRegex = lrcLineRegex
        let wordRegex = lrcWordRegex

        let rawRows = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        // Pre-scan the whole LRC for `[offset:±ms]` so footer offset tags also apply to earlier lines.
        for line in rawRows {
            let ns = line as NSString
            if let om = offsetRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
               om.numberOfRanges >= 2 {
                let ms = Double(ns.substring(with: om.range(at: 1))) ?? 0
                offsetSeconds = ms / 1000.0
            }
        }

        for line in rawRows {
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)

            if let om = offsetRegex?.firstMatch(in: line, range: range), om.numberOfRanges >= 2 {
                let ms = Double(ns.substring(with: om.range(at: 1))) ?? 0
                offsetSeconds = ms / 1000.0
                continue
            }

            let matches = lineRegex?.matches(in: line, range: range) ?? []
            guard let last = matches.last else { continue }
            let textStart = last.range.location + last.range.length
            var rawText = ns.substring(from: textStart).trimmingCharacters(in: .whitespaces)
            guard !rawText.isEmpty else { continue }

            // Strip Paxsenix / Apple multi-person ELRC speaker tags (`v1:`, `v2:`, `v1000:`, `bg:`) so they aren't sung as words
            var explicitAgent: String? = nil
            var explicitRole: LyricAgentRole = .primary
            if let colonIdx = rawText.firstIndex(of: ":") {
                let head = rawText[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
                let isVoiceTag = head == "bg" || (head.hasPrefix("v") && head.dropFirst().allSatisfy(\.isNumber) && head.count <= 6)
                if isVoiceTag {
                    explicitAgent = head
                    if head == "v2" || head == "bg" {
                        explicitRole = .secondary
                    } else if head == "v1000" || head == "v3" {
                        explicitRole = .chorus
                    }
                    rawText = String(rawText[rawText.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
                    guard !rawText.isEmpty else { continue }
                }
            }

            // Detect real Enhanced LRC `<mm:ss.xx>` word timings ONLY when explicitly present.
            let lineTimes = matches.map {
                max(0, parseTimestamp(ns: ns, mRange: $0.range(at: 1), sRange: $0.range(at: 2), fRange: $0.range(at: 3)) - offsetSeconds)
            }
            let rNS = rawText as NSString
            let wMatches = wordRegex?.matches(in: rawText, range: NSRange(location: 0, length: rNS.length)) ?? []

            if !wMatches.isEmpty {
                hasWordTags = true
                for lineTime in lineTimes {
                    var enhancedWords: [LyricWord] = []
                    // Preserve any prefix word appearing before the first `<mm:ss.xx>` tag (e.g. `[00:10.00]Hello <00:10.50>world`)
                    if let firstMatch = wMatches.first, firstMatch.range.location > 0 {
                        let prefix = rNS.substring(to: firstMatch.range.location)
                        let firstWT = max(lineTime, parseTimestamp(ns: rNS, mRange: firstMatch.range(at: 1), sRange: firstMatch.range(at: 2), fRange: firstMatch.range(at: 3)) - offsetSeconds)
                        appendWord(to: &enhancedWords, time: lineTime, endTime: firstWT, rawToken: prefix)
                    }
                    for (wIdx, wm) in wMatches.enumerated() where wm.numberOfRanges >= 5 {
                        let wt = max(0, parseTimestamp(ns: rNS, mRange: wm.range(at: 1), sRange: wm.range(at: 2), fRange: wm.range(at: 3)) - offsetSeconds)
                        let token = rNS.substring(with: wm.range(at: 4))
                        let nextWT: Double?
                        if wIdx + 1 < wMatches.count, wMatches[wIdx + 1].numberOfRanges >= 4 {
                            let nxt = wMatches[wIdx + 1]
                            nextWT = max(wt, parseTimestamp(ns: rNS, mRange: nxt.range(at: 1), sRange: nxt.range(at: 2), fRange: nxt.range(at: 3)) - offsetSeconds)
                        } else {
                            nextWT = nil
                        }
                        appendWord(to: &enhancedWords, time: wt, endTime: nextWT, rawToken: token)
                    }
                    enforceVietnameseMonosyllableSpaces(&enhancedWords)
                    let cleanText = enhancedWords.isEmpty
                        ? rawText
                        : enhancedWords.map(\.displaySegment).joined().trimmingCharacters(in: .whitespaces)
                    lines.append(LyricLine(
                        id: lines.count,
                        time: lineTime,
                        endTime: nil,
                        text: cleanText,
                        words: enhancedWords,
                        agent: explicitAgent,
                        agentRole: explicitRole
                    ))
                }
            } else {
                for lineTime in lineTimes {
                    // IMPORTANT: Standard LRC has NO word timings (`words: []`) so UI renders pure sentence/line sync!
                    lines.append(LyricLine(
                        id: lines.count,
                        time: lineTime,
                        endTime: nil,
                        text: rawText,
                        words: [],
                        agent: explicitAgent,
                        agentRole: explicitRole
                    ))
                }
            }
        }

        let ordered = finalizeOrder(lines, mergeBilingual: true)
        return LyricParseResult(
            lines: ordered,
            syncMode: hasWordTags ? .wordSynced : .lineSynced,
            format: hasWordTags ? .elrc : .lrc
        )
    }

    // MARK: - NetEase YRC (`[startMs,durMs](wordStartMs,wordDurMs,0)word`)

    private static func parseYRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let lineRegex = msLineRegex
        let wordRegex = yrcWordRegex

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("{") else { continue }
            let ns = line as NSString
            guard let lm = lineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  lm.numberOfRanges >= 4 else { continue }
            let startMs = Double(ns.substring(with: lm.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: lm.range(at: 2))) ?? 0
            let body = ns.substring(with: lm.range(at: 3))
            let bNS = body as NSString
            let wMatches = wordRegex?.matches(in: body, range: NSRange(location: 0, length: bNS.length)) ?? []

            var words: [LyricWord] = []
            // Only treat timestamps as relative if first word is far below line start (guards beat-aligned lead-in like 4980 vs 5000).
            let firstWordMs: Double? = wMatches.first.flatMap { Double(bNS.substring(with: $0.range(at: 1))) }
            let isRelative = (firstWordMs ?? startMs) < startMs * 0.5 && startMs >= 1000

            for wm in wMatches where wm.numberOfRanges >= 4 {
                let rawWStart = Double(bNS.substring(with: wm.range(at: 1))) ?? 0
                let wDur = Double(bNS.substring(with: wm.range(at: 2))) ?? 0
                let token = bNS.substring(with: wm.range(at: 3))
                let absStartMs = isRelative ? (startMs + rawWStart) : rawWStart
                let t0 = absStartMs / 1000.0
                let t1 = (absStartMs + max(wDur, 40)) / 1000.0
                appendWord(to: &words, time: t0, endTime: t1, rawToken: token)
            }

            let text = words.isEmpty
                ? body.trimmingCharacters(in: .whitespaces)
                : words.map(\.displaySegment).joined().trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let startSec = startMs / 1000.0
            let endSec = durMs > 0 ? (startMs + durMs) / 1000.0 : nil
            lines.append(LyricLine(id: lines.count, time: startSec, endTime: endSec, text: text, words: words))
        }
        return finalizeOrder(lines, mergeBilingual: true)
    }

    // MARK: - Kugou KRC (`[startMs,durMs]<offsetMs,durMs,0>word`)

    private static func parseKRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var translations: [String] = []
        let lineRegex = msLineRegex
        let wordRegex = krcWordRegex
        let langRegex = krcLangRegex
        let rawLines = raw.replacingOccurrences(of: "\r\n", with: "\n").split(whereSeparator: \.isNewline)

        // Pass 1: Scan anywhere (header OR footer) for `[language:<base64>]` translation block.
        for rawLine in rawLines {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            if let lgm = langRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
               lgm.numberOfRanges >= 2 {
                let b64 = ns.substring(with: lgm.range(at: 1))
                translations = decodeKRCLanguageTranslations(base64: b64)
                if !translations.isEmpty { break }
            }
        }

        // Pass 2: Parse word-timed lines and attach translations cleanly by line index.
        for rawLine in rawLines {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)

            guard let lm = lineRegex?.firstMatch(in: line, range: range), lm.numberOfRanges >= 4 else { continue }
            let startMs = Double(ns.substring(with: lm.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: lm.range(at: 2))) ?? 0
            let body = ns.substring(with: lm.range(at: 3))
            let bNS = body as NSString
            let wMatches = wordRegex?.matches(in: body, range: NSRange(location: 0, length: bNS.length)) ?? []

            var words: [LyricWord] = []
            for wm in wMatches where wm.numberOfRanges >= 4 {
                let offMs = Double(bNS.substring(with: wm.range(at: 1))) ?? 0
                let wDurMs = Double(bNS.substring(with: wm.range(at: 2))) ?? 0
                let token = bNS.substring(with: wm.range(at: 3))
                let t0 = (startMs + offMs) / 1000.0
                let t1 = (startMs + offMs + max(wDurMs, 40)) / 1000.0
                appendWord(to: &words, time: t0, endTime: t1, rawToken: token)
            }

            let text = words.isEmpty
                ? body.trimmingCharacters(in: .whitespaces)
                : words.map(\.displaySegment).joined().trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let trans = lines.count < translations.count ? translations[lines.count] : nil
            let cleanTrans = trans?.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append(
                LyricLine(
                    id: lines.count,
                    time: startMs / 1000.0,
                    endTime: durMs > 0 ? (startMs + durMs) / 1000.0 : nil,
                    text: text,
                    words: words,
                    translation: (cleanTrans?.isEmpty ?? true) ? nil : cleanTrans
                )
            )
        }
        return finalizeOrder(lines, mergeBilingual: false)
    }

    private static func decodeKRCLanguageTranslations(base64: String) -> [String] {
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else { return [] }
        // Prefer type == 1 (meaning translation) over type == 0 (romanization/pinyin).
        let preferred = content.first(where: { ($0["type"] as? Int) == 1 }) ?? content.first
        guard let lyricContent = preferred?["lyricContent"] as? [[String]] else { return [] }
        return lyricContent.map { $0.joined(separator: " ") }
    }

    // MARK: - QQ Music QRC (`[startMs,durMs]word(wordStartMs,wordDurMs)` & XML wrapper)

    private static func extractQRCXMLContent(_ raw: String) -> String? {
        guard let regex = qrcXMLContentRegex else {
            return nil
        }
        let ns = raw as NSString
        guard let m = regex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#13;", with: "\r")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func parseQRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let lineRegex = msLineRegex
        let wordRegex = qrcWordRegex

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            guard let lm = lineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  lm.numberOfRanges >= 4 else { continue }
            let startMs = Double(ns.substring(with: lm.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: lm.range(at: 2))) ?? 0
            let body = ns.substring(with: lm.range(at: 3))
            let bNS = body as NSString
            let wMatches = wordRegex?.matches(in: body, range: NSRange(location: 0, length: bNS.length)) ?? []

            var words: [LyricWord] = []
            let firstWordMs: Double? = wMatches.first.flatMap { Double(bNS.substring(with: $0.range(at: 2))) }
            let isRelative = (firstWordMs ?? startMs) < startMs * 0.5 && startMs >= 1000

            for wm in wMatches where wm.numberOfRanges >= 4 {
                let token = bNS.substring(with: wm.range(at: 1))
                let rawWStart = Double(bNS.substring(with: wm.range(at: 2))) ?? 0
                let wDurMs = Double(bNS.substring(with: wm.range(at: 3))) ?? 0
                let absStartMs = isRelative ? (startMs + rawWStart) : rawWStart
                let t0 = absStartMs / 1000.0
                let t1 = (absStartMs + max(wDurMs, 40)) / 1000.0
                appendWord(to: &words, time: t0, endTime: t1, rawToken: token)
            }

            let text = words.isEmpty
                ? body.trimmingCharacters(in: .whitespaces)
                : words.map(\.displaySegment).joined().trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            lines.append(
                LyricLine(
                    id: lines.count,
                    time: startMs / 1000.0,
                    endTime: durMs > 0 ? (startMs + durMs) / 1000.0 : nil,
                    text: text,
                    words: words
                )
            )
        }
        return finalizeOrder(lines, mergeBilingual: true)
    }

    // MARK: - ASS / SSA (Supports both `{\k}` Karaoke Word-Sync and Plain Line-Sync)

    private static func parseASS(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let karaokeRegex = assKaraokeRegex
        let nonKaraokeTagRegex = assNonKaraokeTagRegex

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("Dialogue:") else { continue }
            let payload = String(line.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            // Standard ASS Dialogue has 10 comma-separated fields; Text is field 9 (may contain commas).
            let fields = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 10 else { continue }
            let start = clockTime(fields[1])
            let end = clockTime(fields[2])
            let normalizedText = fields[9]
                .replacingOccurrences(of: "\\N", with: " ")
                .replacingOccurrences(of: "\\n", with: " ")
            // Remove non-karaoke inline styling blocks (e.g. `{\i1}`) so karaoke syllable capture never truncates mid-word.
            let karaokeReady: String
            if let nonKaraokeTagRegex {
                let nNS = normalizedText as NSString
                karaokeReady = nonKaraokeTagRegex.stringByReplacingMatches(
                    in: normalizedText,
                    range: NSRange(location: 0, length: nNS.length),
                    withTemplate: ""
                )
            } else {
                karaokeReady = normalizedText
            }

            var words: [LyricWord] = []
            if let karaokeRegex {
                let rNS = karaokeReady as NSString
                let kMatches = karaokeRegex.matches(in: karaokeReady, range: NSRange(location: 0, length: rNS.length))
                var cursor = start
                for km in kMatches where km.numberOfRanges >= 3 {
                    let centiseconds = Double(rNS.substring(with: km.range(at: 1))) ?? 0
                    let durSec = max(0.0, centiseconds / 100.0)
                    let token = rNS.substring(with: km.range(at: 2))
                    appendWord(to: &words, time: cursor, endTime: cursor + max(durSec, 0.04), rawToken: token)
                    cursor += durSec
                }
            }

            let strippedAll: String
            if let allTagRx = assAllTagRegex {
                let normNS = normalizedText as NSString
                strippedAll = allTagRx.stringByReplacingMatches(
                    in: normalizedText,
                    range: NSRange(location: 0, length: normNS.length),
                    withTemplate: ""
                )
            } else {
                strippedAll = normalizedText
            }
            let cleaned = strippedAll.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            lines.append(LyricLine(id: lines.count, time: start, endTime: end > start ? end : nil, text: cleaned, words: words))
        }
        return finalizeOrder(lines, mergeBilingual: true)
    }

    // MARK: - SRT / WebVTT (Strictly Line-Synced)

    private static func parseSRT(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let blocks = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let rows = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let arrow = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            let stamp = rows[arrow]
            let parts = stamp.components(separatedBy: "-->")
            guard let start = parts.first else { continue }
            let time = srtTime(start)
            let endPart = parts.count > 1 ? parts[1].split(separator: " ").first.map(String.init) : nil
            let endTime = endPart.map(srtTime)
            let text = rows.dropFirst(arrow + 1).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let cleaned = stripTags(text)
            lines.append(LyricLine(id: lines.count, time: time, endTime: endTime, text: cleaned, words: []))
        }
        return finalizeOrder(lines, mergeBilingual: true)
    }

    // MARK: - KPoe / LyricsPlus JSON (Word-Synced & Line-Synced with Background Vocals + Translation)

    private static func kpoeDouble(_ value: Any?) -> Double? {
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
            let d = num.doubleValue
            return d.isFinite ? d : nil
        }
        if let s = value as? String {
            return Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    static func parseKPoeLyricsJSON(_ raw: String) -> [LyricLine] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let items = root["lyrics"] as? [[String: Any]],
              !items.isEmpty else {
            return []
        }

        var lines: [LyricLine] = []
        lines.reserveCapacity(items.count)

        func appendWord(_ word: LyricWord, isSpaceOnly: Bool, to target: inout [LyricWord]) {
            if isSpaceOnly {
                if !target.isEmpty {
                    target[target.count - 1].trailingSpace = true
                }
                return
            }
            target.append(word)
        }

        for item in items {
            let timeMs = kpoeDouble(item["time"]) ?? 0
            let durMs = kpoeDouble(item["duration"]) ?? 0
            let endMs = kpoeDouble(item["endTime"])
            let startSec = max(0, timeMs / 1000.0)
            let endSec: Double? = durMs > 0
                ? (startSec + durMs / 1000.0)
                : endMs.map { max(startSec, $0 / 1000.0) }

            let element = item["element"] as? [String: Any]
            let rawSinger = (element?["singer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let singer = (rawSinger?.isEmpty == false) ? rawSinger : nil
            let lineIsBG = (element?["isBackground"] as? Bool) ?? (item["isBackground"] as? Bool) ?? false

            let rawTrans = ((item["translation"] as? String) ?? (item["translatedText"] as? String))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let translation = (rawTrans?.isEmpty == false) ? rawTrans : nil

            let rawLineText = ((item["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let syllabus = item["syllabus"] as? [[String: Any]] ?? []

            var mainWords: [LyricWord] = []
            var bgGroups: [[LyricWord]] = []
            var currentBG: [LyricWord] = []

            for syl in syllabus {
                let rawW = (syl["text"] as? String) ?? ""
                let hasTrailingSpace = rawW.hasSuffix(" ") || rawW.hasSuffix("\t")
                let cleanW = rawW.trimmingCharacters(in: .whitespacesAndNewlines)
                let isSpaceOnly = cleanW.isEmpty && !rawW.isEmpty
                if cleanW.isEmpty && !isSpaceOnly { continue }

                let wTimeMs = kpoeDouble(syl["time"]) ?? timeMs
                let wDurMs = kpoeDouble(syl["duration"]) ?? 0
                let wStart = max(0, wTimeMs / 1000.0)
                let wEnd: Double? = wDurMs > 0 ? (wStart + wDurMs / 1000.0) : nil
                let word = LyricWord(time: wStart, endTime: wEnd, text: cleanW, trailingSpace: hasTrailingSpace)

                let sylIsBG = (syl["isBackground"] as? Bool) ?? false
                if sylIsBG && !lineIsBG {
                    appendWord(word, isSpaceOnly: isSpaceOnly, to: &currentBG)
                } else {
                    if !currentBG.isEmpty {
                        bgGroups.append(currentBG)
                        currentBG = []
                    }
                    appendWord(word, isSpaceOnly: isSpaceOnly, to: &mainWords)
                }
            }
            if !currentBG.isEmpty {
                bgGroups.append(currentBG)
            }

            var resolvedRole: LyricAgentRole = {
                if lineIsBG { return .secondary }
                guard let low = singer?.lowercased() else { return .primary }
                if low == "v2" || low == "v2000" { return .secondary }
                if low == "v1000" || low == "both" || low.contains("chorus") { return .chorus }
                return .primary
            }()

            var backgroundLines: [LyricLine] = []
            var finalWords = mainWords
            if finalWords.isEmpty && !bgGroups.isEmpty {
                // Line contains only background syllables — promote them onto the line itself as secondary vocal.
                finalWords = bgGroups.flatMap { $0 }
                resolvedRole = .secondary
            } else if !bgGroups.isEmpty {
                for (bgIdx, group) in bgGroups.enumerated() {
                    let bgText = group.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !bgText.isEmpty else { continue }
                    let bgStart = group.first?.time ?? startSec
                    let bgEnd = group.last?.endTime ?? endSec
                    backgroundLines.append(LyricLine(
                        id: bgIdx,
                        time: bgStart,
                        endTime: bgEnd,
                        text: bgText,
                        words: group,
                        agent: singer ?? "bg",
                        agentRole: .secondary
                    ))
                }
            }

            let finalText: String
            if !finalWords.isEmpty && !backgroundLines.isEmpty {
                let rebuilt = finalWords.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                finalText = rebuilt.isEmpty ? rawLineText : rebuilt
            } else if !rawLineText.isEmpty {
                finalText = rawLineText
            } else {
                finalText = finalWords.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            }

            guard !finalText.isEmpty || !finalWords.isEmpty || !backgroundLines.isEmpty else { continue }
            lines.append(LyricLine(
                id: lines.count,
                time: startSec,
                endTime: endSec,
                text: finalText,
                words: finalWords,
                translation: translation,
                agent: singer ?? (lineIsBG ? "bg" : nil),
                agentRole: resolvedRole,
                backgroundLines: backgroundLines
            ))
        }

        return finalizeOrder(lines, mergeBilingual: false)
    }

    // MARK: - LyricifyLines (`[type:LyricifyLines]` / `[startMs,endMs]text`, Line-Synced with End Times)

    static func parseLyricifyLines(_ raw: String) -> [LyricLine] {
        guard let lineRx = msLineRegex else { return [] }
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rows = normalized.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        var offsetSeconds: Double = 0.0
        var lines: [LyricLine] = []
        lines.reserveCapacity(rows.count)

        for row in rows {
            let trimmed = row.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.lowercased() == "[type:lyricifylines]" { continue }
            let ns = trimmed as NSString
            let fullRange = NSRange(location: 0, length: ns.length)
            if let offMatch = lrcOffsetRegex?.firstMatch(in: trimmed, range: fullRange),
               offMatch.numberOfRanges >= 2,
               let offMs = Double(ns.substring(with: offMatch.range(at: 1))) {
                offsetSeconds = offMs / 1000.0
                continue
            }
            guard let m = lineRx.firstMatch(in: trimmed, range: fullRange),
                  m.numberOfRanges >= 4,
                  let startMs = Double(ns.substring(with: m.range(at: 1))),
                  let endMs = Double(ns.substring(with: m.range(at: 2))) else {
                continue
            }
            let body = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { continue }
            let startSec = max(0, startMs / 1000.0 - offsetSeconds)
            let endSec: Double? = endMs > startMs ? max(startSec, endMs / 1000.0 - offsetSeconds) : nil
            lines.append(LyricLine(id: lines.count, time: startSec, endTime: endSec, text: body, words: []))
        }

        return finalizeOrder(lines, mergeBilingual: true)
    }

    // MARK: - TTML (Spec-Complete W3C / Apple Music Streaming XMLParser + Agent Roles + Container Offsets + CJK/Latin Spacing)

    private static let bareAmpersandRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"&(?!amp;|lt;|gt;|quot;|apos;|#\d+;|#x[0-9a-fA-F]+;)"#,
        options: []
    )

    private static func sanitizeTTMLXML(_ raw: String) -> String {
        let nbspCleaned = raw.replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
        guard nbspCleaned.contains("&"), let rx = bareAmpersandRegex else { return nbspCleaned }
        let ns = nbspCleaned as NSString
        return rx.stringByReplacingMatches(in: nbspCleaned, range: NSRange(location: 0, length: ns.length), withTemplate: "&amp;")
    }

    private static func parseTTML(_ raw: String) -> [LyricLine] {
        let sanitized = sanitizeTTMLXML(raw)
        if let data = sanitized.data(using: .utf8) {
            let delegate = TTMLXMLParserDelegate()
            let parser = XMLParser(data: data)
            parser.shouldProcessNamespaces = false
            parser.delegate = delegate
            if parser.parse(), !delegate.lines.isEmpty {
                let normalized = clearSingleSpanLinesIfNotWordSynced(delegate.lines)
                return finalizeOrder(normalized, mergeBilingual: true)
            }
        }
        let fallback = clearSingleSpanLinesIfNotWordSynced(parseTTMLRegexFallback(sanitized))
        return finalizeOrder(fallback, mergeBilingual: true)
    }

    private static func clearSingleSpanLinesIfNotWordSynced(_ lines: [LyricLine]) -> [LyricLine] {
        guard !hasRealWordLevelSync(lines) else { return lines }
        return lines.map { line in
            if line.words.isEmpty && line.backgroundLines.allSatisfy({ $0.words.isEmpty }) {
                return line
            }
            var copy = line
            copy.words = []
            if !hasRealWordLevelSync(copy.backgroundLines) {
                copy.backgroundLines = copy.backgroundLines.map { bg in
                    var bCopy = bg
                    bCopy.words = []
                    return bCopy
                }
            }
            return copy
        }
    }

    fileprivate enum TTMLTrailingSpaceKind {
        case none
        case newlineIndentation
        case explicitInlineSpace
    }

    fileprivate struct TTMLPendingWord {
        var time: Double
        var endTime: Double?
        var text: String
        var trailingGap: TTMLTrailingSpaceKind
    }

    private static func isCJKNoSpaceScalar(_ u: UnicodeScalar) -> Bool {
        let v = u.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x20000...0x2CEAF).contains(v)
            || (0xF900...0xFAFF).contains(v)
            || (0x3040...0x309F).contains(v)
            || (0x30A0...0x30FF).contains(v)
            || (0x31F0...0x31FF).contains(v)
            || (0xFF65...0xFF9F).contains(v)
            || (0x3000...0x303F).contains(v)
            || (0xFF01...0xFF60).contains(v)
    }

    private static func isLatinOrVietnameseWordToken(_ text: String) -> Bool {
        var hasWordChar = false
        for u in text.unicodeScalars {
            if isCJKNoSpaceScalar(u) { return false }
            if u.properties.isAlphabetic || CharacterSet.decimalDigits.contains(u) {
                hasWordChar = true
            }
        }
        return hasWordChar
    }

    private static func prevBoundaryBlocksSpace(_ prevText: String) -> Bool {
        guard let last = prevText.last else { return true }
        let blocking: Set<Character> = ["-", "–", "—", "/", "(", "[", "{", "“", "‘", "\"", "'", "’", "@", "#"]
        return blocking.contains(last)
    }

    private static func nextBoundaryBlocksSpace(_ nextText: String) -> Bool {
        guard let first = nextText.first else { return true }
        let openingAllowed: Set<Character> = ["(", "[", "{", "“"]
        if openingAllowed.contains(first) { return false }
        let blocking: Set<Character> = [
            ",", ".", "!", "?", ";", ":", "…", ")", "]", "}", "”", "’", "\"", "'",
            "-", "–", "—", "/", "%", "，", "。", "！", "？", "、", "）", "」", "』"
        ]
        if blocking.contains(first) { return true }
        return first.unicodeScalars.allSatisfy { CharacterSet.punctuationCharacters.contains($0) }
    }

    fileprivate static func finalizeTTMLWords(_ pending: [TTMLPendingWord], inferMinifiedWordSpaces: Bool) -> [LyricWord] {
        guard !pending.isEmpty else { return [] }
        var resolved: [LyricWord] = []
        resolved.reserveCapacity(pending.count)

        for idx in pending.indices {
            let item = pending[idx]
            var hasSpace = false
            if idx + 1 < pending.count {
                let nextItem = pending[idx + 1]
                switch item.trailingGap {
                case .explicitInlineSpace:
                    hasSpace = true
                case .newlineIndentation:
                    let prevLastCJK = item.text.unicodeScalars.last.map(isCJKNoSpaceScalar) ?? false
                    let nextFirstCJK = nextItem.text.unicodeScalars.first.map(isCJKNoSpaceScalar) ?? false
                    if prevLastCJK && nextFirstCJK {
                        hasSpace = false
                    } else {
                        hasSpace = !prevBoundaryBlocksSpace(item.text) && !nextBoundaryBlocksSpace(nextItem.text)
                    }
                case .none:
                    hasSpace = false
                }
            }
            resolved.append(LyricWord(time: item.time, endTime: item.endTime, text: item.text, trailingSpace: hasSpace))
        }

        // In `itunes:timing="Word"` TTML where XML omitted inter-span spaces on any adjacent word pair, infer spaces per-pair
        if inferMinifiedWordSpaces, resolved.count >= 2 {
            for idx in 0..<(resolved.count - 1) where !resolved[idx].trailingSpace {
                let lhs = resolved[idx].text
                let rhs = resolved[idx + 1].text
                if isLatinOrVietnameseWordToken(lhs)
                    && isLatinOrVietnameseWordToken(rhs)
                    && !prevBoundaryBlocksSpace(lhs)
                    && !nextBoundaryBlocksSpace(rhs) {
                    resolved[idx].trailingSpace = true
                }
            }
        }

        enforceVietnameseMonosyllableSpaces(&resolved)
        return resolved
    }

    private static let uniqueVietnameseChars: Set<Character> = Set("ăâđêôơưĂÂĐÊÔƠƯ")
    private static let vietnameseConsonantOnsets: Set<Character> = Set("bcdđghklmnpqrstvxBCDĐGHKLMNPQRSTVX")

    fileprivate static func containsUniqueVietnameseDiacritic(_ text: String) -> Bool {
        for ch in text {
            if uniqueVietnameseChars.contains(ch) { return true }
            for sc in ch.unicodeScalars where (0x1EA0...0x1EF9).contains(sc.value) {
                return true
            }
        }
        return false
    }

    /// Vietnamese orthographic words are strictly space-separated monosyllables. When a line is uniquely Vietnamese
    /// and an upstream TTML/KRC/QRC/YRC/ELRC payload omitted whitespace between a letter-ending syllable and a
    /// consonant-onset next syllable (e.g. `"xa"` + `"rời"`), restore `trailingSpace = true` while leaving English
    /// `part="true"` splits, CJK, and vowel-onset Vietnamese melismas (`"ngư"` + `"ời"`) untouched.
    static func enforceVietnameseMonosyllableSpaces(_ words: inout [LyricWord]) {
        guard words.count >= 2,
              words.contains(where: { containsUniqueVietnameseDiacritic($0.text) }) else {
            return
        }
        for idx in 0..<(words.count - 1) where !words[idx].trailingSpace {
            let lhs = words[idx].text
            let rhs = words[idx + 1].text
            guard let lastChar = lhs.last, lastChar.isLetter,
                  let firstChar = rhs.first, vietnameseConsonantOnsets.contains(firstChar),
                  !prevBoundaryBlocksSpace(lhs),
                  !nextBoundaryBlocksSpace(rhs) else {
                continue
            }
            words[idx].trailingSpace = true
        }
    }

    fileprivate static func hasMatchingOuterParentheses(_ s: String) -> (open: Character, close: Character)? {
        guard s.count >= 2, let first = s.first, let last = s.last else { return nil }
        let pair: (Character, Character)?
        if first == "(" && last == ")" {
            pair = ("(", ")")
        } else if first == "（" && last == "）" {
            pair = ("（", "）")
        } else {
            pair = nil
        }
        guard let (openCh, closeCh) = pair else { return nil }
        var depth = 0
        for (idx, ch) in s.enumerated() {
            if ch == openCh {
                depth += 1
            } else if ch == closeCh {
                depth -= 1
                if depth == 0 && idx < s.count - 1 {
                    return nil
                }
            }
        }
        return depth == 0 ? (openCh, closeCh) : nil
    }

    fileprivate static func stripOuterParenthesesFromBackground(text: String, words: [LyricWord]) -> (text: String, words: [LyricWord]) {
        var cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanWords = words
        while let (openCh, closeCh) = hasMatchingOuterParentheses(cleanText) {
            cleanText = String(cleanText.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanWords.isEmpty {
                if cleanWords[0].text.first == openCh {
                    cleanWords[0].text.removeFirst()
                    cleanWords[0].text = cleanWords[0].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleanWords[0].text.isEmpty {
                        cleanWords.removeFirst()
                    }
                }
                if !cleanWords.isEmpty, cleanWords[cleanWords.count - 1].text.last == closeCh {
                    let lastIdx = cleanWords.count - 1
                    cleanWords[lastIdx].text.removeLast()
                    cleanWords[lastIdx].text = cleanWords[lastIdx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if cleanWords[lastIdx].text.isEmpty {
                        cleanWords.removeLast()
                    }
                }
                if !cleanWords.isEmpty {
                    cleanWords[cleanWords.count - 1].trailingSpace = false
                }
            }
        }
        return (cleanText, cleanWords)
    }

    fileprivate static func rebaseParagraphRelativeSpansIfNeeded(
        pBegin: Double?,
        pEnd: Double?,
        words: inout [LyricWord],
        backgroundLines: inout [LyricLine]
    ) {
        guard let pBegin, pBegin >= 1.5 else { return }
        if !words.isEmpty, let firstBegin = words.first?.time, firstBegin < pBegin * 0.5 {
            let maxAllowedSpanEnd: Double = {
                if let pEnd, pEnd > pBegin {
                    return (pEnd - pBegin) + 1.2
                }
                return pBegin * 0.5
            }()
            let allEndsWithinRelativeWindow = words.allSatisfy { w in
                (w.endTime ?? w.time) <= maxAllowedSpanEnd
            }
            if allEndsWithinRelativeWindow {
                for i in words.indices {
                    words[i].time += pBegin
                    if let we = words[i].endTime {
                        words[i].endTime = we + pBegin
                    }
                }
            }
        }

        for bIdx in backgroundLines.indices {
            let bg = backgroundLines[bIdx]
            let maxAllowedSpanEnd: Double = {
                if let pEnd, pEnd > pBegin {
                    return (pEnd - pBegin) + 1.2
                }
                return pBegin * 0.5
            }()
            if bg.time < pBegin * 0.5 && (bg.endTime ?? bg.time) <= maxAllowedSpanEnd {
                backgroundLines[bIdx].time += pBegin
                if let be = backgroundLines[bIdx].endTime {
                    backgroundLines[bIdx].endTime = be + pBegin
                }
                for wIdx in backgroundLines[bIdx].words.indices {
                    backgroundLines[bIdx].words[wIdx].time += pBegin
                    if let we = backgroundLines[bIdx].words[wIdx].endTime {
                        backgroundLines[bIdx].words[wIdx].endTime = we + pBegin
                    }
                }
            }
        }
    }

    fileprivate static func shouldClearSingleSpanAsLineOnly(words: [LyricWord], plainText: String, pStart: Double, pEnd: Double?) -> Bool {
        guard words.count == 1 else { return false }
        guard plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let w = words[0]
        if w.text.contains(" ") || w.text.count >= 4 { return true }
        let startsNearLine = abs(w.time - pStart) <= 0.35
        let endsNearLine: Bool = {
            guard let pEnd else { return true }
            let we = w.endTime ?? pEnd
            return abs(we - pEnd) <= 0.45
        }()
        return startsNearLine && endsNearLine
    }

    private final class TTMLXMLParserDelegate: NSObject, XMLParserDelegate {
        struct DivContainerFrame {
            var tag: String
            var begin: Double?
            var end: Double?
            var isSeq: Bool
            var seqCursor: Double
            var agent: String?
            var isWordTiming: Bool?
        }

        struct PendingParagraph {
            var time: Double?
            var endTime: Double?
            var agent: String?
            var isSeq: Bool
            var seqCursor: Double = 0
            var isWordTiming: Bool
            var pendingWords: [TTMLPendingWord] = []
            var plainText: String = ""
            var translationParts: [String] = []
            var backgroundLines: [LyricLine] = []
        }

        struct SpanFrame {
            var isBackgroundGroup: Bool
            var isTranslation: Bool
            var isRomanization: Bool
            var isSeq: Bool
            var seqCursor: Double = 0
            var beginTime: Double?
            var endTime: Double?
            var buffer: String = ""
            var pendingWords: [TTMLPendingWord] = []
        }

        var lines: [LyricLine] = []
        private var frameRate: Double = 30.0
        private var tickRate: Double = 10_000_000.0
        private var documentIsWordTiming: Bool = false
        private var declaredAgents: [String: LyricAgentRole] = [:]
        private var declaredPersonCount: Int = 0
        private var fallbackPersonOrder: [String] = []
        private var divStack: [DivContainerFrame] = []
        private var currentParagraph: PendingParagraph?
        private var spanStack: [SpanFrame] = []

        private func parseTime(_ raw: String) -> Double {
            LyricParser.clockTime(raw, frameRate: frameRate, tickRate: tickRate)
        }

        private func classifyWhitespace(_ s: String) -> TTMLTrailingSpaceKind {
            guard s.rangeOfCharacter(from: .whitespacesAndNewlines) != nil else { return .none }
            if s.contains("\n") || s.contains("\r") {
                let nonNewlineSpaces = s.unicodeScalars.contains { u in
                    u != "\n" && u != "\r" && !CharacterSet.whitespaces.contains(u)
                }
                if !nonNewlineSpaces {
                    return .newlineIndentation
                }
            }
            return .explicitInlineSpace
        }

        private func promoteTrailingGap(_ existing: inout TTMLTrailingSpaceKind, with incoming: TTMLTrailingSpaceKind) {
            switch incoming {
            case .explicitInlineSpace:
                existing = .explicitInlineSpace
            case .newlineIndentation:
                if existing == .none { existing = .newlineIndentation }
            case .none:
                break
            }
        }

        private func resolveAgentRole(for rawAgent: String?) -> LyricAgentRole {
            guard let id = rawAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                return .primary
            }
            if let declared = declaredAgents[id] ?? declaredAgents[id.lowercased()] {
                return declared
            }
            let low = id.lowercased()
            if low == "v1000" || low == "v2000" || low.contains("group") || low.contains("chorus") || low.contains("choir") {
                return .chorus
            }
            if low == "v1" {
                if !fallbackPersonOrder.contains(low) { fallbackPersonOrder.insert(low, at: 0) }
                return .primary
            }
            if low == "v2" {
                if !fallbackPersonOrder.contains(low) { fallbackPersonOrder.append(low) }
                return .secondary
            }
            if let idx = fallbackPersonOrder.firstIndex(of: low) {
                return idx == 0 ? .primary : .secondary
            }
            fallbackPersonOrder.append(low)
            return fallbackPersonOrder.count == 1 ? .primary : .secondary
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String]
        ) {
            let tag = localName(elementName).lowercased()

            if tag == "tt" {
                if let frRaw = attr("frameRate", in: attributeDict), let fr = Double(frRaw.trimmingCharacters(in: .whitespaces)), fr > 0 {
                    frameRate = fr
                }
                if let multRaw = attr("frameRateMultiplier", in: attributeDict) {
                    let parts = multRaw.split(whereSeparator: \.isWhitespace).compactMap { Double($0) }
                    if parts.count == 2, parts[0] > 0, parts[1] > 0 {
                        frameRate *= (parts[0] / parts[1])
                    }
                }
                if let trRaw = attr("tickRate", in: attributeDict), let tr = Double(trRaw.trimmingCharacters(in: .whitespaces)), tr > 0 {
                    tickRate = tr
                }
                if let timing = attr("timing", in: attributeDict)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    documentIsWordTiming = (timing.caseInsensitiveCompare("word") == .orderedSame)
                }
                return
            }

            if tag == "agent" {
                guard let rawID = attr("id", in: attributeDict)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawID.isEmpty else { return }
                let typeStr = (attr("type", in: attributeDict) ?? "person").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let lowID = rawID.lowercased()
                let role: LyricAgentRole
                if typeStr == "group" || lowID == "v1000" || lowID == "v2000" {
                    role = .chorus
                } else if lowID == "v1" {
                    role = .primary
                    declaredPersonCount = max(declaredPersonCount, 1)
                } else if lowID == "v2" {
                    role = .secondary
                    declaredPersonCount = max(declaredPersonCount, 2)
                } else if typeStr == "person" {
                    role = declaredPersonCount == 0 ? .primary : .secondary
                    declaredPersonCount += 1
                } else {
                    role = declaredPersonCount == 0 ? .primary : .secondary
                }
                declaredAgents[rawID] = role
                declaredAgents[lowID] = role
                return
            }

            if tag == "body" || tag == "div" {
                let rawBegin = attr("begin", in: attributeDict).map(parseTime)
                let rawEnd = attr("end", in: attributeDict).map(parseTime)
                let rawDur = attr("dur", in: attributeDict).map(parseTime)
                let isSeq = (attr("timeContainer", in: attributeDict)?.lowercased() == "seq")
                let timingAttr = attr("timing", in: attributeDict)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let localWordTiming: Bool? = timingAttr.map { $0.caseInsensitiveCompare("word") == .orderedSame }
                let inheritedWordTiming = localWordTiming ?? divStack.last?.isWordTiming

                var resolvedBegin = rawBegin
                var resolvedEnd = rawEnd ?? ((rawBegin != nil && rawDur != nil) ? (rawBegin! + rawDur!) : nil)

                if let parentIdx = divStack.indices.last {
                    let parent = divStack[parentIdx]
                    if parent.isSeq {
                        let base = parent.seqCursor
                        let relStart = rawBegin ?? 0
                        let start = base + relStart
                        let end: Double? = {
                            if let d = rawDur { return start + d }
                            if let e = rawEnd { return e >= start ? e : (base + e) }
                            return nil
                        }()
                        resolvedBegin = start
                        resolvedEnd = end
                        if let end {
                            divStack[parentIdx].seqCursor = end
                        }
                    } else if let pBegin = parent.begin, pBegin >= 1.5, let b = resolvedBegin, b < pBegin * 0.5 {
                        let maxWindow = parent.end.map { ($0 - pBegin) + 1.2 } ?? (pBegin * 0.5)
                        if (resolvedEnd ?? b) <= maxWindow {
                            resolvedBegin = b + pBegin
                            if let e = resolvedEnd { resolvedEnd = e + pBegin }
                        }
                    }
                }

                let divAgent = attr("agent", in: attributeDict) ?? divStack.last?.agent
                divStack.append(DivContainerFrame(
                    tag: tag,
                    begin: resolvedBegin,
                    end: resolvedEnd,
                    isSeq: isSeq,
                    seqCursor: resolvedBegin ?? divStack.last?.begin ?? 0,
                    agent: divAgent?.isEmpty == false ? divAgent : nil,
                    isWordTiming: inheritedWordTiming
                ))
                return
            }

            if tag == "p" {
                let rawBegin = attr("begin", in: attributeDict).map(parseTime)
                let rawEnd = attr("end", in: attributeDict).map(parseTime)
                let rawDur = attr("dur", in: attributeDict).map(parseTime)
                let pIsSeq = (attr("timeContainer", in: attributeDict)?.lowercased() == "seq")
                let pTimingAttr = attr("timing", in: attributeDict)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let pWordTiming = pTimingAttr.map { $0.caseInsensitiveCompare("word") == .orderedSame }
                    ?? divStack.last?.isWordTiming
                    ?? documentIsWordTiming

                var beginTime = rawBegin
                var endTime: Double? = {
                    if let rawEnd { return rawEnd }
                    if let rawDur, let b = rawBegin { return b + rawDur }
                    return nil
                }()

                if let divIdx = divStack.indices.last {
                    let div = divStack[divIdx]
                    if div.isSeq {
                        let base = div.seqCursor
                        if let d = rawDur {
                            let start = base + (rawBegin ?? 0)
                            let end = start + d
                            beginTime = start
                            endTime = end
                            divStack[divIdx].seqCursor = end
                        } else if let e = rawEnd {
                            let b = rawBegin ?? 0
                            if b >= base - 0.05 && base > 0.5 {
                                beginTime = b
                                endTime = e
                                divStack[divIdx].seqCursor = max(base, e)
                            } else {
                                let start = base + b
                                let dur = max(0, e - b)
                                let end = start + dur
                                beginTime = start
                                endTime = end
                                divStack[divIdx].seqCursor = end
                            }
                        } else if beginTime == nil {
                            beginTime = base
                        }
                    } else if let dBegin = div.begin, dBegin >= 1.5, let b = beginTime, b < dBegin * 0.5 {
                        let maxWindow = div.end.map { ($0 - dBegin) + 1.2 } ?? (dBegin * 0.5)
                        if (endTime ?? b) <= maxWindow {
                            beginTime = b + dBegin
                            if let e = endTime { endTime = e + dBegin }
                        }
                    }
                }

                let agentRaw = attr("agent", in: attributeDict) ?? divStack.last?.agent
                currentParagraph = PendingParagraph(
                    time: beginTime,
                    endTime: endTime,
                    agent: agentRaw?.isEmpty == false ? agentRaw : nil,
                    isSeq: pIsSeq,
                    seqCursor: 0,
                    isWordTiming: pWordTiming
                )
                spanStack.removeAll(keepingCapacity: true)
            } else if tag == "span", var para = currentParagraph {
                let role = attr("role", in: attributeDict)?.lowercased() ?? ""
                let spanIsSeq = (attr("timeContainer", in: attributeDict)?.lowercased() == "seq")
                let rawBegin = attr("begin", in: attributeDict).map(parseTime)
                let rawEnd = attr("end", in: attributeDict).map(parseTime)
                let rawDur = attr("dur", in: attributeDict).map(parseTime)

                var beginTime = rawBegin
                var endTime: Double? = {
                    if let rawEnd { return rawEnd }
                    if let rawDur, let b = rawBegin { return b + rawDur }
                    return nil
                }()

                // Handle sequential timeContainer="seq" on parent <p> or parent <span>
                let parentIsSeqSpan = spanStack.last?.isSeq == true
                if parentIsSeqSpan, let sIdx = spanStack.indices.last, (rawBegin != nil || rawEnd != nil || rawDur != nil) {
                    let baseOffset = spanStack[sIdx].beginTime ?? para.time ?? 0
                    let cur = spanStack[sIdx].seqCursor
                    if let d = rawDur {
                        let relStart = cur + (rawBegin ?? 0)
                        let relEnd = relStart + d
                        spanStack[sIdx].seqCursor = relEnd
                        beginTime = baseOffset + relStart
                        endTime = baseOffset + relEnd
                    } else if let e = rawEnd {
                        let b = rawBegin ?? 0
                        if rawBegin == nil || (b < cur - 0.02) {
                            let relStart = cur + b
                            let relEnd = relStart + max(0, e - b)
                            spanStack[sIdx].seqCursor = relEnd
                            beginTime = baseOffset + relStart
                            endTime = baseOffset + relEnd
                        } else if b >= baseOffset - 0.05 && baseOffset >= 0.5 {
                            beginTime = b
                            endTime = e
                            spanStack[sIdx].seqCursor = max(cur, e - baseOffset)
                        } else {
                            beginTime = baseOffset + b
                            endTime = baseOffset + e
                            spanStack[sIdx].seqCursor = max(cur, e)
                        }
                    }
                } else if spanStack.isEmpty && para.isSeq && (rawBegin != nil || rawEnd != nil || rawDur != nil) {
                    let baseOffset = para.time ?? 0
                    let cur = para.seqCursor
                    if let d = rawDur {
                        let relStart = cur + (rawBegin ?? 0)
                        let relEnd = relStart + d
                        para.seqCursor = relEnd
                        beginTime = baseOffset + relStart
                        endTime = baseOffset + relEnd
                    } else if let e = rawEnd {
                        let b = rawBegin ?? 0
                        if rawBegin == nil || (b < cur - 0.02) {
                            let relStart = cur + b
                            let relEnd = relStart + max(0, e - b)
                            para.seqCursor = relEnd
                            beginTime = baseOffset + relStart
                            endTime = baseOffset + relEnd
                        } else if b >= baseOffset - 0.05 && baseOffset >= 0.5 {
                            beginTime = b
                            endTime = e
                            para.seqCursor = max(cur, e - baseOffset)
                        } else {
                            beginTime = baseOffset + b
                            endTime = baseOffset + e
                            para.seqCursor = max(cur, e)
                        }
                    }
                    currentParagraph = para
                }

                spanStack.append(SpanFrame(
                    isBackgroundGroup: role == "x-bg",
                    isTranslation: role.contains("translation"),
                    isRomanization: role.contains("roman"),
                    isSeq: spanIsSeq,
                    seqCursor: 0,
                    beginTime: beginTime,
                    endTime: endTime
                ))
            } else if tag == "br", currentParagraph != nil {
                if !spanStack.isEmpty {
                    let topIdx = spanStack.count - 1
                    spanStack[topIdx].buffer.append(" ")
                    if !spanStack[topIdx].pendingWords.isEmpty {
                        let wIdx = spanStack[topIdx].pendingWords.count - 1
                        spanStack[topIdx].pendingWords[wIdx].trailingGap = .explicitInlineSpace
                    }
                } else {
                    currentParagraph?.plainText.append(" ")
                    if let count = currentParagraph?.pendingWords.count, count > 0 {
                        currentParagraph?.pendingWords[count - 1].trailingGap = .explicitInlineSpace
                    }
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            guard currentParagraph != nil else { return }
            let gapKind = leadingWhitespaceGap(in: string)
            if !spanStack.isEmpty {
                let topIdx = spanStack.count - 1
                spanStack[topIdx].buffer.append(string)
                if gapKind != .none && !spanStack[topIdx].pendingWords.isEmpty {
                    let wIdx = spanStack[topIdx].pendingWords.count - 1
                    promoteTrailingGap(&spanStack[topIdx].pendingWords[wIdx].trailingGap, with: gapKind)
                }
            } else {
                currentParagraph?.plainText.append(string)
                if gapKind != .none, let count = currentParagraph?.pendingWords.count, count > 0 {
                    promoteTrailingGap(&currentParagraph!.pendingWords[count - 1].trailingGap, with: gapKind)
                }
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let tag = localName(elementName).lowercased()
            if tag == "body" || tag == "div" {
                if !divStack.isEmpty {
                    _ = divStack.popLast()
                }
                return
            }

            if tag == "span" {
                guard let frame = spanStack.popLast(), var para = currentParagraph else { return }
                let trimmed = frame.buffer.trimmingCharacters(in: .whitespacesAndNewlines)

                // 1) Skip Apple Music `ttm:role="x-roman"` pronunciation overlays (including nested child spans)
                if frame.isRomanization || spanStack.contains(where: { $0.isRomanization }) {
                    currentParagraph = para
                    return
                }

                // 2) Reconstruct `ttm:role="x-translation"` (including nested word-timed child `<span>` elements!)
                if frame.isTranslation {
                    let finalizedWords = LyricParser.finalizeTTMLWords(frame.pendingWords, inferMinifiedWordSpaces: para.isWordTiming)
                    let reconstructed: String
                    if !finalizedWords.isEmpty {
                        let wordJoined = finalizedWords.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                        reconstructed = trimmed.isEmpty ? wordJoined : (wordJoined.isEmpty ? trimmed : "\(wordJoined) \(trimmed)")
                    } else {
                        reconstructed = trimmed
                    }
                    if !reconstructed.isEmpty {
                        para.translationParts.append(reconstructed)
                    }
                    currentParagraph = para
                    return
                }

                // Route child spans inside `<span ttm:role="x-translation">` directly to that translation frame
                if let transIdx = spanStack.lastIndex(where: { $0.isTranslation }) {
                    appendFinishedChildFrame(frame, trimmed: trimmed, intoSpan: &spanStack[transIdx])
                    currentParagraph = para
                    return
                }

                // 3) Finalize `<span ttm:role="x-bg">` background vocals, stripping outer `(` `)` so UI never renders `((...))`
                if frame.isBackgroundGroup {
                    let finalizedBGWords = LyricParser.finalizeTTMLWords(frame.pendingWords, inferMinifiedWordSpaces: para.isWordTiming)
                    let rawBGText = finalizedBGWords.isEmpty
                        ? trimmed
                        : finalizedBGWords.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                    let stripped = LyricParser.stripOuterParenthesesFromBackground(text: rawBGText, words: finalizedBGWords)
                    if !stripped.text.isEmpty {
                        let bgStart = frame.beginTime ?? stripped.words.first?.time ?? para.time ?? 0
                        let bgEnd = frame.endTime ?? stripped.words.last?.endTime ?? para.endTime
                        var bgWords = stripped.words
                        if LyricParser.shouldClearSingleSpanAsLineOnly(words: bgWords, plainText: "", pStart: bgStart, pEnd: bgEnd) {
                            bgWords = []
                        }
                        let bgLine = LyricLine(
                            id: para.backgroundLines.count,
                            time: bgStart,
                            endTime: bgEnd,
                            text: stripped.text,
                            words: bgWords,
                            agent: para.agent,
                            agentRole: resolveAgentRole(for: para.agent)
                        )
                        para.backgroundLines.append(bgLine)
                    }
                    currentParagraph = para
                    return
                }

                // Route child spans inside `<span ttm:role="x-bg">` directly to that background frame
                if let bgIdx = spanStack.lastIndex(where: { $0.isBackgroundGroup }) {
                    appendFinishedChildFrame(frame, trimmed: trimmed, intoSpan: &spanStack[bgIdx])
                    currentParagraph = para
                    return
                }

                // Route child spans inside generic wrapper spans (e.g. `<span ttm:role="x-word">`) or into `<p>`
                if let parentIdx = spanStack.indices.last {
                    appendFinishedChildFrame(frame, trimmed: trimmed, intoSpan: &spanStack[parentIdx])
                } else {
                    appendFinishedChildFrame(frame, trimmed: trimmed, intoParagraph: &para)
                }
                currentParagraph = para
            } else if tag == "p" {
                guard var para = currentParagraph else { return }
                defer {
                    currentParagraph = nil
                    spanStack.removeAll(keepingCapacity: true)
                }
                var words = LyricParser.finalizeTTMLWords(para.pendingWords, inferMinifiedWordSpaces: para.isWordTiming)
                LyricParser.rebaseParagraphRelativeSpansIfNeeded(
                    pBegin: para.time,
                    pEnd: para.endTime,
                    words: &words,
                    backgroundLines: &para.backgroundLines
                )

                guard let resolvedStart = para.time ?? words.first?.time ?? para.backgroundLines.first?.time else {
                    return
                }
                let resolvedEnd = para.endTime ?? words.last?.endTime ?? para.backgroundLines.last?.endTime
                if let pEnd = resolvedEnd,
                   let divIdx = divStack.indices.last,
                   divStack[divIdx].isSeq,
                   pEnd > divStack[divIdx].seqCursor {
                    divStack[divIdx].seqCursor = pEnd
                }

                let text = words.isEmpty
                    ? para.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                    : words.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }

                if LyricParser.shouldClearSingleSpanAsLineOnly(words: words, plainText: para.plainText, pStart: resolvedStart, pEnd: resolvedEnd) {
                    words = []
                }

                let translation = para.translationParts.isEmpty ? nil : para.translationParts.joined(separator: " ")
                let role = resolveAgentRole(for: para.agent)
                lines.append(
                    LyricLine(
                        id: lines.count,
                        time: resolvedStart,
                        endTime: resolvedEnd,
                        text: text,
                        words: words,
                        translation: translation,
                        agent: para.agent,
                        agentRole: role,
                        backgroundLines: para.backgroundLines
                    )
                )
            }
        }

        private func leadingWhitespaceGap(in raw: String) -> TTMLTrailingSpaceKind {
            var prefix = ""
            for ch in raw {
                if ch.isWhitespace || ch.isNewline {
                    prefix.append(ch)
                } else {
                    break
                }
            }
            return prefix.isEmpty ? .none : classifyWhitespace(prefix)
        }

        private func trailingWhitespaceGap(in raw: String) -> TTMLTrailingSpaceKind {
            var suffix = ""
            for ch in raw.reversed() {
                if ch.isWhitespace || ch.isNewline {
                    suffix.append(ch)
                } else {
                    break
                }
            }
            return suffix.isEmpty ? .none : classifyWhitespace(suffix)
        }

        private func appendFinishedChildFrame(_ frame: SpanFrame, trimmed: String, intoSpan parent: inout SpanFrame) {
            var words = parent.pendingWords
            var buf = parent.buffer
            appendFinishedChildFrame(frame, trimmed: trimmed, into: &words, fallbackBuffer: &buf)
            parent.pendingWords = words
            parent.buffer = buf
        }

        private func appendFinishedChildFrame(_ frame: SpanFrame, trimmed: String, intoParagraph para: inout PendingParagraph) {
            var words = para.pendingWords
            var buf = para.plainText
            appendFinishedChildFrame(frame, trimmed: trimmed, into: &words, fallbackBuffer: &buf)
            para.pendingWords = words
            para.plainText = buf
        }

        private func appendFinishedChildFrame(
            _ frame: SpanFrame,
            trimmed: String,
            into targetWords: inout [TTMLPendingWord],
            fallbackBuffer: inout String
        ) {
            if !frame.pendingWords.isEmpty {
                let leadGap = leadingWhitespaceGap(in: frame.buffer)
                if leadGap != .none, !targetWords.isEmpty {
                    promoteTrailingGap(&targetWords[targetWords.count - 1].trailingGap, with: leadGap)
                }
                targetWords.append(contentsOf: frame.pendingWords)
                return
            }

            if let wBegin = frame.beginTime, !trimmed.isEmpty {
                let leadGap = leadingWhitespaceGap(in: frame.buffer)
                if leadGap != .none, !targetWords.isEmpty {
                    promoteTrailingGap(&targetWords[targetWords.count - 1].trailingGap, with: leadGap)
                }
                let trailGap = trailingWhitespaceGap(in: frame.buffer)
                targetWords.append(TTMLPendingWord(
                    time: wBegin,
                    endTime: frame.endTime,
                    text: trimmed,
                    trailingGap: trailGap
                ))
            } else if !frame.buffer.isEmpty {
                let gap = classifyWhitespace(frame.buffer)
                if gap != .none, !targetWords.isEmpty {
                    promoteTrailingGap(&targetWords[targetWords.count - 1].trailingGap, with: gap)
                }
                fallbackBuffer.append(frame.buffer)
            }
        }

        private func localName(_ raw: String) -> String {
            raw.split(separator: ":").last.map(String.init) ?? raw
        }

        private func attr(_ keyLocal: String, in dict: [String: String]) -> String? {
            if let exact = dict[keyLocal] { return exact }
            for (k, v) in dict where localName(k).caseInsensitiveCompare(keyLocal) == .orderedSame {
                return v
            }
            return nil
        }
    }

    private static func parseTTMLRegexFallback(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let ns = raw as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        var frameRate: Double = 30.0
        var tickRate: Double = 10_000_000.0
        var isWordTiming = false
        if let ttRx = ttmlTTOpenRegex,
           let ttMatch = ttRx.firstMatch(in: raw, range: fullRange), ttMatch.numberOfRanges >= 2 {
            let ttAttrs = ns.substring(with: ttMatch.range(at: 1))
            if let frStr = xmlAttr("frameRate", in: ttAttrs), let fr = Double(frStr), fr > 0 { frameRate = fr }
            if let trStr = xmlAttr("tickRate", in: ttAttrs), let tr = Double(trStr), tr > 0 { tickRate = tr }
            if let timing = xmlAttr("timing", in: ttAttrs), timing.caseInsensitiveCompare("word") == .orderedSame {
                isWordTiming = true
            }
        }

        var declaredAgents: [String: LyricAgentRole] = [:]
        var personCount = 0
        if let agRx = ttmlAgentRegex {
            for am in agRx.matches(in: raw, range: fullRange) where am.numberOfRanges >= 2 {
                let aAttrs = ns.substring(with: am.range(at: 1))
                guard let id = xmlAttr("id", in: aAttrs)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { continue }
                let t = (xmlAttr("type", in: aAttrs) ?? "person").lowercased()
                let low = id.lowercased()
                let role: LyricAgentRole
                if t == "group" || low == "v1000" || low == "v2000" {
                    role = .chorus
                } else if low == "v1" {
                    role = .primary
                    personCount = max(personCount, 1)
                } else if low == "v2" {
                    role = .secondary
                    personCount = max(personCount, 2)
                } else {
                    role = personCount == 0 ? .primary : .secondary
                    personCount += 1
                }
                declaredAgents[id] = role
                declaredAgents[low] = role
            }
        }
        var fallbackPersons: [String] = []
        func resolveRole(_ rawAgent: String?) -> LyricAgentRole {
            guard let id = rawAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return .primary }
            if let hit = declaredAgents[id] ?? declaredAgents[id.lowercased()] { return hit }
            let low = id.lowercased()
            if low == "v1000" || low == "v2000" || low.contains("group") || low.contains("chorus") { return .chorus }
            if low == "v1" { return .primary }
            if low == "v2" { return .secondary }
            if let idx = fallbackPersons.firstIndex(of: low) { return idx == 0 ? .primary : .secondary }
            fallbackPersons.append(low)
            return fallbackPersons.count == 1 ? .primary : .secondary
        }

        func parseT(_ s: String) -> Double {
            clockTime(s, frameRate: frameRate, tickRate: tickRate)
        }

        guard let regex = ttmlParagraphRegex else {
            return []
        }
        let matches = regex.matches(in: raw, range: fullRange)
        let wordRegex = ttmlSpanRegex

        for match in matches where match.numberOfRanges >= 3 {
            let attrs = ns.substring(with: match.range(at: 1))
            let beginStr = xmlAttr("begin", in: attrs)
            let endStr = xmlAttr("end", in: attrs)
            let durStr = xmlAttr("dur", in: attrs)
            let agent = xmlAttr("agent", in: attrs)
            let rawInner = ns.substring(with: match.range(at: 2))

            var pendingWords: [TTMLPendingWord] = []
            var translationParts: [String] = []
            var backgroundLines: [LyricLine] = []
            var primaryInner = rawInner

            if let wordRegex {
                let innerNS = rawInner as NSString
                let wordMatches = wordRegex.matches(in: rawInner, range: NSRange(location: 0, length: innerNS.length))
                for (wIdx, wm) in wordMatches.enumerated() where wm.numberOfRanges >= 3 {
                    let wAttrs = innerNS.substring(with: wm.range(at: 1))
                    let rawSpanText = stripTags(innerNS.substring(with: wm.range(at: 2)))
                    let wBody = rawSpanText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let role = xmlAttr("role", in: wAttrs)?.lowercased() {
                        if role.contains("translation") {
                            if !wBody.isEmpty { translationParts.append(wBody) }
                            primaryInner = primaryInner.replacingOccurrences(of: innerNS.substring(with: wm.range), with: "")
                            continue
                        }
                        if role.contains("roman") {
                            primaryInner = primaryInner.replacingOccurrences(of: innerNS.substring(with: wm.range), with: "")
                            continue
                        }
                        if role == "x-bg" {
                            let stripped = stripOuterParenthesesFromBackground(text: wBody, words: [])
                            if !stripped.text.isEmpty {
                                let bs = xmlAttr("begin", in: wAttrs).map(parseT) ?? beginStr.map(parseT) ?? 0
                                let be = xmlAttr("end", in: wAttrs).map(parseT) ?? xmlAttr("dur", in: wAttrs).map { bs + parseT($0) }
                                backgroundLines.append(LyricLine(
                                    id: backgroundLines.count,
                                    time: bs,
                                    endTime: be,
                                    text: stripped.text,
                                    words: [],
                                    agent: agent,
                                    agentRole: resolveRole(agent)
                                ))
                            }
                            primaryInner = primaryInner.replacingOccurrences(of: innerNS.substring(with: wm.range), with: "")
                            continue
                        }
                    }
                    guard let wBegin = xmlAttr("begin", in: wAttrs), !wBody.isEmpty else { continue }
                    let wStart = parseT(wBegin)
                    let wEnd = xmlAttr("end", in: wAttrs).map(parseT) ?? xmlAttr("dur", in: wAttrs).map { wStart + parseT($0) }
                    if rawSpanText.first?.isWhitespace == true, !pendingWords.isEmpty {
                        pendingWords[pendingWords.count - 1].trailingGap = .explicitInlineSpace
                    }
                    let afterLoc = wm.range.location + wm.range.length
                    var gapKind: TTMLTrailingSpaceKind = (rawSpanText.last?.isWhitespace == true) ? .explicitInlineSpace : .none
                    if gapKind == .none, afterLoc < innerNS.length, wIdx + 1 < wordMatches.count {
                        let nextStart = wordMatches[wIdx + 1].range.location
                        if nextStart > afterLoc {
                            let interText = innerNS.substring(with: NSRange(location: afterLoc, length: nextStart - afterLoc))
                            if interText.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
                                gapKind = (interText.contains("\n") || interText.contains("\r")) ? .newlineIndentation : .explicitInlineSpace
                            }
                        }
                    }
                    pendingWords.append(TTMLPendingWord(time: wStart, endTime: wEnd, text: wBody, trailingGap: gapKind))
                }
            }

            var words = finalizeTTMLWords(pendingWords, inferMinifiedWordSpaces: isWordTiming)
            let pBegin = beginStr.map(parseT)
            let pEnd = endStr.map(parseT) ?? ((pBegin != nil && durStr != nil) ? (pBegin! + parseT(durStr!)) : nil)
            rebaseParagraphRelativeSpansIfNeeded(pBegin: pBegin, pEnd: pEnd, words: &words, backgroundLines: &backgroundLines)

            guard let time = pBegin ?? words.first?.time ?? backgroundLines.first?.time else { continue }
            let endTime = pEnd ?? words.last?.endTime ?? backgroundLines.last?.endTime
            let text = words.isEmpty
                ? stripTags(primaryInner).trimmingCharacters(in: .whitespacesAndNewlines)
                : words.map(\.displaySegment).joined().trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if shouldClearSingleSpanAsLineOnly(words: words, plainText: "", pStart: time, pEnd: endTime) {
                words = []
            }
            let translation = translationParts.isEmpty ? nil : translationParts.joined(separator: " ")
            lines.append(LyricLine(
                id: lines.count,
                time: time,
                endTime: endTime,
                text: text,
                words: words,
                translation: translation,
                agent: agent,
                agentRole: resolveRole(agent),
                backgroundLines: backgroundLines
            ))
        }
        return lines
    }

    // MARK: - Cross-Provider Word-Timing Fusion (Upgrades Line-Only Apple TTML with Word Spans while Preserving Clean Orthography & Duets)

    static func fuseWordTimingsIntoLineTTML(ttmlLines: [LyricLine], wordLines: [LyricLine]) -> [LyricLine]? {
        guard !ttmlLines.isEmpty, !wordLines.isEmpty else { return nil }

        // 1) Only run when `ttmlLines` has < 20% word-timed lines and `wordLines` has >= 40% word-timed lines
        let ttmlWordCount = ttmlLines.filter { $0.words.count >= 2 }.count
        let peerWordCount = wordLines.filter { $0.words.count >= 2 }.count
        guard Double(ttmlWordCount) / Double(ttmlLines.count) < 0.20,
              Double(peerWordCount) / Double(wordLines.count) >= 0.40 else {
            return nil
        }

        func normalizedWordTokens(_ raw: String) -> [String] {
            let primaryLine = raw.components(separatedBy: "\n").first ?? raw
            let folded = primaryLine
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
                .replacingOccurrences(of: "đ", with: "d")
                .replacingOccurrences(of: "Đ", with: "d")
            var tokens: [String] = []
            var currentRun = ""
            for scalar in folded.unicodeScalars {
                if isCJKNoSpaceScalar(scalar) {
                    if !currentRun.isEmpty {
                        tokens.append(currentRun)
                        currentRun.removeAll(keepingCapacity: true)
                    }
                    if !CharacterSet.punctuationCharacters.contains(scalar) && !CharacterSet.whitespacesAndNewlines.contains(scalar) {
                        tokens.append(String(scalar))
                    }
                } else if CharacterSet.alphanumerics.contains(scalar) {
                    currentRun.unicodeScalars.append(scalar)
                } else if !currentRun.isEmpty {
                    tokens.append(currentRun)
                    currentRun.removeAll(keepingCapacity: true)
                }
            }
            if !currentRun.isEmpty {
                tokens.append(currentRun)
            }
            return tokens
        }

        func multisetTokenF1(_ lhs: [String], _ rhs: [String]) -> Double {
            guard !lhs.isEmpty, !rhs.isEmpty else { return 0 }
            var counts: [String: Int] = [:]
            for t in lhs { counts[t, default: 0] += 1 }
            var inter = 0
            for t in rhs {
                if let c = counts[t], c > 0 {
                    inter += 1
                    counts[t] = c - 1
                }
            }
            return inter > 0 ? (2.0 * Double(inter) / Double(lhs.count + rhs.count)) : 0
        }

        let ttmlTokenized = ttmlLines.map { normalizedWordTokens($0.text) }
        let wordTokenized = wordLines.map { normalizedWordTokens($0.text) }
        let ttmlKeys = ttmlTokenized.map { $0.joined(separator: " ") }
        let wordKeys = wordTokenized.map { $0.joined(separator: " ") }

        var ttmlKeyCounts: [String: Int] = [:]
        for k in ttmlKeys where !k.isEmpty { ttmlKeyCounts[k, default: 0] += 1 }
        var wordKeyCounts: [String: Int] = [:]
        for k in wordKeys where !k.isEmpty { wordKeyCounts[k, default: 0] += 1 }

        // 2) Collect unique non-repeated anchor lines (>= 3 normalized tokens, occurring exactly once in both, token F1 >= 0.80)
        var usedAnchorWordIndices: Set<Int> = []
        var anchorDeltas: [Double] = []

        for tIdx in ttmlLines.indices {
            let tTokens = ttmlTokenized[tIdx]
            let tKey = ttmlKeys[tIdx]
            guard tTokens.count >= 3, ttmlKeyCounts[tKey] == 1 else { continue }

            var bestMatch: (wIdx: Int, f1: Double, timeDiff: Double)?
            for wIdx in wordLines.indices where !usedAnchorWordIndices.contains(wIdx) {
                let wTokens = wordTokenized[wIdx]
                let wKey = wordKeys[wIdx]
                guard wTokens.count >= 3, wordKeyCounts[wKey] == 1 else { continue }
                let f1 = multisetTokenF1(tTokens, wTokens)
                guard f1 >= 0.80 else { continue }
                let diff = abs(wordLines[wIdx].time - ttmlLines[tIdx].time)
                if bestMatch == nil || f1 > bestMatch!.f1 + 0.01 || (abs(f1 - bestMatch!.f1) <= 0.01 && diff < bestMatch!.timeDiff) {
                    bestMatch = (wIdx, f1, diff)
                }
            }
            if let hit = bestMatch {
                usedAnchorWordIndices.insert(hit.wIdx)
                anchorDeltas.append(wordLines[hit.wIdx].time - ttmlLines[tIdx].time)
            }
        }

        // 3) Require >= 3 anchors (or >= 2 if ttmlLines.count < 8), abs(deltaMedian) <= 6.0, MAD <= 0.65
        let minAnchors = ttmlLines.count < 8 ? 2 : 3
        guard anchorDeltas.count >= minAnchors else { return nil }

        func medianValue(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            let mid = sorted.count / 2
            return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) * 0.5
        }

        let deltaMedian = medianValue(anchorDeltas)
        guard abs(deltaMedian) <= 6.0 else { return nil }
        let mad = medianValue(anchorDeltas.map { abs($0 - deltaMedian) })
        guard mad <= 0.65 else { return nil }

        // 4) Match lines monotonically (wordIdx > lastMatchedWordIdx) within abs((wordLine.time - deltaMedian) - ttmlLine.time) <= 1.25 and tokenF1 >= 0.68
        var upgradedLines: [LyricLine] = []
        upgradedLines.reserveCapacity(ttmlLines.count)
        var lastMatchedWordIdx = -1
        var vocalLinesCount = 0
        var vocalLinesWithWordsCount = 0

        for tIdx in ttmlLines.indices {
            let ttmlLine = ttmlLines[tIdx]
            let tTokens = ttmlTokenized[tIdx]
            let isVocalLine = !tTokens.isEmpty
            if isVocalLine { vocalLinesCount += 1 }

            if ttmlLine.words.count >= 2 {
                if isVocalLine { vocalLinesWithWordsCount += 1 }
                upgradedLines.append(ttmlLine)
                continue
            }

            guard isVocalLine else {
                upgradedLines.append(ttmlLine)
                continue
            }

            var bestCandidate: (wIdx: Int, f1: Double, score: Double)?
            let searchStart = lastMatchedWordIdx + 1
            if searchStart < wordLines.count {
                for wIdx in searchStart..<wordLines.count {
                    let wLine = wordLines[wIdx]
                    guard wLine.words.count >= 2 else { continue }
                    let shiftedDiff = (wLine.time - deltaMedian) - ttmlLine.time
                    if shiftedDiff > 1.25 && wLine.time - deltaMedian > ttmlLine.time + 2.5 {
                        break
                    }
                    guard abs(shiftedDiff) <= 1.25 else { continue }
                    let f1 = multisetTokenF1(tTokens, wordTokenized[wIdx])
                    guard f1 >= 0.68 else { continue }
                    let score = f1 - 0.14 * abs(shiftedDiff)
                    if bestCandidate == nil || score > bestCandidate!.score {
                        bestCandidate = (wIdx, f1, score)
                    }
                }
            }

            guard let match = bestCandidate else {
                upgradedLines.append(ttmlLine)
                continue
            }
            lastMatchedWordIdx = match.wIdx
            let peerLine = wordLines[match.wIdx]
            let srcWords = peerLine.words

            // 5) Map word [time, endTime] with bounded scale guard (0.75...1.32, else s = 1.0) + next-line clamp + orthography projection
            let wordFirstStart = srcWords[0].time
            let lastSrc = srcWords[srcWords.count - 1]
            let wordLastEnd = max(wordFirstStart + 0.25, lastSrc.endTime ?? (lastSrc.time + 0.30))
            let wordSpan = max(0.25, wordLastEnd - wordFirstStart)
            let rawTTMLEnd = ttmlLine.endTime ?? (ttmlLine.time + wordSpan)
            let ttmlSpan = rawTTMLEnd - ttmlLine.time
            let rawScale = ttmlSpan / wordSpan
            let scale: Double = (rawScale >= 0.75 && rawScale <= 1.32) ? rawScale : 1.0

            let nextTTMLLineTime: Double? = (tIdx + 1 < ttmlLines.count) ? ttmlLines[tIdx + 1].time : nil
            let maxClampEnd: Double = nextTTMLLineTime.map { max(ttmlLine.time + 0.12, $0 - 0.04) } ?? Double.greatestFiniteMagnitude

            func mapTime(_ t: Double) -> Double {
                let mapped = ttmlLine.time + (t - wordFirstStart) * scale
                return min(max(ttmlLine.time, mapped), maxClampEnd)
            }

            let mappedSrcIntervals: [(start: Double, end: Double, weight: Int)] = srcWords.enumerated().map { idx, w in
                let rawEnd = w.endTime ?? (idx + 1 < srcWords.count ? srcWords[idx + 1].time : wordLastEnd)
                let s0 = mapTime(w.time)
                let s1 = max(min(maxClampEnd, s0 + 0.04), mapTime(max(w.time + 0.04, rawEnd)))
                return (s0, s1, max(1, w.text.count))
            }

            let ttmlPrimaryText = (ttmlLine.text.components(separatedBy: "\n").first ?? ttmlLine.text)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let whitespaceTokens = ttmlPrimaryText.split(whereSeparator: \.isWhitespace).map(String.init)
            let hasCJK = ttmlPrimaryText.unicodeScalars.contains(where: isCJKNoSpaceScalar)

            let fusedWords: [LyricWord]
            if match.f1 >= 0.92 && !hasCJK && whitespaceTokens.count == srcWords.count {
                // Direct 1-to-1 word correspondence while preserving Apple Music's exact Vietnamese/Latin orthography
                fusedWords = whitespaceTokens.enumerated().map { idx, tok in
                    let iv = mappedSrcIntervals[idx]
                    return LyricWord(
                        time: iv.start,
                        endTime: iv.end,
                        text: tok,
                        trailingSpace: idx < whitespaceTokens.count - 1
                    )
                }
            } else if match.f1 >= 0.92 && hasCJK {
                fusedWords = srcWords.enumerated().map { idx, sw in
                    let iv = mappedSrcIntervals[idx]
                    return LyricWord(time: iv.start, endTime: iv.end, text: sw.text, trailingSpace: sw.trailingSpace)
                }
            } else {
                // Project cumulative character-time curve onto `ttmlLine.text`'s tokens so Apple Music's clean orthography is preserved!
                let targetTokens: [(text: String, trailingSpace: Bool)] = {
                    if hasCJK && whitespaceTokens.count <= 1 {
                        let chars = Array(ttmlPrimaryText).map(String.init)
                        return chars.map { ($0, false) }
                    }
                    return whitespaceTokens.enumerated().map { ($0.element, $0.offset < whitespaceTokens.count - 1) }
                }()

                let totalSrcWeight = Double(max(1, mappedSrcIntervals.reduce(0) { $0 + $1.weight }))
                var srcSegments: [(f0: Double, f1: Double, t0: Double, t1: Double)] = []
                srcSegments.reserveCapacity(mappedSrcIntervals.count)
                var accSrc = 0.0
                for iv in mappedSrcIntervals {
                    let f0 = accSrc / totalSrcWeight
                    accSrc += Double(iv.weight)
                    let f1 = accSrc / totalSrcWeight
                    srcSegments.append((f0, f1, iv.start, iv.end))
                }

                func projectStart(at frac: Double) -> Double {
                    let f = min(max(frac, 0), 1)
                    for seg in srcSegments where f <= seg.f1 + 1e-7 {
                        let span = max(1e-6, seg.f1 - seg.f0)
                        let local = min(max((f - seg.f0) / span, 0), 1)
                        return seg.t0 + (seg.t1 - seg.t0) * local
                    }
                    return srcSegments.last?.t1 ?? ttmlLine.time
                }

                func projectEnd(at frac: Double) -> Double {
                    let f = min(max(frac, 0), 1)
                    for seg in srcSegments where f < seg.f1 - 1e-7 {
                        let span = max(1e-6, seg.f1 - seg.f0)
                        let local = min(max((f - seg.f0) / span, 0), 1)
                        return seg.t0 + (seg.t1 - seg.t0) * local
                    }
                    if let exact = srcSegments.last(where: { abs(f - $0.f1) <= 1e-5 }) {
                        return exact.t1
                    }
                    return srcSegments.last?.t1 ?? rawTTMLEnd
                }

                let totalTgtWeight = Double(max(1, targetTokens.reduce(0) { $0 + max(1, $1.text.count) }))
                var accTgt = 0.0
                var projected: [LyricWord] = []
                projected.reserveCapacity(targetTokens.count)
                for tok in targetTokens {
                    let f0 = accTgt / totalTgtWeight
                    accTgt += Double(max(1, tok.text.count))
                    let f1 = accTgt / totalTgtWeight
                    let t0 = min(maxClampEnd, max(projected.last?.time ?? ttmlLine.time, projectStart(at: f0)))
                    let t1 = min(maxClampEnd, max(t0 + 0.04, projectEnd(at: f1)))
                    projected.append(LyricWord(time: t0, endTime: t1, text: tok.text, trailingSpace: tok.trailingSpace))
                }
                fusedWords = projected
            }

            if fusedWords.count >= 2 {
                vocalLinesWithWordsCount += 1
                var updated = ttmlLine
                updated.words = fusedWords
                if let lastEnd = fusedWords.last?.endTime {
                    if let curEnd = updated.endTime {
                        updated.endTime = min(maxClampEnd, max(curEnd, lastEnd))
                    } else {
                        updated.endTime = min(maxClampEnd, lastEnd)
                    }
                }
                upgradedLines.append(updated)
            } else {
                upgradedLines.append(ttmlLine)
            }
        }

        guard vocalLinesCount > 0,
              Double(vocalLinesWithWordsCount) / Double(vocalLinesCount) >= 0.45,
              hasRealWordLevelSync(upgradedLines) else {
            return nil
        }
        return upgradedLines
    }

    // MARK: - Ordering, End-Time Resolution & Bilingual Merge

    private static func appendWord(to words: inout [LyricWord], time: Double, endTime: Double?, rawToken: String) {
        let hasLeading = rawToken.first?.isWhitespace ?? false
        let hasTrailing = rawToken.last?.isWhitespace ?? false
        if hasLeading && !words.isEmpty {
            words[words.count - 1].trailingSpace = true
        }
        let clean = rawToken.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        words.append(LyricWord(time: time, endTime: endTime, text: clean, trailingSpace: hasTrailing))
    }

    private static func resolveWordEndTimes(_ words: [LyricWord], lineEnd: Double) -> [LyricWord] {
        var resolved: [LyricWord] = words.enumerated().map { wIdx, w in
            if let existingEnd = w.endTime, existingEnd > w.time {
                return w
            }
            let fallbackEnd = wIdx + 1 < words.count ? words[wIdx + 1].time : lineEnd
            return LyricWord(time: w.time, endTime: max(w.time + 0.08, fallbackEnd), text: w.text, trailingSpace: w.trailingSpace)
        }
        enforceVietnameseMonosyllableSpaces(&resolved)
        return resolved
    }

    private static func finalizeOrder(_ raw: [LyricLine], mergeBilingual: Bool) -> [LyricLine] {
        let sorted = raw.sorted { $0.time < $1.time }
        var merged: [LyricLine] = []
        merged.reserveCapacity(sorted.count)

        for line in sorted {
            let sameOrUnassignedAgent = (line.agent == nil || merged.last?.agent == nil || line.agent == merged.last?.agent)
            if mergeBilingual,
               sameOrUnassignedAgent,
               var prev = merged.last,
               abs(prev.time - line.time) < 0.02,
               prev.translation == nil,
               prev.text != line.text,
               line.words.isEmpty {
                prev.translation = line.text
                merged[merged.count - 1] = prev
            } else {
                merged.append(line)
            }
        }

        return merged.enumerated().map { idx, line in
            let nextTime = idx + 1 < merged.count ? merged[idx + 1].time : (line.endTime ?? (line.time + 3.5))
            let resolvedEnd = line.endTime ?? max(line.time + 0.4, nextTime)
            let resolvedWords = resolveWordEndTimes(line.words, lineEnd: resolvedEnd)
            let resolvedBG: [LyricLine] = line.backgroundLines.enumerated().map { bgIdx, bg in
                let bgEnd = bg.endTime ?? max(bg.time + 0.35, resolvedEnd)
                return LyricLine(
                    id: bgIdx,
                    time: bg.time,
                    endTime: bgEnd,
                    text: bg.text,
                    words: resolveWordEndTimes(bg.words, lineEnd: bgEnd),
                    translation: bg.translation,
                    agent: bg.agent,
                    agentRole: bg.agentRole
                )
            }
            return LyricLine(
                id: idx,
                time: line.time,
                endTime: resolvedEnd,
                text: line.text,
                words: resolvedWords,
                translation: line.translation,
                agent: line.agent,
                agentRole: line.agentRole,
                backgroundLines: resolvedBG
            )
        }
    }

    private static func parseTimestamp(ns: NSString, mRange: NSRange, sRange: NSRange, fRange: NSRange) -> Double {
        let minutes = double(ns.substring(with: mRange))
        let seconds = double(ns.substring(with: sRange))
        var fraction = 0.0
        if fRange.location != NSNotFound {
            let frac = ns.substring(with: fRange)
            let scale = pow(10.0, Double(frac.count))
            fraction = double(frac) / scale
        }
        return minutes * 60 + seconds + fraction
    }

    private static func xmlAttr(_ name: String, in text: String) -> String? {
        let localKey = (name.split(separator: ":").last.map(String.init) ?? name).lowercased()
        let regex: NSRegularExpression?
        if let cached = xmlAttrRegexByKey[localKey] {
            regex = cached
        } else {
            let pattern = #"(?:^|\s)(?:[A-Za-z0-9_]+:)?"# + NSRegularExpression.escapedPattern(for: localKey) + #"\s*=\s*["']([^"']+)["']"#
            regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
        guard let regex else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func srtTime(_ raw: String) -> Double {
        clockTime(raw)
    }

    static func clockTime(_ raw: String, frameRate: Double = 30, tickRate: Double = 10_000_000) -> Double {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty else { return 0 }
        if cleaned.hasSuffix("ms"), let value = Double(cleaned.dropLast(2)) {
            return value / 1000.0
        }
        if cleaned.hasSuffix("t"), let value = Double(cleaned.dropLast()) {
            return value / max(1.0, tickRate)
        }
        if cleaned.hasSuffix("f"), let value = Double(cleaned.dropLast()) {
            return value / max(1.0, frameRate)
        }
        if cleaned.hasSuffix("s"), let value = Double(cleaned.dropLast()) {
            return value
        }
        if cleaned.hasSuffix("m"), let value = Double(cleaned.dropLast()) {
            return value * 60.0
        }
        if cleaned.hasSuffix("h"), let value = Double(cleaned.dropLast()) {
            return value * 3600.0
        }
        let pieces = cleaned.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        if pieces.count == 4 {
            return double(pieces[0]) * 3600.0 + double(pieces[1]) * 60.0 + double(pieces[2]) + double(pieces[3]) / max(1.0, frameRate)
        }
        if pieces.count == 3 {
            return double(pieces[0]) * 3600.0 + double(pieces[1]) * 60.0 + double(pieces[2])
        }
        if pieces.count == 2 {
            return double(pieces[0]) * 60.0 + double(pieces[1])
        }
        return double(cleaned)
    }

    private static func double(_ raw: String) -> Double {
        Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }

    private static func stripTags(_ raw: String) -> String {
        let stripped: String
        if let rx = stripTagsRegex {
            let ns = raw as NSString
            stripped = rx.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        } else {
            stripped = raw
        }
        return stripped
            .replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}

enum AudioEQBands {
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
}

enum SleepFade {
    static func gain(now: Date, fadeStarted: Date?, window: TimeInterval = 60) -> Float {
        guard let fadeStarted else { return 1 }
        let elapsed = now.timeIntervalSince(fadeStarted)
        if elapsed <= 0 { return 1 }
        if elapsed >= window { return 0 }
        return Float(1 - elapsed / window)
    }
}

// MARK: - 1-Millisecond Streaming Binary-Seek Embedded Lyrics Reader (ID3v2, FLAC, MP4/M4A/ALAC, OGG, Lyrics3v2, APEv2)

enum FastEmbeddedLyricReader {
    /// Reads embedded lyrics from a local audio file in < 2ms EVEN on 100MB lossless files with multi-megabyte cover art!
    /// Uses true FileHandle container-box seeking (skips APIC / PICTURE / mdat / covr payloads in 0.01ms without loading into RAM).
    static func readLocal(url: URL) -> String? {
        guard url.isFileURL else { return nil }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let fh = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? fh.close() }

        let fileSize = UInt64(max(0, (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
        guard let magic = try? fh.read(upToCount: 16), magic.count >= 4 else { return nil }

        // 1) MP3 / AIFF / ID3v2.2 / v2.3 / v2.4: seek directly past multi-MB APIC artwork frames!
        if magic[0] == 0x49, magic[1] == 0x44, magic[2] == 0x33 { // "ID3"
            if let found = walkLocalID3v2(fh: fh, header10: Data(magic.prefix(10)), fileSize: fileSize) {
                return found
            }
        }

        // 2) FLAC: walk 4-byte metadata block headers, skipping multi-MB PICTURE (type 6) blocks in 0.01ms!
        if magic[0] == 0x66, magic[1] == 0x4C, magic[2] == 0x61, magic[3] == 0x43 { // "fLaC"
            if let found = walkLocalFLAC(fh: fh, fileSize: fileSize) {
                return found
            }
        }

        // 3) MP4 / M4A / ALAC: walk top-level boxes, skipping 50MB `mdat` audio & `covr` artwork in 1 seek!
        if magic.count >= 8,
           magic[4] == 0x66, magic[5] == 0x74, magic[6] == 0x79, magic[7] == 0x70 { // "ftyp"
            if let found = walkLocalMP4(fh: fh, fileSize: fileSize) {
                return found
            }
        }

        // 4) OGG / OPUS or fallback header probe (up to 192 KB)
        if (try? fh.seek(toOffset: 0)) != nil,
           let head = try? fh.read(upToCount: 196_608),
           !head.isEmpty,
           let found = extract(from: head) {
            return found
        }

        // 5) Tail tags: Lyrics3v2 (`LYRICSBEGIN`..`LYRICS200`) & APEv2 (`APETAGEX` / `Lyrics`) in final 64 KB
        if fileSize > 32 {
            let tailLen = Int(min(UInt64(65_536), fileSize))
            let tailStart = fileSize - UInt64(tailLen)
            if (try? fh.seek(toOffset: tailStart)) != nil,
               let tail = try? fh.read(upToCount: tailLen),
               !tail.isEmpty {
                if let l3 = extractLyrics3v2OrAPE(from: tail) { return l3 }
                if let mp4Tail = extractMP4Lyrics(from: tail) { return mp4Tail }
            }
        }
        return nil
    }

    // MARK: Zero-Copy Container Seek Walkers (Never Load Cover Art or Audio Payloads!)

    private static func walkLocalID3v2(fh: FileHandle, header10: Data, fileSize: UInt64) -> String? {
        guard header10.count >= 10 else { return nil }
        let major = header10[3]
        guard major == 2 || major == 3 || major == 4 else { return nil }
        let flags = header10[5]
        let tagSize = UInt64(syncsafeInt(header10, at: 6))
        guard tagSize > 0 else { return nil }

        let tagEnd = min(fileSize > 0 ? fileSize : (10 + tagSize), 10 + tagSize)
        var pos: UInt64 = 10

        if (flags & 0x40) != 0, (major == 3 || major == 4), pos + 4 <= tagEnd {
            if (try? fh.seek(toOffset: pos)) != nil,
               let extBytes = try? fh.read(upToCount: 4), extBytes.count == 4 {
                if major == 4 {
                    pos += UInt64(max(4, syncsafeInt(extBytes, at: 0)))
                } else {
                    pos += UInt64(4 + max(0, bigEndianInt(extBytes, at: 0)))
                }
            }
        }

        let frameHeaderLen: UInt64 = (major == 2) ? 6 : 10
        var unsyncedFallback: String?
        var framesVisited = 0

        while pos + frameHeaderLen <= tagEnd && framesVisited < 256 {
            framesVisited += 1
            guard (try? fh.seek(toOffset: pos)) != nil,
                  let fhBytes = try? fh.read(upToCount: Int(frameHeaderLen)),
                  fhBytes.count == Int(frameHeaderLen) else { break }
            if fhBytes[0] == 0 { break } // ID3 padding reached

            let frameID: String
            let frameSize: Int
            if major == 2 {
                frameID = String(bytes: fhBytes[0..<3], encoding: .ascii) ?? ""
                frameSize = (Int(fhBytes[3]) << 16) | (Int(fhBytes[4]) << 8) | Int(fhBytes[5])
            } else {
                frameID = String(bytes: fhBytes[0..<4], encoding: .ascii) ?? ""
                frameSize = major == 4 ? syncsafeInt(fhBytes, at: 4) : bigEndianInt(fhBytes, at: 4)
            }
            pos += frameHeaderLen
            guard frameSize > 0, UInt64(frameSize) <= tagEnd - pos else { break }

            let isSynced = (frameID == "SYLT" || frameID == "SLT")
            let isUnsynced = (frameID == "USLT" || frameID == "ULT")
            if (isSynced || (isUnsynced && unsyncedFallback == nil)) && frameSize <= 524_288 {
                if let payload = try? fh.read(upToCount: frameSize), payload.count == frameSize {
                    if isSynced, let lrc = parseSYLTFrame(payload[...]) {
                        return lrc
                    } else if isUnsynced, let text = parseUSLTFrame(payload[...]) {
                        unsyncedFallback = text
                    }
                }
            }
            // Any APIC / GEOB / other frame is skipped cleanly via O(1) seek!
            pos += UInt64(frameSize)
        }
        return unsyncedFallback
    }

    private static func walkLocalFLAC(fh: FileHandle, fileSize: UInt64) -> String? {
        let limit: UInt64 = fileSize > 0 ? fileSize : UInt64.max
        var pos: UInt64 = 4 // Right after "fLaC"
        var blocksVisited = 0
        while pos <= limit && limit - pos >= 4 && blocksVisited < 64 {
            blocksVisited += 1
            guard (try? fh.seek(toOffset: pos)) != nil,
                  let hdr = try? fh.read(upToCount: 4), hdr.count == 4 else { break }
            let isLast = (hdr[0] & 0x80) != 0
            let blockType = hdr[0] & 0x7F
            let blockLen = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            pos += 4
            guard blockLen >= 0 else { break }
            let blockLen64 = UInt64(blockLen)
            guard blockLen64 <= limit - pos else { break }

            if blockType == 4 && blockLen > 8 && blockLen <= 524_288 { // VORBIS_COMMENT
                if let commentData = try? fh.read(upToCount: blockLen),
                   let found = extractVorbisLyrics(from: commentData) {
                    return found
                }
            }
            if isLast { break }
            pos += blockLen64
        }
        return nil
    }

    private static func walkLocalMP4(fh: FileHandle, fileSize: UInt64) -> String? {
        guard fileSize >= 16 else { return nil }
        return walkMP4Container(fh: fh, start: 0, end: fileSize, depth: 0)
    }

    private static func walkMP4Container(fh: FileHandle, start: UInt64, end: UInt64, depth: Int) -> String? {
        guard depth <= 6, start <= end, end - start >= 8 else { return nil }
        var pos = start
        var boxesVisited = 0

        while pos <= end && end - pos >= 8 && boxesVisited < 128 {
            boxesVisited += 1
            guard (try? fh.seek(toOffset: pos)) != nil,
                  let hdr = try? fh.read(upToCount: 8), hdr.count == 8 else { break }
            let rawSize32 = UInt32(hdr[0]) << 24 | UInt32(hdr[1]) << 16 | UInt32(hdr[2]) << 8 | UInt32(hdr[3])
            let boxTypeBytes = [hdr[4], hdr[5], hdr[6], hdr[7]]

            var headerLen: UInt64 = 8
            var boxSize: UInt64
            if rawSize32 == 0 {
                boxSize = end - pos
            } else if rawSize32 == 1 {
                guard end - pos >= 16,
                      let ext = try? fh.read(upToCount: 8), ext.count == 8 else { break }
                var s64: UInt64 = 0
                for b in ext { s64 = (s64 << 8) | UInt64(b) }
                headerLen = 16
                boxSize = s64
            } else {
                boxSize = UInt64(rawSize32)
            }
            guard boxSize >= headerLen, boxSize <= end - pos else { break }
            let payloadStart = pos + headerLen
            let boxEnd = pos + boxSize

            // Found ©lyr atom directly! Read ONLY its tiny payload (typically 1-8 KB)
            if boxTypeBytes == [0xA9, 0x6C, 0x79, 0x72] {
                let readLen = Int(min(boxSize, 524_288))
                if (try? fh.seek(toOffset: pos)) != nil,
                   let atomData = try? fh.read(upToCount: readLen),
                   let text = extractMP4Lyrics(from: atomData) {
                    return text
                }
            }

            let boxType = String(bytes: boxTypeBytes, encoding: .isoLatin1) ?? ""
            if boxType == "moov" || boxType == "udta" || boxType == "ilst" {
                if let found = walkMP4Container(fh: fh, start: payloadStart, end: boxEnd, depth: depth + 1) {
                    return found
                }
            } else if boxType == "meta" {
                // ISO BMFF `meta` is a FullBox (+4 bytes version/flags); some QuickTime files omit those 4 bytes
                if payloadStart + 12 <= boxEnd,
                   let found = walkMP4Container(fh: fh, start: payloadStart + 4, end: boxEnd, depth: depth + 1) {
                    return found
                }
                if let found = walkMP4Container(fh: fh, start: payloadStart, end: boxEnd, depth: depth + 1) {
                    return found
                }
            }
            // All other boxes (`mdat`, `covr`, `trak`, `free`, etc.) are skipped in ONE O(1) seek!
            pos = boxEnd
        }
        return nil
    }

    /// Lightweight HTTP Range header probe (192 KB max, OOM-proof, auth-aware) for instant remote embedded lyrics.
    /// Reads from `CloudMediaChunkBuffer`'s cached head bytes first (0 network requests!) before issuing any probe.
    static func readRemoteHeader(url: URL) async -> String? {
        guard !url.isFileURL else { return readLocal(url: url) }
        if CloudDriveResolver.isDeferredCloudURL(url) { return nil }
        if let bufferedHead = CloudMediaChunkBuffer.shared.cachedHeadBytes(for: url, maxBytes: 196_608),
           let fromCache = extract(from: bufferedHead) {
            return fromCache
        }
        // Avoid firing an extra concurrent network request against Google Drive while audio is actively streaming!
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return nil
        }
        guard let probed = await CloudMediaChunkBuffer.shared.probePrefix(
            url: url,
            maxBinaryBytes: 196_608,
            maxHTMLBytes: 8_192,
            timeout: 4.5
        ),
              (200..<300).contains(probed.response.statusCode),
              !(probed.response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased().contains("text/html"),
              !probed.data.isEmpty else {
            return nil
        }
        return extract(from: probed.data)
    }

    /// Extracts embedded lyrics directly from raw header/trailer bytes across ID3v2, MP4/M4A, FLAC/OGG, and Lyrics3v2/APEv2.
    /// Safely normalizes non-zero-based `Data` slices so malformed or sliced buffers NEVER trap out-of-bounds.
    static func extract(from raw: Data) -> String? {
        guard !raw.isEmpty else { return nil }
        let data = raw.startIndex == 0 ? raw : Data(raw)
        if let id3 = extractID3v2Lyrics(from: data) { return id3 }
        if let mp4 = extractMP4Lyrics(from: data) { return mp4 }
        if let vorbis = extractVorbisLyrics(from: data) { return vorbis }
        if let tail = extractLyrics3v2OrAPE(from: data) { return tail }
        return nil
    }

    // MARK: ID3v2.3 / ID3v2.4 (USLT + SYLT)

    private static func extractID3v2Lyrics(from data: Data) -> String? {
        guard data.count >= 10,
              data[0] == 0x49, data[1] == 0x44, data[2] == 0x33 else { return nil } // "ID3"
        let major = data[3]
        guard major == 3 || major == 4 else { return nil }
        let flags = data[5]
        let tagSize = syncsafeInt(data, at: 6)
        guard tagSize > 0 else { return nil }
        var pos = 10
        let limit = min(data.count, 10 + tagSize)
        if (flags & 0x40) != 0, pos + 4 <= limit {
            if major == 4 {
                // ID3v2.4 extended header size INCLUDES its own 4-byte size field
                let extSize = syncsafeInt(data, at: pos)
                pos += max(4, extSize)
            } else {
                // ID3v2.3 extended header size EXCLUDES its own 4-byte size field
                let extSize = bigEndianInt(data, at: pos)
                pos += 4 + max(0, extSize)
            }
        }

        var unsyncedFallback: String?
        while pos >= 10 && pos + 10 <= limit {
            if data[pos] == 0 { break } // Padding reached
            let frameID = String(bytes: data[pos..<(pos + 4)], encoding: .ascii) ?? ""
            let frameSize = major == 4 ? syncsafeInt(data, at: pos + 4) : bigEndianInt(data, at: pos + 4)
            pos += 10
            guard frameSize > 0, frameSize <= limit - pos else { break }
            let payload = data[pos..<(pos + frameSize)]
            pos += frameSize

            if frameID == "SYLT", let lrc = parseSYLTFrame(payload) {
                return lrc // Word/line synced binary ID3 takes immediate priority!
            } else if frameID == "USLT", unsyncedFallback == nil, let text = parseUSLTFrame(payload) {
                unsyncedFallback = text
            }
        }
        return unsyncedFallback
    }

    private static func parseUSLTFrame(_ slice: Data.SubSequence) -> String? {
        let bytes = Array(slice)
        guard bytes.count > 5 else { return nil }
        let encoding = bytes[0]
        // bytes[1...3] = 3-byte language code; followed by null-terminated content descriptor
        var i = 4
        if encoding == 1 || encoding == 2 {
            while i + 1 < bytes.count {
                if bytes[i] == 0 && bytes[i + 1] == 0 {
                    i += 2
                    break
                }
                i += 2
            }
        } else {
            while i < bytes.count {
                if bytes[i] == 0 {
                    i += 1
                    break
                }
                i += 1
            }
        }
        guard i < bytes.count else { return nil }
        let raw = Data(bytes[i...])
        let decoded = decodeID3String(raw, encodingByte: encoding)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (decoded?.isEmpty == false) ? decoded : nil
    }

    private static func parseSYLTFrame(_ slice: Data.SubSequence) -> String? {
        let bytes = Array(slice)
        guard bytes.count > 8 else { return nil }
        let encoding = bytes[0]
        let timeFormat = bytes[4] // 2 = milliseconds
        guard timeFormat == 2 else { return nil }
        var i = 6
        if encoding == 1 || encoding == 2 {
            while i + 1 < bytes.count {
                if bytes[i] == 0 && bytes[i + 1] == 0 { i += 2; break }
                i += 2
            }
        } else {
            while i < bytes.count {
                if bytes[i] == 0 { i += 1; break }
                i += 1
            }
        }
        var lrcLines: [String] = []
        while i < bytes.count {
            let start = i
            if encoding == 1 || encoding == 2 {
                while i + 1 < bytes.count && !(bytes[i] == 0 && bytes[i + 1] == 0) { i += 2 }
                let textData = Data(bytes[start..<min(i, bytes.count)])
                i += 2
                guard i + 4 <= bytes.count else { break }
                let ms = (Int(bytes[i]) << 24) | (Int(bytes[i + 1]) << 16) | (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
                i += 4
                if let text = decodeID3String(textData, encodingByte: encoding)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    lrcLines.append("\(formatLRCTime(Double(ms) / 1000.0))\(text)")
                }
            } else {
                while i < bytes.count && bytes[i] != 0 { i += 1 }
                let textData = Data(bytes[start..<min(i, bytes.count)])
                i += 1
                guard i + 4 <= bytes.count else { break }
                let ms = (Int(bytes[i]) << 24) | (Int(bytes[i + 1]) << 16) | (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
                i += 4
                if let text = decodeID3String(textData, encodingByte: encoding)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    lrcLines.append("\(formatLRCTime(Double(ms) / 1000.0))\(text)")
                }
            }
        }
        return lrcLines.isEmpty ? nil : lrcLines.joined(separator: "\n")
    }

    private static func formatLRCTime(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "[%02d:%05.2f]", mins, secs)
    }

    private static func decodeID3String(_ data: Data, encodingByte: UInt8) -> String? {
        switch encodingByte {
        case 0: return String(data: data, encoding: .isoLatin1) ?? String(data: data, encoding: .utf8)
        case 1: return String(data: data, encoding: .utf16) ?? String(data: data, encoding: .utf16LittleEndian)
        case 2: return String(data: data, encoding: .utf16BigEndian)
        case 3: return String(data: data, encoding: .utf8)
        default: return TextEncodingDecoder.decode(data)
        }
    }

    // MARK: MP4 / M4A / ALAC (`©lyr` atom -> `data` box, scans all occurrences!)

    private static func extractMP4Lyrics(from raw: Data) -> String? {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        let needle = Data([0xA9, 0x6C, 0x79, 0x72]) // "©lyr"
        let dataNeedle = Data([0x64, 0x61, 0x74, 0x61]) // "data"
        var searchStart = 0

        while searchStart < data.count,
              let markerRange = data.range(of: needle, in: searchStart..<data.count) {
            searchStart = markerRange.upperBound
            let atomStart = markerRange.lowerBound
            guard atomStart >= 4 else { continue }
            let rawAtomSize = bigEndianInt(data, at: atomStart - 4)
            let atomEnd: Int
            if rawAtomSize == 0 || rawAtomSize == 1 {
                atomEnd = data.count
            } else if rawAtomSize >= 24 {
                atomEnd = min(data.count, (atomStart - 4) + min(rawAtomSize, 1_048_576))
            } else {
                continue
            }
            guard markerRange.upperBound < atomEnd,
                  let dataTagRange = data.range(of: dataNeedle, in: markerRange.upperBound..<atomEnd),
                  dataTagRange.lowerBound >= 4 else { continue }
            let dataBoxSize = bigEndianInt(data, at: dataTagRange.lowerBound - 4)
            guard dataBoxSize > 16, dataBoxSize <= 1_048_576 else { continue }
            let textStart = dataTagRange.upperBound + 8 // skip 4-byte type + 4-byte locale
            let textEnd = min(atomEnd, (dataTagRange.lowerBound - 4) + dataBoxSize)
            guard textStart < textEnd else { continue }
            let slice = data[textStart..<textEnd]
            if let text = (String(data: slice, encoding: .utf8) ?? TextEncodingDecoder.decode(Data(slice)))?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
            }
        }
        return nil
    }

    // MARK: FLAC / OGG Vorbis Comment (`LYRICS=` / `UNSYNCEDLYRICS=` / `SYNCEDLYRICS=`, scans all occurrences!)

    private static func extractVorbisLyrics(from raw: Data) -> String? {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        let keys = ["SYNCEDLYRICS=", "syncedlyrics=", "LYRICS=", "lyrics=", "UNSYNCEDLYRICS=", "unsyncedlyrics="]
        for key in keys {
            let needle = Data(key.utf8)
            var searchStart = 0
            while searchStart < data.count,
                  let range = data.range(of: needle, in: searchStart..<data.count) {
                searchStart = range.upperBound
                guard range.lowerBound >= 4 else { continue }
                let totalLen = littleEndianInt(data, at: range.lowerBound - 4)
                guard totalLen > key.utf8.count, totalLen < 512_000 else { continue }
                let valStart = range.upperBound
                let valEnd = min(data.count, range.lowerBound + totalLen)
                guard valStart < valEnd else { continue }
                let slice = data[valStart..<valEnd]
                if let text = String(data: slice, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    // MARK: Lyrics3v2 (`LYRICSBEGIN` + `LYR` field) & APEv2 (`Lyrics\0`)

    private static func extractLyrics3v2OrAPE(from raw: Data) -> String? {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        if let start = data.range(of: Data("LYRICSBEGIN".utf8)) {
            let lyrNeedle = Data("LYR".utf8)
            var searchPos = start.upperBound
            while searchPos < data.count,
                  let lyrTag = data.range(of: lyrNeedle, in: searchPos..<data.count) {
                searchPos = lyrTag.upperBound
                guard lyrTag.upperBound + 5 <= data.count,
                      let lenStr = String(data: data[lyrTag.upperBound..<(lyrTag.upperBound + 5)], encoding: .ascii),
                      let fieldLen = Int(lenStr), fieldLen > 0,
                      fieldLen <= 512_000,
                      lyrTag.upperBound + 5 + fieldLen <= data.count else { continue }
                let textSlice = data[(lyrTag.upperBound + 5)..<(lyrTag.upperBound + 5 + fieldLen)]
                if let text = TextEncodingDecoder.decode(Data(textSlice))?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    return text
                }
            }
        }
        // APEv2 item: 4-byte LE value length, 4-byte flags, "Lyrics\0", value bytes
        for key in ["Lyrics", "LYRICS", "Unsynced Lyrics"] {
            let needle = Data((key + "\0").utf8)
            var searchStart = 0
            while searchStart < data.count,
                  let range = data.range(of: needle, in: searchStart..<data.count) {
                searchStart = range.upperBound
                guard range.lowerBound >= 8 else { continue }
                let valLen = littleEndianInt(data, at: range.lowerBound - 8)
                guard valLen > 4, valLen <= 512_000, range.upperBound + valLen <= data.count else { continue }
                let valSlice = data[range.upperBound..<(range.upperBound + valLen)]
                if let text = (String(data: valSlice, encoding: .utf8) ?? TextEncodingDecoder.decode(Data(valSlice)))?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }

    private static func syncsafeInt(_ data: Data, at i: Int) -> Int {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        return ((Int(data[i]) & 0x7F) << 21)
            | ((Int(data[i + 1]) & 0x7F) << 14)
            | ((Int(data[i + 2]) & 0x7F) << 7)
            | (Int(data[i + 3]) & 0x7F)
    }

    private static func bigEndianInt(_ data: Data, at i: Int) -> Int {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        return (Int(data[i]) << 24) | (Int(data[i + 1]) << 16) | (Int(data[i + 2]) << 8) | Int(data[i + 3])
    }

    private static func littleEndianInt(_ data: Data, at i: Int) -> Int {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        return Int(data[i]) | (Int(data[i + 1]) << 8) | (Int(data[i + 2]) << 16) | (Int(data[i + 3]) << 24)
    }
}

extension LyricParser {
    /// Exact O(log n) active lyric index lookup synchronized with playback time.
    /// Returns `-1` during instrumental intros before the first lyric line starts so line 0 never highlights prematurely.
    static func activeLineIndex(in lines: [LyricLine], at seconds: Double, visualLead: Double = 0.04) -> Int {
        guard !lines.isEmpty else { return -1 }
        let t = seconds + visualLead
        if t < lines[0].time - 0.12 {
            return -1
        }
        var lo = 0
        var hi = lines.count - 1
        var best = 0
        while lo <= hi {
            let mid = (lo + hi) >> 1
            if lines[mid].time <= t {
                best = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return best
    }
}

/// Persists user-picked custom player background and custom cover images cleanly inside Application Support.
enum PlayerCustomArtStore {
    private static func folderURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("Meine/CustomPlayerArt", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func safeKey(_ raw: String) -> String {
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func backdropURL() -> URL {
        folderURL().appendingPathComponent("player_backdrop.jpg")
    }

    static func trackBackdropURL(for trackID: String) -> URL {
        folderURL().appendingPathComponent("backdrop_\(safeKey(trackID)).jpg")
    }

    static func coverURL(for trackID: String) -> URL {
        folderURL().appendingPathComponent("cover_\(safeKey(trackID)).jpg")
    }

    static func saveBackdropData(_ data: Data) {
        try? data.write(to: backdropURL(), options: .atomic)
    }

    static func loadBackdropData() -> Data? {
        try? Data(contentsOf: backdropURL())
    }

    static func clearBackdrop() {
        try? FileManager.default.removeItem(at: backdropURL())
    }

    static func saveTrackBackdropData(_ data: Data, for trackID: String) {
        try? data.write(to: trackBackdropURL(for: trackID), options: .atomic)
    }

    static func loadTrackBackdropData(for trackID: String) -> Data? {
        try? Data(contentsOf: trackBackdropURL(for: trackID))
    }

    static func clearTrackBackdrop(for trackID: String) {
        try? FileManager.default.removeItem(at: trackBackdropURL(for: trackID))
    }

    static func saveCoverData(_ data: Data, for trackID: String) {
        try? data.write(to: coverURL(for: trackID), options: .atomic)
    }

    static func loadCoverData(for trackID: String) -> Data? {
        try? Data(contentsOf: coverURL(for: trackID))
    }

    static func clearCover(for trackID: String) {
        try? FileManager.default.removeItem(at: coverURL(for: trackID))
    }
}

// MARK: - Universal Music Lyrics API Resolver (LRCLIB · NetEase · Subsonic/Navidrome · Plain LRC)

struct LRCLIBHit: Sendable, Hashable {
    var title: String
    var artist: String
    var duration: Double?
    var text: String
    var isSynced: Bool
    var score: Double
}

actor LRCLIBCache {
    static let shared = LRCLIBCache()

    private struct Entry {
        var lyrics: String
        var expiresAt: Date? // nil = positive hit; non-nil = 404 negative cache TTL
    }

    private struct MultiEntry {
        var hits: [LRCLIBHit]
        var expiresAt: Date
    }

    private var cache: [String: Entry] = [:] // key -> lyrics text (empty string = 404 negative cache)
    private var multiCache: [String: MultiEntry] = [:]
    private static let positiveTTL: TimeInterval = 21_600
    private static let negativeTTL: TimeInterval = 120
    private static let multiTTL: TimeInterval = 600

    func get(_ key: String) -> String? {
        guard let entry = cache[key] else { return nil }
        if let exp = entry.expiresAt, Date() >= exp {
            cache.removeValue(forKey: key)
            return nil
        }
        return entry.lyrics
    }

    func set(_ key: String, lyrics: String) {
        pruneIfNeeded()
        let ttl: TimeInterval = lyrics.isEmpty ? Self.negativeTTL : Self.positiveTTL
        cache[key] = Entry(lyrics: lyrics, expiresAt: Date().addingTimeInterval(ttl))
    }

    func setNotFound(_ key: String, ttl: TimeInterval = 120) {
        pruneIfNeeded()
        cache[key] = Entry(lyrics: "", expiresAt: Date().addingTimeInterval(ttl))
    }

    func getMulti(_ key: String) -> [LRCLIBHit]? {
        guard let entry = multiCache[key] else { return nil }
        if Date() >= entry.expiresAt {
            multiCache.removeValue(forKey: key)
            return nil
        }
        return entry.hits
    }

    func setMulti(_ key: String, hits: [LRCLIBHit]) {
        pruneIfNeeded()
        let ttl: TimeInterval = hits.isEmpty ? Self.negativeTTL : Self.multiTTL
        multiCache[key] = MultiEntry(hits: hits, expiresAt: Date().addingTimeInterval(ttl))
    }

    func clearAll() {
        cache.removeAll(keepingCapacity: false)
        multiCache.removeAll(keepingCapacity: false)
    }

    private func pruneIfNeeded() {
        let now = Date()
        if cache.count > 200 {
            cache = cache.filter { $0.value.expiresAt.map { $0 > now } ?? true }
            if cache.count > 200 {
                cache.removeAll(keepingCapacity: true)
            }
        }
        if multiCache.count > 200 {
            multiCache = multiCache.filter { $0.value.expiresAt > now }
            if multiCache.count > 200 {
                multiCache.removeAll(keepingCapacity: true)
            }
        }
    }
}

enum LyricsAPIResolver {
    static func extractLyrics(from data: Data, lyricsPath: String? = nil) -> String? {
        guard !data.isEmpty else { return nil }
        guard let rawText = TextEncodingDecoder.decode(data)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rawText.isEmpty else {
            return nil
        }

        if rawText.hasPrefix("inline-lyrics:") {
            let trimmed = String(rawText.dropFirst("inline-lyrics:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        let lower = rawText.lowercased()
        let isTTML = lower.contains("<tt") && lower.contains("</tt>")
        if !isTTML && (
            lower.hasPrefix("<!doctype")
            || lower.hasPrefix("<html")
            || lower.contains("<title>just a moment")
            || lower.contains("attention required! | cloudflare")
            || lower == "404 page not found"
            || lower.hasPrefix("{\"error\"")
        ) {
            return nil
        }

        if !rawText.hasPrefix("{") && !(rawText.hasPrefix("[") && rawText.hasSuffix("]")) {
            return rawText
        }

        guard let jsonObj = try? JSONSerialization.jsonObject(with: data) else {
            return rawText.hasPrefix("{") ? nil : rawText
        }

        func cleanNonEmpty(_ value: Any?) -> String? {
            guard let s = value as? String else { return nil }
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }

        func value(atKeyPath path: String, in obj: Any) -> Any? {
            var cur: Any? = obj
            for part in path.split(separator: ".").map(String.init) {
                if let dict = cur as? [String: Any] {
                    cur = dict[part]
                } else if let arr = cur as? [Any], let idx = Int(part), arr.indices.contains(idx) {
                    cur = arr[idx]
                } else {
                    return nil
                }
            }
            return cur
        }

        if let lyricsPath, !lyricsPath.isEmpty, let custom = cleanNonEmpty(value(atKeyPath: lyricsPath, in: jsonObj)) {
            return custom
        }

        if let dict = jsonObj as? [String: Any] {
            // 0) Prefer rich word-synced formats first (Apple Music TTML, NetEase YRC, Kugou KRC, QQ QRC, ELRC)
            for wordKey in [
                "ttml", "data.ttml",
                "richSyncLyrics", "data.richSyncLyrics",
                "yrc.lyric", "data.yrc.lyric", "yrc", "data.yrc",
                "krc", "data.krc",
                "qrc", "data.qrc",
                "elrc", "data.elrc",
                "klyric.lyric", "data.klyric.lyric"
            ] {
                if let rich = cleanNonEmpty(value(atKeyPath: wordKey, in: dict)) {
                    return rich
                }
            }
            // 0b) KPoe / LyricsPlus structured JSON (`{"lyrics": [...]}`) — return verbatim for `LyricParser.parseKPoeLyricsJSON`
            if let kpoeLines = dict["lyrics"] as? [[String: Any]], !kpoeLines.isEmpty {
                return rawText
            }
            // 1) LRCLIB single-track object or `data` wrapper
            if let synced = cleanNonEmpty(dict["syncedLyrics"]) ?? cleanNonEmpty(value(atKeyPath: "data.syncedLyrics", in: dict)) {
                return synced
            }
            if let plain = cleanNonEmpty(dict["plainLyrics"]) ?? cleanNonEmpty(value(atKeyPath: "data.plainLyrics", in: dict)) {
                return plain
            }
            // 2) NetEase `/api/song/lyric`
            if let netease = cleanNonEmpty(value(atKeyPath: "lrc.lyric", in: dict)) {
                return netease
            }
            // 3) Subsonic / Navidrome OpenSubsonic
            if let sub = cleanNonEmpty(value(atKeyPath: "subsonic-response.lyrics.value", in: dict)) {
                return sub
            }
            if let structured = value(atKeyPath: "subsonic-response.lyricsList.structuredLyrics", in: dict) as? [[String: Any]],
               let first = structured.first,
               let lines = first["line"] as? [[String: Any]] {
                let formatted = lines.compactMap { row -> String? in
                    guard let val = cleanNonEmpty(row["value"]) else { return nil }
                    if let startMs = row["start"] as? Double {
                        let totalSec = max(0, startMs / 1000.0)
                        let m = Int(totalSec) / 60
                        let s = totalSec - Double(m * 60)
                        return String(format: "[%02d:%05.2f]%@", m, s, val)
                    }
                    return val
                }.joined(separator: "\n")
                if !formatted.isEmpty { return formatted }
            }
            // 4) Generic JSON fields
            for key in ["syncedLyrics", "lrc", "lyrics", "lyric", "plainLyrics", "text", "data.lyrics", "data.lyric", "data.lrc"] {
                if let hit = cleanNonEmpty(value(atKeyPath: key, in: dict)) {
                    return hit
                }
            }
        } else if let arr = jsonObj as? [[String: Any]] {
            // Prefer word-synced entries first if an API search returns mixed formats
            for row in arr {
                for k in ["ttml", "yrc", "krc", "qrc", "elrc"] {
                    if let rich = cleanNonEmpty(row[k]) { return rich }
                }
            }
            // LRCLIB `/api/search` returns an array — prefer first entry with `syncedLyrics`
            for row in arr {
                if let synced = cleanNonEmpty(row["syncedLyrics"]) { return synced }
            }
            for row in arr {
                if let plain = cleanNonEmpty(row["plainLyrics"]) { return plain }
            }
        }

        return nil
    }

    static func fetchMultiFromLRCLIB(
        title: String,
        artist: String?,
        album: String? = nil,
        duration: Double? = nil,
        maxSynced: Int = 5,
        bypassCache: Bool = false
    ) async -> [LRCLIBHit] {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return [] }
        let cleanArtist = MeineNativeMusicEngine.cleanArtistForLyrics(artist)
        let durBucket = duration.map { "\(Int(($0 / 2.0).rounded() * 2))" } ?? ""
        let cacheKey = "v3:\(cleanTitle.lowercased())|\(cleanArtist.lowercased())|\(durBucket)"
        if !bypassCache, let cached = await LRCLIBCache.shared.getMulti(cacheKey) {
            return cached
        }

        func fetchExact() async -> (hit: LRCLIBHit?, saw404: Bool, transient: Bool) {
            guard !cleanArtist.isEmpty,
                  var comps = URLComponents(string: "https://lrclib.net/api/get") else {
                return (nil, false, false)
            }
            var q: [URLQueryItem] = [
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "artist_name", value: cleanArtist)
            ]
            if let album, !album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                q.append(URLQueryItem(name: "album_name", value: album))
            }
            if let duration, duration > 10 {
                q.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
            }
            comps.queryItems = q
            guard let url = comps.url else { return (nil, false, false) }
            var req = URLRequest(url: url)
            req.timeoutInterval = 7.0
            req.setValue("Meine/6.6.12 (https://github.com/MayMayne/Meine-iOS)", forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
                guard let http = resp as? HTTPURLResponse else { return (nil, false, true) }
                if (200..<300).contains(http.statusCode),
                   let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let rTitle = (row["trackName"] as? String ?? row["name"] as? String ?? cleanTitle).trimmingCharacters(in: .whitespacesAndNewlines)
                    let rArtist = (row["artistName"] as? String ?? cleanArtist).trimmingCharacters(in: .whitespacesAndNewlines)
                    let rDur = row["duration"] as? Double
                    guard let exactScore = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                        targetTitle: cleanTitle,
                        targetArtist: cleanArtist,
                        targetDuration: duration,
                        candidateTitle: rTitle,
                        candidateArtist: rArtist,
                        candidateDuration: rDur
                    ) else {
                        return (nil, false, false)
                    }
                    if let synced = (row["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !synced.isEmpty {
                        let parsed = LyricParser.parseWithMode(synced)
                        if parsed.isSynced
                            && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                            && MeineNativeMusicEngine.isLyricsLanguageCompatible(targetTitle: cleanTitle, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) {
                            return (LRCLIBHit(title: rTitle, artist: rArtist, duration: rDur, text: synced, isSynced: true, score: max(exactScore, 118)), false, false)
                        }
                    }
                    if let plain = (row["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !plain.isEmpty {
                        let parsed = LyricParser.parseWithMode(plain)
                        if MeineNativeMusicEngine.isLyricsLanguageCompatible(targetTitle: cleanTitle, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) {
                            return (LRCLIBHit(title: rTitle, artist: rArtist, duration: rDur, text: plain, isSynced: false, score: max(exactScore, 108)), false, false)
                        }
                    }
                    return (nil, false, false)
                }
                return http.statusCode == 404 ? (nil, true, false) : (nil, false, true)
            } catch {
                return (nil, false, true)
            }
        }

        func fetchSearch() async -> (hits: [LRCLIBHit], saw404: Bool, transient: Bool) {
            guard var searchComps = URLComponents(string: "https://lrclib.net/api/search") else {
                return ([], false, false)
            }
            let qStr = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
            searchComps.queryItems = [URLQueryItem(name: "q", value: qStr)]
            guard let sURL = searchComps.url else { return ([], false, false) }
            var req = URLRequest(url: sURL)
            req.timeoutInterval = 5.5
            req.setValue("Meine/6.6.12 (https://github.com/MayMayne/Meine-iOS)", forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
                guard let http = resp as? HTTPURLResponse else { return ([], false, true) }
                if (200..<300).contains(http.statusCode),
                   let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty {
                    var found: [LRCLIBHit] = []
                    for row in arr {
                        let rTitle = (row["trackName"] as? String ?? row["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let rArtist = (row["artistName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let rDur = row["duration"] as? Double
                        guard let score = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                            targetTitle: cleanTitle,
                            targetArtist: cleanArtist,
                            targetDuration: duration,
                            candidateTitle: rTitle,
                            candidateArtist: rArtist,
                            candidateDuration: rDur
                        ) else { continue }
                        if let synced = (row["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !synced.isEmpty {
                            let parsed = LyricParser.parseWithMode(synced)
                            if parsed.isSynced
                                && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                                && MeineNativeMusicEngine.isLyricsLanguageCompatible(targetTitle: cleanTitle, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) {
                                found.append(LRCLIBHit(title: rTitle.isEmpty ? cleanTitle : rTitle, artist: rArtist, duration: rDur, text: synced, isSynced: true, score: score))
                                continue
                            }
                        }
                        if let plain = (row["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !plain.isEmpty {
                            let parsed = LyricParser.parseWithMode(plain)
                            if MeineNativeMusicEngine.isLyricsLanguageCompatible(targetTitle: cleanTitle, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) {
                                found.append(LRCLIBHit(title: rTitle.isEmpty ? cleanTitle : rTitle, artist: rArtist, duration: rDur, text: plain, isSynced: false, score: score))
                            }
                        }
                    }
                    return (found, false, false)
                }
                return http.statusCode == 404 ? ([], true, false) : ([], false, true)
            } catch {
                return ([], false, true)
            }
        }

        async let exactTask = fetchExact()
        async let searchTask = fetchSearch()
        let exact = await exactTask
        let search = await searchTask

        var all = search.hits
        if let eHit = exact.hit {
            all.insert(eHit, at: 0)
        }
        all.sort { lhs, rhs in
            if lhs.isSynced != rhs.isSynced { return lhs.isSynced }
            return lhs.score > rhs.score
        }

        var seenHashes: Set<String> = []
        var syncedOut: [LRCLIBHit] = []
        var bestPlain: LRCLIBHit?
        let cap = max(1, maxSynced)
        for item in all {
            let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seenHashes.insert(StableHash.sha256Hex(of: trimmed)).inserted else { continue }
            if item.isSynced {
                if syncedOut.count < cap {
                    syncedOut.append(item)
                }
            } else if bestPlain == nil {
                bestPlain = item
            }
        }
        let result: [LRCLIBHit] = !syncedOut.isEmpty ? syncedOut : (bestPlain.map { [$0] } ?? [])
        if !result.isEmpty || ((exact.saw404 || search.saw404) && !exact.transient && !search.transient) {
            await LRCLIBCache.shared.setMulti(cacheKey, hits: result)
        }
        return result
    }

    static func fetchFromLRCLIB(
        title: String,
        artist: String?,
        album: String? = nil,
        duration: Double? = nil
    ) async -> String? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let cleanArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let durBucket = duration.map { "\(Int(($0 / 2.0).rounded() * 2))" } ?? ""
        let key = "v3:\(cleanTitle.lowercased())|\(cleanArtist.lowercased())|\(durBucket)"
        if let cached = await LRCLIBCache.shared.get(key) {
            return cached.isEmpty ? nil : cached
        }

        var saw404 = false
        var sawTransientError = false

        // 1) Exact match via /api/get when artist exists
        if !cleanArtist.isEmpty {
            var comps = URLComponents(string: "https://lrclib.net/api/get")
            var q: [URLQueryItem] = [
                URLQueryItem(name: "track_name", value: cleanTitle),
                URLQueryItem(name: "artist_name", value: cleanArtist)
            ]
            if let album, !album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                q.append(URLQueryItem(name: "album_name", value: album))
            }
            if let duration, duration > 10 {
                q.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
            }
            comps?.queryItems = q
            if let url = comps?.url {
                var req = URLRequest(url: url)
                req.timeoutInterval = 8
                req.setValue("MeineiOS/5.8 (https://github.com/MayMayne/Meine-iOS)", forHTTPHeaderField: "User-Agent")
                MeineFastCDN.applyFastTransport(to: &req)
                do {
                    let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
                    if let http = resp as? HTTPURLResponse {
                        if (200..<300).contains(http.statusCode) {
                            if let found = extractLyrics(from: data) {
                                await LRCLIBCache.shared.set(key, lyrics: found)
                                return found
                            }
                        } else if http.statusCode == 404 {
                            saw404 = true
                        } else {
                            sawTransientError = true
                        }
                    } else {
                        sawTransientError = true
                    }
                } catch {
                    sawTransientError = true
                }
            }
        }

        // 2) Fallback search via /api/search with STRICT title + artist + duration validation!
        var searchComps = URLComponents(string: "https://lrclib.net/api/search")
        let qStr = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
        searchComps?.queryItems = [URLQueryItem(name: "q", value: qStr)]
        if let sURL = searchComps?.url {
            var req = URLRequest(url: sURL)
            req.timeoutInterval = 8
            req.setValue("MeineiOS/5.35 (https://github.com/MayMayne/Meine-iOS)", forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
                if let http = resp as? HTTPURLResponse {
                    if (200..<300).contains(http.statusCode) {
                        if let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty {
                            var bestSynced: (score: Double, text: String)?
                            var bestPlain: (score: Double, text: String)?
                            for row in arr {
                                let rTitle = (row["trackName"] as? String ?? row["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let rArtist = (row["artistName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                                let rDur = row["duration"] as? Double
                                guard let score = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                                    targetTitle: cleanTitle,
                                    targetArtist: cleanArtist,
                                    targetDuration: duration,
                                    candidateTitle: rTitle,
                                    candidateArtist: rArtist,
                                    candidateDuration: rDur
                                ) else { continue }
                                if let synced = (row["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !synced.isEmpty {
                                    let parsed = LyricParser.parseWithMode(synced)
                                    if LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                                       bestSynced == nil || score > bestSynced!.score {
                                        bestSynced = (score, synced)
                                    }
                                } else if let plain = (row["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                          !plain.isEmpty,
                                          bestPlain == nil || score > bestPlain!.score {
                                    bestPlain = (score, plain)
                                }
                            }
                            if let picked = bestSynced?.text ?? bestPlain?.text {
                                await LRCLIBCache.shared.set(key, lyrics: picked)
                                return picked
                            }
                        }
                    } else if http.statusCode == 404 {
                        saw404 = true
                    } else {
                        sawTransientError = true
                    }
                } else {
                    sawTransientError = true
                }
            } catch {
                sawTransientError = true
            }
        }

        // Only cache explicit 404 misses with a 120s TTL — NEVER poison LRCLIBCache on timeouts or 5xx responses!
        if saw404 && !sawTransientError {
            await LRCLIBCache.shared.setNotFound(key, ttl: 120)
        }
        return nil
    }

    static func searchLRCLIBCatalog(
        query: String,
        limit: Int = 8
    ) async -> [(title: String, artist: String, duration: Double?, text: String)] {
        let cleanQ = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanQ.isEmpty,
              var searchComps = URLComponents(string: "https://lrclib.net/api/search") else {
            return []
        }
        searchComps.queryItems = [URLQueryItem(name: "q", value: cleanQ)]
        guard let sURL = searchComps.url else { return [] }
        var req = URLRequest(url: sURL)
        req.timeoutInterval = 8
        req.setValue("MeineiOS/5.53 (https://github.com/MayMayne/Meine-iOS)", forHTTPHeaderField: "User-Agent")
        MeineFastCDN.applyFastTransport(to: &req)
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        var out: [(title: String, artist: String, duration: Double?, text: String)] = []
        for row in arr {
            let rTitle = (row["trackName"] as? String ?? row["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (row["artistName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rDur = row["duration"] as? Double
            let synced = (row["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let plain = (row["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let chosen = !synced.isEmpty ? synced : plain
            guard !chosen.isEmpty else { continue }
            out.append((title: rTitle.isEmpty ? cleanQ : rTitle, artist: rArtist, duration: rDur, text: chosen))
            if out.count >= limit { break }
        }
        return out
    }
}



