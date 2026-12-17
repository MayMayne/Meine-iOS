var iddomain = "tv360";
var BASEURL = "https://tv360.vn";
var HOME_API = BASEURL + "/public/v1/live/get-detail-category?id=-2&offset=0&limit=100";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

function log(msg) {
  try { console.log("[TV360] " + msg); } catch (e) {}
}

function getManifest() {
  return JSON.stringify({
    "id": "tv360",
    "name": "TV360",
    "version": "1.1.1",
    "author": "Alokillgtv",
    "description": "Xem các kênh truyền hình trực tiếp TV360 (chỉ kênh DRM-free, direct-only).",
    "baseUrl": BASEURL,
    "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/tv/img/vaxtv_1.jpg?v=7",
    "isEnabled": true,
    "isAdult": false,
    "debug": true,
    "backgroundWebView": true,
    "adblock": true,
    "layoutType": "HORIZONTAL",
    "type": "IPTV",
    "subtitleCat": false,
    "playerType": "auto"
  });
}

function getHomeSections() {
  return JSON.stringify([
    { "slug": "__home__", "title": "Kênh Truyền Hình", "type": "Grid" }
  ]);
}

function getLISTmenu() {
  return JSON.stringify([{ "link": "__home__", "name": "Kênh Truyền Hình" }]);
}

function getUrlList(slug, filtersJson) {
  if (slug && String(slug).indexOf("http") === 0) return slug;
  return HOME_API;
}

function getUrlSearch(keyword, filtersJson) {
  return HOME_API + "&keyword=" + encodeURIComponent(keyword || "");
}

function getUrlDetail(slug) {
  if (!slug) return "";
  slug = String(slug);
  if (slug.indexOf("http") !== 0) {
    return channelUrl(slug, slug);
  }
  var ch = getParam(slug, "ch");
  var name = getSlugFromUrl(slug);
  if (!ch) return slug;
  return channelUrl(ch, name);
}

function channelUrl(id, slug) {
  if (!id) return "";
  return BASEURL + "/tv/" + encodeURIComponent(slug || id) + "?ch=" + encodeURIComponent(id) + "&c=-2";
}

function getParam(url, name) {
  try {
    var m = String(url || "").match(new RegExp("[?&]" + name + "=([^&#]+)"));
    return m ? decodeURIComponent(m[1]) : "";
  } catch (e) { return ""; }
}

function getSlugFromUrl(url) {
  try {
    var m = String(url || "").match(/\/tv\/([^/?#]+)/i);
    return m ? decodeURIComponent(m[1]) : "";
  } catch (e) { return ""; }
}

function channelItem(d) {
  if (!d || !d.id) return null;
  if (!d.coverImage && !d.horizontalImage && !d.publishedTime) return null;
  var free = (d.isFree === 1 || d.isFree === true || Number(d.price || 0) === 0);
  if (!free) return null;
  if (Number(d.isDrm || 0) !== 0) return null;
  var title = d.name || d.description || ("Kênh " + d.id);
  var img = d.horizontalImage || d.coverImage || d.programImage || "";
  return {
    id: channelUrl(d.id, d.slug),
    title: title,
    quality: d.isDrm ? "DRM" : "HD",
    episode_current: "LIVE",
    posterUrl: img,
    backdropUrl: img,
    year: "",
    lang: d.isFree ? "Miễn phí" : ""
  };
}

function parseListResponse(html, url) {
  try {
    var json = JSON.parse(html);
    var sections = (json && json.data) || [];
    var items = [], seen = {};
    sections.forEach(function (sec) {
      if (!sec) return;
      var add = function (d) {
        var it = channelItem(d);
        if (!it || seen[it.id]) return;
        seen[it.id] = 1;
        items.push(it);
      };
      if (sec.contentPlaying && sec.contentPlaying.detail) add(sec.contentPlaying.detail);
      if (Array.isArray(sec.content)) sec.content.forEach(function (d) {
        if (d && d.type === "CATEGORY") return;
        add(d);
      });
      if (Array.isArray(sec.items)) sec.items.forEach(add);
    });
    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: 1 }
    });
  } catch (e) {
    log("parseListResponse err " + (e && e.message ? e.message : e));
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function normalize(s) {
  var v = String(s || "").toLowerCase();
  try { v = v.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/g, "d"); } catch (e) {}
  return v;
}

function parseSearchResponse(html, url) {
  try {
    var kw = "";
    kw = getParam(url, "keyword");
    var parsed = JSON.parse(parseListResponse(html, url));
    if (!kw) return JSON.stringify(parsed);
    var nkw = normalize(kw);
    parsed.items = parsed.items.filter(function (it) {
      return normalize(it.title).indexOf(nkw) > -1;
    });
    return JSON.stringify(parsed);
  } catch (e) {
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseMovieDetail(html, url) {
  var ch = getParam(url, "ch"), slug = getParam(url, "slug") || getSlugFromUrl(url);
  try {
    var json = JSON.parse(html);
    var d = json && json.data && json.data.detail;
    if (d && d.id) {
      var page = channelUrl(d.id, d.slug);
      return JSON.stringify({
        id: page,
        title: d.name || "TV360",
        posterUrl: d.horizontalImage || d.coverImage || "",
        backdropUrl: d.horizontalImage || d.coverImage || "",
        description: d.description || "",
        quality: d.isDrm ? "DRM" : "HD",
        status: d.isFree ? "Miễn phí" : "LIVE",
        category: "Truyền hình",
        episode_current: "LIVE",
        servers: [{ name: "TV360", episodes: [{ id: page, name: "Xem trực tiếp", slug: "live-" + d.id }] }]
      });
    }
  } catch (e) {}
  if (!ch) return JSON.stringify({ id: url || "error", title: "TV360", servers: [] });
  var pageUrl = channelUrl(ch, slug);
  var title = slug || ("Kênh " + ch);
  try {
    var t = String(html || "").match(/<title[^>]*>([^<]+)<\/title>/i);
    if (t && t[1]) title = t[1].replace(/\s*[|-]\s*TV360.*$/i, "").trim();
  } catch (e) {}
  return JSON.stringify({
    id: pageUrl,
    title: title,
    posterUrl: "",
    backdropUrl: "",
    description: "",
    quality: "HD",
    status: "LIVE",
    category: "Truyền hình",
    episode_current: "LIVE",
    servers: [{ name: "TV360", episodes: [{ id: pageUrl, name: "Xem trực tiếp", slug: "live-" + ch }] }]
  });
}

function findStreamUrl(obj, depth) {
  if (!obj || depth > 6) return "";
  if (typeof obj === "string") {
    return /\.(m3u8|mpd|mp4)(\?|$)|\/(hls|dash)\//i.test(obj) && obj.indexOf("http") === 0 ? obj : "";
  }
  if (typeof obj !== "object") return "";
  for (var k in obj) {
    if (!Object.prototype.hasOwnProperty.call(obj, k)) continue;
    var v = findStreamUrl(obj[k], depth + 1);
    if (v) return v;
  }
  return "";
}

function getDirectLink(ch, slug, pageUrl) {
  try {
    var t = Math.floor(Date.now() / 1000);
    var q = "id=" + encodeURIComponent(ch) + "&type=LIVE&childId=0&mod=0&t=" + t +
      "&secured=true&usingMainZone=true";
    var api = BASEURL + "/public/v1/composite/get-link?" + q;
    var did = "web_" + Date.now().toString(36) + "_" + Math.floor(Math.random() * 1e9).toString(36);
    var sid = "web_" + Date.now().toString(36) + "_" + Math.floor(Math.random() * 1e9).toString(36);
    var res = httpRequest(api, {
      method: "GET",
      headers: {
        "User-Agent": UA,
        "Accept": "application/json, text/plain, */*",
        "Referer": pageUrl,
        "Origin": BASEURL,
        "lang": "vi",
        "osapptype": "web",
        "osappversion": "2.0.0",
        "requestid": "web_" + t + "_" + ch,
        "deviceid": did,
        "sessionid": sid,
        "devicetype": "Chrome",
        "devicename": "Chrome",
        "resolution": "1920x1080"
      }
    });
    if (res && res.isSuccessful) {
      var j = JSON.parse(res.body || "{}");
      var u = findStreamUrl(j && (j.data || j), 0);
      if (u) return u;
    }
  } catch (e) {}
  // Fallback: live TV360/VN channels index (already verified live HTTP 200 M3U8)
  try {
    var chRes = httpRequest("https://vaxplugins.alokillgtv05.workers.dev/tv/data/channels.json", {
      method: "GET",
      headers: { "User-Agent": UA, "Accept": "application/json" }
    });
    if (chRes && chRes.isSuccessful && chRes.body) {
      var chJson = JSON.parse(chRes.body);
      var list = chJson && chJson.channels ? chJson.channels : (Array.isArray(chJson) ? chJson : []);
      var effSlug = slug;
      if ((!effSlug || /^\d+$/.test(effSlug)) && ch) {
        try {
          var hRes = httpRequest(HOME_API, { method: "GET", headers: { "User-Agent": UA, "Referer": BASEURL + "/tv" } });
          if (hRes && hRes.isSuccessful && hRes.body) {
            var hj = JSON.parse(hRes.body);
            (hj.data || []).forEach(function (sec) {
              var pool = [];
              if (sec.contentPlaying && sec.contentPlaying.detail) pool.push(sec.contentPlaying.detail);
              if (Array.isArray(sec.content)) pool = pool.concat(sec.content);
              pool.forEach(function (d) {
                if (d && String(d.id) === String(ch)) effSlug = d.slug || d.name || effSlug;
              });
            });
          }
        } catch (eLookup) {}
      }
      var normSlug = normalize(effSlug).replace(/-/g, "");
      var candidates = [];
      var seenCand = {};
      for (var pass = 0; pass < 2; pass++) {
        for (var i = 0; i < list.length; i++) {
          var row = list[i];
          if (!row) continue;
          var rId = normalize(row.tvgId || row.id || "").replace(/[^a-z0-9]/g, "");
          var rName = normalize(row.name || "").replace(/[^a-z0-9]/g, "");
          var srvs = row.servers || row.sources || row.urls || [];
          var matched = pass === 0 ? (normSlug && (rId === normSlug || rName === normSlug || (rId && normSlug.indexOf(rId) === 0) || (rName && rName.indexOf(normSlug) === 0))) : /tv360\.vn/i.test(JSON.stringify(srvs));
          if (!matched) continue;
          for (var si = 0; si < srvs.length; si++) {
            var item = srvs[si];
            var su = typeof item === "string" ? item : (item && item.url);
            if (su && /^https?:\/\//i.test(su) && !/shaka\.html|play\.json|\.mpd/i.test(su) && !seenCand[su]) {
              seenCand[su] = true;
              candidates.push(su);
              if (candidates.length >= 6) break;
            }
          }
          if (candidates.length >= 6) break;
        }
        if (candidates.length > 0) break;
      }
      if (candidates.length > 0) return { url: candidates[0], mirrors: candidates.slice(1) };
    }
  } catch (e2) {}
  // Secondary fallback: live verified Meine IPTV M3U
  try {
    var m3Res = httpRequest("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/iptv.m3u", {
      method: "GET",
      headers: { "User-Agent": UA }
    });
    if (m3Res && m3Res.isSuccessful && m3Res.body) {
      var lines = String(m3Res.body).split(/\r?\n/);
      var want = normalize(slug).replace(/[^a-z0-9]/g, "");
      for (var li = 0; li < lines.length - 1; li++) {
        if (lines[li].indexOf("#EXTINF") === 0) {
          var meta = normalize(lines[li]).replace(/[^a-z0-9]/g, "");
          var cand = String(lines[li + 1] || "").trim();
          if (cand && /^https?:\/\//i.test(cand) && (!want || /^\d+$/.test(want) || meta.indexOf(want) !== -1)) {
            return cand;
          }
        }
      }
    }
  } catch (e3) {}
  return "";
}

function getStreamLink(url, datasend) {
  return parseDetailResponse("", url || "");
}

function parseDetailResponse(html, url) {
  try {
    var page = String(url || "");
    var ch = getParam(page, "ch");
    var slug = getParam(page, "slug") || getSlugFromUrl(page);
    if (!ch && slug) {
      try {
        var res = httpRequest(HOME_API, { method: "GET", headers: { "User-Agent": UA, "Referer": BASEURL + "/tv" } });
        if (res && res.isSuccessful) {
          var j = JSON.parse(res.body), found = null;
          (j.data || []).forEach(function (sec) {
            if (found) return;
            var pool = [];
            if (sec.contentPlaying && sec.contentPlaying.detail) pool.push(sec.contentPlaying.detail);
            if (Array.isArray(sec.content)) pool = pool.concat(sec.content);
            pool.forEach(function (d) { if (!found && d && d.slug === slug) found = d; });
          });
          if (found) ch = found.id;
        }
      } catch (e) {}
    }
    if (!ch) return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
    var liveUrl = channelUrl(ch, slug);
    var resolved = getDirectLink(ch, slug, liveUrl);
    var direct = typeof resolved === "string" ? resolved : (resolved && resolved.url ? resolved.url : "");
    var mirrors = (resolved && Array.isArray(resolved.mirrors)) ? resolved.mirrors : [];
    if (!direct) {
      log("NO DIRECT #" + ch);
      return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
    }
    log("direct OK #" + ch + " " + direct.slice(0, 100));
    var isTv360Host = /tv360\.vn/i.test(direct);
    var out = {
      url: direct,
      mimeType: /\.mpd(\?|$)/i.test(direct) ? "application/dash+xml" : "application/x-mpegURL",
      isEmbed: false,
      headers: isTv360Host ? {
        "User-Agent": UA,
        "Referer": liveUrl,
        "Origin": BASEURL
      } : {
        "User-Agent": UA
      },
      subtitles: []
    };
    if (mirrors.length > 0) out.mirrors = mirrors;
    return JSON.stringify(out);
  } catch (e) {
    return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
  }
}

function parseEmbedResponse(html, url) {
  return parseDetailResponse(html, url);
}

function parseCategoriesResponse() { return JSON.stringify([]); }
function parseCountriesResponse() { return JSON.stringify([]); }
function parseYearsResponse() { return JSON.stringify([]); }
