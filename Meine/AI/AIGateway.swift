import BackgroundTasks
import Foundation

enum ProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case openAICompatible, gemini, antigravity, claude, elevenLabs, azureSpeech, localPiper, localKokoro, localXTTS, localOnDevice
    var id: String { rawValue }
    var title: String {
        switch self {
        case .openAICompatible: return "OpenAI-Compatible"
        case .gemini: return "Google Gemini"
        case .antigravity: return "Antigravity (Google)"
        case .claude: return "Anthropic Claude"
        case .elevenLabs: return "ElevenLabs TTS"
        case .azureSpeech: return "Azure Speech TTS"
        case .localPiper: return "Piper LAN TTS"
        case .localKokoro: return "Kokoro LAN TTS"
        case .localXTTS: return "XTTS LAN TTS"
        case .localOnDevice: return "AI Cục bộ (On-Device)"
        }
    }

    var isLocal: Bool {
        switch self {
        case .localPiper, .localKokoro, .localXTTS, .localOnDevice: return true
        default: return false
        }
    }

    var isTTSOnly: Bool {
        switch self {
        case .elevenLabs, .azureSpeech, .localPiper, .localKokoro, .localXTTS: return true
        default: return false
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openAICompatible: return "https://api.openai.com"
        case .gemini: return "https://generativelanguage.googleapis.com"
        case .antigravity: return "https://cloudcode-pa.googleapis.com"
        case .claude: return "https://api.anthropic.com"
        case .elevenLabs: return "https://api.elevenlabs.io"
        case .azureSpeech: return "https://eastasia.tts.speech.microsoft.com"
        case .localPiper: return "http://192.168.1.10:5000"
        case .localKokoro: return "http://192.168.1.10:8880"
        case .localXTTS: return "http://192.168.1.10:8020"
        case .localOnDevice: return "localai://ondevice"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAICompatible: return "gpt-4o-mini"
        case .gemini: return "gemini-2.5-flash"
        case .antigravity: return "gemini-2.5-flash"
        case .claude: return "claude-sonnet-4-20250514"
        case .elevenLabs: return "eleven_multilingual_v2"
        case .azureSpeech: return "vi-VN-HoaiMyNeural"
        case .localPiper: return "vi_VN-vais1000-medium"
        case .localKokoro: return "kokoro-v1"
        case .localXTTS: return "xtts_v2"
        case .localOnDevice: return "apple-nmt-local"
        }
    }
}

/// Model-first capability classification: text models translate, speech models synthesize voice (TTS).
enum AIModelCapability: String, Codable, Sendable, CaseIterable {
    case text
    case speech

    var badge: String {
        switch self {
        case .text: return "Dịch"
        case .speech: return "TTS"
        }
    }

    static func classify(modelID: String, providerKind: ProviderKind = .openAICompatible) -> AIModelCapability {
        if providerKind.isTTSOnly { return .speech }
        return classifyModelName(modelID)
    }

    static func classify(modelID: String, vendor: AIProviderVendor?) -> AIModelCapability {
        if let vendor {
            switch vendor {
            case .elevenLabs, .azureSpeech, .localTTS:
                return .speech
            default:
                break
            }
        }
        return classifyModelName(modelID)
    }

    private static func classifyModelName(_ raw: String) -> AIModelCapability {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return .text }
        let speechTokens = [
            "tts", "ttsvn", "vieneu", "korva", "speech", "kokoro", "piper", "xtts", "eleven_",
            "neural", "playai-tts", "cosyvoice", "fish-speech",
            "orpheus", "chatterbox", "bark", "audio-preview", "voice"
        ]
        if speechTokens.contains(where: { lower.contains($0) }) {
            return .speech
        }
        return .text
    }
}

enum AIGatewayError: Error, LocalizedError, Equatable {
    case rateLimited(http: Int)
    case unauthorized(http: Int)
    case httpError(Int, String)
    case localhostUnreachable(url: URL)
    case transport(String)

    var errorDescription: String? { hudText }

    var hudText: String {
        switch self {
        case .rateLimited(let code):
            return "Hết hạn ngạch API (HTTP \(code)). Đổi provider hoặc kiểm tra hạn mức."
        case .unauthorized(let code):
            return "API key không hợp lệ hoặc hết quyền truy cập (HTTP \(code))."
        case .httpError(_, let message):
            return message
        case .localhostUnreachable(let url):
            return "Không kết nối được Localhost \(url.absoluteString). Kiểm tra IP LAN & máy chủ."
        case .transport(let message):
            return message
        }
    }
}

struct AIGatewayConfig: Codable, Equatable, Sendable {
    var provider: ProviderKind
    var baseURL: String
    var model: String
    var apiKey: String
    var deepLApiKey: String
    var ttsVoiceID: String
    var useBearerAuth: Bool
    var appendV1Suffix: Bool
    var azureHeaderMode: Bool
    var customUserAgent: String?
    var useResponsesAPI: Bool
    var cloudProjectID: String?
    var chatgptAccountID: String?
    var copilotHeaders: Bool

    init(
        provider: ProviderKind,
        baseURL: String,
        model: String,
        apiKey: String,
        deepLApiKey: String = "",
        ttsVoiceID: String = "alloy",
        useBearerAuth: Bool = false,
        appendV1Suffix: Bool = true,
        azureHeaderMode: Bool = false,
        customUserAgent: String? = nil,
        useResponsesAPI: Bool = false,
        cloudProjectID: String? = nil,
        chatgptAccountID: String? = nil,
        copilotHeaders: Bool = false
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.deepLApiKey = deepLApiKey
        self.ttsVoiceID = ttsVoiceID
        self.useBearerAuth = useBearerAuth
        self.appendV1Suffix = appendV1Suffix
        self.azureHeaderMode = azureHeaderMode
        self.customUserAgent = customUserAgent
        self.useResponsesAPI = useResponsesAPI
        self.cloudProjectID = cloudProjectID
        self.chatgptAccountID = chatgptAccountID
        self.copilotHeaders = copilotHeaders
    }

    private enum CodingKeys: String, CodingKey {
        case provider, baseURL, model, apiKey, deepLApiKey, ttsVoiceID
        case useBearerAuth, appendV1Suffix, azureHeaderMode, customUserAgent
        case useResponsesAPI, cloudProjectID, chatgptAccountID, copilotHeaders
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        provider = try c.decodeIfPresent(ProviderKind.self, forKey: .provider) ?? .openAICompatible
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? provider.defaultBaseURL
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? provider.defaultModel
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        deepLApiKey = try c.decodeIfPresent(String.self, forKey: .deepLApiKey) ?? ""
        ttsVoiceID = try c.decodeIfPresent(String.self, forKey: .ttsVoiceID) ?? "alloy"
        useBearerAuth = try c.decodeIfPresent(Bool.self, forKey: .useBearerAuth) ?? false
        appendV1Suffix = try c.decodeIfPresent(Bool.self, forKey: .appendV1Suffix) ?? true
        azureHeaderMode = try c.decodeIfPresent(Bool.self, forKey: .azureHeaderMode) ?? false
        customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent)
        useResponsesAPI = try c.decodeIfPresent(Bool.self, forKey: .useResponsesAPI) ?? false
        cloudProjectID = try c.decodeIfPresent(String.self, forKey: .cloudProjectID)
        chatgptAccountID = try c.decodeIfPresent(String.self, forKey: .chatgptAccountID)
        copilotHeaders = try c.decodeIfPresent(Bool.self, forKey: .copilotHeaders) ?? false
    }

    /// Returns true when this config targets a local/LAN AI server that does not require an API key.
    var allowsKeylessRequest: Bool {
        if provider.isLocal { return true }
        guard let host = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() else {
            return false
        }
        return host == "localhost"
            || host == "127.0.0.1"
            || host == "::1"
            || host.hasPrefix("192.168.")
            || host.hasPrefix("10.")
            || host.hasSuffix(".local")
    }

    static let empty = AIGatewayConfig(
        provider: .openAICompatible,
        baseURL: "https://api.openai.com",
        model: "gpt-4o-mini",
        apiKey: ""
    )
}

/// Curated Vietnamese literary translation presets covering 10 major web-novel & light-novel genres.
enum NovelGenreLibrary {
    struct GenreTemplate: Sendable, Hashable {
        var id: String
        var name: String
        var symbol: String
        var summary: String
        var genrePrompt: String
        var pronounRules: String
        var customPrompt: String
        var negative: [String]
    }

    static let all: [GenreTemplate] = [
        GenreTemplate(
            id: "tien-hiep",
            name: "Tiên Hiệp · Tu Chân",
            symbol: "sparkles",
            summary: "Cổ phong hào sảng, chuẩn Hán-Việt cảnh giới & xưng hô tu tiên",
            genrePrompt: "Tiên hiệp / Tu chân cổ phong. Văn phong trang trọng, khí thế hào sảng, giàu nhạc điệu cổ điển nhưng vẫn mượt mà dễ đọc. Giữ chuẩn thuật ngữ Hán-Việt cho cảnh giới (Luyện Khí, Trúc Cơ, Kim Đan, Nguyên Anh, Hóa Thần...), công pháp, đan dược, pháp bảo, linh căn và tông môn.",
            pronounRules: "Bề dưới/ngang hàng: Tại hạ – Đạo hữu / Huynh đài; bề trên: Tiền bối – Vãn bối; cường giả/ma đầu: Bản tọa / Lão phu – Ngươi; thầy trò: Sư tôn / Sư phụ – Đồ nhi / Đệ tử; nam nữ thân mật: Ta – Nàng / Chàng.",
            customPrompt: "Miêu tả đấu pháp sắc bén, dứt khoát; giữ nguyên tên chiêu thức theo âm Hán-Việt có nhịp điệu.",
            negative: ["giọng hiện đại", "tiếng lóng mạng", "từ tiếng Anh", "dịch sát từng chữ kiểu convert", "xưng hô tao-mày tùy tiện"]
        ),
        GenreTemplate(
            id: "huyen-huyen",
            name: "Huyền Huyễn · Dị Giới",
            symbol: "flame",
            summary: "Kịch tính, giàu nhịp chiến đấu, cân bằng Hán-Việt & văn hiện đại",
            genrePrompt: "Huyền huyễn / Dị giới Đông phương. Tiết tấu mạnh mẽ, giàu cảm xúc cao trào và nhiệt huyết. Cân bằng hài hòa giữa từ Hán-Việt mỹ lệ cho huyết mạch, chiến kỹ, đẳng cấp và lời văn tiếng Việt sắc gọn, giàu hình ảnh.",
            pronounRules: "Giữ nhất quán ngôi xưng theo quan hệ địa vị (Ta – Ngươi / Hắn – Nàng / Thiếu gia – Trưởng lão), linh hoạt chuyển sắc thái khi nhân vật đột phá hoặc đối đầu kẻ thù.",
            customPrompt: "Đẩy mạnh sức nặng động từ trong các cảnh chiến đấu và đột phá cảnh giới.",
            negative: ["câu rườm rà dài dòng", "dịch máy cứng nhắc", "lẫn lộn cấp bậc", "dùng từ khẩu ngữ lạc tông"]
        ),
        GenreTemplate(
            id: "co-trang",
            name: "Cổ Trang · Cung Đấu",
            symbol: "crown",
            summary: "Tao nhã, chuẩn lễ nghi triều đình, lời thoại thâm sâu giàu ẩn ý",
            genrePrompt: "Cổ trang / Cung đấu / Trạch đấu. Văn phong uyển chuyển, tao nhã, chuẩn lễ nghi phong kiến và tôn ti thứ bậc. Chú trọng sắc thái ngầm, sự tinh tế trong đối đáp và tâm lý nhân vật.",
            pronounRules: "Hoàng đế: Trẫm; Hậu phi: Bản cung / Thần thiếp; Cung nữ/Thái giám: Nô tỳ / Nô tài; Vương gia/Đại thần: Bản vương / Vi thần / Hạ quan; Khuê nữ: Thiếp thân / Tiểu nữ; Bề trên gia tộc: Lão phu nhân / Đại nhân.",
            customPrompt: "Giữ trọn lớp nghĩa ẩn dụ, mỉa mai lịch sự trong lời thoại cung đình.",
            negative: ["khẩu ngữ hiện đại", "từ ngữ công sở", "dịch thô làm mất lễ nghi", "xưng hô sai vai vế"]
        ),
        GenreTemplate(
            id: "ngon-tinh",
            name: "Ngôn Tình · Đô Thị",
            symbol: "heart",
            summary: "Tự nhiên, tinh tế cảm xúc, đối thoại đời thường duyên dáng",
            genrePrompt: "Ngôn tình hiện đại / Đô thị tình cảm. Ngôn ngữ trong trẻo, tự nhiên như người Việt bản xứ trò chuyện. Diễn tả tinh tế ánh mắt, rung động nội tâm và nhịp đối thoại tình cảm.",
            pronounRules: "Linh hoạt theo giai đoạn tình cảm: mới quen (Tôi – Anh / Cô – Anh), thân mật (Em – Anh / Mình – Cậu), bạn thân (Cậu – Tớ hoặc Mày – Tao nếu đúng tính cách). Tuyệt đối không dùng 'Ngươi / Nàng / Hắn' cứng nhắc.",
            customPrompt: "Chuyển hóa thành ngữ Trung/Anh sang cách diễn đạt tự nhiên trong tiếng Việt hiện đại.",
            negative: ["văn cổ", "dùng từ Hán-Việt sáo rỗng", "xưng hắn-nàng trong bối cảnh hiện đại", "dịch sát nghĩa gượng gạo"]
        ),
        GenreTemplate(
            id: "he-thong",
            name: "Đô Thị · Hệ Thống",
            symbol: "cpu",
            summary: "Nhịp nhanh, đối thoại sắc bén, trình bày rõ bảng thông báo [Hệ Thống]",
            genrePrompt: "Đô thị dị năng / Hệ thống / Trọng sinh / Sảng văn. Nhịp văn nhanh, gọn, sắc sảo, tạo cảm giác cuốn hút và thỏa mãn. Tách bạch rõ giọng dẫn chuyện đời thường với giọng cơ giới lạnh lùng của Hệ Thống.",
            pronounRules: "Hệ thống gọi nhân vật chính là 'Ký chủ' hoặc 'Chủ nhân'; đối thoại đời thường dùng Anh/Em/Tôi/Cậu tự nhiên đúng bối cảnh đô thị.",
            customPrompt: "Giữ nguyên cấu trúc thẻ thông báo [Đinh! ...], tên kỹ năng, chỉ số thuộc tính và phần thưởng nhiệm vụ thật rõ ràng.",
            negative: ["văn phong rề rà", "dịch sai đơn vị/chỉ số", "trộn giọng hệ thống với lời thoại thường"]
        ),
        GenreTemplate(
            id: "light-novel",
            name: "Light Novel Nhật",
            symbol: "book.pages",
            summary: "Tự nhiên chất LN Nhật, xử lý tinh tế kính ngữ & nhịp hài hước",
            genrePrompt: "Light Novel Nhật Bản (Isekai / Romcom / Slice of Life / Fantasy). Giữ nhịp văn trẻ trung, gần gũi, giàu sắc thái độc thoại nội tâm (tsukkomi / boke) và cảm xúc tinh tế đặc trưng của văn học đại chúng Nhật.",
            pronounRules: "Chuyển hóa tinh tế kính ngữ Nhật (-san, -kun, -chan, -senpai, -sama) sang xưng hô tiếng Việt tự nhiên (Anh/Chị/Tiền bối/Cậu/Em/Ngài) thay vì lặp hậu tố máy móc; giữ đúng khoảng cách lịch sự/thân mật giữa các nhân vật.",
            customPrompt: "Giữ nhịp hài hước, câu cảm thán tự nhiên và tên riêng theo chuẩn Romaji.",
            negative: ["Hán-Việt hóa tên Nhật", "dịch cứng kiểu phụ đề máy", "lạm dụng hậu tố -san/-kun không cần thiết", "mất giọng nội tâm nhân vật"]
        ),
        GenreTemplate(
            id: "ky-ao",
            name: "Kỳ Ảo Tây Phương",
            symbol: "wand.and.stars",
            summary: "Sử thi giàu hình ảnh, giữ nguyên tên phép thuật & địa danh Âu Mỹ",
            genrePrompt: "Kỳ ảo phương Tây / High Fantasy / Dark Fantasy. Văn phong sử thi, giàu chất điện ảnh và chiều sâu thế giới quan. Mô tả kiến trúc, ma pháp, cổ ngữ và lịch sử giàu sức gợi.",
            pronounRules: "Quý tộc/Hiệp sĩ: Ngài / Công tước / Điện hạ / Thần / Tại hạ; thường dân/đồng đội: Tôi – Anh / Cậu – Tôi; sinh vật cổ xưa: Ta – Ngươi. Giữ nguyên tên riêng, tên vương quốc và phép thuật theo nguyên tác Latin/Anh.",
            customPrompt: "Không Hán-Việt hóa danh từ Tây phương; ưu tiên từ thuần Việt trang trọng.",
            negative: ["thuật ngữ tiên hiệp Trung Hoa", "Hán-Việt hóa tên Tây phương", "tiếng lóng hiện đại phá không khí sử thi"]
        ),
        GenreTemplate(
            id: "khoa-huyen",
            name: "Khoa Huyễn · Mạt Thế",
            symbol: "atom",
            summary: "Sắc lạnh, chuẩn thuật ngữ khoa học – sinh tồn – Cyberpunk",
            genrePrompt: "Khoa học viễn tưởng / Mạt thế / Cyberpunk / Tinh tế. Câu văn sắc lạnh, súc tích, giàu áp lực sinh tồn và chính xác về thuật ngữ công nghệ, vũ trụ, sinh học và chiến thuật.",
            pronounRules: "Quân đội/Phi hành đoàn: Chỉ huy / Sĩ quan / Báo cáo / Tôi – Anh; bối cảnh sinh tồn dùng xưng hô ngắn gọn, thực dụng đúng áp lực tình huống.",
            customPrompt: "Giữ chuẩn thuật ngữ kỹ thuật, tên tàu chiến, đơn vị đo lường và tọa độ.",
            negative: ["văn hoa mỹ sáo rỗng", "làm mềm cảm giác nguy hiểm", "dịch sai thuật ngữ khoa học"]
        ),
        GenreTemplate(
            id: "trinh-tham",
            name: "Trinh Thám · Kinh Dị",
            symbol: "eye",
            summary: "Nhịp căng thẳng, câu ngắn ám ảnh, giữ nguyên manh mối logic",
            genrePrompt: "Trinh thám / Kinh dị / Linh dị / Tâm lý tội phạm. Tiết tấu có chủ đích, câu văn sắc gọn tạo cảm giác bất an, ám ảnh hoặc suy luận chặt chẽ. Tôn trọng tuyệt đối chi tiết manh mối, mốc thời gian và bằng chứng hiện trường.",
            pronounRules: "Phân tách rạch ròi lời khai, lời suy luận nội tâm và đối thoại căng thẳng; xưng hô nhất quán với nghề nghiệp (Thanh tra / Bác sĩ / Nhân chứng / Nghi phạm).",
            customPrompt: "Tuyệt đối không tự ý tiết lộ, giải thích thừa hay làm nhẹ bầu không khí rùng rợn.",
            negative: ["thêm lời giải thích phá bất ngờ", "làm mất chi tiết manh mối", "văn phong hài hước lạc điệu"]
        ),
        GenreTemplate(
            id: "vong-du",
            name: "Võng Du · Esports",
            symbol: "gamecontroller",
            summary: "Chuẩn thuật ngữ game thủ Việt, thoại nhanh và cuốn nhịp combat",
            genrePrompt: "Võng du / Game thực tế ảo / Esports / Đồng nhân. Nhịp văn linh hoạt, thoại đồng đội nhanh gọn và đúng văn hóa game thủ Việt Nam. Giữ sắc thái hài hước, đấu trí chiến thuật và cao trào giao tranh.",
            pronounRules: "Đồng đội/Game thủ: Ông – Tôi / Cậu – Tớ / Anh – Em / Đội trưởng; NPC trong game dùng xưng hô theo thế giới quan của game.",
            customPrompt: "Giữ tự nhiên các thuật ngữ quen thuộc (Boss, Buff, Debuff, Tank, DPS, CD, Skill, Phó bản, Guild, PK) khi phù hợp thay vì dịch gượng.",
            negative: ["dịch gượng thuật ngữ game thông dụng", "văn phong quá cứng nhắc", "sai chỉ số kỹ năng hoặc cooldown"]
        )
    ]
}

enum AIRequestBuilder {
    static func systemPrompt(
        for context: StoryAIContext,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt"
    ) -> String {
        let glossaryRows = context.allGlossaryEntries.map { entry -> String in
            if entry.pronoun.isEmpty {
                return "- \(entry.original) => \(entry.translated)"
            }
            return "- \(entry.original) => \(entry.translated) [Xưng hô bắt buộc: \(entry.pronoun)]"
        }.joined(separator: "\n")

        let negative = context.negative
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "; ")

        var sections: [String] = [
            """
            Bạn là biên dịch viên bậc thầy sang ngôn ngữ đích: \(targetLanguageName).
            NHIỆM VỤ BẮT BUỘC:
            1. Dịch từng đoạn được đánh số [i] sang \(targetLanguageName) mượt mà, tự nhiên, giàu cảm xúc như tác phẩm gốc viết bằng \(targetLanguageName) — TUYỆT ĐỐI không dịch word-by-word kiểu convert máy.
            2. Giữ chính xác số lượng và thứ tự thẻ [0], [1], [2]... tương ứng từng đoạn. Không gộp đoạn, không bỏ sót ý, không thêm lời bình luận hay chú thích của AI ngoài văn bản dịch.
            3. Giữ nhất quán tuyệt đối tên riêng, cấp bậc, địa danh và ngôi xưng hô giữa các nhân vật xuyên suốt nội dung.
            """
        ]

        if !context.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("LỚP 2 — THỂ LOẠI & VĂN PHONG CHỦ ĐẠO:\n\(context.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if !context.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("QUY TẮC XƯNG HÔ THEO THỂ LOẠI:\n\(context.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if !context.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("LỚP 3 — BỐI CẢNH THẾ GIỚI & TÓM TẮT:\n\(context.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if !context.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sections.append("CHỈ THỊ RIÊNG:\n\(context.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        if !glossaryRows.isEmpty {
            sections.append("LỚP 1 — BẢNG NHÂN VẬT, DANH TỪ RIÊNG & XƯNG HÔ BẮT BUỘC:\n\(glossaryRows)")
        }
        if let prev = previousContext?.trimmingCharacters(in: .whitespacesAndNewlines), !prev.isEmpty {
            sections.append("MẠCH VĂN NGAY TRƯỚC ĐOẠN CẦN DỊCH (CHỈ THAM KHẢO NGỮ CẢNH & XƯNG HÔ, KHÔNG DỊCH LẠI):\n\(prev)")
        }
        if !negative.isEmpty {
            sections.append("LỚP 4 — LỆNH CẤM TUYỆT ĐỐI (KHÔNG ĐƯỢC VI PHẠM):\n\(negative)")
        }
        return sections.joined(separator: "\n\n")
    }

    static func userPayload(segments: [String]) -> String {
        segments.enumerated().map { "[\($0.offset)] \($0.element)" }.joined(separator: "\n")
    }

    static func translateBody(
        segments: [String],
        context: StoryAIContext,
        model: String,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt",
        relaxedParams: Bool = false
    ) -> [String: JSONValue] {
        let system = systemPrompt(for: context, previousContext: previousContext, targetLanguageName: targetLanguageName)
        let joined = userPayload(segments: segments)
        var body: [String: JSONValue] = [
            "model": .string(model),
            "messages": .array([
                .object(["role": .string("system"), "content": .string(system)]),
                .object(["role": .string("user"), "content": .string(joined)])
            ])
        ]
        if !relaxedParams && !AIGatewayClient.isOpenAIReasoningModel(model) {
            body["temperature"] = .number(0.35)
        }
        return body
    }

    static func geminiBody(
        segments: [String],
        context: StoryAIContext,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt",
        relaxedParams: Bool = false
    ) -> [String: JSONValue] {
        let system = systemPrompt(for: context, previousContext: previousContext, targetLanguageName: targetLanguageName)
        let joined = userPayload(segments: segments)
        var body: [String: JSONValue] = [
            "systemInstruction": .object([
                "parts": .array([.object(["text": .string(system)])])
            ]),
            "contents": .array([
                .object([
                    "role": .string("user"),
                    "parts": .array([.object(["text": .string(joined)])])
                ])
            ])
        ]
        if !relaxedParams {
            body["generationConfig"] = .object([
                "temperature": .number(0.35)
            ])
        }
        return body
    }

    static func responsesBody(
        segments: [String],
        context: StoryAIContext,
        model: String,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt"
    ) -> [String: JSONValue] {
        let system = systemPrompt(for: context, previousContext: previousContext, targetLanguageName: targetLanguageName)
        let joined = userPayload(segments: segments)
        return [
            "model": .string(model.isEmpty ? ProviderKind.openAICompatible.defaultModel : model),
            "instructions": .string(system),
            "input": .array([
                .object(["role": .string("user"), "content": .string(joined)])
            ]),
            "store": .bool(false),
            "stream": .bool(true)
        ]
    }

    static func antigravityBody(
        segments: [String],
        context: StoryAIContext,
        model: String,
        projectID: String,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt",
        relaxedParams: Bool = false
    ) -> [String: JSONValue] {
        let inner = geminiBody(
            segments: segments,
            context: context,
            previousContext: previousContext,
            targetLanguageName: targetLanguageName,
            relaxedParams: relaxedParams
        )
        return [
            "project": .string(projectID.isEmpty ? "default" : projectID),
            "model": .string(model.isEmpty ? ProviderKind.antigravity.defaultModel : model),
            "request": .object(inner),
            "requestType": .string("agent"),
            "userAgent": .string("antigravity"),
            "requestId": .string("meine-\(Int(Date().timeIntervalSince1970 * 1000))")
        ]
    }

    static func claudeBody(
        segments: [String],
        context: StoryAIContext,
        model: String,
        previousContext: String? = nil,
        targetLanguageName: String = "tiếng Việt"
    ) -> [String: JSONValue] {
        let system = systemPrompt(for: context, previousContext: previousContext, targetLanguageName: targetLanguageName)
        let joined = userPayload(segments: segments)
        return [
            "model": .string(model.isEmpty ? ProviderKind.claude.defaultModel : model),
            "max_tokens": .number(4096),
            "system": .string(system),
            "messages": .array([
                .object(["role": .string("user"), "content": .string(joined)])
            ])
        ]
    }

    static func splitTranslated(_ text: String, expected: Int) -> [String] {
        let trimmed = stripCodeFences(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard expected > 0 else { return [] }
        if expected == 1 {
            return [stripIndexPrefix(trimmed)]
        }

        // First try matching explicit [i] anchors so multi-line segments & partial responses NEVER shift indices!
        let anchorPattern = #"(?m)^\[(\d+)\]\s*"#
        if let regex = try? NSRegularExpression(pattern: anchorPattern) {
            let ns = trimmed as NSString
            let matches = regex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                var slotted = Array(repeating: "", count: expected)
                var validCount = 0
                for (i, match) in matches.enumerated() {
                    let numRange = match.range(at: 1)
                    guard numRange.location != NSNotFound,
                          let idx = Int(ns.substring(with: numRange)),
                          idx >= 0, idx < expected else { continue }
                    let start = match.range.location + match.range.length
                    let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
                    let chunk = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chunk.isEmpty {
                        slotted[idx] = chunk
                        validCount += 1
                    }
                }
                if validCount > 0 {
                    return slotted
                }
            }
        }

        var lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.count == 1, expected > 1 {
            lines = trimmed.components(separatedBy: "\n\n")
        }
        if lines.count < expected {
            lines += Array(repeating: "", count: expected - lines.count)
        }
        if lines.count > expected {
            let head = Array(lines.prefix(expected - 1))
            let tail = lines.dropFirst(expected - 1).joined(separator: "\n")
            lines = head + [tail]
        }
        return lines.map(stripIndexPrefix)
    }

    private static func stripCodeFences(_ text: String) -> String {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let openRange = s.range(of: #"```[^\n]*\n"#, options: .regularExpression),
           let closeRange = s.range(of: "```", options: .backwards),
           closeRange.lowerBound > openRange.upperBound {
            return String(s[openRange.upperBound..<closeRange.lowerBound])
        }
        return s
    }

    private static func stripIndexPrefix(_ line: String) -> String {
        if let range = line.range(of: #"^\[\d+\]\s*"#, options: .regularExpression) {
            return String(line[range.upperBound...])
        }
        return line
    }
}

/// Universal AI Gateway enforcing strict Error Transparency (Section 9.1):
/// Never auto-switches providers on HTTP 429, 401, or unreachable localhost.
actor AIGatewayClient {
    static let shared = AIGatewayClient()

    private static let resilientSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 120
        cfg.waitsForConnectivity = true
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    var config = AIGatewayConfig.empty
    func setConfig(_ value: AIGatewayConfig) { config = value }
    private var isCustomTransport = false
    private var authRefreshHandler: (@Sendable () async -> AIGatewayConfig?)?

    func setAuthRefreshHandler(_ handler: (@Sendable () async -> AIGatewayConfig?)?) {
        authRefreshHandler = handler
    }

    func setTransport(_ handler: @escaping @Sendable (URLRequest) async throws -> (Int, Data)) {
        isCustomTransport = true
        transport = handler
    }

    var transport: (@Sendable (URLRequest) async throws -> (Int, Data)) = { request in
        let (data, response) = try await AIGatewayClient.resilientSession.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (code, data)
    }

    private var hostsCalled: [String] = []
    func hostsTouched() -> [String] { hostsCalled }
    func resetTrace() { hostsCalled = [] }

    nonisolated static func normalizedGeminiModelID(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("models/") {
            trimmed = String(trimmed.dropFirst(7))
        }
        return trimmed.isEmpty ? ProviderKind.gemini.defaultModel : trimmed
    }

    nonisolated static func isOpenAIReasoningModel(_ model: String) -> Bool {
        let lower = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.hasPrefix("o1")
            || lower.hasPrefix("o3")
            || lower.hasPrefix("o4")
            || lower.hasPrefix("gpt-5")
            || lower.contains("/o1")
            || lower.contains("/o3")
            || lower.contains("/o4")
            || lower.contains("/gpt-5")
    }

    nonisolated static func shouldRetryHTTPStatus(_ code: Int) -> Bool {
        code == 408 || code == 500 || code == 502 || code == 503 || code == 504 || (520...529).contains(code)
    }

    nonisolated static func extractServerErrorMessage(from data: Data, statusCode: Int) -> String {
        let detail: String? = {
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let errObj = obj["error"] as? [String: Any] {
                    if let msg = (errObj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !msg.isEmpty {
                        return msg
                    }
                    if let det = (errObj["details"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !det.isEmpty {
                        return det
                    }
                }
                if let errStr = (obj["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !errStr.isEmpty {
                    return errStr
                }
                for key in ["message", "detail", "msg"] {
                    if let msg = (obj[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !msg.isEmpty {
                        return msg
                    }
                }
            }
            if let text = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty,
               !text.lowercased().hasPrefix("<html"),
               !text.lowercased().hasPrefix("<!doctype") {
                return text
            }
            return nil
        }()
        if let detail {
            let compact = detail
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !compact.isEmpty {
                let clipped = compact.count > 220 ? String(compact.prefix(217)) + "..." : compact
                return "Máy chủ trả HTTP \(statusCode): \(clipped)"
            }
        }
        return "Máy chủ trả HTTP \(statusCode)."
    }

    nonisolated static func describeTransportError(_ error: Error, url: URL) -> String {
        let host = url.host ?? "máy chủ"
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .timedOut:
                return "Hết thời gian chờ phản hồi từ \(host) (URLError \(urlErr.errorCode)). Thử lại hoặc giảm số khung."
            case .notConnectedToInternet, .dataNotAllowed:
                return "Thiết bị đang mất kết nối mạng khi gửi tới \(host)."
            case .cannotFindHost, .dnsLookupFailed:
                return "Không tìm thấy tên miền \(host). Kiểm tra lại Base URL hoặc DNS."
            case .cannotConnectToHost:
                return "Không kết nối được tới cổng của \(host)."
            case .networkConnectionLost:
                return "Kết nối tới \(host) bị ngắt giữa chừng. Hãy thử lại."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot:
                return "Lỗi chứng chỉ TLS/SSL khi kết nối tới \(host)."
            default:
                return "Không gửi được yêu cầu tới \(host): \(urlErr.localizedDescription)"
            }
        }
        return "Không gửi được yêu cầu tới \(host): \(error.localizedDescription)"
    }

    nonisolated private static func isTransientTransportError(_ error: Error) -> Bool {
        if let urlErr = error as? URLError {
            switch urlErr.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed:
                return true
            default:
                return false
            }
        }
        return false
    }

    /// Lightweight text-only batch dialogue translator for on-device OCR manga speech bubbles.
    /// Sends ONLY recognized text strings (zero vision tokens / zero image uploads) using the active AI provider.
    func translateMangaBubbles(
        texts: [String],
        seriesTitle: String,
        targetLanguage: String = "tiếng Việt",
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> [String] {
        guard !texts.isEmpty else { return [] }
        let mangaContext = StoryAIContext(
            storyID: "manga-ocr:\(seriesTitle)",
            glossary: [:],
            genrePrompt: "Truyện tranh / Manga (\(seriesTitle))",
            customPrompt: "Dịch thoại truyện tranh (manga/manhwa/comic) ngắn gọn, tự nhiên, đúng khẩu ngữ nhân vật, giữ nguyên đúng số lượng mục và không thêm giải thích."
        )
        return try await translate(
            segments: texts,
            context: mangaContext,
            previousContext: nil,
            using: overrideConfig,
            targetLanguageName: targetLanguage
        )
    }

    /// Builds a context-rich system & user prompt for manga/manhwa translation including series glossary (Bảng tên),
    /// negative/character fix rules (Bảng sửa lỗi), rolling dialogue continuity, and a strict 8-role comic font decision rubric.
    nonisolated static func buildMangaTranslationPrompts(
        bubbles: [MangaBubblePromptInput],
        seriesTitle: String,
        targetLanguage: String = "tiếng Việt",
        storyContext: StoryAIContext? = nil,
        previousLines: [String] = [],
        previousPairs: [(original: String, translated: String)] = [],
        customFontHints: [(id: String, role: String, name: String)] = []
    ) -> (system: String, user: String) {
        var contextBlocks: [String] = []

        if let ctx = storyContext {
            let synopsis = ctx.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines)
            if !synopsis.isEmpty {
                contextBlocks.append("SERIES SYNOPSIS & TONE:\n\(synopsis)")
            }
            let genre = ctx.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !genre.isEmpty {
                contextBlocks.append("GENRE / STYLE:\n\(genre)")
            }
            let pronouns = ctx.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines)
            if !pronouns.isEmpty {
                contextBlocks.append("PRONOUN & ADDRESSING RULES (XƯNG HÔ BẮT BUỘC):\n\(pronouns)")
            }
            if !ctx.glossaryEntries.isEmpty {
                let lines = ctx.glossaryEntries.prefix(60).compactMap { entry -> String? in
                    let orig = entry.original.trimmingCharacters(in: .whitespacesAndNewlines)
                    let trans = entry.translated.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !orig.isEmpty, !trans.isEmpty else { return nil }
                    let hint = entry.pronoun.trimmingCharacters(in: .whitespacesAndNewlines)
                    return hint.isEmpty ? "- \(orig) => \(trans)" : "- \(orig) => \(trans) [Xưng hô/Ghi chú: \(hint)]"
                }
                if !lines.isEmpty {
                    contextBlocks.append("CHARACTER & TERM GLOSSARY (BẢNG TÊN NHÂN VẬT — PHẢI DỊCH CHÍNH XÁC):\n" + lines.joined(separator: "\n"))
                }
            }
            let negativeRules = ctx.negative
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !negativeRules.isEmpty {
                let lines = negativeRules.prefix(40).map { "- \($0)" }
                contextBlocks.append("CORRECTION & FORBIDDEN RULES (BẢNG SỬA LỖI NHÂN VẬT & CẤM DÙNG):\n" + lines.joined(separator: "\n"))
            }
            let custom = ctx.customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            if !custom.isEmpty {
                contextBlocks.append("EXTRA INSTRUCTIONS:\n\(custom)")
            }
        }

        if !previousPairs.isEmpty {
            let pairLines = previousPairs.suffix(8).map { pair in
                "- \(pair.original) => \(pair.translated)"
            }
            contextBlocks.append("PREVIOUS DIALOGUE FOR CONTINUITY (GIỮ MẠCH XƯNG HÔ & NGỮ CẢNH):\n" + pairLines.joined(separator: "\n"))
        } else if !previousLines.isEmpty {
            let joined = previousLines.suffix(6).joined(separator: " | ")
            contextBlocks.append("PREVIOUS DIALOGUE FOR CONTINUITY: \(joined)")
        }

        if !customFontHints.isEmpty {
            let listed = customFontHints.prefix(16).map { "\($0.id) [role=\($0.role), style=\($0.name)]" }.joined(separator: "; ")
            contextBlocks.append("OPTIONAL CUSTOM FONTS (set \"f\" to exact ID ONLY when it fits the bubble's mood/role better than default, otherwise omit \"f\"):\n\(listed)")
        }

        let extraSection = contextBlocks.isEmpty ? "" : ("\n\n" + contextBlocks.joined(separator: "\n\n"))

        let systemPrompt = """
        You are an elite manga/manhwa/webtoon translator & comic letterer translating into \(targetLanguage) for "\(seriesTitle)".
        Translate each bubble naturally and concisely within maxC so it fits cleanly inside comic balloons while locking character names, pronouns, and scene continuity.

        ROLE MATRIX ("r"):
        - dialogue: normal speech in oval bubbles
        - shout: yelling, battle cry, shock, spiky bubbles, scale>=1.35, "!!"/"?!" (e="boldUppercase", o="comicStroke" if bg=art)
        - thought: inner monologue, whisper, "(...)", hesitant "...", scale<=0.82 (e="italic")
        - narration: rectBox caption, narrator, time/place card (a="leading" if long)
        - horror: dark bubble + menacing/eerie/dread threat (o="horrorGlow")
        - cute: chibi, teasing, sweet, "~"/"♡"/"♪"
        - system: RPG status/quest/level/bracket "[...]"/"【...】"
        - sfx: floating sound effects over art (e="boldUppercase", o="comicStroke")

        e: normal|bold|italic|uppercase|boldUppercase. a: center|leading. o: none|subtleHalo|comicStroke|horrorGlow.
        Set "skip":true ONLY for watermarks/URLs/page numbers/OCR junk.
        OMIT keys equal to defaults (r="dialogue", e="normal", a="center", o="none", skip=false) to keep JSON ultra-compact.\(extraSection)

        Return ONLY valid compact JSON:
        {"b":[{"i":0,"t":"translated"}]}
        """

        let userLines = bubbles.map { b -> String in
            let scaleStr = String(format: "%.2f", b.relativeScale)
            let dirTag = b.isVertical ? ",vert" : ""
            let fontTag = b.originalFontTag.isEmpty ? "" : ",font=\(b.originalFontTag)"
            let maxCTag = b.maxCharBudget > 0 ? ",maxC=\(b.maxCharBudget)" : ""
            return "[\(b.index)] (shape=\(b.shape.rawValue),bg=\(b.bgKind),pos=\(b.posBand),scale=\(scaleStr),len=\(b.charCount)\(dirTag)\(fontTag)\(maxCTag)) \(b.text)"
        }.joined(separator: "\n")

        return (systemPrompt, userLines)
    }

    /// Structured text-only AI manga translator that chooses the ideal comic font role, emphasis, alignment, and outline
    /// for EVERY speech bubble (Dialogue / Shout / Thought / Narration / Horror / Cute / System / SFX) in a single compact JSON call,
    /// with adaptive chunk splitting on large batches that timeout or truncate.
    func translateMangaBubblesStructured(
        bubbles: [MangaBubblePromptInput],
        seriesTitle: String,
        targetLanguage: String = "tiếng Việt",
        storyContext: StoryAIContext? = nil,
        previousLines: [String] = [],
        previousPairs: [(original: String, translated: String)] = [],
        customFontHints: [(id: String, role: String, name: String)] = [],
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> [MangaBubbleStructuredTranslation] {
        guard !bubbles.isEmpty else { return [] }
        let cfg = overrideConfig ?? config
        if cfg.provider == .localOnDevice {
            let rawTexts = bubbles.map(\.text)
            let translated = try await OnDeviceLocalTextAIEngine.shared.translateBatch(
                segments: rawTexts,
                targetLanguageName: targetLanguage,
                context: storyContext
            )
            return bubbles.enumerated().map { idx, inp in
                let candidate = translated.indices.contains(idx)
                    ? translated[idx].trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                let txt = candidate.isEmpty ? inp.text : candidate
                let styled = MangaBubbleStyleClassifier.classify(
                    originalText: inp.text,
                    translatedText: txt,
                    shape: inp.shape,
                    bgLuminance: inp.isDarkBg ? 0.1 : 0.95,
                    bgConfidence: inp.shape == .floating ? 0.35 : 0.9,
                    relativeScale: inp.relativeScale
                )
                return MangaBubbleStructuredTranslation(
                    index: inp.index,
                    translatedText: txt,
                    role: styled.role,
                    fontID: nil,
                    emphasis: styled.emphasis,
                    alignment: styled.alignment,
                    outline: styled.outline,
                    skipOverlay: styled.skipOverlay
                )
            }
        }

        if AIModelCapability.classify(modelID: cfg.model, providerKind: cfg.provider) == .speech {
            throw AIGatewayError.transport("Model \(cfg.model) là TTS, không dùng để dịch chữ. Chọn model văn bản trong AI Gateway.")
        }

        let prompts = Self.buildMangaTranslationPrompts(
            bubbles: bubbles,
            seriesTitle: seriesTitle,
            targetLanguage: targetLanguage,
            storyContext: storyContext,
            previousLines: previousLines,
            previousPairs: previousPairs,
            customFontHints: customFontHints
        )

        do {
            let rawReply = try await completeRaw(system: prompts.system, user: prompts.user, using: cfg, jsonMode: true)
            let parsed = Self.parseStructuredMangaResponse(rawReply, inputs: bubbles)
            if parsed.isEmpty && bubbles.count > 8 {
                return try await splitTranslateMangaBubbles(
                    bubbles: bubbles,
                    seriesTitle: seriesTitle,
                    targetLanguage: targetLanguage,
                    storyContext: storyContext,
                    previousLines: previousLines,
                    previousPairs: previousPairs,
                    customFontHints: customFontHints,
                    using: cfg
                )
            }
            return parsed
        } catch let gwErr as AIGatewayError {
            switch gwErr {
            case .rateLimited, .unauthorized, .localhostUnreachable:
                throw gwErr
            case .httpError, .transport:
                if bubbles.count > 8 {
                    return try await splitTranslateMangaBubbles(
                        bubbles: bubbles,
                        seriesTitle: seriesTitle,
                        targetLanguage: targetLanguage,
                        storyContext: storyContext,
                        previousLines: previousLines,
                        previousPairs: previousPairs,
                        customFontHints: customFontHints,
                        using: cfg
                    )
                }
                throw gwErr
            }
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw error
            }
            if bubbles.count > 8 {
                return try await splitTranslateMangaBubbles(
                    bubbles: bubbles,
                    seriesTitle: seriesTitle,
                    targetLanguage: targetLanguage,
                    storyContext: storyContext,
                    previousLines: previousLines,
                    previousPairs: previousPairs,
                    customFontHints: customFontHints,
                    using: cfg
                )
            }
            throw error
        }
    }

    private func splitTranslateMangaBubbles(
        bubbles: [MangaBubblePromptInput],
        seriesTitle: String,
        targetLanguage: String,
        storyContext: StoryAIContext?,
        previousLines: [String],
        previousPairs: [(original: String, translated: String)],
        customFontHints: [(id: String, role: String, name: String)],
        using cfg: AIGatewayConfig
    ) async throws -> [MangaBubbleStructuredTranslation] {
        let mid = bubbles.count / 2
        let left = Array(bubbles[..<mid])
        let right = Array(bubbles[mid...])
        async let leftRes = translateMangaBubblesStructured(
            bubbles: left,
            seriesTitle: seriesTitle,
            targetLanguage: targetLanguage,
            storyContext: storyContext,
            previousLines: previousLines,
            previousPairs: previousPairs,
            customFontHints: customFontHints,
            using: cfg
        )
        async let rightRes = translateMangaBubblesStructured(
            bubbles: right,
            seriesTitle: seriesTitle,
            targetLanguage: targetLanguage,
            storyContext: storyContext,
            previousLines: previousLines,
            previousPairs: previousPairs,
            customFontHints: customFontHints,
            using: cfg
        )
        return try await (leftRes + rightRes)
    }

    /// Low-latency single-line/clause cinema subtitle translation using configured AI provider, story glossary/pronouns, and recent dialogue history.
    func translateLiveSubtitle(
        phrase: String,
        sourceLanguage: String,
        movieTitle: String,
        context: StoryAIContext?,
        recentHistory: [(source: String, translated: String)],
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> String {
        let cleanPhrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanPhrase.isEmpty else { return "" }
        let cfg = overrideConfig ?? config
        if cfg.provider == .localOnDevice {
            let batch = try await OnDeviceLocalTextAIEngine.shared.translateBatch(
                segments: [cleanPhrase],
                targetLanguageName: "tiếng Việt",
                sourceLanguageHint: sourceLanguage,
                context: context
            )
            return batch.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? cleanPhrase
        }

        var systemLines: [String] = [
            "Bạn là biên dịch viên phụ đề phim chuyên nghiệp. Dịch câu thoại từ \(sourceLanguage) sang tiếng Việt tự nhiên, ngắn gọn (tối đa 2 dòng), đúng sắc thái nhân vật.",
            "Chỉ trả về DUY NHẤT câu dịch tiếng Việt, KHÔNG giải thích, KHÔNG ngoặc kép, KHÔNG đánh số."
        ]
        if !movieTitle.isEmpty {
            systemLines.append("Phim: \(movieTitle)")
        }
        if let ctx = context {
            if !ctx.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                systemLines.append("Bối cảnh: \(ctx.storySynopsis.prefix(240))")
            }
            if !ctx.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                systemLines.append("Xưng hô: \(ctx.pronounRules.prefix(240))")
            }
            if !ctx.glossary.isEmpty {
                let pairs = ctx.glossary.prefix(16).map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
                systemLines.append("Thuật ngữ/Tên riêng: \(pairs)")
            }
            if !ctx.negative.isEmpty {
                systemLines.append("Tránh dịch: \(ctx.negative.prefix(8).joined(separator: ", "))")
            }
        }

        var userParts: [String] = []
        if !recentHistory.isEmpty {
            let hist = recentHistory.suffix(6).map { "[\($0.source)] -> \($0.translated)" }.joined(separator: "\n")
            userParts.append("Các câu thoại trước:\n\(hist)")
        }
        userParts.append("Câu cần dịch:\n\(cleanPhrase)")

        let raw = try await completeRaw(
            system: systemLines.joined(separator: "\n"),
            user: userParts.joined(separator: "\n\n"),
            using: cfg,
            jsonMode: false,
            timeoutSeconds: 8
        )
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            cleaned = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if cleaned.count >= 2 && ((cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"")) || (cleaned.hasPrefix("“") && cleaned.hasSuffix("”"))) {
            cleaned = String(cleaned.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned
    }

    func completePrompt(
        system: String,
        user: String,
        using cfg: AIGatewayConfig? = nil,
        jsonMode: Bool = false,
        timeoutSeconds: TimeInterval = 45,
        temperature: Double? = nil
    ) async throws -> String {
        try await completeRaw(
            system: system,
            user: user,
            using: cfg ?? config,
            jsonMode: jsonMode,
            timeoutSeconds: timeoutSeconds,
            relaxedParams: false,
            allowAuthRefresh: true,
            temperature: temperature
        )
    }

    private func completeRaw(
        system: String,
        user: String,
        using cfg: AIGatewayConfig,
        jsonMode: Bool = false,
        timeoutSeconds: TimeInterval = 90,
        relaxedParams: Bool = false,
        allowAuthRefresh: Bool = true,
        temperature: Double? = nil
    ) async throws -> String {
        let effectiveTemp = temperature ?? 0.2
        if cfg.provider == .localOnDevice {
            do {
                return try await OnDeviceLocalTextAIEngine.shared.completeSemanticPrompt(
                    system: system,
                    user: user,
                    jsonMode: jsonMode
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AIGatewayError.transport(error.localizedDescription)
            }
        }
        let url = try translateEndpoint(for: cfg)
        hostsCalled.append(url.host ?? url.absoluteString)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }

        let lowerModel = cfg.model.lowercased()
        let isGemini25Thinking = lowerModel.contains("gemini-2.5") || lowerModel.contains("gemini-3") || lowerModel.contains("thinking")
        let isOpenAIReasoning = Self.isOpenAIReasoningModel(cfg.model)

        func buildGeminiGenConfig() -> JSONValue {
            var gc: [String: JSONValue] = [:]
            if !relaxedParams {
                gc["temperature"] = .number(effectiveTemp)
            }
            if jsonMode && !relaxedParams {
                gc["responseMimeType"] = .string("application/json")
            }
            if !relaxedParams {
                if isGemini25Thinking && !lowerModel.contains("pro") {
                    gc["thinkingConfig"] = .object(["thinkingBudget": .number(0)])
                } else if isGemini25Thinking {
                    gc["thinkingConfig"] = .object(["thinkingBudget": .number(128)])
                }
            }
            return .object(gc)
        }

        let payload: [String: JSONValue]
        switch cfg.provider {
        case .antigravity:
            if !cfg.apiKey.isEmpty {
                request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
            }
            if (url.host ?? "").lowercased().contains("cloudcode-pa.googleapis.com") {
                request.setValue("antigravity", forHTTPHeaderField: "User-Agent")
                request.setValue("google-cloud-sdk vscode_cloudshelleditor/0.1", forHTTPHeaderField: "X-Goog-Api-Client")
                payload = [
                    "project": .string(cfg.cloudProjectID ?? "default"),
                    "model": .string(cfg.model),
                    "request": .object([
                        "systemInstruction": .object(["parts": .array([.object(["text": .string(system)])])]),
                        "contents": .array([.object(["role": .string("user"), "parts": .array([.object(["text": .string(user)])])])]),
                        "generationConfig": buildGeminiGenConfig()
                    ])
                ]
            } else {
                var p: [String: JSONValue] = [
                    "model": .string(cfg.model),
                    "messages": .array([
                        .object(["role": .string("system"), "content": .string(system)]),
                        .object(["role": .string("user"), "content": .string(user)])
                    ])
                ]
                if !relaxedParams && !isOpenAIReasoning {
                    p["temperature"] = .number(effectiveTemp)
                }
                if jsonMode && !relaxedParams && !isOpenAIReasoning {
                    p["response_format"] = .object(["type": .string("json_object")])
                }
                payload = p
            }
        case .gemini:
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-goog-api-key")
                }
            }
            payload = [
                "systemInstruction": .object(["parts": .array([.object(["text": .string(system)])])]),
                "contents": .array([.object(["role": .string("user"), "parts": .array([.object(["text": .string(user)])])])]),
                "generationConfig": buildGeminiGenConfig()
            ]
        case .claude:
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-api-key")
                }
            }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            var p: [String: JSONValue] = [
                "model": .string(cfg.model),
                "max_tokens": .number(4096),
                "system": .string(system),
                "messages": .array([
                    .object(["role": .string("user"), "content": .string(user)])
                ])
            ]
            if !relaxedParams {
                p["temperature"] = .number(effectiveTemp)
            }
            payload = p
        default:
            if !cfg.apiKey.isEmpty {
                if cfg.azureHeaderMode {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "api-key")
                } else {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                }
            }
            if cfg.copilotHeaders || (url.host ?? "").lowercased().contains("githubcopilot.com") {
                request.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
                request.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
                request.setValue("vscode-chat", forHTTPHeaderField: "Copilot-Integration-Id")
                request.setValue("GitHubCopilotChat/0.26.7", forHTTPHeaderField: "User-Agent")
            }
            if cfg.useResponsesAPI {
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let acct = cfg.chatgptAccountID?.trimmingCharacters(in: .whitespacesAndNewlines), !acct.isEmpty {
                    request.setValue(acct, forHTTPHeaderField: "ChatGPT-Account-Id")
                    request.setValue("responses=experimental", forHTTPHeaderField: "OpenAI-Beta")
                }
                var p: [String: JSONValue] = [
                    "model": .string(cfg.model),
                    "instructions": .string(system),
                    "input": .array([
                        .object(["role": .string("user"), "content": .string(user)])
                    ]),
                    "stream": .bool(true),
                    "store": .bool(false)
                ]
                if isOpenAIReasoning && !relaxedParams {
                    let effort = lowerModel.contains("gpt-5") ? "low" : "medium"
                    p["reasoning"] = .object(["effort": .string(effort)])
                }
                payload = p
            } else {
                var p: [String: JSONValue] = [
                    "model": .string(cfg.model),
                    "messages": .array([
                        .object(["role": .string("system"), "content": .string(system)]),
                        .object(["role": .string("user"), "content": .string(user)])
                    ])
                ]
                if !relaxedParams && !isOpenAIReasoning {
                    p["temperature"] = .number(effectiveTemp)
                }
                if jsonMode && !relaxedParams && !isOpenAIReasoning {
                    p["response_format"] = .object(["type": .string("json_object")])
                }
                if isOpenAIReasoning && !relaxedParams && lowerModel.contains("gpt-5") {
                    p["reasoning_effort"] = .string("low")
                }
                payload = p
            }
        }

        request.httpBody = try JSONEncoder().encode(payload)
        do {
            let (_, data) = try await perform(request: request, url: url, config: cfg)
            return try extractText(data) ?? String(data: data, encoding: .utf8) ?? ""
        } catch let gwErr as AIGatewayError {
            switch gwErr {
            case .unauthorized where cfg.useBearerAuth && allowAuthRefresh:
                if let handler = authRefreshHandler,
                   let refreshed = await handler(),
                   !refreshed.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    var nextCfg = cfg
                    nextCfg.apiKey = refreshed.apiKey
                    if !refreshed.baseURL.isEmpty { nextCfg.baseURL = refreshed.baseURL }
                    self.config = nextCfg
                    return try await completeRaw(
                        system: system,
                        user: user,
                        using: nextCfg,
                        jsonMode: jsonMode,
                        timeoutSeconds: timeoutSeconds,
                        relaxedParams: relaxedParams,
                        allowAuthRefresh: false,
                        temperature: temperature
                    )
                }
                throw gwErr
            case .httpError(let code, _) where (code == 400 || code == 422) && !relaxedParams:
                return try await completeRaw(
                    system: system,
                    user: user,
                    using: cfg,
                    jsonMode: jsonMode,
                    timeoutSeconds: timeoutSeconds,
                    relaxedParams: true,
                    allowAuthRefresh: allowAuthRefresh,
                    temperature: temperature
                )
            default:
                throw gwErr
            }
        }
    }

    static func parseStructuredMangaResponse(
        _ rawReply: String,
        inputs: [MangaBubblePromptInput]
    ) -> [MangaBubbleStructuredTranslation] {
        var cleaned = rawReply.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let nl = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: nl)...])
            }
            if let endFence = cleaned.range(of: "```", options: .backwards) {
                cleaned = String(cleaned[..<endFence.lowerBound])
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func decodeObject(_ obj: JSONValue, fallbackIndex: Int) -> MangaBubbleStructuredTranslation? {
            let idx = obj["i"]?.int
                ?? obj["i"]?.string.flatMap(Int.init)
                ?? obj["index"]?.int
                ?? obj["index"]?.string.flatMap(Int.init)
                ?? fallbackIndex
            let text = (obj["t"]?.string ?? obj["text"]?.string ?? obj["translatedText"]?.string ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let skip = obj["skip"]?.bool ?? obj["skipOverlay"]?.bool ?? false
            if text.isEmpty && !skip { return nil }
            let roleStr = (obj["r"]?.string ?? obj["role"]?.string ?? "dialogue").lowercased()
            let role = MangaFontRole(rawValue: roleStr) ?? .dialogue
            let fontID = (obj["f"]?.string ?? obj["fontID"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let empStr = obj["e"]?.string ?? obj["emphasis"]?.string ?? "normal"
            let emphasis = MangaTextEmphasis(rawValue: empStr) ?? .normal
            let alignStr = obj["a"]?.string ?? obj["alignment"]?.string ?? "center"
            let align = MangaTextAlign(rawValue: alignStr) ?? .center
            let outStr = obj["o"]?.string ?? obj["outline"]?.string ?? "none"
            let outline = MangaOutlineStyle(rawValue: outStr) ?? .none
            return MangaBubbleStructuredTranslation(
                index: idx,
                translatedText: text,
                role: role,
                fontID: (fontID?.isEmpty == true) ? nil : fontID,
                emphasis: emphasis,
                alignment: align,
                outline: outline,
                skipOverlay: skip
            )
        }

        // Tier 1: Outermost JSON object or array
        let jsonSlice: String = {
            if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}"), start < end {
                return String(cleaned[start...end])
            }
            if let start = cleaned.firstIndex(of: "["), let end = cleaned.lastIndex(of: "]"), start < end {
                return String(cleaned[start...end])
            }
            return cleaned
        }()

        var parsedByIdx: [Int: MangaBubbleStructuredTranslation] = [:]
        if let root = JSONValue.decodeFast(from: Data(jsonSlice.utf8)) {
            let arr = root["b"]?.array ?? root["bubbles"]?.array ?? root.array ?? []
            for (pos, entry) in arr.enumerated() {
                if let dec = decodeObject(entry, fallbackIndex: pos) {
                    parsedByIdx[dec.index] = dec
                }
            }
        }

        // Tier 2: Recover individual complete `{...}` objects if response truncated mid-JSON
        if parsedByIdx.isEmpty,
           let objRegex = try? NSRegularExpression(pattern: #"\{[^{}]*"t"\s*:[^{}]*\}"#) {
            let ns = cleaned as NSString
            for (pos, m) in objRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length)).enumerated() {
                let sub = ns.substring(with: m.range)
                if let obj = JSONValue.decodeFast(from: Data(sub.utf8)),
                   let dec = decodeObject(obj, fallbackIndex: pos) {
                    parsedByIdx[dec.index] = dec
                }
            }
        }

        // Tier 3: Weak LLM replied with plain `[0] text` lines instead of JSON -> split + local comic role styler
        if parsedByIdx.isEmpty {
            let lines = AIRequestBuilder.splitTranslated(cleaned, expected: inputs.count)
            for (idx, inp) in inputs.enumerated() {
                let txt = idx < lines.count ? lines[idx] : inp.text
                let styled = MangaBubbleStyleClassifier.classify(
                    originalText: inp.text,
                    translatedText: txt,
                    shape: inp.shape,
                    bgLuminance: inp.isDarkBg ? 0.1 : 0.95,
                    bgConfidence: inp.shape == .floating ? 0.35 : 0.9,
                    relativeScale: inp.relativeScale
                )
                parsedByIdx[inp.index] = MangaBubbleStructuredTranslation(
                    index: inp.index,
                    translatedText: txt,
                    role: styled.role,
                    fontID: nil,
                    emphasis: styled.emphasis,
                    alignment: styled.alignment,
                    outline: styled.outline,
                    skipOverlay: styled.skipOverlay
                )
            }
        }

        return inputs.compactMap { parsedByIdx[$0.index] }
    }

    func translate(
        segments: [String],
        context: StoryAIContext,
        previousContext: String? = nil,
        using overrideConfig: AIGatewayConfig? = nil,
        targetLanguageName: String = "tiếng Việt"
    ) async throws -> [String] {
        try await translateInternal(
            segments: segments,
            context: context,
            previousContext: previousContext,
            using: overrideConfig,
            targetLanguageName: targetLanguageName,
            relaxedParams: false,
            allowAuthRefresh: true
        )
    }

    private func translateInternal(
        segments: [String],
        context: StoryAIContext,
        previousContext: String?,
        using overrideConfig: AIGatewayConfig?,
        targetLanguageName: String,
        relaxedParams: Bool,
        allowAuthRefresh: Bool
    ) async throws -> [String] {
        if segments.isEmpty { return [] }
        let cfg = overrideConfig ?? config
        if cfg.provider == .localOnDevice {
            do {
                return try await OnDeviceLocalTextAIEngine.shared.translateBatch(
                    segments: segments,
                    targetLanguageName: targetLanguageName,
                    context: context
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AIGatewayError.transport(error.localizedDescription)
            }
        }
        let url = try translateEndpoint(for: cfg)
        hostsCalled.append(url.host ?? url.absoluteString)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }

        let payload: [String: JSONValue]
        switch cfg.provider {
        case .antigravity:
            if !cfg.apiKey.isEmpty {
                request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
            }
            if (url.host ?? "").lowercased().contains("cloudcode-pa.googleapis.com") {
                request.setValue("antigravity", forHTTPHeaderField: "User-Agent")
                request.setValue("google-cloud-sdk vscode_cloudshelleditor/0.1", forHTTPHeaderField: "X-Goog-Api-Client")
                payload = AIRequestBuilder.antigravityBody(
                    segments: segments,
                    context: context,
                    model: cfg.model,
                    projectID: cfg.cloudProjectID ?? "default",
                    previousContext: previousContext,
                    targetLanguageName: targetLanguageName,
                    relaxedParams: relaxedParams
                )
            } else {
                payload = AIRequestBuilder.translateBody(
                    segments: segments,
                    context: context,
                    model: cfg.model,
                    previousContext: previousContext,
                    targetLanguageName: targetLanguageName,
                    relaxedParams: relaxedParams
                )
            }
        case .gemini:
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-goog-api-key")
                }
            }
            payload = AIRequestBuilder.geminiBody(
                segments: segments,
                context: context,
                previousContext: previousContext,
                targetLanguageName: targetLanguageName,
                relaxedParams: relaxedParams
            )
        case .claude:
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                    request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-api-key")
                }
            }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            payload = AIRequestBuilder.claudeBody(
                segments: segments,
                context: context,
                model: cfg.model,
                previousContext: previousContext,
                targetLanguageName: targetLanguageName
            )
        default:
            if !cfg.apiKey.isEmpty {
                if cfg.azureHeaderMode {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "api-key")
                } else {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                }
            }
            if cfg.copilotHeaders || (url.host ?? "").lowercased().contains("githubcopilot.com") {
                request.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
                request.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
                request.setValue("vscode-chat", forHTTPHeaderField: "Copilot-Integration-Id")
                request.setValue("GitHubCopilotChat/0.26.7", forHTTPHeaderField: "User-Agent")
            }
            if cfg.useResponsesAPI {
                request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                if let acct = cfg.chatgptAccountID?.trimmingCharacters(in: .whitespacesAndNewlines), !acct.isEmpty {
                    request.setValue(acct, forHTTPHeaderField: "ChatGPT-Account-Id")
                    request.setValue("responses=experimental", forHTTPHeaderField: "OpenAI-Beta")
                }
                payload = AIRequestBuilder.responsesBody(
                    segments: segments,
                    context: context,
                    model: cfg.model,
                    previousContext: previousContext,
                    targetLanguageName: targetLanguageName
                )
            } else {
                payload = AIRequestBuilder.translateBody(
                    segments: segments,
                    context: context,
                    model: cfg.model,
                    previousContext: previousContext,
                    targetLanguageName: targetLanguageName,
                    relaxedParams: relaxedParams
                )
            }
        }

        request.httpBody = try JSONEncoder().encode(payload)
        do {
            let (_, data) = try await perform(request: request, url: url, config: cfg)
            let text = try extractText(data) ?? String(data: data, encoding: .utf8) ?? ""
            return AIRequestBuilder.splitTranslated(text, expected: segments.count)
        } catch let gwErr as AIGatewayError {
            switch gwErr {
            case .unauthorized where cfg.useBearerAuth && allowAuthRefresh:
                if let handler = authRefreshHandler,
                   let refreshed = await handler(),
                   !refreshed.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    var nextCfg = cfg
                    nextCfg.apiKey = refreshed.apiKey
                    if !refreshed.baseURL.isEmpty { nextCfg.baseURL = refreshed.baseURL }
                    self.config = nextCfg
                    return try await translateInternal(
                        segments: segments,
                        context: context,
                        previousContext: previousContext,
                        using: nextCfg,
                        targetLanguageName: targetLanguageName,
                        relaxedParams: relaxedParams,
                        allowAuthRefresh: false
                    )
                }
                throw gwErr
            case .httpError(let code, _) where (code == 400 || code == 422) && !relaxedParams:
                return try await translateInternal(
                    segments: segments,
                    context: context,
                    previousContext: previousContext,
                    using: cfg,
                    targetLanguageName: targetLanguageName,
                    relaxedParams: true,
                    allowAuthRefresh: allowAuthRefresh
                )
            default:
                throw gwErr
            }
        }
    }

    /// Synthesizes speech via Gemini native audio generation, OpenAI-compatible `/v1/audio/speech`, ElevenLabs, Azure Speech, LAN Localhost TTS, or On-Device Local AI.
    func synthesizeSpeech(
        text: String,
        speed: Double = 1.0,
        pitch: Double = 1.0,
        using overrideConfig: AIGatewayConfig? = nil,
        highPriority: Bool = true
    ) async throws -> Data {
        try await synthesizeSpeechInternal(
            text: text,
            speed: speed,
            pitch: pitch,
            using: overrideConfig,
            highPriority: highPriority,
            allowAuthRefresh: true
        )
    }

    private func synthesizeSpeechInternal(
        text: String,
        speed: Double,
        pitch: Double,
        using overrideConfig: AIGatewayConfig?,
        highPriority: Bool,
        allowAuthRefresh: Bool
    ) async throws -> Data {
        let cfg = overrideConfig ?? config
        if cfg.provider == .localOnDevice {
            let lowerModel = cfg.model.lowercased()
            let lowerBase = cfg.baseURL.lowercased()
            let preferMeineClone = lowerModel.contains("meine-clone") || lowerModel.contains("meine-voices") || lowerBase.contains("meine-voices")
            let preferKorva = lowerModel.contains("korva") || lowerBase.contains("korva")
            let preferVieNeu = lowerModel.contains("vieneu") || lowerBase.contains("vieneu")
            let preferStudio = lowerModel.contains("studio5") || lowerModel.contains("piper-studio") || lowerBase.contains("studio5")
            let rawVoice = cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                return try await LocalAIRuntimeEngine.shared.synthesizeTTS(
                    text: text,
                    voiceID: rawVoice.isEmpty ? nil : rawVoice,
                    preferVieNeu: preferVieNeu,
                    speed: speed,
                    pitch: pitch,
                    highPriority: highPriority,
                    preferKorva: preferKorva,
                    preferMeineClone: preferMeineClone,
                    preferStudio: preferStudio
                )
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw AIGatewayError.transport(error.localizedDescription)
            }
        }
        let url = try speechEndpoint(for: cfg)
        hostsCalled.append(url.host ?? url.absoluteString)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }

        let isGeminiNative: Bool
        switch cfg.provider {
        case .gemini, .antigravity:
            isGeminiNative = true
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-goog-api-key")
                }
            }
            let voice = cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Kore" : cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            let body: [String: JSONValue] = [
                "contents": .array([
                    .object([
                        "parts": .array([.object(["text": .string(text)])])
                    ])
                ]),
                "generationConfig": .object([
                    "responseModalities": .array([.string("AUDIO")]),
                    "speechConfig": .object([
                        "voiceConfig": .object([
                            "prebuiltVoiceConfig": .object([
                                "voiceName": .string(voice)
                            ])
                        ])
                    ])
                ])
            ]
            request.httpBody = try JSONEncoder().encode(body)

        case .elevenLabs:
            isGeminiNative = false
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
            if !cfg.apiKey.isEmpty {
                request.setValue(cfg.apiKey, forHTTPHeaderField: "xi-api-key")
            }
            let body: [String: JSONValue] = [
                "text": .string(text),
                "model_id": .string(cfg.model.isEmpty ? "eleven_multilingual_v2" : cfg.model)
            ]
            request.httpBody = try JSONEncoder().encode(body)

        case .azureSpeech:
            isGeminiNative = false
            request.setValue("application/ssml+xml", forHTTPHeaderField: "Content-Type")
            request.setValue("audio-24khz-96kbitrate-mono-mp3", forHTTPHeaderField: "X-Microsoft-OutputFormat")
            if !cfg.apiKey.isEmpty {
                request.setValue(cfg.apiKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
            }
            let voice: String
            let customVoice = cfg.ttsVoiceID.trimmingCharacters(in: .whitespacesAndNewlines)
            if customVoice.contains("-") {
                voice = customVoice
            } else if !cfg.model.isEmpty {
                voice = cfg.model
            } else {
                voice = "vi-VN-HoaiMyNeural"
            }
            let ratePct = Int((speed - 1.0) * 100)
            let pitchPct = Int((pitch - 1.0) * 50)
            let escaped = text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let voiceParts = voice.split(separator: "-")
            let xmlLang = voiceParts.count >= 2 ? "\(voiceParts[0])-\(voiceParts[1])" : "vi-VN"
            let ssml = """
            <speak version='1.0' xml:lang='\(xmlLang)'><voice name='\(voice)'><prosody rate='\(ratePct >= 0 ? "+\(ratePct)" : "\(ratePct)")%' pitch='\(pitchPct >= 0 ? "+\(pitchPct)" : "\(pitchPct)")%'>\(escaped)</prosody></voice></speak>
            """
            request.httpBody = Data(ssml.utf8)

        case .localPiper, .localKokoro, .localXTTS:
            isGeminiNative = false
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: JSONValue] = [
                "text": .string(text),
                "input": .string(text),
                "voice": .string(cfg.ttsVoiceID.isEmpty ? cfg.model : cfg.ttsVoiceID),
                "speed": .number(speed)
            ]
            request.httpBody = try JSONEncoder().encode(body)

        default:
            isGeminiNative = false
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !cfg.apiKey.isEmpty {
                request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
            }
            let speechModel = Self.resolvedOpenAISpeechModel(for: cfg)
            let body: [String: JSONValue] = [
                "model": .string(speechModel),
                "voice": .string(cfg.ttsVoiceID.isEmpty ? "alloy" : cfg.ttsVoiceID),
                "input": .string(text),
                "speed": .number(min(max(speed, 0.25), 4.0))
            ]
            request.httpBody = try JSONEncoder().encode(body)
        }

        do {
            let (_, data) = try await perform(request: request, url: url, config: cfg)
            return isGeminiNative ? try Self.extractGeminiAudioData(from: data) : data
        } catch AIGatewayError.unauthorized(let code) where cfg.useBearerAuth && allowAuthRefresh {
            if let handler = authRefreshHandler,
               let refreshed = await handler(),
               !refreshed.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var nextCfg = cfg
                nextCfg.apiKey = refreshed.apiKey
                if !refreshed.baseURL.isEmpty { nextCfg.baseURL = refreshed.baseURL }
                return try await synthesizeSpeechInternal(
                    text: text,
                    speed: speed,
                    pitch: pitch,
                    using: nextCfg,
                    highPriority: highPriority,
                    allowAuthRefresh: false
                )
            }
            throw AIGatewayError.unauthorized(http: code)
        }
    }

    static func extractGeminiAudioData(from responseData: Data) throws -> Data {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: responseData),
              let part = root["candidates"]?[0]?["content"]?["parts"]?[0],
              let inline = part["inlineData"],
              let b64 = inline["data"]?.string,
              let rawAudio = Data(base64Encoded: b64) else {
            throw AIGatewayError.transport("Gemini TTS không trả về dữ liệu âm thanh hợp lệ.")
        }
        let mime = (inline["mimeType"]?.string ?? "audio/L16;codec=pcm;rate=24000").lowercased()
        if mime.contains("pcm") || mime.contains("l16") {
            let rate = parseSampleRate(fromMime: mime) ?? 24_000
            return wrapPCMAsWAV(rawAudio, sampleRate: rate, channels: 1, bitsPerSample: 16)
        }
        return rawAudio
    }

    private static func parseSampleRate(fromMime mime: String) -> Int? {
        guard let range = mime.range(of: #"rate=(\d+)"#, options: .regularExpression) else { return nil }
        let matched = String(mime[range]).replacingOccurrences(of: "rate=", with: "")
        return Int(matched)
    }

    /// Wraps raw signed 16-bit little-endian PCM bytes in a standard 44-byte RIFF/WAVE header for AVAudioPlayer.
    static func wrapPCMAsWAV(_ pcm: Data, sampleRate: Int = 24_000, channels: Int = 1, bitsPerSample: Int = 16) -> Data {
        let safeChannels = max(1, channels)
        let safeBits = max(8, bitsPerSample)
        let blockAlign = safeChannels * (safeBits / 8)
        let byteRate = sampleRate * blockAlign
        var wav = Data(capacity: 44 + pcm.count)
        func ascii(_ value: String) { wav.append(contentsOf: value.utf8) }
        func le32(_ value: UInt32) { var v = value.littleEndian; wav.append(Data(bytes: &v, count: 4)) }
        func le16(_ value: UInt16) { var v = value.littleEndian; wav.append(Data(bytes: &v, count: 2)) }
        ascii("RIFF")
        le32(UInt32(36 + pcm.count))
        ascii("WAVE")
        ascii("fmt ")
        le32(16)
        le16(1)
        le16(UInt16(safeChannels))
        le32(UInt32(sampleRate))
        le32(UInt32(byteRate))
        le16(UInt16(blockAlign))
        le16(UInt16(safeBits))
        ascii("data")
        le32(UInt32(pcm.count))
        wav.append(pcm)
        return wav
    }

    static func resolvedOpenAISpeechModel(for cfg: AIGatewayConfig) -> String {
        let m = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
        if AIModelCapability.classify(modelID: m, providerKind: cfg.provider) == .speech && !m.isEmpty {
            return m
        }
        return "tts-1"
    }

    func testConnection(using overrideConfig: AIGatewayConfig? = nil) async throws -> String {
        let cfg = overrideConfig ?? config
        if AIModelCapability.classify(modelID: cfg.model, providerKind: cfg.provider) == .speech {
            let audio = try await synthesizeSpeech(text: "Xin chào Meine.", speed: 1.0, pitch: 1.0, using: cfg)
            return "Kết nối giọng nói thành công (\(audio.count) bytes)."
        }
        let result = try await translate(segments: ["Hello"], context: .empty(storyID: "ping"), using: cfg)
        let sample = result.first ?? "OK"
        return "Kết nối thành công: \(sample)"
    }

    /// Translates song lyrics line-by-line preserving exact 1:1 count and timestamps using the active AI provider.
    /// Enforces strict AI Error Transparency: never fabricates translations or silently falls back on error.
    func translateLyrics(
        lines: [String],
        title: String,
        artist: String?,
        targetLanguage: LyricTranslationLanguage,
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> [String] {
        guard !lines.isEmpty else { return [] }
        let cfg = overrideConfig ?? config
        if AIModelCapability.classify(modelID: cfg.model, providerKind: cfg.provider) == .speech {
            throw AIGatewayError.transport("Model hiện tại là TTS. Chọn model văn bản trong AI & Giọng nói để dịch lời.")
        }
        let metaArtist = artist?.isEmpty == false ? " — \(artist!)" : ""
        let ctx = StoryAIContext(
            storyID: "lyrics-\(title)",
            glossary: [:],
            glossaryEntries: [],
            genrePrompt: "Chuyên gia dịch lời bài hát (Song Lyric Translator). \(targetLanguage.promptInstruction)",
            pronounRules: "Giữ đúng ngôi xưng hô cảm xúc của bài hát (anh/em, tôi/bạn, ta/người…).",
            storySynopsis: "Bài hát: \"\(title)\"\(metaArtist)",
            customPrompt: "Trả về ĐÚNG số dòng tương ứng 1-1 với các đoạn đầu vào. Không giải thích, không thêm lời bình, không gộp hay tách dòng.",
            negative: ["chú thích thừa", "phiên âm không cần thiết", "thêm lời mở đầu"]
        )

        var output: [String] = []
        output.reserveCapacity(lines.count)
        let batchSize = 24
        var idx = 0
        while idx < lines.count {
            let end = min(lines.count, idx + batchSize)
            let slice = Array(lines[idx..<end])
            let translated = try await translate(
                segments: slice,
                context: ctx,
                using: cfg,
                targetLanguageName: targetLanguage.title
            )
            for offset in 0..<slice.count {
                let candidate = translated.indices.contains(offset)
                    ? translated[offset].trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                output.append(candidate.isEmpty ? slice[offset] : candidate)
            }
            idx = end
        }
        return output
    }

    struct TranscribedAudioSegment: Sendable {
        var start: Double
        var end: Double
        var text: String
        var detectedLanguage: String?
        var originalText: String? = nil
        var isTranslatedToVietnamese: Bool = false
    }

    private nonisolated static let knownHallucinationSubstrings: [String] = [
        "thank you for watching", "thanks for watching", "subtitles by", "amara.org",
        "hãy đăng ký kênh", "cảm ơn các bạn đã xem", "đăng ký kênh để",
        "ご視聴ありがとうございました", "チャンネル登録", "mbc 뉴스", "자막 제공",
        "请不吝点赞", "字幕由", "优优独播剧场"
    ]

    private nonisolated static let knownAudioRefusalSubstrings: [String] = [
        "cannot listen to audio", "can't listen to audio", "cannot process audio",
        "can't process audio", "unable to process audio", "unable to transcribe audio",
        "don't have the ability to listen", "do not have the ability to listen",
        "as a text-based ai", "text-only model", "i cannot hear", "i can't hear",
        "no audio file", "please provide the audio", "không thể nghe", "không hỗ trợ âm thanh",
        "chỉ hỗ trợ văn bản"
    ]

    nonisolated static func isAudioCapabilityRefusal(_ raw: String) -> Bool {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !low.isEmpty else { return false }
        return knownAudioRefusalSubstrings.contains(where: { low.contains($0) })
    }

    nonisolated static func isLikelyHallucinatedTranscript(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        let low = trimmed.lowercased()
        if knownHallucinationSubstrings.contains(where: { low.contains($0) }) {
            return true
        }
        if knownAudioRefusalSubstrings.contains(where: { low.contains($0) }) {
            return true
        }
        // Reject pure punctuation/music-note repetitions
        let stripped = trimmed.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return stripped.isEmpty
    }

    /// Unified Cloud AI audio-clip transcription (& optional 1-shot Vietnamese translation) supporting:
    /// 1) Gemini & Antigravity CloudCode native multimodal `inlineData` (`audio/wav`) -> 1-shot dual `(orig, text)` cues with glossary context
    /// 2) OpenAI / Groq / Whisper `/audio/transcriptions` `verbose_json` with `no_speech_prob <= 0.60` hallucination filtering
    /// 3) OpenAI / OpenRouter `chat/completions` `input_audio` fallback when `/audio/transcriptions` is unsupported
    func transcribeAudioClipSegments(
        wavData: Data,
        language: String? = nil,
        translateToVietnamese: Bool = true,
        movieTitle: String = "",
        context: StoryAIContext? = nil,
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> [TranscribedAudioSegment] {
        let cfg = overrideConfig ?? config
        guard !wavData.isEmpty else { return [] }
        if cfg.provider == .localOnDevice {
            return try await Self.transcribeWAVWithLocalSenseVoice(
                wavData: wavData,
                language: language,
                translateToVietnamese: translateToVietnamese,
                context: context
            )
        }
        let trimmedBase = cfg.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let lowerBase = trimmedBase.lowercased()
        let usesGeminiOrAntigravityEndpoint = cfg.provider == .gemini
            || cfg.provider == .antigravity
            || lowerBase.contains("generativelanguage.googleapis.com")
            || lowerBase.contains("cloudcode-pa.googleapis.com")
            || lowerBase.contains(":generatecontent")
            || lowerBase.contains(":streamgeneratecontent")

        if usesGeminiOrAntigravityEndpoint {
            do {
                return try await transcribeViaGeminiMultimodal(
                    wavData: wavData,
                    language: language,
                    translateToVietnamese: translateToVietnamese,
                    movieTitle: movieTitle,
                    context: context,
                    config: cfg
                )
            } catch AIGatewayError.httpError(let code, _) where (code == 404 || code == 405)
                && cfg.provider == .antigravity
                && !lowerBase.contains("cloudcode-pa.googleapis.com")
                && !lowerBase.contains("generativelanguage.googleapis.com") {
                // Custom non-Google Antigravity proxy that only exposes OpenAI `/v1/chat/completions`
                return try await transcribeViaOpenAIChatInputAudio(
                    wavData: wavData,
                    language: language,
                    translateToVietnamese: translateToVietnamese,
                    movieTitle: movieTitle,
                    context: context,
                    config: cfg
                )
            }
        }

        if cfg.provider == .claude {
            throw AIGatewayError.httpError(415, "Anthropic Claude chưa hỗ trợ nhận dạng âm thanh trực tiếp.")
        }

        if lowerBase.contains("openrouter.ai") {
            return try await transcribeViaOpenAIChatInputAudio(
                wavData: wavData,
                language: language,
                translateToVietnamese: translateToVietnamese,
                movieTitle: movieTitle,
                context: context,
                config: cfg
            )
        }

        do {
            let whisperSegs = try await transcribeViaWhisperVerboseJSON(
                wavData: wavData,
                language: language,
                config: cfg
            )
            guard !whisperSegs.isEmpty else { return [] }
            if translateToVietnamese {
                let needsTrans = whisperSegs.contains { seg in
                    let lang = (seg.detectedLanguage ?? language ?? "").lowercased()
                    return !lang.hasPrefix("vi")
                }
                if needsTrans {
                    var translatedOut = whisperSegs
                    let texts = whisperSegs.map(\.text)
                    if let batch = try? await NonAITranslator.translateGoogleWeb(texts, targetLang: "vi"),
                       batch.count == translatedOut.count {
                        for i in translatedOut.indices where !batch[i].isEmpty {
                            translatedOut[i].originalText = whisperSegs[i].text
                            translatedOut[i].text = batch[i]
                            translatedOut[i].isTranslatedToVietnamese = true
                        }
                    }
                    return translatedOut
                } else {
                    return whisperSegs.map { seg in
                        var copy = seg
                        copy.originalText = seg.text
                        copy.isTranslatedToVietnamese = true
                        return copy
                    }
                }
            }
            return whisperSegs
        } catch AIGatewayError.httpError(let code, _) where code == 400 || code == 404 || code == 405 {
            return try await transcribeViaOpenAIChatInputAudio(
                wavData: wavData,
                language: language,
                translateToVietnamese: translateToVietnamese,
                movieTitle: movieTitle,
                context: context,
                config: cfg
            )
        }
    }

    private static func transcribeWAVWithLocalSenseVoice(
        wavData: Data,
        language: String?,
        translateToVietnamese: Bool,
        context: StoryAIContext?
    ) async throws -> [TranscribedAudioSegment] {
        // Parse 16-bit PCM mono 16kHz WAV payload (standard 44-byte RIFF header)
        guard wavData.count > 64 else { return [] }
        let dataOffset = 44
        let sampleCount = (wavData.count - dataOffset) / 2
        guard sampleCount >= 3_200 else { return [] }

        var samples = [Float](repeating: 0, count: sampleCount)
        wavData.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            let scale: Float = 1.0 / 32768.0
            for i in 0..<sampleCount {
                let lo = UInt16(base[dataOffset + i * 2])
                let hi = UInt16(base[dataOffset + i * 2 + 1])
                let s = Int16(bitPattern: lo | (hi << 8))
                samples[i] = Float(s) * scale
            }
        }

        let durationSec = Double(sampleCount) / 16_000.0
        guard let rawText = await LocalAIRuntimeEngine.shared.transcribeSenseVoice(
            samples16kMono: samples,
            languageCode: language ?? "auto"
        ), !rawText.isEmpty, !isLikelyHallucinatedTranscript(rawText) else {
            return []
        }

        var finalText = rawText
        var isTranslated = false
        if translateToVietnamese {
            let detected = OnDeviceLocalTextAIEngine.detectSourceLanguageCode(for: [rawText])
            if !detected.hasPrefix("vi"),
               let batch = try? await OnDeviceLocalTextAIEngine.shared.translateBatch(
                   segments: [rawText],
                   targetLanguageName: "tiếng Việt",
                   sourceLanguageHint: detected,
                   context: context
               ),
               let first = batch.first,
               !first.isEmpty {
                finalText = first
                isTranslated = true
            }
        }
        return [
            TranscribedAudioSegment(
                start: 0,
                end: max(1.0, durationSec),
                text: finalText,
                detectedLanguage: language,
                originalText: rawText,
                isTranslatedToVietnamese: isTranslated
            )
        ]
    }

    private func transcribeViaGeminiMultimodal(
        wavData: Data,
        language: String?,
        translateToVietnamese: Bool,
        movieTitle: String,
        context: StoryAIContext?,
        config cfg: AIGatewayConfig,
        relaxedConfig: Bool = false,
        allowAuthRefresh: Bool = true,
        overrideModel: String? = nil
    ) async throws -> [TranscribedAudioSegment] {
        let trimmedBase = cfg.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let lowerBase = trimmedBase.lowercased()
        let isCloudCode = lowerBase.contains("cloudcode-pa.googleapis.com")

        let effectiveModel: String = {
            if let overrideModel, !overrideModel.isEmpty { return overrideModel }
            let rawModel = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if isCloudCode || cfg.provider == .antigravity || cfg.provider == .gemini {
                if rawModel.isEmpty || (!rawModel.lowercased().contains("gemini")) {
                    return "gemini-2.5-flash"
                }
                return Self.normalizedGeminiModelID(rawModel)
            }
            return Self.normalizedGeminiModelID(rawModel)
        }()

        let endpoint: URL = try {
            if isCloudCode || cfg.provider == .gemini || lowerBase.contains(":generatecontent") || lowerBase.contains(":streamgeneratecontent") {
                var effectiveCfg = cfg
                effectiveCfg.model = effectiveModel
                if !isCloudCode && cfg.provider != .gemini && !lowerBase.contains("generatecontent") {
                    effectiveCfg.provider = .gemini
                }
                return try translateEndpoint(for: effectiveCfg)
            }
            // Custom Antigravity proxy URL: target Gemini `:generateContent` directly
            guard var comps = URLComponents(string: trimmedBase), comps.scheme != nil else {
                throw AIGatewayError.transport("URL AI không hợp lệ.")
            }
            var path = comps.path
            if path.hasSuffix("/") { path.removeLast() }
            if path.hasSuffix("/v1") { path = String(path.dropLast(3)) }
            path += "/v1beta/models/\(effectiveModel):generateContent"
            comps.path = path
            guard let built = comps.url else { throw AIGatewayError.transport("URL AI không hợp lệ.") }
            return built
        }()
        hostsCalled.append(endpoint.host ?? endpoint.absoluteString)

        var promptLines: [String] = [
            translateToVietnamese
                ? "Nghe đoạn âm thanh phim này và xuất phụ đề tiếng Việt chuẩn xác, tự nhiên theo định dạng JSON array: [{\"start\":0.0,\"end\":2.5,\"orig\":\"lời thoại gốc\",\"text\":\"phụ đề tiếng Việt\"}]."
                : "Transcribe this movie audio clip accurately into a JSON array: [{\"start\":0.0,\"end\":2.5,\"text\":\"...\"}].",
            "Nếu đoạn âm thanh chỉ có nhạc nền, tiếng ồn hoặc im lặng (không có lời thoại rõ ràng), BẮT BUỘC trả về mảng rỗng: [].",
            "Không bịa lời, không chèn giải thích, chỉ trả về JSON array hợp lệ."
        ]
        if let language {
            let cleanLang = language.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanLang.isEmpty && cleanLang.lowercased() != "auto" {
                promptLines.append("Ngôn ngữ gốc gợi ý: \(cleanLang).")
            } else {
                promptLines.append("Tự động nhận diện ngôn ngữ gốc của lời thoại.")
            }
        }
        if !movieTitle.isEmpty {
            promptLines.append("Tên phim: \(movieTitle).")
        }
        if let ctx = context, !ctx.glossary.isEmpty {
            let pairs = ctx.glossary.prefix(12).map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            promptLines.append("Thuật ngữ/Tên riêng: \(pairs).")
        }

        let b64 = wavData.base64EncodedString()
        var genConfig: [String: Any] = ["temperature": 0.1]
        if !relaxedConfig && !isCloudCode {
            genConfig["responseMimeType"] = "application/json"
        }
        if !relaxedConfig && (effectiveModel.lowercased().contains("gemini-2.5") || effectiveModel.lowercased().contains("gemini-3"))
            && !effectiveModel.lowercased().contains("pro") {
            genConfig["thinkingConfig"] = ["thinkingBudget": 0]
        }

        let innerGeminiPayload: [String: Any] = [
            "contents": [[
                "role": "user",
                "parts": [
                    ["inlineData": ["mimeType": "audio/wav", "data": b64]],
                    ["text": promptLines.joined(separator: "\n")]
                ]
            ]],
            "generationConfig": genConfig
        ]

        let payload: [String: Any]
        if isCloudCode {
            payload = [
                "project": (cfg.cloudProjectID?.isEmpty == false) ? cfg.cloudProjectID! : "default",
                "model": effectiveModel,
                "request": innerGeminiPayload,
                "requestType": "agent",
                "userAgent": "antigravity",
                "requestId": "meine-stt-\(Int(Date().timeIntervalSince1970 * 1000))"
            ]
        } else {
            payload = innerGeminiPayload
        }

        var finalURL = endpoint
        let useBearer = isCloudCode || cfg.provider == .antigravity || cfg.useBearerAuth
        if !useBearer && !cfg.apiKey.isEmpty,
           var comps = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) {
            var q = comps.queryItems ?? []
            if !q.contains(where: { $0.name == "key" }) {
                q.append(URLQueryItem(name: "key", value: cfg.apiKey))
            }
            comps.queryItems = q
            if let built = comps.url { finalURL = built }
        }

        var req = URLRequest(url: finalURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if isCloudCode {
            req.setValue("antigravity", forHTTPHeaderField: "User-Agent")
            req.setValue("google-cloud-sdk vscode_cloudshelleditor/0.1", forHTTPHeaderField: "X-Goog-Api-Client")
        } else if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        if useBearer && !cfg.apiKey.isEmpty {
            req.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        do {
            let (_, data) = try await perform(request: req, url: finalURL, config: cfg)
            guard let text = try extractText(data) else { return [] }
            if Self.isAudioCapabilityRefusal(text) {
                throw AIGatewayError.httpError(415, "Model hiện tại chỉ hỗ trợ văn bản, không hỗ trợ âm thanh.")
            }
            return Self.parseJSONOrSRTSegments(text, isTranslatedToVietnamese: translateToVietnamese)
        } catch AIGatewayError.unauthorized(let code) where useBearer && allowAuthRefresh {
            if let handler = authRefreshHandler,
               let refreshed = await handler(),
               !refreshed.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var nextCfg = cfg
                nextCfg.apiKey = refreshed.apiKey
                if !refreshed.baseURL.isEmpty { nextCfg.baseURL = refreshed.baseURL }
                self.config = nextCfg
                return try await transcribeViaGeminiMultimodal(
                    wavData: wavData,
                    language: language,
                    translateToVietnamese: translateToVietnamese,
                    movieTitle: movieTitle,
                    context: context,
                    config: nextCfg,
                    relaxedConfig: relaxedConfig,
                    allowAuthRefresh: false,
                    overrideModel: overrideModel
                )
            }
            throw AIGatewayError.unauthorized(http: code)
        } catch AIGatewayError.httpError(let code, _) where (code == 400 || code == 422) && !relaxedConfig {
            let fallbackModel = (effectiveModel != "gemini-2.5-flash") ? "gemini-2.5-flash" : overrideModel
            return try await transcribeViaGeminiMultimodal(
                wavData: wavData,
                language: language,
                translateToVietnamese: translateToVietnamese,
                movieTitle: movieTitle,
                context: context,
                config: cfg,
                relaxedConfig: true,
                allowAuthRefresh: allowAuthRefresh,
                overrideModel: fallbackModel
            )
        }
    }

    private func transcribeViaOpenAIChatInputAudio(
        wavData: Data,
        language: String?,
        translateToVietnamese: Bool,
        movieTitle: String,
        context: StoryAIContext?,
        config cfg: AIGatewayConfig
    ) async throws -> [TranscribedAudioSegment] {
        let endpoint = try translateEndpoint(for: cfg)
        let hostLower = (endpoint.host ?? "").lowercased()
        hostsCalled.append(endpoint.host ?? endpoint.absoluteString)
        let b64 = wavData.base64EncodedString()
        let chosenModel: String = {
            let m = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
            let mLower = m.lowercased()
            if mLower.contains("audio") || mLower.contains("gemini") || mLower.contains("omni") {
                return m
            }
            if hostLower.contains("openrouter.ai") {
                return "google/gemini-2.5-flash"
            }
            if hostLower.contains("api.openai.com") || m.isEmpty {
                return "gpt-4o-mini-audio-preview"
            }
            return m
        }()

        var instruction = translateToVietnamese
            ? "Nghe đoạn thoại phim và trả về JSON array [{\"start\":0.0,\"end\":2.5,\"orig\":\"lời gốc\",\"text\":\"phụ đề tiếng Việt\"}]. Nếu không có lời thoại rõ ràng, trả về []."
            : "Transcribe spoken dialogue into JSON array [{\"start\":0.0,\"end\":2.5,\"text\":\"...\"}]. Return [] if no clear speech."
        if !movieTitle.isEmpty { instruction += " Phim: \(movieTitle)." }
        if let language {
            let cleanLang = language.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanLang.isEmpty && cleanLang.lowercased() != "auto" {
                instruction += " Ngôn ngữ gốc: \(cleanLang)."
            }
        }
        if let ctx = context, !ctx.glossary.isEmpty {
            let pairs = ctx.glossary.prefix(10).map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            instruction += " Từ điển: \(pairs)."
        }

        let payload: [String: Any] = [
            "model": chosenModel,
            "temperature": 0.1,
            "messages": [[
                "role": "user",
                "content": [
                    ["type": "text", "text": instruction],
                    ["type": "input_audio", "input_audio": ["data": b64, "format": "wav"]]
                ]
            ]]
        ]

        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !cfg.apiKey.isEmpty {
            req.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, data) = try await perform(request: req, url: endpoint, config: cfg)
        guard let text = try extractText(data) else { return [] }
        if Self.isAudioCapabilityRefusal(text) {
            throw AIGatewayError.httpError(415, "Model hiện tại chỉ hỗ trợ văn bản, không hỗ trợ đầu vào âm thanh.")
        }
        return Self.parseJSONOrSRTSegments(text, isTranslatedToVietnamese: translateToVietnamese)
    }

    private nonisolated static func parseJSONOrSRTSegments(
        _ raw: String,
        isTranslatedToVietnamese: Bool = false
    ) -> [TranscribedAudioSegment] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            cleaned = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let startBracket = cleaned.firstIndex(of: "["),
           let endBracket = cleaned.lastIndex(of: "]"),
           startBracket <= endBracket {
            let slice = String(cleaned[startBracket...endBracket])
            if let d = slice.data(using: .utf8),
               let arr = JSONValue.decodeFast(from: d)?.array {
                var out: [TranscribedAudioSegment] = []
                for row in arr {
                    let txt = (row["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !isLikelyHallucinatedTranscript(txt) else { continue }
                    let rawOrig = (row["orig"]?.string ?? row["original"]?.string ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let s = max(0, row["start"]?.double ?? Double(row["start"]?.int ?? 0))
                    let e = max(s + 0.6, row["end"]?.double ?? Double(row["end"]?.int ?? 0))
                    out.append(TranscribedAudioSegment(
                        start: s,
                        end: e,
                        text: txt,
                        detectedLanguage: nil,
                        originalText: rawOrig.isEmpty ? nil : rawOrig,
                        isTranslatedToVietnamese: isTranslatedToVietnamese
                    ))
                }
                return out
            }
        }
        // Fallback: SRT or plain text
        if cleaned.contains("-->") {
            let parsed = SubtitleParser.parse(cleaned)
            return parsed.compactMap { cue in
                guard !isLikelyHallucinatedTranscript(cue.text) else { return nil }
                return TranscribedAudioSegment(
                    start: cue.start,
                    end: max(cue.start + 0.6, cue.end),
                    text: cue.text,
                    detectedLanguage: nil,
                    originalText: nil,
                    isTranslatedToVietnamese: isTranslatedToVietnamese
                )
            }
        }
        guard !isLikelyHallucinatedTranscript(cleaned), !cleaned.hasPrefix("{") else { return [] }
        return [TranscribedAudioSegment(
            start: 0,
            end: 3.2,
            text: cleaned,
            detectedLanguage: nil,
            originalText: nil,
            isTranslatedToVietnamese: isTranslatedToVietnamese
        )]
    }

    private func transcribeViaWhisperVerboseJSON(
        wavData: Data,
        language: String?,
        config cfg: AIGatewayConfig
    ) async throws -> [TranscribedAudioSegment] {
        let trimmedBase = cfg.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !trimmedBase.isEmpty else {
            throw AIGatewayError.transport("Chưa cấu hình AI Base URL.")
        }
        let lowerBase = trimmedBase.lowercased()
        let urlString: String
        if lowerBase.hasSuffix("/audio/transcriptions") {
            urlString = trimmedBase
        } else if lowerBase.contains("/v1") || !cfg.appendV1Suffix {
            urlString = "\(trimmedBase)/audio/transcriptions"
        } else {
            urlString = "\(trimmedBase)/v1/audio/transcriptions"
        }
        guard let url = URL(string: urlString) else {
            throw AIGatewayError.transport("AI Base URL không hợp lệ.")
        }
        hostsCalled.append(url.host ?? url.absoluteString)

        let boundary = "Boundary-\(UUID().uuidString)"
        let hostLower = (url.host ?? "").lowercased()
        let chosenModel: String = {
            let m = cfg.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if m.lowercased().contains("whisper") { return m }
            if hostLower.contains("groq.com") { return "whisper-large-v3-turbo" }
            return "whisper-1"
        }()

        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        appendField("model", chosenModel)
        appendField("response_format", "verbose_json")
        appendField("temperature", "0")
        if let language {
            let trimmedLang = language.trimmingCharacters(in: .whitespacesAndNewlines)
            let shortCode = String(trimmedLang.split(separator: "-").first ?? Substring(trimmedLang))
            if !shortCode.isEmpty && shortCode.lowercased() != "auto" {
                appendField("language", shortCode)
            }
        }
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".utf8))
        body.append(Data("Content-Type: audio/wav\r\n\r\n".utf8))
        body.append(wavData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !cfg.apiKey.isEmpty {
            req.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        req.httpBody = body

        let data: Data
        do {
            (_, data) = try await perform(request: req, url: url, config: cfg)
        } catch AIGatewayError.unauthorized(let code) where cfg.useBearerAuth {
            if let handler = authRefreshHandler,
               let refreshed = await handler(),
               !refreshed.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                var nextCfg = cfg
                nextCfg.apiKey = refreshed.apiKey
                if !refreshed.baseURL.isEmpty { nextCfg.baseURL = refreshed.baseURL }
                req.setValue("Bearer \(nextCfg.apiKey)", forHTTPHeaderField: "Authorization")
                (_, data) = try await perform(request: req, url: url, config: nextCfg)
            } else {
                throw AIGatewayError.unauthorized(http: code)
            }
        }

        if let root = JSONValue.decodeFast(from: data) {
            let detectedLang = root["language"]?.string
            if let segs = root["segments"]?.array {
                var out: [TranscribedAudioSegment] = []
                for s in segs {
                    let noSpeech = s["no_speech_prob"]?.double ?? 0.0
                    if noSpeech > 0.60 { continue }
                    let avgLogProb = s["avg_logprob"]?.double ?? 0.0
                    if avgLogProb < -1.35 && noSpeech > 0.35 { continue }
                    let txt = (s["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !Self.isLikelyHallucinatedTranscript(txt) else { continue }
                    let start = max(0, s["start"]?.double ?? 0)
                    let end = max(start + 0.5, s["end"]?.double ?? (start + 2.5))
                    out.append(TranscribedAudioSegment(start: start, end: end, text: txt, detectedLanguage: detectedLang))
                }
                return out
            }
            if let singleText = root["text"]?.string, !Self.isLikelyHallucinatedTranscript(singleText) {
                return [TranscribedAudioSegment(start: 0, end: 3.0, text: singleText.trimmingCharacters(in: .whitespacesAndNewlines), detectedLanguage: detectedLang)]
            }
        }
        let fallbackRaw = String(data: data, encoding: .utf8) ?? ""
        return Self.parseJSONOrSRTSegments(fallbackRaw)
    }

    /// Transcribes a WAV clip using Gemini multimodal, OpenAI/Groq/Whisper `/audio/transcriptions`, or `input_audio` chat and returns SRT text.
    func transcribeAudio(
        wavData: Data,
        language: String? = nil,
        using overrideConfig: AIGatewayConfig? = nil
    ) async throws -> String {
        let segs = try await transcribeAudioClipSegments(
            wavData: wavData,
            language: language,
            translateToVietnamese: false,
            using: overrideConfig
        )
        guard !segs.isEmpty else { return "" }
        func fmtSRT(_ sec: Double) -> String {
            let msTotal = max(0, Int((sec * 1000).rounded()))
            let h = msTotal / 3_600_000
            let m = (msTotal % 3_600_000) / 60_000
            let s = (msTotal % 60_000) / 1000
            let ms = msTotal % 1000
            return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
        }
        return segs.enumerated().map { idx, seg in
            "\(idx + 1)\n\(fmtSRT(seg.start)) --> \(fmtSRT(seg.end))\n\(seg.text)"
        }.joined(separator: "\n\n")
    }

    private func perform(request: URLRequest, url: URL, config cfg: AIGatewayConfig) async throws -> (Int, Data) {
        let maxAttempts = (cfg.provider.isLocal || isLocalHost(url)) ? 1 : 3
        let delaysNs: [UInt64] = isCustomTransport
            ? [1_000_000, 2_000_000]
            : [800_000_000, 2_000_000_000]

        for attempt in 0..<maxAttempts {
            try Task.checkCancellation()
            let code: Int
            let data: Data
            do {
                (code, data) = try await transport(request)
            } catch {
                if error is CancellationError || (error as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }
                if cfg.provider.isLocal || isLocalHost(url) {
                    throw AIGatewayError.localhostUnreachable(url: url)
                }
                if attempt + 1 < maxAttempts && Self.isTransientTransportError(error) {
                    let jitter = isCustomTransport ? 0 : UInt64.random(in: 0...250_000_000)
                    try await Task.sleep(nanoseconds: delaysNs[min(attempt, delaysNs.count - 1)] + jitter)
                    continue
                }
                throw AIGatewayError.transport(Self.describeTransportError(error, url: url))
            }

            if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
            if code == 401 || code == 403 { throw AIGatewayError.unauthorized(http: code) }
            if (200..<300).contains(code) {
                return (code, data)
            }
            if attempt + 1 < maxAttempts && Self.shouldRetryHTTPStatus(code) {
                let jitter = isCustomTransport ? 0 : UInt64.random(in: 0...250_000_000)
                try await Task.sleep(nanoseconds: delaysNs[min(attempt, delaysNs.count - 1)] + jitter)
                continue
            }
            throw AIGatewayError.httpError(code, Self.extractServerErrorMessage(from: data, statusCode: code))
        }

        throw AIGatewayError.transport("Không gửi được yêu cầu tới \(url.host ?? "máy chủ").")
    }

    private func isLocalHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host.hasPrefix("192.168.") || host.hasPrefix("10.") || host.hasSuffix(".local")
    }

    private func translateEndpoint(for cfg: AIGatewayConfig) throws -> URL {
        let raw = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw), components.scheme != nil else {
            throw AIGatewayError.transport("URL AI không hợp lệ.")
        }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        switch cfg.provider {
        case .antigravity:
            if (components.host ?? "").lowercased().contains("cloudcode-pa.googleapis.com") {
                if !path.contains("streamGenerateContent") {
                    path += "/v1internal:streamGenerateContent"
                }
                var items = components.queryItems ?? []
                if !items.contains(where: { $0.name == "alt" }) {
                    items.append(URLQueryItem(name: "alt", value: "sse"))
                }
                components.queryItems = items
            } else if !path.hasSuffix("/chat/completions") {
                if cfg.appendV1Suffix && !path.hasSuffix("/v1") {
                    path += "/v1/chat/completions"
                } else {
                    path += "/chat/completions"
                }
            }
        case .gemini:
            let model = Self.normalizedGeminiModelID(cfg.model)
            if !path.contains(":generateContent") {
                path += "/v1beta/models/\(model):generateContent"
            }
        case .claude:
            if !path.hasSuffix("/v1/messages") {
                path += "/v1/messages"
            }
        default:
            if cfg.useResponsesAPI {
                if (components.host ?? "").lowercased().contains("chatgpt.com") {
                    if !path.hasSuffix("/responses") {
                        path = path.isEmpty ? "/backend-api/codex/responses" : (path + "/responses")
                    }
                } else if !path.hasSuffix("/responses") {
                    if cfg.appendV1Suffix && !path.hasSuffix("/v1") {
                        path += "/v1/responses"
                    } else {
                        path += "/responses"
                    }
                }
            } else if !path.hasSuffix("/chat/completions") {
                if cfg.appendV1Suffix && !path.hasSuffix("/v1") {
                    path += "/v1/chat/completions"
                } else {
                    path += "/chat/completions"
                }
            }
        }
        components.path = path
        guard let url = components.url else { throw AIGatewayError.transport("URL AI không hợp lệ.") }
        return url
    }

    private func speechEndpoint(for cfg: AIGatewayConfig) throws -> URL {
        let raw = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: raw), components.scheme != nil else {
            throw AIGatewayError.transport("URL TTS không hợp lệ.")
        }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        switch cfg.provider {
        case .antigravity:
            throw AIGatewayError.transport("Antigravity chỉ hỗ trợ dịch văn bản. Chọn Gemini, OpenAI, ElevenLabs hoặc Giọng máy.")
        case .gemini:
            let m = Self.normalizedGeminiModelID(cfg.model)
            let speechModel = AIModelCapability.classify(modelID: m, providerKind: .gemini) == .speech && !m.isEmpty
                ? m
                : "gemini-2.5-flash-preview-tts"
            if !path.contains(":generateContent") {
                path += "/v1beta/models/\(speechModel):generateContent"
            }
        case .elevenLabs:
            let voice = cfg.ttsVoiceID.isEmpty ? "21m00Tcm4TlvDq8ikWAM" : cfg.ttsVoiceID
            if !path.contains("/text-to-speech/") {
                path += "/v1/text-to-speech/\(voice)"
            }
        case .azureSpeech:
            if !path.contains("/cognitiveservices/") {
                path += "/cognitiveservices/v1"
            }
        case .localPiper:
            if path.isEmpty { path = "/api/tts" }
        case .localKokoro:
            if path.isEmpty { path = "/v1/audio/speech" }
        case .localXTTS:
            if path.isEmpty { path = "/tts_to_audio" }
        default:
            if !path.hasSuffix("/audio/speech") {
                if cfg.appendV1Suffix && !path.hasSuffix("/v1") {
                    path += "/v1/audio/speech"
                } else {
                    path += "/audio/speech"
                }
            }
        }
        components.path = path
        guard let url = components.url else { throw AIGatewayError.transport("URL TTS không hợp lệ.") }
        return url
    }

    nonisolated static func extractResponsesStreamText(from data: Data) throws -> String? {
        guard let raw = String(data: data, encoding: .utf8) else { return nil }
        if raw.contains("data:") {
            var accumulated = ""
            var doneFallback = ""
            var sawEvent = false
            for line in raw.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("data:") else { continue }
                let payloadStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if payloadStr.isEmpty || payloadStr == "[DONE]" { continue }
                guard let payloadData = payloadStr.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else { continue }
                sawEvent = true
                let eventType = (obj["type"] as? String) ?? ""
                if eventType == "response.output_text.delta", let delta = obj["delta"] as? String {
                    accumulated += delta
                } else if eventType == "response.output_text.done", let doneText = obj["text"] as? String, !doneText.isEmpty {
                    doneFallback = doneText
                } else if eventType == "response.completed",
                          let resp = obj["response"] as? [String: Any],
                          let outputs = resp["output"] as? [[String: Any]] {
                    let parts: [String] = outputs.flatMap { item -> [String] in
                        guard let content = item["content"] as? [[String: Any]] else { return [] }
                        return content.compactMap { $0["text"] as? String }
                    }
                    let joined = parts.joined()
                    if !joined.isEmpty { doneFallback = joined }
                } else if eventType == "response.failed" || eventType == "error" {
                    let errObj = ((obj["response"] as? [String: Any])?["error"] as? [String: Any])
                        ?? (obj["error"] as? [String: Any])
                    let msg = (errObj?["message"] as? String)
                        ?? (obj["message"] as? String)
                        ?? (errObj?["code"] as? String)
                        ?? "Phiên phản hồi thất bại."
                    throw AIGatewayError.transport(msg)
                } else if let candidates = (((obj["response"] as? [String: Any])?["candidates"] as? [[String: Any]]) ?? (obj["candidates"] as? [[String: Any]])),
                          let content = candidates.first?["content"] as? [String: Any],
                          let parts = content["parts"] as? [[String: Any]] {
                    for part in parts where (part["thought"] as? Bool) != true {
                        if let t = part["text"] as? String { accumulated += t }
                    }
                }
            }
            if sawEvent {
                let finalText = accumulated.isEmpty ? doneFallback : accumulated
                guard !finalText.isEmpty else {
                    throw AIGatewayError.transport("Máy chủ AI không trả về nội dung văn bản.")
                }
                return finalText
            }
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let outText = obj["output_text"] as? String, !outText.isEmpty { return outText }
            if let outputs = obj["output"] as? [[String: Any]] {
                let texts: [String] = outputs.flatMap { item -> [String] in
                    guard let content = item["content"] as? [[String: Any]] else { return [] }
                    return content.compactMap { $0["text"] as? String }
                }
                if !texts.isEmpty { return texts.joined() }
            }
        }
        return nil
    }

    private func extractText(_ data: Data) throws -> String? {
        if let streamOrResponses = try Self.extractResponsesStreamText(from: data), !streamOrResponses.isEmpty {
            return streamOrResponses
        }
        guard let object = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        if let content = object["choices"]?[0]?["message"]?["content"]?.string { return content }
        if let content = object["content"]?[0]?["text"]?.string { return content }
        if let parts = object["candidates"]?[0]?["content"]?["parts"]?.array {
            let nonThought = parts.filter { $0["thought"]?.bool != true }.compactMap { $0["text"]?.string }.joined()
            if !nonThought.isEmpty { return nonThought }
            if let first = parts.first?["text"]?.string { return first }
        }
        return nil
    }
}

// MARK: - Structured Manga Bubble AI Models

struct MangaBubblePromptInput: Sendable {
    var index: Int
    var text: String
    var shape: MangaBubbleShape
    var isDarkBg: Bool
    var isVertical: Bool
    var relativeScale: Double
    var bgKind: String
    var posBand: String
    var charCount: Int
    var originalFontTag: String
    var maxCharBudget: Int

    init(
        index: Int,
        text: String,
        shape: MangaBubbleShape,
        isDarkBg: Bool,
        isVertical: Bool,
        relativeScale: Double,
        bgKind: String? = nil,
        posBand: String = "mid",
        charCount: Int? = nil,
        originalFontTag: String = "",
        maxCharBudget: Int = 0
    ) {
        self.index = index
        self.text = text
        self.shape = shape
        self.isDarkBg = isDarkBg
        self.isVertical = isVertical
        self.relativeScale = relativeScale
        self.bgKind = bgKind ?? (shape == .floating ? "art" : (isDarkBg ? "dark" : "light"))
        self.posBand = posBand
        self.charCount = charCount ?? text.count
        self.originalFontTag = originalFontTag
        self.maxCharBudget = maxCharBudget
    }
}

struct MangaBubbleStructuredTranslation: Codable, Equatable, Sendable {
    var index: Int
    var translatedText: String
    var role: MangaFontRole
    var fontID: String?
    var emphasis: MangaTextEmphasis
    var alignment: MangaTextAlign
    var outline: MangaOutlineStyle
    var skipOverlay: Bool
}

// MARK: - Non-AI Instant Translation (Section 5.2A)

enum NonAITranslator {
    /// Free, zero-token Google Translate web endpoint with smart multi-segment batching
    /// (packs up to ~1,400 chars per request to avoid 15 serial round-trips & HTTP 429 on manga pages).
    static func translateGoogleWeb(_ segments: [String], targetLang: String = "vi") async throws -> [String] {
        guard !segments.isEmpty else { return [] }
        if segments.count == 1 {
            return [try await translateGoogleSingle(segments[0], targetLang: targetLang)]
        }

        // Pack into compact batches separated by a resilient marker
        let marker = "\n§§§\n"
        var result = Array(repeating: "", count: segments.count)
        var batchIndices: [Int] = []
        var batchTexts: [String] = []
        var batchChars = 0

        func flushBatch() async throws {
            guard !batchIndices.isEmpty else { return }
            let joined = batchTexts.joined(separator: marker)
            let translated = try await translateGoogleSingle(joined, targetLang: targetLang)
            let pieces = translated
                .components(separatedBy: "§§§")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if pieces.count == batchIndices.count {
                for (pos, segIdx) in batchIndices.enumerated() {
                    let p = pieces[pos]
                    result[segIdx] = p.isEmpty ? batchTexts[pos] : p
                }
            } else {
                // Safe single-segment fallback if Google altered any delimiter
                for (pos, segIdx) in batchIndices.enumerated() {
                    result[segIdx] = try await translateGoogleSingle(batchTexts[pos], targetLang: targetLang)
                }
            }
            batchIndices.removeAll(keepingCapacity: true)
            batchTexts.removeAll(keepingCapacity: true)
            batchChars = 0
        }

        for (idx, seg) in segments.enumerated() {
            let trimmed = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                result[idx] = ""
                continue
            }
            if batchChars + trimmed.count + marker.count > 1350 && !batchIndices.isEmpty {
                try await flushBatch()
            }
            batchIndices.append(idx)
            batchTexts.append(trimmed)
            batchChars += trimmed.count + marker.count
        }
        try await flushBatch()
        return result
    }

    private static func translateGoogleSingle(_ text: String, targetLang: String) async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLang),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: trimmed)
        ]
        guard let url = comps.url else { throw AIGatewayError.transport("Không tạo được URL Google Translate.") }
        var req = URLRequest(url: url)
        req.timeoutInterval = 25
        let (data, response) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("Google Translate trả HTTP \(code).")
        }
        let parsed = parseGoogleSingleResponse(data)
        return parsed.isEmpty ? trimmed : parsed
    }

    /// DeepL Free API translation (requires optional free DeepL key).
    static func translateDeepLFree(_ segments: [String], apiKey: String, targetLang: String = "VI") async throws -> [String] {
        guard !segments.isEmpty else { return [] }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            throw AIGatewayError.transport("Chưa nhập DeepL Free API key trong AI Gateway.")
        }
        let endpoint = key.hasSuffix(":fx")
            ? "https://api-free.deepl.com/v2/translate"
            : "https://api.deepl.com/v2/translate"
        guard let url = URL(string: endpoint) else { throw AIGatewayError.transport("URL DeepL không hợp lệ.") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: JSONValue] = [
            "text": .array(segments.map { .string($0) }),
            "target_lang": .string(targetLang)
        ]
        req.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        if code == 401 || code == 403 { throw AIGatewayError.unauthorized(http: code) }
        guard (200..<300).contains(code),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .array(let items) = json["translations"] else {
            throw AIGatewayError.transport("DeepL trả HTTP \(code).")
        }
        return items.map { $0["text"]?.string ?? "" }
    }

    static func parseGoogleSingleResponse(_ data: Data) -> String {
        guard let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .array(let outer) = root,
              let first = outer.first,
              case .array(let sentences) = first else {
            return ""
        }
        return sentences.compactMap { row -> String? in
            if case .array(let cols) = row { return cols.first?.string }
            return nil
        }.joined()
    }
}

// MARK: - Background Batch Translation Scheduler (Section 5.2D)

struct PendingTranslationJob: Codable, Hashable, Sendable {
    var storyID: String
    var chapterID: String
    var originalText: String
    var engineModeRaw: String
}

enum BackgroundTranslateScheduler {
    static let taskIdentifier = "app.meine.translate"
    @MainActor static var resumeHandler: (() async -> Bool)?

    static func registerIfNeeded(handler: @escaping @Sendable (BGProcessingTask) -> Void) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let processing = task as? BGProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handler(processing)
        }
    }

    static func syncPolicy(enabled: Bool) {
        if enabled {
            let request = BGProcessingTaskRequest(identifier: taskIdentifier)
            request.requiresNetworkConnectivity = true
            request.requiresExternalPower = false
            try? BGTaskScheduler.shared.submit(request)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        }
    }
}

// MARK: - Automatic Incremental AI Story Context Memory (Manga + Novels, Toggleable per Reader)

struct ExtractedStoryContextDelta: Codable, Equatable, Sendable {
    struct CharacterEntry: Codable, Equatable, Sendable {
        var orig: String
        var vi: String
        var pronoun: String?
    }

    var genre: String?
    var synopsis: String?
    var pronounRules: String?
    var characters: [CharacterEntry]?

    enum CodingKeys: String, CodingKey {
        case genre
        case synopsis
        case pronounRules = "pronoun_rules"
        case characters
    }
}

actor StoryContextMemoryEngine {
    static let shared = StoryContextMemoryEngine()

    private var scannedSignatureTimestamps: [String: Date] = [:]
    private let minScanCooldown: TimeInterval = 45

    /// Parses compact JSON context delta returned by an AI model (tolerates markdown fences & surrounding prose).
    nonisolated static func parseExtractionJSON(_ raw: String) -> ExtractedStoryContextDelta? {
        let stripped = raw
            .replacingOccurrences(of: "```json", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstBrace = stripped.firstIndex(of: "{"),
              let lastBrace = stripped.lastIndex(of: "}"),
              firstBrace < lastBrace else {
            return nil
        }
        let slice = String(stripped[firstBrace...lastBrace])
        guard let data = slice.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ExtractedStoryContextDelta.self, from: data)
    }

    /// Deterministically merges newly scanned story context into an existing per-series `StoryAIContext`
    /// without clobbering user-authored entries, keeping glossary deduplicated and synopsis bounded.
    nonisolated static func mergeExtractedDelta(
        into base: StoryAIContext,
        delta: ExtractedStoryContextDelta
    ) -> StoryAIContext {
        var out = base

        // 1) Genre (only fill if empty so user-chosen preset stays intact)
        if out.genrePrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let g = delta.genre?.trimmingCharacters(in: .whitespacesAndNewlines),
           !g.isEmpty {
            out.genrePrompt = String(g.prefix(180))
        }

        // 2) Rolling story synopsis (append concise new developments, bounded to 900 chars)
        if let rawSyn = delta.synopsis?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawSyn.count >= 12 {
            let curSyn = out.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines)
            if curSyn.isEmpty {
                out.storySynopsis = String(rawSyn.prefix(900))
            } else if !curSyn.lowercased().contains(rawSyn.prefix(48).lowercased()) {
                let merged = curSyn + " " + rawSyn
                if merged.count <= 900 {
                    out.storySynopsis = merged
                } else {
                    // Preserve opening premise (~260 chars) + latest rolling developments (~620 chars)
                    let head = String(curSyn.prefix(260))
                    let tailBudget = 620
                    let tail = String(merged.suffix(tailBudget))
                    out.storySynopsis = head + " … " + tail
                }
            }
        }

        // 3) Pronoun & relationship rules (deduplicate clauses, bounded to 560 chars)
        if let rawPron = delta.pronounRules?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawPron.count >= 6 {
            let existingLines = out.pronounRules
                .components(separatedBy: CharacterSet(charactersIn: "\n;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            var seen = Set(existingLines.map { $0.lowercased() })
            var combined = existingLines
            let incoming = rawPron
                .components(separatedBy: CharacterSet(charactersIn: "\n;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            for rule in incoming {
                let key = rule.lowercased()
                if seen.insert(key).inserted {
                    combined.append(rule)
                }
            }
            let joined = combined.joined(separator: "; ")
            out.pronounRules = String(joined.prefix(560))
        }

        // 4) Characters, factions, places & terms (case-insensitive dedup; enrich missing pronoun; cap at 120)
        if let chars = delta.characters, !chars.isEmpty {
            var entries = out.allGlossaryEntries
            var indexByOrig: [String: Int] = [:]
            for (idx, e) in entries.enumerated() {
                indexByOrig[e.original.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] = idx
            }
            for item in chars {
                let orig = item.orig.trimmingCharacters(in: .whitespacesAndNewlines)
                let vi = item.vi.trimmingCharacters(in: .whitespacesAndNewlines)
                let pron = (item.pronoun ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !orig.isEmpty, !vi.isEmpty, orig.count <= 48, vi.count <= 48 else { continue }
                let key = orig.lowercased()
                if let existingIdx = indexByOrig[key] {
                    if entries[existingIdx].pronoun.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !pron.isEmpty {
                        entries[existingIdx].pronoun = String(pron.prefix(48))
                    }
                } else if entries.count < 120 {
                    indexByOrig[key] = entries.count
                    entries.append(GlossaryEntry(original: orig, translated: vi, pronoun: String(pron.prefix(48))))
                }
            }
            out.glossaryEntries = entries
            var dict: [String: String] = [:]
            dict.reserveCapacity(entries.count)
            for e in entries {
                dict[e.original] = e.translated
            }
            out.glossary = dict
        }

        return out
    }

    /// Scans newly translated Manga dialogue or Novel chapter excerpts in the background and returns
    /// an enriched `StoryAIContext` to persist for future chapters of the same series.
    func scanAndUpdate(
        storyID: String,
        seriesTitle: String,
        chapterLabel: String?,
        originalExcerpts: [String],
        translatedExcerpts: [String],
        existingContext: StoryAIContext,
        aiConfig: AIGatewayConfig?,
        isManga: Bool
    ) async -> StoryAIContext? {
        guard let cfg = aiConfig, cfg.provider != .localOnDevice else { return nil }
        let cleanOrig = originalExcerpts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        let cleanTrans = translatedExcerpts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        guard !cleanTrans.isEmpty else { return nil }

        // Skip tiny fragments (< 60 translated chars) so a single blank/SFX page never triggers an API call
        let totalChars = cleanTrans.reduce(0) { $0 + $1.count }
        guard totalChars >= 60 else { return nil }

        let sigBase = "\(storyID)|\(chapterLabel ?? "")|\(cleanTrans.prefix(6).joined(separator: "|"))"
        let sig = StableHash.sha256Hex(of: sigBase)
        let now = Date()
        if let last = scannedSignatureTimestamps[sig], now.timeIntervalSince(last) < minScanCooldown {
            return nil
        }
        scannedSignatureTimestamps[sig] = now
        if scannedSignatureTimestamps.count > 160 {
            scannedSignatureTimestamps = scannedSignatureTimestamps.filter { now.timeIntervalSince($0.value) < 1800 }
        }

        let pairedSample: String = {
            if isManga {
                let pairs = zip(cleanOrig.prefix(28), cleanTrans.prefix(28))
                    .map { "\($0.0) => \($0.1)" }
                    .joined(separator: "\n")
                return String(pairs.prefix(2600))
            } else {
                // Take opening + middle + closing excerpts of the chapter so all newly introduced names & plot beats are captured
                let head = cleanTrans.prefix(6).joined(separator: "\n")
                let midIdx = cleanTrans.count / 2
                let mid = cleanTrans.count > 12 ? cleanTrans[midIdx..<min(cleanTrans.count, midIdx + 4)].joined(separator: "\n") : ""
                let tail = cleanTrans.count > 8 ? cleanTrans.suffix(5).joined(separator: "\n") : ""
                let joined = [head, mid, tail].filter { !$0.isEmpty }.joined(separator: "\n---\n")
                let origHead = cleanOrig.prefix(6).joined(separator: "\n")
                return "Bản gốc (trích):\n\(String(origHead.prefix(900)))\n\nBản dịch:\n\(String(joined.prefix(2400)))"
            }
        }()

        let existingSummary = existingContext.storySynopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        let existingNames = existingContext.allGlossaryEntries.prefix(35).map { "\($0.original)=\($0.translated)" }.joined(separator: ", ")
        let existingPronouns = existingContext.pronounRules.trimmingCharacters(in: .whitespacesAndNewlines)

        let system = """
        Bạn là trợ lý ghi nhớ ngữ cảnh truyện xuyên suốt cho biên dịch viên. Nhiệm vụ: đọc đoạn vừa dịch của bộ "\(seriesTitle)" (\(chapterLabel ?? "chương hiện tại")) và trích xuất NHỮNG THÔNG TIN MỚI QUAN TRỌNG để dịch các chương tiếp theo đồng nhất.
        Chỉ trả về JSON hợp lệ duy nhất đúng cấu trúc:
        {"genre":"thể loại ngắn nếu chưa rõ","synopsis":"1-2 câu tóm tắt diễn biến mới nhất","pronoun_rules":"quy tắc xưng hô mới giữa các nhân vật (vd: A gọi B là đàn anh, xưng em)","characters":[{"orig":"tên gốc hoặc thuật ngữ gốc","vi":"tên dịch thống nhất","pronoun":"vai/giới tính/cách xưng hô"}]}
        Quy tắc:
        - CHỈ trích xuất tên riêng nhân vật, địa danh, tổ chức, chiêu thức quan trọng; bỏ qua từ thông thường và tiếng động.
        - Tối đa 8 mục trong "characters" mỗi lần quét. Nếu không có gì mới, để mảng rỗng [] hoặc chuỗi rỗng "".
        - Không thêm giải thích ngoài JSON.
        """
        let user = """
        Ngữ cảnh đã nhớ trước đó:
        - Tóm tắt cũ: \(existingSummary.isEmpty ? "(chưa có)" : String(existingSummary.prefix(420)))
        - Xưng hô cũ: \(existingPronouns.isEmpty ? "(chưa có)" : String(existingPronouns.prefix(240)))
        - Tên đã nhớ: \(existingNames.isEmpty ? "(chưa có)" : existingNames)

        Nội dung mới vừa dịch:
        \(pairedSample)
        """

        guard let raw = try? await AIGatewayClient.shared.completePrompt(
            system: system,
            user: user,
            using: cfg,
            jsonMode: true,
            timeoutSeconds: 25,
            temperature: 0.2
        ),
        let delta = Self.parseExtractionJSON(raw) else {
            return nil
        }

        let updated = Self.mergeExtractedDelta(into: existingContext, delta: delta)
        return updated == existingContext ? nil : updated
    }
}

