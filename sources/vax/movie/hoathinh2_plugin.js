/* HH3DSUB - hoathinh3dsub.com
 * Native parser: danh sách/phim/tập/server được lấy từ HTML server-render.
 */
var HH3DSUB_BASE = "https://hoathinh3dsub.com";
var HH3DSUB_UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120 Safari/537.36";

function _hhLog() { try { console.log.apply(console, ["[hoathinh3dsub]"].concat([].slice.call(arguments))); } catch (e) {} }
function _hhReq(url) {
  if (typeof httpRequest !== "function") return "";
  try {
    var r = httpRequest(url, { method: "GET", headers: { "User-Agent": HH3DSUB_UA, Accept: "text/html,*/*", Referer: HH3DSUB_BASE + "/" } });
    return r && r.body !== undefined ? String(r.body) : String(r || "");
  } catch (e) { return ""; }
}
function _hhAbs(u) {
  u = String(u || "").replace(/&amp;/g, "&");
  if (!u) return "";
  if (/^https?:\/\//i.test(u)) return u;
  return HH3DSUB_BASE + (u.charAt(0) === "/" ? "" : "/") + u;
}
function _hhText(s) { return String(s || "").replace(/<[^>]+>/g, " ").replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, "&").replace(/\s+/g, " ").trim(); }
function _hhJson(raw) { try { return JSON.parse(raw); } catch (e) { return null; } }

function getManifest() {
  return JSON.stringify({ 
    id: "hoathinh2", 
    name: "Hoạt Hình 2 [ANIME]", 
    version: "1.3.1", 
    BASEURL: HH3DSUB_BASE, 
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/hoathinh2.png", 
    isEnabled: true, 
    author: "alokillgtv",
    type: "ANIME", 
    playerType: "exoplayer", 
    subtitleCat: true 
  });
}
function getHomeSections() {
  return JSON.stringify([
    { slug: "/3D", title: "Hoạt hình 3D", type: "Horizontal" },
    { slug: "/2D", title: "Hoạt hình 2D", type: "Horizontal" },
    { slug: "/4K", title: "Hoạt hình 4K", type: "Horizontal" },
    { slug: "/danh-muc", title: "Mới cập nhật", type: "Grid" },
  ]);
}
function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Mới cập nhật", slug: "/danh-muc" }, { name: "Hoạt hình 3D", slug: "/3D" },
    { name: "Hoạt hình 2D", slug: "/2D" }, { name: "Hoạt hình 4K", slug: "/4K" }
  ]);
}
function getFilterConfig() { return JSON.stringify({}); }
function getUrlList(slug, filtersJson) {
  var page = 1; try { page = Math.max(1, Number(JSON.parse(filtersJson || "{}").page || 1)); } catch (e) {}
  var s = String(slug || "").trim(), u;
  if (/^https?:\/\//i.test(s)) u = s;
  else {
    if (!s || s === "/") s = "/danh-muc";
    if (s.charAt(0) !== "/") s = "/" + s;
    u = HH3DSUB_BASE + s;
  }
  if (page > 1) u += (u.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
  return u;
}
function getUrlSearch(keyword, filtersJson) {
  var page = 1; try { page = Math.max(1, Number(JSON.parse(filtersJson || "{}").page || 1)); } catch (e) {}
  var u = HH3DSUB_BASE + "/tim-kiem?keyword=" + encodeURIComponent(keyword || "");
  if (page > 1) u += "&page=" + page;
  return u;
}
function getUrlDetail(id) { return _hhAbs(id); }

function _hhItems(html) {
  var src = String(html || "");
  var main = src.match(/<ul[^>]*class=["'][^"']*MovieList\s+Rows[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i);
  if (main) src = main[1];
  var out = [], seen = {}, re = /<a\b([^>]*href=["']([^"']*\/phim\/[^"']+)["'][^>]*)>([\s\S]*?)<\/a>/gi, m;
  while ((m = re.exec(src)) !== null) {
    var href = _hhAbs(m[2]); if (!href || seen[href]) continue;
    var inner = m[3] || "";
    var tm = inner.match(/<h2[^>]*class=["'][^"']*Title[^"']*["'][^>]*>([\s\S]*?)<\/h2>/i) || inner.match(/<h[23][^>]*>([\s\S]*?)<\/h[23]>/i) || inner.match(/class=["'][^"']*\bTitle\b[^"']*["'][^>]*>([\s\S]*?)<\/(?:div|span)>/i);
    var title = (m[1].match(/title=["']([^"']+)["']/i) || [])[1] || (tm ? _hhText(tm[1]) : "");
    if (!title) title = _hhText(inner).slice(0, 120);
    var img = (inner.match(/(?:src|data-src)=["']([^"']+)["']/i) || [])[1] || "";
    if (!title || title.length < 2) continue;
    var ep = (inner.match(/class=["'][^"']*mli-eps[^"']*["'][^>]*>([\s\S]*?)<\/span>/i) || [])[1] || "";
    ep = _hhText(ep).replace(/^TẬP\s*/i, "Tập ");
    seen[href] = 1; out.push({ id: href, title: _hhText(title), posterUrl: _hhAbs(img), backdropUrl: _hhAbs(img), episode_current: ep });
  }
  return out;
}
function _hhPageInfo(html, url) {
  var page = Number((String(url || "").match(/[?&]page=(\d+)/i) || [])[1] || 1);
  var nav = (String(html || "").match(/<ul[^>]*class=["'][^"']*pagination[^"']*["'][^>]*>([\s\S]*?)<\/ul>/i) || [])[1] || "";
  var max = page, re = /[?&]page=(\d+)/gi, m;
  while ((m = re.exec(nav)) !== null) { var n = Number(m[1]); if (n > max) max = n; }
  return { page: page, total: max };
}
function parseListResponse(html, url) {
  var items = _hhItems(html), info = _hhPageInfo(html, url);
  var total = info.total > info.page ? info.total : (items.length >= 20 ? 999 : info.page);
  _hhLog("list", url, "items=" + items.length, "page=" + info.page + "/" + total);
  return JSON.stringify({ items: items, pagination: { currentPage: info.page, totalPages: total, totalItems: items.length, itemsPerPage: items.length || 20 } });
}
function parseSearchResponse(html, url) { return parseListResponse(html, url); }

function _hhEpisodeObjects(html) {
  var out = [], seen = {}, re = /<a\b([^>]*href=["']([^"']*\/xem-phim-[^"']+)["'][^>]*)>/gi, m;
  while ((m = re.exec(String(html || ""))) !== null) {
    var href = _hhAbs(m[2]), attrs = m[1] || "";
    if (!href || seen[href]) continue;
    var title = (attrs.match(/title=["']([^"']+)["']/i) || [])[1] || "";
    var nm = (href.match(/\/tap-([^\-./?]+)(?:-[^/?.]+)?\.html/i) || [])[1] || title || "Full";
    seen[href] = 1; out.push({ id: href + "|HH1", name: /\d/.test(nm) ? "Tập " + nm : nm, slug: "ep-" + out.length, ids: [
      { name: "HH1", url: href + "|HH1" }, { name: "VIP2", url: href + "|VIP2" }, { name: "HYD", url: href + "|HYD" }
    ] });
  }
  out.sort(function (a, b) {
    var x = Number((a.id.match(/tap-(\d+)/i) || [])[1] || 0), y = Number((b.id.match(/tap-(\d+)/i) || [])[1] || 0);
    return x - y;
  });
  return out;
}
var _hhEpCache = {};
function _hhWatchUrl(page) {
  var m = String(page || "").match(/href=["']([^"']*\/xem-phim-[^"']+)["']/i);
  return m ? _hhAbs(m[1]) : "";
}
function _hhAllEpisodes(page, watchUrl) {
  var eps = _hhEpisodeObjects(page);
  if (!watchUrl) return eps;
  if (_hhEpCache[watchUrl] && _hhEpCache[watchUrl].length > eps.length) return _hhEpCache[watchUrl];
  var wp = _hhReq(watchUrl), all = _hhEpisodeObjects(wp);
  if (all.length > eps.length) eps = all;
  if (eps.length) _hhEpCache[watchUrl] = eps;
  return eps;
}
function parseMovieDetail(html, url) {
  var page = String(html || ""), title = _hhText((page.match(/<h1[^>]*class=["'][^"']*Title[^"']*["'][^>]*>([\s\S]*?)<\/h1>/i) || page.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i) || ["", ""])[1]);
  var img = (page.match(/<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)/i) || [])[1] || "";
  var desc = _hhText((page.match(/<div[^>]+class=["'][^"']*Description[^"']*["'][^>]*>([\s\S]*?)<\/div>/i) || ["", ""])[1]);
  var watch = _hhWatchUrl(page);
  var eps = _hhAllEpisodes(page, watch);
  if (!eps.length && watch) eps.push({ id: watch + "|HH1", name: "Full", slug: "full", ids: [{ name: "HH1", url: watch + "|HH1" }, { name: "VIP2", url: watch + "|VIP2" }, { name: "HYD", url: watch + "|HYD" }] });
  _hhLog("detail", url, "episodes=" + eps.length, "watch=" + (watch || "?"));
  return JSON.stringify({ id: url || "", title: title, posterUrl: _hhAbs(img), backdropUrl: _hhAbs(img), description: desc, category: "Hoạt hình", servers: [{ name: "Hoạt Hình 2", episodes: eps }] });
}

function _hhNormalizeAbyss(u) {
  var m = String(u || "").match(/(?:short\.icu|short\.ink|abysscdn\.com|abyssplayer\.com)\/(?:\?v=)?([A-Za-z0-9_-]+)/i);
  return m ? ("https://player.abyssplayer.com/" + m[1]) : u;
}

function _hhIsLiveM3u8(url, ref) {
  if (typeof httpRequest !== "function") return true;
  try {
    var r = httpRequest(url, { method: "GET", headers: { "User-Agent": HH3DSUB_UA, Accept: "*/*", Referer: ref || (HH3DSUB_BASE + "/") } });
    var b = r && r.body ? String(r.body) : "";
    return b.indexOf("#EXTM3U") !== -1 && b.indexOf("#ENC-AESGCM") === -1;
  } catch (e) { return false; }
}

function _hhResolveCloudbeta(embedUrl) {
  try {
    var html = _hhReq(embedUrl);
    if (!html) return null;
    var norm = html.replace(/\\\//g, "/");
    var matches = norm.match(/https?:\/\/[^\s"'\\<>]+?\.m3u8(?:[?#][^\s"'\\<>]*)?/gi) || [];
    // Prefer standard unencrypted /file/play/ over /file/em3u8/
    matches.sort(function (a, b) {
      var sa = (/\/em3u8\//i.test(a) ? 1 : 0) - (/\/em3u8\//i.test(b) ? 1 : 0);
      return sa;
    });
    for (var i = 0; i < matches.length; i++) {
      var u = matches[i].replace(/&amp;/g, "&");
      if (/\/em3u8\//i.test(u)) continue;
      if (_hhIsLiveM3u8(u, _hhOrigin(embedUrl) + "/")) {
        return {
          url: u,
          isEmbed: false,
          mimeType: "application/x-mpegURL",
          headers: {
            Referer: _hhOrigin(embedUrl) + "/",
            Origin: _hhOrigin(embedUrl),
            "User-Agent": HH3DSUB_UA
          },
          subtitles: []
        };
      }
    }
  } catch (e) {}
  return null;
}

function parseDetailResponse(html, url) {
  var parts = String(url || "").split("|"), watchUrl = parts[0], server = parts[1] || "HH1";
  var page = String(html || "");
  if (!page || page.length < 500) page = _hhReq(watchUrl);
  var vars = _hhPickVars(page);
  var ordered = [];
  var pushUnique = function (v) { if (v && ordered.indexOf(v) === -1) ordered.push(v); };
  var allKeys = [server, "VIP2", "VIP1", "HH1", "VIP3", "VIP4", "VIP5", "HH2", "DLM", "PRO", "HYD"];
  // Prefer cloudbeta.win, streamc.xyz, and live direct media before short.icu / abyss embeds
  allKeys.forEach(function (k) {
    var v = vars[k];
    if (v && (/(\.(?:m3u8|mp4)|streamc\.xyz|cloudbeta\.win)/i.test(v))) pushUnique(v);
  });
  allKeys.forEach(function (k) { pushUnique(vars[k]); });

  for (var i = 0; i < ordered.length; i++) {
    var cand = ordered[i];
    if (/cloudbeta\.win/i.test(cand)) {
      var cb = _hhResolveCloudbeta(cand);
      if (cb) return JSON.stringify(cb);
    }
    if (/streamc\.xyz/i.test(cand)) {
      var direct = _hhStreamcResolve(cand);
      if (direct) return JSON.stringify(direct);
    }
    if (/\.mp4([?#]|$)/i.test(cand)) {
      _hhLog("direct mp4", cand.slice(0, 120));
      return JSON.stringify({ url: cand, isEmbed: false, mimeType: "video/mp4", headers: {
        Referer: HH3DSUB_BASE + "/", Origin: _hhOrigin(cand), "User-Agent": HH3DSUB_UA
      }, subtitles: [] });
    }
    if (/\.m3u8([?#]|$)/i.test(cand)) {
      if (_hhIsLiveM3u8(cand, HH3DSUB_BASE + "/")) {
        _hhLog("direct m3u8", cand.slice(0, 120));
        return JSON.stringify({ url: cand, isEmbed: false, mimeType: "application/x-mpegURL", headers: {
          Referer: HH3DSUB_BASE + "/", Origin: _hhOrigin(cand), "User-Agent": HH3DSUB_UA
        }, subtitles: [] });
      }
    }
  }

  var target = "";
  for (var j = 0; j < ordered.length; j++) {
    if (!/\.m3u8([?#]|$)/i.test(ordered[j])) { target = ordered[j]; break; }
  }
  if (!target) target = ordered[0] || "";
  _hhLog("stream", server, target || "EMPTY");
  if (!target) return JSON.stringify({ url: "", isEmbed: false, mimeType: "application/x-mpegURL", headers: {}, subtitles: [] });
  if (/(?:short\.icu|short\.ink|abysscdn\.com|abyssplayer\.com)/i.test(target)) {
    target = _hhNormalizeAbyss(target);
    return JSON.stringify({ url: target, isEmbed: true, mimeType: "text/html", headers: {
      Referer: "https://player.abyssplayer.com/", Origin: "https://player.abyssplayer.com", "User-Agent": HH3DSUB_UA, Sniffer: "true"
    }, subtitles: [] });
  }
  _hhLog("cbplay embed → parseEmbedResponse", _hhOrigin(target));
  return JSON.stringify({ url: target, isEmbed: true, mimeType: "text/html", headers: {
    Referer: HH3DSUB_BASE + "/", Origin: _hhOrigin(target), "User-Agent": HH3DSUB_UA
  }, subtitles: [] });
}

function _hhSnifferJs(embedUrl) {
  return "(" + function () {
    "use strict";
    if (window.__HH3D_SNIFFER__) return;
    window.__HH3D_SNIFFER__ = true;
    function log(s) { try { if (window.SnifferBridge && SnifferBridge.log) SnifferBridge.log('[HH3D] ' + s); else console.log('[HH3D]', s); } catch (e) {} }
    var sent = {};
    function play(u, ref) {
      try {
        var h = { Referer: (ref || location.origin + "/"), "Origin": location.origin, "User-Agent": navigator.userAgent };
        if (window.SnifferBridge && SnifferBridge.play) SnifferBridge.play(u, JSON.stringify(h));
      } catch (e) { log("play error=" + e); }
    }
    function send(u, ref) {
      if (!u || typeof u !== "string") return;
      try { u = new URL(u, location.href).href; } catch (e) { return; }
      if (!/\.m3u8(?:[?#]|$)|\.mp4(?:[?#]|$)/i.test(u)) return;
      if (/\.png|\.jpg|\.jpeg|\.webp|thumbnail|sprite/i.test(u) || sent[u]) return;
      sent[u] = 1; log("stream=" + u);
      play(u, ref);
    }
    function extract(text, ref) {
      if (!text || typeof text !== "string" || text.length > 2000000) return;
      var r = /(https?:\\?\/\\?\/[^"'\s\\]+?\.m3u8[^"'\s\\]*)/gi, m, n = 0;
      while ((m = r.exec(text)) !== null && n < 8) { send(m[1].replace(/\\\//g, "/"), ref); n++; }
    }
    function scan() {
      try { document.querySelectorAll("video,source").forEach(function (e) { send(e.currentSrc || e.src || e.getAttribute("src")); }); } catch (e) {}
      try {
        if (typeof window.jwplayer === "function") {
          var p = window.jwplayer(), x = p && p.getPlaylist && p.getPlaylist()[0];
          if (x) { send(x.file); (x.sources || []).forEach(function (s) { send(s && s.file); }); }
        }
      } catch (e) {}
    }
    try {
      var f = window.fetch;
      if (f) window.fetch = function (input, init) {
        var u = typeof input === "string" ? input : (input && input.url);
        send(u, init && init.headers && (init.headers.Referer || init.headers.referer));
        var p = f.apply(this, arguments);
        try {
          p.then(function (res) {
            var ct = (res.headers && res.headers.get && res.headers.get("content-type")) || "";
            if (/json|javascript|text|mpegurl/i.test(ct)) {
              res.clone().text().then(function (t) { extract(t, res.url || u); }).catch(function () {});
            }
          });
        } catch (e) {}
        return p;
      };
    } catch (e) {}
    try {
      var o = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function (m, u) {
        send(u);
        try { this.addEventListener("load", function () { try { extract(this.responseText, this.responseURL); } catch (e) {} }); } catch (e) {}
        return o.apply(this, arguments);
      };
    } catch (e) {}
    try { var o2 = HTMLMediaElement.prototype.setAttribute; HTMLMediaElement.prototype.setAttribute = function (n, v) { if (/src/i.test(n)) send(v); return o2.apply(this, arguments); }; } catch (e) {}
    try { var sd = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, "src"); if (sd && sd.set) Object.defineProperty(HTMLMediaElement.prototype, "src", { set: function (v) { send(v); return sd.set.call(this, v); }, get: sd.get, configurable: true }); } catch (e) {}
    try { var ss = Object.getOwnPropertyDescriptor(HTMLSourceElement.prototype, "src"); if (ss && ss.set) Object.defineProperty(HTMLSourceElement.prototype, "src", { set: function (v) { send(v); return ss.set.call(this, v); }, get: ss.get, configurable: true }); } catch (e) {}
    scan(); setInterval(scan, 600); setTimeout(scan, 1500); log("sniffer ready origin=" + location.origin);
  }.toString() + ")();";
}

function _hhOrigin(u) { var m = String(u || "").match(/^(https?:\/\/[^\/]+)/i); return m ? m[1] : ""; }
function _hhPost(url, body, ref) {
  if (typeof httpRequest !== "function") return null;
  try { return httpRequest(url, { method: "POST", headers: { "Content-Type": "application/json", Accept: "*/*", "User-Agent": HH3DSUB_UA, Referer: ref, Origin: _hhOrigin(url) }, body: JSON.stringify(body) }); } catch (e) { return null; }
}
function _hhAbsPlaylist(text, base) {
  var origin = _hhOrigin(base), lines = String(text || "").split(/\r?\n/);
  for (var i = 0; i < lines.length; i++) {
    var t = lines[i].trim(); if (!t) continue;
    function abs(u) { if (/^(https?:|data:|blob:)/i.test(u)) return u; if (u.indexOf("//") === 0) return "https:" + u; if (u.charAt(0) === "/") return origin + u; return base.substring(0, base.lastIndexOf("/") + 1) + u; }
    if (t.charAt(0) !== "#") lines[i] = abs(t);
    else lines[i] = lines[i].replace(/URI="([^"]+)"/g, function (_, u) { return 'URI="' + abs(u) + '"'; });
  }
  return lines.join("\n");
}
function _hhStreamcResolve(embedUrl) {
  try {
    var api = String(embedUrl).split("|")[0], ref = "https://embed.streamc.xyz/";
    var bootRes = _hhPost(api, { action: "bootstrap", referrer: ref, frame_origins: ["https://embed.streamc.xyz"], request_grant: true, playlist_format: "hls", pretty_url: true, path_chunks: true, bootstrap_format: "json" }, ref);
    if (!bootRes || Number(bootRes.status || bootRes.statusCode) !== 200) { _hhLog("streamc bootstrap fail", bootRes && bootRes.status); return null; }
    var boot = _hhJson(bootRes.body || "");
    if (!boot || !boot.bootstrap || boot.turnstileEnabled) { _hhLog("streamc bootstrap invalid/turnstile"); return null; }
    var requestApi = boot.api || api;
    var issueRes = _hhPost(requestApi, { action: "issue", bootstrap: boot.bootstrap, turnstile_response: "", playlist_format: "hls", pretty_url: true, path_chunks: true, frame_origins: ["https://embed.streamc.xyz"] }, ref);
    if (!issueRes || Number(issueRes.status || issueRes.statusCode) !== 200) { _hhLog("streamc issue fail", issueRes && issueRes.status); return null; }
    var issue = _hhJson(issueRes.body || ""); if (!issue || !issue.playlist) return null;
    var pl = httpRequest(issue.playlist, { method: "GET", headers: { Accept: "*/*", "User-Agent": HH3DSUB_UA, Referer: ref, Origin: _hhOrigin(requestApi) } });
    var body = pl && pl.body !== undefined ? String(pl.body) : "";
    if (!body || body.indexOf("#EXTM3U") !== 0) { _hhLog("streamc playlist invalid", pl && pl.status); return null; }
    body = _hhAbsPlaylist(body, issue.playlist);
    _hhLog("streamc direct OK", issue.playlist);
    return { url: issue.playlist, m3u8Content: body, baseUrl: issue.playlist, mimeType: "application/x-mpegURL", isEmbed: false, headers: { "User-Agent": HH3DSUB_UA, Referer: _hhOrigin(issue.playlist) + "/", Origin: _hhOrigin(issue.playlist), Accept: "*/*" }, subtitles: [] };
  } catch (e) { _hhLog("streamc exception", e && e.message || e); return null; }
}
var _hhEmbedVars = ["VIP2", "VIP1", "VIP3", "VIP4", "VIP5", "HYD", "HH1", "HH2", "DLM", "PRO", "TM1", "TM2", "LOT"];
function _hhPickVars(page) {
  var vars = {};
  _hhEmbedVars.forEach(function (n) {
    var m = String(page || "").match(new RegExp("var\\s+" + n + "\\s*=\\s*[\\\"']([^\\\"']*)", "i"));
    if (m && m[1]) vars[n] = m[1];
  });
  return vars;
}
function parseEmbedResponse(html, url) {
  var page = String(url || "").split("|")[0], s = String(html || "");
  if (s.length < 500 && page) s = _hhReq(page);
  try {
    var vars = _hhPickVars(s);
    var target = vars.VIP2 || vars.HYD || vars.HH1 || vars.VIP1 || vars.VIP3 || "";
    if (target && target !== page) {
      _hhLog("embed vars", target);
      if (/streamc\.xyz/i.test(target)) {
        var direct = _hhStreamcResolve(target);
        if (direct) return JSON.stringify(direct);
      }
    }
  } catch (e) {}
  var m = s.replace(/\\\//g, "/").match(/(https?:[^\s"'\\<>]+?\.(?:m3u8|mp4)(?:[?#][^\s"'\\<>]*)?)/i);
  if (m) {
    var u = m[1].replace(/&amp;/g, "&");
    _hhLog("embed found", u.slice(0, 120));
    return JSON.stringify({ url: u, isEmbed: false, mimeType: /\.mp4/i.test(u) ? "video/mp4" : "application/x-mpegURL", headers: {
      Referer: page || HH3DSUB_BASE + "/", Origin: _hhOrigin(page || HH3DSUB_BASE), "User-Agent": HH3DSUB_UA
    }, subtitles: [] });
  }
  _hhLog("embed unresolved", page);
  return JSON.stringify({ url: page, isEmbed: true, mimeType: "text/html", headers: {
    Referer: HH3DSUB_BASE + "/", Origin: _hhOrigin(page), "User-Agent": HH3DSUB_UA
  }, subtitles: [] });
}
