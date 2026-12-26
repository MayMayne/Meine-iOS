import Combine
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
    case localOnDevice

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
        case .localOnDevice: return "AI Cục bộ (Offline)"
        }
    }

    var subtitle: String {
        switch self {
        case .openAI: return "OAuth · GPT & TTS"
        case .anthropic: return "Claude Sonnet / Opus"
        case .gemini: return "Gemini 2.5 & Gemini TTS"
        case .antigravity: return "Gemini & Claude"
        case .openRouter: return "OAuth · Đa model"
        case .xyris: return "Đa model chuẩn OpenAI"
        case .deepSeek: return "DeepSeek Chat / Reasoner"
        case .groq: return "Llama · Qwen · PlayAI TTS"
        case .xAI: return "Grok 4 / 3 & xAI TTS"
        case .kimiCode: return "Đăng nhập mã / API Key"
        case .githubCopilot: return "Đăng nhập GitHub"
        case .ollamaLocal: return "Mạng LAN · Không cần khóa"
        case .customOpenAI: return "Relay hoặc máy chủ riêng"
        case .elevenLabs: return "Giọng nói đa ngôn ngữ"
        case .azureSpeech: return "Giọng Việt Hoài My / Nam Minh"
        case .localTTS: return "Kokoro / Piper / XTTS mạng LAN"
        case .localOnDevice: return "TTSVN, VieNeu-TTS v3 & KorvaTTS chạy trực tiếp trên máy"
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
        case .localOnDevice: return "cpu.fill"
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
        case .localOnDevice: return "#059669"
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
        case .localOnDevice: return .localOnDevice
        default: return .openAICompatible
        }
    }

    var isTTSOnly: Bool { gatewayKind.isTTSOnly }

    /// Providers with built-in direct OAuth 2.0 PKCE / Device Flow requiring zero manual Client ID setup.
    var supportsZeroConfigOAuth: Bool {
        switch self {
        case .openAI, .xAI, .anthropic, .githubCopilot, .openRouter:
            return true
        default:
            return false
        }
    }

    /// Direct OAuth is used for every provider; never hijacks users into OpenRouter.
    var suggestsOpenRouterOAuthBridge: Bool { false }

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
        case .localOnDevice: return "localai://ttsvn"
        }
    }

    var defaultModel: String {
        builtInModels.first ?? "gpt-4o-mini"
    }

    var builtInModels: [String] {
        switch self {
        case .openAI:
            return ["gpt-5.1-codex-mini", "gpt-5.1-codex", "gpt-5.2-codex", "gpt-5.1", "gpt-4.1-mini", "gpt-4.1", "gpt-4o-mini", "o4-mini", "gpt-5-mini", "gpt-4o-mini-tts", "tts-1", "tts-1-hd"]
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
            return ["grok-3-mini", "grok-3", "grok-4", "grok-tts"]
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
        case .localOnDevice:
            return ["apple-nmt-local", "ttsvn-vits", "vieneu-v3-nano", "korva-tts"]
        }
    }

    var defaultSpeechModel: String {
        builtInModels.first(where: { AIModelCapability.classify(modelID: $0, vendor: self) == .speech }) ?? ""
    }

    var supportedAuthModes: [AIAuthMode] {
        switch self {
        case .openAI, .openRouter, .anthropic:
            return [.oauthPKCE, .apiKey, .manualBearer]
        case .xAI:
            return [.oauthPKCE, .oauthDeviceCode, .apiKey, .manualBearer]
        case .antigravity:
            return [.oauthPKCE, .manualBearer, .apiKey]
        case .gemini:
            return [.apiKey, .oauthPKCE, .manualBearer]
        case .kimiCode, .githubCopilot:
            return [.oauthDeviceCode, .apiKey, .manualBearer]
        case .ollamaLocal, .localTTS:
            return [.keyless, .apiKey]
        case .localOnDevice:
            return [.keyless]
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
        case .githubCopilot, .antigravity, .localOnDevice: return false
        default: return true
        }
    }

    var oauthPreset: OAuthEndpointPreset? {
        switch self {
        case .openAI:
            return OAuthEndpointPreset(
                authorizeURL: AIProviderOAuthSession.codexAuthorizeURL,
                tokenURL: AIProviderOAuthSession.codexTokenURL,
                deviceAuthURL: nil,
                defaultClientID: AIProviderOAuthSession.codexClientID,
                defaultScope: AIProviderOAuthSession.codexScopes,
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
                authorizeURL: AIProviderOAuthSession.claudeAuthorizeURL,
                tokenURL: AIProviderOAuthSession.claudeTokenURL,
                deviceAuthURL: nil,
                defaultClientID: AIProviderOAuthSession.claudeClientID,
                defaultScope: AIProviderOAuthSession.claudeScopes,
                isOpenRouterCodeExchange: false
            )
        case .xAI:
            return OAuthEndpointPreset(
                authorizeURL: AIProviderOAuthSession.xaiAuthorizeURL,
                tokenURL: AIProviderOAuthSession.xaiTokenURL,
                deviceAuthURL: "https://auth.x.ai/oauth2/device/code",
                defaultClientID: AIProviderOAuthSession.xaiClientID,
                defaultScope: AIProviderOAuthSession.xaiScopes,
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
        case .antigravity: raw = nil
        case .openRouter: raw = "https://openrouter.ai/keys"
        case .xyris: raw = "https://xyris.space"
        case .deepSeek: raw = "https://platform.deepseek.com/api_keys"
        case .groq: raw = "https://console.groq.com/keys"
        case .xAI: raw = "https://accounts.x.ai"
        case .kimiCode: raw = "https://platform.moonshot.cn/console/api-keys"
        case .githubCopilot: raw = "https://github.com/login/device"
        case .elevenLabs: raw = "https://elevenlabs.io/app/settings/api-keys"
        case .azureSpeech: raw = "https://portal.azure.com"
        case .ollamaLocal, .customOpenAI, .localTTS, .localOnDevice: raw = nil
        }
        return raw.flatMap(URL.init(string:))
    }

    var webLoginButtonTitle: String {
        switch self {
        case .openAI: return "Đăng nhập ChatGPT (OAuth)"
        case .openRouter: return "Đăng nhập OpenRouter (OAuth)"
        case .anthropic: return "Đăng nhập Claude (OAuth)"
        case .xAI: return "Đăng nhập Grok / xAI (OAuth)"
        case .antigravity: return "Đăng nhập Google OAuth"
        case .githubCopilot: return "Đăng nhập GitHub Copilot"
        case .gemini: return "Mở Google AI Studio"
        default: return "Đăng nhập OAuth"
        }
    }

    /// Concise, honest OAuth note preserved for transparency.
    var oauthHonestNote: String? {
        switch self {
        case .openAI:
            return "OAuth trong app, trình duyệt ngoài hoặc dán callback."
        case .xAI:
            return "OAuth accounts.x.ai hoặc mã thiết bị."
        case .anthropic:
            return "Đăng nhập claude.ai rồi dán mã xác thực."
        case .openRouter:
            return nil
        case .antigravity:
            return "Nhập Google Cloud OAuth Client ID + Secret (thêm Redirect URI http://localhost:8086/oauth2callback) hoặc dán Access Token trực tiếp."
        case .gemini:
            return "Dùng Gemini API Key từ AI Studio (nhanh nhất) hoặc cấu hình Google Cloud OAuth Client ID (http://localhost:8085/oauth2callback)."
        case .githubCopilot:
            return "Đăng nhập bằng mã thiết bị GitHub."
        case .kimiCode:
            return "Đăng nhập mã thiết bị với Kimi hoặc dùng Moonshot API Key."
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
    var oauthAccountID: String?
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
        case oauthIssuedClientID, oauthHostID, oauthAccountID, cloudProjectID, oauthGrantedScopes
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
        oauthAccountID: String? = nil,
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
        self.oauthAccountID = oauthAccountID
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
        let decodedAuthURL = try c.decodeIfPresent(String.self, forKey: .oauthAuthorizeURL) ?? ""
        let decodedTokenURL = try c.decodeIfPresent(String.self, forKey: .oauthTokenURL) ?? ""
        let decodedClientID = try c.decodeIfPresent(String.self, forKey: .oauthClientID) ?? ""
        let decodedScope = try c.decodeIfPresent(String.self, forKey: .oauthScope) ?? ""
        self.oauthAuthorizeURL = decodedAuthURL.isEmpty ? (preset?.authorizeURL ?? "") : decodedAuthURL
        self.oauthTokenURL = decodedTokenURL.isEmpty ? (preset?.tokenURL ?? "") : decodedTokenURL
        self.oauthDeviceURL = try c.decodeIfPresent(String.self, forKey: .oauthDeviceURL) ?? preset?.deviceAuthURL ?? ""
        self.oauthClientID = decodedClientID.isEmpty ? (preset?.defaultClientID ?? "") : decodedClientID
        self.oauthScope = decodedScope.isEmpty ? (preset?.defaultScope ?? "") : decodedScope
        self.oauthIssuedClientID = try c.decodeIfPresent(String.self, forKey: .oauthIssuedClientID)
        self.oauthHostID = try c.decodeIfPresent(String.self, forKey: .oauthHostID)
        self.oauthAccountID = try c.decodeIfPresent(String.self, forKey: .oauthAccountID)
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
            return vendor == .openAI || vendor == .xAI || vendor == .anthropic || vendor == .openRouter || (!oauthAuthorizeURL.isEmpty && !client.isEmpty)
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
        case .ollamaLocal, .localTTS, .localOnDevice:
            return nil
        }
    }
}

struct AIProviderSecret: Codable, Equatable, Sendable {
    var apiKey: String
    var accessToken: String
    var refreshToken: String
    var idToken: String
    var oauthClientSecret: String

    init(
        apiKey: String = "",
        accessToken: String = "",
        refreshToken: String = "",
        idToken: String = "",
        oauthClientSecret: String = ""
    ) {
        self.apiKey = apiKey
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.oauthClientSecret = oauthClientSecret
    }

    private enum CodingKeys: String, CodingKey {
        case apiKey, accessToken, refreshToken, idToken, oauthClientSecret
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken) ?? ""
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken) ?? ""
        idToken = try c.decodeIfPresent(String.self, forKey: .idToken) ?? ""
        oauthClientSecret = try c.decodeIfPresent(String.self, forKey: .oauthClientSecret) ?? ""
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

    /// 64-char hex PKCE verifier + base64url(SHA256) challenge (required by xAI auth.x.ai).
    static func generateHexPair() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = bytes.map { String(format: "%02x", $0) }.joined()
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
        if let profile = payload["https://api.openai.com/profile"] as? [String: Any],
           let email = profile["email"] as? String, !email.isEmpty {
            return email
        }
        return nil
    }

    static func extractChatGPTAccountID(from jwt: String) -> String? {
        guard let payload = decodePayload(from: jwt) else { return nil }
        if let auth = payload["https://api.openai.com/auth"] as? [String: Any],
           let acct = auth["chatgpt_account_id"] as? String, !acct.isEmpty {
            return acct
        }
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
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let cfg = parse(data) else {
            throw AIGatewayError.transport("Không tải được cấu hình OIDC (HTTP \(code)).")
        }
        return cfg
    }
}

struct LoopbackOAuthCallback: Equatable, Sendable {
    var code: String?
    var state: String?
    var clientID: String?
    var error: String?
    var errorDescription: String?
}

/// Parses OAuth callbacks from ANY browser, PC/web app, deep link, or clipboard paste:
/// 1) Full redirect URLs (`http://localhost:1455/auth/callback?code=...&state=...`, `meine://oauth/callback?code=...`)
/// 2) Claude Console `CODE#STATE` strings (`ac_xxxx#state_yyyy`)
/// 3) Raw query strings (`code=...&state=...`)
/// 4) Raw authorization codes copied directly from a provider screen
enum OAuthCallbackParser {
    static func parse(_ rawInput: String) -> LoopbackOAuthCallback? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1) Full URL with scheme (http/https/meine/custom)
        if trimmed.contains("://"), let comps = URLComponents(string: trimmed) {
            var items = comps.queryItems ?? []
            if items.isEmpty, let frag = comps.fragment, !frag.isEmpty {
                if let fragComps = URLComponents(string: "https://example.invalid/?\(frag)") {
                    items = fragComps.queryItems ?? []
                }
            }
            let code = items.first(where: { $0.name == "code" })?.value
            let state = items.first(where: { $0.name == "state" })?.value
            let clientID = items.first(where: { $0.name == "client_id" })?.value
            let err = items.first(where: { $0.name == "error" })?.value
            let errDesc = items.first(where: { $0.name == "error_description" })?.value
            if (code?.isEmpty == false) || (err?.isEmpty == false) {
                return LoopbackOAuthCallback(code: code, state: state, clientID: clientID, error: err, errorDescription: errDesc)
            }
            return nil
        }

        // 2) Query-only fragment (`?code=...&state=...` or `code=...&state=...`)
        if trimmed.contains("code=") || trimmed.contains("error=") {
            let cleanQuery = trimmed.hasPrefix("?") ? String(trimmed.dropFirst()) : trimmed
            if let comps = URLComponents(string: "https://example.invalid/?\(cleanQuery)") {
                let items = comps.queryItems ?? []
                let code = items.first(where: { $0.name == "code" })?.value
                let state = items.first(where: { $0.name == "state" })?.value
                let clientID = items.first(where: { $0.name == "client_id" })?.value
                let err = items.first(where: { $0.name == "error" })?.value
                let errDesc = items.first(where: { $0.name == "error_description" })?.value
                if (code?.isEmpty == false) || (err?.isEmpty == false) {
                    return LoopbackOAuthCallback(code: code, state: state, clientID: clientID, error: err, errorDescription: errDesc)
                }
            }
        }

        // 3) Claude Console `CODE#STATE` format
        if let hashIdx = trimmed.firstIndex(of: "#") {
            let left = String(trimmed[..<hashIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let right = String(trimmed[trimmed.index(after: hashIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !left.isEmpty && !left.contains(where: \.isWhitespace) {
                return LoopbackOAuthCallback(code: left, state: right.isEmpty ? nil : right, clientID: nil, error: nil, errorDescription: nil)
            }
        }

        // 4) Raw opaque authorization code (no whitespace, >= 8 chars)
        if trimmed.count >= 8 && !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }) {
            return LoopbackOAuthCallback(code: trimmed, state: nil, clientID: nil, error: nil, errorDescription: nil)
        }
        return nil
    }
}

/// Lightweight in-process loopback HTTP listener (`Network.NWListener`) supporting:
/// 1) Direct RFC 8252 capture for In-App `SFSafariViewController` AND External Safari/Chrome (with `UIApplication.beginBackgroundTask` keep-alive + `meine://` HTML auto-bounce + CORS `OPTIONS`),
/// 2) Legacy `HTTP 302 -> meine://oauth/callback` bridge for `ASWebAuthenticationSession`.
final class LocalLoopbackOAuthServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.meine.oauth.loopback")
    private let lock = NSLock()
    private var listener: NWListener?
    private let expectedPath: String
    private let callbackScheme: String
    private let directCaptureMode: Bool
    private let corsAllowedHosts: Set<String>
    private var callbackContinuation: CheckedContinuation<LoopbackOAuthCallback, Error>?
    private var bufferedCallback: LoopbackOAuthCallback?
    private var callbackHandler: (@Sendable (LoopbackOAuthCallback) -> Void)?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private(set) var boundPort: UInt16 = 0

    init(
        expectedPath: String = "/auth/callback",
        callbackScheme: String = "meine",
        directCaptureMode: Bool = false,
        corsAllowedHosts: Set<String> = []
    ) {
        self.expectedPath = expectedPath
        self.callbackScheme = callbackScheme
        self.directCaptureMode = directCaptureMode
        self.corsAllowedHosts = corsAllowedHosts
    }

    deinit {
        stop()
    }

    func setCallbackHandler(_ handler: (@Sendable (LoopbackOAuthCallback) -> Void)?) {
        lock.lock()
        callbackHandler = handler
        let buffered = bufferedCallback
        if handler != nil && buffered != nil {
            bufferedCallback = nil
        }
        lock.unlock()
        if let handler, let buffered {
            handler(buffered)
        }
    }

    var isListening: Bool {
        lock.lock()
        let active = listener != nil
        lock.unlock()
        return active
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

    static func parseDirectCallback(from rawHTTPRequest: String, expectedPath: String) -> LoopbackOAuthCallback? {
        guard let firstLine = rawHTTPRequest.components(separatedBy: "\r\n").first ?? rawHTTPRequest.components(separatedBy: "\n").first else {
            return nil
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2, parts[0].uppercased() == "GET" else { return nil }
        let target = String(parts[1])
        guard let comps = URLComponents(string: "http://127.0.0.1\(target)") else { return nil }
        let normalizedTarget = comps.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalizedExpected = expectedPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard normalizedTarget == normalizedExpected else { return nil }
        let items = comps.queryItems ?? []
        return LoopbackOAuthCallback(
            code: items.first(where: { $0.name == "code" })?.value,
            state: items.first(where: { $0.name == "state" })?.value,
            clientID: items.first(where: { $0.name == "client_id" })?.value,
            error: items.first(where: { $0.name == "error" })?.value,
            errorDescription: items.first(where: { $0.name == "error_description" })?.value
        )
    }

    static func corsOriginHeader(from rawHTTPRequest: String, allowedHosts: Set<String>) -> String? {
        guard !allowedHosts.isEmpty else { return nil }
        for line in rawHTTPRequest.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("origin:") {
                let rawOrigin = line.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
                if let originURL = URL(string: rawOrigin),
                   originURL.scheme?.lowercased() == "https",
                   let host = originURL.host?.lowercased(),
                   allowedHosts.contains(host) {
                    return rawOrigin
                }
            }
        }
        return nil
    }

    private static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        switch endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let addr):
                let bytes = addr.rawValue
                return bytes.count >= 1 && bytes[bytes.startIndex] == 127
            case .ipv6(let addr):
                let raw = addr.rawValue
                // `::1` or IPv4-mapped `::ffff:127.x.x.x`
                if raw.count == 16 {
                    let isLoopback6 = raw.prefix(15).allSatisfy { $0 == 0 } && raw[raw.startIndex + 15] == 1
                    let isMappedV4 = raw.prefix(10).allSatisfy { $0 == 0 }
                        && raw[raw.startIndex + 10] == 0xFF && raw[raw.startIndex + 11] == 0xFF
                        && raw[raw.startIndex + 12] == 127
                    return isLoopback6 || isMappedV4
                }
                return false
            case .name(let name, _):
                let low = name.lowercased()
                return low == "localhost" || low == "127.0.0.1" || low == "::1"
            @unknown default:
                return false
            }
        default:
            return false
        }
    }

    func start(preferredPort: UInt16? = nil, allowFallbackPort: Bool = true) async throws -> UInt16 {
        beginBackgroundKeepAlive()
        if let preferredPort {
            do {
                return try await startOn(port: NWEndpoint.Port(rawValue: preferredPort))
            } catch {
                if !allowFallbackPort {
                    endBackgroundKeepAlive()
                    throw AIGatewayError.transport("Cổng OAuth (\(preferredPort)) đang bận. Thử lại sau.")
                }
            }
        }
        do {
            return try await startOn(port: .any)
        } catch {
            endBackgroundKeepAlive()
            throw error
        }
    }

    /// Re-binds the same loopback port if iOS suspended the socket while the user was in external Safari/Chrome.
    func restartIfNeeded() async {
        let (needsRestart, savedPort): (Bool, UInt16) = lock.withLock {
            (listener == nil, boundPort)
        }
        guard needsRestart, savedPort > 0 else { return }
        _ = try? await start(preferredPort: savedPort, allowFallbackPort: false)
    }

    func waitForCallback(timeout: TimeInterval = 300) async throws -> LoopbackOAuthCallback {
        if let already: LoopbackOAuthCallback = lock.withLock({
            let v = bufferedCallback
            bufferedCallback = nil
            return v
        }) {
            return already
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let buffered: LoopbackOAuthCallback? = lock.withLock {
                    if let already = bufferedCallback {
                        bufferedCallback = nil
                        return already
                    }
                    callbackContinuation = cont
                    return nil
                }
                if let buffered {
                    cont.resume(returning: buffered)
                    return
                }

                queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                    self?.failPendingCallback(with: AIGatewayError.transport("Hết thời gian đăng nhập OAuth."))
                }
            }
        } onCancel: { [weak self] in
            self?.failPendingCallback(with: CancellationError())
        }
    }

    func cancelWaiting(reason: String = "Đã hủy phiên đăng nhập OAuth.") {
        failPendingCallback(with: AIGatewayError.transport(reason))
    }

    private func deliverCallback(_ result: LoopbackOAuthCallback) {
        let (cont, handler): (CheckedContinuation<LoopbackOAuthCallback, Error>?, ((LoopbackOAuthCallback) -> Void)?) = lock.withLock {
            let c = callbackContinuation
            callbackContinuation = nil
            let h = callbackHandler
            if c == nil && h == nil {
                bufferedCallback = result
            }
            return (c, h)
        }
        cont?.resume(returning: result)
        handler?(result)
    }

    private func failPendingCallback(with error: Error) {
        let cont: CheckedContinuation<LoopbackOAuthCallback, Error>? = lock.withLock {
            let c = callbackContinuation
            callbackContinuation = nil
            return c
        }
        cont?.resume(throwing: error)
    }

    private func beginBackgroundKeepAlive() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let shouldStart: Bool = self.lock.withLock {
                self.listener != nil && self.bgTaskID == .invalid
            }
            guard shouldStart else { return }
            let id = UIApplication.shared.beginBackgroundTask(withName: "MeineOAuthLoopback") { [weak self] in
                self?.endBackgroundKeepAlive()
            }
            let accepted: Bool = self.lock.withLock {
                guard self.listener != nil else { return false }
                self.bgTaskID = id
                return true
            }
            if !accepted && id != .invalid {
                UIApplication.shared.endBackgroundTask(id)
            }
        }
    }

    private func endBackgroundKeepAlive() {
        let id: UIBackgroundTaskIdentifier = lock.withLock {
            let current = bgTaskID
            bgTaskID = .invalid
            return current
        }
        guard id != .invalid else { return }
        Task { @MainActor in
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    private final class OncePortContinuation: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<UInt16, Error>?

        init(_ continuation: CheckedContinuation<UInt16, Error>) {
            self.continuation = continuation
        }

        func resume(with result: Result<UInt16, Error>) {
            let cont: CheckedContinuation<UInt16, Error>? = lock.withLock {
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(with: result)
        }
    }

    private func startOn(port: NWEndpoint.Port?) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        // Accept both IPv4 `127.0.0.1` and IPv6 `::1` localhost callbacks on iOS 18/26; peer loopback is enforced in `handle(connection:)`.
        let nwListener = try NWListener(using: params, on: port ?? .any)

        let previous: NWListener? = lock.withLock {
            let old = listener
            listener = nwListener
            return old
        }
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
        guard Self.isLoopbackEndpoint(connection.endpoint) else {
            connection.cancel()
            return
        }
        let expected = expectedPath
        let scheme = callbackScheme
        let direct = directCaptureMode
        let allowedCORS = corsAllowedHosts
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = raw.components(separatedBy: "\r\n").first ?? ""

            // Handle CORS OPTIONS preflight (required by accounts.x.ai / auth.x.ai)
            if firstLine.uppercased().hasPrefix("OPTIONS ") {
                var headers = "HTTP/1.1 204 No Content\r\n"
                if let origin = Self.corsOriginHeader(from: raw, allowedHosts: allowedCORS) {
                    headers += "Access-Control-Allow-Origin: \(origin)\r\n"
                    headers += "Access-Control-Allow-Methods: GET, OPTIONS\r\n"
                    headers += "Access-Control-Allow-Headers: *\r\n"
                    headers += "Access-Control-Allow-Private-Network: true\r\n"
                }
                headers += "Connection: close\r\nContent-Length: 0\r\n\r\n"
                connection.send(content: Data(headers.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            let response: String
            if direct, let cb = Self.parseDirectCallback(from: raw, expectedPath: expected) {
                let ok = cb.code?.isEmpty == false && cb.error == nil
                let bounceHref = "\(scheme)://oauth/callback?status=\(ok ? "ok" : "error")"
                let html = """
                <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
                <style>body{background:#090b10;color:#f4f7fb;font-family:-apple-system,sans-serif;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;text-align:center;padding:24px;}
                .card{background:#141926;border:1px solid rgba(255,255,255,.12);border-radius:20px;padding:28px 24px;max-width:340px;width:100%;}
                h2{margin:0 0 8px;font-size:18px;}p{margin:0 0 18px;opacity:.75;font-size:14px;line-height:1.45;}
                .btn{display:inline-block;background:#6366F1;color:#fff;text-decoration:none;font-weight:600;padding:12px 20px;border-radius:12px;font-size:15px;}</style></head>
                <body><div class="card"><h2>\(ok ? "Đăng nhập thành công" : "Đăng nhập bị từ chối")</h2>
                <p>\(ok ? "Đã nhận mã xác thực." : "Đóng cửa sổ và thử lại trong Meine.")</p>
                <a class="btn" href="\(bounceHref)">Quay lại Meine</a></div>
                <script>setTimeout(function(){window.location.href="\(bounceHref)";},250);</script></body></html>
                """
                let bodyData = Data(html.utf8)
                var extraCORS = ""
                if let origin = Self.corsOriginHeader(from: raw, allowedHosts: allowedCORS) {
                    extraCORS = "Access-Control-Allow-Origin: \(origin)\r\n"
                }
                response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n\(extraCORS)Cache-Control: no-store\r\nConnection: close\r\nContent-Length: \(bodyData.count)\r\n\r\n\(html)"
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                    self?.deliverCallback(cb)
                })
                return
            } else if !direct, let bounce = Self.bridgeRedirectURL(from: raw, expectedPath: expected, callbackScheme: scheme) {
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
        let pending = callbackContinuation
        callbackContinuation = nil
        callbackHandler = nil
        lock.unlock()
        active?.stateUpdateHandler = nil
        active?.newConnectionHandler = nil
        active?.cancel()
        pending?.resume(throwing: CancellationError())
        endBackgroundKeepAlive()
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
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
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
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return classifyPoll(data: data, httpStatus: status)
    }

    static func isRetryableBackgroundNetworkError(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            let transient: Set<Int> = [
                NSURLErrorNetworkConnectionLost,
                NSURLErrorNotConnectedToInternet,
                NSURLErrorTimedOut,
                NSURLErrorCannotConnectToHost,
                NSURLErrorCannotFindHost,
                NSURLErrorDNSLookupFailed,
                NSURLErrorDataNotAllowed,
                NSURLErrorInternationalRoamingOff
            ]
            return transient.contains(ns.code)
        }
        if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(ECONNABORTED) || ns.code == Int(ECONNRESET)) {
            return true
        }
        return false
    }
}

// MARK: - Decoupled Persistent OAuth PKCE Session (Works in In-App Browser, External Safari/Chrome, & PC/Web App)

struct OAuthSignInResult: Equatable, Sendable {
    var secret: AIProviderSecret
    var expiresAt: Date?
    var issuedClientID: String?
    var accountLabel: String?
    var accountID: String?
    var grantedScopes: [String]?
    var cloudProjectID: String?
    var resolvedBaseURL: String?
    var recommendedModel: String? = nil
}

@MainActor
final class PreparedOAuthSession: Identifiable, ObservableObject {
    enum State: Equatable {
        case waitingForLogin
        case exchanging
        case succeeded(OAuthSignInResult)
        case failed(String)
    }

    let id = UUID().uuidString
    let instance: AIProviderInstance
    let authorizeURL: URL
    let tokenURL: String
    let clientID: String
    let clientSecret: String
    let redirectURI: String
    let codeVerifier: String
    let codeChallenge: String
    let expectedState: String
    let isOpenRouter: Bool
    let isClaudeCopyCodeFlow: Bool
    let isGoogleFlow: Bool
    let loopbackServer: LocalLoopbackOAuthServer?

    @Published var state: State = .waitingForLogin
    @Published var didCompleteExchange = false

    init(
        instance: AIProviderInstance,
        authorizeURL: URL,
        tokenURL: String,
        clientID: String,
        clientSecret: String,
        redirectURI: String,
        codeVerifier: String,
        codeChallenge: String,
        expectedState: String,
        isOpenRouter: Bool,
        isClaudeCopyCodeFlow: Bool,
        isGoogleFlow: Bool,
        loopbackServer: LocalLoopbackOAuthServer?
    ) {
        self.instance = instance
        self.authorizeURL = authorizeURL
        self.tokenURL = tokenURL
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
        self.codeVerifier = codeVerifier
        self.codeChallenge = codeChallenge
        self.expectedState = expectedState
        self.isOpenRouter = isOpenRouter
        self.isClaudeCopyCodeFlow = isClaudeCopyCodeFlow
        self.isGoogleFlow = isGoogleFlow
        self.loopbackServer = loopbackServer
    }

    func cancel() {
        loopbackServer?.stop()
    }
}

@MainActor
final class AIProviderOAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding, SFSafariViewControllerDelegate {
    static let shared = AIProviderOAuthSession()
    nonisolated static let callbackScheme = "meine"
    nonisolated static let callbackURL = "meine://oauth/callback"

    // Legacy OSS ChatGPT constants (preserved for unit test compatibility)
    nonisolated static let chatGPTDynamicClientID = "dynamic_agent_client"
    nonisolated static let chatGPTAuthorizeURL = "https://auth.openai.com/api/accounts/authorize"
    nonisolated static let chatGPTTokenURL = "https://auth.openai.com/api/accounts/oauth/token"
    nonisolated static let chatGPTResource = "https://api.openai.com/v1"
    nonisolated static let chatGPTScopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"

    // Direct OpenAI ChatGPT / Codex OAuth 2.0 PKCE constants
    nonisolated static let codexAuthorizeURL = "https://auth.openai.com/oauth/authorize"
    nonisolated static let codexTokenURL = "https://auth.openai.com/oauth/token"
    nonisolated static let codexClientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    nonisolated static let codexCallbackPort: UInt16 = 1455
    nonisolated static let codexScopes = "openid profile email offline_access"

    // Direct xAI (Grok Build / SuperGrok) OIDC + PKCE constants
    nonisolated static let xaiIssuer = "https://auth.x.ai"
    nonisolated static let xaiAuthorizeURL = "https://auth.x.ai/oauth2/authorize"
    nonisolated static let xaiTokenURL = "https://auth.x.ai/oauth2/token"
    nonisolated static let xaiClientID = "b1a00492-073a-47ea-816f-4c329264a828"
    nonisolated static let xaiCallbackPort: UInt16 = 56121
    nonisolated static let xaiScopes = "openid profile email offline_access grok-cli:access api:access"
    nonisolated static let xaiTrustedHosts: Set<String> = ["auth.x.ai", "accounts.x.ai"]

    // Direct Anthropic Claude OAuth 2.0 PKCE constants
    nonisolated static let claudeAuthorizeURL = "https://claude.ai/oauth/authorize"
    // Use console.anthropic.com token endpoint to bypass claude.ai Cloudflare WAF blocks on iOS URLSession!
    nonisolated static let claudeTokenURL = "https://console.anthropic.com/v1/oauth/token"
    nonisolated static let claudeConsoleRedirectURI = "https://console.anthropic.com/oauth/code/callback"
    nonisolated static let claudeClientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
    nonisolated static let claudeCallbackPort: UInt16 = 54545
    nonisolated static let claudeScopes = "org:create_api_key user:profile user:inference user:sessions:claude_code user:mcp_servers"

    private var activeSession: ASWebAuthenticationSession?
    private var activeLoopbackServer: LocalLoopbackOAuthServer?
    private weak var activeSafariVC: SFSafariViewController?
    private weak var activePreparedSession: PreparedOAuthSession?
    private var isAuthenticating = false
    private var inFlightRefreshes: [String: Task<(secret: AIProviderSecret, expiresAt: Date?, resolvedBaseURL: String?)?, Error>] = [:]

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

    /// Expected loopback redirect URI hint for manual Google Cloud / Custom OAuth client registration.
    nonisolated static func recommendedLoopbackRedirectURI(for vendor: AIProviderVendor) -> String {
        switch vendor {
        case .antigravity: return "http://localhost:8086/oauth2callback"
        case .gemini: return "http://localhost:8085/oauth2callback"
        case .openAI: return "http://localhost:\(codexCallbackPort)/auth/callback"
        case .xAI: return "http://127.0.0.1:\(xaiCallbackPort)/callback"
        case .anthropic: return claudeConsoleRedirectURI
        default: return "http://localhost:8087/callback"
        }
    }

    /// Builds legacy OSS ChatGPT dynamic-client URL (retained for backward-compatible unit tests).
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

    nonisolated static func buildXAIAuthorizeURL(
        endpoint: String = xaiAuthorizeURL,
        clientID: String = xaiClientID,
        redirectURI: String = "http://127.0.0.1:\(xaiCallbackPort)/callback",
        state: String,
        nonce: String,
        codeChallenge: String
    ) -> URL? {
        guard var comps = URLComponents(string: endpoint) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: xaiScopes),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "plan", value: "generic"),
            URLQueryItem(name: "referrer", value: "meine")
        ]
        return comps.url
    }

    nonisolated static func buildCodexAuthorizeURL(
        clientID: String = codexClientID,
        redirectURI: String = "http://localhost:\(codexCallbackPort)/auth/callback",
        state: String,
        codeChallenge: String
    ) -> URL? {
        guard var comps = URLComponents(string: codexAuthorizeURL) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: codexScopes),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "id_token_add_organizations", value: "true"),
            URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
            URLQueryItem(name: "originator", value: "codex_cli_rs")
        ]
        return comps.url
    }

    nonisolated static func buildClaudeAuthorizeURL(
        clientID: String = claudeClientID,
        redirectURI: String = "http://localhost:\(claudeCallbackPort)/callback",
        state: String,
        codeChallenge: String
    ) -> URL? {
        guard var comps = URLComponents(string: claudeAuthorizeURL) else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "code", value: "true"),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: claudeScopes),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state)
        ]
        return comps.url
    }

    /// Routes incoming `meine://oauth/callback` deep links from External Safari/Chrome into the active `PreparedOAuthSession`.
    @discardableResult
    func handleDeepLinkCallback(_ url: URL) -> Bool {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        if items.first(where: { $0.name == "status" })?.value == "ok" {
            // Loopback HTML bounce — loopback server already delivered the callback!
            return activePreparedSession != nil
        }
        guard let session = activePreparedSession else { return false }
        if let parsed = OAuthCallbackParser.parse(url.absoluteString) {
            Task { @MainActor in
                await self.completePreparedSession(session, with: parsed, isManualPaste: false)
            }
            return true
        }
        return false
    }

    /// Prepares a persistent PKCE session that stays alive across In-App Safari, External Safari/Chrome, and PC/Web paste flows!
    func preparePKCESession(
        for instance: AIProviderInstance,
        useClaudeCopyCodeFlow: Bool = true
    ) async throws -> PreparedOAuthSession {
        activePreparedSession?.cancel()
        activePreparedSession = nil

        let savedSecret = AIProviderSecretVault.load(instanceID: instance.id)
        let clientSecret = savedSecret.oauthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        let session: PreparedOAuthSession
        switch instance.vendor {
        case .openAI:
            let server = LocalLoopbackOAuthServer(expectedPath: "/auth/callback", directCaptureMode: true)
            let port = try await server.start(preferredPort: Self.codexCallbackPort, allowFallbackPort: false)
            let redirectURI = "http://localhost:\(port)/auth/callback"
            let (verifier, challenge) = PKCEHelper.generatePair()
            let state = PKCEHelper.generatePair().verifier
            let clientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? Self.codexClientID
                : instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let authURL = Self.buildCodexAuthorizeURL(clientID: clientID, redirectURI: redirectURI, state: state, codeChallenge: challenge) else {
                server.stop()
                throw AIGatewayError.transport("Không tạo được liên kết đăng nhập ChatGPT.")
            }
            session = PreparedOAuthSession(
                instance: instance,
                authorizeURL: authURL,
                tokenURL: Self.codexTokenURL,
                clientID: clientID,
                clientSecret: "",
                redirectURI: redirectURI,
                codeVerifier: verifier,
                codeChallenge: challenge,
                expectedState: state,
                isOpenRouter: false,
                isClaudeCopyCodeFlow: false,
                isGoogleFlow: false,
                loopbackServer: server
            )

        case .anthropic:
            let (verifier, challenge) = PKCEHelper.generatePair()
            let state = PKCEHelper.generatePair().verifier
            let clientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? Self.claudeClientID
                : instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            let tokenEndpoint: String = {
                let configured = instance.oauthTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if configured.isEmpty || configured.contains("claude.ai/v1/oauth/token") {
                    return Self.claudeTokenURL
                }
                return configured
            }()
            if useClaudeCopyCodeFlow {
                let redirectURI = Self.claudeConsoleRedirectURI
                guard let authURL = Self.buildClaudeAuthorizeURL(clientID: clientID, redirectURI: redirectURI, state: state, codeChallenge: challenge) else {
                    throw AIGatewayError.transport("Không tạo được liên kết đăng nhập Claude.")
                }
                session = PreparedOAuthSession(
                    instance: instance,
                    authorizeURL: authURL,
                    tokenURL: tokenEndpoint,
                    clientID: clientID,
                    clientSecret: "",
                    redirectURI: redirectURI,
                    codeVerifier: verifier,
                    codeChallenge: challenge,
                    expectedState: state,
                    isOpenRouter: false,
                    isClaudeCopyCodeFlow: true,
                    isGoogleFlow: false,
                    loopbackServer: nil
                )
            } else {
                let server = LocalLoopbackOAuthServer(expectedPath: "/callback", directCaptureMode: true)
                let port = try await server.start(preferredPort: Self.claudeCallbackPort, allowFallbackPort: false)
                let redirectURI = "http://localhost:\(port)/callback"
                guard let authURL = Self.buildClaudeAuthorizeURL(clientID: clientID, redirectURI: redirectURI, state: state, codeChallenge: challenge) else {
                    server.stop()
                    throw AIGatewayError.transport("Không tạo được liên kết đăng nhập Claude.")
                }
                session = PreparedOAuthSession(
                    instance: instance,
                    authorizeURL: authURL,
                    tokenURL: tokenEndpoint,
                    clientID: clientID,
                    clientSecret: "",
                    redirectURI: redirectURI,
                    codeVerifier: verifier,
                    codeChallenge: challenge,
                    expectedState: state,
                    isOpenRouter: false,
                    isClaudeCopyCodeFlow: false,
                    isGoogleFlow: false,
                    loopbackServer: server
                )
            }

        case .xAI:
            let server = LocalLoopbackOAuthServer(
                expectedPath: "/callback",
                directCaptureMode: true,
                corsAllowedHosts: Self.xaiTrustedHosts
            )
            let port = try await server.start(preferredPort: Self.xaiCallbackPort, allowFallbackPort: false)
            let redirectURI = "http://127.0.0.1:\(port)/callback"
            let (verifier, challenge) = PKCEHelper.generateHexPair()
            let state = PKCEHelper.generatePair().verifier
            let nonce = PKCEHelper.generatePair().verifier
            let clientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? Self.xaiClientID
                : instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let authURL = Self.buildXAIAuthorizeURL(
                endpoint: Self.xaiAuthorizeURL,
                clientID: clientID,
                redirectURI: redirectURI,
                state: state,
                nonce: nonce,
                codeChallenge: challenge
            ) else {
                server.stop()
                throw AIGatewayError.transport("Không tạo được liên kết đăng nhập xAI.")
            }
            session = PreparedOAuthSession(
                instance: instance,
                authorizeURL: authURL,
                tokenURL: Self.xaiTokenURL,
                clientID: clientID,
                clientSecret: "",
                redirectURI: redirectURI,
                codeVerifier: verifier,
                codeChallenge: challenge,
                expectedState: state,
                isOpenRouter: false,
                isClaudeCopyCodeFlow: false,
                isGoogleFlow: false,
                loopbackServer: server
            )

        case .openRouter:
            let server = LocalLoopbackOAuthServer(expectedPath: "/callback", directCaptureMode: true)
            let port = try await server.start(preferredPort: nil, allowFallbackPort: true)
            let (verifier, challenge) = PKCEHelper.generatePair()
            let state = String(PKCEHelper.generatePair().verifier.prefix(24))
            // Embed CSRF `state` inside `callback_url` so OpenRouter reliably preserves it across redirect!
            let redirectURI = "http://localhost:\(port)/callback?state=\(state)"
            guard var comps = URLComponents(string: "https://openrouter.ai/auth") else {
                server.stop()
                throw AIGatewayError.transport("URL OpenRouter không hợp lệ.")
            }
            comps.queryItems = [
                URLQueryItem(name: "callback_url", value: redirectURI),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "key_label", value: "Meine iOS")
            ]
            guard let authURL = comps.url else {
                server.stop()
                throw AIGatewayError.transport("Không tạo được đường dẫn xác thực OpenRouter.")
            }
            session = PreparedOAuthSession(
                instance: instance,
                authorizeURL: authURL,
                tokenURL: "https://openrouter.ai/api/v1/auth/keys",
                clientID: "",
                clientSecret: "",
                redirectURI: redirectURI,
                codeVerifier: verifier,
                codeChallenge: challenge,
                expectedState: state,
                isOpenRouter: true,
                isClaudeCopyCodeFlow: false,
                isGoogleFlow: false,
                loopbackServer: server
            )

        default:
            let authBase = instance.oauthAuthorizeURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let tokenBase = instance.oauthTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanClientID = instance.oauthClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard var comps = URLComponents(string: authBase), !authBase.isEmpty, !tokenBase.isEmpty else {
                throw AIGatewayError.transport("Thiếu Authorize URL hoặc Token URL cho OAuth.")
            }
            guard !cleanClientID.isEmpty else {
                throw AIGatewayError.transport("Nhập OAuth Client ID.")
            }
            let isGoogle = authBase.lowercased().contains("accounts.google.com")
            let path = isGoogle ? "/oauth2callback" : "/callback"
            let preferredPort: UInt16 = instance.vendor == .antigravity ? 8086 : (instance.vendor == .gemini ? 8085 : 8087)
            let server = LocalLoopbackOAuthServer(expectedPath: path, directCaptureMode: true)
            // Keep exact port for Google/Antigravity when possible so pre-registered Redirect URI matches!
            let port = try await server.start(preferredPort: preferredPort, allowFallbackPort: !isGoogle)
            let redirectURI = "http://localhost:\(port)\(path)"
            let (verifier, challenge) = PKCEHelper.generatePair()
            let state = String(PKCEHelper.generatePair().verifier.prefix(24))
            var items = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "scope", value: instance.oauthScope),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256")
            ]
            if isGoogle {
                items.append(URLQueryItem(name: "access_type", value: "offline"))
                items.append(URLQueryItem(name: "prompt", value: "consent"))
            }
            comps.queryItems = items
            guard let authURL = comps.url else {
                server.stop()
                throw AIGatewayError.transport("Không tạo được đường dẫn xác thực OAuth.")
            }
            session = PreparedOAuthSession(
                instance: instance,
                authorizeURL: authURL,
                tokenURL: tokenBase,
                clientID: cleanClientID,
                clientSecret: clientSecret,
                redirectURI: redirectURI,
                codeVerifier: verifier,
                codeChallenge: challenge,
                expectedState: state,
                isOpenRouter: false,
                isClaudeCopyCodeFlow: false,
                isGoogleFlow: isGoogle,
                loopbackServer: server
            )
        }

        activePreparedSession = session
        session.loopbackServer?.setCallbackHandler { [weak self, weak session] cb in
            Task { @MainActor in
                guard let self, let session else { return }
                await self.completePreparedSession(session, with: cb, isManualPaste: false)
            }
        }
        return session
    }

    func completePreparedSessionWithPastedInput(_ session: PreparedOAuthSession, rawInput: String) async {
        guard let parsed = OAuthCallbackParser.parse(rawInput) else {
            session.state = .failed("Mã không hợp lệ. Dán URL callback hoặc CODE#STATE.")
            return
        }
        await completePreparedSession(session, with: parsed, isManualPaste: true)
    }

    func completePreparedSession(_ session: PreparedOAuthSession, with cb: LoopbackOAuthCallback, isManualPaste: Bool) async {
        guard !session.didCompleteExchange else { return }

        if let err = cb.error, !err.isEmpty {
            session.state = .failed("\(session.instance.vendor.displayName) từ chối cấp quyền: \(cb.errorDescription ?? err)")
            return
        }
        if let returnedState = cb.state, !returnedState.isEmpty, returnedState != session.expectedState {
            session.state = .failed("Mã state không khớp. Tạo phiên mới.")
            return
        }
        if !isManualPaste && !session.isOpenRouter && (cb.state ?? "").isEmpty {
            session.state = .failed("Phản hồi OAuth thiếu state bảo mật.")
            return
        }
        guard let code = cb.code, !code.isEmpty else {
            session.state = .failed("Không tìm thấy mã ủy quyền (code) trong phản hồi.")
            return
        }

        session.didCompleteExchange = true
        session.state = .exchanging
        session.loopbackServer?.stop()

        do {
            let result = try await exchangeCode(for: session, code: code)
            session.state = .succeeded(result)
            if activePreparedSession?.id == session.id {
                activePreparedSession = nil
            }
        } catch let err as AIGatewayError {
            session.didCompleteExchange = false
            session.state = .failed(err.hudText)
        } catch {
            session.didCompleteExchange = false
            session.state = .failed(error.localizedDescription)
        }
    }

    private func readableTokenError(data: Data, httpCode: Int, vendorName: String) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let desc = obj["error_description"] as? String, !desc.isEmpty {
                return "Đổi mã \(vendorName) thất bại (HTTP \(httpCode)): \(desc)"
            }
            if let errObj = obj["error"] as? [String: Any], let msg = errObj["message"] as? String, !msg.isEmpty {
                return "Đổi mã \(vendorName) thất bại (HTTP \(httpCode)): \(msg)"
            }
            if let errStr = obj["error"] as? String, !errStr.isEmpty {
                return "Đổi mã \(vendorName) thất bại (HTTP \(httpCode)): \(errStr)"
            }
        }
        let body = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180) ?? ""
        return "Đổi mã \(vendorName) thất bại (HTTP \(httpCode))\(body.isEmpty ? "" : ": \(body)")."
    }

    private func exchangeCode(for session: PreparedOAuthSession, code: String) async throws -> OAuthSignInResult {
        guard let tokenURL = URL(string: session.tokenURL) else {
            throw AIGatewayError.transport("Token URL của \(session.instance.vendor.displayName) không hợp lệ.")
        }

        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 25
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        if session.isOpenRouter {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode([
                "code": code,
                "code_verifier": session.codeVerifier,
                "code_challenge_method": "S256"
            ])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(httpCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let permanentKey = obj["key"] as? String, !permanentKey.isEmpty else {
                throw AIGatewayError.transport(readableTokenError(data: data, httpCode: httpCode, vendorName: "OpenRouter"))
            }
            return OAuthSignInResult(secret: AIProviderSecret(apiKey: permanentKey), expiresAt: nil, accountLabel: "OpenRouter OAuth")
        }

        if session.instance.vendor == .anthropic {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode([
                "grant_type": "authorization_code",
                "code": code,
                "state": session.expectedState,
                "client_id": session.clientID,
                "redirect_uri": session.redirectURI,
                "code_verifier": session.codeVerifier
            ])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(httpCode),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = obj["access_token"] as? String, !access.isEmpty else {
                throw AIGatewayError.transport(readableTokenError(data: data, httpCode: httpCode, vendorName: "Claude"))
            }
            let refresh = (obj["refresh_token"] as? String) ?? ""
            let expiresSec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
            let exp = expiresSec.map { Date().addingTimeInterval($0) }
            let acctObj = obj["account"] as? [String: Any]
            let email = (acctObj?["email_address"] as? String) ?? OAuthJWTHelper.extractAccountLabel(from: access)
            return OAuthSignInResult(
                secret: AIProviderSecret(accessToken: access, refreshToken: refresh),
                expiresAt: exp,
                issuedClientID: session.clientID,
                accountLabel: email ?? "Claude OAuth"
            )
        }

        // Standard RFC 7636 form-encoded token exchange (OpenAI Codex, xAI, Google/Antigravity, Custom OAuth)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        var formItems: [URLQueryItem] = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "redirect_uri", value: session.redirectURI),
            URLQueryItem(name: "client_id", value: session.clientID),
            URLQueryItem(name: "code_verifier", value: session.codeVerifier)
        ]
        if session.instance.vendor == .xAI {
            formItems.append(URLQueryItem(name: "code_challenge", value: session.codeChallenge))
        }
        if !session.clientSecret.isEmpty {
            formItems.append(URLQueryItem(name: "client_secret", value: session.clientSecret))
        }
        form.queryItems = formItems
        req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let httpCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(httpCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = obj["access_token"] as? String, !access.isEmpty else {
            throw AIGatewayError.transport(readableTokenError(data: data, httpCode: httpCode, vendorName: session.instance.vendor.displayName))
        }

        let refresh = (obj["refresh_token"] as? String) ?? ""
        let idToken = (obj["id_token"] as? String) ?? ""
        let expiresSec = (obj["expires_in"] as? Double) ?? (obj["expires_in"] as? Int).map(Double.init)
        let exp = expiresSec.map { Date().addingTimeInterval($0) }
        var email = OAuthJWTHelper.extractAccountLabel(from: idToken.isEmpty ? access : idToken)

        switch session.instance.vendor {
        case .openAI:
            let accountID = OAuthJWTHelper.extractChatGPTAccountID(from: idToken)
                ?? OAuthJWTHelper.extractChatGPTAccountID(from: access)
            let isCodex = accountID != nil
            return OAuthSignInResult(
                secret: AIProviderSecret(accessToken: access, refreshToken: refresh, idToken: idToken),
                expiresAt: exp,
                issuedClientID: session.clientID,
                accountLabel: email ?? "ChatGPT OAuth",
                accountID: accountID,
                resolvedBaseURL: isCodex ? "https://chatgpt.com/backend-api/codex" : "https://api.openai.com",
                recommendedModel: isCodex ? "gpt-5.1-codex-mini" : nil
            )
        case .xAI:
            return OAuthSignInResult(
                secret: AIProviderSecret(accessToken: access, refreshToken: refresh, idToken: idToken),
                expiresAt: exp,
                issuedClientID: session.clientID,
                accountLabel: email ?? "xAI OAuth",
                resolvedBaseURL: "https://api.x.ai"
            )
        default:
            var projectID = session.instance.cloudProjectID
            if session.instance.vendor == .antigravity || session.isGoogleFlow {
                if email == nil { email = await fetchGoogleEmail(accessToken: access) }
                if session.instance.vendor == .antigravity, (projectID ?? "").isEmpty {
                    projectID = await fetchAntigravityProjectID(accessToken: access)
                }
            }
            let saved = AIProviderSecretVault.load(instanceID: session.instance.id)
            return OAuthSignInResult(
                secret: AIProviderSecret(
                    apiKey: saved.apiKey,
                    accessToken: access,
                    refreshToken: refresh,
                    idToken: idToken,
                    oauthClientSecret: session.clientSecret
                ),
                expiresAt: exp,
                issuedClientID: session.clientID,
                accountLabel: email,
                cloudProjectID: projectID
            )
        }
    }

    /// Legacy one-shot helper preserved for direct callers.
    func signInPKCE(for instance: AIProviderInstance) async throws -> OAuthSignInResult {
        guard !isAuthenticating else {
            throw AIGatewayError.transport("Một phiên đăng nhập OAuth khác đang mở.")
        }
        isAuthenticating = true
        defer {
            isAuthenticating = false
            cleanupActiveSafariAndServer()
        }
        let prepared = try await preparePKCESession(for: instance, useClaudeCopyCodeFlow: false)
        guard let server = prepared.loopbackServer else {
            throw AIGatewayError.transport("Không mở được cổng loopback.")
        }
        activeLoopbackServer = server
        try presentSafariController(url: prepared.authorizeURL)
        let cb = try await server.waitForCallback(timeout: 300)
        dismissActiveSafari()
        await completePreparedSession(prepared, with: cb, isManualPaste: false)
        switch prepared.state {
        case .succeeded(let res): return res
        case .failed(let msg): throw AIGatewayError.transport(msg)
        default: throw AIGatewayError.transport("Đăng nhập OAuth chưa hoàn tất.")
        }
    }

    /// Layer-2 GitHub Copilot token exchange: turns a GitHub OAuth `gho_...` token into a short-lived Copilot API session token.
    nonisolated static func exchangeGitHubCopilotSessionToken(githubToken: String) async throws -> (sessionToken: String, expiresAt: Date?, apiBaseURL: String?) {
        guard let url = URL(string: "https://api.github.com/copilot_internal/v2/token") else {
            throw AIGatewayError.transport("URL đổi phiên Copilot không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 20
        req.setValue("token \(githubToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
        req.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
        req.setValue("GitHubCopilotChat/0.26.7", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = obj["token"] as? String, !token.isEmpty else {
            if code == 401 || code == 403 {
                throw AIGatewayError.httpError(code, "Tài khoản GitHub chưa kích hoạt gói Copilot hoặc phiên đã hết hạn.")
            }
            throw AIGatewayError.transport("Không lấy được phiên GitHub Copilot (HTTP \(code)).")
        }
        let expUnix = (obj["expires_at"] as? Double) ?? (obj["expires_at"] as? Int).map(Double.init)
        let expDate = expUnix.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(25 * 60)
        let endpoints = obj["endpoints"] as? [String: Any]
        let apiBase = endpoints?["api"] as? String
        return (token, expDate, apiBase)
    }

    /// Deduplicated single-flight OAuth token refresh per `instance.id` (prevents rotating refresh_token races).
    func refreshTokenIfNeeded(for instance: AIProviderInstance, secret: AIProviderSecret, force: Bool = false) async throws -> (secret: AIProviderSecret, expiresAt: Date?, resolvedBaseURL: String?)? {
        guard instance.authMode == .oauthPKCE || instance.authMode == .oauthDeviceCode else { return nil }
        if !force {
            guard let exp = instance.tokenExpiresAt, exp.timeIntervalSinceNow < 300 else { return nil }
        }
        let refresh = secret.refreshToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !refresh.isEmpty else { return nil }

        if let existing = inFlightRefreshes[instance.id] {
            return try await existing.value
        }

        let task = Task<(secret: AIProviderSecret, expiresAt: Date?, resolvedBaseURL: String?)?, Error> {
            if instance.vendor == .githubCopilot {
                let exchanged = try await Self.exchangeGitHubCopilotSessionToken(githubToken: refresh)
                var updated = secret
                updated.accessToken = exchanged.sessionToken
                return (updated, exchanged.expiresAt, exchanged.apiBaseURL)
            }

            let defaultTokURL: String = {
                switch instance.vendor {
                case .openAI: return Self.codexTokenURL
                case .xAI: return Self.xaiTokenURL
                case .anthropic: return Self.claudeTokenURL
                default: return instance.oauthTokenURL
                }
            }()
            var tokenURLStr = instance.oauthTokenURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if tokenURLStr.isEmpty || (instance.vendor == .anthropic && tokenURLStr.contains("claude.ai/v1/oauth/token")) {
                tokenURLStr = defaultTokURL
            }
            guard let tokenURL = URL(string: tokenURLStr) else { return nil }
            let clientID = (instance.oauthIssuedClientID?.isEmpty == false ? instance.oauthIssuedClientID! : instance.oauthClientID)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clientID.isEmpty else { return nil }

            var req = URLRequest(url: tokenURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue("application/json", forHTTPHeaderField: "Accept")

            if instance.vendor == .anthropic {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONEncoder().encode([
                    "grant_type": "refresh_token",
                    "refresh_token": refresh,
                    "client_id": clientID
                ])
            } else {
                req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                var form = URLComponents()
                var items = [
                    URLQueryItem(name: "grant_type", value: "refresh_token"),
                    URLQueryItem(name: "refresh_token", value: refresh),
                    URLQueryItem(name: "client_id", value: clientID)
                ]
                let clientSecret = secret.oauthClientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clientSecret.isEmpty {
                    items.append(URLQueryItem(name: "client_secret", value: clientSecret))
                }
                form.queryItems = items
                req.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
            }

            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 400 || code == 401 {
                throw AIGatewayError.httpError(code, "Phiên \(instance.vendor.displayName) đã hết hạn. Đăng nhập lại.")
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
            return (updated, sec.map { Date().addingTimeInterval($0) }, nil)
        }

        inFlightRefreshes[instance.id] = task
        defer { inFlightRefreshes[instance.id] = nil }
        return try await task.value
    }

    private func presentSafariController(url: URL) throws {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw AIGatewayError.transport("URL đăng nhập OAuth phải bắt đầu bằng http:// hoặc https://.")
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWin = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        guard var top = keyWin?.rootViewController else {
            throw AIGatewayError.transport("Không mở được cửa sổ trình duyệt đăng nhập.")
        }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        let safari = SFSafariViewController(url: url)
        safari.delegate = self
        safari.dismissButtonStyle = .cancel
        safari.modalPresentationStyle = .pageSheet
        activeSafariVC = safari
        top.present(safari, animated: true)
    }

    private func dismissActiveSafari() {
        let vc = activeSafariVC
        activeSafariVC = nil
        vc?.dismiss(animated: true)
    }

    private func cleanupActiveSafariAndServer() {
        activeLoopbackServer?.stop()
        activeLoopbackServer = nil
        dismissActiveSafari()
    }

    nonisolated func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
        Task { @MainActor [weak self] in
            self?.activeSafariVC = nil
            self?.activeLoopbackServer?.cancelWaiting(reason: "Đã hủy đăng nhập OAuth.")
        }
    }

    private func fetchGoogleEmail(accessToken: String) async -> String? {
        guard let url = URL(string: "https://www.googleapis.com/oauth2/v1/userinfo?alt=json") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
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
        guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["cloudaicompanionProject"] as? String
    }
}

// MARK: - Live Model Discovery (/v1/models, OpenAI Codex, xAI, Antigravity, Anthropic, Gemini, Copilot)

enum AIModelDiscovery {
    static func fetchModels(for instance: AIProviderInstance, secret: AIProviderSecret) async throws -> [String] {
        let base = instance.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty else { throw AIGatewayError.transport("Chưa nhập Base URL.") }

        let credential = secret.effectiveCredential(for: instance.authMode)
        if instance.vendor == .antigravity && base.lowercased().contains("cloudcode-pa.googleapis.com") {
            return try await fetchAntigravityModels(base: base, accessToken: credential, projectID: instance.cloudProjectID ?? "default")
        }
        if instance.vendor == .openAI && base.lowercased().contains("chatgpt.com") {
            return instance.vendor.builtInModels
        }

        let endpointString: String
        switch instance.vendor {
        case .gemini:
            endpointString = "\(base)/v1beta/models"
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
                    req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
                }
                req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case .gemini, .antigravity:
                if instance.authMode == .apiKey {
                    req.setValue(credential, forHTTPHeaderField: "x-goog-api-key")
                } else {
                    req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                }
            case .githubCopilot:
                req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                req.setValue("vscode/1.99.0", forHTTPHeaderField: "Editor-Version")
                req.setValue("copilot-chat/0.26.7", forHTTPHeaderField: "Editor-Plugin-Version")
                req.setValue("vscode-chat", forHTTPHeaderField: "Copilot-Integration-Id")
            default:
                if instance.azureHeaderMode {
                    req.setValue(credential, forHTTPHeaderField: "api-key")
                } else {
                    req.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
                }
            }
        }

        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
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
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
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

// MARK: - Unified Manage Providers UI (Open-Minis-Grade Direct OAuth: In-App, External Browser & PC/Web)

struct ManageProvidersView: View {
    private enum ManageProvidersSheet: Identifiable {
        case addProvider
        case quickOAuth(AIProviderInstance)
        case quickDevice(AIProviderInstance)

        var id: String {
            switch self {
            case .addProvider: return "add-provider"
            case .quickOAuth(let inst): return "quick-oauth-\(inst.id)"
            case .quickDevice(let inst): return "quick-device-\(inst.id)"
            }
        }
    }

    @EnvironmentObject private var app: AppModel
    @State private var activeSheet: ManageProvidersSheet?
    @State private var deepLKeyDraft = ""
    @State private var pendingNewProvider: AIProviderInstance?
    @State private var newlyAddedProvider: AIProviderInstance?
    @State private var configuredIDs: Set<String> = []

    private let quickOAuthVendors: [AIProviderVendor] = [
        .openAI, .anthropic, .xAI, .githubCopilot, .openRouter, .antigravity
    ]

    private var llmProviders: [AIProviderInstance] {
        app.aiProviders.filter { $0.vendor != .localOnDevice && !$0.vendor.isTTSOnly }
    }

    private var cloudVoiceProviders: [AIProviderInstance] {
        app.aiProviders.filter { $0.vendor.isTTSOnly && $0.vendor != .localOnDevice }
    }

    var body: some View {
        @CompatBindable var app = app
        let localMgr = LocalAIModelManager.shared
        List {
            // Section 1: Open Minis Model Groups / Default Role Slots
            Section("Vai trò mặc định") {
                if app.textCapableAIProviders.isEmpty {
                    Button {
                        HapticTap.light()
                        activeSheet = .addProvider
                    } label: {
                        Label("Thêm nhà cung cấp AI để dịch", systemImage: "plus.circle")
                            .foregroundStyle(app.theme.filledAccentColor)
                    }
                } else {
                    Picker("Dịch thuật", selection: Binding(
                        get: {
                            app.textCapableAIProviders.first(where: { $0.id == app.activeAIProviderID })?.id
                                ?? app.textCapableAIProviders.first?.id
                                ?? ""
                        },
                        set: { app.selectActiveAIProvider($0) }
                    )) {
                        ForEach(app.textCapableAIProviders) { prov in
                            Text("\(prov.label) · \(prov.effectiveTextModel)").tag(prov.id)
                        }
                    }

                    if let activeTextProv = app.textCapableAIProviders.first(where: { $0.id == app.activeAIProviderID }) ?? app.textCapableAIProviders.first,
                       activeTextProv.textModels.count > 1 {
                        Picker("Mô hình dịch", selection: Binding(
                            get: { activeTextProv.effectiveTextModel },
                            set: { nextModel in
                                var updated = activeTextProv
                                updated.selectedModel = nextModel
                                app.upsertAIProvider(updated, setActiveIfFirst: false)
                            }
                        )) {
                            let uniqueTextModels = Array(NSOrderedSet(array: activeTextProv.textModels).compactMap { $0 as? String })
                            ForEach(uniqueTextModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }
                }

                if !app.ttsCapableAIProviders.isEmpty {
                    Picker("Giọng đọc AI (TTS)", selection: Binding(
                        get: { app.activeTTSProviderInstance?.id ?? app.ttsCapableAIProviders.first?.id ?? "" },
                        set: { app.selectActiveTTSProvider($0) }
                    )) {
                        ForEach(app.ttsCapableAIProviders) { prov in
                            Text(prov.label).tag(prov.id)
                        }
                    }

                    if let activeTTS = app.activeTTSProviderInstance {
                        let voicePresets = AIVoicePreset.presets(forInstance: activeTTS)
                        if !voicePresets.isEmpty {
                            Picker("Giọng đang chọn", selection: Binding(
                                get: {
                                    voicePresets.contains(where: { $0.id.caseInsensitiveCompare(activeTTS.ttsVoiceID) == .orderedSame })
                                        ? (voicePresets.first(where: { $0.id.caseInsensitiveCompare(activeTTS.ttsVoiceID) == .orderedSame })?.id ?? activeTTS.ttsVoiceID)
                                        : (voicePresets.first?.id ?? activeTTS.ttsVoiceID)
                                },
                                set: { nextVoice in
                                    if activeTTS.vendor == .localOnDevice {
                                        LocalAIModelManager.shared.preferredLocalTTSVoice = nextVoice
                                        app.novelAIVoiceOverride = nextVoice
                                        app.persistSoon()
                                    } else {
                                        var updated = activeTTS
                                        updated.ttsVoiceID = nextVoice
                                        app.upsertAIProvider(updated, setActiveIfFirst: false)
                                    }
                                }
                            )) {
                                ForEach(voicePresets) { v in
                                    Text(v.name).tag(v.id)
                                }
                            }
                        }
                    }
                }

                let offlineVoices = AppModel.availableOfflineVoices()
                Picker("Giọng Apple (Dự phòng)", selection: $app.offlineTTSVoiceID) {
                    Text("Tự động (Tiếng Việt)").tag("")
                    ForEach(offlineVoices, id: \.identifier) { voice in
                        Text("\(voice.name) (\(voice.language))").tag(voice.identifier)
                    }
                }
            }

            // Section 2: Open Minis Voice Services (Giọng Meine Studio + Local Offline Models + Cloud TTS)
            Section("Dịch vụ Giọng nói") {
                NavigationLink {
                    MeineStudioVoicesDetailView()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: "#059669"))
                                .frame(width: 32, height: 32)
                            Image(systemName: "waveform")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Giọng Meine Studio")
                                .font(.body.weight(.medium))
                            Text("Nắng · Mưa · Cầu Vồng (\(localMgr.installedVoicePackIDs.count)/\(LocalAIModelCatalog.downloadableVoicePacks.count) đã tải)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Circle()
                            .fill(localMgr.hasAnyInstalledVoicePack ? app.theme.successColor : Color.secondary.opacity(0.35))
                            .frame(width: 8, height: 8)
                    }
                    .padding(.vertical, 2)
                }

                NavigationLink {
                    LocalAIModelsView()
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: "#2563EB"))
                                .frame(width: 32, height: 32)
                            Image(systemName: "cpu.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Mô hình AI Cục bộ (Offline)")
                                .font(.body.weight(.medium))
                            Text("TTSVN · VieNeu · STT · Tách lời · OCR (\(localMgr.installedPackIDs.count) gói)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }

                ForEach(cloudVoiceProviders) { instance in
                    NavigationLink {
                        AIProviderDetailView(instanceID: instance.id)
                    } label: {
                        ProviderInstanceRow(
                            instance: instance,
                            isConfigured: configuredIDs.contains(instance.id),
                            isActiveText: false,
                            isActiveTTS: app.activeTTSProviderID == instance.id
                        )
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            app.deleteAIProvider(instance.id)
                            refreshConfiguredCache()
                        } label: {
                            Label("Xóa", systemImage: "trash")
                        }
                    }
                }
            }

            // Section 3: Open Minis Cloud / LAN AI Providers
            Section("Nhà cung cấp AI") {
                ForEach(llmProviders) { instance in
                    NavigationLink {
                        AIProviderDetailView(instanceID: instance.id)
                    } label: {
                        ProviderInstanceRow(
                            instance: instance,
                            isConfigured: configuredIDs.contains(instance.id),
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
                                Label("Dùng dịch", systemImage: "character.bubble")
                            }
                            .tint(app.theme.filledAccentColor)
                        }
                        if instance.hasSpeechCapability {
                            Button {
                                HapticTap.selection()
                                app.selectActiveTTSProvider(instance.id)
                            } label: {
                                Label("Dùng đọc", systemImage: "waveform")
                            }
                            .tint(app.theme.successColor)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            app.deleteAIProvider(instance.id)
                            refreshConfiguredCache()
                        } label: {
                            Label("Xóa", systemImage: "trash")
                        }
                    }
                }

                Menu {
                    ForEach(quickOAuthVendors) { vendor in
                        Button {
                            HapticTap.medium()
                            handleQuickConnectTap(for: vendor)
                        } label: {
                            Label(quickCardTitle(for: vendor), systemImage: vendor.symbol)
                        }
                    }
                    Divider()
                    Button {
                        HapticTap.light()
                        activeSheet = .addProvider
                    } label: {
                        Label("API Key / Ollama / Tùy chỉnh…", systemImage: "key.fill")
                    }
                } label: {
                    Label("Thêm nhà cung cấp AI", systemImage: "plus.circle.fill")
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }

            // Section 4: Background & DeepL
            Section("Tùy chọn bổ sung") {
                Toggle("Tiếp tục dịch khi tắt màn hình", isOn: $app.allowBackgroundTranslate)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: app.allowBackgroundTranslate) { _, on in
                        app.persistSoon()
                        BackgroundTranslateScheduler.syncPolicy(enabled: on)
                    }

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
                    activeSheet = .addProvider
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Thêm AI")
            }
        }
        .onAppear {
            deepLKeyDraft = app.aiConfig.deepLApiKey
            refreshConfiguredCache()
        }
        .compatOnChange(of: app.aiProviders) { _, _ in
            refreshConfiguredCache()
        }
        .sheet(item: $activeSheet, onDismiss: {
            refreshConfiguredCache()
            if let added = pendingNewProvider {
                pendingNewProvider = nil
                newlyAddedProvider = added
            }
        }) { sheet in
            switch sheet {
            case .addProvider:
                AddAIProviderSheet { created in
                    pendingNewProvider = created
                }
            case .quickOAuth(let ephemeral):
                OAuthLoginSheet(
                    instance: ephemeral,
                    onSwitchToDeviceCode: ephemeral.vendor == .xAI ? {
                        var deviceDraft = ephemeral
                        deviceDraft.authMode = .oauthDeviceCode
                        let finalizedDraft = deviceDraft
                        activeSheet = nil
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 280_000_000)
                            activeSheet = .quickDevice(finalizedDraft)
                        }
                    } : nil
                ) { result in
                    commitQuickOAuthResult(result, baseInstance: ephemeral)
                }
            case .quickDevice(let ephemeral):
                DeviceCodeLoginSheet(instance: ephemeral) { secret, expiresAt, resolvedBaseURL in
                    commitQuickDeviceResult(
                        secret: secret,
                        expiresAt: expiresAt,
                        resolvedBaseURL: resolvedBaseURL,
                        baseInstance: ephemeral
                    )
                }
            }
        }
        .compatNavigationDestination(item: $newlyAddedProvider) { inst in
            AIProviderDetailView(
                instanceID: inst.id,
                autoStartOAuth: inst.canAutoLaunchWebOAuth,
                ephemeralDraft: app.aiProviders.contains(where: { $0.id == inst.id }) ? nil : inst
            )
        }
    }

    private func quickCardTitle(for vendor: AIProviderVendor) -> String {
        switch vendor {
        case .openAI: return "ChatGPT"
        case .anthropic: return "Claude"
        case .xAI: return "Grok (xAI)"
        case .githubCopilot: return "Copilot"
        case .openRouter: return "OpenRouter"
        case .antigravity: return "Antigravity"
        default: return vendor.displayName
        }
    }

    private func quickCardSubtitle(for vendor: AIProviderVendor) -> String {
        switch vendor {
        case .openAI: return "OpenAI OAuth"
        case .anthropic: return "Claude OAuth"
        case .xAI: return "xAI / SuperGrok"
        case .githubCopilot: return "GitHub Device"
        case .openRouter: return "OAuth"
        case .antigravity: return "Google OAuth"
        default: return vendor.subtitle
        }
    }

    private func quickConnectCard(for vendor: AIProviderVendor) -> some View {
        let existingConfigured = app.aiProviders.first { $0.vendor == vendor && configuredIDs.contains($0.id) }
        let brandColor = Color(hex: vendor.accentHex)
        let iconInk = Color.contrastingInk(forHex: vendor.accentHex)

        return Button {
            HapticTap.medium()
            handleQuickConnectTap(for: vendor)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                        .fill(brandColor)
                        .frame(width: 36, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                        )
                    Image(systemName: vendor.symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(iconInk)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(quickCardTitle(for: vendor))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(existingConfigured != nil ? app.theme.successColor : app.theme.filledAccentColor.opacity(0.85))
                            .frame(width: 6, height: 6)
                        Text(existingConfigured != nil ? "Đã kết nối" : quickCardSubtitle(for: vendor))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(existingConfigured != nil ? app.theme.successColor : .secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(
                app.theme.surfaceCardFill,
                in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    .strokeBorder(
                        existingConfigured != nil ? app.theme.successColor.opacity(0.45) : app.theme.chipBorderColor,
                        lineWidth: app.theme.uiTemplate.borderWidth
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func handleQuickConnectTap(for vendor: AIProviderVendor) {
        if let existing = app.aiProviders.first(where: { $0.vendor == vendor && configuredIDs.contains($0.id) }) {
            newlyAddedProvider = existing
            return
        }
        if let existingDraft = app.aiProviders.first(where: { $0.vendor == vendor }) {
            if existingDraft.canAutoLaunchWebOAuth {
                if existingDraft.authMode == .oauthDeviceCode {
                    activeSheet = .quickDevice(existingDraft)
                } else {
                    activeSheet = .quickOAuth(existingDraft)
                }
            } else {
                newlyAddedProvider = existingDraft
            }
            return
        }

        // Zero-orphan rule: keep ephemeral until user saves credentials or OAuth succeeds!
        let ephemeral = AIProviderInstance(vendor: vendor)
        if vendor == .githubCopilot {
            activeSheet = .quickDevice(ephemeral)
        } else if ephemeral.canAutoLaunchWebOAuth {
            activeSheet = .quickOAuth(ephemeral)
        } else {
            // Antigravity requires Google Cloud Client ID first — pass ephemerally so hitting Back leaves zero orphans!
            newlyAddedProvider = ephemeral
        }
    }

    private func commitQuickOAuthResult(_ result: OAuthSignInResult, baseInstance: AIProviderInstance) {
        var updated = baseInstance
        updated.authMode = .oauthPKCE
        updated.tokenExpiresAt = result.expiresAt
        if let issued = result.issuedClientID, !issued.isEmpty {
            updated.oauthIssuedClientID = issued
        }
        if let email = result.accountLabel, !email.isEmpty {
            updated.accountLabel = email
        }
        if let acctID = result.accountID, !acctID.isEmpty {
            updated.oauthAccountID = acctID
        }
        if let scopes = result.grantedScopes, !scopes.isEmpty {
            updated.oauthGrantedScopes = scopes
        }
        if let proj = result.cloudProjectID, !proj.isEmpty {
            updated.cloudProjectID = proj
        }
        if let resolvedBase = result.resolvedBaseURL, !resolvedBase.isEmpty {
            updated.baseURL = resolvedBase
        }
        if let recModel = result.recommendedModel, !recModel.isEmpty {
            updated.selectedModel = recModel
        }
        let snapshot = updated
        AIProviderSecretVault.save(result.secret, instanceID: snapshot.id)
        app.upsertAIProvider(snapshot, setActiveIfFirst: true)
        refreshConfiguredCache()
        let who = result.accountLabel.map { " (\($0))" } ?? ""
        app.showHUD("Đã kết nối \(snapshot.vendor.displayName)\(who)")

        let savedID = snapshot.id
        let secret = result.secret
        Task {
            if let models = try? await AIModelDiscovery.fetchModels(for: snapshot, secret: secret), !models.isEmpty {
                await MainActor.run {
                    guard var latest = app.aiProviders.first(where: { $0.id == savedID }) else { return }
                    latest.discoveredModels = models
                    if !latest.textModels.contains(latest.selectedModel), let first = latest.textModels.first {
                        latest.selectedModel = first
                    }
                    app.upsertAIProvider(latest, setActiveIfFirst: false)
                }
            }
        }
    }

    private func commitQuickDeviceResult(
        secret: AIProviderSecret,
        expiresAt: Date?,
        resolvedBaseURL: String?,
        baseInstance: AIProviderInstance
    ) {
        var updated = baseInstance
        updated.authMode = .oauthDeviceCode
        updated.tokenExpiresAt = expiresAt
        if let nextBase = resolvedBaseURL, !nextBase.isEmpty {
            updated.baseURL = nextBase
        }
        if let email = OAuthJWTHelper.extractAccountLabel(from: secret.idToken.isEmpty ? secret.accessToken : secret.idToken) {
            updated.accountLabel = email
        } else if updated.vendor == .githubCopilot {
            updated.accountLabel = "GitHub Copilot"
        }
        let snapshot = updated
        AIProviderSecretVault.save(secret, instanceID: snapshot.id)
        app.upsertAIProvider(snapshot, setActiveIfFirst: true)
        refreshConfiguredCache()
        app.showHUD("Đã kết nối \(snapshot.vendor.displayName)")

        let savedID = snapshot.id
        Task {
            if let models = try? await AIModelDiscovery.fetchModels(for: snapshot, secret: secret), !models.isEmpty {
                await MainActor.run {
                    guard var latest = app.aiProviders.first(where: { $0.id == savedID }) else { return }
                    latest.discoveredModels = models
                    if !latest.textModels.contains(latest.selectedModel), let first = latest.textModels.first {
                        latest.selectedModel = first
                    }
                    app.upsertAIProvider(latest, setActiveIfFirst: false)
                }
            }
        }
    }

    private func refreshConfiguredCache() {
        var next = Set<String>()
        for inst in app.aiProviders {
            if inst.authMode == .keyless {
                next.insert(inst.id)
            } else {
                let secret = AIProviderSecretVault.load(instanceID: inst.id)
                if !secret.effectiveCredential(for: inst.authMode).isEmpty {
                    next.insert(inst.id)
                }
            }
        }
        configuredIDs = next
    }

    private func saveDeepL() {
        app.aiConfig.deepLApiKey = deepLKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        app.applyAIConfig()
        app.showHUD("Đã lưu khóa DeepL")
    }
}

private struct ProviderInstanceRow: View {
    @EnvironmentObject private var app: AppModel
    var instance: AIProviderInstance
    var isConfigured: Bool
    var isActiveText: Bool
    var isActiveTTS: Bool

    var body: some View {
        let brandColor = Color(hex: instance.vendor.accentHex)
        let iconInk = Color.contrastingInk(forHex: instance.vendor.accentHex)

        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    .fill(brandColor)
                    .frame(width: 40, height: 40)
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                    )
                Image(systemName: instance.vendor.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(iconInk)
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
                        .fill(isConfigured && instance.isEnabled ? app.theme.successColor : app.theme.warningColor)
                        .frame(width: 6, height: 6)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }

    private var statusSubtitle: String {
        var parts: [String] = []
        if let account = instance.accountLabel, !account.isEmpty {
            parts.append(account)
        }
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
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    var onAdded: ((AIProviderInstance) -> Void)? = nil

    private var oauthAccountVendors: [AIProviderVendor] {
        [.openAI, .xAI, .anthropic, .githubCopilot, .openRouter, .antigravity]
    }

    private var cloudVendors: [AIProviderVendor] {
        [.gemini, .deepSeek, .groq, .kimiCode, .xyris]
    }

    private var voiceAndLocalVendors: [AIProviderVendor] {
        [.localOnDevice, .elevenLabs, .azureSpeech, .ollamaLocal, .localTTS, .customOpenAI]
    }

    var body: some View {
        CompatNavigationStack {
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
        let brandColor = Color(hex: vendor.accentHex)
        let iconInk = Color.contrastingInk(forHex: vendor.accentHex)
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
                    .foregroundStyle(iconInk)
                    .frame(width: 38, height: 38)
                    .background(brandColor, in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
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

// MARK: - Open-Minis-Grade Unified 2-Step OAuth Login Sheet (In-App + External Browser + PC/Web)

private struct OAuthLoginSheet: View {
    var instance: AIProviderInstance
    var onSwitchToDeviceCode: (() -> Void)? = nil
    var onSuccess: (OAuthSignInResult) -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var session: PreparedOAuthSession?
    @State private var prepareError: String?
    @State private var isPreparing = true
    @State private var useClaudeCopyCodeFlow = true
    @State private var manualPasteDraft = ""
    @State private var copiedLinkHint: String?
    @State private var safariItem: SafariURLItem?

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard

                    if instance.vendor == .anthropic {
                        Picker("Chế độ xác thực Claude", selection: $useClaudeCopyCodeFlow) {
                            Text("Mã xác thực (Mọi trình duyệt)").tag(true)
                            Text("Loopback tự động").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .compatOnChange(of: useClaudeCopyCodeFlow) { _, _ in
                            Task { await prepareSession() }
                        }
                    }

                    if isPreparing {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Đang khởi tạo phiên OAuth an toàn (PKCE)…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(24)
                        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
                    } else if let prepareError {
                        errorCard(message: prepareError)
                    } else if let session {
                        if session.isGoogleFlow || instance.vendor == .antigravity || instance.vendor == .gemini || instance.vendor == .customOpenAI {
                            redirectURIBanner(uri: session.redirectURI)
                        }

                        stepOneCard(session: session)
                        stepTwoCard(session: session)
                    }
                }
                .padding(16)
            }
            .background(MetallicCanvasBackground(animated: false))
            .navigationTitle("Đăng nhập \(instance.vendor.displayName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") {
                        session?.cancel()
                        dismiss()
                    }
                }
            }
            .onAppear {
                app.isOAuthSheetPresented = true
            }
            .onDisappear {
                app.isOAuthSheetPresented = false
                session?.cancel()
            }
            .task {
                await prepareSession()
            }
            .compatOnChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    Task {
                        await session?.loopbackServer?.restartIfNeeded()
                    }
                }
            }
            .compatOnChange(of: session?.state) { _, newState in
                guard case .succeeded(let result) = newState else { return }
                safariItem = nil
                HapticTap.success()
                onSuccess(result)
                dismiss()
            }
            .sheet(item: $safariItem) { item in
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
        .compatPresentationDetents([.large])
    }

    private var headerCard: some View {
        let brandColor = Color(hex: instance.vendor.accentHex)
        let iconInk = Color.contrastingInk(forHex: instance.vendor.accentHex)
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                    .fill(brandColor)
                    .frame(width: 44, height: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                    )
                Image(systemName: instance.vendor.symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(iconInk)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(instance.vendor.displayName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(instance.vendor.oauthHonestNote ?? "OAuth 2.0 PKCE")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private func redirectURIBanner(uri: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Redirect URI đã đăng ký")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(uri)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button {
                ClipboardAutoImportCoordinator.copyToPasteboard(uri)
                HapticTap.light()
                copiedLinkHint = "Đã chép Redirect URI."
            } label: {
                Label("Chép", systemImage: "doc.on.doc")
            }
            .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private func stepOneCard(session: PreparedOAuthSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Bước 1")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(app.theme.filledAccentColor, in: Capsule())
                Text("Mở trang đăng nhập tài khoản")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            if let safeItem = SafariURLItem(validatedURL: session.authorizeURL) {
                Button {
                    HapticTap.medium()
                    copiedLinkHint = nil
                    safariItem = safeItem
                } label: {
                    Label("Đăng nhập trong ứng dụng", systemImage: "safari.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary))
            }

            Button {
                HapticTap.light()
                copiedLinkHint = "Nếu không tự quay lại, dán URL vào Bước 2."
                openURL(session.authorizeURL)
            } label: {
                Label("Mở trình duyệt ngoài (Safari / Chrome)", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(MeineButtonStyle(.secondary))

            Button {
                ClipboardAutoImportCoordinator.copyToPasteboard(session.authorizeURL.absoluteString)
                HapticTap.light()
                copiedLinkHint = "Đã chép link. Dán URL kết quả vào Bước 2."
            } label: {
                Label("Sao chép liên kết (Mở trên PC / Web App)", systemImage: "doc.on.doc")
            }
            .buttonStyle(MeineButtonStyle(.subtle))

            if let copiedLinkHint {
                Text(copiedLinkHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if instance.vendor == .xAI, let onSwitchToDeviceCode {
                Divider()
                Button {
                    HapticTap.light()
                    session.cancel()
                    onSwitchToDeviceCode()
                } label: {
                    Label("Hoặc đăng nhập bằng mã thiết bị (Device Code)", systemImage: "qrcode")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private func stepTwoCard(session: PreparedOAuthSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Bước 2")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentInkColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(app.theme.filledAccentColor, in: Capsule())
                Text(session.isClaudeCopyCodeFlow ? "Dán mã xác thực từ claude.ai" : "Hoàn tất tự động hoặc dán URL / Mã")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            switch session.state {
            case .waitingForLogin:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(session.isClaudeCopyCodeFlow
                         ? "Chép mã từ Claude rồi dán bên dưới."
                         : "Hoặc dán URL callback / mã bên dưới.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .exchanging:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Đang đổi mã xác thực với \(instance.vendor.displayName)…")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            case .failed(let message):
                errorCard(message: message)
            case .succeeded:
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(app.theme.successColor)
                    Text("Đã đăng nhập thành công!")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.successColor)
                }
            }

            HStack(spacing: 8) {
                TextField(
                    session.isClaudeCopyCodeFlow ? "Dán chuỗi CODE#STATE…" : "Dán http://localhost:… hoặc mã code",
                    text: $manualPasteDraft
                )
                .font(.system(.caption, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 11)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7))
                .onSubmit {
                    submitManualPaste(session: session)
                }

                CompatPasteStringButton(tint: app.theme.filledAccentColor) { raw in
                    let first = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !first.isEmpty {
                        manualPasteDraft = first
                        submitManualPaste(session: session)
                    }
                }
            }

            if !manualPasteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    HapticTap.medium()
                    submitManualPaste(session: session)
                } label: {
                    Label("Xác nhận mã & Hoàn tất", systemImage: "checkmark.shield.fill")
                }
                .buttonStyle(MeineButtonStyle(.primary))
                .disabled(session.state == .exchanging)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: app.theme.cardCornerRadius, border: app.theme.hairlineBorderColor)
    }

    private func errorCard(message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(app.theme.warningColor)
                Text(message)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                HapticTap.light()
                manualPasteDraft = ""
                Task { await prepareSession() }
            } label: {
                Label("Tạo phiên mới", systemImage: "arrow.clockwise")
            }
            .buttonStyle(MeineButtonStyle(.secondary, fullWidth: false, compact: true))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(app.theme.warningColor.opacity(0.14), in: app.theme.controlShape())
    }

    private func prepareSession() async {
        isPreparing = true
        prepareError = nil
        session?.cancel()
        session = nil
        do {
            let prepared = try await AIProviderOAuthSession.shared.preparePKCESession(
                for: instance,
                useClaudeCopyCodeFlow: useClaudeCopyCodeFlow
            )
            session = prepared
        } catch let err as AIGatewayError {
            prepareError = err.hudText
        } catch {
            prepareError = error.localizedDescription
        }
        isPreparing = false
    }

    private func submitManualPaste(session: PreparedOAuthSession) {
        let raw = manualPasteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        Task {
            await AIProviderOAuthSession.shared.completePreparedSessionWithPastedInput(session, rawInput: raw)
        }
    }
}

struct AIProviderDetailView: View {
    private enum ProviderEditorSheet: Identifiable {
        case oauthLogin
        case deviceLogin
        case safariPortal(SafariURLItem)

        var id: String {
            switch self {
            case .oauthLogin: return "oauth-login"
            case .deviceLogin: return "device-login"
            case .safariPortal(let item): return "safari:\(item.id)"
            }
        }
    }

    let instanceID: String
    var autoStartOAuth: Bool = false
    var ephemeralDraft: AIProviderInstance? = nil
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var draft = AIProviderInstance(vendor: .openAI)
    @State private var apiKeyDraft = ""
    @State private var bearerDraft = ""
    @State private var oauthClientSecretDraft = ""
    @State private var customModelDraft = ""
    @State private var activeSheet: ProviderEditorSheet?
    @State private var didTriggerAutoOAuth = false
    @State private var awaitingExternalPortalReturn = false
    @State private var showManualConfig = false
    @State private var discovering = false
    @State private var testing = false
    @State private var statusBanner: String?
    @State private var statusError = false
    @State private var cachedConfigured = false
    @State private var cachedMaskedPreview = ""

    private var loaded: AIProviderInstance? {
        app.aiProviders.first { $0.id == instanceID }
    }

    var body: some View {
        Form {
            // 1. Account, Auth Mode & Direct OAuth Sign-In
            Section("Xác thực & Tài khoản") {
                if cachedConfigured {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(app.theme.successColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.accountLabel?.isEmpty == false ? (draft.accountLabel ?? "Đã kết nối") : "Đã kết nối")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            HStack(spacing: 6) {
                                Text(draft.authMode == .keyless ? "Mạng cục bộ" : cachedMaskedPreview)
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

                if draft.vendor.supportedAuthModes.count > 1 {
                    Picker("Phương thức", selection: $draft.authMode) {
                        ForEach(draft.vendor.supportedAuthModes) { mode in
                            Label(mode.badge, systemImage: mode.symbol).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(app.theme.filledAccentColor)
                    .compatOnChange(of: draft.authMode) { _, _ in
                        refreshSecretPreview()
                    }
                }

                switch draft.authMode {
                case .oauthPKCE:
                    if !draft.vendor.supportsZeroConfigOAuth {
                        let expectedURI = AIProviderOAuthSession.recommendedLoopbackRedirectURI(for: draft.vendor)
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Redirect URI (thêm vào OAuth Client)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(expectedURI)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                ClipboardAutoImportCoordinator.copyToPasteboard(expectedURI)
                                HapticTap.light()
                                statusError = false
                                statusBanner = "Đã chép Redirect URI."
                            } label: {
                                Label("Chép", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                        }

                        TextField("OAuth Client ID", text: $draft.oauthClientID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("OAuth Client Secret (tùy chọn)", text: $oauthClientSecretDraft)
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if draft.vendor == .customOpenAI {
                            TextField("Authorize URL", text: $draft.oauthAuthorizeURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField("Token URL", text: $draft.oauthTokenURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }

                    Button {
                        HapticTap.medium()
                        launchPrimaryWebLogin()
                    } label: {
                        Label(
                            cachedConfigured ? "Đăng nhập lại OAuth" : draft.vendor.webLoginButtonTitle,
                            systemImage: "person.badge.key.fill"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                    .disabled(!draft.canAutoLaunchWebOAuth)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                case .oauthDeviceCode:
                    if !draft.canAutoLaunchWebOAuth {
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
                                Label("Tự nạp cấu hình OIDC xAI", systemImage: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                        }
                    }

                    Button {
                        HapticTap.medium()
                        saveChanges()
                        activeSheet = .deviceLogin
                    } label: {
                        Label(
                            cachedConfigured ? "Đăng nhập lại bằng mã thiết bị" : "Đăng nhập bằng mã thiết bị",
                            systemImage: "qrcode"
                        )
                    }
                    .buttonStyle(MeineButtonStyle(.primary))
                    .disabled(!draft.canAutoLaunchWebOAuth)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                case .apiKey:
                    HStack(spacing: 8) {
                        SecureField("Nhập API Key", text: $apiKeyDraft)
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        CompatPasteStringButton(tint: app.theme.filledAccentColor) { raw in
                            applyPastedTokenOrKey(raw)
                        }
                    }

                    if let portalURL = draft.vendor.webLoginPortalURL {
                        HStack(spacing: 10) {
                            if let safeItem = SafariURLItem(validatedURL: portalURL) {
                                Button {
                                    HapticTap.light()
                                    activeSheet = .safariPortal(safeItem)
                                } label: {
                                    Label("Lấy khóa trong app", systemImage: "safari.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                            }
                            Button {
                                HapticTap.light()
                                awaitingExternalPortalReturn = true
                                openURL(portalURL)
                            } label: {
                                Label("Safari ngoài", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(MeineButtonStyle(.subtle, fullWidth: false, compact: true))
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }

                case .manualBearer:
                    HStack(spacing: 8) {
                        SecureField("Access Token (sk-ant-oat… / ya29… / Bearer)", text: $bearerDraft)
                            .font(.system(.body, design: .monospaced))
                            .textContentType(.oneTimeCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        CompatPasteStringButton(tint: app.theme.filledAccentColor) { raw in
                            applyPastedTokenOrKey(raw)
                        }
                    }

                case .keyless:
                    Label("Máy chủ mạng nội bộ — không cần khóa xác thực.", systemImage: "checkmark.shield")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
                        let uniqueTextModels = Array(NSOrderedSet(array: draft.textModels).compactMap { $0 as? String })
                        ForEach(uniqueTextModels, id: \.self) { m in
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
                        let uniqueSpeechModels = Array(NSOrderedSet(array: draft.speechModels).compactMap { $0 as? String })
                        ForEach(uniqueSpeechModels, id: \.self) { m in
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

            // 3. Collapsed Advanced Endpoint & OAuth Override Config
            Section {
                DisclosureGroup("Cấu hình nâng cao & Endpoint", isExpanded: $showManualConfig) {
                    TextField("Tên hiển thị", text: $draft.label)
                    Toggle("Kích hoạt", isOn: $draft.isEnabled)
                        .tint(app.theme.filledAccentColor)

                    if draft.authMode == .oauthPKCE {
                        TextField("Authorize URL", text: $draft.oauthAuthorizeURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Token URL", text: $draft.oauthTokenURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Scopes", text: $draft.oauthScope)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        if draft.vendor == .antigravity {
                            TextField("Google Cloud Project ID (tùy chọn)", text: Binding(
                                get: { draft.cloudProjectID ?? "" },
                                set: { draft.cloudProjectID = $0.isEmpty ? nil : $0 }
                            ))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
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

                    TextField("Voice ID tùy chỉnh", text: Binding(
                        get: {
                            LocalAIModelCatalog.displayVoiceCode(
                                for: draft.ttsVoiceID,
                                extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                            )
                        },
                        set: { next in
                            draft.ttsVoiceID = LocalAIModelCatalog.normalizeVoiceInputToStorageToken(
                                next,
                                extraPacks: LocalAIModelManager.shared.userImportedVoicePacks
                            )
                        }
                    ))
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
                    HStack(spacing: 8) {
                        Image(systemName: statusError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(statusError ? app.theme.warningColor : app.theme.successColor)
                        Text(statusBanner)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(statusError ? app.theme.warningColor : app.theme.successColor)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) {
                                self.statusBanner = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Đóng thông báo")
                    }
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
            if let existing = loaded ?? ephemeralDraft {
                draft = existing
                let secret = AIProviderSecretVault.load(instanceID: existing.id)
                apiKeyDraft = secret.apiKey
                bearerDraft = secret.accessToken
                oauthClientSecretDraft = secret.oauthClientSecret
                refreshSecretPreview(using: secret)
                if autoStartOAuth && !didTriggerAutoOAuth && existing.canAutoLaunchWebOAuth && secret.effectiveCredential(for: existing.authMode).isEmpty {
                    didTriggerAutoOAuth = true
                    launchPrimaryWebLogin()
                }
            }
        }
        .task(id: statusBanner) {
            // Keep error banners persistent until dismissed; only auto-dismiss non-error info banners.
            guard statusBanner != nil, !statusError else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, !statusError else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                statusBanner = nil
            }
        }
        .compatOnChange(of: scenePhase) { _, newPhase in
            if newPhase == .active && awaitingExternalPortalReturn {
                awaitingExternalPortalReturn = false
                captureClipboardKeyIfValid(forcePaste: false)
            }
        }
        .sheet(item: $activeSheet, onDismiss: {
            if awaitingExternalPortalReturn {
                awaitingExternalPortalReturn = false
                captureClipboardKeyIfValid(forcePaste: false)
            }
            refreshSecretPreview()
        }) { sheet in
            switch sheet {
            case .oauthLogin:
                OAuthLoginSheet(
                    instance: draft,
                    onSwitchToDeviceCode: draft.vendor == .xAI ? {
                        draft.authMode = .oauthDeviceCode
                        saveChanges()
                        activeSheet = nil
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 280_000_000)
                            activeSheet = .deviceLogin
                        }
                    } : nil
                ) { result in
                    applyOAuthResult(result)
                }
            case .deviceLogin:
                DeviceCodeLoginSheet(instance: draft) { secret, expiresAt, resolvedBaseURL in
                    AIProviderSecretVault.save(secret, instanceID: draft.id)
                    bearerDraft = secret.accessToken
                    draft.tokenExpiresAt = expiresAt
                    if let nextBase = resolvedBaseURL, !nextBase.isEmpty {
                        draft.baseURL = nextBase
                    }
                    if let email = OAuthJWTHelper.extractAccountLabel(from: secret.idToken.isEmpty ? secret.accessToken : secret.idToken) {
                        draft.accountLabel = email
                    } else if draft.vendor == .githubCopilot {
                        draft.accountLabel = "GitHub Copilot"
                    }
                    saveChanges()
                    statusError = false
                    statusBanner = "Đã đăng nhập tài khoản thành công."
                    Task { await discoverModels() }
                }
            case .safariPortal(let item):
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
                    .onDisappear {
                        captureClipboardKeyIfValid(forcePaste: false)
                    }
            }
        }
    }

    private func refreshSecretPreview(using preloaded: AIProviderSecret? = nil) {
        let secret = preloaded ?? AIProviderSecretVault.load(instanceID: draft.id)
        cachedConfigured = draft.authMode == .keyless || !secret.effectiveCredential(for: draft.authMode).isEmpty
        cachedMaskedPreview = secret.maskedPreview(for: draft.authMode)
    }

    private func launchPrimaryWebLogin() {
        if draft.vendor == .openAI && (draft.oauthHostID ?? "").isEmpty {
            draft.oauthHostID = "urn:uuid:\(UUID().uuidString.lowercased())"
        }
        saveChanges()
        if draft.authMode == .oauthPKCE && draft.canAutoLaunchWebOAuth {
            activeSheet = .oauthLogin
        } else if draft.authMode == .oauthDeviceCode && draft.canAutoLaunchWebOAuth {
            activeSheet = .deviceLogin
        } else if draft.vendor.supportsZeroConfigOAuth {
            if draft.vendor == .githubCopilot {
                draft.authMode = .oauthDeviceCode
                saveChanges()
                activeSheet = .deviceLogin
            } else {
                draft.authMode = .oauthPKCE
                saveChanges()
                activeSheet = .oauthLogin
            }
        } else if let portalURL = draft.vendor.webLoginPortalURL,
                  let safeItem = SafariURLItem(validatedURL: portalURL) {
            activeSheet = .safariPortal(safeItem)
        } else {
            showManualConfig = true
        }
    }

    private func applyOAuthResult(_ result: OAuthSignInResult) {
        AIProviderSecretVault.save(result.secret, instanceID: draft.id)
        apiKeyDraft = result.secret.apiKey
        bearerDraft = result.secret.accessToken
        oauthClientSecretDraft = result.secret.oauthClientSecret
        draft.tokenExpiresAt = result.expiresAt
        if let issued = result.issuedClientID, !issued.isEmpty {
            draft.oauthIssuedClientID = issued
        }
        if let email = result.accountLabel, !email.isEmpty {
            draft.accountLabel = email
        }
        if let acctID = result.accountID, !acctID.isEmpty {
            draft.oauthAccountID = acctID
        }
        if let scopes = result.grantedScopes, !scopes.isEmpty {
            draft.oauthGrantedScopes = scopes
        }
        if let proj = result.cloudProjectID, !proj.isEmpty {
            draft.cloudProjectID = proj
        }
        if let resolvedBase = result.resolvedBaseURL, !resolvedBase.isEmpty {
            draft.baseURL = resolvedBase
        }
        if let recModel = result.recommendedModel, !recModel.isEmpty {
            draft.selectedModel = recModel
        }
        saveChanges()
        HapticTap.success()
        statusError = false
        statusBanner = result.accountLabel.map { "Đã đăng nhập \($0)." } ?? "Đã đăng nhập thành công."
        Task { await discoverModels() }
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
        let preservedClientSecret = oauthClientSecretDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let emptySecret = AIProviderSecret(oauthClientSecret: preservedClientSecret)
        AIProviderSecretVault.save(emptySecret, instanceID: draft.id)
        apiKeyDraft = ""
        bearerDraft = ""
        draft.accountLabel = nil
        draft.oauthAccountID = nil
        draft.tokenExpiresAt = nil
        draft.oauthGrantedScopes = nil
        saveChanges()
        refreshSecretPreview(using: emptySecret)
        statusError = false
        statusBanner = "Đã đăng xuất tài khoản."
    }

    private func applyPastedTokenOrKey(_ raw: String) {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.lowercased().hasPrefix("bearer ") {
            token = String(token.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !token.isEmpty else { return }
        if draft.authMode == .manualBearer
            || token.hasPrefix("sk-ant-oat")
            || token.hasPrefix("ya29.")
            || token.hasPrefix("gho_") {
            draft.authMode = .manualBearer
            bearerDraft = token
        } else {
            draft.authMode = .apiKey
            apiKeyDraft = token
        }
        saveChanges()
        HapticTap.success()
        statusError = false
        statusBanner = "Đã dán và lưu an toàn."
        Task { await discoverModels() }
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
        applyPastedTokenOrKey(token)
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
        existingSecret.oauthClientSecret = oauthClientSecretDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        AIProviderSecretVault.save(existingSecret, instanceID: draft.id)
        app.upsertAIProvider(draft, setActiveIfFirst: true)
        refreshSecretPreview(using: existingSecret)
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
                if let nextBase = refreshed.resolvedBaseURL, !nextBase.isEmpty {
                    draft.baseURL = nextBase
                }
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
            if let nextBase = refreshed.resolvedBaseURL, !nextBase.isEmpty {
                draft.baseURL = nextBase
            }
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
        } catch {
            statusBanner = error.localizedDescription
            statusError = true
        }
    }
}

private struct DeviceCodeLoginSheet: View {
    var instance: AIProviderInstance
    var onSuccess: (AIProviderSecret, Date?, String?) -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var auth: AIDeviceFlowClient.DeviceAuthorization?
    @State private var statusText = "Đang tạo mã đăng nhập…"
    @State private var errorText: String?
    @State private var pollTask: Task<Void, Never>?
    @State private var safariItem: SafariURLItem?
    @State private var didComplete = false

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let auth {
                        Text("Đã chép mã:")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Text(auth.userCode)
                            .font(.system(.largeTitle, design: .monospaced).weight(.bold))
                            .compatTracking(4)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                            .padding(.horizontal, 24)
                            .padding(.vertical, 14)
                            .liquidGlassCard(cornerRadius: app.theme.cardCornerRadius)

                        Text(auth.verificationURI)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        VStack(spacing: 10) {
                            if let url = URL(string: auth.openURL),
                               let safeItem = SafariURLItem(validatedURL: url) {
                                Button {
                                    ClipboardAutoImportCoordinator.copyToPasteboard(auth.userCode)
                                    HapticTap.medium()
                                    safariItem = safeItem
                                } label: {
                                    Label("Chép mã & Mở trong ứng dụng", systemImage: "safari.fill")
                                }
                                .buttonStyle(MeineButtonStyle(.primary))
                            }

                            if let url = URL(string: auth.openURL) {
                                Button {
                                    ClipboardAutoImportCoordinator.copyToPasteboard(auth.userCode)
                                    HapticTap.light()
                                    statusText = "Đang chờ bạn xác nhận trên trình duyệt ngoài…"
                                    openURL(url)
                                } label: {
                                    Label("Mở bằng Safari / Trình duyệt ngoài", systemImage: "arrow.up.right.square")
                                }
                                .buttonStyle(MeineButtonStyle(.secondary))
                            }

                            HStack(spacing: 10) {
                                Button {
                                    ClipboardAutoImportCoordinator.copyToPasteboard(auth.userCode)
                                    HapticTap.light()
                                    statusText = "Đã sao chép mã \(auth.userCode)."
                                } label: {
                                    Label("Chép mã", systemImage: "doc.on.doc")
                                }
                                .buttonStyle(MeineButtonStyle(.subtle, compact: true))

                                Button {
                                    ClipboardAutoImportCoordinator.copyToPasteboard(auth.openURL)
                                    HapticTap.light()
                                    statusText = "Đã chép link — mở trên PC rồi nhập mã \(auth.userCode)."
                                } label: {
                                    Label("Chép link (PC)", systemImage: "laptopcomputer")
                                }
                                .buttonStyle(MeineButtonStyle(.subtle, compact: true))
                            }
                        }

                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(statusText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 4)
                    } else if let errorText {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(app.theme.warningColor)
                        Text(errorText)
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                        Button {
                            self.errorText = nil
                            Task { await startDeviceFlow() }
                        } label: {
                            Label("Thử lại", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(MeineButtonStyle(.secondary))
                    } else {
                        ProgressView(statusText)
                            .padding(.top, 32)
                    }
                }
                .padding(20)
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
            .onAppear {
                app.isOAuthSheetPresented = true
            }
            .onDisappear {
                app.isOAuthSheetPresented = false
                pollTask?.cancel()
            }
            .task { await startDeviceFlow() }
            .compatOnChange(of: scenePhase) { _, newPhase in
                if newPhase == .active, let current = auth, !didComplete {
                    Task { await pollOnceImmediate(for: current) }
                }
            }
            .sheet(item: $safariItem) { item in
                InAppSafariView(url: item.url)
                    .ignoresSafeArea()
            }
        }
        .compatPresentationDetents([.large])
    }

    private func handlePollOutcome(_ outcome: AIDeviceFlowClient.PollOutcome) async -> Bool {
        switch outcome {
        case .success(let token, let refresh, let expiresIn):
            guard !didComplete else { return true }
            didComplete = true
            pollTask?.cancel()
            safariItem = nil
            if instance.vendor == .githubCopilot {
                statusText = "Đang kích hoạt phiên Copilot…"
                do {
                    let copilot = try await AIProviderOAuthSession.exchangeGitHubCopilotSessionToken(githubToken: token)
                    let secret = AIProviderSecret(accessToken: copilot.sessionToken, refreshToken: token)
                    onSuccess(secret, copilot.expiresAt, copilot.apiBaseURL)
                    dismiss()
                    return true
                } catch {
                    didComplete = false
                    errorText = (error as? AIGatewayError)?.hudText ?? error.localizedDescription
                    auth = nil
                    return true
                }
            }
            let secret = AIProviderSecret(accessToken: token, refreshToken: refresh ?? "")
            let exp = expiresIn.map { Date().addingTimeInterval($0) }
            onSuccess(secret, exp, nil)
            dismiss()
            return true
        case .pending:
            statusText = "Đang chờ bạn bấm xác nhận…"
            return false
        case .slowDown:
            return false
        case .denied(let msg), .expired(let msg), .fatal(let msg):
            pollTask?.cancel()
            safariItem = nil
            errorText = msg
            auth = nil
            return true
        }
    }

    private func pollOnceImmediate(for res: AIDeviceFlowClient.DeviceAuthorization) async {
        guard !didComplete else { return }
        statusText = "Đang kiểm tra trạng thái xác thực…"
        do {
            let outcome = try await AIDeviceFlowClient.pollOnce(
                tokenURL: instance.oauthTokenURL,
                clientID: instance.oauthClientID,
                deviceCode: res.deviceCode
            )
            _ = await handlePollOutcome(outcome)
        } catch {
            if AIDeviceFlowClient.isRetryableBackgroundNetworkError(error) {
                statusText = "Đang khôi phục kết nối…"
            }
        }
    }

    private func startDeviceFlow() async {
        didComplete = false
        pollTask?.cancel()
        do {
            let res = try await AIDeviceFlowClient.requestCode(
                deviceURL: instance.oauthDeviceURL,
                clientID: instance.oauthClientID,
                scope: instance.oauthScope
            )
            auth = res
            ClipboardAutoImportCoordinator.copyToPasteboard(res.userCode)
            HapticTap.light()
            statusText = "Đang chờ xác thực…"

            pollTask = Task {
                var interval = res.interval
                let deadline = Date().addingTimeInterval(res.expiresIn)
                while !Task.isCancelled && !didComplete && Date() < deadline {
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                    guard !Task.isCancelled, !didComplete else { return }
                    do {
                        let outcome = try await AIDeviceFlowClient.pollOnce(
                            tokenURL: instance.oauthTokenURL,
                            clientID: instance.oauthClientID,
                            deviceCode: res.deviceCode
                        )
                        guard !Task.isCancelled, !didComplete else { return }
                        if case .slowDown = outcome {
                            interval += 5
                            continue
                        }
                        if await handlePollOutcome(outcome) {
                            return
                        }
                    } catch {
                        // Never abort polling if iOS suspended sockets while user switched to external Safari!
                        if AIDeviceFlowClient.isRetryableBackgroundNetworkError(error) {
                            statusText = "Đang chờ mạng trở lại…"
                            continue
                        }
                        safariItem = nil
                        errorText = (error as? AIGatewayError)?.hudText ?? error.localizedDescription
                        auth = nil
                        return
                    }
                }
                if !Task.isCancelled && !didComplete {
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

// MARK: - iOS 15+ Compatible Paste String Button

private struct CompatPasteStringButton: View {
    let tint: Color
    let onPaste: (String) -> Void

    var body: some View {
        if #available(iOS 16.0, *) {
            PasteButton(payloadType: String.self) { items in
                if let first = items.first {
                    onPaste(first)
                }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.capsule)
            .tint(tint)
        } else {
            Button {
                if let raw = UIPasteboard.general.string {
                    onPaste(raw)
                }
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(tint)
            .accessibilityLabel("Dán")
        }
    }
}

// MARK: - Open Minis-Style Voice Detail Screen (Giọng Meine Studio v8 24kHz: Nắng · Mưa · Cầu Vồng)

struct MeineStudioVoicesDetailView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var manager = LocalAIModelManager.shared

    var body: some View {
        let sharedCoreReady = manager.installedPackIDs.contains("vieneu-tts-v3-nano")
        List {
            Section {
                ForEach(manager.allAvailableVoicePacks) { vp in
                    let isInstalled = manager.installedVoicePackIDs.contains(vp.id)
                    let progress = manager.activeVoicePackDownloads[vp.id]
                    let token = LocalAIModelCatalog.meineVoiceToken(for: vp.id)
                    let isSelected = (manager.selectedCustomVoicePackID == vp.id
                        || manager.preferredLocalTTSVoice.caseInsensitiveCompare(token) == .orderedSame)
                        && isInstalled
                    let isPreviewing = manager.activePreviewVoicePackID == vp.id

                    HStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(isSelected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill)
                                .frame(width: 38, height: 38)
                            Image(systemName: vp.gender == "male" ? "person.wave.2.fill" : "waveform")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.filledAccentColor)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(vp.displayName)
                                    .font(.body.weight(.semibold))
                                if isSelected {
                                    Text("Đang dùng")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(app.theme.successColor)
                                }
                            }
                            Text(vp.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if let progress {
                                ProgressView(value: progress)
                                    .tint(app.theme.filledAccentColor)
                                    .padding(.top, 2)
                            }
                            if let err = manager.lastErrorByVoicePack[vp.id], !err.isEmpty {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                                    .lineLimit(2)
                            }
                        }

                        Spacer()

                        if progress != nil {
                            Button {
                                HapticTap.light()
                                manager.cancelVoicePackDownload(id: vp.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        } else if isInstalled {
                            HStack(spacing: 8) {
                                Button {
                                    HapticTap.light()
                                    if isPreviewing {
                                        manager.stopVoicePackPreview()
                                    } else {
                                        manager.playVoicePackPreview(id: vp.id)
                                    }
                                } label: {
                                    Image(systemName: isPreviewing ? "stop.circle.fill" : "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(app.theme.filledAccentColor)
                                }
                                .buttonStyle(.plain)

                                if !isSelected {
                                    Button("Dùng") {
                                        HapticTap.selection()
                                        manager.selectedCustomVoicePackID = vp.id
                                        manager.preferredLocalTTSVoice = token
                                        app.activeTTSProviderID = AppModel.builtInLocalMeineVoicesProviderID
                                        app.novelAIVoiceOverride = token
                                        app.cinemaDefaults.subtitleDubbingAIVoiceOverride = token
                                        app.novelReaderDefaults.ttsUseGateway = true
                                        app.cinemaDefaults.subtitleDubbingUseAI = true
                                        app.persistSoon()
                                        app.showHUD("Đã bật giọng \(vp.displayName)")
                                    }
                                    .font(.caption.weight(.semibold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(app.theme.filledAccentColor)
                                    .controlSize(.small)
                                }
                            }
                        } else {
                            Button("Tải (\(vp.formattedSize))") {
                                HapticTap.light()
                                manager.downloadVoicePack(vp)
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                    .swipeActions(edge: .trailing) {
                        if isInstalled {
                            Button(role: .destructive) {
                                manager.removeVoicePack(id: vp.id)
                            } label: {
                                Label("Xóa", systemImage: "trash")
                            }
                        }
                    }
                }
            } header: {
                Text("Giọng Meine Studio 24kHz (Offline)")
            } footer: {
                if !sharedCoreReady {
                    Text("Lần tải đầu tiên tự động cài lõi tổng hợp Studio 24kHz dùng chung (~282 MB). Các giọng tiếp theo chỉ tải thêm ~0.8 MB.")
                } else {
                    Text("Lõi Studio 24kHz đã sẵn sàng — tải thêm giọng chỉ ~0.8 MB.")
                }
            }

            Section {
                NavigationLink {
                    LocalAIModelsView()
                } label: {
                    Label("Tải thêm giọng khác & Mô hình cục bộ", systemImage: "cpu")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Giọng Meine Studio")
        .navigationBarTitleDisplayMode(.inline)
    }
}



