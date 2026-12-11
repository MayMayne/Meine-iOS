/* ═══════════════════════════════════════════════════════════════════════
   FILM4K PLUGIN v3.0 — JSON API (site là SPA React, không có HTML server-side)
   ─────────────────────────────────────────────────────────────────────
   API thật (đã kiểm chứng):
     GET /api/home?page=N[&genre=<vi>][&q=<keyword>]
         → { list:[card], genres:[...], newMovies, newSeries, top, total, page, more }
     GET /api/watch/<slug>
         → { movie:{...,hlsUrl}, episodes:[{season,episode,sources:[{url,label}]}],
             sources:[{url,label}] }
     hlsUrl/sources.url là path "/api/hls/<token>/master.m3u8" → nối với SITE.
   ═══════════════════════════════════════════════════════════════════════ */

function _f4kLog() {
    try { console.log.apply(console, ['[film4k]'].concat([].slice.call(arguments))); } catch(e){}
}
function _f4kWarn() {
    try { console.warn.apply(console, ['[film4k]'].concat([].slice.call(arguments))); } catch(e){}
}

var SITE = "https://film4k.net";
var BASEURL = SITE;
var API = SITE + "/api";
var UA = "Mozilla/5.0 (Linux; Android 13; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";

var HEADERS = {
    "User-Agent": UA,
    "Accept": "application/json, text/plain, */*",
    "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8",
    "Referer": SITE + "/",
    "Origin": SITE
};

function getManifest() {
    return JSON.stringify({
        "id": "film4k",
        "name": "Film4K",
        "version": "3.0",
        "author": "alokillgtv",
        "info": "Film4K — catalog JSON API (phim 4K/HD).",
        BASEURL: SITE,
        "baseUrl": SITE,
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/film4k.png",
        "isEnabled": true,
        "isAdult": false,
        "adblock": false,
        "type": "MOVIE",
        "orientation": "auto",
        "subtitleCat": false,
        "debug": true,
        "playerType": "exoplayer"
    });
}

// ---------- Helpers ----------
function fix(u) {
    if (!u) return "";
    var s = String(u);
    if (/^https?:\/\//i.test(s)) return s;
    if (s.charAt(0) === "/") return SITE + s;
    return SITE + "/" + s;
}

function getJSON(url) {
    try {
        if (typeof httpRequest !== "function") return null;
        var r = httpRequest(url, { method: "GET", headers: HEADERS });
        if (!r || !r.body) { _f4kWarn("no body", url); return null; }
        var txt = String(r.body).replace(/^\uFEFF/, "").trim();
        if (txt.charAt(0) !== "{" && txt.charAt(0) !== "[") { _f4kWarn("not json", url, txt.slice(0, 80)); return null; }
        return JSON.parse(txt);
    } catch (e) { _f4kWarn("getJSON err", e.message, url); return null; }
}

function pickImg(p) {
    if (!p) return "";
    if (typeof p === "string") return p;
    return p.vi || p.en || "";
}

function pickTitle(t) {
    if (!t) return "";
    if (typeof t === "string") return t;
    return t.vi || t.en || "";
}

function qs(params) {
    var parts = [];
    for (var k in params) {
        if (!Object.prototype.hasOwnProperty.call(params, k)) continue;
        if (params[k] === undefined || params[k] === null || params[k] === "") continue;
        parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(String(params[k])));
    }
    return parts.join("&");
}

// Map slug nội bộ -> params API
function slugToParams(slug) {
    var s = String(slug || "").trim();
    var p = {};
    if (!s || s === "home" || s === "all") return p;
    if (s.indexOf("q:") === 0) { p.q = s.substring(2); return p; }
    if (s.indexOf("genre:") === 0) { p.genre = s.substring(6); return p; }
    if (s.indexOf("type:") === 0) { p.type = s.substring(5); return p; }
    if (s.indexOf("sort:") === 0) { p.sort = s.substring(5); return p; }
    return p;
}

// ---------- Menu ----------
var F4K_GENRES = [
    "Action & Adventure", "Chương Trình Truyền Hình", "Kids",
    "Phim Bí Ẩn", "Phim Chiến Tranh", "Phim Chính Kịch", "Phim Gia Đình",
    "Phim Giả Tượng", "Phim Gây Cấn", "Phim Hoạt Hình", "Phim Hài",
    "Phim Hành Động", "Phim Hình Sự", "Phim Khoa Học Viễn Tưởng",
    "Phim Kinh Dị", "Phim Lãng Mạn", "Phim Lịch Sử", "Phim Miền Tây",
    "Phim Nhạc", "Phim Phiêu Lưu", "Phim Tài Liệu", "Reality",
    "Sci-Fi & Fantasy", "Soap", "Talk", "War & Politics"
];

function getHomeSections() {
    return JSON.stringify([
        { slug: "home", title: "Phim Mới Cập Nhật", type: "Grid" },
        { slug: "type:movie", title: "Phim Lẻ", type: "Horizontal" },
        { slug: "type:tv", title: "Phim Bộ", type: "Horizontal" },
        { slug: "genre:Phim Hành Động", title: "Hành Động", type: "Horizontal" },
        { slug: "genre:Phim Khoa Học Viễn Tưởng", title: "Viễn Tưởng", type: "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    var arr = [
        { name: "Phim Mới", slug: "home" },
        { name: "Phim Lẻ", slug: "type:movie" },
        { name: "Phim Bộ", slug: "type:tv" }
    ];
    for (var i = 0; i < F4K_GENRES.length; i++) {
        arr.push({ name: F4K_GENRES[i], slug: "genre:" + F4K_GENRES[i] });
    }
    return JSON.stringify(arr);
}

function getFilterConfig() {
    return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

function getLISTmenu() {
    var arr = [
        { link: "home", name: "Phim Mới" },
        { link: "type:movie", name: "Phim Lẻ" },
        { link: "type:tv", name: "Phim Bộ" }
    ];
    for (var i = 0; i < F4K_GENRES.length; i++) {
        arr.push({ link: "genre:" + F4K_GENRES[i], name: F4K_GENRES[i] });
    }
    return JSON.stringify(arr);
}

function catelist() { return getLISTmenu(); }

// ---------- List ----------
function buildListUrl(slug, page) {
    var params = slugToParams(slug);
    params.page = page || 1;
    return API + "/home?" + qs(params);
}

function getUrlList(slug, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
    var target = String(slug || "home");
    // Nếu filters.category do app truyền vào
    try {
        var f = JSON.parse(filtersJson || "{}");
        if (f.category) {
            var c = Array.isArray(f.category) ? (f.category[0] && (f.category[0].slug || f.category[0])) : f.category;
            if (c) target = String(c);
        }
    } catch (e) {}
    var url = buildListUrl(target, page);
    _f4kLog("list slug=" + target + " page=" + page + " -> " + url);
    return url;
}

function getUrlSearch(keyword, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
    var url = API + "/home?" + qs({ q: keyword || "", page: page });
    _f4kLog("search q=" + keyword + " p=" + page + " -> " + url);
    return url;
}

function cardFromItem(it) {
    if (!it || !it.slug) return null;
    // poster là object {en, vi}; backdrop là string
    var poster = pickImg(it.poster) || pickImg(it.backdrop);
    var backdrop = pickImg(it.backdrop) || poster;
    var res = it.maxRes || (it.maxHeight ? (it.maxHeight + "p") : "");
    return {
        id: it.slug,
        title: pickTitle(it.title),
        posterUrl: poster,
        backdropUrl: backdrop,
        year: it.year || "",
        quality: res,
        episode_current: it.mediaType === "tv" ? "Phim bộ" : "Phim lẻ",
        lang: it.viSubs ? "Vietsub" : (it.viDub ? "Thuyết Minh" : "")
    };
}

function parseListFromJson(j, url) {
    var list = (j && j.list) || [];
    var items = [];
    for (var i = 0; i < list.length; i++) {
        var c = cardFromItem(list[i]);
        if (c) items.push(c);
    }
    var page = parseInt(j && j.page, 10) || 1;
    var total = parseInt(j && j.total, 10) || 0;
    var per = items.length || 24;
    var totalPages = total > 0 ? Math.ceil(total / 24) : (j && j.more ? page + 1 : page);
    _f4kLog("list items=" + items.length + " total=" + total + " page=" + page + "/" + totalPages);
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page, totalPages: Math.max(page, totalPages), totalItems: total, itemsPerPage: 24 }
    });
}

function parseListResponse(raw, url) {
    try {
        var j = null;
        try { j = JSON.parse(String(raw || "")); } catch (e) { j = getJSON(String(url || "").split("|")[0]); }
        if (!j) { _f4kWarn("parseList no json"); return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } }); }
        return parseListFromJson(j, url);
    } catch (e) {
        _f4kWarn("parseList err", e.message);
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(raw, url) { return parseListResponse(raw, url); }

// ---------- Detail ----------
function getUrlDetail(slug) {
    var s = String(slug || "").split("|")[0];
    if (/^https?:\/\//i.test(s) && s.indexOf("/api/watch/") > -1) return s;
    var clean = s.replace(/^.*\/api\/watch\//, "").replace(/^.*\//, "").replace(/[?#].*$/, "");
    var url = API + "/watch/" + encodeURIComponent(clean);
    _f4kLog("detail url=" + url);
    return url;
}

function episodesFromWatch(watch) {
    var out = [];
    var eps = (watch && watch.episodes) || [];
    if (eps.length) {
        for (var i = 0; i < eps.length; i++) {
            var ep = eps[i];
            var srcs = ep.sources || [];
            if (!srcs.length) continue;
            var epName = ep.title || ("Tập " + (ep.episode || (i + 1)));
            var ids = [];
            for (var k = 0; k < srcs.length; k++) {
                var u = fix(srcs[k].url);
                if (u) ids.push({ name: srcs[k].label || ("Server " + (k + 1)), url: u });
            }
            if (!ids.length) continue;
            out.push({
                id: ids[0].url,
                name: epName,
                slug: "s" + (ep.season || 1) + "-ep" + (ep.episode || (i + 1)),
                ids: ids
            });
        }
    }
    if (!out.length) {
        // Phim lẻ: dùng sources hoặc hlsUrl
        var movie = (watch && watch.movie) || {};
        var single = (watch && watch.sources) || [];
        var urls = [];
        for (var s = 0; s < single.length; s++) {
            var su = fix(single[s].url);
            if (su) urls.push({ name: single[s].label || ("Server " + (s + 1)), url: su });
        }
        if (!urls.length && movie.hlsUrl) urls.push({ name: "Server 1", url: fix(movie.hlsUrl) });
        if (urls.length) {
            out.push({ id: urls[0].url, name: "Full", slug: "full", ids: urls });
        }
    }
    return out;
}

function parseMovieDetail(raw, url) {
    try {
        var j = null;
        try { j = JSON.parse(String(raw || "")); } catch (e) { j = getJSON(String(url || "").split("|")[0]); }
        if (!j || !j.movie) { _f4kWarn("detail no movie"); return JSON.stringify({ id: "", title: "", servers: [] }); }
        var m = j.movie;
        var episodes = episodesFromWatch(j);
        var servers = episodes.length ? [{ name: "Film4K", episodes: episodes }] : [];
        var title = pickTitle(m.title);
        _f4kLog("detail slug=" + m.slug + " title=" + title + " eps=" + episodes.length);
        return JSON.stringify({
            id: m.slug || "",
            title: title,
            originName: (m.title && m.title.en) || title,
            posterUrl: pickImg(m.poster) || pickImg(m.backdrop),
            backdropUrl: pickImg(m.backdrop) || pickImg(m.poster),
            description: (m.overview && m.overview.vi) || "",
            year: m.year || "",
            rating: m.score || "",
            quality: m.maxRes || (m.maxHeight ? (m.maxHeight + "p") : ""),
            category: (m.genres && m.genres.vi && m.genres.vi.join(", ")) || "",
            country: (m.country && m.country.vi) || "",
            type: m.mediaType === "tv" ? "series" : "single",
            servers: servers
        });
    } catch (e) {
        _f4kWarn("parseMovieDetail err", e.message);
        return JSON.stringify({ id: "", title: "", servers: [] });
    }
}

// ---------- Stream ----------
function parseDetailResponse(raw, url, datasend) {
    try {
        var target = String(url || "").split("|")[0];
        // Nếu là URL hls trực tiếp thì trả luôn
        if (/\.m3u8([?#]|$)/i.test(target)) {
            return JSON.stringify({
                url: target,
                mimeType: "application/x-mpegURL",
                isEmbed: false,
                headers: { "User-Agent": UA, "Referer": SITE + "/", "Origin": SITE },
                subtitles: []
            });
        }
        // Nếu là /api/watch/<slug> -> lấy hlsUrl
        var j = null;
        try { j = JSON.parse(String(raw || "")); } catch (e) { j = getJSON(target); }
        if (j) {
            var m = j.movie || {};
            var hls = m.hlsUrl || "";
            if (!hls) {
                var srcs = j.sources || [];
                if (srcs.length) hls = srcs[0].url || "";
            }
            if (!hls) {
                var eps = j.episodes || [];
                if (eps.length && eps[0].sources && eps[0].sources.length) hls = eps[0].sources[0].url;
            }
            if (hls) {
                var full = fix(hls);
                _f4kLog("stream hls=" + full.slice(0, 120));
                return JSON.stringify({
                    url: full,
                    mimeType: "application/x-mpegURL",
                    isEmbed: false,
                    headers: { "User-Agent": UA, "Referer": SITE + "/", "Origin": SITE },
                    subtitles: []
                });
            }
        }
        _f4kWarn("stream no hls url=" + target);
    } catch (e) {
        _f4kWarn("parseDetailResponse err", e.message);
    }
    return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
}

// ---------- Categories (tĩnh) ----------
function getUrlCategories() { return API + "/home"; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCategoriesResponse() { return getPrimaryCategories(); }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }

function buildMenu(menuStr, type) {
    var menuArray = [];
    try { menuArray = JSON.parse(menuStr); } catch (e) { return []; }
    var menulist = [];
    if (!Array.isArray(menuArray)) return menulist;
    var typeStr = type !== undefined ? String(type).trim() : undefined;
    for (var i = 0; i < menuArray.length; i++) {
        var item = menuArray[i];
        if (!item) continue;
        var link = item.link ? String(item.link).trim() : "";
        var name = item.name ? String(item.name).trim() : "";
        if (!link || !name) continue;
        if (typeStr === "false") menulist.push({ slug: link, title: name, type: "Horizontal" });
        else if (typeStr === "true") menulist.push({ slug: link, title: name, type: "Grid" });
        else menulist.push({ slug: link, name: name });
    }
    return menulist;
}
