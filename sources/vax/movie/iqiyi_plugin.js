/* ============================================================================
 * iQIYI VAX/Native plugin  (port từ vBook "12_iQIYI")
 * Phần 1: lớp tương thích (shim) chạy trước shared.js
 * ==========================================================================*/
var IQ_VAX_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

function iqVaxLog(message) {
  try { console.log("[iQIYI] " + message); } catch (e) {}
}

/* fetch đồng bộ dựa trên cầu nối native httpRequest (QuickJS không có fetch async). */
function fetch(url, options) {
  options = options || {};
  var body = "";
  var status = 0;
  var ok = false;
  var headers = options.headers || {};
  var hasUA = false, hasRef = false;
  for (var hk in headers) {
    if (!headers.hasOwnProperty(hk)) continue;
    var lk = String(hk).toLowerCase();
    if (lk === "user-agent") hasUA = true;
    if (lk === "referer") hasRef = true;
  }
  if (!hasUA) headers["User-Agent"] = IQ_VAX_UA;
  if (!hasRef) headers["Referer"] = "https://www.iq.com/";
  var req = {
    method: options.method || "GET",
    headers: headers,
    timeout: options.timeout || 10000,
    noCookie: !!options.noCookie
  };
  if (options.body != null) req.body = options.body;
  for (var attempt = 0; attempt < 2; attempt++) {
    body = "";
    status = 0;
    ok = false;
    try {
      var r = httpRequest(url, req);
      if (r) {
        body = String(r.body || "");
        status = Number(r.status || 0);
        ok = !!(r.isSuccessful || r.ok || (status >= 200 && status < 300));
      }
    } catch (e) {
      try { iqVaxLog("fetch error " + (e && e.message ? e.message : e)); } catch (e2) {}
    }
    if (ok && body) break;
    if (status >= 400 && status < 500) break;
    if (attempt < 1) {
      try { iqVaxLog("fetch retry " + String(url).slice(0, 120)); } catch (e3) {}
    }
  }
  return { ok: ok, status: status, text: function () { return body; } };
}

/* localStorage / cacheStorage / console dự phòng khi môi trường thiếu. */
var iqVaxMemory = {};
if (typeof localStorage === "undefined" || !localStorage || !localStorage.getItem) {
  var localStorage = {
    getItem: function (k) { return Object.prototype.hasOwnProperty.call(iqVaxMemory, k) ? iqVaxMemory[k] : null; },
    setItem: function (k, v) { iqVaxMemory[k] = String(v); },
    removeItem: function (k) { delete iqVaxMemory[k]; }
  };
}
if (typeof cacheStorage === "undefined" || !cacheStorage || !cacheStorage.getItem) {
  var cacheStorage = {
    getItem: function (k) { return Object.prototype.hasOwnProperty.call(iqVaxMemory, "c:" + k) ? iqVaxMemory["c:" + k] : null; },
    setItem: function (k, v) { iqVaxMemory["c:" + k] = String(v); },
    removeItem: function (k) { delete iqVaxMemory["c:" + k]; }
  };
}
if (typeof console === "undefined" || !console) {
  var console = { log: function () {}, error: function () {}, warn: function () {}, info: function () {} };
}
var BASE_URL = "https://www.iq.com";
var PCW_API = "https://pcw-api.iq.com/api";
var IQ_PAGE_API = "https://api.iq.com/page/pcw_common";
var IQ_HISTORY_API = "https://rcd.iq.com/apis/mbd/i18n/download.action";
var CACHE_VIDEO = "https://cache-video.iq.com";
var INTL_CACHE_VIDEO = "https://intl-api.iq.com/3f4/cache-video.iq.com";
var DATA_VIDEO = "https://data.video.iqiyi.com";
var META_VIDEO = "https://meta.video.iqiyi.com";
var REFERER = BASE_URL + "/";
var IQ_VTT_CACHE_INDEX_KEY = "iq:vtt:index:v1";
var IQ_VTT_CACHE_PREFIX = "iq:vtt:v1:";
var IQ_VTT_CACHE_MAX_VIDEOS = 4;
var BID_LABELS = {
    "100": "240P",
    "200": "360P",
    "300": "480P",
    "500": "720P",
    "600": "1080P",
    "610": "1080P50",
    "700": "2K",
    "800": "4K"
};
var SUB_LANGS = {
    "1": "zh_CN",
    "2": "zh_TW",
    "3": "en",
    "4": "ko",
    "5": "ja",
    "18": "th",
    "21": "my",
    "23": "vi",
    "24": "id",
    "26": "es",
    "27": "pt",
    "28": "ar"
};

function trimText(value) {
    if (value == null) return "";
    return String(value).replace(/\s+/g, " ").replace(/^\s+|\s+$/g, "");
}

function safeJsonParse(text) {
    try {
        return JSON.parse(String(text || ""));
    } catch (e) {
        return null;
    }
}

function isArray(value) {
    return Object.prototype.toString.call(value) === "[object Array]";
}

function getStoredValue(key) {
    try {
        if (typeof localStorage !== "undefined" && localStorage && localStorage.getItem) return localStorage.getItem(key) || "";
    } catch (e) {}
    return "";
}

function setStoredValue(key, value) {
    try {
        if (typeof localStorage !== "undefined" && localStorage && localStorage.setItem) localStorage.setItem(key, value);
    } catch (e) {}
}

function getSessionCacheValue(key) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage && cacheStorage.getItem) return cacheStorage.getItem(key) || "";
    } catch (e) {}
    return "";
}

function setSessionCacheValue(key, value) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage && cacheStorage.setItem) {
            cacheStorage.setItem(key, value);
            return true;
        }
    } catch (e) {}
    return false;
}

function removeSessionCacheValue(key) {
    try {
        if (typeof cacheStorage !== "undefined" && cacheStorage && cacheStorage.removeItem) cacheStorage.removeItem(key);
    } catch (e) {}
}

function buildQuery(params, keepEmpty) {
    var parts = [];
    for (var key in params) {
        if (!params.hasOwnProperty(key)) continue;
        if (params[key] == null) continue;
        if (!keepEmpty && params[key] === "") continue;
        parts.push(encodeURIComponent(key) + "=" + encodeURIComponent(String(params[key])));
    }
    return parts.join("&");
}

function fetchText(url, options) {
    options = options || {};
    options.headers = options.headers || {};
    if (!options.headers.Accept && !options.headers.accept) options.headers.Accept = "application/json,text/plain,*/*";
    if (!options.headers.Referer && !options.headers.referer) options.headers.Referer = REFERER;
    var response = fetch(url, options);
    var text = "";
    try {
        text = String(response.text() || "");
    } catch (e) {}
    return {
        status: response && typeof response.status !== "undefined" ? response.status : 0,
        ok: !!(response && response.ok),
        text: text
    };
}

function apiGet(url, params, referer) {
    var query = buildQuery(params || {}, false);
    var result = fetchText(url + (query ? "?" + query : ""), {
        headers: { Referer: referer || REFERER }
    });
    var json = safeJsonParse(result.text);
    if (!json) throw new Error("iQIYI API không trả JSON: HTTP " + result.status);
    if (String(json.code) !== "0" && String(json.code) !== "A00000") {
        throw new Error(formatIqError(json.code, json.msg || json.message || ""));
    }
    return json.data || {};
}

function pageApiGet(url, params, referer) {
    var query = buildQuery(params || {}, true);
    var result = fetchText(url + (query ? "?" + query : ""), {
        headers: { Referer: referer || REFERER }
    });
    var json = safeJsonParse(result.text);
    if (!json) throw new Error("iQIYI page API không trả JSON: HTTP " + result.status);
    if (String(json.code) !== "0" && String(json.code) !== "A00000") {
        throw new Error(formatIqError(json.code, json.errorReason || json.msg || json.message || ""));
    }
    return json;
}

function formatIqError(code, message) {
    code = String(code == null ? "" : code);
    message = trimText(message);
    if (code === "A00001") return "iQIYI báo chữ ký /dash không hợp lệ";
    if (/vip|pay|subscribe|payment/i.test(message)) return "Video iQIYI cần VIP";
    if (/login|auth|cookie/i.test(message)) return "iQIYI yêu cầu đăng nhập/cookie";
    if (/region|country|area|geo/i.test(message)) return "Video iQIYI bị giới hạn khu vực";
    return "iQIYI lỗi " + code + (message ? ": " + message : "");
}

function normalizeUrl(url) {
    url = trimText(url);
    if (!url) return "";
    if (url.indexOf("//") === 0) return "https:" + url;
    if (url.indexOf("/") === 0) return BASE_URL + url;
    if (!/^[a-zA-Z]+:\/\//.test(url)) return BASE_URL + "/" + url.replace(/^\/+/, "");
    return url;
}

function getUrlOrigin(url) {
    var match = String(url || "").match(/^(https?:\/\/[^\/?#]+)/i);
    return match && match[1] ? match[1] : "";
}

function getQueryParam(url, name) {
    var text = String(url || "");
    var re = new RegExp("[?&]" + name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "=([^&#]*)", "i");
    var match = text.match(re);
    if (!match) return "";
    try {
        return decodeURIComponent(match[1].replace(/\+/g, " "));
    } catch (e) {
        return match[1] || "";
    }
}

function htmlDecode(text) {
    text = String(text || "");
    var map = {
        "&amp;": "&",
        "&lt;": "<",
        "&gt;": ">",
        "&quot;": "\"",
        "&#39;": "'",
        "&apos;": "'",
        "&nbsp;": " "
    };
    text = text.replace(/&(amp|lt|gt|quot|apos|nbsp);|&#39;/g, function (m) {
        return map[m] || m;
    });
    text = text.replace(/&#(\d+);/g, function (_, n) {
        return String.fromCharCode(Number(n));
    });
    return trimText(text);
}

function stripHtml(html) {
    html = String(html || "");
    html = html.replace(/<script[\s\S]*?<\/script>/gi, " ");
    html = html.replace(/<style[\s\S]*?<\/style>/gi, " ");
    html = html.replace(/<br\s*\/?>/gi, "\n");
    html = html.replace(/<\/p>/gi, "\n");
    html = html.replace(/<[^>]+>/g, " ");
    return htmlDecode(html);
}

function htmlEscape(text) {
    return String(text == null ? "" : text)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
}

function textToHtml(text) {
    return htmlEscape(text).replace(/\r\n|\r|\n/g, "<br>");
}

function joinParts(parts, sep) {
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var value = trimText(parts[i]);
        if (value) out.push(value);
    }
    return out.join(sep || " · ");
}

function parseIqUrl(input) {
    if (input && typeof input === "object") return parseIqUrl(input.url || input.link || input.input || input.data || input.bookId || "");
    input = trimText(input);
    var json = safeJsonParse(input);
    if (json) return parseIqUrl(json.url || json.link || json.input || json.data || "");
    var match = input.match(/iq\.com\/(play|album)\/([^?#]+)/i);
    if (match) return { kind: match[1].toLowerCase(), slug: decodeURIComponent(match[2]), url: normalizeUrl(input) };
    if (/^[A-Za-z0-9]+$/.test(input)) return { kind: "play", slug: input, url: buildPlayUrl(input) };
    return {};
}

function buildPlayUrl(suffix) {
    suffix = trimText(suffix);
    if (!suffix) return "";
    if (/^https?:\/\//i.test(suffix) || suffix.indexOf("//") === 0) return normalizeUrl(suffix);
    suffix = suffix.replace(/^\/+/, "");
    if (suffix.indexOf("play/") === 0) return BASE_URL + "/" + suffix;
    return BASE_URL + "/play/" + suffix;
}

function buildAlbumUrl(suffix) {
    suffix = trimText(suffix);
    if (!suffix) return "";
    if (/^https?:\/\//i.test(suffix) || suffix.indexOf("//") === 0) return normalizeUrl(suffix);
    suffix = suffix.replace(/^\/+/, "");
    if (suffix.indexOf("album/") === 0) return BASE_URL + "/" + suffix;
    return BASE_URL + "/album/" + suffix;
}

function preferHttps(url) {
    url = normalizeUrl(url);
    return url.replace(/^http:\/\//i, "https://");
}

function getImageObjectUrl(value) {
    if (!value) return "";
    if (typeof value === "string") return value;
    return value.imageUrl || value.image_url || value.url || value.src ||
        value.imgUrl || value.picUrl || value.pictureUrl || value.cover || value.pic ||
        value.imageUrlWebp || value.image_url_webp || value.url_webp ||
        value.urlWebp || value.urlWebP || value.webp || value.webP || "";
}

function resizeIqImage(url, size) {
    url = trimText(url);
    if (!url) return "";
    size = size || "260_360";
    var suffix = "";
    var suffixMatch = url.match(/([?#][\s\S]*)$/);
    if (suffixMatch) {
        suffix = suffixMatch[1];
        url = url.slice(0, url.length - suffix.length);
    }
    if (/_xxx\.(?:jpg|jpeg|png|webp)$/i.test(url)) return preferHttps(url + suffix);
    if (/_[0-9]{2,4}_[0-9]{2,4}\.(?:jpg|jpeg|png|webp)$/i.test(url)) return preferHttps(url + suffix);
    if (/\.(?:jpg|jpeg|png|webp)$/i.test(url)) {
        if (!/iqiyipic\.com\/image\//i.test(url) && !/[\/_][avp]_[0-9]+_m_[0-9]+/i.test(url)) return preferHttps(url + suffix);
        return preferHttps(url.replace(/(\.(?:jpg|jpeg|png|webp))$/i, "_" + size + "$1") + suffix);
    }
    return preferHttps(url + suffix);
}

function pickCoverImage(value, size) {
    return resizeIqImage(getImageObjectUrl(value), size || "260_360");
}

function pickFirstImage(list) {
    for (var i = 0; i < list.length; i++) {
        var value = trimText(list[i]);
        if (value) return preferHttps(value);
    }
    return "";
}

function pickImage(item) {
    item = item || {};
    var img = item.imgDTO || {};
    return pickFirstImage([
        pickCoverImage(item.image),
        pickCoverImage(item.image_v),
        pickCoverImage(item.imageV),
        pickCoverImage(item.verticalImage),
        pickCoverImage(item.poster),
        pickCoverImage(item.coverImageObj),
        pickCoverImage(item.img),
        pickCoverImage(item.image_h),
        pickCoverImage(item.imageH),
        pickCoverImage(item.image_bg),
        pickCoverImage(item.imageBg),
        resizeIqImage(item.coverImage, "260_360"),
        resizeIqImage(item.albumImage, "260_360"),
        resizeIqImage(item.album_image, "260_360"),
        pickCoverImage(item.verticalCleanImage),
        pickCoverImage(item.posterCleanImage),
        resizeIqImage(item.posterWebpPic, "260_360"),
        resizeIqImage(item.posterPic, "260_360"),
        resizeIqImage(item.pWebpImg, "260_360"),
        resizeIqImage(item.pWebpPic, "260_360"),
        resizeIqImage(item.pImg, "260_360"),
        item.thumbnailUrl2,
        item.albumPic260,
        resizeIqImage(img.imgWebp85, "260_360"),
        resizeIqImage(img.img, "260_360"),
        resizeIqImage(item.albumPic, "260_360"),
        resizeIqImage(item.albumWebpPic, "260_360"),
        resizeIqImage(item.pic, "260_360"),
        item.cover,
        item.schemaAlbumImage,
        item.schemaVideoImage,
        item.thumbnailUrl1,
        item.albumPic284,
        item.albumFocus1024,
        item.albumFocus125,
        item.imgUrl,
        item.imageLoader,
        item.thumbnailUrl3
    ]);
}

function parseNextData(html) {
    var match = String(html || "").match(/<script[^>]+id=["']__NEXT_DATA__["'][^>]*>([\s\S]*?)<\/script>/i);
    if (!match) throw new Error("Không tìm thấy dữ liệu iQIYI");
    var json = safeJsonParse(htmlDecode(match[1]));
    if (!json) throw new Error("Dữ liệu iQIYI không hợp lệ");
    return json;
}

var _iqPageCache = {};
var _iqPageCacheKeys = [];
var _iqLastWebpackUrl = "";

function _iqExtractCodeKey(url) {
    var m = String(url || "").match(/\/(play|album)\/[^/?#]*?-([a-z0-9]{8,20})(?:[/?#]|$)/i);
    return m ? (m[1].toLowerCase() + ":" + m[2].toLowerCase()) : "";
}

function _iqRememberWebpack(html) {
    if (!html) return;
    var wm = String(html).match(/<script[^>]+src=["']([^"']*webpack-[^"']+\.js)["']/i);
    if (wm && wm[1]) {
        _iqLastWebpackUrl = normalizeUrl(wm[1]);
        try { setStoredValue("iq_webpack_url_v1", _iqLastWebpackUrl); } catch (e) {}
    }
}

function _iqGetCachedPage(url) {
    var nu = normalizeUrl(url);
    if (nu && _iqPageCache[nu]) return _iqPageCache[nu];
    var ck = _iqExtractCodeKey(nu || url);
    if (ck && _iqPageCache["code:" + ck]) return _iqPageCache["code:" + ck];
    return null;
}

function seedIqPageCache(url, html) {
    var nu = normalizeUrl(url);
    var raw = String(html || "");
    if (!nu || raw.length < 200 || raw.indexOf("__NEXT_DATA__") < 0) return null;
    try {
        var next = parseNextData(raw);
        var entry = { url: nu, html: raw, next: next };
        _iqRememberWebpack(raw);
        if (!_iqPageCache[nu]) {
            _iqPageCacheKeys.push(nu);
            while (_iqPageCacheKeys.length > 6) {
                var oldKey = _iqPageCacheKeys.shift();
                var oldEntry = _iqPageCache[oldKey];
                delete _iqPageCache[oldKey];
                var oldCk = _iqExtractCodeKey(oldKey);
                if (oldCk && _iqPageCache["code:" + oldCk] === oldEntry) delete _iqPageCache["code:" + oldCk];
            }
        }
        _iqPageCache[nu] = entry;
        var ck = _iqExtractCodeKey(nu);
        if (ck) _iqPageCache["code:" + ck] = entry;
        return entry;
    } catch (e) {
        return null;
    }
}

function fetchNextData(url) {
    url = normalizeUrl(url);
    var cached = _iqGetCachedPage(url);
    if (cached) return cached;
    var result = fetchText(url, { headers: { Referer: REFERER } });
    if (!result.ok && !result.text) throw new Error("Không tải được trang iQIYI: HTTP " + result.status);
    var seeded = seedIqPageCache(url, result.text);
    if (seeded) return seeded;
    return {
        url: url,
        html: result.text,
        next: parseNextData(result.text)
    };
}

function getPageProps(next) {
    return (((next || {}).props || {}).initialProps || {}).pageProps || {};
}

function getInitialState(next) {
    return ((next || {}).props || {}).initialState || {};
}

function getPlayState(next) {
    return getInitialState(next).play || {};
}

function getAlbumState(next) {
    return getInitialState(next).album || {};
}

function getModeCode(next) {
    return trimText(getPageProps(next).modeCode || "intl") || "intl";
}

function getLangCode(next) {
    return trimText(getPageProps(next).langCode || "vi_vn") || "vi_vn";
}

function getLangCodeForUrl(url, next) {
    return trimText(getQueryParam(url, "lang") || getLangCode(next) || "vi_vn") || "vi_vn";
}

function getPtid(next) {
    return trimText(getPageProps(next).ptid || "01010031010021000000") || "01010031010021000000";
}

function getDeviceId() {
    var key = "iq_k_uid_v1";
    var value = getStoredValue(key);
    if (!/^[0-9a-f]{32}$/i.test(value)) {
        value = randomHex(32);
        setStoredValue(key, value);
    }
    return value;
}

function getDfp() {
    var key = "iq_dfp_v1";
    var value = getStoredValue(key);
    if (!/^[0-9a-f]{64}$/i.test(value)) {
        value = randomHex(64);
        setStoredValue(key, value);
    }
    return value;
}

function randomHex(size) {
    var chars = "0123456789abcdef";
    var out = "";
    for (var i = 0; i < size; i++) out += chars.charAt(Math.floor(Math.random() * chars.length));
    return out;
}

function extractUid(next) {
    var user = getInitialState(next).user || {};
    var info = user.userInfo || user.info || {};
    var uid = info.uid || info.userId || info.uidStr || info.qiyiId || "";
    if (!uid && info.data) uid = info.data.uid || info.data.userId || "";
    return trimText(uid) || "0";
}

function searchIqCards(keyword, page) {
    keyword = trimText(keyword);
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    var parsed = parseIqUrl(keyword);
    if (parsed.url) {
        try {
            return { items: [buildDetailCard(fetchIqDetail(parsed.url))], next: null };
        } catch (e) {}
    }
    if (!keyword) return { items: [], next: null };
    var data = apiGet(PCW_API + "/search2", {
        pn: page,
        ps: 30,
        intentPn: 1,
        intentPs: 20,
        chnId: 0,
        dataType: "1;should,2;should",
        platformId: 3,
        modeCode: "intl",
        langCode: "vi_vn",
        deviceId: getDeviceId(),
        key: keyword
    });
    return {
        items: buildCardsFromSearchItems(data.epg || []),
        next: Number(data.total || 0) > page * 30 || (data.epg && data.epg.length >= 4) ? String(page + 1) : null
    };
}

function buildCardsFromSearchItems(items) {
    var out = [];
    var seen = {};
    for (var i = 0; i < items.length; i++) {
        var card = buildSearchCard(items[i]);
        if (!card || !card.link || seen[card.link]) continue;
        seen[card.link] = true;
        out.push(card);
    }
    return out;
}

function buildIqFeedInput(mode, channelId, title, extra) {
    var payload = {
        mode: mode || "hot",
        channelId: channelId || 0,
        title: title || "",
        modeCode: "vn",
        langCode: "vi_vn"
    };
    extra = extra || {};
    for (var key in extra) {
        if (extra.hasOwnProperty(key)) payload[key] = extra[key];
    }
    return JSON.stringify(payload);
}

function getIqFeedItems(data) {
    if (isArray(data)) return data;
    data = data || {};
    if (isArray(data.epg)) return data.epg;
    if (isArray(data.items)) return data.items;
    if (isArray(data.list)) return data.list;
    return [];
}

function buildCardsFromFeedItems(items) {
    return buildCardsFromSearchItems(items || []);
}

function buildSearchCard(item) {
    item = item || {};
    var title = stripHtml(item.name || item.title || item.albumName || item.videoName || item.father_name || "iQIYI");
    var playSuffix = item.playLocSuffix || item.loc_Suffix_play || item.loc_suffix_play || item.playLink || item.h5_url || item.h5Url || item.url || item.qipuIdStr || item.qipu_id_str || item.tv_id || item.tvId || item.qipu_id || item.qipuId || "";
    var albumSuffix = item.albumLocSuffix || item.albumUrl || item.loc_suffix_album || item.loc_Suffix_album || item.album_id || item.albumId || "";
    var link = playSuffix ? buildPlayUrl(playSuffix) : buildAlbumUrl(albumSuffix);
    if (!link) return null;
    var cats = getCategoryNames(item.categoryTagMap).slice(0, 3).join(", ");
    var count = item.maxOrder || item.total || (item.episodeList ? item.episodeList.length : "");
    var publish = formatIqPublishText(item.publishTime || item.publishYear || item.year);
    var duration = formatIqDurationText(item.len || item.duration || item.period);
    return {
        name: title,
        link: link,
        cover: pickImage(item),
        description: joinParts([publish, count ? (count + " tập") : "", duration, cats], " · "),
        host: BASE_URL,
        tag: isIqPayEpisode(item) ? "VIP" : ""
    };
}

function formatIqPublishText(value) {
    value = trimText(value);
    if (/^\d{8}$/.test(value)) return value.slice(0, 4) + "-" + value.slice(4, 6) + "-" + value.slice(6, 8);
    return value;
}

function formatIqDurationText(value) {
    value = trimText(value);
    if (!value) return "";
    if (/^\d+$/.test(value)) {
        var seconds = Number(value);
        if (seconds >= 60) return Math.round(seconds / 60) + " phút";
        if (seconds > 0) return seconds + " giây";
    }
    return value;
}

function buildDetailCard(detail) {
    return {
        name: detail.name || "iQIYI",
        link: detail.path || detail.bookId,
        cover: detail.cover || "",
        description: stripHtml(detail.description || detail.detail || ""),
        host: BASE_URL,
        tag: detail.format || ""
    };
}

function getCategoryNames(map) {
    var out = [];
    map = map || {};
    for (var key in map) {
        if (!map.hasOwnProperty(key)) continue;
        var values = map[key] || [];
        for (var i = 0; i < values.length; i++) {
            var name = trimText(values[i] && values[i].name ? values[i].name : values[i]);
            if (name) out.push(name);
        }
    }
    return out;
}

function fetchIqDetail(input, preHtml) {
    var parsed = parseIqUrl(input);
    if (!parsed.url) throw new Error("URL iQIYI không hợp lệ");
    if (preHtml) {
        seedIqPageCache(parsed.url, preHtml);
        if (typeof input === "string" && input !== parsed.url) seedIqPageCache(input, preHtml);
    }
    var page = fetchNextData(parsed.url);
    var state = getInitialState(page.next);
    var album = {};
    var video = {};
    if (parsed.kind === "album") {
        album = (state.album || {}).videoAlbumInfo || {};
        video = (state.album || {}).defaultVideoInfo || {};
    } else {
        video = (state.play || {}).curVideoInfo || {};
        album = video.albumId && (state.play || {}).albumInfo ? (state.play || {}).albumInfo : {};
    }
    var isSeries = !!(album && album.albumId && (album.videoType !== "singleVideo" || album.total || album.maxOrder));
    var target = isSeries ? album : video;
    var title = trimText(target.name || video.albumName || video.name || "iQIYI");
    var detail = buildIqDetailText(target, video);
    var path = isSeries ? buildAlbumUrl(target.albumLocSuffix || target.qipuIdStr || parsed.url) : buildPlayUrl(video.playLocSuffix || video.qipuIdStr || parsed.url);
    var suggestInput = buildIqSuggestInput(target, video, page.next, parsed.url);
    return {
        bookId: path || parsed.url,
        name: title,
        cover: pickImage(target) || pickImage(video),
        author: joinPeople(target.actorArr || target.mainActor || video.actorArr || video.mainActor) || "iQIYI",
        description: textToHtml(target.desc || target.description || video.mergeDesc || video.description || video.albumDesc || ""),
        detail: detail,
        host: BASE_URL,
        path: path || parsed.url,
        ongoing: !!(target.total && target.maxOrder && Number(target.maxOrder) < Number(target.total)),
        format: isSeries ? "series" : "single",
        type: "video",
        genres: buildGenreLinks(getCategoryNames(target.categoryTagMap || video.categoryTagMap)),
        suggests: suggestInput ? [{
            title: "Gợi ý liên quan",
            input: suggestInput,
            script: "suggest.js"
        }] : []
    };
}

function joinPeople(list) {
    var out = [];
    list = list || [];
    for (var i = 0; i < list.length && out.length < 4; i++) {
        var name = trimText(list[i] && (list[i].name || list[i].n) ? (list[i].name || list[i].n) : list[i]);
        if (name) out.push(name);
    }
    return out.join(", ");
}

function buildIqDetailText(target, video) {
    target = target || {};
    video = video || {};
    var cats = getCategoryNames(target.categoryTagMap || video.categoryTagMap).slice(0, 8).join(", ");
    return joinParts([
        target.year || video.year || "",
        target.publishTime || video.publishTime || "",
        target.rating || video.rating || video.contentRating ? ("Rating: " + (target.rating || video.rating || video.contentRating)) : "",
        target.total || target.maxOrder ? ("Số tập: " + (target.total || target.maxOrder)) : "",
        video.len ? ("Thời lượng: " + video.len) : "",
        cats
    ], "<br>");
}

function buildGenreLinks(names) {
    var out = [];
    for (var i = 0; i < names.length && i < 6; i++) {
        out.push({ title: names[i], input: names[i], script: "search.js" });
    }
    return out;
}

function buildIqSuggestInput(target, video, next, referer) {
    target = target || {};
    video = video || {};
    var albumId = target.albumId || video.albumId || "";
    var tvId = video.tvId || target.defaultTvId || target.tvId || video.qipuId || "";
    var qipuId = albumId || target.qipuId || target.tvId || video.tvId || video.qipuId || "";
    if (!qipuId) return "";
    return JSON.stringify({
        mode: "similar",
        qipuId: String(qipuId),
        albumId: String(albumId || qipuId),
        filters: String(qipuId),
        shortFilters: String(tvId || qipuId),
        tvId: String(tvId),
        channelId: String(target.chnId || target.channelId || video.chnId || video.channelId || ""),
        modeCode: getModeCode(next),
        langCode: getLangCodeForUrl(referer, next),
        referer: normalizeUrl(referer),
        exclude: String(qipuId),
        shortExclude: String(tvId || qipuId)
    });
}

function fetchIqGen(input, page) {
    var payload = safeJsonParse(input);
    if (payload && payload.mode === "similar") return fetchIqSimilarCards(payload, page);
    if (payload && payload.mode === "hot") return fetchIqHotCards(payload, page);
    if (payload && payload.mode === "ranking") return fetchIqRankingCards(payload, page);
    if (payload && payload.mode === "page") return fetchIqPageCards(payload, page);
    if (payload && payload.mode === "history") return fetchIqHistoryCards(payload, page);
    return searchIqCards(input, page || "1");
}

function fetchIqHotCards(payload, page) {
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    payload = payload || {};
    var size = Number(payload.size || 10);
    if (!size || size < 1) size = 10;
    if (size > 10) size = 10;
    var deviceId = getDeviceId();
    var data = apiGet(PCW_API + "/lego/hot", {
        platformId: 3,
        modeCode: trimText(payload.modeCode || "vn"),
        langCode: trimText(payload.langCode || "vi_vn"),
        deviceId: deviceId,
        uid: "",
        ua: "",
        sid: deviceId + "_" + (new Date()).getTime() + "_" + page,
        channelId: trimText(payload.channelId || 0),
        size: size,
        vip: 0,
        pspStatus: 1
    });
    var items = buildCardsFromFeedItems(getIqFeedItems(data));
    return { items: items, next: items.length >= size && page < 20 ? String(page + 1) : null };
}

function fetchIqRankingCards(payload, page) {
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    payload = payload || {};
    var size = Number(payload.size || 30);
    if (!size || size < 1) size = 30;
    var deviceId = getDeviceId();
    var need = page * size + 1;
    var data = apiGet(PCW_API + "/play-ranking", {
        platformId: 3,
        modeCode: trimText(payload.modeCode || "vn"),
        langCode: trimText(payload.langCode || "vi_vn"),
        deviceId: deviceId,
        sid: deviceId + "_" + (new Date()).getTime() + "_" + page,
        channelId: trimText(payload.channelId || 0),
        num: need
    });
    var rawItems = getIqFeedItems(data);
    var pageItems = rawItems.slice((page - 1) * size, page * size);
    return {
        items: buildCardsFromFeedItems(pageItems),
        next: rawItems.length > page * size ? String(page + 1) : null
    };
}

function fetchIqPageCards(payload, page) {
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    payload = payload || {};
    var deviceId = getDeviceId();
    var pageSt = trimText(payload.pageSt || payload.page_st || "home_web");
    var channelId = trimText(payload.channelId || 0);
    var data = pageApiGet(IQ_PAGE_API, {
        app_k: "appk_pcw",
        app_lm: trimText(payload.modeCode || "vn"),
        app_t: "i18nvideo",
        app_v: "3.1.5",
        card_v: "v1",
        att_id: "null",
        dev_os: "pc",
        dev_ua: "Mozilla/5.0",
        lang: trimText(payload.langCode || "vi_vn"),
        mod: trimText(payload.modeCode || "vn"),
        net_sts: 1,
        page_st: pageSt,
        platform_id: 47,
        psp_cki: "",
        psp_status: -1,
        psp_uid: "",
        qyid: deviceId,
        req_sn: (new Date()).getTime(),
        req_times: 1,
        secure_p: "pcw",
        secure_v: 1,
        sid: (new Date()).getTime(),
        timezone: "GMT+7:00",
        pg_size: Number(payload.pgSize || payload.pg_size || 4),
        channel_id: channelId,
        customized: payload.customized == null ? 1 : payload.customized,
        pg_num: page
    }, BASE_URL + (payload.path || "/"));
    var rawItems = buildCardsFromPageData(data);
    var hasNext = data && data.base && String(data.base.has_next) === "1";
    return { items: rawItems, next: hasNext && rawItems.length ? String(page + 1) : null };
}

function buildCardsFromPageData(data) {
    var cards = data && data.cards ? data.cards : [];
    var out = [];
    var seen = {};
    for (var i = 0; i < cards.length; i++) {
        var card = cards[i] || {};
        if (isNonVideoPageCard(card)) continue;
        var section = getPageSectionTitle(card);
        var blocks = card.blocks || [];
        for (var j = 0; j < blocks.length; j++) {
            var item = buildPageBlockCard(blocks[j], section, card);
            if (!item || !item.link || seen[item.link]) continue;
            seen[item.link] = true;
            out.push(item);
        }
    }
    return out;
}

function isNonVideoPageCard(card) {
    var type = trimText(card && card.card_type);
    return type === "pcw_focus_banner" || type === "pcw_right_popup" || type === "pcw_library_entrance" ||
        type === "pcw_people_list" || type === "pcw_tab_banner";
}

function getPageSectionTitle(card) {
    var banners = card && card.top_banner ? card.top_banner : [];
    for (var i = 0; i < banners.length; i++) {
        var title = trimText(banners[i] && banners[i].title);
        if (title && title !== "fake" && title !== "Khác") return title;
    }
    var alias = trimText(card && card.alias_name);
    if (alias && !/[\u3400-\u9fff]/.test(alias)) return alias;
    return "";
}

function buildPageBlockCard(block, section, parentCard) {
    block = block || {};
    parentCard = parentCard || {};
    if (trimText(block.block_type) === "more" || trimText(block.block_type) === "close_button") return null;
    var kv = block.kv_pair || {};
    if (kv.loc_suffix_people && !kv.loc_Suffix_play && !kv.loc_suffix_play) return null;
    var item = {};
    var key;
    for (key in kv) if (kv.hasOwnProperty(key)) item[key] = kv[key];
    for (key in block) {
        if (!block.hasOwnProperty(key) || key === "kv_pair") continue;
        item[key] = block[key];
    }
    var cardType = trimText(parentCard.card_type);
    if (cardType === "pcw_focus_banner") {
        item.image = block.image_bg || block.image || block.image_title || item.image;
    } else if (block.image) {
        item.image = block.image;
    }
    if (block.image_bg) item.image_bg = block.image_bg;
    if (block.image_h) item.image_h = block.image_h;
    if (block.image_v) item.image_v = block.image_v;
    if (block.image_title) item.image_title = block.image_title;
    var actionUrl = block.actions && block.actions.click_event && block.actions.click_event.data ? block.actions.click_event.data.url : "";
    if (actionUrl && !item.loc_Suffix_play && !item.loc_suffix_play && !item.playLocSuffix) item.url = actionUrl;
    var card = buildSearchCard(item);
    if (!card || !isIqContentLink(card.link)) return null;
    var marks = getPageMarkText(block.marks || []);
    card.description = joinParts([section, card.description, marks], " · ");
    if (!card.tag && (/VIP/i.test(marks) || isIqPayEpisode(item))) card.tag = "VIP";
    return card;
}

function isIqContentLink(link) {
    return /iq\.com\/(?:play|album)\//i.test(String(link || ""));
}

function getPageMarkText(marks) {
    var out = [];
    for (var i = 0; i < marks.length && out.length < 3; i++) {
        var text = trimText(marks[i] && marks[i].text ? marks[i].text : "");
        if (text && !/^\d+$/.test(text)) out.push(text);
    }
    return out.join(" · ");
}

function fetchIqHistoryCards(payload, page) {
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    payload = payload || {};
    var size = Number(payload.size || 21);
    if (!size || size < 1) size = 21;
    var data = apiGet(IQ_HISTORY_API, {
        ckuid: getIqCookieValue("QC005") || getDeviceId(),
        agent_type: "426",
        version: "1",
        ua: "1",
        network: 1,
        os: "0",
        only_long: 1,
        select: "1",
        mod: trimText(payload.modeCode || "vn"),
        lang: trimText(payload.langCode || "vi_vn"),
        page_num: page,
        page_size: size
    }, REFERER);
    var records = data && data.record ? data.record : [];
    return {
        items: buildCardsFromHistoryRecords(records),
        next: records.length >= size ? String(page + 1) : null
    };
}

function getIqCookieValue(name) {
    var text = "";
    try {
        if (typeof document !== "undefined" && document && document.cookie) text = String(document.cookie || "");
    } catch (e) {}
    if (!text) return "";
    var parts = text.split(";");
    name = String(name || "");
    for (var i = 0; i < parts.length; i++) {
        var part = trimText(parts[i]);
        if (part.indexOf(name + "=") !== 0) continue;
        try {
            return decodeURIComponent(part.slice(name.length + 1));
        } catch (e2) {
            return part.slice(name.length + 1);
        }
    }
    return "";
}

function buildCardsFromHistoryRecords(records) {
    var out = [];
    var seen = {};
    for (var i = 0; i < records.length; i++) {
        var card = buildHistoryCard(records[i]);
        if (!card || !card.link || seen[card.link]) continue;
        seen[card.link] = true;
        out.push(card);
    }
    return out;
}

function buildHistoryCard(record) {
    var item = record && record.v ? record.v : (record && record.video ? record.video : record);
    item = item || {};
    var title = trimText(String(item.contentType) === "1" && item.albumName ? item.albumName : (item.videoName || item.albumName || item.name || item.title));
    var suffix = item.idEncode || item.playLocSuffix || item.loc_Suffix_play || item.loc_suffix_play || item.tvId || item.id || item.qipuId || "";
    var link = buildPlayUrl(suffix);
    if (!title || !link || !isIqContentLink(link)) return null;
    var percent = "";
    if (Number(item.playtime || 0) > 0 && Number(item.duration || 0) > 0) {
        percent = Math.min(99, Math.round(Number(item.playtime) * 100 / Number(item.duration))) + "%";
    }
    return {
        name: title,
        link: link,
        cover: pickImage(item),
        description: joinParts([percent ? ("Đã xem " + percent) : "", item.videoOrder ? ("Tập " + item.videoOrder) : "", item.tvYear || item.year || ""], " · "),
        host: BASE_URL,
        tag: isIqPayEpisode(item) ? "VIP" : ""
    };
}

function fetchIqSimilarCards(payload, page) {
    page = Number(page || 1);
    if (!page || page < 1) page = 1;
    if (page > 1) return { items: [], next: null };
    payload = payload || {};
    var deviceId = getDeviceId();
    var qipuId = trimText(payload.qipuId || payload.albumId || payload.tvId || "");
    if (!qipuId) return { items: [], next: null };
    var items = [];
    try {
        items = fetchIqSimilarPlayCards(payload, deviceId, qipuId);
    } catch (e) {}
    if (!items.length) {
        try {
            items = fetchIqShortSimilarPlayCards(payload, deviceId, qipuId);
        } catch (e2) {}
    }
    return { items: items, next: null };
}

function fetchIqSimilarPlayCards(payload, deviceId, qipuId) {
    var json = pageApiGet(PCW_API + "/lego/similarplay", {
        platformId: 3,
        modeCode: trimText(payload.modeCode || "vn"),
        langCode: trimText(payload.langCode || "vi_vn"),
        deviceId: deviceId,
        pspStatus: -1,
        qipuId: qipuId,
        sid: deviceId + "_" + (new Date()).getTime(),
        size: 30,
        tab: "",
        channelId: trimText(payload.channelId || 0),
        filters: qipuId,
        vip: 0,
        pspUid: ""
    }, trimText(payload.referer || REFERER));
    var data = json && json.data ? json.data : {};
    return buildCardsFromSimilarData(data, trimText(payload.exclude || qipuId));
}

function fetchIqShortSimilarPlayCards(payload, deviceId, qipuId) {
    var json = pageApiGet(PCW_API + "/lego/short-similarplay", {
        platformId: 3,
        modeCode: trimText(payload.modeCode || "vn"),
        langCode: trimText(payload.langCode || "vi_vn"),
        deviceId: deviceId,
        pspStatus: 1,
        qipuId: qipuId,
        size: 100,
        vip: 0,
        tab: "",
        channelId: trimText(payload.channelId || 0),
        blocks: 2,
        filters: trimText(payload.shortFilters || payload.tvId || payload.shortExclude || qipuId),
        sid: deviceId + (new Date()).getTime()
    }, trimText(payload.referer || REFERER));
    var data = json && json.data ? json.data : {};
    return buildCardsFromSimilarData(data, trimText(payload.shortExclude || payload.tvId || payload.exclude || qipuId));
}

function buildCardsFromSimilarData(data, exclude) {
    var out = [];
    var seen = {};
    var items = collectIqSimilarItems(data);
    var excludeMap = buildIdMap(String(exclude || "").split(","));
    for (var i = 0; i < items.length; i++) {
        var item = normalizeSimilarItem(items[i]);
        if (!item) continue;
        var ids = getIqItemIds(item);
        if (hasAnyId(excludeMap, ids)) continue;
        var card = buildSearchCard(item);
        if (!card || !card.link || seen[card.link]) continue;
        seen[card.link] = true;
        out.push(card);
    }
    return out;
}

function collectIqSimilarItems(data) {
    var out = [];
    collectKnownSimilarItems(data, out, 0);
    return out;
}

function collectKnownSimilarItems(node, out, depth) {
    if (!node || depth > 4) return;
    if (isArray(node)) {
        for (var i = 0; i < node.length; i++) collectKnownSimilarItems(node[i], out, depth + 1);
        return;
    }
    if (typeof node !== "object") return;
    if (looksLikeIqVideoItem(node)) {
        out.push(node);
        return;
    }
    var keys = ["resys_element", "videos", "epg", "items", "list", "videoList", "albumList", "recommendList", "cards", "data"];
    for (var k = 0; k < keys.length; k++) {
        if (node[keys[k]]) collectKnownSimilarItems(node[keys[k]], out, depth + 1);
    }
}

function normalizeSimilarItem(item) {
    item = item || {};
    return item.epg || item.album || item.video || item.item || item;
}

function looksLikeIqVideoItem(item) {
    item = normalizeSimilarItem(item);
    return !!(item && (item.playLocSuffix || item.albumLocSuffix || item.loc_Suffix_play || item.loc_suffix_play ||
        item.qipuId || item.qipuIdStr || item.albumId || item.tvId));
}

function getIqItemIds(item) {
    item = item || {};
    return [
        item.albumId,
        item.albumIdStr,
        item.qipuId,
        item.qipuIdStr,
        item.tvId,
        item.tv_id
    ];
}

function buildIdMap(list) {
    var out = {};
    for (var i = 0; i < list.length; i++) {
        var value = trimText(list[i]);
        if (value) out[value] = true;
    }
    return out;
}

function hasAnyId(map, list) {
    for (var i = 0; i < list.length; i++) {
        var value = trimText(list[i]);
        if (value && map[value]) return true;
    }
    return false;
}

function fetchIqToc(input, preHtml) {
    var parsed = parseIqUrl(input);
    if (!parsed.url) throw new Error("URL iQIYI không hợp lệ");
    if (preHtml) {
        seedIqPageCache(parsed.url, preHtml);
        if (typeof input === "string" && input !== parsed.url) seedIqPageCache(input, preHtml);
    }
    var page = fetchNextData(parsed.url);
    var state = getInitialState(page.next);
    var albumState = parsed.kind === "album" ? (state.album || {}) : {};
    var playState = parsed.kind === "play" ? (state.play || {}) : {};
    var album = albumState.videoAlbumInfo || playState.albumInfo || {};
    var video = albumState.defaultVideoInfo || playState.curVideoInfo || {};
    var episodes = [];
    if (album && album.albumId) episodes = fetchAlbumEpisodes(album, page.next, page.url);
    if (!episodes.length && video && (video.playLocSuffix || video.qipuIdStr || video.tvId)) episodes = [video];
    var filtered = filterMainEpisodes(episodes);
    return buildTocItems(filtered.length ? filtered : episodes);
}

function fetchAlbumEpisodes(album, next, referer) {
    var out = [];
    var seen = {};
    var indexes = {};
    function mergeEpisode(oldItem, newItem) {
        var merged = {};
        var key;
        oldItem = oldItem || {};
        newItem = newItem || {};
        for (key in oldItem) if (oldItem.hasOwnProperty(key)) merged[key] = oldItem[key];
        for (key in newItem) {
            if (!newItem.hasOwnProperty(key)) continue;
            if (key === "vipInfo" && isEmptyObject(newItem[key]) && !isEmptyObject(merged[key])) continue;
            if (newItem[key] == null || newItem[key] === "") continue;
            merged[key] = newItem[key];
        }
        return merged;
    }
    function addList(list, preferNew) {
        list = list || [];
        for (var i = 0; i < list.length; i++) {
            var item = list[i] || {};
            var key = trimText(item.tvId || item.qipuId || item.qipuIdStr || item.playLocSuffix || item.url);
            if (!key) continue;
            if (seen[key]) {
                if (preferNew) out[indexes[key]] = mergeEpisode(out[indexes[key]], item);
                continue;
            }
            seen[key] = true;
            indexes[key] = out.length;
            out.push(item);
        }
    }
    var cache = getAlbumState(next).cacheAlbumList || getPlayState(next).cachePlayList || {};
    for (var cacheKey in cache) {
        if (cache.hasOwnProperty(cacheKey)) addList(cache[cacheKey], false);
    }
    var ranges = album.totalPageRange || album.subPageRange || [];
    for (var i = 0; i < ranges.length; i++) {
        var range = ranges[i] || {};
        if (!range.from || !range.to) continue;
        try {
            var data = apiGet(PCW_API + "/v2/episodeListSource/" + encodeURIComponent(album.albumId), {
                platformId: 3,
                modeCode: getModeCode(next),
                langCode: getLangCodeForUrl(referer, next),
                deviceId: getDeviceId(),
                isVip: false,
                endOrder: range.to,
                startOrder: range.from
            }, referer);
            addList(data.epg || [], true);
        } catch (e) {}
    }
    return out;
}

function isEmptyObject(value) {
    if (!value || typeof value !== "object") return true;
    for (var key in value) if (value.hasOwnProperty(key)) return false;
    return true;
}

function filterMainEpisodes(list) {
    var out = [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        if (String(item.episodeType) === "0" || item.episodeType == null && (item.playLocSuffix || item.qipuIdStr)) out.push(item);
    }
    return out;
}

function buildTocItems(episodes) {
    var out = [];
    for (var i = 0; i < episodes.length; i++) {
        var ep = episodes[i] || {};
        var name = trimText(ep.name || ep.subTitle || ep.shortName || ("Tập " + (ep.order || i + 1)));
        var url = buildPlayUrl(ep.playLocSuffix || ep.url || ep.qipuIdStr || ep.qipuId || ep.tvId);
        if (!url) continue;
        var pay = isIqPayEpisode(ep);
        out.push({
            name: name,
            url: url,
            host: BASE_URL,
            tvId: trimText(ep.tvId || ep.qipuIdStr || ep.qipuId || ""),
            vid: trimText(ep.vid || ""),
            description: joinParts([ep.order ? ("Tập " + ep.order) : "", pay ? "VIP" : "", formatIqDurationText(ep.len || ep.duration || ep.period)], " · "),
            pay: !!pay
        });
    }
    return out;
}

function isTruthyIqFlag(value) {
    if (value === true) return true;
    if (typeof value === "number") return value > 0;
    value = trimText(value);
    if (!value) return false;
    if (/^(1|true|yes|vip|vip_mark|pay|paid)$/i.test(value)) return true;
    return /vip/i.test(value);
}

function isIqPayEpisode(item) {
    item = item || {};
    var vip = item.vipInfo || {};
    return !!(isTruthyIqFlag(item.pay) || isTruthyIqFlag(item.isVip) || isTruthyIqFlag(item.payMark) ||
        isTruthyIqFlag(item.is_vip) || isTruthyIqFlag(item.is_tvod) ||
        isTruthyIqFlag(vip.isVip) || isTruthyIqFlag(vip.payMark) || isTruthyIqFlag(vip.isTvod) ||
        isTruthyIqFlag(item.vip) || isTruthyIqFlag(item.vipType));
}

function parseTrackPayload(input) {
    if (input && typeof input === "object") return input;
    input = trimText(input);
    var json = safeJsonParse(input);
    if (json) return json;
    var parsed = parseIqUrl(input);
    if (parsed.url) return { url: parsed.url };
    return { url: input };
}

function buildTrackPayload(payload) {
    return JSON.stringify(payload || {});
}

function getGlobalConfigValue(name) {
    try {
        if (typeof globalThis !== "undefined" && globalThis && typeof globalThis[name] !== "undefined") return globalThis[name];
    } catch (e) {}
    try {
        var root = (function () { return this; })();
        if (root && typeof root[name] !== "undefined") return root[name];
    } catch (e2) {}
    try {
        if (typeof window !== "undefined" && window && typeof window[name] !== "undefined") return window[name];
    } catch (e3) {}
    try {
        return (0, eval)("typeof " + name + " !== 'undefined' ? " + name + " : null");
    } catch (e4) {}
    return null;
}

function getConfigBoolean(name, defaultValue) {
    var value = getGlobalConfigValue(name);
    if (value == null || value === "") return !!defaultValue;
    if (value === true || value === false) return value;
    if (typeof value === "number") return value !== 0;
    value = trimText(value).toLowerCase();
    if (!value) return !!defaultValue;
    if (/^(1|true|yes|on|bật|bat)$/i.test(value)) return true;
    if (/^(0|false|no|off|tắt|tat)$/i.test(value)) return false;
    return !!defaultValue;
}

function getIqSelectedQualityBids() {
    var configs = [
        { name: "iqQuality1080p", bid: 600, defaultValue: true },
        { name: "iqQuality720p", bid: 500, defaultValue: true },
        { name: "iqQuality480p", bid: 300, defaultValue: false },
        { name: "iqQuality360p", bid: 200, defaultValue: false }
    ];
    var out = [];
    for (var i = 0; i < configs.length; i++) {
        if (getConfigBoolean(configs[i].name, configs[i].defaultValue)) out.push(configs[i].bid);
    }
    return out.length ? out : [200];
}

function getIqQualityFallbackBids(bid) {
    bid = Number(bid || 0);
    if (bid >= 600) return [600, 610, 500, 300, 200, 100];
    if (bid >= 500) return [500, 300, 200, 100];
    if (bid >= 300) return [300, 200, 100];
    if (bid >= 200) return [200, 100];
    return [100, 200, 300, 500, 600];
}

function isSameIqQualityGroup(a, b) {
    a = Number(a || 0);
    b = Number(b || 0);
    if (a === b) return true;
    return (a === 600 && b === 610) || (a === 610 && b === 600);
}

function uniqueNumberList(list) {
    var out = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var value = Number(list[i] || 0);
        if (!value || seen[value]) continue;
        seen[value] = true;
        out.push(value);
    }
    return out;
}

function buildIqTracks(url) {
    var parsed = parseIqUrl(url);
    if (!parsed.url) throw new Error("URL iQIYI không hợp lệ");
    var selectedBids = getIqSelectedQualityBids();
    var out = [];
    var added = {};
    try {
        var batch = fetchDashDataBatch(parsed.url, selectedBids);
        var results = resolveIqDashResultsForBids(parsed.url, selectedBids, batch);
        var video = batch && batch.context ? batch.context.video : {};
        for (var i = 0; i < results.length; i++) {
            appendIqTrackItems(out, parsed.url, results[i].video, video, results[i].data, buildIqSubtitleTracks(results[i].data), results[i].requestedBid, added);
        }
    } catch (e) {}
    if (!out.length) {
        try {
            var page = fetchNextData(parsed.url);
            var fallbackVideo = getPlayState(page.next).curVideoInfo || getAlbumState(page.next).defaultVideoInfo || {};
            var dash = getPreDashData(page.next);
            if (!dash || !dash.program || !dash.program.video || !dash.program.video.length) dash = fetchDashData(parsed.url, 200).data;
            var subtitles = buildIqSubtitleTracks(dash);
            var fallbackBids = uniqueNumberList(selectedBids.concat([500, 300, 200, 100]));
            for (var j = 0; j < fallbackBids.length; j++) {
                var item = pickDashVideo(dash, fallbackBids[j]);
                if (item) appendIqTrackItems(out, parsed.url, item, fallbackVideo, dash, subtitles, fallbackBids[j], added);
            }
        } catch (e2) {}
    }
    if (!out.length) {
        return [{
            title: "iQIYI",
            data: buildTrackPayload({ url: parsed.url, bid: selectedBids[0] || 500, title: "iQIYI" })
        }];
    }
    return groupIqFullTracks(out, parsed.url);
}

function appendIqTrackItems(out, url, item, video, dash, subtitles, requestedBid, added) {
    item = item || {};
    dash = dash || {};
    added = added || {};
    var base = preferHttps(dash.dm3u8 || "https://cache-m.iq.com/dc/dt/");
    var data = "";
    var mime = "application/x-mpegURL";
    if (item.m3u8Url) data = preferHttps(resolveRelativeUrl(base, item.m3u8Url));
    else if (item.m3u8) data = normalizeIqFullHls(String(item.m3u8), base);
    else if (item.mpdUrl) {
        data = preferHttps(resolveRelativeUrl(base, item.mpdUrl));
        mime = "application/dash+xml";
    }
    if (!data) return;
    var bid = Number(item.bid || requestedBid || 200);
    var key = String(bid) + ":" + mime;
    if (added[key]) return;
    added[key] = true;
    var dimensions = String(item.scrsz || "").match(/(\d+)\s*x\s*(\d+)/i);
    out.push({
        url: url,
        bid: bid,
        requestedBid: Number(requestedBid || bid),
        title: video && video.name ? video.name : "iQIYI",
        playbackData: data,
        playbackBase: base,
        mimeType: mime,
        subtitles: subtitles || [],
        width: dimensions ? Number(dimensions[1]) : 0,
        height: dimensions ? Number(dimensions[2]) : 0,
        bandwidth: getIqHlsBandwidth(item, data)
    });
}

function groupIqFullTracks(sources, url) {
    var hls = [];
    var others = [];
    var subtitles = [];
    for (var i = 0; i < sources.length; i++) {
        var source = sources[i];
        if (source.mimeType === "application/x-mpegURL") hls.push(source);
        else others.push({title: "DASH · " + (BID_LABELS[String(source.bid)] || source.bid), data: buildTrackPayload(source)});
        for (var j = 0; j < source.subtitles.length; j++) appendIqSubtitleUnique(subtitles, source.subtitles[j]);
    }
    if (hls.length) {
        var media = hls[0].playbackData;
        if (hls.length > 1) {
            var lines = ["#EXTM3U", "#EXT-X-VERSION:4"];
            for (var k = 0; k < hls.length; k++) {
                var variant = hls[k];
                var attributes = "BANDWIDTH=" + variant.bandwidth;
                if (variant.width > 0 && variant.height > 0) attributes += ",RESOLUTION=" + variant.width + "x" + variant.height;
                lines.push("#EXT-X-STREAM-INF:" + attributes);
                lines.push(/^#EXTM3U/.test(variant.playbackData)
                    ? "data:application/vnd.apple.mpegurl;base64," + base64EncodeUtf8(variant.playbackData)
                    : variant.playbackData);
            }
            media = lines.join("\n") + "\n";
        }
        others.unshift({title: "iQIYI", data: buildTrackPayload({
            url: url,
            playbackData: media,
            playbackBase: hls[0].playbackBase,
            mimeType: "application/x-mpegURL",
            subtitles: limitIqSubtitleTracks(orderIqSubtitleTracks(subtitles)),
            bids: hls.map(function (row) { return row.bid; })
        })});
    }
    return others;
}

function normalizeIqFullHls(text, base) {
    var lines = normalizeIqHlsText(text).replace(/^\uFEFF/, "").split(/\r?\n/);
    if (trimText(lines[0]) !== "#EXTM3U") throw new Error("Playlist iQIYI không hợp lệ");
    var out = [];
    var existingRange = false;
    var convertedRange = false;
    var mediaCount = 0;
    var versionIndex = -1;
    for (var i = 0; i < lines.length; i++) {
        var line = trimText(lines[i]);
        if (!line) continue;
        if (/^#EXT-X-VERSION:/i.test(line)) versionIndex = out.length;
        if (/^#EXT-X-BYTERANGE:/i.test(line)) existingRange = true;
        if (line.charAt(0) !== "#") {
            mediaCount++;
            line = preferHttps(resolveRelativeUrl(base, line));
            var start = getQueryParam(line, "start");
            var end = getQueryParam(line, "end");
            if (!existingRange && /^\d+$/.test(start) && /^\d+$/.test(end)) {
                var first = Number(start);
                var last = Number(end);
                if (last <= first || last > 9007199254740991) throw new Error("Khoảng byte iQIYI không hợp lệ");
                // iQIYI uses an exclusive end offset; native HLS sends these as HTTP Range.
                out.push("#EXT-X-BYTERANGE:" + (last - first) + "@" + first);
                line = stripIqSegmentRangeParams(line);
                convertedRange = true;
            }
            existingRange = false;
        } else {
            line = line.replace(/URI="([^"]+)"/g, function (whole, uri) {
                return 'URI="' + preferHttps(resolveRelativeUrl(base, uri)) + '"';
            });
        }
        out.push(line);
    }
    if (!mediaCount) throw new Error("Playlist iQIYI chưa có dữ liệu phát");
    if (convertedRange) {
        if (versionIndex < 0) out.splice(1, 0, "#EXT-X-VERSION:4");
        else out[versionIndex] = "#EXT-X-VERSION:" + Math.max(4, Number(out[versionIndex].split(":")[1]) || 1);
    }
    return out.join("\n") + "\n";
}

function getIqHlsBandwidth(item, text) {
    var seconds = Number(item.duration || 0);
    var size = Number(item.vsize || 0);
    var bandwidth = seconds > 0 && size > 0 && isFinite(size) ? Math.ceil(size * 8 / seconds) : 0;
    var lines = String(text || "").split(/\r?\n/);
    var duration = 0;
    for (var i = 0; i < lines.length; i++) {
        if (/^#EXTINF:/i.test(lines[i])) duration = Number(lines[i].substring(8).split(",")[0]);
        var range = lines[i].match(/^#EXT-X-BYTERANGE:(\d+)/i);
        if (range && duration > 0) bandwidth = Math.max(bandwidth, Math.ceil(Number(range[1]) * 8 / duration));
    }
    return bandwidth > 0 ? bandwidth : 1000000;
}

function getPreDashData(next) {
    var dash = getPageProps(next).prePlayerData && getPageProps(next).prePlayerData.dash ? getPageProps(next).prePlayerData.dash : null;
    if (dash && String(dash.code) === "A00000" && dash.data) return dash.data;
    return null;
}

function resolveIqTrack(payload) {
    payload = payload || {};
    if (payload.playbackData) return buildNativeHlsTrack(String(payload.playbackData), payload.subtitles || [], payload.playbackBase, payload.mimeType);
    var mediaUrl = normalizeUrl(payload.mediaUrl || payload.directUrl || payload.playUrl || payload.urlPlay || "");
    if (mediaUrl && /^https?:\/\//i.test(mediaUrl)) {
        return buildNativeHlsTrack(mediaUrl, buildIqPlaybackSubtitles(payload.subtitles || payload.subtitleTracks || [], payload));
    }
    var url = normalizeUrl(payload.url || payload.link || payload.input || payload.data || "");
    if (!url) throw new Error("Thiếu URL iQIYI");
    var bid = Number(payload.bid || 200);
    var dashResult = null;
    try {
        dashResult = fetchDashData(url, bid, false, "m3u8");
    } catch (e) {}
    if (!dashResult || !hasPlayableDashVideo(dashResult.data, bid)) dashResult = fetchDashData(url, bid, false, "f4v");
    var dash = dashResult.data || {};
    var video = pickDashVideo(dash, bid);
    if (!video) throw new Error("Không tìm thấy dữ liệu phát iQIYI");
    var subtitles = buildIqSubtitleTracks(dash);
    if (video.m3u8Url) return buildNativeHlsTrack(preferHttps(resolveRelativeUrl(dash.dm3u8 || "https://cache-m.iq.com/dc/dt/", video.m3u8Url)), subtitles, dash.dm3u8, "application/x-mpegURL");
    if (video.mpdUrl) return buildNativeHlsTrack(preferHttps(resolveRelativeUrl(dash.dm3u8 || "https://cache-m.iq.com/dc/dt/", video.mpdUrl)), subtitles, dash.dm3u8, "application/dash+xml");
    if (video.m3u8) {
        var segments = parseIqHlsSegments(normalizeIqHlsText(String(video.m3u8 || "")));
        if (segments.length > 1 && payload.partIndex != null && segments[Number(payload.partIndex)]) {
            var segment = segments[Number(payload.partIndex)] || {};
            var segmentPayload = {
                url: url,
                segmentStartMs: segment.startMs,
                segmentEndMs: segment.endMs,
                segmentDurationMs: segment.durationMs
            };
            return buildNativeHlsTrack(segment.url, buildIqPlaybackSubtitles(subtitles, segmentPayload));
        }
        return buildNativeHlsTrack(normalizeIqFullHls(String(video.m3u8), dash.dm3u8 || DATA_VIDEO + "/"), subtitles, dash.dm3u8 || DATA_VIDEO + "/", "application/x-mpegURL");
    }
    if (video.s) throw new Error((BID_LABELS[String(video.bid || bid)] || "Track") + " bị giới hạn, hãy đăng nhập/VIP trong trình duyệt tích hợp rồi thử lại");
    throw new Error("Track iQIYI chưa trả HLS/MPD cho chất lượng này");
}

function hasPlayableDashVideo(dash, bid) {
    var video = pickDashVideo(dash, bid);
    return isPlayableDashItem(video);
}

function isPlayableDashItem(video) {
    return !!(video && (video.m3u8Url || video.mpdUrl || video.m3u8));
}

function pickDashVideo(dash, bid) {
    var videos = dash && dash.program && dash.program.video ? dash.program.video : [];
    var exact = null;
    var fallback = null;
    var fallbackBid = 0;
    bid = Number(bid || 0);
    for (var i = 0; i < videos.length; i++) {
        var item = videos[i] || {};
        var itemBid = Number(item.bid || 0);
        if (itemBid === bid || (bid === 600 && itemBid === 610)) {
            if (isPlayableDashItem(item)) return item;
            if (!exact) exact = item;
            continue;
        }
        if (isPlayableDashItem(item)) {
            if (!fallback || itemBid && itemBid <= bid && itemBid > fallbackBid) {
                fallback = item;
                fallbackBid = itemBid;
            }
        }
    }
    return fallback || exact;
}

function fetchDashData(url, bid, retried, prioKind) {
    var context = createDashContext(url);
    return fetchDashDataFromContext(context, bid, retried, prioKind);
}

function createDashContext(url, hint) {
    var page = _iqGetCachedPage(url);
    var next = page ? page.next : null;
    var video = null;
    var signer = null;
    if (hint && hint.tvId && hint.vid) {
        video = { tvId: trimText(hint.tvId), vid: trimText(hint.vid) };
        if (!next) {
            next = {
                props: {
                    initialProps: {
                        pageProps: {
                            modeCode: trimText(hint.modeCode || "intl") || "intl",
                            langCode: trimText(hint.langCode || "vi_vn") || "vi_vn",
                            ptid: trimText(hint.ptid || "01010031010021000000") || "01010031010021000000"
                        }
                    },
                    initialState: {
                        user: { userInfo: { uid: trimText(hint.uid || "0") || "0" } }
                    }
                }
            };
        }
        try {
            var wp = trimText(hint.wp || _iqLastWebpackUrl || getStoredValue("iq_webpack_url_v1") || "");
            var cachedSrc = getStoredValue("iq_cmd5x_source_v2") || "";
            if (cachedSrc.indexOf("cmd5x") >= 0) {
                signer = getIqSigner(page && page.html ? page.html : (wp ? '<script src="' + wp + '"></script>' : ""));
            } else if (page && page.html) {
                signer = getIqSigner(page.html);
            } else if (wp) {
                signer = getIqSigner('<script src="' + wp + '"></script>');
            }
        } catch (eSig) {
            signer = null;
        }
    }
    if (!video || !signer) {
        if (!page) page = fetchNextData(url);
        next = page.next;
        if (!video) video = getPlayState(next).curVideoInfo || getAlbumState(next).defaultVideoInfo || {};
        if (!video.tvId || !video.vid) throw new Error("Không lấy được tvId/vid iQIYI");
        if (!signer) signer = getIqSigner(page.html);
    }
    var qd = {};
    try {
        qd = signer.cmd5xdash ? signer.cmd5xdash() || {} : {};
    } catch (e) {}
    if (!qd.qdy) qd.qdy = "a";
    if (!qd.qd_v) qd.qd_v = 2;
    if (!qd.tm) qd.tm = (new Date()).getTime();
    return {
        url: (page && page.url) || normalizeUrl(url),
        page: page || { url: normalizeUrl(url), html: "", next: next },
        next: next,
        video: video,
        signer: signer,
        qd: qd,
        tm: Number(qd.tm || (new Date()).getTime()),
        vipTypes: fetchVipTypes(next),
        langCode: getLangCodeForUrl(url, next),
        modeCode: getModeCode(next),
        dfp: getDfp(),
        deviceId: getDeviceId(),
        uid: extractUid(next)
    };
}

function fetchDashDataFromContext(context, bid, retried, prioKind) {
    var dashUrl = buildDashUrl(context, bid, prioKind);
    var result = fetchText(dashUrl, { headers: { Referer: context.url } });
    return parseDashResponseResult(context, bid, prioKind, dashUrl, result, retried);
}

function buildDashUrl(context, bid, prioKind) {
    var next = context.next;
    var video = context.video;
    var signer = context.signer;
    var qd = context.qd || {};
    var tm = Number(context.tm || qd.tm || (new Date()).getTime());
    prioKind = trimText(prioKind || "f4v") || "f4v";
    var dashDs = prioKind.indexOf("ds1") >= 0 ? 1 : 0;
    var dashH5 = prioKind.indexOf("h5") >= 0;
    prioKind = prioKind.replace(/[_-]?ds1/g, "");
    prioKind = prioKind.replace(/[_-]?h5/g, "");
    var params = {
        tvid: video.tvId,
        bid: Number(bid || 200),
        ds: dashDs,
        vid: video.vid,
        src: dashH5 ? "02020031010011000000" : getPtid(next),
        vt: 0,
        rs: 1,
        uid: context.uid,
        ori: dashH5 ? "h5" : "pcw",
        ps: 1,
        k_uid: context.deviceId,
        pt: 0,
        d: 0,
        s: "",
        lid: "",
        slid: getSubtitleLid(context.langCode),
        cf: "",
        ct: "",
        authKey: md5Hex(md5Hex("") + tm + "" + video.tvId),
        k_tag: 1,
        ost: 0,
        ppt: 0,
        dfp: context.dfp,
        prio: JSON.stringify(getIqDashPrio(prioKind)),
        k_err_retries: 0,
        up: "",
        su: 2,
        applang: context.langCode,
        sver: 2,
        "X-USER-MODE": context.modeCode,
        qd_v: qd.qd_v,
        tm: tm,
        qdy: qd.qdy,
        qds: qd.qds || 0,
        k_ft1: getIqDashFt1(prioKind),
        k_ft4: prioKind === "f4v" ? "1099513200644" : null,
        k_ft6: "128",
        k_ft7: "671088644",
        k_ft5: "4097",
        bop: JSON.stringify({ version: "10.0", dfp: context.dfp, b_ft1: 0 })
    };
    var dashPath = "/dash?" + buildQuery(params, true);
    var vipTypes = context.vipTypes || ["0"];
    for (var i = 0; i < vipTypes.length; i++) dashPath += "&ut=" + encodeURIComponent(String(vipTypes[i]));
    var vf = signer.cmd5x(dashPath);
    if (!vf) throw new Error("Không tạo được chữ ký iQIYI");
    return INTL_CACHE_VIDEO + dashPath + "&vf=" + encodeURIComponent(vf);
}

function parseDashResponseResult(context, bid, prioKind, dashUrl, result, retried) {
    var json = safeJsonParse(result.text);
    if (!json) throw new Error("iQIYI /dash không trả JSON: HTTP " + result.status);
    if (String(json.code) !== "A00000") {
        if (String(json.code) === "A00001" && !retried) {
            setStoredValue("iq_cmd5x_source_v2", "");
            return fetchDashData(context.url, bid, true, prioKind);
        }
        throw new Error(formatIqError(json.code, json.msg || ""));
    }
    return { data: json.data || {}, url: dashUrl, requestedBid: Number(bid || 0) };
}

function fetchDashDataBatch(url, bids) {
    bids = uniqueNumberList(bids || []);
    var context = createDashContext(url);
    var tasks = [];
    for (var i = 0; i < bids.length; i++) {
        try {
            tasks.push(startDashFetch(context, bids[i], "m3u8"));
        } catch (e) {
            tasks.push({ requestedBid: bids[i], error: e });
        }
    }
    var results = [];
    var attempts = [];
    var fallbackTasks = [];
    for (var j = 0; j < tasks.length; j++) {
        var task = tasks[j];
        if (task.error) continue;
        try {
            var result = finishDashFetch(context, task, false);
            attempts.push(result);
            if (hasPlayableDashVideo(result.data, task.requestedBid)) {
                results.push(result);
            } else {
                fallbackTasks.push(startDashFetch(context, task.requestedBid, "f4v"));
            }
        } catch (e2) {
            try {
                fallbackTasks.push(startDashFetch(context, task.requestedBid, "f4v"));
            } catch (e3) {}
        }
    }
    for (var k = 0; k < fallbackTasks.length; k++) {
        try {
            var fallback = finishDashFetch(context, fallbackTasks[k], false);
            attempts.push(fallback);
            if (hasPlayableDashVideo(fallback.data, fallbackTasks[k].requestedBid)) results.push(fallback);
        } catch (e4) {}
    }
    return { context: context, results: results, attempts: attempts };
}

function startDashFetch(context, bid, prioKind) {
    var dashUrl = buildDashUrl(context, bid, prioKind);
    return {
        requestedBid: Number(bid || 0),
        prioKind: prioKind,
        url: dashUrl,
        response: fetch(dashUrl, { headers: { Referer: context.url } })
    };
}

function finishDashFetch(context, task, retried) {
    var response = task.response || {};
    var text = "";
    try {
        text = String(response.text() || "");
    } catch (e) {}
    return parseDashResponseResult(context, task.requestedBid, task.prioKind, task.url, {
        status: typeof response.status !== "undefined" ? response.status : 0,
        ok: !!response.ok,
        text: text
    }, retried);
}

function resolveIqDashResultsForBids(url, selectedBids, batch) {
    selectedBids = uniqueNumberList(selectedBids || []);
    var results = [];
    var byRequest = {};
    var fetched = {};
    var seenActual = {};
    var raw = batch && batch.attempts ? batch.attempts : (batch && batch.results ? batch.results : []);
    var context = batch && batch.context ? batch.context : null;
    for (var i = 0; i < raw.length; i++) {
        var key = String(raw[i].requestedBid || "");
        if (key) {
            var playable = hasPlayableDashVideo(raw[i].data, raw[i].requestedBid);
            if (!fetched[key]) fetched[key] = raw[i];
            if (playable) {
                if (!byRequest[key]) byRequest[key] = raw[i];
                fetched[key] = raw[i];
            }
        }
    }
    for (var j = 0; j < selectedBids.length; j++) {
        var requested = selectedBids[j];
        if (seenActual[String(requested)]) continue;
        var result = byRequest[String(requested)] || null;
        var video = result ? pickDashVideo(result.data, requested) : null;
        if (!isPlayableDashItem(video)) {
            var fallbacks = getIqQualityFallbackBids(requested);
            for (var k = 0; k < fallbacks.length; k++) {
                var fallbackBid = fallbacks[k];
                if (fallbackBid === requested && result) continue;
                if (!fetched[String(fallbackBid)]) {
                    try {
                        fetched[String(fallbackBid)] = context ? fetchDashDataFromContext(context, fallbackBid, false, "m3u8") : fetchDashData(url, fallbackBid, false, "m3u8");
                        if (!hasPlayableDashVideo(fetched[String(fallbackBid)].data, fallbackBid)) {
                            fetched[String(fallbackBid)] = context ? fetchDashDataFromContext(context, fallbackBid, false, "f4v") : fetchDashData(url, fallbackBid, false, "f4v");
                        }
                    } catch (e) {
                        fetched[String(fallbackBid)] = null;
                    }
                }
                result = fetched[String(fallbackBid)];
                video = result ? pickDashVideo(result.data, fallbackBid) : null;
                if (isPlayableDashItem(video)) break;
            }
        }
        if (result && isPlayableDashItem(video)) {
            var actualBid = Number(video.bid || 0);
            if (actualBid && seenActual[String(actualBid)]) continue;
            if (actualBid) seenActual[String(actualBid)] = true;
            results.push({
                requestedBid: requested,
                data: result.data || {},
                video: video,
                url: result.url || ""
            });
        }
    }
    return results;
}

function getIqDashPrio(kind) {
    if (kind === "m3u8") return { ff: "m3u8", code: 2 };
    if (kind === "mp4") return { ff: "mp4", code: 2 };
    return { ff: "f4v", code: 2 };
}

function getIqDashFt1(kind) {
    if (kind === "m3u8") return "755914244228";
    if (kind === "mp4") return "18141941858436";
    return "2748779069572";
}

function getSubtitleLid(langCode) {
    langCode = trimText(langCode).toLowerCase().replace("-", "_");
    if (langCode.indexOf("vi") === 0) return 23;
    if (langCode.indexOf("en") === 0) return 3;
    if (langCode.indexOf("zh_tw") === 0 || langCode.indexOf("zh_hk") === 0) return 2;
    if (langCode.indexOf("zh") === 0) return 1;
    if (langCode.indexOf("ko") === 0) return 4;
    if (langCode.indexOf("ja") === 0) return 5;
    if (langCode.indexOf("th") === 0) return 18;
    if (langCode.indexOf("id") === 0) return 24;
    if (langCode.indexOf("es") === 0) return 26;
    if (langCode.indexOf("pt") === 0) return 27;
    if (langCode.indexOf("ar") === 0) return 28;
    return 0;
}

function fetchVipTypes(next) {
    var out = ["0"];
    var uid = extractUid(next);
    if (!uid || uid === "0") return out;
    try {
        var data = apiGet(PCW_API + "/vtype", {
            batch: 1,
            platformId: 3,
            modeCode: getModeCode(next),
            langCode: getLangCode(next),
            deviceId: getDeviceId()
        });
        var allVip = data.all_vip || [];
        for (var i = 0; i < allVip.length; i++) {
            var value = trimText(allVip[i] && allVip[i].vipType ? allVip[i].vipType : allVip[i]);
            if (value) out.push(value);
        }
    } catch (e) {}
    return uniqueList(out);
}

function uniqueList(list) {
    var out = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var value = trimText(list[i]);
        if (!value || seen[value]) continue;
        seen[value] = true;
        out.push(value);
    }
    return out.length ? out : ["0"];
}

function getIqSigner(webpage) {
    ensureIqBrowserGlobals();
    var source = getStoredValue("iq_cmd5x_source_v2");
    if (!source || source.indexOf("cmd5x") < 0) {
        source = extractCmd5xSource(webpage);
        setStoredValue("iq_cmd5x_source_v2", source);
    }
    var exports = {};
    try {
        (0, eval)("(" + source + ")")({}, exports, {});
    } catch (e) {
        setStoredValue("iq_cmd5x_source_v2", "");
        source = extractCmd5xSource(webpage);
        (0, eval)("(" + source + ")")({}, exports, {});
    }
    if (!exports.cmd5x) throw new Error("Không nạp được cmd5x iQIYI");
    return exports;
}

function extractCmd5xSource(webpage) {
    var webpack = extractWebpackUrl(webpage);
    var webpackText = fetchText(webpack, { headers: { Referer: BASE_URL + "/" } }).text;
    var mapMatch = webpackText.match(/["']\s*\+\s*({\s*(?:\d+\s*:\s*["'][\da-f]+["']\s*,?\s*)+})\[\w+\]\+["']\.js/);
    if (!mapMatch) throw new Error("Không tìm thấy map JS iQIYI");
    var repMatch = webpackText.match(/["']\s*\+\(\s*({\s*(?:\d+\s*:\s*["'][\w.-]+["']\s*,?\s*)+})\[\w+\]\|\|\w+\)\+["']\./);
    var chunkMap = (new Function("return (" + mapMatch[1] + ")"))();
    var repMap = repMatch ? (new Function("return (" + repMatch[1] + ")"))() : {};
    var skinKeys = [], namedKeys = [], numKeys = [];
    for (var key in chunkMap) {
        if (!chunkMap.hasOwnProperty(key)) continue;
        var label = String(repMap[key] || "");
        if (/lib-ibd-skin-pc/i.test(label)) skinKeys.push(key);
        else if (label && !/^\d+$/.test(label)) namedKeys.push(key);
        else numKeys.push(key);
    }
    namedKeys.sort(function (a, b) {
        var sa = /skin|player|cmd5|ibd/i.test(String(repMap[a] || "")) ? 0 : 1;
        var sb = /skin|player|cmd5|ibd/i.test(String(repMap[b] || "")) ? 0 : 1;
        return sa - sb;
    });
    numKeys.reverse();
    var keys = skinKeys.concat(namedKeys, numKeys);
    var cmdRe = /,\s*(function\s*\([^\)]*\)\s*\{\s*var _qda[\s\S]+?_qdc\(\)\s*\})\s*,/;
    var startIdx = 0;
    if (skinKeys.length === 1) {
        var k0 = keys[0];
        var u0 = "https://stc.iqiyipic.com/_next/static/chunks/" + (repMap[k0] || k0) + "." + chunkMap[k0] + ".js";
        var t0 = fetchText(u0, { headers: { Referer: BASE_URL + "/" } }).text;
        var m0 = t0.match(cmdRe);
        if (m0 && m0[1]) return patchIqSignerSource(m0[1]);
        startIdx = 1;
    }
    var useBatch = (typeof fetchAll === "function");
    var batchSize = useBatch ? 5 : 1;
    for (var i = startIdx; i < keys.length; i += batchSize) {
        var slice = keys.slice(i, i + batchSize);
        if (useBatch && slice.length > 1) {
            var reqs = [];
            for (var ri = 0; ri < slice.length; ri++) {
                var rk = slice[ri];
                reqs.push({
                    url: "https://stc.iqiyipic.com/_next/static/chunks/" + (repMap[rk] || rk) + "." + chunkMap[rk] + ".js",
                    method: "GET",
                    headers: { "User-Agent": IQ_VAX_UA, "Referer": BASE_URL + "/" },
                    timeout: 8000
                });
            }
            var resList = fetchAll(reqs) || [];
            for (var bi = 0; bi < resList.length; bi++) {
                var bt = resList[bi] && resList[bi].body ? String(resList[bi].body) : "";
                var bm = bt.match(cmdRe);
                if (bm && bm[1]) return patchIqSignerSource(bm[1]);
            }
        } else {
            var k1 = slice[0];
            var chunkUrl = "https://stc.iqiyipic.com/_next/static/chunks/" + (repMap[k1] || k1) + "." + chunkMap[k1] + ".js";
            var text = fetchText(chunkUrl, { headers: { Referer: BASE_URL + "/" } }).text;
            var match = text.match(cmdRe);
            if (match && match[1]) return patchIqSignerSource(match[1]);
        }
    }
    throw new Error("Không tìm thấy cmd5x iQIYI");
}

function patchIqSignerSource(source) {
    source = String(source || "");
    if (source.indexOf("function aS(){") >= 0 && source.indexOf("function aT(){") >= 0) {
        source = source.replace("function aS(){", "function aS_orig(){");
        source = source.replace("function aT(){", "function aS(){return 6}function aT(){");
    }
    return source;
}

function extractWebpackUrl(webpage) {
    var match = String(webpage || "").match(/<script[^>]+src=["']([^"']*webpack-[^"']+\.js)["']/i);
    if (!match) throw new Error("Không tìm thấy webpack iQIYI");
    return normalizeUrl(match[1]);
}

function ensureIqBrowserGlobals() {
    if (!Function.prototype.bind) {
        Function.prototype.bind = function (context) {
            var fn = this;
            var preset = Array.prototype.slice.call(arguments, 1);
            return function () {
                return fn.apply(context, preset.concat(Array.prototype.slice.call(arguments)));
            };
        };
    }
    var root = null;
    try {
        root = (function () { return this; })();
    } catch (e) {
        root = {};
    }
    try {
        if (typeof window === "undefined") root.window = root;
    } catch (e2) {}
    var w = null;
    try {
        w = window;
    } catch (e3) {
        w = root;
    }
    if (!w.window) w.window = w;
    if (!w.self) w.self = w;
    if (!root.atob) {
        root.atob = function (input) {
            var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
            var str = String(input || "").replace(/[^A-Za-z0-9+/=]/g, "");
            var out = "";
            var i = 0;
            while (i < str.length) {
                var enc1 = chars.indexOf(str.charAt(i++));
                var enc2 = chars.indexOf(str.charAt(i++));
                var enc3 = chars.indexOf(str.charAt(i++));
                var enc4 = chars.indexOf(str.charAt(i++));
                var chr1 = (enc1 << 2) | (enc2 >> 4);
                var chr2 = ((enc2 & 15) << 4) | (enc3 >> 2);
                var chr3 = ((enc3 & 3) << 6) | enc4;
                out += String.fromCharCode(chr1 & 255);
                if (enc3 !== 64 && enc3 >= 0) out += String.fromCharCode(chr2 & 255);
                if (enc4 !== 64 && enc4 >= 0) out += String.fromCharCode(chr3 & 255);
            }
            return out;
        };
    }
    if (!root.btoa) root.btoa = base64EncodeAscii;
    w.atob = root.atob;
    w.btoa = root.btoa;
    var con = w.console || root.console || {};
    if (!con.log) con.log = function () {};
    if (!con.warn) con.warn = con.log;
    if (!con.error) con.error = con.log;
    if (!con.info) con.info = con.log;
    if (!con.debug) con.debug = con.log;
    if (!con.trace) con.trace = con.log;
    w.console = con;
    root.console = con;
    if (!w.addEventListener) w.addEventListener = function () {};
    if (!w.removeEventListener) w.removeEventListener = function () {};
    if (!w.attachEvent) w.attachEvent = function () {};
    if (!w.detachEvent) w.detachEvent = function () {};
    if (!w.setTimeout) w.setTimeout = function (fn) { if (typeof fn === "function") fn(); return 0; };
    if (!w.clearTimeout) w.clearTimeout = function () {};
    if (!w.setInterval) w.setInterval = function () { return 0; };
    if (!w.clearInterval) w.clearInterval = function () {};
    if (!w.requestAnimationFrame) w.requestAnimationFrame = function (fn) { if (typeof fn === "function") fn((new Date()).getTime()); return 0; };
    if (!w.cancelAnimationFrame) w.cancelAnimationFrame = function () {};
    if (!w.postMessage) w.postMessage = function () {};
    if (!w.matchMedia) w.matchMedia = function () { return { matches: false, addListener: function () {}, removeListener: function () {} }; };
    if (!w.getComputedStyle) w.getComputedStyle = function () { return { getPropertyValue: function () { return ""; } }; };
    root.addEventListener = w.addEventListener;
    root.removeEventListener = w.removeEventListener;
    root.setTimeout = w.setTimeout;
    root.clearTimeout = w.clearTimeout;
    root.setInterval = w.setInterval;
    root.clearInterval = w.clearInterval;
    var nav = w.navigator || root.navigator || {};
    if (!nav.userAgent) nav.userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36";
    if (!nav.appName) nav.appName = "Netscape";
    if (!nav.appVersion) nav.appVersion = nav.userAgent;
    if (!nav.platform) nav.platform = "Win32";
    if (!nav.vendor) nav.vendor = "Google Inc.";
    if (!nav.language) nav.language = "en-US";
    if (!nav.languages) nav.languages = ["en-US", "en"];
    if (!nav.plugins) nav.plugins = [];
    if (!nav.mimeTypes) nav.mimeTypes = [];
    if (!nav.hardwareConcurrency) nav.hardwareConcurrency = 4;
    if (!nav.deviceMemory) nav.deviceMemory = 4;
    if (typeof nav.webdriver === "undefined") nav.webdriver = false;
    if (!nav.sendBeacon) nav.sendBeacon = function () { return false; };
    if (!nav.getGamepads) nav.getGamepads = function () { return []; };
    if (!nav.mediaDevices) nav.mediaDevices = {
        enumerateDevices: function () { return []; },
        getUserMedia: function () { throw new Error("unsupported"); }
    };
    if (!nav.permissions) nav.permissions = { query: function () { return { state: "prompt" }; } };
    if (!nav.javaEnabled) {
        nav.javaEnabled = function javaEnabled() { return false; };
        try {
            nav.javaEnabled.toString = function () { return "function javaEnabled() { [native code] }"; };
        } catch (e4) {}
    }
    w.navigator = nav;
    root.navigator = nav;
    if (!w.location) w.location = {};
    if (!w.location.href) w.location.href = BASE_URL + "/";
    if (!w.location.hostname) w.location.hostname = "www.iq.com";
    if (!w.location.host) w.location.host = "www.iq.com";
    if (!w.location.protocol) w.location.protocol = "https:";
    root.location = w.location;
    if (!w.innerWidth) w.innerWidth = 1280;
    if (!w.innerHeight) w.innerHeight = 720;
    if (!w.outerWidth) w.outerWidth = 1280;
    if (!w.outerHeight) w.outerHeight = 760;
    if (!w.devicePixelRatio) w.devicePixelRatio = 1;
    if (!w.screen) w.screen = {};
    if (!w.screen.width) w.screen.width = 1280;
    if (!w.screen.height) w.screen.height = 720;
    if (!w.screen.availWidth) w.screen.availWidth = 1280;
    if (!w.screen.availHeight) w.screen.availHeight = 680;
    if (!w.screen.colorDepth) w.screen.colorDepth = 24;
    if (!w.screen.pixelDepth) w.screen.pixelDepth = 24;
    root.screen = w.screen;
    if (!w.history) w.history = {};
    if (!w.history.length) w.history.length = 1;
    if (!w.history.pushState) w.history.pushState = function () {};
    if (!w.history.replaceState) w.history.replaceState = function () {};
    root.history = w.history;
    if (!w.crypto) w.crypto = {
        getRandomValues: function (arr) {
            for (var i = 0; arr && i < arr.length; i++) arr[i] = Math.floor(Math.random() * 256);
            return arr;
        }
    };
    root.crypto = w.crypto;
    if (!w.document) {
        w.document = {
            cookie: "",
            URL: w.location.href,
            location: w.location,
            referrer: "",
            title: "",
            doctype: { name: "html", publicId: "", systemId: "" },
            currentScript: { src: "" },
            documentElement: { clientWidth: 1280, clientHeight: 720 },
            body: { children: [], style: {}, appendChild: function () {}, removeChild: function () {}, addEventListener: function () {}, removeEventListener: function () {} },
            scripts: [],
            images: [],
            forms: [],
            links: [],
            embeds: [],
            plugins: [],
            createElement: function () {
                return {
                    style: {},
                    children: [],
                    childNodes: [],
                    className: "",
                    innerHTML: "",
                    href: "",
                    getContext: function () { return null; },
                    toDataURL: function () { return ""; },
                    setAttribute: function () {},
                    getAttribute: function () { return null; },
                    appendChild: function () {},
                    removeChild: function () {},
                    addEventListener: function () {},
                    removeEventListener: function () {}
                };
            },
            createEvent: function () { return { initEvent: function () {} }; },
            querySelector: function () { return null; },
            querySelectorAll: function () { return []; },
            getElementById: function () { return null; },
            getElementsByClassName: function () { return []; },
            getElementsByTagName: function () { return []; },
            addEventListener: function () {},
            removeEventListener: function () {}
        };
    }
    if (!w.document.documentElement) w.document.documentElement = {};
    if (!w.document.documentElement.children) w.document.documentElement.children = [];
    if (!w.document.documentElement.style) w.document.documentElement.style = {};
    if (!w.document.documentElement.clientWidth) w.document.documentElement.clientWidth = 1280;
    if (!w.document.documentElement.clientHeight) w.document.documentElement.clientHeight = 720;
    if (!w.document.documentElement.scrollWidth) w.document.documentElement.scrollWidth = 1280;
    if (!w.document.documentElement.scrollHeight) w.document.documentElement.scrollHeight = 720;
    if (!w.document.body) w.document.body = { children: [], style: {} };
    if (!w.document.body.children) w.document.body.children = [];
    if (!w.document.body.style) w.document.body.style = {};
    if (!w.document.body.clientWidth) w.document.body.clientWidth = 1280;
    if (!w.document.body.clientHeight) w.document.body.clientHeight = 720;
    if (!w.document.body.offsetWidth) w.document.body.offsetWidth = 1280;
    if (!w.document.body.offsetHeight) w.document.body.offsetHeight = 720;
    if (!w.document.body.scrollWidth) w.document.body.scrollWidth = 1280;
    if (!w.document.body.scrollHeight) w.document.body.scrollHeight = 720;
    if (!w.document.body.appendChild) w.document.body.appendChild = function () {};
    if (!w.document.body.removeChild) w.document.body.removeChild = function () {};
    if (!w.document.body.addEventListener) w.document.body.addEventListener = function () {};
    if (!w.document.body.removeEventListener) w.document.body.removeEventListener = function () {};
    if (!w.document.doctype) w.document.doctype = { name: "html", publicId: "", systemId: "" };
    if (!w.document.currentScript) w.document.currentScript = { src: "" };
    if (!w.document.URL) w.document.URL = w.location.href;
    if (!w.document.referrer) w.document.referrer = "";
    if (!w.document.title) w.document.title = "";
    if (!w.document.scripts) w.document.scripts = [];
    if (!w.document.images) w.document.images = [];
    if (!w.document.forms) w.document.forms = [];
    if (!w.document.links) w.document.links = [];
    root.document = w.document;
}

function buildIqSubtitleTracks(dash) {
    var out = [];
    var seen = {};
    dash = dash || {};
    var base = preferHttps(dash.dstl || dash.dm || META_VIDEO);
    var list = dash.program && dash.program.stl ? dash.program.stl : [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var lid = trimText(item.lid || "");
        var data = item.webvtt || item.vtt || item.srt || "";
        if (!data) continue;
        var url = preferHttps(resolveRelativeUrl(base, data));
        if (!url || seen[url]) continue;
        seen[url] = true;
        var title = trimText(item._name || item.name || SUB_LANGS[lid] || ("Subtitle " + lid));
        out.push({
            title: title,
            label: title,
            language: SUB_LANGS[lid] || lid,
            lang: SUB_LANGS[lid] || lid,
            data: url,
            url: url,
            type: item.webvtt || item.vtt ? "vtt" : "srt",
            lid: lid ? Number(lid) : 0,
            selected: !!item._selected,
            source: "iq.program.stl",
            index: i
        });
    }
    return limitIqSubtitleTracks(orderIqSubtitleTracks(out));
}

function buildIqPlaybackSubtitles(subtitles, payload) {
    subtitles = limitIqSubtitleTracks(orderIqSubtitleTracks(subtitles || []));
    payload = payload || {};
    var startMs = Number(payload.segmentStartMs);
    var endMs = Number(payload.segmentEndMs);
    if ((!isFiniteNumber(endMs) || endMs <= startMs) && isFiniteNumber(startMs) && isFiniteNumber(Number(payload.segmentDurationMs))) {
        endMs = startMs + Number(payload.segmentDurationMs);
    }
    if (!isFiniteNumber(startMs) || !isFiniteNumber(endMs) || endMs <= startMs) return subtitles;
    return buildIqSegmentSubtitleTracks(subtitles, startMs, endMs, getIqVttCacheVideoKey(payload, subtitles));
}

function buildIqSegmentSubtitleTracks(subtitles, startMs, endMs, videoKey) {
    var selected = selectIqSubtitlesForSegment(subtitles);
    var fetched = fetchIqSubtitleTextsInPairs(selected, videoKey);
    var out = [];
    var seen = {};
    for (var i = 0; i < fetched.length; i++) {
        var row = fetched[i] || {};
        var text = sliceIqSubtitleTextToVtt(row.text, startMs, endMs);
        if (!text) continue;
        var track = copyIqSubtitleTrack(row.subtitle);
        var uri = "data:text/vtt;charset=utf-8;base64," + base64EncodeUtf8(text);
        var key = normalizeIqSubtitleTrackKey(track) || uri;
        if (seen[key]) continue;
        seen[key] = true;
        track.data = uri;
        track.url = uri;
        track.type = "vtt";
        track.subtitleType = "vtt";
        track.source = "iq.program.stl.segment";
        out.push(track);
    }
    return out;
}

function selectIqSubtitlesForSegment(subtitles) {
    return limitIqSubtitleTracks(orderIqSubtitleTracks(subtitles || []));
}

function limitIqSubtitleTracks(subtitles) {
    subtitles = subtitles || [];
    var out = [];
    appendFirstIqSubtitleByPriority(out, subtitles, 0);
    appendFirstIqSubtitleByPriority(out, subtitles, 1);
    appendFirstIqSubtitleByPriority(out, subtitles, 2);
    appendFirstOriginalIqSubtitle(out, subtitles);
    if (!out.length && subtitles.length) out.push(subtitles[0]);
    return out.slice(0, 4);
}

function appendFirstIqSubtitleByPriority(out, subtitles, priority) {
    for (var i = 0; i < subtitles.length; i++) {
        if (getIqSubtitlePriority(subtitles[i]) !== priority) continue;
        appendIqSubtitleUnique(out, subtitles[i]);
        return;
    }
}

function appendFirstOriginalIqSubtitle(out, subtitles) {
    for (var i = 0; i < subtitles.length; i++) {
        if (!subtitles[i] || !subtitles[i].selected || getIqSubtitlePriority(subtitles[i]) <= 2) continue;
        appendIqSubtitleUnique(out, subtitles[i]);
        return;
    }
    for (var j = 0; j < subtitles.length; j++) {
        if (getIqSubtitlePriority(subtitles[j]) <= 2) continue;
        appendIqSubtitleUnique(out, subtitles[j]);
        return;
    }
}

function appendIqSubtitleUnique(out, subtitle) {
    if (!subtitle) return;
    var key = normalizeIqSubtitleTrackKey(subtitle);
    for (var i = 0; i < out.length; i++) {
        if (normalizeIqSubtitleTrackKey(out[i]) === key) return;
    }
    out.push(subtitle);
}

function orderIqSubtitleTracks(subtitles) {
    subtitles = subtitles || [];
    var copy = [];
    for (var i = 0; i < subtitles.length; i++) if (subtitles[i]) copy.push(subtitles[i]);
    copy.sort(function (a, b) {
        var pa = getIqSubtitlePriority(a);
        var pb = getIqSubtitlePriority(b);
        if (pa !== pb) return pa - pb;
        if (a.selected && !b.selected) return -1;
        if (!a.selected && b.selected) return 1;
        return Number(a.index || 0) - Number(b.index || 0);
    });
    return copy;
}

function getIqSubtitlePriority(track) {
    track = track || {};
    var lid = Number(track.lid || 0);
    var lang = trimText(track.language || track.lang || track.title || track.label).toLowerCase().replace("-", "_");
    if (lid === 23 || /^vi(?:_|$)/.test(lang) || /vietnam|tiếng việt|tieng viet/.test(lang)) return 0;
    if (lid === 1 || lid === 2 || /^zh(?:_|$)/.test(lang) || /chinese|trung|中文|简体|繁體/.test(lang)) return 1;
    if (lid === 3 || /^en(?:_|$)/.test(lang) || /english|tiếng anh|tieng anh/.test(lang)) return 2;
    if (track.selected) return 3;
    return 10;
}

function normalizeIqSubtitleTrackKey(track) {
    track = track || {};
    return trimText(track.data || track.url || track.lid || track.language || track.lang || track.title || track.label);
}

function copyIqSubtitleTrack(track) {
    var out = {};
    track = track || {};
    for (var key in track) if (track.hasOwnProperty(key)) out[key] = track[key];
    return out;
}

function fetchIqSubtitleTextsInPairs(subtitles, videoKey) {
    var out = [];
    subtitles = subtitles || [];
    for (var i = 0; i < subtitles.length; i += 2) {
        var sub1 = subtitles[i] || null;
        var sub2 = subtitles[i + 1] || null;
        var url1 = normalizeIqSubtitleFetchUrl(sub1);
        var url2 = normalizeIqSubtitleFetchUrl(sub2);
        var text1 = url1 ? getIqCachedSubtitleText(videoKey, url1) : "";
        var text2 = url2 ? getIqCachedSubtitleText(videoKey, url2) : "";
        var need1 = url1 && !text1;
        var need2 = url2 && !text2;
        if (need1 && need2) {
            try {
                var res1 = fetch(url1, { headers: { Referer: BASE_URL + "/" } });
                var res2 = fetch(url2, { headers: { Referer: BASE_URL + "/" } });
                if (res1.ok && res2.ok) {
                    text1 = String(res1.text() || "");
                    text2 = String(res2.text() || "");
                    if (text1) setIqCachedSubtitleText(videoKey, url1, text1);
                    if (text2) setIqCachedSubtitleText(videoKey, url2, text2);
                } else {
                    if (res1 && res1.ok) {
                        text1 = String(res1.text() || "");
                        if (text1) setIqCachedSubtitleText(videoKey, url1, text1);
                    }
                    if (res2 && res2.ok) {
                        text2 = String(res2.text() || "");
                        if (text2) setIqCachedSubtitleText(videoKey, url2, text2);
                    }
                }
            } catch (e) {}
            need1 = false;
            need2 = false;
        }
        if (need1) {
            try {
                var response = fetch(url1, { headers: { Referer: BASE_URL + "/" } });
                if (response && response.ok) {
                    text1 = String(response.text() || "");
                    if (text1) setIqCachedSubtitleText(videoKey, url1, text1);
                }
            } catch (e2) {}
        } else if (need2) {
            try {
                var response2 = fetch(url2, { headers: { Referer: BASE_URL + "/" } });
                if (response2 && response2.ok) {
                    text2 = String(response2.text() || "");
                    if (text2) setIqCachedSubtitleText(videoKey, url2, text2);
                }
            } catch (e3) {}
        }
        if (text1) out.push({ subtitle: sub1, text: text1 });
        if (text2) out.push({ subtitle: sub2, text: text2 });
    }
    return out;
}

function getIqVttCacheVideoKey(payload, subtitles) {
    payload = payload || {};
    var key = trimText(payload.url || payload.link || payload.input || payload.tvId || payload.tvid || payload.qipuId || "");
    if (key) return key;
    key = trimText(getQueryParam(payload.mediaUrl || payload.directUrl || payload.playUrl || "", "qd_tvid"));
    if (key) return "tvid:" + key;
    subtitles = subtitles || [];
    for (var i = 0; i < subtitles.length; i++) {
        var subUrl = normalizeIqSubtitleFetchUrl(subtitles[i]);
        key = trimText(getQueryParam(subUrl, "qd_tvid"));
        if (key) return "tvid:" + key;
    }
    return "unknown";
}

function getIqCachedSubtitleText(videoKey, url) {
    var cacheKey = buildIqSubtitleCacheKey(videoKey, url);
    return cacheKey ? getSessionCacheValue(cacheKey) : "";
}

function setIqCachedSubtitleText(videoKey, url, text) {
    var cacheKey = buildIqSubtitleCacheKey(videoKey, url);
    if (!cacheKey || !text) return;
    if (setSessionCacheValue(cacheKey, text)) rememberIqSubtitleCacheKey(videoKey, cacheKey);
}

function buildIqSubtitleCacheKey(videoKey, url) {
    url = trimText(url);
    if (!url) return "";
    videoKey = trimText(videoKey || getQueryParam(url, "qd_tvid") || "unknown");
    return IQ_VTT_CACHE_PREFIX + md5Hex(videoKey) + ":" + md5Hex(url);
}

function rememberIqSubtitleCacheKey(videoKey, cacheKey) {
    videoKey = trimText(videoKey || "unknown");
    cacheKey = trimText(cacheKey);
    if (!cacheKey) return;
    var now = (new Date()).getTime();
    var index = safeJsonParse(getSessionCacheValue(IQ_VTT_CACHE_INDEX_KEY)) || [];
    if (!isArray(index)) index = [];
    var found = null;
    var out = [];
    for (var i = 0; i < index.length; i++) {
        var row = index[i] || {};
        if (!row.videoKey) continue;
        if (row.videoKey === videoKey) found = row;
        else out.push(row);
    }
    if (!found) found = { videoKey: videoKey, keys: [], updatedAt: now };
    found.updatedAt = now;
    found.keys = uniqueList((found.keys || []).concat([cacheKey]));
    out.unshift(found);
    while (out.length > IQ_VTT_CACHE_MAX_VIDEOS) {
        var removed = out.pop();
        var keys = removed && removed.keys ? removed.keys : [];
        for (var j = 0; j < keys.length; j++) removeSessionCacheValue(keys[j]);
    }
    setSessionCacheValue(IQ_VTT_CACHE_INDEX_KEY, JSON.stringify(out));
}

function normalizeIqSubtitleFetchUrl(track) {
    track = track || {};
    var url = trimText(track.data || track.url || track.vtt || track.srt || "");
    if (!/^https?:\/\//i.test(url)) return "";
    return preferHttps(url);
}

function sliceIqSubtitleTextToVtt(text, startMs, endMs) {
    var cues = parseIqSubtitleCues(text);
    if (!cues.length) return "";
    var lines = ["WEBVTT", ""];
    var count = 0;
    for (var i = 0; i < cues.length; i++) {
        var cue = cues[i] || {};
        if (!isFiniteNumber(cue.startMs) || !isFiniteNumber(cue.endMs)) continue;
        if (cue.endMs <= startMs || cue.startMs >= endMs) continue;
        var cueStart = Math.max(0, cue.startMs - startMs);
        var cueEnd = Math.max(0, Math.min(cue.endMs, endMs) - startMs);
        if (cueEnd <= cueStart) continue;
        count++;
        lines.push(formatIqVttTime(cueStart) + " --> " + formatIqVttTime(cueEnd));
        for (var j = 0; j < cue.lines.length; j++) lines.push(cue.lines[j]);
        lines.push("");
    }
    return count ? lines.join("\n") : "";
}

function parseIqSubtitleCues(text) {
    text = String(text || "").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n").replace(/\r/g, "\n");
    var lines = text.split("\n");
    var cues = [];
    var i = 0;
    while (i < lines.length) {
        var line = lines[i];
        if (!trimText(line)) {
            i++;
            continue;
        }
        if (/^WEBVTT/i.test(trimText(line))) {
            i++;
            while (i < lines.length && trimText(lines[i])) i++;
            continue;
        }
        if (/^(NOTE|STYLE|REGION)(?:\s|$)/i.test(trimText(line))) {
            i++;
            while (i < lines.length && trimText(lines[i])) i++;
            continue;
        }
        var timeLine = line;
        if (timeLine.indexOf("-->") < 0 && i + 1 < lines.length && String(lines[i + 1]).indexOf("-->") >= 0) {
            i++;
            timeLine = lines[i];
        }
        if (String(timeLine).indexOf("-->") < 0) {
            i++;
            continue;
        }
        var time = parseIqSubtitleTimeLine(timeLine);
        i++;
        var body = [];
        while (i < lines.length && trimText(lines[i])) {
            body.push(lines[i]);
            i++;
        }
        if (time && body.length) {
            cues.push({
                startMs: time.startMs,
                endMs: time.endMs,
                lines: body
            });
        }
    }
    return cues;
}

function parseIqSubtitleTimeLine(line) {
    var parts = String(line || "").split("-->");
    if (parts.length < 2) return null;
    var start = trimText(parts[0]);
    var end = trimText(parts[1]).split(/\s+/)[0];
    var startMs = parseIqSubtitleTimeMs(start);
    var endMs = parseIqSubtitleTimeMs(end);
    if (!isFiniteNumber(startMs) || !isFiniteNumber(endMs) || endMs <= startMs) return null;
    return { startMs: startMs, endMs: endMs };
}

function parseIqSubtitleTimeMs(value) {
    value = trimText(value).replace(",", ".");
    if (!value) return NaN;
    var parts = value.split(":");
    var seconds = 0;
    if (parts.length === 3) seconds = Number(parts[0]) * 3600 + Number(parts[1]) * 60 + Number(parts[2]);
    else if (parts.length === 2) seconds = Number(parts[0]) * 60 + Number(parts[1]);
    else seconds = Number(parts[0]);
    return isFiniteNumber(seconds) ? Math.round(seconds * 1000) : NaN;
}

function formatIqVttTime(ms) {
    ms = Math.max(0, Math.round(Number(ms || 0)));
    var totalSeconds = Math.floor(ms / 1000);
    var milli = ms % 1000;
    var seconds = totalSeconds % 60;
    var minutes = Math.floor(totalSeconds / 60) % 60;
    var hours = Math.floor(totalSeconds / 3600);
    return padIqTime(hours, 2) + ":" + padIqTime(minutes, 2) + ":" + padIqTime(seconds, 2) + "." + padIqTime(milli, 3);
}

function padIqTime(value, length) {
    value = String(Math.max(0, Number(value || 0)));
    while (value.length < length) value = "0" + value;
    return value;
}

function buildNativeHlsTrack(url, subtitles, base, mimeType) {
    var data = url;
    var track = {
        data: data,
        type: "native",
        headers: {
            Origin: BASE_URL,
            Referer: BASE_URL + "/"
        },
        host: base || getUrlOrigin(url) || DATA_VIDEO,
        timeSkip: []
    };
    if (mimeType || /^#EXTM3U/.test(data)) track.mimeType = mimeType || "application/x-mpegURL";
    if (subtitles && subtitles.length) {
        track.subtitles = subtitles;
        track.subtitleTracks = subtitles;
        track.subtitle = subtitles[0].data || subtitles[0].url || "";
        track.subtitleType = normalizeIqSubtitleType(subtitles[0].type || track.subtitle);
        track.subtitleSource = "iq.program.stl";
    }
    return track;
}

function normalizeIqSubtitleType(value) {
    value = trimText(value).toLowerCase();
    if (value.indexOf("data:text/vtt") === 0) return "vtt";
    if (/webvtt|\.vtt(?:[?#]|$)|\bvtt\b/.test(value)) return "vtt";
    if (/\.srt(?:[?#]|$)|\bsrt\b/.test(value)) return "srt";
    return value || "vtt";
}

function base64EncodeAscii(text) {
    var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    var out = "";
    var i = 0;
    text = String(text || "");
    while (i < text.length) {
        var c1 = text.charCodeAt(i++) & 255;
        var c2 = i < text.length ? (text.charCodeAt(i++) & 255) : NaN;
        var c3 = i < text.length ? (text.charCodeAt(i++) & 255) : NaN;
        out += chars.charAt(c1 >> 2);
        out += chars.charAt(((c1 & 3) << 4) | (isNaN(c2) ? 0 : (c2 >> 4)));
        out += isNaN(c2) ? "=" : chars.charAt(((c2 & 15) << 2) | (isNaN(c3) ? 0 : (c3 >> 6)));
        out += isNaN(c3) ? "=" : chars.charAt(c3 & 63);
    }
    return out;
}

function base64EncodeUtf8(text) {
    return base64EncodeAscii(utf8EncodeString(text));
}

function utf8EncodeString(text) {
    text = String(text == null ? "" : text);
    var out = "";
    for (var i = 0; i < text.length; i++) {
        var c = text.charCodeAt(i);
        if (c >= 0xd800 && c <= 0xdbff && i + 1 < text.length) {
            var next = text.charCodeAt(i + 1);
            if (next >= 0xdc00 && next <= 0xdfff) {
                var code = 0x10000 + ((c - 0xd800) << 10) + (next - 0xdc00);
                out += String.fromCharCode(0xf0 | (code >> 18));
                out += String.fromCharCode(0x80 | ((code >> 12) & 63));
                out += String.fromCharCode(0x80 | ((code >> 6) & 63));
                out += String.fromCharCode(0x80 | (code & 63));
                i++;
                continue;
            }
        }
        if (c < 128) out += String.fromCharCode(c);
        else if (c < 2048) {
            out += String.fromCharCode(0xc0 | (c >> 6));
            out += String.fromCharCode(0x80 | (c & 63));
        } else {
            out += String.fromCharCode(0xe0 | (c >> 12));
            out += String.fromCharCode(0x80 | ((c >> 6) & 63));
            out += String.fromCharCode(0x80 | (c & 63));
        }
    }
    return out;
}

function normalizeIqHlsText(text) {
    text = String(text || "");
    text = text.replace(/http:\/\/data\.video\.iqiyi\.com/gi, "https://data.video.iqiyi.com");
    text = text.replace(/http:\/\/pcw-data\.video\.iqiyi\.com/gi, "https://pcw-data.video.iqiyi.com");
    text = text.replace(/http:\/\/cache\.m\.iqiyi\.com/gi, "https://cache.m.iqiyi.com");
    return text;
}

function isFiniteNumber(value) {
    return typeof value === "number" && isFinite(value);
}

function parseIqHlsSegments(text) {
    text = String(text || "");
    var lines = text.split(/\r?\n/);
    var segments = [];
    var seen = {};
    var byUrl = {};
    var startMs = 0;
    var nextDurationMs = 0;
    for (var i = 0; i < lines.length; i++) {
        var line = trimText(lines[i]);
        if (!line) continue;
        if (/^#EXTINF:/i.test(line)) {
            var value = line.replace(/^#EXTINF:/i, "").split(",")[0];
            var seconds = Number(value);
            nextDurationMs = isFiniteNumber(seconds) && seconds > 0 ? Math.round(seconds * 1000) : 0;
            continue;
        }
        if (!/^https?:\/\//i.test(line)) continue;
        var url = stripIqSegmentRangeParams(line);
        if (!url) {
            nextDurationMs = 0;
            continue;
        }
        var durationMs = nextDurationMs > 0 ? nextDurationMs : 0;
        var endMs = startMs + durationMs;
        if (seen[url]) {
            var existing = byUrl[url];
            if (existing && endMs > existing.endMs) {
                existing.endMs = endMs;
                existing.durationMs = Math.max(0, existing.endMs - existing.startMs);
            }
        } else {
            seen[url] = true;
            var segment = {
                url: url,
                startMs: startMs,
                endMs: endMs,
                durationMs: durationMs
            };
            byUrl[url] = segment;
            segments.push(segment);
        }
        if (durationMs > 0) startMs = endMs;
        nextDurationMs = 0;
    }
    return segments;
}

function extractIqDirectMediaUrlsFromHls(text) {
    text = String(text || "");
    var lines = text.split(/\r?\n/);
    var seen = {};
    var urls = [];
    for (var i = 0; i < lines.length; i++) {
        var line = trimText(lines[i]);
        if (!/^https?:\/\//i.test(line)) continue;
        var url = stripIqSegmentRangeParams(line);
        if (!url || seen[url]) continue;
        seen[url] = true;
        urls.push(url);
    }
    return urls;
}

function stripIqSegmentRangeParams(url) {
    url = preferHttps(url);
    var hash = "";
    var hashIndex = url.indexOf("#");
    if (hashIndex >= 0) {
        hash = url.slice(hashIndex);
        url = url.slice(0, hashIndex);
    }
    var queryIndex = url.indexOf("?");
    if (queryIndex < 0) return url + hash;
    var base = url.slice(0, queryIndex);
    var query = url.slice(queryIndex + 1);
    var drop = {
        start: true,
        end: true,
        contentlength: true,
        sd: true,
        qd_idx: true,
        qd_rt: true,
        qd_etd: true,
        qd_tc: true,
        bid: true,
        fr: true,
        qyid: true,
        vcodec: true,
        cpt: true,
        cid: true
    };
    var kept = [];
    var parts = query.split("&");
    for (var i = 0; i < parts.length; i++) {
        if (!parts[i]) continue;
        var key = parts[i].split("=")[0];
        try {
            key = decodeURIComponent(key.replace(/\+/g, " "));
        } catch (e) {}
        if (drop[key]) continue;
        kept.push(parts[i]);
    }
    return base + (kept.length ? ("?" + kept.join("&")) : "") + hash;
}

function resolveRelativeUrl(baseUrl, value) {
    value = trimText(value);
    if (!value) return "";
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(value)) return value;
    if (value.indexOf("//") === 0) return "https:" + value;
    var origin = getUrlOrigin(baseUrl);
    if (value.indexOf("/") === 0) return origin + value;
    var path = String(baseUrl || "").replace(/[?#].*$/, "");
    path = path.replace(/\/[^\/]*$/, "/") + value;
    var prefix = "";
    var match = path.match(/^(https?:\/\/[^\/]+)(\/.*)$/i);
    if (match) {
        prefix = match[1];
        path = match[2];
    }
    var parts = path.split("/");
    var stack = [];
    for (var i = 0; i < parts.length; i++) {
        var part = parts[i];
        if (!part || part === ".") continue;
        if (part === "..") stack.pop();
        else stack.push(part);
    }
    return prefix + "/" + stack.join("/");
}

function md5Hex(input) {
    function rotateLeft(lValue, iShiftBits) {
        return (lValue << iShiftBits) | (lValue >>> (32 - iShiftBits));
    }
    function addUnsigned(lX, lY) {
        var lX4 = (lX & 0x40000000);
        var lY4 = (lY & 0x40000000);
        var lX8 = (lX & 0x80000000);
        var lY8 = (lY & 0x80000000);
        var lResult = (lX & 0x3fffffff) + (lY & 0x3fffffff);
        if (lX4 & lY4) return (lResult ^ 0x80000000 ^ lX8 ^ lY8);
        if (lX4 | lY4) {
            if (lResult & 0x40000000) return (lResult ^ 0xc0000000 ^ lX8 ^ lY8);
            return (lResult ^ 0x40000000 ^ lX8 ^ lY8);
        }
        return (lResult ^ lX8 ^ lY8);
    }
    function f(x, y, z) { return (x & y) | ((~x) & z); }
    function g(x, y, z) { return (x & z) | (y & (~z)); }
    function h(x, y, z) { return (x ^ y ^ z); }
    function ii(x, y, z) { return (y ^ (x | (~z))); }
    function ff(a, b, c, d, x, s, ac) {
        a = addUnsigned(a, addUnsigned(addUnsigned(f(b, c, d), x), ac));
        return addUnsigned(rotateLeft(a, s), b);
    }
    function gg(a, b, c, d, x, s, ac) {
        a = addUnsigned(a, addUnsigned(addUnsigned(g(b, c, d), x), ac));
        return addUnsigned(rotateLeft(a, s), b);
    }
    function hh(a, b, c, d, x, s, ac) {
        a = addUnsigned(a, addUnsigned(addUnsigned(h(b, c, d), x), ac));
        return addUnsigned(rotateLeft(a, s), b);
    }
    function iii(a, b, c, d, x, s, ac) {
        a = addUnsigned(a, addUnsigned(addUnsigned(ii(b, c, d), x), ac));
        return addUnsigned(rotateLeft(a, s), b);
    }
    function convertToWordArray(str) {
        var lWordCount;
        var lMessageLength = str.length;
        var lNumberOfWordsTemp1 = lMessageLength + 8;
        var lNumberOfWordsTemp2 = (lNumberOfWordsTemp1 - (lNumberOfWordsTemp1 % 64)) / 64;
        var lNumberOfWords = (lNumberOfWordsTemp2 + 1) * 16;
        var lWordArray = new Array(lNumberOfWords - 1);
        var lBytePosition = 0;
        var lByteCount = 0;
        while (lByteCount < lMessageLength) {
            lWordCount = (lByteCount - (lByteCount % 4)) / 4;
            lBytePosition = (lByteCount % 4) * 8;
            lWordArray[lWordCount] = (lWordArray[lWordCount] | (str.charCodeAt(lByteCount) << lBytePosition));
            lByteCount++;
        }
        lWordCount = (lByteCount - (lByteCount % 4)) / 4;
        lBytePosition = (lByteCount % 4) * 8;
        lWordArray[lWordCount] = lWordArray[lWordCount] | (0x80 << lBytePosition);
        lWordArray[lNumberOfWords - 2] = lMessageLength << 3;
        lWordArray[lNumberOfWords - 1] = lMessageLength >>> 29;
        return lWordArray;
    }
    function wordToHex(lValue) {
        var out = "";
        for (var lCount = 0; lCount <= 3; lCount++) {
            var lByte = (lValue >>> (lCount * 8)) & 255;
            var value = "0" + lByte.toString(16);
            out += value.substr(value.length - 2, 2);
        }
        return out;
    }
    function utf8Encode(str) {
        str = String(str || "").replace(/\r\n/g, "\n");
        var out = "";
        for (var n = 0; n < str.length; n++) {
            var c = str.charCodeAt(n);
            if (c < 128) out += String.fromCharCode(c);
            else if (c < 2048) {
                out += String.fromCharCode((c >> 6) | 192);
                out += String.fromCharCode((c & 63) | 128);
            } else {
                out += String.fromCharCode((c >> 12) | 224);
                out += String.fromCharCode(((c >> 6) & 63) | 128);
                out += String.fromCharCode((c & 63) | 128);
            }
        }
        return out;
    }
    var x = convertToWordArray(utf8Encode(input));
    var a = 0x67452301;
    var b = 0xefcdab89;
    var c = 0x98badcfe;
    var d = 0x10325476;
    for (var k = 0; k < x.length; k += 16) {
        var aa = a;
        var bb = b;
        var cc = c;
        var dd = d;
        a = ff(a, b, c, d, x[k + 0], 7, 0xd76aa478);
        d = ff(d, a, b, c, x[k + 1], 12, 0xe8c7b756);
        c = ff(c, d, a, b, x[k + 2], 17, 0x242070db);
        b = ff(b, c, d, a, x[k + 3], 22, 0xc1bdceee);
        a = ff(a, b, c, d, x[k + 4], 7, 0xf57c0faf);
        d = ff(d, a, b, c, x[k + 5], 12, 0x4787c62a);
        c = ff(c, d, a, b, x[k + 6], 17, 0xa8304613);
        b = ff(b, c, d, a, x[k + 7], 22, 0xfd469501);
        a = ff(a, b, c, d, x[k + 8], 7, 0x698098d8);
        d = ff(d, a, b, c, x[k + 9], 12, 0x8b44f7af);
        c = ff(c, d, a, b, x[k + 10], 17, 0xffff5bb1);
        b = ff(b, c, d, a, x[k + 11], 22, 0x895cd7be);
        a = ff(a, b, c, d, x[k + 12], 7, 0x6b901122);
        d = ff(d, a, b, c, x[k + 13], 12, 0xfd987193);
        c = ff(c, d, a, b, x[k + 14], 17, 0xa679438e);
        b = ff(b, c, d, a, x[k + 15], 22, 0x49b40821);
        a = gg(a, b, c, d, x[k + 1], 5, 0xf61e2562);
        d = gg(d, a, b, c, x[k + 6], 9, 0xc040b340);
        c = gg(c, d, a, b, x[k + 11], 14, 0x265e5a51);
        b = gg(b, c, d, a, x[k + 0], 20, 0xe9b6c7aa);
        a = gg(a, b, c, d, x[k + 5], 5, 0xd62f105d);
        d = gg(d, a, b, c, x[k + 10], 9, 0x02441453);
        c = gg(c, d, a, b, x[k + 15], 14, 0xd8a1e681);
        b = gg(b, c, d, a, x[k + 4], 20, 0xe7d3fbc8);
        a = gg(a, b, c, d, x[k + 9], 5, 0x21e1cde6);
        d = gg(d, a, b, c, x[k + 14], 9, 0xc33707d6);
        c = gg(c, d, a, b, x[k + 3], 14, 0xf4d50d87);
        b = gg(b, c, d, a, x[k + 8], 20, 0x455a14ed);
        a = gg(a, b, c, d, x[k + 13], 5, 0xa9e3e905);
        d = gg(d, a, b, c, x[k + 2], 9, 0xfcefa3f8);
        c = gg(c, d, a, b, x[k + 7], 14, 0x676f02d9);
        b = gg(b, c, d, a, x[k + 12], 20, 0x8d2a4c8a);
        a = hh(a, b, c, d, x[k + 5], 4, 0xfffa3942);
        d = hh(d, a, b, c, x[k + 8], 11, 0x8771f681);
        c = hh(c, d, a, b, x[k + 11], 16, 0x6d9d6122);
        b = hh(b, c, d, a, x[k + 14], 23, 0xfde5380c);
        a = hh(a, b, c, d, x[k + 1], 4, 0xa4beea44);
        d = hh(d, a, b, c, x[k + 4], 11, 0x4bdecfa9);
        c = hh(c, d, a, b, x[k + 7], 16, 0xf6bb4b60);
        b = hh(b, c, d, a, x[k + 10], 23, 0xbebfbc70);
        a = hh(a, b, c, d, x[k + 13], 4, 0x289b7ec6);
        d = hh(d, a, b, c, x[k + 0], 11, 0xeaa127fa);
        c = hh(c, d, a, b, x[k + 3], 16, 0xd4ef3085);
        b = hh(b, c, d, a, x[k + 6], 23, 0x04881d05);
        a = hh(a, b, c, d, x[k + 9], 4, 0xd9d4d039);
        d = hh(d, a, b, c, x[k + 12], 11, 0xe6db99e5);
        c = hh(c, d, a, b, x[k + 15], 16, 0x1fa27cf8);
        b = hh(b, c, d, a, x[k + 2], 23, 0xc4ac5665);
        a = iii(a, b, c, d, x[k + 0], 6, 0xf4292244);
        d = iii(d, a, b, c, x[k + 7], 10, 0x432aff97);
        c = iii(c, d, a, b, x[k + 14], 15, 0xab9423a7);
        b = iii(b, c, d, a, x[k + 5], 21, 0xfc93a039);
        a = iii(a, b, c, d, x[k + 12], 6, 0x655b59c3);
        d = iii(d, a, b, c, x[k + 3], 10, 0x8f0ccc92);
        c = iii(c, d, a, b, x[k + 10], 15, 0xffeff47d);
        b = iii(b, c, d, a, x[k + 1], 21, 0x85845dd1);
        a = iii(a, b, c, d, x[k + 8], 6, 0x6fa87e4f);
        d = iii(d, a, b, c, x[k + 15], 10, 0xfe2ce6e0);
        c = iii(c, d, a, b, x[k + 6], 15, 0xa3014314);
        b = iii(b, c, d, a, x[k + 13], 21, 0x4e0811a1);
        a = iii(a, b, c, d, x[k + 4], 6, 0xf7537e82);
        d = iii(d, a, b, c, x[k + 11], 10, 0xbd3af235);
        c = iii(c, d, a, b, x[k + 2], 15, 0x2ad7d2bb);
        b = iii(b, c, d, a, x[k + 9], 21, 0xeb86d391);
        a = addUnsigned(a, aa);
        b = addUnsigned(b, bb);
        c = addUnsigned(c, cc);
        d = addUnsigned(d, dd);
    }
    return (wordToHex(a) + wordToHex(b) + wordToHex(c) + wordToHex(d)).toLowerCase();
}

/* ============================================================================
 * Phần 3: lớp VAX / Native (map entry vBook -> hợp đồng plugin VAAPP)
 * ==========================================================================*/
function iqVaxJson(value) { return JSON.stringify(value == null ? null : value); }

function iqVaxCard(card) {
  card = card || {};
  var link = String(card.link || "");
  if (!link) return null;
  return {
    id: link,
    title: trimText(card.name || card.title || "iQIYI"),
    posterUrl: preferHttps(card.cover || ""),
    backdropUrl: preferHttps(card.cover || ""),
    description: trimText(card.description || ""),
    year: "",
    quality: "HD",
    episode_current: "",
    lang: "Tiếng Việt",
    tag: card.tag || "",
    datasend: link
  };
}

function iqVaxCards(cards) {
  var items = [];
  var seen = {};
  for (var i = 0; i < (cards || []).length; i++) {
    var c = iqVaxCard(cards[i]);
    if (!c || seen[c.id]) continue;
    seen[c.id] = true;
    items.push(c);
  }
  return items;
}

function iqVaxResolveUrl(slug, datasend) {
  var candidate = "";
  var d = datasend;
  if (d && typeof d === "string") {
    var parsed = safeJsonParse(d);
    if (parsed && typeof parsed === "object") candidate = parsed.url || parsed.link || "";
    else if (/^https?:\/\//i.test(d)) candidate = d;
  } else if (d && typeof d === "object") {
    candidate = d.url || d.link || "";
  }
  if (!candidate) candidate = String(slug || "");
  candidate = String(candidate).split("|data:")[0].split("|")[0];
  if (/^https?:\/\//i.test(candidate)) return normalizeUrl(candidate);
  if (/^\/?(?:play|album)\//i.test(candidate)) return BASE_URL + "/" + candidate.replace(/^\/+/, "");
  if (candidate) return buildPlayUrl(candidate);
  return "";
}

function iqVaxNormalizeSlug(slug) {
  var payload = String(slug == null ? "" : slug);
  if (payload.charAt(0) !== "{") {
    try { payload = decodeURIComponent(payload); } catch (e) {}
  }
  if (payload.charAt(0) !== "{") payload = buildIqFeedInput("page", 0, "Đề xuất", { pageSt: "home_web", path: "/", pgSize: 4 });
  return payload;
}

function getManifest() {
  return iqVaxJson({
    id: "iqiyi",
    name: "iQIYI [MOVIE]",
    version: "1.0.2",
    author: "VAX",
    description: "iQIYI quốc tế, tìm kiếm, chi tiết, phát HLS/DASH kèm phụ đề.",
    baseUrl: BASE_URL,
    referrer: REFERER,
    imageReferer: REFERER,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/iqiyi.png",
    isEnabled: true,
    isAdult: false,
    type: "MOVIE",
    playerType: "exoplayer",
    subtitleCat: false,
    adblock: true,
    debug: true
  });
}

function getHomeSections() {
  return iqVaxJson([
    { slug: buildIqFeedInput("page", 0, "Đề xuất", { pageSt: "home_web", path: "/", pgSize: 4 }), title: "Đề xuất", type: "Grid" }
  ]);
}

function getPrimaryCategories() {
  return iqVaxJson([
    { name: "Phim bộ", slug: buildIqFeedInput("page", 2, "Phim bộ", { pageSt: "drama_web", path: "/drama", pgSize: 4 }) },
    { name: "Phim lẻ", slug: buildIqFeedInput("page", 1, "Phim lẻ", { pageSt: "movie_web", path: "/movie", pgSize: 4 }) },
    { name: "Phim Hàn", slug: buildIqFeedInput("page", 2, "Phim Hàn", { pageSt: "kdrama_web", path: "/kdrama", pgSize: 4 }) },
    { name: "Hoạt hình", slug: buildIqFeedInput("page", 4, "Hoạt hình", { pageSt: "anime_web", path: "/anime", pgSize: 4 }) },
    { name: "Bảng xếp hạng", slug: buildIqFeedInput("page", 0, "Bảng xếp hạng", { pageSt: "ranking_web", path: "/ranking", pgSize: 4 }) }
  ]);
}

function getFilterConfig() { return "{}"; }
function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCategoriesResponse() { return "[]"; }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }

function getUrlList(slug, filtersJson) {
  var page = 1;
  var f = safeJsonParse(filtersJson);
  if (f && f.page) page = Math.max(1, parseInt(f.page, 10) || 1);
  var payload = iqVaxNormalizeSlug(slug);
  return BASE_URL + "/?iq_list=" + encodeURIComponent(payload) + "&page=" + page;
}

function parseListResponse(html, apiUrl) {
  var payload = getQueryParam(apiUrl, "iq_list");
  var page = Math.max(1, parseInt(getQueryParam(apiUrl, "page"), 10) || 1);
  if (!payload) throw new Error("iQIYI: thiếu cấu hình danh sách");
  var result = fetchIqGen(payload, String(page));
  var items = iqVaxCards(result.items);
  var hasNext = !!result.next;
  iqVaxLog("list page=" + page + " items=" + items.length + " next=" + (result.next || "-"));
  return iqVaxJson({ items: items, pagination: { currentPage: page, totalPages: hasNext ? page + 1 : page } });
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  var f = safeJsonParse(filtersJson);
  if (f && f.page) page = Math.max(1, parseInt(f.page, 10) || 1);
  return BASE_URL + "/?iq_search=" + encodeURIComponent(String(keyword == null ? "" : keyword)) + "&page=" + page;
}

function parseSearchResponse(html, apiUrl) {
  var keyword = getQueryParam(apiUrl, "iq_search");
  var page = Math.max(1, parseInt(getQueryParam(apiUrl, "page"), 10) || 1);
  var result = searchIqCards(keyword, String(page));
  var items = iqVaxCards(result.items);
  var hasNext = !!result.next;
  iqVaxLog("search '" + keyword + "' page=" + page + " items=" + items.length);
  return iqVaxJson({ items: items, pagination: { currentPage: page, totalPages: hasNext ? page + 1 : page } });
}

function getUrlDetail(slug, datasend) {
  var url = iqVaxResolveUrl(slug, datasend);
  if (!url) url = BASE_URL + "/";
  return url;
}

function iqVaxEpisodeName(raw, index) {
  var text = trimText(raw || "");
  var m = text.match(/第\s*(\d+)\s*集/);
  if (m) return "Tập " + Number(m[1]);
  m = text.match(/(\d+)/);
  if (m) return "Tập " + Number(m[1]);
  if (/预告|預告|trailer/i.test(text)) return "Trailer";
  if (/花絮|片花|幕后|幕後/i.test(text)) return "Hậu trường";
  if (/正片/i.test(text)) return "Phim chính";
  return "Tập " + (Number(index || 0) + 1);
}

function parseMovieDetail(html, apiUrl, datasend) {
  var url = iqVaxResolveUrl(apiUrl, datasend);
  if (!url) throw new Error("iQIYI: thiếu URL chi tiết");
  iqVaxLog("detail " + url);
  var seededPage = html ? seedIqPageCache(url, html) : null;
  if (!seededPage && html && apiUrl && apiUrl !== url) seededPage = seedIqPageCache(apiUrl, html);
  var detail = fetchIqDetail(url, html);
  var toc = [];
  try { toc = fetchIqToc(url, html) || []; } catch (e) { iqVaxLog("toc error " + (e && e.message ? e.message : e)); }
  var pageForMeta = seededPage || _iqGetCachedPage(url);
  var metaNext = pageForMeta ? pageForMeta.next : null;
  var curVid = metaNext ? (getPlayState(metaNext).curVideoInfo || getAlbumState(metaNext).defaultVideoInfo || {}) : {};
  var curTvId = trimText(curVid.tvId || curVid.qipuIdStr || curVid.qipuId || "");
  var curVidHash = trimText(curVid.vid || "");
  var baseHint = {};
  if (metaNext) {
    baseHint.modeCode = getModeCode(metaNext);
    baseHint.langCode = getLangCode(metaNext);
    baseHint.ptid = getPtid(metaNext);
    baseHint.uid = extractUid(metaNext);
  }
  var wpUrl = _iqLastWebpackUrl || getStoredValue("iq_webpack_url_v1") || "";
  if (wpUrl) baseHint.wp = wpUrl;
  function makeEpDs(epUrl, tvId, vid) {
    var obj = { url: epUrl };
    var t = trimText(tvId || "");
    var v = trimText(vid || "");
    if (!v && t && curTvId && t === curTvId && curVidHash) v = curVidHash;
    if (!t && !v && curTvId && curVidHash && _iqExtractCodeKey(epUrl) && _iqExtractCodeKey(epUrl) === _iqExtractCodeKey(url)) {
      t = curTvId;
      v = curVidHash;
    }
    if (t) obj.tvId = t;
    if (v) obj.vid = v;
    if (baseHint.modeCode) obj.modeCode = baseHint.modeCode;
    if (baseHint.langCode) obj.langCode = baseHint.langCode;
    if (baseHint.ptid) obj.ptid = baseHint.ptid;
    if (baseHint.uid && baseHint.uid !== "0") obj.uid = baseHint.uid;
    if (baseHint.wp) obj.wp = baseHint.wp;
    return iqVaxJson(obj);
  }
  try {
    var _names = [];
    for (var _k = 0; _k < toc.length && _k < 60; _k++) {
      _names.push(String((toc[_k] && toc[_k].name) || "").replace(/\s+/g, " ").replace(/^\s+|\s+$/g, ""));
    }
    iqVaxLog("epnames[" + trimText(detail.name || "") + "] (" + toc.length + ") " + _names.join(" | "));
  } catch (e2) {}
  var episodes = [];
  var seen = {};
  for (var i = 0; i < toc.length; i++) {
    var ep = toc[i] || {};
    var epUrl = ep.url || "";
    if (!epUrl || seen[epUrl]) continue;
    seen[epUrl] = true;
    episodes.push({
      id: epUrl,
      slug: "ep-" + (i + 1),
      name: iqVaxEpisodeName(ep.name, i),
      thumb: preferHttps(detail.cover || ""),
      datasend: makeEpDs(epUrl, ep.tvId, ep.vid)
    });
  }
  if (!episodes.length) {
    episodes.push({ id: url, slug: "ep-1", name: trimText(detail.name || "Phát"), thumb: preferHttps(detail.cover || ""), datasend: makeEpDs(url, curTvId, curVidHash) });
  }
  return iqVaxJson({
    id: detail.bookId || url,
    title: trimText(detail.name || "iQIYI"),
    posterUrl: preferHttps(detail.cover || ""),
    backdropUrl: preferHttps(detail.cover || ""),
    description: trimText(detail.description || detail.detail || ""),
    year: "",
    quality: "HD",
    type: detail.format === "single" ? "movie" : "tv",
    episode_current: detail.ongoing ? "Đang cập nhật" : "",
    category: trimText(detail.author || ""),
    servers: [{ name: "iQIYI", episodes: episodes }]
  });
}

function parseDetailResponse(html, apiUrl, datasend) {
  return getStreamLink(apiUrl, datasend);
}

function iqVaxStreamHeaders() {
  return { "User-Agent": IQ_VAX_UA, "Referer": REFERER || (BASE_URL + "/"), "Origin": BASE_URL };
}

function iqVaxSubtitles(track) {
  var out = [];
  var list = (track && track.subtitles) || [];
  for (var i = 0; i < list.length; i++) {
    var s = list[i] || {};
    var u = s.url || s.data || "";
    if (!u) continue;
    out.push({ lang: trimText(s.title || s.label || s.language || s.lang || ("Phụ đề " + (i + 1))), url: u, type: s.type || "" });
  }
  return out;
}

/* Tải playlist (kể cả master) và chuẩn hoá byte-range iQIYI thành nội dung M3U8 inline. */
function iqVaxLoadMediaPlaylist(playlistUrl, headers, depth) {
  depth = depth || 0;
  if (depth > 2) return null;
  var res = fetchText(playlistUrl, { headers: headers });
  var txt = res && res.text ? String(res.text) : "";
  if (!txt || txt.indexOf("#EXTM3U") < 0) return null;
  if (txt.indexOf("#EXT-X-STREAM-INF") >= 0) {
    var lines = txt.split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
      var line = trimText(lines[i]);
      if (!line || line.charAt(0) === "#") continue;
      var child = preferHttps(resolveRelativeUrl(playlistUrl, line));
      return iqVaxLoadMediaPlaylist(child, headers, depth + 1);
    }
    return null;
  }
  try {
    return { url: playlistUrl, content: normalizeIqFullHls(txt, playlistUrl) };
  } catch (e) {
    return { url: playlistUrl, content: txt };
  }
}

function iqVaxPickDash(url, context) {
  var bids = [600, 300, 100];
  var kinds = ["f4v", "m3u8"];
  iqVaxPickDash.lastError = null;
  for (var ki = 0; ki < kinds.length; ki++) {
    for (var bi = 0; bi < bids.length; bi++) {
      try {
        var res = fetchDashDataFromContext(context, bids[bi], false, kinds[ki]);
        var videos = res && res.data && res.data.program && Array.isArray(res.data.program.video) ? res.data.program.video : [];
        var v = pickDashVideo(res.data, bids[bi]);
        if (isPlayableDashItem(v)) return { dash: res.data, video: v, bid: bids[bi] };
        // If response already listed videos and NONE have playable media URLs for this format, skip remaining bids for this kind
        if (videos.length > 0 && !videos.some(function(x){ return isPlayableDashItem(x); })) {
          if (v && v.s) iqVaxPickDash.lastError = (BID_LABELS[String(v.bid || bids[bi])] || bids[bi]) + " bị giới hạn VIP";
          break;
        }
        if (v && v.s) iqVaxPickDash.lastError = (BID_LABELS[String(v.bid || bids[bi])] || bids[bi]) + " bị giới hạn VIP";
      } catch (e) {
        iqVaxPickDash.lastError = e && e.message ? e.message : String(e);
      }
    }
  }
  return null;
}

function iqVaxStreamFromDash(dash, video) {
  var subtitles = iqVaxSubtitles({ subtitles: buildIqSubtitleTracks(dash) });
  var headers = iqVaxStreamHeaders();
  var base = preferHttps(dash && dash.dm3u8 ? dash.dm3u8 : (DATA_VIDEO + "/"));
  var bidLabel = BID_LABELS[String(video.bid)] || String(video.bid || "");

  if (video.m3u8Url) {
    var murl = preferHttps(resolveRelativeUrl(base, video.m3u8Url));
    try {
      var media = iqVaxLoadMediaPlaylist(murl, headers, 0);
      if (media && media.content && media.content.indexOf("#EXTM3U") === 0) {
        iqVaxLog("stream m3u8Url normalized bid=" + bidLabel + " len=" + media.content.length);
        return iqVaxJson({ url: media.url, baseUrl: media.url, m3u8Content: media.content, mimeType: "application/x-mpegURL", isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
      }
    } catch (e) {}
    iqVaxLog("stream m3u8Url direct bid=" + bidLabel);
    return iqVaxJson({ url: murl, mimeType: "application/x-mpegURL", isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
  }

  if (video.m3u8) {
    var inline = normalizeIqFullHls(String(video.m3u8), base);
    iqVaxLog("stream inline bid=" + bidLabel + " len=" + inline.length);
    return iqVaxJson({ url: base, baseUrl: base, m3u8Content: inline, mimeType: "application/x-mpegURL", isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
  }

  if (video.mpdUrl) {
    var murl2 = preferHttps(resolveRelativeUrl(base, video.mpdUrl));
    iqVaxLog("stream mpd bid=" + bidLabel + " url=" + murl2.slice(0, 90));
    return iqVaxJson({ url: murl2, mimeType: "application/dash+xml", isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
  }

  if (video.s) throw new Error((bidLabel || "Track") + " bị giới hạn, cần VIP/đăng nhập trong trình duyệt tích hợp");
  throw new Error("Track iQIYI chưa trả HLS/MPD cho chất lượng này");
}

function iqVaxStreamFromTrack(url, track) {
  var data = track && track.data ? String(track.data) : "";
  if (!data) throw new Error("iQIYI không trả được link phát");
  var mimeType = (track && track.mimeType) || "application/x-mpegURL";
  var subtitles = iqVaxSubtitles(track);
  var headers = iqVaxStreamHeaders();
  if (data.indexOf("#EXTM3U") === 0) {
    var base = (track && track.host) || DATA_VIDEO || (BASE_URL + "/");
    return iqVaxJson({ url: base, baseUrl: base, m3u8Content: data, mimeType: "application/x-mpegURL", isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
  }
  return iqVaxJson({ url: data, mimeType: mimeType, isEmbed: false, headers: headers, subtitles: subtitles, skipTimes: [] });
}

function getStreamLink(episodeId, datasend) {
  var url = iqVaxResolveUrl(episodeId, datasend);
  if (!url) throw new Error("iQIYI: thiếu URL phát");
  var hint = null;
  if (datasend && typeof datasend === "string") hint = safeJsonParse(datasend);
  else if (datasend && typeof datasend === "object") hint = datasend;
  iqVaxLog("stream " + url);
  var lastErr = null;
  var context = null;
  try { context = createDashContext(url, hint); }
  catch (e) { iqVaxLog("context fail: " + (e && e.message ? e.message : e)); lastErr = e; }
  if (context) {
    var picked = iqVaxPickDash(url, context);
    if (picked) return iqVaxStreamFromDash(picked.dash, picked.video);
    if (iqVaxPickDash.lastError && !lastErr) lastErr = new Error(iqVaxPickDash.lastError);
    iqVaxLog("stream no playable in dash: " + (iqVaxPickDash.lastError || "-"));
  }
  var bids = [600, 500, 300, 200, 100];
  for (var i = 0; i < bids.length; i++) {
    try {
      var out = iqVaxStreamFromTrack(url, resolveIqTrack({ url: url, bid: bids[i] }));
      iqVaxLog("stream fallback ok bid=" + bids[i]);
      return out;
    } catch (e2) {
      lastErr = e2;
      iqVaxLog("stream fallback bid=" + bids[i] + " fail: " + (e2 && e2.message ? e2.message : e2));
    }
  }
  throw lastErr || new Error("iQIYI không phát được");
}

function getUrlPlay(id) { return iqVaxResolveUrl(id, null); }
function parseEmbedResponse() { return "{}"; }
