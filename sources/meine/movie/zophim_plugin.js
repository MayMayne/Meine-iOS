if (typeof getparam !== "function") { var getparam = function(u, k) { try { var q = String(u || "").split("?")[1] || ""; q = q.split("#")[0]; var ps = q.split("&"); for (var i = 0; i < ps.length; i++) { var eq = ps[i].indexOf("="); var kk = eq >= 0 ? decodeURIComponent(ps[i].slice(0, eq)) : decodeURIComponent(ps[i]); if (kk === k) return eq >= 0 ? decodeURIComponent(ps[i].slice(eq + 1).replace(/\+/g, " ")) : ""; } } catch (e) {} return ""; }; }
if (typeof getParam !== "function") { var getParam = getparam; }
// =============================================================================
// PLUGIN ZOPHIM - VAAPP
// Nguồn: https://api-zophim.blogspot.com  (Blogger) + API JSON https://anisrc.top
//  - Danh sách/trang chủ: Blogger feeds (label / q) + API update/search (NDJSON)
//  - Chi tiết: API /api/v1/list/<slug>  -> mỗi tập có 2 URL (vs = Vietsub, tm = Thuyết Minh)
//  - Phát: ssplay.net player -> giải mã (Dean Edwards packer) lấy m3u8, hoặc HY -> abysscdn
//  - 2 server: Vietsub + Thuyết Minh, tự dò sub-server (SU/SG/ST/CF/HY...) + fallback khi lỗi
// =============================================================================

var SITE   = "https://api-zophim.blogspot.com";
var API    = "https://anisrc.top/api/v1";
var SSPLAY = "https://ssplay.net";
var PAGE   = 24;

// key ASCII (dùng trong slug) -> tên thể loại thật (dùng khi search)
var GENRE_MAP = {
  "vien-tuong": "Viễn Tưởng", "hanh-dong": "Hành Động", "co-trang": "Cổ Trang",
  "tinh-yeu": "Tình Yêu", "kinh-di": "Kinh Dị", "hoat-hinh": "Hoạt Hình",
  "phieu-luu": "Phiêu Lưu", "hai-huoc": "Hài Hước", "tam-ly": "Tâm Lý",
  "vo-thuat": "Võ Thuật", "tai-lieu": "Tài Liệu", "gia-dinh": "Gia Đình",
  "hinh-su": "Hình Sự", "bi-an": "Bí Ẩn", "than-thoai": "Thần Thoại",
  "co-dien": "Cổ Điển", "chien-tranh": "Chiến Tranh", "am-nhac": "Âm Nhạc",
  "the-thao": "Thể Thao", "hoc-duong": "Học Đường", "thanh-xuan": "Thanh Xuân"
};

var UA = "Mozilla/5.0 (Linux; Android 13; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var WINUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

// ---------- Log ----------
function logIt(m) { try { log("[zophim] " + m); } catch (e) {} }

// ---------- HTTP ----------
function httpGet(url, extra) {
  var h = { "User-Agent": UA, "Accept": "*/*" };
  if (extra) { for (var k in extra) { h[k] = extra[k]; } }
  try {
    var r = httpRequest(url, { method: "GET", headers: h });
    return (r && r.body) ? String(r.body) : "";
  } catch (e) { logIt("httpGet err " + url + " : " + e); return ""; }
}

// =============================================================================
// MANIFEST
// =============================================================================
function getManifest() {
  return JSON.stringify({
    "id": "zophim",
    "name": "Zophim",
    "version": "1.3",
    "author": "alokillgtv",
    "info": "Zophim — tổng hợp phim (Vietsub / Thuyết Minh), tự dò server khi phát.",
    "baseUrl": SITE,
    "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/zophim.png",
    "isEnabled": true,
    "isAdult": false,
    "type": "MOVIE",
    "layoutType": "VERTICAL",
    "debug": true,
    "playerType": "exoplayer"
  });
}

// =============================================================================
// HOME / MENU
// =============================================================================
function getHomeSections() {
  return JSON.stringify([
    { slug: "cat_Series",        title: "Phim Bộ",           type: "Horizontal" },
    { slug: "cat_Movie",         title: "Phim Lẻ",           type: "Horizontal" },
    { slug: "phim-moi",          title: "Phim Mới Cập Nhật", type: "Grid" },
  ]);
}

function getPrimaryCategories() {
  var out = [];
  for (var key in GENRE_MAP) {
    out.push({ name: GENRE_MAP[key], slug: "genre_" + key });
  }
  return JSON.stringify(out);
}

function getFilterConfig() {
  try { return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) }); }
  catch (e) { return JSON.stringify({ category: [] }); }
}

// =============================================================================
// URL BUILDERS
// =============================================================================
function feedUrl(label, page) {
  var start = (page - 1) * PAGE + 1;
  var path = label === null ? "/feeds/posts/default" : "/feeds/posts/default/-/" + encodeURIComponent(label);
  return SITE + path + "?alt=json&max-results=" + PAGE + "&start-index=" + start;
}

function getUrlList(slug, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
  slug = String(slug || "");

  if (slug === "phim-moi" || slug === "home" || slug === "") {
    return feedUrl(null, page);
  }
  if (slug.indexOf("cat_") === 0) {
    return feedUrl(slug.substring(4), page);
  }
  if (slug.indexOf("genre_") === 0) {
    var key = slug.substring(6);
    var term = GENRE_MAP[key] || key;
    console.log("Thể Loại URL\n" + API + "/search/" + encodeURIComponent(term) + "/" + page)
    return "https://example.com?theloai=" + encodeURIComponent(term) + "&page=" + page
    //return API + "/search/" + encodeURIComponent(term) + "/" + page;
  }
  // mặc định coi như từ khoá
  return API + "/search/" + encodeURIComponent(slug) + "/" + page;
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
  return API + "/search/" + encodeURIComponent(String(keyword || "")) + "/" + page;
}

function getUrlDetail(slug, datasend) {
  // slug có thể là URL tập phim (ssplay) hoặc slug phim
  if (slug && String(slug).indexOf("http") === 0) { return String(slug); }
  // chi tiết: đọc trực tiếp Blogger feed theo tiêu đề (ổn định, không qua proxy)
  return SITE + "/feeds/posts/default?alt=json&max-results=10&q=" + encodeURIComponent(String(slug || ""));
}

function getUrlCategories() {
  // URL nhẹ (app chỉ cần fetch cho có, parseCategoriesResponse mới là nơi trả thể loại)
  return feedUrl(null, 1);
}

// =============================================================================
// LIST / SEARCH PARSER
// =============================================================================
function extractPoster(content) {
  var m = String(content || "").match(/<img[^>]+src=["']([^"']+)["']/i);
  return m ? m[1].replace(/&amp;/g, "&") : "";
}
function extractName(content, fallback) {
  var m = String(content || "").match(/<font[^>]*color=["']?limegreen["']?[^>]*>([^<]+)</i);
  return m ? m[1].trim() : fallback;
}

function pageFromUrl(apiUrl) {
  var m = String(apiUrl || "").match(/start-index=(\d+)/);
  if (m) { return Math.floor((parseInt(m[1], 10) - 1) / PAGE) + 1; }
  m = String(apiUrl || "").match(/\/(\d+)\s*$/);
  if (m) { return parseInt(m[1], 10) || 1; }
  return 1;
}

function parseListResponse(html, apiUrl) {
  console.log("ListUrl\n" + apiUrl);
  if(apiUrl.indexOf("theloai") > -1){
    var theloai = getparam(apiUrl,"theloai");
    var page = getparam(apiUrl,"page");
    var link = API + "/search/" + encodeURIComponent(theloai) + "/" + page;
    var res = httpRequest(link, {
    method: "GET"
    });
    console.log("HTML của trang thể loại\n" + res.body.slice(0,500));
    html = res.body
  }
  var items = [];
  var curPage = pageFromUrl(apiUrl);
  var totalPages = curPage + 1;
  var text = String(html || "");

  try {
    if (text.indexOf("openSearch$totalResults") !== -1) {
      // ---- Blogger feed JSON ----
      var j = JSON.parse(text);
      var entries = (j.feed && j.feed.entry) ? j.feed.entry : [];
      for (var i = 0; i < entries.length; i++) {
        var e = entries[i];
        var slug = e.title ? e.title.$t : "";
        var c = e.content ? e.content.$t : (e.summary ? e.summary.$t : "");
        var name = extractName(c, slug);
        var poster = extractPoster(c);
        items.push({
          id: slug,
          title: name,
          posterUrl: poster,
          backdropUrl: poster,
          quality: "HD",
          datasend: JSON.stringify({ slug: slug, title: name, posterUrl: poster })
        });
      }
      var tr = j.feed && j.feed.openSearch$totalResults ? parseInt(j.feed.openSearch$totalResults.$t, 10) : 0;
      totalPages = tr > 0 ? Math.ceil(tr / PAGE) : curPage;
    } else {
      // ---- anisrc NDJSON ----
      var lines = text.split("\n");
      for (var li = 0; li < lines.length; li++) {
        var ln = lines[li].trim();
        if (!ln) { continue; }
        var o;
        try { o = JSON.parse(ln); } catch (e2) { continue; }
        if (!o || !o.slug) { continue; }
        items.push({
          id: o.slug,
          title: o.ten_phim || o.slug,
          posterUrl: o.poster || "",
          backdropUrl: o.poster || "",
          description: o.noi_dung || "",
          year: o.nam_chieu || "",
          quality: "HD",
          episode_current: o.trang_thai || "",
          datasend: JSON.stringify({
            slug: o.slug, title: o.ten_phim || o.slug,
            posterUrl: o.poster || "", description: o.noi_dung || "",
            year: o.nam_chieu || "", category: o.the_loai || "",
            status: o.trang_thai || ""
          })
        });
      }
      totalPages = items.length > 0 ? (curPage + 1) : curPage;
    }
  } catch (e) {
    logIt("parseListResponse err: " + e);
  }

  return JSON.stringify({
    items: items,
    pagination: { currentPage: curPage, totalPages: totalPages, totalItems: items.length, itemsPerPage: PAGE }
  });
}

function parseSearchResponse(html, apiUrl) { return parseListResponse(html, apiUrl); }

// =============================================================================
// DETAIL
// =============================================================================
// Lấy danh sách tập {tap,vs,tm} từ nội dung 1 entry Blogger (bảng server list)
function episodesFromContent(content) {
  var c = String(content || "");
  var m = c.match(/<td[^>]*class="[^"]*ALL[^"]*"[^>]*>([\s\S]*?)<\/td>/i);
  var seg = m ? m[1] : c;
  var rawLines = seg.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "").split("\n");
  var eps = [];
  for (var k = 0; k < rawLines.length; k++) {
    var t = rawLines[k].trim();
    if (!t) { continue; }
    var parts = t.split("|");
    if (parts.length < 2) { continue; }
    var tap = parts[0].trim();
    if (!/^[A-Za-z0-9]+$/.test(tap)) { continue; }
    eps.push({ tap: tap, vs: (parts[1] || "").trim(), tm: (parts[2] || "").trim() });
  }
  return eps.length ? eps : null;
}

// Ưu tiên entry có tiêu đề === slug; nếu không có thì entry đầu tiên parse được
function parseFeedEpisodes(html, slug) {
  var j;
  try { j = JSON.parse(html); } catch (e) { return null; }
  if (!j || !j.feed || !j.feed.entry) { return null; }
  var entries = j.feed.entry, first = null;
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i];
    var c = e.content ? e.content.$t : (e.summary ? e.summary.$t : "");
    var eps = episodesFromContent(c);
    if (!eps) { continue; }
    if (slug && e.title && e.title.$t === slug) { return eps; }
    if (!first) { first = eps; }
  }
  return first;
}

// NDJSON anisrc: mỗi dòng là {tap,vs,tm} (URL sẵn)
function parseNdjsonEpisodes(html) {
  var eps = [];
  var lines = String(html || "").split("\n");
  for (var j = 0; j < lines.length; j++) {
    var ln = lines[j].trim();
    if (!ln) { continue; }
    var o;
    try { o = JSON.parse(ln); } catch (e) { continue; }
    if (!o || o.tap === undefined) { continue; }
    if ((o.vs && o.vs.indexOf("http") === 0) || (o.tm && o.tm.indexOf("http") === 0)) {
      eps.push({ tap: o.tap, vs: o.vs || "", tm: o.tm || "" });
    }
  }
  return eps.length ? eps : null;
}

function slugFromUrl(apiUrl) {
  var s = String(apiUrl || "");
  var m = s.match(/[?&]q=([^&]+)/);
  if (m) { try { return decodeURIComponent(m[1]); } catch (e) { return m[1]; } }
  m = s.match(/\/list\/([^\/\?]+)/);
  if (m) { return m[1]; }
  return "";
}

// Chuẩn hoá id tập về URL ssplay (feed trả id trần, anisrc trả URL sẵn)
function playUrl(v) {
  if (!v || v === "-") { return ""; }
  return v.indexOf("http") === 0 ? v : (SSPLAY + "/v/" + v + ".html");
}

function parseMovieDetail(html, apiUrl, datasend) {
  console.log("MovieUrl\n" + apiUrl)
  var meta = {};
  try { if (datasend) { meta = JSON.parse(datasend); } } catch (e) {}

  var text = String(html || "");
  var slug = meta.slug || slugFromUrl(apiUrl) || "";

  var rawEps = parseFeedEpisodes(text, slug);
  if (!rawEps) { rawEps = parseNdjsonEpisodes(text); }
  if (!rawEps && slug) {
    // dự phòng: gọi thẳng API list
    var lb = httpGet(API + "/list/" + encodeURIComponent(slug));
    rawEps = parseNdjsonEpisodes(lb);
  }
  if (!rawEps) { rawEps = []; }

  var vs = [], tm = [];
  for (var i = 0; i < rawEps.length; i++) {
    var p = rawEps[i];
    var epName = /^\d+$/.test(String(p.tap)) ? ("Tập " + p.tap) : String(p.tap);
    var v = playUrl(p.vs), t = playUrl(p.tm);
    if (v) { vs.push({ id: v, name: epName, slug: "vs-" + p.tap }); }
    if (t) { tm.push({ id: t, name: epName, slug: "tm-" + p.tap }); }
  }

  var servers = [];
  if (vs.length > 0) { servers.push({ name: "Vietsub", episodes: vs }); }
  if (tm.length > 0) { servers.push({ name: "Thuyết Minh", episodes: tm }); }

  var title = meta.title || slug;
  var id = meta.slug || slug;
  const data = JSON.parse(html);           // ✅ parse JSON → tự decode \u003C, \u003E, \/
  const htmlentry = data.feed.entry[0].content.$t;
  
  // Regex tách "Nội Dung"
  const regex = /Nội Dung:\s*<\/b><\/font>\s*([\s\S]*?)<\/td>/i;
  const match = htmlentry.match(regex);
  const noiDung = match ? match[1].trim() : null;


  
  return JSON.stringify({
    id: id,
    title: title,
    posterUrl: meta.posterUrl || "",
    backdropUrl: meta.posterUrl || "",
    description: noiDung || "",
    year: meta.year || "",
    quality: "HD",
    status: meta.status || "",
    category: meta.category || "",
    servers: servers
  });
}

// =============================================================================
// PLAYER  —  Dean Edwards unpacker (chạy thuần JS, không dùng eval)
// =============================================================================
function deanUnpack(p, a, c, k) {
  function enc(x) {
    return (x < a ? "" : enc(parseInt(x / a, 10))) +
           ((x = x % a) > 35 ? String.fromCharCode(x + 29) : x.toString(36));
  }
  while (c--) {
    if (k[c]) { p = p.replace(new RegExp("\\b" + enc(c) + "\\b", "g"), k[c]); }
  }
  return p;
}

function unescapePct(s) {
  return String(s).replace(/%([0-9A-Fa-f]{2})/g, function (m, h) {
    return String.fromCharCode(parseInt(h, 16));
  });
}

function unescapeJs(s) {
  return String(s).replace(/\\(.)/g, function (m, c) {
    if (c === "n") { return "\n"; }
    if (c === "r") { return "\r"; }
    if (c === "t") { return "\t"; }
    return c;
  });
}

function unpackAll(html) {
  var out = "";
  var re = /eval\(function\(p,a,c,k,e,d\)\{[\s\S]*?\}\('((?:[^'\\]|\\.)*)',(\d+),(\d+),'((?:[^'\\]|\\.)*)'\.split\('\|'\)/g;
  var m;
  while ((m = re.exec(html))) {
    try {
      var p = unescapeJs(m[1]);
      var r = deanUnpack(p, parseInt(m[2], 10), parseInt(m[3], 10), m[4].split("|"));
      var um = r.match(/unescape\('([\s\S]*?)'\)/);
      if (um) { r = unescapePct(um[1]); }
      out += r + "\n";
    } catch (e) { logIt("unpack block err: " + e); }
  }
  return out;
}

function extractSourceFile(all) {
  var sm = all.match(/sources\s*:\s*\[\s*\{([\s\S]*?)\}\s*\]/);
  var hay = sm ? sm[1] : all;
  var m = hay.match(/["']?file["']?\s*[:=]\s*["']([^"']+)["']/);
  return m ? m[1].replace(/&amp;/g, "&") : "";
}

function extractAbyssId(txt) {
  var m = String(txt || "").match(/abyssplayer\.com\/([A-Za-z0-9]+)/);
  return m ? m[1] : "";
}

function extractCodes(html) {
  var codes = [], seen = {};
  var block = String(html || "");
  var bm = block.match(/list-server-items[\s\S]*?<\/ul>/i);
  if (bm) { block = bm[0]; }
  var re = /[?&]s=([A-Za-z]{1,4})\b/g, m;
  while ((m = re.exec(block))) {
    var c = m[1].toUpperCase();
    if (!seen[c]) { seen[c] = 1; codes.push(c); }
  }
  return codes;
}

// =============================================================================
// VICDN RESOLVER (port từ vicdn_plugin.js) — nguồn zophim giờ trả tập dạng
// https://vicdn.cc/tv-<id>-<season>-<ep>. Resolve native -> m3u8 (AES-GCM) + phụ đề.
// =============================================================================
var ZP_VICDN = "https://vicdn.cc";
var ZP_AES_SBOX = [0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16];
var ZP_AES_RCON = [0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36];
var ZP_KEY_BYTES = [0x40,0x49,0x2e,0x85,0x91,0xb3,0xde,0x3b,0xab,0xbc,0xb6,0x7d,0xf2,0x0c,0x36,0xd0,0x10,0xd6,0xaf,0xbd,0x00,0x42,0x18,0x74,0x21,0x73,0xb1,0xf2,0xd0,0x1e,0xce,0xef];
var ZP_ROUND_KEYS = null;

function zpVicHeaders(referer) {
  return {
    "User-Agent": "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36",
    "Referer": referer || ZP_VICDN + "/",
    "Origin": ZP_VICDN
  };
}
function zpVicRaw(url, referer) {
  try {
    var r = httpRequest(url, { method: "GET", headers: zpVicHeaders(referer), timeout: 15000 });
    return (r && r.body) ? String(r.body) : "";
  } catch (e) { logIt("vicdn http err " + e); return ""; }
}
function zpVicB64ToBytes(input) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var map = {}, c;
  for (c = 0; c < chars.length; c++) map[chars.charAt(c)] = c;
  var str = String(input || "").replace(/-/g, "+").replace(/_/g, "/").replace(/[^A-Za-z0-9+/=]/g, "");
  var out = [], acc = 0, bits = 0, i, ch;
  for (i = 0; i < str.length; i++) {
    ch = str.charAt(i);
    if (ch === "=") break;
    acc = (acc << 6) | (map[ch] || 0);
    bits += 6;
    if (bits >= 8) { bits -= 8; out.push((acc >> bits) & 255); }
  }
  return out;
}
function zpVicBytesToText(bytes) {
  var out = "", i = 0, c, cp;
  while (i < bytes.length) {
    c = bytes[i++];
    if (c < 128) out += String.fromCharCode(c);
    else if (c < 224) out += String.fromCharCode(((c & 31) << 6) | (bytes[i++] & 63));
    else if (c < 240) out += String.fromCharCode(((c & 15) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63));
    else { cp = ((c & 7) << 18) | ((bytes[i++] & 63) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63) - 0x10000; out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023)); }
  }
  return out;
}
function zpVicNormalizeBody(raw) {
  var s = String(raw || "").replace(/^\uFEFF/, "").trim();
  if (!s) return "";
  if (s.indexOf("WEBVTT") !== -1 || s.indexOf("-->") !== -1 || s.indexOf("#EXTM3U") === 0 || s.indexOf("<") === 0) return s;
  var b64 = s;
  var dm = s.match(/^data:[^,]*;base64,([\s\S]+)$/i);
  if (dm) b64 = dm[1].trim();
  if (/^[A-Za-z0-9+/_=\r\n-]+$/.test(b64) && b64.length >= 8) {
    try { var dec = zpVicBytesToText(zpVicB64ToBytes(b64)).replace(/^\uFEFF/, "").trim(); if (dec) return dec; } catch (e) {}
  }
  return s;
}
function zpVicSubWord(w) { return ((ZP_AES_SBOX[(w >>> 24) & 255] << 24) | (ZP_AES_SBOX[(w >>> 16) & 255] << 16) | (ZP_AES_SBOX[(w >>> 8) & 255] << 8) | ZP_AES_SBOX[w & 255]) >>> 0; }
function zpVicExpandKey(key) {
  var w = [], i;
  for (i = 0; i < 8; i++) w[i] = ((key[4 * i] << 24) | (key[4 * i + 1] << 16) | (key[4 * i + 2] << 8) | key[4 * i + 3]) >>> 0;
  for (i = 8; i < 60; i++) {
    var t = w[i - 1];
    if (i % 8 === 0) t = (zpVicSubWord(((t << 8) | (t >>> 24)) >>> 0) ^ ((ZP_AES_RCON[i / 8 - 1] || 0) << 24)) >>> 0;
    else if (i % 8 === 4) t = zpVicSubWord(t);
    w[i] = (w[i - 8] ^ t) >>> 0;
  }
  return w;
}
function zpVicEncBlock(block, w) {
  var st = block.slice();
  function addRoundKey(round) { for (var c = 0; c < 4; c++) { var word = w[round * 4 + c]; for (var r = 0; r < 4; r++) st[4 * c + r] ^= (word >>> (24 - 8 * r)) & 255; } }
  function subBytes() { for (var i = 0; i < 16; i++) st[i] = ZP_AES_SBOX[st[i]]; }
  function shiftRows() { var cp = st.slice(); for (var r = 1; r < 4; r++) for (var c = 0; c < 4; c++) st[4 * c + r] = cp[4 * ((c + r) % 4) + r]; }
  function xt(a) { return ((a << 1) ^ ((a & 0x80) ? 0x1b : 0)) & 255; }
  function mix() { for (var c = 0; c < 4; c++) { var a0 = st[4*c], a1 = st[4*c+1], a2 = st[4*c+2], a3 = st[4*c+3]; var x0 = xt(a0), x1 = xt(a1), x2 = xt(a2), x3 = xt(a3); st[4*c] = x0 ^ (x1 ^ a1) ^ a2 ^ a3; st[4*c+1] = a0 ^ x1 ^ (x2 ^ a2) ^ a3; st[4*c+2] = a0 ^ a1 ^ x2 ^ (x3 ^ a3); st[4*c+3] = (x0 ^ a0) ^ a1 ^ a2 ^ x3; } }
  addRoundKey(0);
  for (var round = 1; round < 14; round++) { subBytes(); shiftRows(); mix(); addRoundKey(round); }
  subBytes(); shiftRows(); addRoundKey(14);
  return st;
}
function zpVicDecryptAesGcmJs(ivHex, payloadB64) {
  try {
    var iv = [];
    for (var h = 0; h < ivHex.length; h += 2) iv.push(parseInt(ivHex.substr(h, 2), 16) & 255);
    var all = zpVicB64ToBytes(payloadB64);
    if (iv.length !== 12 || all.length <= 16) return "";
    var cipher = all.slice(0, all.length - 16);
    if (!ZP_ROUND_KEYS) ZP_ROUND_KEYS = zpVicExpandKey(ZP_KEY_BYTES);
    var counter = iv.concat([0, 0, 0, 1]);
    var plain = [];
    for (var off = 0; off < cipher.length; off += 16) {
      var n = (((counter[12] << 24) | (counter[13] << 16) | (counter[14] << 8) | counter[15]) + 1) >>> 0;
      counter[12] = (n >>> 24) & 255; counter[13] = (n >>> 16) & 255; counter[14] = (n >>> 8) & 255; counter[15] = n & 255;
      var stream = zpVicEncBlock(counter, ZP_ROUND_KEYS);
      for (var i = 0; i < 16 && off + i < cipher.length; i++) plain.push(cipher[off + i] ^ stream[i]);
    }
    return zpVicBytesToText(plain).trim();
  } catch (e) { return ""; }
}
function zpVicB64(value) { try { return btoa(unescape(encodeURIComponent(value))); } catch (e) { return ""; } }
function zpVicHexB64(hex) { var raw = ""; for (var i = 0; i < hex.length; i += 2) raw += String.fromCharCode(parseInt(hex.substr(i, 2), 16)); return zpVicB64(raw); }
function zpVicDecryptPlaylist(raw) {
  var text = zpVicNormalizeBody(raw);
  if (text.indexOf("#ENC-AESGCM") < 0) return text;
  var iv = text.match(/#ENC-AESGCM;iv=([0-9a-f]+)/i);
  if (!iv) return "";
  var lines = text.split(/\r?\n/), payload = "", collecting = false;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].indexOf("#EXT-X-B65") === 0) { collecting = true; continue; }
    if (collecting && lines[i].trim()) payload += lines[i].trim();
  }
  if (!payload) return "";
  var decrypt = null;
  if (typeof AppCrypto !== "undefined" && typeof AppCrypto.decryptAesGcm === "function") decrypt = AppCrypto.decryptAesGcm;
  else if (typeof _vaCrypto !== "undefined" && typeof _vaCrypto.decryptAesGcm === "function") decrypt = _vaCrypto.decryptAesGcm;
  else if (typeof decryptAesGcm === "function") decrypt = decryptAesGcm;
  if (decrypt) {
    try { var res = String(decrypt(zpVicB64("vicdn_cc_key"), zpVicHexB64(iv[1]), payload) || "").trim(); if (res.indexOf("#EXTM3U") === 0 || res.indexOf("WEBVTT") !== -1) return res; } catch (e) {}
  }
  return zpVicDecryptAesGcmJs(iv[1], payload);
}
function zpVicUnpackPlayer(html) {
  var matches = String(html || "").match(/eval\(function\(p,a,c,k,e,d\)\{[\s\S]*?<\/script>/gi) || [];
  if (!matches.length) return "";
  var out = [];
  for (var i = 0; i < matches.length; i++) {
    var expr = matches[i].replace(/<\/script>\s*$/i, "");
    try { expr = expr.replace(/^eval\(/, "(").replace(/\);\s*$/, ")"); var up = new Function("return " + expr + ";")(); if (up) out.push(up); } catch (e) {}
  }
  return out.join("\n");
}
function zpVicFixUrl(u) {
  if (!u) return u;
  var s = String(u);
  s = s.replace(/\\\//g, "/");              // JSON escape \/ -> /
  s = s.replace(/\\u0026/gi, "&");
  s = s.replace(/\\u003d/gi, "=");
  s = s.replace(/\\u003f/gi, "?");
  return s.trim();
}
function zpVicTrackSub(source, suffix) {
  var escaped = String(suffix || "").replace(/\./g, "\\.");
  var re = new RegExp("https:\\\\?\\/\\\\?\\/vicdn\\.cc\\\\?\\/vtt\\\\?\\/[^'\"\\s]+" + escaped, "i");
  var m = String(source || "").match(re);
  return m ? zpVicFixUrl(m[0]) : "";
}
function zpVicAudioSource(source, key, tmKey) {
  var text = String(source || "");
  var svKey = tmKey || (key === "male" ? "tm2" : (key === "female" ? "tm1" : "raw"));
  var reSv = new RegExp("['\"]" + svKey + "['\"]\\s*:\\s*\\{\\s*['\"]file['\"]\\s*:\\s*['\"]([^'\"]*)['\"]", "i");
  var mSv = text.match(reSv);
  if (mSv && mSv[1]) return zpVicFixUrl(mSv[1]);
  var re = new RegExp("AUDIO_SOURCES\\s*\\.\\s*" + key + "\\s*=\\s*['\"]([^'\"]+)['\"]", "i");
  var m = text.match(re);
  if (m) return zpVicFixUrl(m[1]);
  re = new RegExp("AUDIO_SOURCES\\s*\\[\\s*['\"]" + key + "['\"]\\s*\\]\\s*=\\s*['\"]([^'\"]+)['\"]", "i");
  m = text.match(re);
  return m ? zpVicFixUrl(m[1]) : "";
}
function zpVicFindAudio(source, key) {
  var urls = String(source || "").match(/https:\\\\?\/\\\\?\/vicdn\.cc\\\\?\/hls\\\\?\/x\d+\\\\?\/[^'"\s]+/gi) || [];
  var wanted = key === "male" ? /^x3/i : (key === "female" ? /^x2/i : /^x1/i);
  for (var i = 0; i < urls.length; i++) {
    var code = urls[i].match(/\/hls\/(x\d+)\//i);
    if (code && wanted.test(code[1])) return zpVicFixUrl(urls[i]);
  }
  return key === "original" && urls.length ? zpVicFixUrl(urls[0]) : "";
}
function zpVicCheckVtt(subUrl, playerUrl) {
  if (!subUrl) return false;
  try {
    var r = httpRequest(subUrl, { method: "GET", headers: zpVicHeaders(playerUrl), timeout: 6000 });
    if (!r || !r.body) return false;
    var raw = String(r.body).trim();
    if (raw.indexOf("V0VCVlRU") === 0) return true;
    var body = zpVicNormalizeBody(raw);
    if (body.indexOf("#ENC-AESGCM") !== -1) body = zpVicDecryptPlaylist(body);
    return body.indexOf("WEBVTT") !== -1 || body.indexOf("-->") !== -1;
  } catch (e) { return false; }
}
// Resolve trang player vicdn (URL https://vicdn.cc/tv-... hoặc prefetchedHtml là chính trang đó)
function zpVicResolve(inputUrl, prefetchedHtml) {
  try {
    var s = String(inputUrl || "");
    var htmlStr = String(prefetchedHtml || "");
    var isVicdnHtml = htmlStr && /AUDIO_SOURCES|eval\(function\(p,a,c,k,e,d\)/.test(htmlStr);
    var m = s.match(/vicdn\.cc\/(?:api\/info\/)?(tv-\d+-\d+)(?:-(\d+))?/i);

    // Xác định baseKey/epNum: ưu tiên URL, fallback bóc từ html
    var baseKey = "", epNum = "1", playerUrl = "";
    if (m) {
      baseKey = m[1]; epNum = m[2] || "1";
      playerUrl = ZP_VICDN + "/" + baseKey + "-" + epNum;
    }
    if (!isVicdnHtml && !m) return null;

    var pageHtml = isVicdnHtml ? htmlStr : zpVicRaw(playerUrl, playerUrl);
    if (!pageHtml) return null;
    var unpacked = zpVicUnpackPlayer(pageHtml);

    // Nếu chưa có baseKey (html-only), thử bóc từ unpacked/HTML qua AUDIO url hoặc key
    if (!baseKey) {
      var kv = (unpacked + " " + pageHtml).match(/(tv-\d+-\d+)-(\d+)/i);
      if (kv) { baseKey = kv[1]; epNum = kv[2]; }
    }
    if (!playerUrl) playerUrl = baseKey ? (ZP_VICDN + "/" + baseKey + "-" + epNum) : (ZP_VICDN + "/");
    if (!baseKey) baseKey = "tv-unknown-1";

    var source = zpVicAudioSource(unpacked, "original", "raw") || zpVicFindAudio(unpacked, "original");
    if (!source) { logIt("vicdn: no audio source"); return null; }
    var playlist = zpVicRaw(source, playerUrl);
    if (!playlist) { logIt("vicdn: playlist http fail"); return null; }
    var clear = zpVicDecryptPlaylist(zpVicNormalizeBody(playlist));
    if (!clear || clear.indexOf("#EXTM3U") !== 0) { logIt("vicdn: decrypt fail"); return null; }
    var videoKey = baseKey + "-" + epNum;
    var trackVi = zpVicTrackSub(unpacked, "-vi.vtt") || (ZP_VICDN + "/vtt/" + videoKey + "-vi.vtt");
    var trackEn = zpVicTrackSub(unpacked, "-en.vtt") || (ZP_VICDN + "/vtt/" + videoKey + "-en.vtt");
    var subs = [];
    if (zpVicCheckVtt(trackVi, playerUrl)) subs.push({ url: trackVi, lang: "Vietsub", mimeType: "text/vtt" });
    if (zpVicCheckVtt(trackEn, playerUrl)) subs.push({ url: trackEn, lang: "English", mimeType: "text/vtt" });
    logIt("vicdn OK " + videoKey + " subs=" + subs.length);
    return { url: source, m3u8Content: clear, baseUrl: source, mimeType: "application/x-mpegURL", isEmbed: false, headers: zpVicHeaders(playerUrl), subtitles: subs };
  } catch (e) { logIt("vicdn resolve err " + e); return null; }
}

// Thử 1 trang player -> trả {kind:"m3u8"|"abyss", ...} hoặc null
function tryCandidate(html, referer, allowAbyss) {
  try {
    if (!html) { return null; }
    var ab = extractAbyssId(html);
    if (ab && allowAbyss) { return { kind: "abyss", id: ab }; }

    var all = unpackAll(html);
    var ab2 = extractAbyssId(all);
    if (ab2 && allowAbyss) { return { kind: "abyss", id: ab2 }; }

    var f = extractSourceFile(all);
    if (!f) { return null; }

    var full = f.indexOf("http") === 0 ? f : (SSPLAY + (f.charAt(0) === "/" ? "" : "/") + f);
    var body = httpGet(full, { "Referer": referer, "Origin": SSPLAY });
    if (body && body.indexOf("#EXTM3U") === 0 && body.length > 40) {
      return { kind: "m3u8", url: full, referer: referer };
    }
    return null;
  } catch (e) { logIt("tryCandidate err: " + e); return null; }
}

function resolvePlay(id, prefetchedHtml, prefetchedUrl) {
  if (!id) { return null; }
  var ssplayUrl = SSPLAY + "/v/" + id + ".html";

  // 1. Trang mặc định (app đã fetch sẵn)
  var r = tryCandidate(prefetchedHtml, prefetchedUrl || ssplayUrl, true);
  if (r) { return r; }

  // 2. Dò từng sub-server trong danh sách
  var codes = extractCodes(prefetchedHtml);
  if (!codes.length) { codes = ["SU", "SG", "ST", "CF"]; }
  logIt("sub-servers: " + codes.join(","));
  for (var i = 0; i < codes.length; i++) {
    var code = codes[i];
    var pageUrl = ssplayUrl + "?s=" + code;
    var html = httpGet(pageUrl, { "Referer": ssplayUrl });
    var rr = tryCandidate(html, pageUrl, code === "HY");
    if (rr) { return rr; }
  }

  // 3. Dự phòng cuối: thử HY nếu chưa có
  if (codes.indexOf("HY") < 0) {
    var hyUrl = ssplayUrl + "?s=HY";
    var hyHtml = httpGet(hyUrl, { "Referer": ssplayUrl });
    var ab = extractAbyssId(hyHtml) || extractAbyssId(unpackAll(hyHtml));
    if (ab) { return { kind: "abyss", id: ab }; }
  }
  return null;
}

function parseDetailResponse(html, apiUrl, datasend) {
  var url = String(apiUrl || "");
  var cleanUrl = url.replace(/\|.*$/, "");
  var htmlStr = String(html || "");
  var isVicdnHtml = /AUDIO_SOURCES|eval\(function\(p,a,c,k,e,d\)/.test(htmlStr);

  logIt("apiUrl=" + cleanUrl + " | htmlLen=" + htmlStr.length + " | vicdnHtml=" + isVicdnHtml);

  // ⭐ Nguồn zophim mới: URL có vicdn.cc, HOẶC html là trang player vicdn,
  // HOẶC apiUrl chứa path tv-<id>-<season>-<ep> (app join nhầm host blogspot).
  var tvPath = cleanUrl.match(/(tv-\d+-\d+-\d+)/i);
  if (/vicdn\.cc/i.test(cleanUrl) || isVicdnHtml || tvPath) {
    var vicdnUrl = /vicdn\.cc/i.test(cleanUrl)
      ? cleanUrl
      : (tvPath ? (ZP_VICDN + "/" + tvPath[1]) : cleanUrl);
    logIt("=> vicdn branch url=" + vicdnUrl);
    var vr = zpVicResolve(vicdnUrl, html);
    if (vr) { return JSON.stringify(vr); }
    logIt("vicdn resolve FAILED, fallback ssplay");
  }

  var id = "";
  var m = cleanUrl.match(/ssplay\.net\/v\/(\d+)/);
  if (m) { id = m[1]; }
  if (!id) { var m2 = cleanUrl.match(/\/(\d+)\.html/); if (m2) { id = m2[1]; } }

  logIt("play id=" + id);

  var res = resolvePlay(id, html, cleanUrl);

  if (res && res.kind === "abyss") {
    logIt("=> abyssplayer " + res.id);
    return JSON.stringify({
      url: "https://player.abyssplayer.com/" + res.id,
      mimeType: "text/html",
      isEmbed: true,
      headers: { "User-Agent": WINUA, "Referer": "https://player.abyssplayer.com/", "Origin": "https://player.abyssplayer.com", "Sniffer": "true" },
      subtitles: []
    });
  }
  if (res && res.kind === "m3u8") {
    logIt("=> m3u8 " + res.url);
    return JSON.stringify({
      url: res.url,
      mimeType: "application/x-mpegURL",
      isEmbed: false,
      headers: { "User-Agent": UA, "Referer": res.referer, "Origin": SSPLAY },
      subtitles: []
    });
  }

  logIt("KHÔNG resolve được link id=" + id);
  return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
}

// =============================================================================
// CÁC HÀM TÙY CHỌN (để app không báo thiếu)
// =============================================================================
function parseCategoriesResponse(apiResponseJson) { return getPrimaryCategories(); }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }
