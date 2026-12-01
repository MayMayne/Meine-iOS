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
        case .oauthDeviceCode: return "Đăng nhập mã"
        case .manualBearer: return "Mã xác thực"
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
        case .kimiCode: return "Kimi"
        case .githubCopilot: return "GitHub Copilot"
        case .ollamaLocal: return "Ollama / LM Studio"
        case .customOpenAI: return "Endpoint Tùy chỉnh"
        case .elevenLabs: return "ElevenLabs"
        case .azureSpeech: return "Azure Speech"
        case .localTTS: return "Local TTS (LAN)"
        }
    }

    var subtitle: String {
        switch self {
        case .openAI: return "GPT & TTS"
        case .anthropic: return "Claude Sonnet / Opus"
        case .gemini: return "Gemini 2.5 & Gemini TTS"
        case .openRouter: return "OAuth 1 chạm · Đa model"
        case .xyris: return "Đa model chuẩn OpenAI"
        case .deepSeek: return "DeepSeek Chat / Reasoner"
        case .groq: return "Llama · Qwen · PlayAI TTS"
        case .xAI: return "Grok models"
        case .kimiCode: return "Đăng nhập mã / API Key"
        case .githubCopilot: return "Đăng nhập GitHub"
        case .ollamaLocal: return "Mạng LAN · Không cần khóa"
        case .customOpenAI: return "Relay hoặc máy chủ riêng"
        case .elevenLabs: return "Giọng nói đa ngôn ngữ"
        case .azureSpeech: return "Giọng Việt Hoài My / Nam Minh"
        case .localTTS: return "Kokoro / Piper / XTTS mạng LAN"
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
        case .openAI:
            return ["gpt-4o-mini", "gpt-4.1-mini", "gpt-4.1", "o4-mini", "gpt-4o-mini-tts", "tts-1", "tts-1-hd"]
        case .anthropic:
            return ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
        case .gemini:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash", "gemini-2.5-flash-preview-tts", "gemini-2.5-pro-preview-tts"]
        case .openRouter:
            return ["openrouter/auto", "google/gemini-2.5-flash", "anthropic/claude-sonnet-4", "deepseek/deepseek-chat-v3-0324"]
        case .xyris:
            return ["xyris/auto", "xyris/deepseek-v4.1-flash", "xyris/gemini-3.8-flash", "xyris/claude-sonnet-5.5", "tts-1"]
        case .deepSeek:
            return ["deepseek-chat", "deepseek-reasoner"]
        case .groq:
            return ["llama-3.3-70b-versatile", "qwen-qwq-32b", "deepseek-r1-distill-llama-70b", "playai-tts"]
        case .xAI:
            return ["grok-3-mini", "grok-3"]
        case .kimiCode:
            return ["moonshot-v1-8k", "kimi-k2-0711-preview"]
        case .githubCopilot:
            return ["gpt-4o", "claude-3.5-sonnet", "o3-mini"]
        case .ollamaLocal:
            return ["qwen2.5:14b", "gemma3:12b", "llama3.2:latest"]
        case .customOpenAI:
            return ["gpt-4o-mini", "tts-1"]
        case .elevenLabs:
            return ["eleven_multilingual_v2", "eleven_flash_v2_5"]
        case .azureSpeech:
            return ["vi-VN-HoaiMyNeural", "vi-VN-NamMinhNeural"]
        case .localTTS:
            return ["kokoro-v1", "vi_VN-vais1000-medium"]
        }
    }

    var defaultSpeechModel: String {
        builtInModels.first(where: { AIModelCapability.classify(modelID: $0, vendor: self) == .speech }) ?? ""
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

    /// Direct web portal URL so users can jump straight into account login / API key creation inside Safari or native Universal Link app.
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
        case .openRouter: return "Đăng nhập OpenRouter"
        case .githubCopilot: return "Đăng nhập GitHub"
        case .gemini: return "Đăng nhập Google AI Studio"
        default: return "Đăng nhập trên Web / App"
        }
    }

    /// Concise, honest OAuth note preserved for transparency.
    var oauthHonestNote: String? {
        switch self {
        case .openRouter:
            return "Đăng nhập 1 chạm tự động nhận khóa, không cần nhập tay."
        case .gemini:
            return "Chạm để mở Google AI Studio — chỉ cần sao chép Key rồi quay lại, Meine tự nhận và lưu."
        case .githubCopilot:
            return "Tự chép mã thiết bị và mở trang xác thực GitHub."
        case .kimiCode:
            return "Tự chép mã thiết bị và mở trang xác thực Kimi."
        case .openAI, .anthropic, .xAI:
            return "Mở cổng \(displayName) trên trình duyệt — sao chép Key rồi đóng trang, Meine tự động nhận."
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
    var selectedSpeechModel: String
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

    private enum CodingKeys: String, CodingKey {
        case id, label, vendor, authMode, isEnabled, baseURL, appendV1Suffix
        case selectedModel, selectedSpeechModel, discoveredModels, customModels
        case azureHeaderMode, customUserAgent, ttsVoiceID
        case oauthAuthorizeURL, oauthTokenURL, oauthDeviceURL, oauthClientID, oauthScope
        case accountLabel, tokenExpiresAt, createdAt
    }

    init(
        id: String = UUID().uuidString,
        label: String? = nil,
        vendor: AIProviderVendor,
        authMode: AIAuthMode? = nil,
        isEnabled: Bool = true,
        baseURL: String? = nil,
        appendV1Suffix: Bool? = nil,
        selectedModel: String? = nil,
        selectedSpeechModel: String? = nil,
        discoveredModels: [String] = [],
        customModels: [String] = [],
        azureHeaderMode: Bool = false,
        customUserAgent: String? = nil,
        ttsVoiceID: String? = nil,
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
        self.selectedSpeechModel = selectedSpeechModel ?? vendor.defaultSpeechModel
        self.discoveredModels = discoveredModels
        self.customModels = customModels
        self.azureHeaderMode = azureHeaderMode
        self.customUserAgent = customUserAgent
        if let ttsVoiceID {
            self.ttsVoiceID = ttsVoiceID
        } else {
            self.ttsVoiceID = AIVoicePreset.presets(for: vendor).first?.id ?? "alloy"
        }
        self.oauthAuthorizeURL = oauthAuthorizeURL ?? preset?.authorizeURL ?? ""
        self.oauthTokenURL = oauthTokenURL ?? preset?.tokenURL ?? ""
        self.oauthDeviceURL = oauthDeviceURL ?? preset?.deviceAuthURL ?? ""
        self.oauthClientID = oauthClientID ?? preset?.defaultClientID ?? ""
        self.oauthScope = oauthScope ?? preset?.defaultScope ?? ""
        self.accountLabel = accountLabel
        self.tokenExpiresAt = tokenExpiresAt
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let vendor = try c.decode(AIProviderVendor.self, forKey: .vendor)
        let preset = vendor.oauthPreset
        self.id = try c.decode(String.self, forKey: .id)
        self.label = try c.decodeIfPresent(String.self, forKey: .label) ?? vendor.displayName
        self.vendor = vendor
        self.authMode = try c.decodeIfPresent(AIAuthMode.self, forKey: .authMode) ?? vendor.defaultAuthMode
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? vendor.defaultBaseURL
        self.appendV1Suffix = try c.decodeIfPresent(Bool.self, forKey: .appendV1Suffix) ?? vendor.defaultAppendV1Suffix
        self.selectedModel = try c.decodeIfPresent(String.self, forKey: .selectedModel) ?? vendor.defaultModel
        self.selectedSpeechModel = try c.decodeIfPresent(String.self, forKey: .selectedSpeechModel) ?? vendor.defaultSpeechModel
        self.discoveredModels = try c.decodeIfPresent([String].self, forKey: .discoveredModels) ?? []
        self.customModels = try c.decodeIfPresent([String].self, forKey: .customModels) ?? []
        self.azureHeaderMode = try c.decodeIfPresent(Bool.self, forKey: .azureHeaderMode) ?? false
        self.customUserAgent = try c.decodeIfPresent(String.self, forKey: .customUserAgent)
        self.ttsVoiceID = try c.decodeIfPresent(String.self, forKey: .ttsVoiceID) ?? (AIVoicePreset.presets(for: vendor).first?.id ?? "alloy")
        self.oauthAuthorizeURL = try c.decodeIfPresent(String.self, forKey: .oauthAuthorizeURL) ?? preset?.authorizeURL ?? ""
        self.oauthTokenURL = try c.decodeIfPresent(String.self, forKey: .oauthTokenURL) ?? preset?.tokenURL ?? ""
        self.oauthDeviceURL = try c.decodeIfPresent(String.self, forKey: .oauthDeviceURL) ?? preset?.deviceAuthURL ?? ""
        self.oauthClientID = try c.decodeIfPresent(String.self, forKey: .oauthClientID) ?? preset?.defaultClientID ?? ""
        self.oauthScope = try c.decodeIfPresent(String.self, forKey: .oauthScope) ?? preset?.defaultScope ?? ""
        self.accountLabel = try c.decodeIfPresent(String.self, forKey: .accountLabel)
        self.tokenExpiresAt = try c.decodeIfPresent(Date.self, forKey: .tokenExpiresAt)
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }

    var allModels: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for m in ([selectedModel, selectedSpeechModel] + customModels + discoveredModels + vendor.builtInModels) where !m.isEmpty {
            if seen.insert(m).inserted { out.append(m) }
        }
        return out
    }

    var textModels: [String] {
        allModels.filter { AIModelCapability.classify(modelID: $0, vendor: vendor) == .text }
    }

    var speechModels: [String] {
        allModels.filter { AIModelCapability.classify(modelID: $0, vendor: vendor) == .speech }
    }

    var hasTextCapability: Bool { !textModels.isEmpty }
    var hasSpeechCapability: Bool { !speechModels.isEmpty }

    var effectiveTextModel: String {
        if !selectedModel.isEmpty, AIModelCapability.classify(modelID: selectedModel, vendor: vendor) == .text {
            return selectedModel
        }
        return textModels.first ?? selectedModel
    }

    var effectiveSpeechModel: String {
        if !selectedSpeechModel.isEmpty, AIModelCapability.classify(modelID: selectedSpeechModel, vendor: vendor) == .speech {
            return selectedSpeechModel
        }
        if !selectedModel.isEmpty, AIModelCapability.classify(modelID: selectedModel, vendor: vendor) == .speech {
            return selectedModel
        }
        return speechModels.first ?? ""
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

    var hasInstantWebLogin: Bool {
        canAutoLaunchWebOAuth || vendor.webLoginPortalURL != nil
    }
}

/// Automatically detects valid API keys / OAuth tokens copied on web portals so users never have to type or paste manually.
enum AIKeyClipboardDetector {
    static func detect(from raw: String?, vendor: AIProviderVendor) -> String? {
        guard let raw else { return nil }
        var candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if candidate.lowercased().hasPrefix("bearer ") {
            candidate = String(candidate.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard candidate.count >= 20, candidate.count <= 512 else { return nil }
        if candidate.contains(where: { $0.isWhitespace || $0.isNewline }) { return nil }
        let lower = candidate.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return nil }

        switch vendor {
        case .gemini:
            return (candidate.hasPrefix("AIza") && candidate.count >= 30) || candidate.hasPrefix("ya29.") ? candidate : nil
        case .anthropic:
            return candidate.hasPrefix("sk-ant-") && candidate.count >= 24 ? candidate : nil
        case .openRouter:
            return candidate.hasPrefix("sk-or-") && candidate.count >= 20 ? candidate : nil
        case .groq:
            return candidate.hasPrefix("gsk_") && candidate.count >= 20 ? candidate : nil
        case .xAI:
            return candidate.hasPrefix("xai-") && candidate.count >= 20 ? candidate : nil
        case .openAI, .deepSeek, .kimiCode, .xyris:
            return candidate.hasPrefix("sk-") && candidate.count >= 20 ? candidate : nil
        case .githubCopilot:
            let prefixes = ["gho_", "ghu_", "ghp_", "github_pat_"]
            return prefixes.contains(where: { candidate.hasPrefix($0) }) ? candidate : nil
        case .elevenLabs:
            if candidate.hasPrefix("sk_") && candidate.count >= 20 { return candidate }
            let isHex = candidate.count == 32 && candidate.allSatisfy(\.isHexDigit)
            return isHex ? candidate : nil
        case .azureSpeech:
            let validChars = candidate.allSatisfy { $0.isLetter || $0.isNumber }
            return candidate.count >= 32 && validChars ? candidate : nil
        case .customOpenAI:
            if candidate.hasPrefix("sk-") || candidate.hasPrefix("AIza") || candidate.hasPrefix("gsk_") { return candidate }
            return candidate.count >= 28 && candidate.allSatisfy({ $0.isASCII && !$0.isWhitespace }) ? candidate : nil
        case .ollamaLocal, .localTTS:
            return nil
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
            throw AIGatewayError.transport("Không nhận được mã xác thực từ máy chủ.")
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
                throw AIGatewayError.transport("Phiên đăng nhập không hợp lệ, vui lòng thử lại.")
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

// MARK: - Unified Manage Providers UI (Model-First, Zero-Typing Web/App OAuth)

struct ManageProvidersView: View {
    @Environment(AppModel.self) private var app
    @State private var showAddProvider = false
    @State private var deepLKeyDraft = ""
    @State private var pendingNewProvider: AIProviderInstance?
    @State private var newlyAddedProvider: AIProviderInstance?

    var body: some View {
        List {
            Section("Nhà cung cấp AI") {
                if app.aiProviders.isEmpty {
                    Button {
                        showAddProvider = true
                    } label: {
                        Label("Thêm AI đầu tiên", systemImage: "plus.circle.fill")
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                } else {
                    ForEach(app.aiProviders) { instance in
                        NavigationLink {
                            AIProviderDetailView(instanceID: instance.id)
                        } label: {
                            ProviderInstanceRow(
                                instance: instance,
                                isActiveText: app.activeAIProviderID == instance.id,
                                isActiveTTS: app.activeTTSProviderID == instance.id
                            )
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if instance.hasTextCapability {
                                Button {
                                    HapticTap.selection()
                                    app.selectActiveAIProvider(instance.id)
                                } label: {
                                    Label("Dùng để dịch", systemImage: "character.bubble")
                                }
                                .tint(app.theme.filledAccentColor)
                            }
                            if instance.hasSpeechCapability {
                                Button {
                                    HapticTap.selection()
                                    app.selectActiveTTSProvider(instance.id)
                                } label: {
                                    Label("Dùng để đọc", systemImage: "waveform")
                                }
                                .tint(app.theme.successColor)
                            }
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

            Section("Dịch không dùng AI") {
                SecureField("DeepL API Key (tùy chọn)", text: $deepLKeyDraft)
                    .textContentType(.oneTimeCode)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { saveDeepL() }
                if deepLKeyDraft != app.aiConfig.deepLApiKey {
                    Button("Lưu khóa DeepL") { saveDeepL() }
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("AI & Giọng nói")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    HapticTap.light()
                    showAddProvider = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Thêm AI")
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
            AIProviderDetailView(instanceID: inst.id, autoStartOAuth: inst.hasInstantWebLogin)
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
    var isActiveText: Bool
    var isActiveTTS: Bool

    var body: some View {
        let secret = AIProviderSecretVault.load(instanceID: instance.id)
        let configured = instance.authMode == .keyless || !secret.effectiveCredential(for: instance.authMode).isEmpty

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    .fill(app.theme.chipUnselectedFill)
                    .frame(width: 40, height: 40)
                Image(systemName: instance.vendor.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(instance.label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if isActiveText {
                        Text("Dịch")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(app.theme.filledAccentColor, in: Capsule())
                    }
                    if isActiveTTS {
                        Text("TTS")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(app.theme.successColor, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Circle()
                        .fill(configured && instance.isEnabled ? app.theme.successColor : app.theme.warningColor)
                        .frame(width: 6, height: 6)
                    Text(primaryModelSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var primaryModelSummary: String {
        var parts: [String] = []
        if instance.hasTextCapability {
            parts.append(instance.effectiveTextModel)
        }
        if instance.hasSpeechCapability {
            let speech = instance.effectiveSpeechModel
            if !speech.isEmpty && !parts.contains(speech) {
                parts.append(speech)
            }
        }
        return parts.isEmpty ? instance.selectedModel : parts.joined(separator: " · ")
    }
}

struct AddAIProviderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var onAdded: ((AIProviderInstance) -> Void)? = nil

    var body: some View {
        NavigationStack {
            List {
                ForEach(AIProviderVendor.allCases) { vendor in
                    vendorRow(vendor)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Thêm nhà cung cấp AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
    }

    private func vendorRow(_ vendor: AIProviderVendor) -> some View {
        let previewInstance = AIProviderInstance(vendor: vendor)
        return Button {
            HapticTap.light()
            let instance = AIProviderInstance(vendor: vendor)
            app.upsertAIProvider(instance, setActiveIfFirst: true)
            onAdded?(instance)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: vendor.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .frame(width: 36, height: 36)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(vendor.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if previewInstance.hasTextCapability {
                            Text("Dịch")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
                        }
                        if previewInstance.hasSpeechCapability {
                            Text("TTS")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                        }
                    }
                    Text(vendor.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "plus.circle.fill")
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
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var draft = AIProviderInstance(vendor: .openAI)
    @State private var apiKeyDraft = ""
    @State private var bearerDraft = ""
    @State private var customModelDraft = ""
    @State private var oauthBusy = false
    @State private var activeSheet: ProviderEditorSheet?
    @State private var didTriggerAutoOAuth = false
    @State private var awaitingExternalPortalReturn = false
    @State private var showManualConfig = false
    @State private var discovering = false
    @State private var testing = false
    @State private var statusBanner: String?
    @State private var statusError = false

    private var loaded: AIProviderInstance? {
        app.aiProviders.first { $0.id == instanceID }
    }

    private var isConfigured: Bool {
        let secret = AIProviderSecretVault.load(instanceID: draft.id)
        return draft.authMode == .keyless || !secret.effectiveCredential(for: draft.authMode).isEmpty
    }

    var body: some View {
        Form {
            // 1. Instant Web / App Login (Zero manual typing)
            Section {
                if isConfigured {
                    let secret = AIProviderSecretVault.load(instanceID: draft.id)
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(app.theme.successColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Đã kết nối")
                                .font(.subheadline.weight(.semibold))
                            Text(draft.authMode == .keyless ? "Mạng cục bộ" : secret.maskedPreview(for: draft.authMode))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }

                if draft.hasInstantWebLogin {
                    Button {
                        HapticTap.medium()
                        launchPrimaryWebLogin()
                    } label: {
                        HStack(spacing: 8) {
                            if oauthBusy {
                                ProgressView()
                                    .tint(app.theme.filledAccentInkColor)
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "safari.fill")
                            }
                            Text(isConfigured ? "Đăng nhập lại trên Web / App" : draft.vendor.webLoginButtonTitle)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(app.theme.filledAccentColor, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(oauthBusy)
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 6, trailing: 16))

                    if let portalURL = draft.vendor.webLoginPortalURL, !draft.canAutoLaunchWebOAuth {
                        Button {
                            HapticTap.light()
                            awaitingExternalPortalReturn = true
                            openURL(portalURL)
                        } label: {
                            Label("Mở bằng Safari / App ngoài", systemImage: "arrow.up.right.square")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let note = draft.vendor.oauthHonestNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            // 2. Unified Model-First Selection (Text -> Translate, Speech -> TTS)
            Section("Chọn Model") {
                if draft.hasTextCapability {
                    Picker("Model dịch (Text)", selection: Binding(
                        get: { draft.effectiveTextModel },
                        set: { next in
                            draft.selectedModel = next
                            saveChanges()
                        }
                    )) {
                        ForEach(draft.textModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .tint(app.theme.filledAccentColor)

                    Button {
                        saveChanges()
                        app.selectActiveAIProvider(draft.id)
                        app.showHUD("Đã dùng \(draft.label) để dịch")
                    } label: {
                        Label(
                            app.activeAIProviderID == draft.id ? "Đang dùng để dịch" : "Đặt làm AI dịch mặc định",
                            systemImage: app.activeAIProviderID == draft.id ? "checkmark.circle.fill" : "character.bubble"
                        )
                        .foregroundStyle(app.theme.filledAccentColor)
                    }
                }

                if draft.hasSpeechCapability {
                    Picker("Model giọng nói (TTS)", selection: Binding(
                        get: { draft.effectiveSpeechModel },
                        set: { next in
                            draft.selectedSpeechModel = next
                            saveChanges()
                        }
                    )) {
                        ForEach(draft.speechModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .tint(app.theme.filledAccentColor)

                    let voicePresets = AIVoicePreset.presets(for: draft.vendor)
                    if !voicePresets.isEmpty {
                        Picker("Giọng mặc định", selection: Binding(
                            get: {
                                voicePresets.contains(where: { $0.id == draft.ttsVoiceID }) ? draft.ttsVoiceID : (voicePresets.first?.id ?? draft.ttsVoiceID)
                            },
                            set: { next in
                                draft.ttsVoiceID = next
                                saveChanges()
                            }
                        )) {
                            ForEach(voicePresets) { preset in
                                Text("\(preset.name) · \(preset.subtitle)").tag(preset.id)
                            }
                        }
                        .tint(app.theme.filledAccentColor)
                    }

                    Button {
                        saveChanges()
                        app.selectActiveTTSProvider(draft.id)
                        app.showHUD("Đã dùng \(draft.label) để đọc")
                    } label: {
                        Label(
                            app.activeTTSProviderID == draft.id ? "Đang dùng để đọc" : "Đặt làm giọng đọc mặc định",
                            systemImage: app.activeTTSProviderID == draft.id ? "waveform.circle.fill" : "waveform"
                        )
                        .foregroundStyle(app.theme.filledAccentColor)
                    }
                }

                HStack {
                    TextField("Nhập tên model…", text: $customModelDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Thêm") {
                        addCustomModel()
                    }
                    .foregroundStyle(app.theme.filledAccentColor)
                    .disabled(customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Button {
                    Task { await discoverModels() }
                } label: {
                    HStack {
                        if discovering { ProgressView().controlSize(.small) }
                        Label("Quét model từ máy chủ", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                }
                .disabled(discovering)
            }

            // 3. Collapsed Manual / Advanced Config (Zero clutter by default)
            Section {
                DisclosureGroup("Cấu hình thủ công & nâng cao", isExpanded: $showManualConfig) {
                    TextField("Tên hiển thị", text: $draft.label)
                    Toggle("Kích hoạt", isOn: $draft.isEnabled)
                        .tint(app.theme.filledAccentColor)

                    Picker("Xác thực", selection: $draft.authMode) {
                        ForEach(draft.vendor.supportedAuthModes) { mode in
                            Label(mode.badge, systemImage: mode.symbol).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)

                    switch draft.authMode {
                    case .apiKey:
                        SecureField("API Key", text: $apiKeyDraft)
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            captureClipboardKeyIfValid(forcePaste: true)
                        } label: {
                            Label("Dán từ bộ nhớ tạm", systemImage: "doc.on.clipboard")
                                .foregroundStyle(app.theme.filledAccentColor)
                        }
                    case .manualBearer:
                        SecureField("Bearer Token", text: $bearerDraft)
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
                            TextField("Client ID", text: $draft.oauthClientID)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Scopes", text: $draft.oauthScope)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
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
                    case .keyless:
                        EmptyView()
                    }

                    TextField("Base URL", text: $draft.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    if draft.vendor.gatewayKind == .openAICompatible {
                        Toggle("Nối hậu tố /v1", isOn: $draft.appendV1Suffix)
                            .tint(app.theme.filledAccentColor)
                        Toggle("Header api-key (Azure)", isOn: $draft.azureHeaderMode)
                            .tint(app.theme.filledAccentColor)
                    }

                    TextField("Voice ID tùy chỉnh", text: $draft.ttsVoiceID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            // 4. Test & Delete
            Section {
                Button {
                    Task { await runLiveTest() }
                } label: {
                    HStack {
                        if testing { ProgressView().controlSize(.small) }
                        Label(testing ? "Đang kiểm tra…" : "Kiểm tra kết nối", systemImage: "bolt.horizontal.circle")
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                }
                .disabled(testing)

                if let statusBanner {
                    Text(statusBanner)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(statusError ? app.theme.warningColor : app.theme.successColor)
                }

                Button("Xóa nhà cung cấp", role: .destructive) {
                    app.deleteAIProvider(draft.id)
                    dismiss()
                }
            }
        }
        .navigationTitle(draft.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Lưu") {
                    saveChanges()
                    app.showHUD("Đã lưu \(draft.label)")
                }
                .foregroundStyle(app.theme.filledAccentColor)
            }
        }
        .onAppear {
            if let existing = loaded {
                draft = existing
                let secret = AIProviderSecretVault.load(instanceID: existing.id)
                apiKeyDraft = secret.apiKey
                bearerDraft = secret.accessToken
                showManualConfig = !existing.hasInstantWebLogin
                if autoStartOAuth && !didTriggerAutoOAuth && secret.effectiveCredential(for: existing.authMode).isEmpty {
                    didTriggerAutoOAuth = true
                    launchPrimaryWebLogin()
                }
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && awaitingExternalPortalReturn {
                awaitingExternalPortalReturn = false
                captureClipboardKeyIfValid(forcePaste: false)
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            captureClipboardKeyIfValid(forcePaste: false)
        }) { sheet in
            switch sheet {
            case .deviceLogin:
                DeviceCodeLoginSheet(instance: draft) { secret, expiresAt in
                    AIProviderSecretVault.save(secret, instanceID: draft.id)
                    bearerDraft = secret.accessToken
                    draft.tokenExpiresAt = expiresAt
                    saveChanges()
                    statusError = false
                    statusBanner = "Đã đăng nhập thành công."
                    Task { await discoverModels() }
                }
            case .safariPortal(let item):
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
    }

    private func launchPrimaryWebLogin() {
        saveChanges()
        if draft.authMode == .oauthPKCE && draft.canAutoLaunchWebOAuth {
            Task { await runPKCELogin() }
        } else if draft.authMode == .oauthDeviceCode && draft.canAutoLaunchWebOAuth {
            activeSheet = .deviceLogin
        } else if let portalURL = draft.vendor.webLoginPortalURL,
                  let safeItem = SafariURLItem(validatedURL: portalURL) {
            if draft.authMode != .apiKey && draft.authMode != .manualBearer {
                draft.authMode = .apiKey
                saveChanges()
            }
            activeSheet = .safariPortal(safeItem)
        } else {
            showManualConfig = true
        }
    }

    private func captureClipboardKeyIfValid(forcePaste: Bool) {
        let raw = UIPasteboard.general.string
        let detected: String?
        if forcePaste {
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            detected = trimmed.isEmpty ? nil : trimmed
        } else {
            detected = AIKeyClipboardDetector.detect(from: raw, vendor: draft.vendor)
        }
        guard let token = detected else {
            if forcePaste {
                statusError = true
                statusBanner = "Bộ nhớ tạm đang trống."
            }
            return
        }
        if draft.authMode == .manualBearer || token.hasPrefix("ya29.") || token.hasPrefix("gho_") {
            draft.authMode = .manualBearer
            bearerDraft = token
        } else {
            draft.authMode = .apiKey
            apiKeyDraft = token
        }
        saveChanges()
        HapticTap.success()
        statusError = false
        statusBanner = "Đã tự nhận khóa và lưu an toàn."
        Task { await discoverModels() }
    }

    private func addCustomModel() {
        let clean = customModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !draft.customModels.contains(clean) { draft.customModels.insert(clean, at: 0) }
        if AIModelCapability.classify(modelID: clean, vendor: draft.vendor) == .speech {
            draft.selectedSpeechModel = clean
        } else {
            draft.selectedModel = clean
        }
        customModelDraft = ""
        saveChanges()
    }

    private func saveChanges() {
        var existingSecret = AIProviderSecretVault.load(instanceID: draft.id)
        if draft.authMode == .apiKey {
            existingSecret.apiKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if draft.authMode == .manualBearer {
            existingSecret.accessToken = bearerDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        AIProviderSecretVault.save(existingSecret, instanceID: draft.id)
        app.upsertAIProvider(draft, setActiveIfFirst: true)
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
            statusBanner = "Đã đăng nhập thành công."
            await discoverModels()
        } catch let err as AIGatewayError {
            statusError = true
            statusBanner = err.hudText
        } catch {
            statusError = true
            statusBanner = error.localizedDescription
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
            if let firstText = draft.textModels.first, !draft.textModels.contains(draft.selectedModel) {
                draft.selectedModel = firstText
            }
            if let firstSpeech = draft.speechModels.first, draft.selectedSpeechModel.isEmpty {
                draft.selectedSpeechModel = firstSpeech
            }
            saveChanges()
            statusBanner = "Tìm thấy \(models.count) model."
        } catch let err as AIGatewayError {
            statusError = true
            statusBanner = err.hudText
        } catch {
            statusError = true
            statusBanner = error.localizedDescription
        }
    }

    private func runLiveTest() async {
        saveChanges()
        testing = true
        statusError = false
        let t0 = Date()
        defer { testing = false }
        let testConfig = app.gatewayConfig(for: draft, forSpeech: !draft.hasTextCapability && draft.hasSpeechCapability)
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
            statusBanner = error.localizedDescription
            statusError = true
            app.showError(error.localizedDescription)
        }
    }
}

private struct DeviceCodeLoginSheet: View {
    var instance: AIProviderInstance
    var onSuccess: (AIProviderSecret, Date?) -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var auth: AIDeviceFlowClient.DeviceAuthorization?
    @State private var statusText = "Đang tạo mã đăng nhập…"
    @State private var errorText: String?
    @State private var pollTask: Task<Void, Never>?
    @State private var safariItem: SafariURLItem?
    @State private var didAutoOpenBrowser = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let auth {
                        Text("Mã đã tự sao chép — dán trên trang xác thực")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Text(auth.userCode)
                            .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                            .tracking(4)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .liquidGlassCard(cornerRadius: app.theme.cardCornerRadius)

                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = auth.userCode
                                HapticTap.light()
                                statusText = "Đã sao chép mã \(auth.userCode)."
                            } label: {
                                Label("Chép mã", systemImage: "doc.on.doc")
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            if let url = URL(string: auth.openURL),
                               let safeItem = SafariURLItem(validatedURL: url) {
                                Button {
                                    UIPasteboard.general.string = auth.userCode
                                    HapticTap.light()
                                    safariItem = safeItem
                                } label: {
                                    Label("Mở web", systemImage: "safari.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .foregroundStyle(app.theme.filledAccentInkColor)
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background(app.theme.filledAccentColor, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if let url = URL(string: auth.openURL) {
                            Button {
                                UIPasteboard.general.string = auth.userCode
                                openURL(url)
                            } label: {
                                Label("Mở bằng App / Safari ngoài", systemImage: "arrow.up.right.square")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(app.theme.filledAccentColor)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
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
                            .foregroundStyle(app.theme.warningColor)
                        Text(errorText)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                    } else {
                        ProgressView(statusText)
                    }
                }
                .padding(24)
            }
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
        .presentationDetents([.medium, .large])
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
            statusText = "Đang chờ xác thực…"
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
                        guard !Task.isCancelled else { return }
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
                    errorText = "Mã đăng nhập đã hết hạn."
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

