/* ============================================================
   tvlive_plugin.js — LIVE truyền hình tổng hợp (VAX TV Live)
   Đọc dữ liệu từ tv/data/channels.json (đã chuẩn hóa), render:
     - Thư mục = nhóm kênh (lồng qua isFolder/isCategory)
     - Bên trong nhóm = danh sách kênh
     - Bấm 1 kênh → gửi TOÀN BỘ kênh trong nhóm làm episodes
       (để next/prev đổi kênh), kèm thumb cho playlist
   Hỗ trợ đầy đủ: HLS, DASH, ClearKey, JSON getlink, resolver.
   ============================================================ */

var TVLIVE_DATA_URLS = [
    "https://vaxplugins.alokillgtv05.workers.dev/tv/data/channels.json",
    "https://vaxplugin.alokillgtv02.workers.dev/tv/data/channels.json"
];

var TVLIVE_DATA = null;      // cache toàn bộ channels.json
var TVLIVE_MAP = {};         // channelId -> channel
var TVLIVE_GROUP = {};       // groupId -> {id,name,order,channels[]}

/* Base cho "link ảo": native sẽ FETCH url này trước khi gọi parseDetailResponse,
   nên nó phải trả 200 (host data thật). Query ?id=<kênh>&server=<n> (n: 1-based).
   parseDetailResponse bóc id/server rồi tra lại channels.json để lấy stream thật. */
var TVLIVE_VBASE = "https://vaxplugins.alokillgtv05.workers.dev/tv/";

function tlvVurl(channelId, serverNo) {
    var n = Number(serverNo) || 0;
    if (n < 1) n = 1;
    return TVLIVE_VBASE + "?id=" + encodeURIComponent(String(channelId || "")) + "&server=" + n;
}

/* runtime cache cho link đã resolve (tránh resolve lại liên tục) */
var TVLIVE_RESOLVED = {};

function tlvLog(m) {
    try { console.log("[TVLive] " + m); } catch (e) {}
}

function tlvGet(obj, path) {
    if (!obj || !path) return undefined;
    var parts = String(path).split(".");
    var cur = obj;
    for (var i = 0; i < parts.length; i++) {
        if (cur == null) return undefined;
        cur = cur[parts[i]];
    }
    return cur;
}

function tlvHttp(url, opts) {
    try {
        if (typeof httpRequest === "function") {
            var r = httpRequest(url, opts || {});
            if (r && r.isSuccessful && r.body) return String(r.body);
        }
    } catch (e) {
        tlvLog("http err " + (e && e.message ? e.message : e));
    }
    /* Dự phòng: đi qua vax.local nếu httpRequest thất bại */
    try {
        if (typeof httpRequest === "function" && url.indexOf("vax.local") < 0) {
            var r2 = httpRequest("https://vax.local/fetch?url=" + encodeURIComponent(url), opts || {});
            if (r2 && r2.isSuccessful && r2.body) return String(r2.body);
        }
    } catch (e2) {}
    return "";
}

function tlvHttpJson(url, opts) {
    var txt = tlvHttp(url, opts);
    if (!txt) return null;
    try { return JSON.parse(txt); } catch (e) { return null; }
}

/* PURE-JS MD5 (portable QuickJS + WebView) — dùng ký API FPT */
function md5(str) {
    function add32(a, b) { return (a + b) & 0xFFFFFFFF; }
    function cmn(q, a, b, x, s, t) {
        a = add32(add32(a, q), add32(x, t));
        return add32((a << s) | (a >>> (32 - s)), b);
    }
    function ff(a, b, c, d, x, s, t) { return cmn((b & c) | ((~b) & d), a, b, x, s, t); }
    function gg(a, b, c, d, x, s, t) { return cmn((b & d) | (c & (~d)), a, b, x, s, t); }
    function hh(a, b, c, d, x, s, t) { return cmn(b ^ c ^ d, a, b, x, s, t); }
    function ii(a, b, c, d, x, s, t) { return cmn(c ^ (b | (~d)), a, b, x, s, t); }

    function md5cycle(x, k) {
        var a = x[0], b = x[1], c = x[2], d = x[3];
        a = ff(a, b, c, d, k[0], 7, -680876936);
        d = ff(d, a, b, c, k[1], 12, -389564586);
        c = ff(c, d, a, b, k[2], 17, 606105819);
        b = ff(b, c, d, a, k[3], 22, -1044525330);
        a = ff(a, b, c, d, k[4], 7, -176418897);
        d = ff(d, a, b, c, k[5], 12, 1200080426);
        c = ff(c, d, a, b, k[6], 17, -1473231341);
        b = ff(b, c, d, a, k[7], 22, -45705983);
        a = ff(a, b, c, d, k[8], 7, 1770035416);
        d = ff(d, a, b, c, k[9], 12, -1958414417);
        c = ff(c, d, a, b, k[10], 17, -42063);
        b = ff(b, c, d, a, k[11], 22, -1990404162);
        a = ff(a, b, c, d, k[12], 7, 1804603682);
        d = ff(d, a, b, c, k[13], 12, -40341101);
        c = ff(c, d, a, b, k[14], 17, -1502002290);
        b = ff(b, c, d, a, k[15], 22, 1236535329);
        a = gg(a, b, c, d, k[1], 5, -165796510);
        d = gg(d, a, b, c, k[6], 9, -1069501632);
        c = gg(c, d, a, b, k[11], 14, 643717713);
        b = gg(b, c, d, a, k[0], 20, -373897302);
        a = gg(a, b, c, d, k[5], 5, -701558691);
        d = gg(d, a, b, c, k[10], 9, 38016083);
        c = gg(c, d, a, b, k[15], 14, -660478335);
        b = gg(b, c, d, a, k[4], 20, -405537848);
        a = gg(a, b, c, d, k[9], 5, 568446438);
        d = gg(d, a, b, c, k[14], 9, -1019803690);
        c = gg(c, d, a, b, k[3], 14, -187363961);
        b = gg(b, c, d, a, k[8], 20, 1163531501);
        a = gg(a, b, c, d, k[13], 5, -1444681467);
        d = gg(d, a, b, c, k[2], 9, -51403784);
        c = gg(c, d, a, b, k[7], 14, 1735328473);
        b = gg(b, c, d, a, k[12], 20, -1926607734);
        a = hh(a, b, c, d, k[5], 4, -378558);
        d = hh(d, a, b, c, k[8], 11, -2022574463);
        c = hh(c, d, a, b, k[11], 16, 1839030562);
        b = hh(b, c, d, a, k[14], 23, -35309556);
        a = hh(a, b, c, d, k[1], 4, -1530992060);
        d = hh(d, a, b, c, k[4], 11, 1272893353);
        c = hh(c, d, a, b, k[7], 16, -155497632);
        b = hh(b, c, d, a, k[10], 23, -1094730640);
        a = hh(a, b, c, d, k[13], 4, 681279174);
        d = hh(d, a, b, c, k[0], 11, -358537222);
        c = hh(c, d, a, b, k[3], 16, -722521979);
        b = hh(b, c, d, a, k[6], 23, 76029189);
        a = hh(a, b, c, d, k[9], 4, -640364487);
        d = hh(d, a, b, c, k[12], 11, -421815835);
        c = hh(c, d, a, b, k[15], 16, 530742520);
        b = hh(b, c, d, a, k[2], 23, -995338651);
        a = ii(a, b, c, d, k[0], 6, -198630844);
        d = ii(d, a, b, c, k[7], 10, 1126891415);
        c = ii(c, d, a, b, k[14], 15, -1416354905);
        b = ii(b, c, d, a, k[5], 21, -57434055);
        a = ii(a, b, c, d, k[12], 6, 1700485571);
        d = ii(d, a, b, c, k[3], 10, -1894986606);
        c = ii(c, d, a, b, k[10], 15, -1051523);
        b = ii(b, c, d, a, k[1], 21, -2054922799);
        a = ii(a, b, c, d, k[8], 6, 1873313359);
        d = ii(d, a, b, c, k[15], 10, -30611744);
        c = ii(c, d, a, b, k[6], 15, -1560198380);
        b = ii(b, c, d, a, k[13], 21, 1309151649);
        a = ii(a, b, c, d, k[4], 6, -145523070);
        d = ii(d, a, b, c, k[11], 10, -1120210379);
        c = ii(c, d, a, b, k[2], 15, 718787259);
        b = ii(b, c, d, a, k[9], 21, -343485551);
        x[0] = add32(a, x[0]);
        x[1] = add32(b, x[1]);
        x[2] = add32(c, x[2]);
        x[3] = add32(d, x[3]);
    }
    function md5blk(s) {
        var md5blks = [], i;
        for (i = 0; i < 64; i += 4) {
            md5blks[i >> 2] = s.charCodeAt(i) + (s.charCodeAt(i + 1) << 8) +
                (s.charCodeAt(i + 2) << 16) + (s.charCodeAt(i + 3) << 24);
        }
        return md5blks;
    }
    function rhex(n) {
        var s = "", j;
        for (j = 0; j < 4; j++) s += ("0" + ((n >> (j * 8)) & 0xFF).toString(16)).slice(-2);
        return s;
    }
    var i, n = str.length, state = [1732584193, -271733879, -1732584194, 271733878], tail;
    for (i = 64; i <= n; i += 64) md5cycle(state, md5blk(str.substring(i - 64, i)));
    str = str.substring(i - 64);
    tail = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    for (i = 0; i < str.length; i++) tail[i >> 2] |= str.charCodeAt(i) << ((i % 4) << 3);
    tail[i >> 2] |= 0x80 << ((i % 4) << 3);
    if (i > 55) { md5cycle(state, tail); tail = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]; }
    tail[14] = n * 8;
    md5cycle(state, tail);
    return state.map(rhex).join("");
}

function md5Bytes(str) {
    var hex = md5(str), bytes = [];
    for (var i = 0; i < hex.length; i += 2) bytes.push(parseInt(hex.substr(i, 2), 16));
    return bytes;
}

function base64UrlFromBytes(bytes) {
    var B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    var out = "", i;
    for (i = 0; i < bytes.length; i += 3) {
        var b0 = bytes[i], b1 = bytes[i + 1], b2 = bytes[i + 2];
        out += B64.charAt(b0 >> 2);
        out += B64.charAt(((b0 & 3) << 4) | ((b1 === undefined ? 0 : b1) >> 4));
        if (b1 === undefined) break;
        out += B64.charAt(((b1 & 15) << 2) | ((b2 === undefined ? 0 : b2) >> 6));
        if (b2 === undefined) break;
        out += B64.charAt(b2 & 63);
    }
    return out;
}

/* ================= FPT Play Live — nguồn dự phòng động (server thứ 2) =================
   Link live FPT có "sign" thời hạn → KHÔNG lưu URL vào channels.json.
   Mỗi lần native chọn server FPT, resolver gọi API lấy link mới (DASH/HLS)
   rồi trả cho ExoPlayer. Chỉ chèn server FPT cho kênh FPT thực sự có. */
var TVLIVE_FPT_ENABLE = true;
var TVLIVE_FPT_PAGE = "6a28e2611bd34e6814d33f19";
var TVLIVE_FPT_BLOCKS = [
    "631866432089bd04e749e4d7", /* Kênh cơ bản */
    "5767a33317dc1352af43cccb", /* Kênh quốc tế */
    "55572fcd17dc13323f89f966", /* Kênh địa phương */
    "5db9579a2089bd0a4376b00c"  /* Kênh HBO GO */
];
var FPT_API_HOST = "https://api.fptplay.net";
var FPT_API_VER = "v7.1_w";
var FPT_SIGN_SECRET = "6ea6d2a4e2d3a4bd5e275401aa086d";
var FPT_DEVICE = "web(version:19.3.0)";
var FPT_REFERER = "https://fptplay.vn";
var FPT_UA = "Mozilla/5.0 (Linux; Android 13; SM-G991B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var TVLIVE_TOKEN_BASE = "https://tokenvip.alokillgtv04.workers.dev";
var TVLIVE_TOKEN_KEY = "deo_co_gi_de_coi";

var TVLIVE_FPT_TOKEN = "";
var TVLIVE_FPT_CATALOG = null;      /* [{id,title,norm}] */
var TVLIVE_FPT_CATALOG_AT = 0;
var TVLIVE_FPT_CATALOG_TTL = 10 * 60 * 1000;
var TVLIVE_FPT_CATALOG_RETRY = 30 * 60 * 1000;
var TVLIVE_FPT_EMPTY_KEY = "tvlive_fpt_catalog_empty_at_v1";

/* Bỏ dấu, lowercase, gộp khoảng trắng */
function tlvFptNorm(v) {
    var s = String(v || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
    s = s.replace(/&/g, " va ").replace(/[^a-z0-9]+/g, " ").replace(/\s+/g, " ").trim();
    return s;
}

/* Chuẩn hóa tên kênh để so khớp (bỏ hậu tố nguồn, đuôi HD/FHD/4K...) */
function tlvFptKey(v) {
    var s = String(v || "");
    s = s.split("|")[0];                                   /* bỏ "| TH Vĩnh Long"... */
    s = s.replace(/\([^)]*\)/g, " ");                      /* bỏ "(copy)", "(AFN HD)"... */
    s = s.replace(/\s*-\s*(vi[eệ]t nam|ti[eế]ng anh|english)\s*$/i, " ");
    s = tlvFptNorm(s);
    s = s.replace(/\b(full hd|fhd|uhd|hd|sd|4k|8k|plus|\+)\b/g, " ").replace(/\s+/g, " ").trim();
    return s;
}

/* Khóa compact (bỏ mọi khoảng trắng) để bắt "HanoiTV1" = "HaNoiTV 1" */
function tlvFptCompact(v) {
    return tlvFptKey(v).replace(/\s+/g, "");
}

/* Token FPT từ Worker (cache RAM theo phiên) */
function tlvFptGetToken(force) {
    if (force) TVLIVE_FPT_TOKEN = "";
    if (TVLIVE_FPT_TOKEN) return TVLIVE_FPT_TOKEN;
    try {
        if (typeof httpRequest === "function") {
            var r = httpRequest(TVLIVE_TOKEN_BASE.replace(/\/+$/, "") + "/token", {
                method: "GET",
                headers: { "Accept": "application/json", "X-VAX-YB": TVLIVE_TOKEN_KEY }
            });
            if (r && r.body) {
                var j = null;
                try { j = JSON.parse(String(r.body)); } catch (e) {}
                if (j && j.ok && j.token) {
                    TVLIVE_FPT_TOKEN = String(j.token);
                    return TVLIVE_FPT_TOKEN;
                }
            }
        }
    } catch (e) {}
    return "";
}

/* URL API FPT đã ký (st/e/device/drm/version) */
function tlvFptSignedUrl(path, extra) {
    var T = String(path || "").replace(/^\//, "").split("?")[0];
    var e = Math.floor(Date.now() / 1000) + 3600;
    var st = base64UrlFromBytes(md5Bytes(FPT_SIGN_SECRET + e + "/api/" + FPT_API_VER + "/" + T));
    var params = { st: st, e: e, device: FPT_DEVICE, drm: 1, version: FPT_API_VER };
    if (extra) for (var k in extra) params[k] = extra[k];
    var qs = [];
    for (var key in params) {
        if (params[key] === undefined || params[key] === null) continue;
        qs.push(encodeURIComponent(key) + "=" + encodeURIComponent(params[key]));
    }
    return FPT_API_HOST + "/api/" + FPT_API_VER + "/" + T + "?" + qs.join("&");
}

function tlvFptFetch(url, headers) {
    try {
        if (typeof httpRequest === "function") {
            var r = httpRequest(url, { method: "GET", headers: headers || {} });
            if (r) return { status: Number(r.status) || 0, ok: !!r.isSuccessful, body: String(r.body || "") };
        }
    } catch (e) {
        tlvLog("FPT http err: " + (e && e.message ? e.message : e));
    }
    return { status: 0, ok: false, body: "" };
}

function tlvFptApiJson(path, extra, token) {
    var url = tlvFptSignedUrl(path, extra);
    var h = {
        "Referer": FPT_REFERER + "/",
        "Origin": FPT_REFERER,
        "User-Agent": FPT_UA,
        "Accept": "application/json, text/plain, */*"
    };
    if (token) h["Authorization"] = "Bearer " + token;
    var r = tlvFptFetch(url, h);
    if (!r.ok) {
        tlvLog("FPT " + path.split("?")[0] + " HTTP " + r.status);
        return { status: r.status, data: null };
    }
    var j = null;
    try { j = JSON.parse(String(r.body).replace(/^\uFEFF/, "").trim()); } catch (e) { return { status: r.status, data: null }; }
    return { status: r.status, data: (j && j.data) ? j.data : null };
}

/* Danh mục kênh FPT (cache 10 phút; rỗng retry sau 30 phút). cacheOnly=true bỏ qua HTTP khi chưa có cache sống. */
function tlvFptCatalog(cacheOnly) {
    if (!TVLIVE_FPT_ENABLE) return null;
    var now = Date.now();
    if (TVLIVE_FPT_CATALOG && TVLIVE_FPT_CATALOG.length && (now - TVLIVE_FPT_CATALOG_AT) < TVLIVE_FPT_CATALOG_TTL) {
        return TVLIVE_FPT_CATALOG;
    }
    if (TVLIVE_FPT_CATALOG && !TVLIVE_FPT_CATALOG.length && (now - TVLIVE_FPT_CATALOG_AT) < TVLIVE_FPT_CATALOG_RETRY) {
        return null;
    }
    try {
        if (typeof localStorage !== "undefined") {
            var emptyAt = parseInt(localStorage.getItem(TVLIVE_FPT_EMPTY_KEY) || "0", 10);
            if (emptyAt && (now - emptyAt) < TVLIVE_FPT_CATALOG_RETRY) {
                TVLIVE_FPT_CATALOG = [];
                TVLIVE_FPT_CATALOG_AT = emptyAt;
                return null;
            }
        }
    } catch (e) {}
    if (cacheOnly) return null;
    var token = tlvFptGetToken();
    var map = {}, arr = [];
    for (var b = 0; b < TVLIVE_FPT_BLOCKS.length; b++) {
        var bid = TVLIVE_FPT_BLOCKS[b];
        var res = tlvFptApiJson("navigation/block/group_channel/" + bid, {
            page_id: TVLIVE_FPT_PAGE, page: 1, page_size: 100, block_type: "group_channel"
        }, token);
        if (!res.data) {
            res = tlvFptApiJson("navigation/block/group_channel/" + bid, {
                page_id: TVLIVE_FPT_PAGE, page: 1, page_size: 100, block_type: "group_channel"
            }, "");
        }
        var items = (res.data && res.data.items) || [];
        for (var i = 0; i < items.length; i++) {
            var it = items[i];
            if (!it || !it.id) continue;
            if (map[it.id]) continue;
            map[it.id] = 1;
            var nk = tlvFptKey(it.title);
            arr.push({ id: String(it.id), title: String(it.title || ""), norm: nk, compact: nk.replace(/\s+/g, "") });
        }
    }
    TVLIVE_FPT_CATALOG = arr;
    TVLIVE_FPT_CATALOG_AT = Date.now();
    try {
        if (typeof localStorage !== "undefined") {
            if (arr.length) localStorage.removeItem(TVLIVE_FPT_EMPTY_KEY);
            else localStorage.setItem(TVLIVE_FPT_EMPTY_KEY, String(TVLIVE_FPT_CATALOG_AT));
        }
    } catch (e) {}
    if (arr.length) tlvLog("FPT catalog: " + arr.length + " kênh");
    else tlvLog("FPT catalog rỗng (thử lại sau 30 phút)");
    return arr;
}

/* Tìm kênh FPT tương ứng kênh nội bộ (theo tên chuẩn hóa) */
function tlvFptMatch(c, catalog) {
    if (!catalog || !catalog.length) return null;
    var keys = [], comps = [];
    function addKey(v) {
        var k = tlvFptKey(v);
        if (k && keys.indexOf(k) < 0) { keys.push(k); comps.push(k.replace(/\s+/g, "")); }
    }
    addKey(c.name);
    if (c.tvgId) addKey(String(c.tvgId).replace(/\.VN$/i, ""));
    addKey(c.id);
    /* 1. khớp chính xác theo tên đã chuẩn hóa */
    for (var i = 0; i < keys.length; i++) {
        for (var j = 0; j < catalog.length; j++) {
            if (catalog[j].norm === keys[i]) return catalog[j];
        }
    }
    /* 2. khớp chính xác dạng compact (bỏ khoảng trắng) */
    for (var a = 0; a < comps.length; a++) {
        if (!comps[a] || comps[a].length < 3) continue;
        for (var b = 0; b < catalog.length; b++) {
            if (catalog[b].compact === comps[a]) return catalog[b];
        }
    }
    /* 3. khớp lỏng: tên nội bộ đủ dài nằm trong tên FPT — chỉ nhận khi DUY NHẤT */
    for (var x = 0; x < keys.length; x++) {
        var kk = keys[x];
        if (kk.length < 5) continue;
        var found = null, dup = false;
        for (var y = 0; y < catalog.length; y++) {
            if (catalog[y].norm.indexOf(kk) > -1) {
                if (found) { dup = true; break; }
                found = catalog[y];
            }
        }
        if (found && !dup) return found;
    }
    return null;
}

/* Resolve server FPT → {url, mimeType, headers} hoặc null */
function tlvFptResolve(s) {
    if (!s) return null;
    var ids = (Array.isArray(s.fptIds) && s.fptIds.length) ? s.fptIds : [String(s.url || "").replace(/^fpt:\/\/live\//, "")];
    var token = tlvFptGetToken();
    for (var i = 0; i < ids.length; i++) {
        var id = ids[i];
        if (!id) continue;
        var path = "stream/tv/" + id + "/adaptive_bitrate";
        var extra = { enable_preview: 1, stream_profile: 1 };
        var res = tlvFptApiJson(path, extra, token);
        if (!res.data && token && res.status === 401) {
            token = tlvFptGetToken(true);
            if (token) res = tlvFptApiJson(path, extra, token);
        }
        if (!res.data && token) res = tlvFptApiJson(path, extra, "");
        var d = res.data;
        if (!d) continue;
        var dash = d.url_dash_no_drm || d.url_dash_h265 || "";
        var hls = d.url || d.url_hls_h265 || "";
        var out = {
            isEmbed: false,
            headers: {
                "Referer": FPT_REFERER + "/",
                "Origin": FPT_REFERER,
                "User-Agent": FPT_UA
            }
        };
        /* Ưu tiên HLS: DASH FPT trả init 200 nhưng segment 404 (đã kiểm tra thực tế).
           Chỉ dùng DASH khi kênh không có HLS. */
        if (hls) { out.url = hls; out.mimeType = "application/x-mpegURL"; }
        else if (dash) { out.url = dash; out.mimeType = "application/dash+xml"; }
        else continue;
        /* HLS FPT: token nằm trong PATH, playlist con tương đối.
           Bọc vax.local/fetch để native tải lại master tươi + rewrite path con. */
        if (/mpegURL/.test(out.mimeType)) {
            var vx = "https://vax.local/fetch?url=" + encodeURIComponent(out.url);
            if (out.headers.Referer) vx += "&referer=" + encodeURIComponent(out.headers.Referer);
            if (out.headers.Origin) vx += "&origin=" + encodeURIComponent(out.headers.Origin);
            if (out.headers["User-Agent"]) vx += "&ua=" + encodeURIComponent(out.headers["User-Agent"]);
            out.url = vx;
        }
        tlvLog("FPT " + id + " → " + (/dash/.test(out.mimeType) ? "DASH" : "HLS(vax.local)"));
        return out;
    }
    tlvLog("FPT không lấy được link: " + ids.join(","));
    return null;
}

/* Entry server FPT (ảo) để chèn vào danh sách server của kênh */
function tlvFptEntryFor(c, cacheOnly) {
    if (!TVLIVE_FPT_ENABLE || !c) return null;
    var catalog = tlvFptCatalog(cacheOnly);
    var hit = tlvFptMatch(c, catalog);
    if (!hit) return null;
    return {
        id: "fpt-dyn-" + c.id,
        name: "FPT Play",
        url: "fpt://live/" + hit.id,
        type: "fpt",
        sourceId: "fpt-dynamic",
        dynamicSource: true,
        fptIds: [hit.id]
    };
}

/* ---------------- load dữ liệu ---------------- */

function tlvLoadData() {
    if (TVLIVE_DATA) return TVLIVE_DATA;

    var raw = "";
    for (var i = 0; i < TVLIVE_DATA_URLS.length; i++) {
        raw = tlvHttp(TVLIVE_DATA_URLS[i], { method: "GET" });
        if (raw && raw.indexOf('"channels"') > -1) break;
        raw = "";
    }
    if (!raw) {
        tlvLog("không tải được channels.json");
        return null;
    }

    var data = null;
    try { data = JSON.parse(raw); } catch (e) {
        tlvLog("JSON lỗi: " + e);
        return null;
    }
    if (!data || !Array.isArray(data.channels)) return null;

    TVLIVE_DATA = data;
    TVLIVE_MAP = {};
    TVLIVE_GROUP = {};

    var groups = Array.isArray(data.groups) ? data.groups : [];
    groups.sort(function (a, b) { return (Number(a.order) || 0) - (Number(b.order) || 0); });
    groups.forEach(function (g) {
        TVLIVE_GROUP[g.id] = {
            id: g.id,
            name: g.name || g.id,
            order: Number(g.order) || 0,
            channels: []
        };
    });

    data.channels.forEach(function (c) {
        if (!c || c.enabled === false) return;
        if (!Array.isArray(c.servers) || !c.servers.length) return;
        TVLIVE_MAP[c.id] = c;

        var gid = c.groupId;
        if (!TVLIVE_GROUP[gid]) {
            TVLIVE_GROUP[gid] = { id: gid, name: gid || "Khác", order: 9999, channels: [] };
        }
        TVLIVE_GROUP[gid].channels.push(c);
    });

    tlvLog("loaded " + data.channels.length + " kênh / " + Object.keys(TVLIVE_GROUP).length + " nhóm");
    return data;
}

function tlvGroupsSorted() {
    tlvLoadData();
    var arr = [];
    Object.keys(TVLIVE_GROUP).forEach(function (k) { arr.push(TVLIVE_GROUP[k]); });
    arr.sort(function (a, b) {
        if (a.order !== b.order) return a.order - b.order;
        return String(a.name).localeCompare(String(b.name));
    });
    return arr;
}

/* ---------------- manifest ---------------- */

function getManifest() {
    return JSON.stringify({
        "id": "tvlive",
        "name": "VAX TV Live",
        "version": "1.0.4",
        "author": "Alokillgtv",
        "baseUrl": "https://freem3u.xyz",
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/tvlive.png",
        "info": "Truyền hình tổng hợp nhiều nhóm kênh.\nChia theo nhóm: VTV, VTVCab, SCTV, HTV, Quốc Tế, Địa Phương...\nMỗi kênh có nhiều server dự phòng, tự xoay khi lỗi.",
        /* Dùng MOVIE + HORIZONTAL: App mở màn Detail (có playlist episodes
           để next/prev đổi kênh), rồi mới vào Player. LIVE sẽ bỏ qua detail
           nên mất playlist. */
        "type": "VIDEO",
        "layoutType": "HORIZONTAL",
        "playerType": "exoplayer",
        "isEnabled": true,
        "isAdult": false,
        "adblock": true,
        "debug": false
    });
}

/* ---------------- trang chủ: danh sách NHÓM ---------------- */

/* Icon theo tên nhóm (chỉ để trang trí tiêu đề section) */
function tlvGroupIcon(name) {
    var n = String(name || "").toLowerCase();
    if (/thể thao|sport/.test(n)) return "⚽";
    if (/thiếu nhi|kid/.test(n)) return "🧸";
    if (/phim/.test(n)) return "🎬";
    if (/quốc tế|international/.test(n)) return "🌍";
    if (/địa phương|local/.test(n)) return "📍";
    if (/htv|tp\.?hcm|hồ chí minh/.test(n)) return "🏙️";
    if (/vtvcab/.test(n)) return "📡";
    if (/sctv/.test(n)) return "📶";
    if (/vtv/.test(n)) return "📺";
    return "📺";
}

function getHomeSections() {
    /* Grid thư mục "Nhóm Kênh" đứng đầu, phía dưới là từng nhóm dạng Horizontal
       để chọn nhanh kênh ngay trang chủ. */
    var arr = [
        { "slug": "tvlive:home", "title": "Nhóm Kênh", "type": "Grid" }
    ];
    var groups = tlvGroupsSorted();
    for (var i = 0; i < groups.length; i++) {
        var g = groups[i];
        if (!g || !g.channels || !g.channels.length) continue;
        arr.push({
            "slug": "tvlive:group:" + g.id,
            "title": tlvGroupIcon(g.name) + " " + g.name,
            "type": "Horizontal"
        });
    }
    return JSON.stringify(arr);
}

function getUrlList(slug) {
    return "tvlive://list/" + encodeURIComponent(slug || "tvlive:home");
}

function parseListResponse(html, apiUrl) {
    var slug = tlvParamSlug(apiUrl);

    /* Trang chủ hoặc danh sách nhóm → trả các NHÓM dạng thư mục */
    if (!slug || slug === "tvlive:home" || slug === "tvlive:groups") {
        return tlvRenderGroups();
    }

    /* tvlive:group:<groupId> → trả kênh của nhóm đó */
    if (slug.indexOf("tvlive:group:") === 0) {
        var gid = slug.substring("tvlive:group:".length);
        return tlvRenderChannels(gid);
    }

    return tlvRenderGroups();
}

function tlvParamSlug(apiUrl) {
    if (!apiUrl) return "";
    var s = String(apiUrl);
    var i = s.indexOf("tvlive://list/");
    if (i < 0) return "";
    var part = s.substring(i + "tvlive://list/".length);
    var pipe = part.indexOf("|");
    if (pipe > -1) part = part.substring(0, pipe);
    try { return decodeURIComponent(part); } catch (e) { return part; }
}

function tlvRenderGroups() {
    var groups = tlvGroupsSorted();
    var allChannels = [];
    groups.forEach(function (g) { allChannels = allChannels.concat(g.channels || []); });
    var items = [{
        "id": "tvlive:group:all",
        "title": "Tất cả kênh",
        "quality": "",
        "episode_current": allChannels.length + " kênh",
        "posterUrl": allChannels.length ? (allChannels[0].logo || "") : "",
        "backdropUrl": allChannels.length ? (allChannels[0].logo || "") : "",
        "year": "",
        "lang": "LIVE",
        "isFolder": true,
        "isCategory": true
    }].concat(groups.map(function (g) {
        return {
            "id": "tvlive:group:" + g.id,
            "title": g.name,
            "quality": "",
            "episode_current": g.channels.length + " kênh",
            "posterUrl": g.channels.length ? (g.channels[0].logo || "") : "",
            "backdropUrl": g.channels.length ? (g.channels[0].logo || "") : "",
            "year": "",
            "lang": "LIVE",
            "isFolder": true,
            "isCategory": true
        };
    }));
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1 }
    });
}

function tlvRenderChannels(groupId) {
    var g = TVLIVE_GROUP[groupId];
    var channels = g ? (g.channels || []).slice() : [];
    if (groupId === "all") {
        channels = [];
        tlvGroupsSorted().forEach(function (x) { channels = channels.concat(x.channels || []); });
    }
    if (!channels.length) return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });

    var items = channels.map(function (c) {
        return {
            "id": "tvlive:channel:" + c.id,
            "title": c.name,
            "quality": "",
            "episode_current": (c.servers ? c.servers.length : 0) + " server",
            "posterUrl": c.logo || "",
            "backdropUrl": c.logo || "",
            "year": "",
            "lang": "LIVE",
            "datasend": groupId === "all" ? "folder=all" : "",
            "isFolder": false
        };
    });
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1 }
    });
}

/* ---------------- detail kênh ---------------- */
/* Bấm 1 kênh → trả MovieDetail chứa TOÀN BỘ kênh trong nhóm làm episodes
   để remote next/prev chuyển kênh luôn. */

function getUrlDetail(slug, datasend) {
    var s = String(slug || "").split("|")[0];

    /* Bấm nhóm kênh (tvlive:group:all hoặc tvlive:group:<id>) → trả thẳng MovieDetail gồm toàn bộ kênh của nhóm */
    if (s.indexOf("tvlive:group:") === 0) {
        var gid0 = s.substring("tvlive:group:".length);
        tlvLoadData();
        var listCh = [];
        if (gid0 === "all") {
            tlvGroupsSorted().forEach(function (x) { listCh = listCh.concat(x.channels || []); });
        } else if (TVLIVE_GROUP[gid0] && TVLIVE_GROUP[gid0].channels) {
            listCh = TVLIVE_GROUP[gid0].channels;
        }
        if (listCh.length > 0 && listCh[0] && listCh[0].id) {
            return tlvChannelDetailJson(listCh[0].id, gid0 === "all" ? "all" : "");
        }
        return "";
    }

    /* Bấm kênh trong nhóm → trả MovieDetail JSON (có episodes = cả nhóm)
       để App mở màn chi tiết + playlist next/prev. */
    if (s.indexOf("tvlive:channel:") === 0) {
        var cid0 = s.substring("tvlive:channel:".length);
        tlvLoadData();
        if (!TVLIVE_MAP[cid0]) return "";
        var folderId = String(datasend || "").indexOf("folder=all") >= 0 ? "all" : "";
        return tlvChannelDetailJson(cid0, folderId);
    }

    /* Episode playlist: URL giả https://tvlive.local/play/<channelId>
       → trả THẲNG JSON stream (App bỏ qua fetch HTML). */
    if (s.indexOf("https://tvlive.local/play/") === 0) {
        var cid1 = s.substring("https://tvlive.local/play/".length);
        return tlvStreamJsonFor(cid1);
    }

    /* Tương thích định dạng cũ + episode server (tvlive:play:<id>|data:srv-N) */
    if (s.indexOf("tvlive:play:") === 0) {
        var full = String(slug || "");
        var tag = tlvExtractServerTag(full);
        var cid2 = tlvExtractChannelId(full);
        return tlvStreamJsonFor(cid2, tag);
    }

    /* Episode id = URL server thật (kèm |data:ch=..&srv=..). Trả NGUYÊN chuỗi
       (giữ phần |data:) để App fetch URL sạch rồi gọi parseDetailResponse với
       datasend → chuyển kênh/next-prev mới resolve đúng. */
    if (/^https?:\/\//i.test(s)) return String(slug || "");

    return "";
}

/* Server ưu tiên 1 còn bật */
function tlvFirstUsableServer(c) {
    if (!c || !Array.isArray(c.servers)) return null;
    var arr = c.servers.slice().sort(function (a, b) {
        return (Number(a.priority) || 999) - (Number(b.priority) || 999);
    });
    for (var i = 0; i < arr.length; i++) {
        if (arr[i] && arr[i].enabled !== false && arr[i].url) return arr[i];
    }
    return null;
}

/* Server có cấu hình DRM (cần trả JSON kèm key) */
function tlvHasDrm(s) {
    if (!s) return false;
    if (s.drm && (s.drm.licenseUrl || (Array.isArray(s.drm.keys) && s.drm.keys.length) || s.drm.license_key)) return true;
    if (s.licenseUrl || s.drmKid || s.drmKey) return true;
    return false;
}

/* Server có URL media trực tiếp, không cần resolve */
function tlvIsDirectMedia(s) {
    if (!s || !s.url) return false;
    var u = String(s.url);
    var t = String(s.type || "").toLowerCase();
    if (/(?:^|\/)shaka\.html(?:\?|$)/i.test(u)) return false;
    if (t === "json" || t === "resolver") return false;
    if (s.provider === "json" || s.provider === "freem3u-resolver") return false;
    return /\.(m3u8|mpd|mp4|ts)(\?|$)/i.test(u);
}

/* ---------------- VietMiTV động ---------------- */
/* Playlist VMTTV công khai (không mã hóa), tải 1 lần, map theo tên chuẩn hóa. */
var TVLIVE_VMTTV_URL = "https://raw.githubusercontent.com/vuminhthanh12/vuminhthanh12/refs/heads/main/vmttv";
var TVLIVE_VMTTV_MAP = null;

function tlvNormName(v) {
    return String(v || "").toLowerCase().normalize("NFD")
        .replace(/[\u0300-\u036f]/g, "")
        .replace(/\b(fullhd|fhd|uhd|4k|8k|hd|sd|hq|plus|update)\b/g, " ")
        .replace(/\([^)]*\)|\[[^\]]*\]/g, " ")
        .replace(/[^a-z0-9]+/g, "")
        .replace(/^kenh/, "");
}

function tlvLoadVmttv() {
    if (TVLIVE_VMTTV_MAP) return TVLIVE_VMTTV_MAP;
    TVLIVE_VMTTV_MAP = {};
    var txt = tlvHttp(TVLIVE_VMTTV_URL, { method: "GET" });
    if (!txt || txt.indexOf("#EXTM3U") < 0) return TVLIVE_VMTTV_MAP;

    var meta = null, metaTvg = "";
    var lines = String(txt).split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        if (line.indexOf("#EXTINF") === 0) {
            var comma = line.lastIndexOf(",");
            meta = comma >= 0 ? line.substring(comma + 1).trim() : "";
            var tm = line.match(/tvg-id="([^"]*)"/i);
            metaTvg = tm ? tm[1] : "";
        } else if (meta && line.charAt(0) !== "#" && /^https?:\/\//i.test(line)) {
            var key = tlvNormName(meta);
            if (key && !TVLIVE_VMTTV_MAP[key]) {
                TVLIVE_VMTTV_MAP[key] = { url: line, name: meta, tvg: metaTvg };
            }
            meta = null; metaTvg = "";
        }
    }
    tlvLog("VMTTV động: " + Object.keys(TVLIVE_VMTTV_MAP).length + " kênh");
    return TVLIVE_VMTTV_MAP;
}

function tlvVmttvFor(c) {
    if (!c) return null;
    var map = tlvLoadVmttv();
    /* Ưu tiên match tvgId, rồi tên chuẩn hóa */
    if (c.tvgId) {
        for (var k in map) {
            if (map[k].tvg && map[k].tvg.toLowerCase() === String(c.tvgId).toLowerCase()) {
                return map[k];
            }
        }
    }
    var key = tlvNormName(c.name);
    return map[key] || null;
}

/* Thứ hạng ưu tiên server: Freem3u → vmttv → json → dash → VietMiTV(giải mã). */
function tlvRank(s) {
    if (!s) return 99;
    var u = String(s.url || "").toLowerCase();
    var t = String(s.type || "").toLowerCase();
    var prov = String(s.provider || "").toLowerCase();
    var sid = String(s.sourceId || "").toLowerCase();
    if (sid === "fpt-dynamic") return 1;
    if (s.dynamicSource || sid === "vmttv-dynamic") return 9;
    if (t === "json" || t === "resolver" || prov === "json" || prov === "freem3u-resolver") return 2;
    if (t === "dash" || u.indexOf(".mpd") > -1 || u.indexOf("shaka.html") > -1) return 3;
    if (/vmttv\.dpdns\.org|vtvdigital\.vn|\/vtvgo\/|\/tv360\//.test(u)) return 1;
    if (/freem3u\.xyz|toiyeuvietnam|vmtv/.test(u)) return 0;
    return 4;
}

/* Danh sách server của kênh, sắp theo Freem3u → vmttv → json → dash → VietMiTV. */
function tlvServersOf(c, cacheOnly) {
    var out = [];
    if (!c) return out;
    var seen = {};
    var arr = (c.servers || []).slice();
    arr.sort(function (a, b) {
        var ra = tlvRank(a), rb = tlvRank(b);
        if (ra !== rb) return ra - rb;
        return (Number(a.priority) || 999) - (Number(b.priority) || 999);
    });
    for (var i = 0; i < arr.length; i++) {
        var s = arr[i];
        if (!s || s.enabled === false || !s.url) continue;
        var key = String(s.url);
        if (seen[key]) continue;
        seen[key] = true;
        out.push(s);
    }
    /* VietMiTV động (cần giải mã) → chèn cuối */
    var vm = tlvVmttvFor(c);
    if (vm && vm.url && !seen[vm.url]) {
        seen[vm.url] = true;
        out.push({
            id: "vmttv-dyn-" + c.id,
            name: "VietMiTV",
            url: vm.url,
            type: "hls",
            sourceId: "vmttv-dynamic",
            dynamicSource: true
        });
    }
    /* FPT Play động → chèn làm server thứ 2 (sau server ưu tiên đầu tiên).
       Link lấy tươi mỗi lần resolve, KHÔNG lưu URL vào JSON. */
    var fpt = tlvFptEntryFor(c, cacheOnly);
    if (fpt) {
        var pos = out.length > 0 ? 1 : 0;
        out.splice(pos, 0, fpt);
    }
    return out;
}

/* Resolve 302: trả URL cuối cùng sau redirect (dùng cho tv360/VTVGo/...).
   Native httpRequest tự follow redirect và trả `url` cuối; fallback Location. */
function tlvFollow302(url, headers, maxHop) {
    var cur = url;
    var h = Object.assign({}, headers || {});
    if (!h["User-Agent"] && !h["user-agent"] && /vmttv|vtvdigital|tv360|vtvgo/i.test(url)) {
        h["User-Agent"] = "okhttp/4.9.0";
    }
    var hops = maxHop || 6;
    for (var i = 0; i < hops; i++) {
        var r = null;
        try {
            /* KHÔNG gửi Range: tv360/VTVGo trả nhầm Error.mp4 khi có Range. */
            r = httpRequest(cur, { method: "GET", headers: Object.assign({}, h) });
        } catch (e) { return cur; }
        if (!r) return cur;
        if (r.url && /^https?:\/\//i.test(r.url) && r.url !== cur) return r.url;
        if (r.headers) {
            var loc = r.headers.location || r.headers.Location;
            if (loc) { cur = tlvAbsUrl(loc, cur); continue; }
        }
        return (r.url && /^https?:\/\//i.test(r.url)) ? r.url : cur;
    }
    return cur;
}

/* Resolve 1 server → {url, mimeType, drm...} hoặc null */
function tlvResolveOne(s) {
    var url = String(s.url || "");
    var type = String(s.type || "").toLowerCase();

    /* FPT Play: lấy link tươi qua API (không dùng URL lưu sẵn) */
    if (s.sourceId === "fpt-dynamic" || type === "fpt") return tlvFptResolve(s);

    if (!url) return null;

    /* shaka.html wrapper */
    if (/(?:^|\/)shaka\.html(?:\?|$)/i.test(url)) return tlvFromShaka(s, url);
    /* json getlink */
    if (type === "json" || s.provider === "json") return tlvFromJson(s);
    /* resolver freem3u */
    if (type === "resolver" || s.provider === "freem3u-resolver") {
        if (/\.(m3u8|mpd|mp4|ts)(\?|$)/i.test(url) || /\/VTVGo\/|\/tv360\//i.test(url)) {
            return tlvFromDirect(s, url);
        }
        return tlvFromResolver(s);
    }
    /* trực tiếp (hls/dash/mp4) */
    return tlvFromDirect(s, url);
}

/* Trả JSON stream cho KÊNH.
   serverTag = "srv-N": chọn đúng server đó trước, các server khác sau.
   Không có tag: xoay từ server ưu tiên. */
function tlvStreamJsonFor(channelId, serverTag) {
    tlvLoadData();
    var ch = TVLIVE_MAP[channelId];
    if (!ch) return "";

    var servers = tlvServersOf(ch, true);
    var order = servers.slice();
    var triedFpt = false;
    for (var fi = 0; fi < servers.length; fi++) {
        if (servers[fi] && servers[fi].sourceId === "fpt-dynamic") { triedFpt = true; break; }
    }

    if (serverTag) {
        var want = parseInt(String(serverTag).replace("srv-", ""), 10);
        if (!isNaN(want) && want >= 0 && want < servers.length) {
            var picked = servers[want];
            order = [picked].concat(servers.filter(function (s, i) { return i !== want; }));
        }
    }

    for (var i = 0; i < order.length; i++) {
        var sv = order[i];
        var out = null;
        try { out = tlvResolveOne(sv); } catch (e) {
            tlvLog("resolve " + (sv.name || "?") + " lỗi: " + (e && e.message ? e.message : e));
            out = null;
        }
        if (out && out.url) {
            tlvLog("kênh " + channelId + " → " + (sv.name || "?") + " OK");
            return JSON.stringify(out);
        }
    }
    if (!triedFpt) {
        var lazyFpt = tlvFptEntryFor(ch, false);
        if (lazyFpt) {
            try {
                var fptOut = tlvResolveOne(lazyFpt);
                if (fptOut && fptOut.url) {
                    tlvLog("kênh " + channelId + " → FPT Play (fallback) OK");
                    return JSON.stringify(fptOut);
                }
            } catch (eFpt) {
                tlvLog("resolve FPT fallback lỗi: " + (eFpt && eFpt.message ? eFpt.message : eFpt));
            }
        }
    }
    tlvLog("kênh " + channelId + " hết server khả dụng");
    return "";
}

/* Detail kênh: mỗi episode là một kênh; ids[] là các server của kênh đó. */
function tlvChannelDetailJson(channelId, folderId) {
    tlvLoadData();
    var ch = TVLIVE_MAP[channelId];
    if (!ch) return "";

    var g = TVLIVE_GROUP[ch.groupId];
    var channels = g && g.channels ? g.channels.slice() : [ch];
    if (folderId === "all") {
        channels = [];
        tlvGroupsSorted().forEach(function (x) { channels = channels.concat(x.channels || []); });
    }
    if (channelId !== "all") {
        channels = channels.filter(function (c) { return c && c.id; });
    }
    var at = -1;
    channels.forEach(function (c, i) { if (c.id === ch.id) at = i; });
    if (at > 0) channels.unshift(channels.splice(at, 1)[0]);

    var episodes = channels.map(function (c) {
        var sources = tlvServersOf(c, true);
        var ids = [];
        sources.forEach(function (source) {
            var u = String(source.url || "");
            if (source.sourceId !== "fpt-dynamic" && !/^https?:\/\//i.test(u)) return;
            var n = ids.length + 1;
            ids.push({
                name: "Server " + n,
                url: tlvVurl(c.id, n),
                datasend: "id=" + encodeURIComponent(c.id) + "&server=" + n
            });
        });
        var hasSrc = ids.length > 0;
        return {
            id: hasSrc ? tlvVurl(c.id, 1) : "",
            name: c.name,
            slug: "k-" + c.id,
            thumb: c.logo || "",
            ids: ids
        };
    });

    return JSON.stringify({
        id: "tvlive:detail:" + channelId,
        title: ch.name,
        originName: ch.name,
        posterUrl: ch.logo || "",
        backdropUrl: ch.logo || "",
        description: "Nhóm: " + (g ? g.name : "") + "\\n" + episodes.length + " kênh.",
        quality: "Live",
        status: "Trực tiếp",
        category: g ? g.name : "",
        episode_current: episodes.length + " kênh",
        country: "Việt Nam",
        lang: "LIVE",
        servers: [{ name: "Kênh", episodes: episodes }]
    });
}

/* ---------------- phát kênh ---------------- */

/* Lấy biến từ query/pipe-data: ch=, srv= (chấp nhận ? & ; : | trước key). */
function tlvQ(src, key) {
    var s = String(src || "");
    var m = s.match(new RegExp("[?&;:|]" + key + "=([^&;|]+)"));
    if (m) return m[1];
    m = s.match(new RegExp("^" + key + "=([^&;|]+)"));
    return m ? m[1] : "";
}

function parseDetailResponse(html, apiUrl, datasend) {
    var src = String(apiUrl || "") + "|" + String(datasend || "");

    /* Link ảo ?id=<kênh>&server=<n> (n: 1-based) — ưu tiên. */
    var cid = tlvQ(src, "id");
    if (cid) { try { cid = decodeURIComponent(cid); } catch (e) {} }

    /* Tương thích định dạng cũ: ch=, tvlive:*, versionDetail. */
    if (!cid) {
        cid = tlvQ(src, "ch");
        if (cid) { try { cid = decodeURIComponent(cid); } catch (e) {} }
    }
    if (!cid) cid = tlvExtractChannelId(String(apiUrl || "")) || tlvExtractChannelId(String(datasend || ""));
    if (!cid) {
        tlvLog("parseDetailResponse: không xác định được channelId (apiUrl=" + String(apiUrl || "").slice(0, 120) + ")");
        return JSON.stringify({ url: "", isEmbed: false });
    }

    /* server= 1-based → index 0-based. */
    var tag = "";
    var srvNo = tlvQ(src, "server");
    if (srvNo !== "") {
        var n = parseInt(srvNo, 10);
        if (!isNaN(n)) tag = "srv-" + (n > 0 ? n - 1 : 0);
    }
    if (!tag) {
        var srvOld = tlvQ(src, "srv");
        if (srvOld !== "") tag = "srv-" + srvOld;
        else tag = tlvExtractServerTag(src);
    }

    tlvLog("parseDetailResponse: id=" + cid + " " + tag);
    var out = tlvStreamJsonFor(cid, tag);
    if (!out) {
        tlvLog("parseDetailResponse: không resolve được " + cid + " " + tag);
        return JSON.stringify({ url: "", isEmbed: false });
    }
    return out;
}

/* Bóc server tag "srv-N" từ data:... */
function tlvExtractServerTag(v) {
    if (!v) return "";
    var m = String(v).match(/srv-(\d+)/);
    return m ? ("srv-" + m[1]) : "";
}

/* Bóc channelId từ nhiều định dạng chuỗi khác nhau */
function tlvExtractChannelId(v) {
    if (!v) return "";
    var s = String(v);
    var m;

    m = s.match(/tvlive\.local\/play\/([A-Za-z0-9_-]+)/);
    if (m) return m[1];

    m = s.match(/tvlive:play:([A-Za-z0-9_-]+)/);
    if (m) return m[1];

    m = s.match(/tvlive:channel:([A-Za-z0-9_-]+)/);
    if (m) return m[1];

    m = s.match(/[?&;:|]ch=([A-Za-z0-9_%.-]+)/);
    if (m) { try { return decodeURIComponent(m[1]); } catch (e) { return m[1]; } }

    return "";
}

function tlvResolveServer(s) {
    var url = String(s.url || "");
    var type = String(s.type || "").toLowerCase();

    /* Dữ liệu đã resolve gần đây thì dùng lại nếu còn hạn */
    var cached = TVLIVE_RESOLVED[s.id];
    if (cached && cached.at && (Date.now() - cached.at < 5 * 60 * 1000)) {
        return cached.out;
    }

    var out = null;

    /* 1. shaka.html?videoUrl=<mpd>&keys=kid:key  → DASH + ClearKey */
    if (/(?:^|\/)shaka\.html(?:\?|$)/i.test(url)) {
        out = tlvFromShaka(s, url);
    }
    /* 2. json getlink (VieON...) */
    else if (type === "json" || (s.provider === "json")) {
        out = tlvFromJson(s);
    }
    /* 3. resolver freem3u play.json */
    else if (type === "resolver" || s.provider === "freem3u-resolver") {
        if (/\.(m3u8|mpd|mp4|ts)(\?|$)/i.test(url) || /\/VTVGo\/|\/tv360\//i.test(url)) {
            out = tlvFromDirect(s, url);
        } else {
            out = tlvFromResolver(s);
        }
    }
    /* 4. hls / dash / mp4 trực tiếp */
    else {
        out = tlvFromDirect(s, url);
    }

    if (out && out.url) {
        TVLIVE_RESOLVED[s.id] = { at: Date.now(), out: out };
    }
    return out;
}

/* URL này là stream HLS (không phải DASH/mp4) */
function tlvIsHlsTarget(u) {
    u = String(u || "");
    if (/\.mpd(\?|$)/i.test(u)) return false;
    if (/\.mp4(\?|$)/i.test(u)) return false;
    return true;
}

/* URL cần follow 302 (endpoint chuyển hướng, không phải file media trực tiếp) */
function tlvNeeds302(u) {
    u = String(u || "");
    if (/\/tv360\/|\/VTVGo\/|\/index\.php\/live\.m3u8/i.test(u)) return true;
    if (/\/c\.php/i.test(u)) return true;
    /* freem3u endpoint: play.m3u8?vid= → 302 → tv360 master */
    if (/\/api\/live\/play\.m3u8/i.test(u)) return true;
    return false;
}

/* Với HLS: tải playlist, nếu là MASTER (có EXT-X-STREAM-INF với variant
   tương đối) thì trả m3u8Content + baseUrl để native tự chuẩn hóa đường dẫn.
   Tránh lỗi native ghép variant vào sai base → 404.
   Nếu là media playlist (segment .ts) hoặc DASH/mp4 thì trả url trực tiếp. */
function tlvFinalizeHls(out, url, headers) {
    if (!out || !out.url) return out;
    var u = String(out.url);
    if (/\.mpd(\?|$)/i.test(u)) return out;   /* DASH: giữ nguyên */

    var body = tlvHttp(u, headers ? { headers: headers } : {});
    if (!body || body.indexOf("#EXTM3U") !== 0) return out;

    var isMaster = /#EXT-X-STREAM-INF/i.test(body);
    var hasRelative = false;
    if (isMaster) {
        var lines = body.split("\n");
        for (var i = 0; i < lines.length; i++) {
            var ln = lines[i].trim();
            if (!ln || ln.charAt(0) === "#") continue;
            if (ln.indexOf("http") !== 0) { hasRelative = true; break; }
        }
    }
    /* Kiểm tra playlist có chứa variant URL kèm token thời hạn (exp, token, hmac, sign, t=, e=, key=, auth=...) */
function tlvHasTimeToken(body) {
    return /[?&](exp|token|hmac|sign|t|e|key|auth)=[^&\s]+/i.test(body);
}

    if (isMaster || hasRelative || /#EXT-X-KEY/i.test(body)) {
        var realBase = tlvResolveFinalUrl(u, headers);
        /* Chỉ dùng m3u8Content khi base là URL file .m3u8 thật
           (không phải endpoint redirect dạng play.m3u8?vid=...).
           Nếu base vẫn chứa query redirect → để native tự follow URL gốc. */
        var baseOk = /\.m3u8(?::\d+)?(\?|$)/i.test(realBase) &&
                     realBase.indexOf("play.m3u8") < 0 &&
                     realBase.indexOf("/api/live/") < 0;
        if (baseOk) {
            body = tlvAbsolutizePlaylist(body, realBase);
            out.m3u8Content = body;
            out.baseUrl = realBase;
            out.mimeType = "application/x-mpegURL";
            tlvLog("HLS master → m3u8Content base=" + realBase.slice(0, 70));
        } else if (isMaster && !hasRelative) {
            /* Master variant tuyệt đối (vmttv/tv360/freem3u...).
               NẾU có token thời hạn → KHÔNG set m3u8Content, để native tự fetch URL gốc
               lấy playlist tươi (token mới). Chỉ set khi KHÔNG có token. */
            if (!tlvHasTimeToken(body)) {
                out.m3u8Content = body;
                out.baseUrl = /^https?:\/\//i.test(realBase) ? realBase : u;
                out.mimeType = "application/x-mpegURL";
                tlvLog("HLS master (variant tuyệt đối, KHÔNG token) → m3u8Content");
            } else {
                tlvLog("HLS master (variant tuyệt đối CÓ token) → bỏ m3u8Content, native tự fetch");
            }
        } else {
            /* Không chắc base → trả URL gốc, native tự follow redirect */
            tlvLog("HLS master base không chắc (" + realBase.slice(0, 50) + ") → để native tự xử lý");
        }
    }
    return out;
}

/* Nếu m3u8Content còn dòng tương đối (base không lấy được sau redirect),
   chọn variant có bandwidth thấp nhất, resolve tuyệt đối rồi thay bằng
   media playlist trực tiếp — tránh native ghép sai base → 404. */
function tlvFlattenMaster(out) {
    if (!out || !out.m3u8Content) return out;
    /* baseUrl phải là URL tuyệt đối hợp lệ mới flatten */
    if (!/^https?:\/\//i.test(out.baseUrl || "")) return out;
    var body = out.m3u8Content;
    if (!/#EXT-X-STREAM-INF/i.test(body)) return out;

    var lines = body.split("\n");
    var best = "";
    var bestBw = Infinity;
    var pendingBw = 0;
    for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].trim();
        if (ln.indexOf("#EXT-X-STREAM-INF") === 0) {
            var mm = ln.match(/BANDWIDTH=(\d+)/);
            pendingBw = mm ? parseInt(mm[1], 10) : 999999;
        } else if (ln && ln.charAt(0) !== "#") {
            if (pendingBw < bestBw) { bestBw = pendingBw; best = ln; }
            pendingBw = 999999;
        }
    }
    if (!best) return out;

    /* best có thể tương đối → ghép base */
    var abs = tlvAbsUrl(best, out.baseUrl || out.url);
    /* tải media playlist thật của variant này */
    var h = out.headers || null;
    var sub = tlvHttp(abs, h ? { headers: h } : {});
    if (sub && sub.indexOf("#EXTM3U") === 0) {
        out.m3u8Content = tlvAbsolutizePlaylist(sub, abs);
        out.baseUrl = abs;
        out.url = abs;
        tlvLog("flatten master → variant " + abs.slice(0, 70));
    } else {
        /* Không tải được → trả URL tuyệt đối variant, bỏ master */
        out.url = abs;
        out.m3u8Content = "";
        out.baseUrl = "";
    }
    return out;
}

/* Lấy URL cuối sau chuỗi redirect (dùng HEAD hoặc đọc header Location) */
function tlvResolveFinalUrl(url, headers) {
    var cur = url;
    var h = Object.assign({}, headers || {});
    if (!h["User-Agent"] && !h["user-agent"] && /vmttv|vtvdigital|tv360|vtvgo/i.test(url)) {
        h["User-Agent"] = "okhttp/4.9.0";
    }
    for (var hop = 0; hop < 6; hop++) {
        var r = null;
        try {
            if (typeof httpRequest === "function") {
                r = httpRequest(cur, { method: "GET", headers: Object.assign({}, h) });
            }
        } catch (e) { return cur; }
        if (!r) return cur;
        if (r.url && /^https?:\/\//i.test(r.url) && r.url !== cur) return r.url;
        if (r.headers) {
            var L = r.headers.location || r.headers.Location;
            if (L) { cur = tlvAbsUrl(L, cur); continue; }
        }
        if (r.body && String(r.body).indexOf("#EXTM3U") === 0) return cur;
        return (r.url && /^https?:\/\//i.test(r.url)) ? r.url : cur;
    }
    return cur;
}

/* Ghép URL tương đối thành tuyệt đối theo base */
function tlvAbsUrl(rel, base) {
    if (!rel) return base;
    if (/^https?:\/\//i.test(rel)) return rel;
    var m = String(base).match(/^(https?:\/\/[^\/]+)(\/[^?#]*)?/i);
    var origin = m ? m[1] : "";
    if (rel.charAt(0) === "/") return origin + rel;
    var path = String(base).split("?")[0];
    path = path.substring(0, path.lastIndexOf("/") + 1);
    return path + rel;
}

/* Rewrite mọi dòng URL tương đối trong playlist thành tuyệt đối */
function tlvAbsolutizePlaylist(body, base) {
    var lines = String(body).split("\n");
    var outLines = [];
    for (var i = 0; i < lines.length; i++) {
        var ln = lines[i];
        var t = ln.trim();
        if (t && t.charAt(0) !== "#") {
            outLines.push(tlvAbsUrl(t, base));
        } else if (t.indexOf("#EXT-X-KEY") === 0 || t.indexOf("#EXT-X-MAP") === 0) {
            outLines.push(t.replace(/URI="([^"]+)"/, function (m, uri) {
                return 'URI="' + tlvAbsUrl(uri, base) + '"';
            }));
        } else {
            outLines.push(ln);
        }
    }
    return outLines.join("\n");
}

/* HLS/DASH trực tiếp, có thể kèm DRM từ server */
function tlvFromDirect(s, url) {
    var hdr = tlvHeadersFrom(s);

    /* Đây là HLS: nếu URL là endpoint redirect (tv360/VTVGo/index.php...),
       resolve 302 để lấy URL CDN thật — native không tự follow được. */
    var finalUrl = url;
    if (tlvIsHlsTarget(url) && tlvNeeds302(url)) {
        finalUrl = tlvFollow302(url, hdr, 5);
        tlvLog("302 → " + String(finalUrl).slice(0, 70));
    }

    var mime = tlvMime(finalUrl);
    var isHls = tlvIsHlsTarget(finalUrl);

    var out = {
        url: finalUrl,
        isEmbed: false,
        mimeType: mime
    };
    if (hdr) out.headers = hdr;

    var drm = s.drm;
    if (drm) {
        if (drm.licenseUrl) {
            out.drmType = drm.type || "clearkey";
            out.licenseUrl = drm.licenseUrl;
            if (drm.headers) out.drmHeaders = drm.headers;
        } else {
            var pair = tlvDrmPair(drm);
            if (pair) {
                out.drmType = "clearkey";
                out.drmKid = pair.kid;
                out.drmKey = pair.k;
            }
        }
    }

    /* HLS (live/VOD): dùng vax.local/fetch để native reload playlist tự động,
       rewrite relative path, proxy segment + header — KHÔNG dùng m3u8Content.
       ExoPlayer native tự reload playlist live window, vax.local fetch upstream tươi mỗi lần. */
    if (isHls && !out.drmType) {
        var vaxUrl = "https://vax.local/fetch?url=" + encodeURIComponent(finalUrl);
        if (hdr) {
            if (hdr.Referer) vaxUrl += "&referer=" + encodeURIComponent(hdr.Referer);
            if (hdr.Origin) vaxUrl += "&origin=" + encodeURIComponent(hdr.Origin);
            if (hdr["User-Agent"] || hdr["user-agent"]) vaxUrl += "&ua=" + encodeURIComponent(hdr["User-Agent"] || hdr["user-agent"]);
            if (hdr.Cookie) vaxUrl += "&cookie=" + encodeURIComponent(hdr.Cookie);
        }
        out.url = vaxUrl;
        out.mimeType = "application/x-mpegURL";
        tlvLog("HLS → vax.local/fetch " + vaxUrl.slice(0, 80));
        return out;
    }

    /* DASH/MP4 không DRM: trả URL trực tiếp (ExoPlayer native tự xử lý) */
    if (!out.drmType) {
        return out;
    }

    return out;
}

/* Lấy cặp kid/key hợp lệ từ drm dù dữ liệu bị hỏng.
   - Ưu tiên drm.keys[] có kid/k đúng dạng hex/base64
   - Fallback: parse drm.license_key JWK ({"keys":[{"kid":..,"k":..}]}) */
/* Giải base64/base64url → hex (native ClearKey cần hex). */
function tlvB64ToHex(v) {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    var s = String(v || "").replace(/-/g, "+").replace(/_/g, "/").replace(/=+$/, "");
    var hex = "", bits = 0, val = 0;
    for (var i = 0; i < s.length; i++) {
        var idx = chars.indexOf(s.charAt(i));
        if (idx < 0) continue;
        val = (val << 6) | idx;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            hex += ("0" + ((val >> bits) & 0xff).toString(16)).slice(-2);
        }
    }
    return hex;
}

/* Chuẩn hóa KID/KEY về hex; đã là hex 16/32 byte thì giữ. */
function tlvDrmToHex(v) {
    var s = String(v || "").replace(/^["\s\\]+|["\s\\]+$/g, "");
    if (!s) return "";
    if (/^[0-9a-fA-F]{32}$/.test(s) || /^[0-9a-fA-F]{64}$/.test(s)) return s.toLowerCase();
    return tlvB64ToHex(s);
}

function tlvDrmPair(drm) {
    if (!drm) return null;

    /* 1. JWK gốc trong license_key → base64url → hex */
    var raw = drm.license_key;
    if (raw) {
        var txt = String(raw).replace(/\\"/g, '"').replace(/\\\\/g, "\\");
        try {
            var j = JSON.parse(txt);
            if (j && Array.isArray(j.keys) && j.keys.length) {
                var jk = j.keys[0];
                if (jk && jk.kid && jk.k) {
                    var hk = tlvDrmToHex(jk.kid), hkey = tlvDrmToHex(jk.k);
                    if (/^[0-9a-f]{32}([0-9a-f]{32})?$/.test(hk) &&
                        /^[0-9a-f]{32}([0-9a-f]{32})?$/.test(hkey)) {
                        return { kid: hk, k: hkey };
                    }
                }
            }
        } catch (e) {}
    }

    /* 2. drm.keys[] — chỉ nhận cặp hex hợp lệ */
    if (Array.isArray(drm.keys)) {
        for (var i = 0; i < drm.keys.length; i++) {
            var o = drm.keys[i];
            if (!o) continue;
            var kid = tlvDrmToHex(o.kid), key = tlvDrmToHex(o.k);
            if (/^[0-9a-f]{32}([0-9a-f]{32})?$/.test(kid) &&
                /^[0-9a-f]{32}([0-9a-f]{32})?$/.test(key)) {
                return { kid: kid, k: key };
            }
        }
    }
    return null;
}

/* shaka.html bọc sẵn manifest DASH + ClearKey trong query */
function tlvFromShaka(s, url) {
    var videoUrl = "", kid = "", key = "", keys = "";
    var qi = url.indexOf("?");
    if (qi > -1) {
        var qs = url.substring(qi + 1).split("&");
        qs.forEach(function (pair) {
            var eq = pair.indexOf("=");
            if (eq < 0) return;
            var k = pair.substring(0, eq);
            var v = pair.substring(eq + 1);
            try { v = decodeURIComponent(v); } catch (e) {}
            if (k === "videoUrl") videoUrl = v;
            else if (k === "keyId") kid = v;
            else if (k === "key") key = v;
            else if (k === "keys") keys = v;
        });
    }
    if (!videoUrl) return null;

    if ((!kid || !key) && keys && keys.indexOf(":") > 0) {
        var at = keys.indexOf(":");
        kid = keys.substring(0, at);
        key = keys.substring(at + 1);
    }

    var out = {
        url: videoUrl,
        isEmbed: false,
        mimeType: "application/dash+xml"
    };
    var hdr = tlvHeadersFrom(s);
    if (hdr) out.headers = hdr;

    if (kid && key) {
        out.drmType = "clearkey";
        out.drmKid = tlvDrmToHex(kid);
        out.drmKey = tlvDrmToHex(key);
    }
    return out;
}

/* JSON getlink: POST/GET tới server.url, đọc jsonPath */
function tlvFromJson(s) {
    var cfg = s.httpConfig || {};
    var method = String(cfg.method || "GET").toUpperCase();
    var opts = {
        method: method,
        headers: cfg.headers || {}
    };
    if (cfg.body && method !== "GET") opts.body = cfg.body;

    var json = tlvHttpJson(s.url, opts);
    if (!json) return null;

    var path = s.jsonPath || "link_play";
    var val = tlvGet(json, path);
    if (!val) val = tlvGet(json, "hls_link_play");
    if (!val) val = tlvGet(json, "dash_link_play");
    if (!val || typeof val !== "string") return null;

    var out = { url: val, isEmbed: false, mimeType: tlvMime(val) };
    var hdr = tlvHeadersFrom(s);
    if (hdr) out.headers = hdr;
    out = tlvFlattenMaster(tlvFinalizeHls(out, val, hdr));
    return out;
}

/* Resolver 3 bước freem3u: play.json → config → getlink */
function tlvFromResolver(s) {
    var resolverUrl = s.resolverUrl || s.url;
    var cfgJson = tlvHttpJson(resolverUrl, { method: "GET" });
    if (!cfgJson) return null;

    var cfg = (cfgJson.data && typeof cfgJson.data === "object") ? cfgJson.data : cfgJson;
    var target = cfg.url || cfg.stream || cfg.link;
    if (!target) {
        var direct = tlvGet(cfgJson, s.jsonPath || "link_play");
        if (direct && typeof direct === "string") {
            return { url: direct, isEmbed: false, mimeType: tlvMime(direct) };
        }
        return null;
    }

    var headers = Object.assign(
        {},
        (cfgJson.headers || {}),
        (cfg.headers || {}),
        ((cfg.httpConfig && cfg.httpConfig.headers) || {})
    );
    var method = String((cfg.httpConfig && cfg.httpConfig.method) || "GET").toUpperCase();
    var opts = { method: method };
    if (Object.keys(headers).length) opts.headers = headers;
    if (cfg.httpConfig && cfg.httpConfig.body && method !== "GET") opts.body = cfg.httpConfig.body;

    var json = tlvHttpJson(target, opts);
    if (!json) return null;

    var path = cfg.jsonPath || s.jsonPath || "link_play";
    var val = tlvGet(json, path);
    if (!val && typeof json === "string" && /^https?:\/\//i.test(json)) val = json;
    if (!val || typeof val !== "string") return null;

    var out = { url: val, isEmbed: false, mimeType: tlvMime(val) };
    if (Object.keys(headers).length) out.headers = headers;
    out = tlvFlattenMaster(tlvFinalizeHls(out, val, Object.keys(headers).length ? headers : null));
    return out;
}

function tlvHeadersFrom(s) {
    var h = {};
    if (s.headers && typeof s.headers === "object") Object.assign(h, s.headers);
    if (s.ua) h["User-Agent"] = s.ua;
    if (s.referrer) h["Referer"] = s.referrer;
    return Object.keys(h).length ? h : null;
}

function tlvMime(url) {
    var u = String(url || "").toLowerCase();
    if (u.indexOf(".mpd") > -1) return "application/dash+xml";
    if (u.indexOf(".mp4") > -1) return "video/mp4";
    if (u.indexOf(".m3u8") > -1) return "application/x-mpegURL";
    return "";
}

/* ---------------- search: tìm kênh theo tên ---------------- */

function getUrlSearch(keyword) {
    return "tvlive://search/" + encodeURIComponent(String(keyword || ""));
}

function parseSearchResponse(html, apiUrl) {
    var kw = "";
    var m = String(apiUrl || "").match(/tvlive:\/\/search\/([^|]+)/);
    if (m) {
        try { kw = decodeURIComponent(m[1]); } catch (e) { kw = m[1]; }
    }
    tlvLoadData();

    var q = kw.trim().toLowerCase();
    if (!q) return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });

    var norm = function (v) {
        return String(v || "").toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
    };
    var nq = norm(q);

    var items = [];
    Object.keys(TVLIVE_MAP).forEach(function (id) {
        var c = TVLIVE_MAP[id];
        if (norm(c.name).indexOf(nq) > -1 || norm(c.id).indexOf(nq) > -1) {
            items.push({
                "id": "tvlive:channel:" + c.id,
                "title": c.name,
                "quality": "",
                "episode_current": (c.servers ? c.servers.length : 0) + " server",
                "posterUrl": c.logo || "",
                "backdropUrl": c.logo || "",
                "year": "",
                "lang": "LIVE",
                "isFolder": false
            });
        }
    });

    return JSON.stringify({
        items: items.slice(0, 100),
        pagination: { currentPage: 1, totalPages: 1 }
    });
}