import Foundation

// MARK: - Smooth Native-Grade IPTV (Extended M3U8 + #EXTVLCOPT + Kodi Pipe + Xtream Codes + XMLTV EPG + Direct Player Links)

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
            headers[normalizeHeaderKey(rawK)] = rawV
        }
        return (base, headers)
    }

    private static func normalizeHeaderKey(_ raw: String) -> String {
        switch raw.lowercased() {
        case "user-agent", "http-user-agent", "ua": return "User-Agent"
        case "referer", "referrer", "http-referrer", "http-referer": return "Referer"
        case "origin", "http-origin": return "Origin"
        case "cookie", "http-cookie": return "Cookie"
        case "authorization", "auth": return "Authorization"
        default: return raw
        }
    }

    /// Parses full extended M3U / M3U8 playlists supporting `tvg-id`, `tvg-logo`, `tvg-chno`, `group-title`,
    /// `#EXTGRP:`, `#EXTVLCOPT:http-user-agent=...`, `#EXTVLCOPT:http-referrer=...`, `#EXTHTTP:{...}`,
    /// Kodi pipe headers, and `url-tvg` XMLTV EPG pointers using zero-regex single-pass scanning.
    static func parseExtendedM3U(
        _ text: String,
        upstreamID: String,
        origin: URL? = nil,
        defaultHeaders: [String: String] = [:],
        maxItems: Int = 25_000
    ) -> IPTVParsedPlaylist {
        var items: [CatalogItem] = []
        items.reserveCapacity(min(25_000, max(64, text.utf8.count / 110)))
        var epgURL: String? = nil
        var perStreamHeaders: [String: [String: String]] = [:]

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
            let line = trimASCIIWhitespace(rawLine[...])
            guard !line.isEmpty else { return }

            if line.hasPrefix("#EXTM3U") {
                if epgURL == nil {
                    let rawEPG = scanQuotedAttribute(names: ["url-tvg", "x-tvg-url"], in: line)
                        .flatMap { $0.split(separator: ",").first }
                        .map { trimASCIIWhitespace($0) }
                    if let rawEPG, !rawEPG.isEmpty {
                        let s = String(rawEPG)
                        epgURL = DynamicAPIMapper.resolveAssetURL(s, baseURL: nil, fallbackOrigin: origin) ?? s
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
                    let v = trimASCIIWhitespace(opt[opt.index(after: eq)...])
                    if !k.isEmpty, !v.isEmpty {
                        pendingHeaders[normalizeHeaderKey(String(k))] = String(v)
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
                return
            }

            if line.hasPrefix("#") { return }

            let (rawStream, pipeHdrs) = splitPipeHeaders(from: String(line))
            let resolvedURL: String? = {
                let lower = rawStream.lowercased()
                if lower.hasPrefix("rtmp://") || lower.hasPrefix("rtsp://") || lower.hasPrefix("mms://") {
                    return rawStream
                }
                return DynamicAPIMapper.resolveAssetURL(rawStream, baseURL: nil, fallbackOrigin: origin)
            }()

            guard let resolved = resolvedURL, !resolved.isEmpty else { return }

            var mergedHdrs = defaultHeaders
            for (k, v) in pendingHeaders { mergedHdrs[k] = v }
            for (k, v) in pipeHdrs { mergedHdrs[k] = v }
            if !mergedHdrs.isEmpty {
                perStreamHeaders[resolved] = mergedHdrs
                CloudHTTPAuthRegistry.shared.register(urlPrefix: resolved, headers: mergedHdrs)
            }

            let title = (pendingTitle?.isEmpty == false)
                ? pendingTitle!
                : (URL(string: resolved)?.lastPathComponent ?? "Kênh \(items.count + 1)")
            let group = pendingGroup?.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveGroup = (group?.isEmpty == false) ? group! : "IPTV"
            let lowerStream = resolved.lowercased()
            let looksVOD = !isLiveHint || lowerStream.hasSuffix(".mp4") || lowerStream.hasSuffix(".mkv") || lowerStream.hasSuffix(".avi")
            let looksAudio = lowerStream.hasSuffix(".mp3") || lowerStream.hasSuffix(".aac") || lowerStream.hasSuffix(".flac") || lowerStream.hasSuffix(".ogg") || effectiveGroup.lowercased().contains("radio")
            let kind: MediaKind = looksAudio ? .music : .cinema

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
                tags: tags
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

        return IPTVParsedPlaylist(items: items, epgURL: epgURL, perStreamHeaders: perStreamHeaders)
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
                // Walk backwards to grab key token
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

            // Support "Title | https://..." while NOT breaking Kodi pipe "https://...|User-Agent=..."
            if !line.lowercased().hasPrefix("http://")
                && !line.lowercased().hasPrefix("https://")
                && !line.lowercased().hasPrefix("rtmp://")
                && !line.lowercased().hasPrefix("rtsp://"),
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
                CloudHTTPAuthRegistry.shared.register(urlPrefix: cleanURL, headers: merged)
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
            let isLive = ext == "m3u8" || ext == "ts" || cleanURL.lowercased().hasPrefix("rtmp") || cleanURL.lowercased().hasPrefix("rtsp")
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
                tags: ["DirectLink", isLive ? "IPTV" : inferredKind.accessibilityName]
            ))
        }
        return items
    }

    static func isDirectPlayerLinkURL(_ raw: String) -> Bool {
        let (clean, _) = splitPipeHeaders(from: raw)
        let lower = clean.lowercased()
        if lower.hasPrefix("rtmp://") || lower.hasPrefix("rtsp://") { return true }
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
        let slug = String(StableHash.sha256Hex(of: "\(cleanServer)|\(username)").prefix(10))
        let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (URL(string: cleanServer)?.host ?? "Xtream IPTV")
            : name.trimmingCharacters(in: .whitespacesAndNewlines)

        let cfg: [String: JSONValue] = [
            "serverURL": .string(cleanServer),
            "url": .string(cleanServer),
            "username": .string(username.trimmingCharacters(in: .whitespacesAndNewlines)),
            "password": .string(password.trimmingCharacters(in: .whitespacesAndNewlines)),
            "includeVOD": .bool(includeVOD),
            "includeSeries": .bool(includeSeries)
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

    static func fetchCatalog(upstreamID: String, config: JSONValue, sourceIDKey: String = "") async -> (items: [CatalogItem], error: String?) {
        guard let rawServer = config["serverURL"]?.string ?? config["url"]?.string, !rawServer.isEmpty else {
            return ([], "Thiếu địa chỉ máy chủ Xtream Codes.")
        }
        let server = rawServer.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        // Read credentials from config OR secure Keychain store (after scrubInlineCredentials moved them!)
        let creds = !sourceIDKey.isEmpty ? CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDKey) : nil
        let user = (config["username"]?.string?.isEmpty == false ? config["username"]?.string : creds?.username) ?? ""
        let pass = (config["password"]?.string?.isEmpty == false ? config["password"]?.string : creds?.password) ?? ""
        guard !user.isEmpty else {
            return ([], "Thiếu tài khoản (username) Xtream Codes.")
        }

        let includeVOD = config["includeVOD"]?.bool ?? true
        let includeSeries = config["includeSeries"]?.bool ?? true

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
                let hlsURL = "\(server)/live/\(user)/\(pass)/\(sid).m3u8"
                let tsURL = "\(server)/live/\(user)/\(pass)/\(sid).ts"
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
                let vodURL = "\(server)/movie/\(user)/\(pass)/\(sid).\(ext)"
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
                    detailURL: "xtream://series|\(server)|\(user)|\(pass)|\(sid)"
                ))
            }
        }

        // Kick off background EPG warm-load via Xtream xmltv.php
        let epgURL = "\(server)/xmltv.php?username=\(user)&password=\(pass)"
        Task.detached(priority: .utility) {
            await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgURL)
        }

        if items.isEmpty {
            return ([], "Không lấy được kênh từ Xtream Codes (kiểm tra Server / Username / Password).")
        }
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
        req.timeoutInterval = 18
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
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
        let server = parts[1], user = parts[2], pass = parts[3], seriesID = parts[4]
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
                    let url = "\(server)/series/\(user)/\(pass)/\(eid).\(ext)"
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
        req.timeoutInterval = 10
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
            return nil
        }
        return JSONValue.decodeFast(from: data)
    }
}

// MARK: - Lightweight Background XMLTV EPG Store

actor IPTVEPGStore {
    static let shared = IPTVEPGStore()

    private var programsByChannel: [String: [IPTVEPGProgram]] = [:]
    private var loadedAtByURL: [String: Date] = [:]
    private var inFlight: [String: Task<Void, Never>] = [:]

    func loadIfNeeded(epgURLString: String) async {
        let clean = epgURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let url = URL(string: clean) else { return }
        if let last = loadedAtByURL[clean], Date().timeIntervalSince(last) < 2 * 3600 {
            return
        }
        if let existing = inFlight[clean] {
            await existing.value
            return
        }
        let task = Task<Void, Never> {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  data.count <= 12 * 1024 * 1024 else { return }
            let rawText = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            guard rawText.contains("<programme") else { return }
            let parsed = Self.parseXMLTVWindow(rawText)
            self.merge(parsed, forURL: clean)
        }
        inFlight[clean] = task
        await task.value
        inFlight.removeValue(forKey: clean)
    }

    private func merge(_ map: [String: [IPTVEPGProgram]], forURL url: String) {
        for (ch, list) in map {
            programsByChannel[ch] = list
        }
        loadedAtByURL[url] = Date()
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

    /// Parses XMLTV `<programme>` entries overlapping `[now - 1h, now + 6h]` for fast, low-RAM live EPG lookup.
    nonisolated static func parseXMLTVWindow(_ xml: String, referenceDate now: Date = Date()) -> [String: [IPTVEPGProgram]] {
        guard let progRx = try? NSRegularExpression(
            pattern: #"(?is)<programme\s+([^>]+)>(.*?)</programme>"#
        ),
              let titleRx = try? NSRegularExpression(pattern: #"(?is)<title\b[^>]*>(.*?)</title>"#),
              let descRx = try? NSRegularExpression(pattern: #"(?is)<desc\b[^>]*>(.*?)</desc>"#),
              let attrRx = try? NSRegularExpression(pattern: #"([a-zA-Z0-9_-]+)=["']([^"']+)["']"#) else {
            return [:]
        }

        let windowStart = now.addingTimeInterval(-3600)
        let windowEnd = now.addingTimeInterval(6 * 3600)
        let ns = xml as NSString
        let matches = progRx.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var result: [String: [IPTVEPGProgram]] = [:]

        for m in matches where m.numberOfRanges >= 3 {
            let attrStr = ns.substring(with: m.range(at: 1))
            let aNS = attrStr as NSString
            var startStr = "", stopStr = "", channel = ""
            for am in attrRx.matches(in: attrStr, range: NSRange(location: 0, length: aNS.length)) where am.numberOfRanges >= 3 {
                let k = aNS.substring(with: am.range(at: 1)).lowercased()
                let v = aNS.substring(with: am.range(at: 2))
                if k == "start" { startStr = v }
                else if k == "stop" { stopStr = v }
                else if k == "channel" { channel = v.lowercased() }
            }
            guard !channel.isEmpty,
                  let startDate = parseXMLTVDate(startStr),
                  let stopDate = parseXMLTVDate(stopStr),
                  stopDate >= windowStart && startDate <= windowEnd else { continue }

            let body = ns.substring(with: m.range(at: 2))
            let bNS = body as NSString
            guard let tm = titleRx.firstMatch(in: body, range: NSRange(location: 0, length: bNS.length)), tm.numberOfRanges >= 2 else {
                continue
            }
            let title = HTMLParser.decodeEntities(bNS.substring(with: tm.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }

            var desc: String? = nil
            if let dm = descRx.firstMatch(in: body, range: NSRange(location: 0, length: bNS.length)), dm.numberOfRanges >= 2 {
                let rawD = HTMLParser.decodeEntities(bNS.substring(with: dm.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawD.isEmpty { desc = rawD }
            }

            result[channel, default: []].append(IPTVEPGProgram(channelID: channel, title: title, description: desc, start: startDate, stop: stopDate))
        }

        for key in result.keys {
            result[key]?.sort { $0.start < $1.start }
        }
        return result
    }

    nonisolated static func parseXMLTVDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 14 else { return nil }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        if trimmed.count >= 19 {
            df.dateFormat = "yyyyMMddHHmmss Z"
            if let d = df.date(from: trimmed) { return d }
            df.dateFormat = "yyyyMMddHHmmssZ"
            if let d = df.date(from: trimmed.replacingOccurrences(of: " ", with: "")) { return d }
        }
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMddHHmmss"
        return df.date(from: String(trimmed.prefix(14)))
    }
}
