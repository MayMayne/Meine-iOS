import AuthenticationServices
import CryptoKit
import Foundation
import SafariServices
import Security
import SwiftUI
import UIKit

// MARK: - Provider Vendor & Auth Modes (Open Minis-Inspired Manage Providers)

enum AIAuthMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case apiKey
    case oauthPKCE
    case oauthDeviceCode
    case manualBearer
    case keyless

    var id: String { rawValue }

    var badge: String {
        switch self {
        case .apiKey: return "API Key"
        case .oauthPKCE: return "OAuth"
        case .oauthDeviceCode: return "Device OAuth"
        case .manualBearer: return "Bearer Token"
        case .keyless: return "Không cần Key"
        }
    }

    var symbol: String {
        switch self {
        case .apiKey: return "key.fill"
        case .oauthPKCE: return "person.badge.key.fill"
        case .oauthDeviceCode: return "qrcode"
        case .manualBearer: return "lock.shield"
        case .keyless: return "network"
        }
    }
}

struct OAuthEndpointPreset: Sendable, Hashable {
    var authorizeURL: String
    var tokenURL: String
    var deviceAuthURL: String?
    var defaultClientID: String
    var defaultScope: String
    var isOpenRouterCodeExchange: Bool
}

enum AIProviderVendor: String, Codable, CaseIterable, Identifiable, Sendable {
    case openAI
    case anthropic
    case gemini
    case openRouter
    case xyris
    case deepSeek
    case groq
    case xAI
    case kimiCode
    case githubCopilot
    case ollamaLocal
    case customOpenAI
    case elevenLabs
    case azureSpeech
    case localTTS

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic (Claude)"
        case .gemini: return "Google Gemini"
        case .openRouter: return "OpenRouter"
        case .xyris: return "Xyris AI"
        case .deepSeek: return "DeepSeek"
        case .groq: return "Groq"
        case .xAI: return "xAI (Grok)"
        case .kimiCode: return "Kimi Code"
        case .githubCopilot: return "GitHub Copilot"
        case .ollamaLocal: return "Ollama / LM Studio (LAN)"
        case .customOpenAI: return "OpenAI-Compatible Tùy chỉnh"
        case .elevenLabs: return "ElevenLabs TTS"
        case .azureSpeech: return "Azure Speech TTS"
        case .localTTS: return "Local LAN TTS (Piper/Kokoro)"
        }
    }

    var subtitle: String {
        switch self {
        case .openAI: return "GPT / o-series · Hỗ trợ API Key, OAuth hoặc Azure"
        case .anthropic: return "Claude Sonnet / Opus · API Key hoặc OAuth Bearer"
        case .gemini: return "Gemini 2.5 / AI Studio · API Key hoặc Google OAuth"
        case .openRouter: return "Đăng nhập OAuth 1 chạm hoặc API Key cho hàng trăm model"
        case .xyris: return "Một API Key cho nhiều model (VND/USD, chuẩn OpenAI)"
        case .deepSeek: return "DeepSeek Chat / Reasoner tối ưu chi phí dịch truyện"
        case .groq: return "Suy luận siêu tốc Llama / Qwen / DeepSeek"
        case .xAI: return "Grok models · API Key hoặc OAuth Bearer"
        case .kimiCode: return "Đăng nhập RFC 8628 Device OAuth hoặc API Key"
        case .githubCopilot: return "Đăng nhập GitHub Device Code (không chính thức)"
        case .ollamaLocal: return "Chạy cục bộ trong mạng LAN, không cần API Key"
        case .customOpenAI: return "Bất kỳ proxy, relay hoặc dịch vụ chuẩn OpenAI nào"
        case .elevenLabs: return "Tổng hợp giọng đọc tự nhiên đa ngôn ngữ"
        case .azureSpeech: return "Giọng đọc tiếng Việt Hoài My / Nam Minh"
        case .localTTS: return "Piper / Kokoro / XTTS trên máy tính mạng LAN"
        }
    }

    var symbol: String {
        switch self {
        case .openAI: return "sparkles"
        case .anthropic: return "brain.head.profile"
        case .gemini: return "wand.and.stars"
        case .openRouter: return "arrow.triangle.branch"
        case .xyris: return "bolt.shield"
        case .deepSeek: return "magnifyingglass.circle"
        case .groq: return "hare"
        case .xAI: return "xmark.seal"
        case .kimiCode: return "moon.stars"
        case .githubCopilot: return "chevron.left.forwardslash.chevron.right"
        case .ollamaLocal: return "desktopcomputer"
        case .customOpenAI: return "slider.horizontal.3"
        case .elevenLabs, .azureSpeech, .localTTS: return "waveform.circle"
        }
    }

    var accentHex: String {
        switch self {
        case .openAI: return "#10A37F"
        case .anthropic: return "#C96A42"
        case .gemini: return "#4285F4"
        case .openRouter: return "#6366F1"
        case .xyris: return "#7C6CFF"
        case .deepSeek: return "#2563EB"
        case .groq: return "#F55036"
        case .xAI: return "#1E1E1E"
        case .kimiCode: return "#0EA5E9"
        case .githubCopilot: return "#24292F"
        case .ollamaLocal: return "#177A94"
        case .customOpenAI: return "#219EBC"
        case .elevenLabs, .azureSpeech, .localTTS: return "#9333EA"
        }
    }

    var gatewayKind: ProviderKind {
        switch self {
        case .gemini: return .gemini
        case .anthropic: return .claude
        case .elevenLabs: return .elevenLabs
        case .azureSpeech: return .azureSpeech
        case .localTTS: return .localKokoro
        default: return .openAICompatible
        }
    }

    var isTTSOnly: Bool { gatewayKind.isTTSOnly }

    var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com"
        case .anthropic: return "https://api.anthropic.com"
        case .gemini: return "https://generativelanguage.googleapis.com"
        case .openRouter: return "https://openrouter.ai/api"
        case .xyris: return "https://api.xyris.space"
        case .deepSeek: return "https://api.deepseek.com"
        case .groq: return "https://api.groq.com/openai"
        case .xAI: return "https://api.x.ai"
        case .kimiCode: return "https://api.moonshot.cn"
        case .githubCopilot: return "https://api.githubcopilot.com"
        case .ollamaLocal: return "http://192.168.1.10:11434"
        case .customOpenAI: return "https://api.openai.com"
        case .elevenLabs: return "https://api.elevenlabs.io"
        case .azureSpeech: return "https://eastasia.tts.speech.microsoft.com"
        case .localTTS: return "http://192.168.1.10:8880"
        }
    }

    var defaultModel: String {
        builtInModels.first ?? "gpt-4o-mini"
    }

    var builtInModels: [String] {
        switch self {
        case .openAI: return ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4.1", "o4-mini"]
        case .anthropic: return ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
        case .gemini: return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case .openRouter: return ["openrouter/auto", "google/gemini-2.5-flash", "anthropic/claude-sonnet-4", "deepseek/deepseek-chat-v3-0324"]
        case .xyris: return ["xyris/auto", "xyris/deepseek-v4.1-flash", "xyris/gemini-3.8-flash", "xyris/claude-sonnet-5.5"]
        case .deepSeek: return ["deepseek-chat", "deepseek-reasoner"]
        case .groq: return ["llama-3.3-70b-versatile", "qwen-qwq-32b", "deepseek-r1-distill-llama-70b"]
        case .xAI: return ["grok-3-mini", "grok-3"]
        case .kimiCode: return ["moonshot-v1-8k", "kimi-k2-0711-preview"]
        case .githubCopilot: return ["gpt-4o", "claude-3.5-sonnet", "o3-mini"]
        case .ollamaLocal: return ["qwen2.5:14b", "gemma3:12b", "llama3.2:latest"]
        case .customOpenAI: return ["gpt-4o-mini"]
        case .elevenLabs: return ["eleven_multilingual_v2", "eleven_flash_v2_5"]
        case .azureSpeech: return ["vi-VN-HoaiMyNeural", "vi-VN-NamMinhNeural"]
        case .localTTS: return ["kokoro-v1", "vi_VN-vais1000-medium"]
        }
    }

    var supportedAuthModes: [AIAuthMode] {
        switch self {
        case .openRouter:
            return [.oauthPKCE, .apiKey, .manualBearer]
        case .kimiCode, .githubCopilot:
            return [.oauthDeviceCode, .apiKey, .manualBearer]
        case .openAI, .anthropic, .gemini, .xAI:
            return [.apiKey, .oauthPKCE, .manualBearer]
        case .ollamaLocal, .localTTS:
            return [.keyless, .apiKey]
        case .customOpenAI:
            return [.apiKey, .oauthPKCE, .oauthDeviceCode, .manualBearer, .keyless]
        case .xyris, .deepSeek, .groq, .elevenLabs, .azureSpeech:
            return [.apiKey, .manualBearer]
        }
    }

    var defaultAuthMode: AIAuthMode {
        supportedAuthModes.first ?? .apiKey
    }

    var defaultAppendV1Suffix: Bool {
        switch self {
        case .githubCopilot: return false
        default: return true
        }
    }

    var oauthPreset: OAuthEndpointPreset? {
        switch self {
        case .openRouter:
            return OAuthEndpointPreset(
                authorizeURL: "https://openrouter.ai/auth",
                tokenURL: "https://openrouter.ai/api/v1/auth/keys",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "",
                isOpenRouterCodeExchange: true
            )
        case .githubCopilot:
            return OAuthEndpointPreset(
                authorizeURL: "https://github.com/login/oauth/authorize",
                tokenURL: "https://github.com/login/oauth/access_token",
                deviceAuthURL: "https://github.com/login/device/code",
                defaultClientID: "Iv1.b507a08c87ecfe98",
                defaultScope: "read:user",
                isOpenRouterCodeExchange: false
            )
        case .kimiCode:
            return OAuthEndpointPreset(
                authorizeURL: "https://auth.kimi.com/oauth/authorize",
                tokenURL: "https://auth.kimi.com/api/oauth/token",
                deviceAuthURL: "https://auth.kimi.com/api/oauth/device_authorization",
                defaultClientID: "",
                defaultScope: "openid profile",
                isOpenRouterCodeExchange: false
            )
        case .gemini:
            return OAuthEndpointPreset(
                authorizeURL: "https://accounts.google.com/o/oauth2/v2/auth",
                tokenURL: "https://oauth2.googleapis.com/token",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "https://www.googleapis.com/auth/generative-language",
                isOpenRouterCodeExchange: false
            )
        default:
            return OAuthEndpointPreset(
                authorizeURL: "",
                tokenURL: "",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "openid profile",
                isOpenRouterCodeExchange: false
            )
        }
    }

    /// Direct web portal URL so users can jump straight into account login / API key creation inside in-app Safari.
    var webLoginPortalURL: URL? {
        let raw: String?
        switch self {
        case .openAI: raw = "https://platform.openai.com/api-keys"
        case .anthropic: raw = "https://console.anthropic.com/settings/keys"
        case .gemini: raw = "https://aistudio.google.com/apikey"
        case .openRouter: raw = "https://openrouter.ai/keys"
        case .xyris: raw = "https://xyris.space"
        case .deepSeek: raw = "https://platform.deepseek.com/api_keys"
        case .groq: raw = "https://console.groq.com/keys"
        case .xAI: raw = "https://console.x.ai"
        case .kimiCode: raw = "https://platform.moonshot.cn/console/api-keys"
        case .githubCopilot: raw = "https://github.com/login/device"
        case .elevenLabs: raw = "https://elevenlabs.io/app/settings/api-keys"
        case .azureSpeech: raw = "https://portal.azure.com"
        case .ollamaLocal, .customOpenAI, .localTTS: raw = nil
        }
        return raw.flatMap(URL.init(string:))
    }

    var webLoginButtonTitle: String {
        switch self {
        case .gemini: return "Mở Google AI Studio (Đăng nhập lấy Key miễn phí)"
        case .openRouter: return "Mở trang web OpenRouter"
        case .openAI: return "Mở OpenAI Platform đăng nhập lấy Key"
        case .anthropic: return "Mở Anthropic Console đăng nhập lấy Key"
        default: return "Mở trang web \(displayName) đăng nhập"
        }
    }

    /// Transparent explanation of real-world OAuth support for each vendor (no misleading claims).
    var oauthHonestNote: String? {
        switch self {
        case .openRouter:
            return "Hỗ trợ đăng nhập Web OAuth 1 chạm chính thức — không cần Client ID, dùng được ngay Gemini 2.5, Claude, GPT & DeepSeek."
        case .gemini:
            return "Google Gemini API có hỗ trợ OAuth 2.0 Bearer (scope generative-language), NHƯNG Google bắt buộc bạn tự tạo iOS OAuth Client ID (*.apps.googleusercontent.com) trên Google Cloud Console (tài khoản gemini.google.com thường không cấp OAuth cho app ngoài). Meine tự đổi Redirect URI sang chuẩn com.googleusercontent.apps.<ID>:/oauth2redirect. Muốn nhanh & miễn phí trong 10 giây, hãy chọn chế độ API Key và bấm mở Google AI Studio."
        case .githubCopilot:
            return "Sẽ tự chép mã thiết bị và tự động mở trang đăng nhập GitHub trên trình duyệt ngay khi nhấn."
        case .kimiCode:
            return "Sẽ tự chép mã thiết bị và tự động mở trang xác thực Kimi trên trình duyệt ngay khi nhấn."
        case .openAI, .anthropic, .xAI:
            return "\(displayName) không cung cấp Web OAuth công khai cho tài khoản gói web (ChatGPT Plus / Claude Pro) trên ứng dụng bên thứ 3. Chỉ dùng OAuth nếu bạn có OAuth Client riêng hoặc proxy nội bộ; cách chuẩn là dùng API Key."
        default:
            return nil
        }
    }
}

struct AIProviderInstance: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var label: String
    var vendor: AIProviderVendor
    var authMode: AIAuthMode
    var isEnabled: Bool
    var baseURL: String
    var appendV1Suffix: Bool
    var selectedModel: String
    var discoveredModels: [String]
    var customModels: [String]
    var azureHeaderMode: Bool
    var customUserAgent: String?
    var ttsVoiceID: String
    var oauthAuthorizeURL: String
    var oauthTokenURL: String
    var oauthDeviceURL: String
    var oauthClientID: String
    var oauthScope: String
    var accountLabel: String?
    var tokenExpiresAt: Date?
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        label: String? = nil,
        vendor: AIProviderVendor,
        authMode: AIAuthMode? = nil,
        isEnabled: Bool = true,
        baseURL: String? = nil,
        appendV1Suffix: Bool? = nil,
        selectedModel: String? = nil,
        discoveredModels: [String] = [],
        customModels: [String] = [],
        azureHeaderMode: Bool = false,
        customUserAgent: String? = nil,
        ttsVoiceID: String = "alloy",
        oauthAuthorizeURL: String? = nil,
        oauthTokenURL: String? = nil,
        oauthDeviceURL: String? = nil,
        oauthClientID: String? = nil,
        oauthScope: String? = nil,
        accountLabel: String? = nil,
        tokenExpiresAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        let preset = vendor.oauthPreset
        self.id = id
        self.label = label ?? vendor.displayName
        self.vendor = vendor
        self.authMode = authMode ?? vendor.defaultAuthMode
        self.isEnabled = isEnabled
        self.baseURL = baseURL ?? vendor.defaultBaseURL
        self.appendV1Suffix = appendV1Suffix ?? vendor.defaultAppendV1Suffix
        self.selectedModel = selectedModel ?? vendor.defaultModel
        self.discoveredModels = discoveredModels
        self.customModels = customModels
        self.azureHeaderMode = azureHeaderMode
        self.customUserAgent = customUserAgent
        self.ttsVoiceID = ttsVoiceID
        self.oauthAuthorizeURL = oauthAuthorizeURL ?? preset?.authorizeURL ?? ""
        self.oauthTokenURL = oauthTokenURL ?? preset?.tokenURL ?? ""
        self.oauthDeviceURL = oauthDeviceURL ?? preset?.deviceAuthURL ?? ""
        self.oauthClientID = oauthClientID ?? preset?.defaultClientID ?? ""
        self.oauthScope = oauthScope ?? preset?.defaultScope ?? ""
        self.accountLabel = accountLabel
        self.tokenExpiresAt = tokenExpiresAt
        self.createdAt = createdAt
    }

    var allModels: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for m in ([selectedModel] + customModels + discoveredModels + vendor.builtInModels) where !m.isEmpty {
            if seen.insert(m).inserted { out.append(m) }
        }
        return out
    }

    var canAutoLaunchWebOAuth: Bool {
        let client = oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        switch authMode {
        case .oauthPKCE:
            return vendor == .openRouter || (!oauthAuthorizeURL.isEmpty && !client.isEmpty)
        case .oauthDeviceCode:
            return !oauthDeviceURL.isEmpty && !client.isEmpty
        default:
            return false
        }
    }
}

struct AIProviderSecret: Codable, Equatable, Sendable {
    var apiKey: String
    var accessToken: String
    var refreshToken: String

    init(apiKey: String = "", accessToken: String = "", refreshToken: String = "") {
        self.apiKey = apiKey
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }

    func effectiveCredential(for authMode: AIAuthMode) -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        switch authMode {
        case .apiKey:
            return key
        case .manualBearer, .oauthDeviceCode:
            return token
        case .oauthPKCE:
            return !token.isEmpty ? token : key
        case .keyless:
            return ""
        }
    }

    var effectiveCredential: String {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty { return token }
        return apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func maskedPreview(for authMode: AIAuthMode) -> String {
        let raw = effectiveCredential(for: authMode)
        guard !raw.isEmpty else { return "Chưa cấu hình" }
        if raw.count <= 10 { return "••••••••" }
        return "\(raw.prefix(4))••••••\(raw.suffix(4))"
    }
}

enum AIProviderSecretVault {
    private static func account(for instanceID: String) -> String {
        "ai.provider.secret.\(instanceID)"
    }

    static func load(instanceID: String) -> AIProviderSecret {
        guard let data = KeychainStore.get(account: account(for: instanceID)),
              let secret = try? JSONDecoder().decode(AIProviderSecret.self, from: data) else {
            return AIProviderSecret()
        }
        return secret
    }

    static func save(_ secret: AIProviderSecret, instanceID: String) {
        if let data = try? JSONEncoder().encode(secret) {
            KeychainStore.set(data, account: account(for: instanceID))
        }
    }

    static func delete(instanceID: String) {
        KeychainStore.remove(account: account(for: instanceID))
    }
}

// MARK: - RFC 7636 PKCE & RFC 8628 Device Authorization Flow

enum PKCEHelper {
    static func generatePair() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = base64URL(Data(bytes))
        let challenge = s256Challenge(for: verifier)
        return (verifier, challenge)
    }

    static func s256Challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum AIDeviceFlowClient {
    struct DeviceAuthorization: Equatable, Sendable {
        var deviceCode: String
        var userCode: String
        var verificationURI: String
        var verificationURIComplete: String?
        var expiresIn: TimeInterval
        var interval: TimeInterval

        var openURL: String { verificationURIComplete ?? verificationURI }
    }

    enum PollOutcome: Equatable, Sendable {
        case success(accessToken: String, refreshToken: String?, expiresIn: TimeInterval?)
        case pending
        case slowDown
        case denied(String)
        case expired(String)
        case fatal(String)
    }

    static func parseDeviceAuthorization(_ data: Data) throws -> DeviceAuthorization {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceCode = obj["device_code"] as? String,
              let userCode = obj["user_code"] as? String,
              let uri = (obj["verification_uri"] as? String) ?? (obj["verification_url"] as? String) else {
            throw AIGatewayError.transport("Phản hồi Device OAuth thiếu trường bắt buộc (device_code / user_code / verification_uri).")
        }
        let complete = (obj["verification_uri_complete"] as? String) ?? (obj["verification_url_complete"] as? String)
        let expiresIn = (obj["expires_in"] as? Double) ?? Double(obj["expires_in"] as? Int ?? 900)
        let interval = (obj["interval"] as? Double) ?? Double(obj["interval"] as? Int ?? 5)
        return DeviceAuthorization(
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURI: uri,
            verificationURIComplete: complete,
            expiresIn: expiresIn,
            interval: max(2, interval)
        )
    }

    static func classifyPoll(data: Data, httpStatus: Int) -> PollOutcome {
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        if (200..<300).contains(httpStatus), let token = obj["access_token"] as? String, !token.isEmpty {
            let refresh = obj["refresh_token"] as? String
            let expires = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
            return .success(accessToken: token, refreshToken: refresh, expiresIn: expires)
        }
        let err = (obj["error"] as? String)?.lowercased() ?? ""
        let desc = (obj["error_description"] as? String) ?? err
        switch err {
        case "authorization_pending": return .pending
        case "slow_down": return .slowDown
        case "access_denied": return .denied(desc.isEmpty ? "Người dùng từ chối cấp quyền." : desc)
        case "expired_token": return .expired(desc.isEmpty ? "Mã thiết bị đã hết hạn." : desc)
        default:
            return .fatal(desc.isEmpty ? "Máy chủ OAuth trả HTTP \(httpStatus)." : desc)
        }
    }

    static func requestCode(deviceURL: String, clientID: String, scope: String) async throws -> DeviceAuthorization {
        guard let url = URL(string: deviceURL.trimmingCharacters(in: .whitespacesAndNewlines)), !clientID.isEmpty else {
            throw AIGatewayError.transport("Thiếu Device Authorization URL hoặc Client ID.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "scope", value: scope)
        ]
        req.httpBody = Data((comps.percentEncodedQuery ?? "").utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("Yêu cầu Device Code thất bại (HTTP \(code)).")
        }
        return try parseDeviceAuthorization(data)
    }

    static func pollOnce(tokenURL: String, clientID: String, deviceCode: String) async throws -> PollOutcome {
        guard let url = URL(string: tokenURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AIGatewayError.transport("Token URL không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        var comps = URLComponents()
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "device_code", value: deviceCode),
            URLQueryItem(name: "grant_type", value: "urn:ietf:params:oauth:grant-type:device_code")
        ]
        req.httpBody = Data((comps.percentEncodedQuery ?? "").utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return classifyPoll(data: data, httpStatus: status)
    }
}

// MARK: - ASWebAuthenticationSession OAuth 2.0 PKCE Controller

@MainActor
final class AIProviderOAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AIProviderOAuthSession()
    nonisolated static let callbackScheme = "meine"
    nonisolated static let callbackURL = "meine://oauth/callback"

    private var activeSession: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWin = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWin
        }
        if let anyWin = scenes.flatMap(\.windows).first {
            return anyWin
        }
        if let scene = scenes.first {
            return ASPresentationAnchor(windowScene: scene)
        }
        return ASPresentationAnchor()
    }

    struct ResolvedOAuthRedirect: Equatable, Sendable {
        var callbackScheme: String
        var redirectURI: String
        var isGoogle: Bool
    }

    /// Computes the exact OAuth callback scheme & redirect URI.
    /// Google OAuth for iOS strictly rejects custom `meine://` redirects and requires reversed client IDs
    /// (`com.googleusercontent.apps.<CLIENT_ID_PREFIX>:/oauth2redirect`).
    nonisolated static func resolvedRedirect(authURL: String, clientID: String) -> ResolvedOAuthRedirect {
        let cleanAuth = authURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanClient = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let googleSuffix = ".apps.googleusercontent.com"
        if cleanAuth.contains("accounts.google.com"), cleanClient.lowercased().hasSuffix(googleSuffix) {
            let prefix = String(cleanClient.dropLast(googleSuffix.count))
            if !prefix.isEmpty {
                let reversedScheme = "com.googleusercontent.apps.\(prefix)"
                return ResolvedOAuthRedirect(
                    callbackScheme: reversedScheme,
                    redirectURI: "\(reversedScheme):/oauth2redirect",
                    isGoogle: true
                )
            }
        }
        return ResolvedOAuthRedirect(
            callbackScheme: callbackScheme,
            redirectURI: callbackURL,
            isGoogle: cleanAuth.contains("accounts.google.com")
        )
    }

    func signInPKCE(for instance: AIProviderInstance) async throws -> (secret: AIProviderSecret, expiresAt: Date?) {
        let isOpenRouter = instance.vendor == .openRouter || instance.oauthAuthorizeURL.contains("openrouter.ai")
        let authBase = instance.oauthAuthorizeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokenBase = instance.oauthTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanClientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: authBase), !authBase.isEmpty, !tokenBase.isEmpty else {
            throw AIGatewayError.transport("Thiếu Authorize URL hoặc Token URL cho OAuth PKCE.")
        }
        if !isOpenRouter && cleanClientID.isEmpty {
            if instance.vendor == .gemini {
                throw AIGatewayError.transport("Google OAuth yêu cầu iOS Client ID (*.apps.googleusercontent.com) từ Google Cloud Console. Hoặc chuyển sang API Key → Mở Google AI Studio để lấy Key miễn phí trong 10 giây.")
            }
            throw AIGatewayError.transport("Vui lòng nhập OAuth Client ID trước khi đăng nhập.")
        }

        let redirect = Self.resolvedRedirect(authURL: authBase, clientID: cleanClientID)
        let (verifier, challenge) = PKCEHelper.generatePair()
        let expectedState = String(PKCEHelper.generatePair().verifier.prefix(24))

        if isOpenRouter {
            comps.queryItems = [
                URLQueryItem(name: "callback_url", value: Self.callbackURL),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
        } else {
            var items = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "redirect_uri", value: redirect.redirectURI),
                URLQueryItem(name: "scope", value: instance.oauthScope),
                URLQueryItem(name: "state", value: expectedState),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
            if redirect.isGoogle {
                items.append(URLQueryItem(name: "access_type", value: "offline"))
                items.append(URLQueryItem(name: "prompt", value: "consent"))
            }
            comps.queryItems = items
        }
        guard let authURL = comps.url else {
            throw AIGatewayError.transport("Không tạo được đường dẫn xác thực OAuth.")
        }

        let activeScheme = isOpenRouter ? Self.callbackScheme : redirect.callbackScheme
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: authURL, callbackURLScheme: activeScheme) { url, error in
                Task { @MainActor in self.activeSession = nil }
                if let error {
                    cont.resume(throwing: error)
                    return
                }
                guard let url else {
                    cont.resume(throwing: AIGatewayError.transport("Không nhận được callback OAuth."))
                    return
                }
                cont.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                cont.resume(throwing: AIGatewayError.transport("Không thể mở phiên xác thực trình duyệt OAuth."))
            }
        }

        let queryItems = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if !isOpenRouter {
            let returnedState = queryItems.first(where: { $0.name == "state" })?.value
            guard returnedState == expectedState else {
                throw AIGatewayError.transport("Trạng thái bảo mật OAuth (state) không khớp — đã hủy để chống giả mạo CSRF.")
            }
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            let errMsg = queryItems.first(where: { $0.name == "error_description" || $0.name == "error" })?.value
            throw AIGatewayError.transport(errMsg ?? "Callback OAuth không chứa mã ủy quyền `code`.")
        }

        guard let tokenURL = URL(string: tokenBase) else {
            throw AIGatewayError.transport("Token URL không hợp lệ.")
        }

        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        if isOpenRouter {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let body: [String: String] = [
                "code": code,
                "code_verifier": verifier,
                "code_challenge_method": "S256"
            ]
            req.httpBody = try JSONEncoder().encode(body)
        } else {
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "grant_type", value: "authorization_code"),
                URLQueryItem(name: "code", value: code),
                URLQueryItem(name: "redirect_uri", value: redirect.redirectURI),
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "code_verifier", value: verifier)
            ]
            req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(httpCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIGatewayError.transport("Đổi mã OAuth thất bại (HTTP \(httpCode)).")
        }

        if let permanentKey = obj["key"] as? String, !permanentKey.isEmpty {
            return (AIProviderSecret(apiKey: permanentKey), nil)
        }
        if let access = obj["access_token"] as? String, !access.isEmpty {
            let refresh = (obj["refresh_token"] as? String) ?? ""
            let expiresSec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
            let exp = expiresSec.map { Date().addingTimeInterval($0) }
            return (AIProviderSecret(accessToken: access, refreshToken: refresh), exp)
        }
        throw AIGatewayError.transport("Máy chủ OAuth không trả về access_token hoặc key.")
    }
}

// MARK: - Live Model Discovery (/v1/models, Anthropic, Gemini)

enum AIModelDiscovery {
    static func fetchModels(for instance: AIProviderInstance, secret: AIProviderSecret) async throws -> [String] {
        let base = instance.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { throw AIGatewayError.transport("Chưa nhập Base URL.") }

        let credential = secret.effectiveCredential(for: instance.authMode)
        let endpointString: String
        switch instance.vendor {
        case .gemini:
            var urlStr = "\(base)/v1beta/models"
            if instance.authMode == .apiKey && !credential.isEmpty {
                urlStr += "?key=\(credential)"
            }
            endpointString = urlStr
        case .anthropic:
            endpointString = "\(base)/v1/models"
        default:
            endpointString = instance.appendV1Suffix && !base.hasSuffix("/v1") ? "\(base)/v1/models" : "\(base)/models"
        }

        guard let url = URL(string: endpointString) else {
            throw AIGatewayError.transport("URL lấy danh sách model không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let ua = instance.customUserAgent?.trimmingCharacters(in: .whitespacesAndNewlines), !ua.isEmpty {
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }

        if !credential.isEmpty {
            switch instance.vendor {
            case .anthropic:
                if instance.authMode == .apiKey {
                    req.setValue(credential, forHTTPHeaderField: "x-api-key")
                } else {
                    req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                }
                req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case .gemini:
                if instance.authMode != .apiKey {
                    req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                }
            default:
                if instance.azureHeaderMode {
                    req.setValue(credential, forHTTPHeaderField: "api-key")
                } else {
                    req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                }
            }
        }

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw AIGatewayError.unauthorized(http: code) }
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code) else {
            throw AIGatewayError.transport("Không tải được danh sách model (HTTP \(code)).")
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }
        var ids: [String] = []
        if let dataArr = root["data"] as? [[String: Any]] {
            ids = dataArr.compactMap { $0["id"] as? String }
        } else if let modelsArr = root["models"] as? [[String: Any]] {
            ids = modelsArr.compactMap { item -> String? in
                guard let raw = item["name"] as? String ?? item["id"] as? String else { return nil }
                return raw.hasPrefix("models/") ? String(raw.dropFirst(7)) : raw
            }
        }
        return Array(Set(ids)).sorted()
    }
}

// MARK: - Manage Providers UI (Open Minis Architecture + Xyris Editorial Polish)

struct ManageProvidersView: View {
    @Environment(AppModel.self) private var app
    @State private var showAddProvider = false
    @State private var deepLKeyDraft = ""
    @State private var pendingNewProvider: AIProviderInstance?
    @State private var newlyAddedProvider: AIProviderInstance?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    XyrisEyebrowPill(text: "MULTI-PROVIDER · OAUTH & API KEY", isLive: !app.aiProviders.isEmpty)
                    Text("Quản lý nhiều tài khoản AI độc lập (OAuth PKCE, Device Code, API Key hoặc Local LAN). Thông tin xác thực chỉ lưu trong iOS Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("Provider dịch thuật & suy luận") {
                let llmProviders = app.aiProviders.filter { !$0.vendor.isTTSOnly }
                if llmProviders.isEmpty {
                    Button {
                        showAddProvider = true
                    } label: {
                        Label("Thêm AI Provider đầu tiên", systemImage: "plus.circle.fill")
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                } else {
                    ForEach(llmProviders) { instance in
                        NavigationLink {
                            AIProviderDetailView(instanceID: instance.id)
                        } label: {
                            ProviderInstanceRow(
                                instance: instance,
                                isDefault: app.activeAIProviderID == instance.id
                            )
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                HapticTap.selection()
                                app.selectActiveAIProvider(instance.id)
                            } label: {
                                Label("Đặt mặc định", systemImage: "checkmark.circle.fill")
                            }
                            .tint(app.theme.filledAccentColor)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                app.deleteAIProvider(instance.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            let ttsProviders = app.aiProviders.filter { $0.vendor.isTTSOnly }
            if !ttsProviders.isEmpty {
                Section("Provider giọng đọc (TTS)") {
                    ForEach(ttsProviders) { instance in
                        NavigationLink {
                            AIProviderDetailView(instanceID: instance.id)
                        } label: {
                            ProviderInstanceRow(
                                instance: instance,
                                isDefault: app.activeTTSProviderID == instance.id
                            )
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                HapticTap.selection()
                                app.selectActiveTTSProvider(instance.id)
                            } label: {
                                Label("Dùng cho TTS", systemImage: "waveform")
                            }
                            .tint(.purple)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                app.deleteAIProvider(instance.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section("Dịch thường không cần AI (Tùy chọn)") {
                SecureField("DeepL Free API Key", text: $deepLKeyDraft)
                    .textContentType(.oneTimeCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { saveDeepL() }
                if deepLKeyDraft != app.aiConfig.deepLApiKey {
                    Button("Lưu khóa DeepL vào Keychain") { saveDeepL() }
                }
            }

            Section {
                Text("Minh bạch lỗi tuyệt đối: khi gặp HTTP 429 (Hết hạn ngạch), HTTP 401/403 (Hết hạn OAuth / Sai Key) hoặc mất kết nối Localhost, Meine dừng ngay và báo chính xác lỗi — KHÔNG tự chuyển ngầm sang provider khác.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("AI & Providers")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    HapticTap.light()
                    showAddProvider = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Thêm AI Provider")
            }
        }
        .onAppear {
            deepLKeyDraft = app.aiConfig.deepLApiKey
        }
        .sheet(isPresented: $showAddProvider, onDismiss: {
            if let added = pendingNewProvider {
                pendingNewProvider = nil
                newlyAddedProvider = added
            }
        }) {
            AddAIProviderSheet { created in
                pendingNewProvider = created
            }
        }
        .navigationDestination(item: $newlyAddedProvider) { inst in
            AIProviderDetailView(instanceID: inst.id, autoStartOAuth: inst.canAutoLaunchWebOAuth)
        }
    }

    private func saveDeepL() {
        app.aiConfig.deepLApiKey = deepLKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        app.applyAIConfig()
        app.showHUD("Đã lưu khóa DeepL")
    }
}

private struct ProviderInstanceRow: View {
    @Environment(AppModel.self) private var app
    var instance: AIProviderInstance
    var isDefault: Bool

    var body: some View {
        let secret = AIProviderSecretVault.load(instanceID: instance.id)
        let configured = instance.authMode == .keyless || !secret.effectiveCredential(for: instance.authMode).isEmpty

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(hex: instance.vendor.accentHex).opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: instance.vendor.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(hex: instance.vendor.accentHex))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(instance.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if isDefault {
                        Text("ĐANG DÙNG")
                            .font(.system(.caption2, design: .monospaced).weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(app.theme.filledAccentColor, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Circle()
                        .fill(configured && instance.isEnabled ? Color.green : Color.orange)
                        .frame(width: 6, height: 6)
                    Text(instance.authMode.badge)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(instance.selectedModel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }
}

struct AddAIProviderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var onAdded: ((AIProviderInstance) -> Void)? = nil

    var body: some View {
        NavigationStack {
            List {
                Section("AI Dịch thuật & Suy luận") {
                    ForEach(AIProviderVendor.allCases.filter { !$0.isTTSOnly }) { vendor in
                        vendorRow(vendor)
                    }
                }
                Section("Giọng đọc AI & Local TTS") {
                    ForEach(AIProviderVendor.allCases.filter { $0.isTTSOnly }) { vendor in
                        vendorRow(vendor)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Thêm AI Provider")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }

    private func vendorRow(_ vendor: AIProviderVendor) -> some View {
        Button {
            HapticTap.light()
            let instance = AIProviderInstance(vendor: vendor)
            app.upsertAIProvider(instance, setActiveIfFirst: true)
            onAdded?(instance)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: vendor.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color(hex: vendor.accentHex))
                    .frame(width: 36, height: 36)
                    .background(Color(hex: vendor.accentHex).opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(vendor.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if vendor.supportedAuthModes.contains(.oauthPKCE) || vendor.supportedAuthModes.contains(.oauthDeviceCode) {
                            Text("OAuth")
                                .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                .foregroundStyle(Color(hex: vendor.accentHex))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(hex: vendor.accentHex).opacity(0.12), in: Capsule())
                        }
                    }
                    Text(vendor.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Image(systemName: "plus.circle")
                    .foregroundStyle(app.theme.filledAccentColor)
            }
            .padding(.vertical, 3)
        }
    }
}

struct AIProviderDetailView: View {
    private enum ProviderEditorSheet: Identifiable {
        case deviceLogin
        case safariPortal(SafariURLItem)

        var id: String {
            switch self {
            case .deviceLogin: return "device-login"
            case .safariPortal(let item): return "safari:\(item.id)"
            }
        }
    }

    let instanceID: String
    var autoStartOAuth: Bool = false
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var draft = AIProviderInstance(vendor: .openAI)
    @State private var apiKeyDraft = ""
    @State private var bearerDraft = ""
    @State private var customModelDraft = ""
    @State private var oauthBusy = false
    @State private var activeSheet: ProviderEditorSheet?
    @State private var didTriggerAutoOAuth = false
    @State private var discovering = false
    @State private var testing = false
    @State private var statusBanner: String?
    @State private var statusError = false

    private var loaded: AIProviderInstance? {
        app.aiProviders.first { $0.id == instanceID }
    }

    private var supportsTTSVoice: Bool {
        if draft.vendor.isTTSOnly { return true }
        switch draft.vendor {
        case .openAI, .customOpenAI, .xyris: return true
        default: return false
        }
    }

    var body: some View {
        Form {
            Section("Định danh & Kích hoạt") {
                TextField("Tên hiển thị", text: $draft.label)
                Toggle("Đang bật", isOn: $draft.isEnabled)
                    .tint(app.theme.filledAccentColor)
                if !draft.vendor.isTTSOnly {
                    Button {
                        saveChanges()
                        app.selectActiveAIProvider(draft.id)
                        app.showHUD("Đã đặt \(draft.label) làm AI dịch mặc định")
                    } label: {
                        Label(
                            app.activeAIProviderID == draft.id ? "Đang là Provider dịch mặc định" : "Đặt làm Provider dịch mặc định",
                            systemImage: app.activeAIProviderID == draft.id ? "checkmark.seal.fill" : "checkmark.seal"
                        )
                    }
                }
                if supportsTTSVoice {
                    Button {
                        saveChanges()
                        app.selectActiveTTSProvider(draft.id)
                        app.showHUD("Đã đặt \(draft.label) làm giọng đọc AI mặc định")
                    } label: {
                        Label(
                            app.activeTTSProviderID == draft.id ? "Đang là Giọng đọc AI (TTS) mặc định" : "Đặt làm Giọng đọc AI (TTS) mặc định",
                            systemImage: app.activeTTSProviderID == draft.id ? "waveform.circle.fill" : "waveform"
                        )
                    }
                }
            }

            Section("Phương thức xác thực (OAuth / API Key / Bearer / Keyless)") {
                Picker("Chế độ xác thực", selection: $draft.authMode) {
                    ForEach(draft.vendor.supportedAuthModes) { mode in
                        Label(mode.badge, systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.menu)

                if let note = draft.vendor.oauthHonestNote,
                   (draft.authMode == .oauthPKCE || draft.authMode == .oauthDeviceCode || draft.vendor == .gemini) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(app.theme.filledAccentColor)
                            .padding(.top, 2)
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }

                switch draft.authMode {
                case .apiKey:
                    SecureField("Nhập API Key (lưu iOS Keychain)", text: $apiKeyDraft)
                        .textContentType(.oneTimeCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if let portalURL = draft.vendor.webLoginPortalURL,
                       let safeItem = SafariURLItem(validatedURL: portalURL) {
                        Button {
                            HapticTap.light()
                            activeSheet = .safariPortal(safeItem)
                        } label: {
                            Label(draft.vendor.webLoginButtonTitle, systemImage: "safari.fill")
                        }
                        .tint(app.theme.filledAccentColor)
                    }
                    Button {
                        if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !clip.isEmpty {
                            apiKeyDraft = clip
                            saveChanges()
                            HapticTap.light()
                            statusError = false
                            statusBanner = "Đã dán API Key và lưu vào Keychain."
                        } else {
                            statusError = true
                            statusBanner = "Bộ nhớ tạm đang trống — hãy sao chép API Key trên trang web trước."
                        }
                    } label: {
                        Label("Dán Key vừa chép từ trình duyệt", systemImage: "doc.on.clipboard")
                    }
                case .manualBearer:
                    SecureField("Dán OAuth / Bearer Token", text: $bearerDraft)
                        .font(.system(.body, design: .monospaced))
                        .textContentType(.oneTimeCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                case .oauthPKCE:
                    if draft.vendor != .openRouter {
                        TextField("Authorize URL", text: $draft.oauthAuthorizeURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Token URL", text: $draft.oauthTokenURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("OAuth Client ID", text: $draft.oauthClientID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Scopes", text: $draft.oauthScope)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if draft.vendor == .gemini {
                            let resolved = AIProviderOAuthSession.resolvedRedirect(
                                authURL: draft.oauthAuthorizeURL,
                                clientID: draft.oauthClientID
                            )
                            Text("Redirect URI tự động: \(resolved.redirectURI)")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    let secret = AIProviderSecretVault.load(instanceID: draft.id)
                    if !secret.effectiveCredential(for: draft.authMode).isEmpty {
                        HStack {
                            Label("Đã xác thực OAuth", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Text(secret.maskedPreview(for: draft.authMode))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        Task { await runPKCELogin() }
                    } label: {
                        HStack {
                            if oauthBusy { ProgressView().controlSize(.small) }
                            Label(
                                draft.vendor == .openRouter
                                    ? "Mở web đăng nhập OpenRouter OAuth (1 chạm)"
                                    : "Mở web đăng nhập OAuth 2.0 (PKCE)",
                                systemImage: "person.badge.key.fill"
                            )
                        }
                    }
                    .disabled(oauthBusy)
                    if draft.vendor == .gemini,
                       let portalURL = draft.vendor.webLoginPortalURL,
                       let safeItem = SafariURLItem(validatedURL: portalURL) {
                        Button {
                            HapticTap.light()
                            draft.authMode = .apiKey
                            saveChanges()
                            activeSheet = .safariPortal(safeItem)
                        } label: {
                            Label("Dùng API Key & Mở Google AI Studio (Nhanh nhất)", systemImage: "sparkles")
                        }
                        .tint(app.theme.filledAccentColor)
                    } else if draft.vendor != .openRouter,
                              let portalURL = draft.vendor.webLoginPortalURL,
                              let safeItem = SafariURLItem(validatedURL: portalURL) {
                        Button {
                            HapticTap.light()
                            activeSheet = .safariPortal(safeItem)
                        } label: {
                            Label(draft.vendor.webLoginButtonTitle, systemImage: "safari")
                        }
                    }
                case .oauthDeviceCode:
                    TextField("Device Auth URL", text: $draft.oauthDeviceURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Token URL", text: $draft.oauthTokenURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Client ID", text: $draft.oauthClientID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    let secret = AIProviderSecretVault.load(instanceID: draft.id)
                    if !secret.effectiveCredential(for: draft.authMode).isEmpty {
                        HStack {
                            Label("Đã liên kết thiết bị", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Text(secret.maskedPreview(for: draft.authMode))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button {
                        saveChanges()
                        activeSheet = .deviceLogin
                    } label: {
                        Label("Đăng nhập web qua mã thiết bị (Tự mở trình duyệt)", systemImage: "safari.fill")
                    }
                case .keyless:
                    Text("Endpoint cục bộ / không yêu cầu khóa xác thực.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Endpoint & Giao thức nâng cao") {
                TextField("Base URL", text: $draft.baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if draft.vendor.gatewayKind == .openAICompatible {
                    Toggle("Tự động nối hậu tố /v1", isOn: $draft.appendV1Suffix)
                        .tint(app.theme.filledAccentColor)
                    Toggle("Chế độ Azure (`api-key:` header)", isOn: $draft.azureHeaderMode)
                        .tint(app.theme.filledAccentColor)
                }
                TextField("Custom User-Agent (tùy chọn cho proxy)", text: Binding(
                    get: { draft.customUserAgent ?? "" },
                    set: { draft.customUserAgent = $0.isEmpty ? nil : $0 }
                ))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                if supportsTTSVoice {
                    TextField("Voice ID mặc định cho TTS (vd: nova, vi-VN-HoaiMyNeural)", text: $draft.ttsVoiceID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            Section("Chọn Model & Quét danh sách (/models)") {
                Picker("Model đang dùng", selection: $draft.selectedModel) {
                    ForEach(draft.allModels, id: \.self) { m in
                        Text(m).tag(m)
                    }
                }
                HStack {
                    TextField("Thêm Model ID thủ công…", text: $customModelDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Thêm") {
                        let clean = customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        if !draft.customModels.contains(clean) { draft.customModels.insert(clean, at: 0) }
                        draft.selectedModel = clean
                        customModelDraft = ""
                        saveChanges()
                    }
                    .disabled(customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button {
                    Task { await discoverModels() }
                } label: {
                    HStack {
                        if discovering { ProgressView().controlSize(.small) }
                        Label("Tải danh sách Model từ máy chủ", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(discovering)
            }

            Section {
                Button {
                    saveChanges()
                    app.showHUD("Đã lưu \(draft.label) vào Keychain")
                } label: {
                    Label("Lưu cấu hình", systemImage: "square.and.arrow.down")
                }

                Button {
                    Task { await runLiveTest() }
                } label: {
                    HStack {
                        if testing { ProgressView().controlSize(.small) }
                        Label(testing ? "Đang kiểm tra kết nối…" : "Kiểm tra kết nối trực tiếp", systemImage: "bolt.horizontal.circle")
                    }
                }
                .disabled(testing)

                if let statusBanner {
                    Text(statusBanner)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(statusError ? Color.orange : app.theme.filledAccentColor)
                }

                Button("Xóa Provider này", role: .destructive) {
                    app.deleteAIProvider(draft.id)
                    dismiss()
                }
            }
        }
        .navigationTitle(draft.label)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let existing = loaded {
                draft = existing
                let secret = AIProviderSecretVault.load(instanceID: existing.id)
                apiKeyDraft = secret.apiKey
                bearerDraft = secret.accessToken
                if autoStartOAuth && !didTriggerAutoOAuth && secret.effectiveCredential(for: existing.authMode).isEmpty {
                    didTriggerAutoOAuth = true
                    if existing.authMode == .oauthPKCE && existing.canAutoLaunchWebOAuth {
                        Task { await runPKCELogin() }
                    } else if existing.authMode == .oauthDeviceCode && existing.canAutoLaunchWebOAuth {
                        activeSheet = .deviceLogin
                    }
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .deviceLogin:
                DeviceCodeLoginSheet(instance: draft) { secret, expiresAt in
                    AIProviderSecretVault.save(secret, instanceID: draft.id)
                    bearerDraft = secret.accessToken
                    draft.tokenExpiresAt = expiresAt
                    saveChanges()
                    statusError = false
                    statusBanner = "Đăng nhập Device OAuth thành công! Đang quét danh sách model…"
                    Task { await discoverModels() }
                }
            case .safariPortal(let item):
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
    }

    private func saveChanges() {
        var existingSecret = AIProviderSecretVault.load(instanceID: draft.id)
        if draft.authMode == .apiKey {
            existingSecret.apiKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if draft.authMode == .manualBearer {
            existingSecret.accessToken = bearerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        AIProviderSecretVault.save(existingSecret, instanceID: draft.id)
        app.upsertAIProvider(draft, setActiveIfFirst: false)
    }

    private func runPKCELogin() async {
        saveChanges()
        oauthBusy = true
        statusError = false
        defer { oauthBusy = false }
        do {
            let (secret, exp) = try await AIProviderOAuthSession.shared.signInPKCE(for: draft)
            AIProviderSecretVault.save(secret, instanceID: draft.id)
            apiKeyDraft = secret.apiKey
            bearerDraft = secret.accessToken
            draft.tokenExpiresAt = exp
            saveChanges()
            statusBanner = "Đăng nhập OAuth thành công! Đang lấy danh sách model…"
            await discoverModels()
        } catch let err as AIGatewayError {
            statusError = true
            statusBanner = err.hudText
        } catch {
            statusError = true
            statusBanner = "OAuth: \(error.localizedDescription)"
        }
    }

    private func discoverModels() async {
        saveChanges()
        discovering = true
        statusError = false
        defer { discovering = false }
        do {
            let secret = AIProviderSecretVault.load(instanceID: draft.id)
            let models = try await AIModelDiscovery.fetchModels(for: draft, secret: secret)
            draft.discoveredModels = models
            if let first = models.first, !draft.allModels.contains(draft.selectedModel) {
                draft.selectedModel = first
            }
            saveChanges()
            statusBanner = "Đã tìm thấy \(models.count) model từ \(draft.label)."
        } catch let err as AIGatewayError {
            statusError = true
            statusBanner = err.hudText
        } catch {
            statusError = true
            statusBanner = "Lỗi tải model: \(error.localizedDescription)"
        }
    }

    private func runLiveTest() async {
        saveChanges()
        testing = true
        statusError = false
        let t0 = Date()
        defer { testing = false }
        let testConfig = app.gatewayConfig(for: draft)
        do {
            let reply = try await AIGatewayClient.shared.testConnection(using: testConfig)
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            statusBanner = "\(reply) (\(ms) ms)"
            statusError = false
        } catch let err as AIGatewayError {
            statusBanner = err.hudText
            statusError = true
            app.showError(err.hudText)
        } catch {
            statusBanner = "Lỗi: \(error.localizedDescription)"
            statusError = true
            app.showError(error.localizedDescription)
        }
    }
}

private struct DeviceCodeLoginSheet: View {
    var instance: AIProviderInstance
    var onSuccess: (AIProviderSecret, Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var auth: AIDeviceFlowClient.DeviceAuthorization?
    @State private var statusText = "Đang khởi tạo mã xác thực thiết bị…"
    @State private var errorText: String?
    @State private var pollTask: Task<Void, Never>?
    @State private var safariItem: SafariURLItem?
    @State private var didAutoOpenBrowser = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let auth {
                    Text("MÃ ĐÃ TỰ ĐỘNG SAO CHÉP — CHỈ CẦN DÁN TRÊN WEB")
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Text(auth.userCode)
                        .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                        .tracking(4)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                        .liquidGlassCard(cornerRadius: 20)

                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.string = auth.userCode
                            HapticTap.light()
                            statusText = "Đã sao chép lại mã \(auth.userCode)."
                        } label: {
                            Label("Chép mã", systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)

                        if let url = URL(string: auth.openURL),
                           let safeItem = SafariURLItem(validatedURL: url) {
                            Button {
                                UIPasteboard.general.string = auth.userCode
                                HapticTap.light()
                                safariItem = safeItem
                            } label: {
                                Label("Mở web đăng nhập", systemImage: "safari.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(statusText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else if let errorText {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text(errorText)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                } else {
                    ProgressView(statusText)
                }
                Spacer()
            }
            .padding(24)
            .navigationTitle("Đăng nhập \(instance.vendor.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        pollTask?.cancel()
                        dismiss()
                    }
                }
            }
            .task { await startDeviceFlow() }
            .onDisappear { pollTask?.cancel() }
            .sheet(item: $safariItem) { item in
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
        .presentationDetents([.medium])
    }

    private func startDeviceFlow() async {
        do {
            let res = try await AIDeviceFlowClient.requestCode(
                deviceURL: instance.oauthDeviceURL,
                clientID: instance.oauthClientID,
                scope: instance.oauthScope
            )
            auth = res
            UIPasteboard.general.string = res.userCode
            HapticTap.light()
            statusText = "Đã tự chép mã \(res.userCode) — đang mở trình duyệt đăng nhập…"
            if !didAutoOpenBrowser,
               let url = URL(string: res.openURL),
               let safeItem = SafariURLItem(validatedURL: url) {
                didAutoOpenBrowser = true
                safariItem = safeItem
            }
            pollTask = Task {
                var interval = res.interval
                let deadline = Date().addingTimeInterval(res.expiresIn)
                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    do {
                        let outcome = try await AIDeviceFlowClient.pollOnce(
                            tokenURL: instance.oauthTokenURL,
                            clientID: instance.oauthClientID,
                            deviceCode: res.deviceCode
                        )
                        switch outcome {
                        case .success(let token, let refresh, let expiresIn):
                            let secret = AIProviderSecret(accessToken: token, refreshToken: refresh ?? "")
                            let exp = expiresIn.map { Date().addingTimeInterval($0) }
                            onSuccess(secret, exp)
                            dismiss()
                            return
                        case .pending:
                            continue
                        case .slowDown:
                            interval += 5
                        case .denied(let msg), .expired(let msg), .fatal(let msg):
                            safariItem = nil
                            errorText = msg
                            auth = nil
                            return
                        }
                    } catch {
                        safariItem = nil
                        errorText = error.localizedDescription
                        auth = nil
                        return
                    }
                }
                if !Task.isCancelled {
                    safariItem = nil
                    errorText = "Mã xác thực thiết bị đã hết hạn. Vui lòng thử lại."
                    auth = nil
                }
            }
        } catch let err as AIGatewayError {
            errorText = err.hudText
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct SafariURLItem: Identifiable, Hashable, Sendable {
    let url: URL
    var id: String { url.absoluteString }

    init?(validatedURL url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        self.url = url
    }
}

struct InAppSafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let safeURL: URL
        if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            safeURL = url
        } else {
            safeURL = URL(string: "https://openrouter.ai")!
        }
        let config = SFSafariViewController.Configuration()
        config.entersReaderIfAvailable = false
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: safeURL, configuration: config)
        vc.dismissButtonStyle = .done
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

