import AuthenticationServices
import CryptoKit
import Foundation
import Network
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
    case antigravity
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
        case .openAI: return "ChatGPT (OpenAI)"
        case .anthropic: return "Claude (Anthropic)"
        case .gemini: return "Google Gemini"
        case .antigravity: return "Antigravity (Google)"
        case .openRouter: return "OpenRouter"
        case .xyris: return "Xyris AI"
        case .deepSeek: return "DeepSeek"
        case .groq: return "Groq"
        case .xAI: return "Grok (xAI)"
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
        case .openAI: return "OAuth 1 chạm · GPT & TTS"
        case .anthropic: return "Claude Sonnet / Opus"
        case .gemini: return "Gemini 2.5 & Gemini TTS"
        case .antigravity: return "Gemini & Claude"
        case .openRouter: return "OAuth 1 chạm · Claude, Grok, Gemini"
        case .xyris: return "Đa model chuẩn OpenAI"
        case .deepSeek: return "DeepSeek Chat / Reasoner"
        case .groq: return "Llama · Qwen · PlayAI TTS"
        case .xAI: return "Grok 4 / 3 & xAI TTS"
        case .kimiCode: return "Đăng nhập mã / API Key"
        case .githubCopilot: return "Đăng nhập GitHub 1 chạm"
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
        case .antigravity: return "atom"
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
        case .antigravity: return "#4F46E5"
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
        case .antigravity: return .antigravity
        case .anthropic: return .claude
        case .elevenLabs: return .elevenLabs
        case .azureSpeech: return .azureSpeech
        case .localTTS: return .localKokoro
        default: return .openAICompatible
        }
    }

    var isTTSOnly: Bool { gatewayKind.isTTSOnly }

    /// Providers whose official public OAuth flow requires zero manual Client ID setup by the user.
    var supportsZeroConfigOAuth: Bool {
        switch self {
        case .openAI, .openRouter, .githubCopilot:
            return true
        default:
            return false
        }
    }

    /// Providers whose direct OAuth app requires a developer-registered Client ID — offer OpenRouter 1-tap OAuth bridge alongside direct OAuth.
    var suggestsOpenRouterOAuthBridge: Bool {
        switch self {
        case .anthropic, .xAI, .antigravity, .gemini:
            return true
        default:
            return false
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com"
        case .anthropic: return "https://api.anthropic.com"
        case .gemini: return "https://generativelanguage.googleapis.com"
        case .antigravity: return "https://cloudcode-pa.googleapis.com"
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
            return ["gpt-4.1-mini", "gpt-4.1", "gpt-4o-mini", "o4-mini", "gpt-4o-mini-tts", "tts-1", "tts-1-hd"]
        case .anthropic:
            return ["claude-sonnet-4-20250514", "claude-3-7-sonnet-latest", "claude-3-5-haiku-latest"]
        case .gemini:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash", "gemini-2.5-flash-preview-tts", "gemini-2.5-pro-preview-tts"]
        case .antigravity:
            return ["gemini-2.5-flash", "gemini-2.5-pro", "claude-sonnet-4-5"]
        case .openRouter:
            return ["openrouter/auto", "google/gemini-2.5-flash", "anthropic/claude-sonnet-4", "x-ai/grok-3-mini", "deepseek/deepseek-chat-v3-0324"]
        case .xyris:
            return ["xyris/auto", "xyris/deepseek-v4.1-flash", "xyris/gemini-3.8-flash", "xyris/claude-sonnet-5.5", "tts-1"]
        case .deepSeek:
            return ["deepseek-chat", "deepseek-reasoner"]
        case .groq:
            return ["llama-3.3-70b-versatile", "qwen-qwq-32b", "deepseek-r1-distill-llama-70b", "playai-tts"]
        case .xAI:
            return ["grok-4.6", "grok-3-mini", "grok-3", "grok-tts"]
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
        case .openAI, .openRouter:
            return [.oauthPKCE, .apiKey, .manualBearer]
        case .antigravity:
            return [.oauthPKCE, .manualBearer, .apiKey]
        case .xAI:
            return [.oauthDeviceCode, .oauthPKCE, .apiKey, .manualBearer]
        case .anthropic, .gemini:
            return [.oauthPKCE, .apiKey, .manualBearer]
        case .kimiCode, .githubCopilot:
            return [.oauthDeviceCode, .apiKey, .manualBearer]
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
        case .githubCopilot, .antigravity: return false
        default: return true
        }
    }

    var oauthPreset: OAuthEndpointPreset? {
        switch self {
        case .openAI:
            return OAuthEndpointPreset(
                authorizeURL: AIProviderOAuthSession.chatGPTAuthorizeURL,
                tokenURL: AIProviderOAuthSession.chatGPTTokenURL,
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: AIProviderOAuthSession.chatGPTScopes,
                isOpenRouterCodeExchange: false
            )
        case .openRouter:
            return OAuthEndpointPreset(
                authorizeURL: "https://openrouter.ai/auth",
                tokenURL: "https://openrouter.ai/api/v1/auth/keys",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "",
                isOpenRouterCodeExchange: true
            )
        case .anthropic:
            return OAuthEndpointPreset(
                authorizeURL: "https://auth.claude.com/oauth/authorize",
                tokenURL: "https://auth.claude.com/v1/oauth/token",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "user:profile user:inference",
                isOpenRouterCodeExchange: false
            )
        case .xAI:
            return OAuthEndpointPreset(
                authorizeURL: "https://auth.x.ai/oauth2/authorize",
                tokenURL: "https://auth.x.ai/oauth2/token",
                deviceAuthURL: "https://auth.x.ai/oauth2/device/code",
                defaultClientID: "",
                defaultScope: "openid profile email offline_access",
                isOpenRouterCodeExchange: false
            )
        case .antigravity:
            return OAuthEndpointPreset(
                authorizeURL: "https://accounts.google.com/o/oauth2/v2/auth",
                tokenURL: "https://oauth2.googleapis.com/token",
                deviceAuthURL: nil,
                defaultClientID: "",
                defaultScope: "https://www.googleapis.com/auth/cloud-platform https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/userinfo.profile",
                isOpenRouterCodeExchange: false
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
                defaultScope: "https://www.googleapis.com/auth/generative-language https://www.googleapis.com/auth/userinfo.email",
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
        case .antigravity: raw = "https://aistudio.google.com/apikey"
        case .openRouter: raw = "https://openrouter.ai/keys"
        case .xyris: raw = "https://xyris.space"
        case .deepSeek: raw = "https://platform.deepseek.com/api_keys"
        case .groq: raw = "https://console.groq.com/keys"
        case .xAI: raw = "https://accounts.x.ai"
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
        case .openAI: return "Đăng nhập ChatGPT"
        case .openRouter: return "Đăng nhập OpenRouter"
        case .anthropic: return "Đăng nhập Claude"
        case .xAI: return "Đăng nhập Grok (xAI)"
        case .antigravity: return "Đăng nhập Antigravity"
        case .githubCopilot: return "Đăng nhập GitHub"
        case .gemini: return "Đăng nhập Google AI Studio"
        default: return "Đăng nhập trên Web / App"
        }
    }

    /// Concise, honest OAuth note preserved for transparency.
    var oauthHonestNote: String? {
        switch self {
        case .openAI:
            return "Đăng nhập 1 chạm trực tiếp bằng tài khoản ChatGPT, tự làm mới phiên."
        case .openRouter:
            return "Đăng nhập 1 chạm tự động nhận khóa, dùng được cả Claude, Grok và Gemini."
        case .anthropic:
            return "Hỗ trợ đăng nhập Claude khi có Client ID riêng, hoặc dùng OAuth 1 chạm qua OpenRouter."
        case .xAI:
            return "Hỗ trợ đăng nhập Grok khi có Client ID riêng, hoặc dùng OAuth 1 chạm qua OpenRouter."
        case .antigravity:
            return "Đăng nhập Google với Client ID riêng, hoặc dùng OAuth 1 chạm qua OpenRouter."
        case .gemini:
            return "Dùng Google Client ID riêng hoặc mở AI Studio — sao chép Key rồi quay lại, Meine tự lưu."
        case .githubCopilot:
            return "Tự chép mã thiết bị và mở trang xác thực GitHub."
        case .kimiCode:
            return "Tự chép mã thiết bị và mở trang xác thực Kimi."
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
    var oauthIssuedClientID: String?
    var oauthHostID: String?
    var cloudProjectID: String?
    var oauthGrantedScopes: [String]?
    var accountLabel: String?
    var tokenExpiresAt: Date?
    var createdAt: Date

    private enum CodingKeys: String, CodingKey {
        case id, label, vendor, authMode, isEnabled, baseURL, appendV1Suffix
        case selectedModel, selectedSpeechModel, discoveredModels, customModels
        case azureHeaderMode, customUserAgent, ttsVoiceID
        case oauthAuthorizeURL, oauthTokenURL, oauthDeviceURL, oauthClientID, oauthScope
        case oauthIssuedClientID, oauthHostID, cloudProjectID, oauthGrantedScopes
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
        oauthIssuedClientID: String? = nil,
        oauthHostID: String? = nil,
        cloudProjectID: String? = nil,
        oauthGrantedScopes: [String]? = nil,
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
        self.oauthIssuedClientID = oauthIssuedClientID
        self.oauthHostID = oauthHostID
        self.cloudProjectID = cloudProjectID
        self.oauthGrantedScopes = oauthGrantedScopes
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
        self.oauthIssuedClientID = try c.decodeIfPresent(String.self, forKey: .oauthIssuedClientID)
        self.oauthHostID = try c.decodeIfPresent(String.self, forKey: .oauthHostID)
        self.cloudProjectID = try c.decodeIfPresent(String.self, forKey: .cloudProjectID)
        self.oauthGrantedScopes = try c.decodeIfPresent([String].self, forKey: .oauthGrantedScopes)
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
            return vendor == .openAI || vendor == .openRouter || (!oauthAuthorizeURL.isEmpty && !client.isEmpty)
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
        guard candidate.count >= 20, candidate.count <= 2048 else { return nil }
        if candidate.contains(where: { $0.isWhitespace || $0.isNewline }) { return nil }
        let lower = candidate.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return nil }

        switch vendor {
        case .gemini, .antigravity:
            return (candidate.hasPrefix("AIza") && candidate.count >= 30) || candidate.hasPrefix("ya29.") ? candidate : nil
        case .anthropic:
            return candidate.hasPrefix("sk-ant-") && candidate.count >= 24 ? candidate : nil
        case .openRouter:
            return candidate.hasPrefix("sk-or-") && candidate.count >= 20 ? candidate : nil
        case .groq:
            return candidate.hasPrefix("gsk_") && candidate.count >= 20 ? candidate : nil
        case .xAI:
            return (candidate.hasPrefix("xai-") || candidate.hasPrefix("eyJ")) && candidate.count >= 20 ? candidate : nil
        case .openAI, .deepSeek, .kimiCode, .xyris:
            return (candidate.hasPrefix("sk-") || candidate.hasPrefix("eyJ")) && candidate.count >= 20 ? candidate : nil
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
            if candidate.hasPrefix("sk-") || candidate.hasPrefix("AIza") || candidate.hasPrefix("gsk_") || candidate.hasPrefix("ya29.") { return candidate }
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
    var idToken: String

    init(apiKey: String = "", accessToken: String = "", refreshToken: String = "", idToken: String = "") {
        self.apiKey = apiKey
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
    }

    private enum CodingKeys: String, CodingKey {
        case apiKey, accessToken, refreshToken, idToken
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken) ?? ""
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken) ?? ""
        idToken = try c.decodeIfPresent(String.self, forKey: .idToken) ?? ""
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

// MARK: - RFC 7636 PKCE, JWT Account Decoder, OIDC Discovery & Loopback OAuth Bridge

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

enum OAuthJWTHelper {
    /// Decodes the Base64URL JSON payload of a JWT (`id_token` or OIDC token) without logging secrets.
    static func decodePayload(from jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = b64.count % 4
        if remainder > 0 {
            b64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }

    static func extractAccountLabel(from jwt: String) -> String? {
        guard let payload = decodePayload(from: jwt) else { return nil }
        if let email = payload["email"] as? String, !email.isEmpty { return email }
        if let name = payload["name"] as? String, !name.isEmpty { return name }
        if let preferred = payload["preferred_username"] as? String, !preferred.isEmpty { return preferred }
        return nil
    }
}

enum OIDCDiscoveryClient {
    struct Configuration: Equatable, Sendable {
        var authorizationEndpoint: String?
        var tokenEndpoint: String?
        var deviceAuthorizationEndpoint: String?
    }

    static func parse(_ data: Data) -> Configuration? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return Configuration(
            authorizationEndpoint: obj["authorization_endpoint"] as? String,
            tokenEndpoint: obj["token_endpoint"] as? String,
            deviceAuthorizationEndpoint: obj["device_authorization_endpoint"] as? String
        )
    }

    static func fetch(issuer: String) async throws -> Configuration {
        let clean = issuer.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(clean)/.well-known/openid-configuration") else {
            throw AIGatewayError.transport("Issuer OIDC không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let cfg = parse(data) else {
            throw AIGatewayError.transport("Không tải được cấu hình OIDC (HTTP \(code)).")
        }
        return cfg
    }
}

/// Lightweight in-process `127.0.0.1` loopback HTTP listener (`Network.NWListener`) that captures
/// OAuth loopback redirects (`http://127.0.0.1:<port>/auth/callback`) inside iOS and immediately
/// bounces them via `HTTP 302 -> meine://oauth/callback?<query>` so `ASWebAuthenticationSession`
/// dismisses automatically with zero copy-paste!
final class LocalLoopbackOAuthServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.meine.oauth.loopback")
    private let lock = NSLock()
    private var listener: NWListener?
    private let expectedPath: String
    private let callbackScheme: String
    private(set) var boundPort: UInt16 = 0

    init(expectedPath: String = "/auth/callback", callbackScheme: String = "meine") {
        self.expectedPath = expectedPath
        self.callbackScheme = callbackScheme
    }

    deinit {
        stop()
    }

    /// Parses the HTTP request target line (`GET /auth/callback?code=... HTTP/1.1`) and builds the
    /// custom-scheme redirect URL (`meine://oauth/callback?code=...`) if the path matches `expectedPath`.
    static func bridgeRedirectURL(from rawHTTPRequest: String, expectedPath: String, callbackScheme: String) -> String? {
        guard let firstLine = rawHTTPRequest.components(separatedBy: "\r\n").first ?? rawHTTPRequest.components(separatedBy: "\n").first else {
            return nil
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let target = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(target)") else { return nil }
        let normalizedTarget = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedExpected = expectedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard normalizedTarget == normalizedExpected else { return nil }
        let query = comps.percentEncodedQuery ?? ""
        return query.isEmpty ? "\(callbackScheme)://oauth/callback" : "\(callbackScheme)://oauth/callback?\(query)"
    }

    func start(preferredPort: UInt16? = nil) async throws -> UInt16 {
        if let preferredPort, let port = try? await startOn(port: NWEndpoint.Port(rawValue: preferredPort)) {
            return port
        }
        return try await startOn(port: .any)
    }

    private final class OncePortContinuation: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<UInt16, Error>?

        init(_ continuation: CheckedContinuation<UInt16, Error>) {
            self.continuation = continuation
        }

        func resume(with result: Result<UInt16, Error>) {
            lock.lock()
            let cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }
    }

    private func startOn(port: NWEndpoint.Port?) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredInterfaceType = .loopback
        let nwListener = try NWListener(using: params, on: port ?? .any)

        // Retain nwListener strongly before starting so Release (-Osize) ARC cannot
        // release it while startOn suspends waiting for `.ready`.
        lock.lock()
        let previous = listener
        listener = nwListener
        lock.unlock()
        previous?.stateUpdateHandler = nil
        previous?.newConnectionHandler = nil
        previous?.cancel()

        let readyPort: UInt16 = try await withCheckedThrowingContinuation { cont in
            let once = OncePortContinuation(cont)

            nwListener.stateUpdateHandler = { [weak self, weak nwListener] state in
                switch state {
                case .ready:
                    if let activeListener = nwListener, let assigned = activeListener.port?.rawValue, assigned > 0 {
                        self?.lock.lock()
                        self?.boundPort = assigned
                        self?.listener = activeListener
                        self?.lock.unlock()
                        once.resume(with: .success(assigned))
                    } else {
                        self?.clearListenerIfMatching(nwListener)
                        nwListener?.cancel()
                        once.resume(with: .failure(AIGatewayError.transport("Không mở được cổng loopback nội bộ.")))
                    }
                case .failed(let err):
                    self?.clearListenerIfMatching(nwListener)
                    nwListener?.cancel()
                    once.resume(with: .failure(err))
                case .cancelled:
                    self?.clearListenerIfMatching(nwListener)
                    once.resume(with: .failure(AIGatewayError.transport("Phiên loopback OAuth đã đóng.")))
                default:
                    break
                }
            }

            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handle(connection: conn)
            }
            nwListener.start(queue: queue)
        }
        return readyPort
    }

    private func clearListenerIfMatching(_ candidate: NWListener?) {
        guard let candidate else { return }
        lock.lock()
        if listener === candidate {
            listener = nil
        }
        lock.unlock()
    }

    private func handle(connection: NWConnection) {
        let expected = expectedPath
        let scheme = callbackScheme
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
            let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let response: String
            if let bounce = Self.bridgeRedirectURL(from: raw, expectedPath: expected, callbackScheme: scheme) {
                response = "HTTP/1.1 302 Found\r\nLocation: \(bounce)\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
            } else {
                response = "HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n"
            }
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    func stop() {
        lock.lock()
        let active = listener
        listener = nil
        lock.unlock()
        active?.stateUpdateHandler = nil
        active?.newConnectionHandler = nil
        active?.cancel()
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
            throw AIGatewayError.transport("Thiếu đường dẫn xác thực hoặc Client ID.")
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
            throw AIGatewayError.transport("Yêu cầu mã đăng nhập thất bại (HTTP \(code)).")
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

// MARK: - ASWebAuthenticationSession OAuth 2.0 PKCE + Loopback Controller

struct OAuthSignInResult: Equatable, Sendable {
    var secret: AIProviderSecret
    var expiresAt: Date?
    var issuedClientID: String?
    var accountLabel: String?
    var grantedScopes: [String]?
    var cloudProjectID: String?
}

@MainActor
final class AIProviderOAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = AIProviderOAuthSession()
    nonisolated static let callbackScheme = "meine"
    nonisolated static let callbackURL = "meine://oauth/callback"
    nonisolated static let chatGPTDynamicClientID = "dynamic_agent_client"
    nonisolated static let chatGPTAuthorizeURL = "https://auth.openai.com/api/accounts/authorize"
    nonisolated static let chatGPTTokenURL = "https://auth.openai.com/api/accounts/oauth/token"
    nonisolated static let chatGPTResource = "https://api.openai.com/v1"
    nonisolated static let chatGPTScopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"

    private var activeSession: ASWebAuthenticationSession?
    private var inFlightRefreshes: [String: Task<(secret: AIProviderSecret, expiresAt: Date?)?, Error>] = [:]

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
        return ASPresentationAnchor(frame: UIScreen.main.bounds)
    }

    struct ResolvedOAuthRedirect: Equatable, Sendable {
        var callbackScheme: String
        var redirectURI: String
        var isGoogle: Bool
    }

    /// Computes the exact OAuth callback scheme & redirect URI.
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

    /// Builds the official OpenAI "Sign in with ChatGPT" OSS dynamic-client authorization URL (PKCE S256 + 127.0.0.1 loopback).
    nonisolated static func buildChatGPTAuthorizeURL(
        issuedClientID: String?,
        hostID: String,
        redirectURI: String,
        state: String,
        nonce: String,
        codeChallenge: String,
        idTokenHint: String? = nil,
        loginHint: String? = nil
    ) -> URL? {
        guard var comps = URLComponents(string: chatGPTAuthorizeURL) else { return nil }
        let isNewRegistration = (issuedClientID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var items: [URLQueryItem] = [
            URLQueryItem(name: "client_id", value: isNewRegistration ? chatGPTDynamicClientID : (issuedClientID ?? chatGPTDynamicClientID)),
            URLQueryItem(name: "ext_agent_host_id", value: hostID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: chatGPTScopes),
            URLQueryItem(name: "resource", value: chatGPTResource),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: codeChallenge)
        ]
        if isNewRegistration {
            items.insert(URLQueryItem(name: "agent_name_hint", value: "Meine"), at: 1)
        } else {
            if let hint = idTokenHint, !hint.isEmpty {
                items.append(URLQueryItem(name: "id_token_hint", value: hint))
            }
            if let email = loginHint, !email.isEmpty {
                items.append(URLQueryItem(name: "login_hint", value: email))
            }
        }
        comps.queryItems = items
        return comps.url
    }

    func signInPKCE(for instance: AIProviderInstance) async throws -> OAuthSignInResult {
        if instance.vendor == .openAI {
            return try await signInChatGPT(for: instance)
        }
        if instance.vendor == .openRouter || instance.oauthAuthorizeURL.contains("openrouter.ai") {
            return try await signInOpenRouter(for: instance)
        }
        return try await signInStandardPKCE(for: instance)
    }

    /// Official OpenAI Sign in with ChatGPT (OSS dynamic_agent_client + 127.0.0.1 loopback -> meine:// bridge).
    private func signInChatGPT(for instance: AIProviderInstance) async throws -> OAuthSignInResult {
        let server = LocalLoopbackOAuthServer(expectedPath: "/auth/callback", callbackScheme: Self.callbackScheme)
        let port = try await server.start(preferredPort: 1455)
        defer { server.stop() }

        let redirectURI = "http://127.0.0.1:\(port)/auth/callback"
        let (verifier, challenge) = PKCEHelper.generatePair()
        let expectedState = String(PKCEHelper.generatePair().verifier.prefix(24))
        let nonce = String(PKCEHelper.generatePair().verifier.prefix(24))
        let hostID = (instance.oauthHostID?.isEmpty == false)
            ? instance.oauthHostID!
            : "urn:uuid:\(UUID().uuidString.lowercased())"
        let existingSecret = AIProviderSecretVault.load(instanceID: instance.id)
        let savedIssuedID = instance.oauthIssuedClientID?.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let authURL = Self.buildChatGPTAuthorizeURL(
            issuedClientID: savedIssuedID,
            hostID: hostID,
            redirectURI: redirectURI,
            state: expectedState,
            nonce: nonce,
            codeChallenge: challenge,
            idTokenHint: existingSecret.idToken.isEmpty ? nil : existingSecret.idToken,
            loginHint: instance.accountLabel
        ) else {
            throw AIGatewayError.transport("Không tạo được đường dẫn đăng nhập ChatGPT.")
        }

        let callback = try await runWebAuthSession(url: authURL, callbackScheme: Self.callbackScheme)
        let queryItems = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []

        let returnedState = queryItems.first(where: { $0.name == "state" })?.value
        guard returnedState == expectedState else {
            throw AIGatewayError.transport("Phiên đăng nhập ChatGPT không hợp lệ, vui lòng thử lại.")
        }
        if let err = queryItems.first(where: { $0.name == "error" })?.value, !err.isEmpty {
            let desc = queryItems.first(where: { $0.name == "error_description" })?.value ?? err
            throw AIGatewayError.transport("ChatGPT từ chối cấp quyền: \(desc)")
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AIGatewayError.transport("Không nhận được mã ủy quyền từ ChatGPT.")
        }

        let returnedClientID = queryItems.first(where: { $0.name == "client_id" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveClientID: String
        if let saved = savedIssuedID, !saved.isEmpty {
            if let returned = returnedClientID, !returned.isEmpty, returned != saved {
                throw AIGatewayError.transport("Client ID trả về không khớp phiên đăng ký trước.")
            }
            effectiveClientID = saved
        } else if let returned = returnedClientID, !returned.isEmpty, returned != Self.chatGPTDynamicClientID {
            effectiveClientID = returned
        } else {
            throw AIGatewayError.transport("Đăng ký ChatGPT chưa trả về client_id hợp lệ.")
        }

        guard let tokenURL = URL(string: Self.chatGPTTokenURL) else {
            throw AIGatewayError.transport("Token URL của OpenAI không hợp lệ.")
        }
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "client_id", value: effectiveClientID),
            URLQueryItem(name: "code_verifier", value: verifier),
            URLQueryItem(name: "resource", value: Self.chatGPTResource)
        ]
        req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(httpCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String, !access.isEmpty else {
            throw AIGatewayError.transport("Đổi mã ChatGPT thất bại (HTTP \(httpCode)).")
        }

        let refresh = (obj["refresh_token"] as? String) ?? ""
        let idToken = (obj["id_token"] as? String) ?? ""
        if !idToken.isEmpty,
           let payload = OAuthJWTHelper.decodePayload(from: idToken),
           let returnedNonce = payload["nonce"] as? String,
           !returnedNonce.isEmpty,
           returnedNonce != nonce {
            throw AIGatewayError.transport("Phiên xác thực ChatGPT không khớp nonce, vui lòng đăng nhập lại.")
        }
        let expiresSec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
        let exp = expiresSec.map { Date().addingTimeInterval($0) }
        let scopeRaw = (obj["scope"] as? String) ?? ""
        let scopes = scopeRaw.split(separator: " ").map(String.init)
        let account = OAuthJWTHelper.extractAccountLabel(from: idToken.isEmpty ? access : idToken)

        return OAuthSignInResult(
            secret: AIProviderSecret(accessToken: access, refreshToken: refresh, idToken: idToken),
            expiresAt: exp,
            issuedClientID: effectiveClientID,
            accountLabel: account,
            grantedScopes: scopes.isEmpty ? nil : scopes
        )
    }

    /// Official OpenRouter zero-config OAuth PKCE using local loopback callback + CSRF state.
    private func signInOpenRouter(for instance: AIProviderInstance) async throws -> OAuthSignInResult {
        let server = LocalLoopbackOAuthServer(expectedPath: "/callback", callbackScheme: Self.callbackScheme)
        let port = try await server.start(preferredPort: nil)
        defer { server.stop() }

        let loopbackURL = "http://localhost:\(port)/callback"
        let (verifier, challenge) = PKCEHelper.generatePair()
        let expectedState = String(PKCEHelper.generatePair().verifier.prefix(24))

        guard var comps = URLComponents(string: "https://openrouter.ai/auth") else {
            throw AIGatewayError.transport("URL OpenRouter không hợp lệ.")
        }
        comps.queryItems = [
            URLQueryItem(name: "callback_url", value: loopbackURL),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "key_label", value: "Meine iOS"),
            URLQueryItem(name: "state", value: expectedState)
        ]
        guard let authURL = comps.url else {
            throw AIGatewayError.transport("Không tạo được đường dẫn xác thực OpenRouter.")
        }

        let callback = try await runWebAuthSession(url: authURL, callbackScheme: Self.callbackScheme)
        let queryItems = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let returnedState = queryItems.first(where: { $0.name == "state" })?.value, !returnedState.isEmpty {
            guard returnedState == expectedState else {
                throw AIGatewayError.transport("Phiên đăng nhập OpenRouter không khớp, vui lòng thử lại.")
            }
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AIGatewayError.transport("OpenRouter không trả về mã xác thực.")
        }

        guard let tokenURL = URL(string: "https://openrouter.ai/api/v1/auth/keys") else {
            throw AIGatewayError.transport("Token URL không hợp lệ.")
        }
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode([
            "code": code,
            "code_verifier": verifier,
            "code_challenge_method": "S256"
        ])

        let (data, resp) = try await URLSession.shared.data(for: req)
        let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(httpCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let permanentKey = obj["key"] as? String, !permanentKey.isEmpty else {
            throw AIGatewayError.transport("Đổi mã OpenRouter thất bại (HTTP \(httpCode)).")
        }

        return OAuthSignInResult(
            secret: AIProviderSecret(apiKey: permanentKey),
            expiresAt: nil,
            accountLabel: "OpenRouter OAuth"
        )
    }

    /// Standard RFC 7636 PKCE OAuth for Google Antigravity, Google Gemini, Claude Platform, Grok, and Custom OAuth apps.
    private func signInStandardPKCE(for instance: AIProviderInstance) async throws -> OAuthSignInResult {
        let authBase = instance.oauthAuthorizeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokenBase = instance.oauthTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanClientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: authBase), !authBase.isEmpty, !tokenBase.isEmpty else {
            throw AIGatewayError.transport("Thiếu Authorize URL hoặc Token URL cho OAuth.")
        }
        guard !cleanClientID.isEmpty else {
            throw AIGatewayError.transport("Nhập OAuth Client ID trong phần Cấu hình OAuth & nâng cao, hoặc dùng OAuth 1 chạm qua OpenRouter.")
        }

        let resolved = Self.resolvedRedirect(authURL: authBase, clientID: cleanClientID)
        let useLoopback = !resolved.isGoogle || instance.vendor == .antigravity
        var server: LocalLoopbackOAuthServer?
        let redirectURI: String
        let activeScheme: String

        if useLoopback {
            let path = instance.vendor == .antigravity ? "/oauth-callback" : "/callback"
            let s = LocalLoopbackOAuthServer(expectedPath: path, callbackScheme: Self.callbackScheme)
            let port = try await s.start(preferredPort: instance.vendor == .antigravity ? 51121 : nil)
            server = s
            redirectURI = "http://127.0.0.1:\(port)\(path)"
            activeScheme = Self.callbackScheme
        } else {
            redirectURI = resolved.redirectURI
            activeScheme = resolved.callbackScheme
        }
        defer { server?.stop() }

        let (verifier, challenge) = PKCEHelper.generatePair()
        let expectedState = String(PKCEHelper.generatePair().verifier.prefix(24))

        var items = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: cleanClientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: instance.oauthScope),
            URLQueryItem(name: "state", value: expectedState),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        if resolved.isGoogle {
            items.append(URLQueryItem(name: "access_type", value: "offline"))
            items.append(URLQueryItem(name: "prompt", value: "consent"))
        }
        comps.queryItems = items
        guard let authURL = comps.url else {
            throw AIGatewayError.transport("Không tạo được đường dẫn xác thực OAuth.")
        }

        let callback = try await runWebAuthSession(url: authURL, callbackScheme: activeScheme)
        let queryItems = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let returnedState = queryItems.first(where: { $0.name == "state" })?.value
        guard returnedState == expectedState else {
            throw AIGatewayError.transport("Phiên đăng nhập không hợp lệ, vui lòng thử lại.")
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            let errMsg = queryItems.first(where: { $0.name == "error_description" || $0.name == "error" })?.value
            throw AIGatewayError.transport(errMsg ?? "Không nhận được mã ủy quyền OAuth.")
        }

        guard let tokenURL = URL(string: tokenBase) else {
            throw AIGatewayError.transport("Token URL không hợp lệ.")
        }
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "client_id", value: cleanClientID),
            URLQueryItem(name: "code_verifier", value: verifier)
        ]
        req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(httpCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String, !access.isEmpty else {
            throw AIGatewayError.transport("Đổi mã OAuth thất bại (HTTP \(httpCode)).")
        }

        let refresh = (obj["refresh_token"] as? String) ?? ""
        let idToken = (obj["id_token"] as? String) ?? ""
        let expiresSec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
        let exp = expiresSec.map { Date().addingTimeInterval($0) }
        var email = OAuthJWTHelper.extractAccountLabel(from: idToken)
        var projectID = instance.cloudProjectID

        if instance.vendor == .antigravity || resolved.isGoogle {
            if email == nil {
                email = await fetchGoogleEmail(accessToken: access)
            }
            if instance.vendor == .antigravity, (projectID ?? "").isEmpty {
                projectID = await fetchAntigravityProjectID(accessToken: access)
            }
        }

        return OAuthSignInResult(
            secret: AIProviderSecret(accessToken: access, refreshToken: refresh, idToken: idToken),
            expiresAt: exp,
            accountLabel: email,
            cloudProjectID: projectID
        )
    }

    /// Deduplicated OAuth token refresh per `instance.id` (prevents rotating refresh_token races) with transparent revocation errors.
    func refreshTokenIfNeeded(for instance: AIProviderInstance, secret: AIProviderSecret) async throws -> (secret: AIProviderSecret, expiresAt: Date?)? {
        guard instance.authMode == .oauthPKCE || instance.authMode == .oauthDeviceCode else { return nil }
        guard let exp = instance.tokenExpiresAt, exp.timeIntervalSinceNow < 300 else { return nil }
        let refresh = secret.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !refresh.isEmpty else { return nil }

        if let existing = inFlightRefreshes[instance.id] {
            return try await existing.value
        }

        let task = Task<(secret: AIProviderSecret, expiresAt: Date?)?, Error> {
            let tokenURLStr = instance.vendor == .openAI ? Self.chatGPTTokenURL : instance.oauthTokenURL
            guard let tokenURL = URL(string: tokenURLStr.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            let clientID = (instance.oauthIssuedClientID?.isEmpty == false ? instance.oauthIssuedClientID! : instance.oauthClientID)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clientID.isEmpty else { return nil }

            var req = URLRequest(url: tokenURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var form = URLComponents()
            var items = [
                URLQueryItem(name: "grant_type", value: "refresh_token"),
                URLQueryItem(name: "refresh_token", value: refresh),
                URLQueryItem(name: "client_id", value: clientID)
            ]
            if instance.vendor == .openAI {
                items.append(URLQueryItem(name: "resource", value: Self.chatGPTResource))
            }
            form.queryItems = items
            req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 400 || code == 401 {
                throw AIGatewayError.httpError(code, "Phiên \(instance.vendor.displayName) đã hết hạn hoặc bị thu hồi — hãy đăng nhập lại.")
            }
            guard (200..<300).contains(code),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let newAccess = obj["access_token"] as? String, !newAccess.isEmpty else {
                return nil
            }
            var updated = secret
            updated.accessToken = newAccess
            if let newRefresh = obj["refresh_token"] as? String, !newRefresh.isEmpty {
                updated.refreshToken = newRefresh
            }
            if let newID = obj["id_token"] as? String, !newID.isEmpty {
                updated.idToken = newID
            }
            let sec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
            return (updated, sec.map { Date().addingTimeInterval($0) })
        }

        inFlightRefreshes[instance.id] = task
        defer { inFlightRefreshes[instance.id] = nil }
        return try await task.value
    }

    private func runWebAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { url, error in
                Task { @MainActor in self.activeSession = nil }
                if let error {
                    cont.resume(throwing: error)
                    return
                }
                guard let url else {
                    cont.resume(throwing: AIGatewayError.transport("Không nhận được phản hồi đăng nhập."))
                    return
                }
                cont.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                cont.resume(throwing: AIGatewayError.transport("Không mở được phiên đăng nhập trình duyệt."))
            }
        }
    }

    private func fetchGoogleEmail(accessToken: String) async -> String? {
        guard let url = URL(string: "https://www.googleapis.com/oauth2/v1/userinfo?alt=json") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["email"] as? String
    }

    private func fetchAntigravityProjectID(accessToken: String) async -> String? {
        guard let url = URL(string: "https://cloudcode-pa.googleapis.com/v1internal:loadCodeAssist") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("antigravity", forHTTPHeaderField: "User-Agent")
        req.setValue("google-cloud-sdk vscode_cloudshelleditor/0.1", forHTTPHeaderField: "X-Goog-Api-Client")
        req.httpBody = Data(#"{"metadata":{"ideType":"ANTIGRAVITY","platform":"PLATFORM_UNSPECIFIED","pluginType":"GEMINI"}}"#.utf8)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["cloudaicompanionProject"] as? String
    }
}

// MARK: - Live Model Discovery (/v1/models, OpenAI SIWC, Antigravity, Anthropic, Gemini)

enum AIModelDiscovery {
    static func fetchModels(for instance: AIProviderInstance, secret: AIProviderSecret) async throws -> [String] {
        let base = instance.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { throw AIGatewayError.transport("Chưa nhập Base URL.") }

        let credential = secret.effectiveCredential(for: instance.authMode)
        if instance.vendor == .antigravity && base.lowercased().contains("cloudcode-pa.googleapis.com") {
            return try await fetchAntigravityModels(base: base, accessToken: credential, projectID: instance.cloudProjectID ?? "default")
        }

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
            case .gemini, .antigravity:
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
                if let visibility = item["visibility"] as? String, visibility != "list" {
                    return nil
                }
                if let slug = item["slug"] as? String, !slug.isEmpty { return slug }
                guard let raw = item["name"] as? String ?? item["id"] as? String else { return nil }
                return raw.hasPrefix("models/") ? String(raw.dropFirst(7)) : raw
            }
        }
        return Array(Set(ids)).sorted()
    }

    private static func fetchAntigravityModels(base: String, accessToken: String, projectID: String) async throws -> [String] {
        guard let url = URL(string: "\(base)/v1internal:fetchAvailableModels") else {
            throw AIGatewayError.transport("URL Antigravity không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("antigravity", forHTTPHeaderField: "User-Agent")
        req.setValue("google-cloud-sdk vscode_cloudshelleditor/0.1", forHTTPHeaderField: "X-Goog-Api-Client")
        req.httpBody = try JSONEncoder().encode(["project": projectID])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw AIGatewayError.unauthorized(http: code) }
        if code == 429 { throw AIGatewayError.rateLimited(http: 429) }
        guard (200..<300).contains(code),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let map = root["models"] as? [String: Any] else {
            throw AIGatewayError.transport("Không tải được danh sách model Antigravity (HTTP \(code)).")
        }
        return Array(map.keys).sorted()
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

    private var oauthAccountVendors: [AIProviderVendor] {
        [.openAI, .openRouter, .xAI, .anthropic, .antigravity, .githubCopilot]
    }

    private var cloudVendors: [AIProviderVendor] {
        [.gemini, .deepSeek, .groq, .kimiCode, .xyris]
    }

    private var voiceAndLocalVendors: [AIProviderVendor] {
        [.elevenLabs, .azureSpeech, .ollamaLocal, .localTTS, .customOpenAI]
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Đăng nhập tài khoản OAuth") {
                    ForEach(oauthAccountVendors) { vendor in
                        vendorRow(vendor)
                    }
                }
                Section("Google & Nhà cung cấp khác") {
                    ForEach(cloudVendors) { vendor in
                        vendorRow(vendor)
                    }
                }
                Section("Giọng nói & Máy chủ cục bộ") {
                    ForEach(voiceAndLocalVendors) { vendor in
                        vendorRow(vendor)
                    }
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
                    .frame(width: 38, height: 38)
                    .background(app.theme.chipUnselectedFill, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.chipBorderColor, lineWidth: app.theme.uiTemplate.borderWidth)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(vendor.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if vendor.supportsZeroConfigOAuth {
                            Text("OAuth")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(app.theme.filledAccentInkColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(app.theme.filledAccentColor, in: Capsule())
                        }
                        if previewInstance.hasSpeechCapability {
                            Text("TTS")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(app.theme.chipUnselectedFill, in: Capsule())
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
            // 1. Account & Real OAuth Sign-In
            Section {
                if isConfigured {
                    let secret = AIProviderSecretVault.load(instanceID: draft.id)
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(app.theme.successColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.accountLabel?.isEmpty == false ? (draft.accountLabel ?? "Đã kết nối") : "Đã kết nối")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(draft.authMode == .keyless ? "Mạng cục bộ" : secret.maskedPreview(for: draft.authMode))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if let exp = draft.tokenExpiresAt {
                                    Text(exp > Date() ? "· OAuth hợp lệ" : "· Tự làm mới")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(exp > Date() ? app.theme.successColor : app.theme.warningColor)
                                }
                            }
                        }
                        Spacer()
                        if draft.authMode != .keyless {
                            Button("Đăng xuất") {
                                signOutAccount()
                            }
                            .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                        }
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
                                Image(systemName: draft.canAutoLaunchWebOAuth ? "person.badge.key.fill" : "safari.fill")
                            }
                            Text(isConfigured ? "Đăng nhập lại tài khoản" : draft.vendor.webLoginButtonTitle)
                        }
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                    .disabled(oauthBusy)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                    if !draft.canAutoLaunchWebOAuth, let portalURL = draft.vendor.webLoginPortalURL {
                        Button {
                            HapticTap.light()
                            awaitingExternalPortalReturn = true
                            openURL(portalURL)
                        } label: {
                            Label("Mở bằng Safari / App ngoài", systemImage: "arrow.up.right.square")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary))
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                    // For providers whose official API OAuth requires a registered Client ID (Grok / Claude / Antigravity / Gemini),
                    // offer an instant 1-tap OpenRouter OAuth bridge (zero Client ID needed) that unlocks the same models immediately.
                    if draft.vendor.suggestsOpenRouterOAuthBridge && !draft.canAutoLaunchWebOAuth && !isConfigured {
                        Button {
                            HapticTap.light()
                            switchToOpenRouterOneTapOAuth()
                        } label: {
                            Label("OAuth 1 chạm qua OpenRouter", systemImage: "arrow.triangle.branch")
                        }
                        .buttonStyle(MeineButtonStyle(.subtle))
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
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
                    .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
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

            // 3. Collapsed Manual / Advanced OAuth & API Config
            Section {
                DisclosureGroup("Cấu hình OAuth & nâng cao", isExpanded: $showManualConfig) {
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
                        SecureField("Token xác thực", text: $bearerDraft)
                            .font(.system(.body, design: .monospaced))
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    case .oauthPKCE:
                        if draft.vendor != .openRouter && draft.vendor != .openAI {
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
                            if !draft.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    Task { await runPKCELogin() }
                                } label: {
                                    Label("Đăng nhập OAuth", systemImage: "person.badge.key.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary))
                            }
                        }
                        if draft.vendor == .antigravity {
                            TextField("Google Cloud Project ID (tùy chọn)", text: Binding(
                                get: { draft.cloudProjectID ?? "" },
                                set: { draft.cloudProjectID = $0.isEmpty ? nil : $0 }
                            ))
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
                        TextField("OAuth Client ID", text: $draft.oauthClientID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if draft.vendor == .xAI {
                            Button {
                                Task { await discoverXAIEndpoints() }
                            } label: {
                                Label("Tự nạp cấu hình xAI", systemImage: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                        if !draft.oauthDeviceURL.isEmpty && !draft.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                saveChanges()
                                activeSheet = .deviceLogin
                            } label: {
                                Label("Đăng nhập bằng mã thiết bị", systemImage: "qrcode")
                            }
                            .buttonStyle(MeineButtonStyle(.primary))
                        }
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
                    if let email = OAuthJWTHelper.extractAccountLabel(from: secret.idToken.isEmpty ? secret.accessToken : secret.idToken) {
                        draft.accountLabel = email
                    }
                    saveChanges()
                    statusError = false
                    statusBanner = "Đã đăng nhập tài khoản thành công."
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
        } else if draft.vendor == .openAI {
            draft.authMode = .oauthPKCE
            saveChanges()
            Task { await runPKCELogin() }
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

    private func switchToOpenRouterOneTapOAuth() {
        let preferredModel: String
        switch draft.vendor {
        case .anthropic: preferredModel = "anthropic/claude-sonnet-4"
        case .xAI: preferredModel = "x-ai/grok-3-mini"
        case .gemini, .antigravity: preferredModel = "google/gemini-2.5-flash"
        default: preferredModel = "openrouter/auto"
        }
        draft.vendor = .openRouter
        draft.authMode = .oauthPKCE
        draft.baseURL = AIProviderVendor.openRouter.defaultBaseURL
        draft.oauthAuthorizeURL = AIProviderVendor.openRouter.oauthPreset?.authorizeURL ?? "https://openrouter.ai/auth"
        draft.oauthTokenURL = AIProviderVendor.openRouter.oauthPreset?.tokenURL ?? "https://openrouter.ai/api/v1/auth/keys"
        draft.selectedModel = preferredModel
        draft.label = "OpenRouter (\(preferredModel.split(separator: "/").last.map(String.init) ?? "OAuth"))"
        saveChanges()
        Task { await runPKCELogin() }
    }

    private func discoverXAIEndpoints() async {
        statusError = false
        statusBanner = "Đang tải cấu hình OIDC xAI…"
        if let doc = try? await OIDCDiscoveryClient.fetch(issuer: "https://auth.x.ai") {
            if let dev = doc.deviceAuthorizationEndpoint { draft.oauthDeviceURL = dev }
            if let tok = doc.tokenEndpoint { draft.oauthTokenURL = tok }
            if let auth = doc.authorizationEndpoint { draft.oauthAuthorizeURL = auth }
            saveChanges()
            statusBanner = "Đã nạp cấu hình OIDC của xAI."
        } else {
            statusError = true
            statusBanner = "Không tải được cấu hình OIDC từ auth.x.ai."
        }
    }

    private func signOutAccount() {
        HapticTap.light()
        AIProviderSecretVault.save(AIProviderSecret(), instanceID: draft.id)
        apiKeyDraft = ""
        bearerDraft = ""
        draft.accountLabel = nil
        draft.tokenExpiresAt = nil
        draft.oauthGrantedScopes = nil
        saveChanges()
        statusError = false
        statusBanner = "Đã đăng xuất tài khoản."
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
        if draft.vendor == .openAI && (draft.oauthHostID ?? "").isEmpty {
            draft.oauthHostID = "urn:uuid:\(UUID().uuidString.lowercased())"
        }
        saveChanges()
        oauthBusy = true
        statusError = false
        defer { oauthBusy = false }
        do {
            let result = try await AIProviderOAuthSession.shared.signInPKCE(for: draft)
            AIProviderSecretVault.save(result.secret, instanceID: draft.id)
            apiKeyDraft = result.secret.apiKey
            bearerDraft = result.secret.accessToken
            draft.tokenExpiresAt = result.expiresAt
            if let issued = result.issuedClientID, !issued.isEmpty {
                draft.oauthIssuedClientID = issued
            }
            if let email = result.accountLabel, !email.isEmpty {
                draft.accountLabel = email
            }
            if let scopes = result.grantedScopes, !scopes.isEmpty {
                draft.oauthGrantedScopes = scopes
            }
            if let proj = result.cloudProjectID, !proj.isEmpty {
                draft.cloudProjectID = proj
            }
            saveChanges()
            HapticTap.success()
            statusBanner = result.accountLabel.map { "Đã đăng nhập \($0)." } ?? "Đã đăng nhập thành công."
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
            var secret = AIProviderSecretVault.load(instanceID: draft.id)
            if let refreshed = try? await AIProviderOAuthSession.shared.refreshTokenIfNeeded(for: draft, secret: secret) {
                secret = refreshed.secret
                AIProviderSecretVault.save(secret, instanceID: draft.id)
                draft.tokenExpiresAt = refreshed.expiresAt
                saveChanges()
            }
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
        let currentSecret = AIProviderSecretVault.load(instanceID: draft.id)
        if let refreshed = try? await AIProviderOAuthSession.shared.refreshTokenIfNeeded(for: draft, secret: currentSecret) {
            AIProviderSecretVault.save(refreshed.secret, instanceID: draft.id)
            draft.tokenExpiresAt = refreshed.expiresAt
            saveChanges()
        }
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
                            }
                            .buttonStyle(MeineButtonStyle(.secondary))

                            if let url = URL(string: auth.openURL),
                               let safeItem = SafariURLItem(validatedURL: url) {
                                Button {
                                    UIPasteboard.general.string = auth.userCode
                                    HapticTap.light()
                                    safariItem = safeItem
                                } label: {
                                    Label("Mở web", systemImage: "safari.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary))
                            }
                        }

                        if let url = URL(string: auth.openURL) {
                            Button {
                                UIPasteboard.general.string = auth.userCode
                                openURL(url)
                            } label: {
                                Label("Mở bằng App / Safari ngoài", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(MeineButtonStyle(.subtle))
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

