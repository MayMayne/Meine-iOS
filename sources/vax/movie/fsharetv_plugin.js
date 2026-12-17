// ========================================================
// FSHARETV VAAPP PLUGIN
// Chuyển hoá từ CloudStream FshareTV.cs3 (recloudstream.FshareTVProvider)
// Site: https://fsharetv.com (HTML) | API: /api/file/{id}/source?type=watch
// Nguồn phát: MP4 (/api/media/... → redirect vycdn.sbs) | Sub: subpanda.com
// ========================================================

var FS_BASE = "https://fsharetv.com";
var FS_SUB_API = "https://subpanda.com/api";
var FS_UA = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36";
var FS_MAX_SUB_PER_LANG = 3;

function fsLog(msg) {
    try { console.log("[FshareTV] " + msg); } catch (e) {}
}

function getManifest() {
    return JSON.stringify({
        id: "fsharetv",
        name: "FshareTV",
        version: "1.0.2",
        author: "alokillgtv",
        description: "Kho phim FshareTV, học ngoại ngữ qua phim (Vietsub/Engsub)",
        baseUrl: FS_BASE,
        imageReferer: FS_BASE + "/",
        iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/fsharetv.png",
        isEnabled: true,
        isAdult: false,
        type: "MOVIE",
        playerType: "exoplayer",
        subtitleCat: false,
        adblock: true,
        debug: true
    });
}

// ========================================================
// HELPERS
// ========================================================

function fsHeaders(referer) {
    return {
        "User-Agent": FS_UA,
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7",
        "Referer": referer || (FS_BASE + "/")
    };
}

function fsAjaxHeaders(referer) {
    return {
        "User-Agent": FS_UA,
        "Accept": "application/json, text/plain, */*",
        "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8",
        "X-Requested-With": "XMLHttpRequest",
        "Referer": referer || (FS_BASE + "/")
    };
}

function fsGet(url, ajax, referer, timeoutMs) {
    if (typeof httpRequest !== "function") return "";
    try {
        var r = httpRequest(url, {
            method: "GET",
            headers: ajax ? fsAjaxHeaders(referer) : fsHeaders(referer),
            timeout: timeoutMs || 7000
        });
        if (r && (r.isSuccessful || r.ok) && r.body) return String(r.body);
        fsLog("get fail " + url.slice(0, 100) + " status=" + (r && (r.status || r.statusCode)));
    } catch (e) { fsLog("get err: " + e.message); }
    return "";
}

function fsJson(raw) {
    try { return JSON.parse(String(raw || "{}")); } catch (e) { return {}; }
}

// Goi URL qua worker proxy: encode full URL (worker decode 1 lan, giu nguyen
// '+','/' trong fileId). Tranh Cloudflare chan va engine re-encode lam hong.
var FS_WORKER = "https://streamfile.alokillgtv04.workers.dev/proxy";
function fsWorkerGet(url, referer) {
    if (typeof httpRequest !== "function") return "";
    var w = FS_WORKER
        + "?url=" + encodeURIComponent(url)
        + "&referer=" + encodeURIComponent(referer || (FS_BASE + "/"))
        + "&origin=" + encodeURIComponent(FS_BASE)
        + "&ua=" + encodeURIComponent(FS_UA);
    try {
        var r = httpRequest(w, { method: "GET", timeout: 7000 });
        if (r && (r.isSuccessful || r.ok) && r.body) return String(r.body);
        fsLog("worker get fail " + url.slice(0, 90) + " status=" + (r && r.status));
    } catch (e) { fsLog("worker get err: " + e.message); }
    return "";
}

function fsProbeUrl(url, referer) {
    if (!url || typeof httpRequest !== "function") return 0;
    try {
        var r = httpRequest(url, {
            method: "GET",
            headers: {
                "User-Agent": FS_UA,
                "Referer": referer || (FS_BASE + "/"),
                "Origin": FS_BASE,
                "Range": "bytes=0-0"
            },
            timeout: 4000
        });
        return Number(r && (r.status || r.statusCode)) || 0;
    } catch (e) {
        fsLog("probe err: " + e.message);
        return 0;
    }
}

// /api/media/... trả 302 sang CDN (vhcdn.sbs/pwmail.cloud/...). CDN bắt buộc
// Referer fsharetv.com. ExoPlayer mất Referer khi bị redirect cross-domain →
// hỏng/seek lỗi. Dùng GET manual-redirect để lấy Location = URL CDN cuối, rồi
// trả { url, status } (nếu đã follow thì kèm status luôn).
function fsResolvePlayable(url, referer) {
    if (!url) return { url: url, status: 0 };
    if (!/^https?:\/\/fsharetv\.com\/api\/media\//i.test(url)) return { url: url, status: 0 };
    var ref = referer || (FS_BASE + "/");
    if (typeof httpRequest === "function") {
        try {
            var gr = httpRequest(url, {
                method: "GET",
                redirect: "manual",
                noRedirect: true,
                headers: {
                    "User-Agent": FS_UA,
                    "Referer": ref,
                    "Origin": FS_BASE,
                    "Range": "bytes=0-0"
                },
                timeout: 4000
            });
            var loc = "";
            if (gr && gr.headers) {
                loc = gr.headers["Location"] || gr.headers["location"] || "";
            }
            var resolved = loc || ((gr && (gr.finalUrl || gr.url)) ? String(gr.finalUrl || gr.url) : "");
            if (resolved && /^https?:\/\//i.test(resolved) && !/^https?:\/\/fsharetv\.com\/api\/media\//i.test(resolved)) {
                fsLog("resolved CDN: " + resolved.slice(0, 90));
                return { url: resolved, status: loc ? 0 : (Number(gr && (gr.status || gr.statusCode)) || 0) };
            }
        } catch (eG) {
            fsLog("GET range resolve err: " + eG.message);
        }
        try {
            var grFollow = httpRequest(url, {
                method: "GET",
                headers: {
                    "User-Agent": FS_UA,
                    "Referer": ref,
                    "Origin": FS_BASE,
                    "Range": "bytes=0-0"
                },
                timeout: 4000
            });
            var resolved2 = (grFollow && (grFollow.finalUrl || grFollow.url)) ? String(grFollow.finalUrl || grFollow.url) : "";
            var st2 = Number(grFollow && (grFollow.status || grFollow.statusCode)) || 0;
            if (resolved2 && /^https?:\/\//i.test(resolved2) && !/^https?:\/\/fsharetv\.com\/api\/media\//i.test(resolved2)) {
                fsLog("resolved CDN (follow): " + resolved2.slice(0, 90) + " status=" + st2);
                return { url: resolved2, status: st2 };
            }
            return { url: url, status: st2 };
        } catch (eF) {}
    }
    return { url: url, status: 0 };
}

function fsAbs(u) {
    var s = String(u || "").trim();
    if (!s) return "";
    if (/^https?:\/\//i.test(s)) return s;
    if (s.charAt(0) === "/") return FS_BASE + s;
    return FS_BASE + "/" + s;
}

function fsUnescape(s) {
    return String(s || "")
        .replace(/&#(\d+);/g, function (m, n) {
            var c = parseInt(n, 10);
            return (c > 0 && c <= 0xFFFF) ? String.fromCharCode(c) : "";
        })
        .replace(/&#x([0-9a-f]+);/gi, function (m, n) {
            var c = parseInt(n, 16);
            return (c > 0 && c <= 0xFFFF) ? String.fromCharCode(c) : "";
        })
        .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
        .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, " ")
        .replace(/&#11088;/g, "").replace(/&#128155;/g, "");
}

function fsText(s) {
    return fsUnescape(String(s || "").replace(/<[^>]*>/g, " ")).replace(/\s+/g, " ").trim();
}

function fsPage(filtersJson) {
    try {
        var f = filtersJson && typeof filtersJson === "object" ? filtersJson : fsJson(filtersJson || "{}");
        var p = parseInt(f.page, 10) || parseInt(f.pageNumber, 10) || 1;
        return p > 0 ? p : 1;
    } catch (e) { return 1; }
}

// ========================================================
// MENU
// ========================================================

var FS_SECTIONS = [
    ["/category/new", "Phim mới up"],
    ["/filter?genre=&country=&year=&sort_by=imdb_votes&sub=&year_range=", "Xem nhiều (IMDb)"],
    ["/category/old", "Phim xưa"],
    ["/category/animation", "Hoạt hình"],
    ["/category/unsub", "Phim chưa dịch"],
    ["/category/edu", "Học tiếng Anh"],
    ["/category/Action", "Hành động"],
    ["/category/Adventure", "Phiêu lưu"],
    ["/category/Comedy", "Hài kịch"],
    ["/category/Crime", "Tội phạm"],
    ["/category/Drama", "Kịch tính"],
    ["/category/Family", "Gia đình"],
    ["/category/Horror", "Kinh dị"],
    ["/category/Mystery", "Bí ẩn"],
    ["/category/Romance", "Lãng mạn"],
    ["/category/Thriller", "Giật gân"],
    ["/category/War", "Chiến tranh"],
    ["/category/Western", "Viễn tây"],
    ["/category/Documentary", "Phóng sự"],
    ["/category/Music", "Âm nhạc"],
    ["/category/History", "Lịch sử"],
    ["/category/USA", "Mỹ"],
    ["/category/UK", "Anh"],
    ["/category/France", "Pháp"],
    ["/category/Japan", "Nhật Bản"],
    ["/category/South%20Korea", "Hàn Quốc"],
    ["/category/China", "Trung Quốc"],
    ["/category/Thailand", "Thái Lan"]
];

function getHomeSections() {
    return JSON.stringify([
        { slug: "/filter?genre=&country=&year=&sort_by=imdb_votes&sub=&year_range=", title: "Xem nhiều (IMDb)", type: "Horizontal" },
         { slug: "/category/new", title: "Phim mới up", type: "Grid" }
    ]);
}

function getPrimaryCategories() {
    var out = [];
    for (var i = 0; i < FS_SECTIONS.length; i++) {
        out.push({ name: FS_SECTIONS[i][1], slug: FS_SECTIONS[i][0] });
    }
    return JSON.stringify(out);
}

function getFilterConfig() { return JSON.stringify({}); }
function getUrlCategories() { return FS_BASE; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCategoriesResponse() { return getPrimaryCategories(); }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }

function getUrlList(slug, filtersJson) {
    var path = String(slug || "/category/new").trim();
    if (!path || path === "home" || path === "phim-moi" || path === "all") {
        path = "/category/new";
    } else if (!/^https?:\/\//i.test(path) && path.charAt(0) !== "/") {
        path = "/" + path;
    }
    var base = /^https?:\/\//i.test(path) ? path : (FS_BASE + path);
    var page = fsPage(filtersJson);
    if (page <= 1) return base;
    var clean = base.replace(/([?&])page=\d+/i, "").replace(/[?&]$/, "");
    var sep = clean.indexOf("?") > -1 ? "&" : "?";
    return clean + sep + "page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
    var page = fsPage(filtersJson);
    var base = FS_BASE + "/search?q=" + encodeURIComponent(String(keyword || ""));
    return page > 1 ? base + "&page=" + page : base;
}

function getUrlDetail(slug) {
    var s = String(slug || "").trim();
    if (!s) return "";
    if (s.indexOf("http") === 0) return s;
    if (s.charAt(0) === "/") return FS_BASE + s;
    return FS_BASE + "/movie/" + s;
}

// ========================================================
// LIST PARSE
// ========================================================

function fsCardFromHtml(block) {
    var hrefM = block.match(/<a\b[^>]*href="(\/movie\/[^"]+)"/i);
    if (!hrefM) return null;
    var href = hrefM[1];
    var imgM = block.match(/<img\b[^>]*>/i);
    var poster = "";
    var alt = "";
    if (imgM) {
        var tag = imgM[0];
        var srcM = tag.match(/\bsrc="([^"]+)"/i) || tag.match(/\bdata-src="([^"]+)"/i);
        if (srcM) poster = srcM[1];
        var altM = tag.match(/\balt="([^"]*)"/i);
        if (altM) alt = fsUnescape(altM[1]);
    }
    if (!poster) {
        var onM = block.match(/onerror\s*=\s*"[^"]*this\.src\s*=\s*'([^']+)'/i);
        if (onM) poster = onM[1];
    }
    var titleM = block.match(/<b(?:\s[^>]*)?>([\s\S]*?)<\/b>/i);
    var title = titleM ? fsText(titleM[1]) : alt;
    if (!title) title = alt;
    var yearM = title.match(/\((\d{4})\)\s*$/);
    var year = yearM ? yearM[1] : "";
    var cleanTitle = title.replace(/\s*\(\d{4}\)\s*$/, "").trim();
    console.log(cleanTitle + ":\n" + poster)
    return {
        id: href,
        title: cleanTitle || alt,
        posterUrl: poster,
        backdropUrl: poster,
        description: "",
        quality: "",
        year: year || "",
        lang: "Vietsub"
    };
}

function parseListResponse(raw, url) {
    try {
        var html = String(raw || "");
        var re = /<div class="column[^"]*movie-item"[^>]*>([\s\S]*?)(?=<div class="column[^"]*movie-item"|<footer|<\/main|$)/gi;
        var items = [];
        var seen = {};
        var m;
        while ((m = re.exec(html)) !== null) {
            var card = fsCardFromHtml(m[1]);
            if (!card || seen[card.id]) continue;
            seen[card.id] = true;
            items.push(card);
        }
        // Total pages từ link phân trang
        var pages = 1;
        var pm = html.match(/[?&]page=(\d+)/g);
        if (pm) {
            for (var i = 0; i < pm.length; i++) {
                var n = parseInt(pm[i].replace(/.*page=/, ""), 10);
                if (n > pages) pages = n;
            }
        }
        var cur = 1;
        var cm = String(url || "").match(/[?&]page=(\d+)/);
        if (cm) cur = parseInt(cm[1], 10) || 1;
        fsLog("list " + cur + "/" + pages + " items=" + items.length);
        return JSON.stringify({
            items: items,
            pagination: { currentPage: cur, totalPages: pages }
        });
    } catch (e) {
        fsLog("parseList err: " + e.message);
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(raw, url) {
    return parseListResponse(raw, url);
}

// ========================================================
// DETAIL
// ========================================================

function parseMovieDetail(raw, url) {
    try {
        var html = String(raw || "");
        if (!html || html.length < 200) {
            fsLog("detail rỗng, fetch " + url);
            html = fsGet(getUrlDetail(url));
        }
        if (!html) return JSON.stringify({ id: "", title: "", servers: [] });

        var title = "";
        var tm = html.match(/<span[^>]*id="movie-title"[^>]*>([\s\S]*?)<\/span>/i);
        if (tm) title = fsText(tm[1]);
        if (!title) {
            tm = html.match(/<meta property="og:title" content="([^"]*)"/i);
            if (tm) title = fsUnescape(tm[1]).split(" - ")[0].trim();
        }
        if (!title) {
            tm = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
            if (tm) title = fsText(tm[1]);
        }

        var year = "";
        var ym = html.match(/id="movie-year"[^>]*>([^<]*)</i);
        if (ym) year = fsText(ym[1]);

        var poster = "";
        var pm = html.match(/<meta property="og:image" content="([^"]*)"/i)
            || html.match(/<div[^>]*id="left-panel"[^>]*>[\s\S]*?<img[^>]*(?:src|data-src)="([^"]+)"/i);
        if (pm) poster = pm[1];

        var desc = "";
        var dm = html.match(/<p itemprop="text">([\s\S]*?)<\/p>/i);
        if (dm) desc = fsText(dm[1]);

        var genres = [];
        var gm = html.match(/itemprop="genre"[^>]*>([^<]*)</i);
        if (gm) genres = fsText(gm[1]);
        else {
            var gAll = html.match(/<div itemprop="keywords">([\s\S]*?)<\/div>/i);
            if (gAll) genres = (gAll[1].match(/>[^<]+</g) || []).map(fsText).filter(Boolean).join(", ");
        }

        var imdb = "";
        var im = html.match(/id="imdb-id" value="([^"]*)"/i);
        if (im) imdb = im[1];

        // Lấy file id + trailer để resolve stream
        var fileM = html.match(/Movie\.setSource\(\s*'([^']+)'\s*,\s*(\d+)\s*,\s*"([^"]+)"/i);
        var subM = html.match(/Subtitle\.init\(\s*'([^']+)'/i);
        var trailerM = html.match(/id="trailer" value="([^"]*)"/i);

        var slug = String(url || "").replace(/^.*\/movie\//, "").replace(/[?#].*$/, "");
        var ds = {
            slug: slug,
            imdb: imdb,
            fileId: fileM ? fileM[1] : "",
            trailer: trailerM ? trailerM[1] : "",
            type: fileM ? fileM[3] : "watch",
            subId: subM ? subM[1] : ""
        };

        var epName = "Xem phim (" + (year || "HD") + ")";
        var episodes = [{
            id: FS_BASE + "/movie/" + slug,
            slug: "full",
            name: epName,
            datasend: JSON.stringify(ds),
            thumb: poster
        }];

        fsLog("detail " + slug + " | imdb=" + imdb + " file=" + (ds.fileId ? "yes" : "no") + " title=" + title);
        return JSON.stringify({
            id: slug,
            title: title || slug,
            posterUrl: poster,
            backdropUrl: poster,
            description: desc,
            quality: "HD",
            year: year || "",
            status: "",
            lang: "Vietsub",
            category: genres,
            servers: [{ name: "FshareTV", episodes: episodes }]
        });
    } catch (e) {
        fsLog("parseMovieDetail err: " + e.message);
        return JSON.stringify({ id: "", title: "", servers: [] });
    }
}

// ========================================================
// STREAM
// ========================================================

function fsQualityLabel(q) {
    var v = parseInt(q, 10) || 0;
    if (v >= 2160) return "4K";
    if (v >= 1080) return "1080p";
    if (v >= 720) return "720p";
    if (v >= 480) return "480p";
    return "Auto";
}

// Lấy subtitles từ subpanda theo imdb (ưu tiên vi, bỏ qua en nếu vi đã có)
function fsFetchSubtitles(imdb) {
    var out = [];
    if (!imdb || !/^tt\d+/i.test(imdb)) return out;
    var langs = [["vi", "Vietnamese", "Vietsub"], ["en", "English", "English"]];
    for (var li = 0; li < langs.length; li++) {
        var code = langs[li][0];
        var langName = langs[li][1];
        var label = langs[li][2];
        try {
            var url = FS_SUB_API + "/movie/" + encodeURIComponent(imdb) + "/subtitles?lang=" + code + "&source=open_subtitles";
            var body = fsGet(url, true, "https://subpanda.com/", 3000);
            var j = fsJson(body);
            var subs = (j.data && j.data.subtitles) || [];
            subs.sort(function (a, b) { return (b.score || 0) - (a.score || 0); });
            var taken = 0;
            for (var i = 0; i < subs.length && taken < FS_MAX_SUB_PER_LANG; i++) {
                var s = subs[i] || {};
                var dl = s.download_link || "";
                if (!dl) continue;
                var name = s.language_name || langName;
                var file = s.file_name || "";
                var dlUrl = dl.indexOf("?") > -1 ? dl.replace(/([?&])dl=0\b/, "$1dl=1") : (dl + "?dl=1");
                out.push({
                    lang: code,
                    language: code,
                    label: label + " · " + (file ? file.slice(0, 40) : (s.title || "")).trim(),
                    url: dlUrl
                });
                taken++;
            }
            fsLog("subs " + code + " = " + taken);
            if (code === "vi" && taken > 0) break;
        } catch (e) { fsLog("subs " + code + " err: " + e.message); }
    }
    return out;
}

function fsParseQuality(s) {
    if (!s) return 0;
    var q = parseInt(s.quality, 10);
    if (isFinite(q) && q > 0) return q;
    var lbl = String(s.label || "").replace(/\D/g, "");
    var ql = parseInt(lbl, 10);
    return (isFinite(ql) && ql > 0) ? ql : 0;
}

function parseDetailResponse(raw, url, datasend) {
    try {
        var d = datasend;
        if (typeof d === "string") { try { d = JSON.parse(d); } catch (e) { d = null; } }
        if (!d || typeof d !== "object") d = {};

        // Nếu thiếu datasend → fetch lại trang detail
        if (!d.fileId) {
            var pageUrl = getUrlDetail(url);
            var html = fsGet(pageUrl);
            var fm = html.match(/Movie\.setSource\(\s*'([^']+)'\s*,\s*(\d+)\s*,\s*"([^"]+)"/i);
            var tm = html.match(/id="trailer" value="([^"]*)"/i);
            var im = html.match(/id="imdb-id" value="([^"]*)"/i);
            if (fm) {
                d.fileId = fm[1];
                d.type = "watch";
                d.trailer = tm ? tm[1] : "";
            }
            if (im) d.imdb = im[1];
            d.slug = d.slug || String(url || "").replace(/^.*\/movie\//, "").replace(/[?#].*$/, "");
        }

        if (!d.fileId) throw new Error("Không tìm được file id");

        // fileId chứa base64 (+ / =) → giữ nguyên (KHÔNG encode); bọc qua worker để
        // tránh Cloudflare chặn và tránh engine re-encode làm hỏng dấu '+'.
        var apiUrl = FS_BASE + "/api/file/" + d.fileId + "/source?trailer="
            + encodeURIComponent(d.trailer || "") + "&type=watch";
        var apiReferer = FS_BASE + "/movie/" + (d.slug || "");
        var streamReferer = FS_BASE + "/";
        var body = fsGet(apiUrl, true, apiReferer) || fsWorkerGet(apiUrl, apiReferer);
        var j = fsJson(body);
        var file = (j.data && j.data.file) || {};
        var sources = file.sources || [];
        if (!sources.length) throw new Error("API không trả nguồn phát");

        // Lọc nguồn thật (bỏ youtube trailer) và sắp xếp chất lượng giảm dần (1080 -> 720 -> 480 -> 360)
        var candidates = [];
        for (var i = 0; i < sources.length; i++) {
            var s = sources[i] || {};
            if (!s.src || /youtube\.com|video\/youtube/i.test(String(s.type) + s.src)) continue;
            candidates.push(s);
        }
        if (!candidates.length) throw new Error("Chỉ có trailer, không có nguồn phim");
        candidates.sort(function (a, b) { return fsParseQuality(b) - fsParseQuality(a); });

        var subs = null;
        function _parseSubpanda(body, code, langName, label) {
            var list = [];
            if (!body) return list;
            try {
                var sj = fsJson(body);
                var items = (sj.data && sj.data.subtitles) || [];
                items.sort(function (a, b) { return (b.score || 0) - (a.score || 0); });
                for (var si = 0; si < items.length && list.length < FS_MAX_SUB_PER_LANG; si++) {
                    var s = items[si] || {};
                    var dl = s.download_link || "";
                    if (!dl) continue;
                    var f = s.file_name || "";
                    var dlUrl = dl.indexOf("?") > -1 ? dl.replace(/([?&])dl=0\b/, "$1dl=1") : (dl + "?dl=1");
                    list.push({
                        lang: code,
                        language: code,
                        label: label + " · " + (f ? f.slice(0, 40) : (s.title || "")).trim(),
                        url: dlUrl
                    });
                }
            } catch (eSp) {}
            return list;
        }

        // Resolve mirrors + subtitles song song qua fetchAll (giảm số RTT tuần tự)
        var picked = null;
        var firstResolved = null;
        var seenUrls = {};
        var mirrors = [];
        var maxCands = Math.min(candidates.length, 6);
        if (typeof fetchAll === "function") {
            try {
                var batch1 = [];
                var rangeHdrs = {
                    "User-Agent": FS_UA,
                    "Referer": streamReferer,
                    "Origin": FS_BASE,
                    "Range": "bytes=0-0"
                };
                for (var b1 = 0; b1 < maxCands; b1++) {
                    var ru = fsAbs(candidates[b1].src);
                    batch1.push({
                        url: ru,
                        method: "GET",
                        redirect: "manual",
                        noRedirect: true,
                        headers: rangeHdrs,
                        timeout: 4000
                    });
                }
                var subViIdx = -1;
                var subEnUrl = "";
                if (d.imdb && /^tt\d+/i.test(d.imdb)) {
                    subViIdx = batch1.length;
                    batch1.push({
                        url: FS_SUB_API + "/movie/" + encodeURIComponent(d.imdb) + "/subtitles?lang=vi&source=open_subtitles",
                        method: "GET",
                        headers: fsAjaxHeaders("https://subpanda.com/"),
                        timeout: 3500
                    });
                    subEnUrl = FS_SUB_API + "/movie/" + encodeURIComponent(d.imdb) + "/subtitles?lang=en&source=open_subtitles";
                }
                var res1 = fetchAll(batch1) || [];
                var resolvedList = [];
                var probeIndices = [];
                var probeReqs = [];
                for (var c1 = 0; c1 < maxCands; c1++) {
                    var rawU = fsAbs(candidates[c1].src);
                    var r1 = res1[c1];
                    var loc = (r1 && r1.headers) ? (r1.headers["Location"] || r1.headers["location"] || "") : "";
                    var finalU = loc || ((r1 && (r1.finalUrl || r1.url)) ? String(r1.finalUrl || r1.url) : rawU);
                    if (!/^https?:\/\//i.test(finalU)) finalU = rawU;
                    var st1 = loc ? 0 : (Number(r1 && (r1.status || r1.statusCode)) || 0);
                    if (/^https?:\/\/fsharetv\.com\/api\/media\//i.test(finalU)) st1 = 0;
                    resolvedList.push({ url: finalU, status: st1, cand: candidates[c1] });
                    if (st1 !== 200 && st1 !== 206 && st1 < 400) {
                        probeIndices.push(c1);
                        probeReqs.push({ url: finalU, method: "GET", headers: rangeHdrs, timeout: 3500 });
                    }
                }
                var subEnIdx2 = -1;
                if (subViIdx >= 0) {
                    var viBody = (res1[subViIdx] && (res1[subViIdx].isSuccessful || res1[subViIdx].ok)) ? String(res1[subViIdx].body || "") : "";
                    subs = _parseSubpanda(viBody, "vi", "Vietnamese", "Vietsub");
                    if (!subs.length && subEnUrl) {
                        subEnIdx2 = probeReqs.length;
                        probeReqs.push({ url: subEnUrl, method: "GET", headers: fsAjaxHeaders("https://subpanda.com/"), timeout: 3500 });
                    }
                }
                if (probeReqs.length > 0) {
                    var res2 = fetchAll(probeReqs) || [];
                    for (var p2 = 0; p2 < probeIndices.length; p2++) {
                        var pr = res2[p2];
                        var item = resolvedList[probeIndices[p2]];
                        var pf = (pr && (pr.finalUrl || pr.url)) ? String(pr.finalUrl || pr.url) : "";
                        if (pf && /^https?:\/\//i.test(pf) && !/^https?:\/\/fsharetv\.com\/api\/media\//i.test(pf)) item.url = pf;
                        item.status = Number(pr && (pr.status || pr.statusCode)) || 0;
                    }
                    if (subEnIdx2 >= 0 && res2[subEnIdx2] && (res2[subEnIdx2].isSuccessful || res2[subEnIdx2].ok)) {
                        subs = _parseSubpanda(String(res2[subEnIdx2].body || ""), "en", "English", "English");
                    }
                }
                for (var k1 = 0; k1 < resolvedList.length; k1++) {
                    var rl = resolvedList[k1];
                    fsLog("probe " + fsQualityLabel(fsParseQuality(rl.cand)) + " status=" + rl.status + " url=" + rl.url.slice(0, 80));
                    if (!firstResolved) firstResolved = { url: rl.url, cand: rl.cand };
                    if ((rl.status === 200 || rl.status === 206) && !picked) {
                        picked = { url: rl.url, cand: rl.cand };
                        seenUrls[rl.url] = true;
                        for (var rj = 0; rj < resolvedList.length; rj++) {
                            if (rj === k1) continue;
                            var ru2 = resolvedList[rj].url;
                            if (ru2 && !seenUrls[ru2] && (resolvedList[rj].status === 200 || resolvedList[rj].status === 206 || resolvedList[rj].status === 0)) {
                                seenUrls[ru2] = true;
                                mirrors.push(ru2);
                            }
                        }
                        break;
                    }
                }
                if (!picked && firstResolved) {
                    picked = firstResolved;
                    seenUrls[picked.url] = true;
                    for (var rm = 1; rm < resolvedList.length; rm++) {
                        var rmu = resolvedList[rm].url;
                        if (rmu && !seenUrls[rmu]) { seenUrls[rmu] = true; mirrors.push(rmu); }
                    }
                }
            } catch (eBatchFs) {
                picked = null;
                firstResolved = null;
                mirrors = [];
            }
        }
        if (!picked) {
            for (var ci = 0; ci < candidates.length; ci++) {
                var cand = candidates[ci];
                var rawUrl = fsAbs(cand.src);
                var resInfo = fsResolvePlayable(rawUrl, streamReferer);
                var resolvedUrl = (resInfo && resInfo.url) ? resInfo.url : rawUrl;
                var status = (resInfo && resInfo.status) ? resInfo.status : fsProbeUrl(resolvedUrl, streamReferer);
                fsLog("probe " + fsQualityLabel(fsParseQuality(cand)) + " status=" + status + " url=" + resolvedUrl.slice(0, 80));
                if (!firstResolved) firstResolved = { url: resolvedUrl, cand: cand };
                if (status === 200 || status === 206) {
                    if (!picked) {
                        picked = { url: resolvedUrl, cand: cand };
                        seenUrls[resolvedUrl] = true;
                        for (var ri = ci + 1; ri < candidates.length; ri++) {
                            var remUrl = fsAbs(candidates[ri].src);
                            if (remUrl && !seenUrls[remUrl]) {
                                seenUrls[remUrl] = true;
                                mirrors.push(remUrl);
                            }
                        }
                        break;
                    }
                }
            }
            if (!picked) picked = firstResolved;
        }
        var playUrl = picked.url;
        var best = picked.cand;

        if (subs === null) subs = fsFetchSubtitles(d.imdb);

        fsLog("play " + fsQualityLabel(fsParseQuality(best)) + " | " + playUrl.slice(0, 80) + " | subs=" + subs.length + " | mirrors=" + mirrors.length);
        var result = {
            url: playUrl,
            mimeType: "video/mp4",
            isEmbed: false,
            headers: {
                "User-Agent": FS_UA,
                "Referer": streamReferer,
                "Origin": FS_BASE
            },
            subtitles: subs
        };
        if (mirrors.length) result.mirrors = mirrors;
        return JSON.stringify(result);
    } catch (e) {
        fsLog("parseDetailResponse err: " + e.message);
        return JSON.stringify({
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            mimeType: "video/mp4",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    }
}

function parseEmbedResponse(raw, sourceUrl, datasend) {
    return parseDetailResponse(raw, sourceUrl, datasend);
}

function getStreamLink(id, datasend) {
    return parseDetailResponse("", id, datasend);
}

function getUrlSearchSuggest(keyword) {
    return getUrlSearch(keyword, "{}");
}