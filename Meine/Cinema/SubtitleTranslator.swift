import CryptoKit
import Foundation
import Combine
import UIKit

// MARK: - Subtitle Display Mode

enum SubtitleDisplayMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case original
    case translated
    case bilingual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "Gốc"
        case .translated: return "Dịch AI"
        case .bilingual: return "Song ngữ"
        }
    }

    var symbol: String {
        switch self {
        case .original: return "captions.bubble"
        case .translated: return "sparkles"
        case .bilingual: return "rectangle.split.1x2"
        }
    }
}

// MARK: - Film Subtitle Genre Presets (Context-Locked Cinema Translation)

enum FilmGenreLibrary {
    struct Template: Sendable, Hashable, Identifiable {
        var id: String
        var name: String
        var symbol: String
        var summary: String
        var genrePrompt: String
        var pronounRules: String
        var customPrompt: String
        var negative: [String]
    }

    static let all: [Template] = [
        Template(
            id: "cinema-general",
            name: "Điện ảnh · Tổng hợp",
            symbol: "film",
            summary: "Khẩu ngữ tự nhiên, ngắn gọn tối đa 2 dòng màn hình, giữ sắc thái diễn viên",
            genrePrompt: "Phụ đề phim điện ảnh / truyền hình hiện đại. Ngôn ngữ đối thoại sống động, tự nhiên như người bản xứ nói chuyện ngoài đời. Câu dịch phải súc tích, gọn mắt để người xem đọc kịp trong 2-4 giây chiếu màn hình.",
            pronounRules: "Giữ nhất quán ngôi xưng hô giữa các nhân vật xuyên suốt toàn bộ phim (Tôi/Anh/Cô/Em/Cậu/Ông/Bà/Ngài) dựa vào tuổi tác, vai vế và mạch thoại các cảnh trước.",
            customPrompt: "Nếu câu thoại có hai người nói tách bằng dấu gạch ngang '- ', giữ nguyên cấu trúc xuống dòng '- ' cho từng người. Không giải thích dài dòng, không thêm chú thích dịch giả trong ngoặc.",
            negative: ["dịch word-by-word cứng nhắc", "câu dài quá 2 dòng màn hình", "thay đổi xưng hô nhân vật giữa chừng", "thêm lời bình luận của AI"]
        ),
        Template(
            id: "anime",
            name: "Anime · Hoạt hình",
            symbol: "sparkles.tv",
            summary: "Giữ nhịp sống động đặc trưng Anime, chuyển hóa tinh tế kính ngữ Nhật",
            genrePrompt: "Phụ đề Anime / Hoạt hình Nhật Bản. Văn phong trẻ trung, giàu cảm xúc, bắt kịp tiết tấu kịch tính và hài hước đặc trưng Anime. Giữ tên nhân vật, tên chiêu thức quen thuộc theo chuẩn Romaji hoặc bản dịch nhất quán.",
            pronounRules: "Chuyển hóa kính ngữ Nhật (-san, -kun, -chan, -senpai, -sama, -sensei) thành xưng hô tiếng Việt tự nhiên (Anh/Chị/Cậu/Em/Tiền bối/Ngài/Thầy) và giữ cố định cho từng cặp nhân vật từ đầu đến cuối phim.",
            customPrompt: "Giữ nguyên âm hưởng cảm thán tự nhiên và nhịp đối đáp nhanh; lời thoại chiến đấu dứt khoát, giàu khí thế.",
            negative: ["Hán-Việt hóa tên Nhật", "lạm dụng hậu tố -san/-kun máy móc", "dịch khô cứng mất hồn nhân vật"]
        ),
        Template(
            id: "action-scifi",
            name: "Hành động · Sci-Fi",
            symbol: "bolt.shield",
            summary: "Thoại sắc gọn, chuẩn thuật ngữ quân sự, công nghệ & khoa học viễn tưởng",
            genrePrompt: "Phụ đề phim Hành động / Khoa học viễn tưởng / Siêu anh hùng. Nhịp thoại dứt khoát, sắc bén, giàu áp lực tình huống. Chính xác về thuật ngữ vũ khí, chiến thuật, không gian và công nghệ.",
            pronounRules: "Quân đội/đặc nhiệm dùng Chỉ huy / Thưa sếp / Tôi – Anh; đồng đội dùng Cậu – Tôi hoặc Mày – Tao khi đúng phong cách nhân vật; giữ cố định xuyên suốt toàn phim.",
            customPrompt: "Ưu tiên động từ mạnh, câu ngắn gọn để bắt kịp cảnh hành động tốc độ cao.",
            negative: ["câu rườm rà lê thê", "dịch sai thuật ngữ kỹ thuật hoặc đơn vị đo", "làm mềm giọng thoại căng thẳng"]
        ),
        Template(
            id: "romance-drama",
            name: "Tâm lý · Tình cảm",
            symbol: "heart.text.square",
            summary: "Tinh tế cảm xúc, sắc thái ẩn ý và chuyển biến xưng hô theo tình cảm",
            genrePrompt: "Phụ đề phim Tâm lý / Tình cảm / Gia đình. Chú trọng chiều sâu cảm xúc, sự tinh tế trong những khoảng lặng, lời ẩn ý và nhịp đối thoại chân thực.",
            pronounRules: "Chuyển hóa khéo léo sắc thái thân – sơ (Tôi/Anh -> Em/Anh, Cô/Tôi -> Cậu/Mình) theo đúng diễn biến tình cảm của phim, tránh xưng hô đột ngột lạc tông.",
            customPrompt: "Chuyển hóa thành ngữ và câu tỏ tình sang cách nói tự nhiên, lay động lòng người.",
            negative: ["giọng dịch máy vô cảm", "khẩu ngữ thô kệch lạc tông", "đánh mất ý ngầm của lời thoại"]
        ),
        Template(
            id: "historical",
            name: "Cổ trang · Kiếm hiệp",
            symbol: "crown",
            summary: "Tao nhã, chuẩn lễ nghi cung đình & giang hồ, Hán-Việt mượt mà",
            genrePrompt: "Phụ đề phim Cổ trang / Kiếm hiệp / Lịch sử / Tiên hiệp. Văn phong trang nhã, giàu khí chất cổ điển, chuẩn lễ nghi triều đình hoặc giang hồ nhưng vẫn dễ hiểu trên màn ảnh.",
            pronounRules: "Hoàng thượng: Trẫm; Quan lại: Vi thần / Hạ quan / Đại nhân; Hậu cung: Bản cung / Thần thiếp / Nô tỳ; Giang hồ: Tại hạ / Cô nương / Công tử / Tiền bối / Ngươi – Ta.",
            customPrompt: "Giữ chuẩn âm Hán-Việt cho danh hiệu, chiêu thức, môn phái và địa danh cổ đại.",
            negative: ["từ lóng hiện đại", "tiếng Anh xen vào lời cổ trang", "xưng hô sai tôn ti vai vế"]
        ),
        Template(
            id: "thriller-horror",
            name: "Trinh thám · Kinh dị",
            symbol: "eye.trianglebadge.exclamationmark",
            summary: "Căng thẳng, giữ tuyệt đối manh mối, mốc thời gian và cú twist",
            genrePrompt: "Phụ đề phim Trinh thám / Hình sự / Kinh dị / Tâm lý giật gân. Giữ bầu không khí căng thẳng, lạnh gáy và độ chính xác tuyệt đối cho từng lời khai, manh mối, mốc giờ và bằng chứng.",
            pronounRules: "Phân định rõ vai vế điều tra (Thanh tra / Thám tử / Luật sư / Bác sĩ / Nhân chứng / Nghi phạm) và giữ nhất quán xuyên suốt vụ án.",
            customPrompt: "Tuyệt đối không tự suy diễn, không tiết lộ ẩn ý sớm hay làm nhẹ không khí rùng rợn.",
            negative: ["bỏ sót chi tiết manh mối", "thêm giải thích phá cú twist", "giọng bông đùa lạc điệu"]
        ),
        Template(
            id: "comedy-sitcom",
            name: "Hài hước · Sitcom",
            symbol: "face.smiling",
            summary: "Dí dỏm, bắt nhịp chơi chữ, khẩu ngữ đời thường duyên dáng",
            genrePrompt: "Phụ đề phim Hài / Sitcom / Đời thường. Nhịp thoại linh hoạt, dí dỏm, tự nhiên. Chuyển hóa khéo léo lối chơi chữ, câu châm biếm và văn hóa đại chúng sang cách nói khiến khán giả bật cười tự nhiên.",
            pronounRules: "Bạn bè thân thiết dùng Cậu – Tớ, Ông – Tôi, Mày – Tao tùy mức độ thân mật và đúng tông phim; gia đình dùng Con/Bố/Mẹ/Anh/Em tự nhiên.",
            customPrompt: "Giữ câu thoại gọn gàng đúng nhịp tung hứng hài (setup -> punchline).",
            negative: ["dịch đen câu chơi chữ làm mất duyên", "văn phong quá nghiêm túc khô khan"]
        ),
        Template(
            id: "documentary",
            name: "Tài liệu · Khoa học",
            symbol: "globe.asia.australia",
            summary: "Chuẩn mực, rõ ràng, chính xác tên khoa học, lịch sử & địa lý",
            genrePrompt: "Phụ đề phim Tài liệu / Khoa học / Lịch sử / Thiên nhiên. Văn phong chuẩn mực, mạch lạc, khách quan và giàu sức gợi hình. Chính xác về tên loài, sự kiện lịch sử, số liệu và thuật ngữ học thuật.",
            pronounRules: "Lời thuyết minh dùng ngôi thứ ba khách quan; phỏng vấn chuyên gia xưng Tôi / Chúng tôi lịch sự, chuẩn mực.",
            customPrompt: "Giữ nguyên tên khoa học hoặc thuật ngữ quốc tế phổ biến khi cần thiết, diễn đạt rõ ràng ngắn gọn.",
            negative: ["tiếng lóng thiếu trang trọng", "sai số liệu hoặc đơn vị đo", "dịch mơ hồ khái niệm khoa học"]
        )
    ]

    static var defaultTemplate: Template { all[0] }

    static func template(id: String) -> Template {
        all.first(where: { $0.id == id }) ?? defaultTemplate
    }
}

// MARK: - Scene-Aware Long-Movie Subtitle Batch Planner

struct SubtitleBatch: Equatable, Sendable {
    var cues: [SubtitleCue]
    var sceneBreakBefore: Bool
}

enum SubtitleBatchPlanner {
    static let defaultMaxCues = 24
    static let defaultMaxChars = 2000
    static let defaultSceneGapSeconds = 2.5

    /// Plans compact, scene-aligned batches containing ONLY untranslated cues so interrupted
    /// 2-hour movie sessions resume instantly from the exact last saved cue without wasted tokens.
    static func plan(
        cues: [SubtitleCue],
        excluding translatedIDs: Set<Int>,
        maxCues: Int = defaultMaxCues,
        maxChars: Int = defaultMaxChars,
        sceneGapSeconds: Double = defaultSceneGapSeconds
    ) -> [SubtitleBatch] {
        guard !cues.isEmpty else { return [] }
        let safeMaxCues = max(1, maxCues)
        let safeMaxChars = max(120, maxChars)
        let minSceneSplit = max(4, safeMaxCues / 2)

        var batches: [SubtitleBatch] = []
        var current: [SubtitleCue] = []
        var currentChars = 0
        var nextHasSceneBreak = false
        var lastIncludedIndex: Int?

        func flush() {
            guard !current.isEmpty else { return }
            batches.append(SubtitleBatch(cues: current, sceneBreakBefore: nextHasSceneBreak))
            current = []
            currentChars = 0
            nextHasSceneBreak = false
        }

        for (idx, cue) in cues.enumerated() {
            guard !translatedIDs.contains(cue.id) else {
                // Already translated: break contiguous batch so next untranslated segment gets clean boundary
                if !current.isEmpty {
                    flush()
                    nextHasSceneBreak = true
                }
                continue
            }

            let cueChars = cue.text.count + 8 // account for "[i] " prefix & newline
            let isNonContiguous = lastIncludedIndex != nil && lastIncludedIndex! + 1 != idx
            let timeGap: Double = {
                guard let prev = current.last else { return 0 }
                return max(0, cue.start - prev.end)
            }()
            let isSceneGap = timeGap >= sceneGapSeconds

            if !current.isEmpty {
                let exceedsCount = current.count >= safeMaxCues
                let exceedsChars = (currentChars + cueChars) > safeMaxChars
                let naturalSceneCut = current.count >= minSceneSplit && isSceneGap

                if isNonContiguous || exceedsCount || exceedsChars || naturalSceneCut {
                    flush()
                    nextHasSceneBreak = isSceneGap || isNonContiguous
                }
            }

            current.append(cue)
            currentChars += cueChars
            lastIncludedIndex = idx
        }
        flush()
        return batches
    }

    /// Stable SHA-256 fingerprint for a subtitle track so checkpoints match the exact loaded `.srt/.ass/.vtt`.
    static func fingerprint(for cues: [SubtitleCue]) -> String {
        guard !cues.isEmpty else { return "empty" }
        var sample = "n=\(cues.count);"
        let indices: [Int] = {
            if cues.count <= 12 {
                return Array(0..<cues.count)
            }
            let step = max(1, cues.count / 10)
            var picked = Array(stride(from: 0, to: cues.count, by: step))
            if picked.last != cues.count - 1 { picked.append(cues.count - 1) }
            return picked
        }()
        for i in indices {
            let c = cues[i]
            sample += "\(c.id):\(Int((c.start * 100).rounded()))-\(Int((c.end * 100).rounded())):\(c.text.prefix(48))|"
        }
        let digest = SHA256.hash(data: Data(sample.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Dual-Window Film Context Continuity Builder

enum SubtitleContextMemory {
    /// Builds a 4-layer cinema-specific StoryAIContext keeping film genre, world synopsis,
    /// character pronoun glossary, and user-defined negative error rules locked across all batches.
    static func buildStoryContext(
        movieTitle: String,
        genre: FilmGenreLibrary.Template,
        synopsis: String,
        glossaryEntries: [GlossaryEntry],
        targetLanguage: LyricTranslationLanguage,
        pronounRules: String? = nil,
        customPrompt: String? = nil,
        negativeRules: [String]? = nil
    ) -> StoryAIContext {
        let cleanTitle = movieTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSynopsis = synopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        var combinedSynopsis = cleanTitle.isEmpty ? "" : "Tên phim: \(cleanTitle)."
        if !cleanSynopsis.isEmpty {
            combinedSynopsis = combinedSynopsis.isEmpty ? cleanSynopsis : "\(combinedSynopsis)\n\(cleanSynopsis)"
        }

        let extraCustom = (customPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitleDirective = """
        ĐỊNH DẠNG PHỤ ĐỀ PHIM (\(targetLanguage.title)):
        - Mỗi mục [i] là MỘT câu phụ đề xuất hiện ngắn trên màn hình video; dịch ngắn gọn, tự nhiên như lời thoại phim chuyên nghiệp (tối đa 1-2 dòng).
        - Nếu một câu gốc bị ngắt đôi sang câu [i+1] kế tiếp, nối ý tự nhiên theo đúng mạch thoại nhưng vẫn giữ riêng từng thẻ [i] và [i+1] đúng thứ tự để khớp timecode.
        - Giữ nguyên nhịp cảm xúc, dấu '- ' nếu có 2 người thoại trong cùng thẻ.
        \(genre.customPrompt)\(extraCustom.isEmpty ? "" : "\n\(extraCustom)")
        """

        let cleanPronouns = (pronounRules ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let effectivePronouns = cleanPronouns.isEmpty ? genre.pronounRules : cleanPronouns
        let cleanNegatives = (negativeRules ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let effectiveNegatives = cleanNegatives.isEmpty ? genre.negative : cleanNegatives

        return StoryAIContext(
            storyID: "cinema:\(cleanTitle)",
            glossary: [:],
            glossaryEntries: glossaryEntries,
            genrePrompt: genre.genrePrompt,
            pronounRules: effectivePronouns,
            storySynopsis: combinedSynopsis,
            customPrompt: subtitleDirective,
            negative: effectiveNegatives
        )
    }

    /// Reconstructs a compact dual-memory continuity window right before `beforeCueID`:
    /// 1) Macro Film Arc Anchors: evenly sampled earlier translated lines across previous scenes
    ///    (so minute 110 remembers character names & tone from minute 10 without blowing token limits).
    /// 2) Micro Dialogue Window: the exact last `microWindowCount` (default 6) translated cues
    ///    immediately preceding this batch so mid-scene pronouns & unfinished thoughts never drift!
    static func buildRollingPreviousContext(
        allCues: [SubtitleCue],
        translatedByCueID: [Int: String],
        beforeCueID: Int,
        microWindowCount: Int = 6,
        macroAnchorCount: Int = 6
    ) -> String? {
        guard !translatedByCueID.isEmpty else { return nil }
        let priorSlice: ArraySlice<SubtitleCue>
        if let pos = allCues.firstIndex(where: { $0.id == beforeCueID }) {
            priorSlice = allCues[..<pos]
        } else {
            priorSlice = allCues[...]
        }
        let priorTranslated = priorSlice.filter { translatedByCueID[$0.id]?.isEmpty == false }
        guard !priorTranslated.isEmpty else { return nil }

        let microCount = max(1, microWindowCount)
        let microSlice = Array(priorTranslated.suffix(microCount))
        let earlierPool = priorTranslated.count > microCount
            ? Array(priorTranslated.prefix(priorTranslated.count - microCount))
            : []

        var sections: [String] = []

        if !earlierPool.isEmpty && macroAnchorCount > 0 {
            let count = min(macroAnchorCount, earlierPool.count)
            let strideStep = max(1, earlierPool.count / count)
            var anchors: [String] = []
            var idx = 0
            while idx < earlierPool.count && anchors.count < count {
                let cue = earlierPool[idx]
                if let trans = translatedByCueID[cue.id] {
                    let t = TimeCodes.format(cue.start)
                    let origOneLine = cue.text.replacingOccurrences(of: "\n", with: " / ").prefix(72)
                    let trOneLine = trans.replacingOccurrences(of: "\n", with: " / ").prefix(88)
                    anchors.append("(\(t)) \(origOneLine) => \(trOneLine)")
                }
                idx += strideStep
            }
            if !anchors.isEmpty {
                sections.append("MỐC NGỮ CẢNH & XƯNG HÔ TỪ CÁC CẢNH TRƯỚC TRONG PHIM:\n" + anchors.joined(separator: "\n"))
            }
        }

        let microLines: [String] = microSlice.compactMap { cue in
            guard let trans = translatedByCueID[cue.id] else { return nil }
            let origOneLine = cue.text.replacingOccurrences(of: "\n", with: " / ").prefix(110)
            let trOneLine = trans.replacingOccurrences(of: "\n", with: " / ").prefix(130)
            return "- [Gốc] \(origOneLine) => [Đã dịch] \(trOneLine)"
        }
        if !microLines.isEmpty {
            sections.append("LỜI THOẠI LIỀN KỀ NGAY TRƯỚC ĐOẠN NÀY (GIỮ NGUYÊN MẠCH & XƯNG HÔ):\n" + microLines.joined(separator: "\n"))
        }

        guard !sections.isEmpty else { return nil }
        return sections.joined(separator: "\n\n")
    }
}

// MARK: - Live Batch Error Record & Shared Per-Series Profile (Bảng tên & Bảng lỗi xuyên tập)

struct SubtitleTranslationErrorEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var batchIndex: Int
    var timeRange: String
    var cueCount: Int
    var reason: String
    var timestamp: Date
    var cueIDs: [Int]

    init(
        id: String = UUID().uuidString,
        batchIndex: Int,
        timeRange: String,
        cueCount: Int,
        reason: String,
        timestamp: Date = Date(),
        cueIDs: [Int]
    ) {
        self.id = id
        self.batchIndex = batchIndex
        self.timeRange = timeRange
        self.cueCount = cueCount
        self.reason = reason
        self.timestamp = timestamp
        self.cueIDs = cueIDs
    }
}

struct SubtitleSeriesProfile: Codable, Equatable, Sendable {
    var seriesKey: String
    var genreID: String
    var synopsis: String
    var pronounRules: String
    var customPrompt: String
    var glossaryEntries: [GlossaryEntry]
    var negativeRules: [String]
    var updatedAt: Date
}

// MARK: - Atomic Disk Checkpoint Store (Survives App Kill, Session Cut & Rate Limits)

struct SubtitleTranslationCheckpoint: Codable, Equatable, Sendable {
    var mediaKey: String
    var subtitleFingerprint: String
    var targetLanguage: LyricTranslationLanguage
    var genreID: String
    var synopsis: String
    var pronounRules: String
    var customPrompt: String
    var glossaryEntries: [GlossaryEntry]
    var negativeRules: [String]
    var errorLog: [SubtitleTranslationErrorEntry]
    var translatedByCueID: [Int: String]
    var updatedAt: Date

    init(
        mediaKey: String,
        subtitleFingerprint: String,
        targetLanguage: LyricTranslationLanguage,
        genreID: String,
        synopsis: String,
        pronounRules: String = "",
        customPrompt: String = "",
        glossaryEntries: [GlossaryEntry],
        negativeRules: [String] = [],
        errorLog: [SubtitleTranslationErrorEntry] = [],
        translatedByCueID: [Int: String],
        updatedAt: Date
    ) {
        self.mediaKey = mediaKey
        self.subtitleFingerprint = subtitleFingerprint
        self.targetLanguage = targetLanguage
        self.genreID = genreID
        self.synopsis = synopsis
        self.pronounRules = pronounRules
        self.customPrompt = customPrompt
        self.glossaryEntries = glossaryEntries
        self.negativeRules = negativeRules
        self.errorLog = errorLog
        self.translatedByCueID = translatedByCueID
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case mediaKey, subtitleFingerprint, targetLanguage, genreID, synopsis, pronounRules, customPrompt
        case glossaryEntries, negativeRules, errorLog, translatedByCueID, updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mediaKey = try c.decode(String.self, forKey: .mediaKey)
        subtitleFingerprint = try c.decode(String.self, forKey: .subtitleFingerprint)
        targetLanguage = try c.decode(LyricTranslationLanguage.self, forKey: .targetLanguage)
        genreID = try c.decodeIfPresent(String.self, forKey: .genreID) ?? FilmGenreLibrary.defaultTemplate.id
        synopsis = try c.decodeIfPresent(String.self, forKey: .synopsis) ?? ""
        pronounRules = try c.decodeIfPresent(String.self, forKey: .pronounRules) ?? ""
        customPrompt = try c.decodeIfPresent(String.self, forKey: .customPrompt) ?? ""
        glossaryEntries = try c.decodeIfPresent([GlossaryEntry].self, forKey: .glossaryEntries) ?? []
        negativeRules = try c.decodeIfPresent([String].self, forKey: .negativeRules) ?? []
        errorLog = try c.decodeIfPresent([SubtitleTranslationErrorEntry].self, forKey: .errorLog) ?? []
        translatedByCueID = try c.decodeIfPresent([Int: String].self, forKey: .translatedByCueID) ?? [:]
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }
}

final class SubtitleTranslationStore: @unchecked Sendable {
    static let shared = SubtitleTranslationStore()

    private let directory: URL
    private let fm = FileManager.default

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = base
                .appendingPathComponent("Meine", isDirectory: true)
                .appendingPathComponent("SubtitleTranslations", isDirectory: true)
        }
    }

    static func storageKey(mediaKey: String, subtitleFingerprint: String, targetLanguage: LyricTranslationLanguage) -> String {
        let raw = "\(mediaKey)|\(targetLanguage.rawValue)|\(subtitleFingerprint)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func seriesProfileKey(seriesKey: String) -> String {
        let digest = SHA256.hash(data: Data("series-profile|\(seriesKey)".utf8))
        return "series_" + digest.map { String(format: "%02x", $0) }.joined()
    }

    private func fileURL(mediaKey: String, subtitleFingerprint: String, targetLanguage: LyricTranslationLanguage) -> URL {
        let key = Self.storageKey(mediaKey: mediaKey, subtitleFingerprint: subtitleFingerprint, targetLanguage: targetLanguage)
        return directory.appendingPathComponent("\(key).json")
    }

    private func seriesProfileURL(seriesKey: String) -> URL {
        directory.appendingPathComponent("\(Self.seriesProfileKey(seriesKey: seriesKey)).json")
    }

    func load(mediaKey: String, subtitleFingerprint: String, targetLanguage: LyricTranslationLanguage) -> SubtitleTranslationCheckpoint? {
        let url = fileURL(mediaKey: mediaKey, subtitleFingerprint: subtitleFingerprint, targetLanguage: targetLanguage)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SubtitleTranslationCheckpoint.self, from: data)
    }

    func save(_ checkpoint: SubtitleTranslationCheckpoint) {
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = fileURL(
            mediaKey: checkpoint.mediaKey,
            subtitleFingerprint: checkpoint.subtitleFingerprint,
            targetLanguage: checkpoint.targetLanguage
        )
        guard let data = try? JSONEncoder().encode(checkpoint) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func loadSeriesProfile(seriesKey: String) -> SubtitleSeriesProfile? {
        guard !seriesKey.isEmpty else { return nil }
        let url = seriesProfileURL(seriesKey: seriesKey)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SubtitleSeriesProfile.self, from: data)
    }

    func saveSeriesProfile(_ profile: SubtitleSeriesProfile) {
        guard !profile.seriesKey.isEmpty else { return }
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = seriesProfileURL(seriesKey: profile.seriesKey)
        guard let data = try? JSONEncoder().encode(profile) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func clear(mediaKey: String, subtitleFingerprint: String, targetLanguage: LyricTranslationLanguage) {
        let url = fileURL(mediaKey: mediaKey, subtitleFingerprint: subtitleFingerprint, targetLanguage: targetLanguage)
        try? fm.removeItem(at: url)
    }
}

// MARK: - SRT Exporter

enum SRTExporter {
    static func formatTimestamp(_ seconds: Double) -> String {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let totalMillis = Int((safe * 1000.0).rounded())
        let ms = totalMillis % 1000
        let totalSec = totalMillis / 1000
        let s = totalSec % 60
        let m = (totalSec / 60) % 60
        let h = totalSec / 3600
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }

    static func export(
        cues: [SubtitleCue],
        translatedByCueID: [Int: String],
        mode: SubtitleDisplayMode
    ) -> String {
        var blocks: [String] = []
        blocks.reserveCapacity(cues.count)
        for (idx, cue) in cues.enumerated() {
            let start = formatTimestamp(cue.start)
            let end = formatTimestamp(max(cue.end, cue.start + 0.1))
            let translated = translatedByCueID[cue.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let body: String
            switch mode {
            case .original:
                body = cue.text
            case .translated:
                body = (translated?.isEmpty == false) ? translated! : cue.text
            case .bilingual:
                if let translated, !translated.isEmpty, translated != cue.text {
                    body = "\(translated)\n\(cue.text)"
                } else {
                    body = cue.text
                }
            }
            blocks.append("\(idx + 1)\n\(start) --> \(end)\n\(body)")
        }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    static func writeTemporarySRT(
        title: String,
        cues: [SubtitleCue],
        translatedByCueID: [Int: String],
        mode: SubtitleDisplayMode
    ) -> URL? {
        let srt = export(cues: cues, translatedByCueID: translatedByCueID, mode: mode)
        let safeName = title
            .replacingOccurrences(of: #"[^A-Za-z0-9_\-\p{L} ]+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = safeName.isEmpty ? "Meine_Subtitle" : String(safeName.prefix(48))
        let suffix = mode == .bilingual ? "_bilingual" : "_AI"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(base)\(suffix).srt")
        do {
            try srt.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - Live Resilient Long-Movie AI Subtitle Translator

@MainActor
final class MovieSubtitleTranslator: ObservableObject {
    @Published var translatedByCueID: [Int: String] = [:]
    @Published var targetLanguage: LyricTranslationLanguage = .vi
    @Published var selectedGenreID: String = FilmGenreLibrary.defaultTemplate.id
    @Published var synopsis: String = ""
    @Published var pronounRules: String = FilmGenreLibrary.defaultTemplate.pronounRules
    @Published var customPrompt: String = ""
    @Published var glossaryEntries: [GlossaryEntry] = []
    @Published var negativeRules: [String] = FilmGenreLibrary.defaultTemplate.negative
    @Published var errorLog: [SubtitleTranslationErrorEntry] = []

    @Published var isTranslating = false
    @Published var currentBatchIndex = 0
    @Published var totalBatchCount = 0
    @Published var totalCueCount = 0
    @Published var statusMessage: String? = nil
    @Published var lastError: String? = nil {
        didSet {
            errorDismissTask?.cancel()
            guard let msg = lastError else { return }
            errorDismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, let self else { return }
                if self.lastError == msg {
                    self.lastError = nil
                }
            }
        }
    }

    private let store: SubtitleTranslationStore
    private let client: AIGatewayClient
    private var mediaKey: String = ""
    private var seriesKey: String = ""
    private var movieTitle: String = ""
    private var subtitleFingerprint: String = ""
    private var activeTask: Task<Void, Never>?
    private var errorDismissTask: Task<Void, Never>?
    private var runGeneration: Int = 0
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid

    init(store: SubtitleTranslationStore = .shared, client: AIGatewayClient = .shared) {
        self.store = store
        self.client = client
    }

    var selectedGenre: FilmGenreLibrary.Template {
        FilmGenreLibrary.template(id: selectedGenreID)
    }

    var translatedCount: Int { translatedByCueID.count }

    var remainingCount: Int { max(0, totalCueCount - translatedByCueID.count) }

    var progressFraction: Double {
        guard totalCueCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(translatedByCueID.count) / Double(totalCueCount)))
    }

    var isComplete: Bool {
        totalCueCount > 0 && translatedByCueID.count >= totalCueCount
    }

    /// Binds to a movie + subtitle track and immediately restores any previously saved checkpoint
    /// and shared per-series Bảng tên / Bảng lỗi profile from disk.
    func bind(mediaKey: String, seriesKey: String? = nil, movieTitle: String, cues: [SubtitleCue]) {
        let newFP = SubtitleBatchPlanner.fingerprint(for: cues)
        let resolvedSeries = (seriesKey?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? seriesKey!.trimmingCharacters(in: .whitespacesAndNewlines)
            : mediaKey
        let sameBinding = (self.mediaKey == mediaKey && self.seriesKey == resolvedSeries && self.subtitleFingerprint == newFP && self.totalCueCount == cues.count)
        if sameBinding { return }

        pause()
        self.mediaKey = mediaKey
        self.seriesKey = resolvedSeries
        self.movieTitle = movieTitle
        self.subtitleFingerprint = newFP
        self.totalCueCount = cues.count
        self.lastError = nil
        self.statusMessage = nil
        self.currentBatchIndex = 0
        self.totalBatchCount = 0

        restoreCheckpoint(validCueIDs: Set(cues.map(\.id)))
    }

    func switchTargetLanguage(_ lang: LyricTranslationLanguage, cues: [SubtitleCue]) {
        guard lang != targetLanguage else { return }
        pause()
        targetLanguage = lang
        lastError = nil
        statusMessage = nil
        restoreCheckpoint(validCueIDs: Set(cues.map(\.id)))
    }

    func selectGenre(_ genreID: String, replaceDefaults: Bool = false) {
        let prevDefault = selectedGenre
        selectedGenreID = genreID
        let next = selectedGenre
        if replaceDefaults || pronounRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pronounRules == prevDefault.pronounRules {
            pronounRules = next.pronounRules
        }
        if replaceDefaults || negativeRules.isEmpty || negativeRules == prevDefault.negative {
            negativeRules = next.negative
        }
        persistCheckpoint()
    }

    func addGlossaryEntry(original: String, translated: String, pronoun: String) {
        let o = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = translated.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = pronoun.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !o.isEmpty, !t.isEmpty else { return }
        if let idx = glossaryEntries.firstIndex(where: { $0.original.caseInsensitiveCompare(o) == .orderedSame }) {
            glossaryEntries[idx] = GlossaryEntry(original: o, translated: t, pronoun: p)
        } else {
            glossaryEntries.append(GlossaryEntry(original: o, translated: t, pronoun: p))
        }
        persistCheckpoint()
    }

    /// Parses bulk cast/name lines (`Original = Translated | Pronoun`, `Original -> Translated`, or tab/colon-separated).
    @discardableResult
    func importGlossaryBulk(_ rawText: String) -> Int {
        var added = 0
        for rawLine in rawText.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            var mainPart = line
            var pronoun = ""
            if let pipe = line.firstIndex(of: "|") {
                mainPart = String(line[..<pipe]).trimmingCharacters(in: .whitespaces)
                pronoun = String(line[line.index(after: pipe)...]).trimmingCharacters(in: .whitespaces)
            }
            let pair: (String, String)? = {
                for sep in ["->", "=>", "→", "=", "\t", ":"] {
                    if let range = mainPart.range(of: sep) {
                        let left = String(mainPart[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                        let right = String(mainPart[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                        if !left.isEmpty && !right.isEmpty { return (left, right) }
                    }
                }
                return nil
            }()
            if let (orig, trans) = pair {
                if let idx = glossaryEntries.firstIndex(where: { $0.original.caseInsensitiveCompare(orig) == .orderedSame }) {
                    glossaryEntries[idx] = GlossaryEntry(original: orig, translated: trans, pronoun: pronoun)
                } else {
                    glossaryEntries.append(GlossaryEntry(original: orig, translated: trans, pronoun: pronoun))
                }
                added += 1
            }
        }
        if added > 0 { persistCheckpoint() }
        return added
    }

    func removeGlossaryEntry(_ entry: GlossaryEntry) {
        glossaryEntries.removeAll { $0.id == entry.id }
        persistCheckpoint()
    }

    func addNegativeRule(_ raw: String) {
        let items = raw
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !items.isEmpty else { return }
        for item in items {
            if !negativeRules.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
                negativeRules.append(item)
            }
        }
        persistCheckpoint()
    }

    func removeNegativeRule(_ rule: String) {
        negativeRules.removeAll { $0 == rule }
        persistCheckpoint()
    }

    func setNegativeRulesFromCSV(_ csv: String) {
        let parsed = csv
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        negativeRules = parsed.filter { seen.insert($0.lowercased()).inserted }
        persistCheckpoint()
    }

    func resetNegativeRulesToGenre() {
        negativeRules = selectedGenre.negative
        persistCheckpoint()
    }

    func clearErrorLog() {
        errorLog.removeAll()
        lastError = nil
        persistCheckpoint()
    }

    func saveContextMetadata() {
        persistCheckpoint()
    }

    /// Resolves what to render on-screen for a given cue under the chosen display mode.
    func displayLines(for cue: SubtitleCue, mode: SubtitleDisplayMode) -> (primary: String, secondary: String?) {
        let translated = translatedByCueID[cue.id]?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .original:
            return (cue.text, nil)
        case .translated:
            if let translated, !translated.isEmpty {
                return (translated, nil)
            }
            return (cue.text, nil)
        case .bilingual:
            if let translated, !translated.isEmpty, translated != cue.text {
                return (translated, cue.text)
            }
            return (cue.text, nil)
        }
    }

    /// Starts or resumes chunked AI subtitle translation from the exact last saved cue.
    /// Strict error transparency: NEVER silently switches providers on HTTP 429/401/403/localhost failure!
    func startOrResume(
        cues: [SubtitleCue],
        config: AIGatewayConfig,
        maxCuesPerBatch: Int = SubtitleBatchPlanner.defaultMaxCues,
        maxCharsPerBatch: Int = SubtitleBatchPlanner.defaultMaxChars
    ) {
        guard !cues.isEmpty else {
            lastError = "Chưa có phụ đề để dịch. Hãy nạp file .srt / .ass / .vtt trước."
            return
        }
        if AIModelCapability.classify(modelID: config.model, providerKind: config.provider) == .speech {
            lastError = "Model hiện tại là model giọng nói (TTS). Vui lòng chọn một model văn bản trong AI & Providers để dịch phụ đề."
            return
        }
        let isLocalEndpoint = config.provider.isLocal
            || config.baseURL.lowercased().contains("localhost")
            || config.baseURL.lowercased().contains("127.0.0.1")
            || config.baseURL.lowercased().contains(".local")
        if !isLocalEndpoint && config.provider != .antigravity && config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lastError = "Chưa có khóa xác thực AI. Vào Cài đặt → AI & Providers để đăng nhập."
            return
        }
        if isTranslating { return }

        let fp = SubtitleBatchPlanner.fingerprint(for: cues)
        if subtitleFingerprint != fp {
            subtitleFingerprint = fp
            totalCueCount = cues.count
        }
        persistCheckpoint()

        let batches = SubtitleBatchPlanner.plan(
            cues: cues,
            excluding: Set(translatedByCueID.keys),
            maxCues: maxCuesPerBatch,
            maxChars: maxCharsPerBatch
        )
        if batches.isEmpty {
            errorLog.removeAll()
            statusMessage = "Đã dịch hoàn tất \(cues.count)/\(cues.count) câu phụ đề."
            lastError = nil
            return
        }

        runGeneration &+= 1
        let generation = runGeneration

        isTranslating = true
        lastError = nil
        currentBatchIndex = 0
        totalBatchCount = batches.count
        statusMessage = "Đang chuẩn bị dịch \(remainingCount) câu còn lại (\(batches.count) lô)…"

        beginBackgroundExecution()

        activeTask = Task { [weak self] in
            guard let self else { return }
            await self.runBatches(cues: cues, batches: batches, config: config, generation: generation)
        }
    }

    func waitUntilFinished() async {
        await activeTask?.value
    }

    func pause() {
        runGeneration &+= 1
        activeTask?.cancel()
        activeTask = nil
        if isTranslating {
            isTranslating = false
            persistCheckpoint()
            statusMessage = "Đã tạm dừng (\(translatedByCueID.count)/\(totalCueCount) câu)."
        }
        endBackgroundExecution()
    }

    func clearSavedTranslations(cues: [SubtitleCue]) {
        pause()
        translatedByCueID = [:]
        errorLog = []
        lastError = nil
        statusMessage = "Đã xóa bản dịch đã lưu."
        if !mediaKey.isEmpty, !subtitleFingerprint.isEmpty {
            store.clear(mediaKey: mediaKey, subtitleFingerprint: subtitleFingerprint, targetLanguage: targetLanguage)
        }
        totalCueCount = cues.count
    }

    // MARK: - Internal Batch Pipeline

    private func pruneResolvedErrors() {
        errorLog.removeAll { entry in
            !entry.cueIDs.isEmpty && entry.cueIDs.allSatisfy { translatedByCueID[$0]?.isEmpty == false }
        }
    }

    private func recordBatchError(batchIndex: Int, batch: SubtitleBatch, reason: String) {
        let startT = batch.cues.first.map { TimeCodes.format($0.start) } ?? "00:00"
        let endT = batch.cues.last.map { TimeCodes.format($0.end) } ?? startT
        let rangeText = startT == endT ? startT : "\(startT)–\(endT)"
        let entry = SubtitleTranslationErrorEntry(
            batchIndex: batchIndex,
            timeRange: rangeText,
            cueCount: batch.cues.count,
            reason: reason,
            cueIDs: batch.cues.map(\.id)
        )
        errorLog.insert(entry, at: 0)
        if errorLog.count > 40 {
            errorLog = Array(errorLog.prefix(40))
        }
    }

    private func runBatches(cues: [SubtitleCue], batches: [SubtitleBatch], config: AIGatewayConfig, generation: Int) async {
        defer {
            if generation == runGeneration {
                isTranslating = false
                activeTask = nil
                persistCheckpoint()
                endBackgroundExecution()
            }
        }

        let storyContext = SubtitleContextMemory.buildStoryContext(
            movieTitle: movieTitle,
            genre: selectedGenre,
            synopsis: synopsis,
            glossaryEntries: glossaryEntries,
            targetLanguage: targetLanguage,
            pronounRules: pronounRules,
            customPrompt: customPrompt,
            negativeRules: negativeRules
        )

        for (index, batch) in batches.enumerated() {
            guard generation == runGeneration, !Task.isCancelled else { return }

            currentBatchIndex = index + 1
            let firstTime = batch.cues.first.map { TimeCodes.format($0.start) } ?? "00:00"
            statusMessage = "Đang dịch lô \(index + 1)/\(batches.count) (mốc \(firstTime) · \(translatedByCueID.count)/\(cues.count) câu)…"

            let rollingPrev = SubtitleContextMemory.buildRollingPreviousContext(
                allCues: cues,
                translatedByCueID: translatedByCueID,
                beforeCueID: batch.cues.first?.id ?? 0
            )

            do {
                let translated = try await client.translate(
                    segments: batch.cues.map(\.text),
                    context: storyContext,
                    previousContext: rollingPrev,
                    using: config,
                    targetLanguageName: targetLanguage.title
                )
                guard generation == runGeneration, !Task.isCancelled else { return }

                var missingCues: [SubtitleCue] = []
                for (offset, cue) in batch.cues.enumerated() {
                    let text = offset < translated.count
                        ? translated[offset].trimmingCharacters(in: .whitespacesAndNewlines)
                        : ""
                    if !text.isEmpty {
                        translatedByCueID[cue.id] = text
                    } else {
                        missingCues.append(cue)
                    }
                }
                pruneResolvedErrors()
                persistCheckpoint()

                if !missingCues.isEmpty && generation == runGeneration && !Task.isCancelled {
                    try await recoverMissingCues(
                        allCues: cues,
                        missingCues: missingCues,
                        context: storyContext,
                        config: config,
                        generation: generation
                    )
                    guard generation == runGeneration, !Task.isCancelled else { return }
                    let stillMissing = missingCues.filter { translatedByCueID[$0.id]?.isEmpty != false }
                    if !stillMissing.isEmpty {
                        let startT = stillMissing.first.map { TimeCodes.format($0.start) } ?? firstTime
                        let endT = stillMissing.last.map { TimeCodes.format($0.end) } ?? startT
                        errorLog.insert(
                            SubtitleTranslationErrorEntry(
                                batchIndex: index + 1,
                                timeRange: "\(startT)–\(endT)",
                                cueCount: stillMissing.count,
                                reason: "AI bỏ sót \(stillMissing.count) câu sau khi thử bổ sung — chạm Dịch lại để điền đủ.",
                                cueIDs: stillMissing.map(\.id)
                            ),
                            at: 0
                        )
                    }
                    pruneResolvedErrors()
                    persistCheckpoint()
                }
            } catch is CancellationError {
                guard generation == runGeneration else { return }
                statusMessage = "Đã tạm dừng & lưu \(translatedByCueID.count)/\(cues.count) câu."
                persistCheckpoint()
                return
            } catch let gwError as AIGatewayError {
                guard generation == runGeneration, !Task.isCancelled else { return }
                // STRICT ERROR TRANSPARENCY: halt immediately on 429 / 401 / 403 / unreachable host.
                lastError = gwError.hudText
                recordBatchError(batchIndex: index + 1, batch: batch, reason: gwError.hudText)
                statusMessage = "Đã lưu \(translatedByCueID.count)/\(cues.count) câu."
                persistCheckpoint()
                return
            } catch {
                guard generation == runGeneration, !Task.isCancelled else { return }
                let msg = "Lỗi kết nối lô \(index + 1): \(error.localizedDescription)"
                lastError = msg
                recordBatchError(batchIndex: index + 1, batch: batch, reason: msg)
                statusMessage = "Đã lưu \(translatedByCueID.count)/\(cues.count) câu."
                persistCheckpoint()
                return
            }
        }

        guard generation == runGeneration, !Task.isCancelled else { return }
        pruneResolvedErrors()
        if translatedByCueID.count >= cues.count {
            statusMessage = "Hoàn tất dịch \(cues.count)/\(cues.count) câu phụ đề (\(targetLanguage.title))."
        } else {
            statusMessage = "Đã dịch \(translatedByCueID.count)/\(cues.count) câu (còn \(cues.count - translatedByCueID.count))."
        }
    }

    private func recoverMissingCues(
        allCues: [SubtitleCue],
        missingCues: [SubtitleCue],
        context: StoryAIContext,
        config: AIGatewayConfig,
        generation: Int
    ) async throws {
        let chunkSize = 8
        var start = 0
        while start < missingCues.count {
            guard generation == runGeneration, !Task.isCancelled else { return }
            let end = min(start + chunkSize, missingCues.count)
            let sub = Array(missingCues[start..<end])
            let prev = SubtitleContextMemory.buildRollingPreviousContext(
                allCues: allCues,
                translatedByCueID: translatedByCueID,
                beforeCueID: sub.first?.id ?? 0
            )
            let recovered = try await client.translate(
                segments: sub.map(\.text),
                context: context,
                previousContext: prev,
                using: config,
                targetLanguageName: targetLanguage.title
            )
            guard generation == runGeneration, !Task.isCancelled else { return }
            for (offset, cue) in sub.enumerated() {
                if offset < recovered.count {
                    let clean = recovered[offset].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty {
                        translatedByCueID[cue.id] = clean
                    }
                }
            }
            start = end
        }
    }

    private func restoreCheckpoint(validCueIDs: Set<Int>) {
        // Hydrate shared Series Profile first so Episode 2..N inherit Bảng tên & Bảng lỗi automatically!
        if let profile = store.loadSeriesProfile(seriesKey: seriesKey) {
            selectedGenreID = profile.genreID
            synopsis = profile.synopsis
            pronounRules = profile.pronounRules.isEmpty ? selectedGenre.pronounRules : profile.pronounRules
            customPrompt = profile.customPrompt
            glossaryEntries = profile.glossaryEntries
            negativeRules = profile.negativeRules.isEmpty ? selectedGenre.negative : profile.negativeRules
        } else {
            selectedGenreID = FilmGenreLibrary.defaultTemplate.id
            synopsis = ""
            customPrompt = ""
            glossaryEntries = []
            pronounRules = selectedGenre.pronounRules
            negativeRules = selectedGenre.negative
        }

        guard !mediaKey.isEmpty, !subtitleFingerprint.isEmpty,
              let saved = store.load(mediaKey: mediaKey, subtitleFingerprint: subtitleFingerprint, targetLanguage: targetLanguage) else {
            translatedByCueID = [:]
            errorLog = []
            return
        }
        selectedGenreID = saved.genreID
        if !saved.synopsis.isEmpty { synopsis = saved.synopsis }
        if !saved.pronounRules.isEmpty { pronounRules = saved.pronounRules }
        if !saved.customPrompt.isEmpty { customPrompt = saved.customPrompt }
        if !saved.glossaryEntries.isEmpty { glossaryEntries = saved.glossaryEntries }
        if !saved.negativeRules.isEmpty { negativeRules = saved.negativeRules }
        errorLog = saved.errorLog
        translatedByCueID = saved.translatedByCueID.filter { validCueIDs.contains($0.key) && !$0.value.isEmpty }
        pruneResolvedErrors()
        if !translatedByCueID.isEmpty {
            statusMessage = "Đã khôi phục \(translatedByCueID.count)/\(totalCueCount) câu đã dịch từ bộ nhớ."
        }
    }

    private func persistCheckpoint() {
        if !seriesKey.isEmpty {
            let profile = SubtitleSeriesProfile(
                seriesKey: seriesKey,
                genreID: selectedGenreID,
                synopsis: synopsis,
                pronounRules: pronounRules,
                customPrompt: customPrompt,
                glossaryEntries: glossaryEntries,
                negativeRules: negativeRules,
                updatedAt: Date()
            )
            store.saveSeriesProfile(profile)
        }
        guard !mediaKey.isEmpty, !subtitleFingerprint.isEmpty else { return }
        let cp = SubtitleTranslationCheckpoint(
            mediaKey: mediaKey,
            subtitleFingerprint: subtitleFingerprint,
            targetLanguage: targetLanguage,
            genreID: selectedGenreID,
            synopsis: synopsis,
            pronounRules: pronounRules,
            customPrompt: customPrompt,
            glossaryEntries: glossaryEntries,
            negativeRules: negativeRules,
            errorLog: errorLog,
            translatedByCueID: translatedByCueID,
            updatedAt: Date()
        )
        store.save(cp)
    }

    private final class BGTaskBox: @unchecked Sendable {
        var id: UIBackgroundTaskIdentifier = .invalid
    }

    private func beginBackgroundExecution() {
        endBackgroundExecution()
        let box = BGTaskBox()
        let taskID = UIApplication.shared.beginBackgroundTask(withName: "meine.subtitle.translate") { [weak self] in
            Task { @MainActor in
                if let self {
                    self.pause()
                } else if box.id != .invalid {
                    UIApplication.shared.endBackgroundTask(box.id)
                }
            }
        }
        box.id = taskID
        bgTaskID = taskID
    }

    private func endBackgroundExecution() {
        if bgTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskID)
            bgTaskID = .invalid
        }
    }
}
