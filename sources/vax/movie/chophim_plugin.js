// ChoPhim (chophim.skin) plugin for Meine / VAX JS runtime
var BASEURL = "https://www.chophim.skin";
var iddomain = "chophim";
var NEWDOMAIN = false;
var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var NGUONC_UA = "Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var NGUONC_REF = "https://embed.streamc.xyz/";

function getParam(url, key) {
    try {
        if (!url) return null;
        var re = new RegExp("[?&]" + key + "=([^&#]*)", "i");
        var m = String(url).match(re);
        return m ? decodeURIComponent(m[1].replace(/\+/g, " ")) : null;
    } catch (e) { return null; }
}

function getPage(filtersJson, apiUrl) {
    try {
        var f = JSON.parse(filtersJson || "{}");
        if (f && f.page) {
            var fp = parseInt(f.page, 10);
            if (fp > 0) return fp;
        }
    } catch (e) {}
    var p = getParam(apiUrl || "", "page");
    if (p) {
        var pp = parseInt(p, 10);
        if (pp > 0) return pp;
    }
    return 1;
}

function absUrl(u) {
    var s = String(u || "").trim();
    if (!s) return "";
    if (s.indexOf("http://") === 0 || s.indexOf("https://") === 0) return s;
    if (s.indexOf("//") === 0) return "https:" + s;
    if (s.charAt(0) === "/") return BASEURL + s;
    return BASEURL + "/" + s;
}

function decodeEntities(str) {
    if (!str) return "";
    return String(str)
        .replace(/&amp;/g, "&")
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&#x27;/g, "'")
        .replace(/&lt;/g, "<")
        .replace(/&gt;/g, ">")
        .replace(/&nbsp;/g, " ");
}

function stripTags(str) {
    if (!str) return "";
    return decodeEntities(String(str).replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim());
}

function unescapeNextRsc(html) {
    var s = String(html || "");
    var chunks = [];
    var re = /self\.__next_f\.push\(\[\d+,\s*"((?:\\.|[^"\\])*)"\]\)/g;
    var m;
    while ((m = re.exec(s)) !== null) {
        try {
            chunks.push(JSON.parse('"' + m[1] + '"'));
        } catch (e) {
            chunks.push(m[1].replace(/\\"/g, '"').replace(/\\\\/g, '\\'));
        }
    }
    if (chunks.length > 0) return chunks.join("\n");
    return s.replace(/\\"/g, '"').replace(/\\\\/g, '\\');
}

function extractBalancedJson(str, startIdx) {
    if (startIdx < 0 || startIdx >= str.length) return null;
    var open = str.charAt(startIdx);
    var close = open === "[" ? "]" : "}";
    var depth = 0;
    var inStr = false;
    var esc = false;
    for (var i = startIdx; i < str.length; i++) {
        var c = str.charAt(i);
        if (esc) { esc = false; continue; }
        if (c === "\\") { esc = true; continue; }
        if (c === '"') { inStr = !inStr; continue; }
        if (inStr) continue;
        if (c === open) depth++;
        else if (c === close) {
            depth--;
            if (depth === 0) return str.substring(startIdx, i + 1);
        }
    }
    return null;
}

function manifest() {
    return {
        id: "chophim",
        name: "Chợ Phim",
        version: "2.0.1",
        author: "Meine",
        description: "Kho phim bộ, phim lẻ, chiếu rạp & song ngữ HD/4K từ Chợ Phim (chophim.skin).",
        baseUrl: BASEURL,
        fallbackUrls: [BASEURL],
        referrer: BASEURL + "/",
        imageReferer: BASEURL + "/",
        iconUrl: BASEURL + "/branding/logo.png",
        isEnabled: false,
        isAdult: false,
        debug: false,
        adblock: true,
        layoutType: "VERTICAL",
        type: "MOVIE",
        playerType: "exoplayer",
        subtitleCat: false
    };
}

function getManifest() { return JSON.stringify(manifest()); }

function getHomeSections() {
    return JSON.stringify([
        { slug: "latest", title: "Phim mới cập nhật", type: "Vertical" },
        { slug: "phim-bo", title: "Phim bộ", type: "Vertical" },
        { slug: "phim-le", title: "Phim lẻ", type: "Vertical" },
        { slug: "phim-chieu-rap", title: "Phim chiếu rạp", type: "Vertical" },
        { slug: "phim-song-ngu", title: "Phim song ngữ", type: "Vertical" }
    ]);
}

function getLISTmenu() {
    return JSON.stringify([
        { link: "latest", name: "Trang chủ" },
        { link: "phim-bo", name: "Phim bộ" },
        { link: "phim-le", name: "Phim lẻ" },
        { link: "phim-chieu-rap", name: "Chiếu rạp" },
        { link: "phim-song-ngu", name: "Song ngữ" },
        { link: "__search__", name: "Tìm kiếm" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { slug: "latest", name: "Mới cập nhật" },
        { slug: "phim-bo", name: "Phim bộ" },
        { slug: "phim-le", name: "Phim lẻ" },
        { slug: "phim-chieu-rap", name: "Chiếu rạp" },
        { slug: "phim-song-ngu", name: "Song ngữ" }
    ]);
}

function getUrlList(slug, filtersJson) {
    var s = String(slug || "").trim();
    if (s.indexOf("http") === 0) return s;
    var page = getPage(filtersJson);
    if (s === "__home__" || s === "" || s === "latest") {
        return page > 1 ? (BASEURL + "/phim-bo?page=" + page) : (BASEURL + "/");
    }
    if (s === "series") s = "phim-bo";
    if (s === "cinema") s = "phim-chieu-rap";
    if (s === "single") s = "phim-le";
    if (s === "phim-bo" || s === "phim-le" || s === "phim-chieu-rap" || s === "phim-song-ngu" || s === "phim-sap-chieu") {
        return BASEURL + "/" + s + (page > 1 ? ("?page=" + page) : "");
    }
    return BASEURL + "/phim-bo" + (page > 1 ? ("?page=" + page) : "");
}

function getUrlSearch(keyword, filtersJson) {
    var kw = String(keyword || "").trim();
    return BASEURL + "/api/search/movies?q=" + encodeURIComponent(kw);
}

function getUrlDetail(slug) {
    if (!slug) return "";
    var s = String(slug).trim();
    if (s.indexOf("http") === 0) return s;
    s = s.replace(/^\/?phim\//, "").replace(/^\/?xem\//, "").replace(/^\/+/, "");
    return BASEURL + "/phim/" + encodeURIComponent(s);
}

function getStreamLink(movieSlug) { return movieSlug; }

function jsonList(items, page, totalPages, totalItems) {
    page = parseInt(page, 10) > 0 ? parseInt(page, 10) : 1;
    totalPages = parseInt(totalPages, 10) > 0 ? parseInt(totalPages, 10) : page;
    var list = items || [];
    return JSON.stringify({
        items: list,
        pagination: {
            currentPage: page,
            totalPages: totalPages,
            totalItems: totalItems || list.length,
            itemsPerPage: 24
        }
    });
}

function parseCardsFromHtml(html) {
    var out = [];
    var seen = {};
    var s = String(html || "");
    var re = /<a[^>]+href="\/phim\/([a-zA-Z0-9\-_]+)"[^>]*>([\s\S]*?)<\/a>/gi;
    var m;
    while ((m = re.exec(s)) !== null) {
        var slug = m[1];
        if (!slug || seen[slug]) continue;
        var inner = m[2] || "";
        var imgM = inner.match(/<img[^>]+src="([^"]+)"[^>]*>/i);
        var poster = imgM ? absUrl(decodeEntities(imgM[1])) : "";
        var altM = imgM ? imgM[0].match(/alt="([^"]*)"/i) : null;
        var title = altM ? decodeEntities(altM[1]).trim() : "";
        if (!title) title = stripTags(inner);
        if (!title || title.length < 2) continue;
        seen[slug] = true;
        out.push({
            id: slug,
            slug: slug,
            title: title,
            name: title,
            posterUrl: poster,
            backdropUrl: poster,
            poster: poster,
            thumb: poster,
            quality: "HD",
            lang: "Vietsub"
        });
    }
    return out;
}

function parseItemsFromRsc(rsc) {
    var out = [];
    var seen = {};
    var re = /\{"(?:_id|id)":"[^"]*","name":"((?:\\.|[^"\\])+)","slug":"([a-zA-Z0-9\-_]+)"([\s\S]{0,600}?)\}/g;
    var m;
    while ((m = re.exec(rsc)) !== null) {
        var slug = m[2];
        if (!slug || seen[slug]) continue;
        var tail = m[3] || "";
        var pM = tail.match(/"poster_url":"([^"]+)"/) || tail.match(/"thumb_url":"([^"]+)"/);
        if (!pM) continue;
        var tM = tail.match(/"thumb_url":"([^"]+)"/);
        var oM = tail.match(/"origin_name":"((?:\\.|[^"\\])*)"/);
        var eM = tail.match(/"episode_current":"([^"]*)"/);
        var qM = tail.match(/"quality":"([^"]*)"/);
        var lM = tail.match(/"lang":"([^"]*)"/);
        var yM = tail.match(/"year":(\d{4})/);
        var title = m[1];
        try { title = JSON.parse('"' + m[1] + '"'); } catch (e) {}
        var orig = oM ? oM[1] : "";
        try { if (orig) orig = JSON.parse('"' + orig + '"'); } catch (e) {}
        var poster = absUrl(pM[1]);
        var backdrop = tM ? absUrl(tM[1]) : poster;
        seen[slug] = true;
        out.push({
            id: slug,
            slug: slug,
            title: title,
            name: title,
            origin_name: orig,
            posterUrl: poster,
            backdropUrl: backdrop,
            poster: poster,
            thumb: backdrop,
            year: yM ? parseInt(yM[1], 10) : 0,
            quality: qM ? qM[1] : "HD",
            lang: lM ? lM[1] : "Vietsub",
            episode_current: eM ? eM[1] : ""
        });
    }
    return out;
}

function parseListResponse(html, apiUrl, datasend) {
    var page = getPage("", apiUrl);
    var raw = String(html || "");
    var rsc = unescapeNextRsc(raw);
    var items = parseItemsFromRsc(rsc);
    if (items.length < 3) {
        var htmlItems = parseCardsFromHtml(raw);
        if (htmlItems.length > items.length) items = htmlItems;
    }
    var hasNext = raw.indexOf("page=" + (page + 1)) !== -1 || items.length >= 20;
    return jsonList(items, page, hasNext ? (page + 1) : page, items.length);
}

function parseSearchResponse(html, apiUrl, datasend) {
    var items = [];
    try {
        var data = typeof html === "string" ? JSON.parse(html) : html;
        var list = (data && (data.items || data.movies || data.data)) || [];
        if (Array.isArray(list)) {
            for (var i = 0; i < list.length; i++) {
                var it = list[i];
                if (!it) continue;
                var slug = String(it.slug || it.id || "");
                if (!slug) continue;
                var poster = absUrl(it.poster_url || it.posterUrl || it.poster || it.thumb_url || "");
                var backdrop = absUrl(it.thumb_url || it.backdropUrl || poster);
                items.push({
                    id: slug,
                    slug: slug,
                    title: String(it.name || it.title || it.origin_name || slug),
                    name: String(it.name || it.title || it.origin_name || slug),
                    origin_name: String(it.origin_name || it.originalTitle || ""),
                    posterUrl: poster,
                    backdropUrl: backdrop,
                    poster: poster,
                    thumb: backdrop,
                    year: it.year || 0,
                    quality: String(it.quality || "HD"),
                    lang: String(it.lang || "Vietsub"),
                    episode_current: String(it.episode_current || it.episode || "")
                });
            }
        }
    } catch (e) {
        items = parseCardsFromHtml(html);
    }
    return jsonList(items, 1, 1, items.length);
}

function arrToStr(a) {
    if (!a) return "";
    if (typeof a === "string") return a;
    if (Array.isArray(a)) {
        var out = [];
        for (var i = 0; i < a.length; i++) {
            if (!a[i]) continue;
            if (typeof a[i] === "string") out.push(a[i]);
            else if (a[i].name) out.push(a[i].name);
            else if (a[i].title) out.push(a[i].title);
        }
        return out.join(", ");
    }
    if (typeof a === "object" && a.name) return a.name;
    return "";
}

function parseMovieDetail(html, apiUrl, datasend) {
    var raw = String(html || "");
    var slug = "";
    var sm = String(apiUrl || "").match(/\/phim\/([^/?#]+)/);
    if (sm) slug = decodeURIComponent(sm[1]);

    // Case 1: direct JSON API response
    try {
        var data = JSON.parse(raw);
        if (data && (data.movie || data.episodes)) {
            var mv = data.movie || {};
            var epsRaw = data.episodes || [];
            var srvs = [];
            for (var i = 0; i < epsRaw.length; i++) {
                var epG = epsRaw[i];
                if (!epG) continue;
                var sd = epG.server_data || epG.data || [];
                var eps = [];
                for (var j = 0; j < sd.length; j++) {
                    var e = sd[j];
                    if (!e) continue;
                    var rawLink = e.link_m3u8 || e.link || e.url || e.link_embed || e.embed || "";
                    var link = rawLink ? absUrl(rawLink) : "";
                    if (!link || String(link).indexOf("http") !== 0) continue;
                    var jname = String(e.name || e.title || ("Tập " + (j + 1))).trim();
                    if (/^\d+$/.test(jname)) jname = "Tập " + jname;
                    eps.push({
                        name: jname,
                        slug: e.slug || ("tap-" + (j + 1)),
                        thumb: absUrl(e.thumb || mv.thumb_url || mv.poster_url || ""),
                        id: String(link)
                    });
                }
                if (eps.length > 0) {
                    srvs.push({
                        name: epG.ui_label || epG.server_name || epG.name || ("Server " + (i + 1)),
                        episodes: eps
                    });
                }
            }
            return JSON.stringify({
                id: mv.slug || slug,
                title: mv.name || mv.title || mv.origin_name || slug,
                posterUrl: absUrl(mv.poster_url || mv.poster || ""),
                backdropUrl: absUrl(mv.thumb_url || mv.backdrop || mv.poster_url || ""),
                description: stripTags(mv.content || mv.description || ""),
                year: mv.year || 0,
                lang: (mv.lang || "") + (mv.quality ? (" | " + mv.quality) : ""),
                duration: mv.time || mv.duration || "",
                country: arrToStr(mv.country),
                genres: arrToStr(mv.category || mv.genres),
                category: arrToStr(mv.category || mv.genres),
                casts: arrToStr(mv.actor || mv.casts),
                director: arrToStr(mv.director),
                status: mv.status || "",
                episode_current: mv.episode_current || "",
                servers: srvs
            });
        }
    } catch (e) {}

    // Case 2: Next.js RSC HTML from chophim.skin/phim/<slug>
    var rsc = unescapeNextRsc(raw);
    var servers = [];
    var srvRe = /"server_name":"((?:\\.|[^"\\])*)"[\s\S]{0,220}?"server_data":\[/g;
    var sm2;
    while ((sm2 = srvRe.exec(rsc)) !== null) {
        var sname = sm2[1];
        try { sname = JSON.parse('"' + sm2[1] + '"'); } catch (e) {}
        var arrStart = sm2.index + sm2[0].length - 1;
        var arrJson = extractBalancedJson(rsc, arrStart);
        if (!arrJson) continue;
        try {
            var arr = JSON.parse(arrJson);
            var eps2 = [];
            for (var k = 0; k < arr.length; k++) {
                var ep = arr[k];
                if (!ep) continue;
                var m3u8 = ep.link_m3u8 ? absUrl(ep.link_m3u8) : "";
                var emb = ep.link_embed ? absUrl(ep.link_embed) : "";
                var chosen = (m3u8 && String(m3u8).indexOf("http") === 0) ? m3u8 : emb;
                if (!chosen || String(chosen).indexOf("http") !== 0) continue;
                var kname = String(ep.name || ("Tập " + (k + 1))).trim();
                if (/^\d+$/.test(kname)) kname = "Tập " + kname;
                eps2.push({
                    name: kname,
                    slug: String(ep.slug || ("tap-" + (k + 1))),
                    thumb: "",
                    id: String(chosen)
                });
            }
            if (eps2.length > 0) {
                servers.push({ name: sname || ("Server " + (servers.length + 1)), episodes: eps2 });
            }
        } catch (e) {}
    }

    var titleM = raw.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i) || raw.match(/<title>([^<]+)<\/title>/i);
    var title = titleM ? decodeEntities(titleM[1]).replace(/\s*[-|–]\s*Chợ\s*Phim.*$/i, "").trim() : slug;
    var descM = raw.match(/<meta[^>]+name="description"[^>]+content="([^"]+)"/i);
    var desc = descM ? decodeEntities(descM[1]) : "";
    var pM = rsc.match(/"poster_url":"([^"]+)"/) || raw.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i);
    var poster = pM ? absUrl(pM[1]) : "";
    var tM = rsc.match(/"thumb_url":"([^"]+)"/);
    var backdrop = tM ? absUrl(tM[1]) : poster;
    var yM = rsc.match(/"year":(\d{4})/);
    var qM = rsc.match(/"quality":"([^"]*)"/);
    var lM = rsc.match(/"lang":"([^"]*)"/);
    var epCurM = rsc.match(/"episode_current":"([^"]*)"/);

    return JSON.stringify({
        id: slug,
        slug: slug,
        title: title,
        posterUrl: poster || backdrop,
        backdropUrl: backdrop || poster,
        description: stripTags(desc),
        year: yM ? parseInt(yM[1], 10) : 0,
        lang: (lM ? lM[1] : "Vietsub") + (qM ? (" | " + qM[1]) : ""),
        duration: "",
        country: "",
        genres: "",
        category: "",
        casts: "",
        director: "",
        status: "",
        episode_current: epCurM ? epCurM[1] : "",
        servers: servers
    });
}

function nguoncOrigin(url) {
    var m = /^(https?:\/\/[^\/]+)/i.exec(String(url || ""));
    return m ? m[1] : "";
}

function nguoncPostJson(api, payload, referer) {
    try {
        return httpRequest(api, {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "Accept": "*/*",
                "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7",
                "User-Agent": NGUONC_UA,
                "Referer": referer || NGUONC_REF,
                "Origin": nguoncOrigin(api)
            },
            body: JSON.stringify(payload)
        });
    } catch (e) { return null; }
}

function nguoncBootstrap(api, referer) {
    var frameOrigin = String(referer || NGUONC_REF).replace(/\/+$/, "");
    var res = nguoncPostJson(api, {
        action: "bootstrap",
        referrer: referer || NGUONC_REF,
        frame_origins: [frameOrigin],
        request_grant: true,
        playlist_format: "hls",
        pretty_url: true,
        path_chunks: true,
        bootstrap_format: "json"
    }, referer);
    if (!res || res.status !== 200) throw new Error("bootstrap");
    return JSON.parse(res.body);
}

function nguoncResolveToUrl(embedUrl) {
    try {
        var api = String(embedUrl || "").split("|")[0];
        if (!/^https?:\/\//i.test(api)) return api;
        var refs = [NGUONC_REF, "https://phim.nguonc.com/"];
        var boot = null;
        for (var i = 0; i < refs.length; i++) {
            try {
                var c = nguoncBootstrap(api, refs[i]);
                if (!c.turnstileEnabled && c.bootstrap) { boot = c; break; }
            } catch (e) {}
        }
        if (!boot) return api;
        var requestApi = boot.api || api;
        var frameOrigin = NGUONC_REF.replace(/\/+$/, "");
        var issueRes = nguoncPostJson(requestApi, {
            action: "issue",
            bootstrap: boot.bootstrap,
            turnstile_response: "",
            playlist_format: "hls",
            pretty_url: true,
            path_chunks: true,
            frame_origins: [frameOrigin]
        }, NGUONC_REF);
        if (!issueRes || issueRes.status !== 200) return api;
        var issue = JSON.parse(issueRes.body);
        if (!issue.playlist) return api;
        return issue.playlist;
    } catch (e) { return embedUrl; }
}

function parseDetailResponse(html, apiUrl, datasend) {
    var raw = String(apiUrl || datasend || "").trim();
    if (!raw) return JSON.stringify({ url: "", isEmbed: false, mimeType: "application/x-mpegURL", headers: {}, subtitles: [] });
    var link = raw.split("|")[0];
    var isEmbed = false;

    if (link.indexOf("streamc.xyz") !== -1 && link.indexOf(".m3u8") === -1) {
        var resolved = nguoncResolveToUrl(link);
        if (resolved && resolved.indexOf("http") === 0 && resolved !== link) {
            link = resolved;
        } else {
            isEmbed = true;
        }
    } else if (link.indexOf("player.phimapi.com/player/?url=") !== -1) {
        var inner = getParam(link, "url");
        if (inner && inner.indexOf("http") === 0) link = inner;
    } else if (link.indexOf(".m3u8") === -1 && link.indexOf(".mp4") === -1) {
        isEmbed = true;
    }

    return JSON.stringify({
        url: link,
        isEmbed: isEmbed,
        mimeType: isEmbed ? "text/html" : "application/x-mpegURL",
        headers: {
            Referer: BASEURL + "/",
            "User-Agent": UA,
            Origin: BASEURL
        },
        subtitles: []
    });
}

function parseCategoriesResponse(html, apiUrl) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }

function getFilterConfig() {
    return JSON.stringify({
        filters: [
            { key: "keyword", name: "Từ khóa", type: "text" },
            { key: "page", name: "Trang", type: "number", def: "1" }
        ]
    });
}
