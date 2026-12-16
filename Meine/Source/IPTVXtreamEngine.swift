import Foundation
import Compression

// MARK: - Smooth Native-Grade IPTV (Extended M3U8 + #EXTVLCOPT + #KODIPROP + Kodi Pipe + Xtream Codes + Streaming Gzip XMLTV EPG)

struct IPTVEPGProgram: Codable, Equatable, Sendable {
    var channelID: String
    var title: String
    var description: String?
    var start: Date
    var stop: Date

    func progressFraction(at now: Date = Date()) -> Double {
        let total = stop.timeIntervalSince(start)
        guard total > 1 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}

struct IPTVParsedPlaylist: Sendable {
    var items: [CatalogItem]
    var epgURL: String?
    var epgURLs: [String] = []
    var perStreamHeaders: [String: [String: String]]

    var groups: [String] {
        var out: [String] = []
        var seen = Set<String>()
        for item in items {
            let g = (item.genres.first ?? item.subtitle).trimmingCharacters(in: .whitespacesAndNewlines)
            if !g.isEmpty, seen.insert(g).inserted {
                out.append(g)
            }
        }
        return out
    }
}

enum IPTVExtendedParser {
    private static let nonHTTPStreamPrefixes: [String] = [
        "rtmp://", "rtmps://", "rtsp://", "rtsps://", "udp://", "rtp://", "mms://", "mmsh://", "srt://"
    ]

    /// Decompresses RFC 1952 `.gz` payloads (`0x1F 0x8B` magic) using Apple's native `Compression` framework
    /// (`COMPRESSION_ZLIB` raw deflate) with zero extra linker dependencies; passes non-gzip data through unchanged.
    static func gunzipIfNeeded(_ data: Data, maxOutputBytes: Int = 64 * 1024 * 1024) -> Data {
        guard data.count >= 18, data[0] == 0x1F, data[1] == 0x8B, data[2] == 0x08 else {
            return data
        }
        let flg = data[3]
        var offset = 10
        if (flg & 0x04) != 0 { // FEXTRA
            guard offset + 2 <= data.count else { return data }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if (flg & 0x08) != 0 { // FNAME
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flg & 0x10) != 0 { // FCOMMENT
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flg & 0x02) != 0 { // FHCRC
            offset += 2
        }
        guard offset < data.count - 8 else { return data }
        let deflated = data.subdata(in: offset..<(data.count - 8))
        guard !deflated.isEmpty else { return data }

        let dummyPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPtr.deallocate() }
        var stream = compression_stream(
            dst_ptr: dummyPtr,
            dst_size: 0,
            src_ptr: dummyPtr,
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            return data
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 65_536
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuf.deallocate() }

        var output = Data()
        output.reserveCapacity(min(maxOutputBytes, deflated.count * 4))

        let success: Bool = deflated.withUnsafeBytes { rawBuf in
            guard let srcBase = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return false }
            stream.src_ptr = srcBase
            stream.src_size = deflated.count
            while true {
                stream.dst_ptr = dstBuf
                stream.dst_size = chunkSize
                let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxOutputBytes {
                        output.append(dstBuf, count: max(0, maxOutputBytes - output.count))
                        return true
                    }
                    output.append(dstBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return true
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return !output.isEmpty
                }
                if stream.src_size == 0 && produced == 0 {
                    return !output.isEmpty
                }
            }
        }
        return (success && !output.isEmpty) ? output : data
    }

    /// Strips Kodi/IPTV pipe headers (`https://.../live.m3u8|User-Agent=Foo&Referer=Bar`)
    /// into clean URL + HTTP headers map.
    static func splitPipeHeaders(from rawURL: String) -> (cleanURL: String, headers: [String: String]) {
        guard let pipeIdx = rawURL.firstIndex(of: "|") else {
            return (rawURL.trimmingCharacters(in: .whitespacesAndNewlines), [:])
        }
        let base = String(rawURL[..<pipeIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        let tail = String(rawURL[rawURL.index(after: pipeIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        var headers: [String: String] = [:]
        for pair in tail.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            guard kv.count == 2 else { continue }
            let rawK = String(kv[0]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawV = (String(kv[1]).removingPercentEncoding ?? String(kv[1])).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawK.isEmpty, !rawV.isEmpty else { continue }
            if let norm = normalizeHTTPHeaderKeyIfAllowed(rawK) {
                headers[norm] = rawV
            }
        }
        return (base, headers)
    }

    /// Accepts ONLY valid HTTP header keys from `#EXTVLCOPT:` / `#KODIPROP:` / Kodi pipe syntax so non-HTTP VLC
    /// flags (`network-caching`, `program`, `http-reconnect`, `live-caching`) NEVER leak into HTTP requests!
    static func normalizeHTTPHeaderKeyIfAllowed(_ raw: String) -> String? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch lower {
        case "user-agent", "http-user-agent", "ua": return "User-Agent"
        case "referer", "referrer", "http-referrer", "http-referer": return "Referer"
        case "origin", "http-origin": return "Origin"
        case "cookie", "http-cookie": return "Cookie"
        case "authorization", "http-authorization", "auth": return "Authorization"
        case "x-forwarded-for", "x-api-key", "accept", "accept-language":
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        default:
            return nil
        }
    }

    private static func normalizeHeaderKey(_ raw: String) -> String {
        normalizeHTTPHeaderKeyIfAllowed(raw) ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func unquoteHeaderValue(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2,
           (s.first == "\"" && s.last == "\"") || (s.first == "'" && s.last == "'") {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Registers per-channel headers on both the exact URL and (for HLS `.m3u8` streams or extensionless/query IPTV gateways)
    /// its directory prefix so relative media playlists, 302 redirects, and `.ts` segments inherit `Referer`/`Cookie`/`User-Agent`.
    static func registerStreamHeaders(_ headers: [String: String], forStreamURL resolved: String) {
        guard !headers.isEmpty else { return }
        CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved, headers: headers)
        if let u = URL(string: resolved),
           let scheme = u.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            let isExtensionlessOrQueryGateway = u.pathExtension.isEmpty || !(u.query ?? "").isEmpty
            if HLSAdCleaner.isHLSURL(u) || isExtensionlessOrQueryGateway {
                let dirPrefix = u.deletingLastPathComponent().absoluteString
                if dirPrefix.count >= 12 {
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: dirPrefix, headers: headers)
                } else if let host = u.host, !host.isEmpty,
                          CloudHTTPAuthRegistry.shared.headers(for: URL(string: "\(scheme)://\(host)/") ?? u).isEmpty {
                    CloudHTTPAuthRegistry.shared.register(
                        host: host,
                        headers: headers,
                        allowHTTP: scheme == "http"
                    )
                }
            }
        }
    }

    /// Parses full extended M3U / M3U8 playlists supporting UTF-8 BOM, multi-URL `url-tvg`, `tvg-id`, `tvg-logo`,
    /// `tvg-chno`, `group-title`, `#EXTGRP:`, HTTP-only `#EXTVLCOPT:`, `#EXTHTTP:{...}`, `#KODIPROP:` stream headers,
    /// Kodi pipe headers, non-HTTP IPTV schemes (`rtmp/rtsp/udp/rtp/mms/srt`), and duplicate-channel mirror merging.
    static func parseExtendedM3U(
        _ text: String,
        upstreamID: String,
        origin: URL? = nil,
        defaultHeaders: [String: String] = [:],
        maxItems: Int = 25_000
    ) -> IPTVParsedPlaylist {
        var items: [CatalogItem] = []
        items.reserveCapacity(min(25_000, max(64, text.utf8.count / 110)))
        var channelIndexByKey: [String: Int] = [:]
        channelIndexByKey.reserveCapacity(min(25_000, max(64, text.utf8.count / 120)))
        var epgURLs: [String] = []
        var seenEPGURLs = Set<String>()
        var perStreamHeaders: [String: [String: String]] = [:]
        var defaultHeaderOrigins = Set<String>()

        var pendingTitle: String?
        var pendingLogo: String?
        var pendingGroup: String?
        var pendingTvgID: String?
        var pendingChNo: String?
        var pendingHeaders: [String: String] = [:]
        var isLiveHint = true
        var stopParsing = false

        text.enumerateLines { rawLine, stop in
            if stopParsing {
                stop = true
                return
            }
            var stripped = rawLine[...]
            if stripped.first == "\u{FEFF}" {
                stripped = stripped.dropFirst()
            }
            let line = trimASCIIWhitespace(stripped)
            guard !line.isEmpty else { return }

            if line.hasPrefix("#EXTM3U") {
                if let rawEPGAttr = scanQuotedAttribute(names: ["url-tvg", "x-tvg-url"], in: line) {
                    for rawPart in rawEPGAttr.split(separator: ",") {
                        let cleanPart = String(trimASCIIWhitespace(rawPart))
                        guard !cleanPart.isEmpty else { continue }
                        let resolvedEPG = DynamicAPIMapper.resolveAssetURL(cleanPart, baseURL: nil, fallbackOrigin: origin) ?? cleanPart
                        if seenEPGURLs.insert(resolvedEPG).inserted {
                            epgURLs.append(resolvedEPG)
                        }
                    }
                }
                return
            }

            if line.hasPrefix("#EXTINF") {
                pendingLogo = nil
                pendingGroup = nil
                pendingTvgID = nil
                pendingChNo = nil
                pendingHeaders = [:]

                let afterTag = line.dropFirst("#EXTINF".count)
                let afterColon = afterTag.first == ":" ? afterTag.dropFirst() : afterTag
                if let durToken = afterColon.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" || $0 == "," }).first,
                   let durVal = Double(durToken), durVal > 30 {
                    isLiveHint = false
                } else {
                    isLiveHint = true
                }

                let parsed = parseEXTINFLine(line)
                pendingLogo = parsed.logo
                pendingGroup = parsed.group
                pendingTvgID = parsed.tvgID
                pendingChNo = parsed.chNo
                if let t = parsed.title { pendingTitle = t }
                for (k, v) in parsed.headers {
                    pendingHeaders[k] = v
                }
                return
            }

            if line.hasPrefix("#EXTGRP:") {
                let grp = trimASCIIWhitespace(line.dropFirst("#EXTGRP:".count))
                if !grp.isEmpty { pendingGroup = String(grp) }
                return
            }

            if line.hasPrefix("#EXTVLCOPT:") {
                let opt = trimASCIIWhitespace(line.dropFirst("#EXTVLCOPT:".count))
                if let eq = opt.firstIndex(of: "=") {
                    let k = trimASCIIWhitespace(opt[..<eq])
                    let v = unquoteHeaderValue(String(trimASCIIWhitespace(opt[opt.index(after: eq)...])))
                    if !k.isEmpty, !v.isEmpty,
                       let allowedKey = normalizeHTTPHeaderKeyIfAllowed(String(k)) {
                        pendingHeaders[allowedKey] = v
                    }
                }
                return
            }

            if line.hasPrefix("#EXTHTTP:") {
                let jsonStr = trimASCIIWhitespace(line.dropFirst("#EXTHTTP:".count))
                if let d = String(jsonStr).data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    for (k, v) in obj {
                        pendingHeaders[normalizeHeaderKey(k)] = "\(v)"
                    }
                }
                return
            }

            if line.hasPrefix("#KODIPROP:") {
                let prop = trimASCIIWhitespace(line.dropFirst("#KODIPROP:".count))
                if let eq = prop.firstIndex(of: "=") {
                    let key = trimASCIIWhitespace(prop[..<eq]).lowercased()
                    let val = unquoteHeaderValue(String(trimASCIIWhitespace(prop[prop.index(after: eq)...])))
                    if (key == "inputstream.adaptive.stream_headers" || key == "inputstream.adaptive.manifest_headers"),
                       !val.isEmpty {
                        for pair in val.split(separator: "&") {
                            let kv = pair.split(separator: "=", maxSplits: 1)
                            guard kv.count == 2 else { continue }
                            let rawK = String(kv[0]).trimmingCharacters(in: .whitespacesAndNewlines)
                            let rawV = unquoteHeaderValue(String(kv[1]).removingPercentEncoding ?? String(kv[1]))
                            if let allowedKey = normalizeHTTPHeaderKeyIfAllowed(rawK), !rawV.isEmpty {
                                pendingHeaders[allowedKey] = rawV
                            }
                        }
                    }
                }
                return
            }

            if line.hasPrefix("#") { return }

            let (rawStream, pipeHdrs) = splitPipeHeaders(from: String(line))
            let resolvedURL: String? = {
                let lower = rawStream.lowercased()
                if nonHTTPStreamPrefixes.contains(where: { lower.hasPrefix($0) }) {
                    return rawStream
                }
                return DynamicAPIMapper.resolveAssetURL(rawStream, baseURL: nil, fallbackOrigin: origin)
            }()

            guard let resolved = resolvedURL, !resolved.isEmpty else { return }

            let parsedURL = URL(string: resolved)
            let hasPerChannelHeaders = !pendingHeaders.isEmpty || !pipeHdrs.isEmpty
            let mergedHdrs: [String: String]
            if hasPerChannelHeaders {
                var combined = defaultHeaders
                for (k, v) in pendingHeaders { combined[k] = v }
                for (k, v) in pipeHdrs { combined[k] = v }
                mergedHdrs = combined
                perStreamHeaders[resolved] = mergedHdrs
                registerStreamHeaders(mergedHdrs, forStreamURL: resolved)
            } else if !defaultHeaders.isEmpty {
                mergedHdrs = defaultHeaders
                perStreamHeaders[resolved] = defaultHeaders
                if let u = parsedURL,
                   let scheme = u.scheme?.lowercased(),
                   (scheme == "http" || scheme == "https"),
                   let host = u.host?.lowercased(), !host.isEmpty {
                    let portSuffix = u.port.map { ":\($0)" } ?? ""
                    defaultHeaderOrigins.insert("\(scheme)://\(host)\(portSuffix)")
                }
            } else {
                mergedHdrs = [:]
            }

            let title = (pendingTitle?.isEmpty == false)
                ? pendingTitle!
                : (parsedURL?.lastPathComponent ?? "Kênh \(items.count + 1)")
            let group = pendingGroup?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveGroup = (group?.isEmpty == false) ? group! : "IPTV"
            let pathExt = parsedURL?.pathExtension.lowercased() ?? ""
            let looksVOD = !isLiveHint || ["mp4", "mkv", "avi", "mov", "webm"].contains(pathExt)
            let looksAudio = ["mp3", "aac", "flac", "ogg", "m4a", "opus"].contains(pathExt) || effectiveGroup.lowercased().contains("radio")
            let kind: MediaKind = looksAudio ? .music : .cinema

            // Merge duplicate backup links of the exact same live channel (same group + title, distinct URL)
            // into `mirrors` so instant multi-link failover works without cluttering the channel guide!
            let dedupeKey = "\(effectiveGroup.lowercased())|\(title.lowercased())"
            if !looksVOD, let existingIdx = channelIndexByKey[dedupeKey] {
                if items[existingIdx].streamURL != resolved && !items[existingIdx].mirrors.contains(resolved) {
                    items[existingIdx].mirrors.append(resolved)
                }
                if items[existingIdx].coverURL == nil,
                   let logo = DynamicAPIMapper.resolveAssetURL(pendingLogo, baseURL: nil, fallbackOrigin: origin) {
                    items[existingIdx].coverURL = logo
                }
                pendingTitle = nil
                pendingLogo = nil
                pendingGroup = nil
                pendingTvgID = nil
                pendingChNo = nil
                pendingHeaders = [:]
                isLiveHint = true
                return
            }

            let itemGenres: [String]
            if effectiveGroup.contains("|") || effectiveGroup.contains("/") || effectiveGroup.contains(";") || effectiveGroup.contains("•") || effectiveGroup.contains("·") {
                var parsedGenres: [String] = []
                var seenGenreKeys = Set<String>()
                for tok in MovieGenreNormalizer.splitTokens(effectiveGroup) {
                    if let clean = MovieGenreNormalizer.normalize(tok, kind: kind) {
                        let key = GenreSlugHelper.canonicalKey(clean)
                        if !key.isEmpty, seenGenreKeys.insert(key).inserted {
                            parsedGenres.append(clean)
                        }
                    }
                }
                itemGenres = parsedGenres.isEmpty ? [effectiveGroup] : parsedGenres
            } else {
                itemGenres = [effectiveGroup]
            }

            let hash = String(StableHash.sha256Hex(of: resolved).prefix(10))
            var tags = ["IPTV", effectiveGroup]
            if let tvg = pendingTvgID, !tvg.isEmpty {
                tags.append("epg:\(tvg)")
            }
            if let chNo = pendingChNo, !chNo.isEmpty {
                tags.append("ch:\(chNo)")
            }

            if !looksVOD {
                channelIndexByKey[dedupeKey] = items.count
            }
            items.append(CatalogItem(
                id: "\(upstreamID)-m3u-\(hash)-\(items.count)",
                title: title,
                subtitle: effectiveGroup,
                kind: kind,
                symbol: kind == .music ? "radio.fill" : "tv.fill",
                streamURL: resolved,
                coverURL: DynamicAPIMapper.resolveAssetURL(pendingLogo, baseURL: nil, fallbackOrigin: origin),
                genres: itemGenres,
                badge: looksVOD ? "VOD" : "LIVE",
                tags: tags,
                httpHeaders: mergedHdrs.isEmpty ? nil : mergedHdrs
            ))

            pendingTitle = nil
            pendingLogo = nil
            pendingGroup = nil
            pendingTvgID = nil
            pendingChNo = nil
            pendingHeaders = [:]
            isLiveHint = true
            if items.count >= maxItems {
                stopParsing = true
                stop = true
            }
        }

        if !defaultHeaders.isEmpty {
            if let origin,
               let scheme = origin.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               let host = origin.host?.lowercased(), !host.isEmpty {
                let portSuffix = origin.port.map { ":\($0)" } ?? ""
                defaultHeaderOrigins.insert("\(scheme)://\(host)\(portSuffix)")
            }
            for originPrefix in defaultHeaderOrigins {
                CloudHTTPAuthRegistry.shared.register(urlPrefix: originPrefix, headers: defaultHeaders)
            }
        }

        return IPTVParsedPlaylist(
            items: items,
            epgURL: epgURLs.first,
            epgURLs: epgURLs,
            perStreamHeaders: perStreamHeaders
        )
    }

    @inline(__always)
    private static func trimASCIIWhitespace(_ s: Substring) -> Substring {
        var start = s.startIndex
        var end = s.endIndex
        while start < end && (s[start] == " " || s[start] == "\t" || s[start] == "\r") {
            start = s.index(after: start)
        }
        while end > start {
            let prev = s.index(before: end)
            if s[prev] == " " || s[prev] == "\t" || s[prev] == "\r" {
                end = prev
            } else {
                break
            }
        }
        return s[start..<end]
    }

    private static func scanQuotedAttribute(names: [String], in line: Substring) -> Substring? {
        var idx = line.startIndex
        while idx < line.endIndex {
            let ch = line[idx]
            if ch == "=" {
                var kStart = idx
                while kStart > line.startIndex {
                    let prev = line.index(before: kStart)
                    let pc = line[prev]
                    if pc == " " || pc == "\t" || pc == "," || pc == ":" { break }
                    kStart = prev
                }
                let rawKey = line[kStart..<idx].lowercased()
                let next = line.index(after: idx)
                if next < line.endIndex, line[next] == "\"" || line[next] == "'" {
                    let q = line[next]
                    let vStart = line.index(after: next)
                    if let vEnd = line[vStart...].firstIndex(of: q) {
                        if names.contains(rawKey) {
                            return line[vStart..<vEnd]
                        }
                        idx = line.index(after: vEnd)
                        continue
                    }
                }
            }
            idx = line.index(after: idx)
        }
        return nil
    }

    private struct ParsedEXTINFAttributes {
        var title: String? = nil
        var logo: String? = nil
        var group: String? = nil
        var tvgID: String? = nil
        var chNo: String? = nil
        var headers: [String: String] = [:]
    }

    private static func parseEXTINFLine(_ line: Substring) -> ParsedEXTINFAttributes {
        var result = ParsedEXTINFAttributes()
        var idx = line.startIndex
        var inQuote: Character? = nil
        var lastUnquotedComma: Substring.Index? = nil

        while idx < line.endIndex {
            let ch = line[idx]
            if let q = inQuote {
                if ch == q { inQuote = nil }
                idx = line.index(after: idx)
                continue
            }
            if ch == "\"" || ch == "'" {
                inQuote = ch
                idx = line.index(after: idx)
                continue
            }
            if ch == "," {
                lastUnquotedComma = idx
                idx = line.index(after: idx)
                continue
            }
            if ch == "=" {
                var kStart = idx
                while kStart > line.startIndex {
                    let prev = line.index(before: kStart)
                    let pc = line[prev]
                    if pc == " " || pc == "\t" || pc == "," || pc == ":" { break }
                    kStart = prev
                }
                let rawKey = line[kStart..<idx].lowercased()
                let next = line.index(after: idx)
                if next < line.endIndex, line[next] == "\"" || line[next] == "'" {
                    let q = line[next]
                    let vStart = line.index(after: next)
                    if let vEnd = line[vStart...].firstIndex(of: q) {
                        let val = trimASCIIWhitespace(line[vStart..<vEnd])
                        if !val.isEmpty {
                            let sVal = String(val)
                            switch rawKey {
                            case "tvg-logo", "logo": result.logo = sVal
                            case "group-title", "group": result.group = sVal
                            case "tvg-id": result.tvgID = sVal
                            case "tvg-name": if result.title == nil { result.title = sVal }
                            case "tvg-chno", "channel-id": result.chNo = sVal
                            case "http-user-agent", "user-agent": result.headers["User-Agent"] = sVal
                            case "http-referrer", "http-referer", "referer": result.headers["Referer"] = sVal
                            default: break
                            }
                        }
                        idx = line.index(after: vEnd)
                        continue
                    }
                }
            }
            idx = line.index(after: idx)
        }

        if let comma = lastUnquotedComma {
            let tail = trimASCIIWhitespace(line[line.index(after: comma)...])
            if !tail.isEmpty { result.title = String(tail) }
        }
        return result
    }

    /// Parses 1 or multiple direct player links (one per line, optional `Title | URL`, optional Kodi pipe headers)
    /// into playable `CatalogItem`s for `.directMedia` sources!
    static func parseDirectPlayerLinks(
        _ rawText: String,
        upstreamID: String,
        defaultKind: MediaKind = .cinema,
        headers: [String: String] = [:]
    ) -> [CatalogItem] {
        let lines = rawText.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var items: [CatalogItem] = []
        for (idx, line) in lines.enumerated() {
            var explicitTitle: String? = nil
            var urlPart = line

            let lowerLine = line.lowercased()
            let startsWithScheme = lowerLine.hasPrefix("http://")
                || lowerLine.hasPrefix("https://")
                || nonHTTPStreamPrefixes.contains(where: { lowerLine.hasPrefix($0) })
            if !startsWithScheme,
               let sep = line.range(of: "|") {
                let left = String(line[..<sep.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(line[sep.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if right.contains("://") {
                    explicitTitle = left
                    urlPart = right
                }
            }

            let (cleanURL, pipeHdrs) = splitPipeHeaders(from: urlPart)
            guard cleanURL.contains("://"), let parsedURL = URL(string: cleanURL) else { continue }

            var merged = headers
            for (k, v) in pipeHdrs { merged[k] = v }
            if !merged.isEmpty {
                registerStreamHeaders(merged, forStreamURL: cleanURL)
            }

            let ext = parsedURL.pathExtension.lowercased()
            let inferredKind: MediaKind = {
                if ["mp3", "m4a", "flac", "wav", "aac", "ogg", "opus", "alac"].contains(ext) { return .music }
                if ["epub", "txt"].contains(ext) { return .novel }
                if ["cbz", "pdf"].contains(ext) { return .manga }
                return defaultKind
            }()

            let fallbackTitle = parsedURL.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
            let title = (explicitTitle?.isEmpty == false)
                ? explicitTitle!
                : (fallbackTitle.isEmpty ? "Luồng phát \(idx + 1)" : fallbackTitle)
            let lowerClean = cleanURL.lowercased()
            let isLive = ext == "m3u8" || ext == "ts" || nonHTTPStreamPrefixes.contains(where: { lowerClean.hasPrefix($0) })
            let hash = String(StableHash.sha256Hex(of: cleanURL).prefix(10))

            items.append(CatalogItem(
                id: "\(upstreamID)-direct-\(hash)-\(idx)",
                title: title,
                subtitle: parsedURL.host ?? "Link trực tiếp",
                kind: inferredKind,
                symbol: inferredKind == .music ? "music.note" : (isLive ? "dot.radiowaves.left.and.right" : "play.rectangle.fill"),
                streamURL: cleanURL,
                genres: [isLive ? "Trực tiếp" : inferredKind.accessibilityName],
                badge: ext.isEmpty ? (isLive ? "LIVE" : "STREAM") : ext.uppercased(),
                tags: ["DirectLink", isLive ? "IPTV" : inferredKind.accessibilityName],
                httpHeaders: merged.isEmpty ? nil : merged
            ))
        }
        return items
    }

    static func isDirectPlayerLinkURL(_ raw: String) -> Bool {
        let (clean, _) = splitPipeHeaders(from: raw)
        let lower = clean.lowercased()
        if nonHTTPStreamPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://"),
              let u = URL(string: clean) else { return false }
        let ext = u.pathExtension.lowercased()
        return ["m3u8", "mp4", "mkv", "mov", "ts", "webm", "flv", "avi", "mp3", "m4a", "flac", "wav", "aac", "ogg", "opus"].contains(ext)
    }

    static func makeDirectMediaManifest(
        name: String,
        rawLinksText: String,
        defaultKind: MediaKind = .cinema,
        headers: [String: String] = [:]
    ) -> SourceManifest? {
        let slug = String(StableHash.sha256Hex(of: rawLinksText).prefix(10))
        let upstreamID = "direct-\(slug)"
        let items = parseDirectPlayerLinks(rawLinksText, upstreamID: upstreamID, defaultKind: defaultKind, headers: headers)
        guard !items.isEmpty else { return nil }
        let finalName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (items.count == 1 ? items[0].title : "Link Trình Phát (\(items.count))")
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        var cfg: [String: JSONValue] = [
            "links": .string(rawLinksText),
            "defaultKind": .string(defaultKind.rawValue)
        ]
        if let first = items.first?.streamURL {
            cfg["url"] = .string(first)
        }
        if !headers.isEmpty {
            cfg["headers"] = .object(headers.mapValues { .string($0) })
        }

        return SourceManifest(
            id: SourceID(rawValue: "direct.\(slug)"),
            name: finalName,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "DIRECT STREAM · PLAYER",
                tagline: items.count == 1 ? (items[0].subtitle) : "\(items.count) luồng phát trực tiếp",
                iconSymbol: defaultKind == .music ? "waveform.circle.fill" : "play.tv.fill",
                accentHex: "#0EA5E9",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: defaultKind == .music ? "trackList" : "grid2"
            ),
            upstreams: [
                UpstreamDescriptor(id: upstreamID, kind: .directMedia, config: .object(cfg))
            ],
            mirrors: [],
            home: nil,
            catalog: items
        )
    }

    static func extractEPGChannelID(from item: CatalogItem) -> String? {
        for tag in item.tags where tag.hasPrefix("epg:") {
            let v = String(tag.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { return v }
        }
        return nil
    }
}

// MARK: - Xtream Codes API Engine (Live TV + VOD Movies + Series)

enum XtreamCodesEngine {
    static func upstreamID(forServerURL serverURL: String, username: String) -> String {
        let cleanServer = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = String(StableHash.sha256Hex(of: "\(cleanServer)|\(cleanUser)").prefix(10))
        return "xtream-\(slug)"
    }

    private static func percentEncodePathComponent(_ raw: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?&=#+%")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    private static func buildEPGURL(server: String, user: String, pass: String) -> String {
        var comps = URLComponents(string: "\(server)/xmltv.php")
        comps?.queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass)
        ]
        return comps?.url?.absoluteString ?? "\(server)/xmltv.php?username=\(percentEncodePathComponent(user))&password=\(percentEncodePathComponent(pass))"
    }

    static func makeManifest(
        name: String,
        serverURL: String,
        username: String,
        password: String,
        includeVOD: Bool = true,
        includeSeries: Bool = true,
        preloadedCatalog: [CatalogItem] = []
    ) -> SourceManifest {
        let cleanServer = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPass = password.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = String(StableHash.sha256Hex(of: "\(cleanServer)|\(cleanUser)").prefix(10))
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: cleanServer)?.host ?? "Xtream IPTV")
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        let epgURL = buildEPGURL(server: cleanServer, user: cleanUser, pass: cleanPass)
        let cfg: [String: JSONValue] = [
            "serverURL": .string(cleanServer),
            "url": .string(cleanServer),
            "username": .string(cleanUser),
            "password": .string(cleanPass),
            "includeVOD": .bool(includeVOD),
            "includeSeries": .bool(includeSeries),
            "epgURL": .string(epgURL)
        ]

        return SourceManifest(
            id: SourceID(rawValue: "xtream.\(slug)"),
            name: displayName,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "XTREAM CODES · IPTV",
                tagline: preloadedCatalog.isEmpty
                    ? (URL(string: cleanServer)?.host ?? "Live TV · VOD · Series")
                    : "\(preloadedCatalog.count) kênh & phim Xtream",
                iconSymbol: "tv.and.mediabox",
                accentHex: "#10B981",
                fontStyle: "cleanSans",
                cardStyle: "glass",
                defaultLayout: "grid2"
            ),
            upstreams: [
                UpstreamDescriptor(id: "xtream-\(slug)", kind: .xtreamCodes, config: .object(cfg))
            ],
            mirrors: [],
            home: nil,
            catalog: preloadedCatalog
        )
    }

    private actor CatalogCache {
        static let shared = CatalogCache()
        private let ttl: TimeInterval = 5 * 60
        private var entries: [String: (items: [CatalogItem], fetchedAt: Date)] = [:]

        func get(_ key: String) -> [CatalogItem]? {
            guard let entry = entries[key] else { return nil }
            if Date().timeIntervalSince(entry.fetchedAt) < ttl {
                return entry.items
            }
            entries.removeValue(forKey: key)
            return nil
        }

        func set(_ items: [CatalogItem], forKey key: String) {
            guard !items.isEmpty else { return }
            let now = Date()
            if entries.count >= 12 {
                entries = entries.filter { now.timeIntervalSince($0.value.fetchedAt) < ttl }
                if entries.count >= 12,
                   let oldestKey = entries.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key {
                    entries.removeValue(forKey: oldestKey)
                }
            }
            entries[key] = (items, now)
        }
    }

    static func fetchCatalog(upstreamID: String, config: JSONValue, sourceIDKey: String = "") async -> (items: [CatalogItem], error: String?) {
        guard let rawServer = config["serverURL"]?.string ?? config["url"]?.string, !rawServer.isEmpty else {
            return ([], "Thiếu địa chỉ máy chủ Xtream Codes.")
        }
        let server = rawServer.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // Read credentials from config OR secure Keychain store (supports multi-upstream Personal Sources via `sourceID::upstreamID`!)
        let scopedKey = (!sourceIDKey.isEmpty && !upstreamID.isEmpty) ? "\(sourceIDKey)::\(upstreamID)" : ""
        let creds = (!scopedKey.isEmpty ? CloudHTTPAuthRegistry.loadCredentials(forKey: scopedKey) : nil)
            ?? (!sourceIDKey.isEmpty ? CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDKey) : nil)
        let user = (config["username"]?.string?.isEmpty == false ? config["username"]?.string : creds?.username) ?? ""
        let pass = (config["password"]?.string?.isEmpty == false ? config["password"]?.string : creds?.password) ?? ""
        guard !user.isEmpty else {
            return ([], "Thiếu tài khoản (username) Xtream Codes.")
        }

        var xtreamHeaders: [String: String] = [:]
        if let cfgHdrs = config["headers"]?.object {
            for (k, v) in cfgHdrs {
                if let s = v.string, !s.isEmpty { xtreamHeaders[k] = s }
            }
        }
        if let customHdrs = creds?.customHeaders {
            for (k, v) in customHdrs where !v.isEmpty {
                xtreamHeaders[k] = v
            }
        }
        if !xtreamHeaders.isEmpty, let serverURL = URL(string: server), let host = serverURL.host {
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: xtreamHeaders,
                allowHTTP: serverURL.scheme?.lowercased() == "http",
                sourceID: sourceIDKey.isEmpty ? nil : sourceIDKey
            )
            CloudHTTPAuthRegistry.shared.register(
                urlPrefix: server,
                headers: xtreamHeaders,
                sourceID: sourceIDKey.isEmpty ? nil : sourceIDKey
            )
        }

        let encUser = percentEncodePathComponent(user)
        let encPass = percentEncodePathComponent(pass)
        let includeVOD = config["includeVOD"]?.bool ?? true
        let includeSeries = config["includeSeries"]?.bool ?? true

        let passSig = String(StableHash.sha256Hex(of: pass).prefix(8))
        let cacheKey = "\(upstreamID)|\(server)|\(user)|\(passSig)|\(includeVOD)|\(includeSeries)|\(sourceIDKey)"
        if let cachedItems = await CatalogCache.shared.get(cacheKey), !cachedItems.isEmpty {
            let epgURL = buildEPGURL(server: server, user: user, pass: pass)
            Task.detached(priority: .utility) {
                await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgURL)
            }
            return (cachedItems, nil)
        }

        // Fetch Live + VOD + Series categories & streams concurrently as Sendable Data? for Swift 6 safety!
        async let liveCatsData = fetchRawData(server: server, user: user, pass: pass, action: "get_live_categories")
        async let liveStreamsData = fetchRawData(server: server, user: user, pass: pass, action: "get_live_streams")
        async let vodCatsData: Data? = includeVOD ? fetchRawData(server: server, user: user, pass: pass, action: "get_vod_categories") : nil
        async let vodStreamsData: Data? = includeVOD ? fetchRawData(server: server, user: user, pass: pass, action: "get_vod_streams") : nil
        async let seriesStreamsData: Data? = includeSeries ? fetchRawData(server: server, user: user, pass: pass, action: "get_series") : nil

        let (lcD, lsD, vcD, vsD, ssD) = await (liveCatsData, liveStreamsData, vodCatsData, vodStreamsData, seriesStreamsData)
        let liveCats = decodeJSONArray(lcD)
        let liveStreams = decodeJSONArray(lsD)
        let vodCats = decodeJSONArray(vcD)
        let vodStreams = decodeJSONArray(vsD)
        let seriesStreams = decodeJSONArray(ssD)

        var catNames: [String: String] = [:]
        for arr in [liveCats, vodCats].compactMap({ $0 }) {
            for c in arr {
                if let cid = stringified(c["category_id"]), let cname = stringVal(c["category_name"]) {
                    catNames[cid] = cname
                }
            }
        }

        let estimated = (liveStreams?.count ?? 0) + (vodStreams?.count ?? 0) + (seriesStreams?.count ?? 0)
        var items: [CatalogItem] = []
        items.reserveCapacity(min(25_000, max(64, estimated)))

        // 1) Live TV Channels
        if let arr = liveStreams {
            for (idx, row) in arr.prefix(20_000).enumerated() {
                guard let sid = stringified(row["stream_id"]),
                      let title = stringVal(row["name"])?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
                let catName = stringified(row["category_id"]).flatMap { catNames[$0] } ?? "Live TV"
                let hlsURL = "\(server)/live/\(encUser)/\(encPass)/\(sid).m3u8"
                let tsURL = "\(server)/live/\(encUser)/\(encPass)/\(sid).ts"
                var tags = ["IPTV", "Xtream", catName]
                if let epg = stringVal(row["epg_channel_id"]), !epg.isEmpty { tags.append("epg:\(epg)") }
                items.append(CatalogItem(
                    id: "\(upstreamID)-live-\(sid)-\(idx)",
                    title: title,
                    subtitle: catName,
                    kind: .cinema,
                    symbol: "tv.fill",
                    streamURL: hlsURL,
                    coverURL: stringVal(row["stream_icon"]),
                    genres: [catName],
                    badge: "LIVE",
                    tags: tags,
                    mirrors: [tsURL]
                ))
            }
        }

        // 2) VOD Movies
        if let arr = vodStreams {
            for (idx, row) in arr.prefix(3_000).enumerated() {
                guard let sid = stringified(row["stream_id"]),
                      let title = stringVal(row["name"])?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
                let ext = stringVal(row["container_extension"]) ?? "mp4"
                let catName = stringified(row["category_id"]).flatMap { catNames[$0] } ?? "VOD Phim"
                let vodURL = "\(server)/movie/\(encUser)/\(encPass)/\(sid).\(ext)"
                items.append(CatalogItem(
                    id: "\(upstreamID)-vod-\(sid)-\(idx)",
                    title: title,
                    subtitle: catName,
                    kind: .cinema,
                    symbol: "film",
                    streamURL: vodURL,
                    coverURL: stringVal(row["stream_icon"]),
                    genres: [catName],
                    rating: doubleVal(row["rating_5based"]),
                    badge: ext.uppercased(),
                    tags: ["IPTV", "VOD", catName]
                ))
            }
        }

        // 3) Series
        if let arr = seriesStreams {
            for (idx, row) in arr.prefix(2_000).enumerated() {
                guard let sid = stringified(row["series_id"]),
                      let title = stringVal(row["name"])?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
                items.append(CatalogItem(
                    id: "\(upstreamID)-ser-\(sid)-\(idx)",
                    title: title,
                    subtitle: stringVal(row["genre"]) ?? "Phim bộ Xtream",
                    kind: .cinema,
                    symbol: "film.stack",
                    streamURL: nil,
                    coverURL: stringVal(row["cover"]),
                    synopsis: stringVal(row["plot"]),
                    genres: (stringVal(row["genre"]) ?? "Series").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) },
                    badge: "SERIES",
                    tags: ["IPTV", "Series"],
                    seriesID: "\(upstreamID)-series-\(sid)",
                    seriesTitle: title,
                    detailURL: "xtream://series|\(server)|\(encUser)|\(encPass)|\(sid)"
                ))
            }
        }

        // Kick off background EPG warm-load via Xtream xmltv.php
        let epgURL = buildEPGURL(server: server, user: user, pass: pass)
        Task.detached(priority: .utility) {
            await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgURL)
        }

        if items.isEmpty {
            return ([], "Không lấy được kênh từ Xtream Codes (kiểm tra Server / Username / Password).")
        }
        await CatalogCache.shared.set(items, forKey: cacheKey)
        return (items, nil)
    }

    private static func stringVal(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        return nil
    }

    private static func stringified(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return nil
    }

    private static func doubleVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    private static func fetchRawData(server: String, user: String, pass: String, action: String) async -> Data? {
        var comps = URLComponents(string: "\(server)/player_api.php")
        comps?.queryItems = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass),
            URLQueryItem(name: "action", value: action)
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 22
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        MeineFastCDN.applyFastTransport(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return data
    }

    private static func decodeJSONArray(_ data: Data?) -> [[String: Any]]? {
        guard let data else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: []) as? [[String: Any]]
    }

    static func fetchSeriesDetail(work: CatalogWork, detailSchemeURL: String) async -> CatalogWork? {
        // Format: xtream://series|<server>|<user>|<pass>|<series_id>
        let stripped = String(detailSchemeURL.dropFirst("xtream://".count))
        let parts = stripped.split(separator: "|", maxSplits: 4).map(String.init)
        guard parts.count == 5, parts[0] == "series" else { return nil }
        let server = parts[1]
        let user = parts[2].removingPercentEncoding ?? parts[2]
        let pass = parts[3].removingPercentEncoding ?? parts[3]
        let encUser = percentEncodePathComponent(user)
        let encPass = percentEncodePathComponent(pass)
        let seriesID = parts[4]
        guard let root = await fetchJSON(server: server, user: user, pass: pass, action: "get_series_info", extra: ["series_id": seriesID]) else {
            return nil
        }

        var updated = work
        if let info = root["info"] {
            if let plot = info["plot"]?.string, !plot.isEmpty { updated.synopsis = plot }
            if let dir = info["director"]?.string, !dir.isEmpty { updated.director = dir }
            if let cast = info["cast"]?.string, !cast.isEmpty {
                updated.cast = cast.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }

        var episodes: [CatalogItem] = []
        if let epsObj = root["episodes"]?.object {
            let sortedSeasons = epsObj.keys.sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
            for seasonKey in sortedSeasons {
                let sNum = Int(seasonKey) ?? 1
                guard let epArr = epsObj[seasonKey]?.array else { continue }
                for (idx, row) in epArr.enumerated() {
                    guard let eid = row["id"]?.stringified else { continue }
                    let ext = row["container_extension"]?.string ?? "mp4"
                    let epTitle = row["title"]?.string ?? "Tập \(idx + 1)"
                    let epNum = row["episode_num"]?.int ?? (idx + 1)
                    let url = "\(server)/series/\(encUser)/\(encPass)/\(eid).\(ext)"
                    episodes.append(CatalogItem(
                        id: "\(work.id)-s\(sNum)-e\(epNum)-\(eid)",
                        title: epTitle,
                        subtitle: "Mùa \(sNum) · Tập \(epNum)",
                        kind: .cinema,
                        symbol: "film",
                        streamURL: url,
                        coverURL: row["info"]?["movie_image"]?.string ?? updated.coverURL,
                        synopsis: row["info"]?["plot"]?.string ?? updated.synopsis,
                        badge: ext.uppercased(),
                        seriesID: work.id,
                        seriesTitle: updated.title,
                        season: sNum,
                        episode: epNum
                    ))
                }
            }
        }
        if !episodes.isEmpty { updated.episodes = episodes }
        return updated
    }

    private static func fetchJSON(server: String, user: String, pass: String, action: String, extra: [String: String] = [:]) async -> JSONValue? {
        guard var comps = URLComponents(string: "\(server)/player_api.php") else { return nil }
        var q = [
            URLQueryItem(name: "username", value: user),
            URLQueryItem(name: "password", value: pass),
            URLQueryItem(name: "action", value: action)
        ]
        for (k, v) in extra { q.append(URLQueryItem(name: k, value: v)) }
        comps.queryItems = q
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        MeineFastCDN.applyFastTransport(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
            return nil
        }
        return JSONValue.decodeFast(from: data)
    }
}

// MARK: - Lightweight Background XMLTV EPG Store (Gzip .xml.gz + Zero-Alloc Date Parser + 2h Disk Cache)

actor IPTVEPGStore {
    static let shared = IPTVEPGStore()

    private struct DiskEPGCache: Codable, Sendable {
        var savedAt: Date
        var programsByChannel: [String: [IPTVEPGProgram]]
    }

    private var programsByChannel: [String: [IPTVEPGProgram]] = [:]
    private var loadedAtByURL: [String: Date] = [:]
    private var failedAtByURL: [String: Date] = [:]
    private var inFlight: [String: Task<Void, Never>] = [:]
    private static let negativeFailureTTL: TimeInterval = 10 * 60

    nonisolated private static func diskCacheURL(for urlString: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let hash = String(StableHash.sha256Hex(of: urlString).prefix(16))
        return caches.appendingPathComponent("meine-epg-\(hash).json")
    }

    func loadIfNeeded(epgURLString: String) async {
        let rawEntries = epgURLString
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        let uniqueEntries = rawEntries.filter { seen.insert($0).inserted }
        guard !uniqueEntries.isEmpty else { return }
        if uniqueEntries.count == 1 {
            await loadSingleIfNeeded(uniqueEntries[0])
            return
        }
        let maxConcurrent = 3
        await withTaskGroup(of: Void.self) { group in
            var nextIdx = 0
            let initialCount = min(maxConcurrent, uniqueEntries.count)
            while nextIdx < initialCount {
                let entry = uniqueEntries[nextIdx]
                nextIdx += 1
                group.addTask {
                    await self.loadSingleIfNeeded(entry)
                }
            }
            while await group.next() != nil {
                if nextIdx < uniqueEntries.count {
                    let entry = uniqueEntries[nextIdx]
                    nextIdx += 1
                    group.addTask {
                        await self.loadSingleIfNeeded(entry)
                    }
                }
            }
        }
    }

    private func loadSingleIfNeeded(_ clean: String) async {
        guard let url = URL(string: clean) else { return }
        if let last = loadedAtByURL[clean], Date().timeIntervalSince(last) < 2 * 3600 {
            return
        }
        if let failedAt = failedAtByURL[clean] {
            if Date().timeIntervalSince(failedAt) < Self.negativeFailureTTL {
                return
            }
            failedAtByURL.removeValue(forKey: clean)
        }
        if let existing = inFlight[clean] {
            await existing.value
            return
        }
        let cacheFile = Self.diskCacheURL(for: clean)
        // Offload ALL disk read/decode, network, 48 MB gunzip, XMLTV parse, and disk write off the actor executor
        // so `nowAndNext` / `nowAndNextBatch` lookups never stall during EPG refreshes!
        let task = Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            // 1) Check 2-hour warm disk cache off-actor so cold restarts display EPG instantly with 0 network RTT!
            if let cacheFile,
               let cachedData = try? Data(contentsOf: cacheFile),
               let cached = try? JSONDecoder().decode(DiskEPGCache.self, from: cachedData),
               Date().timeIntervalSince(cached.savedAt) < 2 * 3600,
               !cached.programsByChannel.isEmpty {
                await self.merge(cached.programsByChannel, forURL: clean)
                return
            }

            var fetchedData: Data? = nil
            var shouldTryWebViewFallback = false
            var req = URLRequest(url: url)
            req.timeoutInterval = 22
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            MeineFastCDN.applyFastTransport(to: &req)

            do {
                let (d, resp) = try await MeineNetwork.apiSession.data(for: req)
                if let http = resp as? HTTPURLResponse {
                    let status = http.statusCode
                    if (200..<300).contains(status), d.count <= 28 * 1024 * 1024 {
                        let prefix = String(decoding: d.prefix(2048), as: UTF8.self)
                        if HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: prefix, title: "") {
                            shouldTryWebViewFallback = true
                        } else {
                            fetchedData = d
                        }
                    } else if status == 403 || status == 503 || http.value(forHTTPHeaderField: "cf-mitigated") != nil {
                        shouldTryWebViewFallback = true
                    }
                }
            } catch {
                // Never escalate generic timeouts / DNS errors / dead hosts to HeadlessWebViewFetcher!
                shouldTryWebViewFallback = false
            }

            // Strictly gate WebView fallback to HTTP 403/503/Cloudflare challenges (NEVER 404s or timeouts!)
            if fetchedData == nil && shouldTryWebViewFallback && !Task.isCancelled {
                if let cfData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(url: url, origin: url, timeout: 14.0),
                   cfData.count <= 28 * 1024 * 1024 {
                    fetchedData = cfData
                } else if case .html(let rendered, _) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: nil, timeout: 12.0),
                          let d = rendered.data(using: .utf8),
                          d.count <= 28 * 1024 * 1024 {
                    fetchedData = d
                }
            }

            guard !Task.isCancelled else { return }
            guard let rawData = fetchedData, rawData.count <= 28 * 1024 * 1024 else {
                await self.recordFailure(forURL: clean)
                return
            }

            let decompressed = IPTVExtendedParser.gunzipIfNeeded(rawData, maxOutputBytes: 48 * 1024 * 1024)
            let rawText = String(data: decompressed, encoding: .utf8) ?? String(data: decompressed, encoding: .isoLatin1) ?? ""
            guard rawText.range(of: "<programme", options: .caseInsensitive) != nil else {
                await self.recordFailure(forURL: clean)
                return
            }
            let parsed = Self.parseXMLTVWindow(rawText)
            guard !parsed.isEmpty else {
                await self.recordFailure(forURL: clean)
                return
            }
            await self.merge(parsed, forURL: clean)
            if let cacheFile,
               let encoded = try? JSONEncoder().encode(DiskEPGCache(savedAt: Date(), programsByChannel: parsed)) {
                try? encoded.write(to: cacheFile, options: .atomic)
            }
        }
        inFlight[clean] = task
        await task.value
        inFlight.removeValue(forKey: clean)
    }

    private func recordFailure(forURL url: String) {
        let now = Date()
        if failedAtByURL.count > 256 {
            failedAtByURL = failedAtByURL.filter { now.timeIntervalSince($0.value) < Self.negativeFailureTTL }
        }
        failedAtByURL[url] = now
    }

    private func merge(_ map: [String: [IPTVEPGProgram]], forURL url: String) {
        for (ch, list) in map {
            programsByChannel[ch] = list
        }
        loadedAtByURL[url] = Date()
        failedAtByURL.removeValue(forKey: url)
    }

    func nowAndNext(tvgID: String?, channelName: String, at now: Date = Date()) -> (current: IPTVEPGProgram?, next: IPTVEPGProgram?) {
        let keys = [tvgID?.lowercased(), channelName.lowercased()].compactMap { $0 }.filter { !$0.isEmpty }
        for key in keys {
            guard let list = programsByChannel[key], !list.isEmpty else { continue }
            let current = list.first { $0.start <= now && $0.stop > now }
            let next = list.first { $0.start >= (current?.stop ?? now) }
            if current != nil || next != nil {
                return (current, next)
            }
        }
        return (nil, nil)
    }

    /// Single-hop batch EPG lookup for up to hundreds of visible channels (eliminates N actor hops during search/scroll).
    func nowAndNextBatch(
        for requests: [(id: String, tvgID: String?, channelName: String)],
        at now: Date = Date()
    ) -> [String: (current: IPTVEPGProgram?, next: IPTVEPGProgram?)] {
        guard !programsByChannel.isEmpty else { return [:] }
        var out: [String: (current: IPTVEPGProgram?, next: IPTVEPGProgram?)] = [:]
        out.reserveCapacity(requests.count)
        for req in requests {
            let pair = nowAndNext(tvgID: req.tvgID, channelName: req.channelName, at: now)
            if pair.current != nil || pair.next != nil {
                out[req.id] = pair
            }
        }
        return out
    }

    /// Fast single-pass UTF-8 `<programme` scanner overlapping `[now - 1h, now + 6h]` with zero backtracking regexes.
    /// Validates `start`/`stop` timestamps directly on raw bytes and skips out-of-window programmes before ever scanning `<title>`/`<desc>`.
    nonisolated static func parseXMLTVWindow(_ xml: String, referenceDate now: Date = Date()) -> [String: [IPTVEPGProgram]] {
        guard !xml.isEmpty else { return [:] }
        let windowStart = now.addingTimeInterval(-3600)
        let windowEnd = now.addingTimeInterval(6 * 3600)

        var mutableXML = xml
        var result: [String: [IPTVEPGProgram]] = mutableXML.withUTF8 { buf in
            let count = buf.count
            guard count >= 20 else { return [:] }

            @inline(__always)
            func asciiLower(_ b: UInt8) -> UInt8 {
                (b >= 65 && b <= 90) ? (b &+ 32) : b
            }

            @inline(__always)
            func isWS(_ b: UInt8) -> Bool {
                b == 32 || b == 9 || b == 10 || b == 13
            }

            @inline(__always)
            func matchesLiteralCI(_ pos: Int, _ lit: StaticString) -> Bool {
                let litLen = lit.utf8CodeUnitCount
                guard pos + litLen <= count else { return false }
                let litPtr = lit.utf8Start
                for k in 0..<litLen {
                    if asciiLower(buf[pos + k]) != litPtr[k] { return false }
                }
                return true
            }

            @inline(__always)
            func matchesSliceCI(_ start: Int, _ end: Int, _ lit: StaticString) -> Bool {
                let litLen = lit.utf8CodeUnitCount
                guard end - start == litLen else { return false }
                let litPtr = lit.utf8Start
                for k in 0..<litLen {
                    if asciiLower(buf[start + k]) != litPtr[k] { return false }
                }
                return true
            }

            func findTagEnd(from start: Int, limit: Int) -> Int? {
                var i = start
                var quote: UInt8 = 0
                while i < limit {
                    let b = buf[i]
                    if quote != 0 {
                        if b == quote { quote = 0 }
                    } else if b == 34 || b == 39 { // '"' or '\''
                        quote = b
                    } else if b == 62 { // '>'
                        return i
                    }
                    i += 1
                }
                return nil
            }

            func findClosingTag(_ tag: StaticString, from start: Int, limit: Int) -> (tagStart: Int, afterTag: Int)? {
                let tagLen = tag.utf8CodeUnitCount
                var i = start
                while i + tagLen + 3 <= limit {
                    if buf[i] == 60 && buf[i + 1] == 47 && matchesLiteralCI(i + 2, tag) {
                        var j = i + 2 + tagLen
                        while j < limit && isWS(buf[j]) { j += 1 }
                        if j < limit && buf[j] == 62 {
                            return (i, j + 1)
                        }
                    }
                    i += 1
                }
                return nil
            }

            func extractElementText(_ tag: StaticString, in bodyStart: Int, _ bodyEnd: Int) -> String? {
                let tagLen = tag.utf8CodeUnitCount
                var j = bodyStart
                while j + tagLen + 2 < bodyEnd {
                    if buf[j] == 60 && matchesLiteralCI(j + 1, tag) {
                        let nextPos = j + 1 + tagLen
                        guard nextPos < bodyEnd else { break }
                        let nb = buf[nextPos]
                        if nb == 62 || nb == 47 || isWS(nb) {
                            guard let openEnd = findTagEnd(from: nextPos, limit: bodyEnd) else { return nil }
                            if openEnd > j && buf[openEnd - 1] == 47 {
                                j = openEnd + 1
                                continue
                            }
                            guard let close = findClosingTag(tag, from: openEnd + 1, limit: bodyEnd) else { return nil }
                            var innerStart = openEnd + 1
                            var innerEnd = close.tagStart
                            while innerStart < innerEnd && isWS(buf[innerStart]) { innerStart += 1 }
                            while innerEnd > innerStart && isWS(buf[innerEnd - 1]) { innerEnd -= 1 }
                            var isCDATA = false
                            if innerEnd - innerStart >= 12,
                               matchesLiteralCI(innerStart, "<![cdata["),
                               buf[innerEnd - 3] == 93 && buf[innerEnd - 2] == 93 && buf[innerEnd - 1] == 62 {
                                innerStart += 9
                                innerEnd -= 3
                                isCDATA = true
                            }
                            if innerEnd > innerStart {
                                let raw = String(decoding: buf[innerStart..<innerEnd], as: UTF8.self)
                                let decoded = isCDATA ? raw : HTMLParser.decodeEntities(raw)
                                let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    return trimmed
                                }
                            }
                            j = close.afterTag
                            continue
                        }
                    }
                    j += 1
                }
                return nil
            }

            var out: [String: [IPTVEPGProgram]] = [:]
            var cursor = 0

            while cursor + 12 < count {
                // Fast-forward to next '<'
                if buf[cursor] != 60 {
                    cursor += 1
                    continue
                }
                guard matchesLiteralCI(cursor + 1, "programme"),
                      cursor + 10 < count,
                      isWS(buf[cursor + 10]) else {
                    cursor += 1
                    continue
                }

                let attrStart = cursor + 11
                guard let openTagEnd = findTagEnd(from: attrStart, limit: count) else { break }
                if openTagEnd > attrStart && buf[openTagEnd - 1] == 47 {
                    cursor = openTagEnd + 1
                    continue
                }

                // Parse `start`, `stop`, and `channel` attributes directly from raw UTF-8 bytes
                var startSpan: (Int, Int)? = nil
                var stopSpan: (Int, Int)? = nil
                var channelSpan: (Int, Int)? = nil

                var a = attrStart
                while a < openTagEnd {
                    while a < openTagEnd && (isWS(buf[a]) || buf[a] == 47) { a += 1 }
                    guard a < openTagEnd else { break }
                    let kStart = a
                    while a < openTagEnd && !isWS(buf[a]) && buf[a] != 61 && buf[a] != 47 { a += 1 }
                    let kEnd = a
                    while a < openTagEnd && isWS(buf[a]) { a += 1 }
                    guard a < openTagEnd, buf[a] == 61 else { continue }
                    a += 1
                    while a < openTagEnd && isWS(buf[a]) { a += 1 }
                    guard a < openTagEnd else { break }
                    let q = buf[a]
                    if q == 34 || q == 39 {
                        a += 1
                        let vStart = a
                        while a < openTagEnd && buf[a] != q { a += 1 }
                        let vEnd = a
                        if a < openTagEnd { a += 1 }
                        if matchesSliceCI(kStart, kEnd, "start") {
                            startSpan = (vStart, vEnd)
                        } else if matchesSliceCI(kStart, kEnd, "stop") {
                            stopSpan = (vStart, vEnd)
                        } else if matchesSliceCI(kStart, kEnd, "channel") {
                            channelSpan = (vStart, vEnd)
                        }
                    } else {
                        while a < openTagEnd && !isWS(buf[a]) { a += 1 }
                    }
                }

                // Check `start` / `stop` timestamps FIRST and immediately skip out-of-window programmes!
                guard let chS = channelSpan, chS.1 > chS.0,
                      let sS = startSpan,
                      let eS = stopSpan,
                      let startDate = Self.parseXMLTVDateBytes(buf, start: sS.0, end: sS.1),
                      let stopDate = Self.parseXMLTVDateBytes(buf, start: eS.0, end: eS.1),
                      stopDate >= windowStart && startDate <= windowEnd else {
                    if let close = findClosingTag("programme", from: openTagEnd + 1, limit: count) {
                        cursor = close.afterTag
                    } else {
                        cursor = openTagEnd + 1
                    }
                    continue
                }

                guard let close = findClosingTag("programme", from: openTagEnd + 1, limit: count) else { break }
                let bodyStart = openTagEnd + 1
                let bodyEnd = close.tagStart
                cursor = close.afterTag

                guard let title = extractElementText("title", in: bodyStart, bodyEnd) else { continue }
                let desc = extractElementText("desc", in: bodyStart, bodyEnd)
                let rawChannel = String(decoding: buf[chS.0..<chS.1], as: UTF8.self)
                let decodedChannel = rawChannel.contains("&") ? HTMLParser.decodeEntities(rawChannel) : rawChannel
                let channel = decodedChannel.lowercased()
                guard !channel.isEmpty else { continue }

                out[channel, default: []].append(
                    IPTVEPGProgram(channelID: channel, title: title, description: desc, start: startDate, stop: stopDate)
                )
            }

            return out
        }

        for key in result.keys {
            result[key]?.sort { $0.start < $1.start }
        }
        return result
    }

    /// Zero-allocation ASCII parser for XMLTV timestamps (`YYYYMMDDHHMMSS [+0700|-0500|Z]`).
    /// Eliminates 100,000+ `DateFormatter` allocations per XMLTV guide parse (~100× faster!).
    nonisolated static func parseXMLTVDate(_ raw: String) -> Date? {
        var copy = raw
        return copy.withUTF8 { buf in
            parseXMLTVDateBytes(buf, start: 0, end: buf.count)
        }
    }

    nonisolated private static func parseXMLTVDateBytes(_ buf: UnsafeBufferPointer<UInt8>, start rawStart: Int, end rawEnd: Int) -> Date? {
        var i = rawStart
        var end = rawEnd
        while i < end && (buf[i] == 32 || buf[i] == 9 || buf[i] == 10 || buf[i] == 13) { i += 1 }
        while end > i && (buf[end - 1] == 32 || buf[end - 1] == 9 || buf[end - 1] == 10 || buf[end - 1] == 13) { end -= 1 }
        let len = end - i
        guard len >= 14 else { return nil }

        @inline(__always)
        func parseDigits(_ start: Int, _ count: Int) -> Int? {
            var val = 0
            for k in 0..<count {
                let b = buf[start + k]
                guard b >= 48 && b <= 57 else { return nil }
                val = val * 10 + Int(b - 48)
            }
            return val
        }

        guard let year = parseDigits(i, 4),
              let month = parseDigits(i + 4, 2), (1...12).contains(month),
              let day = parseDigits(i + 6, 2), (1...31).contains(day),
              let hour = parseDigits(i + 8, 2), (0...23).contains(hour),
              let minute = parseDigits(i + 10, 2), (0...59).contains(minute),
              let second = parseDigits(i + 12, 2), (0...60).contains(second) else {
            return nil
        }

        // Howard Hinnant's proleptic Gregorian days-from-civil algorithm (exact UTC epoch days, zero allocations!)
        let yAdj = month <= 2 ? year - 1 : year
        let era = (yAdj >= 0 ? yAdj : yAdj - 399) / 400
        let yoe = yAdj - era * 400
        let mAdj = month > 2 ? month - 3 : month + 9
        let doy = (153 * mAdj + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let daysSinceEpoch = Int64(era) * 146_097 + Int64(doe) - 719_468
        var epochSeconds = daysSinceEpoch * 86_400 + Int64(hour) * 3600 + Int64(minute) * 60 + Int64(second)

        var tzIdx = i + 14
        while tzIdx < end && (buf[tzIdx] == 32 || buf[tzIdx] == 9) { tzIdx += 1 }
        if tzIdx + 5 <= end && (buf[tzIdx] == 43 || buf[tzIdx] == 45) { // '+' or '-'
            let sign: Int64 = buf[tzIdx] == 43 ? 1 : -1
            if let tzH = parseDigits(tzIdx + 1, 2), let tzM = parseDigits(tzIdx + 3, 2) {
                epochSeconds -= sign * Int64(tzH * 3600 + tzM * 60)
            }
        }
        return Date(timeIntervalSince1970: TimeInterval(epochSeconds))
    }
}
