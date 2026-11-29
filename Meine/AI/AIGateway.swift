import BackgroundTasks
import Foundation

enum ProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case openAICompatible, gemini, claude, elevenLabs, azureSpeech, localPiper, localKokoro, localXTTS
    var id: String { rawValue }
    var title: String {
        switch self {
        case .openAICompatible: return "OpenAI-Compatible"
        case .gemini: return "Google Gemini"
        case .claude: return "Anthropic Claude"
        case .elevenLabs: return "ElevenLabs TTS"
        case .azureSpeech: return "Azure Speech TTS"
        case .localPiper: return "Piper LAN TTS"
        case .localKokoro: return "Kokoro LAN TTS"
        case .localXTTS: return "XTTS LAN TTS"
        }
    }

    var isLocal: Bool {
        switch self {
        case .localPiper, .localKokoro, .localXTTS: return true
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
        case .claude: return "https://api.anthropic.com"
        case .elevenLabs: return "https://api.elevenlabs.io"
        case .azureSpeech: return "https://eastasia.tts.speech.microsoft.com"
        case .localPiper: return "http://192.168.1.10:5000"
        case .localKokoro: return "http://192.168.1.10:8880"
        case .localXTTS: return "http://192.168.1.10:8020"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAICompatible: return "gpt-4o-mini"
        case .gemini: return "gemini-2.5-flash"
        case .claude: return "claude-sonnet-4-20250514"
        case .elevenLabs: return "eleven_multilingual_v2"
        case .azureSpeech: return "vi-VN-HoaiMyNeural"
        case .localPiper: return "vi_VN-vais1000-medium"
        case .localKokoro: return "kokoro-v1"
        case .localXTTS: return "xtts_v2"
        }
    }
}

enum AIGatewayError: Error, Equatable {
    case rateLimited(http: Int)
    case unauthorized(http: Int)
    case localhostUnreachable(url: URL)
    case transport(String)

    var hudText: String {
        switch self {
        case .rateLimited(let code):
            return "Hết hạn ngạch API (HTTP \(code)). Đã dừng ngay — hãy đổi provider thủ công hoặc kiểm tra hạn mức."
        case .unauthorized(let code):
            return "API key không hợp lệ hoặc hết quyền truy cập (HTTP \(code))."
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
        customUserAgent: String? = nil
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
    }

    private enum CodingKeys: String, CodingKey {
        case provider, baseURL, model, apiKey, deepLApiKey, ttsVoiceID
        case useBearerAuth, appendV1Suffix, azureHeaderMode, customUserAgent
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
    }

    static let empty = AIGatewayConfig(
        provider: .openAICompatible,
        baseURL: "https://api.openai.com",
        model: "gpt-4o-mini",
        apiKey: ""
    )
}

enum AIRequestBuilder {
    static func systemPrompt(for context: StoryAIContext) -> String {
        let glossaryRows = context.allGlossaryEntries.map { entry -> String in
            if entry.pronoun.isEmpty {
                return "\(entry.original) -> \(entry.translated)"
            }
            return "\(entry.original) -> \(entry.translated) (xưng hô: \(entry.pronoun))"
        }.joined(separator: "; ")

        let negative = context.negative.filter { !$0.isEmpty }.joined(separator: "; ")

        var sections: [String] = [
            "Bạn là dịch giả văn học chuyên nghiệp. Dịch từng đoạn đánh số [i] sang tiếng Việt mượt mà, giữ đúng số lượng và thứ tự thẻ [i], không thêm giải thích thừa."
        ]
        if !context.genrePrompt.isEmpty {
            sections.append("Thể loại & văn phong: \(context.genrePrompt)")
        }
        if !context.customPrompt.isEmpty {
            sections.append("Chỉ thị riêng của người đọc: \(context.customPrompt)")
        }
        if !glossaryRows.isEmpty {
            sections.append("Lớp 1 — Bảng xưng hô & danh từ riêng bắt buộc: \(glossaryRows)")
        }
        if !negative.isEmpty {
            sections.append("Lớp 4 — Lệnh cấm tuyệt đối (KHÔNG được lặp lại các lỗi sau): \(negative)")
        }
        return sections.joined(separator: "\n")
    }

    static func userPayload(segments: [String]) -> String {
        segments.enumerated().map { "[\($0.offset)] \($0.element)" }.joined(separator: "\n")
    }

    static func translateBody(segments: [String], context: StoryAIContext, model: String) -> [String: JSONValue] {
        let system = systemPrompt(for: context)
        let joined = userPayload(segments: segments)
        return [
            "model": .string(model),
            "temperature": .number(0.35),
            "messages": .array([
                .object(["role": .string("system"), "content": .string(system)]),
                .object(["role": .string("user"), "content": .string(joined)])
            ])
        ]
    }

    static func geminiBody(segments: [String], context: StoryAIContext) -> [String: JSONValue] {
        let system = systemPrompt(for: context)
        let joined = userPayload(segments: segments)
        return [
            "systemInstruction": .object([
                "parts": .array([.object(["text": .string(system)])])
            ]),
            "contents": .array([
                .object([
                    "role": .string("user"),
                    "parts": .array([.object(["text": .string(joined)])])
                ])
            ]),
            "generationConfig": .object([
                "temperature": .number(0.35)
            ])
        ]
    }

    static func claudeBody(segments: [String], context: StoryAIContext, model: String) -> [String: JSONValue] {
        let system = systemPrompt(for: context)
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
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard expected > 0 else { return [] }
        if expected == 1 {
            return [stripIndexPrefix(trimmed)]
        }

        // First try matching explicit [i] anchors so multi-line translated paragraphs stay intact
        let anchorPattern = #"(?m)^\[(\d+)\]\s*"#
        if let regex = try? NSRegularExpression(pattern: anchorPattern) {
            let ns = trimmed as NSString
            let matches = regex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            if matches.count == expected {
                var parsed: [String] = []
                parsed.reserveCapacity(expected)
                for (i, match) in matches.enumerated() {
                    let start = match.range.location + match.range.length
                    let end = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
                    let chunk = ns.substring(with: NSRange(location: start, length: max(0, end - start)))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    parsed.append(chunk)
                }
                return parsed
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

    var config = AIGatewayConfig.empty
    func setConfig(_ value: AIGatewayConfig) { config = value }
    func setTransport(_ handler: @escaping @Sendable (URLRequest) async throws -> (Int, Data)) {
        transport = handler
    }

    var transport: (@Sendable (URLRequest) async throws -> (Int, Data)) = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (code, data)
    }

    private var hostsCalled: [String] = []
    func hostsTouched() -> [String] { hostsCalled }
    func resetTrace() { hostsCalled = [] }

    func translate(segments: [String], context: StoryAIContext, using overrideConfig: AIGatewayConfig? = nil) async throws -> [String] {
        if segments.isEmpty { return [] }
        let cfg = overrideConfig ?? config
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
        case .gemini:
            if cfg.useBearerAuth, !cfg.apiKey.isEmpty {
                request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
            }
            payload = AIRequestBuilder.geminiBody(segments: segments, context: context)
        case .claude:
            if !cfg.apiKey.isEmpty {
                if cfg.useBearerAuth {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                } else {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "x-api-key")
                }
            }
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            payload = AIRequestBuilder.claudeBody(segments: segments, context: context, model: cfg.model)
        default:
            if !cfg.apiKey.isEmpty {
                if cfg.azureHeaderMode {
                    request.setValue(cfg.apiKey, forHTTPHeaderField: "api-key")
                } else {
                    request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
                }
            }
            payload = AIRequestBuilder.translateBody(segments: segments, context: context, model: cfg.model)
        }

        request.httpBody = try JSONEncoder().encode(payload)
        let (_, data) = try await perform(request: request, url: url, config: cfg)
        let text = extractText(data) ?? String(data: data, encoding: .utf8) ?? ""
        return AIRequestBuilder.splitTranslated(text, expected: segments.count)
    }

    /// Synthesizes speech via OpenAI-compatible `/v1/audio/speech`, ElevenLabs, Azure Speech, or LAN Localhost TTS (Piper/Kokoro/XTTS).
    func synthesizeSpeech(text: String, speed: Double = 1.0, pitch: Double = 1.0, using overrideConfig: AIGatewayConfig? = nil) async throws -> Data {
        let cfg = overrideConfig ?? config
        let url = try speechEndpoint(for: cfg)
        hostsCalled.append(url.host ?? url.absoluteString)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        if let ua = cfg.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            request.setValue(ua, forHTTPHeaderField: "User-Agent")
        }

        switch cfg.provider {
        case .elevenLabs:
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
            request.setValue("application/ssml+xml", forHTTPHeaderField: "Content-Type")
            request.setValue("audio-24khz-96kbitrate-mono-mp3", forHTTPHeaderField: "X-Microsoft-OutputFormat")
            if !cfg.apiKey.isEmpty {
                request.setValue(cfg.apiKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
            }
            let voice = cfg.model.isEmpty ? "vi-VN-HoaiMyNeural" : cfg.model
            let ratePct = Int((speed - 1.0) * 100)
            let pitchPct = Int((pitch - 1.0) * 50)
            let escaped = text
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let ssml = """
            <speak version='1.0' xml:lang='vi-VN'><voice name='\(voice)'><prosody rate='\(ratePct >= 0 ? "+\(ratePct)" : "\(ratePct)")%' pitch='\(pitchPct >= 0 ? "+\(pitchPct)" : "\(pitchPct)")%'>\(escaped)</prosody></voice></speak>
            """
            request.httpBody = Data(ssml.utf8)

        case .localPiper, .localKokoro, .localXTTS:
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: JSONValue] = [
                "text": .string(text),
                "input": .string(text),
                "voice": .string(cfg.ttsVoiceID.isEmpty ? cfg.model : cfg.ttsVoiceID),
                "speed": .number(speed)
            ]
            request.httpBody = try JSONEncoder().encode(body)

        default:
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !cfg.apiKey.isEmpty {
                request.setValue("Bearer \(cfg.apiKey)", forHTTPHeaderField: "Authorization")
            }
            let body: [String: JSONValue] = [
                "model": .string(cfg.model.isEmpty ? "tts-1" : cfg.model),
                "voice": .string(cfg.ttsVoiceID.isEmpty ? "alloy" : cfg.ttsVoiceID),
                "input": .string(text),
                "speed": .number(min(max(speed, 0.25), 4.0))
            ]
            request.httpBody = try JSONEncoder().encode(body)
        }

        let (_, data) = try await perform(request: request, url: url, config: cfg)
        return data
    }

    func testConnection(using overrideConfig: AIGatewayConfig? = nil) async throws -> String {
        let cfg = overrideConfig ?? config
        if cfg.provider.isTTSOnly {
            let audio = try await synthesizeSpeech(text: "Xin chào Meine.", speed: 1.0, pitch: 1.0, using: cfg)
            return "Kết nối TTS thành công (\(audio.count) bytes)."
        }
        let result = try await translate(segments: ["Hello"], context: .empty(storyID: "ping"), using: cfg)
        let sample = result.first ?? "OK"
        return "Kết nối thành công: \(sample)"
    }

    private func perform(request: URLRequest, url: URL, config cfg: AIGatewayConfig) async throws -> (Int, Data) {
        let code: Int
        let data: Data
        do {
            (code, data) = try await transport(request)
        } catch {
            if cfg.provider.isLocal || isLocalHost(url) {
                throw AIGatewayError.localhostUnreachable(url: url)
            }
            throw AIGatewayError.transport("Không gửi được yêu cầu tới \(url.host ?? "máy chủ").")
        }
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        if code == 401 || code == 403 { throw AIGatewayError.unauthorized(http: code) }
        if !(200..<300).contains(code) {
            throw AIGatewayError.transport("Máy chủ trả HTTP \(code).")
        }
        return (code, data)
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
        case .gemini:
            let model = cfg.model.isEmpty ? ProviderKind.gemini.defaultModel : cfg.model
            if !path.contains(":generateContent") {
                path += "/v1beta/models/\(model):generateContent"
            }
            if !cfg.useBearerAuth, !cfg.apiKey.isEmpty {
                var items = components.queryItems ?? []
                if !items.contains(where: { $0.name == "key" }) {
                    items.append(URLQueryItem(name: "key", value: cfg.apiKey))
                }
                components.queryItems = items
            }
        case .claude:
            if !path.hasSuffix("/v1/messages") {
                path += "/v1/messages"
            }
        default:
            if !path.hasSuffix("/chat/completions") {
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
            if !path.hasSuffix("/v1/audio/speech") {
                path += "/v1/audio/speech"
            }
        }
        components.path = path
        guard let url = components.url else { throw AIGatewayError.transport("URL TTS không hợp lệ.") }
        return url
    }

    private func extractText(_ data: Data) -> String? {
        guard let object = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        if let content = object["choices"]?[0]?["message"]?["content"]?.string { return content }
        if let content = object["content"]?[0]?["text"]?.string { return content }
        if let content = object["candidates"]?[0]?["content"]?["parts"]?[0]?["text"]?.string { return content }
        return nil
    }
}

// MARK: - Non-AI Instant Translation (Section 5.2A)

enum NonAITranslator {
    /// Free, zero-token Google Translate web endpoint.
    static func translateGoogleWeb(_ segments: [String], targetLang: String = "vi") async throws -> [String] {
        guard !segments.isEmpty else { return [] }
        var out: [String] = []
        out.reserveCapacity(segments.count)
        for segment in segments {
            let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                out.append("")
                continue
            }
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
            let (data, response) = try await URLSession.shared.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
            guard (200..<300).contains(code) else {
                throw AIGatewayError.transport("Google Translate trả HTTP \(code).")
            }
            let parsed = parseGoogleSingleResponse(data)
            out.append(parsed.isEmpty ? trimmed : parsed)
        }
        return out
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
        let (data, response) = try await URLSession.shared.data(for: req)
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

private extension JSONValue {
    subscript(index: Int) -> JSONValue? {
        if case .array(let values) = self, values.indices.contains(index) { return values[index] }
        return nil
    }
}
