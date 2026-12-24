import AVFoundation
import CryptoKit
import Foundation
import Network
import Combine
import UIKit
import UniformTypeIdentifiers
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
        let scheme = (url.scheme ?? "").lowercased()
        if scheme == "meine-hls" || scheme == "meine-hlss"
            || scheme == "meine-hls-var" || scheme == "meine-hlss-var"
            || scheme == "meine-hls-scrub" || scheme == "meine-hlss-scrub"
            || scheme == "meine-hls-scrub-var" || scheme == "meine-hlss-scrub-var"
            || scheme == "meine-hls-inline" || scheme == "meine-hls-inline-scrub" {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if ext == "m3u8" || ext == "m3u" { return true }
        let pathLower = url.path.lowercased()
        if pathLower.contains(".m3u8") || pathLower.hasSuffix(".m3u") || pathLower.contains("/m3u8/") {
            return true
        }
        if let q = url.query?.lowercased() {
            if q.contains("format=m3u8") || q.contains("type=m3u8") {
                return true
            }
            // Allow stream/proxy endpoints carrying an encoded .m3u8 target, while excluding HTML /player or /embed wrappers
            // (e.g. `https://player.phimapi.com/player/?url=https://.../index.m3u8`).
            let hostLower = (url.host ?? "").lowercased()
            let isHTMLPlayerWrapper = hostLower.hasPrefix("player.")
                || pathLower.contains("/player")
                || pathLower.contains("/embed")
                || pathLower.hasSuffix(".html")
                || pathLower.hasSuffix(".htm")
            if !isHTMLPlayerWrapper,
               (q.contains(".m3u8") || q.contains("%2em3u8")),
               (pathLower.contains("proxy") || pathLower.contains("hls") || pathLower.contains("stream") || pathLower.contains("playlist")) {
                return true
            }
        }
        return false
    }

    static func isMasterPlaylist(_ raw: String) -> Bool {
        raw.contains("#EXT-X-STREAM-INF")
    }

    /// Detects raw WebVTT files mistakenly referenced directly from `#EXT-X-MEDIA:TYPE=SUBTITLES,URI="...vtt"`
    /// (e.g. HentaiHaven / octopusmanifest.org), which Apple AVPlayer rejects unless wrapped in an `#EXTM3U` media playlist.
    static func isRawWebVTT(_ raw: String, url: URL? = nil) -> Bool {
        if raw.contains("#EXTM3U") { return false }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        if trimmed.hasPrefix("WEBVTT") { return true }
        if let ext = url?.pathExtension.lowercased(), (ext == "vtt" || ext == "webvtt"), trimmed.contains("-->") {
            return true
        }
        return false
    }

    /// Wraps a raw `.vtt` subtitle URL into a valid single-segment VOD HLS WebVTT playlist accepted by Apple AVPlayer.
    static func wrapRawWebVTTAsPlaylist(sourceURL: URL) -> String {
        """
        #EXTM3U
        #EXT-X-VERSION:3
        #EXT-X-TARGETDURATION:14400
        #EXT-X-MEDIA-SEQUENCE:0
        #EXT-X-PLAYLIST-TYPE:VOD
        #EXTINF:14400.000,
        \(sourceURL.absoluteString)
        #EXT-X-ENDLIST
        """
    }

    /// Enforces RFC 8216 §4.3.3.1: `#EXT-X-TARGETDURATION` MUST be >= ceil(max `#EXTINF`),
    /// fixing non-compliant playlists (e.g. `#EXT-X-TARGETDURATION:2` with `#EXTINF:3.2`) rejected by iOS AVPlayer.
    static func sanitizeTargetDuration(_ raw: String) -> String {
        guard !isMasterPlaylist(raw), raw.contains("#EXTINF:") else { return raw }
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var maxDuration: Double = 0
        var existingTarget: Int? = nil
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let upper = trimmed.uppercased()
            if upper.hasPrefix("#EXTINF:") {
                let after = trimmed.dropFirst("#EXTINF:".count)
                let numStr = after.split(separator: ",", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                if let dur = Double(numStr), dur.isFinite, dur > maxDuration {
                    maxDuration = dur
                }
            } else if upper.hasPrefix("#EXT-X-TARGETDURATION:") {
                let val = trimmed.dropFirst("#EXT-X-TARGETDURATION:".count).trimmingCharacters(in: .whitespaces)
                existingTarget = Int(val)
            }
        }
        let requiredTarget = max(1, Int(ceil(maxDuration)))
        if let existingTarget, existingTarget >= requiredTarget {
            return raw
        }
        var replaced = false
        var out: [String] = []
        out.reserveCapacity(lines.count + 1)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.uppercased().hasPrefix("#EXT-X-TARGETDURATION:") {
                out.append("#EXT-X-TARGETDURATION:\(requiredTarget)")
                replaced = true
            } else {
                out.append(line)
            }
        }
        if !replaced, let firstIdx = out.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).uppercased().hasPrefix("#EXTM3U") }) {
            out.insert("#EXT-X-TARGETDURATION:\(requiredTarget)", at: firstIdx + 1)
        }
        return out.joined(separator: "\n")
    }

    /// Detects WebVTT subtitle media playlists so heuristic segment-duration/pattern ad pruning never drops variable-duration subtitle cues.
    static func isSubtitleMediaPlaylist(_ raw: String, playlistURL: URL? = nil) -> Bool {
        if isMasterPlaylist(raw) { return false }
        if let u = playlistURL {
            let ext = u.pathExtension.lowercased()
            if ext == "vtt" || ext == "webvtt" { return true }
            if let q = u.query?.lowercased(), (q.contains("sub=1") || q.contains("format=vtt") || q.contains("type=subtitles")) {
                return true
            }
        }
        var inspectedSegments = 0
        var vttSegments = 0
        var avSegments = 0
        for lineSub in raw.split(whereSeparator: \.isNewline) {
            let trimmed = lineSub.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            inspectedSegments += 1
            let noFrag = trimmed.split(separator: "#", maxSplits: 1).first.map(String.init) ?? trimmed
            let pathPart = noFrag.split(separator: "?", maxSplits: 1).first.map(String.init)?.lowercased() ?? noFrag.lowercased()
            let queryPart = noFrag.contains("?") ? (noFrag.split(separator: "?", maxSplits: 1).last.map(String.init)?.lowercased() ?? "") : ""
            if pathPart.hasSuffix(".vtt") || pathPart.hasSuffix(".webvtt")
                || queryPart.contains("format=vtt") || queryPart.contains("format=webvtt")
                || queryPart.contains("ext=vtt") || queryPart.contains("text/vtt") || queryPart.contains("sub=1") {
                vttSegments += 1
            } else if pathPart.hasSuffix(".ts") || pathPart.hasSuffix(".m4s") || pathPart.hasSuffix(".mp4")
                || pathPart.hasSuffix(".aac") || pathPart.hasSuffix(".mp3") || pathPart.hasSuffix(".ac3") || pathPart.hasSuffix(".eac3") {
                avSegments += 1
            }
            if inspectedSegments >= 24 { break }
        }
        if vttSegments > 0 && avSegments == 0 {
            return true
        }
        if let u = playlistURL, inspectedSegments > 0 && avSegments == 0 {
            let p = u.path.lowercased()
            if p.contains("subtitle") || p.contains("/subs/") || p.contains("_sub.") || p.contains("-sub.") || p.hasSuffix("vtt.m3u8") {
                return true
            }
        }
        return false
    }

    /// Rewrites an HLS Master Playlist so every variant playlist & rendition URI resolves cleanly
    /// and routes variant, audio, and subtitle playlists through the local ad-cleaning / header-preserving proxy.
    static func rewriteMasterPlaylist(
        _ raw: String,
        baseURL: URL,
        proxySubtitles: Bool = false,
        preferredFirstVariant: URL? = nil,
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
        var variantStartIndex: Int? = nil
        var variantRanges: [(range: Range<Int>, originalURL: URL?)] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#EXT-X-STREAM-INF") {
                expectVariantURL = true
                variantStartIndex = out.count
                out.append(trimmed)
                continue
            }
            if trimmed.hasPrefix("#EXT-X-MEDIA") || trimmed.hasPrefix("#EXT-X-I-FRAME-STREAM-INF") {
                let upper = trimmed.uppercased()
                let isAudio = upper.contains("TYPE=AUDIO") || upper.contains("TYPE=\"AUDIO\"")
                let isSubs = proxySubtitles && (upper.contains("TYPE=SUBTITLES") || upper.contains("TYPE=\"SUBTITLES\""))
                let shouldProxySubPlaylist = trimmed.hasPrefix("#EXT-X-MEDIA") && (isAudio || isSubs)
                out.append(resolveEmbeddedURIs(in: trimmed, baseURL: baseURL, proxySubPlaylists: shouldProxySubPlaylist, proxyURLBuilder: proxyURLBuilder))
                continue
            }
            if expectVariantURL && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                expectVariantURL = false
                let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
                if let resolved {
                    out.append(proxyURLBuilder(resolved).absoluteString)
                } else {
                    out.append(trimmed)
                }
                if let start = variantStartIndex {
                    variantRanges.append((start..<out.count, resolved))
                    variantStartIndex = nil
                }
                continue
            }
            out.append(line)
        }

        if let preferred = preferredFirstVariant, variantRanges.count > 1 {
            let prefReal = (MeineHLSResourceLoader.decodeOriginalURL(from: preferred) ?? preferred).absoluteString
            if let matchIdx = variantRanges.firstIndex(where: { entry in
                guard let u = entry.originalURL else { return false }
                let real = (MeineHLSResourceLoader.decodeOriginalURL(from: u) ?? u).absoluteString
                return u.absoluteString == preferred.absoluteString || real == prefReal
            }), matchIdx > 0 {
                var blocks = variantRanges.map { Array(out[$0.range]) }
                let chosen = blocks.remove(at: matchIdx)
                blocks.insert(chosen, at: 0)
                var reordered: [String] = []
                reordered.reserveCapacity(out.count)
                var cursor = 0
                for (i, entry) in variantRanges.enumerated() {
                    if cursor < entry.range.lowerBound {
                        reordered.append(contentsOf: out[cursor..<entry.range.lowerBound])
                    }
                    reordered.append(contentsOf: blocks[i])
                    cursor = entry.range.upperBound
                }
                if cursor < out.count {
                    reordered.append(contentsOf: out[cursor..<out.count])
                }
                return reordered.joined(separator: "\n")
            }
        }
        return out.joined(separator: "\n")
    }

    /// Normalizes a segment URL into a structural template (`host|directory|filename-template`)
    /// so main-movie segments (e.g. `seg_0001.ts`..`seg_0500.ts` or pure `<H>.ts` hashes) share one signature,
    /// while injected ads on a different host, folder, or naming prefix stand out immediately.
    static func segmentPatternSignature(for url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        let dir = url.deletingLastPathComponent().path.lowercased()
        let file = url.lastPathComponent.lowercased()
        let template = normalizeFilenameTemplate(file)
        return "\(host)|\(dir)|\(template)"
    }

    static func directoryAndHostKey(for url: URL) -> String {
        let host = url.host?.lowercased() ?? ""
        let dir = url.deletingLastPathComponent().path.lowercased()
        return "\(host)|\(dir)"
    }

    private static func normalizeFilenameTemplate(_ filename: String) -> String {
        guard !filename.isEmpty else { return "" }
        let ext: String
        let stem: String
        if let dot = filename.lastIndex(of: ".") {
            stem = String(filename[..<dot])
            ext = String(filename[dot...])
        } else {
            stem = filename
            ext = ""
        }

        var out = ""
        out.reserveCapacity(stem.count + ext.count)
        let separators: Set<Character> = ["_", "-", "."]

        func appendNormalizedToken(_ token: String) {
            guard !token.isEmpty else { return }
            let hasDigit = token.contains { $0 >= "0" && $0 <= "9" }
            let isPureHexToken = token.count >= 8
                && hasDigit
                && token.allSatisfy { ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f") }
            if isPureHexToken {
                out.append("<H>")
                return
            }
            var inDigits = false
            for ch in token {
                if ch >= "0" && ch <= "9" {
                    if !inDigits {
                        out.append("#")
                        inDigits = true
                    }
                } else {
                    inDigits = false
                    out.append(ch)
                }
            }
        }

        var currentToken = ""
        for ch in stem {
            if separators.contains(ch) {
                appendNormalizedToken(currentToken)
                currentToken.removeAll(keepingCapacity: true)
                out.append(ch)
            } else {
                currentToken.append(ch)
            }
        }
        appendNormalizedToken(currentToken)
        return out + ext
    }

    private static func isAdDuration(_ seg: HLSSegment) -> Bool {
        let lower = seg.url.absoluteString.lowercased()
        return adURLTokens.contains { lower.contains($0) }
    }

    private static func filterOutlierSegments(
        in segments: [HLSSegment],
        dominantPattern: String,
        dominantPatternDuration: Double
    ) -> (kept: [HLSSegment], removedCount: Int, removedSeconds: Double, learnedSigs: [String]) {
        guard !segments.isEmpty else { return ([], 0, 0, []) }
        var kept: [HLSSegment] = []
        kept.reserveCapacity(segments.count)
        var removedCount = 0
        var removedSeconds = 0.0
        var learnedSigs: [String] = []

        var i = 0
        while i < segments.count {
            let sig = segmentPatternSignature(for: segments[i].url)
            if sig == dominantPattern {
                kept.append(segments[i])
                i += 1
                continue
            }

            // Collect contiguous run sharing divergent pattern (or any contiguous non-dominant run)
            var j = i + 1
            while j < segments.count && segmentPatternSignature(for: segments[j].url) != dominantPattern {
                j += 1
            }
            let run = Array(segments[i..<j])
            let runDuration = run.reduce(0.0) { $0 + $1.duration }
            let hasExplicitToken = run.contains(where: isAdDuration)
            let isPlausibleOutlierAd: Bool = {
                if hasExplicitToken && runDuration <= 120.0 { return true }
                return runDuration >= 2.0
                    && runDuration <= 90.0
                    && run.count <= 28
                    && runDuration < dominantPatternDuration * 0.30
            }()

            if isPlausibleOutlierAd {
                removedCount += run.count
                removedSeconds += runDuration
                if run.count >= 2 && run.count <= 24 {
                    let durSig = run.map { String(format: "%.2f", $0.duration) }.joined(separator: ",")
                    learnedSigs.append(durSig)
                }
            } else {
                kept.append(contentsOf: run)
            }
            i = j
        }
        return (kept, removedCount, removedSeconds, learnedSigs)
    }

    /// Strips HLS SSAI / Discontinuity / SCTE-35 AND structural URL-path pattern-outlier ad segments
    /// while preserving clean playback continuity and absolute URLs for all remaining movie segments,
    /// encryption keys, and init maps.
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

        // Live HLS safeguard (IPTV / live sliding windows): NEVER strip segments or reorder tags when
        // `#EXT-X-ENDLIST` is absent, because removing segments breaks `#EXT-X-MEDIA-SEQUENCE` continuity.
        if !hasEndList {
            var liveOut: [String] = []
            liveOut.reserveCapacity(lines.count)
            for rawLine in lines {
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                if trimmed.hasPrefix("#") {
                    if trimmed.contains("URI=\"") {
                        liveOut.append(resolveEmbeddedURIs(in: trimmed, baseURL: baseURL, proxySubPlaylists: false) { $0 })
                    } else {
                        liveOut.append(trimmed)
                    }
                } else {
                    let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL ?? baseURL
                    liveOut.append(resolved.absoluteString)
                }
            }
            return HLSCleanResult(
                cleanedPlaylist: liveOut.joined(separator: "\n") + "\n",
                removedSegments: 0,
                removedSeconds: 0,
                learnedSignatures: []
            )
        }

        // Find dominant movie host, directory, AND segment URL-path pattern across all non-cue segments
        var durationByHost: [String: Double] = [:]
        var durationByDir: [String: Double] = [:]
        var durationByPattern: [String: (duration: Double, count: Int)] = [:]
        var totalPlaylistDuration: Double = 0
        var totalNonCueDuration: Double = 0
        for block in blocks {
            totalPlaylistDuration += block.totalDuration
            durationByHost[block.dominantHost, default: 0] += block.totalDuration
            durationByDir[block.dominantDirectory, default: 0] += block.totalDuration
            for seg in block.segments where !seg.insideCueOut {
                totalNonCueDuration += seg.duration
                let pSig = segmentPatternSignature(for: seg.url)
                var entry = durationByPattern[pSig] ?? (0, 0)
                entry.duration += seg.duration
                entry.count += 1
                durationByPattern[pSig] = entry
            }
        }
        let dominantHost = durationByHost.max(by: { $0.value < $1.value })?.key ?? ""
        let dominantDir = durationByDir.max(by: { $0.value < $1.value })?.key ?? ""
        let dominantContentDuration = durationByDir[dominantDir] ?? totalPlaylistDuration

        let dominantPatternEntry = durationByPattern.max(by: { $0.value.duration < $1.value.duration })
        let dominantPattern = dominantPatternEntry?.key ?? ""
        let dominantPatternDuration = dominantPatternEntry?.value.duration ?? 0
        let dominantPatternCount = dominantPatternEntry?.value.count ?? 0
        let patternOutlierActive = durationByPattern.count > 1
            && (dominantPatternCount >= 8 || dominantPatternDuration >= 45.0)
            && dominantPatternDuration >= totalNonCueDuration * 0.65

        struct EmittedBlock {
            var block: DiscontinuityBlock
            var originalBlockIndex: Int
        }

        var keptBlocks: [EmittedBlock] = []
        var removedSegments = 0
        var removedSeconds = 0.0
        var learnedSignatures: [String] = []
        let hasMultipleBlocks = blocks.count > 1

        for (bIdx, block) in blocks.enumerated() {
            // Strip individual segments explicitly wrapped in #EXT-X-CUE-OUT / #EXT-X-CUE-IN
            let cueSegments = block.segments.filter { $0.insideCueOut }
            var nonCueSegments = block.segments.filter { !$0.insideCueOut }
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

            // Stage 1: Whole-block ad stripping (SCTE-35, ad URL tokens, learned duration cadence, divergent host/path)
            let dur = nonCueSegments.reduce(0) { $0 + $1.duration }
            let sig: String = (nonCueSegments.count >= 2 && nonCueSegments.count <= 24)
                ? nonCueSegments.map { String(format: "%.2f", $0.duration) }.joined(separator: ",")
                : ""
            let urlHasAdToken = nonCueSegments.contains(where: isAdDuration)
            let matchesLearnedSig = !sig.isEmpty && knownAdSignatures.contains(sig)
            let blockHost = nonCueSegments.first?.url.host?.lowercased() ?? ""
            let blockDir = nonCueSegments.first?.url.deletingLastPathComponent().path.lowercased() ?? ""
            let divergesHostOrPath = (!dominantHost.isEmpty && blockHost != dominantHost)
                || (!dominantDir.isEmpty && blockDir != dominantDir)
            let isAdDurationRange = dur >= 3.0 && dur <= 70.0
            let hasLongMovieContext = dominantContentDuration >= 90.0 && dur < dominantContentDuration * 0.35

            let isWholeAdBlock: Bool = {
                if block.hasExplicitAdMarker && cueSegments.isEmpty && isAdDurationRange { return true }
                if urlHasAdToken && dur <= 90.0 { return true }
                if hasMultipleBlocks && matchesLearnedSig && isAdDurationRange { return true }
                if hasMultipleBlocks && hasLongMovieContext && isAdDurationRange && divergesHostOrPath {
                    return true
                }
                return false
            }()

            if isWholeAdBlock {
                removedSegments += nonCueSegments.count
                removedSeconds += dur
                if !sig.isEmpty { learnedSignatures.append(sig) }
                continue
            }

            // Stage 2: Structural URL-path pattern-outlier filtering inside single blocks (zero DISCONTINUITY markers needed!)
            if patternOutlierActive {
                let filtered = filterOutlierSegments(
                    in: nonCueSegments,
                    dominantPattern: dominantPattern,
                    dominantPatternDuration: dominantPatternDuration
                )
                if filtered.removedCount > 0 {
                    removedSegments += filtered.removedCount
                    removedSeconds += filtered.removedSeconds
                    learnedSignatures.append(contentsOf: filtered.learnedSigs)
                    nonCueSegments = filtered.kept
                }
                if nonCueSegments.isEmpty {
                    continue
                }
            }

            var cleanBlock = block
            cleanBlock.segments = nonCueSegments
            keptBlocks.append(EmittedBlock(block: cleanBlock, originalBlockIndex: bIdx))
        }

        // Safety fallback: never return an empty playlist or strip >50% of a short playlist if heuristics over-filtered
        if keptBlocks.isEmpty || (totalPlaylistDuration > 0 && removedSeconds > totalPlaylistDuration * 0.55) {
            keptBlocks = blocks.enumerated().map { EmittedBlock(block: $1, originalBlockIndex: $0) }
            removedSegments = 0
            removedSeconds = 0
            learnedSignatures = []
        }

        var output: [String] = topHeaders
        if !output.contains(where: { $0.hasPrefix("#EXTM3U") }) {
            output.insert("#EXTM3U", at: 0)
        }

        var prevEmitted: EmittedBlock?
        for emitted in keptBlocks {
            let block = emitted.block
            if let prev = prevEmitted {
                let adRemovedBetweenBlocks = (emitted.originalBlockIndex - prev.originalBlockIndex) > 1
                let prevPat = prev.block.segments.last.map { segmentPatternSignature(for: $0.url) } ?? ""
                let curPat = block.segments.first.map { segmentPatternSignature(for: $0.url) } ?? ""
                let sameHeaders = prev.block.headerLines == block.headerLines
                let stitchSeamlessly = adRemovedBetweenBlocks && sameHeaders && !prevPat.isEmpty && prevPat == curPat
                if !stitchSeamlessly {
                    output.append("#EXT-X-DISCONTINUITY")
                    output.append(contentsOf: block.headerLines)
                }
            } else {
                output.append(contentsOf: block.headerLines)
            }
            for seg in block.segments {
                output.append(contentsOf: seg.preambleLines)
                output.append(seg.url.absoluteString)
            }
            prevEmitted = emitted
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

    private static let uriAttrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"URI="([^"]+)""#)

    private static func resolveEmbeddedURIs(
        in line: String,
        baseURL: URL,
        proxySubPlaylists: Bool,
        proxyURLBuilder: (URL) -> URL
    ) -> String {
        guard let regex = Self.uriAttrRegex else { return line }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return line }
        var result = line
        for match in matches.reversed() {
            let uriRange = match.range(at: 1)
            let rawURI = ns.substring(with: uriRange)
            guard let resolved = URL(string: rawURI, relativeTo: baseURL)?.absoluteURL else { continue }
            let target = proxySubPlaylists ? proxyURLBuilder(resolved) : resolved
            if let swiftRange = Range(uriRange, in: result) {
                result.replaceSubrange(swiftRange, with: target.absoluteString)
            }
        }
        return result
    }
}

// MARK: - In-Process HLS Resource Loader (PiP-Safe Playlists & AES-128 Keys Only — Segments Stay Direct HTTPS!)

/// Zero-socket `AVAssetResourceLoaderDelegate` for AVPlayer HLS playlists (`meine-hls://`, `meine-hlss://`, `meine-hls-inline://`)
/// and AES-128 `#EXT-X-KEY` requests (`meine-key://`, `meine-keys://`).
///
/// Architectural invariant (CoreMedia HLS):
/// - ONLY manifests (`.m3u8`) and `#EXT-X-KEY` URIs use custom schemes so iOS background/PiP never suffers `NWListener` socket reclamation.
/// - Media segments (`.ts`, `.m4s`, `#EXT-X-MAP`) ALWAYS stay real `https://` / `http://` URLs with segment-safe `AVURLAsset` headers & cookies.
struct ResolvedHLSSegment: Sendable {
    var index: Int
    var cleanStart: Double
    var duration: Double
    var cleanEnd: Double { cleanStart + duration }
    var rawMediaSequence: UInt64
    var url: URL
    var byteRangeOffset: Int64?
    var byteRangeLength: Int64?
    var keyMethod: String?
    var keyURL: URL?
    var explicitIV: Data?
    var initMapURL: URL?
    var initMapByteRangeOffset: Int64?
    var initMapByteRangeLength: Int64?
}

struct ResolvedHLSSegmentTable: Sendable {
    var playlistURL: URL
    var segments: [ResolvedHLSSegment]
    var headers: [String: String]
    var isVOD: Bool
    var isAudioOnly: Bool
    var isSingleHighBitrateMuxed: Bool
    var updatedAt: Date
    var nextSegmentByURL: [String: URL] = [:]
}

enum HLSPlaylistSegmentTableParser {
    static func parseHexIV(_ raw: String) -> Data? {
        var clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.lowercased().hasPrefix("0x") { clean.removeFirst(2) }
        guard clean.count <= 32, !clean.isEmpty else { return nil }
        if clean.count < 32 {
            clean = String(repeating: "0", count: 32 - clean.count) + clean
        }
        var bytes = Data(capacity: 16)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let b = UInt8(clean[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        return bytes.count == 16 ? bytes : nil
    }

    static func parseAttribute(_ name: String, in tagLine: String) -> String? {
        let needle = name + "="
        var searchStart = tagLine.startIndex
        while let range = tagLine.range(of: needle, options: [.caseInsensitive], range: searchStart..<tagLine.endIndex) {
            // Ensure attribute boundary (preceded by `:`, `,`, whitespace, or start)
            if range.lowerBound > tagLine.startIndex {
                let prev = tagLine[tagLine.index(before: range.lowerBound)]
                if prev != ":" && prev != "," && prev != " " && prev != "\t" {
                    searchStart = range.upperBound
                    continue
                }
            }
            let valStart = range.upperBound
            guard valStart < tagLine.endIndex else { return nil }
            if tagLine[valStart] == "\"" {
                let innerStart = tagLine.index(after: valStart)
                if let closeQuote = tagLine[innerStart...].firstIndex(of: "\"") {
                    return String(tagLine[innerStart..<closeQuote])
                }
                return nil
            } else {
                var end = valStart
                while end < tagLine.endIndex {
                    let ch = tagLine[end]
                    if ch == "," || ch == " " || ch == "\t" || ch == "\r" || ch == "\n" { break }
                    end = tagLine.index(after: end)
                }
                return end > valStart ? String(tagLine[valStart..<end]) : nil
            }
        }
        return nil
    }

    static func parseByteRangeSpec(_ spec: String, rollingNextOffset: inout Int64) -> (offset: Int64, length: Int64)? {
        let parts = spec.trimmingCharacters(in: .whitespaces).split(separator: "@")
        guard let len = parts.first.flatMap({ Int64($0) }), len > 0 else { return nil }
        let off: Int64
        if parts.count >= 2, let explicit = Int64(parts[1]), explicit >= 0 {
            off = explicit
        } else {
            off = rollingNextOffset
        }
        rollingNextOffset = off + len
        return (off, len)
    }

    /// Parses raw pre-clean media sequence numbers keyed by resolved segment URL so stripped pre-roll ad segments
    /// never shift AES-128 implicit IV derivation (`BigEndian UInt128(rawMediaSequence)`).
    static func mapRawMediaSequences(in rawPlaylist: String, baseURL: URL?) -> [String: [UInt64]] {
        let lines = rawPlaylist.components(separatedBy: .newlines)
        var mediaSeq: UInt64 = 0
        var seqByURL: [String: [UInt64]] = [:]
        var curSeq: UInt64 = 0
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.uppercased().hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                let val = line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count).trimmingCharacters(in: .whitespaces)
                mediaSeq = UInt64(val) ?? 0
                curSeq = mediaSeq
                continue
            }
            if line.hasPrefix("#") { continue }
            let resolved: String
            if let baseURL, let abs = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                resolved = (MeineHLSResourceLoader.decodeOriginalURL(from: abs) ?? abs).absoluteString
            } else if let u = URL(string: line) {
                resolved = (MeineHLSResourceLoader.decodeOriginalURL(from: u) ?? u).absoluteString
            } else {
                resolved = line
            }
            seqByURL[resolved, default: []].append(curSeq)
            curSeq &+= 1
        }
        return seqByURL
    }

    static func buildTable(
        cleanedPlaylist: String,
        rawPreCleanPlaylist: String?,
        playlistURL: URL,
        baseURL: URL?,
        headers: [String: String],
        isAudioOnly: Bool = false,
        isSingleHighBitrateMuxed: Bool = false
    ) -> ResolvedHLSSegmentTable? {
        guard !HLSAdCleaner.isMasterPlaylist(cleanedPlaylist) else { return nil }
        let rawSeqMap: [String: [UInt64]] = rawPreCleanPlaylist.map { mapRawMediaSequences(in: $0, baseURL: baseURL ?? playlistURL) } ?? [:]
        var rawSeqConsumed: [String: Int] = [:]

        let lines = cleanedPlaylist.components(separatedBy: .newlines)
        var baseSeq: UInt64 = 0
        var fallbackSeq: UInt64 = 0
        var cleanCursor: Double = 0
        var pendingDur: Double = 0
        var pendingByteRange: (offset: Int64, length: Int64)? = nil
        var rollingOffset: Int64 = 0
        var mapRollingOffset: Int64 = 0
        var activeKeyMethod: String? = nil
        var activeKeyURL: URL? = nil
        var activeExplicitIV: Data? = nil
        var activeInitMapURL: URL? = nil
        var activeInitMapRange: (offset: Int64, length: Int64)? = nil
        var hasEndList = false
        var segments: [ResolvedHLSSegment] = []

        let effBase = baseURL ?? playlistURL

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper == "#EXT-X-ENDLIST" {
                hasEndList = true
                continue
            }
            if upper.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                let v = line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count).trimmingCharacters(in: .whitespaces)
                baseSeq = UInt64(v) ?? 0
                fallbackSeq = baseSeq
                continue
            }
            if upper.hasPrefix("#EXT-X-KEY:") {
                let method = parseAttribute("METHOD", in: line)?.uppercased()
                if method == nil || method == "NONE" {
                    activeKeyMethod = nil
                    activeKeyURL = nil
                    activeExplicitIV = nil
                } else {
                    activeKeyMethod = method
                    if let uriStr = parseAttribute("URI", in: line),
                       let resolved = URL(string: uriStr, relativeTo: effBase)?.absoluteURL {
                        activeKeyURL = MeineHLSResourceLoader.decodeOriginalURL(from: resolved) ?? resolved
                    }
                    if let ivStr = parseAttribute("IV", in: line) {
                        activeExplicitIV = parseHexIV(ivStr)
                    } else {
                        activeExplicitIV = nil
                    }
                }
                continue
            }
            if upper.hasPrefix("#EXT-X-MAP:") {
                if let uriStr = parseAttribute("URI", in: line),
                   let resolved = URL(string: uriStr, relativeTo: effBase)?.absoluteURL {
                    activeInitMapURL = MeineHLSResourceLoader.decodeOriginalURL(from: resolved) ?? resolved
                }
                if let brStr = parseAttribute("BYTERANGE", in: line) {
                    activeInitMapRange = parseByteRangeSpec(brStr, rollingNextOffset: &mapRollingOffset)
                } else {
                    activeInitMapRange = nil
                }
                continue
            }
            if upper.hasPrefix("#EXT-X-BYTERANGE:") {
                let spec = String(line.dropFirst("#EXT-X-BYTERANGE:".count))
                pendingByteRange = parseByteRangeSpec(spec, rollingNextOffset: &rollingOffset)
                continue
            }
            if upper.hasPrefix("#EXTINF:") {
                let valStr = line.dropFirst("#EXTINF:".count).split(separator: ",").first.map(String.init) ?? "0"
                pendingDur = max(0.05, Double(valStr.trimmingCharacters(in: .whitespaces)) ?? 2.0)
                continue
            }
            if line.hasPrefix("#") { continue }

            guard let rawSegURL = URL(string: line, relativeTo: effBase)?.absoluteURL else {
                pendingDur = 0
                pendingByteRange = nil
                continue
            }
            let realSegURL = MeineHLSResourceLoader.decodeOriginalURL(from: rawSegURL) ?? rawSegURL
            // Skip localhost loopback URLs — always build table from pre-relay direct HTTP(S) playlist!
            if realSegURL.host == "127.0.0.1" || realSegURL.host == "localhost" {
                pendingDur = 0
                pendingByteRange = nil
                continue
            }
            let urlKey = realSegURL.absoluteString
            let rawSeq: UInt64
            if let list = rawSeqMap[urlKey], !list.isEmpty {
                let used = rawSeqConsumed[urlKey, default: 0]
                rawSeq = list[min(used, list.count - 1)]
                rawSeqConsumed[urlKey] = used + 1
            } else {
                rawSeq = fallbackSeq
            }
            fallbackSeq &+= 1
            let dur = pendingDur > 0 ? pendingDur : 4.0
            segments.append(ResolvedHLSSegment(
                index: segments.count,
                cleanStart: cleanCursor,
                duration: dur,
                rawMediaSequence: rawSeq,
                url: realSegURL,
                byteRangeOffset: pendingByteRange?.offset,
                byteRangeLength: pendingByteRange?.length,
                keyMethod: activeKeyMethod,
                keyURL: activeKeyURL,
                explicitIV: activeExplicitIV,
                initMapURL: activeInitMapURL,
                initMapByteRangeOffset: activeInitMapRange?.offset,
                initMapByteRangeLength: activeInitMapRange?.length
            ))
            cleanCursor += dur
            pendingDur = 0
            pendingByteRange = nil
        }

        guard !segments.isEmpty else { return nil }
        var nextMap: [String: URL] = [:]
        nextMap.reserveCapacity(segments.count)
        if segments.count > 1 {
            for idx in 0..<(segments.count - 1) {
                let nextSeg = segments[idx + 1]
                if nextSeg.byteRangeLength == nil {
                    let curKey = segments[idx].url.absoluteString
                    if nextMap[curKey] == nil {
                        nextMap[curKey] = nextSeg.url
                    }
                }
            }
        }
        return ResolvedHLSSegmentTable(
            playlistURL: playlistURL,
            segments: segments,
            headers: headers,
            isVOD: hasEndList,
            isAudioOnly: isAudioOnly,
            isSingleHighBitrateMuxed: isSingleHighBitrateMuxed,
            updatedAt: Date(),
            nextSegmentByURL: nextMap
        )
    }

    /// Picks either a dedicated `#EXT-X-MEDIA:TYPE=AUDIO` rendition URI or the lowest-`BANDWIDTH` variant URI from a Master Playlist.
    static func pickLookaheadVariant(fromMaster raw: String, baseURL: URL) -> (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool)? {
        let lines = raw.components(separatedBy: .newlines)
        var defaultAudioURI: URL? = nil
        var anyAudioURI: URL? = nil
        var variants: [(bandwidth: Int, url: URL)] = []
        var pendingBW: Int? = nil

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("#EXT-X-MEDIA:") && upper.contains("TYPE=AUDIO") {
                if let uriStr = parseAttribute("URI", in: line),
                   let resolved = URL(string: uriStr, relativeTo: baseURL)?.absoluteURL {
                    let real = MeineHLSResourceLoader.decodeOriginalURL(from: resolved) ?? resolved
                    if upper.contains("DEFAULT=YES") {
                        defaultAudioURI = real
                    } else if anyAudioURI == nil {
                        anyAudioURI = real
                    }
                }
                continue
            }
            if upper.hasPrefix("#EXT-X-STREAM-INF:") {
                let bwStr = parseAttribute("AVERAGE-BANDWIDTH", in: line) ?? parseAttribute("BANDWIDTH", in: line) ?? "1500000"
                pendingBW = Int(bwStr) ?? 1_500_000
                continue
            }
            if let bw = pendingBW, !line.hasPrefix("#") {
                pendingBW = nil
                if let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    let real = MeineHLSResourceLoader.decodeOriginalURL(from: resolved) ?? resolved
                    variants.append((bw, real))
                }
            }
        }
        if let audioOnly = defaultAudioURI ?? anyAudioURI {
            return (audioOnly, true, false)
        }
        guard let lowest = variants.min(by: { $0.bandwidth < $1.bandwidth }) else { return nil }
        let singleHighMuxed = variants.count == 1 && lowest.bandwidth >= 2_500_000
        return (lowest.url, false, singleHighMuxed)
    }

    /// Selects the optimal startup video variant from a Master Playlist (highest bandwidth `<= maxBitrate`, else lowest video variant)
    /// so initial Variant `.m3u8`, AES-128 key, and leading segments can be prewarmed in parallel before `AVPlayer` mounts.
    static func pickInitialVideoVariant(fromMaster raw: String, baseURL: URL, maxBitrate: Int = 4_800_000) -> URL? {
        let lines = raw.components(separatedBy: .newlines)
        var variants: [(bandwidth: Int, isAudioOnlyCodec: Bool, url: URL)] = []
        var pendingInfo: (bw: Int, audioOnly: Bool)? = nil

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("#EXT-X-STREAM-INF:") {
                let bwStr = parseAttribute("AVERAGE-BANDWIDTH", in: line) ?? parseAttribute("BANDWIDTH", in: line) ?? "2000000"
                let bw = Int(bwStr) ?? 2_000_000
                let codecs = (parseAttribute("CODECS", in: line) ?? "").lowercased()
                let hasAudioCodec = codecs.contains("mp4a") || codecs.contains("ac-3") || codecs.contains("ec-3") || codecs.contains("opus")
                let hasVideoCodec = codecs.contains("avc1") || codecs.contains("hvc1") || codecs.contains("hev1") || codecs.contains("av01") || codecs.contains("vp09")
                pendingInfo = (bw, hasAudioCodec && !hasVideoCodec)
                continue
            }
            if let info = pendingInfo, !line.hasPrefix("#") {
                pendingInfo = nil
                if let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                    let real = MeineHLSResourceLoader.decodeOriginalURL(from: resolved) ?? resolved
                    variants.append((info.bw, info.audioOnly, real))
                }
            }
        }
        let videoVariants = variants.filter { !$0.isAudioOnlyCodec }
        let pool = videoVariants.isEmpty ? variants : videoVariants
        guard !pool.isEmpty else { return nil }
        let underCap = pool.filter { $0.bandwidth <= maxBitrate }
        if let best = underCap.max(by: { $0.bandwidth < $1.bandwidth }) {
            return best.url
        }
        return pool.min(by: { $0.bandwidth < $1.bandwidth })?.url
    }
}

/// Persistent 400 MB LRU disk cache for Shorts VOD HLS segments (`Library/Caches/MeineShortsHLSCache/`, 24h TTL).
/// Stores raw segment bytes unmodified (preserving AES-128 / SAMPLE-AES CBC alignment) keyed by canonical URL (ephemeral auth params stripped).
final class ShortsHLSDiskCache: @unchecked Sendable {
    static let shared = ShortsHLSDiskCache()
    static let maxDiskBytes: Int64 = 400 * 1024 * 1024
    static let ttlSeconds: TimeInterval = 24 * 3600
    private static let maxPendingWriteBytes: Int = 64 * 1024 * 1024

    private struct PendingEntry {
        let token: UUID
        let data: Data
        let contentType: String?
        let fetchedAt: Date
    }

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "app.meine.shorts.hls.disk", qos: .utility)
    private var pendingWrites: [String: PendingEntry] = [:]
    private var pendingBytes: Int = 0
    private var writesSincePrune: Int = 0
    private let folderURL: URL

    init(folderURL: URL? = nil) {
        if let folderURL {
            self.folderURL = folderURL
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.folderURL = base.appendingPathComponent("MeineShortsHLSCache", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: self.folderURL, withIntermediateDirectories: true)
    }

    private static func hashKey(_ canonicalKey: String) -> String {
        let digest = SHA256.hash(data: Data(canonicalKey.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func segURL(for hash: String) -> URL {
        folderURL.appendingPathComponent("\(hash).seg")
    }

    private func metaURL(for hash: String) -> URL {
        folderURL.appendingPathComponent("\(hash).meta")
    }

    func contains(canonicalKey: String) -> Bool {
        let hash = Self.hashKey(canonicalKey)
        let now = Date()
        let inPending: Bool? = lock.withLock {
            guard let p = pendingWrites[hash] else { return nil }
            if now.timeIntervalSince(p.fetchedAt) <= Self.ttlSeconds {
                return true
            }
            pendingBytes = max(0, pendingBytes - p.data.count)
            pendingWrites.removeValue(forKey: hash)
            return false
        }
        if let inPending { return inPending }

        let sURL = segURL(for: hash)
        let mURL = metaURL(for: hash)
        guard FileManager.default.fileExists(atPath: sURL.path),
              let metaText = try? String(contentsOf: mURL, encoding: .utf8),
              let firstLine = metaText.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first,
              let epoch = TimeInterval(firstLine.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return now.timeIntervalSince1970 - epoch <= Self.ttlSeconds
    }

    func read(canonicalKey: String) -> (data: Data, contentType: String?, fetchedAt: Date)? {
        let hash = Self.hashKey(canonicalKey)
        let now = Date()
        let pendingHit: (data: Data, contentType: String?, fetchedAt: Date)? = lock.withLock {
            guard let p = pendingWrites[hash] else { return nil }
            if now.timeIntervalSince(p.fetchedAt) <= Self.ttlSeconds {
                return (p.data, p.contentType, p.fetchedAt)
            }
            pendingBytes = max(0, pendingBytes - p.data.count)
            pendingWrites.removeValue(forKey: hash)
            return nil
        }
        if let pendingHit { return pendingHit }

        let sURL = segURL(for: hash)
        let mURL = metaURL(for: hash)
        guard let metaText = try? String(contentsOf: mURL, encoding: .utf8),
              let data = try? Data(contentsOf: sURL),
              !data.isEmpty else {
            return nil
        }
        let parts = metaText.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first,
              let epoch = TimeInterval(first.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        if now.timeIntervalSince1970 - epoch > Self.ttlSeconds {
            ioQueue.async { [weak self] in
                guard let self else { return }
                try? FileManager.default.removeItem(at: sURL)
                try? FileManager.default.removeItem(at: mURL)
                _ = self
            }
            return nil
        }
        let ctRaw = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let ct = ctRaw.isEmpty ? nil : ctRaw
        ioQueue.async {
            var mutableURL = sURL
            var rv = URLResourceValues()
            rv.contentModificationDate = now
            try? mutableURL.setResourceValues(rv)
        }
        return (data, ct, Date(timeIntervalSince1970: epoch))
    }

    func writeAsync(canonicalKey: String, data: Data, contentType: String?, fetchedAt: Date = Date()) {
        guard !data.isEmpty, Int64(data.count) <= Self.maxDiskBytes else { return }
        let hash = Self.hashKey(canonicalKey)
        let token = UUID()
        lock.withLock {
            if let old = pendingWrites.removeValue(forKey: hash) {
                pendingBytes = max(0, pendingBytes - old.data.count)
            }
            if pendingBytes + data.count <= Self.maxPendingWriteBytes {
                pendingWrites[hash] = PendingEntry(token: token, data: data, contentType: contentType, fetchedAt: fetchedAt)
                pendingBytes += data.count
            }
        }
        ioQueue.async { [weak self] in
            guard let self else { return }
            let fm = FileManager.default
            if !fm.fileExists(atPath: self.folderURL.path) {
                try? fm.createDirectory(at: self.folderURL, withIntermediateDirectories: true)
            }
            let sURL = self.segURL(for: hash)
            let mURL = self.metaURL(for: hash)
            let metaPayload = "\(fetchedAt.timeIntervalSince1970)\n\(contentType ?? "")"
            try? data.write(to: sURL, options: .atomic)
            try? metaPayload.write(to: mURL, atomically: true, encoding: .utf8)
            self.lock.withLock {
                if let cur = self.pendingWrites[hash], cur.token == token {
                    self.pendingBytes = max(0, self.pendingBytes - cur.data.count)
                    self.pendingWrites.removeValue(forKey: hash)
                }
            }
            self.writesSincePrune += 1
            if self.writesSincePrune >= 16 {
                self.writesSincePrune = 0
                self.pruneOnQueue()
            }
        }
    }

    func clear() {
        lock.withLock {
            pendingWrites.removeAll()
            pendingBytes = 0
        }
        ioQueue.sync {
            let fm = FileManager.default
            try? fm.removeItem(at: folderURL)
            try? fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
            writesSincePrune = 0
        }
    }

    private func pruneOnQueue() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: keys) else { return }
        let nowEpoch = Date().timeIntervalSince1970

        struct Pair {
            var seg: URL?
            var meta: URL?
            var size: Int64 = 0
            var modified: Date = .distantPast
            var expired: Bool = false
        }

        var pairs: [String: Pair] = [:]
        var totalBytes: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: Set(keys)), vals.isRegularFile == true else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            let mod = vals.contentModificationDate ?? .distantPast
            let ext = u.pathExtension
            let stem = u.deletingPathExtension().lastPathComponent
            var rec = pairs[stem] ?? Pair()
            if ext == "seg" {
                rec.seg = u
                rec.modified = max(rec.modified, mod)
            } else if ext == "meta" {
                rec.meta = u
                if let text = try? String(contentsOf: u, encoding: .utf8),
                   let first = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first,
                   let epoch = TimeInterval(first.trimmingCharacters(in: .whitespacesAndNewlines)),
                   nowEpoch - epoch > Self.ttlSeconds {
                    rec.expired = true
                }
            }
            rec.size += sz
            totalBytes += sz
            pairs[stem] = rec
        }

        var survivors: [Pair] = []
        survivors.reserveCapacity(pairs.count)
        for rec in pairs.values {
            if rec.expired || rec.seg == nil || rec.meta == nil {
                if let s = rec.seg { try? fm.removeItem(at: s) }
                if let m = rec.meta { try? fm.removeItem(at: m) }
                totalBytes = max(0, totalBytes - rec.size)
            } else {
                survivors.append(rec)
            }
        }

        guard totalBytes > Self.maxDiskBytes else { return }
        let target = Int64(Double(Self.maxDiskBytes) * 0.80)
        for rec in survivors.sorted(by: { $0.modified < $1.modified }) {
            guard totalBytes > target else { break }
            if let s = rec.seg { try? fm.removeItem(at: s) }
            if let m = rec.meta { try? fm.removeItem(at: m) }
            totalBytes = max(0, totalBytes - rec.size)
        }
    }
}

/// Bounded in-memory hot cache for HLS AES-128 keys and leading / `N+1` lookahead media segments,
/// paired with `ShortsHLSDiskCache` (400 MB LRU, 24h TTL) for opt-in Shorts VOD replay persistence.
/// RAM tier caps at 64 segments / 64 MB; thermal pressure trims RAM only without wiping disk replay entries.
final class HLSHotSegmentCache: @unchecked Sendable {
    static let shared = HLSHotSegmentCache()

    struct CachedSegment: Sendable {
        let data: Data
        let contentType: String?
        let fetchedAt: Date
    }

    enum SegmentLookup: Sendable {
        case cached(CachedSegment)
        case inFlight(Task<CachedSegment?, Never>)
    }

    static let maxSegments = 64
    static let maxTotalBytes = 64 * 1024 * 1024
    static let maxSingleSegmentBytes = 16 * 1024 * 1024
    static let segmentTTL: TimeInterval = 90.0
    static let keyTTL: TimeInterval = 600.0
    static let maxKeys = 64

    private static let ephemeralQueryParams: Set<String> = [
        "auth_key", "token", "sign", "sig", "signature",
        "expires", "expire", "exp", "e",
        "hdnts", "policy", "timestamp", "ts",
        "key", "auth", "st", "h", "t", "md5"
    ]

    /// Canonicalizes an HLS segment URL by stripping ephemeral signed query params while keeping
    /// non-auth identity params (`u`, `id`, `seg`, `index`, `range`, `url`, etc.) intact and deterministically ordered.
    static func canonicalSegmentKey(for url: URL) -> String {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        comps.scheme = comps.scheme?.lowercased()
        comps.host = comps.host?.lowercased()
        comps.fragment = nil
        if let items = comps.percentEncodedQueryItems, !items.isEmpty {
            let kept = items
                .filter { item in
                    let decodedName = (item.name.removingPercentEncoding ?? item.name).lowercased()
                    return !ephemeralQueryParams.contains(decodedName)
                }
                .sorted { lhs, rhs in
                    if lhs.name != rhs.name { return lhs.name < rhs.name }
                    return (lhs.value ?? "") < (rhs.value ?? "")
                }
            comps.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        } else {
            comps.percentEncodedQueryItems = nil
        }
        return comps.string ?? url.absoluteString
    }

    private let lock = NSLock()
    private var segments: [String: CachedSegment] = [:]
    private var lruOrder: [String] = []
    private var totalBytes: Int = 0
    private var inFlightSegments: [String: Task<CachedSegment?, Never>] = [:]
    private var inFlightPersistKeys: Set<String> = []

    private var keyCache: [String: (data: Data, fetchedAt: Date)] = [:]
    private var inFlightKeys: [String: Task<Data?, Never>] = [:]

    private var _session: URLSession?
    private var session: URLSession {
        lock.withLock {
            if let existing = _session { return existing }
            let created = Self.makeSession()
            _session = created
            return created
        }
    }

    private static func makeSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.httpShouldUsePipelining = true
        cfg.allowsExpensiveNetworkAccess = true
        cfg.allowsConstrainedNetworkAccess = true
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.waitsForConnectivity = false
        MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }

    private static let defaultSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private init() {
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            guard let self else { return }
            let old: URLSession? = self.lock.withLock {
                let prev = self._session
                self._session = nil
                return prev
            }
            MeineNetwork.retireSessionGracefully(old)
        }
    }

    // MARK: - AES-128 Key Cache

    func cachedKeySync(for url: URL) -> Data? {
        let key = url.absoluteString
        let now = Date()
        return lock.withLock {
            guard let hit = keyCache[key] else { return nil }
            if now.timeIntervalSince(hit.fetchedAt) > Self.keyTTL {
                keyCache.removeValue(forKey: key)
                return nil
            }
            return hit.data
        }
    }

    func fetchOrCachedKey(url: URL) async -> Data? {
        let key = url.absoluteString
        let now = Date()
        enum KeyState {
            case hit(Data)
            case join(Task<Data?, Never>)
            case start(Task<Data?, Never>)
        }
        let state: KeyState = lock.withLock {
            if let hit = keyCache[key], now.timeIntervalSince(hit.fetchedAt) <= Self.keyTTL {
                return .hit(hit.data)
            }
            if let existing = inFlightKeys[key] {
                return .join(existing)
            }
            let task = Task.detached(priority: .userInitiated) { [weak self] () -> Data? in
                guard let self else { return nil }
                var req = URLRequest(url: url)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                req.timeoutInterval = 10
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                MeineFastCDN.applyFastTransport(to: &req)
                if req.value(forHTTPHeaderField: "User-Agent") == nil {
                    req.setValue(Self.defaultSafariUA, forHTTPHeaderField: "User-Agent")
                }
                defer {
                    self.lock.withLock {
                        _ = self.inFlightKeys.removeValue(forKey: key)
                    }
                }
                guard let (data, resp) = try? await self.session.data(for: req),
                      let http = resp as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      !data.isEmpty,
                      data.count <= 4096 else {
                    return nil
                }
                self.lock.withLock {
                    if self.keyCache.count >= Self.maxKeys {
                        let keep = self.keyCache.sorted { $0.value.fetchedAt > $1.value.fetchedAt }.prefix(Self.maxKeys / 2)
                        var pruned: [String: (data: Data, fetchedAt: Date)] = [:]
                        for (k, v) in keep { pruned[k] = v }
                        self.keyCache = pruned
                    }
                    self.keyCache[key] = (data, Date())
                }
                return data
            }
            inFlightKeys[key] = task
            return .start(task)
        }
        switch state {
        case .hit(let data): return data
        case .join(let task), .start(let task): return await task.value
        }
    }

    func prewarmKey(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        if cachedKeySync(for: url) != nil { return }
        Task.detached(priority: .userInitiated) {
            _ = await self.fetchOrCachedKey(url: url)
        }
    }

    // MARK: - Hot Segment Cache (RAM + Opt-In Disk Tier)

    func hasCachedOrDiskSegment(for url: URL) -> Bool {
        let key = url.absoluteString
        let now = Date()
        let inRAM: Bool = lock.withLock {
            if let hit = segments[key], now.timeIntervalSince(hit.fetchedAt) <= Self.segmentTTL {
                return true
            }
            return inFlightSegments[key] != nil
        }
        if inRAM { return true }
        return ShortsHLSDiskCache.shared.contains(canonicalKey: Self.canonicalSegmentKey(for: url))
    }

    func segment(for url: URL, checkDisk: Bool = true) -> CachedSegment? {
        let key = url.absoluteString
        let now = Date()
        let ramHit: CachedSegment? = lock.withLock {
            if let hit = segments[key] {
                if now.timeIntervalSince(hit.fetchedAt) <= Self.segmentTTL {
                    if let idx = lruOrder.firstIndex(of: key) {
                        lruOrder.remove(at: idx)
                    }
                    lruOrder.append(key)
                    return hit
                } else {
                    segments.removeValue(forKey: key)
                    totalBytes = max(0, totalBytes - hit.data.count)
                    lruOrder.removeAll { $0 == key }
                }
            }
            return nil
        }
        if let ramHit { return ramHit }
        guard checkDisk else { return nil }
        let canon = Self.canonicalSegmentKey(for: url)
        guard let diskHit = ShortsHLSDiskCache.shared.read(canonicalKey: canon) else { return nil }
        let promoted = CachedSegment(data: diskHit.data, contentType: diskHit.contentType, fetchedAt: now)
        storeEntry(key: key, entry: promoted)
        return promoted
    }

    func lookupCachedOrInFlight(for url: URL, checkDisk: Bool = true) -> SegmentLookup? {
        let key = url.absoluteString
        let now = Date()
        let ramOrInFlight: SegmentLookup? = lock.withLock {
            if let hit = segments[key] {
                if now.timeIntervalSince(hit.fetchedAt) <= Self.segmentTTL {
                    if let idx = lruOrder.firstIndex(of: key) {
                        lruOrder.remove(at: idx)
                    }
                    lruOrder.append(key)
                    return .cached(hit)
                } else {
                    segments.removeValue(forKey: key)
                    totalBytes = max(0, totalBytes - hit.data.count)
                    lruOrder.removeAll { $0 == key }
                }
            }
            if let task = inFlightSegments[key] {
                return .inFlight(task)
            }
            return nil
        }
        if let ramOrInFlight { return ramOrInFlight }
        guard checkDisk else { return nil }
        let canon = Self.canonicalSegmentKey(for: url)
        guard let diskHit = ShortsHLSDiskCache.shared.read(canonicalKey: canon) else { return nil }
        let promoted = CachedSegment(data: diskHit.data, contentType: diskHit.contentType, fetchedAt: now)
        storeEntry(key: key, entry: promoted)
        return .cached(promoted)
    }

    func prewarmSegment(url: URL, allowInLowPowerMode: Bool = false, persistToDisk: Bool = false) {
        if ThermalGovernor.currentTier == .critical { return }
        if !allowInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        let host = url.host?.lowercased() ?? ""
        if host == "127.0.0.1" || host == "localhost" { return }
        let key = url.absoluteString
        let canonKey = Self.canonicalSegmentKey(for: url)
        let now = Date()

        lock.lock()
        if let hit = segments[key], now.timeIntervalSince(hit.fetchedAt) <= Self.segmentTTL {
            lock.unlock()
            if persistToDisk && !ShortsHLSDiskCache.shared.contains(canonicalKey: canonKey) {
                ShortsHLSDiskCache.shared.writeAsync(canonicalKey: canonKey, data: hit.data, contentType: hit.contentType, fetchedAt: hit.fetchedAt)
            }
            return
        }
        if inFlightSegments[key] != nil {
            if persistToDisk { inFlightPersistKeys.insert(key) }
            lock.unlock()
            return
        }
        if inFlightSegments.count >= 8 {
            lock.unlock()
            return
        }
        lock.unlock()

        if persistToDisk && ShortsHLSDiskCache.shared.contains(canonicalKey: canonKey) {
            return
        }

        lock.lock()
        if inFlightSegments[key] != nil || inFlightSegments.count >= 8 {
            if persistToDisk && inFlightSegments[key] != nil { inFlightPersistKeys.insert(key) }
            lock.unlock()
            return
        }
        if persistToDisk { inFlightPersistKeys.insert(key) }
        let task = Task.detached(priority: .userInitiated) { [weak self] () -> CachedSegment? in
            guard let self else { return nil }
            defer {
                self.lock.withLock {
                    _ = self.inFlightSegments.removeValue(forKey: key)
                    self.inFlightPersistKeys.remove(key)
                }
            }
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 12
            req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            MeineFastCDN.applyFastTransport(to: &req)
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(Self.defaultSafariUA, forHTTPHeaderField: "User-Agent")
            }
            guard let (data, resp) = try? await self.session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  http.statusCode == 200,
                  http.value(forHTTPHeaderField: "Content-Range") == nil,
                  data.count >= 188,
                  data.count <= Self.maxSingleSegmentBytes else {
                return nil
            }
            let ct = http.value(forHTTPHeaderField: "Content-Type")
            if Self.looksLikeHTMLErrorPayload(data: data, contentType: ct) {
                return nil
            }
            let entry = CachedSegment(data: data, contentType: ct, fetchedAt: Date())
            self.storeEntry(key: key, entry: entry)
            let shouldPersist: Bool = persistToDisk || self.lock.withLock { self.inFlightPersistKeys.contains(key) }
            if shouldPersist {
                ShortsHLSDiskCache.shared.writeAsync(canonicalKey: canonKey, data: data, contentType: ct, fetchedAt: entry.fetchedAt)
            }
            return entry
        }
        inFlightSegments[key] = task
        lock.unlock()
    }

    func storeSegmentDirect(url: URL, data: Data, contentType: String? = "video/mp2t", persistToDisk: Bool = false) {
        guard !data.isEmpty, data.count <= Self.maxSingleSegmentBytes else { return }
        let entry = CachedSegment(data: data, contentType: contentType, fetchedAt: Date())
        storeEntry(key: url.absoluteString, entry: entry)
        if persistToDisk {
            ShortsHLSDiskCache.shared.writeAsync(
                canonicalKey: Self.canonicalSegmentKey(for: url),
                data: data,
                contentType: contentType,
                fetchedAt: entry.fetchedAt
            )
        }
    }

    var cachedSegmentCount: Int {
        lock.withLock { segments.count }
    }

    var cachedTotalBytes: Int {
        lock.withLock { totalBytes }
    }

    private func storeEntry(key: String, entry: CachedSegment) {
        lock.withLock {
            let now = Date()
            // Evict expired first
            let expiredKeys = segments.compactMap { k, v in
                now.timeIntervalSince(v.fetchedAt) > Self.segmentTTL ? k : nil
            }
            for ek in expiredKeys {
                if let removed = segments.removeValue(forKey: ek) {
                    totalBytes = max(0, totalBytes - removed.data.count)
                }
                lruOrder.removeAll { $0 == ek }
            }
            if let old = segments.removeValue(forKey: key) {
                totalBytes = max(0, totalBytes - old.data.count)
                lruOrder.removeAll { $0 == key }
            }
            segments[key] = entry
            totalBytes += entry.data.count
            lruOrder.append(key)

            while (segments.count > Self.maxSegments || totalBytes > Self.maxTotalBytes), !lruOrder.isEmpty {
                let oldestKey = lruOrder.removeFirst()
                if let removed = segments.removeValue(forKey: oldestKey) {
                    totalBytes = max(0, totalBytes - removed.data.count)
                }
            }
        }
    }

    /// Trims ONLY the in-memory RAM tier under thermal pressure; persistent disk replay entries stay intact.
    func trimForThermalPressure(keepMaxSegments: Int = 2) {
        let cap = max(0, keepMaxSegments)
        lock.withLock {
            while segments.count > cap, !lruOrder.isEmpty {
                let oldestKey = lruOrder.removeFirst()
                if let removed = segments.removeValue(forKey: oldestKey) {
                    totalBytes = max(0, totalBytes - removed.data.count)
                }
            }
            if cap == 0 {
                segments.removeAll()
                lruOrder.removeAll()
                totalBytes = 0
            }
        }
    }

    func clear(includeDisk: Bool = true) {
        let tasksToCancel: ([Task<CachedSegment?, Never>], [Task<Data?, Never>]) = lock.withLock {
            let segTasks = Array(inFlightSegments.values)
            let kTasks = Array(inFlightKeys.values)
            inFlightSegments.removeAll()
            inFlightPersistKeys.removeAll()
            inFlightKeys.removeAll()
            segments.removeAll()
            lruOrder.removeAll()
            totalBytes = 0
            keyCache.removeAll()
            return (segTasks, kTasks)
        }
        for t in tasksToCancel.0 { t.cancel() }
        for t in tasksToCancel.1 { t.cancel() }
        if includeDisk {
            ShortsHLSDiskCache.shared.clear()
        }
    }

    private static func looksLikeHTMLErrorPayload(data: Data, contentType: String?) -> Bool {
        if let ct = contentType?.lowercased(), ct.contains("text/html") || ct.contains("application/xhtml") {
            // Only reject as HTML if it does NOT contain disguised MPEG-TS sync bytes!
            if LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: data) == nil {
                return true
            }
        }
        let headCount = min(data.count, 256)
        if let prefix = String(data: data.prefix(headCount), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           (prefix.hasPrefix("<!doctype html") || prefix.hasPrefix("<html")) {
            if LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: data) == nil {
                return true
            }
        }
        return false
    }
}

final class MeineHLSResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let shared = MeineHLSResourceLoader()

    private final class LoadingRequestBox: @unchecked Sendable {
        let request: AVAssetResourceLoadingRequest
        init(_ request: AVAssetResourceLoadingRequest) { self.request = request }
    }

    private struct InlinePlaylistEntry {
        var body: String
        var baseURL: URL?
        var headers: [String: String]
        var forceSegmentProxy: Bool
        var isSyntheticSingleVariantWrapper: Bool
        var wrappedChildInlineID: String?
        var touchedAt: Date
        var cacheSegmentsToDisk: Bool = false
    }

    let loaderQueue = DispatchQueue(label: "app.meine.hls.resourceloader", qos: .userInitiated)
    private let stateLock = NSLock()
    private var activeTasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var inlinePlaylists: [String: InlinePlaylistEntry] = [:]
    private var prefetchedRootMediaPlaylists: [String: (rawText: String, effectiveBase: URL, fetchedAt: Date)] = [:]
    private var vodManifestCache: [String: (rawText: String, effectiveBase: URL, fetchedAt: Date)] = [:]
    private var inFlightPlaylistFetches: [String: Task<(rawText: String, effectiveBase: URL)?, Never>] = [:]
    private var cleanAdsPreferenceByURL: [String: Bool] = [:]
    private var cacheSegmentsPreferenceByURL: [String: Bool] = [:]
    private var learnedSignaturesByHost: [String: Set<String>] = [:]
    private var statsByPlaylist: [String: (segments: Int, seconds: Double)] = [:]
    private var segmentTablesByURL: [String: ResolvedHLSSegmentTable] = [:]
    private var preferredLookaheadByMasterURL: [String: (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool)] = [:]
    private var hlsSkipMarkersByURL: [String: SourceSkipMarkerSpan] = [:]
    private var latestSegmentTableKey: String? = nil

    private override init() {
        super.init()
        if let saved = UserDefaults.standard.dictionary(forKey: "meine.hls.ad.sigs") as? [String: [String]] {
            for (k, v) in saved { learnedSignaturesByHost[k] = Set(v) }
        }
    }

    func recordHLSSkipMarkers(from playlist: String, primaryURL: URL?, aliasKeys: [String] = []) {
        guard let parsed = SourceSkipMarkerParser.parseHLSDateRanges(playlist), !parsed.isEmpty else { return }
        var keys: [String] = []
        if let p = primaryURL?.absoluteString, !p.isEmpty { keys.append(p) }
        for a in aliasKeys where !a.isEmpty && !keys.contains(a) {
            keys.append(a)
        }
        guard !keys.isEmpty else { return }
        stateLock.withLock {
            if hlsSkipMarkersByURL.count > 64 {
                hlsSkipMarkersByURL.removeAll(keepingCapacity: true)
            }
            for key in keys {
                if let existing = hlsSkipMarkersByURL[key] {
                    hlsSkipMarkersByURL[key] = SourceSkipMarkerSpan(
                        introStart: parsed.introStart ?? existing.introStart,
                        introEnd: parsed.introEnd ?? existing.introEnd,
                        outroStart: parsed.outroStart ?? existing.outroStart,
                        outroEnd: parsed.outroEnd ?? existing.outroEnd
                    )
                } else {
                    hlsSkipMarkersByURL[key] = parsed
                }
            }
        }
    }

    func hlsSkipMarkers(forStreamURL url: URL?) -> SourceSkipMarkerSpan? {
        guard let url else { return nil }
        let rawKey = url.absoluteString
        let decodedCustom = Self.decodeOriginalURL(from: url)?.absoluteString
        let decodedHLSProxy = LocalHLSProxyServer.decodeUpstreamURL(from: url)?.absoluteString
        let decodedMediaProxy = LocalMediaHeaderProxy.decodeUpstreamURL(from: url)?.absoluteString
        return stateLock.withLock {
            if let hit = hlsSkipMarkersByURL[rawKey] { return hit }
            if let k = decodedCustom, let hit = hlsSkipMarkersByURL[k] { return hit }
            if let k = decodedHLSProxy, let hit = hlsSkipMarkersByURL[k] { return hit }
            if let k = decodedMediaProxy, let hit = hlsSkipMarkersByURL[k] { return hit }
            var choiceURL: URL? = preferredLookaheadByMasterURL[rawKey]?.url
            if choiceURL == nil, let k = decodedCustom {
                choiceURL = preferredLookaheadByMasterURL[k]?.url
            }
            if choiceURL == nil, let k = decodedHLSProxy {
                choiceURL = preferredLookaheadByMasterURL[k]?.url
            }
            if let cKey = choiceURL?.absoluteString, let hit = hlsSkipMarkersByURL[cKey] {
                return hit
            }
            return nil
        }
    }

    func recordSegmentTable(_ table: ResolvedHLSSegmentTable, aliasKeys: [String] = []) {
        stateLock.withLock {
            if segmentTablesByURL.count > 24 {
                let keep = segmentTablesByURL.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(12)
                var pruned: [String: ResolvedHLSSegmentTable] = [:]
                for (k, v) in keep { pruned[k] = v }
                segmentTablesByURL = pruned
            }
            let primaryKey = table.playlistURL.absoluteString
            segmentTablesByURL[primaryKey] = table
            for alias in aliasKeys where !alias.isEmpty {
                segmentTablesByURL[alias] = table
            }
            latestSegmentTableKey = primaryKey
        }
    }

    func recordMasterLookaheadChoice(masterURL: URL, choice: (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool), aliasKeys: [String] = []) {
        stateLock.withLock {
            if preferredLookaheadByMasterURL.count > 24 {
                preferredLookaheadByMasterURL.removeAll(keepingCapacity: true)
            }
            preferredLookaheadByMasterURL[masterURL.absoluteString] = choice
            for alias in aliasKeys where !alias.isEmpty {
                preferredLookaheadByMasterURL[alias] = choice
            }
        }
    }

    func segmentTable(forStreamURL url: URL?) -> ResolvedHLSSegmentTable? {
        stateLock.withLock {
            guard let url else { return nil }
            let rawKey = url.absoluteString
            if let direct = segmentTablesByURL[rawKey] { return direct }
            if let decoded = Self.decodeOriginalURL(from: url), let hit = segmentTablesByURL[decoded.absoluteString] {
                return hit
            }
            if let choice = preferredLookaheadByMasterURL[rawKey] ?? Self.decodeOriginalURL(from: url).flatMap({ preferredLookaheadByMasterURL[$0.absoluteString] }),
               let hit = segmentTablesByURL[choice.url.absoluteString] {
                return hit
            }
            return nil
        }
    }

    func preferredLookaheadChoice(forStreamURL url: URL) -> (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool)? {
        stateLock.withLock {
            if let direct = preferredLookaheadByMasterURL[url.absoluteString] { return direct }
            if let decoded = Self.decodeOriginalURL(from: url), let hit = preferredLookaheadByMasterURL[decoded.absoluteString] {
                return hit
            }
            return nil
        }
    }

    func currentStats() -> (segments: Int, seconds: Double) {
        stateLock.withLock {
            statsByPlaylist.values.max(by: { $0.seconds < $1.seconds }) ?? (0, 0)
        }
    }

    func resetStats() {
        stateLock.withLock { statsByPlaylist.removeAll() }
    }

    static func isCustomHLSScheme(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "meine-hls" || scheme == "meine-hlss"
            || scheme == "meine-hls-var" || scheme == "meine-hlss-var"
            || scheme == "meine-hls-scrub" || scheme == "meine-hlss-scrub"
            || scheme == "meine-hls-scrub-var" || scheme == "meine-hlss-scrub-var"
            || scheme == "meine-hls-inline" || scheme == "meine-hls-inline-scrub"
            || scheme == "meine-key" || scheme == "meine-keys"
    }

    static func customPlaylistURL(for upstream: URL, isScrub: Bool = false) -> URL? {
        guard let scheme = upstream.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        var comps = URLComponents(url: upstream, resolvingAgainstBaseURL: false)
        if isScrub {
            comps?.scheme = (scheme == "https") ? "meine-hlss-scrub" : "meine-hls-scrub"
        } else {
            comps?.scheme = (scheme == "https") ? "meine-hlss" : "meine-hls"
        }
        return comps?.url
    }

    static func customVariantPlaylistURL(for upstream: URL, isScrub: Bool = false) -> URL? {
        guard let scheme = upstream.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        var comps = URLComponents(url: upstream, resolvingAgainstBaseURL: false)
        if isScrub {
            comps?.scheme = (scheme == "https") ? "meine-hlss-scrub-var" : "meine-hls-scrub-var"
        } else {
            comps?.scheme = (scheme == "https") ? "meine-hlss-var" : "meine-hls-var"
        }
        return comps?.url
    }

    static func customKeyURL(for upstream: URL) -> URL? {
        guard let scheme = upstream.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        var comps = URLComponents(url: upstream, resolvingAgainstBaseURL: false)
        comps?.scheme = (scheme == "https") ? "meine-keys" : "meine-key"
        return comps?.url
    }

    static func decodeOriginalURL(from customURL: URL) -> URL? {
        guard let scheme = customURL.scheme?.lowercased() else { return nil }
        let targetScheme: String
        switch scheme {
        case "meine-hls", "meine-hls-var", "meine-hls-scrub", "meine-hls-scrub-var", "meine-key": targetScheme = "http"
        case "meine-hlss", "meine-hlss-var", "meine-hlss-scrub", "meine-hlss-scrub-var", "meine-keys": targetScheme = "https"
        default: return nil
        }
        var comps = URLComponents(url: customURL, resolvingAgainstBaseURL: false)
        comps?.scheme = targetScheme
        return comps?.url
    }

    static func isPreSignedStorageURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let query = (url.query ?? "").lowercased()
        if query.contains("x-amz-signature=") || query.contains("x-goog-signature=")
            || (query.contains("sig=") && query.contains("sv=")) {
            return true
        }
        return host.contains("r2.cloudflarestorage.com")
            || host.contains(".amazonaws.com")
            || host.contains("storage.googleapis.com")
    }

    /// Filters headers for `AVURLAssetHTTPHeaderFieldsKey` so segment requests stay clean & never fail pre-signed S3/R2/GCS validation.
    static func segmentSafeHeaders(from raw: [String: String], for url: URL) -> [String: String] {
        let stripAuth = isPreSignedStorageURL(url)
        var out: [String: String] = [:]
        for (k, v) in raw where !v.isEmpty {
            let lk = k.lowercased()
            if lk == "custom-js" || lk == "sniffer" || lk == "cookie" || lk == "host" || lk == "content-length" {
                continue
            }
            if stripAuth && lk == "authorization" {
                continue
            }
            out[k] = v
        }
        if !out.keys.contains(where: { $0.lowercased() == "user-agent" }) {
            out["User-Agent"] = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        }
        return out
    }

    private static func ensureEndListOnStaticMediaPlaylist(_ raw: String) -> String {
        guard !HLSAdCleaner.isMasterPlaylist(raw) else { return raw }
        if raw.uppercased().contains("#EXT-X-ENDLIST") { return raw }
        return raw.hasSuffix("\n") ? (raw + "#EXT-X-ENDLIST\n") : (raw + "\n#EXT-X-ENDLIST\n")
    }

    /// Registers an inline `#EXTM3U` payload in-process (zero socket startup, background-PiP-proof!).
    /// When `wrapAsMasterRoot == true` and `rawM3U8` is a bare Media Playlist (no `#EXT-X-STREAM-INF`), wraps it in a
    /// 1-variant synthetic Master Playlist so iOS `AVAssetResourceLoaderDelegate` NEVER throws `CoreMediaErrorDomain -12642`.
    func registerInlinePlaylist(_ rawM3U8: String, baseURL: URL?, headers: [String: String], wrapAsMasterRoot: Bool = true) -> URL? {
        guard rawM3U8.contains("#EXTM3U") else { return nil }
        let hadVaxLocal = rawM3U8.lowercased().contains("vax.local/")
        let unwrappedVax = LocalHLSProxyServer.unwrapVaxLocalHLSURIs(rawM3U8)
        let san = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(unwrappedVax)
        let unwrapped = san.playlist
        let isMaster = HLSAdCleaner.isMasterPlaylist(unwrapped)
        let forceRelay = hadVaxLocal || san.strippedFakeByteRange || san.unwrappedWorkerProxy
        let rewritten: String
        var masterLookaheadChoice: (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool)?
        if let baseURL {
            if isMaster {
                rewritten = HLSAdCleaner.rewriteMasterPlaylist(unwrapped, baseURL: baseURL, proxySubtitles: true) { variant in
                    Self.customVariantPlaylistURL(for: variant) ?? variant
                }
                if let choice = HLSPlaylistSegmentTableParser.pickLookaheadVariant(fromMaster: unwrapped, baseURL: baseURL) {
                    masterLookaheadChoice = choice
                }
            } else {
                let absResolved = Self.ensureEndListOnStaticMediaPlaylist(
                    LocalHLSProxyServer.resolveRelativeHLSURIs(unwrapped, baseURL: baseURL)
                )
                rewritten = Self.rewriteKeyURIsInMediaPlaylist(absResolved, baseURL: baseURL)
            }
        } else {
            let staticReady = isMaster ? unwrapped : Self.ensureEndListOnStaticMediaPlaylist(unwrapped)
            rewritten = isMaster ? staticReady : Self.rewriteKeyURIsInMediaPlaylist(staticReady, baseURL: nil)
        }

        // Register headers on every referenced host (excluding pre-signed Authorization conflicts)
        registerPlaylistHosts(in: rewritten, baseURL: baseURL, headers: headers)

        let id = String(StableHash.sha256Hex(of: "\(baseURL?.absoluteString ?? "")|\(rewritten.prefix(512))|\(rewritten.count)").prefix(16))
        let childURL = URL(string: "meine-hls-inline://local/\(id).m3u8")

        var skipAliases: [String] = []
        if let childStr = childURL?.absoluteString { skipAliases.append(childStr) }
        if wrapAsMasterRoot && !isMaster {
            skipAliases.append("meine-hls-inline://local/master-\(id).m3u8")
        }
        recordHLSSkipMarkers(from: unwrapped, primaryURL: baseURL ?? childURL, aliasKeys: skipAliases)

        if isMaster, let masterLookaheadChoice {
            var aliases: [String] = []
            if let childStr = childURL?.absoluteString { aliases.append(childStr) }
            recordMasterLookaheadChoice(
                masterURL: baseURL ?? childURL ?? masterLookaheadChoice.url,
                choice: masterLookaheadChoice,
                aliasKeys: aliases
            )
        } else if !isMaster, let childURL, !HLSAdCleaner.isSubtitleMediaPlaylist(unwrapped, playlistURL: baseURL) {
            if let table = HLSPlaylistSegmentTableParser.buildTable(
                cleanedPlaylist: rewritten,
                rawPreCleanPlaylist: unwrapped,
                playlistURL: baseURL ?? childURL,
                baseURL: baseURL,
                headers: headers
            ) {
                var aliases = [childURL.absoluteString]
                if wrapAsMasterRoot {
                    aliases.append("meine-hls-inline://local/master-\(id).m3u8")
                }
                recordSegmentTable(table, aliasKeys: aliases)
            }
        }

        stateLock.withLock {
            inlinePlaylists[id] = InlinePlaylistEntry(
                body: rewritten,
                baseURL: baseURL,
                headers: headers,
                forceSegmentProxy: forceRelay,
                isSyntheticSingleVariantWrapper: false,
                wrappedChildInlineID: nil,
                touchedAt: Date()
            )
            if wrapAsMasterRoot && !isMaster, let childURL {
                let masterID = "master-\(id)"
                let syntheticMaster = """
                #EXTM3U
                #EXT-X-VERSION:3
                #EXT-X-STREAM-INF:BANDWIDTH=2800000
                \(childURL.absoluteString)
                """
                inlinePlaylists[masterID] = InlinePlaylistEntry(
                    body: syntheticMaster,
                    baseURL: baseURL,
                    headers: headers,
                    forceSegmentProxy: false,
                    isSyntheticSingleVariantWrapper: true,
                    wrappedChildInlineID: id,
                    touchedAt: Date()
                )
            }
            if inlinePlaylists.count > 128 {
                let oldest = inlinePlaylists.sorted { $0.value.touchedAt < $1.value.touchedAt }.prefix(inlinePlaylists.count - 128)
                for (k, _) in oldest { inlinePlaylists.removeValue(forKey: k) }
            }
        }
        if wrapAsMasterRoot && !isMaster {
            return URL(string: "meine-hls-inline://local/master-\(id).m3u8")
        }
        return childURL
    }

    /// Registers a 3-playlist fMP4 dual-track DASH-as-HLS bundle completely in-process (`meine-hls-inline://`).
    func registerFMP4DualTrackHLS(
        videoURL: URL,
        audioURL: URL,
        videoInitRange: String?,
        videoSize: Int64?,
        audioInitRange: String?,
        audioSize: Int64?,
        durationSeconds: Double,
        headers: [String: String]
    ) -> URL? {
        let dur = max(1.0, durationSeconds)
        let targetDur = max(1, Int(ceil(dur)))

        func makeMediaPlaylist(mediaURL: URL, initRange: String?, totalSize: Int64?) -> String {
            var lines = [
                "#EXTM3U",
                "#EXT-X-VERSION:7",
                "#EXT-X-TARGETDURATION:\(targetDur)",
                "#EXT-X-MEDIA-SEQUENCE:0",
                "#EXT-X-PLAYLIST-TYPE:VOD"
            ]
            if let initRange, !initRange.isEmpty {
                let parts = initRange.split(separator: "-").compactMap { Int64($0) }
                if parts.count == 2, parts[1] >= parts[0] {
                    let initLen = parts[1] - parts[0] + 1
                    lines.append("#EXT-X-MAP:URI=\"\(mediaURL.absoluteString)\",BYTERANGE=\"\(initLen)@\(parts[0])\"")
                    if let totalSize, totalSize > parts[1] + 1 {
                        let mediaStart = parts[1] + 1
                        let mediaLen = totalSize - mediaStart
                        lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                        lines.append("#EXT-X-BYTERANGE:\(mediaLen)@\(mediaStart)")
                        lines.append(mediaURL.absoluteString)
                    } else {
                        lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                        lines.append(mediaURL.absoluteString)
                    }
                } else {
                    lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                    lines.append(mediaURL.absoluteString)
                }
            } else {
                lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                lines.append(mediaURL.absoluteString)
            }
            lines.append("#EXT-X-ENDLIST")
            return lines.joined(separator: "\n")
        }

        let videoM3U8 = makeMediaPlaylist(mediaURL: videoURL, initRange: videoInitRange, totalSize: videoSize)
        let audioM3U8 = makeMediaPlaylist(mediaURL: audioURL, initRange: audioInitRange, totalSize: audioSize)
        guard let vPlayURL = registerInlinePlaylist(videoM3U8, baseURL: videoURL, headers: headers, wrapAsMasterRoot: false),
              let aPlayURL = registerInlinePlaylist(audioM3U8, baseURL: audioURL, headers: headers, wrapAsMasterRoot: false) else {
            return nil
        }

        let master = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Default",DEFAULT=YES,AUTOSELECT=YES,URI="\(aPlayURL.absoluteString)"
        #EXT-X-STREAM-INF:BANDWIDTH=3500000,AUDIO="aud"
        \(vPlayURL.absoluteString)
        """
        return registerInlinePlaylist(master, baseURL: videoURL, headers: headers, wrapAsMasterRoot: false)
    }

    /// Reads an in-process `meine-hls-inline://` playlist entry for offline HLS downloading (unwrapping synthetic single-variant wrappers and reverting custom schemes).
    func rawInlinePlaylistEntry(for url: URL) -> (body: String, baseURL: URL?, headers: [String: String])? {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "meine-hls-inline" || scheme == "meine-hls-inline-scrub" else { return nil }
        let id = url.deletingPathExtension().lastPathComponent
        guard let entry = stateLock.withLock({ inlinePlaylists[id] }) else { return nil }
        if entry.isSyntheticSingleVariantWrapper,
           let childID = entry.wrappedChildInlineID,
           let childURL = URL(string: "meine-hls-inline://local/\(childID).m3u8"),
           let unwrapped = rawInlinePlaylistEntry(for: childURL) {
            return unwrapped
        }
        let cleaned = entry.body
            .replacingOccurrences(of: "meine-hlss-scrub-var://", with: "https://")
            .replacingOccurrences(of: "meine-hls-scrub-var://", with: "http://")
            .replacingOccurrences(of: "meine-hlss-scrub://", with: "https://")
            .replacingOccurrences(of: "meine-hls-scrub://", with: "http://")
            .replacingOccurrences(of: "meine-hlss-var://", with: "https://")
            .replacingOccurrences(of: "meine-hls-var://", with: "http://")
            .replacingOccurrences(of: "meine-hlss://", with: "https://")
            .replacingOccurrences(of: "meine-hls://", with: "http://")
            .replacingOccurrences(of: "meine-keys://", with: "https://")
            .replacingOccurrences(of: "meine-key://", with: "http://")
        return (cleaned, entry.baseURL, entry.headers)
    }

    /// Bridges an in-process `meine-hls-inline://` playlist back to `LocalHLSProxyServer` (`http://127.0.0.1:<port>/inline.m3u8`)
    /// when a stream falls back to VLCKit (which cannot use `AVAssetResourceLoaderDelegate`).
    func bridgeInlineURLForVLC(_ url: URL) async -> URL {
        guard url.scheme?.lowercased() == "meine-hls-inline" else { return url }
        let id = url.deletingPathExtension().lastPathComponent
        let entry: InlinePlaylistEntry? = stateLock.withLock { inlinePlaylists[id] }
        guard let entry else { return url }
        // Unwrap synthetic 1-variant Master wrapper directly to its child Media Playlist for VLCKit
        if entry.isSyntheticSingleVariantWrapper,
           let childID = entry.wrappedChildInlineID,
           let childURL = URL(string: "meine-hls-inline://local/\(childID).m3u8") {
            return await bridgeInlineURLForVLC(childURL)
        }
        // Convert any nested `meine-hls-inline://` or `meine-hlss(-var)://` / `meine-keys://` references back to HTTP/HTTPS for VLCKit
        var lines = entry.body.components(separatedBy: .newlines)
        for i in lines.indices {
            var line = lines[i]
            if line.contains("meine-hls-inline://") {
                if let r = line.range(of: #"meine-hls-inline://[^\s"]+"#, options: .regularExpression),
                   let subURL = URL(string: String(line[r])) {
                    let bridged = await bridgeInlineURLForVLC(subURL)
                    line.replaceSubrange(r, with: bridged.absoluteString)
                }
            }
            line = line
                .replacingOccurrences(of: "meine-hlss-var://", with: "https://")
                .replacingOccurrences(of: "meine-hls-var://", with: "http://")
                .replacingOccurrences(of: "meine-hlss://", with: "https://")
                .replacingOccurrences(of: "meine-hls://", with: "http://")
                .replacingOccurrences(of: "meine-keys://", with: "https://")
                .replacingOccurrences(of: "meine-key://", with: "http://")
            lines[i] = line
        }
        let vlcBody = lines.joined(separator: "\n")
        return await LocalHLSProxyServer.shared.registerInlinePlaylist(
            vlcBody,
            baseURL: entry.baseURL,
            headers: entry.headers,
            forceSegmentProxy: entry.forceSegmentProxy
        ) ?? url
    }

    static func isVODMediaPlaylist(_ raw: String) -> Bool {
        guard !HLSAdCleaner.isMasterPlaylist(raw) else { return false }
        let upper = raw.uppercased()
        return upper.contains("#EXT-X-ENDLIST") && !upper.contains("#EXT-X-BYTERANGE")
    }

    private func recordCacheSegmentsPreferenceLocked(for urlKey: String, enabled: Bool) {
        if enabled {
            cacheSegmentsPreferenceByURL[urlKey] = true
        } else {
            cacheSegmentsPreferenceByURL[urlKey] = false
        }
        if cacheSegmentsPreferenceByURL.count > 96 {
            cacheSegmentsPreferenceByURL.removeAll(keepingCapacity: true)
            cacheSegmentsPreferenceByURL[urlKey] = enabled
        }
    }

    private func setInlineCacheSegmentsFlagLocked(id: String, enabled: Bool, depth: Int = 0) {
        guard depth < 4, var entry = inlinePlaylists[id] else { return }
        entry.cacheSegmentsToDisk = enabled
        inlinePlaylists[id] = entry
        if let childID = entry.wrappedChildInlineID {
            setInlineCacheSegmentsFlagLocked(id: childID, enabled: enabled, depth: depth + 1)
        }
    }

    /// Builds an `AVURLAsset` wired with `MeineHLSResourceLoader.shared` for HLS URLs (`http`/`https` `.m3u8`, MIME-detected HLS via `assumeHLS`, or `meine-hls-inline://`).
    /// Segments remain real `https://` URLs with segment-safe headers & cookies so background PiP survives socket suspension cleanly,
    /// unless `cacheSegmentsToDisk` is opted in (Shorts only) for VOD playlists.
    func makeAVURLAsset(
        for upstreamURL: URL,
        headers: [String: String],
        cleanAds: Bool,
        assumeHLS: Bool = false,
        isScrub: Bool = false,
        cacheSegmentsToDisk: Bool = false
    ) -> AVURLAsset? {
        let rawScheme = (upstreamURL.scheme ?? "").lowercased()
        let isInline = (rawScheme == "meine-hls-inline" || rawScheme == "meine-hls-inline-scrub")
        let normalizedURL = isInline ? upstreamURL : (Self.decodeOriginalURL(from: upstreamURL) ?? upstreamURL)
        let scheme = (normalizedURL.scheme ?? "").lowercased()
        let isRemoteHLS = (scheme == "http" || scheme == "https")
            && !CloudMediaTypeSniffer.isLocalNetworkHost(normalizedURL)
            && (assumeHLS || HLSAdCleaner.isHLSURL(normalizedURL))
        guard isInline || isRemoteHLS else { return nil }

        var effectiveHeaders = headers
        if isInline {
            let id = normalizedURL.deletingPathExtension().lastPathComponent
            if let entry = stateLock.withLock({ inlinePlaylists[id] }) {
                for (k, v) in entry.headers where !effectiveHeaders.keys.contains(where: { $0.lowercased() == k.lowercased() }) {
                    effectiveHeaders[k] = v
                }
            }
            if !isScrub {
                stateLock.withLock {
                    setInlineCacheSegmentsFlagLocked(id: id, enabled: cacheSegmentsToDisk)
                }
            }
        } else if let host = normalizedURL.host?.lowercased(), !effectiveHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: effectiveHeaders, allowHTTP: scheme == "http")
            CloudHTTPAuthRegistry.shared.register(urlPrefix: normalizedURL.absoluteString, headers: effectiveHeaders)
        }

        let targetAssetURL: URL
        if isInline {
            if isScrub, var comps = URLComponents(url: normalizedURL, resolvingAgainstBaseURL: false) {
                comps.scheme = "meine-hls-inline-scrub"
                targetAssetURL = comps.url ?? normalizedURL
            } else {
                targetAssetURL = normalizedURL
            }
        } else {
            guard let wrapped = Self.customPlaylistURL(for: normalizedURL, isScrub: isScrub) else { return nil }
            targetAssetURL = wrapped
            if !isScrub {
                stateLock.withLock {
                    cleanAdsPreferenceByURL[normalizedURL.absoluteString] = cleanAds
                    if cleanAdsPreferenceByURL.count > 64 {
                        cleanAdsPreferenceByURL.removeAll(keepingCapacity: true)
                        cleanAdsPreferenceByURL[normalizedURL.absoluteString] = cleanAds
                    }
                    recordCacheSegmentsPreferenceLocked(for: normalizedURL.absoluteString, enabled: cacheSegmentsToDisk)
                }
            }
        }

        var options: [String: Any] = [:]
        let safeHeaders = Self.segmentSafeHeaders(from: effectiveHeaders, for: normalizedURL)
        if !safeHeaders.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = safeHeaders
        }
        if let ua = effectiveHeaders.first(where: { $0.key.caseInsensitiveCompare("User-Agent") == .orderedSame })?.value, !ua.isEmpty {
            options["AVURLAssetHTTPUserAgentKey"] = ua
        }
        var collectedCookies: [HTTPCookie] = isInline ? [] : (HTTPCookieStorage.shared.cookies(for: upstreamURL) ?? [])
        if let rawCookie = effectiveHeaders.first(where: { $0.key.caseInsensitiveCompare("Cookie") == .orderedSame })?.value,
           !rawCookie.isEmpty {
            let cookieHost: String? = {
                if !isInline { return normalizedURL.host }
                let id = normalizedURL.deletingPathExtension().lastPathComponent
                return stateLock.withLock { inlinePlaylists[id]?.baseURL?.host }
            }()
            if let host = cookieHost, !host.isEmpty {
                for pair in rawCookie.split(separator: ";") {
                    let kv = pair.split(separator: "=", maxSplits: 1)
                    guard kv.count == 2 else { continue }
                    let cName = String(kv[0]).trimmingCharacters(in: .whitespaces)
                    let cVal = String(kv[1]).trimmingCharacters(in: .whitespaces)
                    guard !cName.isEmpty else { continue }
                    var props: [HTTPCookiePropertyKey: Any] = [
                        .domain: host,
                        .path: "/",
                        .name: cName,
                        .value: cVal
                    ]
                    if normalizedURL.scheme?.lowercased() == "https" || isInline { props[.secure] = "TRUE" }
                    if let c = HTTPCookie(properties: props) { collectedCookies.append(c) }
                }
            }
        }
        if !collectedCookies.isEmpty {
            options[AVURLAssetHTTPCookiesKey] = collectedCookies
        }
        let asset = AVURLAsset(url: targetAssetURL, options: options.isEmpty ? nil : options)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        return asset
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url, Self.isCustomHLSScheme(url) else {
            return false
        }
        let scheme = (url.scheme ?? "").lowercased()
        let isScrubRequest = scheme.contains("-scrub")
        let reqID = ObjectIdentifier(loadingRequest)
        let box = LoadingRequestBox(loadingRequest)

        if scheme == "meine-hls-inline" || scheme == "meine-hls-inline-scrub" {
            let id = url.deletingPathExtension().lastPathComponent
            let hitEntry: InlinePlaylistEntry? = stateLock.withLock {
                guard var entry = inlinePlaylists[id] else { return nil }
                entry.touchedAt = Date()
                inlinePlaylists[id] = entry
                return entry
            }
            if let entry = hitEntry {
                let wantsDiskCache = entry.cacheSegmentsToDisk && !isScrubRequest
                if HLSAdCleaner.isMasterPlaylist(entry.body) {
                    let outBody: String
                    if let base = entry.baseURL {
                        let preferredInitial = wantsDiskCache
                            ? HLSPlaylistSegmentTableParser.pickInitialVideoVariant(fromMaster: entry.body, baseURL: base)
                            : nil
                        outBody = HLSAdCleaner.rewriteMasterPlaylist(
                            entry.body,
                            baseURL: base,
                            proxySubtitles: !isScrubRequest,
                            preferredFirstVariant: preferredInitial
                        ) { variantURL in
                            let vScheme = (variantURL.scheme ?? "").lowercased()
                            if vScheme == "meine-hls-inline" {
                                if wantsDiskCache {
                                    let childID = variantURL.deletingPathExtension().lastPathComponent
                                    self.stateLock.withLock {
                                        self.setInlineCacheSegmentsFlagLocked(id: childID, enabled: true)
                                    }
                                }
                                if isScrubRequest,
                                   var comps = URLComponents(url: variantURL, resolvingAgainstBaseURL: false) {
                                    comps.scheme = "meine-hls-inline-scrub"
                                    return comps.url ?? variantURL
                                }
                                return variantURL
                            }
                            if vScheme.hasPrefix("meine-hls") { return variantURL }
                            if !isScrubRequest {
                                self.stateLock.withLock {
                                    self.recordCacheSegmentsPreferenceLocked(for: variantURL.absoluteString, enabled: wantsDiskCache)
                                }
                            }
                            if !entry.headers.isEmpty, let vh = variantURL.host?.lowercased() {
                                var variantHdrs = Self.segmentSafeHeaders(from: entry.headers, for: variantURL)
                                if let cookie = entry.headers.first(where: { $0.key.lowercased() == "cookie" })?.value, !cookie.isEmpty {
                                    variantHdrs["Cookie"] = cookie
                                }
                                CloudHTTPAuthRegistry.shared.register(host: vh, headers: variantHdrs, allowHTTP: vScheme == "http")
                            }
                            return Self.customVariantPlaylistURL(for: variantURL, isScrub: isScrubRequest) ?? variantURL
                        }
                    } else if isScrubRequest {
                        outBody = entry.body.replacingOccurrences(of: "meine-hls-inline://", with: "meine-hls-inline-scrub://")
                    } else {
                        outBody = entry.body
                    }
                    finishSuccess(box: box, data: Data(outBody.utf8), contentType: UTType.m3uPlaylist.identifier)
                } else {
                    let shouldDiskCache = wantsDiskCache && Self.isVODMediaPlaylist(entry.body)
                    let needsRelay = entry.forceSegmentProxy || shouldDiskCache || Self.playlistNeedsSegmentProxy(entry.body, headers: entry.headers)
                    if needsRelay {
                        let task = Task.detached(priority: .userInitiated) { [weak self] in
                            guard let self else { return }
                            defer { _ = self.stateLock.withLock { self.activeTasks.removeValue(forKey: reqID) } }
                            let port = await LocalMediaHeaderProxy.shared.ensureStarted()
                            let outBody: String
                            if port > 0, let base = entry.baseURL ?? URL(string: "https://local.invalid/") {
                                outBody = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                                    entry.body,
                                    baseURL: base,
                                    port: port,
                                    registerHeaders: entry.headers,
                                    isScrub: isScrubRequest,
                                    cacheSegmentsToDisk: shouldDiskCache
                                )
                            } else {
                                outBody = entry.body
                            }
                            self.finishSuccess(box: box, data: Data(outBody.utf8), contentType: UTType.m3uPlaylist.identifier)
                        }
                        stateLock.withLock { activeTasks[reqID] = task }
                    } else {
                        finishSuccess(box: box, data: Data(entry.body.utf8), contentType: UTType.m3uPlaylist.identifier)
                    }
                }
            } else {
                loadingRequest.finishLoading(with: URLError(.fileDoesNotExist))
            }
            return true
        }

        guard let originalURL = Self.decodeOriginalURL(from: url) else {
            loadingRequest.finishLoading(with: URLError(.badURL))
            return true
        }

        let isKeyRequest = (scheme == "meine-key" || scheme == "meine-keys")
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            defer {
                _ = self.stateLock.withLock { self.activeTasks.removeValue(forKey: reqID) }
            }
            if isKeyRequest {
                await self.handleKeyRequest(originalURL: originalURL, box: box)
            } else {
                await self.handlePlaylistRequest(originalURL: originalURL, requestScheme: scheme, isScrub: isScrubRequest, box: box)
            }
        }
        stateLock.withLock { activeTasks[reqID] = task }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let reqID = ObjectIdentifier(loadingRequest)
        let task = stateLock.withLock { activeTasks.removeValue(forKey: reqID) }
        task?.cancel()
    }

    private func finishSuccess(box: LoadingRequestBox, data: Data, contentType: String) {
        loaderQueue.async {
            let req = box.request
            if req.isCancelled || req.isFinished { return }
            if let info = req.contentInformationRequest {
                info.contentType = contentType
                info.contentLength = Int64(data.count)
                info.isByteRangeAccessSupported = false
            }
            if let dataReq = req.dataRequest {
                let offset = Int(max(0, dataReq.requestedOffset))
                if offset < data.count {
                    let end = min(data.count, offset + dataReq.requestedLength)
                    if end > offset {
                        dataReq.respond(with: data.subdata(in: offset..<end))
                    }
                }
            }
            req.finishLoading()
        }
    }

    private func finishError(box: LoadingRequestBox, error: Error) {
        loaderQueue.async {
            let req = box.request
            if req.isCancelled || req.isFinished { return }
            req.finishLoading(with: error)
        }
    }

    private func handleKeyRequest(originalURL: URL, box: LoadingRequestBox) async {
        if Task.isCancelled { return }
        if let cached = await HLSHotSegmentCache.shared.fetchOrCachedKey(url: originalURL), !cached.isEmpty {
            if Task.isCancelled { return }
            // CRITICAL: Always use standard binary octet-stream UTI for AES-128 keys (NEVER FairPlay!).
            finishSuccess(box: box, data: cached, contentType: UTType.data.identifier)
            return
        }
        var req = URLRequest(url: originalURL)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 12
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            if Task.isCancelled { return }
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), !data.isEmpty else {
                finishError(box: box, error: URLError(.badServerResponse))
                return
            }
            // CRITICAL: Always use standard binary octet-stream UTI for AES-128 keys (NEVER FairPlay!).
            finishSuccess(box: box, data: data, contentType: UTType.data.identifier)
        } catch {
            finishError(box: box, error: error)
        }
    }

    private func fetchRemotePlaylistCoalesced(
        url: URL,
        timeout: TimeInterval = 8
    ) async -> (rawText: String, effectiveBase: URL)? {
        let key = url.absoluteString
        let task: Task<(rawText: String, effectiveBase: URL)?, Never> = stateLock.withLock {
            if let existing = inFlightPlaylistFetches[key] {
                return existing
            }
            let created = Task<(rawText: String, effectiveBase: URL)?, Never> { [weak self] in
                defer {
                    self?.stateLock.withLock {
                        _ = self?.inFlightPlaylistFetches.removeValue(forKey: key)
                    }
                }
                var req = URLRequest(url: url)
                req.cachePolicy = .reloadIgnoringLocalCacheData
                req.timeoutInterval = timeout
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                MeineFastCDN.applyFastTransport(to: &req)
                if req.value(forHTTPHeaderField: "User-Agent") == nil {
                    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
                }
                let relayed = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
                var fetchedPair: (Data, URLResponse)? = nil
                do {
                    fetchedPair = try await MeineNetwork.apiSession.data(for: req)
                } catch {
                    if !relayed, MeineNetworkRoutingManager.shared.recordSuspectedISPBlockError(error, for: url) {
                        var retryReq = URLRequest(url: url)
                        retryReq.cachePolicy = .reloadIgnoringLocalCacheData
                        retryReq.timeoutInterval = timeout
                        CloudHTTPAuthRegistry.shared.apply(to: &retryReq)
                        MeineFastCDN.applyFastTransport(to: &retryReq)
                        if MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &retryReq) {
                            fetchedPair = try? await MeineNetwork.apiSession.data(for: retryReq)
                        }
                    }
                }
                guard let (data, resp) = fetchedPair,
                      let http = resp as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode),
                      let decodedRaw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    return nil
                }
                let effectiveBase = relayed ? url : (resp.url ?? url)
                let decoded: String
                if decodedRaw.contains("#EXTM3U") {
                    decoded = decodedRaw
                } else if HLSAdCleaner.isRawWebVTT(decodedRaw, url: effectiveBase) {
                    decoded = HLSAdCleaner.wrapRawWebVTTAsPlaylist(sourceURL: effectiveBase)
                } else {
                    return nil
                }
                self?.storeManifestInCachesIfReusable(url: url, rawText: decoded, effectiveBase: effectiveBase)
                return (decoded, effectiveBase)
            }
            inFlightPlaylistFetches[key] = created
            return created
        }
        return await task.value
    }

    private func storeManifestInCachesIfReusable(url: URL, rawText: String, effectiveBase: URL) {
        let isImmutableVODOrMaster = HLSAdCleaner.isMasterPlaylist(rawText)
            || rawText.uppercased().contains("#EXT-X-ENDLIST")
        guard isImmutableVODOrMaster else { return }
        let now = Date()
        stateLock.withLock {
            vodManifestCache[url.absoluteString] = (rawText, effectiveBase, now)
            if effectiveBase.absoluteString != url.absoluteString {
                vodManifestCache[effectiveBase.absoluteString] = (rawText, effectiveBase, now)
            }
            if vodManifestCache.count > 24 {
                let cutoff = now.addingTimeInterval(-300)
                vodManifestCache = vodManifestCache.filter { $0.value.fetchedAt > cutoff }
                if vodManifestCache.count > 24 {
                    let oldest = vodManifestCache.sorted { $0.value.fetchedAt < $1.value.fetchedAt }.prefix(vodManifestCache.count - 16)
                    for (k, _) in oldest { vodManifestCache.removeValue(forKey: k) }
                }
            }
        }
    }

    private func lookupReusableVODManifest(for url: URL) -> (rawText: String, effectiveBase: URL)? {
        let key = url.absoluteString
        let now = Date()
        return stateLock.withLock {
            if let hit = vodManifestCache[key] {
                if now.timeIntervalSince(hit.fetchedAt) <= 300.0 {
                    return (hit.rawText, hit.effectiveBase)
                }
                vodManifestCache.removeValue(forKey: key)
            }
            return nil
        }
    }

    private func handlePlaylistRequest(originalURL: URL, requestScheme: String, isScrub: Bool = false, box: LoadingRequestBox) async {
        if Task.isCancelled { return }
        let isVariantRequest = (requestScheme == "meine-hls-var" || requestScheme == "meine-hlss-var"
            || requestScheme == "meine-hls-scrub-var" || requestScheme == "meine-hlss-scrub-var")

        // 1) 0ms immutable VOD/Master manifest cache (keeps scrubPlayer, OCR lookahead & ABR switches instant!)
        // 2) Fallback to consume-once prefetched playlist (ensures live IPTV continues polling fresh after startup!).
        let prefetched: (rawText: String, effectiveBase: URL)? = {
            if let vodHit = lookupReusableVODManifest(for: originalURL) {
                return vodHit
            }
            return stateLock.withLock {
                guard let hit = prefetchedRootMediaPlaylists.removeValue(forKey: originalURL.absoluteString),
                      Date().timeIntervalSince(hit.fetchedAt) <= 15.0 else {
                    return nil
                }
                return (hit.rawText, hit.effectiveBase)
            }
        }()

        do {
            let rawText: String
            let effectiveBase: URL
            if let prefetched {
                rawText = prefetched.rawText
                effectiveBase = prefetched.effectiveBase
            } else {
                guard let fetched = await fetchRemotePlaylistCoalesced(url: originalURL, timeout: 8) else {
                    if Task.isCancelled { return }
                    finishError(box: box, error: URLError(.cannotParseResponse))
                    return
                }
                if Task.isCancelled { return }
                rawText = fetched.rawText
                effectiveBase = fetched.effectiveBase
            }

            let inherited = CloudHTTPAuthRegistry.shared.headers(for: originalURL)
            if !inherited.isEmpty,
               let effHost = effectiveBase.host?.lowercased(),
               effHost != originalURL.host?.lowercased() {
                let safe = Self.segmentSafeHeaders(from: inherited, for: effectiveBase)
                CloudHTTPAuthRegistry.shared.register(host: effHost, headers: safe, allowHTTP: effectiveBase.scheme?.lowercased() == "http")
            }

            let shouldCleanAds: Bool = stateLock.withLock {
                cleanAdsPreferenceByURL[originalURL.absoluteString]
                    ?? cleanAdsPreferenceByURL[effectiveBase.absoluteString]
                    ?? true
            }
            let wantsDiskCache: Bool = !isScrub && stateLock.withLock {
                cacheSegmentsPreferenceByURL[originalURL.absoluteString]
                    ?? cacheSegmentsPreferenceByURL[effectiveBase.absoluteString]
                    ?? false
            }
            let hostKey = effectiveBase.host?.lowercased() ?? "default"
            let knownSigs: Set<String> = stateLock.withLock { learnedSignaturesByHost[hostKey] ?? [] }

            let hadVaxLocal = rawText.lowercased().contains("vax.local/")
            let unwrappedVax = LocalHLSProxyServer.unwrapVaxLocalHLSURIs(rawText)
            let san = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(unwrappedVax)
            let unwrapped = san.playlist
            if !isScrub {
                var skipAliases = [originalURL.absoluteString]
                if let customRoot = Self.customPlaylistURL(for: originalURL)?.absoluteString { skipAliases.append(customRoot) }
                if let customVar = Self.customVariantPlaylistURL(for: effectiveBase)?.absoluteString { skipAliases.append(customVar) }
                recordHLSSkipMarkers(from: unwrapped, primaryURL: effectiveBase, aliasKeys: skipAliases)
            }

            let finalPlaylist: String
            if HLSAdCleaner.isMasterPlaylist(unwrapped) {
                if !isScrub, let choice = HLSPlaylistSegmentTableParser.pickLookaheadVariant(fromMaster: unwrapped, baseURL: effectiveBase) {
                    recordMasterLookaheadChoice(
                        masterURL: effectiveBase,
                        choice: choice,
                        aliasKeys: [originalURL.absoluteString]
                    )
                }
                let initialVar = !isScrub
                    ? HLSPlaylistSegmentTableParser.pickInitialVideoVariant(fromMaster: unwrapped, baseURL: effectiveBase)
                    : nil
                finalPlaylist = HLSAdCleaner.rewriteMasterPlaylist(
                    unwrapped,
                    baseURL: effectiveBase,
                    proxySubtitles: !isScrub,
                    preferredFirstVariant: wantsDiskCache ? initialVar : nil
                ) { variantURL in
                    self.stateLock.withLock {
                        self.cleanAdsPreferenceByURL[variantURL.absoluteString] = shouldCleanAds
                        if !isScrub {
                            self.recordCacheSegmentsPreferenceLocked(for: variantURL.absoluteString, enabled: wantsDiskCache)
                        }
                    }
                    if !inherited.isEmpty, let vh = variantURL.host?.lowercased() {
                        // Preserve Cookie on variant playlists (only strip pre-signed auth conflicts & control pseudo-headers)
                        var variantHdrs = Self.segmentSafeHeaders(from: inherited, for: variantURL)
                        if let cookie = inherited.first(where: { $0.key.lowercased() == "cookie" })?.value, !cookie.isEmpty {
                            variantHdrs["Cookie"] = cookie
                        }
                        CloudHTTPAuthRegistry.shared.register(host: vh, headers: variantHdrs, allowHTTP: variantURL.scheme?.lowercased() == "http")
                    }
                    return Self.customVariantPlaylistURL(for: variantURL, isScrub: isScrub) ?? variantURL
                }
                if !isScrub, let initialVar {
                    let alreadyWarm = !wantsDiskCache && (lookupReusableVODManifest(for: initialVar) != nil || stateLock.withLock {
                        if let hit = prefetchedRootMediaPlaylists[initialVar.absoluteString],
                           Date().timeIntervalSince(hit.fetchedAt) <= 15.0 {
                            return true
                        }
                        return inFlightPlaylistFetches[initialVar.absoluteString] != nil
                    })
                    if !alreadyWarm {
                        Task.detached(priority: .userInitiated) { [weak self] in
                            await self?.prefetchVariantAndLeadingSegments(
                                variantURL: initialVar,
                                inheritedHeaders: inherited,
                                shouldCleanAds: shouldCleanAds,
                                allowInLowPowerMode: wantsDiskCache,
                                cacheSegmentsToDisk: wantsDiskCache
                            )
                        }
                    }
                }
            } else if !isVariantRequest, let variantCustomURL = Self.customVariantPlaylistURL(for: effectiveBase, isScrub: isScrub) {
                // Root URL returned a bare Media Playlist (e.g. YanHH3D `#Thuyết Minh`):
                // iOS `AVAssetResourceLoaderDelegate` throws `CoreMediaErrorDomain -12642` unless the root response is a Master Playlist!
                stateLock.withLock {
                    cleanAdsPreferenceByURL[effectiveBase.absoluteString] = shouldCleanAds
                    if !isScrub {
                        recordCacheSegmentsPreferenceLocked(for: effectiveBase.absoluteString, enabled: wantsDiskCache)
                    }
                }
                storePrefetchedPlaylist(url: effectiveBase, rawText: rawText, effectiveBase: effectiveBase)
                storeManifestInCachesIfReusable(url: effectiveBase, rawText: rawText, effectiveBase: effectiveBase)
                finalPlaylist = """
                #EXTM3U
                #EXT-X-VERSION:3
                #EXT-X-STREAM-INF:BANDWIDTH=2800000
                \(variantCustomURL.absoluteString)
                """
            } else {
                let isSubtitlePlaylist = HLSAdCleaner.isSubtitleMediaPlaylist(unwrapped, playlistURL: effectiveBase)
                let resolvedMedia: String
                if shouldCleanAds && !isSubtitlePlaylist {
                    let cleaned = HLSAdCleaner.cleanMediaPlaylist(unwrapped, baseURL: effectiveBase, knownAdSignatures: knownSigs)
                    resolvedMedia = cleaned.cleanedPlaylist
                    if !isScrub && (cleaned.removedSegments > 0 || !cleaned.learnedSignatures.isEmpty) {
                        stateLock.lock()
                        if statsByPlaylist.count > 64 { statsByPlaylist.removeAll(keepingCapacity: true) }
                        statsByPlaylist[effectiveBase.absoluteString] = (cleaned.removedSegments, cleaned.removedSeconds)
                        var sigs = learnedSignaturesByHost[hostKey] ?? []
                        for s in cleaned.learnedSignatures { sigs.insert(s) }
                        if sigs.count > 24 { sigs = Set(Array(sigs).prefix(24)) }
                        learnedSignaturesByHost[hostKey] = sigs
                        let snapshot = learnedSignaturesByHost.mapValues { Array($0) }
                        stateLock.unlock()
                        DispatchQueue.global(qos: .utility).async {
                            UserDefaults.standard.set(snapshot, forKey: "meine.hls.ad.sigs")
                        }
                    }
                } else {
                    resolvedMedia = LocalHLSProxyServer.resolveRelativeHLSURIs(unwrapped, baseURL: effectiveBase)
                }

                let shouldDiskCache = wantsDiskCache && !isSubtitlePlaylist && Self.isVODMediaPlaylist(resolvedMedia)
                let needsSegmentProxy = hadVaxLocal
                    || san.strippedFakeByteRange
                    || san.unwrappedWorkerProxy
                    || shouldDiskCache
                    || Self.playlistNeedsSegmentProxy(resolvedMedia, headers: inherited)

                // Record post-ad-strip timeline table (only for primary player, never clobber from scrub player!)
                if !isScrub, !isSubtitlePlaylist,
                   let table = HLSPlaylistSegmentTableParser.buildTable(
                    cleanedPlaylist: resolvedMedia,
                    rawPreCleanPlaylist: unwrapped,
                    playlistURL: effectiveBase,
                    baseURL: effectiveBase,
                    headers: inherited
                ) {
                    var aliases = [originalURL.absoluteString]
                    if let customRoot = Self.customPlaylistURL(for: originalURL)?.absoluteString { aliases.append(customRoot) }
                    if let customVar = Self.customVariantPlaylistURL(for: effectiveBase)?.absoluteString { aliases.append(customVar) }
                    recordSegmentTable(table, aliasKeys: aliases)
                    prewarmLeadingResources(
                        from: table,
                        proxySegments: needsSegmentProxy,
                        allowInLowPowerMode: shouldDiskCache,
                        persistToDisk: shouldDiskCache
                    )
                }

                if needsSegmentProxy {
                    if !inherited.isEmpty {
                        registerPlaylistHosts(in: resolvedMedia, baseURL: effectiveBase, headers: inherited)
                    }
                    let port = await LocalMediaHeaderProxy.shared.ensureStarted()
                    if port > 0 {
                        finalPlaylist = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                            resolvedMedia,
                            baseURL: effectiveBase,
                            port: port,
                            registerHeaders: inherited,
                            isScrub: isScrub,
                            cacheSegmentsToDisk: shouldDiskCache
                        )
                    } else {
                        finalPlaylist = Self.rewriteKeyURIsInMediaPlaylist(resolvedMedia, baseURL: effectiveBase)
                    }
                } else {
                    // Clean normal `.ts`/`.m4s` playlist without special headers: keep segments direct `https://` for zero-overhead PiP!
                    finalPlaylist = Self.rewriteKeyURIsInMediaPlaylist(resolvedMedia, baseURL: effectiveBase)
                    if !inherited.isEmpty {
                        registerPlaylistHosts(in: finalPlaylist, baseURL: effectiveBase, headers: inherited)
                    }
                }
            }

            finishSuccess(box: box, data: Data(finalPlaylist.utf8), contentType: UTType.m3uPlaylist.identifier)
        } catch {
            finishError(box: box, error: error)
        }
    }

    /// O(1) lookup of segment `N + 1` in the active post-ad-strip `ResolvedHLSSegmentTable` so `LocalMediaHeaderProxy`
    /// can prefetch the next segment in parallel while streaming segment `N`.
    func nextSegmentURL(after segmentURL: URL) -> URL? {
        nextSegmentURLs(after: segmentURL, count: 1).first
    }

    /// Walks up to `count` upcoming segments (`N+1 ... N+count`) in O(count) so `LocalMediaHeaderProxy`
    /// keeps a smooth parallel lookahead runway ahead of playback on slow or jittery networks.
    func nextSegmentURLs(after segmentURL: URL, count: Int) -> [URL] {
        guard count > 0 else { return [] }
        return stateLock.withLock {
            let table: ResolvedHLSSegmentTable? = {
                if let latestKey = latestSegmentTableKey,
                   let latestTable = segmentTablesByURL[latestKey],
                   latestTable.nextSegmentByURL[segmentURL.absoluteString] != nil {
                    return latestTable
                }
                return segmentTablesByURL.values.first { $0.nextSegmentByURL[segmentURL.absoluteString] != nil }
            }()
            guard let table else { return [] }
            var out: [URL] = []
            out.reserveCapacity(count)
            var cursor = segmentURL.absoluteString
            for _ in 0..<count {
                guard let next = table.nextSegmentByURL[cursor] else { break }
                out.append(next)
                cursor = next.absoluteString
            }
            return out
        }
    }

    private func storePrefetchedPlaylist(url: URL, rawText: String, effectiveBase: URL) {
        let now = Date()
        stateLock.withLock {
            prefetchedRootMediaPlaylists[url.absoluteString] = (rawText, effectiveBase, now)
            if effectiveBase.absoluteString != url.absoluteString {
                prefetchedRootMediaPlaylists[effectiveBase.absoluteString] = (rawText, effectiveBase, now)
            }
            if prefetchedRootMediaPlaylists.count > 24 {
                let cutoff = now.addingTimeInterval(-20)
                prefetchedRootMediaPlaylists = prefetchedRootMediaPlaylists.filter { $0.value.fetchedAt > cutoff }
            }
        }
    }

    private func prewarmLeadingResources(
        from table: ResolvedHLSSegmentTable,
        proxySegments: Bool,
        leadingSegmentCount: Int = 4,
        allowInLowPowerMode: Bool = false,
        persistToDisk: Bool = false
    ) {
        if let firstKey = table.segments.first?.keyURL {
            HLSHotSegmentCache.shared.prewarmKey(url: firstKey)
        }
        guard proxySegments || persistToDisk else { return }
        Task.detached(priority: .userInitiated) {
            _ = await LocalMediaHeaderProxy.shared.ensureStarted()
        }
        if let mapURL = table.segments.first?.initMapURL,
           table.segments.first?.initMapByteRangeLength == nil {
            HLSHotSegmentCache.shared.prewarmSegment(url: mapURL, allowInLowPowerMode: allowInLowPowerMode, persistToDisk: persistToDisk)
        }
        let count = max(0, leadingSegmentCount)
        for seg in table.segments.prefix(count) where seg.byteRangeLength == nil {
            HLSHotSegmentCache.shared.prewarmSegment(url: seg.url, allowInLowPowerMode: allowInLowPowerMode, persistToDisk: persistToDisk)
        }
    }

    private func prefetchVariantAndLeadingSegments(
        variantURL: URL,
        inheritedHeaders: [String: String],
        shouldCleanAds: Bool,
        leadingSegmentCount: Int = 4,
        allowInLowPowerMode: Bool = false,
        cacheSegmentsToDisk: Bool = false
    ) async {
        if cacheSegmentsToDisk {
            stateLock.withLock {
                recordCacheSegmentsPreferenceLocked(for: variantURL.absoluteString, enabled: true)
            }
        }
        let cachedManifest: (rawText: String, effectiveBase: URL)? = {
            if let vod = lookupReusableVODManifest(for: variantURL) {
                return vod
            }
            return stateLock.withLock {
                if let hit = prefetchedRootMediaPlaylists[variantURL.absoluteString],
                   Date().timeIntervalSince(hit.fetchedAt) <= 12.0 {
                    return (rawText: hit.rawText, effectiveBase: hit.effectiveBase)
                }
                return nil
            }
        }()

        let rawText: String
        let effectiveBase: URL
        if let cachedManifest {
            rawText = cachedManifest.rawText
            effectiveBase = cachedManifest.effectiveBase
        } else {
            if !inheritedHeaders.isEmpty, let vh = variantURL.host?.lowercased() {
                var variantHdrs = Self.segmentSafeHeaders(from: inheritedHeaders, for: variantURL)
                if let cookie = inheritedHeaders.first(where: { $0.key.lowercased() == "cookie" })?.value, !cookie.isEmpty {
                    variantHdrs["Cookie"] = cookie
                }
                CloudHTTPAuthRegistry.shared.register(host: vh, headers: variantHdrs, allowHTTP: variantURL.scheme?.lowercased() == "http")
            }
            guard let fetched = await fetchRemotePlaylistCoalesced(url: variantURL, timeout: 8) else {
                return
            }
            rawText = fetched.rawText
            effectiveBase = fetched.effectiveBase
            storePrefetchedPlaylist(url: variantURL, rawText: rawText, effectiveBase: effectiveBase)
        }
        if cacheSegmentsToDisk && effectiveBase.absoluteString != variantURL.absoluteString {
            stateLock.withLock {
                recordCacheSegmentsPreferenceLocked(for: effectiveBase.absoluteString, enabled: true)
            }
        }

        let hadVaxLocal = rawText.lowercased().contains("vax.local/")
        let unwrappedVax = LocalHLSProxyServer.unwrapVaxLocalHLSURIs(rawText)
        let san = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(unwrappedVax)
        let unwrapped = san.playlist
        guard !HLSAdCleaner.isMasterPlaylist(unwrapped),
              !HLSAdCleaner.isSubtitleMediaPlaylist(unwrapped, playlistURL: effectiveBase) else {
            return
        }
        let effHeaders = inheritedHeaders.isEmpty ? CloudHTTPAuthRegistry.shared.headers(for: effectiveBase) : inheritedHeaders
        let hostKey = effectiveBase.host?.lowercased() ?? "default"
        let knownSigs: Set<String> = stateLock.withLock { learnedSignaturesByHost[hostKey] ?? [] }
        let resolvedMedia: String = shouldCleanAds
            ? HLSAdCleaner.cleanMediaPlaylist(unwrapped, baseURL: effectiveBase, knownAdSignatures: knownSigs).cleanedPlaylist
            : LocalHLSProxyServer.resolveRelativeHLSURIs(unwrapped, baseURL: effectiveBase)
        let shouldDiskCache = cacheSegmentsToDisk && Self.isVODMediaPlaylist(resolvedMedia)
        let needsSegmentProxy = hadVaxLocal
            || san.strippedFakeByteRange
            || san.unwrappedWorkerProxy
            || shouldDiskCache
            || Self.playlistNeedsSegmentProxy(resolvedMedia, headers: effHeaders)
        if !effHeaders.isEmpty && needsSegmentProxy {
            registerPlaylistHosts(in: resolvedMedia, baseURL: effectiveBase, headers: effHeaders)
        }
        if let table = HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: resolvedMedia,
            rawPreCleanPlaylist: unwrapped,
            playlistURL: effectiveBase,
            baseURL: effectiveBase,
            headers: effHeaders
        ) {
            var aliases = [variantURL.absoluteString]
            if let customVar = Self.customVariantPlaylistURL(for: effectiveBase)?.absoluteString { aliases.append(customVar) }
            recordSegmentTable(table, aliasKeys: aliases)
            prewarmLeadingResources(
                from: table,
                proxySegments: needsSegmentProxy,
                leadingSegmentCount: leadingSegmentCount,
                allowInLowPowerMode: allowInLowPowerMode,
                persistToDisk: shouldDiskCache
            )
        }
    }

    private func prewarmMediaPlaylistBody(
        rawText: String,
        targetURL: URL,
        effectiveBase: URL,
        effHeaders: [String: String],
        leadingSegmentCount: Int,
        allowInLowPowerMode: Bool,
        cacheSegmentsToDisk: Bool
    ) {
        let hadVaxLocal = rawText.lowercased().contains("vax.local/")
        let unwrappedVax = LocalHLSProxyServer.unwrapVaxLocalHLSURIs(rawText)
        let san = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(unwrappedVax)
        let unwrapped = san.playlist
        guard !HLSAdCleaner.isMasterPlaylist(unwrapped),
              !HLSAdCleaner.isSubtitleMediaPlaylist(unwrapped, playlistURL: effectiveBase) else {
            return
        }
        let hostKey = effectiveBase.host?.lowercased() ?? "default"
        let knownSigs: Set<String> = stateLock.withLock { learnedSignaturesByHost[hostKey] ?? [] }
        let resolvedMedia = HLSAdCleaner.cleanMediaPlaylist(unwrapped, baseURL: effectiveBase, knownAdSignatures: knownSigs).cleanedPlaylist
        let shouldDiskCache = cacheSegmentsToDisk && Self.isVODMediaPlaylist(resolvedMedia)
        let needsSegmentProxy = hadVaxLocal
            || san.strippedFakeByteRange
            || san.unwrappedWorkerProxy
            || shouldDiskCache
            || Self.playlistNeedsSegmentProxy(resolvedMedia, headers: effHeaders)
        if !effHeaders.isEmpty && needsSegmentProxy {
            registerPlaylistHosts(in: resolvedMedia, baseURL: effectiveBase, headers: effHeaders)
        }
        if let table = HLSPlaylistSegmentTableParser.buildTable(
            cleanedPlaylist: resolvedMedia,
            rawPreCleanPlaylist: unwrapped,
            playlistURL: effectiveBase,
            baseURL: effectiveBase,
            headers: effHeaders
        ) {
            var aliases = [targetURL.absoluteString]
            if let customRoot = Self.customPlaylistURL(for: targetURL)?.absoluteString { aliases.append(customRoot) }
            if let customVar = Self.customVariantPlaylistURL(for: effectiveBase)?.absoluteString { aliases.append(customVar) }
            recordSegmentTable(table, aliasKeys: aliases)
            prewarmLeadingResources(
                from: table,
                proxySegments: needsSegmentProxy,
                leadingSegmentCount: leadingSegmentCount,
                allowInLowPowerMode: allowInLowPowerMode,
                persistToDisk: shouldDiskCache
            )
        }
    }

    /// Prewarms an HLS stream end-to-end before `AVPlayer` mounts: Master `.m3u8` -> initial Variant `.m3u8` -> AES-128 `.key`
    /// -> leading segments in `HLSHotSegmentCache`, turning multi-round-trip cold HLS startup into 0ms RAM/disk hits.
    func prewarmHLSStream(
        url: URL,
        headers: [String: String] = [:],
        leadingSegmentCount: Int = 3,
        allowInLowPowerMode: Bool = false,
        cacheSegmentsToDisk: Bool = false
    ) async {
        if ThermalGovernor.currentTier == .critical { return }
        if !allowInLowPowerMode && ProcessInfo.processInfo.isLowPowerModeEnabled { return }

        let rawScheme = (url.scheme ?? "").lowercased()
        if rawScheme == "meine-hls-inline" || rawScheme == "meine-hls-inline-scrub" {
            if cacheSegmentsToDisk {
                let id = url.deletingPathExtension().lastPathComponent
                stateLock.withLock {
                    setInlineCacheSegmentsFlagLocked(id: id, enabled: true)
                }
            }
            guard let inline = rawInlinePlaylistEntry(for: url) else { return }
            let effBase = inline.baseURL ?? URL(string: "https://local.invalid/")!
            let mergedHeaders = inline.headers.merging(headers, uniquingKeysWith: { _, new in new })
            if HLSAdCleaner.isMasterPlaylist(inline.body) {
                if let initialVar = HLSPlaylistSegmentTableParser.pickInitialVideoVariant(fromMaster: inline.body, baseURL: effBase) {
                    let vScheme = (initialVar.scheme ?? "").lowercased()
                    if vScheme == "meine-hls-inline" || vScheme == "meine-hls-inline-scrub" {
                        if let childInline = rawInlinePlaylistEntry(for: initialVar) {
                            prewarmMediaPlaylistBody(
                                rawText: childInline.body,
                                targetURL: initialVar,
                                effectiveBase: childInline.baseURL ?? effBase,
                                effHeaders: childInline.headers.merging(mergedHeaders, uniquingKeysWith: { old, _ in old }),
                                leadingSegmentCount: leadingSegmentCount,
                                allowInLowPowerMode: allowInLowPowerMode,
                                cacheSegmentsToDisk: cacheSegmentsToDisk
                            )
                        }
                    } else {
                        await prefetchVariantAndLeadingSegments(
                            variantURL: initialVar,
                            inheritedHeaders: mergedHeaders,
                            shouldCleanAds: true,
                            leadingSegmentCount: leadingSegmentCount,
                            allowInLowPowerMode: allowInLowPowerMode,
                            cacheSegmentsToDisk: cacheSegmentsToDisk
                        )
                    }
                }
            } else {
                prewarmMediaPlaylistBody(
                    rawText: inline.body,
                    targetURL: url,
                    effectiveBase: effBase,
                    effHeaders: mergedHeaders,
                    leadingSegmentCount: leadingSegmentCount,
                    allowInLowPowerMode: allowInLowPowerMode,
                    cacheSegmentsToDisk: cacheSegmentsToDisk
                )
            }
            return
        }

        let targetURL = Self.decodeOriginalURL(from: url)
            ?? LocalHLSProxyServer.decodeUpstreamURL(from: url)
            ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: url)
            ?? url
        guard let scheme = targetURL.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        if !headers.isEmpty, let host = targetURL.host?.lowercased() {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: headers, allowHTTP: scheme == "http")
        }
        if cacheSegmentsToDisk {
            stateLock.withLock {
                recordCacheSegmentsPreferenceLocked(for: targetURL.absoluteString, enabled: true)
            }
        }
        let cachedManifest: (rawText: String, effectiveBase: URL)? = {
            if let vod = lookupReusableVODManifest(for: targetURL) {
                return vod
            }
            return stateLock.withLock {
                if let hit = prefetchedRootMediaPlaylists[targetURL.absoluteString],
                   Date().timeIntervalSince(hit.fetchedAt) <= 12.0 {
                    return (rawText: hit.rawText, effectiveBase: hit.effectiveBase)
                }
                return nil
            }
        }()

        let rawText: String
        let effectiveBase: URL
        if let cachedManifest {
            rawText = cachedManifest.rawText
            effectiveBase = cachedManifest.effectiveBase
        } else {
            guard let fetched = await fetchRemotePlaylistCoalesced(url: targetURL, timeout: 8) else {
                return
            }
            rawText = fetched.rawText
            effectiveBase = fetched.effectiveBase
            storePrefetchedPlaylist(url: targetURL, rawText: rawText, effectiveBase: effectiveBase)
        }
        let effHeaders = headers.isEmpty ? CloudHTTPAuthRegistry.shared.headers(for: targetURL) : headers
        if !effHeaders.isEmpty,
           let effHost = effectiveBase.host?.lowercased(),
           effHost != targetURL.host?.lowercased() {
            let safe = Self.segmentSafeHeaders(from: effHeaders, for: effectiveBase)
            CloudHTTPAuthRegistry.shared.register(host: effHost, headers: safe, allowHTTP: effectiveBase.scheme?.lowercased() == "http")
        }
        if cacheSegmentsToDisk && effectiveBase.absoluteString != targetURL.absoluteString {
            stateLock.withLock {
                recordCacheSegmentsPreferenceLocked(for: effectiveBase.absoluteString, enabled: true)
            }
        }

        let unwrappedVax = LocalHLSProxyServer.unwrapVaxLocalHLSURIs(rawText)
        let san = LocalHLSProxyServer.sanitizeDisguisedMediaPlaylist(unwrappedVax)
        let unwrapped = san.playlist

        if HLSAdCleaner.isMasterPlaylist(unwrapped) {
            if let initialVar = HLSPlaylistSegmentTableParser.pickInitialVideoVariant(fromMaster: unwrapped, baseURL: effectiveBase) {
                await prefetchVariantAndLeadingSegments(
                    variantURL: initialVar,
                    inheritedHeaders: effHeaders,
                    shouldCleanAds: true,
                    leadingSegmentCount: leadingSegmentCount,
                    allowInLowPowerMode: allowInLowPowerMode,
                    cacheSegmentsToDisk: cacheSegmentsToDisk
                )
            }
        } else {
            prewarmMediaPlaylistBody(
                rawText: rawText,
                targetURL: targetURL,
                effectiveBase: effectiveBase,
                effHeaders: effHeaders,
                leadingSegmentCount: leadingSegmentCount,
                allowInLowPowerMode: allowInLowPowerMode,
                cacheSegmentsToDisk: cacheSegmentsToDisk
            )
        }
    }

    static func playlistNeedsSegmentProxy(_ playlist: String, headers: [String: String]) -> Bool {
        // 1) Any custom Origin / Cookie / Authorization / Referer header requires LocalMediaHeaderProxy so CoreMedia/VLC never drops them cross-origin!
        for (k, v) in headers where !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lk = k.lowercased()
            if lk == "referer" || lk == "origin" || lk == "cookie" || lk == "authorization" || lk.hasPrefix("x-") {
                return true
            }
        }
        // 2) Any segment disguised as an image/web asset OR extensionless segment OR host with registered auth headers MUST be relayed!
        var checkedFirstSeg = false
        for rawLine in playlist.split(separator: "\n") {
            let t = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t.hasPrefix("#") { continue }
            let low = t.lowercased()
            let noQuery = low.split(separator: "?").first.map(String.init) ?? low
            if let dot = noQuery.lastIndex(of: ".") {
                let ext = String(noQuery[noQuery.index(after: dot)...])
                if LocalMediaHeaderProxy.disguisedSegmentExtensions.contains(ext) {
                    return true
                }
                // Extensionless or non-standard segment path (e.g. `/segment/<hash>` with no known media ext)
                if ext.contains("/") || ext.count > 6 {
                    return true
                }
            } else {
                // Completely extensionless segment URI — relay to ensure video/mp2t MIME & header stripping
                return true
            }
            if !checkedFirstSeg {
                checkedFirstSeg = true
                if let segURL = URL(string: t) {
                    let segHdrs = CloudHTTPAuthRegistry.shared.headers(for: segURL)
                    for (k, v) in segHdrs where !v.isEmpty {
                        let lk = k.lowercased()
                        if lk == "referer" || lk == "origin" || lk == "cookie" || lk == "authorization" || lk.hasPrefix("x-") {
                            return true
                        }
                    }
                }
            }
        }
        return false
    }

    private func registerPlaylistHosts(in playlist: String, baseURL: URL?, headers: [String: String]) {
        guard !headers.isEmpty else { return }
        var seenHosts = Set<String>()
        if let baseHost = baseURL?.host?.lowercased() {
            seenHosts.insert(baseHost)
            let safe = Self.segmentSafeHeaders(from: headers, for: baseURL!)
            CloudHTTPAuthRegistry.shared.register(host: baseHost, headers: safe, allowHTTP: baseURL?.scheme?.lowercased() == "http")
        }
        for line in playlist.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            var candidates: [URL] = []
            if !t.hasPrefix("#"), let u = URL(string: t) {
                candidates.append(Self.decodeOriginalURL(from: u) ?? u)
            } else if t.contains("URI=\"") {
                if let r1 = t.range(of: "URI=\""),
                   let r2 = t[r1.upperBound...].range(of: "\"") {
                    let uriStr = String(t[r1.upperBound..<r2.lowerBound])
                    if let u = URL(string: uriStr) {
                        candidates.append(Self.decodeOriginalURL(from: u) ?? u)
                    }
                }
            }
            for u in candidates {
                guard let h = u.host?.lowercased(), !CloudMediaTypeSniffer.isLocalNetworkHost(u) else { continue }
                if seenHosts.insert(h).inserted {
                    let safe = Self.segmentSafeHeaders(from: headers, for: u)
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: safe, allowHTTP: u.scheme?.lowercased() == "http")
                }
            }
        }
    }

    private static func rewriteKeyURIsInMediaPlaylist(_ raw: String, baseURL: URL?) -> String {
        guard raw.contains("#EXT-X-KEY") else { return raw }
        let lines = raw.components(separatedBy: .newlines)
        return lines.map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("#EXT-X-KEY"),
                  trimmed.contains("URI=\""),
                  !trimmed.uppercased().contains("METHOD=NONE") else {
                return line
            }
            var replaced = line
            if let r1 = replaced.range(of: "URI=\""),
               let r2 = replaced[r1.upperBound...].range(of: "\"") {
                let rawURI = String(replaced[r1.upperBound..<r2.lowerBound])
                if let resolved = (baseURL != nil ? URL(string: rawURI, relativeTo: baseURL)?.absoluteURL : URL(string: rawURI)),
                   let keyURL = customKeyURL(for: resolved) {
                    replaced.replaceSubrange(r1.upperBound..<r2.lowerBound, with: keyURL.absoluteString)
                }
            }
            return replaced
        }.joined(separator: "\n")
    }
}

// MARK: - Streamfree Native Segment Decoder & Playlist Sanitizer (v5.47)

enum StreamfreeSegmentDecoder {
    private static let keyIDRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"KEYID="(?:0x)?([0-9a-fA-F]{16,64})""#,
        options: [.caseInsensitive]
    )

    static func parseHex(_ hex: String) -> Data {
        var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.lowercased().hasPrefix("0x") {
            clean = String(clean.dropFirst(2))
        }
        guard clean.count >= 2, clean.count % 2 == 0 else { return Data() }
        var out = Data(capacity: clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let byte = UInt8(clean[idx..<next], radix: 16) else { return Data() }
            out.append(byte)
            idx = next
        }
        return out
    }

    static func extractKeyIDHex(fromM3U8 m3u8: String) -> String? {
        guard let re = keyIDRegex else { return nil }
        let ns = m3u8 as NSString
        guard let match = re.firstMatch(in: m3u8, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1)).lowercased()
    }

    /// Reverses Streamfree's disguised-PNG prefix (`0x89 50 4E 47 ... 0xBB/0xAA`) and deterministic
    /// swap-shuffle (`_0x5ac02a` using the 16-byte `videoChecksum` key). Pure MPEG-TS segments pass through untouched.
    static func decode(_ raw: Data, checksumKey: Data) -> Data {
        let bytes = [UInt8](raw)
        var prefix = 0
        var shouldUnshuffle = false
        if bytes.count >= 0x46,
           bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 {
            if bytes.count > 0x46 && bytes[0x46] == 0xBB {
                prefix = 0x47
                shouldUnshuffle = true
            } else if bytes.count > 0x46 && bytes[0x46] == 0xAA {
                prefix = 0x47
            } else {
                prefix = 0x46
            }
        }
        guard prefix < bytes.count else { return Data() }
        var buf = Array(bytes[prefix...])
        if shouldUnshuffle, !checksumKey.isEmpty, buf.count >= 2 {
            let keyBytes = [UInt8](checksumKey)
            let klen = keyBytes.count
            let n = buf.count
            let count = min(n, max(n >> 3, 4 * klen))
            var idxA = [Int](repeating: 0, count: count)
            var idxB = [Int](repeating: 0, count: count)
            var a = 0
            var b = n - 1
            for i in 0..<count {
                a = (a + Int(keyBytes[i % klen]) + i) % n
                b = (b + Int(keyBytes[(i + 1) % klen]) + i + 1) % n
                if a == b { b = (b + 1) % n }
                idxA[i] = a
                idxB[i] = b
            }
            for i in stride(from: count - 1, through: 0, by: -1) {
                buf.swapAt(idxA[i], idxB[i])
            }
        }
        return Data(buf)
    }

    static func isFakeStreamfreeKeyLine(_ trimmedLine: String) -> Bool {
        let low = trimmedLine.lowercased()
        guard low.hasPrefix("#ext-x-key:") else { return false }
        return low.contains("urn:uuid:2dfa3a2e")
            || low.contains("url.streamingkeydelivery")
            || low.contains("method=sample-aes")
    }

    static func extractSegmentURLs(fromM3U8 rawM3U8: String) -> [String] {
        var urls: [String] = []
        for line in rawM3U8.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            urls.append(trimmed)
        }
        return urls
    }

    /// Strips Streamfree's fake `#EXT-X-KEY:METHOD=SAMPLE-AES` tag, injects `#EXT-X-MAP` when an fMP4 init segment
    /// is present, drops decoy segment indices (e.g. 70-byte dummy PNG `seg[0]` on 4K `/embed/vt/*`), and rewrites
    /// all segment URIs onto the local proxy.
    static func buildSanitizedPlaylist(
        rawM3U8: String,
        baseURLString: String,
        initURLString: String?,
        segmentExtension: String,
        dropSegmentIndices: Set<Int> = []
    ) -> (playlist: String, segmentURLs: [String]) {
        let lines = rawM3U8.components(separatedBy: .newlines)
        var out: [String] = []
        out.reserveCapacity(lines.count + 4)
        var segmentURLs: [String] = []
        var pendingSegmentTags: [String] = []
        var hasVersion = false
        var hasMediaSequence = false
        var insertedMap = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            let upper = trimmed.uppercased()

            if isFakeStreamfreeKeyLine(trimmed) {
                continue
            }
            if initURLString != nil && upper.hasPrefix("#EXT-X-MAP:") {
                continue
            }
            if upper.hasPrefix("#EXT-X-VERSION:") {
                hasVersion = true
                if initURLString != nil {
                    out.append("#EXT-X-VERSION:7")
                } else {
                    out.append(trimmed)
                }
                continue
            }
            if upper.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                hasMediaSequence = true
                out.append(trimmed)
                continue
            }
            if upper.hasPrefix("#EXTINF:")
                || upper.hasPrefix("#EXT-X-BYTERANGE:")
                || upper.hasPrefix("#EXT-X-PROGRAM-DATE-TIME:") {
                pendingSegmentTags.append(trimmed)
                continue
            }
            if trimmed.hasPrefix("#") {
                if upper == "#EXTM3U" {
                    out.append(trimmed)
                    if initURLString != nil && !hasVersion {
                        // Ensure version 7 for CMAF fMP4 `#EXT-X-MAP`; deduplicated below if present later.
                    }
                } else {
                    if !pendingSegmentTags.isEmpty {
                        out.append(contentsOf: pendingSegmentTags)
                        pendingSegmentTags.removeAll(keepingCapacity: true)
                    }
                    out.append(trimmed)
                }
                continue
            }

            let segIdx = segmentURLs.count
            segmentURLs.append(trimmed)
            if dropSegmentIndices.contains(segIdx) {
                pendingSegmentTags.removeAll(keepingCapacity: true)
                continue
            }
            if let initURLString, !insertedMap {
                if !hasVersion {
                    out.append("#EXT-X-VERSION:7")
                    hasVersion = true
                }
                if !hasMediaSequence {
                    out.append("#EXT-X-MEDIA-SEQUENCE:0")
                    hasMediaSequence = true
                }
                out.append("#EXT-X-MAP:URI=\"\(initURLString)\"")
                insertedMap = true
            }
            if !pendingSegmentTags.isEmpty {
                out.append(contentsOf: pendingSegmentTags)
                pendingSegmentTags.removeAll(keepingCapacity: true)
            }
            out.append("\(baseURLString)/seg/\(segIdx).\(segmentExtension)")
        }

        if !pendingSegmentTags.isEmpty {
            out.append(contentsOf: pendingSegmentTags)
        }
        return (out.joined(separator: "\n") + "\n", segmentURLs)
    }
}

// MARK: - Localhost HTTP Proxy Serving Cleaned HLS Playlists to VLCKit & Fallback Callers

final class LocalHLSProxyServer: @unchecked Sendable {
    static let shared = LocalHLSProxyServer()

    private final class StreamfreeSession: @unchecked Sendable {
        let id: String
        let playlistBody: String
        let initSegment: Data?
        let checksumKey: Data
        let segmentURLs: [String]
        let userAgent: String
        let isFMP4: Bool
        var touchedAt: Date

        private let cacheLock = NSLock()
        private var decodedCache: [Int: (data: Data, at: Date)] = [:]
        private var cachedBytes: Int = 0
        private var inFlightTasks: [Int: Task<Data?, Never>] = [:]

        private static let maxCachedSegments = 5
        private static let maxCachedBytes = 28 * 1024 * 1024

        private static let segmentSessionLock = NSLock()
        nonisolated(unsafe) private static var _segmentSession: URLSession?
        static var segmentSession: URLSession {
            segmentSessionLock.withLock {
                if let existing = _segmentSession { return existing }
                let created = makeSegmentSession()
                _segmentSession = created
                return created
            }
        }

        private static func makeSegmentSession() -> URLSession {
            let cfg = URLSessionConfiguration.ephemeral
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            cfg.timeoutIntervalForRequest = 14
            cfg.timeoutIntervalForResource = 45
            cfg.httpMaximumConnectionsPerHost = 16
            cfg.httpShouldUsePipelining = true
            cfg.waitsForConnectivity = false
            MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
            return URLSession(configuration: cfg)
        }

        static func rebuildSegmentSession() {
            let old: URLSession? = segmentSessionLock.withLock {
                let prev = _segmentSession
                _segmentSession = nil
                return prev
            }
            MeineNetwork.retireSessionGracefully(old)
        }

        init(
            id: String,
            playlistBody: String,
            initSegment: Data?,
            checksumKey: Data,
            segmentURLs: [String],
            userAgent: String,
            isFMP4: Bool
        ) {
            self.id = id
            self.playlistBody = playlistBody
            self.initSegment = initSegment
            self.checksumKey = checksumKey
            self.segmentURLs = segmentURLs
            self.userAgent = userAgent
            self.isFMP4 = isFMP4
            self.touchedAt = Date()
        }

        func fetchDecodedSegment(at index: Int) async -> Data? {
            guard index >= 0 && index < segmentURLs.count else { return nil }
            let cached: Data? = cacheLock.withLock {
                if var entry = decodedCache[index] {
                    entry.at = Date()
                    decodedCache[index] = entry
                    return entry.data
                }
                return nil
            }
            if let cached { return cached }

            let task: Task<Data?, Never> = cacheLock.withLock {
                if let existing = inFlightTasks[index] {
                    return existing
                }
                let urlStr = segmentURLs[index]
                let ua = userAgent
                let key = checksumKey
                let created = Task<Data?, Never> { [weak self] in
                    let fetched = await Self.downloadAndDecode(urlString: urlStr, userAgent: ua, checksumKey: key)
                    if let self {
                        self.cacheLock.withLock {
                            self.inFlightTasks.removeValue(forKey: index)
                            if let fetched, !fetched.isEmpty {
                                self.storeInCacheLocked(index: index, data: fetched)
                            }
                        }
                    }
                    return fetched
                }
                inFlightTasks[index] = created
                return created
            }
            return await task.value
        }

        private func storeInCacheLocked(index: Int, data: Data) {
            if let old = decodedCache.removeValue(forKey: index) {
                cachedBytes -= old.data.count
            }
            guard data.count <= Self.maxCachedBytes else { return }
            decodedCache[index] = (data, Date())
            cachedBytes += data.count
            while decodedCache.count > Self.maxCachedSegments || cachedBytes > Self.maxCachedBytes {
                guard let oldestKey = decodedCache.min(by: { $0.value.at < $1.value.at })?.key,
                      oldestKey != index,
                      let removed = decodedCache.removeValue(forKey: oldestKey) else { break }
                cachedBytes -= removed.data.count
            }
        }

        private static func downloadAndDecode(urlString: String, userAgent: String, checksumKey: Data) async -> Data? {
            guard let url = URL(string: urlString) else { return nil }
            for attempt in 0..<2 {
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
                req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                req.setValue("*/*", forHTTPHeaderField: "Accept")
                if let (raw, resp) = try? await segmentSession.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   !raw.isEmpty {
                    let decoded = StreamfreeSegmentDecoder.decode(raw, checksumKey: checksumKey)
                    if !decoded.isEmpty {
                        return decoded
                    }
                    return nil
                }
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
            return nil
        }

        func clearDecodedCache() {
            cacheLock.withLock {
                decodedCache.removeAll()
                cachedBytes = 0
            }
        }
    }

    private let queue = DispatchQueue(label: "app.meine.hls.proxy", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener?
    private var listeningPort: UInt16 = 0
    private var preferredPort: UInt16 = 0
    private var isStarting = false
    private var startToken: UInt64 = 0
    private var pendingStartContinuations: [CheckedContinuation<UInt16, Never>] = []
    private var learnedSignaturesByHost: [String: Set<String>] = [:]
    private var statsByPlaylist: [String: (segments: Int, seconds: Double)] = [:]
    private var inlinePlaylists: [String: (body: String, touchedAt: Date)] = [:]
    private var streamfreeSessions: [String: StreamfreeSession] = [:]

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: "meine.hls.ad.sigs") as? [String: [String]] {
            for (k, v) in saved { learnedSignaturesByHost[k] = Set(v) }
        }
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler {
            StreamfreeSession.rebuildSegmentSession()
        }
    }

    func purgeDecodedCaches() {
        let sessions: [StreamfreeSession] = stateLock.withLock {
            let now = Date()
            inlinePlaylists = inlinePlaylists.filter { now.timeIntervalSince($0.value.touchedAt) < 1800 }
            streamfreeSessions = streamfreeSessions.filter { now.timeIntervalSince($0.value.touchedAt) < 1800 }
            return Array(streamfreeSessions.values)
        }
        for s in sessions {
            s.clearDecodedCache()
        }
    }

    func currentStats() -> (segments: Int, seconds: Double) {
        let localMax = stateLock.withLock {
            statsByPlaylist.values.max(by: { $0.seconds < $1.seconds }) ?? (0, 0)
        }
        let rlMax = MeineHLSResourceLoader.shared.currentStats()
        return rlMax.seconds >= localMax.seconds ? rlMax : localMax
    }

    func resetStats() {
        stateLock.lock()
        statsByPlaylist.removeAll()
        stateLock.unlock()
        MeineHLSResourceLoader.shared.resetStats()
    }

    /// Starts the local loopback proxy on an ephemeral port if not running and returns a proxied `.m3u8` URL.
    func proxiedURL(for upstreamURL: URL, assumeHLS: Bool = false) async -> URL {
        guard !CloudMediaTypeSniffer.isLocalNetworkHost(upstreamURL),
              (assumeHLS || HLSAdCleaner.isHLSURL(upstreamURL)),
              let scheme = upstreamURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return upstreamURL
        }
        let port = await ensureStarted()
        guard port > 0 else { return upstreamURL }
        return makeProxyURL(upstream: upstreamURL, port: port)
    }

    func registerInlinePlaylist(m3u8Text: String, baseURL: URL?, headers: [String: String]) async -> URL? {
        await registerInlinePlaylist(m3u8Text, baseURL: baseURL, headers: headers)
    }

    private static let ipSignedStreamHostSuffixes: [String] = [
        "ok.ru", "okcdn.ru", "mycdn.me", "vkuser.net", "vk-cdn.net", "googlevideo.com"
    ]

    /// Safely unwraps `https://streamfile.*.workers.dev/proxy?url=...` (or `/proxy?u=...`) ONLY when the inner URL
    /// is NOT IP-signed (`ok.ru`, `okcdn.ru`, `mycdn.me`, `vkuser.net`, `vk-cdn.net`, `ip=`+`sig=`), registering any
    /// `&referer=`, `&origin=`, `&ua=` parameters onto `CloudHTTPAuthRegistry` for direct CDN speeds.
    static func unwrapSafeWorkerProxyURI(_ raw: String) -> (url: String, unwrapped: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = trimmed.lowercased()
        guard low.contains(".workers.dev/proxy"),
              let comps = URLComponents(string: trimmed),
              let qItems = comps.queryItems,
              let innerRaw = qItems.first(where: { $0.name == "url" || $0.name == "u" })?.value,
              let decodedInner = innerRaw.removingPercentEncoding ?? Optional(innerRaw),
              let innerURL = URL(string: decodedInner),
              let innerHost = innerURL.host?.lowercased(),
              !innerHost.isEmpty else {
            return (raw, false)
        }
        if ipSignedStreamHostSuffixes.contains(where: { innerHost == $0 || innerHost.hasSuffix("." + $0) }) {
            return (raw, false)
        }
        let innerQueryLow = (innerURL.query ?? "").lowercased()
        if innerQueryLow.contains("ip=") && (innerQueryLow.contains("sig=") || innerQueryLow.contains("signature=") || innerQueryLow.contains("hash=")) {
            return (raw, false)
        }
        var extractedHeaders: [String: String] = [:]
        if let ref = qItems.first(where: { $0.name.caseInsensitiveCompare("referer") == .orderedSame || $0.name.caseInsensitiveCompare("ref") == .orderedSame })?.value, !ref.isEmpty {
            extractedHeaders["Referer"] = ref
        }
        if let orig = qItems.first(where: { $0.name.caseInsensitiveCompare("origin") == .orderedSame })?.value, !orig.isEmpty {
            extractedHeaders["Origin"] = orig
        }
        if let ua = qItems.first(where: { $0.name.caseInsensitiveCompare("ua") == .orderedSame || $0.name.caseInsensitiveCompare("user-agent") == .orderedSame })?.value, !ua.isEmpty {
            extractedHeaders["User-Agent"] = ua
        }
        if !extractedHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(
                host: innerHost,
                headers: extractedHeaders,
                allowHTTP: innerURL.scheme?.lowercased() == "http"
            )
        }
        return (innerURL.absoluteString, true)
    }

    /// Strips fake-PNG byte-range sentinels (`#EXT-X-BYTERANGE:20000000@<offset>` where `len >= 10_000_000` and
    /// `0 < offset <= 4096` with NO `#EXT-X-MAP`) and unwraps non-IP-signed `workers.dev/proxy` URIs.
    static func sanitizeDisguisedMediaPlaylist(_ raw: String) -> (playlist: String, strippedFakeByteRange: Bool, unwrappedWorkerProxy: Bool) {
        let normalizedTarget = HLSAdCleaner.sanitizeTargetDuration(raw)
        let hasByterange = normalizedTarget.contains("#EXT-X-BYTERANGE:")
        let hasWorkerProxy = normalizedTarget.lowercased().contains(".workers.dev/proxy")
        guard hasByterange || hasWorkerProxy else {
            return (normalizedTarget, false, false)
        }
        let isMaster = HLSAdCleaner.isMasterPlaylist(normalizedTarget)
        let hasInitMap = normalizedTarget.contains("#EXT-X-MAP")
        let lines = normalizedTarget.components(separatedBy: .newlines)
        var out: [String] = []
        out.reserveCapacity(lines.count)
        var strippedByteRange = false
        var unwrappedWorker = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !isMaster && !hasInitMap && trimmed.uppercased().hasPrefix("#EXT-X-BYTERANGE:") {
                let spec = String(trimmed.dropFirst("#EXT-X-BYTERANGE:".count)).trimmingCharacters(in: .whitespaces)
                let parts = spec.split(separator: "@")
                if parts.count == 2,
                   let byteLen = Int64(parts[0]),
                   let byteOffset = Int64(parts[1]),
                   byteLen >= 10_000_000,
                   byteOffset > 0 && byteOffset <= 4096 {
                    strippedByteRange = true
                    continue
                }
            }
            if !trimmed.isEmpty && !trimmed.hasPrefix("#") && hasWorkerProxy {
                let res = unwrapSafeWorkerProxyURI(trimmed)
                if res.unwrapped {
                    unwrappedWorker = true
                    out.append(res.url)
                    continue
                }
            } else if trimmed.contains("URI=\"") && hasWorkerProxy {
                var replaced = line
                if let r1 = replaced.range(of: "URI=\""),
                   let r2 = replaced[r1.upperBound...].range(of: "\"") {
                    let uriStr = String(replaced[r1.upperBound..<r2.lowerBound])
                    let res = unwrapSafeWorkerProxyURI(uriStr)
                    if res.unwrapped {
                        unwrappedWorker = true
                        replaced.replaceSubrange(r1.upperBound..<r2.lowerBound, with: res.url)
                    }
                }
                out.append(replaced)
                continue
            }
            out.append(line)
        }
        return (out.joined(separator: "\n"), strippedByteRange, unwrappedWorker)
    }

    /// Serves an inline `#EXTM3U` payload (e.g., from plugin `m3u8Content`) over `http://127.0.0.1:<port>/inline.m3u8`
    /// so VLCKit / fallback callers accept it, unwrapping `vax.local/p?d=` / `vax.local/fetch?url=`, rewriting relative URIs against `baseURL`,
    /// and registering headers on every segment/key host.
    func registerInlinePlaylist(_ rawM3U8: String, baseURL: URL?, headers: [String: String], forceSegmentProxy: Bool = false) async -> URL? {
        guard rawM3U8.contains("#EXTM3U") else { return nil }
        let port = await ensureStarted()
        guard port > 0 else { return nil }

        let hadVaxLocal = rawM3U8.lowercased().contains("vax.local/")
        let cleanedVax = Self.unwrapVaxLocalHLSURIs(rawM3U8)
        let san = Self.sanitizeDisguisedMediaPlaylist(cleanedVax)
        let cleanedLocal = san.playlist
        let isMaster = HLSAdCleaner.isMasterPlaylist(cleanedLocal)
        let baseResolved: String
        var masterLookaheadChoice: (url: URL, isAudioOnly: Bool, isSingleHighBitrateMuxed: Bool)?
        if let baseURL {
            if isMaster {
                if let choice = HLSPlaylistSegmentTableParser.pickLookaheadVariant(fromMaster: cleanedLocal, baseURL: baseURL) {
                    masterLookaheadChoice = choice
                }
                baseResolved = HLSAdCleaner.rewriteMasterPlaylist(cleanedLocal, baseURL: baseURL, proxySubtitles: true) { variant in
                    self.makeProxyURL(upstream: variant, port: port)
                }
            } else {
                baseResolved = Self.resolveRelativeHLSURIs(cleanedLocal, baseURL: baseURL)
            }
        } else {
            baseResolved = cleanedLocal
        }

        // Register required Referer/Origin/User-Agent headers on every segment/key host referenced inside the playlist
        if !headers.isEmpty {
            var seenHosts = Set<String>()
            if let baseHost = baseURL?.host?.lowercased() {
                seenHosts.insert(baseHost)
                CloudHTTPAuthRegistry.shared.register(
                    host: baseHost,
                    headers: headers,
                    allowHTTP: baseURL?.scheme?.lowercased() == "http"
                )
            }
            for line in baseResolved.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                var candidateURLs: [URL] = []
                if !t.hasPrefix("#"), let u = URL(string: t) {
                    candidateURLs.append(u)
                } else if t.contains("URI=\"") {
                    if let r1 = t.range(of: "URI=\""),
                       let r2 = t[r1.upperBound...].range(of: "\"") {
                        let uriStr = String(t[r1.upperBound..<r2.lowerBound])
                        if let u = URL(string: uriStr) { candidateURLs.append(u) }
                    }
                }
                for u in candidateURLs {
                    guard let h = u.host?.lowercased(), !CloudMediaTypeSniffer.isLocalNetworkHost(u) else { continue }
                    if seenHosts.insert(h).inserted {
                        CloudHTTPAuthRegistry.shared.register(
                            host: h,
                            headers: headers,
                            allowHTTP: u.scheme?.lowercased() == "http"
                        )
                    }
                }
            }
        }

        // Relay segments/keys through LocalMediaHeaderProxy ONLY on Media Playlists (NEVER on Master Playlists!)
        let rewritten: String
        if !isMaster && (forceSegmentProxy || hadVaxLocal || san.strippedFakeByteRange || san.unwrappedWorkerProxy || MeineHLSResourceLoader.playlistNeedsSegmentProxy(baseResolved, headers: headers)) {
            let relayPort = await LocalMediaHeaderProxy.shared.ensureStarted()
            if relayPort > 0, let effBase = baseURL ?? URL(string: "https://local.invalid/") {
                rewritten = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                    baseResolved,
                    baseURL: effBase,
                    port: relayPort,
                    registerHeaders: headers
                )
            } else {
                rewritten = baseResolved
            }
        } else {
            rewritten = baseResolved
        }

        let id = String(StableHash.sha256Hex(of: "\(baseURL?.absoluteString ?? "")|\(rewritten.prefix(512))|\(rewritten.count)").prefix(16))
        stateLock.lock()
        inlinePlaylists[id] = (rewritten, Date())
        if inlinePlaylists.count > 48 {
            let oldest = inlinePlaylists.sorted { $0.value.touchedAt < $1.value.touchedAt }.prefix(inlinePlaylists.count - 48)
            for (k, _) in oldest { inlinePlaylists.removeValue(forKey: k) }
        }
        stateLock.unlock()

        var urlStr = "http://127.0.0.1:\(port)/inline.m3u8?id=\(id)"
        if let baseURL {
            let encoded = Data(baseURL.absoluteString.utf8)
                .base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            urlStr += "&u=\(encoded)"
        }
        let proxyInlineURL = URL(string: urlStr)
        var skipAliases: [String] = []
        if let pStr = proxyInlineURL?.absoluteString { skipAliases.append(pStr) }
        MeineHLSResourceLoader.shared.recordHLSSkipMarkers(
            from: cleanedLocal,
            primaryURL: baseURL ?? proxyInlineURL,
            aliasKeys: skipAliases
        )
        if isMaster, let masterLookaheadChoice {
            var aliases: [String] = []
            if let pStr = proxyInlineURL?.absoluteString { aliases.append(pStr) }
            MeineHLSResourceLoader.shared.recordMasterLookaheadChoice(
                masterURL: baseURL ?? proxyInlineURL ?? masterLookaheadChoice.url,
                choice: masterLookaheadChoice,
                aliasKeys: aliases
            )
        } else if !isMaster, let effPlaylistURL = baseURL ?? proxyInlineURL, !HLSAdCleaner.isSubtitleMediaPlaylist(cleanedLocal, playlistURL: effPlaylistURL) {
            if let table = HLSPlaylistSegmentTableParser.buildTable(
                cleanedPlaylist: baseResolved,
                rawPreCleanPlaylist: cleanedLocal,
                playlistURL: effPlaylistURL,
                baseURL: baseURL,
                headers: headers
            ) {
                var aliases: [String] = []
                if let pStr = proxyInlineURL?.absoluteString { aliases.append(pStr) }
                MeineHLSResourceLoader.shared.recordSegmentTable(table, aliasKeys: aliases)
            }
        }
        return proxyInlineURL
    }

    /// Builds a 3-playlist fMP4 HLS bundle (master + video media playlist + audio media playlist)
    /// for split progressive fMP4 DASH streams (e.g., `vax.local/hls/master?v=...&a=...`).
    func registerFMP4DualTrackHLS(
        videoURL: URL,
        audioURL: URL,
        videoInitRange: String?,
        videoSize: Int64?,
        audioInitRange: String?,
        audioSize: Int64?,
        durationSeconds: Double,
        headers: [String: String]
    ) async -> URL? {
        let port = await ensureStarted()
        guard port > 0 else { return nil }
        let dur = max(1.0, durationSeconds)
        let targetDur = max(1, Int(ceil(dur)))

        func makeMediaPlaylist(mediaURL: URL, initRange: String?, totalSize: Int64?) -> String {
            var lines = [
                "#EXTM3U",
                "#EXT-X-VERSION:7",
                "#EXT-X-TARGETDURATION:\(targetDur)",
                "#EXT-X-MEDIA-SEQUENCE:0",
                "#EXT-X-PLAYLIST-TYPE:VOD"
            ]
            if let initRange, !initRange.isEmpty {
                let parts = initRange.split(separator: "-").compactMap { Int64($0) }
                if parts.count == 2, parts[1] >= parts[0] {
                    let initLen = parts[1] - parts[0] + 1
                    lines.append("#EXT-X-MAP:URI=\"\(mediaURL.absoluteString)\",BYTERANGE=\"\(initLen)@\(parts[0])\"")
                    if let totalSize, totalSize > parts[1] + 1 {
                        let mediaStart = parts[1] + 1
                        let mediaLen = totalSize - mediaStart
                        lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                        lines.append("#EXT-X-BYTERANGE:\(mediaLen)@\(mediaStart)")
                        lines.append(mediaURL.absoluteString)
                    } else {
                        lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                        lines.append(mediaURL.absoluteString)
                    }
                } else {
                    lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                    lines.append(mediaURL.absoluteString)
                }
            } else {
                lines.append("#EXTINF:\(String(format: "%.3f", dur)),")
                lines.append(mediaURL.absoluteString)
            }
            lines.append("#EXT-X-ENDLIST")
            return lines.joined(separator: "\n")
        }

        let videoM3U8 = makeMediaPlaylist(mediaURL: videoURL, initRange: videoInitRange, totalSize: videoSize)
        let audioM3U8 = makeMediaPlaylist(mediaURL: audioURL, initRange: audioInitRange, totalSize: audioSize)
        guard let vPlayURL = await registerInlinePlaylist(videoM3U8, baseURL: videoURL, headers: headers),
              let aPlayURL = await registerInlinePlaylist(audioM3U8, baseURL: audioURL, headers: headers) else {
            return nil
        }

        let master = """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Default",DEFAULT=YES,AUTOSELECT=YES,URI="\(aPlayURL.absoluteString)"
        #EXT-X-STREAM-INF:BANDWIDTH=3500000,AUDIO="aud"
        \(vPlayURL.absoluteString)
        """
        return await registerInlinePlaylist(master, baseURL: videoURL, headers: headers)
    }

    /// Registers a decrypted Streamfree VOD playlist (`streamfree.vip`) onto `http://127.0.0.1:<port>/sf/<sid>/index.m3u8`,
    /// stripping its fake `SAMPLE-AES` `#EXT-X-KEY`, serving its CMAF fMP4 `init.mp4`, skipping any 70-byte fake-PNG decoy
    /// `seg[0]`, and transparently stripping/unshuffling disguised-PNG segments on demand with full HTTP `Range` support.
    func registerStreamfreePlaylist(
        m3u8Text: String,
        initSegment: Data?,
        checksumHex: String,
        userAgent: String
    ) async -> URL? {
        guard m3u8Text.contains("#EXTM3U") else { return nil }
        let port = await ensureStarted()
        guard port > 0 else { return nil }

        let effectiveChecksumHex = checksumHex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (StreamfreeSegmentDecoder.extractKeyIDHex(fromM3U8: m3u8Text) ?? "")
            : checksumHex.trimmingCharacters(in: .whitespacesAndNewlines)
        let checksumKey = StreamfreeSegmentDecoder.parseHex(effectiveChecksumHex)
        let validInit: Data? = (initSegment?.isEmpty == false) ? initSegment : nil
        let isFMP4 = validInit != nil
        let segExt = isFMP4 ? "m4s" : "ts"

        let rawSegments = StreamfreeSegmentDecoder.extractSegmentURLs(fromM3U8: m3u8Text)
        guard !rawSegments.isEmpty else { return nil }

        // Probe seg[0] on fMP4 TikTok CDN playlists (4K `/embed/vt/*` prepends a 70-byte decoy PNG that decodes to 0 bytes!).
        var dropIndices: Set<Int> = []
        if isFMP4, let firstSegStr = rawSegments.first, let firstSegURL = URL(string: firstSegStr) {
            if await Self.isTinyDecoySegment(url: firstSegURL, userAgent: userAgent) {
                dropIndices.insert(0)
            }
        }

        let sid = String(StableHash.sha256Hex(of: "sf|\(m3u8Text.prefix(512))|\(rawSegments.count)|\(effectiveChecksumHex)").prefix(16))
        let baseURLStr = "http://127.0.0.1:\(port)/sf/\(sid)"
        let initURLStr: String? = isFMP4 ? "\(baseURLStr)/init.mp4" : nil
        let built = StreamfreeSegmentDecoder.buildSanitizedPlaylist(
            rawM3U8: m3u8Text,
            baseURLString: baseURLStr,
            initURLString: initURLStr,
            segmentExtension: segExt,
            dropSegmentIndices: dropIndices
        )
        guard !built.segmentURLs.isEmpty else { return nil }

        let session = StreamfreeSession(
            id: sid,
            playlistBody: built.playlist,
            initSegment: validInit,
            checksumKey: checksumKey,
            segmentURLs: built.segmentURLs,
            userAgent: userAgent,
            isFMP4: isFMP4
        )
        stateLock.lock()
        streamfreeSessions[sid] = session
        if streamfreeSessions.count > 8 {
            let oldest = streamfreeSessions.sorted { $0.value.touchedAt < $1.value.touchedAt }.prefix(streamfreeSessions.count - 8)
            for (k, _) in oldest { streamfreeSessions.removeValue(forKey: k) }
        }
        stateLock.unlock()

        return URL(string: "\(baseURLStr)/index.m3u8")
    }

    private static func isTinyDecoySegment(url: URL, userAgent: String) async -> Bool {
        func extractDeclaredLength(from http: HTTPURLResponse) -> Int64? {
            if let xLen = http.value(forHTTPHeaderField: "X-Length"), let n = Int64(xLen.trimmingCharacters(in: .whitespaces)), n >= 0 {
                return n
            }
            if let cr = http.value(forHTTPHeaderField: "Content-Range"),
               let slash = cr.lastIndex(of: "/"),
               let total = Int64(cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)),
               total >= 0 {
                return total
            }
            if let cl = http.value(forHTTPHeaderField: "Content-Length"), let n = Int64(cl.trimmingCharacters(in: .whitespaces)), n >= 0 {
                return n
            }
            if http.expectedContentLength >= 0 {
                return http.expectedContentLength
            }
            return nil
        }

        var headReq = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.1)
        headReq.httpMethod = "HEAD"
        headReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let (_, resp) = try? await StreamfreeSession.segmentSession.data(for: headReq),
           let http = resp as? HTTPURLResponse,
           (200..<300).contains(http.statusCode),
           let total = extractDeclaredLength(from: http) {
            return total <= 72
        }

        var rangeReq = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.1)
        rangeReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        rangeReq.setValue("bytes=0-72", forHTTPHeaderField: "Range")
        if let (data, resp) = try? await StreamfreeSession.segmentSession.data(for: rangeReq),
           let http = resp as? HTTPURLResponse,
           (200..<300).contains(http.statusCode) {
            if let total = extractDeclaredLength(from: http) {
                return total <= 72
            }
            return data.count <= 72
        }
        return false
    }

    private static func unwrapSingleVaxLocalURI(_ raw: String) -> String {
        let s = raw.replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.lowercased().contains("vax.local/") else { return raw }
        let unwrapped = VaxHTTPReqSpec.unwrapVaxLocal(s)
        if !unwrapped.url.isEmpty, unwrapped.url != s {
            if !unwrapped.headers.isEmpty, let u = URL(string: unwrapped.url), let h = u.host?.lowercased() {
                CloudHTTPAuthRegistry.shared.register(
                    host: h,
                    headers: unwrapped.headers,
                    allowHTTP: u.scheme?.lowercased() == "http"
                )
            }
            return unwrapped.url
        }
        return raw
    }

    static func unwrapVaxLocalHLSURIs(_ raw: String) -> String {
        guard raw.lowercased().contains("vax.local/") else { return raw }
        let lines = raw.components(separatedBy: .newlines)
        return lines.map { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return line }
            if !trimmed.hasPrefix("#") {
                return unwrapSingleVaxLocalURI(trimmed)
            }
            if trimmed.contains("URI=\"") {
                var replaced = line
                if let r1 = replaced.range(of: "URI=\""),
                   let r2 = replaced[r1.upperBound...].range(of: "\"") {
                    let uriStr = String(replaced[r1.upperBound..<r2.lowerBound])
                    let unwrapped = unwrapSingleVaxLocalURI(uriStr)
                    if unwrapped != uriStr {
                        replaced.replaceSubrange(r1.upperBound..<r2.lowerBound, with: unwrapped)
                    }
                }
                return replaced
            }
            return line
        }.joined(separator: "\n")
    }

    static func resolveRelativeHLSURIs(_ raw: String, baseURL: URL) -> String {
        let lines = raw.components(separatedBy: .newlines)
        var out: [String] = []
        out.reserveCapacity(lines.count)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                out.append(line)
                continue
            }
            if !trimmed.hasPrefix("#") {
                let unwrapped = unwrapSingleVaxLocalURI(trimmed)
                if let resolved = URL(string: unwrapped, relativeTo: baseURL)?.absoluteURL {
                    out.append(resolved.absoluteString)
                } else {
                    out.append(unwrapped)
                }
            } else if trimmed.contains("URI=\"") {
                var replaced = line
                if let r1 = replaced.range(of: "URI=\""),
                   let r2 = replaced[r1.upperBound...].range(of: "\"") {
                    let uriStr = unwrapSingleVaxLocalURI(String(replaced[r1.upperBound..<r2.lowerBound]))
                    if let resolved = URL(string: uriStr, relativeTo: baseURL)?.absoluteURL {
                        replaced.replaceSubrange(r1.upperBound..<r2.lowerBound, with: resolved.absoluteString)
                    } else {
                        replaced.replaceSubrange(r1.upperBound..<r2.lowerBound, with: uriStr)
                    }
                }
                out.append(replaced)
            } else {
                out.append(line)
            }
        }
        return out.joined(separator: "\n")
    }

    static func decodeUpstreamURL(from proxyURL: URL) -> URL? {
        guard proxyURL.path.contains("proxy.m3u8") || proxyURL.path.contains("inline.m3u8"),
              let comps = URLComponents(url: proxyURL, resolvingAgainstBaseURL: false),
              let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value else {
            return nil
        }
        return decodeBase64URLString(encoded)
    }

    private func makeProxyURL(upstream: URL, port: UInt16) -> URL {
        if upstream.host == "127.0.0.1" || upstream.host == "localhost" {
            return upstream
        }
        let encoded = Data(upstream.absoluteString.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "http://127.0.0.1:\(port)/proxy.m3u8?u=\(encoded)") ?? upstream
    }

    private static func decodeBase64URLString(_ raw: String) -> URL? {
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
            let targetPort = preferredPort
            stateLock.unlock()

            queue.async { [weak self] in
                guard let self else { return }
                func buildListener(port: NWEndpoint.Port) throws -> NWListener {
                    let params = NWParameters.tcp
                    params.allowLocalEndpointReuse = true
                    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
                    return try NWListener(using: params)
                }
                do {
                    let newListener: NWListener
                    if targetPort > 0, let nwPort = NWEndpoint.Port(rawValue: targetPort),
                       let reused = try? buildListener(port: nwPort) {
                        newListener = reused
                    } else {
                        newListener = try buildListener(port: .any)
                    }

                    newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let port = newListener?.port?.rawValue ?? 0
                            self.stateLock.lock()
                            if self.startToken == token {
                                self.listeningPort = port
                                if port > 0 { self.preferredPort = port }
                            }
                            self.stateLock.unlock()
                            self.finishPendingStarts(port: port)
                        case .failed, .cancelled:
                            self.tearDownListener(expectedToken: token)
                        case .waiting:
                            let alreadyStarted: Bool = self.stateLock.withLock {
                                self.startToken == token && self.listeningPort != 0
                            }
                            if alreadyStarted {
                                self.tearDownListener(expectedToken: token)
                            }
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
                  let comps = URLComponents(string: "http://127.0.0.1\(parts[1])") else {
                self.sendResponse(conn: conn, status: "400 Bad Request", contentType: "text/plain", body: Data())
                return
            }
            let isHead = parts[0].uppercased() == "HEAD"
            if comps.path.hasPrefix("/sf/") {
                let rangeHeader = Self.extractRangeHeader(from: reqText)
                self.handleStreamfreeRequest(path: comps.path, rangeHeader: rangeHeader, headOnly: isHead, conn: conn)
                return
            }
            if comps.path.contains("inline.m3u8"),
               let inlineID = comps.queryItems?.first(where: { $0.name == "id" })?.value {
                self.stateLock.lock()
                let hit = self.inlinePlaylists[inlineID]?.body
                if hit != nil { self.inlinePlaylists[inlineID]?.touchedAt = Date() }
                self.stateLock.unlock()
                if let bodyStr = hit {
                    self.sendResponse(
                        conn: conn,
                        status: "200 OK",
                        contentType: "application/vnd.apple.mpegurl",
                        body: Data(bodyStr.utf8),
                        headOnly: isHead
                    )
                } else {
                    self.sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: isHead)
                }
                return
            }
            guard let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
                  let upstream = Self.decodeBase64URLString(encoded) else {
                self.sendResponse(conn: conn, status: "400 Bad Request", contentType: "text/plain", body: Data(), headOnly: isHead)
                return
            }

            Task {
                await self.serveCleanedPlaylist(upstream: upstream, conn: conn, headOnly: isHead)
            }
        }
    }

    private static func extractRangeHeader(from reqText: String) -> String? {
        for rawLine in reqText.components(separatedBy: .newlines).dropFirst() {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { break }
            if line.lowercased().hasPrefix("range:") {
                let val = String(line.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
                return val.isEmpty ? nil : val
            }
        }
        return nil
    }

    private func handleStreamfreeRequest(path: String, rangeHeader: String?, headOnly: Bool, conn: NWConnection) {
        let comps = path.split(separator: "/").map(String.init)
        // Expected: ["sf", "<sid>", "index.m3u8" | "init.mp4" | "seg", "<idx>.(m4s|ts)"]
        guard comps.count >= 3, comps[0] == "sf" else {
            sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: headOnly)
            return
        }
        let sid = comps[1]
        let session: StreamfreeSession? = stateLock.withLock {
            let s = streamfreeSessions[sid]
            s?.touchedAt = Date()
            return s
        }
        guard let session else {
            sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: headOnly)
            return
        }

        if comps[2] == "index.m3u8" {
            sendResponse(
                conn: conn,
                status: "200 OK",
                contentType: "application/vnd.apple.mpegurl; charset=utf-8",
                body: Data(session.playlistBody.utf8),
                headOnly: headOnly
            )
            return
        }
        if comps[2] == "init.mp4" {
            guard let initData = session.initSegment else {
                sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: headOnly)
                return
            }
            sendBinaryResponse(conn: conn, contentType: "video/mp4", data: initData, rangeHeader: rangeHeader, headOnly: headOnly)
            return
        }
        if comps[2] == "seg", comps.count >= 4 {
            let segFile = comps[3]
            let idxStr = segFile.split(separator: ".").first.map(String.init) ?? ""
            guard let segIdx = Int(idxStr), segIdx >= 0, segIdx < session.segmentURLs.count else {
                sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: headOnly)
                return
            }
            let ctype = segFile.lowercased().hasSuffix(".m4s") || session.isFMP4 ? "video/mp4" : "video/mp2t"
            Task { [weak self] in
                guard let self else {
                    conn.cancel()
                    return
                }
                guard let decoded = await session.fetchDecodedSegment(at: segIdx), !decoded.isEmpty else {
                    self.sendResponse(conn: conn, status: "502 Bad Gateway", contentType: "text/plain", body: Data(), headOnly: headOnly)
                    return
                }
                self.sendBinaryResponse(conn: conn, contentType: ctype, data: decoded, rangeHeader: rangeHeader, headOnly: headOnly)
            }
            return
        }
        sendResponse(conn: conn, status: "404 Not Found", contentType: "text/plain", body: Data(), headOnly: headOnly)
    }

    private func serveCleanedPlaylist(upstream: URL, conn: NWConnection, headOnly: Bool = false) async {
        var req = URLRequest(url: upstream)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = 15
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        }

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            sendResponse(conn: conn, status: "502 Bad Gateway", contentType: "text/plain", body: Data())
            return
        }

        let effectiveBase = resp.url ?? upstream
        let inherited = CloudHTTPAuthRegistry.shared.headers(for: upstream)
        if let upHost = upstream.host?.lowercased(),
           let effHost = effectiveBase.host?.lowercased(),
           upHost != effHost, !inherited.isEmpty {
            let safe = MeineHLSResourceLoader.segmentSafeHeaders(from: inherited, for: effectiveBase)
            CloudHTTPAuthRegistry.shared.register(
                host: effHost,
                headers: safe,
                allowHTTP: effectiveBase.scheme?.lowercased() == "http"
            )
        }
        stateLock.lock()
        let port = listeningPort
        let hostKey = effectiveBase.host?.lowercased() ?? "default"
        let knownSigs = learnedSignaturesByHost[hostKey] ?? []
        stateLock.unlock()

        let hadVaxLocal = raw.lowercased().contains("vax.local/")
        let unwrappedVax = Self.unwrapVaxLocalHLSURIs(raw)
        let san = Self.sanitizeDisguisedMediaPlaylist(unwrappedVax)
        let unwrappedRaw = san.playlist
        MeineHLSResourceLoader.shared.recordHLSSkipMarkers(
            from: unwrappedRaw,
            primaryURL: effectiveBase,
            aliasKeys: [upstream.absoluteString]
        )
        let finalPlaylist: String
        if HLSAdCleaner.isMasterPlaylist(unwrappedRaw) {
            finalPlaylist = HLSAdCleaner.rewriteMasterPlaylist(unwrappedRaw, baseURL: effectiveBase, proxySubtitles: true) { variantURL in
                if !inherited.isEmpty, let vh = variantURL.host?.lowercased() {
                    var safe = MeineHLSResourceLoader.segmentSafeHeaders(from: inherited, for: variantURL)
                    if let cookie = inherited.first(where: { $0.key.lowercased() == "cookie" })?.value, !cookie.isEmpty {
                        safe["Cookie"] = cookie
                    }
                    CloudHTTPAuthRegistry.shared.register(
                        host: vh,
                        headers: safe,
                        allowHTTP: variantURL.scheme?.lowercased() == "http"
                    )
                }
                return self.makeProxyURL(upstream: variantURL, port: port)
            }
        } else {
            let isSubtitlePlaylist = HLSAdCleaner.isSubtitleMediaPlaylist(unwrappedRaw, playlistURL: effectiveBase)
            let cleanedMedia: String
            if isSubtitlePlaylist {
                cleanedMedia = Self.resolveRelativeHLSURIs(unwrappedRaw, baseURL: effectiveBase)
            } else {
                let cleaned = HLSAdCleaner.cleanMediaPlaylist(unwrappedRaw, baseURL: effectiveBase, knownAdSignatures: knownSigs)
                cleanedMedia = cleaned.cleanedPlaylist
                if cleaned.removedSegments > 0 || !cleaned.learnedSignatures.isEmpty {
                    stateLock.lock()
                    if statsByPlaylist.count > 64 { statsByPlaylist.removeAll(keepingCapacity: true) }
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
            if hadVaxLocal || san.strippedFakeByteRange || san.unwrappedWorkerProxy || MeineHLSResourceLoader.playlistNeedsSegmentProxy(cleanedMedia, headers: inherited) {
                let relayPort = await LocalMediaHeaderProxy.shared.ensureStarted()
                if relayPort > 0 {
                    finalPlaylist = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                        cleanedMedia,
                        baseURL: effectiveBase,
                        port: relayPort,
                        registerHeaders: inherited
                    )
                } else {
                    finalPlaylist = cleanedMedia
                }
            } else {
                finalPlaylist = cleanedMedia
            }
        }

        sendResponse(
            conn: conn,
            status: "200 OK",
            contentType: "application/vnd.apple.mpegurl; charset=utf-8",
            body: Data(finalPlaylist.utf8),
            headOnly: headOnly
        )
    }

    private func sendResponse(conn: NWConnection, status: String, contentType: String, body: Data, headOnly: Bool = false) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n"
        var payload = Data(header.utf8)
        if !headOnly {
            payload.append(body)
        }
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func sendBinaryResponse(
        conn: NWConnection,
        contentType: String,
        data: Data,
        rangeHeader: String?,
        headOnly: Bool
    ) {
        let total = data.count
        var start = 0
        var end = max(0, total - 1)
        var isPartial = false

        if let rawRange = rangeHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawRange.lowercased().hasPrefix("bytes="),
           total > 0 {
            let spec = String(rawRange.dropFirst(6)).split(separator: ",").first.map(String.init) ?? ""
            let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2 {
                if parts[0].isEmpty, let suffix = Int(parts[1]), suffix > 0 {
                    start = max(0, total - suffix)
                    end = total - 1
                    isPartial = true
                } else if let s = Int(parts[0]) {
                    let e = parts[1].isEmpty ? (total - 1) : (Int(parts[1]) ?? (total - 1))
                    if s < 0 || s >= total || e < s {
                        let hdr = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(total)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                        conn.send(content: Data(hdr.utf8), completion: .contentProcessed { _ in conn.cancel() })
                        return
                    }
                    start = s
                    end = min(e, total - 1)
                    isPartial = true
                }
            }
        }

        let length = total == 0 ? 0 : (end - start + 1)
        var header = isPartial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Accept-Ranges: bytes\r\n"
        if isPartial {
            header += "Content-Range: bytes \(start)-\(end)/\(total)\r\n"
        }
        header += "Content-Length: \(length)\r\n"
        header += "Cache-Control: no-store\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n"

        let headerData = Data(header.utf8)
        if headOnly || length == 0 {
            conn.send(content: headerData, completion: .contentProcessed { _ in conn.cancel() })
            return
        }
        conn.send(content: headerData, completion: .contentProcessed { [weak self] err in
            if err != nil {
                conn.cancel()
                return
            }
            self?.sendBodyChunks(conn: conn, data: data, offset: start, endExclusive: end + 1)
        })
    }

    private func sendBodyChunks(conn: NWConnection, data: Data, offset: Int, endExclusive: Int) {
        guard offset < endExclusive else {
            conn.cancel()
            return
        }
        let chunkSize = 262_144
        let nextEnd = min(endExclusive, offset + chunkSize)
        let slice = data.subdata(in: offset..<nextEnd)
        conn.send(content: slice, completion: .contentProcessed { [weak self] err in
            if err != nil || nextEnd >= endExclusive {
                conn.cancel()
                return
            }
            self?.sendBodyChunks(conn: conn, data: data, offset: nextEnd, endExclusive: endExclusive)
        })
    }
}

// MARK: - Localhost HTTP Byte-Range Header Relay for VLCKit (Fixes Dropped :http-header= Auth/Cookie/Referer)

/// Lightweight loopback HTTP proxy on `127.0.0.1` that streams remote media with `Range:` byte-range support
/// while injecting `CloudHTTPAuthRegistry` headers (`Authorization`, `Cookie`, `Referer`, `Origin`, `User-Agent`)
/// that VLCKit 4 cannot pass natively.
final class LocalMediaHeaderProxy: @unchecked Sendable {
    static let shared = LocalMediaHeaderProxy()

    fileprivate final class RelaySessionBox: @unchecked Sendable {
        let lock = NSLock()
        var currentTaskID: Int = 0
        var closed = false
        let sendQueue = DispatchQueue(label: "app.meine.media.header.proxy.conn", qos: .userInitiated)
    }

    fileprivate final class ActiveRelay: @unchecked Sendable {
        let taskID: Int
        let method: String
        let upstream: URL
        let relayedViaWorker: Bool
        let rangeHeader: String?
        /// Immutable byte offset of the client's original request (never shifts across mid-stream resumes!).
        let originalRequestedStart: Int64
        /// Start byte of this specific upstream Range task.
        let requestedStart: Int64
        let requestedEndExclusive: Int64?
        let filenameHint: String?
        let badgeHint: String?
        let isSegmentRelay: Bool
        let isEncryptedSegment: Bool
        let isFMP4Segment: Bool
        let isKeyRelay: Bool
        let cacheSegmentToDisk: Bool
        let didRetryDrive: Bool
        let usedHotCDN: Bool
        let didRetryHotCDNFallback: Bool
        let resumeAttempts: Int
        let skipHeadersOnResume: Bool
        let priorBytesForwarded: Int64
        let conn: NWConnection
        let sessionBox: RelaySessionBox
        weak var task: URLSessionDataTask?
        let lock = NSLock()
        var headersSent = false
        var finished = false
        var inFlightBytes = 0
        /// Bytes forwarded strictly by THIS URLSessionDataTask (add `priorBytesForwarded` for total).
        var segmentBytesForwarded: Int64 = 0
        /// Fake image/HTML header bytes stripped before MPEG-TS sync byte 0x47 (must be added to Range resume offset!).
        var strippedPrefixBytes: Int64 = 0
        /// Optional exact payload byte cap (e.g. PNG `tsDa` chunk length excluding trailing 16-byte PNG CRC32 + IEND trailer).
        var maxStrippedPayloadBytes: Int64? = nil
        var expectedBodyLength: Int64? = nil
        var isSuspended = false
        var isInspectingHTMLOrError = false
        var isBufferingHLSPlaylist = false
        var isBufferingSniffProbe = false
        var isCapturingForDiskCache = false
        var responseHTTP: HTTPURLResponse?
        var errorHTMLBuffer = Data()
        var hlsPlaylistBuffer = Data()
        var sniffBuffer = Data()
        var diskCacheBuffer = Data()

        init(
            taskID: Int,
            method: String,
            upstream: URL,
            relayedViaWorker: Bool = false,
            rangeHeader: String?,
            originalRequestedStart: Int64? = nil,
            filenameHint: String?,
            badgeHint: String?,
            isSegmentRelay: Bool = false,
            isEncryptedSegment: Bool = false,
            isFMP4Segment: Bool = false,
            isKeyRelay: Bool = false,
            cacheSegmentToDisk: Bool = false,
            didRetryDrive: Bool,
            usedHotCDN: Bool = false,
            didRetryHotCDNFallback: Bool = false,
            resumeAttempts: Int = 0,
            skipHeadersOnResume: Bool = false,
            priorBytesForwarded: Int64 = 0,
            strippedPrefixBytes: Int64 = 0,
            expectedBodyLength: Int64? = nil,
            conn: NWConnection,
            sessionBox: RelaySessionBox
        ) {
            self.taskID = taskID
            self.method = method
            self.upstream = upstream
            self.relayedViaWorker = relayedViaWorker
            self.rangeHeader = rangeHeader
            let parsed = LocalMediaHeaderProxy.parseByteRange(rangeHeader)
            self.requestedStart = parsed?.start ?? 0
            self.originalRequestedStart = originalRequestedStart ?? (parsed?.start ?? 0)
            self.requestedEndExclusive = parsed?.endExclusive
            self.filenameHint = filenameHint
            self.badgeHint = badgeHint
            self.isSegmentRelay = isSegmentRelay
            self.isEncryptedSegment = isEncryptedSegment
            self.isFMP4Segment = isFMP4Segment
            self.isKeyRelay = isKeyRelay
            self.cacheSegmentToDisk = cacheSegmentToDisk
            self.didRetryDrive = didRetryDrive
            self.usedHotCDN = usedHotCDN
            self.didRetryHotCDNFallback = didRetryHotCDNFallback
            self.resumeAttempts = resumeAttempts
            self.skipHeadersOnResume = skipHeadersOnResume
            self.headersSent = skipHeadersOnResume
            self.priorBytesForwarded = priorBytesForwarded
            self.strippedPrefixBytes = strippedPrefixBytes
            self.expectedBodyLength = expectedBodyLength
            self.conn = conn
            self.sessionBox = sessionBox
        }
    }

    private final class RelaySessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        weak var owner: LocalMediaHeaderProxy?
        private let lock = NSLock()
        private var relays: [Int: ActiveRelay] = [:]

        func register(_ relay: ActiveRelay) {
            lock.lock()
            relays[relay.taskID] = relay
            lock.unlock()
            relay.sessionBox.lock.lock()
            relay.sessionBox.currentTaskID = relay.taskID
            relay.sessionBox.lock.unlock()
        }

        func cancel(taskID: Int) {
            lock.lock()
            let relay = relays.removeValue(forKey: taskID)
            lock.unlock()
            if let relay {
                relay.lock.lock()
                relay.finished = true
                relay.isCapturingForDiskCache = false
                relay.diskCacheBuffer.removeAll(keepingCapacity: false)
                let wasSuspended = relay.isSuspended
                relay.isSuspended = false
                let t = relay.task
                relay.lock.unlock()
                // CRITICAL: CFNetwork leaks suspended tasks if cancelled without resuming first!
                if wasSuspended { t?.resume() }
                t?.cancel()
            }
        }

        func cancelAll(preservingCanonicalKey: String? = nil) {
            lock.lock()
            var toCancel: [ActiveRelay] = []
            if let preservingCanonicalKey, !preservingCanonicalKey.isEmpty {
                var kept: [Int: ActiveRelay] = [:]
                for (id, relay) in relays {
                    if CloudMediaChunkBuffer.canonicalKey(for: relay.upstream) == preservingCanonicalKey {
                        kept[id] = relay
                    } else {
                        toCancel.append(relay)
                    }
                }
                relays = kept
            } else {
                toCancel = Array(relays.values)
                relays.removeAll()
            }
            lock.unlock()
            for relay in toCancel {
                relay.lock.lock()
                relay.finished = true
                relay.isCapturingForDiskCache = false
                relay.diskCacheBuffer.removeAll(keepingCapacity: false)
                let wasSuspended = relay.isSuspended
                relay.isSuspended = false
                let t = relay.task
                relay.lock.unlock()
                relay.sessionBox.lock.lock()
                relay.sessionBox.closed = true
                relay.sessionBox.lock.unlock()
                if wasSuspended { t?.resume() }
                t?.cancel()
                relay.conn.cancel()
            }
        }

        private func lookup(_ taskID: Int) -> ActiveRelay? {
            lock.lock()
            let r = relays[taskID]
            lock.unlock()
            return r
        }

        private func remove(_ taskID: Int) -> ActiveRelay? {
            lock.lock()
            let r = relays.removeValue(forKey: taskID)
            lock.unlock()
            return r
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            let relay = lookup(task.taskIdentifier)
            SafeRedirectDelegate.shared.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request
            ) { sanitized in
                guard var req = sanitized else {
                    completionHandler(nil)
                    return
                }
                if let relay, let destURL = req.url {
                    let inherited = CloudHTTPAuthRegistry.shared.headers(for: relay.upstream)
                    let safe = MeineHLSResourceLoader.segmentSafeHeaders(from: inherited, for: destURL)
                    for (k, v) in safe {
                        let lk = k.lowercased()
                        if (lk == "referer" || lk == "origin" || lk == "user-agent"),
                           req.value(forHTTPHeaderField: k) == nil {
                            req.setValue(v, forHTTPHeaderField: k)
                        }
                    }
                }
                completionHandler(req)
            }
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            guard let relay = lookup(dataTask.taskIdentifier) else {
                completionHandler(.cancel)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                _ = remove(dataTask.taskIdentifier)
                if !relay.skipHeadersOnResume {
                    LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                } else {
                    relay.conn.cancel()
                }
                completionHandler(.cancel)
                return
            }

            let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let isOAuthGoogleAPI = (relay.upstream.host ?? "").lowercased() == "www.googleapis.com"
            let isHTMLOrAuthError = (ctype.contains("text/html") && (200..<300).contains(http.statusCode))
                || (!isOAuthGoogleAPI && http.statusCode == 401)
                || http.statusCode == 403
                || http.statusCode == 410
            let isDriveUpstream = DrivePublicResolver.isGoogleDriveDownloadURL(relay.upstream)
                || (relay.upstream.host?.lowercased().contains("googleusercontent.com") ?? false)

            // If a cached hot CDN edge URL expired (4xx/5xx/HTML), evict and fall back once to canonical URL immediately!
            if relay.usedHotCDN && !relay.didRetryHotCDNFallback && (http.statusCode >= 400 || isHTMLOrAuthError) {
                _ = remove(dataTask.taskIdentifier)
                completionHandler(.cancel)
                if let owner {
                    owner.fallbackFromExpiredHotCDN(relay: relay)
                } else {
                    relay.conn.cancel()
                }
                return
            }

            // Capture ephemeral hot CDN edge URL (e.g. doc-*-docs.googleusercontent.com) for 180s zero-redirect seeks!
            if (200..<300).contains(http.statusCode),
               !ctype.contains("text/html"),
               let finalURL = http.url,
               CloudMediaTypeSniffer.isEphemeralRedirectURL(finalURL) {
                owner?.recordHotCDN(finalURL, for: relay.upstream)
            }

            if isHTMLOrAuthError && !relay.didRetryDrive && isDriveUpstream {
                relay.lock.lock()
                relay.isInspectingHTMLOrError = true
                relay.responseHTTP = http
                relay.lock.unlock()
                completionHandler(.allow)
                return
            }

            // On a transparent mid-stream Range-resume, verify the server honored 206 Partial Content;
            // headers were already transmitted on the initial response so just stream body bytes seamlessly!
            if relay.skipHeadersOnResume {
                if http.statusCode != 206 {
                    _ = remove(dataTask.taskIdentifier)
                    relay.conn.cancel()
                    completionHandler(.cancel)
                    return
                }
                relay.lock.lock()
                relay.responseHTTP = http
                let alreadyFinished = relay.finished
                relay.lock.unlock()
                completionHandler(alreadyFinished ? .cancel : .allow)
                return
            }

            // Buffer small HLS playlists (.m3u8) so relative & cross-host variant/segment/key URIs are rewritten
            // back through LocalMediaHeaderProxy (prevents 400 Bad Request / 403 Forbidden on header-gated IPTV HLS!).
            let isHLSResponse = relay.method == "GET"
                && (200..<300).contains(http.statusCode)
                && (ctype.contains("mpegurl")
                    || HLSAdCleaner.isHLSURL(relay.upstream)
                    || (http.url.map { HLSAdCleaner.isHLSURL($0) } ?? false))
            if isHLSResponse {
                relay.lock.lock()
                relay.responseHTTP = http
                relay.isBufferingHLSPlaylist = true
                let alreadyFinished = relay.finished
                relay.lock.unlock()
                completionHandler(alreadyFinished ? .cancel : .allow)
                return
            }

            let rawCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let startsAtByteZero = LocalMediaHeaderProxy.rangeStartsAtZero(relay.rangeHeader)
            let isDisguisedSegment = relay.isSegmentRelay
                || rawCT.hasPrefix("image/")
                || rawCT.contains("text/html")
                || LocalMediaHeaderProxy.isDisguisedSegmentExtension(relay.upstream)
                || (http.url.map { LocalMediaHeaderProxy.isDisguisedSegmentExtension($0) } ?? false)
            // CRITICAL: NEVER sniff or strip bytes on AES-128 / SAMPLE-AES encrypted segments — stripping even 1 byte
            // destroys 16-byte CBC block alignment and triggers AVFoundation -12645 / -11800!
            let needsSniff = relay.method == "GET"
                && !relay.isKeyRelay
                && !relay.isEncryptedSegment
                && startsAtByteZero
                && (rawCT.isEmpty || rawCT.contains("octet-stream") || rawCT.contains("force-download") || rawCT.contains("text/plain") || isDisguisedSegment)
            relay.lock.lock()
            relay.responseHTTP = http
            if relay.expectedBodyLength == nil {
                if let clStr = http.value(forHTTPHeaderField: "Content-Length"), let cl = Int64(clStr), cl > 0 {
                    relay.expectedBodyLength = cl
                } else if let total = CloudStreamResourceLoader.parseTotalContentLength(from: http), total > 0 {
                    let endExcl = relay.requestedEndExclusive ?? total
                    relay.expectedBodyLength = max(0, min(endExcl, total) - relay.requestedStart)
                }
            }
            let hasNoClientRange = (relay.rangeHeader == nil || relay.rangeHeader?.isEmpty == true)
            let isEligibleForDiskCache = relay.cacheSegmentToDisk
                && relay.isSegmentRelay
                && !relay.isKeyRelay
                && relay.method == "GET"
                && hasNoClientRange
                && !relay.skipHeadersOnResume
                && relay.priorBytesForwarded == 0
                && http.statusCode == 200
                && http.value(forHTTPHeaderField: "Content-Range") == nil
                && (relay.expectedBodyLength == nil || relay.expectedBodyLength! <= Int64(HLSHotSegmentCache.maxSingleSegmentBytes))
            if isEligibleForDiskCache {
                relay.isCapturingForDiskCache = true
                if let exp = relay.expectedBodyLength, exp > 0 {
                    relay.diskCacheBuffer.reserveCapacity(min(Int(exp), 2_097_152))
                }
            }
            if needsSniff {
                relay.isBufferingSniffProbe = true
                relay.lock.unlock()
                completionHandler(.allow)
                return
            }
            let alreadyFinished = relay.finished
            if !alreadyFinished {
                relay.headersSent = true
                if relay.method == "HEAD" { relay.finished = true }
            }
            relay.lock.unlock()
            if alreadyFinished {
                completionHandler(.cancel)
                return
            }

            let headerBlob = buildHTTPHeaderBlob(from: http, relay: relay, sniffBytes: nil)
            if relay.method == "HEAD" {
                _ = remove(relay.taskID)
                // CRITICAL: Capture `relay` strongly so `HEAD` response is ALWAYS sent after `remove(taskID)`!
                relay.sessionBox.sendQueue.async {
                    relay.conn.send(content: headerBlob, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        relay.lock.lock()
                        let t = relay.task
                        relay.lock.unlock()
                        t?.cancel()
                        relay.conn.cancel()
                    })
                }
            } else {
                // Capture `relay` strongly until header write completes so short Range probes never lose headers!
                relay.sessionBox.sendQueue.async { [weak self] in
                    guard let self else { return }
                    relay.conn.send(content: headerBlob, completion: .contentProcessed { [weak self] err in
                        guard let self else { return }
                        if err != nil {
                            self.cancel(taskID: relay.taskID)
                            relay.conn.cancel()
                        }
                    })
                }
            }

            completionHandler(relay.method == "HEAD" ? .cancel : .allow)
        }

        private func buildHTTPHeaderBlob(
            from http: HTTPURLResponse,
            relay: ActiveRelay,
            sniffBytes: Data?,
            forcedContentType: String? = nil,
            strippedPrefixBytes: Int = 0,
            exactContentLength: Int64? = nil
        ) -> Data {
            let statusReason = LocalMediaHeaderProxy.asciiHTTPReasonPhrase(for: http.statusCode)
            var headerLines = ["HTTP/1.1 \(http.statusCode) \(statusReason)"]
            let disp = http.value(forHTTPHeaderField: "Content-Disposition")
            let rawCT = http.value(forHTTPHeaderField: "Content-Type")
            if relay.isKeyRelay {
                headerLines.append("Content-Type: application/octet-stream")
            } else if let forcedContentType, !forcedContentType.isEmpty {
                headerLines.append("Content-Type: \(forcedContentType)")
            } else if relay.isEncryptedSegment {
                let normalized = LocalMediaHeaderProxy.normalizeSegmentMimeType(
                    upstreamContentType: rawCT,
                    isFMP4: relay.isFMP4Segment
                )
                headerLines.append("Content-Type: \(normalized)")
            } else {
                let isLikelyAESKey = !relay.isSegmentRelay
                    && ((relay.upstream.pathExtension.lowercased() == "key")
                        || (sniffBytes?.count == 16 && (relay.expectedBodyLength == nil || relay.expectedBodyLength == 16)))
                let sniffed = isLikelyAESKey ? nil : CloudMediaTypeSniffer.infer(
                    dataPrefix: LocalMediaHeaderProxy.rangeStartsAtZero(relay.rangeHeader) ? sniffBytes : nil,
                    serverContentType: rawCT,
                    contentDisposition: disp,
                    filenameHint: relay.filenameHint,
                    badgeHint: relay.badgeHint,
                    upstreamURL: relay.upstream
                )
                if isLikelyAESKey {
                    headerLines.append("Content-Type: application/octet-stream")
                } else if relay.isSegmentRelay {
                    let normalized = LocalMediaHeaderProxy.normalizeSegmentMimeType(
                        upstreamContentType: rawCT,
                        isFMP4: relay.isFMP4Segment,
                        sniffedMimeType: sniffed?.mimeType
                    )
                    headerLines.append("Content-Type: \(normalized)")
                } else if let mime = sniffed?.mimeType {
                    headerLines.append("Content-Type: \(mime)")
                } else if let rawCT, !rawCT.isEmpty {
                    headerLines.append("Content-Type: \(rawCT)")
                } else {
                    headerLines.append("Content-Type: video/mp4")
                }
            }

            let forwardHeaders = ["Content-Length", "Content-Range", "Accept-Ranges", "ETag", "Last-Modified"]
            var hasAcceptRanges = false
            var wroteContentLength = false
            if let exactContentLength, exactContentLength > 0 {
                headerLines.append("Content-Length: \(exactContentLength)")
                wroteContentLength = true
            }
            for key in forwardHeaders {
                if let val = http.value(forHTTPHeaderField: key), !val.isEmpty {
                    let lk = key.lowercased()
                    if lk == "content-length" && wroteContentLength {
                        continue
                    }
                    if strippedPrefixBytes > 0 && lk == "content-length", let cl = Int64(val), cl > Int64(strippedPrefixBytes) {
                        headerLines.append("Content-Length: \(cl - Int64(strippedPrefixBytes))")
                    } else if (strippedPrefixBytes > 0 || exactContentLength != nil) && (lk == "content-range" || lk == "accept-ranges") {
                        continue
                    } else {
                        headerLines.append("\(key): \(val)")
                        if lk == "accept-ranges" { hasAcceptRanges = true }
                    }
                }
            }
            if strippedPrefixBytes > 0 || exactContentLength != nil {
                headerLines.append("Accept-Ranges: none")
            } else if !hasAcceptRanges {
                headerLines.append("Accept-Ranges: bytes")
            }
            headerLines.append("Connection: close")
            return Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        }

        private static func looksLikeHLSPlaylistPrefix(_ data: Data) -> Bool {
            let sample = data.prefix(64)
            guard var text = String(data: sample, encoding: .utf8) ?? String(data: sample, encoding: .isoLatin1) else {
                return false
            }
            if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
            return text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U")
        }

        private static func looksLikeHTMLPagePrefix(_ data: Data) -> Bool {
            let sample = data.prefix(256)
            guard let text = String(data: sample, encoding: .utf8) ?? String(data: sample, encoding: .isoLatin1) else {
                return false
            }
            let low = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return low.hasPrefix("<!doctype html") || low.hasPrefix("<html") || low.hasPrefix("<head") || low.hasPrefix("<?xml")
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !data.isEmpty, let relay = lookup(dataTask.taskIdentifier) else { return }
            relay.lock.lock()
            if relay.finished {
                relay.lock.unlock()
                dataTask.cancel()
                return
            }
            if relay.isInspectingHTMLOrError {
                if relay.errorHTMLBuffer.count < 131_072 {
                    relay.errorHTMLBuffer.append(data.prefix(131_072 - relay.errorHTMLBuffer.count))
                }
                let full = relay.errorHTMLBuffer.count >= 131_072
                relay.lock.unlock()
                if full { dataTask.cancel() }
                return
            }

            // Extensionless or text/html-disguised HLS playlist sniffed via `#EXTM3U` magic bytes
            if !relay.isKeyRelay && !relay.isEncryptedSegment && !relay.headersSent && !relay.isBufferingHLSPlaylist && relay.sniffBuffer.isEmpty && Self.looksLikeHLSPlaylistPrefix(data) {
                relay.isBufferingHLSPlaylist = true
                relay.isBufferingSniffProbe = false
            }
            if relay.isBufferingHLSPlaylist {
                let maxPlaylistBytes = 2_097_152
                if relay.hlsPlaylistBuffer.count + data.count <= maxPlaylistBytes {
                    relay.hlsPlaylistBuffer.append(data)
                    relay.lock.unlock()
                    return
                } else {
                    relay.finished = true
                    relay.lock.unlock()
                    dataTask.cancel()
                    LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                    return
                }
            }

            if relay.isCapturingForDiskCache {
                if relay.diskCacheBuffer.count + data.count <= HLSHotSegmentCache.maxSingleSegmentBytes {
                    relay.diskCacheBuffer.append(data)
                } else {
                    relay.isCapturingForDiskCache = false
                    relay.diskCacheBuffer.removeAll(keepingCapacity: false)
                }
            }

            var outgoingData = data
            var prefixBlobToSend: Data? = nil
            if !relay.headersSent, let http = relay.responseHTTP {
                if relay.isBufferingSniffProbe {
                    relay.sniffBuffer.append(data)
                    let buffered = relay.sniffBuffer
                    let rawCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if !relay.isEncryptedSegment && Self.looksLikeHLSPlaylistPrefix(buffered) {
                        relay.isBufferingSniffProbe = false
                        relay.isBufferingHLSPlaylist = true
                        relay.hlsPlaylistBuffer = buffered
                        relay.sniffBuffer.removeAll(keepingCapacity: false)
                        relay.lock.unlock()
                        return
                    }
                    let startsAtZero = LocalMediaHeaderProxy.rangeStartsAtZero(relay.rangeHeader)
                    let fastSniffedCT: String? = (!relay.isEncryptedSegment && startsAtZero)
                        ? LocalMediaHeaderProxy.sniffMediaSegmentContentType(buffered, fallbackURL: http.url ?? relay.upstream)
                        : nil
                    let disguised = !relay.isEncryptedSegment && fastSniffedCT == nil && (
                        relay.isSegmentRelay
                        || rawCT.hasPrefix("image/")
                        || rawCT.contains("text/html")
                        || LocalMediaHeaderProxy.isDisguisedSegmentExtension(relay.upstream)
                        || (http.url.map { LocalMediaHeaderProxy.isDisguisedSegmentExtension($0) } ?? false)
                    )
                    let tsSlice = (disguised && startsAtZero)
                        ? LocalMediaHeaderProxy.detectDisguisedMPEGTSSlice(in: buffered)
                        : nil
                    let tsOffset = tsSlice?.offset
                    let expectedLen = relay.expectedBodyLength ?? Int64.max
                    let reachedExpected = Int64(buffered.count) >= expectedLen
                    let maxSniffWindow = LocalMediaHeaderProxy.hasBinaryImageMagicPrefix(buffered) ? 131_072 : 8_192
                    if disguised && tsOffset == nil && buffered.count < maxSniffWindow && !reachedExpected {
                        if rawCT.contains("text/html") && buffered.count >= 64 && Self.looksLikeHTMLPagePrefix(buffered) {
                            relay.finished = true
                            relay.sniffBuffer.removeAll(keepingCapacity: false)
                            relay.lock.unlock()
                            dataTask.cancel()
                            LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                            return
                        }
                        relay.lock.unlock()
                        return
                    }
                    relay.isBufferingSniffProbe = false
                    relay.sniffBuffer.removeAll(keepingCapacity: false)
                    if !relay.isEncryptedSegment && rawCT.contains("text/html") && fastSniffedCT == nil && tsOffset == nil && Self.looksLikeHTMLPagePrefix(buffered) {
                        relay.finished = true
                        relay.lock.unlock()
                        dataTask.cancel()
                        LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                        return
                    }
                    relay.headersSent = true
                    var forcedCT: String? = nil
                    var stripped = 0
                    var exactOutLen: Int64? = nil
                    outgoingData = buffered
                    if let fastSniffedCT {
                        forcedCT = fastSniffedCT
                    } else if let tsOffset {
                        forcedCT = "video/mp2t"
                        if tsOffset > 0 && tsOffset < buffered.count {
                            outgoingData = buffered.subdata(in: tsOffset..<buffered.count)
                            stripped = tsOffset
                            relay.strippedPrefixBytes = Int64(stripped)
                        }
                        if let exactPayload = tsSlice?.length, exactPayload > 0 {
                            exactOutLen = Int64(exactPayload)
                            relay.maxStrippedPayloadBytes = Int64(exactPayload)
                            if outgoingData.count > exactPayload {
                                outgoingData = outgoingData.prefix(exactPayload)
                            }
                        }
                    } else if relay.isSegmentRelay || relay.isEncryptedSegment {
                        forcedCT = LocalMediaHeaderProxy.normalizeSegmentMimeType(
                            upstreamContentType: rawCT,
                            isFMP4: relay.isFMP4Segment
                        )
                    }
                    prefixBlobToSend = buildHTTPHeaderBlob(
                        from: http,
                        relay: relay,
                        sniffBytes: outgoingData,
                        forcedContentType: forcedCT,
                        strippedPrefixBytes: stripped,
                        exactContentLength: exactOutLen
                    )
                } else {
                    relay.headersSent = true
                    prefixBlobToSend = buildHTTPHeaderBlob(
                        from: http,
                        relay: relay,
                        sniffBytes: outgoingData
                    )
                }
            } else if let maxPay = relay.maxStrippedPayloadBytes {
                let remaining = max(Int64(0), maxPay - relay.segmentBytesForwarded)
                if remaining <= 0 {
                    relay.lock.unlock()
                    return
                }
                if Int64(outgoingData.count) > remaining {
                    outgoingData = outgoingData.prefix(Int(remaining))
                }
            }
            relay.segmentBytesForwarded += Int64(outgoingData.count)
            relay.inFlightBytes += outgoingData.count
            // Tight 2 MB high-water / 512 KB low-water backpressure keeps seeks snappy and prevents Google zero-window drops
            let shouldSuspend = relay.inFlightBytes > 2_097_152 && !relay.isSuspended
            if shouldSuspend { relay.isSuspended = true }
            relay.lock.unlock()
            if shouldSuspend {
                dataTask.suspend()
            }

            let chunkPayload: Data
            if let prefixBlobToSend {
                var combined = prefixBlobToSend
                combined.append(outgoingData)
                chunkPayload = combined
            } else {
                chunkPayload = outgoingData
            }

            let byteCount = outgoingData.count
            relay.sessionBox.sendQueue.async { [weak self] in
                guard let self else { return }
                relay.conn.send(content: chunkPayload, completion: .contentProcessed { [weak self] err in
                    guard let self else { return }
                    if err != nil {
                        self.cancel(taskID: relay.taskID)
                        relay.conn.cancel()
                        return
                    }
                    relay.lock.lock()
                    relay.inFlightBytes = max(0, relay.inFlightBytes - byteCount)
                    let shouldResume = relay.isSuspended && relay.inFlightBytes < 524_288 && !relay.finished
                    if shouldResume { relay.isSuspended = false }
                    let taskToResume = shouldResume ? relay.task : nil
                    relay.lock.unlock()
                    if let taskToResume {
                        taskToResume.resume()
                    }
                })
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let relay = remove(task.taskIdentifier) else { return }
            relay.lock.lock()
            let inspecting = relay.isInspectingHTMLOrError
            var bufferingHLS = relay.isBufferingHLSPlaylist
            let htmlData = relay.errorHTMLBuffer
            var hlsData = relay.hlsPlaylistBuffer
            let pendingSniff = relay.sniffBuffer
            relay.sniffBuffer.removeAll(keepingCapacity: false)
            let capturedDiskData: Data?
            if relay.isCapturingForDiskCache {
                relay.isCapturingForDiskCache = false
                capturedDiskData = relay.diskCacheBuffer
                relay.diskCacheBuffer.removeAll(keepingCapacity: false)
            } else {
                relay.diskCacheBuffer.removeAll(keepingCapacity: false)
                capturedDiskData = nil
            }
            if !bufferingHLS && !pendingSniff.isEmpty && Self.looksLikeHLSPlaylistPrefix(pendingSniff) {
                bufferingHLS = true
                hlsData = pendingSniff
            }
            let sentHeaders = relay.headersSent
            let wasFinished = relay.finished
            let httpResp = relay.responseHTTP
            let segForwarded = relay.segmentBytesForwarded
            let totalForwarded = relay.priorBytesForwarded + segForwarded
            let expectedLen = relay.expectedBodyLength
            let strippedBytes = relay.strippedPrefixBytes
            let maxStrippedPay = relay.maxStrippedPayloadBytes
            let isDriveUpstream = DrivePublicResolver.isGoogleDriveDownloadURL(relay.upstream)
                || (relay.upstream.host?.lowercased().contains("googleusercontent.com") ?? false)
            // Only mid-stream Range-resume bounded VOD / Drive streams (NEVER live unbounded IPTV TS streams or cleanly finished segments!).
            let hasRemainingExpectedBytes: Bool = {
                if !isDriveUpstream && relay.isSegmentRelay && error == nil {
                    return false
                }
                if let maxStrippedPay, maxStrippedPay > 0 {
                    return totalForwarded < maxStrippedPay
                }
                if let expectedLen, expectedLen > 0 {
                    let effectiveExpected = max(Int64(0), expectedLen - strippedBytes)
                    return totalForwarded < effectiveExpected
                }
                return isDriveUpstream && error != nil
            }()
            let canHotCDNFallback = !inspecting
                && !wasFinished
                && !sentHeaders
                && relay.usedHotCDN
                && !relay.didRetryHotCDNFallback
                && error != nil
                && ((error as NSError?)?.code != NSURLErrorCancelled)
            let canMidStreamResume = !inspecting
                && !bufferingHLS
                && !wasFinished
                && sentHeaders
                && relay.method == "GET"
                && totalForwarded > 0
                && relay.resumeAttempts < 4
                && hasRemainingExpectedBytes
                && ((error as NSError?)?.code != NSURLErrorCancelled)
            if !inspecting && !canMidStreamResume && !canHotCDNFallback {
                relay.finished = true
            }
            relay.lock.unlock()

            if inspecting && !wasFinished, let owner {
                let html = String(data: htmlData, encoding: .utf8) ?? ""
                owner.recoverDriveRelayAndRetry(relay: relay, html: html, totalBytesForwarded: totalForwarded)
                return
            }

            if canHotCDNFallback, let owner {
                owner.fallbackFromExpiredHotCDN(relay: relay)
                return
            }

            if bufferingHLS && !wasFinished {
                if error == nil,
                   let raw = String(data: hlsData, encoding: .utf8) ?? String(data: hlsData, encoding: .isoLatin1),
                   let owner {
                    let effectiveBase = relay.relayedViaWorker ? relay.upstream : (httpResp?.url ?? relay.upstream)
                    let inheritedHeaders = CloudHTTPAuthRegistry.shared.headers(for: relay.upstream)
                    if !inheritedHeaders.isEmpty,
                       let upHost = relay.upstream.host?.lowercased(),
                       let effHost = effectiveBase.host?.lowercased(),
                       upHost != effHost {
                        CloudHTTPAuthRegistry.shared.register(
                            host: effHost,
                            headers: inheritedHeaders,
                            allowHTTP: effectiveBase.scheme?.lowercased() == "http"
                        )
                    }
                    MeineHLSResourceLoader.shared.recordHLSSkipMarkers(
                        from: raw,
                        primaryURL: effectiveBase,
                        aliasKeys: [relay.upstream.absoluteString]
                    )
                    let port = owner.currentListeningPort()
                    let rewritten: String
                    if HLSAdCleaner.isMasterPlaylist(raw) && port > 0 {
                        rewritten = HLSAdCleaner.rewriteMasterPlaylist(raw, baseURL: effectiveBase, proxySubtitles: true) { variantURL in
                            let scheme = variantURL.scheme?.lowercased() ?? ""
                            guard scheme == "http" || scheme == "https" else { return variantURL }
                            if variantURL.host == "127.0.0.1" || variantURL.host == "localhost" { return variantURL }
                            if !inheritedHeaders.isEmpty, let vh = variantURL.host?.lowercased() {
                                CloudHTTPAuthRegistry.shared.register(
                                    host: vh,
                                    headers: inheritedHeaders,
                                    allowHTTP: scheme == "http"
                                )
                            }
                            let encoded = LocalMediaHeaderProxy.encodeBase64URL(variantURL.absoluteString)
                            return URL(string: "http://127.0.0.1:\(port)/relay.m3u8?u=\(encoded)") ?? variantURL
                        }
                    } else {
                        rewritten = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                            raw,
                            baseURL: effectiveBase,
                            port: port,
                            registerHeaders: inheritedHeaders
                        )
                    }
                    let body = Data(rewritten.utf8)
                    let hdr = "HTTP/1.1 200 OK\r\nContent-Type: application/vnd.apple.mpegurl; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                    var packet = Data(hdr.utf8)
                    packet.append(body)
                    relay.sessionBox.sendQueue.async {
                        relay.conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            relay.conn.cancel()
                        })
                    }
                } else {
                    LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                }
                return
            }

            if canMidStreamResume, let owner {
                owner.resumeDroppedRelayMidStream(
                    relay: relay,
                    totalBytesForwarded: totalForwarded,
                    expectedBodyLength: expectedLen
                )
                return
            }

            guard !wasFinished else { return }
            if !sentHeaders {
                if let httpResp, relay.method == "GET", error == nil {
                    let rawCT = (httpResp.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if rawCT.contains("text/html") && !pendingSniff.isEmpty && Self.looksLikeHTMLPagePrefix(pendingSniff) {
                        LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                        return
                    }
                    if !relay.isSegmentRelay,
                       !relay.isKeyRelay,
                       !pendingSniff.isEmpty,
                       let owner,
                       let rawText = String(data: pendingSniff, encoding: .utf8) ?? String(data: pendingSniff, encoding: .isoLatin1),
                       rawText.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))).hasPrefix("#EXTM3U") {
                        let effectiveBase = relay.relayedViaWorker ? relay.upstream : (httpResp.url ?? relay.upstream)
                        let inheritedHeaders = CloudHTTPAuthRegistry.shared.headers(for: relay.upstream)
                        if !inheritedHeaders.isEmpty,
                           let upHost = relay.upstream.host?.lowercased(),
                           let effHost = effectiveBase.host?.lowercased(),
                           upHost != effHost {
                            CloudHTTPAuthRegistry.shared.register(
                                host: effHost,
                                headers: inheritedHeaders,
                                allowHTTP: effectiveBase.scheme?.lowercased() == "http"
                            )
                        }
                        let port = owner.currentListeningPort()
                        let rewritten: String
                        if HLSAdCleaner.isMasterPlaylist(rawText) && port > 0 {
                            rewritten = HLSAdCleaner.rewriteMasterPlaylist(rawText, baseURL: effectiveBase, proxySubtitles: true) { variantURL in
                                let scheme = variantURL.scheme?.lowercased() ?? ""
                                guard scheme == "http" || scheme == "https" else { return variantURL }
                                if variantURL.host == "127.0.0.1" || variantURL.host == "localhost" { return variantURL }
                                if !inheritedHeaders.isEmpty, let vh = variantURL.host?.lowercased() {
                                    CloudHTTPAuthRegistry.shared.register(
                                        host: vh,
                                        headers: inheritedHeaders,
                                        allowHTTP: scheme == "http"
                                    )
                                }
                                let encoded = LocalMediaHeaderProxy.encodeBase64URL(variantURL.absoluteString)
                                return URL(string: "http://127.0.0.1:\(port)/relay.m3u8?u=\(encoded)") ?? variantURL
                            }
                        } else {
                            rewritten = LocalMediaHeaderProxy.rewriteRelayedHLSPlaylist(
                                rawText,
                                baseURL: effectiveBase,
                                port: port,
                                registerHeaders: inheritedHeaders
                            )
                        }
                        let body = Data(rewritten.utf8)
                        let hdr = "HTTP/1.1 200 OK\r\nContent-Type: application/vnd.apple.mpegurl; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                        var packet = Data(hdr.utf8)
                        packet.append(body)
                        relay.sessionBox.sendQueue.async {
                            relay.conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                                relay.conn.cancel()
                            })
                        }
                        return
                    }
                    var bodyData = pendingSniff
                    var forcedCT: String? = nil
                    var stripped = 0
                    var exactOutLen: Int64? = nil
                    if !pendingSniff.isEmpty {
                        if !relay.isEncryptedSegment,
                           LocalMediaHeaderProxy.rangeStartsAtZero(relay.rangeHeader),
                           let sniffed = LocalMediaHeaderProxy.sniffMediaSegmentContentType(pendingSniff, fallbackURL: httpResp.url ?? relay.upstream) {
                            forcedCT = sniffed
                        } else if !relay.isEncryptedSegment,
                                  let tsSlice = LocalMediaHeaderProxy.detectDisguisedMPEGTSSlice(in: pendingSniff) {
                            let tsOffset = tsSlice.offset
                            forcedCT = "video/mp2t"
                            if tsOffset > 0 && tsOffset < pendingSniff.count {
                                bodyData = pendingSniff.subdata(in: tsOffset..<pendingSniff.count)
                                stripped = tsOffset
                                relay.strippedPrefixBytes = Int64(stripped)
                            }
                            if let exactPayload = tsSlice.length, exactPayload > 0 {
                                if bodyData.count > exactPayload {
                                    bodyData = bodyData.prefix(exactPayload)
                                }
                                exactOutLen = Int64(bodyData.count)
                            }
                        }
                    }
                    var packet = buildHTTPHeaderBlob(
                        from: httpResp,
                        relay: relay,
                        sniffBytes: bodyData.isEmpty ? nil : bodyData,
                        forcedContentType: forcedCT,
                        strippedPrefixBytes: stripped,
                        exactContentLength: exactOutLen
                    )
                    if !bodyData.isEmpty { packet.append(bodyData) }
                    if let rawSeg = capturedDiskData,
                       rawSeg.count >= 188,
                       rawSeg.count <= HLSHotSegmentCache.maxSingleSegmentBytes,
                       httpResp.statusCode == 200,
                       httpResp.value(forHTTPHeaderField: "Content-Range") == nil,
                       (expectedLen == nil || expectedLen! <= 0 || Int64(rawSeg.count) == expectedLen!) {
                        HLSHotSegmentCache.shared.storeSegmentDirect(
                            url: relay.upstream,
                            data: rawSeg,
                            contentType: httpResp.value(forHTTPHeaderField: "Content-Type"),
                            persistToDisk: true
                        )
                    }
                    relay.sessionBox.sendQueue.async {
                        relay.conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            relay.conn.cancel()
                        })
                    }
                } else {
                    LocalMediaHeaderProxy.sendSimple(conn: relay.conn, status: "502 Bad Gateway")
                }
            } else {
                if error == nil,
                   let rawSeg = capturedDiskData,
                   rawSeg.count >= 188,
                   rawSeg.count <= HLSHotSegmentCache.maxSingleSegmentBytes,
                   let resp = httpResp,
                   resp.statusCode == 200,
                   resp.value(forHTTPHeaderField: "Content-Range") == nil,
                   (expectedLen == nil || expectedLen! <= 0 || Int64(rawSeg.count) == expectedLen!) {
                    HLSHotSegmentCache.shared.storeSegmentDirect(
                        url: relay.upstream,
                        data: rawSeg,
                        contentType: resp.value(forHTTPHeaderField: "Content-Type"),
                        persistToDisk: true
                    )
                }
                relay.sessionBox.sendQueue.async {
                    relay.conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        relay.conn.cancel()
                    })
                }
            }
        }
    }

    fileprivate final class PullChunkConnectionBox: @unchecked Sendable {
        let id: UInt64
        let canonicalKey: String
        let conn: NWConnection
        let sendQueue = DispatchQueue(label: "app.meine.media.proxy.pull", qos: .userInitiated)
        let lock = NSLock()
        var token: CloudMediaChunkBuffer.ReaderToken?
        var headersSent = false
        var headersProcessed = false
        var initialSliceRequested = false
        var closed = false

        init(id: UInt64, canonicalKey: String, conn: NWConnection) {
            self.id = id
            self.canonicalKey = canonicalKey
            self.conn = conn
        }

        func closeAndCancel(owner: LocalMediaHeaderProxy?) {
            let tok: CloudMediaChunkBuffer.ReaderToken? = lock.withLock {
                if closed { return nil }
                closed = true
                let t = token
                token = nil
                return t
            }
            owner?.unregisterPullBox(id: id)
            if let tok {
                CloudMediaChunkBuffer.shared.cancelReader(tok)
            }
            conn.cancel()
        }
    }

    private let queue = DispatchQueue(label: "app.meine.media.header.proxy", qos: .userInitiated)
    private let stateLock = NSLock()
    private var listener: NWListener?
    private var listeningPort: UInt16 = 0
    private var preferredPort: UInt16 = 0
    private var isStarting = false
    private var startToken: UInt64 = 0
    private var pendingStarts: [CheckedContinuation<UInt16, Never>] = []
    private var resolvedDriveCache: [String: (url: URL, expiresAt: Date)] = [:]
    private var hotCDNCache: [String: (url: URL, expiresAt: Date)] = [:]
    private var nextPullBoxID: UInt64 = 1
    private var activePullBoxes: [UInt64: PullChunkConnectionBox] = [:]
    private var offlineDirectories: [String: URL] = [:]
    private let offlineFileQueue = DispatchQueue(label: "app.meine.media.proxy.offline-hls", qos: .userInitiated, attributes: .concurrent)
    private let relayDelegate: RelaySessionDelegate
    private let relayOpQueue: OperationQueue
    private var _relaySession: URLSession?
    private var relaySession: URLSession {
        stateLock.withLock {
            if let existing = _relaySession { return existing }
            let created = Self.makeRelaySession(delegate: relayDelegate, queue: relayOpQueue)
            _relaySession = created
            return created
        }
    }

    private static func makeRelaySession(delegate: RelaySessionDelegate, queue: OperationQueue) -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.timeoutIntervalForRequest = 14
        // CRITICAL: On iOS CFNetwork, timeoutIntervalForResource = 0 is a 0-second deadline (immediate -1001 timeout!).
        cfg.timeoutIntervalForResource = 86_400
        cfg.waitsForConnectivity = false
        MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: queue)
    }

    private init() {
        let delegate = RelaySessionDelegate()
        let opQueue = OperationQueue()
        opQueue.name = "app.meine.media.header.proxy.session"
        // CRITICAL: Serial delegate queue guarantees strictly in-order callbacks per task, while NWConnection writes
        // offload onto each connection's dedicated serial sendQueue so seeks never queue behind dying relays!
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        self.relayDelegate = delegate
        self.relayOpQueue = opQueue
        self._relaySession = Self.makeRelaySession(delegate: delegate, queue: opQueue)
        delegate.owner = self
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            guard let self else { return }
            let old = self.stateLock.withLock { () -> URLSession? in
                let prev = self._relaySession
                self._relaySession = nil
                return prev
            }
            MeineNetwork.retireSessionGracefully(old)
        }
    }

    fileprivate func unregisterPullBox(id: UInt64) {
        stateLock.withLock { _ = activePullBoxes.removeValue(forKey: id) }
    }

    /// Immediately cancels all active upstream relay tasks and chunk-buffer loopback connections (preserving an optional prewarmed stream URL).
    func cancelAllRelays(preservingURL: URL? = nil) {
        let preservedKey: String? = {
            guard let preservingURL else { return nil }
            var resolved = preservingURL
            if let decoded = Self.decodeUpstreamURL(from: preservingURL) {
                resolved = decoded
            } else if let decoded = MeineHLSResourceLoader.decodeOriginalURL(from: preservingURL) {
                resolved = decoded
            } else if let decoded = LocalHLSProxyServer.decodeUpstreamURL(from: preservingURL) {
                resolved = decoded
            } else if let decoded = CloudStreamResourceLoader.decodeOriginalURL(from: preservingURL) {
                resolved = decoded
            }
            return CloudMediaChunkBuffer.canonicalKey(for: resolved)
        }()
        relayDelegate.cancelAll(preservingCanonicalKey: preservedKey)
        let pullBoxes: [PullChunkConnectionBox] = stateLock.withLock {
            if let preservedKey, !preservedKey.isEmpty {
                var toClose: [PullChunkConnectionBox] = []
                var kept: [UInt64: PullChunkConnectionBox] = [:]
                for (id, box) in activePullBoxes {
                    if box.canonicalKey == preservedKey {
                        kept[id] = box
                    } else {
                        toClose.append(box)
                    }
                }
                activePullBoxes = kept
                return toClose
            } else {
                let list = Array(activePullBoxes.values)
                activePullBoxes.removeAll()
                return list
            }
        }
        for box in pullBoxes {
            box.closeAndCancel(owner: nil)
        }
    }

    /// Scoped cancellation for a single upstream stream (safe to call from Audio without killing active Cinema/PiP relays!).
    func cancelRelays(for upstreamURL: URL) {
        let targetKey = CloudMediaChunkBuffer.canonicalKey(for: upstreamURL)
        let matching: [PullChunkConnectionBox] = stateLock.withLock {
            let ids = activePullBoxes.compactMap { $0.value.canonicalKey == targetKey ? $0.key : nil }
            var out: [PullChunkConnectionBox] = []
            for id in ids {
                if let b = activePullBoxes.removeValue(forKey: id) {
                    out.append(b)
                }
            }
            return out
        }
        for box in matching {
            box.closeAndCancel(owner: nil)
        }
    }

    func prewarmListener() async {
        _ = await ensureStarted()
    }

    func startListenerInBackground() {
        let port = stateLock.withLock { listeningPort }
        guard port == 0 else { return }
        Task.detached(priority: .userInitiated) {
            _ = await LocalMediaHeaderProxy.shared.ensureStarted()
        }
    }

    func currentListeningPort() -> UInt16 {
        stateLock.withLock { listeningPort }
    }

    /// Registers `playlistURL`'s parent folder and returns a local loopback URL (`http://127.0.0.1:<port>/offline-hls/<token>/<file>`)
    /// so `AVPlayer` can play downloaded HLS VOD `.m3u8` + `.ts`/`.mp4` byte-range files 100% offline with hardware decoding.
    func offlineHLSURL(forLocalPlaylist playlistURL: URL) async -> URL? {
        guard playlistURL.isFileURL else { return nil }
        let standardizedFile = playlistURL.standardizedFileURL
        guard FileManager.default.fileExists(atPath: standardizedFile.path) else { return nil }
        let port = await ensureStarted()
        guard port > 0 else { return nil }
        let dir = standardizedFile.deletingLastPathComponent().standardizedFileURL
        let token = String(StableHash.sha256Hex(of: dir.path).prefix(16))
        stateLock.withLock {
            offlineDirectories[token] = dir
        }
        let fileName = standardizedFile.lastPathComponent
        let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fileName
        return URL(string: "http://127.0.0.1:\(port)/offline-hls/\(token)/\(encodedName)")
    }

    static func isOfflineHLSURL(_ url: URL) -> Bool {
        (url.host == "127.0.0.1" || url.host == "localhost") && url.path.hasPrefix("/offline-hls/")
    }

    fileprivate func recordHotCDN(_ finalURL: URL, for upstream: URL) {
        let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: upstream)
        let expiry = Date().addingTimeInterval(180)
        stateLock.lock()
        hotCDNCache[canonicalKey] = (finalURL, expiry)
        stateLock.unlock()
    }

    fileprivate func evictHotCDN(for upstream: URL) {
        let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: upstream)
        stateLock.lock()
        hotCDNCache.removeValue(forKey: canonicalKey)
        stateLock.unlock()
        CloudMediaChunkBuffer.shared.evictHotCDN(for: upstream)
    }

    /// Evicts both resolved Drive confirm URLs and ephemeral hot CDN edges for `upstream` across proxy + chunk buffer.
    func evictDriveCaches(for upstream: URL) {
        let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: upstream)
        stateLock.lock()
        hotCDNCache.removeValue(forKey: canonicalKey)
        resolvedDriveCache.removeValue(forKey: canonicalKey)
        resolvedDriveCache.removeValue(forKey: upstream.absoluteString)
        stateLock.unlock()
        CloudMediaChunkBuffer.shared.evictHotCDN(for: upstream)
    }

    /// Computes exact byte offset for transparent mid-stream Range resume without double-counting prior segments.
    static func nextResumeByteOffset(
        originalStart: Int64,
        priorBytesForwarded: Int64,
        segmentBytesForwarded: Int64
    ) -> Int64 {
        originalStart + priorBytesForwarded + segmentBytesForwarded
    }

    static let disguisedSegmentExtensions: Set<String> = [
        "png", "jpg", "jpeg", "image", "webp", "gif", "bmp", "ico", "js", "css", "html", "txt", "svg", "avif", "woff", "woff2"
    ]

    static func isDisguisedSegmentExtension(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && disguisedSegmentExtensions.contains(ext)
    }

    static func hasBinaryImageMagicPrefix(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        return data.withUnsafeBytes { rawBuf -> Bool in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            if ptr[0] == 0x89 && ptr[1] == 0x50 && ptr[2] == 0x4E && ptr[3] == 0x47 { return true } // PNG
            if ptr[0] == 0xFF && ptr[1] == 0xD8 && ptr[2] == 0xFF { return true } // JPEG
            if ptr[0] == 0x47 && ptr[1] == 0x49 && ptr[2] == 0x46 && ptr[3] == 0x38 { return true } // GIF8
            if ptr[0] == 0x52 && ptr[1] == 0x49 && ptr[2] == 0x46 && ptr[3] == 0x46 { return true } // RIFF/WEBP
            if ptr[0] == 0x42 && ptr[1] == 0x4D { return true } // BMP
            return false
        }
    }

    /// Detects MPEG-TS sync packets (`0x47` repeated across 4 consecutive 188-byte packets) inside a disguised `.png`/`.jpg`/`.html`
    /// HLS segment — including full PNG polyglot `tsDa` chunks (`alostream`, `ibyteimg`, `tiktokcdn`) and post-`IEND` payloads up to 128 KB —
    /// returning `(offset, optionalExactPayloadLength)`.
    static func detectDisguisedMPEGTSSlice(in data: Data) -> (offset: Int, length: Int?)? {
        let count = data.count
        guard count >= 565 else { return nil }
        return data.withUnsafeBytes { rawBuf -> (offset: Int, length: Int?)? in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            // Never strip ISO-BMFF MP4/fMP4 (`ftyp` / `styp` / `moof`) or Matroska/WebM (`1A 45 DF A3`) containers!
            if count >= 8 {
                let b4 = ptr[4], b5 = ptr[5], b6 = ptr[6], b7 = ptr[7]
                let isFTYP = (b4 == 0x66 && b5 == 0x74 && b6 == 0x79 && b7 == 0x70) // "ftyp"
                let isSTYP = (b4 == 0x73 && b5 == 0x74 && b6 == 0x79 && b7 == 0x70) // "styp"
                let isMOOF = (b4 == 0x6D && b5 == 0x6F && b6 == 0x6F && b7 == 0x66) // "moof"
                if isFTYP || isSTYP || isMOOF { return nil }
                if ptr[0] == 0x1A && ptr[1] == 0x45 && ptr[2] == 0xDF && ptr[3] == 0xA3 { return nil } // EBML/MKV
            }
            if ptr[0] == 0x47 && ptr[188] == 0x47 && ptr[376] == 0x47 && ptr[564] == 0x47 {
                return (0, nil)
            }

            // Fast O(chunks) PNG chunk walker (`tsDa` ancillary chunk OR MPEG-TS appended right after `IEND`)
            if count >= 20,
               ptr[0] == 0x89 && ptr[1] == 0x50 && ptr[2] == 0x4E && ptr[3] == 0x47
                && ptr[4] == 0x0D && ptr[5] == 0x0A && ptr[6] == 0x1A && ptr[7] == 0x0A {
                var pos = 8
                var walkedChunks = 0
                while pos + 8 <= count && walkedChunks < 64 {
                    walkedChunks += 1
                    let lenU32 = (UInt32(ptr[pos]) << 24)
                        | (UInt32(ptr[pos + 1]) << 16)
                        | (UInt32(ptr[pos + 2]) << 8)
                        | UInt32(ptr[pos + 3])
                    // Guard against raw non-chunk PNG header disguises (where bytes 8..11 are random/TS instead of a valid PNG chunk)
                    if lenU32 > 67_108_864 { break }
                    let chunkLen = Int(lenU32)
                    let t0 = ptr[pos + 4], t1 = ptr[pos + 5], t2 = ptr[pos + 6], t3 = ptr[pos + 7]
                    let dataStart = pos + 8
                    // `tsDa` chunk (`0x74, 0x73, 0x44, 0x61`) or custom ancillary chunk carrying raw 188-byte MPEG-TS packets
                    let isTsDa = (t0 == 0x74 && t1 == 0x73 && t2 == 0x44 && t3 == 0x61)
                    if (isTsDa || (t0 >= 0x61 && t0 <= 0x7A)),
                       chunkLen >= 564,
                       dataStart + 564 < count,
                       ptr[dataStart] == 0x47
                        && ptr[dataStart + 188] == 0x47
                        && ptr[dataStart + 376] == 0x47
                        && ptr[dataStart + 564] == 0x47 {
                        return (dataStart, chunkLen)
                    }
                    // `IEND` (`0x49, 0x45, 0x4E, 0x44`) followed immediately by concatenated MPEG-TS packets
                    if t0 == 0x49 && t1 == 0x45 && t2 == 0x4E && t3 == 0x44 {
                        let afterIEND = dataStart + chunkLen + 4
                        if afterIEND + 564 < count,
                           ptr[afterIEND] == 0x47
                            && ptr[afterIEND + 188] == 0x47
                            && ptr[afterIEND + 376] == 0x47
                            && ptr[afterIEND + 564] == 0x47 {
                            return (afterIEND, nil)
                        }
                        break
                    }
                    let nextPos = dataStart + chunkLen + 4
                    if nextPos <= pos || nextPos > count { break }
                    pos = nextPos
                }
            }

            // When offset > 0, require a genuine disguise prefix (PNG, JPEG, GIF, RIFF/WEBP, BMP, ICO, ID3, UTF-8 BOM, or HTML/SVG/JS text).
            let hasDisguiseHeader: Bool = {
                if ptr[0] == 0x89 && ptr[1] == 0x50 && ptr[2] == 0x4E && ptr[3] == 0x47 { return true } // PNG
                if ptr[0] == 0xFF && ptr[1] == 0xD8 && ptr[2] == 0xFF { return true } // JPEG
                if ptr[0] == 0x47 && ptr[1] == 0x49 && ptr[2] == 0x46 && ptr[3] == 0x38 { return true } // GIF8
                if ptr[0] == 0x52 && ptr[1] == 0x49 && ptr[2] == 0x46 && ptr[3] == 0x46 { return true } // RIFF/WEBP
                if ptr[0] == 0x42 && ptr[1] == 0x4D { return true } // BMP
                if ptr[0] == 0x00 && ptr[1] == 0x00 && (ptr[2] == 0x01 || ptr[2] == 0x02) && ptr[3] == 0x00 { return true } // ICO/CUR
                if ptr[0] == 0x49 && ptr[1] == 0x44 && ptr[2] == 0x33 { return true } // ID3
                if ptr[0] == 0xEF && ptr[1] == 0xBB && ptr[2] == 0xBF { return true } // UTF-8 BOM
                var k = 0
                while k < min(count, 32) && (ptr[k] == 0x20 || ptr[k] == 0x09 || ptr[k] == 0x0A || ptr[k] == 0x0D) { k += 1 }
                if k < count && (ptr[k] == 0x3C || ptr[k] == 0x2F || ptr[k] == 0x7B) { return true } // '<', '/', '{'
                return false
            }()
            guard hasDisguiseHeader else { return nil }

            let limit = min(count - 565, 131_072)
            guard limit >= 1 else { return nil }
            for i in 1...limit {
                if ptr[i] == 0x47
                    && ptr[i + 188] == 0x47
                    && ptr[i + 376] == 0x47
                    && ptr[i + 564] == 0x47 {
                    return (i, nil)
                }
            }
            return nil
        }
    }

    static func detectDisguisedMPEGTSOffset(in data: Data) -> Int? {
        detectDisguisedMPEGTSSlice(in: data)?.offset
    }

    /// Zero-wait binary segment sniffer that safely loops past one or more consecutive ID3v2 headers
    /// (with synchsafe 4-byte size at `+6..+9` + `+10` footer flag `(flags & 0x10) != 0`) and classifies
    /// WebVTT, fMP4, MPEG-TS, Packed ADTS AAC, AC-3 / E-AC-3, and MP3 on the very first TCP packet.
    static func sniffMediaSegmentContentType(_ head: Data, fallbackURL: URL?) -> String? {
        guard !head.isEmpty else { return nil }
        return head.withUnsafeBytes { rawBuf -> String? in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return nil }
            let count = head.count
            var offset = 0
            var sawID3 = false
            var unconsumedLargeID3 = false

            while offset + 10 <= count,
                  ptr[offset] == 0x49, ptr[offset + 1] == 0x44, ptr[offset + 2] == 0x33,
                  ptr[offset + 3] < 0xFF, ptr[offset + 4] < 0xFF,
                  (ptr[offset + 6] & 0x80) == 0,
                  (ptr[offset + 7] & 0x80) == 0,
                  (ptr[offset + 8] & 0x80) == 0,
                  (ptr[offset + 9] & 0x80) == 0 {
                sawID3 = true
                let flags = ptr[offset + 5]
                let tagBodySize = (Int(ptr[offset + 6]) << 21)
                    | (Int(ptr[offset + 7]) << 14)
                    | (Int(ptr[offset + 8]) << 7)
                    | Int(ptr[offset + 9])
                let envelopeBytes = ((flags & 0x10) != 0) ? 20 : 10
                let nextOffset = offset + envelopeBytes + tagBodySize
                if nextOffset <= count && nextOffset > offset {
                    offset = nextOffset
                } else {
                    unconsumedLargeID3 = true
                    break
                }
            }

            if !unconsumedLargeID3 && offset < count {
                let rem = count - offset

                // 1. WebVTT (`"WEBVTT"`, with or without UTF-8 BOM `EF BB BF`)
                var vttPos = offset
                if rem >= 3 && ptr[offset] == 0xEF && ptr[offset + 1] == 0xBB && ptr[offset + 2] == 0xBF {
                    vttPos += 3
                }
                if vttPos + 6 <= count,
                   ptr[vttPos] == 0x57,
                   ptr[vttPos + 1] == 0x45,
                   ptr[vttPos + 2] == 0x42,
                   ptr[vttPos + 3] == 0x56,
                   ptr[vttPos + 4] == 0x54,
                   ptr[vttPos + 5] == 0x54 {
                    return "text/vtt; charset=utf-8"
                }

                // 2. ISO-BMFF / fMP4 box (`ftyp`, `styp`, `sidx`, `emsg`, `moof` at `+4..+8`)
                if rem >= 8 {
                    let b4 = ptr[offset + 4]
                    let b5 = ptr[offset + 5]
                    let b6 = ptr[offset + 6]
                    let b7 = ptr[offset + 7]
                    let isFTYP = (b4 == 0x66 && b5 == 0x74 && b6 == 0x79 && b7 == 0x70)
                    let isSTYP = (b4 == 0x73 && b5 == 0x74 && b6 == 0x79 && b7 == 0x70)
                    let isSIDX = (b4 == 0x73 && b5 == 0x69 && b6 == 0x64 && b7 == 0x78)
                    let isEMSG = (b4 == 0x65 && b5 == 0x6D && b6 == 0x73 && b7 == 0x67)
                    let isMOOF = (b4 == 0x6D && b5 == 0x6F && b6 == 0x6F && b7 == 0x66)
                    if isFTYP || isSTYP || isSIDX || isEMSG || isMOOF {
                        return "video/mp4"
                    }
                }

                // 3. MPEG-TS sync byte `0x47` (at `+0` and `+188`, or single short packet `<= 188B`)
                if ptr[offset] == 0x47 {
                    if (rem > 188 && ptr[offset + 188] == 0x47) || (rem >= 4 && rem <= 188) {
                        return "video/mp2t"
                    }
                }

                // 4. Packed ADTS AAC (`0xFF` + `(b1 & 0xF6) == 0xF0`)
                if rem >= 2 && ptr[offset] == 0xFF && (ptr[offset + 1] & 0xF6) == 0xF0 {
                    return "audio/aac"
                }

                // 5. Packed Dolby AC-3 / E-AC-3 (`0x0B 0x77` + `bsid = (head[offset + 5] >> 3) & 0x1F`)
                if rem >= 2 && ptr[offset] == 0x0B && ptr[offset + 1] == 0x77 {
                    if rem >= 6 {
                        let bsid = (ptr[offset + 5] >> 3) & 0x1F
                        return bsid > 10 ? "audio/eac3" : "audio/ac3"
                    }
                    return "audio/ac3"
                }

                // 6. Packed MP3 frame sync (`0xFF` + `(b1 & 0xE0) == 0xE0` with non-zero MPEG layer bits)
                if rem >= 2 && ptr[offset] == 0xFF && (ptr[offset + 1] & 0xE0) == 0xE0 && (ptr[offset + 1] & 0x06) != 0 {
                    return "audio/mpeg"
                }
            }

            // 7. Large ID3 header carrying RFC 8216 Packed Audio PRIV timestamp (`com.apple.streaming.transportStreamTimestamp`)
            if sawID3 {
                let tsOwnerMarker = Data("com.apple.streaming.transportStreamTimestamp".utf8)
                if head.range(of: tsOwnerMarker) != nil {
                    let ext = fallbackURL?.pathExtension.lowercased() ?? ""
                    let query = fallbackURL?.query?.lowercased() ?? ""
                    if ext == "mp3" || query.contains(".mp3") { return "audio/mpeg" }
                    if ext == "eac3" || ext == "ec3" || query.contains(".eac3") || query.contains(".ec3") { return "audio/eac3" }
                    if ext == "ac3" || query.contains(".ac3") { return "audio/ac3" }
                    return "audio/aac"
                }
            }
            return nil
        }
    }

    /// Normalizes disguised or non-media HTTP `Content-Type` headers (`image/jpeg`, `image/png`, `text/plain`,
    /// `application/octet-stream`, `application/javascript`, etc.) on relayed HLS media segments so iOS `AVPlayer`
    /// never aborts `#Vietsub` streams with `-11800` ("Đã dừng phát lại").
    static func normalizeSegmentMimeType(
        upstreamContentType: String?,
        isFMP4: Bool,
        sniffedMimeType: String? = nil
    ) -> String {
        let fallback = isFMP4 ? "video/iso.segment" : "video/mp2t"
        for candidate in [sniffedMimeType, upstreamContentType] {
            guard let raw = candidate?.split(separator: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !raw.isEmpty else { continue }
            if raw == "text/vtt" {
                return "text/vtt; charset=utf-8"
            }
            if raw == "video/mp2t" || raw == "video/iso.segment" || raw == "video/mp4"
                || raw == "audio/aac" || raw == "audio/aacp" || raw == "audio/mpeg"
                || raw == "audio/mp4" || raw == "audio/ac3" || raw == "audio/eac3" {
                if isFMP4 && raw == "video/mp2t" { return "video/iso.segment" }
                return raw
            }
        }
        return fallback
    }

    private static let uriAttrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"URI="([^"]+)""#)

    /// Rewrites relative & absolute variant/segment/key URIs in a relayed HLS playlist back through `LocalMediaHeaderProxy`,
    /// propagating channel auth/Referer/Cookie headers onto any cross-host CDN segments so header-gated IPTV & PNG-disguised streams work cleanly.
    static func rewriteRelayedHLSPlaylist(
        _ raw: String,
        baseURL: URL,
        port: UInt16,
        registerHeaders: [String: String] = [:],
        isScrub: Bool = false,
        cacheSegmentsToDisk: Bool = false
    ) -> String {
        guard port > 0 else { return raw }
        let preparedRaw: String = HLSAdCleaner.isRawWebVTT(raw, url: baseURL)
            ? HLSAdCleaner.wrapRawWebVTTAsPlaylist(sourceURL: baseURL)
            : HLSAdCleaner.sanitizeTargetDuration(raw)
        let parentBlocked = MeineNetworkRoutingManager.shared.shouldRouteHostThroughProxy(baseURL.host)
        let isSubtitlePlaylist = HLSAdCleaner.isSubtitleMediaPlaylist(preparedRaw, playlistURL: baseURL)
        func proxyFor(
            _ target: URL,
            forcedExt: String? = nil,
            isSegment: Bool = false,
            isEncrypted: Bool = false,
            isFMP4: Bool = false
        ) -> URL {
            let scheme = target.scheme?.lowercased() ?? ""
            guard scheme == "http" || scheme == "https" else { return target }
            if target.host == "127.0.0.1" || target.host == "localhost" { return target }
            if parentBlocked, let targetHost = target.host?.lowercased(), targetHost != baseURL.host?.lowercased() {
                MeineNetworkRoutingManager.shared.registerRuntimeBlockedHost(targetHost)
            }
            if !registerHeaders.isEmpty,
               let targetHost = target.host?.lowercased(),
               targetHost != baseURL.host?.lowercased() {
                CloudHTTPAuthRegistry.shared.register(
                    host: targetHost,
                    headers: registerHeaders,
                    allowHTTP: scheme == "http"
                )
            }
            let rawExt = target.pathExtension.lowercased()
            let ext: String
            if let forcedExt, !forcedExt.isEmpty {
                ext = forcedExt
            } else if isFMP4 {
                ext = (rawExt == "mp4" || rawExt == "m4s" || rawExt == "cmfv" || rawExt == "cmfa") ? rawExt : "m4s"
            } else if disguisedSegmentExtensions.contains(rawExt) {
                ext = "ts"
            } else if !rawExt.isEmpty && rawExt.count <= 6 && rawExt.allSatisfy(\.isASCII) {
                ext = rawExt
            } else if HLSAdCleaner.isHLSURL(target) {
                ext = "m3u8"
            } else {
                ext = "ts"
            }
            let encoded = encodeBase64URL(target.absoluteString)
            var query = "u=\(encoded)"
            if isSegment { query += "&seg=1" }
            if isEncrypted { query += "&enc=1" }
            if isFMP4 { query += "&fmp4=1" }
            if isScrub && isSegment { query += "&scrub=1" }
            if cacheSegmentsToDisk && isSegment && !isScrub && forcedExt != "vtt" && forcedExt != "m3u8" {
                query += "&sc=1"
            }
            return URL(string: "http://127.0.0.1:\(port)/relay.\(ext)?\(query)") ?? target
        }

        let uriRegex = Self.uriAttrRegex
        let lines = preparedRaw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        var output: [String] = []
        output.reserveCapacity(lines.count)
        var expectVariantPlaylist = false
        var activeEncryption = false
        var activeFMP4Map = false
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            if trimmed.hasPrefix("#") {
                let upperLine = trimmed.uppercased()
                if upperLine.hasPrefix("#EXT-X-STREAM-INF") {
                    expectVariantPlaylist = true
                } else if upperLine.hasPrefix("#EXT-X-KEY") {
                    if upperLine.contains("METHOD=NONE") {
                        activeEncryption = false
                    } else if upperLine.contains("METHOD=") {
                        activeEncryption = true
                    }
                } else if upperLine.hasPrefix("#EXT-X-MAP") {
                    activeFMP4Map = true
                }
                if let uriRegex, trimmed.contains("URI=\"") {
                    let isKeyTag = upperLine.hasPrefix("#EXT-X-KEY") || upperLine.hasPrefix("#EXT-X-SESSION-KEY")
                    let isPlaylistTag = upperLine.hasPrefix("#EXT-X-MEDIA") || upperLine.hasPrefix("#EXT-X-I-FRAME-STREAM-INF")
                    let isMapTag = upperLine.hasPrefix("#EXT-X-MAP")
                    let tagForcedExt: String? = isKeyTag ? "key" : (isPlaylistTag ? "m3u8" : (isMapTag ? "mp4" : nil))
                    let ns = trimmed as NSString
                    let matches = uriRegex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
                    if !matches.isEmpty {
                        var rewrittenLine = trimmed
                        for match in matches.reversed() {
                            let uriRange = match.range(at: 1)
                            let rawURI = ns.substring(with: uriRange)
                            if let resolved = URL(string: rawURI, relativeTo: baseURL)?.absoluteURL,
                               let swiftRange = Range(uriRange, in: rewrittenLine) {
                                let proxied = proxyFor(
                                    resolved,
                                    forcedExt: tagForcedExt,
                                    isSegment: isMapTag,
                                    isEncrypted: isMapTag && activeEncryption,
                                    isFMP4: isMapTag
                                )
                                rewrittenLine.replaceSubrange(swiftRange, with: proxied.absoluteString)
                            }
                        }
                        output.append(rewrittenLine)
                    } else {
                        output.append(trimmed)
                    }
                } else {
                    output.append(trimmed)
                }
            } else if let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
                let isVar = expectVariantPlaylist
                expectVariantPlaylist = false
                let segExtLow = resolved.pathExtension.lowercased()
                let isVttSeg = !isVar && (isSubtitlePlaylist || segExtLow == "vtt" || segExtLow == "webvtt")
                let isFMP4Seg = !isVar && !isVttSeg && (activeFMP4Map || segExtLow == "m4s" || segExtLow == "cmfv" || segExtLow == "cmfa")
                let forcedSegExt: String? = isVar ? "m3u8" : (isVttSeg ? "vtt" : nil)
                output.append(
                    proxyFor(
                        resolved,
                        forcedExt: forcedSegExt,
                        isSegment: !isVar,
                        isEncrypted: !isVar && activeEncryption,
                        isFMP4: isFMP4Seg
                    ).absoluteString
                )
            } else {
                expectVariantPlaylist = false
                output.append(trimmed)
            }
        }
        return output.joined(separator: "\n") + "\n"
    }

    /// Strict RFC 9110 ASCII HTTP status reason phrases (prevents `HTTPURLResponse.localizedString` from
    /// emitting non-ASCII Vietnamese status lines under `CFBundleDevelopmentRegion = vi` that break libvlc!).
    static func asciiHTTPReasonPhrase(for statusCode: Int) -> String {
        switch statusCode {
        case 200: return "OK"
        case 201: return "Created"
        case 204: return "No Content"
        case 206: return "Partial Content"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 304: return "Not Modified"
        case 307: return "Temporary Redirect"
        case 308: return "Permanent Redirect"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 416: return "Range Not Satisfiable"
        case 429: return "Too Many Requests"
        case 500: return "Internal Server Error"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        case 504: return "Gateway Timeout"
        default: return (200..<300).contains(statusCode) ? "OK" : "Error"
        }
    }

    /// Returns `true` only when no `Range` header is present or the requested byte range starts at byte 0.
    static func rangeStartsAtZero(_ rangeHeader: String?) -> Bool {
        guard let raw = rangeHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            return true
        }
        if raw.hasPrefix("bytes=0-") || raw == "bytes=0" {
            return true
        }
        return false
    }

    /// Parses standard HTTP `Range: bytes=start-end` / `bytes=start-` into `(startOffset, exclusiveEndOffset?)`.
    static func parseByteRange(_ rangeHeader: String?) -> (start: Int64, endExclusive: Int64?)? {
        guard let raw = rangeHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              raw.hasPrefix("bytes=") else {
            return nil
        }
        let spec = String(raw.dropFirst("bytes=".count)).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, let start = Int64(parts[0]), start >= 0 else { return nil }
        if parts[1].isEmpty {
            return (start, nil)
        }
        if let endInc = Int64(parts[1]), endInc >= start {
            return (start, endInc < Int64.max ? endInc + 1 : nil)
        }
        return nil
    }

    /// Returns `true` when the URL requires custom HTTP headers (`Authorization: Bearer`, `Cookie`, `Origin`, etc.)
    /// or is a Google Drive / Cloud stream needing virus-confirm/MIME handling inside VLCKit 4 or AVPlayer.
    static func needsRelay(for url: URL, headers: [String: String], includeReferer: Bool = false) -> Bool {
        guard !url.isFileURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return false }
        if url.host == "127.0.0.1" || url.host == "localhost" { return false }
        if MeineNetworkRoutingManager.shared.requiresInProcessMediaProxy(for: url) {
            return true
        }
        if CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url) && headers.isEmpty {
            return false
        }
        if CloudMediaTypeSniffer.isCloudHost(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return true
        }
        for (k, v) in headers where !v.isEmpty {
            let lower = k.lowercased()
            if lower == "cookie" || lower == "origin" || lower == "x-api-key" || lower == "x-goog-api-key" {
                return true
            }
            if includeReferer && (lower == "referer" || lower == "referrer") {
                return true
            }
            if lower == "authorization" && !v.lowercased().hasPrefix("basic ") {
                return true
            }
            if lower != "user-agent" && lower != "referer" && lower != "referrer" && lower != "authorization" {
                return true
            }
        }
        if let cookies = HTTPCookieStorage.shared.cookies(for: url), !cookies.isEmpty {
            return true
        }
        return false
    }

    func relayedURL(
        for upstreamURL: URL,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        isAudio: Bool = false,
        useChunkBuffer: Bool = false
    ) async -> URL {
        guard let scheme = upstreamURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              upstreamURL.host != "127.0.0.1" else { return upstreamURL }
        let port = await ensureStarted()
        guard port > 0 else { return upstreamURL }
        let encoded = Self.encodeBase64URL(upstreamURL.absoluteString)
        let defaultExt = isAudio ? "m4a" : "mp4"
        let ext = CloudMediaTypeSniffer.infer(
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: upstreamURL
        )?.fileExtension ?? (upstreamURL.pathExtension.isEmpty ? defaultExt : upstreamURL.pathExtension)

        var query = "u=\(encoded)"
        if isAudio {
            query += "&mp=a"
        }
        if useChunkBuffer {
            query += "&cb=1"
        }
        if let filenameHint, !filenameHint.isEmpty {
            query += "&fn=\(Self.encodeBase64URL(filenameHint))"
        }
        if let badgeHint, !badgeHint.isEmpty {
            query += "&bg=\(Self.encodeBase64URL(badgeHint))"
        }
        return URL(string: "http://127.0.0.1:\(port)/relay.\(ext)?\(query)") ?? upstreamURL
    }

    static func decodeUpstreamURL(from proxyURL: URL) -> URL? {
        guard proxyURL.host == "127.0.0.1" || proxyURL.host == "localhost",
              proxyURL.path.hasPrefix("/relay"),
              let comps = URLComponents(url: proxyURL, resolvingAgainstBaseURL: false),
              let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value else {
            return nil
        }
        return Self.decodeBase64URL(encoded)
    }

    private static func encodeBase64URL(_ raw: String) -> String {
        Data(raw.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decodeBase64URL(_ raw: String) -> URL? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let str = String(data: data, encoding: .utf8) else { return nil }
        return URL(string: str)
    }

    private static func decodeBase64String(_ raw: String) -> String? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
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

    func ensureStarted() async -> UInt16 {
        let existing: UInt16 = stateLock.withLock { listeningPort }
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
            let targetPort = preferredPort
            stateLock.unlock()

            queue.async { [weak self] in
                guard let self else { return }
                func buildListener(port: NWEndpoint.Port) throws -> NWListener {
                    let tcpOpts = NWProtocolTCP.Options()
                    tcpOpts.noDelay = true
                    let params = NWParameters(tls: nil, tcp: tcpOpts)
                    params.allowLocalEndpointReuse = true
                    params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: port)
                    return try NWListener(using: params)
                }
                do {
                    let newListener: NWListener
                    if targetPort > 0, let nwPort = NWEndpoint.Port(rawValue: targetPort),
                       let reused = try? buildListener(port: nwPort) {
                        newListener = reused
                    } else {
                        newListener = try buildListener(port: .any)
                    }
                    newListener.stateUpdateHandler = { [weak self, weak newListener] state in
                        guard let self else { return }
                        switch state {
                        case .ready:
                            let port = newListener?.port?.rawValue ?? 0
                            self.stateLock.lock()
                            if self.startToken == token {
                                self.listeningPort = port
                                if port > 0 { self.preferredPort = port }
                            }
                            self.stateLock.unlock()
                            self.finishPendingStarts(port: port)
                        case .failed, .cancelled:
                            self.tearDown(expectedToken: token)
                        case .waiting:
                            // Only tear down if listener was already running and lost its loopback socket (not transient startup)
                            self.stateLock.lock()
                            let alreadyStarted = (self.startToken == token && self.listeningPort != 0)
                            self.stateLock.unlock()
                            if alreadyStarted {
                                self.tearDown(expectedToken: token)
                            }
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
        receiveHTTPHeaders(on: conn, accumulated: Data())
    }

    private func receiveHTTPHeaders(on conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            if error != nil {
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let data { buffer.append(data) }
            if buffer.isEmpty && isComplete {
                conn.cancel()
                return
            }
            if buffer.count > 32_768 {
                Self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let delimiter = Data("\r\n\r\n".utf8)
            let altDelimiter = Data("\n\n".utf8)
            if buffer.range(of: delimiter) == nil && buffer.range(of: altDelimiter) == nil && !isComplete {
                self.receiveHTTPHeaders(on: conn, accumulated: buffer)
                return
            }
            guard !buffer.isEmpty, let reqText = String(data: buffer, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let lines = reqText
                .replacingOccurrences(of: "\r\n", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map(String.init)
            guard let firstLine = lines.first else {
                Self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                Self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let method = String(parts[0]).uppercased()
            let rawTarget = String(parts[1])
            let targetURLStr = (rawTarget.hasPrefix("http://") || rawTarget.hasPrefix("https://"))
                ? rawTarget
                : "http://127.0.0.1\(rawTarget.hasPrefix("/") ? rawTarget : "/\(rawTarget)")"
            guard method == "GET" || method == "HEAD",
                  let comps = URLComponents(string: targetURLStr) else {
                Self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }

            var clientRange: String?
            for line in lines.dropFirst() {
                if line.isEmpty { break }
                if let colon = line.firstIndex(of: ":") {
                    let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if name == "range" {
                        clientRange = val
                    }
                }
            }

            if comps.path.hasPrefix("/offline-hls/") {
                self.serveOfflineHLSFile(
                    rawTarget: rawTarget,
                    decodedPath: comps.path,
                    method: method,
                    rangeHeader: clientRange,
                    conn: conn
                )
                return
            }

            guard let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
                  let upstream = Self.decodeBase64URL(encoded) else {
                Self.sendSimple(conn: conn, status: "400 Bad Request")
                return
            }
            let fnHint = comps.queryItems?.first(where: { $0.name == "fn" })?.value
                .flatMap { Self.decodeBase64String($0) }
            let bgHint = comps.queryItems?.first(where: { $0.name == "bg" })?.value
                .flatMap { Self.decodeBase64String($0) }
            let mpFlag = comps.queryItems?.first(where: { $0.name == "mp" })?.value
            let cbFlag = comps.queryItems?.first(where: { $0.name == "cb" })?.value == "1"
            let segFlag = comps.queryItems?.first(where: { $0.name == "seg" })?.value == "1"
            let encFlag = comps.queryItems?.first(where: { $0.name == "enc" })?.value == "1"
            let fmp4Flag = comps.queryItems?.first(where: { $0.name == "fmp4" })?.value == "1"
            let scrubFlag = comps.queryItems?.first(where: { $0.name == "scrub" })?.value == "1"
            let scFlag = comps.queryItems?.first(where: { $0.name == "sc" })?.value == "1"
            let reqPathLow = comps.path.lowercased()
            let isSegRelay = segFlag || reqPathLow.hasSuffix("/relay.ts") || reqPathLow.hasSuffix("/relay.m4s")
            let isKRelay = reqPathLow.hasSuffix("/relay.key")
            let profile: CloudMediaChunkBuffer.StreamProfile = (mpFlag == "a") ? .audio : .video

            let isHLSUpstream = HLSAdCleaner.isHLSURL(upstream)
            let isDriveOrCloudVOD = !isHLSUpstream
                && !isSegRelay
                && !isKRelay
                && (cbFlag || DrivePublicResolver.isGoogleDriveDownloadURL(upstream) || CloudMediaTypeSniffer.isCloudHost(upstream))
            if isDriveOrCloudVOD {
                self.serveFromChunkBuffer(
                    upstream: upstream,
                    method: method,
                    rangeHeader: clientRange,
                    filenameHint: fnHint,
                    badgeHint: bgHint,
                    profile: profile,
                    conn: conn
                )
                return
            }

            if method == "GET" && isKRelay,
               let keyData = HLSHotSegmentCache.shared.cachedKeySync(for: upstream),
               !keyData.isEmpty {
                let packet = Self.buildCachedBinaryHTTPPacket(
                    bodyData: keyData,
                    mime: "application/octet-stream",
                    rangeHeader: clientRange
                )
                conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    conn.cancel()
                })
                return
            }

            if method == "GET" && isSegRelay {
                // Scrub preview requests MUST NOT fire lookahead prewarm or evict main playback hot segments!
                if !scrubFlag {
                    let lookaheadCount = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 : 3
                    let upcoming = MeineHLSResourceLoader.shared.nextSegmentURLs(after: upstream, count: lookaheadCount)
                    for nextSegURL in upcoming {
                        HLSHotSegmentCache.shared.prewarmSegment(url: nextSegURL, allowInLowPowerMode: true, persistToDisk: scFlag)
                    }
                }
                if let lookup = HLSHotSegmentCache.shared.lookupCachedOrInFlight(for: upstream, checkDisk: scFlag) {
                    switch lookup {
                    case .cached(let seg):
                        DispatchQueue.global(qos: .userInitiated).async {
                            let packet = Self.buildCachedSegmentHTTPPacket(
                                segment: seg,
                                upstreamURL: upstream,
                                isEncrypted: encFlag,
                                isFMP4: fmp4Flag,
                                rangeHeader: clientRange
                            )
                            conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                                conn.cancel()
                            })
                        }
                        return
                    case .inFlight(let task):
                        Task.detached(priority: .userInitiated) { [weak self] in
                            if let seg = await task.value {
                                let packet = Self.buildCachedSegmentHTTPPacket(
                                    segment: seg,
                                    upstreamURL: upstream,
                                    isEncrypted: encFlag,
                                    isFMP4: fmp4Flag,
                                    rangeHeader: clientRange
                                )
                                conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                                    conn.cancel()
                                })
                                return
                            }
                            guard let self else { conn.cancel(); return }
                            self.queue.async {
                                let resolved = self.resolveEffectiveTarget(for: upstream, allowHotCDN: true)
                                let sessionBox = RelaySessionBox()
                                self.startDelegateRelay(
                                    upstream: resolved.url,
                                    cacheKeyURL: upstream,
                                    method: method,
                                    rangeHeader: clientRange,
                                    originalRequestedStart: Self.parseByteRange(clientRange)?.start ?? 0,
                                    filenameHint: fnHint,
                                    badgeHint: bgHint,
                                    isSegmentRelay: isSegRelay,
                                    isEncryptedSegment: encFlag,
                                    isFMP4Segment: fmp4Flag,
                                    isKeyRelay: isKRelay,
                                    cacheSegmentToDisk: scFlag && !scrubFlag,
                                    didRetryDrive: false,
                                    usedHotCDN: resolved.usedHotCDN,
                                    didRetryHotCDNFallback: false,
                                    conn: conn,
                                    sessionBox: sessionBox,
                                    installDisconnectWatcher: true
                                )
                            }
                        }
                        return
                    }
                }
            }

            // Continuous single-stream pass-through relay for live IPTV / HLS / generic HTTP streams
            let resolved = self.resolveEffectiveTarget(for: upstream, allowHotCDN: true)
            let sessionBox = RelaySessionBox()

            self.startDelegateRelay(
                upstream: resolved.url,
                cacheKeyURL: upstream,
                method: method,
                rangeHeader: clientRange,
                originalRequestedStart: Self.parseByteRange(clientRange)?.start ?? 0,
                filenameHint: fnHint,
                badgeHint: bgHint,
                isSegmentRelay: isSegRelay,
                isEncryptedSegment: encFlag,
                isFMP4Segment: fmp4Flag,
                isKeyRelay: isKRelay,
                cacheSegmentToDisk: scFlag && !scrubFlag,
                didRetryDrive: false,
                usedHotCDN: resolved.usedHotCDN,
                didRetryHotCDNFallback: false,
                conn: conn,
                sessionBox: sessionBox,
                installDisconnectWatcher: true
            )
        }
    }

    static func buildCachedBinaryHTTPPacket(
        bodyData: Data,
        mime: String,
        rangeHeader: String?
    ) -> Data {
        let total = bodyData.count
        if let parsed = parseByteRange(rangeHeader), total > 0 {
            let start = max(0, min(Int(parsed.start), total - 1))
            let endExclusive: Int
            if let reqEnd = parsed.endExclusive {
                endExclusive = max(start + 1, min(Int(reqEnd), total))
            } else {
                endExclusive = total
            }
            let slice = (start == 0 && endExclusive == total) ? bodyData : bodyData.subdata(in: start..<endExclusive)
            let header = "HTTP/1.1 206 Partial Content\r\nContent-Type: \(mime)\r\nContent-Length: \(slice.count)\r\nContent-Range: bytes \(start)-\(endExclusive - 1)/\(total)\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
            var packet = Data(header.utf8)
            packet.reserveCapacity(packet.count + slice.count)
            packet.append(slice)
            return packet
        }
        let header = "HTTP/1.1 200 OK\r\nContent-Type: \(mime)\r\nContent-Length: \(total)\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        var packet = Data(header.utf8)
        packet.reserveCapacity(packet.count + total)
        packet.append(bodyData)
        return packet
    }

    static func buildCachedSegmentHTTPPacket(
        segment: HLSHotSegmentCache.CachedSegment,
        upstreamURL: URL,
        isEncrypted: Bool,
        isFMP4: Bool,
        rangeHeader: String? = nil
    ) -> Data {
        var bodyData = segment.data
        var sniffedMime: String? = nil
        if !isEncrypted {
            if let sniffed = sniffMediaSegmentContentType(bodyData, fallbackURL: upstreamURL) {
                sniffedMime = sniffed
            } else if let tsSlice = detectDisguisedMPEGTSSlice(in: bodyData) {
                sniffedMime = "video/mp2t"
                if tsSlice.offset >= 0 && tsSlice.offset < bodyData.count {
                    let endExclusive: Int
                    if let exactLen = tsSlice.length, exactLen > 0 {
                        endExclusive = min(bodyData.count, tsSlice.offset + exactLen)
                    } else {
                        endExclusive = bodyData.count
                    }
                    if tsSlice.offset > 0 || endExclusive < bodyData.count {
                        bodyData = bodyData.subdata(in: tsSlice.offset..<endExclusive)
                    }
                }
            }
        }
        let mime = normalizeSegmentMimeType(
            upstreamContentType: segment.contentType,
            isFMP4: isFMP4,
            sniffedMimeType: sniffedMime
        )
        return buildCachedBinaryHTTPPacket(bodyData: bodyData, mime: mime, rangeHeader: rangeHeader)
    }

    private func watchPullClientDisconnect(conn: NWConnection, box: PullChunkConnectionBox) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self, weak box] _, _, isComplete, error in
            guard let self, let box else { return }
            if error != nil {
                box.closeAndCancel(owner: self)
                return
            }
            if isComplete {
                // Fix L2: Clean TCP half-close (SHUT_WR after HTTP GET) — client (VLC/CFNetwork) is still reading the response body!
                return
            }
            if !box.lock.withLock({ box.closed }) {
                self.watchPullClientDisconnect(conn: conn, box: box)
            }
        }
    }

    /// Pull-paced `CloudMediaChunkBuffer` responder (`Connection: close`, OS kernel TCP backpressure, 256 KB coalesced slices,
    /// coalesced cold Drive probe, half-close-safe peer-disconnect watcher, 0 ms HEAD/NVMe seeks!).
    private func serveFromChunkBuffer(
        upstream: URL,
        method: String,
        rangeHeader: String?,
        filenameHint: String?,
        badgeHint: String?,
        profile: CloudMediaChunkBuffer.StreamProfile,
        conn: NWConnection
    ) {
        let parsedRange = Self.parseByteRange(rangeHeader)
        let reqStart = max(Int64(0), parsedRange?.start ?? 0)
        let reqEndExclusive = parsedRange?.endExclusive
        let hasClientRange = (parsedRange != nil)
        let isHead = (method == "HEAD")

        // 0ms fast-path for `HEAD` when metadata is already in RAM/NVMe!
        if isHead,
           let snap = CloudMediaChunkBuffer.shared.cachedSnapshot(for: upstream),
           let totalLen = snap.contentLength, totalLen > 0 {
            let mime = snap.detectedType?.mimeType
                ?? CloudMediaTypeSniffer.infer(filenameHint: filenameHint, badgeHint: badgeHint, upstreamURL: upstream)?.mimeType
                ?? (profile == .audio ? "audio/mp4" : "video/mp4")
            let headerStr = "HTTP/1.1 200 OK\r\nContent-Type: \(mime)\r\nAccept-Ranges: bytes\r\nContent-Length: \(totalLen)\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(headerStr.utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })
            return
        }

        let canonKey = CloudMediaChunkBuffer.canonicalKey(for: upstream)
        let box: PullChunkConnectionBox = stateLock.withLock {
            let bid = nextPullBoxID
            nextPullBoxID &+= 1
            let created = PullChunkConnectionBox(id: bid, canonicalKey: canonKey, conn: conn)
            activePullBoxes[bid] = created
            return created
        }

        conn.stateUpdateHandler = { [weak self, weak box] st in
            switch st {
            case .failed, .cancelled:
                box?.closeAndCancel(owner: self)
            default:
                break
            }
        }

        // Half-close-safe peer-disconnect watcher so abandoned AVPlayer/VLC seeks cancel upstream readers without killing SHUT_WR clients!
        watchPullClientDisconnect(conn: conn, box: box)

        // Coalesce cold Google Drive resolution BEFORE opening reader (with Direct Stride Promotion!)
        if CloudMediaChunkBuffer.shared.cachedSnapshot(for: upstream) == nil
            && DrivePublicResolver.isGoogleDriveDownloadURL(upstream) {
            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                let resolved = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: upstream,
                    filenameHint: filenameHint,
                    badgeHint: badgeHint,
                    playIntent: true,
                    profile: profile
                )
                let stillOpen: Bool = box.lock.withLock { !box.closed }
                guard stillOpen else { return }
                if let errMsg = resolved.errorMessage {
                    let statusLine = errMsg.contains("401") || errMsg.contains("OAuth") ? "401 Unauthorized" : (errMsg.contains("429") || errMsg.contains("24 giờ") ? "429 Too Many Requests" : "403 Forbidden")
                    box.lock.withLock { box.headersSent = true }
                    let body = Data("HTTP/1.1 \(statusLine)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                    conn.send(content: body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                        box.closeAndCancel(owner: self)
                    })
                    return
                }
                self.attachPullReaderToChunkBuffer(
                    upstream: upstream,
                    resolvedTarget: resolved.url,
                    reqStart: reqStart,
                    reqEndExclusive: reqEndExclusive,
                    hasClientRange: hasClientRange,
                    isHead: isHead,
                    filenameHint: filenameHint,
                    badgeHint: badgeHint,
                    profile: profile,
                    conn: conn,
                    box: box
                )
            }
            return
        }

        let resolvedTarget = resolveEffectiveTarget(for: upstream, allowHotCDN: false).url
        attachPullReaderToChunkBuffer(
            upstream: upstream,
            resolvedTarget: resolvedTarget,
            reqStart: reqStart,
            reqEndExclusive: reqEndExclusive,
            hasClientRange: hasClientRange,
            isHead: isHead,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: profile,
            conn: conn,
            box: box
        )
    }

    private func attachPullReaderToChunkBuffer(
        upstream: URL,
        resolvedTarget: URL,
        reqStart: Int64,
        reqEndExclusive: Int64?,
        hasClientRange: Bool,
        isHead: Bool,
        filenameHint: String?,
        badgeHint: String?,
        profile: CloudMediaChunkBuffer.StreamProfile,
        conn: NWConnection,
        box: PullChunkConnectionBox
    ) {
        let sliceSize = 262_144

        @Sendable func buildHeaderBlob(totalLen: Int64?, detected: CloudMediaTypeSniffer.DetectedType) -> (data: Data, is416: Bool) {
            if isHead {
                let acceptRanges = (totalLen ?? 0) > 0 ? "bytes" : "none"
                var h = "HTTP/1.1 200 OK\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: \(acceptRanges)\r\n"
                if let totalLen, totalLen > 0 { h += "Content-Length: \(totalLen)\r\n" }
                h += "Connection: close\r\n\r\n"
                return (Data(h.utf8), false)
            }
            if hasClientRange, let totalLen, totalLen > 0 {
                if reqStart >= totalLen {
                    let h = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(totalLen)\r\nConnection: close\r\n\r\n"
                    return (Data(h.utf8), true)
                }
                let endInclusive = min(reqEndExclusive ?? totalLen, totalLen) - 1
                let bodyLen = max(Int64(0), endInclusive - reqStart + 1)
                let h = "HTTP/1.1 206 Partial Content\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(reqStart)-\(endInclusive)/\(totalLen)\r\nContent-Length: \(bodyLen)\r\nConnection: close\r\n\r\n"
                return (Data(h.utf8), false)
            }
            if let totalLen, totalLen > 0 {
                let endInclusive = min(reqEndExclusive ?? totalLen, totalLen) - 1
                let bodyLen = max(Int64(0), endInclusive - reqStart + 1)
                if reqStart > 0 || (reqEndExclusive != nil && reqEndExclusive! < totalLen) {
                    let h = "HTTP/1.1 206 Partial Content\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(reqStart)-\(endInclusive)/\(totalLen)\r\nContent-Length: \(bodyLen)\r\nConnection: close\r\n\r\n"
                    return (Data(h.utf8), false)
                }
                let h = "HTTP/1.1 200 OK\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: bytes\r\nContent-Length: \(totalLen)\r\nConnection: close\r\n\r\n"
                return (Data(h.utf8), false)
            }
            // Unknown-length stream (RFC 9110 §14.4 compliant for libvlc 4):
            if reqStart > 0 {
                if let endEx = reqEndExclusive, endEx > reqStart {
                    let bodyLen = endEx - reqStart
                    let h = "HTTP/1.1 206 Partial Content\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(reqStart)-\(endEx - 1)/*\r\nContent-Length: \(bodyLen)\r\nConnection: close\r\n\r\n"
                    return (Data(h.utf8), false)
                }
                // Never mislabel non-zero byte offset as `200 OK` (corrupts demuxer!)
                let h = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */*\r\nConnection: close\r\n\r\n"
                return (Data(h.utf8), true)
            }
            let h = "HTTP/1.1 200 OK\r\nContent-Type: \(detected.mimeType)\r\nAccept-Ranges: none\r\nConnection: close\r\n\r\n"
            return (Data(h.utf8), false)
        }

        let token = CloudMediaChunkBuffer.shared.openReader(
            for: upstream,
            resolvedTarget: resolvedTarget,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            startOffset: isHead ? 0 : reqStart,
            endOffset: isHead ? nil : reqEndExclusive,
            isContentInfoOnly: isHead,
            pullPaced: !isHead,
            profile: profile,
            callbackQueueOverride: box.sendQueue,
            onMetadata: { [weak self] totalLen, detected in
                let built = buildHeaderBlob(totalLen: totalLen, detected: detected)
                let isTerminalHeader = isHead || built.is416
                let terminalAction: (shouldSend: Bool, cancelTok: CloudMediaChunkBuffer.ReaderToken?) = box.lock.withLock {
                    guard !box.closed && !box.headersSent else { return (false, nil) }
                    box.headersSent = true
                    if isTerminalHeader {
                        box.closed = true
                        let tok = box.token
                        box.token = nil
                        return (true, tok)
                    }
                    return (true, nil)
                }
                if let cancelTok = terminalAction.cancelTok {
                    CloudMediaChunkBuffer.shared.cancelReader(cancelTok)
                }
                guard terminalAction.shouldSend else { return }
                if isTerminalHeader {
                    conn.send(content: built.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                        self?.unregisterPullBox(id: box.id)
                        conn.cancel()
                    })
                    return
                }
                conn.send(content: built.data, completion: .contentProcessed { [weak self] err in
                    if err != nil {
                        box.closeAndCancel(owner: self)
                        return
                    }
                    let activeTok: CloudMediaChunkBuffer.ReaderToken? = box.lock.withLock {
                        box.headersProcessed = true
                        guard !box.closed && !box.initialSliceRequested, let t = box.token else { return nil }
                        box.initialSliceRequested = true
                        return t
                    }
                    if let activeTok {
                        CloudMediaChunkBuffer.shared.requestNextSlice(activeTok, maxBytes: sliceSize)
                    }
                })
            },
            onData: { [weak self] slice in
                guard !isHead else { return }
                let stateCheck: (closed: Bool, needsFallbackHeaders: Bool) = box.lock.withLock {
                    if box.closed { return (true, false) }
                    if !box.headersSent {
                        box.headersSent = true
                        return (false, true)
                    }
                    return (false, false)
                }
                guard !stateCheck.closed else { return }
                var payload = slice
                if stateCheck.needsFallbackHeaders {
                    let snap = CloudMediaChunkBuffer.shared.cachedSnapshot(for: upstream)
                    let fallbackType = snap?.detectedType
                        ?? CloudMediaTypeSniffer.infer(filenameHint: filenameHint, badgeHint: badgeHint, upstreamURL: upstream)
                        ?? (profile == .audio
                            ? CloudMediaTypeSniffer.DetectedType(mimeType: "audio/mp4", uti: "public.mpeg-4-audio", fileExtension: "m4a")
                            : CloudMediaTypeSniffer.DetectedType(mimeType: "video/mp4", uti: "public.mpeg-4", fileExtension: "mp4"))
                    let built = buildHeaderBlob(totalLen: snap?.contentLength, detected: fallbackType)
                    if built.is416 {
                        let cancelTok: CloudMediaChunkBuffer.ReaderToken? = box.lock.withLock {
                            box.closed = true
                            let tok = box.token
                            box.token = nil
                            return tok
                        }
                        if let cancelTok {
                            CloudMediaChunkBuffer.shared.cancelReader(cancelTok)
                        }
                        conn.send(content: built.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                            self?.unregisterPullBox(id: box.id)
                            conn.cancel()
                        })
                        return
                    }
                    payload = built.data + slice
                }
                conn.send(content: payload, completion: .contentProcessed { [weak self] err in
                    if err != nil {
                        box.closeAndCancel(owner: self)
                        return
                    }
                    let activeTok: CloudMediaChunkBuffer.ReaderToken? = box.lock.withLock {
                        box.closed ? nil : box.token
                    }
                    if let activeTok {
                        CloudMediaChunkBuffer.shared.requestNextSlice(activeTok, maxBytes: sliceSize)
                    }
                })
            },
            onComplete: { [weak self] err in
                let snap: (closed: Bool, headersSent: Bool) = box.lock.withLock {
                    let s = (box.closed, box.headersSent)
                    if !box.closed { box.closed = true }
                    return s
                }
                guard !snap.closed else { return }
                if let err {
                    if !snap.headersSent {
                        let code = (err as NSError).code
                        let statusLine: String
                        switch code {
                        case 401: statusLine = "401 Unauthorized"
                        case 403: statusLine = "403 Forbidden"
                        case 404: statusLine = "404 Not Found"
                        case 410: statusLine = "410 Gone"
                        case 429: statusLine = "429 Too Many Requests"
                        default: statusLine = "502 Bad Gateway"
                        }
                        let body = Data("HTTP/1.1 \(statusLine)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                        conn.send(content: body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                            self?.unregisterPullBox(id: box.id)
                            conn.cancel()
                        })
                    } else {
                        conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                            self?.unregisterPullBox(id: box.id)
                            conn.cancel()
                        })
                    }
                } else if !isHead {
                    if !snap.headersSent {
                        let body = Data("HTTP/1.1 200 OK\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                        conn.send(content: body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                            self?.unregisterPullBox(id: box.id)
                            conn.cancel()
                        })
                    } else {
                        conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
                            self?.unregisterPullBox(id: box.id)
                            conn.cancel()
                        })
                    }
                }
            }
        )

        let readyToKick: CloudMediaChunkBuffer.ReaderToken? = box.lock.withLock {
            if box.closed { return nil }
            box.token = token
            if !isHead && box.headersProcessed && !box.initialSliceRequested {
                box.initialSliceRequested = true
                return token
            }
            return nil
        }
        let wasClosedEarly: Bool = box.lock.withLock { box.closed }
        if wasClosedEarly {
            CloudMediaChunkBuffer.shared.cancelReader(token)
            return
        }
        if let readyToKick {
            CloudMediaChunkBuffer.shared.requestNextSlice(readyToKick, maxBytes: sliceSize)
        }
    }

    private func resolveEffectiveTarget(for upstream: URL, allowHotCDN: Bool) -> (url: URL, usedHotCDN: Bool) {
        let rawKey = upstream.absoluteString
        let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: upstream)
        let now = Date()
        stateLock.lock()
        let hotHit = allowHotCDN ? hotCDNCache[canonicalKey] : nil
        let localHit = resolvedDriveCache[canonicalKey] ?? resolvedDriveCache[rawKey]
        stateLock.unlock()

        if let hotHit, hotHit.expiresAt > now {
            return (hotHit.url, true)
        }
        if allowHotCDN, let snapHot = CloudMediaChunkBuffer.shared.cachedSnapshot(for: upstream)?.hotCDNURL {
            return (snapHot, true)
        }
        if let localHit, localHit.expiresAt > now {
            return (localHit.url, false)
        }
        if let snap = CloudMediaChunkBuffer.shared.cachedSnapshot(for: upstream) {
            return (snap.canonicalResolvedURL, false)
        }
        return (upstream, false)
    }

    fileprivate func fallbackFromExpiredHotCDN(relay: ActiveRelay) {
        let closed: Bool = relay.sessionBox.lock.withLock { relay.sessionBox.closed }
        guard !closed else {
            relay.conn.cancel()
            return
        }
        evictHotCDN(for: relay.upstream)
        let fallback = resolveEffectiveTarget(for: relay.upstream, allowHotCDN: false)
        startDelegateRelay(
            upstream: fallback.url,
            cacheKeyURL: relay.upstream,
            method: relay.method,
            rangeHeader: relay.rangeHeader,
            originalRequestedStart: relay.originalRequestedStart,
            filenameHint: relay.filenameHint,
            badgeHint: relay.badgeHint,
            isSegmentRelay: relay.isSegmentRelay,
            isEncryptedSegment: relay.isEncryptedSegment,
            isFMP4Segment: relay.isFMP4Segment,
            isKeyRelay: relay.isKeyRelay,
            cacheSegmentToDisk: relay.cacheSegmentToDisk,
            didRetryDrive: relay.didRetryDrive,
            usedHotCDN: false,
            didRetryHotCDNFallback: true,
            resumeAttempts: relay.resumeAttempts,
            skipHeadersOnResume: relay.skipHeadersOnResume,
            priorBytesForwarded: relay.priorBytesForwarded,
            expectedBodyLength: relay.expectedBodyLength,
            conn: relay.conn,
            sessionBox: relay.sessionBox,
            installDisconnectWatcher: false
        )
    }

    fileprivate func recoverDriveRelayAndRetry(relay: ActiveRelay, html: String, totalBytesForwarded: Int64) {
        let orig = relay.upstream
        evictHotCDN(for: orig)
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else {
                relay.conn.cancel()
                return
            }
            let closed: Bool = relay.sessionBox.lock.withLock { relay.sessionBox.closed }
            guard !closed else {
                relay.conn.cancel()
                return
            }
            await DrivePublicResolver.invalidateCachedDirectURL(for: orig.absoluteString)
            let rk = DrivePublicResolver.resourceKey(from: orig.absoluteString)
            let fid = DrivePublicResolver.extractFileID(from: orig)
            let cleanCanonical = fid.flatMap { DrivePublicResolver.directDownload(fileID: $0, resourceKey: rk) } ?? orig
            await DrivePublicResolver.invalidateCachedDirectURL(for: cleanCanonical.absoluteString)
            let targetURL: URL
            if let confirmed = DrivePublicResolver.parseConfirmDownloadURL(fromHTML: html, fallbackFileID: fid, resourceKey: rk) {
                targetURL = confirmed
            } else {
                let refreshed = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: cleanCanonical,
                    filenameHint: relay.filenameHint,
                    badgeHint: relay.badgeHint
                )
                guard refreshed.errorMessage == nil else {
                    Self.sendSimple(conn: relay.conn, status: "403 Forbidden")
                    return
                }
                targetURL = refreshed.url
            }
            if !CloudMediaTypeSniffer.isEphemeralRedirectURL(targetURL) {
                let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: orig)
                self.stateLock.withLock {
                    self.resolvedDriveCache[canonicalKey] = (targetURL, Date().addingTimeInterval(600))
                    self.resolvedDriveCache[orig.absoluteString] = (targetURL, Date().addingTimeInterval(600))
                    self.resolvedDriveCache[cleanCanonical.absoluteString] = (targetURL, Date().addingTimeInterval(600))
                }
            }
            let closedAfter: Bool = relay.sessionBox.lock.withLock { relay.sessionBox.closed }
            guard !closedAfter else {
                relay.conn.cancel()
                return
            }
            let effectiveRange: String?
            if relay.skipHeadersOnResume || totalBytesForwarded > 0 {
                let resumeStart = relay.originalRequestedStart + totalBytesForwarded
                if let endExcl = relay.requestedEndExclusive, endExcl > resumeStart {
                    effectiveRange = "bytes=\(resumeStart)-\(endExcl - 1)"
                } else {
                    effectiveRange = "bytes=\(resumeStart)-"
                }
            } else {
                effectiveRange = relay.rangeHeader
            }
            self.startDelegateRelay(
                upstream: targetURL,
                cacheKeyURL: orig,
                method: relay.method,
                rangeHeader: effectiveRange,
                originalRequestedStart: relay.originalRequestedStart,
                filenameHint: relay.filenameHint,
                badgeHint: relay.badgeHint,
                isSegmentRelay: relay.isSegmentRelay,
                isEncryptedSegment: relay.isEncryptedSegment,
                isFMP4Segment: relay.isFMP4Segment,
                isKeyRelay: relay.isKeyRelay,
                didRetryDrive: true,
                usedHotCDN: false,
                didRetryHotCDNFallback: true,
                resumeAttempts: relay.resumeAttempts,
                skipHeadersOnResume: relay.skipHeadersOnResume,
                priorBytesForwarded: totalBytesForwarded,
                expectedBodyLength: relay.expectedBodyLength,
                conn: relay.conn,
                sessionBox: relay.sessionBox,
                installDisconnectWatcher: false
            )
        }
    }

    /// Seamlessly resumes an upstream HTTP stream from `originalRequestedStart + totalBytesForwarded` on the SAME loopback
    /// `NWConnection` if Google Drive drops a connection mid-movie, without ever double-counting prior segments!
    fileprivate func resumeDroppedRelayMidStream(
        relay: ActiveRelay,
        totalBytesForwarded: Int64,
        expectedBodyLength: Int64?
    ) {
        let closed: Bool = relay.sessionBox.lock.withLock { relay.sessionBox.closed }
        guard !closed else {
            relay.conn.cancel()
            return
        }
        let strippedBytes: Int64 = relay.lock.withLock { relay.strippedPrefixBytes }
        let nextStart = Self.nextResumeByteOffset(
            originalStart: relay.originalRequestedStart,
            priorBytesForwarded: relay.priorBytesForwarded,
            segmentBytesForwarded: totalBytesForwarded - relay.priorBytesForwarded
        ) + strippedBytes
        let nextRange: String
        if let endExcl = relay.requestedEndExclusive, endExcl > nextStart {
            nextRange = "bytes=\(nextStart)-\(endExcl - 1)"
        } else {
            nextRange = "bytes=\(nextStart)-"
        }
        let orig = relay.upstream
        let resolved = resolveEffectiveTarget(for: orig, allowHotCDN: true)

        startDelegateRelay(
            upstream: resolved.url,
            cacheKeyURL: orig,
            method: "GET",
            rangeHeader: nextRange,
            originalRequestedStart: relay.originalRequestedStart,
            filenameHint: relay.filenameHint,
            badgeHint: relay.badgeHint,
            isSegmentRelay: relay.isSegmentRelay,
            isEncryptedSegment: relay.isEncryptedSegment,
            isFMP4Segment: relay.isFMP4Segment,
            isKeyRelay: relay.isKeyRelay,
            didRetryDrive: relay.didRetryDrive,
            usedHotCDN: resolved.usedHotCDN,
            didRetryHotCDNFallback: false,
            resumeAttempts: relay.resumeAttempts + 1,
            skipHeadersOnResume: true,
            priorBytesForwarded: totalBytesForwarded,
            strippedPrefixBytes: strippedBytes,
            expectedBodyLength: expectedBodyLength,
            conn: relay.conn,
            sessionBox: relay.sessionBox,
            installDisconnectWatcher: false
        )
    }

    private func watchClientDisconnect(conn: NWConnection, sessionBox: RelaySessionBox) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                let currentID: Int = sessionBox.lock.withLock {
                    sessionBox.closed = true
                    return sessionBox.currentTaskID
                }
                if currentID != 0 {
                    self.relayDelegate.cancel(taskID: currentID)
                }
                conn.cancel()
            } else if isComplete {
                // Clean TCP half-close (client finished sending HTTP request via SHUT_WR while still reading response body):
                // stop polling `receive`, and rely on `conn.send` write errors / `stateUpdateHandler` for real disconnects!
                return
            } else {
                let closed: Bool = sessionBox.lock.withLock { sessionBox.closed }
                if !closed {
                    self.watchClientDisconnect(conn: conn, sessionBox: sessionBox)
                }
            }
        }
    }

    private func startDelegateRelay(
        upstream: URL,
        cacheKeyURL: URL,
        method: String,
        rangeHeader: String?,
        originalRequestedStart: Int64,
        filenameHint: String?,
        badgeHint: String?,
        isSegmentRelay: Bool = false,
        isEncryptedSegment: Bool = false,
        isFMP4Segment: Bool = false,
        isKeyRelay: Bool = false,
        cacheSegmentToDisk: Bool = false,
        didRetryDrive: Bool,
        usedHotCDN: Bool,
        didRetryHotCDNFallback: Bool,
        resumeAttempts: Int = 0,
        skipHeadersOnResume: Bool = false,
        priorBytesForwarded: Int64 = 0,
        strippedPrefixBytes: Int64 = 0,
        expectedBodyLength: Int64? = nil,
        conn: NWConnection,
        sessionBox: RelaySessionBox,
        installDisconnectWatcher: Bool
    ) {
        var req = URLRequest(url: upstream)
        req.httpMethod = method
        req.timeoutInterval = (isSegmentRelay || isKeyRelay) ? 14 : 25
        let isTextPlaylist = !isSegmentRelay && !isKeyRelay && HLSAdCleaner.isHLSURL(upstream)
        if !isTextPlaylist {
            req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        MeineFastCDN.applyFastTransport(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        if let rangeHeader, !rangeHeader.isEmpty {
            req.setValue(rangeHeader, forHTTPHeaderField: "Range")
        }
        let relayedViaWorker = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)

        let task = relaySession.dataTask(with: req)
        let taskID = task.taskIdentifier
        let relay = ActiveRelay(
            taskID: taskID,
            method: method,
            upstream: cacheKeyURL,
            relayedViaWorker: relayedViaWorker,
            rangeHeader: rangeHeader,
            originalRequestedStart: originalRequestedStart,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            isSegmentRelay: isSegmentRelay,
            isEncryptedSegment: isEncryptedSegment,
            isFMP4Segment: isFMP4Segment,
            isKeyRelay: isKeyRelay,
            cacheSegmentToDisk: cacheSegmentToDisk,
            didRetryDrive: didRetryDrive,
            usedHotCDN: usedHotCDN,
            didRetryHotCDNFallback: didRetryHotCDNFallback,
            resumeAttempts: resumeAttempts,
            skipHeadersOnResume: skipHeadersOnResume,
            priorBytesForwarded: priorBytesForwarded,
            strippedPrefixBytes: strippedPrefixBytes,
            expectedBodyLength: expectedBodyLength,
            conn: conn,
            sessionBox: sessionBox
        )
        relay.task = task
        relayDelegate.register(relay)
        if installDisconnectWatcher {
            conn.stateUpdateHandler = { [weak self] state in
                switch state {
                case .cancelled, .failed:
                    let currentID: Int = sessionBox.lock.withLock {
                        sessionBox.closed = true
                        return sessionBox.currentTaskID
                    }
                    if currentID != 0 {
                        self?.relayDelegate.cancel(taskID: currentID)
                    }
                default:
                    break
                }
            }
            watchClientDisconnect(conn: conn, sessionBox: sessionBox)
        }
        task.resume()
    }

    private func serveOfflineHLSFile(
        rawTarget: String,
        decodedPath: String,
        method: String,
        rangeHeader: String?,
        conn: NWConnection
    ) {
        // Reject raw traversal tokens before and after percent-decoding
        let rawLow = rawTarget.lowercased()
        if rawLow.contains("..") || rawLow.contains("%2e") || rawLow.contains("%2f") || rawLow.contains("%5c") || rawLow.contains("\\") {
            Self.sendSimple(conn: conn, status: "403 Forbidden")
            return
        }
        let prefix = "/offline-hls/"
        guard decodedPath.hasPrefix(prefix) else {
            Self.sendSimple(conn: conn, status: "404 Not Found")
            return
        }
        let remainder = String(decodedPath.dropFirst(prefix.count))
        let segments = remainder.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard segments.count == 2 else {
            Self.sendSimple(conn: conn, status: "403 Forbidden")
            return
        }
        let token = segments[0]
        let fileName = segments[1]
        guard !token.isEmpty,
              !fileName.isEmpty,
              fileName != ".",
              fileName != "..",
              !fileName.contains(".."),
              !fileName.contains("/"),
              !fileName.contains("\\"),
              !fileName.contains("\0") else {
            Self.sendSimple(conn: conn, status: "403 Forbidden")
            return
        }
        guard let baseDir = stateLock.withLock({ offlineDirectories[token] }) else {
            Self.sendSimple(conn: conn, status: "404 Not Found")
            return
        }
        let targetURL = baseDir.appendingPathComponent(fileName).standardizedFileURL
        let basePrefix = baseDir.standardizedFileURL.path.hasSuffix("/")
            ? baseDir.standardizedFileURL.path
            : baseDir.standardizedFileURL.path + "/"
        guard targetURL.path.hasPrefix(basePrefix) else {
            Self.sendSimple(conn: conn, status: "403 Forbidden")
            return
        }

        offlineFileQueue.async {
            let fm = FileManager.default
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDir), !isDir.boolValue,
                  let attrs = try? fm.attributesOfItem(atPath: targetURL.path),
                  let fileSize = (attrs[.size] as? NSNumber)?.int64Value, fileSize >= 0 else {
                Self.sendSimple(conn: conn, status: "404 Not Found")
                return
            }

            let ext = targetURL.pathExtension.lowercased()
            let contentType: String = {
                switch ext {
                case "m3u8": return "application/vnd.apple.mpegurl; charset=utf-8"
                case "ts": return "video/mp2t"
                case "mp4", "m4s", "m4v": return "video/mp4"
                case "m4a": return "audio/mp4"
                case "aac": return "audio/aac"
                case "mp3": return "audio/mpeg"
                case "vtt": return "text/vtt; charset=utf-8"
                default: return "application/octet-stream"
                }
            }()

            var start: Int64 = 0
            var endExclusive: Int64 = fileSize
            var isPartial = false
            if let rangeHeader, !rangeHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                guard let parsed = Self.parseByteRange(rangeHeader) else {
                    Self.sendSimple(conn: conn, status: "416 Range Not Satisfiable")
                    return
                }
                guard parsed.start < fileSize else {
                    let payload = Data("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(fileSize)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                    conn.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                    return
                }
                start = parsed.start
                endExclusive = min(parsed.endExclusive ?? fileSize, fileSize)
                isPartial = true
            }
            let contentLength = max(0, endExclusive - start)

            var headerText = isPartial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
            headerText += "Content-Type: \(contentType)\r\n"
            headerText += "Accept-Ranges: bytes\r\n"
            if isPartial {
                headerText += "Content-Range: bytes \(start)-\(max(start, endExclusive - 1))/\(fileSize)\r\n"
            }
            headerText += "Content-Length: \(contentLength)\r\n"
            headerText += "Cache-Control: no-store\r\n"
            headerText += "Connection: close\r\n\r\n"
            let headerData = Data(headerText.utf8)

            if method == "HEAD" || contentLength == 0 {
                conn.send(content: headerData, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    conn.cancel()
                })
                return
            }

            guard let fh = try? FileHandle(forReadingFrom: targetURL) else {
                Self.sendSimple(conn: conn, status: "500 Internal Server Error")
                return
            }
            do {
                if start > 0 {
                    try fh.seek(toOffset: UInt64(start))
                }
            } catch {
                try? fh.close()
                Self.sendSimple(conn: conn, status: "500 Internal Server Error")
                return
            }

            // Fast single-packet path for playlists (.m3u8) and small byte-range slices (<= 256 KB)
            if contentLength <= 262_144 {
                let body = (try? fh.read(upToCount: Int(contentLength))) ?? Data()
                try? fh.close()
                var packet = headerData
                packet.append(body)
                conn.send(content: packet, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                    conn.cancel()
                })
                return
            }

            let pumpQueue = DispatchQueue(label: "app.meine.media.proxy.offline-pump", qos: .userInitiated)
            final class PumpState: @unchecked Sendable {
                let fh: FileHandle
                var remaining: Int64
                var closed = false
                init(fh: FileHandle, remaining: Int64) {
                    self.fh = fh
                    self.remaining = remaining
                }
                func closeOnce() {
                    guard !closed else { return }
                    closed = true
                    try? fh.close()
                }
            }
            let state = PumpState(fh: fh, remaining: contentLength)

            func pumpNext() {
                pumpQueue.async {
                    guard !state.closed else { return }
                    if state.remaining <= 0 {
                        state.closeOnce()
                        conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            conn.cancel()
                        })
                        return
                    }
                    let chunkCount = Int(min(state.remaining, 262_144))
                    let chunk: Data
                    do {
                        chunk = (try state.fh.read(upToCount: chunkCount)) ?? Data()
                    } catch {
                        state.closeOnce()
                        conn.cancel()
                        return
                    }
                    if chunk.isEmpty {
                        state.closeOnce()
                        conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            conn.cancel()
                        })
                        return
                    }
                    state.remaining -= Int64(chunk.count)
                    let isLast = state.remaining <= 0
                    conn.send(
                        content: chunk,
                        contentContext: isLast ? .finalMessage : .defaultMessage,
                        isComplete: true,
                        completion: .contentProcessed { sendErr in
                            if sendErr != nil || isLast {
                                state.closeOnce()
                                conn.cancel()
                            } else {
                                pumpNext()
                            }
                        }
                    )
                }
            }

            conn.send(content: headerData, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { sendErr in
                if sendErr != nil {
                    state.closeOnce()
                    conn.cancel()
                } else {
                    pumpNext()
                }
            })
        }
    }

    fileprivate static func sendSimple(conn: NWConnection, status: String) {
        let payload = Data("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        conn.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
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
final class CinemaBurnInAdDetector: ObservableObject {
    @Published var suggestion: BurnInAdSuggestion? = nil
    @Published var ignoredWatermarks: Set<String> = []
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
