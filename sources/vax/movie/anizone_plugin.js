// AniZone.to — anime episodes with direct HLS and ASS subtitles
var BASEURL = "https://anizone.to";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/122.0.0.0 Safari/537.36";

function getManifest() {
    return JSON.stringify({
        id: "anizone",
        name: "AniZone",
        description: "AniZone anime — ưu tiên Vietsub/English subtitle.",
        version: "1.0.1",
        baseUrl: BASEURL,
        iconUrl: BASEURL + "/favicon.ico",
        type: "ANIME",
        author: "alokillgtv",
        isEnabled: true,
        adblock: false,
        playerType: "exoplayer"
    });
}

function getHomeSections() {
    return JSON.stringify([
        { slug: "/", title: "Mới cập nhật", type: "Grid" },
        { slug: "/anime", title: "Anime", type: "Grid" },
        { slug: "/episode", title: "Tập mới", type: "Grid" }
    ]);
}

function getPrimaryCategories() { return JSON.stringify([]); }
function getFilterConfig() { return JSON.stringify({}); }

function getUrlList(slug, filtersJson) {
    var path = slug || "/";
    if (path.indexOf("http") === 0) return path;
    if (path.charAt(0) !== "/") path = "/" + path;
    return BASEURL + path;
}

function getUrlSearch(keyword, filtersJson) {
    // AniZone dùng Livewire search, nhưng /anime?search tương thích tốt hơn
    // với request HTML và vẫn trả danh sách anime server-side.
    return BASEURL + "/anime?search=" + encodeURIComponent(keyword || "");
}

function getUrlDetail(slug, datasend) {
    if (!slug) return "";
    if (slug.indexOf("http") === 0) return slug;
    return BASEURL + (slug.charAt(0) === "/" ? slug : "/" + slug);
}

function decodeEntities(s) {
    return String(s || "")
        .replace(/&quot;/g, '"').replace(/&#039;|&apos;/g, "'")
        .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">");
}

function clean(s) { return decodeEntities(s).replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim(); }

function absoluteUrl(u) {
    if (!u) return "";
    u = decodeEntities(u).replace(/\\\//g, "/");
    if (/^https?:\/\//i.test(u)) return u.replace(/^http:\/\//i, "https://");
    return BASEURL + (u.charAt(0) === "/" ? u : "/" + u);
}

function jsonParseLivewire(raw) {
    if (!raw) return null;
    try { return JSON.parse(raw); } catch (e) {}
    try { return JSON.parse(raw.replace(/\\\//g, "/").replace(/\\u0022/g, '"')); } catch (e2) {}
    return null;
}

function firstJsonWith(obj, key) {
    if (!obj || typeof obj !== "object") return null;
    if (obj[key]) return obj;
    for (var k in obj) {
        if (obj[k] && typeof obj[k] === "object") {
            var found = firstJsonWith(obj[k], key);
            if (found) return found;
        }
    }
    return null;
}

function extractEmbeddedArrays(html) {
    var out = [];
    var re = /JSON\.parse\(['"]([\s\S]*?)['"]\)/g, m;
    while ((m = re.exec(html || "")) !== null) {
        var decoded = m[1].replace(/\\\//g, "/");
        try { decoded = JSON.parse('"' + decoded.replace(/"/g, '\\"') + '"'); } catch (e) {}
        var val = jsonParseLivewire(decoded);
        if (val) out.push(val);
    }
    return out;
}

function titleFromNames(names) {
    if (!names) return "Anime";
    if (typeof names === "string") return names;
    return names[1] || names[5] || names[8] || names[0] || "Anime";
}

function pushItem(items, seen, episode) {
    if (!episode || !episode.url) return;
    var id = absoluteUrl(episode.url);
    if (!id || seen[id]) return;
    seen[id] = true;
    var title = titleFromNames(episode.title_list) || episode.title || episode.name || episode.slug || "Anime";
    items.push({
        id: id,
        title: clean(title),
        originName: clean(title),
        posterUrl: absoluteUrl(episode.snapshot || episode.cover || episode.poster),
        backdropUrl: absoluteUrl(episode.snapshot || episode.cover || episode.poster),
        description: clean(episode.summary || ""),
        quality: "HD",
        episode_current: episode.slug ? "Tập " + episode.slug : "",
        year: episode.air_date ? String(episode.air_date).substring(0, 4) : ""
    });
}

function parseListResponse(htmlResponse, url) {
    try {
        var items = [], seen = {}, arrays = extractEmbeddedArrays(htmlResponse || "");
        for (var a = 0; a < arrays.length; a++) {
            var value = arrays[a];
            if (!Array.isArray(value)) continue;
            for (var i = 0; i < value.length; i++) pushItem(items, seen, value[i]);
        }
        // Fallback cho các link rendered sẵn nếu Livewire không nhúng JSON.
        if (!items.length) {
            var re = /<a[^>]+href=["']((?:https?:\/\/anizone\.to)?\/anime\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi, m;
            while ((m = re.exec(htmlResponse || "")) !== null) {
                var id = absoluteUrl(m[1]);
                if (seen[id]) continue;
                seen[id] = true;
                items.push({ id: id, title: clean(m[2]) || "Anime", posterUrl: "", backdropUrl: "", quality: "HD", episode_current: "", year: "" });
            }
        }
        return JSON.stringify({ items: items, pagination: { currentPage: 1, totalPages: 1 } });
    } catch (e) {
        console.log("[AniZone] parseListResponse error: " + e);
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(htmlResponse, url) { return parseListResponse(htmlResponse, url); }

function findEpisodeObjects(value, out) {
    if (!value || typeof value !== "object") return;
    if (value.src && (value.subtitles || value.storage)) { out.push(value); return; }
    if (Array.isArray(value)) { for (var i = 0; i < value.length; i++) findEpisodeObjects(value[i], out); return; }
    for (var k in value) findEpisodeObjects(value[k], out);
}

function findAnimeSnapshot(html) {
    var arrays = extractEmbeddedArrays(html), found = [];
    for (var i = 0; i < arrays.length; i++) findEpisodeObjects(arrays[i], found);
    return found.length ? found[0] : null;
}

function chooseSubtitles(list) {
    if (!Array.isArray(list)) return [];
    var vi = [], en = [], other = [];
    for (var i = 0; i < list.length; i++) {
        var s = list[i] || {}, text = ((s.title || "") + " " + (s.language || "")).toLowerCase();
        if (/vietsub|vietnamese|tiếng việt|tieng viet|\bvi\b/.test(text)) vi.push(s);
        else if (/engsub|english|\ben\b/.test(text)) en.push(s);
        else other.push(s);
    }
    return vi.concat(en).concat(other);
}

function assTimeToVtt(t) {
    var p = String(t || "0:00:00.00").split(":");
    while (p.length < 3) p.unshift("0");
    var sec = p[2].replace(",", ".");
    var n = parseFloat(sec); if (isNaN(n)) n = 0;
    var ms = Math.round((n % 1) * 1000);
    return (String(parseInt(p[0], 10) || 0).padStart(2, "0") + ":" + String(parseInt(p[1], 10) || 0).padStart(2, "0") + ":" + String(Math.floor(n)).padStart(2, "0") + "." + String(ms).padStart(3, "0"));
}

function assToVtt(raw) {
    var lines = String(raw || "").replace(/^\uFEFF/, "").replace(/\r\n?/g, "\n").split("\n"), out = ["WEBVTT", ""];
    for (var i = 0; i < lines.length; i++) {
        if (lines[i].indexOf("Dialogue:") !== 0) continue;
        var x = lines[i].substring(9).split(",");
        if (x.length < 10) continue;
        var text = x.slice(9).join(",").replace(/\\N/g, "\n").replace(/\\n/g, "\n").replace(/\{[^}]*\}/g, "").trim();
        if (!text) continue;
        out.push(assTimeToVtt(x[1]) + " --> " + assTimeToVtt(x[2]));
        out.push(text, "");
    }
    return out.join("\n");
}

function utf8Base64(s) {
    if (typeof BASE64 !== "undefined" && BASE64.encode) return BASE64.encode(s);
    if (typeof btoa === "function") return btoa(unescape(encodeURIComponent(s)));
    return "";
}

function subtitleDataUri(sub) {
    try {
        var r = httpRequest(sub.file, { headers: { "User-Agent": UA, "Referer": BASEURL + "/" } });
        var raw = r ? (r.body || r.text || "") : "";
        var vtt = /\.vtt(?:\?|$)/i.test(sub.file || "") ? raw : assToVtt(raw);
        var b64 = utf8Base64(vtt);
        return b64 ? "data:text/vtt;charset=utf-8;base64," + b64 : "";
    } catch (e) { return ""; }
}

function parseMovieDetail(htmlResponse, url) {
    var title = (htmlResponse.match(/<title>([^<]+)/i) || ["", "Anime"])[1].replace(/\s*[—|-]\s*AniZone.*/i, "").trim();
    var eps = [], re = /(?:href|:href)=["']((?:https?:\/\/anizone\.to)?\/anime\/[^/"'?\s]+\/\d+[^"']*)["']/gi, m, seen = {};
    while ((m = re.exec(htmlResponse || "")) !== null) {
        var id = absoluteUrl(m[1]).replace(/#.*$/, "");
        if (!id || id === url || seen[id]) continue;
        seen[id] = true;
        var ep = id.match(/\/([^/]+)\/(\d+)(?:\?|$)/);
        eps.push({ id: id, name: ep ? "Tập " + ep[2] : "Xem", slug: m[1] });
    }
    if (!eps.length) eps.push({ id: url, name: "Xem", slug: url });
    return JSON.stringify({ id: url, title: clean(title), posterUrl: "", backdropUrl: "", description: "", quality: "HD", year: "", episode_current: eps.length + " tập", servers: [{ name: "AniZone", episodes: eps }], duration: "", casts: "", director: "", country: "", lang: "SUB", extra: "" });
}

function parseDetailResponse(htmlResponse, fallbackUrl, datasend) {
    try {
        var data = findAnimeSnapshot(htmlResponse || "");
        if (!data || !data.src) return JSON.stringify({ url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", mimeType: "video/mp4", isEmbed: false, headers: {}, subtitles: [] });
        var tracks = [], selected = chooseSubtitles(data.subtitles || []);
        for (var i = 0; i < selected.length; i++) {
            var sub = selected[i], subUrl = subtitleDataUri(sub);
            if (subUrl) tracks.push({ url: subUrl, lang: sub.title || sub.language || "Subtitle", mimeType: "text/vtt" });
        }
        return JSON.stringify({ url: data.src, mimeType: "application/x-mpegURL", isEmbed: false, headers: { "User-Agent": UA, "Referer": BASEURL + "/" }, subtitles: tracks });
    } catch (e) {
        console.log("[AniZone] parseDetailResponse error: " + e);
        return JSON.stringify({ url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", mimeType: "video/mp4", isEmbed: false, headers: {}, subtitles: [] });
    }
}
