// =============================================================================
// VAAPP Plugin - Tô Phim (tophim.vip)
// Type: MOVIE / playerType: exoplayer
// Data: Next.js RSC payload (self.__next_f) - no public API
// Nguồn phát: oncdn.vip (TP), kvp726 (KKPhim), VSMOV, ViCDN, NguonC (streamc)
// =============================================================================

var TP_BASE = "https://tophim.xyz";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
var PAGE_SIZE = 16;
var REF = TP_BASE + "/";

var GENRES = [
  { slug: "hanh-dong", name: "Hành Động" },
  { slug: "tinh-cam", name: "Tình Cảm" },
  { slug: "co-trang", name: "Cổ Trang" },
  { slug: "hai-huoc", name: "Hài Hước" },
  { slug: "kinh-di", name: "Kinh Dị" },
  { slug: "lang-man", name: "Lãng Mạn" },
  { slug: "phieu-luu", name: "Phiêu Lưu" },
  { slug: "tam-ly", name: "Tâm Lý" },
  { slug: "vo-thuat", name: "Võ Thuật" },
  { slug: "hoat-hinh", name: "Hoạt Hình" },
  { slug: "bi-an", name: "Bí Ẩn" },
  { slug: "chien-tranh", name: "Chiến Tranh" },
  { slug: "chinh-kich", name: "Chính Kịch" },
  { slug: "gia-dinh", name: "Gia Đình" },
  { slug: "hinh-su", name: "Hình Sự" },
  { slug: "hoc-duong", name: "Học Đường" },
  { slug: "khoa-hoc", name: "Khoa Học" },
  { slug: "tai-lieu", name: "Tài Liệu" },
  { slug: "the-thao", name: "Thể Thao" },
  { slug: "vien-tuong", name: "Viễn Tưởng" },
  { slug: "am-nhac", name: "Âm Nhạc" }
];

var COUNTRIES = [
  { slug: "viet-nam", name: "Việt Nam" },
  { slug: "han-quoc", name: "Hàn Quốc" },
  { slug: "trung-quoc", name: "Trung Quốc" },
  { slug: "nhat-ban", name: "Nhật Bản" },
  { slug: "thai-lan", name: "Thái Lan" },
  { slug: "au-my", name: "Âu Mỹ" },
  { slug: "dai-loan", name: "Đài Loan" },
  { slug: "hong-kong", name: "Hồng Kông" },
  { slug: "an-do", name: "Ấn Độ" }
];

function log(msg) {
  try { console.log("[tophim] " + msg); } catch (e) {}
}

function getManifest() {
  return JSON.stringify({
    id: "tophim",
    name: "Tô Phim",
    version: "1.2.1",
    author: "alokillgtv",
    description: "Tô Phim - Phim bộ, phim lẻ, hoạt hình Vietsub/Thuyết minh chất lượng cao",
    BASEURL: TP_BASE,
    referrer: REF,
    iconUrl: "https://tophim.vip/img/icon2/tophim.png",
    info: "Nguồn tổng hợp nhiều server: Tô Phim, KKPhim, VSMOV, ViCDN, NguonC.",
    isEnabled: true,
    isAdult: false,
    adblock: true,
    type: "MOVIE",
    playerType: "embedtoexoplay",
    subtitleCat: false
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "phim-bo", title: "Phim Bộ Mới", type: "Grid" },
    { slug: "phim-le", title: "Phim Lẻ", type: "Horizontal" },
    { slug: "hoat-hinh", title: "Hoạt Hình", type: "Horizontal" },
    { slug: "tv-shows", title: "TV Shows", type: "Horizontal" },
    { slug: "the-loai/co-trang", title: "Cổ Trang", type: "Horizontal" },
    { slug: "quoc-gia/han-quoc", title: "Phim Hàn Quốc", type: "Horizontal" }
  ]);
}

function getPrimaryCategories() {
  var out = [
    { slug: "phim-bo", name: "Phim Bộ" },
    { slug: "phim-le", name: "Phim Lẻ" },
    { slug: "hoat-hinh", name: "Hoạt Hình" },
    { slug: "tv-shows", name: "TV Shows" }
  ];
  for (var i = 0; i < GENRES.length; i++) out.push({ slug: "the-loai/" + GENRES[i].slug, name: GENRES[i].name });
  return JSON.stringify(out);
}

function getFilterConfig() {
  var cats = [], ctry = [];
  for (var i = 0; i < GENRES.length; i++) cats.push({ slug: "the-loai/" + GENRES[i].slug, name: GENRES[i].name });
  for (var j = 0; j < COUNTRIES.length; j++) ctry.push({ slug: "quoc-gia/" + COUNTRIES[j].slug, name: COUNTRIES[j].name });
  return JSON.stringify({
    filter: [
      { key: "category", name: "Thể Loại", options: cats },
      { key: "country", name: "Quốc Gia", options: ctry }
    ]
  });
}

function parseFilters(filtersJson) {
  var f = {};
  if (!filtersJson) return f;
  var t = String(filtersJson).trim();
  var i = t.indexOf("|data:");
  if (i >= 0) t = t.substring(i + 6);
  if (t.charAt(0) !== "{") {
    var m = /page=(\d+)/.exec(t);
    if (m) f.page = parseInt(m[1], 10);
    return f;
  }
  try { return JSON.parse(t); } catch (e) {}
  try {
    t = t.replace(/([{,])\s*([A-Za-z0-9_]+)\s*:/g, '$1"$2":').replace(/,\s*([}\]])/g, "$1");
    return JSON.parse(t);
  } catch (e2) { return f; }
}

function pageOf(f) {
  var p = parseInt((f && (f.page || f.pageIndex || f.p)) || 0, 10);
  if (p > 0) return p;
  var m = /[?&]page=(\d+)/.exec(String((f && (f.url || f.apiUrl)) || ""));
  return m ? parseInt(m[1], 10) : 1;
}

function absImg(p) {
  if (!p) return "";
  p = String(p);
  if (/^https?:\/\//i.test(p)) return p;
  return TP_BASE + (p.charAt(0) === "/" ? p : "/" + p);
}

function absUrl(p) {
  if (!p) return "";
  p = String(p);
  if (/^https?:\/\//i.test(p)) return p;
  return TP_BASE + (p.charAt(0) === "/" ? p : "/" + p);
}

// ---------------------------------------------------------------------------
// RSC parser helpers
// ---------------------------------------------------------------------------

function tpRsc(html) {
  var s = String(html || "");
  var re = /self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)/g;
  var buf = [], m;
  while ((m = re.exec(s))) {
    try { buf.push(JSON.parse(m[1])); } catch (e) {}
  }
  return buf.join("");
}

function tpJsonAt(s, start) {
  var open = s.charAt(start);
  var a = open === "[" ? 91 : 123, b = open === "[" ? 93 : 125;
  var depth = 0, inStr = false, esc = false;
  for (var i = start; i < s.length; i++) {
    var c = s.charCodeAt(i);
    if (inStr) {
      if (esc) esc = false;
      else if (c === 92) esc = true;
      else if (c === 34) inStr = false;
      continue;
    }
    if (c === 34) { inStr = true; continue; }
    if (c === a) depth++;
    else if (c === b) {
      depth--;
      if (depth === 0) {
        try { return JSON.parse(s.substring(start, i + 1)); } catch (e) { return null; }
      }
    }
  }
  return null;
}

function tpValueAfter(s, key) {
  var i = s.indexOf('"' + key + '":');
  if (i < 0) return null;
  var j = i + key.length + 3;
  while (j < s.length && /\s/.test(s.charAt(j))) j++;
  var ch = s.charAt(j);
  if (ch !== "[" && ch !== "{") return null;
  return tpJsonAt(s, j);
}

function tpPagination(s, fallbackPage) {
  var m = /"currentPage"\s*:\s*(\d+)\s*,\s*"totalPages"\s*:\s*(\d+)/.exec(s);
  if (m) return { page: parseInt(m[1], 10), total: parseInt(m[2], 10) };
  m = /"totalPages"\s*:\s*(\d+)/.exec(s);
  var p = parseInt(fallbackPage, 10) || 1;
  return { page: p, total: m ? Math.max(parseInt(m[1], 10), p) : p };
}

function movieItem(m) {
  if (!m || !m.slug) return null;
  var desc = m.original_title || "";
  if (m.year) desc += (desc ? " • " : "") + m.year;
  if (m.quality) desc += (desc ? " • " : "") + m.quality;
  return {
    id: TP_BASE + "/phim/" + m.slug,
    title: m.title || "",
    posterUrl: absImg(m.poster_url || m.thumb_url),
    backdropUrl: absImg(m.thumb_url || m.poster_url),
    description: desc,
    year: m.year ? String(m.year) : "",
    quality: m.quality || "HD",
    episode_current: m.episode_current || (m.has_episodes ? "Đang chiếu" : "Full"),
    lang: m.language || "Vietsub"
  };
}

function packList(items, page, totalPages) {
  page = parseInt(page, 10) > 0 ? parseInt(page, 10) : 1;
  totalPages = parseInt(totalPages, 10) > 0 ? parseInt(totalPages, 10) : page;
  return JSON.stringify({
    items: items || [],
    pagination: { currentPage: page, totalPages: totalPages, totalItems: (items || []).length, itemsPerPage: PAGE_SIZE }
  });
}

// ---------------------------------------------------------------------------
// URLs
// ---------------------------------------------------------------------------

function getUrlList(slug, filtersJson, filtersArg) {
  var f = parseFilters(filtersJson);
  if (filtersArg) {
    var f2 = parseFilters(filtersArg);
    for (var k in f2) if (f2.hasOwnProperty(k)) f[k] = f2[k];
  }
  var s = String(slug || "").trim();
  var page = pageOf(f);
  if (s.indexOf("http") !== 0 && s.indexOf("|") >= 0) {
    var pipedPage = pageOf({ url: s.split("|")[0] });
    if (!f.page) page = pipedPage;
    s = s.split("|")[0];
  }
  if (!f.page) {
    var pm = /[?&]page=(\d+)/.exec(s);
    if (pm) page = parseInt(pm[1], 10);
  }
  if (s.indexOf("http") === 0) {
    s = s.replace(/([?&])page=\d+/, "$1page=" + page);
    if (!/[?&]page=/.test(s)) s += (s.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
    return s;
  }
  s = s.replace(/^\/+/, "");
  var base = s.split("?")[0];
  var path;
  if (/^(the-loai|quoc-gia)\//.test(base)) {
    path = "/" + base;
  } else if (/^(phim-bo|phim-le|hoat-hinh|tv-shows)/.test(base)) {
    if (f && f.category) path = "/the-loai/" + String(f.category).replace(/^the-loai\//, "");
    else if (f && f.country) path = "/quoc-gia/" + String(f.country).replace(/^quoc-gia\//, "");
    else path = "/" + base;
  } else if (base && base !== "all") {
    path = "/phim/" + base;
  } else {
    path = "/phim-bo";
  }
  return TP_BASE + path + "?page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
  var f = parseFilters(filtersJson);
  var page = pageOf(f);
  return TP_BASE + "/filter?search=" + encodeURIComponent(String(keyword || "")) + "&page=" + page;
}

function getUrlDetail(slug) {
  var s = String(slug || "").trim();
  if (s.indexOf("http") === 0) return s.split("|")[0];
  if (s.indexOf("/phim/") === 0) return TP_BASE + s;
  return TP_BASE + "/phim/" + s.replace(/^\/+/, "");
}

// ---------------------------------------------------------------------------
// List / Search
// ---------------------------------------------------------------------------

function parseListResponse(html, apiUrl) {
  try {
    var s = tpRsc(html);
    var mv = tpValueAfter(s, "movies");
    if (!mv || !mv.length) {
      mv = tpValueAfter(s, "items") || [];
    }
    var items = [];
    for (var i = 0; i < mv.length; i++) {
      var it = movieItem(mv[i]);
      if (it) items.push(it);
    }
    var pg = tpPagination(s, pageOf({ url: apiUrl }));
    log("list p=" + pg.page + "/" + pg.total + " items=" + items.length);
    return packList(items, pg.page, pg.total);
  } catch (e) {
    log("list err: " + e);
    return packList([], 1, 1);
  }
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

// ---------------------------------------------------------------------------
// Detail
// ---------------------------------------------------------------------------

function serverLabel(name) {
  var n = String(name || "").replace(/\s+/g, " ").trim();
  if (/oncdn|\(TP\)/i.test(n)) return "Tô Phim (TP)";
  if (/SN/i.test(n) && /playembed|Máy Chủ SN/i.test(n)) return "Tô Phim (SN)";
  if (/^Vietsub$/i.test(n)) return "KKPhim";
  if (/VSMOV/i.test(n)) return "VSMOV";
  if (/ViCDN/i.test(n)) return "ViCDN";
  if (/NguonC/i.test(n)) return /Thuyết Minh/i.test(n) ? "NguonC TM" : "NguonC";
  return n;
}

function serverTag(name) {
  if (/TP/.test(name)) return "tp";
  if (/KKPhim/.test(name)) return "kk";
  if (/VSMOV/.test(name)) return "vsmov";
  if (/ViCDN/.test(name)) return "vicdn";
  if (/NguonC/.test(name)) return /TM/.test(name) ? "nc-tm" : "nc";
  if (/SN/.test(name)) return "sn";
  return "srv";
}

function serverPriority(name) {
  if (/TP/.test(name)) return 0;
  if (/KKPhim/.test(name)) return 1;
  if (/VSMOV/.test(name)) return 2;
  if (/ViCDN/.test(name)) return 3;
  if (/NguonC/.test(name)) return /TM/.test(name) ? 5 : 4;
  if (/SN/.test(name)) return 9;
  return 6;
}

function withHeaders(url) {
  var u = String(url || "");
  if (/oncdn\.vip/i.test(u)) return u + "|Referer=" + REF;
  var m = /^https?:\/\/([^\/]+)\/video\//i.exec(u);
  if (m) return u + "|Referer=https://" + m[1] + "/";
  return u;
}

function epKey(url) {
  var u = String(url || "");
  if (/oncdn\.vip/i.test(u)) return "tp";
  if (/streamvsmov\.com/i.test(u)) return "vsmov";
  if (/vicdn\.cc/i.test(u)) return "vicdn";
  if (/streamc\.xyz/i.test(u)) return "nguonc";
  if (/playembed\.vip/i.test(u)) return "playembed";
  if (/\.m3u8/i.test(u)) return "kk";
  return "other";
}

function parseMovieDetail(html, apiUrl, datasend) {
  try {
    var s = tpRsc(html);
    var m = tpValueAfter(s, "movie");
    if (!m || !m.slug) {
      var slug = /\/(?:phim|xem)\/([^\/?#|]+)/.exec(String(apiUrl || "") + "|" + String(datasend || ""));
      m = { slug: slug ? slug[1] : "", title: "" };
    }
    var eps = tpValueAfter(s, "episodes") || [];
    var groups = {}, order = [];
    for (var i = 0; i < eps.length; i++) {
      var e = eps[i] || {};
      var url = String(e.video_url || "");
      if (!url) continue;
      var lbl = serverLabel(e.server_name);
      if (!groups[lbl]) { groups[lbl] = []; order.push(lbl); }
      var n = parseInt(e.order_num, 10);
      var num = n > 0 ? n : groups[lbl].length + 1;
      groups[lbl].push({
        id: url,
        name: e.name || ("Tập " + num),
        slug: "",
        _n: num
      });
    }
    var servers = [];
    order.sort(function (a, b) { return serverPriority(a) - serverPriority(b); });
    var sigs = {}, usedSlug = {};
    for (var g = 0; g < order.length; g++) {
      var list = groups[order[g]].sort(function (a, b) { return a._n - b._n; });
      var sig = list.length + "#" + (list.length ? list[0].id + "|" + list[list.length - 1].id : "");
      if (sigs[sig]) continue;
      sigs[sig] = 1;
      var tag = serverTag(order[g]) + (g + 1);
      for (var k = 0; k < list.length; k++) {
        var base = "tap-" + list[k]._n + "-" + tag;
        var sg = base, z = 2;
        while (usedSlug[sg]) sg = base + "-" + (z++);
        usedSlug[sg] = 1;
        list[k].slug = sg;
        list[k].id = TP_BASE + "/phim/" + encodeURIComponent(m.slug)
          + "?ep=" + list[k]._n + "&server=" + encodeURIComponent(order[g]);
        delete list[k]._n;
      }
      servers.push({ name: order[g], episodes: list });
    }
    var mi = s.indexOf('"movie":{');
    var s2 = mi >= 0 ? s.substring(mi) : s;
    var gs = tpValueAfter(s2, "genres") || [];
    var cs = tpValueAfter(s2, "countries") || [];
    var catParts = [];
    for (var gi = 0; gi < gs.length; gi++) if (gs[gi] && gs[gi].name) catParts.push(gs[gi].name);
    for (var ci = 0; ci < cs.length; ci++) if (cs[ci] && cs[ci].name) catParts.push(cs[ci].name);
    var desc = m.description || "";
    return JSON.stringify({
      id: m.slug || "",
      title: m.title || m.original_title || "",
      posterUrl: absImg(m.poster_url || m.thumb_url),
      backdropUrl: absImg(m.thumb_url || m.poster_url),
      description: desc,
      year: m.year ? String(m.year) : "",
      rating: m.tmdb_vote_average || 0,
      quality: m.quality || "HD",
      lang: m.language || "Vietsub",
      category: catParts.slice(0, 6).join(", "),
      status: m.status || (m.episode_current || ""),
      duration: m.duration || (m.episode_current || ""),
      casts: m.actors && m.actors.length ? m.actors.map(function (x) { return x.name; }).slice(0, 8).join(", ") : "",
      director: "",
      servers: servers
    });
  } catch (e) {
    log("detail err: " + e);
    return JSON.stringify({ id: "", title: "", servers: [] });
  }
}

// ---------------------------------------------------------------------------
// Player
// ---------------------------------------------------------------------------

function tpHeaders(referer) {
  return {
    "User-Agent": UA,
    "Referer": referer || REF,
    "Origin": TP_BASE,
    "Accept": "*/*"
  };
}

function tpQuery(url, key) {
  var re = new RegExp("[?&]" + key + "=([^&#|]*)", "i");
  var m = re.exec(String(url || ""));
  if (!m) return "";
  try { return decodeURIComponent(m[1].replace(/\+/g, " ")); } catch (e) { return m[1]; }
}

function tpIsPlaylist(body) {
  return /^\s*#EXTM3U(?:\s|$)/.test(String(body || ""));
}

function tpFetchPlaylist(url, headers) {
  if (typeof httpRequest !== "function") return "";
  try {
    var r = httpRequest(url, { method: "GET", headers: headers || tpHeaders(REF), timeout: 12000 });
    if (!r || !r.isSuccessful || !tpIsPlaylist(r.body)) return "";
    return String(r.body || "");
  } catch (e) {
    return "";
  }
}

function tpPlaylistResult(url, headers, body) {
  return {
    url: url,
    mimeType: "application/x-mpegURL",
    isEmbed: false,
    headers: headers || tpHeaders(REF),
    subtitles: tpSubsFromMaster(body || "", url)
  };
}

function tpResolveCandidate(source) {
  var u = String(source || "").split("|")[0];
  if (!/^https?:\/\//i.test(u)) return null;

  if (/oncdn\.vip\/live\/source\//i.test(u)) {
    var onBody = tpFetchPlaylist(u, tpHeaders(REF));
    return onBody ? tpPlaylistResult(u, tpHeaders(REF), onBody) : null;
  }

  if (/\.m3u8(?:[?#]|$)/i.test(u)) {
    var kkBody = tpFetchPlaylist(u, tpHeaders(REF));
    return kkBody ? tpPlaylistResult(u, tpHeaders(REF), kkBody) : null;
  }

  if (/streamvsmov\.com\/video\//i.test(u)) {
    var vm = /^(https?:\/\/[^\/]+)\/video\/([^\/?#]+)/i.exec(u);
    if (!vm) return null;
    var vOrigin = vm[1];
    var vMaster = vOrigin + "/stream/" + vm[2] + "/master.m3u8";
    var vHeaders = tpHeaders(vOrigin + "/");
    var vBody = tpFetchPlaylist(vMaster, vHeaders);
    return vBody ? tpPlaylistResult(vMaster, vHeaders, vBody) : null;
  }

  if (/^https?:\/\/vicdn\.cc\//i.test(u)) {
    var vc = /^https?:\/\/vicdn\.cc\/(.+)-(\d+)$/i.exec(u);
    if (!vc) return null;
    return vicdnResolveNative("https://vicdn.cc/api/info/" + vc[1] + "?current=" + vc[2] + "&tm=raw");
  }

  if (/streamc\.xyz\/embed\.php/i.test(u)) {
    try { return nguoncResolve(u); } catch (e) { return null; }
  }

  if (/playembed\.vip\/player\//i.test(u)) {
    return {
      url: u,
      mimeType: "text/html",
      isEmbed: false,
      headers: {
        "User-Agent": UA,
        "Referer": "https://playembed.vip/",
        "Origin": "https://playembed.vip",
        "Sniffer": "true",
        "Block-Ads": false,
        "Custom-Js": tpFilm4RawJs(u)
      },
      subtitles: []
    };
  }
  return null;
}

function tpSnRawJs() {
  return "(function(){if(window.__tpSn)return;window.__tpSn=1;" +
  "var L=function(x){try{console.log('[TOPHIM-SN] '+x);if(window.SnifferBridge&&SnifferBridge.log)SnifferBridge.log('[TOPHIM-SN] '+x)}catch(e){}};" +
  "var done=0;function play(t,b,h){t=String(t||'').trim();if(done||t.indexOf('#EXTM3U')!==0)return;done=1;try{if(window.SnifferBridge&&window.SnifferBridge.playM3u8Content)window.SnifferBridge.playM3u8Content(t,b||location.href,JSON.stringify(h||{}));else if(window.SnifferBridge&&window.SnifferBridge.play)window.SnifferBridge.play(b,JSON.stringify(h||{}));}catch(e){L(e)}}" +
  "function stream(u,ref){var h={'Referer':ref||location.href,'Origin':location.origin,'User-Agent':navigator.userAgent};fetch(u,{headers:h,credentials:'include'}).then(function(r){return r.text()}).then(function(t){if(!play(t,u,h)&&window.SnifferBridge&&window.SnifferBridge.play){done=1;window.SnifferBridge.play(u,JSON.stringify(h))}})}" +
  "function dec(p,iv,k){return crypto.subtle.digest('SHA-256',new TextEncoder().encode(k)).then(function(x){return crypto.subtle.importKey('raw',x,{name:'AES-GCM'},false,['decrypt'])}).then(function(x){var b=atob(p),a=new Uint8Array(b.length),v=new Uint8Array((iv.match(/.{1,2}/g)||[]).map(function(x){return parseInt(x,16)}));for(var i=0;i<b.length;i++)a[i]=b.charCodeAt(i);return crypto.subtle.decrypt({name:'AES-GCM',iv:v},x,a)}).then(function(x){return new TextDecoder().decode(x)})}" +
  "function got(d,u,k){if(!d)return;if(d.streamUrl)return stream(d.streamUrl,u);if(d.encrypted&&d.payload&&d.iv)dec(d.payload,d.iv,k||window.__onflix_session_token||'').then(function(x){x=String(x).trim();if(/^https?:\\/\\//i.test(x))stream(x,u);else play(x,u,{'Referer':u,'Origin':location.origin})})['catch'](L)}" +
  "var F=window.fetch;window.fetch=function(i,o){var u=typeof i==='string'?i:i&&i.url,is=u&&u.indexOf('/api/stream')>=0,k='';try{var hh=o&&o.headers;k=hh&&hh.get?(hh.get('X-Turnstile-Session')||''):(hh&&(hh['X-Turnstile-Session']||hh['x-turnstile-session'])||'')}catch(e){}if(is)L('api/stream fetch '+u+' token='+(k?'YES':'NO'));return F.apply(this,arguments).then(function(r){if(is)r.clone().text().then(function(t){try{L('api/stream response '+r.status);got(JSON.parse(t),u,k)}catch(e){L('api json '+e)}});return r})};" +
  "var XO=XMLHttpRequest.prototype.open,XS=XMLHttpRequest.prototype.send;XMLHttpRequest.prototype.open=function(m,u){this.__tpUrl=u;return XO.apply(this,arguments)};XMLHttpRequest.prototype.send=function(){var z=this;z.addEventListener('load',function(){var u=String(z.__tpUrl||'');if(u.indexOf('/api/stream')>=0){L('api/stream xhr '+z.status);try{got(JSON.parse(z.responseText),u,'')}catch(e){L('xhr json '+e)}}});return XS.apply(this,arguments)};" +
  "L('bridge installed')})();";
}

var TP_FILM4_RAW_CACHE = "";
function tpFilm4RawJs(playerUrl) {
  return tpSnRawJs();
}
function _tpFilm4LegacyUnused(playerUrl) {
  try {
    if (typeof httpRequest !== "function") return tpSnRawJs();
    var src = TP_FILM4_RAW_CACHE;
    if (!src) {
      var r = httpRequest("https://vaxplugins.alokillgtv05.workers.dev/Plugins/movie/film4_plugin.js?v=512", {
        method: "GET",
        headers: { "User-Agent": UA, "Referer": TP_BASE + "/" },
        timeout: 15000
      });
      if (!r || !r.isSuccessful || !r.body) return tpSnRawJs();
      src = String(r.body);
      TP_FILM4_RAW_CACHE = src;
    }
    var start = src.indexOf("function rawJS(playerUrl)");
    var end = src.indexOf("\n// =============================================================================", start + 20);
    if (start < 0 || end < 0) return tpSnRawJs();
    var fn = src.substring(start, end);
    var factory = new Function(fn + "\nreturn rawJS;")();
    if (typeof factory !== "function") return tpSnRawJs();
    var raw = factory(String(playerUrl || ""));
    // film4's native bridge can mis-detect Soracdn MPEG-TS segments as MP4
    // when it receives the raw playlist. Route the media playlist through its
    // streamfile proxy, which forces video/mp2t for every segment.
    raw = raw.replace("return xSend(t, base);", "xPlayViaWorker(t); return true;");
    raw = raw.replace("xSend(txt, mediaUrl, JSON.stringify(HDR));", "xPlayViaWorker(txt);");
    raw = raw.replace(
      "window.SnifferBridge.playM3u8Content(text, window.__onflix_media_url || location.href, JSON.stringify(HDR));",
      "window.SnifferBridge.playM3u8Content(xRewrite(text, window.__onflix_media_url || location.href), window.__onflix_media_url || location.href, JSON.stringify(HDR));"
    );
    // Prefer the streamfile proxy URL for SN. The native local playlist bridge
    // can sniff Soracdn TS bytes as MP4 before it reaches the rewritten URL.
    raw = raw.replace(
      "window.SnifferBridge.playM3u8Content(txt, _fakeBase, JSON.stringify(HDR));",
      "window.SnifferBridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(HDR));"
    );
    raw = raw.replace(
      "_bridge.playM3u8Content(_play, b, JSON.stringify(_h));",
      "_bridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(_h));"
    );
    raw = raw.replace(
      /(?:window\.)?SnifferBridge\.playM3u8Content\(txt,\s*_fakeBase,\s*JSON\.stringify\(HDR\)\);/g,
      "window.SnifferBridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(HDR));"
    );
    raw = raw.replace(
      /(?:window\.)?SnifferBridge\.playM3u8Content\(_play,\s*b,\s*JSON\.stringify\(_h\)\);/g,
      "window.SnifferBridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(_h));"
    );
    raw = raw.replace(
      /_bridge\.playM3u8Content\(_play,\s*b,\s*JSON\.stringify\(_h\)\);/g,
      "_bridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(_h));"
    );
    raw = raw.replace(
      /window\.SnifferBridge\.play\(proxyPl,\s*JSON\.stringify\(HDR\)\);/g,
      "window.SnifferBridge.play(proxyPl + '&mime=application%2Fvnd.apple.mpegurl', JSON.stringify(HDR));"
    );
    // Force film4's worker path to use the proxy URL directly. Its original
    // local-playlist branch still wins before the replacement above in some
    // minified/runtime variants and causes ExoPlayer sniffing failures.
    raw = raw.replace(
      "if (window.SnifferBridge && typeof window.SnifferBridge.playM3u8Content === 'function') {",
      "if (false) {"
    );
    return raw;
  } catch (e) {
    log("film4 rawJS fallback: " + e);
    return tpSnRawJs();
  }
}

function tpPageCandidates(html, pageUrl) {
  var s = tpRsc(html);
  var all = tpValueAfter(s, "episodes") || [];
  var ep = parseInt(tpQuery(pageUrl, "ep"), 10);
  var selected = tpQuery(pageUrl, "server");
  var groups = {}, order = [], first = [], rest = [], seen = {};
  var priority = { "Tô Phim (TP)": 0, "KKPhim": 1, "VSMOV": 2, "ViCDN": 3, "NguonC": 4, "NguonC TM": 5, "Tô Phim (SN)": 6 };

  for (var i = 0; i < all.length; i++) {
    var e = all[i] || {};
    if (!e.video_url) continue;
    var label = serverLabel(e.server_name);
    var key = label + "|" + e.video_url;
    if (seen[key]) continue;
    seen[key] = 1;
    if (!groups[label]) { groups[label] = []; order.push(label); }
    groups[label].push({
      url: String(e.video_url),
      raw: parseInt(e.order_num, 10),
      name: String(e.name || "")
    });
  }

  // Different upstreams index the same episode differently (TP starts at 1,
  // while KK/VSMOV often start at 0). Resolve the selected server first and
  // use its array position to locate the equivalent episode on fallbacks.
  var targetIndex = ep > 0 ? ep - 1 : 0, selectedLabel = selected;

  for (var oi = 0; oi < order.length; oi++) {
    var label = order[oi], group = groups[label];
    var item = group[targetIndex];
    if (!item) continue;
    item.label = label;
    item.priority = priority[label] == null ? 99 : priority[label];
    if (label === selectedLabel) first.push(item); else rest.push(item);
  }
  rest.sort(function (a, b) { return a.priority - b.priority; });
  return first.concat(rest);
}

function tpSubsFromMaster(text, base) {
  var out = [], re = /#EXT-X-MEDIA:[^\n]*TYPE=SUBTITLES[^\n]*/gi, m;
  while ((m = re.exec(text))) {
    var line = m[0];
    var uri = /URI="([^"]+)"/i.exec(line);
    var nm = /NAME="([^"]+)"/i.exec(line);
    var ln = /LANGUAGE="([^"]+)"/i.exec(line);
    if (!uri) continue;
    var code = String(ln ? ln[1] : "").toLowerCase();
    var label = String(nm ? nm[1] : "").toLowerCase();
    var lang = "";
    if (code === "vi" || code === "vie" || /viet|việt/i.test(label)) lang = "Vietsub";
    else if (code === "en" || code === "eng" || /english/i.test(label)) lang = "English";
    if (!lang) continue;
    var dup = false;
    for (var si = 0; si < out.length; si++) if (out[si].lang === lang) { dup = true; break; }
    if (dup) continue;
    var subUrl = absUrl(uri[1]).replace(/[?&]format=m3u8/i, "").replace(/[?&]seg=\d+/i, "");
    subUrl += (subUrl.indexOf("?") >= 0 ? "&" : "?") + "format=vtt";
    out.push({ lang: lang, url: subUrl });
  }
  return out;
}

function tpVsmovSubtitles(html, origin) {
  var out = [];
  var m = /subtitles\s*:\s*(\[[\s\S]*?\])\s*,?\s*(?:audios|$)/i.exec(String(html || ""));
  if (!m) return out;
  var arr = null;
  try { arr = JSON.parse(m[1]); } catch (e) { return out; }
  for (var i = 0; i < arr.length; i++) {
    var t = arr[i] || {};
    if (!t.url) continue;
    var code = String(t.code || "").toLowerCase();
    var name = code === "vie" ? "Vietsub" : (code === "eng" ? "English" : (t.name || code || "Phụ đề"));
    out.push({ lang: name, url: /^https?:/i.test(t.url) ? t.url : origin + (t.url.charAt(0) === "/" ? "" : "/") + t.url });
  }
  return out;
}

function parseDetailResponse(html, apiUrl, datasend) {
  var u = String(apiUrl || "").split("|")[0];
  try {
    // Tô Phim IDs point back to the detail page. Resolve the selected episode
    // from every available server, then return only a verified HLS playlist.
    if (/\/phim\/[^/?#]+/i.test(u) && tpQuery(u, "ep")) {
      var candidates = tpPageCandidates(html, u);
      for (var ci = 0; ci < candidates.length; ci++) {
        var resolved = tpResolveCandidate(candidates[ci].url);
        if (resolved && resolved.url) {
          log("episode " + tpQuery(u, "ep") + " resolved via " + candidates[ci].label);
          return JSON.stringify(resolved);
        }
        log("server failed: " + candidates[ci].label);
      }
      // Fallback: return first raw direct/embed candidate so the player (or mirror failover) can still load VN-only CDNs
      for (var fi = 0; fi < candidates.length; fi++) {
        var rawCand = String(candidates[fi].url || "").split("|")[0].trim();
        if (!/^https?:\/\//i.test(rawCand)) continue;
        if (/\.m3u8(?:[?#]|$)/i.test(rawCand) || /oncdn\.vip\/live\/source\//i.test(rawCand)) {
          return JSON.stringify({ url: rawCand, mimeType: "application/x-mpegURL", isEmbed: false, headers: tpHeaders(REF), subtitles: [] });
        }
        if (/streamvsmov\.com\/video\/([^\/?#]+)/i.test(rawCand)) {
          var fvm = /^(https?:\/\/[^\/]+)\/video\/([^\/?#]+)/i.exec(rawCand);
          if (fvm) return JSON.stringify({ url: fvm[1] + "/stream/" + fvm[2] + "/master.m3u8", mimeType: "application/x-mpegURL", isEmbed: false, headers: tpHeaders(fvm[1] + "/"), subtitles: [] });
        }
        if (/playembed\.vip\/player\/|streamc\.xyz\/embed\.php/i.test(rawCand)) {
          return JSON.stringify({ url: rawCand, mimeType: "text/html", isEmbed: true, headers: { "User-Agent": UA, "Referer": REF }, subtitles: [] });
        }
      }
      throw new Error("all servers failed for episode " + tpQuery(u, "ep"));
    }
    var kind = epKey(u);

    if (kind === "tp") {
      var out = {
        url: u,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: tpHeaders(REF),
        subtitles: tpSubsFromMaster(String(html || ""), u)
      };
      return JSON.stringify(out);
    }

    if (kind === "kk" || /\.m3u8/i.test(u)) {
      return JSON.stringify({
        url: u,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: tpHeaders(REF),
        subtitles: tpSubsFromMaster(String(html || ""), u)
      });
    }

    if (kind === "vsmov") {
      var m = /^(https?:\/\/[^\/]+)\/video\/([^\/?#]+)/i.exec(u);
      if (!m) throw new Error("vsmov url");
      var origin = m[1];
      var master = origin + "/stream/" + m[2] + "/master.m3u8";
      return JSON.stringify({
        url: master,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: tpHeaders(origin + "/"),
        subtitles: tpVsmovSubtitles(html, origin)
      });
    }

    if (kind === "vicdn") {
      var vm = /^https?:\/\/vicdn\.cc\/(.+)-(\d+)\/?$/i.exec(u);
      if (!vm) throw new Error("vicdn url");
      var info = "https://vicdn.cc/api/info/" + vm[1] + "?current=" + vm[2] + "&tm=raw";
      var vr = vicdnResolveNative(info);
      return JSON.stringify(vr);
    }

    if (kind === "nguonc") {
      var nr = nguoncResolve(u);
      return JSON.stringify(nr);
    }

    if (kind === "playembed") {
      return JSON.stringify({
        url: u,
        mimeType: "text/html",
        isEmbed: true,
        headers: { "User-Agent": UA, "Referer": REF },
        subtitles: []
      });
    }

    return JSON.stringify({ url: u, isEmbed: false, headers: tpHeaders(REF), subtitles: [] });
  } catch (e) {
    log("player err: " + e + " | " + u.slice(0, 120));
    return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
  }
}

function parseEmbedResponse(html, url) {
  try {
    var u = String(url || "").split("|")[0];
    if (/streamc\.xyz/i.test(u)) return JSON.stringify(nguoncResolve(u));
  } catch (e) {}
  return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
}

// ---------------------------------------------------------------------------
// Helpers: ViCDN (copy từ vicdn_plugin.js) + NguonC (copy từ nguoncnew_plugin.js)
// ---------------------------------------------------------------------------

var BASEURL = "https://vicdn.cc";

function vicdnNormalizeBody(raw) {
  var s = String(raw || "").replace(/^\uFEFF/, "").trim();
  if (!s) return "";
  if (s.indexOf("WEBVTT") !== -1 || s.indexOf("-->") !== -1 || s.indexOf("#EXTM3U") === 0 || s.indexOf("<") === 0) {
    return s;
  }
  var b64 = s;
  var dm = s.match(/^data:[^,]*;base64,([\s\S]+)$/i);
  if (dm) b64 = dm[1].trim();
  if (/^[A-Za-z0-9+/_=\r\n-]+$/.test(b64) && b64.length >= 8) {
    try {
      var decoded = vicdnBytesToText(vicdnB64ToBytes(b64)).replace(/^\uFEFF/, "").trim();
      if (decoded) return decoded;
    } catch (e) {}
  }
  return s;
}

function vicdnCheckVttExists(subUrl, playerUrl) {
  if (!subUrl || typeof httpRequest !== "function") return false;
  try {
    var r = httpRequest(subUrl, { method: "GET", headers: vicdnHeaders(playerUrl), timeout: 6000 });
    if (!r || !r.isSuccessful || !r.body) return false;
    var raw = String(r.body).trim();
    if (raw.indexOf("V0VCVlRU") === 0) return true;
    var body = vicdnNormalizeBody(raw);
    if (body.indexOf("#ENC-AESGCM") !== -1) {
      body = vicdnDecryptPlaylist(body);
    }
    return body.indexOf("WEBVTT") !== -1 || body.indexOf("-->") !== -1;
  } catch (e) {
    return false;
  }
}

function vicdnResolveNative(apiUrl) {
  try {
    if (typeof httpRequest !== "function") { log("native: httpRequest unavailable"); return null; }
    var parsed = String(apiUrl || "").match(/^https:\/\/vicdn\.cc\/api\/info\/([^?]+)\?current=(\d+)&tm=([^&#]+)/i);
    if (!parsed) { log("native: episode URL mismatch"); return null; }

    var playerUrl = BASEURL + "/" + parsed[1] + "-" + parsed[2];
    var page = httpRequest(playerUrl, { method: "GET", headers: vicdnHeaders(playerUrl), timeout: 15000 });
    if (!page || !page.isSuccessful || !page.body) { log("native: player HTTP failed"); return null; }

    var unpacked = vicdnUnpackPlayer(page.body);
    if (!unpacked) { log("native: player unpack failed"); return null; }
    var tmKey = parsed[3] || "raw";
    var sourceKey = tmKey === "tm1" ? "female" : (tmKey === "tm2" ? "male" : "original");
    var source = vicdnAudioSource(unpacked, sourceKey, tmKey) || vicdnFindAudio(unpacked, sourceKey, tmKey);
    // Some titles only publish the original audio. Never send the player HTML
    // to ExoPlayer just because a requested dub track is unavailable.
    if (!source && sourceKey !== "original") {
      log("native: " + sourceKey + " unavailable, use original audio");
      source = vicdnAudioSource(unpacked, "original", "raw") || vicdnFindAudio(unpacked, "original", "raw");
    }
    var videoKey = parsed[1] + "-" + parsed[2];
    var viSub = BASEURL + "/vtt/" + videoKey + "-vi.vtt";
    var enSub = BASEURL + "/vtt/" + videoKey + "-en.vtt";
    if (!source) { log("native: audio source not found"); return null; }

    var playlist = httpRequest(source, { method: "GET", headers: vicdnHeaders(playerUrl), timeout: 15000 });
    if (!playlist || !playlist.isSuccessful || !playlist.body) { log("native: playlist HTTP failed"); return null; }
    var clearM3u8 = vicdnDecryptPlaylist(vicdnNormalizeBody(playlist.body));
    if (!clearM3u8 || clearM3u8.indexOf("#EXTM3U") !== 0) { log("native: AES bridge unavailable or decrypt failed"); return null; }

    var trackVi = vicdnTrackSub(unpacked, "-vi.vtt") || viSub;
    var trackEn = vicdnTrackSub(unpacked, "-en.vtt") || enSub;
    var subtitles = [];
    if (vicdnCheckVttExists(trackVi, playerUrl)) {
      subtitles.push({ url: trackVi, lang: "Vietsub", mimeType: "text/vtt" });
    } else {
      log("native: vi.vtt unavailable on server for " + videoKey);
    }
    if (vicdnCheckVttExists(trackEn, playerUrl)) {
      subtitles.push({ url: trackEn, lang: "English", mimeType: "text/vtt" });
    }
    return {
      url: source,
      m3u8Content: clearM3u8,
      baseUrl: source,
      m3u8Key: "vicdn_cc_key",
      mimeType: "application/x-mpegURL",
      isEmbed: false,
      headers: vicdnHeaders(playerUrl),
      subtitles: subtitles
    };
  } catch (e) {
    log("native resolver error: " + e);
    return null;
  }
}

function vicdnHeaders(referer) {
  return {
    "User-Agent": "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36",
    "Referer": referer || BASEURL + "/",
    "Origin": BASEURL
  };
}

function vicdnUnpackPlayer(html) {
  var matches = String(html || "").match(/eval\(function\(p,a,c,k,e,d\)\{[\s\S]*?<\/script>/gi) || [];
  if (!matches.length) return "";
  var out = [];
  for (var i = 0; i < matches.length; i++) {
    var expression = matches[i].replace(/<\/script>\s*$/i, "");
    try {
      expression = expression.replace(/^eval\(/, "(").replace(/\);\s*$/, ")");
      var unpacked = new Function("return " + expression + ";")();
      if (unpacked) out.push(unpacked);
    } catch (e) {}
  }
  return out.join("\n");
}

function vicdnMatch(source, key) {
  var re = new RegExp(key + "\\s*=\\s*['\"]([^'\"]+)['\"]", "i");
  var match = String(source || "").match(re);
  return match ? match[1] : "";
}

function vicdnTrackSub(source, suffix) {
  var escaped = String(suffix || "").replace(/\./g, "\\.");
  var re = new RegExp("https:\\/\\/vicdn\\.cc\\/vtt\\/[^'\"\\s]+" + escaped, "i");
  var match = String(source || "").match(re);
  return match ? match[0] : "";
}

function vicdnAudioSource(source, key, tmKey) {
  var text = String(source || "");
  var svKey = tmKey || (key === "male" ? "tm2" : (key === "female" ? "tm1" : "raw"));
  var reSv = new RegExp("['\"]" + svKey + "['\"]\\s*:\\s*\\{\\s*['\"]file['\"]\\s*:\\s*['\"]([^'\"]*)['\"]", "i");
  var matchSv = text.match(reSv);
  if (matchSv && matchSv[1]) return matchSv[1];
  var re = new RegExp("AUDIO_SOURCES\\s*\\.\\s*" + key + "\\s*=\\s*['\"]([^'\"]+)['\"]", "i");
  var match = text.match(re);
  if (match) return match[1];
  re = new RegExp("AUDIO_SOURCES\\s*\\[\\s*['\"]" + key + "['\"]\\s*\\]\\s*=\\s*['\"]([^'\"]+)['\"]", "i");
  match = text.match(re);
  return match ? match[1] : "";
}

function vicdnFindAudio(source, key) {
  var urls = String(source || "").match(/https:\/\/vicdn\.cc\/hls\/x\d+\/[^'"\s]+/gi) || [];
  var wanted = key === "male" ? /^x3/i : (key === "female" ? /^x2/i : /^x1/i);
  for (var i = 0; i < urls.length; i++) {
    var code = urls[i].match(/\/hls\/(x\d+)\//i);
    if (code && wanted.test(code[1])) return urls[i];
  }
  return key === "original" && urls.length ? urls[0] : "";
}

var VICDN_AES_SBOX = [0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16];
var VICDN_AES_RCON = [0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36];
// SHA-256("vicdn_cc_key")
var VICDN_KEY_BYTES = [0x40,0x49,0x2e,0x85,0x91,0xb3,0xde,0x3b,0xab,0xbc,0xb6,0x7d,0xf2,0x0c,0x36,0xd0,0x10,0xd6,0xaf,0xbd,0x00,0x42,0x18,0x74,0x21,0x73,0xb1,0xf2,0xd0,0x1e,0xce,0xef];
var VICDN_ROUND_KEYS = null;

function vicdnB64ToBytes(input) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var map = {};
  for (var c = 0; c < chars.length; c++) map[chars.charAt(c)] = c;
  var str = String(input || "").replace(/-/g, "+").replace(/_/g, "/").replace(/[^A-Za-z0-9+/=]/g, "");
  var out = [];
  var acc = 0, bits = 0;
  for (var i = 0; i < str.length; i++) {
    var ch = str.charAt(i);
    if (ch === "=") break;
    acc = (acc << 6) | (map[ch] || 0);
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((acc >> bits) & 255);
    }
  }
  return out;
}

function vicdnBytesToText(bytes) {
  var out = "", i = 0;
  while (i < bytes.length) {
    var c = bytes[i++];
    if (c < 128) out += String.fromCharCode(c);
    else if (c < 224) out += String.fromCharCode(((c & 31) << 6) | (bytes[i++] & 63));
    else if (c < 240) out += String.fromCharCode(((c & 15) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63));
    else {
      var cp = ((c & 7) << 18) | ((bytes[i++] & 63) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63) - 0x10000;
      out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023));
    }
  }
  return out;
}

function vicdnAesSubWord(w) {
  return ((VICDN_AES_SBOX[(w >>> 24) & 255] << 24) | (VICDN_AES_SBOX[(w >>> 16) & 255] << 16) | (VICDN_AES_SBOX[(w >>> 8) & 255] << 8) | VICDN_AES_SBOX[w & 255]) >>> 0;
}

function vicdnAesExpandKey(key) {
  var w = [], i;
  for (i = 0; i < 8; i++) w[i] = ((key[4 * i] << 24) | (key[4 * i + 1] << 16) | (key[4 * i + 2] << 8) | key[4 * i + 3]) >>> 0;
  for (i = 8; i < 60; i++) {
    var t = w[i - 1];
    if (i % 8 === 0) t = (vicdnAesSubWord(((t << 8) | (t >>> 24)) >>> 0) ^ ((VICDN_AES_RCON[i / 8 - 1] || 0) << 24)) >>> 0;
    else if (i % 8 === 4) t = vicdnAesSubWord(t);
    w[i] = (w[i - 8] ^ t) >>> 0;
  }
  return w;
}

function vicdnAesEncryptBlock(block, w) {
  var st = block.slice();
  function addRoundKey(round) {
    for (var c = 0; c < 4; c++) {
      var word = w[round * 4 + c];
      for (var r = 0; r < 4; r++) st[4 * c + r] ^= (word >>> (24 - 8 * r)) & 255;
    }
  }
  function subBytes() { for (var i = 0; i < 16; i++) st[i] = VICDN_AES_SBOX[st[i]]; }
  function shiftRows() {
    var copy = st.slice();
    for (var r = 1; r < 4; r++) for (var c = 0; c < 4; c++) st[4 * c + r] = copy[4 * ((c + r) % 4) + r];
  }
  function xtime(a) { return ((a << 1) ^ ((a & 0x80) ? 0x1b : 0)) & 255; }
  function mixColumns() {
    for (var c = 0; c < 4; c++) {
      var a0 = st[4 * c], a1 = st[4 * c + 1], a2 = st[4 * c + 2], a3 = st[4 * c + 3];
      var x0 = xtime(a0), x1 = xtime(a1), x2 = xtime(a2), x3 = xtime(a3);
      st[4 * c] = x0 ^ (x1 ^ a1) ^ a2 ^ a3;
      st[4 * c + 1] = a0 ^ x1 ^ (x2 ^ a2) ^ a3;
      st[4 * c + 2] = a0 ^ a1 ^ x2 ^ (x3 ^ a3);
      st[4 * c + 3] = (x0 ^ a0) ^ a1 ^ a2 ^ x3;
    }
  }
  addRoundKey(0);
  for (var round = 1; round < 14; round++) { subBytes(); shiftRows(); mixColumns(); addRoundKey(round); }
  subBytes(); shiftRows(); addRoundKey(14);
  return st;
}

function vicdnDecryptAesGcmJs(ivHex, payloadB64) {
  try {
    var iv = [];
    for (var h = 0; h < ivHex.length; h += 2) iv.push(parseInt(ivHex.substr(h, 2), 16) & 255);
    var all = vicdnB64ToBytes(payloadB64);
    if (iv.length !== 12 || all.length <= 16) return "";
    var cipher = all.slice(0, all.length - 16);
    if (!VICDN_ROUND_KEYS) VICDN_ROUND_KEYS = vicdnAesExpandKey(VICDN_KEY_BYTES);
    var counter = iv.concat([0, 0, 0, 1]);
    var plain = [];
    for (var off = 0; off < cipher.length; off += 16) {
      var n = (((counter[12] << 24) | (counter[13] << 16) | (counter[14] << 8) | counter[15]) + 1) >>> 0;
      counter[12] = (n >>> 24) & 255;
      counter[13] = (n >>> 16) & 255;
      counter[14] = (n >>> 8) & 255;
      counter[15] = n & 255;
      var stream = vicdnAesEncryptBlock(counter, VICDN_ROUND_KEYS);
      for (var i = 0; i < 16 && off + i < cipher.length; i++) plain.push(cipher[off + i] ^ stream[i]);
    }
    return vicdnBytesToText(plain).trim();
  } catch (e) {
    return "";
  }
}

function vicdnDecryptPlaylist(raw) {
  var text = vicdnNormalizeBody(raw);
  if (text.indexOf("#ENC-AESGCM") < 0) return text;
  var iv = text.match(/#ENC-AESGCM;iv=([0-9a-f]+)/i);
  if (!iv) return "";
  var lines = text.split(/\r?\n/);
  var payload = "";
  var collecting = false;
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
    try {
      var res = String(decrypt(vicdnBase64("vicdn_cc_key"), vicdnHexBase64(iv[1]), payload) || "").trim();
      if (res.indexOf("#EXTM3U") === 0 || res.indexOf("WEBVTT") !== -1) return res;
    } catch (e) {}
  }
  return vicdnDecryptAesGcmJs(iv[1], payload);
}

function vicdnBase64(value) {
  if (typeof BASE64 !== "undefined" && BASE64.encode) return BASE64.encode(value);
  return btoa(unescape(encodeURIComponent(value)));
}

function vicdnHexBase64(hex) {
  var raw = "";
  for (var i = 0; i < hex.length; i += 2) raw += String.fromCharCode(parseInt(hex.substr(i, 2), 16));
  return vicdnBase64(raw);
}



var NGUONC_UA = "Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";
var NGUONC_REF = "https://embed.streamc.xyz/";

function nguoncOrigin(url) {
    var m = /^(https?:\/\/[^\/]+)/i.exec(String(url || ""));
    return m ? m[1] : "";
}

function nguoncPostJson(api, payload, referer) {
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
    if (!res || res.status !== 200) throw new Error("bootstrap HTTP " + (res ? res.status : "?"));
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
    if (rel.charAt(0) === "#") return base + rel;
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
        lines[i] = lines[i].replace(/URI="([^"]+)"/g, function (m, u) {
            return 'URI="' + nguoncAbsoluteUrl(base, u) + '"';
        });
    }
    return lines.join("\n");
}

function nguoncResolve(embedUrl) {
    var api = String(embedUrl || "").split("|")[0];
    if (!/^https?:\/\//i.test(api)) throw new Error("URL embed không hợp lệ");

    var refs = [NGUONC_REF, "https://phim.nguonc.com/"];
    var boot = null;
    var lastError = null;
    for (var i = 0; i < refs.length; i++) {
        try {
            var candidate = nguoncBootstrap(api, refs[i]);
            if (!candidate.turnstileEnabled && candidate.bootstrap) {
                boot = candidate;
                break;
            }
            lastError = new Error("Turnstile bật với referer " + refs[i]);
        } catch (e) {
            lastError = e;
        }
    }
    if (!boot) throw (lastError || new Error("Không lấy được bootstrap"));

    var requestApi = boot.api || api;
    var frameOrigin = NGUONC_REF.replace(/\/+$/, "");
    var issueRes = nguoncPostJson(requestApi, {
        action: "issue",
        bootstrap: boot.bootstrap,
        turnstile_response: "",
        playlist_format: "hls",
        pretty_url: true,
        path_chunks: true,
        frame_origins: [frameOrigin]
    }, NGUONC_REF);
    if (!issueRes || issueRes.status !== 200) throw new Error("issue HTTP " + (issueRes ? issueRes.status : "?"));
    var issue = JSON.parse(issueRes.body);
    if (!issue.playlist) throw new Error("issue không trả playlist");

    var apiOrigin = nguoncOrigin(requestApi);
    var playlistOrigin = nguoncOrigin(issue.playlist) || apiOrigin;
    var plRes = httpRequest(issue.playlist, {
        method: "GET",
        headers: {
            "Accept": "*/*",
            "User-Agent": NGUONC_UA,
            "Referer": NGUONC_REF,
            "Origin": apiOrigin
        }
    });
    if (!plRes || plRes.status !== 200) throw new Error("playlist HTTP " + (plRes ? plRes.status : "?"));
    var m3u8 = String(plRes.body || "").replace(/^\uFEFF/, "").trim();
    if (m3u8.indexOf("#EXTM3U") !== 0) throw new Error("Playlist không hợp lệ");
    m3u8 = nguoncAbsolutizePlaylist(m3u8, issue.playlist);

    var result = {
        m3u8Content: m3u8,
        baseUrl: issue.playlist,
        url: issue.playlist,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
            "User-Agent": NGUONC_UA,
            "Referer": playlistOrigin + "/",
            "Origin": playlistOrigin,
            "Accept": "*/*"
        },
        subtitles: []
    };

    try {
        if (typeof Blob !== "undefined" && typeof URL !== "undefined" && URL.createObjectURL) {
            result.url = URL.createObjectURL(new Blob([m3u8], { type: "application/vnd.apple.mpegurl" })) + "#.m3u8";
        }
    } catch (e) {
        console.log("NguonC blob URL error: " + (e && e.message ? e.message : e));
    }

    return result;
}

function nguoncEmbedResult(url) {
    var api = String(url || "").split("|")[0];
    return {
        url: api,
        mimeType: "text/html",
        isEmbed: true,
        headers: {
            "Referer": NGUONC_REF,
            "Origin": NGUONC_REF,
            "User-Agent": NGUONC_UA,
            "Accept": "*/*",
            "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7"
        },
        subtitles: []
    };
}

function parseCategoriesResponse(apiResponseJson) { return "[]"; }
function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
