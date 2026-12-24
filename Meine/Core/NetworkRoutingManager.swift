import CFNetwork
import Foundation
import Network
import Security
import SwiftUI
import UIKit
import WebKit

// MARK: - In-App Encrypted DNS (DoH) & Split-Tunnel Proxy / Worker Relay

enum MeineDNSProvider: String, CaseIterable, Identifiable, Codable, Sendable {
    case cloudflare
    case google
    case adguard
    case quad9
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cloudflare: return "Cloudflare (1.1.1.1)"
        case .google: return "Google (8.8.8.8)"
        case .adguard: return "AdGuard DNS"
        case .quad9: return "Quad9 (9.9.9.9)"
        case .custom: return "Tùy chỉnh (DoH)"
        }
    }

    var shortLabel: String {
        switch self {
        case .cloudflare: return "1.1.1.1"
        case .google: return "8.8.8.8"
        case .adguard: return "AdGuard"
        case .quad9: return "Quad9"
        case .custom: return "DoH"
        }
    }

    var subtitle: String {
        switch self {
        case .cloudflare: return "Nhanh, không lọc"
        case .google: return "Ổn định, toàn cầu"
        case .adguard: return "Kèm chặn quảng cáo"
        case .quad9: return "Chặn tên miền độc hại"
        case .custom: return "NextDNS / ControlD / riêng"
        }
    }

    var defaultDoHURL: String {
        switch self {
        case .cloudflare: return "https://cloudflare-dns.com/dns-query"
        case .google: return "https://dns.google/dns-query"
        case .adguard: return "https://dns.adguard-dns.com/dns-query"
        case .quad9: return "https://dns.quad9.net/dns-query"
        case .custom: return ""
        }
    }

    var defaultBootstrapIPs: [String] {
        switch self {
        case .cloudflare: return ["1.1.1.1", "1.0.0.1"]
        case .google: return ["8.8.8.8", "8.8.4.4"]
        case .adguard: return ["94.140.14.14", "94.140.15.15"]
        case .quad9: return ["9.9.9.9", "149.112.112.112"]
        case .custom: return []
        }
    }
}

enum MeineProxyProtocol: String, CaseIterable, Identifiable, Codable, Sendable {
    case socks5
    case http
    case https
    case workerRelay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .socks5: return "SOCKS5"
        case .http: return "HTTP"
        case .https: return "HTTPS (TLS)"
        case .workerRelay: return "Cloudflare Worker"
        }
    }

    var shortLabel: String {
        self == .workerRelay ? "Worker" : "Proxy"
    }

    var defaultPort: Int {
        switch self {
        case .socks5: return 1080
        case .http: return 8080
        case .https: return 443
        case .workerRelay: return 443
        }
    }
}

enum MeineProxyScope: String, CaseIterable, Identifiable, Codable, Sendable {
    case blockedOnly
    case allSources

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blockedOnly: return "Chỉ nguồn bị chặn"
        case .allSources: return "Toàn bộ nguồn trong app"
        }
    }
}

struct MeineNetworkRoutingConfig: Codable, Equatable, Sendable {
    var dnsEnabled: Bool = false
    var dnsProvider: MeineDNSProvider = .cloudflare
    var customDoHURL: String = ""
    var customBootstrapIPs: String = ""

    var proxyEnabled: Bool = false
    var proxyProtocol: MeineProxyProtocol = .socks5
    var proxyHost: String = ""
    var proxyPort: Int = 1080
    var proxyUsername: String = ""
    var workerURL: String = ""
    var proxyScope: MeineProxyScope = .blockedOnly
    var customProxiedDomains: String = ""
    var allowFailover: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dnsEnabled = try c.decodeIfPresent(Bool.self, forKey: .dnsEnabled) ?? false
        dnsProvider = try c.decodeIfPresent(MeineDNSProvider.self, forKey: .dnsProvider) ?? .cloudflare
        customDoHURL = try c.decodeIfPresent(String.self, forKey: .customDoHURL) ?? ""
        customBootstrapIPs = try c.decodeIfPresent(String.self, forKey: .customBootstrapIPs) ?? ""
        proxyEnabled = try c.decodeIfPresent(Bool.self, forKey: .proxyEnabled) ?? false
        proxyProtocol = try c.decodeIfPresent(MeineProxyProtocol.self, forKey: .proxyProtocol) ?? .socks5
        proxyHost = try c.decodeIfPresent(String.self, forKey: .proxyHost) ?? ""
        proxyPort = try c.decodeIfPresent(Int.self, forKey: .proxyPort) ?? 1080
        proxyUsername = try c.decodeIfPresent(String.self, forKey: .proxyUsername) ?? ""
        workerURL = try c.decodeIfPresent(String.self, forKey: .workerURL) ?? ""
        proxyScope = try c.decodeIfPresent(MeineProxyScope.self, forKey: .proxyScope) ?? .blockedOnly
        customProxiedDomains = try c.decodeIfPresent(String.self, forKey: .customProxiedDomains) ?? ""
        allowFailover = try c.decodeIfPresent(Bool.self, forKey: .allowFailover) ?? false
    }

    var resolvedDoHURLString: String {
        let raw = dnsProvider == .custom ? customDoHURL : dnsProvider.defaultDoHURL
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var resolvedDoHURL: URL? {
        guard let url = URL(string: resolvedDoHURLString),
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    var resolvedBootstrapIPs: [String] {
        if dnsProvider != .custom {
            return dnsProvider.defaultBootstrapIPs
        }
        return Self.parseTokenList(customBootstrapIPs)
    }

    var cleanedProxyHost: String {
        let trimmed = proxyHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let parsed = URL(string: trimmed.contains("://") ? trimmed : "http://\(trimmed)"),
           let host = parsed.host, !host.isEmpty {
            return host
        }
        return trimmed
    }

    var resolvedWorkerURL: URL? {
        let trimmed = workerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              let host = url.host, !host.isEmpty,
              !MeineNetworkRoutingManager.isLoopbackOrPrivateHost(host) else {
            return nil
        }
        return url
    }

    var isProxyConfigurationValid: Bool {
        switch proxyProtocol {
        case .workerRelay:
            return resolvedWorkerURL != nil
        case .socks5, .http, .https:
            let host = cleanedProxyHost
            return !host.isEmpty && (1...65535).contains(proxyPort)
        }
    }

    var proxyValidationMessage: String? {
        guard proxyEnabled else { return nil }
        switch proxyProtocol {
        case .workerRelay:
            if workerURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Chưa nhập địa chỉ Cloudflare Worker (ví dụ https://ten.workers.dev)."
            }
            if resolvedWorkerURL == nil {
                return "Địa chỉ Worker không hợp lệ."
            }
        case .socks5, .http, .https:
            if cleanedProxyHost.isEmpty {
                return "Chưa nhập địa chỉ máy chủ Proxy."
            }
            if !(1...65535).contains(proxyPort) {
                return "Cổng Proxy phải nằm trong khoảng 1–65535."
            }
        }
        return nil
    }

    static func parseTokenList(_ raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: ",;\n\r \t"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func normalizeDomain(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty else { return nil }
        if s.contains("://"), let url = URL(string: s), let host = url.host {
            s = host.lowercased()
        } else {
            if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
            if let colon = s.firstIndex(of: ":") { s = String(s[..<colon]) }
        }
        while s.hasPrefix("*.") { s.removeFirst(2) }
        while s.hasPrefix(".") { s.removeFirst() }
        while s.hasPrefix("www.") { s.removeFirst(4) }
        guard !s.isEmpty, s.contains(".") else { return nil }
        return s
    }

    struct ParsedProxyInput: Equatable, Sendable {
        var proto: MeineProxyProtocol
        var host: String
        var port: Int
        var username: String?
        var password: String?
        var workerURL: String?
    }

    /// Parses pasted `socks5://user:pass@host:port`, `http://...`, `https://...`, `host:port`,
    /// or `https://name.workers.dev` strings.
    static func parseProxyInput(_ raw: String) -> ParsedProxyInput? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        if (lower.hasPrefix("https://") || lower.hasPrefix("http://")),
           let url = URL(string: trimmed),
           let host = url.host?.lowercased(),
           host.hasSuffix(".workers.dev") || host.contains("relay") || url.path.count > 1,
           url.port == nil {
            return ParsedProxyInput(
                proto: .workerRelay,
                host: host,
                port: 443,
                username: nil,
                password: nil,
                workerURL: trimmed
            )
        }

        let hasScheme = lower.contains("://")
        let normalized = hasScheme ? trimmed : "socks5://\(trimmed)"
        guard let comps = URLComponents(string: normalized),
              let host = comps.host?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else {
            return nil
        }

        let proto: MeineProxyProtocol
        switch (comps.scheme ?? "socks5").lowercased() {
        case "socks5", "socks5h", "socks":
            proto = .socks5
        case "http":
            proto = .http
        case "https":
            proto = .https
        default:
            return nil
        }

        let port = comps.port ?? proto.defaultPort
        guard (1...65535).contains(port) else { return nil }
        let user = comps.user?.removingPercentEncoding
        let pass = comps.password?.removingPercentEncoding
        return ParsedProxyInput(
            proto: proto,
            host: host,
            port: port,
            username: (user?.isEmpty == false) ? user : nil,
            password: (pass?.isEmpty == false) ? pass : nil,
            workerURL: nil
        )
    }
}

struct MeineNetworkTestResult: Equatable, Sendable {
    var ok: Bool
    var headline: String
    var detail: String
}

final class MeineNetworkRoutingManager: @unchecked Sendable {
    static let shared = MeineNetworkRoutingManager()
    static let didChangeNotification = Notification.Name("meine.network.routing.changed")

    private static let configDefaultsKey = "meine.network.routing.config.v1"
    private static let proxyPasswordAccount = "meine.network.proxy.password.v1"
    private static let workerTokenAccount = "meine.network.worker.token.v1"

    /// Default domains frequently blocked by regional ISPs (used only when scope == `.blockedOnly`).
    static let defaultBlockedDomains: Set<String> = [
        "123av.com", "123av.me", "sadie-shop.site",
        "supjav.com", "missav.ai", "missav.com", "missav.ws", "missav.live",
        "jable.tv", "javdb.com", "javbus.com", "javmenu.com",
        "hanime1.me", "hanime.tv", "hentaihaven.xxx", "octopusmanifest.org", "anpustream.com", "coverlanyvd.org",
        "nhentai.net", "e-hentai.org", "exhentai.org", "ehgt.org", "hath.network",
        "18comic.vip", "manhuabika.com", "wnacg.com",
        "xvideos.com", "xnxx.com", "xhamster.com", "pornhub.com",
        "spankbang.com", "eporner.com", "redgifs.com",
        "rou.video", "rouvideo.org", "rule34video.com",
        "91porn.com", "51cg1.com", "155.fun", "mrdsk.com",
        "fyptt.to", "tik.porn", "iwara.tv", "ixxx.com",
        "pornpics.com", "thumbzilla.com", "tubesafari.com",
        "book18.org", "cool18.com", "canovel.com", "69story.com",
        "literotica.com", "lushstories.com", "storiesonline.net",
        "cosplaytele.com", "nudecosplay.biz", "xiuren.biz",
        "danbooru.donmai.us", "gelbooru.com", "yande.re",
        "mangadex.org", "mangadex.network", "cuutruyen.net",
        "t.me", "x.com", "reddit.com", "pixiv.net", "pximg.net", "fanbox.cc"
    ]

    private static let builtInDoHHosts: Set<String> = [
        "cloudflare-dns.com", "dns.google", "dns.adguard-dns.com", "dns.quad9.net"
    ]

    private let lock = NSLock()
    private var _config: MeineNetworkRoutingConfig
    private var _proxyPassword: String
    private var _workerToken: String
    private var _dynamicBlockedDomains: Set<String> = []
    private var _rebuildHandlers: [@Sendable () -> Void] = []
    private var _didApplyEncryptedDNS: Bool = false

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.configDefaultsKey),
           let decoded = try? JSONDecoder().decode(MeineNetworkRoutingConfig.self, from: data) {
            _config = decoded
        } else {
            _config = MeineNetworkRoutingConfig()
        }
        if let pwData = KeychainStore.get(account: Self.proxyPasswordAccount),
           let pw = String(data: pwData, encoding: .utf8) {
            _proxyPassword = pw
        } else {
            _proxyPassword = ""
        }
        if let tokData = KeychainStore.get(account: Self.workerTokenAccount),
           let tok = String(data: tokData, encoding: .utf8) {
            _workerToken = tok
        } else {
            _workerToken = ""
        }
    }

    var config: MeineNetworkRoutingConfig {
        lock.withLock { _config }
    }

    var proxyPassword: String {
        lock.withLock { _proxyPassword }
    }

    var workerToken: String {
        lock.withLock { _workerToken }
    }

    func registerSessionRebuildHandler(_ handler: @escaping @Sendable () -> Void) {
        lock.withLock {
            _rebuildHandlers.append(handler)
        }
    }

    func update(
        config newConfig: MeineNetworkRoutingConfig,
        proxyPassword newPassword: String? = nil,
        workerToken newToken: String? = nil,
        applyImmediately: Bool = true
    ) {
        lock.withLock {
            _config = newConfig
            if let newPassword { _proxyPassword = newPassword }
            if let newToken { _workerToken = newToken }
        }
        if let data = try? JSONEncoder().encode(newConfig) {
            UserDefaults.standard.set(data, forKey: Self.configDefaultsKey)
        }
        if let newPassword {
            if newPassword.isEmpty {
                KeychainStore.remove(account: Self.proxyPasswordAccount)
            } else {
                KeychainStore.set(Data(newPassword.utf8), account: Self.proxyPasswordAccount)
            }
        }
        if let newToken {
            if newToken.isEmpty {
                KeychainStore.remove(account: Self.workerTokenAccount)
            } else {
                KeychainStore.set(Data(newToken.utf8), account: Self.workerTokenAccount)
            }
        }
        if applyImmediately {
            apply(clearDeadHosts: true)
        } else {
            postChanged()
        }
    }

    func resetToDefaults() {
        update(config: MeineNetworkRoutingConfig(), proxyPassword: "", workerToken: "", applyImmediately: true)
    }

    /// Dynamically registers domains from loaded plugins that declare `network.vpnHint == true`.
    func registerBlockedDomains(_ rawDomains: [String]) {
        var added = false
        var shouldReapply = false
        lock.withLock {
            for raw in rawDomains {
                guard let normalized = MeineNetworkRoutingConfig.normalizeDomain(raw),
                      !Self.isLoopbackOrPrivateHost(normalized) else { continue }
                if !Self.defaultBlockedDomains.contains(normalized),
                   _dynamicBlockedDomains.insert(normalized).inserted {
                    added = true
                }
            }
            shouldReapply = added && _config.proxyEnabled && _config.proxyScope == .blockedOnly
        }
        if shouldReapply {
            apply(clearDeadHosts: false)
        } else if added {
            postChanged()
        }
    }

    func effectiveBlockedDomains(for cfg: MeineNetworkRoutingConfig? = nil) -> [String] {
        let (activeCfg, dynamic) = lock.withLock { (cfg ?? _config, _dynamicBlockedDomains) }
        var combined = Self.defaultBlockedDomains.union(dynamic)
        for token in MeineNetworkRoutingConfig.parseTokenList(activeCfg.customProxiedDomains) {
            if let d = MeineNetworkRoutingConfig.normalizeDomain(token), !Self.isLoopbackOrPrivateHost(d) {
                combined.insert(d)
            }
        }
        return combined.sorted()
    }

    func isKnownBlockedHost(_ rawHost: String?) -> Bool {
        guard let host = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else { return false }
        for domain in effectiveBlockedDomains() {
            if host == domain || host.hasSuffix(".\(domain)") {
                return true
            }
        }
        return false
    }

    static func isLoopbackOrPrivateHost(_ rawHost: String) -> Bool {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host.isEmpty || host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" {
            return true
        }
        if host.hasSuffix(".local") || host.hasSuffix(".meine.local") || host.hasSuffix(".lan") || host.hasSuffix(".internal") {
            return true
        }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        if parts.count == 4 {
            let (a, b) = (parts[0], parts[1])
            if a == 10 || a == 127 || a == 0 { return true }
            if a == 192 && b == 168 { return true }
            if a == 169 && b == 254 { return true }
            if a == 172 && (16...31).contains(b) { return true }
            if a == 100 && (64...127).contains(b) { return true }
        }
        return false
    }

    func shouldRouteThroughProxy(host rawHost: String?, config overrideCfg: MeineNetworkRoutingConfig? = nil) -> Bool {
        let cfg = overrideCfg ?? config
        guard cfg.proxyEnabled, cfg.isProxyConfigurationValid else { return false }
        guard let host = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else { return false }
        if Self.isLoopbackOrPrivateHost(host) { return false }
        if Self.builtInDoHHosts.contains(host) { return false }
        if let dohHost = cfg.resolvedDoHURL?.host?.lowercased(), host == dohHost { return false }
        if cfg.proxyProtocol == .workerRelay, let wHost = cfg.resolvedWorkerURL?.host?.lowercased(), host == wHost {
            return false
        }
        if cfg.proxyProtocol != .workerRelay, host == cfg.cleanedProxyHost {
            return false
        }
        if cfg.proxyScope == .allSources {
            return true
        }
        for domain in effectiveBlockedDomains(for: cfg) {
            if host == domain || host.hasSuffix(".\(domain)") {
                return true
            }
        }
        return false
    }

    func excludedDomains(for cfg: MeineNetworkRoutingConfig? = nil) -> [String] {
        let activeCfg = cfg ?? config
        var excluded: [String] = ["localhost", "local", "park.meine.local"]
        let host = activeCfg.cleanedProxyHost
        if !host.isEmpty, !excluded.contains(host) {
            excluded.append(host)
        }
        if let dohHost = activeCfg.resolvedDoHURL?.host?.lowercased(), !excluded.contains(dohHost) {
            excluded.append(dohHost)
        }
        return excluded
    }

    @available(iOS 17.0, *)
    func activeProxyConfigurations(for overrideCfg: MeineNetworkRoutingConfig? = nil, password overridePassword: String? = nil) -> [ProxyConfiguration] {
        let (cfg, pw) = lock.withLock { (overrideCfg ?? _config, overridePassword ?? _proxyPassword) }
        guard cfg.proxyEnabled, cfg.proxyProtocol != .workerRelay, cfg.isProxyConfigurationValid else {
            return []
        }
        let host = cfg.cleanedProxyHost
        guard let port = NWEndpoint.Port(rawValue: UInt16(cfg.proxyPort)) else {
            return []
        }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(host), port: port)
        var proxy: ProxyConfiguration
        switch cfg.proxyProtocol {
        case .socks5:
            proxy = ProxyConfiguration(socksv5Proxy: endpoint)
        case .http:
            proxy = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        case .https:
            proxy = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
        case .workerRelay:
            return []
        }
        let user = cfg.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty {
            proxy.applyCredential(username: user, password: pw)
        }
        proxy.allowFailover = cfg.allowFailover
        if cfg.proxyScope == .blockedOnly {
            let domains = effectiveBlockedDomains(for: cfg).filter { !$0.isEmpty && $0.contains(".") }
            guard !domains.isEmpty else { return [] }
            proxy.matchDomains = domains
        } else {
            proxy.excludedDomains = excludedDomains(for: cfg)
        }
        return [proxy]
    }

    func shouldRouteHostThroughProxy(_ rawHost: String?) -> Bool {
        shouldRouteThroughProxy(host: rawHost, config: nil)
    }

    /// Dynamically marks a host (such as a media/HLS CDN discovered from a blocked site or a host hitting TCP RST / SNI drop)
    /// so subsequent requests in `.blockedOnly` scope automatically route through the active ISP bypass (Proxy / Worker Relay).
    func registerRuntimeBlockedHost(_ rawHost: String) {
        let host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !host.isEmpty, !Self.isLoopbackOrPrivateHost(host), !Self.builtInDoHHosts.contains(host) else {
            return
        }
        let inserted: Bool = lock.withLock {
            if _dynamicBlockedDomains.contains(host) { return false }
            if _dynamicBlockedDomains.count > 256 {
                _dynamicBlockedDomains.removeFirst()
            }
            _dynamicBlockedDomains.insert(host)
            return true
        }
        if inserted {
            let handlers = lock.withLock { _rebuildHandlers }
            for h in handlers { h() }
        }
    }

    /// Detects characteristic ISP IP-block / TLS SNI-drop / TCP RST errors and auto-registers the host for proxy/relay escalation.
    /// Returns `true` if a bypass (Proxy or Worker Relay) is configured and a retry is worthwhile.
    @discardableResult
    func recordSuspectedISPBlockError(_ error: Error, for url: URL?) -> Bool {
        guard let host = url?.host?.lowercased(), !host.isEmpty, !Self.isLoopbackOrPrivateHost(host) else {
            return false
        }
        let nsErr = error as NSError
        let ispBlockCodes: Set<Int> = [
            NSURLErrorTimedOut,                  // -1001 (IP blackhole / silent drop)
            NSURLErrorCannotFindHost,            // -1003 (DNS sinkhole)
            NSURLErrorCannotConnectToHost,       // -1004 (IP refused)
            NSURLErrorNetworkConnectionLost,     // -1005 (TCP RST on SNI)
            NSURLErrorSecureConnectionFailed,    // -1200 (TLS handshake reset / SNI block)
            NSURLErrorServerCertificateUntrusted,// -1202 (ISP captive/block-page cert)
            NSURLErrorCannotLoadFromNetwork      // -2000
        ]
        guard nsErr.domain == NSURLErrorDomain, ispBlockCodes.contains(nsErr.code) else {
            return false
        }
        registerRuntimeBlockedHost(host)
        let cfg = config
        return cfg.proxyEnabled && cfg.isProxyConfigurationValid
    }

    /// Returns `true` when `AVURLAsset` / `VLCMediaPlayer` MUST route through an in-process loopback proxy
    /// (`LocalHLSProxyServer` / `LocalMediaHeaderProxy`) because out-of-process `mediaserverd` and `libvlc`
    /// bypass in-app DoH, SOCKS5/HTTP(S) proxy configurations, and Cloudflare Worker Relay.
    func requiresInProcessMediaProxy(for url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty, !Self.isLoopbackOrPrivateHost(host) else {
            return false
        }
        let cfg = config
        if cfg.proxyEnabled && cfg.isProxyConfigurationValid && shouldRouteThroughProxy(host: host, config: cfg) {
            return true
        }
        if cfg.dnsEnabled && isKnownBlockedHost(host) {
            return true
        }
        return false
    }

    /// Builds `VLCMedia` proxy options when an HTTP/HTTPS proxy is enabled so VLCKit playback also routes through ISP bypass.
    func vlcProxyOptions(for url: URL?) -> [String] {
        let (cfg, pw) = lock.withLock { (_config, _proxyPassword) }
        guard cfg.proxyEnabled, cfg.isProxyConfigurationValid else { return [] }
        if let host = url?.host, !shouldRouteThroughProxy(host: host, config: cfg) {
            return []
        }
        let host = cfg.cleanedProxyHost
        let port = cfg.proxyPort
        let user = cfg.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        switch cfg.proxyProtocol {
        case .http, .https:
            let scheme = cfg.proxyProtocol == .https ? "https" : "http"
            let auth: String
            if !user.isEmpty {
                let uEnc = user.addingPercentEncoding(withAllowedCharacters: .urlUserAllowed) ?? user
                let pEnc = pw.addingPercentEncoding(withAllowedCharacters: .urlPasswordAllowed) ?? pw
                auth = "\(uEnc):\(pEnc)@"
            } else {
                auth = ""
            }
            return [":http-proxy=\(scheme)://\(auth)\(host):\(port)"]
        case .socks5:
            var opts = [":socks=\(host):\(port)"]
            if !user.isEmpty {
                opts.append(":socks-user=\(user)")
                opts.append(":socks-pwd=\(pw)")
            }
            return opts
        case .workerRelay:
            return []
        }
    }

    private func legacyConnectionProxyDictionary(for overrideCfg: MeineNetworkRoutingConfig? = nil) -> [AnyHashable: Any]? {
        let (cfg, pw) = lock.withLock { (overrideCfg ?? _config, _proxyPassword) }
        guard cfg.proxyEnabled, cfg.proxyProtocol != .workerRelay, cfg.isProxyConfigurationValid else {
            return nil
        }
        let host = cfg.cleanedProxyHost
        let port = cfg.proxyPort
        let user = cfg.proxyUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        var dict: [AnyHashable: Any] = [
            "ExceptionsList": excludedDomains(for: cfg)
        ]
        switch cfg.proxyProtocol {
        case .socks5:
            dict["SOCKSEnable"] = 1
            dict["SOCKSProxy"] = host
            dict["SOCKSPort"] = port
            if !user.isEmpty {
                dict["SOCKSUser"] = user
                dict["SOCKSPassword"] = pw
            }
            return dict
        case .http, .https:
            dict["HTTPEnable"] = 1
            dict["HTTPProxy"] = host
            dict["HTTPPort"] = port
            dict["HTTPSEnable"] = 1
            dict["HTTPSProxy"] = host
            dict["HTTPSPort"] = port
            if !user.isEmpty {
                dict["HTTPUser"] = user
                dict["HTTPPassword"] = pw
                dict["HTTPSUser"] = user
                dict["HTTPSPassword"] = pw
            }
            return dict
        case .workerRelay:
            return nil
        }
    }

    func applyProxy(to sessionConfig: URLSessionConfiguration) {
        if #available(iOS 17.0, *) {
            sessionConfig.proxyConfigurations = activeProxyConfigurations()
        } else {
            sessionConfig.connectionProxyDictionary = legacyConnectionProxyDictionary()
        }
    }

    /// Rewrites `request.url` to go through the user's configured Cloudflare Worker relay when active
    /// and matching the configured scope. Returns `true` if rewritten (caller should preserve original URL
    /// for `finalURL` / cookie jar / dead-host tracking).
    @discardableResult
    func applyWorkerRelayIfNeeded(to request: inout URLRequest) -> Bool {
        let (cfg, token) = lock.withLock { (_config, _workerToken) }
        guard cfg.proxyEnabled,
              cfg.proxyProtocol == .workerRelay,
              let workerBase = cfg.resolvedWorkerURL,
              let originalURL = request.url,
              let scheme = originalURL.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              shouldRouteThroughProxy(host: originalURL.host, config: cfg),
              var comps = URLComponents(url: workerBase, resolvingAgainstBaseURL: false) else {
            return false
        }
        var items = comps.queryItems ?? []
        items.removeAll { $0.name == "url" }
        items.append(URLQueryItem(name: "url", value: originalURL.absoluteString))
        comps.queryItems = items
        if let encodedQuery = comps.percentEncodedQuery {
            comps.percentEncodedQuery = encodedQuery
                .split(separator: "&", omittingEmptySubsequences: false)
                .map { part in
                    part.hasPrefix("url=") ? part.replacingOccurrences(of: "+", with: "%2B") : String(part)
                }
                .joined(separator: "&")
        }
        guard let relayedURL = comps.url else { return false }
        request.url = relayedURL
        request.setValue(originalURL.absoluteString, forHTTPHeaderField: "X-Meine-Target-URL")
        if let ref = request.value(forHTTPHeaderField: "Referer"), !ref.isEmpty {
            request.setValue(ref, forHTTPHeaderField: "X-Meine-Target-Referer")
        }
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedToken.isEmpty {
            request.setValue(trimmedToken, forHTTPHeaderField: "X-Meine-Relay-Token")
        }
        return true
    }

    func apply(clearDeadHosts: Bool = true) {
        let (cfg, handlers, previouslyAppliedDNS) = lock.withLock { (_config, _rebuildHandlers, _didApplyEncryptedDNS) }

        // 1) Process-wide encrypted DNS (DoH) via Apple's Network.framework (no entitlement required).
        if cfg.dnsEnabled, let dohURL = cfg.resolvedDoHURL {
            let httpsPort = NWEndpoint.Port(rawValue: 443)!
            let addresses = cfg.resolvedBootstrapIPs.map {
                NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: httpsPort)
            }
            // Only enforce strict `requireEncryptedNameResolution(true)` when explicit bootstrap IPs exist;
            // custom DoH URLs without bootstrap IPs need system bootstrap to resolve the DoH host itself.
            NWParameters.PrivacyContext.default.requireEncryptedNameResolution(
                !addresses.isEmpty,
                fallbackResolver: .https(dohURL, serverAddresses: addresses)
            )
            lock.withLock { _didApplyEncryptedDNS = true }
        } else if previouslyAppliedDNS {
            NWParameters.PrivacyContext.default.requireEncryptedNameResolution(false, fallbackResolver: nil)
            lock.withLock { _didApplyEncryptedDNS = false }
        }

        // 2) Clear dead-host cache & lyrics caches so previously blocked hosts retry cleanly.
        if clearDeadHosts {
            SharedDeadHostCache.shared.clearAll()
            MeineLyricsDoHTransport.shared.clearBlockedHostCache()
            MeineNativeMusicEngine.LyricsEndpointCircuitBreaker.shared.resetAll()
            Task { await LRCLIBCache.shared.clearAll() }
        }

        // 3) Rebuild MeineNetwork + registered engine URLSessions with updated ProxyConfiguration.
        MeineNetwork.rebuildSessionsForRoutingChange()
        for handler in handlers {
            handler()
        }

        // 4) Sync WKWebsiteDataStore.default().proxyConfigurations (iOS 17+) and notify SwiftUI.
        if #available(iOS 17.0, *) {
            let proxyConfigs = activeProxyConfigurations(for: cfg)
            Task { @MainActor in
                WKWebsiteDataStore.default().proxyConfigurations = proxyConfigs
                if clearDeadHosts {
                    ParkJSRuntimeHost.shared.clearTransientResponseCache()
                }
                NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
            }
        } else {
            Task { @MainActor in
                if clearDeadHosts {
                    ParkJSRuntimeHost.shared.clearTransientResponseCache()
                }
                NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
            }
        }
    }

    private func postChanged() {
        Task { @MainActor in
            NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
        }
    }

    static func isSystemVPNActive() -> Bool {
        guard let dict = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any],
              let scoped = dict["__SCOPED__"] as? [String: Any] else {
            return false
        }
        let prefixes = ["tap", "tun", "ppp", "ipsec", "utun"]
        for key in scoped.keys {
            let lower = key.lowercased()
            if prefixes.contains(where: { lower.hasPrefix($0) }) {
                return true
            }
        }
        return false
    }

    func statusSummary(vpnActive: Bool = MeineNetworkRoutingManager.isSystemVPNActive()) -> String {
        let cfg = config
        var parts: [String] = []
        if cfg.dnsEnabled && cfg.resolvedDoHURL != nil {
            parts.append("DNS")
        }
        if cfg.proxyEnabled && cfg.isProxyConfigurationValid {
            parts.append(cfg.proxyProtocol.shortLabel)
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if vpnActive {
            return "VPN máy"
        }
        if cfg.proxyEnabled {
            return "Thiếu cấu hình"
        }
        return "Tắt"
    }

    static func buildDoHMobileConfig(
        provider: MeineDNSProvider,
        customURL: String,
        customIPs: String
    ) -> Data? {
        var cfg = MeineNetworkRoutingConfig()
        cfg.dnsProvider = provider
        cfg.customDoHURL = customURL
        cfg.customBootstrapIPs = customIPs
        guard let dohURL = cfg.resolvedDoHURL else { return nil }
        let ips = cfg.resolvedBootstrapIPs

        var dnsSettings: [String: Any] = [
            "DNSProtocol": "HTTPS",
            "ServerURL": dohURL.absoluteString
        ]
        if !ips.isEmpty {
            dnsSettings["ServerAddresses"] = ips
        }

        let innerPayload: [String: Any] = [
            "PayloadType": "com.apple.dnsSettings.managed",
            "PayloadVersion": 1,
            "PayloadIdentifier": "app.meine.ios.dns.\(provider.rawValue)",
            "PayloadUUID": "7A3C1E90-4F2B-4D88-9C11-102938475601",
            "PayloadDisplayName": "Meine DNS (\(provider.shortLabel))",
            "PayloadDescription": "DNS-over-HTTPS cho iOS",
            "DNSSettings": dnsSettings
        ]

        let root: [String: Any] = [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": "app.meine.ios.dns.profile.\(provider.rawValue)",
            "PayloadUUID": "7A3C1E90-4F2B-4D88-9C11-102938475602",
            "PayloadDisplayName": "Meine · \(provider.title)",
            "PayloadDescription": "Bật DNS mã hoá (\(provider.title)) trong Cài đặt → VPN & Quản lý thiết bị → DNS.",
            "PayloadOrganization": "Meine",
            "PayloadContent": [innerPayload]
        ]

        return try? PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)
    }

    func runSelfTest() async -> MeineNetworkTestResult {
        let cfg = config
        let start = CFAbsoluteTimeGetCurrent()

        if cfg.proxyEnabled && !cfg.isProxyConfigurationValid {
            return MeineNetworkTestResult(
                ok: false,
                headline: "Cấu hình Proxy chưa đủ",
                detail: cfg.proxyValidationMessage ?? "Kiểm tra lại địa chỉ Proxy/Worker."
            )
        }

        let sessionCfg = URLSessionConfiguration.ephemeral
        sessionCfg.timeoutIntervalForRequest = 8
        sessionCfg.timeoutIntervalForResource = 10
        sessionCfg.waitsForConnectivity = false
        sessionCfg.urlCache = nil
        sessionCfg.httpCookieStorage = nil

        if cfg.proxyEnabled && cfg.proxyProtocol != .workerRelay {
            var testCfg = cfg
            testCfg.proxyScope = .allSources
            testCfg.allowFailover = false
            if #available(iOS 17.0, *) {
                sessionCfg.proxyConfigurations = activeProxyConfigurations(for: testCfg)
            } else {
                sessionCfg.connectionProxyDictionary = legacyConnectionProxyDictionary(for: testCfg)
            }
        }

        let session = URLSession(configuration: sessionCfg)
        defer { session.finishTasksAndInvalidate() }

        let probeURL: URL
        var req: URLRequest
        if cfg.proxyEnabled && cfg.proxyProtocol == .workerRelay, let workerBase = cfg.resolvedWorkerURL {
            var comps = URLComponents(url: workerBase, resolvingAgainstBaseURL: false)
            comps?.queryItems = [URLQueryItem(name: "url", value: "https://1.1.1.1/cdn-cgi/trace")]
            probeURL = comps?.url ?? workerBase
            req = URLRequest(url: probeURL)
            req.setValue("https://1.1.1.1/cdn-cgi/trace", forHTTPHeaderField: "X-Meine-Target-URL")
            let tok = workerToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tok.isEmpty {
                req.setValue(tok, forHTTPHeaderField: "X-Meine-Relay-Token")
            }
        } else if cfg.proxyEnabled {
            probeURL = URL(string: "https://1.1.1.1/cdn-cgi/trace")!
            req = URLRequest(url: probeURL)
        } else {
            let dohStr = cfg.resolvedDoHURL?.absoluteString ?? MeineDNSProvider.cloudflare.defaultDoHURL
            probeURL = URL(string: "\(dohStr)?name=123av.com&type=A") ?? URL(string: "https://cloudflare-dns.com/dns-query?name=123av.com&type=A")!
            req = URLRequest(url: probeURL)
            req.setValue("application/dns-json", forHTTPHeaderField: "Accept")
        }

        do {
            let (data, resp) = try await session.data(for: req)
            let ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded()))
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(status) else {
                return MeineNetworkTestResult(
                    ok: false,
                    headline: "HTTP \(status) · \(ms) ms",
                    detail: "Máy chủ phản hồi lỗi."
                )
            }
            if cfg.proxyEnabled {
                let text = String(data: data, encoding: .utf8) ?? ""
                let loc = Self.extractTraceField("loc", from: text)
                let ip = Self.extractTraceField("ip", from: text)
                let locSuffix = [loc, ip].compactMap { $0 }.joined(separator: " · ")
                return MeineNetworkTestResult(
                    ok: true,
                    headline: "\(cfg.proxyProtocol.title) OK · \(ms) ms",
                    detail: locSuffix.isEmpty ? "Kết nối thành công." : "Đầu ra: \(locSuffix)"
                )
            }
            let label = cfg.dnsEnabled ? "DNS \(cfg.dnsProvider.shortLabel)" : "DNS mặc định"
            return MeineNetworkTestResult(
                ok: true,
                headline: "\(label) OK · \(ms) ms",
                detail: "Phân giải tên miền phản hồi bình thường."
            )
        } catch {
            let ms = max(1, Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded()))
            let code = (error as NSError).code
            let detail: String
            if cfg.proxyEnabled && cfg.proxyProtocol != .workerRelay && code == NSURLErrorBadURL {
                detail = "Không kết nối được máy chủ \(cfg.proxyProtocol.title) (kiểm tra lại host, cổng hoặc mật khẩu)."
            } else {
                detail = error.localizedDescription
            }
            return MeineNetworkTestResult(
                ok: false,
                headline: "Kết nối thất bại · \(ms) ms",
                detail: detail
            )
        }
    }

    private static func extractTraceField(_ key: String, from body: String) -> String? {
        for line in body.split(whereSeparator: \.isNewline) {
            let prefix = "\(key)="
            if line.hasPrefix(prefix) {
                let val = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                return val.isEmpty ? nil : val
            }
        }
        return nil
    }

    static let sampleCloudflareWorkerScript: String = """
    export default {
      async fetch(request, env) {
        if (env.RELAY_TOKEN && request.headers.get("X-Meine-Relay-Token") !== env.RELAY_TOKEN) {
          return new Response("Unauthorized", { status: 401 });
        }
        const inUrl = new URL(request.url);
        const target = request.headers.get("X-Meine-Target-URL") || inUrl.searchParams.get("url");
        if (!target) return new Response("Missing url", { status: 400 });
        let dst;
        try { dst = new URL(target); } catch { return new Response("Invalid url", { status: 400 }); }
        if (dst.protocol !== "https:" && dst.protocol !== "http:") {
          return new Response("Blocked protocol", { status: 403 });
        }
        const headers = new Headers();
        for (const k of ["user-agent", "accept", "accept-language", "range", "cookie", "content-type", "authorization", "origin", "x-requested-with", "x-version", "x-signature", "x-csrf-token", "x-api-key"]) {
          const v = request.headers.get(k);
          if (v) headers.set(k, v);
        }
        const ref = request.headers.get("X-Meine-Target-Referer") || request.headers.get("referer");
        if (ref) headers.set("referer", ref);
        const redirectMode = (request.headers.get("X-Meine-Redirect") || "").toLowerCase() === "manual" ? "manual" : "follow";
        const upstream = await fetch(dst.toString(), {
          method: request.method,
          headers,
          body: (request.method === "GET" || request.method === "HEAD") ? undefined : request.body,
          redirect: redirectMode
        });
        const outHeaders = new Headers(upstream.headers);
        outHeaders.delete("content-security-policy");
        return new Response(upstream.body, { status: upstream.status, headers: outHeaders });
      }
    };
    """
}

// MARK: - Settings -> Mạng (DNS & VPN)

struct NetworkRoutingSettingsView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.openURL) private var openURL

    @State private var config: MeineNetworkRoutingConfig = MeineNetworkRoutingManager.shared.config
    @State private var proxyPassword: String = MeineNetworkRoutingManager.shared.proxyPassword
    @State private var workerToken: String = MeineNetworkRoutingManager.shared.workerToken
    @State private var portText: String = String(MeineNetworkRoutingManager.shared.config.proxyPort)
    @State private var systemVPNActive: Bool = MeineNetworkRoutingManager.isSystemVPNActive()
    @State private var isTesting: Bool = false
    @State private var testResult: MeineNetworkTestResult? = nil
    @State private var exportedProfileURL: URL? = nil
    @State private var showShareSheet: Bool = false
    @State private var didAppear: Bool = false

    private var blockedDomainCount: Int {
        MeineNetworkRoutingManager.shared.effectiveBlockedDomains(for: config).count
    }

    var body: some View {
        List {
            statusSection
            dnsSection
            proxySection
            systemVPNSection
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Mạng (DNS & VPN)")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShareSheet) {
            if let url = exportedProfileURL {
                ShareSheet(items: [url])
            }
        }
        .onAppear {
            if !didAppear {
                didAppear = true
                config = MeineNetworkRoutingManager.shared.config
                proxyPassword = MeineNetworkRoutingManager.shared.proxyPassword
                workerToken = MeineNetworkRoutingManager.shared.workerToken
                portText = String(config.proxyPort)
            }
            systemVPNActive = MeineNetworkRoutingManager.isSystemVPNActive()
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 12) {
                let active = (config.dnsEnabled && config.resolvedDoHURL != nil)
                    || (config.proxyEnabled && config.isProxyConfigurationValid)
                    || systemVPNActive
                MeineIconBadge(
                    systemName: "network.badge.shield.half.filled",
                    tint: active ? app.theme.successColor : app.theme.filledAccentColor,
                    size: 38
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(MeineNetworkRoutingManager.shared.statusSummary(vpnActive: systemVPNActive))
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)

            Button {
                guard !isTesting else { return }
                HapticTap.light()
                persistChanges(applyImmediately: true)
                isTesting = true
                testResult = nil
                Task {
                    let res = await MeineNetworkRoutingManager.shared.runSelfTest()
                    await MainActor.run {
                        testResult = res
                        systemVPNActive = MeineNetworkRoutingManager.isSystemVPNActive()
                        isTesting = false
                    }
                }
            } label: {
                HStack {
                    Label(isTesting ? "Đang kiểm tra…" : "Kiểm tra kết nối", systemImage: "waveform.path.ecg")
                    Spacer()
                    if isTesting {
                        ProgressView().controlSize(.small)
                    }
                }
            }

            if let res = testResult {
                HStack(spacing: 10) {
                    Image(systemName: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(res.ok ? app.theme.successColor : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(res.headline)
                            .font(.subheadline.weight(.medium))
                        Text(res.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .meineGlassListRow()
    }

    private var statusSubtitle: String {
        if config.proxyEnabled && config.isProxyConfigurationValid {
            return config.proxyScope == .blockedOnly
                ? "Chỉ nguồn bị chặn đi qua \(config.proxyProtocol.shortLabel), mạng khác giữ nguyên"
                : "Toàn bộ nguồn trong app đi qua \(config.proxyProtocol.shortLabel)"
        }
        if config.dnsEnabled && config.resolvedDoHURL != nil {
            return "Đang dùng \(config.dnsProvider.title) cho Meine"
        }
        if systemVPNActive {
            return "Đang dùng VPN của iPhone"
        }
        return "Đang dùng mạng mặc định"
    }

    private var dnsSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { config.dnsEnabled },
                set: { newVal in
                    config.dnsEnabled = newVal
                    persistChanges(applyImmediately: true)
                    app.showHUD(newVal ? "Đã bật DNS mã hoá" : "Đã tắt DNS mã hoá")
                }
            )) {
                Label("Bật DNS mã hoá (DoH)", systemImage: "globe.badge.chevron.backward")
            }
            .tint(app.theme.filledAccentColor)

            Picker("Máy chủ DNS", selection: Binding(
                get: { config.dnsProvider },
                set: { newVal in
                    config.dnsProvider = newVal
                    persistChanges(applyImmediately: config.dnsEnabled)
                }
            )) {
                ForEach(MeineDNSProvider.allCases) { provider in
                    Text(provider.title).tag(provider)
                }
            }

            if config.dnsProvider == .custom {
                TextField("https://dns.nextdns.io/...", text: $config.customDoHURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .compatOnChange(of: config.customDoHURL) { _, _ in
                        persistChanges(applyImmediately: config.dnsEnabled && config.resolvedDoHURL != nil)
                    }

                TextField("IP dự phòng (tuỳ chọn, cách bởi dấu phẩy)", text: $config.customBootstrapIPs)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .compatOnChange(of: config.customBootstrapIPs) { _, _ in
                        persistChanges(applyImmediately: config.dnsEnabled && config.resolvedDoHURL != nil)
                    }

                if config.dnsEnabled && config.resolvedDoHURL == nil {
                    Text("URL DoH phải bắt đầu bằng https://")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Button {
                HapticTap.light()
                guard let data = MeineNetworkRoutingManager.buildDoHMobileConfig(
                    provider: config.dnsProvider,
                    customURL: config.customDoHURL,
                    customIPs: config.customBootstrapIPs
                ) else {
                    app.showHUD("URL DoH chưa hợp lệ")
                    return
                }
                let fileURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Meine-DNS-\(config.dnsProvider.rawValue).mobileconfig")
                try? data.write(to: fileURL, options: .atomic)
                exportedProfileURL = fileURL
                showShareSheet = true
            } label: {
                Label("Xuất hồ sơ DNS cho cả máy (.mobileconfig)", systemImage: "square.and.arrow.up")
            }
        } header: {
            Text("DNS mã hoá")
        } footer: {
            Text("Áp dụng trong Meine. Xuất .mobileconfig để bật toàn máy.")
        }
        .meineGlassListRow()
    }

    private var proxySection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { config.proxyEnabled },
                set: { newVal in
                    config.proxyEnabled = newVal
                    persistChanges(applyImmediately: true)
                    if !newVal {
                        app.showHUD("Đã tắt Proxy / Relay")
                    } else if config.isProxyConfigurationValid {
                        app.showHUD("Đã bật \(config.proxyProtocol.title)")
                    }
                }
            )) {
                Label("Bật Proxy / Relay", systemImage: "arrow.triangle.branch")
            }
            .tint(app.theme.filledAccentColor)

            Picker("Giao thức", selection: Binding(
                get: { config.proxyProtocol },
                set: { newVal in
                    let oldDefault = config.proxyProtocol.defaultPort
                    config.proxyProtocol = newVal
                    if config.proxyPort == oldDefault || config.proxyPort <= 0 {
                        config.proxyPort = newVal.defaultPort
                        portText = String(newVal.defaultPort)
                    }
                    persistChanges(applyImmediately: config.proxyEnabled)
                }
            )) {
                ForEach(MeineProxyProtocol.allCases) { proto in
                    Text(proto.title).tag(proto)
                }
            }

            Button {
                HapticTap.light()
                guard let pasted = UIPasteboard.general.string,
                      let parsed = MeineNetworkRoutingConfig.parseProxyInput(pasted) else {
                    app.showHUD("Bộ nhớ tạm không có địa chỉ Proxy/Worker hợp lệ")
                    return
                }
                config.proxyProtocol = parsed.proto
                if parsed.proto == .workerRelay, let w = parsed.workerURL {
                    config.workerURL = w
                } else {
                    config.proxyHost = parsed.host
                    config.proxyPort = parsed.port
                    portText = String(parsed.port)
                    config.proxyUsername = parsed.username ?? ""
                    proxyPassword = parsed.password ?? ""
                }
                persistChanges(applyImmediately: config.proxyEnabled)
                app.showHUD("Đã dán cấu hình \(parsed.proto.title)")
            } label: {
                Label("Dán nhanh từ bộ nhớ tạm", systemImage: "doc.on.clipboard")
            }

            if config.proxyProtocol == .workerRelay {
                TextField("https://ten-worker.workers.dev", text: $config.workerURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .compatOnChange(of: config.workerURL) { _, _ in
                        persistChanges(applyImmediately: config.proxyEnabled && config.isProxyConfigurationValid)
                    }

                SecureField("Mã bảo vệ Token (tuỳ chọn)", text: $workerToken)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .compatOnChange(of: workerToken) { _, _ in
                        persistChanges(applyImmediately: config.proxyEnabled)
                    }

                Button {
                    HapticTap.light()
                    UIPasteboard.general.string = MeineNetworkRoutingManager.sampleCloudflareWorkerScript
                    app.showHUD("Đã sao chép mã Worker mẫu")
                } label: {
                    Label("Sao chép mã Worker mẫu", systemImage: "doc.on.doc")
                }
            } else {
                TextField("Máy chủ (host hoặc IP)", text: $config.proxyHost)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .compatOnChange(of: config.proxyHost) { _, _ in
                        persistChanges(applyImmediately: false)
                    }
                    .onSubmit {
                        persistChanges(applyImmediately: config.proxyEnabled)
                    }

                HStack {
                    Text("Cổng")
                    Spacer()
                    TextField("1080", text: $portText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                        .compatOnChange(of: portText) { _, val in
                            let digits = val.filter(\.isNumber)
                            if digits != val { portText = digits }
                            if let p = Int(digits) {
                                config.proxyPort = p
                                persistChanges(applyImmediately: false)
                            }
                        }
                }

                TextField("Tài khoản (tuỳ chọn)", text: $config.proxyUsername)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .compatOnChange(of: config.proxyUsername) { _, _ in
                        persistChanges(applyImmediately: false)
                    }

                SecureField("Mật khẩu (tuỳ chọn)", text: $proxyPassword)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .compatOnChange(of: proxyPassword) { _, _ in
                        persistChanges(applyImmediately: false)
                    }

                Toggle("Chuyển mạng gốc nếu Proxy lỗi", isOn: Binding(
                    get: { config.allowFailover },
                    set: { newVal in
                        config.allowFailover = newVal
                        persistChanges(applyImmediately: config.proxyEnabled)
                    }
                ))
                .tint(app.theme.filledAccentColor)
            }

            Picker("Phạm vi áp dụng", selection: Binding(
                get: { config.proxyScope },
                set: { newVal in
                    config.proxyScope = newVal
                    persistChanges(applyImmediately: config.proxyEnabled)
                }
            )) {
                ForEach(MeineProxyScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }

            if config.proxyScope == .blockedOnly {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tên miền bổ sung (sẵn có \(blockedDomainCount) tên miền)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    CompatMultilineTextField("example.com, domain2.net", text: $config.customProxiedDomains)
                        .compatLineLimit(2...4)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.footnote.monospaced())
                        .compatOnChange(of: config.customProxiedDomains) { _, _ in
                            persistChanges(applyImmediately: false)
                        }
                }
                .padding(.vertical, 2)
            }

            if let warn = config.proxyValidationMessage {
                Label(warn, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Button {
                HapticTap.medium()
                persistChanges(applyImmediately: true)
                app.showHUD("Đã áp dụng cấu hình mạng")
            } label: {
                Label("Áp dụng ngay", systemImage: "checkmark.circle")
            }
        } header: {
            Text("Proxy / Relay trong app")
        } footer: {
            Text("Hỗ trợ dán socks5://, http://, https:// hoặc Worker URL. Lưu an toàn trong Keychain.")
        }
        .meineGlassListRow()
    }

    private var systemVPNSection: some View {
        Section {
            HStack {
                Label("Trạng thái VPN máy", systemImage: "lock.shield")
                Spacer()
                Text(systemVPNActive ? "Đang bật" : "Đang tắt")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(systemVPNActive ? app.theme.successColor : .secondary)
            }

            Button {
                HapticTap.light()
                if let warpURL = URL(string: "cloudflare-warp://"),
                   let storeURL = URL(string: "https://apps.apple.com/app/id1423538627") {
                    UIApplication.shared.open(warpURL, options: [:]) { opened in
                        if !opened {
                            UIApplication.shared.open(storeURL)
                        }
                    }
                }
            } label: {
                Label("Mở 1.1.1.1 (WARP)", systemImage: "bolt.shield")
            }

            Button {
                HapticTap.light()
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                Label("Mở Cài đặt iOS", systemImage: "gearshape")
            }

            Button(role: .destructive) {
                HapticTap.medium()
                MeineNetworkRoutingManager.shared.resetToDefaults()
                config = MeineNetworkRoutingManager.shared.config
                proxyPassword = ""
                workerToken = ""
                portText = String(config.proxyPort)
                testResult = nil
                app.showHUD("Đã đặt lại cấu hình mạng")
            } label: {
                Label("Đặt lại mặc định", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("VPN hệ thống")
        } footer: {
            Text("Dùng Proxy/Worker ở trên hoặc bật 1.1.1.1 (WARP) khi trang bị chặn SNI.")
        }
        .meineGlassListRow()
    }

    private func persistChanges(applyImmediately: Bool) {
        if let p = Int(portText) {
            config.proxyPort = p
        }
        MeineNetworkRoutingManager.shared.update(
            config: config,
            proxyPassword: proxyPassword,
            workerToken: workerToken,
            applyImmediately: applyImmediately
        )
    }
}

// MARK: - Isolated Multi-Resolver DoH HTTPS Fallback for Lyrics APIs (Works Under Both DNS ON & DNS OFF)

final class MeineLyricsDoHTransport: @unchecked Sendable {
    static let shared = MeineLyricsDoHTransport()

    enum ResolverRoute: String, Sendable {
        case googleDoH
        case cloudflareDoH
        case directSystem
    }

    private let lock = NSLock()
    private var blockedHostExpiry: [String: Date] = [:]
    private let blockedTTL: TimeInterval = 420
    private let queue = DispatchQueue(label: "app.meine.lyrics.doh", qos: .userInitiated, attributes: .concurrent)

    private let googleDoHContext: NWParameters.PrivacyContext
    private let cloudflareDoHContext: NWParameters.PrivacyContext
    private let directSystemContext: NWParameters.PrivacyContext

    private init() {
        let httpsPort = NWEndpoint.Port(rawValue: 443)!

        let googleCtx = NWParameters.PrivacyContext(description: "app.meine.lyrics.doh.google")
        if let gURL = URL(string: "https://dns.google/dns-query") {
            let gAddrs = ["8.8.8.8", "8.8.4.4"].map {
                NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: httpsPort)
            }
            googleCtx.requireEncryptedNameResolution(true, fallbackResolver: .https(gURL, serverAddresses: gAddrs))
        }
        self.googleDoHContext = googleCtx

        let cfCtx = NWParameters.PrivacyContext(description: "app.meine.lyrics.doh.cloudflare")
        if let cfURL = URL(string: "https://cloudflare-dns.com/dns-query") {
            let cfAddrs = ["1.1.1.1", "1.0.0.1"].map {
                NWEndpoint.hostPort(host: NWEndpoint.Host($0), port: httpsPort)
            }
            cfCtx.requireEncryptedNameResolution(true, fallbackResolver: .https(cfURL, serverAddresses: cfAddrs))
        }
        self.cloudflareDoHContext = cfCtx

        let directCtx = NWParameters.PrivacyContext(description: "app.meine.lyrics.direct")
        directCtx.requireEncryptedNameResolution(false, fallbackResolver: nil)
        self.directSystemContext = directCtx
    }

    /// Selects fallback resolver order so lyrics always escape both ISP DNS blocks (when global DNS is OFF)
    /// and filtered/stalled DoH resolvers (e.g. Cloudflare/AdGuard/Quad9/Custom when global DNS is ON).
    static func preferredFallbackRoutes(
        globalDNSEnabled: Bool,
        globalProvider: MeineDNSProvider
    ) -> [ResolverRoute] {
        if globalDNSEnabled {
            switch globalProvider {
            case .google:
                return [.cloudflareDoH, .directSystem]
            case .cloudflare:
                return [.googleDoH, .directSystem]
            case .adguard, .quad9, .custom:
                return [.googleDoH, .cloudflareDoH, .directSystem]
            }
        }
        // Global DNS OFF: try ECS-aware Google DoH first (optimal VN/Asia CDN routing), then Cloudflare DoH.
        return [.googleDoH, .cloudflareDoH]
    }

    private func privacyContext(for route: ResolverRoute) -> NWParameters.PrivacyContext {
        switch route {
        case .googleDoH: return googleDoHContext
        case .cloudflareDoH: return cloudflareDoHContext
        case .directSystem: return directSystemContext
        }
    }

    func isKnownBlockedHost(_ host: String, now: Date = Date()) -> Bool {
        let key = host.lowercased()
        return lock.withLock {
            guard let exp = blockedHostExpiry[key] else { return false }
            if now >= exp {
                blockedHostExpiry.removeValue(forKey: key)
                return false
            }
            return true
        }
    }

    func markBlockedHost(_ host: String, now: Date = Date()) {
        let key = host.lowercased()
        guard !key.isEmpty else { return }
        lock.withLock {
            blockedHostExpiry[key] = now.addingTimeInterval(blockedTTL)
        }
    }

    func clearBlockedHostCache() {
        lock.withLock {
            blockedHostExpiry.removeAll()
        }
    }

    static func shouldFallbackToDoH(for error: Error) -> Bool {
        if error is CancellationError { return false }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorCannotFindHost,
                 NSURLErrorDNSLookupFailed,
                 NSURLErrorCannotConnectToHost,
                 NSURLErrorTimedOut,
                 NSURLErrorNetworkConnectionLost,
                 NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorCannotLoadFromNetwork,
                 NSURLErrorNotConnectedToInternet:
                return true
            default:
                return false
            }
        }
        return false
    }

    func fetch(request: URLRequest, redirectsRemaining: Int = 2) async throws -> (Data, URLResponse) {
        let cfg = MeineNetworkRoutingManager.shared.config
        let routes = Self.preferredFallbackRoutes(
            globalDNSEnabled: cfg.dnsEnabled,
            globalProvider: cfg.dnsProvider
        )
        var lastError: Error = URLError(.cannotConnectToHost)
        for route in routes {
            try Task.checkCancellation()
            do {
                return try await fetch(request: request, route: route, redirectsRemaining: redirectsRemaining)
            } catch {
                if error is CancellationError { throw error }
                lastError = error
            }
        }
        throw lastError
    }

    private func fetch(
        request: URLRequest,
        route: ResolverRoute,
        redirectsRemaining: Int
    ) async throws -> (Data, URLResponse) {
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else {
            throw URLError(.badURL)
        }
        let portNum = UInt16(url.port ?? 443)
        guard let nwPort = NWEndpoint.Port(rawValue: portNum) else {
            throw URLError(.badURL)
        }

        let wireData = Self.serializeHTTP11Request(request, url: url, host: host, port: url.port)
        let timeoutSec = min(max(request.timeoutInterval, 5.0), 10.0)

        let rawResponse = try await performSingleHTTPSExchange(
            host: host,
            port: nwPort,
            wireRequest: wireData,
            privacyContext: privacyContext(for: route),
            timeoutSeconds: timeoutSec
        )
        let (statusCode, headers, body) = try Self.parseHTTP11Response(rawResponse)

        // Follow up to 2 HTTPS redirects cleanly, preserving safe headers on same-domain redirects.
        if redirectsRemaining > 0,
           [301, 302, 303, 307, 308].contains(statusCode),
           let loc = headers.first(where: { $0.key.caseInsensitiveCompare("Location") == .orderedSame })?.value,
           let nextURL = URL(string: loc, relativeTo: url)?.absoluteURL,
           nextURL.scheme?.lowercased() == "https" {
            var nextReq = URLRequest(url: nextURL)
            nextReq.httpMethod = (statusCode == 303) ? "GET" : (request.httpMethod ?? "GET")
            nextReq.timeoutInterval = request.timeoutInterval
            if nextReq.httpMethod != "GET" && nextReq.httpMethod != "HEAD" {
                nextReq.httpBody = request.httpBody
            }
            for h in ["User-Agent", "Accept", "Accept-Language"] {
                if let val = request.value(forHTTPHeaderField: h) {
                    nextReq.setValue(val, forHTTPHeaderField: h)
                }
            }
            let sameDomain: Bool = {
                guard let nextHost = nextURL.host?.lowercased() else { return false }
                let origHost = host.lowercased()
                return nextHost == origHost
                    || nextHost.hasSuffix("." + origHost)
                    || origHost.hasSuffix("." + nextHost)
            }()
            if sameDomain {
                for h in ["Referer", "Origin", "Cookie", "Content-Type"] {
                    if let val = request.value(forHTTPHeaderField: h) {
                        nextReq.setValue(val, forHTTPHeaderField: h)
                    }
                }
            }
            return try await fetch(request: nextReq, route: route, redirectsRemaining: redirectsRemaining - 1)
        }

        guard let httpResp = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            throw URLError(.badServerResponse)
        }
        return (body, httpResp)
    }

    private final class ExchangeState: @unchecked Sendable {
        let lock = NSLock()
        var finished = false
        var earlyResult: Result<Data, Error>?
        var buffer = Data()
        var continuation: CheckedContinuation<Data, Error>?
        var timeoutWork: DispatchWorkItem?

        func attachContinuation(_ cont: CheckedContinuation<Data, Error>) -> Bool {
            let early: Result<Data, Error>? = lock.withLock {
                if finished {
                    return earlyResult ?? .failure(CancellationError())
                }
                continuation = cont
                return nil
            }
            if let early {
                cont.resume(with: early)
                return false
            }
            return true
        }

        func finish(with result: Result<Data, Error>, connection: NWConnection) {
            let cont: CheckedContinuation<Data, Error>? = lock.withLock {
                guard !finished else { return nil }
                finished = true
                earlyResult = result
                timeoutWork?.cancel()
                timeoutWork = nil
                let c = continuation
                continuation = nil
                return c
            }
            connection.stateUpdateHandler = nil
            connection.cancel()
            cont?.resume(with: result)
        }
    }

    /// Detects whether a buffered HTTP/1.1 response has received its full payload (`Content-Length` satisfied,
    /// chunked stream terminated with `0\r\n...\r\n`, or header-only 204/304 status) without waiting for TCP FIN.
    static func isHTTP11ResponseComplete(_ raw: Data) -> Bool {
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
        guard let splitRange = raw.range(of: sep) else { return false }
        let headerData = raw.subdata(in: raw.startIndex..<splitRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .isoLatin1) ?? String(data: headerData, encoding: .utf8) else {
            return false
        }
        let lines = headerText.components(separatedBy: "\r\n")
        if let statusLine = lines.first {
            let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            if parts.count >= 2, let code = Int(parts[1]), code == 204 || code == 304 || (100..<200).contains(code) {
                return true
            }
        }
        var contentLength: Int?
        var isChunked = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if k == "content-length", let n = Int(v), n >= 0 {
                contentLength = n
            } else if k == "transfer-encoding", v.lowercased().contains("chunked") {
                isChunked = true
            }
        }
        let bodyStart = splitRange.upperBound
        let bodyBytes = raw.endIndex - bodyStart
        if let contentLength {
            return bodyBytes >= contentLength
        }
        if isChunked {
            let crlf = Data([0x0D, 0x0A])
            var idx = bodyStart
            while idx < raw.endIndex {
                guard let lineEnd = raw.range(of: crlf, in: idx..<raw.endIndex) else { return false }
                let sizeLine = String(data: raw.subdata(in: idx..<lineEnd.lowerBound), encoding: .ascii) ?? ""
                let hexToken = sizeLine.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                guard let chunkSize = Int(hexToken, radix: 16) else { return false }
                idx = lineEnd.upperBound
                if chunkSize == 0 {
                    // Terminating CRLF (or optional trailers followed by CRLFCRLF)
                    if idx + 2 <= raw.endIndex, raw[idx..<(idx + 2)] == crlf {
                        return true
                    }
                    return raw.range(of: sep, in: lineEnd.lowerBound..<raw.endIndex) != nil
                }
                guard let afterChunk = raw.index(idx, offsetBy: chunkSize + 2, limitedBy: raw.endIndex) else {
                    return false
                }
                idx = afterChunk
            }
        }
        return false
    }

    private static func receiveNext(connection: NWConnection, state: ExchangeState) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
            if let data, !data.isEmpty {
                let (overflow, framedComplete, snapshot): (Bool, Bool, Data?) = state.lock.withLock {
                    state.buffer.append(data)
                    if state.buffer.count > 4 * 1024 * 1024 {
                        return (true, false, nil)
                    }
                    if Self.isHTTP11ResponseComplete(state.buffer) {
                        return (false, true, state.buffer)
                    }
                    return (false, false, nil)
                }
                if overflow {
                    state.finish(with: .failure(URLError(.dataLengthExceedsMaximum)), connection: connection)
                    return
                }
                if framedComplete, let snapshot {
                    state.finish(with: .success(snapshot), connection: connection)
                    return
                }
            }
            if isComplete {
                let finalData = state.lock.withLock { state.buffer }
                state.finish(with: .success(finalData), connection: connection)
                return
            }
            if let error {
                let existing = state.lock.withLock { state.buffer }
                if !existing.isEmpty {
                    state.finish(with: .success(existing), connection: connection)
                } else {
                    state.finish(with: .failure(error), connection: connection)
                }
                return
            }
            Self.receiveNext(connection: connection, state: state)
        }
    }

    private func performSingleHTTPSExchange(
        host: String,
        port: NWEndpoint.Port,
        wireRequest: Data,
        privacyContext: NWParameters.PrivacyContext,
        timeoutSeconds: TimeInterval
    ) async throws -> Data {
        let tlsOpts = NWProtocolTLS.Options()
        sec_protocol_options_set_tls_server_name(tlsOpts.securityProtocolOptions, host)
        let tcpOpts = NWProtocolTCP.Options()
        tcpOpts.connectionTimeout = max(3, Int(timeoutSeconds.rounded()))
        let params = NWParameters(tls: tlsOpts, tcp: tcpOpts)
        params.setPrivacyContext(privacyContext)

        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: params)
        let state = ExchangeState()
        let workQueue = queue

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                guard state.attachContinuation(cont) else { return }
                let timeoutItem = DispatchWorkItem {
                    state.finish(with: .failure(URLError(.timedOut)), connection: connection)
                }
                state.lock.withLock { state.timeoutWork = timeoutItem }
                workQueue.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutItem)

                connection.stateUpdateHandler = { connState in
                    switch connState {
                    case .ready:
                        connection.send(content: wireRequest, completion: .contentProcessed { sendErr in
                            if let sendErr {
                                state.finish(with: .failure(sendErr), connection: connection)
                            } else {
                                Self.receiveNext(connection: connection, state: state)
                            }
                        })
                    case .failed(let err):
                        state.finish(with: .failure(err), connection: connection)
                    case .waiting(let err):
                        let desc = err.localizedDescription.lowercased()
                        if desc.contains("dns") || desc.contains("nodename") || desc.contains("unreachable") {
                            state.finish(with: .failure(err), connection: connection)
                        }
                    default:
                        break
                    }
                }
                connection.start(queue: workQueue)
            }
        } onCancel: {
            state.finish(with: .failure(CancellationError()), connection: connection)
        }
    }

    static func serializeHTTP11Request(_ request: URLRequest, url: URL, host: String, port: Int?) -> Data {
        let method = (request.httpMethod ?? "GET").uppercased()
        let pathPart = url.percentEncodedPathIfAvailable
        let target: String = {
            if let q = url.query, !q.isEmpty {
                return "\(pathPart)?\(q)"
            }
            return pathPart
        }()
        let hostHeader = (port != nil && port != 443) ? "\(host):\(port!)" : host
        var lines: [String] = [
            "\(method) \(target) HTTP/1.1",
            "Host: \(hostHeader)",
            "Accept-Encoding: identity",
            "Connection: close"
        ]
        var hasUA = false
        var hasAccept = false
        if let hdrs = request.allHTTPHeaderFields {
            for (k, v) in hdrs {
                let lk = k.lowercased()
                if lk == "host" || lk == "connection" || lk == "accept-encoding" || lk == "content-length" {
                    continue
                }
                if lk == "user-agent" { hasUA = true }
                if lk == "accept" { hasAccept = true }
                let safeV = v.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
                lines.append("\(k): \(safeV)")
            }
        }
        if !hasUA { lines.append("User-Agent: Meine/6.9.0 (iOS)") }
        if !hasAccept { lines.append("Accept: */*") }
        let body = request.httpBody ?? Data()
        if !body.isEmpty {
            lines.append("Content-Length: \(body.count)")
        }
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if !body.isEmpty {
            data.append(body)
        }
        return data
    }

    static func parseHTTP11Response(_ raw: Data) throws -> (statusCode: Int, headers: [String: String], body: Data) {
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
        guard let splitRange = raw.range(of: sep) else {
            throw URLError(.badServerResponse)
        }
        let headerData = raw.subdata(in: raw.startIndex..<splitRange.lowerBound)
        let rawBody = raw.subdata(in: splitRange.upperBound..<raw.endIndex)
        guard let headerText = String(data: headerData, encoding: .isoLatin1) ?? String(data: headerData, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let statusLine = lines.first else {
            throw URLError(.badServerResponse)
        }
        let parts = statusLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2, let code = Int(parts[1]) else {
            throw URLError(.badServerResponse)
        }
        var headers: [String: String] = [:]
        var isChunked = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let k = line[..<colon].trimmingCharacters(in: .whitespaces)
            let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !k.isEmpty {
                headers[k] = v
                if k.caseInsensitiveCompare("Transfer-Encoding") == .orderedSame && v.lowercased().contains("chunked") {
                    isChunked = true
                }
            }
        }
        let finalBody = isChunked ? decodeChunkedBody(rawBody) : rawBody
        return (code, headers, finalBody)
    }

    static func decodeChunkedBody(_ data: Data) -> Data {
        let crlf = Data([0x0D, 0x0A])
        var out = Data()
        var idx = data.startIndex
        while idx < data.endIndex {
            guard let lineEnd = data.range(of: crlf, in: idx..<data.endIndex) else { break }
            let sizeLine = String(data: data.subdata(in: idx..<lineEnd.lowerBound), encoding: .ascii) ?? ""
            let hexToken = sizeLine.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(hexToken, radix: 16) else { break }
            idx = lineEnd.upperBound
            if chunkSize == 0 { break }
            guard let chunkEnd = data.index(idx, offsetBy: chunkSize, limitedBy: data.endIndex) else {
                out.append(data.subdata(in: idx..<data.endIndex))
                break
            }
            out.append(data.subdata(in: idx..<chunkEnd))
            idx = chunkEnd
            if let nextCRLF = data.index(idx, offsetBy: 2, limitedBy: data.endIndex),
               data[idx..<nextCRLF] == crlf {
                idx = nextCRLF
            }
        }
        return out
    }
}

private extension URL {
    var percentEncodedPathIfAvailable: String {
        if let comps = URLComponents(url: self, resolvingAgainstBaseURL: false) {
            let p = comps.percentEncodedPath
            return p.isEmpty ? "/" : p
        }
        return path.isEmpty ? "/" : path
    }
}

