import AVFoundation
import Foundation
import Network
import Observation
import UIKit
import Vision

// MARK: - Tier 1: Deterministic HLS (.m3u8) In-Stream Ad Cleaner + Cross-Episode Fingerprint

struct HLSCleanResult: Equatable, Sendable {
    var cleanedPlaylist: String
    var removedSegments: Int
    var removedSeconds: Double
    var learnedSignatures: [String]
}

enum HLSAdCleaner {
    private struct HLSSegment {
        var preambleLines: [String] // #EXTINF, #EXT-X-BYTERANGE, #EXT-X-PROGRAM-DATE-TIME, etc.
        var duration: Double
        var url: URL
        var originalLine: String
        var insideCueOut: Bool
    }

    private struct DiscontinuityBlock {
        var headerLines: [String] // #EXT-X-KEY, #EXT-X-MAP, etc. inside this block
        var segments: [HLSSegment]
        var hasExplicitAdMarker: Bool

        var totalDuration: Double {
            segments.reduce(0) { $0 + $1.duration }
        }

        /// Exact duration cadence fingerprint (e.g. "3.33,3.33,3.33,2.87") used to recognize
        /// identical pre-roll / mid-roll ad clips injected across multiple episodes of a series.
        var durationSignature: String {
            guard segments.count >= 2 && segments.count <= 24 else { return "" }
            return segments.map { String(format: "%.2f", $0.duration) }.joined(separator: ",")
        }

        var dominantHost: String {
            segments.first?.url.host?.lowercased() ?? ""
        }

        var dominantDirectory: String {
            guard let first = segments.first?.url else { return "" }
            return first.deletingLastPathComponent().path.lowercased()
        }
    }

    private static let adURLTokens: [String] = [
        "/ads/", "/ad/", "/advert", "/preroll", "/midroll", "/sponsor", "/promo/",
        "doubleclick.net", "googlesyndication", "imasdk", "adservice", "adserver",
        "vpaid", "vast_", "_ad_", "-ad-", "/guanggao/", "/gg/"
    ]

    static func isHLSURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "m3u" { return true }
        return url.absoluteString.lowercased().contains(".m3u8")
    }

    static func isMasterPlaylist(_ raw: String) -> Bool {
        raw.contains("#EXT-X-STREAM-INF")
    }

    /// Rewrites an HLS Master Playlist so every variant playlist & rendition URI resolves cleanly
    /// and routes variant playlists through the local ad-cleaning proxy.
    static func rewriteMasterPlaylist(
        _ raw: String,
        baseURL: URL,
        proxyURLBuilder: (URL) -> URL
    ) -> String {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var out: [String] = []
        out.reserveCapacity(lines.count)
        var expectVariantURL = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#EXT-X-STREAM-INF") {
                expectVariantURL = true
                out.append(trimmed)
                continue
            }
            if trimmed.hasPrefix("#EXT-X-MEDIA") || trimmed.hasPrefix("#EXT-X-I-FRAME-STREAM-INF") {
                let isDemuxedAudio = trimmed.hasPrefix("#EXT-X-MEDIA") && trimmed.uppercased().contains("TYPE=AUDIO")
                out.append(resolveEmbeddedURIs(in: trimmed, baseURL: baseURL, proxySubPlaylists: isDemuxedAudio, proxyURLBuilder: proxyURLBuilder))
                continue
            }
            if expectVariantURL && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                expectVariantURL = false
                if let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
                    out.append(proxyURLBuilder(resolved).absoluteString)
                } else {
                    out.append(trimmed)
                }
                continue
            }
            out.append(line)
        }
        return out.joined(separator: "\n")
    }

    /// Strips HLS SSAI / Discontinuity / SCTE-35 in-stream ad blocks while preserving clean playback
    /// continuity and absolute URLs for all remaining movie segments, encryption keys, and init maps.
    static func cleanMediaPlaylist(
        _ raw: String,
        baseURL: URL,
        knownAdSignatures: Set<String> = []
    ) -> HLSCleanResult {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var topHeaders: [String] = []
        var hasSeenFirstSegmentOrDiscontinuity = false
        var blocks: [DiscontinuityBlock] = []
        var currentBlock = DiscontinuityBlock(headerLines: [], segments: [], hasExplicitAdMarker: false)
        var pendingPreamble: [String] = []
        var pendingDuration: Double = 0
        var inCueOut = false
        var hasEndList = false

        func flushBlock() {
            if !currentBlock.segments.isEmpty {
                blocks.append(currentBlock)
            }
            currentBlock = DiscontinuityBlock(headerLines: [], segments: [], hasExplicitAdMarker: false)
        }

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line == "#EXT-X-ENDLIST" {
                hasEndList = true
                continue
            }

            if line.hasPrefix("#EXT-X-CUE-OUT") || line.hasPrefix("#EXT-OATCLS-SCTE35") {
                inCueOut = true
                if currentBlock.segments.isEmpty {
                    currentBlock.hasExplicitAdMarker = true
                }
                continue
            }
            if line.hasPrefix("#EXT-X-CUE-IN") {
                inCueOut = false
                continue
            }
            if line.hasPrefix("#EXT-X-DATERANGE") {
                let upper = line.uppercased()
                if (upper.contains("SCTE35-OUT") || upper.contains("CLASS=\"AD\"") || upper.contains("AD-")) && currentBlock.segments.isEmpty {
                    currentBlock.hasExplicitAdMarker = true
                }
                continue
            }
            if line == "#EXT-X-DISCONTINUITY" {
                hasSeenFirstSegmentOrDiscontinuity = true
                flushBlock()
                continue
            }

            if line.hasPrefix("#EXT-X-KEY") || line.hasPrefix("#EXT-X-MAP") {
                let resolvedTag = resolveEmbeddedURIs(in: line, baseURL: baseURL, proxySubPlaylists: false) { $0 }
                if !hasSeenFirstSegmentOrDiscontinuity && currentBlock.segments.isEmpty {
                    topHeaders.append(resolvedTag)
                } else if currentBlock.segments.isEmpty {
                    currentBlock.headerLines.append(resolvedTag)
                } else {
                    // Mid-block key rotation or new init map MUST stay anchored to its following segment!
                    pendingPreamble.append(resolvedTag)
                }
                continue
            }

            if line.hasPrefix("#EXTINF:") {
                hasSeenFirstSegmentOrDiscontinuity = true
                let valStr = line.dropFirst("#EXTINF:".count).split(separator: ",").first.map(String.init) ?? "0"
                pendingDuration = max(0, Double(valStr.trimmingCharacters(in: .whitespaces)) ?? 0)
                pendingPreamble.append(line)
                continue
            }

            if line.hasPrefix("#") {
                if !hasSeenFirstSegmentOrDiscontinuity && currentBlock.segments.isEmpty {
                    topHeaders.append(line)
                } else {
                    pendingPreamble.append(line)
                }
                continue
            }

            // Segment URI line
            hasSeenFirstSegmentOrDiscontinuity = true
            let resolvedURL = URL(string: line, relativeTo: baseURL)?.absoluteURL ?? baseURL
            let seg = HLSSegment(
                preambleLines: pendingPreamble,
                duration: pendingDuration,
                url: resolvedURL,
                originalLine: line,
                insideCueOut: inCueOut
            )
            currentBlock.segments.append(seg)
            pendingPreamble = []
            pendingDuration = 0
        }
        flushBlock()

        // Find dominant movie host & directory (by total playback duration across all blocks)
        var durationByHost: [String: Double] = [:]
        var durationByDir: [String: Double] = [:]
        var totalPlaylistDuration: Double = 0
        for block in blocks {
            totalPlaylistDuration += block.totalDuration
            durationByHost[block.dominantHost, default: 0] += block.totalDuration
            durationByDir[block.dominantDirectory, default: 0] += block.totalDuration
        }
        let dominantHost = durationByHost.max(by: { $0.value < $1.value })?.key ?? ""
        let dominantDir = durationByDir.max(by: { $0.value < $1.value })?.key ?? ""
        let dominantContentDuration = durationByDir[dominantDir] ?? totalPlaylistDuration

        var keptBlocks: [DiscontinuityBlock] = []
        var removedSegments = 0
        var removedSeconds = 0.0
        var learnedSignatures: [String] = []
        let hasMultipleBlocks = blocks.count > 1

        for block in blocks {
            // Strip individual segments explicitly wrapped in #EXT-X-CUE-OUT / #EXT-X-CUE-IN
            let cueSegments = block.segments.filter { $0.insideCueOut }
            let nonCueSegments = block.segments.filter { !$0.insideCueOut }
            if !cueSegments.isEmpty {
                removedSegments += cueSegments.count
                removedSeconds += cueSegments.reduce(0) { $0 + $1.duration }
                if cueSegments.count >= 2 && cueSegments.count <= 24 {
                    let cueSig = cueSegments.map { String(format: "%.2f", $0.duration) }.joined(separator: ",")
                    learnedSignatures.append(cueSig)
                }
                if nonCueSegments.isEmpty {
                    continue
                }
            }

            // Evaluate remaining block heuristics strictly against nonCueSegments!
            let dur = nonCueSegments.reduce(0) { $0 + $1.duration }
            let sig: String = (nonCueSegments.count >= 2 && nonCueSegments.count <= 24)
                ? nonCueSegments.map { String(format: "%.2f", $0.duration) }.joined(separator: ",")
                : ""
            let urlHasAdToken = nonCueSegments.contains { seg in
                let lower = seg.url.absoluteString.lowercased()
                return adURLTokens.contains { lower.contains($0) }
            }
            let matchesLearnedSig = !sig.isEmpty && knownAdSignatures.contains(sig)
            let blockHost = nonCueSegments.first?.url.host?.lowercased() ?? ""
            let blockDir = nonCueSegments.first?.url.deletingLastPathComponent().path.lowercased() ?? ""
            let divergesHostOrPath = (!dominantHost.isEmpty && blockHost != dominantHost)
                || (!dominantDir.isEmpty && blockDir != dominantDir)
            let isAdDurationRange = dur >= 3.0 && dur <= 70.0
            let hasLongMovieContext = dominantContentDuration >= 90.0 && dur < dominantContentDuration * 0.35

            let isAdBlock: Bool = {
                if block.hasExplicitAdMarker && cueSegments.isEmpty && isAdDurationRange { return true }
                if urlHasAdToken && dur <= 90.0 { return true }
                if hasMultipleBlocks && matchesLearnedSig && isAdDurationRange { return true }
                if hasMultipleBlocks && hasLongMovieContext && isAdDurationRange && divergesHostOrPath {
                    return true
                }
                return false
            }()

            if isAdBlock {
                removedSegments += nonCueSegments.count
                removedSeconds += dur
                if !sig.isEmpty { learnedSignatures.append(sig) }
            } else {
                var cleanBlock = block
                cleanBlock.segments = nonCueSegments
                keptBlocks.append(cleanBlock)
            }
        }

        // Safety fallback: never return an empty playlist if heuristics over-filtered
        if keptBlocks.isEmpty {
            keptBlocks = blocks
            removedSegments = 0
            removedSeconds = 0
            learnedSignatures = []
        }

        var output: [String] = topHeaders
        if !output.contains(where: { $0.hasPrefix("#EXTM3U") }) {
            output.insert("#EXTM3U", at: 0)
        }

        for (idx, block) in keptBlocks.enumerated() {
            if idx > 0 {
                output.append("#EXT-X-DISCONTINUITY")
            }
            output.append(contentsOf: block.headerLines)
            for seg in block.segments {
                output.append(contentsOf: seg.preambleLines)
                output.append(seg.url.absoluteString)
            }
        }
        if hasEndList {
            output.append("#EXT-X-ENDLIST")
        }

        return HLSCleanResult(
            cleanedPlaylist: output.joined(separator: "\n") + "\n",
            removedSegments: removedSegments,
            removedSeconds: removedSeconds,
            learnedSignatures: Array(Set(learnedSignatures))
        )
    }

    private static func resolveEmbeddedURIs(
        in line: String,
        baseURL: URL,
        proxySubPlaylists: Bool,
        proxyURLBuilder: (URL) -> URL
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"URI="([^"]+)""#) else { return line }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return line }
        var result = line
        for match in matches.reversed() {
            let uriRange = match.range(at: 1)
            let rawURI = ns.substring(with: uriRange)
            guard let resolved = URL(string: rawURI, relativeTo: baseURL)?.absoluteURL else { continue }
            let target = (proxySubPlaylists && isHLSURL(resolved)) ? proxyURLBuilder(resolved) : resolved
            if let swiftRange = Range(uriRange, in: result) {
                result.replaceSubrange(swiftRange, with: target.absoluteString)
            }
        }
        return result
    }
}

// MARK: - Localhost HTTP Proxy Serving Cleaned HLS Playlists to Both AVPlayer & VLCKit

final class LocalHLSProxyServer: @unchecked Sendable {
    static let shared = LocalHLSProxyServer()

    private let queue = DispatchQueue(label: "app.meine.hls.proxy", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener?
    private var listeningPort: UInt16 = 0
    private var isStarting = false
    private var startToken: UInt64 = 0
    private var pendingStartContinuations: [CheckedContinuation<UInt16, Never>] = []
    private var learnedSignaturesByHost: [String: Set<String>] = [:]
    private var statsByPlaylist: [String: (segments: Int, seconds: Double)] = [:]

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: "meine.hls.ad.sigs") as? [String: [String]] {
            for (k, v) in saved { learnedSignaturesByHost[k] = Set(v) }
        }
    }

    func currentStats() -> (segments: Int, seconds: Double) {
        stateLock.lock()
        defer { stateLock.unlock() }
        return statsByPlaylist.values.max(by: { $0.seconds < $1.seconds }) ?? (0, 0)
    }

    func resetStats() {
        stateLock.lock()
        statsByPlaylist.removeAll()
        stateLock.unlock()
    }

    /// Starts the local loopback proxy on an ephemeral port if not running and returns a proxied `.m3u8` URL.
    func proxiedURL(for upstreamURL: URL) async -> URL {
        guard HLSAdCleaner.isHLSURL(upstreamURL),
              let scheme = upstreamURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return upstreamURL
        }
        let port = await ensureStarted()
        guard port > 0 else { return upstreamURL }
        return makeProxyURL(upstream: upstreamURL, port: port)
    }

    private func makeProxyURL(upstream: URL, port: UInt16) -> URL {
        let encoded = Data(upstream.absoluteString.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "http://127.0.0.1:\(port)/proxy.m3u8?u=\(encoded)") ?? upstream
    }

    private func decodeBase64URL(_ raw: String) -> URL? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: str)
    }

    private func finishPendingStarts(port: UInt16) {
        stateLock.lock()
        let waiting = pendingStartContinuations
        pendingStartContinuations.removeAll()
        isStarting = false
        stateLock.unlock()
        for cont in waiting {
            cont.resume(returning: port)
        }
    }

    private func tearDownListener(expectedToken: UInt64?) {
        stateLock.lock()
        if let expectedToken, startToken != expectedToken {
            stateLock.unlock()
            return
        }
        let old = listener
        listener = nil
        listeningPort = 0
        let waiting = pendingStartContinuations
        pendingStartContinuations.removeAll()
        isStarting = false
        stateLock.unlock()

        old?.stateUpdateHandler = nil
        old?.newConnectionHandler = nil
        old?.cancel()
        for cont in waiting {
            cont.resume(returning: 0)
        }
    }

    private func ensureStarted() async -> UInt16 {
        stateLock.lock()
        let existingPort = listeningPort
        stateLock.unlock()
        if existingPort > 0 { return existingPort }

        return await withCheckedContinuation { cont in
            stateLock.lock()
            if listeningPort > 0 {
                let p = listeningPort
                stateLock.unlock()
                cont.resume(returning: p)
                return
            }
            pendingStartContinuations.append(cont)
            if isStarting {
                stateLock.unlock()
                return
            }
            isStarting = true
            startToken &+= 1
            let token = startToken
            stateLock.unlock()

            queue.async { [weak self] in
                guard let self else { return }
                do {
                    let params = NWParameters.tcp
                    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
                    let newListener = try NWListener(using: params)

                    newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let port = newListener?.port?.rawValue ?? 0
                            self.stateLock.lock()
                            if self.startToken == token {
                                self.listeningPort = port
                            }
                            self.stateLock.unlock()
                            self.finishPendingStarts(port: port)
                        case .waiting, .failed, .cancelled:
                            self.tearDownListener(expectedToken: token)
                        default:
                            break
                        }
                    }
                    newListener.newConnectionHandler = { [weak self] conn in
                        self?.handleConnection(conn)
                    }

                    self.stateLock.lock()
                    self.listener = newListener
                    self.stateLock.unlock()
                    newListener.start(queue: self.queue)

                    // Fail-open 3s watchdog guarantees ensureStarted() can NEVER hang indefinitely
                    self.queue.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                        guard let self else { return }
                        self.stateLock.lock()
                        let stillWaiting = self.isStarting && self.startToken == token && self.listeningPort == 0
                        self.stateLock.unlock()
                        if stillWaiting {
                            self.tearDownListener(expectedToken: token)
                        }
                    }
                } catch {
                    self.tearDownListener(expectedToken: token)
                }
            }
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let reqText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            guard let firstLine = reqText.split(separator: "\r\n").first ?? reqText.split(separator: "\n").first else {
                self.sendResponse(conn: conn, status: "400 Bad Request", contentType: "text/plain", body: Data())
                return
            }
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2,
                  let comps = URLComponents(string: "http://127.0.0.1\(parts[1])"),
                  let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
                  let upstream = self.decodeBase64URL(encoded) else {
                self.sendResponse(conn: conn, status: "400 Bad Request", contentType: "text/plain", body: Data())
                return
            }

            Task {
                await self.serveCleanedPlaylist(upstream: upstream, conn: conn)
            }
        }
    }

    private func serveCleanedPlaylist(upstream: URL, conn: NWConnection) async {
        var req = URLRequest(url: upstream)
        req.timeoutInterval = 15
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        }

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let raw = String(data: data, encoding: .utf8) else {
            sendResponse(conn: conn, status: "502 Bad Gateway", contentType: "text/plain", body: Data())
            return
        }

        let effectiveBase = resp.url ?? upstream
        stateLock.lock()
        let port = listeningPort
        let hostKey = effectiveBase.host?.lowercased() ?? "default"
        let knownSigs = learnedSignaturesByHost[hostKey] ?? []
        stateLock.unlock()

        let finalPlaylist: String
        if HLSAdCleaner.isMasterPlaylist(raw) {
            finalPlaylist = HLSAdCleaner.rewriteMasterPlaylist(raw, baseURL: effectiveBase) { variantURL in
                self.makeProxyURL(upstream: variantURL, port: port)
            }
        } else {
            let cleaned = HLSAdCleaner.cleanMediaPlaylist(raw, baseURL: effectiveBase, knownAdSignatures: knownSigs)
            finalPlaylist = cleaned.cleanedPlaylist
            if cleaned.removedSegments > 0 || !cleaned.learnedSignatures.isEmpty {
                stateLock.lock()
                // Deduplicate per variant playlist URI so ABR bitrate switches never double-count blocked segments
                statsByPlaylist[effectiveBase.absoluteString] = (cleaned.removedSegments, cleaned.removedSeconds)
                var sigs = learnedSignaturesByHost[hostKey] ?? []
                for s in cleaned.learnedSignatures { sigs.insert(s) }
                if sigs.count > 24 { sigs = Set(Array(sigs).prefix(24)) }
                learnedSignaturesByHost[hostKey] = sigs
                let snapshot = learnedSignaturesByHost.mapValues { Array($0) }
                stateLock.unlock()
                UserDefaults.standard.set(snapshot, forKey: "meine.hls.ad.sigs")
            }
        }

        sendResponse(
            conn: conn,
            status: "200 OK",
            contentType: "application/vnd.apple.mpegurl; charset=utf-8",
            body: Data(finalPlaylist.utf8)
        )
    }

    private func sendResponse(conn: NWConnection, status: String, contentType: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

// MARK: - Localhost HTTP Byte-Range Header Relay for VLCKit (Fixes Dropped :http-header= Auth/Cookie/Referer)

/// Lightweight loopback HTTP proxy on `127.0.0.1` that streams remote media with `Range:` byte-range support
/// while injecting `CloudHTTPAuthRegistry` headers (`Authorization`, `Cookie`, `Referer`, `Origin`, `User-Agent`)
/// that VLCKit 4 cannot pass natively.
final class LocalMediaHeaderProxy: @unchecked Sendable {
    static let shared = LocalMediaHeaderProxy()

    private let queue = DispatchQueue(label: "app.meine.media.header.proxy", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener?
    private var listeningPort: UInt16 = 0
    private var isStarting = false
    private var startToken: UInt64 = 0
    private var pendingStarts: [CheckedContinuation<UInt16, Never>] = []

    private init() {}

    /// Returns `true` when the URL requires custom HTTP headers (`Authorization: Bearer`, `Cookie`, `Origin`, etc.)
    /// that VLCKit 4's media options cannot reliably transmit.
    static func needsRelay(for url: URL, headers: [String: String]) -> Bool {
        guard !url.isFileURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        if url.host == "127.0.0.1" || url.host == "localhost" { return false }
        for (k, v) in headers {
            let lower = k.lowercased()
            if lower == "cookie" || lower == "origin" || lower == "x-api-key" || lower == "x-goog-api-key" {
                return true
            }
            if lower == "authorization" && !v.lowercased().hasPrefix("basic ") {
                return true
            }
            if lower != "user-agent" && lower != "referer" && lower != "referrer" && lower != "authorization" {
                return true
            }
        }
        // Also check shared cookie jar for Google Drive / SharePoint / Dropbox session cookies
        if let cookies = HTTPCookieStorage.shared.cookies(for: url), !cookies.isEmpty {
            let host = (url.host ?? "").lowercased()
            if host.contains("google.com") || host.contains("googleusercontent.com") || host.contains("sharepoint.com") || host.contains("dropbox") || host.contains("gofile.io") {
                return true
            }
        }
        return false
    }

    func relayedURL(for upstreamURL: URL) async -> URL {
        guard let scheme = upstreamURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              upstreamURL.host != "127.0.0.1" else { return upstreamURL }
        let port = await ensureStarted()
        guard port > 0 else { return upstreamURL }
        let encoded = Data(upstreamURL.absoluteString.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let ext = upstreamURL.pathExtension.isEmpty ? "" : ".\(upstreamURL.pathExtension)"
        return URL(string: "http://127.0.0.1:\(port)/relay\(ext)?u=\(encoded)") ?? upstreamURL
    }

    private func decodeBase64URL(_ raw: String) -> URL? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: str)
    }

    private func finishPendingStarts(port: UInt16) {
        stateLock.lock()
        let waiting = pendingStarts
        pendingStarts.removeAll()
        isStarting = false
        stateLock.unlock()
        for cont in waiting { cont.resume(returning: port) }
    }

    private func tearDown(expectedToken: UInt64?) {
        stateLock.lock()
        if let expectedToken, startToken != expectedToken {
            stateLock.unlock()
            return
        }
        let old = listener
        listener = nil
        listeningPort = 0
        let waiting = pendingStarts
        pendingStarts.removeAll()
        isStarting = false
        stateLock.unlock()
        old?.stateUpdateHandler = nil
        old?.newConnectionHandler = nil
        old?.cancel()
        for cont in waiting { cont.resume(returning: 0) }
    }

    private func ensureStarted() async -> UInt16 {
        stateLock.lock()
        let existing = listeningPort
        stateLock.unlock()
        if existing > 0 { return existing }

        return await withCheckedContinuation { cont in
            stateLock.lock()
            if listeningPort > 0 {
                let p = listeningPort
                stateLock.unlock()
                cont.resume(returning: p)
                return
            }
            pendingStarts.append(cont)
            if isStarting {
                stateLock.unlock()
                return
            }
            isStarting = true
            startToken &+= 1
            let token = startToken
            stateLock.unlock()

            queue.async { [weak self] in
                guard let self else { return }
                do {
                    let params = NWParameters.tcp
                    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
                    let newListener = try NWListener(using: params)
                    newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let port = newListener?.port?.rawValue ?? 0
                            self.stateLock.lock()
                            if self.startToken == token { self.listeningPort = port }
                            self.stateLock.unlock()
                            self.finishPendingStarts(port: port)
                        case .waiting, .failed, .cancelled:
                            self.tearDown(expectedToken: token)
                        default:
                            break
                        }
                    }
                    newListener.newConnectionHandler = { [weak self] conn in
                        self?.handleConnection(conn)
                    }
                    self.stateLock.lock()
                    self.listener = newListener
                    self.stateLock.unlock()
                    newListener.start(queue: self.queue)

                    self.queue.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                        guard let self else { return }
                        self.stateLock.lock()
                        let stillWaiting = self.isStarting && self.startToken == token && self.listeningPort == 0
                        self.stateLock.unlock()
                        if stillWaiting { self.tearDown(expectedToken: token) }
                    }
                } catch {
                    self.tearDown(expectedToken: token)
                }
            }
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let reqText = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = reqText
                .replacingOccurrences(of: "\r\n", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            guard let firstLine = lines.first else {
                self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let method = String(parts[0]).uppercased()
            guard method == "GET" || method == "HEAD",
                  let comps = URLComponents(string: "http://127.0.0.1\(parts[1])"),
                  let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
                  let upstream = self.decodeBase64URL(encoded) else {
                self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }

            var clientRange: String?
            for line in lines.dropFirst() {
                if line.isEmpty { break }
                if let colon = line.firstIndex(of: ":") {
                    let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    if name == "range" {
                        clientRange = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    }
                }
            }

            let relayTask = Task {
                await self.relayStream(upstream: upstream, method: method, rangeHeader: clientRange, conn: conn)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .cancelled, .failed:
                    relayTask.cancel()
                default:
                    break
                }
            }
        }
    }

    private func relayStream(upstream: URL, method: String, rangeHeader: String?, conn: NWConnection) async {
        var req = URLRequest(url: upstream)
        req.httpMethod = method
        req.timeoutInterval = 25
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        }
        if let rangeHeader, !rangeHeader.isEmpty {
            req.setValue(rangeHeader, forHTTPHeaderField: "Range")
        }

        do {
            let (bytes, resp) = try await MeineNetwork.apiSession.bytes(for: req)
            guard let http = resp as? HTTPURLResponse else {
                sendSimple(conn: conn, status: "502 Bad Gateway")
                return
            }
            let statusReason = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            var headerLines = ["HTTP/1.1 \(http.statusCode) \(statusReason)"]
            let forwardHeaders = ["Content-Type", "Content-Length", "Content-Range", "Accept-Ranges", "ETag", "Last-Modified"]
            var hasAcceptRanges = false
            for key in forwardHeaders {
                if let val = http.value(forHTTPHeaderField: key), !val.isEmpty {
                    headerLines.append("\(key): \(val)")
                    if key.lowercased() == "accept-ranges" { hasAcceptRanges = true }
                }
            }
            if !hasAcceptRanges {
                headerLines.append("Accept-Ranges: bytes")
            }
            headerLines.append("Connection: close")
            let headerBlob = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
            guard await sendChunk(headerBlob, on: conn) else {
                conn.cancel()
                return
            }
            if method == "HEAD" {
                conn.cancel()
                return
            }

            var chunk = Data()
            chunk.reserveCapacity(65_536)
            for try await byte in bytes {
                if Task.isCancelled { break }
                chunk.append(byte)
                if chunk.count >= 65_536 {
                    let ok = await sendChunk(chunk, on: conn)
                    chunk.removeAll(keepingCapacity: true)
                    if !ok { break }
                }
            }
            if !chunk.isEmpty && !Task.isCancelled {
                _ = await sendChunk(chunk, on: conn)
            }
            conn.cancel()
        } catch {
            sendSimple(conn: conn, status: "502 Bad Gateway")
        }
    }

    private func sendChunk(_ data: Data, on conn: NWConnection) async -> Bool {
        await withCheckedContinuation { cont in
            conn.send(content: data, completion: .contentProcessed { err in
                cont.resume(returning: err == nil)
            })
        }
    }

    private func sendSimple(conn: NWConnection, status: String) {
        let payload = Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

// MARK: - Tier 2: Anti-Loop Burn-In Interstitial Ad Detector (Center-Zone Vision OCR + Lookahead Probe)

enum BurnInAdDecision: Equatable, Sendable {
    case none
    case abortPersistentWatermark(keyword: String)
    case skipAd(targetSeconds: Double, duration: Double, keyword: String)
}

enum BurnInAdRules {
    static let defaultKeywords: [String] = [
        "nhà cái", "khuyến mãi", "nạp đầu", "nạp lần đầu", "hoàn trả",
        "tải app", "đăng ký ngay", "uy tín nhất", "cá cược", "tỷ lệ kèo",
        "xóc đĩa", "tài xỉu", "nổ hũ", "bet88", "88.com", "88.vip",
        "kubet", "jun88", "hi88", "shbet", "new88", "f8bet", "mb66",
        "quét mã qr", "truy cập ngay"
    ]

    /// Vision coordinates place origin at bottom-left (0...1).
    /// Strictly restricts OCR matching to the central 64% vertical band so top/bottom banners & corner watermarks NEVER trigger skips!
    static func isCenterZone(_ box: CGRect) -> Bool {
        let midY = box.midY
        return midY >= 0.18 && midY <= 0.82
    }

    /// Evaluates OCR observations under strict multi-signal rules:
    /// 1) Active movie subtitle suppresses ad detection immediately (edge/overlay banners during dialogue never skip).
    /// 2) Only center-zone text is inspected.
    /// 3) Any previously learned persistent watermark keyword is ignored.
    static func matchCenterAdKeyword(
        observations: [(text: String, box: CGRect)],
        hasActiveSubtitle: Bool,
        ignoredWatermarks: Set<String>,
        customKeywords: [String]
    ) -> String? {
        guard !hasActiveSubtitle else { return nil }
        let mergedKeywords = (defaultKeywords + customKeywords)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { $0.count >= 3 && !ignoredWatermarks.contains($0) }
        guard !mergedKeywords.isEmpty else { return nil }

        for obs in observations {
            guard isCenterZone(obs.box) else { continue }
            let lower = obs.text.lowercased()
            for kw in mergedKeywords where lower.contains(kw) {
                return kw
            }
        }
        return nil
    }

    /// Anti-Loop Circuit Breaker: verifies via Lookahead Probe (`+15s`, `+30s`, `+45s`) whether the matched
    /// text is a genuine bounded interstitial ad OR a persistent watermark/banner overlay!
    static func decideLookahead(
        matchedKeyword: String,
        currentTime: Double,
        lookaheadHits: [(offset: Double, stillHasAd: Bool)]
    ) -> BurnInAdDecision {
        guard !lookaheadHits.isEmpty else { return .none }
        // Find the earliest probed offset where the ad text has disappeared
        if let clean = lookaheadHits.first(where: { !$0.stillHasAd }) {
            let target = currentTime + clean.offset
            return .skipAd(targetSeconds: target, duration: clean.offset, keyword: matchedKeyword)
        }
        // Still visible across ALL lookahead probes (+15s, +30s, +45s) -> 100% persistent banner/watermark! Abort & ignore!
        return .abortPersistentWatermark(keyword: matchedKeyword)
    }
}

struct BurnInAdSuggestion: Equatable, Sendable {
    var targetSeconds: Double
    var durationSeconds: Double
    var keyword: String
}

@MainActor
@Observable
final class CinemaBurnInAdDetector {
    var suggestion: BurnInAdSuggestion?
    var ignoredWatermarks: Set<String> = []
    private var lastProbeTime: Date = .distantPast
    private var cooldownUntil: Date = .distantPast
    private var isProbing = false
    private var episodeGeneration: Int = 0

    func resetForNewEpisode() {
        episodeGeneration &+= 1
        suggestion = nil
        ignoredWatermarks = []
        lastProbeTime = .distantPast
        cooldownUntil = .distantPast
        isProbing = false
    }

    func markSkippedNow() {
        suggestion = nil
        // Enforce 150s post-skip cooldown so infinite skip loops are mathematically impossible
        cooldownUntil = Date().addingTimeInterval(150)
    }

    func dismissSuggestion(ignoreKeyword: Bool = false) {
        if ignoreKeyword, let kw = suggestion?.keyword {
            ignoredWatermarks.insert(kw)
        }
        suggestion = nil
        cooldownUntil = Date().addingTimeInterval(60)
    }

    /// Throttled safe background probe (max once every 4.0s, off-main-thread Vision OCR + Lookahead verification).
    func maybeProbe(
        currentSeconds: Double,
        duration: Double,
        hasActiveSubtitle: Bool,
        customKeywords: [String],
        frameProvider: @escaping @Sendable (Double) async -> CGImage?
    ) {
        let now = Date()
        guard !isProbing,
              suggestion == nil,
              !hasActiveSubtitle,
              duration > 60,
              now >= cooldownUntil,
              now.timeIntervalSince(lastProbeTime) >= 4.0 else { return }

        lastProbeTime = now
        isProbing = true
        let gen = episodeGeneration
        let ignored = ignoredWatermarks

        Task.detached(priority: .utility) { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    if self?.episodeGeneration == gen {
                        self?.isProbing = false
                    }
                }
            }

            guard let currentFrame = await frameProvider(currentSeconds) else { return }
            let obs = Self.recognizeText(in: currentFrame)
            guard let matched = BurnInAdRules.matchCenterAdKeyword(
                observations: obs,
                hasActiveSubtitle: hasActiveSubtitle,
                ignoredWatermarks: ignored,
                customKeywords: customKeywords
            ) else { return }

            // Lookahead Probe (+15s, +30s, +45s) — anti-loop circuit breaker!
            let offsets: [Double] = [15, 30, 45].filter { currentSeconds + $0 < duration - 5 }
            guard !offsets.isEmpty else { return }

            var hits: [(offset: Double, stillHasAd: Bool)] = []
            for offset in offsets {
                if let futureFrame = await frameProvider(currentSeconds + offset) {
                    let futureObs = Self.recognizeText(in: futureFrame)
                    let stillPresent = futureObs.contains {
                        BurnInAdRules.isCenterZone($0.box) && $0.text.lowercased().contains(matched)
                    }
                    hits.append((offset: offset, stillHasAd: stillPresent))
                    if !stillPresent { break }
                }
            }

            let decision = BurnInAdRules.decideLookahead(
                matchedKeyword: matched,
                currentTime: currentSeconds,
                lookaheadHits: hits
            )

            await MainActor.run { [weak self] in
                guard let self, self.episodeGeneration == gen else { return }
                switch decision {
                case .none:
                    break
                case .abortPersistentWatermark(let kw):
                    self.ignoredWatermarks.insert(kw)
                case .skipAd(let target, let dur, let kw):
                    self.suggestion = BurnInAdSuggestion(targetSeconds: target, durationSeconds: dur, keyword: kw)
                }
            }
        }
    }

    nonisolated private static func recognizeText(in image: CGImage) -> [(text: String, box: CGRect)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        guard let results = request.results else { return [] }
        return results.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            return (text: top.string, box: obs.boundingBox)
        }
    }
}
