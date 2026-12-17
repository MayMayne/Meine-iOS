// ========================================================
// SIÊU TẦM PHIM VAAPP PLUGIN
// Site đã chuyển sang WordPress + theme sieutamphim (player OK/abyss)
// Xem chi tiết luồng lấy link + lỗi thường gặp: ./sieutamphim_GHI_CHU.md
// ========================================================

var iddomain = "sieutamphim";
NEWDOMAIN = true;

var BASE_URL = "https://www.sieutamphim.cloud";
var popup_html = "";

// UA desktop/mobile dùng chung
var STP_UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";

function getManifest() {
    return JSON.stringify({
        "id": "sieutamphim",
        "name": "Sưu Tầm Phim",
        "version": "3.6",
        "baseUrl": BASE_URL,
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/sieutamphim.png",
        "isEnabled": true,
        "isAdult": false,
        "type": "MOVIE",
        "playerType": "exoplayer"
    });
}

function log(msg) {
    if (typeof nativeLog !== 'undefined') {
        nativeLog("[STPhim] " + msg);
    }
}

if (NEWDOMAIN) {
    if (typeof httpRequest === "function") {
        try {
            var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
            if (res && res.isSuccessful) {
                var resobj = JSON.parse(res.body);
                if (resobj[iddomain] && resobj[iddomain].new) {
                    BASE_URL = String(resobj[iddomain].new).replace(/\/+$/, "");
                }
            }
        } catch (e) { log("domain err: " + e.message); }
    }
}
console.log("[STPhim] BASEURL " + BASE_URL);

// ========================================================
// HELPERS
// ========================================================

function stpAbs(u) {
    if (!u) return "";
    u = String(u).replace(/&#0*38;/g, "&").replace(/&amp;/gi, "&").trim();
    if (/^https?:/i.test(u)) return u;
    if (u.indexOf("//") === 0) return "https:" + u;
    return BASE_URL + (u.charAt(0) === "/" ? "" : "/") + u;
}

function stpSlug(url) {
    var s = String(url || "").split("?")[0].split("#")[0].replace(/\/+$/, "");
    return s.substring(s.lastIndexOf("/") + 1);
}

function stpB64Decode(str) {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    var s = String(str || "").replace(/\s+/g, "").replace(/-/g, "+").replace(/_/g, "/");
    s = s.replace(/=+$/, "");
    var out = "", i = 0;
    while (i < s.length) {
        var c1 = chars.indexOf(s.charAt(i++));
        var c2 = chars.indexOf(s.charAt(i++));
        var c3 = i < s.length ? chars.indexOf(s.charAt(i++)) : -1;
        var c4 = i < s.length ? chars.indexOf(s.charAt(i++)) : -1;
        if (c1 < 0 || c2 < 0) break;
        var b1 = (c1 << 2) | (c2 >> 4);
        out += String.fromCharCode(b1 & 255);
        if (c3 >= 0) {
            var b2 = ((c2 & 15) << 4) | (c3 >> 2);
            out += String.fromCharCode(b2 & 255);
        }
        if (c4 >= 0) {
            var b3 = ((c3 & 3) << 6) | c4;
            out += String.fromCharCode(b3 & 255);
        }
    }
    return out;
}

function stpRot13(s) {
    return String(s || "").replace(/[a-zA-Z]/g, function (c) {
        var base = c <= "Z" ? 90 : 122;
        var x = c.charCodeAt(0) + 13;
        return String.fromCharCode(base >= x ? x : x - 26);
    });
}

// Player abyss: short.ink / abyssplayer → abysscdn
function stpAbyssCdn(u) {
    return String(u || "").replace(
        /https?:\/\/(short\.ink|short\.icu|abyssplayer\.com|player\.abyssplayer\.com|play\.abyssplayer\.com)\//gi,
        "https://abysscdn.com/"
    );
}

// Tải URL trực tiếp bằng IP thiết bị (OK.ru ký link theo IP lúc tải trang)
function stpDeviceFetch(url, headers, method, body) {
    try {
        var h = {}, src = headers || {};
        for (var k in src) if (src.hasOwnProperty(k)) h[k] = src[k];
        if (!h["User-Agent"]) h["User-Agent"] = STP_UA;
        var r = httpRequest(url, {
            method: (method || "GET").toUpperCase(),
            headers: h,
            body: body || undefined
        });
        if (r && (r.isSuccessful || r.ok || (r.status >= 200 && r.status < 300)) && r.body) {
            var out = String(r.body);
            if (out.length > 100) return out;
        }
        log("device fetch fail status=" + (r && (r.status || r.statusCode)));
    } catch (e) { log("device fetch err: " + e.message); }
    return "";
}

// Proxy qua worker streamfile: worker vừa ký link OK vừa phát (cùng IP egress)
function stpWorkerProxy(url) {
    return "https://streamfile.alokillgtv04.workers.dev/proxy?url=" + encodeURIComponent(url)
        + "&referer=" + encodeURIComponent("https://ok.ru/")
        + "&origin=" + encodeURIComponent("https://ok.ru");
}

// Chỉ lấy id từ trang ok.ru/videoembed/<id> — KHÔNG dùng param id= của link đã ký
function stpOkPageId(u) {
    var m = String(u || "").match(/ok\.ru\/(?:videoembed|video)\/(\d+)/i);
    return m ? m[1] : "";
}

// Custom-JS: bắt link media trong iframe abysscdn → player native
function buildSnifferJs() {
    return "(function(){"
        + "if(window.__stpSniff)return;window.__stpSniff=1;"
        + "function post(u){try{window.parent.postMessage({__vaxCmd:'url',url:u},'*')}catch(e){}}"
        + "var seen={};"
        + "function grab(u){try{if(!u)return;u=String(u);if(seen[u])return;"
        + "if(!/\\.(mp4|m3u8)(\\?|#|$)/i.test(u))return;seen[u]=1;"
        + "console.log('[STP-SNIFF] '+u.slice(0,160));post(u);}catch(e){}}"
        + "try{var of=window.fetch;window.fetch=function(){try{var a=arguments[0];grab(typeof a==='string'?a:(a&&a.url));}catch(e){}return of.apply(this,arguments);};}catch(e){}"
        + "try{var oo=XMLHttpRequest.prototype.open;XMLHttpRequest.prototype.open=function(m,u){try{grab(u);}catch(e){}return oo.apply(this,arguments);};}catch(e){}"
        + "var n=0,iv=setInterval(function(){"
        + "try{if(window.jwplayer){var p=window.jwplayer();var it=p&&p.getPlaylistItem&&p.getPlaylistItem();"
        + "if(it){if(it.file)grab(it.file);if(it.sources)for(var i=0;i<it.sources.length;i++)grab(it.sources[i].file);}}}catch(e){}"
        + "try{var vs=document.querySelectorAll('video,source');for(var j=0;j<vs.length;j++){grab(vs[j].src||vs[j].currentSrc);}}catch(e){}"
        + "if(++n>120)clearInterval(iv);},500);"
        + "})();";
}

// ========================================================
// HOME / CATEGORY
// ========================================================

function getHomeSections() {
    return JSON.stringify([
        { slug: "tat-ca-phim", title: "Tất Cả Phim", type: "Grid" },
        { slug: "tu-khoa/phim-bo", title: "Phim Bộ Mới", type: "Horizontal" },
        { slug: "tu-khoa/phim-le", title: "Phim Lẻ Mới", type: "Horizontal" },
        { slug: "tu-khoa/series", title: "Series", type: "Horizontal" },
        { slug: "tu-khoa/movie", title: "Movie", type: "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { name: "Tất Cả Phim", slug: "tat-ca-phim" },
        { name: "Phim Bộ", slug: "tu-khoa/phim-bo" },
        { name: "Phim Lẻ", slug: "tu-khoa/phim-le" },
        { name: "Series", slug: "tu-khoa/series" },
        { name: "Movie", slug: "tu-khoa/movie" },
        { name: "Vietsub", slug: "tu-khoa/vietsub" },
        { name: "Lồng Tiếng", slug: "tu-khoa/dubbing" },
        { name: "Thuyết Minh", slug: "tu-khoa/voice-over" },
        { name: "Phim Việt Nam", slug: "tu-khoa/phim-viet-nam" },
        { name: "Phim Hàn Quốc", slug: "tu-khoa/phim-han-quoc" },
        { name: "Phim Trung Quốc", slug: "tu-khoa/phim-trung-quoc" },
        { name: "Phim Nhật Bản", slug: "tu-khoa/phim-nhat-ban" },
        { name: "Phim Mỹ", slug: "tu-khoa/phim-my" },
        { name: "Phim Thái Lan", slug: "tu-khoa/phim-thai-lan" }
    ]);
}

function getFilterConfig() {
    return JSON.stringify({ sort: [], category: [] });
}

function getUrlList(slug, filtersJson) {
    var filters = {};
    try { filters = JSON.parse(filtersJson || "{}"); } catch (e) {}
    var page = parseInt(filters.page, 10) || 1;
    var s = String(slug || "").replace(/^\/+|\/+$/g, "");
    if (!s) s = "tat-ca-phim";
    var url = BASE_URL + "/" + s + "/";
    if (page > 1) url += "page/" + page + "/";
    return url;
}

function getUrlSearch(keyword, filtersJson) {
    return BASE_URL + "/?s=" + encodeURIComponent(keyword || "");
}

function getUrlDetail(id) {
    if (!id) return "";
    var s = String(id);
    if (/^https?:/i.test(s)) return s;
    if (/\/tap-[^\/]+-[a-z0-9]+-server/i.test(s)) return stpAbs(s);
    var slug = s.replace(/^play-/, "").split("?")[0].replace(/^\/+|\/+$/g, "");
    if (!slug) return "";
    return BASE_URL + "/xem-phim/" + slug + "/";
}

// ========================================================
// PARSE LIST
// ========================================================

function parseListResponse(html) {
    try {
        var items = [];
        var used = {};
        var chunks = String(html || "").split('class="item"');
        for (var i = 1; i < chunks.length; i++) {
            var block = chunks[i];
            var um = block.match(/href="([^"]*\/xem-phim\/[^"]+)"/i);
            if (!um) continue;
            var url = stpAbs(um[1]);
            if (used[url]) continue;
            used[url] = true;

            var tm = block.match(/class="title"[^>]*>[\s\S]*?<span[^>]*>([\s\S]*?)<\/span>/i)
                || block.match(/alt="([^"]+)"/i);
            var title = tm ? decodeHtmlEntities(tm[1].replace(/<[^>]*>/g, "").trim()) : "Unknown";

            var pm = block.match(/data-src="([^"]+)"/i) || block.match(/src="([^"]+)"/i);
            var poster = pm ? stpAbs(pm[1]) : "";

            items.push({
                id: url,
                title: title,
                posterUrl: poster,
                datasend: poster
            });
        }

        return JSON.stringify({
            items: items,
            pagination: { currentPage: 1, totalPages: 999 }
        });
    } catch (e) {
        log("parseList error: " + e.message);
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(html) {
    return parseListResponse(html);
}

// ========================================================
// PARSE DETAIL
// ========================================================

// Parse danh sach tap cua server dang mo. Khong gom link doi server trong dropdown.
function stpServerName(code) {
    var names = { kp: "KKPhim", nc: "NguonC", vs: "VSMOV", hx: "Hydrax", ab: "Abyss", ok: "OK.ru" };
    return names[String(code || "").toLowerCase()] || String(code || "").toUpperCase();
}

function stpEpisodeName(raw) {
    var name = String(raw || "").replace(/&amp;/g, "&");
    try { name = decodeURIComponent(name); } catch (e) {}
    name = name.replace(/<[^>]*>/g, "").trim();
    if (/^full$/i.test(name)) return "Full";
    return /^tập\s*/i.test(name) ? name : "Tập " + name;
}

function stpEpisodeNumber(value) {
    var m = String(value || "").match(/(\d+(?:\.\d+)?)/);
    return m ? parseFloat(m[1]) : Number.MAX_SAFE_INTEGER;
}

function stpParseServers(html) {
    var servers = [], index = {}, order = [], seen = {};
    var anchorRe = /<a\b([^>]*?)href=["']([^"']*\/xem-phim\/[^"']*\/tap-[^"']+-[a-z0-9]+-server\/?)["']([^>]*)>/gi;
    var m;
    while ((m = anchorRe.exec(String(html || ""))) !== null) {
        var attrs = (m[1] || "") + " " + (m[3] || "");
        var href = m[2];
        var cm = attrs.match(/class=["'][^"']*["']/i);
        var cls = cm ? cm[0] : "";
        var isDropdown = /server-dropdown-item/i.test(cls);
        var isEpisode = /ep-card-item/i.test(cls);
        if (isDropdown && !isEpisode) continue;
        var parts = href.match(/\/tap-([^\/]+)-([a-z0-9]+)-server\/?(?:[?#].*)?$/i);
        if (!parts) continue;
        var full = stpAbs(href), code = parts[2].toLowerCase(), rawName = parts[1];
        if (seen[full]) continue;
        seen[full] = true;
        if (!index[code]) {
            index[code] = { name: stpServerName(code), episodes: [] };
            order.push(code);
        }
        index[code].episodes.push({
            id: full,
            name: stpEpisodeName(rawName),
            slug: "tap-" + rawName
        });
    }
    // Một số phiên bản theme không gắn class ep-card-item; chỉ dùng fallback khi chưa parse được.
    if (!order.length) {
        var fallback = /href=["']([^"']*\/xem-phim\/[^"']*\/tap-([^"']+)-([a-z0-9]+)-server\/?)["']/gi;
        while ((m = fallback.exec(String(html || ""))) !== null) {
            var fm = m[1].match(/\/tap-([^\/]+)-([a-z0-9]+)-server\/?(?:[?#].*)?$/i);
            if (!fm) continue;
            var ffull = stpAbs(m[1]), fcode = fm[2].toLowerCase();
            if (seen[ffull]) continue;
            seen[ffull] = true;
            if (!index[fcode]) { index[fcode] = { name: stpServerName(fcode), episodes: [] }; order.push(fcode); }
            index[fcode].episodes.push({ id: ffull, name: stpEpisodeName(fm[1]), slug: "tap-" + fm[1] });
        }
    }
    order.forEach(function (code) {
        index[code].episodes.sort(function (a, b) {
            return stpEpisodeNumber(a.slug) - stpEpisodeNumber(b.slug);
        });
    });
    order.forEach(function (code) { if (index[code].episodes.length) servers.push(index[code]); });
    return servers;
}

function stpParseServerLinks(html) {
    var out = {}, re = /<a\b([^>]*?)href=["']([^"']*\/xem-phim\/[^"']*\/tap-[^"']+-([a-z0-9]+)-server\/?)["']([^>]*)>/gi, m;
    while ((m = re.exec(String(html || ""))) !== null) {
        var attrs = (m[1] || "") + " " + (m[4] || "");
        if (!/server-dropdown-item/i.test(attrs)) continue;
        var code = String(m[3] || "").toLowerCase();
        if (!out[code]) out[code] = stpAbs(m[2]);
    }
    return out;
}

var STP_HTML_CACHE = {};
var STP_HTML_CACHE_TTL = 60 * 1000;

function stpNormUrl(u) {
    return String(u || "").split("|")[0].trim().replace(/#.*$/, "").replace(/\/+$/, "");
}

function stpCachedGet(u, referer) {
    var key = stpNormUrl(u);
    var now = Date.now();
    var hit = STP_HTML_CACHE[key];
    if (hit && (now - hit.ts) < STP_HTML_CACHE_TTL) return hit.html;
    var res = httpRequest(u, {
        method: "GET",
        headers: { "User-Agent": STP_UA, "Referer": referer || (BASE_URL + "/") }
    });
    if (res && res.isSuccessful && res.body) {
        var body = String(res.body);
        STP_HTML_CACHE[key] = { html: body, ts: now };
        var finalKey = stpNormUrl(res.finalUrl || res.url);
        if (finalKey && finalKey !== key) STP_HTML_CACHE[finalKey] = { html: body, ts: now };
        return body;
    }
    return "";
}

function parseMovieDetail(html, url, datasend) {
    try {
        var page = String(html || "");
        var movieUrl = (page.match(/<meta property="og:url" content="([^"]+)"/i) || [])[1] || url;
        var servers = stpParseServers(page);
        var fetched = {};
        var urlKey = stpNormUrl(url);
        var movieKey = stpNormUrl(movieUrl);
        if (urlKey) fetched[urlKey] = true;
        if (movieKey) fetched[movieKey] = true;

        // Trang detail thuong chi co tap dau. Tai watch cua tung server de lay du tap (khong tai trung URL).
        if (typeof httpRequest === "function") {
            var watchUrl = "";
            var firstEp = page.match(/href=["']([^"']*\/xem-phim\/[^"']*\/tap-[^"']*?-server\/?)["']/i);
            if (firstEp) {
                watchUrl = stpAbs(firstEp[1]);
                var watchKey = stpNormUrl(watchUrl);
                if (watchKey && !fetched[watchKey]) {
                    try {
                        fetched[watchKey] = true;
                        var wBody = stpCachedGet(watchUrl, BASE_URL + "/");
                        if (wBody) {
                            page = wBody;
                            var wOg = (page.match(/<meta property="og:url" content="([^"]+)"/i) || [])[1];
                            if (wOg) fetched[stpNormUrl(wOg)] = true;
                            servers = stpParseServers(page);
                        }
                    } catch (eWatch) { log("watch fetch err: " + eWatch.message); }
                }
            }
            var serverLinks = stpParseServerLinks(page);
            for (var code in serverLinks) {
                if (!Object.prototype.hasOwnProperty.call(serverLinks, code)) continue;
                var link = serverLinks[code];
                var linkKey = stpNormUrl(link);
                if (!linkKey || fetched[linkKey]) continue;
                var already = false;
                for (var si2 = 0; si2 < servers.length; si2++) {
                    if (servers[si2].name === stpServerName(code) && servers[si2].episodes.length > 1) { already = true; break; }
                }
                if (already) continue;
                try {
                    fetched[linkKey] = true;
                    var sBody = stpCachedGet(link, watchUrl || BASE_URL + "/");
                    if (sBody) {
                        var parsed = stpParseServers(sBody);
                        for (var pi = 0; pi < parsed.length; pi++) {
                            var target = null;
                            for (var ti = 0; ti < servers.length; ti++) {
                                if (servers[ti].name === parsed[pi].name) { target = servers[ti]; break; }
                            }
                            if (!target) servers.push(parsed[pi]);
                            else if (parsed[pi].episodes.length > target.episodes.length) target.episodes = parsed[pi].episodes;
                        }
                    }
                } catch (eServer) { log("server " + code + " fetch err: " + eServer.message); }
            }
        }

        var title = (page.match(/<meta property="og:title" content="([^"]+)"/i) || [])[1] || "";
        title = decodeHtmlEntities(title)
            .replace(/^Xem Phim\s+/i, "")
            .replace(/\s*Mới Nhất\s*$/i, "")
            .replace(/\s*-\s*Siêu Tầm Phim\s*$/i, "")
            .trim();

        var poster = (page.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i) || [])[1]
            || (page.match(/<meta[^>]+content="([^"]+)"[^>]+property="og:image"/i) || [])[1]
            || "";
        if (!poster) {
            var img = page.match(/class="poster-details"[\s\S]*?<img[^>]+(?:src|data-src)="([^"]+)"/i)
                || page.match(/<img[^>]+(?:src|data-src)="([^"]+\.(?:jpg|jpeg|png|webp)[^"]*)"/i);
            poster = img ? img[1] : "";
        }
        if (!poster && datasend) poster = datasend;
        poster = stpAbs(poster);

        var description = (page.match(/<meta property="og:description" content="([^"]+)"/i) || [])[1] || "";
        description = decodeHtmlEntities(description);

        if (!servers.length) {
            log("No server found: " + movieUrl);
        }

        var out = JSON.stringify({
            id: movieUrl || url || "",
            title: title || decodeHtmlEntities(stpSlug(movieUrl)),
            posterUrl: poster,
            backdropUrl: poster,
            description: description,
            servers: servers,
            quality: "HD",
            status: "Hoàn tất"
        });
        log("detail: " + (title || movieUrl) + " | servers=" + servers.length);
        return out;
    } catch (e) {
        log("parseMovieDetail error: " + e.message);
        return JSON.stringify({ servers: [] });
    }
}

// ========================================================
// PARSE STREAM
// ========================================================

// Giải mã entity/html-escape trong JSON của OK.ru
function stpUnescape(s) {
    return String(s || "")
        .replace(/\\u0026/gi, "&").replace(/\\u003d/gi, "=").replace(/\\u002F/gi, "/")
        .replace(/&quot;/g, '"').replace(/&#34;/g, '"').replace(/&#39;/g, "'")
        .replace(/&amp;/g, "&").replace(/\\\//g, "/");
}

// Tìm link phát trong dữ liệu OKVideo (hlsManifestUrl hoặc videos[name=full])
function stpExtractOk(html) {
    var s = stpUnescape(html);
    var m = s.match(/"hlsManifestUrl"\s*:\s*"([^"]+)"/i);
    if (m && m[1]) return { kind: "hls", url: m[1] };
    m = s.match(/"name"\s*:\s*"full"\s*,\s*"url"\s*:\s*"([^"]+)"/i)
        || s.match(/"url"\s*:\s*"(https?:\/\/vd\d+\.okcdn\.ru\/[^"]+)"/i);
    if (m && m[1]) return { kind: "mp4", url: m[1] };
    return null;
}

// Tải trang ok.ru/videoembed/<id> → lấy HLS đã ký trực tiếp theo IP thiết bị
function stpResolveOk(url) {
    if (!/ok\.ru\/(?:videoembed|video)\/\d+/i.test(url)) return null;
    var id = stpOkPageId(url);
    if (!id) return null;
    var pageUrl = "https://ok.ru/videoembed/" + id;
    var hdrs = {
        "User-Agent": STP_UA,
        "Referer": "https://ok.ru/",
        "Accept": "text/html,application/xhtml+xml,*/*",
        "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8"
    };

    try {
        var page = stpDeviceFetch(pageUrl, hdrs, "GET");
        if (page) {
            var ok = stpExtractOk(page);
            if (ok) { log("ok device " + ok.kind + ": " + ok.url.slice(0, 140)); return ok; }
            log("ok device: không thấy hlsManifestUrl");
        }
    } catch (e) { log("ok device err: " + e.message); }
    return null;
}

// Fallback OK.ru: worker ký link rồi trả variant đã rewrite segment qua worker
function stpOkWorkerFallback(pageUrl) {
    var h = { "User-Agent": STP_UA, "Accept": "text/html,application/xhtml+xml,*/*" };
    var w = httpRequest(stpWorkerProxy(pageUrl), { method: "GET", headers: h });
    if (!w || !w.isSuccessful || !w.body) return null;
    var ok = stpExtractOk(w.body);
    if (!ok) return null;

    if (ok.kind !== "hls") {
        return { kind: "mp4", url: stpWorkerProxy(ok.url) };
    }

    // Tải master qua worker (worker rewrite variant → URL worker)
    var mr = httpRequest(stpWorkerProxy(ok.url), { method: "GET", headers: h });
    if (!mr || !mr.isSuccessful || !mr.body) {
        return { kind: "hls", url: stpWorkerProxy(ok.url) };
    }

    var lines = String(mr.body).split("\n");
    var best = null, bestBw = -1;
    for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].trim();
        if (!/^#EXT-X-STREAM-INF/i.test(ln)) continue;
        var bw = parseInt((ln.match(/BANDWIDTH=(\d+)/i) || [])[1] || "0", 10);
        var uri = "";
        for (var j = i + 1; j < lines.length; j++) {
            var t = lines[j].trim();
            if (!t) continue;
            if (t.charAt(0) !== "#") { uri = t; break; }
        }
        if (uri && bw > bestBw) { bestBw = bw; best = uri; }
    }
    if (!best) return { kind: "hls", url: stpWorkerProxy(ok.url) };

    // Lấy URL variant gốc (worker đã bọc) rồi ép worker rewrite segment
    var vOrig = best;
    var mu = best.match(/[?&]url=([^&]+)/);
    if (mu) { try { vOrig = decodeURIComponent(mu[1]); } catch (e) { vOrig = mu[1]; } }
    if (!/\.m3u8(\?|#|$)/i.test(vOrig)) {
        vOrig += (vOrig.indexOf("?") > -1 ? "&" : "?") + "x=.m3u8";
    }
    return { kind: "hls", url: stpWorkerProxy(vOrig) };
}

var STP_NGUONC_UA = "Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var STP_NGUONC_REF = "https://embed.streamc.xyz/";

function stpOrigin(url) {
    var m = String(url || "").match(/^(https?:\/\/[^\/]+)/i);
    return m ? m[1] : "";
}

function stpPostJson(api, payload, referer) {
    return httpRequest(api, { method: "POST", headers: {
        "Content-Type": "application/json", "Accept": "*/*", "User-Agent": STP_NGUONC_UA,
        "Referer": referer || STP_NGUONC_REF, "Origin": stpOrigin(api)
    }, body: JSON.stringify(payload) });
}

function stpAbsolute(base, rel) {
    rel = String(rel || "").trim();
    if (/^(https?:|data:|blob:)/i.test(rel)) return rel;
    if (rel.indexOf("//") === 0) return "https:" + rel;
    if (rel.charAt(0) === "/") return stpOrigin(base) + rel;
    if (rel.charAt(0) === "#") return base + rel;
    if (rel.charAt(0) === "?") return base.split("?")[0] + rel;
    return base.substring(0, base.lastIndexOf("/") + 1) + rel;
}

function stpAbsPlaylist(text, base) {
    return String(text || "").split(/\r?\n/).map(function (line) {
        var t = line.trim();
        if (!t || t.charAt(0) === "#") {
            return line.replace(/URI="([^"]+)"/g, function (_, u) { return 'URI="' + stpAbsolute(base, u) + '"'; });
        }
        return stpAbsolute(base, t);
    }).join("\n");
}

function stpNguoncResolve(embedUrl) {
    var api = String(embedUrl || "").split("|")[0].replace(/[?&]autoplay=1\b/i, "");
    var boot = null, refs = [STP_NGUONC_REF, BASE_URL + "/"];
    for (var i = 0; i < refs.length && !boot; i++) {
        try {
            var br = stpPostJson(api, { action: "bootstrap", referrer: refs[i], frame_origins: [refs[i].replace(/\/+$/, "")], request_grant: true, playlist_format: "hls", pretty_url: true, path_chunks: true, bootstrap_format: "json" }, refs[i]);
            if (br && (br.status === 200 || br.isSuccessful) && br.body) {
                var bj = typeof br.body === "string" ? JSON.parse(br.body) : br.body;
                if (bj && bj.bootstrap && !bj.turnstileEnabled) boot = bj;
            }
        } catch (e) {}
    }
    if (!boot) throw new Error("NguonC bootstrap failed");
    var requestApi = boot.api || api;
    var ir = stpPostJson(requestApi, { action: "issue", bootstrap: boot.bootstrap, turnstile_response: "", playlist_format: "hls", pretty_url: true, path_chunks: true, frame_origins: [STP_NGUONC_REF.replace(/\/+$/, "")] }, STP_NGUONC_REF);
    if (!ir || !(ir.status === 200 || ir.isSuccessful) || !ir.body) throw new Error("NguonC issue failed");
    var issue = typeof ir.body === "string" ? JSON.parse(ir.body) : ir.body;
    if (!issue.playlist) throw new Error("NguonC playlist missing");
    var pr = httpRequest(issue.playlist, { method: "GET", headers: { "User-Agent": STP_NGUONC_UA, "Referer": STP_NGUONC_REF, "Accept": "*/*" } });
    if (!pr || !(pr.status === 200 || pr.isSuccessful) || !pr.body) throw new Error("NguonC playlist failed");
    var body = stpAbsPlaylist(pr.body, issue.playlist);
    return { kind: "hls", url: issue.playlist, m3u8Content: body, headers: { "User-Agent": STP_NGUONC_UA, "Referer": STP_NGUONC_REF, "Origin": stpOrigin(issue.playlist) } };
}

function stpVsmovResolve(videoUrl) {
    var api = String(videoUrl || "").split("?")[0];
    var origin = stpOrigin(api), idm = api.match(/\/video\/([^\/]+)/i);
    if (!idm) throw new Error("VSMOV id missing");
    var id = idm[1], res = httpRequest(api, { method: "GET", headers: { "User-Agent": STP_UA, "Referer": origin + "/" } });
    var body = res && res.body ? String(res.body) : "";
    var sm = body.match(/signedMasterUrl\s*:\s*["']([^"']+)["']/i);
    return { kind: "hls", url: sm ? sm[1] : origin + "/stream/" + id + "/master.m3u8", headers: { "User-Agent": STP_UA, "Referer": origin + "/" }, subtitles: [] };
}

function stpHydraxUrl(value) {
    var s = String(value || "").replace(/[?&]autoplay=1\b/ig, "");
    var m = s.match(/(?:abyssplayer\.com|short\.ink|short\.icu|abysscdn\.com)\/(?:\?v=)?([^?&#\/]+)/i);
    return m ? "https://player.abyssplayer.com/" + m[1] : s;
}

// Bóc embed.php → embed → player-payload → OK/NguonC/VSMOV/Hydrax
function stpResolvePlayer(watchHtml, watchUrl) {
    try {
        // Trang watch có sẵn link ok.ru/videoembed → ký lại bằng IP thiết bị
        var direct = stpExtractOk(watchHtml);
        if (direct && /ok\.ru\/(?:videoembed|video)\/\d+/i.test(direct.url)) {
            var dOk = stpResolveOk(direct.url);
            if (dOk) return dOk;
        }

        var em = watchHtml.match(/var\s+encodedUrl\s*=\s*"([^"]+)"/i);
        if (!em) em = watchHtml.match(/encodedUrl\s*[:=]\s*"([A-Za-z0-9+\/=_-]+)"/i);
        if (!em) { log("không thấy encodedUrl"); return null; }

        var path = stpB64Decode(em[1]);
        var embedUrl = stpAbs(path);
        log("embed: " + embedUrl.slice(0, 140));

        var refs = [watchUrl, BASE_URL + "/"];
        var embedHtml = "";
        for (var i = 0; i < refs.length && !embedHtml; i++) {
            try {
                var r = httpRequest(embedUrl, {
                    method: "GET",
                    headers: {
                        "User-Agent": STP_UA,
                        "Referer": refs[i],
                        "Accept": "text/html,application/xhtml+xml,*/*"
                    }
                });
                if (r && r.isSuccessful && r.body && r.body.length > 200) embedHtml = r.body;
                else log("embed fetch fail status=" + (r && r.statusCode));
            } catch (e) { log("embed err: " + e.message); }
        }
        if (!embedHtml) return null;

        var inEmbed = stpExtractOk(embedHtml);
        if (inEmbed && /ok\.ru\/(?:videoembed|video)\/\d+/i.test(inEmbed.url)) {
            var iOk = stpResolveOk(inEmbed.url);
            if (iOk) return iOk;
        }

        var pm = embedHtml.match(/name="player-payload"\s+content="([^"]+)"/i)
            || embedHtml.match(/data-payload="([^"]+)"/i);
        if (!pm) { log("không thấy player-payload"); return null; }

        var payload = stpRot13(stpB64Decode(pm[1]));
        log("payload: " + payload.slice(0, 140));

        var ok = stpResolveOk(payload);
        if (ok) return ok;
        if (/streamc\.xyz\/embed\.php/i.test(payload)) return stpNguoncResolve(payload);
        if (/streamvsmov\.com\/video\//i.test(payload)) return stpVsmovResolve(payload);
        if (/(abyssplayer\.com|short\.ink|short\.icu|abysscdn\.com)/i.test(payload)) {
            return { kind: "hydrax", url: stpHydraxUrl(payload), headers: { "User-Agent": STP_UA, "Referer": "https://player.abyssplayer.com/", "Origin": "https://player.abyssplayer.com", "Sniffer": "true" } };
        }
        return { kind: "embed", url: stpAbyssCdn(payload) };
    } catch (e) {
        log("resolve error: " + e.message);
        return null;
    }
}

function stpStreamJson(url) {
    var cleanUrl = String(url || "").replace(/&#0*38;/g, "&").replace(/&amp;/gi, "&").trim();
    var isM3u8 = /\.m3u8(\?|#|$)/i.test(cleanUrl);
    return JSON.stringify({
        url: cleanUrl,
        isEmbed: !isM3u8,
        mimeType: isM3u8 ? "application/x-mpegURL" : "text/html",
        headers: {
            "User-Agent": STP_UA,
            "Referer": BASE_URL + "/",
            "Origin": BASE_URL,
            "Custom-Js": buildSnifferJs()
        },
        subtitles: []
    });
}

function stpDirectJson(url, kind) {
    var cleanUrl = String(url || "").replace(/&#0*38;/g, "&").replace(/&amp;/gi, "&").trim();
    var isHls = kind === "hls" || /\.m3u8(\?|#|$)/i.test(cleanUrl);
    return JSON.stringify({
        url: cleanUrl,
        mimeType: isHls ? "application/x-mpegURL" : "video/mp4",
        isEmbed: false,
        headers: {
            "User-Agent": STP_UA,
            "Referer": "https://ok.ru/",
            "Origin": "https://ok.ru"
        },
        subtitles: []
    });
}

function parseDetailResponse(html, url) {
    log("stream for: " + url);
    try {
        var page = String(html || "");

        // 1) watch page → embed.php → payload → OK / abyss player / streamc
        var pl = stpResolvePlayer(page, url);
        if (pl) {
            log("→ " + pl.kind + ": " + pl.url.slice(0, 140));
            if (pl.kind === "hls" || pl.kind === "mp4") {
                var direct = JSON.parse(stpDirectJson(pl.url, pl.kind));
                if (pl.m3u8Content) direct.m3u8Content = pl.m3u8Content;
                if (pl.headers) direct.headers = pl.headers;
                if (pl.subtitles) direct.subtitles = pl.subtitles;
                return JSON.stringify(direct);
            }
            if (pl.kind === "hydrax") return JSON.stringify({ url: pl.url, mimeType: "text/html", isEmbed: true, headers: pl.headers || { "User-Agent": STP_UA, "Referer": "https://player.abyssplayer.com/", "Sniffer": "true" }, subtitles: [] });
            return stpStreamJson(pl.url);
        }

        // 2) Trang có iframe thật (loại trừ đoạn code JS nhét iframe mẫu/nối chuỗi)
        var im = page.match(/<iframe\b(?![^>]*decodedUrl)[^>]+src="([^"'\s]+)"/i);
        if (im && im[1] && im[1].length > 5 && im[1].indexOf(url) === -1 && im[1].indexOf("decodedUrl") === -1 && /^https?:\/\//i.test(im[1])) {
            var iu = stpAbs(im[1]);
            log("iframe: " + iu.slice(0, 120));
            return stpStreamJson(iu);
        }

        // 3) m3u8 trực tiếp
        var mm = page.match(/(https?:\/\/[^"'\\\s]+\.m3u8[^"'\\\s]*)/i);
        if (mm && /video\.m3u8\?cmd=videoPlayerCdn/i.test(mm[1]) && !/[?&]sig=/i.test(mm[1])) {
            log("bỏ m3u8 thiếu chữ ký: " + mm[1].slice(0, 120));
            mm = null;
        }
        if (mm) {
            log("m3u8: " + mm[1].slice(0, 120));
            return JSON.stringify({
                url: mm[1],
                mimeType: "application/x-mpegURL",
                isEmbed: false,
                headers: { "User-Agent": STP_UA, "Referer": BASE_URL + "/", "Origin": BASE_URL }
            });
        }

        log("No stream found, fallback URL");
        return JSON.stringify({
            url: url,
            isEmbed: true,
            headers: { "Referer": BASE_URL + "/", "Origin": BASE_URL }
        });
    } catch (e) {
        log("parseDetailResponse error: " + e.message);
        return JSON.stringify({
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            mimeType: "video/mp4",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    }
}

function parseEmbedResponse(html, sourceUrl, datasend) {
    try {
        return parseDetailResponse(html, sourceUrl);
    } catch (e) {
        return JSON.stringify({
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            mimeType: "video/mp4",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    }
}

// ========================================================
// HELPERS
// ========================================================

function decodeHtmlEntities(str) {
    if (!str) return "";
    return String(str)
        .replace(/&#8211;/g, "-").replace(/&#8212;/g, "-")
        .replace(/&#8220;/g, '"').replace(/&#8221;/g, '"')
        .replace(/&#8216;/g, "'").replace(/&#8217;/g, "'")
        .replace(/&#038;/g, "&").replace(/&amp;/g, "&")
        .replace(/&quot;/g, '"').replace(/&#39;/g, "'")
        .replace(/&nbsp;/g, " ").trim();
}

function parseCategoriesResponse(raw) {
    try {
        var j = typeof raw === 'string' ? JSON.parse(raw) : raw;
        if (Array.isArray(j) && j.length) {
            return JSON.stringify(j.map(function (c) {
                return { slug: c.slug || c.value || '', name: c.name || c.title || '' };
            }));
        }
        return "[]";
    } catch (e) {
        return "[]";
    }
}

function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
