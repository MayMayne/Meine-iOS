// Chophim.sbs plugin for VAX/VMOAPP
var BASEURL = "https://chophim.sbs";
var iddomain = "chophim";
var NEWDOMAIN = true;
if (NEWDOMAIN && typeof httpRequest === "function") {
    try {
        var _vaxDomainRes = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
        if (_vaxDomainRes && _vaxDomainRes.isSuccessful) {
            var _vaxDomainObj = JSON.parse(_vaxDomainRes.body);
            if (_vaxDomainObj && _vaxDomainObj[iddomain] && _vaxDomainObj[iddomain].new) {
                if (_vaxDomainObj && _vaxDomainObj[iddomain] && _vaxDomainObj[iddomain].new && String(_vaxDomainObj[iddomain].new).indexOf("http") === 0) BASEURL = _vaxDomainObj[iddomain].new;
            }
        }
    } catch (e) {}
}
var API = BASEURL + "/api/tv";
var SEARCH = BASEURL + "/api/search/movies";
var UA = "Mozilla/5.0 (Linux; Android 13; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var NGUONC_UA = "Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var NGUONC_REF = "https://embed.streamc.xyz/";
var SECTION_IDS = ["latest", "korean", "chinese", "us-uk", "top10-series", "series", "cinema", "anime", "hoathinh"];

function log(msg) { try { console.log("[CHOPHIM] " + msg); } catch (e) {} }

function getPipeData(apiUrl) {
    if (!apiUrl) return "";
    var i = apiUrl.indexOf("|");
    if (i < 0) return "";
    var s = apiUrl.substring(i + 1).replace(/^\s+/, "");
    if (s.toLowerCase().indexOf("data:") === 0) s = s.substring(5);
    return s;
}

function getParam(url, key) {
    try {
        if (!url) return null;
        try {
            var u = new URL(url);
            var v = u.searchParams.get(key);
            if (v !== null) return v;
        } catch (e) {}
        var re = new RegExp("[?&]" + key + "=([^&#]*)", "i");
        var m = url.match(re);
        return m ? decodeURIComponent(m[1].replace(/\+/g, " ")) : null;
    } catch (e) { return null; }
}

function getPage(filtersJson, apiUrl) {
    try {
        var f = JSON.parse(filtersJson || "{}");
        if (f && f.page) return parseInt(f.page) > 0 ? parseInt(f.page) : 1;
    } catch (e) {}
    var p = getParam(apiUrl || "", "page");
    if (p) return parseInt(p) > 0 ? parseInt(p) : 1;
    return 1;
}

function encodeQuery(obj) {
    var parts = [];
    for (var k in obj) {
        if (!obj.hasOwnProperty(k)) continue;
        var v = obj[k];
        if (v === undefined || v === null) continue;
        if (Array.isArray(v)) {
            for (var i = 0; i < v.length; i++) {
                if (v[i] !== undefined && v[i] !== null) parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(String(v[i])));
            }
        } else {
            parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(String(v)));
        }
    }
    return parts.join("&");
}

function manifest() {
    return {
        id: "chophim",
        name: "Chophim TV",
        version: "1.0.3",
        author: "Alo Dev",
        description: "Phim miễn phí từ chophim.fun - tích hợp backup servers",
        baseUrl: BASEURL,
        fallbackUrls: ["https://chophim.sbs"],
        referrer: BASEURL + "/",
        imageReferer: "https://phimimg.com/",
        iconUrl: "https://vaxplugin.alokillgtv.workers.dev/tv/img/vaxtv_1.jpg",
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
        { slug: "cinema", title: "Phim chiếu rạp", type: "Vertical" },
        { slug: "series", title: "Phim bộ", type: "Vertical" },
        { slug: "korean", title: "Phim Hàn Quốc", type: "Vertical" },
        { slug: "chinese", title: "Phim Trung Quốc", type: "Vertical" },
        { slug: "us-uk", title: "Phim Âu Mỹ", type: "Vertical" },
        { slug: "top10-series", title: "Top 10 Phim bộ", type: "Vertical" }
    ]);
}

function getLISTmenu() { return JSON.stringify([{ link: "latest", name: "Trang chủ" }, { link: "__search__", name: "Tìm kiếm" }]); }

function getPrimaryCategories() {
    return JSON.stringify([
        { slug: "latest", name: "Mới cập nhật" },
        { slug: "cinema", name: "Chiếu rạp" },
        { slug: "series", name: "Phim bộ" },
        { slug: "korean", name: "Hàn Quốc" },
        { slug: "chinese", name: "Trung Quốc" },
        { slug: "us-uk", name: "Âu Mỹ" },
        { slug: "top10-series", name: "Top 10 Phim bộ" }
    ]);
}

function getUrlList(slug, filtersJson) {
    var s = String(slug || "");
    if (s.indexOf("http") === 0) return slug;
    var page = getPage(filtersJson);
    if (s === "__home__" || s === "" || s === "latest") {
        return API + "/home?page=" + page + "&limit=24";
    }
    if (SECTION_IDS.indexOf(s) !== -1) {
        return API + "/home?page=" + page + "&limit=36|data:" + encodeURIComponent(s);
    }
    return API + "/home?page=" + page + "&limit=24";
}

function getUrlSearch(keyword, filtersJson) {
    var page = getPage(filtersJson);
    var kw = keyword || "";
    return SEARCH + "?keyword=" + encodeURIComponent(kw) + "&q=" + encodeURIComponent(kw) + "&page=" + page + "&limit=24";
}

function getUrlDetail(slug) {
    if (!slug) return "";
    var s = String(slug);
    if (s.indexOf("http") === 0) {
        if (s.indexOf("|Referer") >= 0 || s.indexOf("|User-Agent") >= 0) return s;
        return s + "|Referer=" + BASEURL + "/&User-Agent=" + encodeURIComponent(UA);
    }
    return API + "/movie/" + encodeURIComponent(s);
}

function getStreamLink(movieSlug) { return movieSlug; }

function jsonList(items, page, total) {
    page = parseInt(page) > 0 ? parseInt(page) : 1;
    total = parseInt(total) > 0 ? parseInt(total) : page;
    return JSON.stringify({ items: items || [], pagination: { currentPage: page, totalPages: total, totalItems: (items||[]).length, itemsPerPage: 24 } });
}

function parseListResponse(html, apiUrl) {
    var data;
    try { data = JSON.parse(html); } catch (e) { return jsonList([], 1, 1); }
    var section = getPipeData(apiUrl);
    if (section) try { section = decodeURIComponent(section); } catch (e) {}
    var items = [];
    function pushIt(it) {
        if (!it) return;
        var slug = it.slug || it.id;
        if (!slug) return;
        items.push({
            id: slug,
            title: it.name || it.title || it.origin_name || "",
            posterUrl: it.poster_url || it.thumb_url || it.image || "",
            backdropUrl: it.thumb_url || it.poster_url || "",
            description: it.content || it.description || "",
            year: it.year || 0,
            quality: it.quality || "",
            episode_current: it.episode_current || it.episode || "",
            lang: it.lang || ""
        });
    }
    if (section) {
        if (data.sections && Array.isArray(data.sections)) {
            var sec = data.sections.find(function(x){ return x && x.id === section; });
            if (sec && sec.movies) sec.movies.forEach(pushIt);
            else if (sec && sec.items) sec.items.forEach(pushIt);
        }
        if (items.length === 0 && data.items) data.items.forEach(pushIt);
    } else {
        if (data.hero && Array.isArray(data.hero)) data.hero.forEach(pushIt);
        if (data.sections && Array.isArray(data.sections)) {
            for (var i = 0; i < data.sections.length && items.length < 60; i++) {
                var s2 = data.sections[i];
                if (s2 && s2.movies) s2.movies.forEach(pushIt);
                else if (s2 && s2.items) s2.items.forEach(pushIt);
            }
        }
        if (items.length === 0 && data.items) data.items.forEach(pushIt);
    }
    var page = getPage(null, apiUrl);
    return jsonList(items, page, page + 1);
}

function parseSearchResponse(html, apiUrl) {
    var data;
    try { data = JSON.parse(html); } catch (e) { return jsonList([], 1, 1); }
    var items = [];
    var list = data.items || data.movies || data.data || [];
    if (Array.isArray(list)) {
        list.forEach(function(it){
            if (!it) return;
            var slug = it.slug || it.id;
            if (!slug) return;
            items.push({
                id: slug,
                title: it.name || it.title || "",
                posterUrl: it.poster_url || it.thumb_url || "",
                quality: it.quality || "",
                episode_current: it.episode_current || ""
            });
        });
    }
    var page = getPage(null, apiUrl);
    return jsonList(items, page, page + 1);
}

// Nguonc resolve helpers (adapted)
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

function nguoncAbsoluteUrl(base, rel) {
    rel = String(rel || "").trim();
    if (!rel) return rel;
    if (/^(https?:|data:|blob:)/i.test(rel)) return rel;
    if (rel.indexOf("//") === 0) {
        var pm = /^(https?:)/i.exec(base);
        return pm ? pm[1] + rel : rel;
    }
    if (rel.charAt(0) === "/") return nguoncOrigin(base) + rel;
    if (rel.charAt(0) === "?") return base.split("?")[0] + rel;
    var i = base.lastIndexOf("/");
    return (i > base.indexOf("://") + 2 ? base.substring(0, i + 1) : base + "/") + rel;
}

function nguoncAbsolutizePlaylist(m3u8, base) {
    var lines = String(m3u8 || "").split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        var t = lines[i].trim();
        if (!t) continue;
        if (t.charAt(0) !== "#") {
            lines[i] = nguoncAbsoluteUrl(base, t);
            continue;
        }
        lines[i] = lines[i].replace(/URI="([^"]+)"/g, function (m, u) { return 'URI="' + nguoncAbsoluteUrl(base, u) + '"'; });
    }
    return lines.join("\n");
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
        var issueRes = nguoncPostJson(requestApi, { action: "issue", bootstrap: boot.bootstrap, turnstile_response: "", playlist_format: "hls", pretty_url: true, path_chunks: true, frame_origins: [frameOrigin] }, NGUONC_REF);
        if (!issueRes || issueRes.status !== 200) return api;
        var issue = JSON.parse(issueRes.body);
        if (!issue.playlist) return api;
        var apiOrigin = nguoncOrigin(requestApi);
        var plRes = httpRequest(issue.playlist, { method: "GET", headers: { "Accept": "*/*", "User-Agent": NGUONC_UA, "Referer": NGUONC_REF, "Origin": apiOrigin } });
        if (!plRes || plRes.status !== 200) return api;
        var m3u8 = String(plRes.body || "").replace(/^\uFEFF/, "").trim();
        if (m3u8.indexOf("#EXTM3U") !== 0) return api;
        try {
            if (typeof Blob !== "undefined" && typeof URL !== "undefined" && URL.createObjectURL) {
                return URL.createObjectURL(new Blob([m3u8], { type: "application/vnd.apple.mpegurl" })) + "#.m3u8";
            }
        } catch (e) {}
        return issue.playlist;
    } catch (e) { return embedUrl; }
}

function buildBackupUrl(movie) {
    try {
        var originName = movie.origin_name || movie.original_name || movie.name || "";
        var name = movie.name || movie.title || "";
        var slug = movie.slug || "";
        var year = movie.year || "";
        var tmdb = movie.tmdb || {};
        var tmdbId = tmdb.id || movie.tmdb_id || "";
        var tmdbType = tmdb.type || movie.tmdb_type || (movie.type === "series" ? "tv" : (movie.type === "movie" || movie.type === "single" ? "movie" : ""));
        var movieType = movie.type === "single" ? "movie" : (movie.type || "series");
        var status = movie.status || "";
        var episodeCurrent = movie.episode_current || "";
        var episodeTotal = movie.episode_total || "";
        var cats = movie.category || movie.categories || [];
        var catStr = [];
        if (Array.isArray(cats)) {
            for (var i = 0; i < cats.length; i++) {
                if (cats[i] && cats[i].name) catStr.push(cats[i].name);
                else if (typeof cats[i] === "string") catStr.push(cats[i]);
            }
        }
        var qs = {
            origin_name: originName,
            name: name,
            slug: slug,
            year: year,
            tmdb_id: tmdbId,
            tmdb_type: tmdbType,
            movie_type: movieType,
            status: status,
            episode_current: episodeCurrent,
            episode_total: episodeTotal,
            categories: catStr.join(",")
        };
        return BASEURL + "/api/backup-servers?" + encodeQuery(qs);
    } catch (e) { return ""; }
}

function fetchBackupServers(movie) {
    try {
        var url = buildBackupUrl(movie);
        if (!url) return {};
        var res = null;
        try { if (typeof fetch === "function") { res = fetch(url, { method: "GET", headers: { "User-Agent": UA, "Referer": BASEURL + "/" } }); } } catch (e) {}
        if (!res && typeof httpRequest === "function") { res = httpRequest(url, { method: "GET", headers: { "User-Agent": UA, "Referer": BASEURL + "/" } }); }
        if (!res) return {};
        var body = null;
        if (res.body) body = res.body;
        else if (typeof res.text === "function") { try { body = res.text(); } catch (e) {} }
        if (!body) return {};
        return JSON.parse(body);
    } catch (e) { return {}; }
}

function addEpisodesFromBackup(servers, backupData, sourceName) {
    if (!backupData) return;
    var key = sourceName === "nguonc" ? "nguoncEpisodes" : (sourceName === "phimapi" ? "phimApiEpisodes" : (sourceName === "vicdn" ? "vicdnEpisodes" : ""));
    if (!key) return;
    var list = backupData[key];
    if (!Array.isArray(list)) return;
    list.forEach(function(epGroup){
        if (!epGroup) return;
        var sd = epGroup.server_data || epGroup.data || epGroup.items || [];
        if (!Array.isArray(sd)) return;
        var eps = [];
        sd.forEach(function(e, idx){
            if (!e) return;
            var linkEmbed = e.link_embed || e.embed || "";
            var linkM3u8 = e.link_m3u8 || e.link || e.url || e.stream_url || "";
            var nameEp = e.name || e.title || ("Tập " + (idx + 1));
            var slugEp = e.slug || nameEp;
            if (linkM3u8 && String(linkM3u8).indexOf("http") === 0) {
                eps.push({ name: nameEp, slug: String(slugEp), thumb: "", id: linkM3u8 });
            } else if (linkEmbed && String(linkEmbed).indexOf("http") === 0) {
                eps.push({ name: nameEp, slug: String(slugEp), thumb: "", id: linkEmbed });
            }
        });
        if (eps.length > 0) {
            var sname = epGroup.server_name || epGroup.name || (sourceName === "nguonc" ? "Nguonc" : (sourceName === "phimapi" ? "PhimAPI" : "VicDN"));
            servers.push({ name: sname, episodes: eps });
        }
    });
}

function parseMovieDetail(html, apiUrl, datasend) {
    var data;
    try {
        data = typeof html === "string" ? JSON.parse(html) : html;
    } catch (e) {
        return JSON.stringify({ id: "", title: "", servers: [] });
    }
    
    var movie = data.movie || data.info || data.detail || {};
    var episodes = data.episodes || data.list || [];
    if (!Array.isArray(episodes) && data.servers) episodes = [];
    
    var servers = [];
    if (Array.isArray(episodes)) {
        episodes.forEach(function(ep, epIdx){
            if (!ep) return;
            var sd = ep.server_data || ep.data || ep.links || [];
            var eps = [];
            if (Array.isArray(sd)) {
                sd.forEach(function(e, idx){
                    if (!e) return;
                    var link = e.link_m3u8 || e.link || e.url || e.stream_url || e.m3u8 || "";
                    if (link && String(link).indexOf("http") === 0) {
                        eps.push({
                            name: e.name || e.title || ("Tập " + (e.episode || idx + 1)),
                            slug: e.slug || String(link),
                            thumb: e.thumbnail_vtt || e.thumb || movie.thumb_url || movie.poster_url || "",
                            id: link
                        });
                    } else {
                        var linkEmbed = e.link_embed || e.embed || "";
                        if (linkEmbed && String(linkEmbed).indexOf("http") === 0) {
                            eps.push({
                                name: e.name || e.title || ("Tập " + (e.episode || idx + 1)),
                                slug: e.slug || String(linkEmbed),
                                thumb: e.thumbnail_vtt || e.thumb || movie.thumb_url || movie.poster_url || "",
                                id: linkEmbed
                            });
                        }
                    }
                });
            }
            if (eps.length > 0) {
                servers.push({
                    name: ep.ui_label || ep.server_name || ep.name || ("Server " + (epIdx + 1)),
                    episodes: eps
                });
            }
        });
    }
    
    try {
        var backup = fetchBackupServers(movie);
        addEpisodesFromBackup(servers, backup, "nguonc");
        addEpisodesFromBackup(servers, backup, "phimapi");
        addEpisodesFromBackup(servers, backup, "vicdn");
    } catch (e) {}
    
    function arrToStr(a){
        if (!a) return "";
        if (typeof a === "string") return a;
        if (Array.isArray(a)){
            var out=[];
            for (var i=0;i<a.length;i++){
                if (!a[i]) continue;
                if (typeof a[i] === "string") out.push(a[i]);
                else if (a[i].name) out.push(a[i].name);
                else if (a[i].title) out.push(a[i].title);
            }
            return out.join(", ");
        }
        if (typeof a === "object"){
            if (a.name) return a.name;
        }
        return "";
    }
    
    return JSON.stringify({
        id: movie.slug || data.slug || "",
        title: movie.name || movie.title || movie.origin_name || "",
        posterUrl: movie.poster_url || movie.poster || "",
        backdropUrl: movie.thumb_url || movie.backdrop || movie.poster_url || "",
        description: movie.content || movie.description || movie.overview || "",
        year: movie.year || 0,
        lang: (movie.lang || "") + (movie.quality ? (" | " + movie.quality) : ""),
        duration: movie.time || movie.duration || "",
        country: arrToStr(movie.country),
        genres: arrToStr(movie.category || movie.genres),
        category: arrToStr(movie.category || movie.genres),
        casts: arrToStr(movie.actor || movie.casts || movie.cast),
        director: arrToStr(movie.director),
        status: movie.status || "",
        episode_current: movie.episode_current || "",
        servers: servers
    });
}

function parseDetailResponse(html, apiUrl, datasend) {
    var raw = apiUrl || datasend || "";
    if (!raw) return JSON.stringify({ url: "", isEmbed: false, mimeType: "application/x-mpegURL", headers: {}, subtitles: [] });
    var link = raw.split("|")[0];
    if (link.indexOf("http") !== 0 && raw.indexOf("http") === 0) {
        var p2 = raw.indexOf("|");
        link = p2 >= 0 ? raw.substring(0, p2) : raw;
    }
    
    // Try to resolve streamc embed if needed
    try {
        if (link.indexOf("streamc.xyz") !== -1 && link.indexOf(".m3u8") === -1) {
            var resolved = nguoncResolveToUrl(link);
            if (resolved && resolved.indexOf("http") === 0 && resolved.indexOf(".m3u8") !== -1) {
                link = resolved;
            }
        }
    } catch (e) {}
    
    try {
        if (link.indexOf("player.phimapi.com") !== -1 && link.indexOf(".m3u8") === -1) {
            // keep as is, let player handle or headers
        }
    } catch (e) {}
    
    return JSON.stringify({
        url: link,
        isEmbed: false,
        mimeType: "application/x-mpegURL",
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
