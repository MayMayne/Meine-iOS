// MePhim4K plugin for Meine (VAX JS runtime)
var BASEURL = "https://mephim4k.com";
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

function manifest() {
    return {
        id: "mephim4k",
        name: "MePhim4K",
        version: "1.0.0",
        author: "Meine",
        description: "Kho phim bộ, phim lẻ & TV Shows Vietsub / Thuyết minh Full HD từ MePhim4K.",
        baseUrl: BASEURL,
        fallbackUrls: [BASEURL],
        referrer: BASEURL + "/",
        imageReferer: "https://img.nguonc.com/",
        iconUrl: BASEURL + "/favicon.ico",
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
        { slug: "series", title: "Phim bộ", type: "Vertical" },
        { slug: "single", title: "Phim lẻ", type: "Vertical" },
        { slug: "tvshows", title: "TV Shows", type: "Vertical" }
    ]);
}

function getLISTmenu() {
    return JSON.stringify([
        { link: "latest", name: "Trang chủ" },
        { link: "series", name: "Phim bộ" },
        { link: "single", name: "Phim lẻ" },
        { link: "tvshows", name: "TV Shows" },
        { link: "__search__", name: "Tìm kiếm" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { slug: "latest", name: "Mới cập nhật" },
        { slug: "series", name: "Phim bộ" },
        { slug: "single", name: "Phim lẻ" },
        { slug: "tvshows", name: "TV Shows" }
    ]);
}

function getUrlList(slug, filtersJson) {
    var s = String(slug || "").trim();
    if (s.indexOf("http") === 0) return s;
    var page = getPage(filtersJson);
    if (s === "__home__" || s === "" || s === "latest") {
        return page > 1 ? (BASEURL + "/loai-phim/series?page=" + page) : (BASEURL + "/");
    }
    if (s === "series" || s === "single" || s === "tvshows") {
        return BASEURL + "/loai-phim/" + s + "?page=" + page;
    }
    return BASEURL + "/loai-phim/series?page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
    var kw = String(keyword || "").trim();
    return BASEURL + "/api/search?q=" + encodeURIComponent(kw);
}

function getUrlDetail(slug) {
    if (!slug) return "";
    var s = String(slug).trim();
    if (s.indexOf("http") === 0) return s;
    s = s.replace(/^\/?phim\//, "").replace(/^\/+/, "");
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
        if (!imgM) continue;
        var poster = absUrl(decodeEntities(imgM[1]));
        var altM = imgM[0].match(/alt="([^"]*)"/i);
        var title = altM ? decodeEntities(altM[1]).trim() : "";
        if (!title) {
            var pM = inner.match(/<p[^>]*>([\s\S]*?)<\/p>/i);
            if (pM) title = stripTags(pM[1]);
        }
        if (!title) continue;
        var epM = inner.match(/<span[^>]*>([\s\S]*?)<\/span>/i);
        var ep = epM ? stripTags(epM[1]) : "";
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
            description: ep,
            episode_current: ep,
            quality: "HD",
            lang: "Vietsub"
        });
    }
    return out;
}

function parseListResponse(html, apiUrl, datasend) {
    var page = getPage("", apiUrl);
    var items = parseCardsFromHtml(html);
    var hasNext = String(html || "").indexOf("page=" + (page + 1)) !== -1 || items.length >= 20;
    return jsonList(items, page, hasNext ? (page + 1) : page, items.length);
}

function parseSearchResponse(html, apiUrl, datasend) {
    var items = [];
    var total = 0;
    try {
        var data = typeof html === "string" ? JSON.parse(html) : html;
        var list = data && Array.isArray(data.items) ? data.items : [];
        total = (data && data.total) ? parseInt(data.total, 10) : list.length;
        for (var i = 0; i < list.length; i++) {
            var it = list[i];
            if (!it || !it.slug) continue;
            var poster = absUrl(it.poster || it.poster_url || it.thumb_url || "");
            var ep = String(it.episode || it.episode_current || "").trim();
            var q = String(it.quality || "HD").trim();
            items.push({
                id: String(it.slug),
                slug: String(it.slug),
                title: String(it.title || it.name || it.originalTitle || it.slug),
                name: String(it.title || it.name || it.originalTitle || it.slug),
                origin_name: String(it.originalTitle || ""),
                posterUrl: poster,
                backdropUrl: poster,
                poster: poster,
                thumb: poster,
                year: it.year || 0,
                quality: q,
                episode_current: ep,
                description: (ep ? ep + " • " : "") + q + (it.year ? " • " + it.year : "")
            });
        }
    } catch (e) {
        items = parseCardsFromHtml(html);
        total = items.length;
    }
    return jsonList(items, 1, 1, total);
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

function parseJsonLd(html) {
    var m = String(html || "").match(/<script[^>]+type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/i);
    if (!m) return null;
    try {
        var obj = JSON.parse(m[1].trim());
        return Array.isArray(obj) ? obj[0] : obj;
    } catch (e) { return null; }
}

function extractCategoryNames(catObj, groupName) {
    var out = [];
    if (!catObj || typeof catObj !== "object") return out;
    for (var k in catObj) {
        if (!catObj.hasOwnProperty(k)) continue;
        var g = catObj[k];
        if (!g || !g.group || !Array.isArray(g.list)) continue;
        if (String(g.group.name || "").toLowerCase().indexOf(groupName) !== -1) {
            for (var i = 0; i < g.list.length; i++) {
                if (g.list[i] && g.list[i].name) out.push(String(g.list[i].name));
            }
        }
    }
    return out;
}

function parseMovieDetail(html, apiUrl, datasend) {
    var raw = String(html || "");
    var rsc = unescapeNextRsc(raw);
    var ld = parseJsonLd(raw) || {};

    var title = ld.name || "";
    var origName = ld.alternateName || "";
    var desc = ld.description || "";
    var poster = "";
    var backdrop = "";
    var year = 0;
    var country = "";
    var genres = "";
    var casts = "";
    var director = "";
    var servers = [];
    var slug = "";

    var sm = String(apiUrl || "").match(/\/phim\/([^/?#]+)/);
    if (sm) slug = decodeURIComponent(sm[1]);

    if (Array.isArray(ld.actor)) {
        var ac = [];
        for (var ai = 0; ai < ld.actor.length; ai++) {
            if (ld.actor[ai] && ld.actor[ai].name) ac.push(ld.actor[ai].name);
        }
        casts = ac.join(", ");
    }
    if (Array.isArray(ld.director)) {
        var dr = [];
        for (var di = 0; di < ld.director.length; di++) {
            if (ld.director[di] && ld.director[di].name) dr.push(ld.director[di].name);
        }
        director = dr.join(", ");
    }

    var pM = rsc.match(/"poster_url":"([^"]+)"/);
    if (pM) poster = absUrl(pM[1]);
    var tM = rsc.match(/"thumb_url":"([^"]+)"/);
    if (tM) backdrop = absUrl(tM[1]);

    var descM = rsc.match(/"description":"((?:\\.|[^"\\])*)"/);
    if (descM) {
        try {
            var d = JSON.parse('"' + descM[1] + '"');
            if (d && d.length > desc.length) desc = stripTags(d);
        } catch (e) {}
    }

    var catIdx = rsc.indexOf('"category":{');
    if (catIdx >= 0) {
        var catJson = extractBalancedJson(rsc, catIdx + 11);
        if (catJson) {
            try {
                var catObj = JSON.parse(catJson);
                genres = extractCategoryNames(catObj, "thể loại").join(", ");
                country = extractCategoryNames(catObj, "quốc gia").join(", ");
                var yrs = extractCategoryNames(catObj, "năm");
                if (yrs.length > 0) year = parseInt(yrs[0], 10) || 0;
            } catch (e) {}
        }
    }

    var epIdx = rsc.indexOf('"episodes":[{');
    if (epIdx >= 0) {
        var epJson = extractBalancedJson(rsc, epIdx + 11);
        if (epJson) {
            try {
                var epGroups = JSON.parse(epJson);
                for (var gi = 0; gi < epGroups.length; gi++) {
                    var grp = epGroups[gi];
                    if (!grp) continue;
                    var list = grp.items || grp.server_data || [];
                    if (!Array.isArray(list)) continue;
                    var eps = [];
                    for (var ei = 0; ei < list.length; ei++) {
                        var e = list[ei];
                        if (!e) continue;
                        var link = e.m3u8 || e.link_m3u8 || e.embed || e.link_embed || e.url || "";
                        if (!link || String(link).indexOf("http") !== 0) continue;
                        var ename = String(e.name || ("Tập " + (ei + 1)));
                        if (/^\d+$/.test(ename)) ename = "Tập " + ename;
                        eps.push({
                            name: ename,
                            slug: String(e.slug || ("tap-" + (ei + 1))),
                            thumb: backdrop || poster,
                            id: String(link)
                        });
                    }
                    if (eps.length > 0) {
                        servers.push({
                            name: String(grp.server_name || grp.name || ("Server " + (gi + 1))),
                            episodes: eps
                        });
                    }
                }
            } catch (e) {}
        }
    }

    var curM = rsc.match(/"current_episode":"([^"]*)"/);
    var epCurrent = curM ? curM[1] : "";
    var qualM = rsc.match(/"quality":"([^"]*)"/);
    var qual = qualM ? qualM[1] : "HD";
    var langM = rsc.match(/"language":"([^"]*)"/);
    var lang = langM ? langM[1] : "Vietsub";
    var timeM = rsc.match(/"time":"([^"]*)"/);
    var duration = timeM ? timeM[1] : "";

    return JSON.stringify({
        id: slug,
        slug: slug,
        title: title || origName || slug,
        origin_name: origName,
        posterUrl: poster || backdrop,
        backdropUrl: backdrop || poster,
        description: stripTags(desc),
        year: year,
        lang: lang + (qual ? (" | " + qual) : ""),
        duration: duration,
        country: country,
        genres: genres,
        category: genres,
        casts: casts,
        director: director,
        status: "",
        episode_current: epCurrent,
        servers: servers
    });
}

// Nguonc (streamc.xyz) resolve helpers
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
        var refs = [NGUONC_REF, "https://phim.nguonc.com/", BASEURL + "/"];
        var boot = null;
        var usedRef = NGUONC_REF;
        for (var i = 0; i < refs.length; i++) {
            try {
                var c = nguoncBootstrap(api, refs[i]);
                if (!c.turnstileEnabled && c.bootstrap) {
                    boot = c;
                    usedRef = refs[i];
                    break;
                }
            } catch (e) {}
        }
        if (!boot) return api;
        var requestApi = boot.api || api;
        var frameOrigin = usedRef.replace(/\/+$/, "");
        var issueRes = nguoncPostJson(requestApi, {
            action: "issue",
            bootstrap: boot.bootstrap,
            turnstile_response: "",
            playlist_format: "hls",
            pretty_url: true,
            path_chunks: true,
            frame_origins: [frameOrigin]
        }, usedRef);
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
    var headers = {
        "User-Agent": UA,
        "Referer": BASEURL + "/",
        "Origin": BASEURL
    };

    if (link.indexOf("streamc.xyz") !== -1 && link.indexOf(".m3u8") === -1) {
        var resolved = nguoncResolveToUrl(link);
        if (resolved && resolved.indexOf("http") === 0 && resolved !== link) {
            link = resolved;
            headers = {
                "User-Agent": NGUONC_UA,
                "Referer": NGUONC_REF,
                "Origin": nguoncOrigin(NGUONC_REF)
            };
        } else {
            isEmbed = true;
            headers = {
                "User-Agent": NGUONC_UA,
                "Referer": BASEURL + "/"
            };
        }
    } else if (link.indexOf(".m3u8") === -1 && link.indexOf(".mp4") === -1) {
        isEmbed = true;
    }

    return JSON.stringify({
        url: link,
        isEmbed: isEmbed,
        mimeType: isEmbed ? "text/html" : "application/x-mpegURL",
        headers: headers,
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
