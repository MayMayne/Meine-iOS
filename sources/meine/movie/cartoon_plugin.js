// ===== TOPCARTOONS.TV VAX PLUGIN v1.5 =====
// Chỉ dùng 2 tài nguyên ĐÃ có trên CDN (không cần file mới):
//   Plugins/movie/cartoon_catalog.json      (355KB: 3016 phim lẻ + 31 series)
//   Plugins/movie/cartoon_eps/<slug>.json   (tập của từng series, 4-22KB)
//
// Ràng buộc quan trọng của native: getUrlList BẮT BUỘC trả URL string,
// app tự fetch rồi mới gọi parseListResponse. Vì vậy plugin nạp sẵn catalog
// bằng httpRequest (cache RAM theo phiên) rồi trả 1 URL nhỏ để app fetch
// (body bị bỏ qua); parseListResponse cắt trang từ cache → gần như tức thì.
// Nếu cache chưa có (httpRequest fail) → trả URL catalog để app fetch bù.
//
// getUrlDetail được phép trả JSON MovieDetail trực tiếp (cả native lẫn web).

var iddomain = "topcartoons";
BASEURL = "https://www.topcartoons.tv";
NEWDDOMAIN = false;
var popup_html = "";

var CT_CDN = "https://vaxplugins.alokillgtv05.workers.dev/Plugins/movie/";
var CT_CDN_FALLBACK = "https://raw.githubusercontent.com/alokillgtv04/vaxplugins/main/Plugins/movie/";
var CT_IMG_PROXY = "https://img.alokillgtv03.workers.dev/?url=";
/* ⚠️ PHẢI dùng www: chứng chỉ TLS của topcartoons.tv (không www) chỉ cấp cho
   CN=www.topcartoons.tv → mọi request https://topcartoons.tv/... bị lỗi cert,
   worker ảnh nhận 526 → toàn bộ poster/tập trắng. www thì 200 OK. */
var CT_IMG_BASE = "https://www.topcartoons.tv/wp-content/uploads/";
var CT_VID_BASE = "https://ww.topcartoons.tv/video/";
var CT_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

/* File nhỏ đã live, dùng làm URL "mồi" cho app fetch (body không dùng).
   Thêm query riêng cho từng request để tránh app/CDN dedupe theo URL. */
var CT_PING = CT_CDN + "cartoon_eps/i-am-weasel.json";

var CT_PER_PAGE = 24;
var CT_CACHE_TTL = 6 * 3600 * 1000;

function CT_LOG() {
  try { console.log.apply(console, ['[Cartoon]'].concat([].slice.call(arguments))); } catch (e) {}
  try { if (typeof log === 'function') log('[Cartoon] ' + [].slice.call(arguments).join(' ')); } catch (e) {}
}

CT_LOG("===== PLUGIN v1.7 =====", (typeof window !== 'undefined') ? "webview" : "native");

/* ⭐ Xoá cache detail/list CŨ của plugin một lần khi schema đổi.
   Bản trước chưa lưu backdrop/thumb của tập; cache detail 24h sẽ trả lại
   detail cũ → playlist không có ảnh. Chỉ chạy trong WebView (có localStorage)
   và chỉ 1 lần cho mỗi schema để không phá cache về sau. */
(function _ctMigrateCache() {
  try {
    if (typeof localStorage === 'undefined') return;
    var SCHEMA = 'ct_schema_v4';
    if (localStorage.getItem(SCHEMA) === '1') return;
    var kill = [];
    for (var i = localStorage.length - 1; i >= 0; i--) {
      var k = localStorage.key(i);
      if (k && k.indexOf('plgc') === 0 && k.indexOf('cartoon') > -1) kill.push(k);
    }
    for (var j = 0; j < kill.length; j++) localStorage.removeItem(kill[j]);
    localStorage.setItem(SCHEMA, '1');
    CT_LOG("cache cũ đã xoá:", kill.length, "entries");
  } catch (e) {}
})();

// =============================================================================
// HTTP đọc JSON tĩnh
// =============================================================================
function _ctGet(url) {
  try {
    if (typeof httpRequest === 'function') {
      var res = httpRequest(url, { method: 'GET', headers: { 'Accept': 'application/json' } });
      if (res && res.isSuccessful && res.body) return String(res.body);
      if (res && res.body) return String(res.body);
      CT_LOG("httpRequest fail", url, (res && res.status) || 0);
    }
  } catch (e) { CT_LOG("httpRequest err:", e && e.message || e); }
  try {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', url, false);
    xhr.send(null);
    if (xhr.status >= 200 && xhr.status < 300 && xhr.responseText) return xhr.responseText;
  } catch (e2) { CT_LOG("xhr err:", e2 && e2.message || e2); }
  return "";
}

function _ctGetJson(path) {
  var bases = [CT_CDN, CT_CDN_FALLBACK];
  for (var i = 0; i < bases.length; i++) {
    var txt = _ctGet(bases[i] + path);
    if (!txt || txt.length < 5) continue;
    try {
      var j = JSON.parse(txt.replace(/^\uFEFF/, "").trim());
      if (j) return j;
    } catch (e) { CT_LOG("JSON parse fail", path, e && e.message || e); }
  }
  return null;
}

// =============================================================================
// CATALOG CACHE
// =============================================================================
var _ctCat = null;
var _ctCatTs = 0;

function _ctCatalog() {
  if (_ctCat && (Date.now() - _ctCatTs) < CT_CACHE_TTL) return _ctCat;
  var j = _ctGetJson("cartoon_catalog.json");
  if (j && j.c && j.s) {
    _ctCat = j;
    _ctCatTs = Date.now();
    CT_LOG("catalog OK", j.c.length, "cartoons /", j.s.length, "series");
  }
  return _ctCat;
}

function _ctCatalogFromBody(body) {
  if (!body) return null;
  try {
    var j = JSON.parse(String(body).replace(/^\uFEFF/, "").trim());
    if (j && j.c && j.s) {
      _ctCat = j;
      _ctCatTs = Date.now();
      CT_LOG("catalog from body", j.c.length, "/", j.s.length);
      return j;
    }
  } catch (e) {}
  return null;
}

var _ctEpCache = {};
function _ctEpisodes(slug) {
  var c = _ctEpCache[slug];
  if (c && (Date.now() - c.ts) < CT_CACHE_TTL) return c.v;
  /* ?v=2: bản cũ chỉ có [name, mp4]; thêm ảnh tập nên phải bust cache CDN/app */
  var j = _ctGetJson("cartoon_eps/" + slug + ".json?v=2");
  if (j && j.eps) { _ctEpCache[slug] = { v: j.eps, ts: Date.now() }; return j.eps; }
  return [];
}

// =============================================================================
// HELPERS
// =============================================================================
function _ctDecode(s) {
  try { if (typeof decodeHTMLtext === 'function') return decodeHTMLtext(String(s || '')); } catch (e) {}
  return String(s || '')
    .replace(/&#(\d+);/g, function (m, d) { return String.fromCharCode(parseInt(d, 10)); })
    .replace(/&#x([0-9a-f]+);/gi, function (m, h) { return String.fromCharCode(parseInt(h, 16)); })
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&#0?39;/g, "'");
}

function _ctImg(file) {
  if (!file) return "";
  var full = /^https?:\/\//i.test(file) ? file : (CT_IMG_BASE + file);
  return CT_IMG_PROXY + encodeURIComponent(full);
}

function _ctVid(file) {
  if (!file) return "";
  return /^https?:\/\//i.test(file) ? file : (CT_VID_BASE + file);
}

function _ctPage(filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
  return Math.max(1, page);
}

function _ctParseKey(id) {
  var m = String(id || "").match(/^(cartoon|series)\/(.+)$/);
  return m ? { kind: m[1], slug: m[2] } : null;
}

/* cartoon row: [slug, title, posterFile, year, videoFile]
   series  row: [slug, title, posterFile, epCount] */
function _ctCartoonItem(row) {
  return {
    id: 'cartoon/' + row[0],
    title: _ctDecode(row[1]),
    posterUrl: _ctImg(row[2]),
    backdropUrl: _ctImg(row[2]),
    year: row[3] || "",
    quality: row[4] ? "MP4" : "HD",
    episode_current: "Full",
    lang: "English",
    description: ""
  };
}

function _ctSeriesItem(row) {
  return {
    id: 'series/' + row[0],
    title: _ctDecode(row[1]),
    posterUrl: _ctImg(row[2]),
    backdropUrl: _ctImg(row[2]),
    year: "",
    quality: "Series",
    episode_current: (row[3] || 0) + " tập",
    lang: "English",
    description: ""
  };
}

function _ctPipeData(url) {
  var u = String(url || "");
  var i = u.indexOf('|data:');
  if (i === -1) return "";
  try { return decodeURIComponent(u.substring(i + 6)); } catch (e) { return ""; }
}

function _ctMeta(url) {
  var meta = { kind: "", page: 1, kw: "", slug: "" };
  var u = String(url || "");

  /* 1) Đọc query của URL sạch (phần trước dấu |) — sống sót cả khi app cắt pipe */
  var clean = u.split('|')[0];
  var qi = clean.indexOf('?');
  if (qi > -1) {
    var q = clean.substring(qi + 1);
    var m;
    if ((m = q.match(/(?:^|&)kind=([^&]+)/))) meta.kind = decodeURIComponent(m[1]);
    if ((m = q.match(/(?:^|&)page=(\d+)/))) meta.page = parseInt(m[1], 10) || 1;
    if ((m = q.match(/(?:^|&)kw=([^&]*)/))) meta.kw = decodeURIComponent(m[1]);
  }

  /* 2) Pipe data ưu tiên hơn (app luôn truyền lại full URL cho parser) */
  var tail = _ctPipeData(u);
  if (tail) {
    var m2;
    if ((m2 = tail.match(/(?:^|&)kind=([^&]+)/))) meta.kind = decodeURIComponent(m2[1]);
    if ((m2 = tail.match(/(?:^|&)page=(\d+)/))) meta.page = parseInt(m2[1], 10) || 1;
    if ((m2 = tail.match(/(?:^|&)kw=([^&]*)/))) meta.kw = decodeURIComponent(m2[1]);
    if ((m2 = tail.match(/(?:^|&)slug=([^&]+)/))) meta.slug = decodeURIComponent(m2[1]);
  }
  return meta;
}

// =============================================================================
// MANIFEST / MENU
// =============================================================================
function getManifest() {
  try {
    return JSON.stringify({
      "id": "cartoon",
      "name": "Cartoon [ANIME]",
      "version": "1.8",
      "author": "VAX",
      "info": "TopCartoons.tv — 3016 phim lẻ + 31 series, stream MP4 trực tiếp.",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugins.alokillgtv05.workers.dev/img/icon2/cartoon.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "VIDEO",
      "layoutType": "HORIZONTAL",
      "subtitleCat": false,
      "playerType": "exoplayer",
      "headers": { "Referer": BASEURL + "/", "Origin": BASEURL }
    });
  } catch (e) {
    return JSON.stringify({ id: "loi", name: "Plugin lỗi: " + e, baseUrl: BASEURL });
  }
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "cartoons", title: "Cartoons", type: "HORIZONTAL", path: "anime" },
    { slug: "series", title: "Series", type: "Grid", path: "anime" }
  ]);
}

function getLISTmenu() {
  return JSON.stringify([
    { link: "cartoons", name: "Cartoons" },
    { link: "series", name: "Series" }
  ]);
}

function getPrimaryCategories() { return getLISTmenu(); }

function getFilterConfig() {
  try { return JSON.stringify({ category: JSON.parse(getLISTmenu()) }); }
  catch (e) { return JSON.stringify({ category: [] }); }
}

// =============================================================================
// URL BUILDERS — luôn trả URL string (native-safe)
// =============================================================================
function _ctBaseUrl(params) {
  /* KHÔNG gọi mạng trong getUrlList (native chạy trên UI thread).
     - Cache RAM đã có → trả file nhỏ 4KB (app fetch cho có, body bỏ qua).
     - Chưa có → trả chính catalog để app fetch 1 lần; parseListResponse
       nạp catalog từ body rồi cache cho các trang sau.
     kind/page/kw đặt ngay trong QUERY của URL sạch: nếu app cắt mất pipe thì
     parser vẫn biết đang ở section nào (đây là lỗi "Series ra tập lẻ"). */
  var base = _ctCat ? CT_PING : (CT_CDN + "cartoon_catalog.json");
  var qs = [];
  for (var k in params) {
    if (params.hasOwnProperty(k) && params[k] !== undefined && params[k] !== "") {
      qs.push(encodeURIComponent(k) + "=" + encodeURIComponent(String(params[k])));
    }
  }
  return base + (base.indexOf("?") > -1 ? "&" : "?") + qs.join("&");
}

function getUrlList(slug, filtersJson) {
  var s = String(slug || "cartoons");
  var page = _ctPage(filtersJson);
  var kind = (s.indexOf("series") === 0) ? "series" : "cartoon";
  if (s.indexOf("search:") === 0) {
    var skw = s.substring(7);
    return _ctBaseUrl({ kind: "all", kw: skw, page: page }) + "|data:" + encodeURIComponent("kw=" + skw + "&page=" + page);
  }
  CT_LOG("getUrlList", kind, "page", page);
  return _ctBaseUrl({ kind: kind, page: page }) + "|data:" + encodeURIComponent("kind=" + kind + "&page=" + page);
}

function getUrlSearch(keyword, filtersJson) {
  var page = _ctPage(filtersJson);
  CT_LOG("getUrlSearch page", page);
  var q = String(keyword || "");
  return _ctBaseUrl({ kind: "all", kw: q, page: page }) + "|data:" + encodeURIComponent("kw=" + q + "&page=" + page);
}

// =============================================================================
// LIST PARSER
// =============================================================================
function _ctSlice(kind, page, kw) {
  var cat = _ctCat;
  if (!cat) return null;

  var rows;
  if (kw) {
    var k = String(kw).toLowerCase();
    var cRows = (cat.c || []).filter(function (r) {
      return String(r[0]).indexOf(k) > -1 || String(_ctDecode(r[1])).toLowerCase().indexOf(k) > -1;
    });
    var sRows = (cat.s || []).filter(function (r) {
      return String(r[0]).indexOf(k) > -1 || String(_ctDecode(r[1])).toLowerCase().indexOf(k) > -1;
    });
    var all = [];
    var i;
    for (i = 0; i < cRows.length; i++) all.push(_ctCartoonItem(cRows[i]));
    for (i = 0; i < sRows.length; i++) all.push(_ctSeriesItem(sRows[i]));
    var tp = Math.max(1, Math.ceil(all.length / CT_PER_PAGE));
    if (page > tp) page = tp;
    return {
      items: all.slice((page - 1) * CT_PER_PAGE, page * CT_PER_PAGE),
      pagination: { currentPage: page, totalPages: tp }
    };
  }

  if (kind === "series") {
    rows = (cat.s || []).slice().sort(function (a, b) {
      return String(_ctDecode(a[1])).localeCompare(String(_ctDecode(b[1])));
    });
    var per = 100;
    var tps = Math.max(1, Math.ceil(rows.length / per));
    if (page > tps) page = tps;
    return {
      items: rows.slice((page - 1) * per, page * per).map(_ctSeriesItem),
      pagination: { currentPage: page, totalPages: tps }
    };
  }

  rows = cat.c || [];
  var totalPages = Math.max(1, Math.ceil(rows.length / CT_PER_PAGE));
  if (page > totalPages) page = totalPages;
  return {
    items: rows.slice((page - 1) * CT_PER_PAGE, page * CT_PER_PAGE).map(_ctCartoonItem),
    pagination: { currentPage: page, totalPages: totalPages }
  };
}

function parseListResponse(html, url) {
  var meta = _ctMeta(url);
  CT_LOG("parseListResponse kind=" + (meta.kind || "-") + " page=" + meta.page + " kw=" + meta.kw);

  /* Body có thể là catalog (lần đầu, app fetch) hoặc file ping 4KB.
     Chỉ nạp từ body; nếu vẫn chưa có catalog thì mới gọi mạng bù. */
  if (!_ctCat && html && String(html).length > 5000) _ctCatalogFromBody(html);
  if (!_ctCat) _ctCatalog();

  var out = _ctCat ? _ctSlice(meta.kind === "series" ? "series" : "cartoon", meta.page, meta.kw) : null;
  if (!out) {
    CT_LOG("parseListResponse: không có catalog");
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
  CT_LOG("parseListResponse →", out.items.length, "items |", out.pagination.currentPage + "/" + out.pagination.totalPages);
  return JSON.stringify(out);
}

function parseSearchResponse(html, url) {
  return parseListResponse(html, url);
}

// =============================================================================
// DETAIL — trả JSON trực tiếp (native + web đều hỗ trợ getUrlDetail JSON)
// =============================================================================
function _ctDetailFor(slug, kind) {
  var cat = _ctCat || _ctCatalog();
  if (!cat) return null;

  var row = null, realKind = kind;
  if (kind === "series") {
    for (var i = 0; i < (cat.s || []).length; i++) if (cat.s[i][0] === slug) { row = cat.s[i]; break; }
  } else {
    for (var j = 0; j < (cat.c || []).length; j++) if (cat.c[j][0] === slug) { row = cat.c[j]; break; }
  }
  if (!row) {
    /* kind sai / slug trần → dò cả 2, ưu tiên cartoon (đa số) */
    for (var a = 0; a < (cat.c || []).length; a++) if (cat.c[a][0] === slug) { row = cat.c[a]; realKind = "cartoon"; break; }
    if (!row) for (var b = 0; b < (cat.s || []).length; b++) if (cat.s[b][0] === slug) { row = cat.s[b]; realKind = "series"; break; }
  }
  if (!row) return null;

  if (realKind === "cartoon") {
    var video = _ctVid(row[4]);
    var title = _ctDecode(row[1]);
    return {
      id: 'cartoon/' + slug,
      title: title,
      originName: title,
      posterUrl: _ctImg(row[2]),
      backdropUrl: _ctImg(row[2]),
      description: "",
      quality: "MP4",
      year: row[3] || "",
      rating: "",
      status: video ? "1 episode" : "no stream",
      episode_current: video ? "Full" : "",
      servers: video ? [{ name: "TopCartoons", episodes: [{ id: video, name: "Full", slug: "full" }] }] : [],
      duration: "", casts: "", director: "", country: "US", lang: "English", category: "", extra: ""
    };
  }

  var eps = _ctEpisodes(slug);
  var episodes = [];
  for (var k = 0; k < eps.length; k++) {
    var v = _ctVid(eps[k][1]);
    if (!v) continue;
    /* eps row = [name, videoFile, thumbFile]
       Native đọc thumb/thumbUrl/image; WebView (movie-module) chỉ đọc
       ep.backdrop → gán cả 4 để playlist dạng thẻ ảnh hiện ở mọi nền tảng. */
    var thumb = eps[k][2] ? _ctImg(eps[k][2]) : "";
    var epObj = {
      id: v,
      name: _ctDecode(eps[k][0]) || ("Tập " + (k + 1)),
      slug: "ep-" + (k + 1)
    };
    if (thumb) {
      epObj.thumb = thumb;
      epObj.thumbUrl = thumb;
      epObj.image = thumb;
      epObj.backdrop = thumb;
    }
    episodes.push(epObj);
  }
  var st = _ctDecode(row[1]);
  return {
    id: 'series/' + slug,
    title: st,
    originName: st,
    posterUrl: _ctImg(row[2]),
    backdropUrl: _ctImg(row[2]),
    description: "",
    quality: "HD",
    year: "",
    rating: "",
    status: episodes.length + " episodes",
    episode_current: episodes.length + " episodes",
    servers: episodes.length ? [{ name: st || "Server", episodes: episodes }] : [],
    duration: "", casts: "", director: "", country: "US", lang: "English", category: "", extra: ""
  };
}

function getUrlDetail(slug) {
  var key = _ctParseKey(slug);
  var kind = key ? key.kind : "cartoon";
  var s = key ? key.slug : String(slug || "");
  CT_LOG("getUrlDetail", kind, s);

  var d = _ctDetailFor(s, kind);
  if (d) return JSON.stringify(d);
  return JSON.stringify({ id: s, title: "Không tìm thấy", servers: [] });
}

function parseMovieDetail(html, url) {
  var s = String(html || "").trim();
  if (s.indexOf('{"id"') === 0 && s.indexOf('"servers"') > -1) return s;

  var tail = _ctPipeData(url);
  var slug = tail || String(url || "").split('|')[0];
  var key = _ctParseKey(slug);
  if (key) slug = key.slug;
  var d = _ctDetailFor(slug, key ? key.kind : "cartoon");
  if (d) return JSON.stringify(d);
  return JSON.stringify({ id: slug, title: "error", servers: [] });
}

// =============================================================================
// STREAM
// =============================================================================
function parseDetailResponse(html, url, datasend) {
  var clean = String(url || "").split('|')[0].split('#')[0];
  if (/\.(mp4|m3u8)([?#]|$)/i.test(clean)) {
    return JSON.stringify({
      url: clean,
      mimeType: /\.m3u8([?#]|$)/i.test(clean) ? "application/x-mpegURL" : "video/mp4",
      isEmbed: false,
      headers: { "User-Agent": CT_UA },
      subtitles: []
    });
  }
  var key = _ctParseKey(String(datasend || "") || clean);
  if (key) {
    var d = _ctDetailFor(key.slug, key.kind);
    if (d && d.servers[0] && d.servers[0].episodes[0]) {
      return JSON.stringify({
        url: d.servers[0].episodes[0].id,
        mimeType: "video/mp4",
        isEmbed: false,
        headers: { "User-Agent": CT_UA },
        subtitles: []
      });
    }
  }
  return JSON.stringify({ url: "", mimeType: "", isEmbed: false, headers: { "User-Agent": CT_UA }, subtitles: [] });
}

function parseEmbedResponse(html, url) {
  return parseDetailResponse(html, url);
}

// =============================================================================
// CATEGORIES (compat)
// =============================================================================
function getUrlCategories() { return CT_PING; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function buildMenu(menuStr, type) {
  var arr = [];
  try { arr = JSON.parse(menuStr); } catch (e) { return []; }
  var out = [];
  if (!arr || !Array.isArray(arr)) return out;
  var t = type !== undefined ? String(type).trim() : undefined;
  for (var i = 0; i < arr.length; i++) {
    var it = arr[i];
    if (!it || !it.link || !it.name) continue;
    var link = String(it.link).trim(), name = String(it.name).trim();
    if (t === "false") out.push({ slug: link, title: name, type: "Horizontal" });
    else if (t === "true") out.push({ slug: link, title: name, type: "Grid" });
    else out.push({ slug: link, name: name });
  }
  return out;
}

function parseCategoriesResponse() {
  try { return JSON.stringify(buildMenu(getLISTmenu())); } catch (e) { return JSON.stringify([]); }
}
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }
