/*
 * AniStream movie plugin
 * Native-first resolver based on the Nuvio AniStream provider.
 * Subtitle tracks are intentionally returned only outside WebView; WebView's
 * subtitle engine owns subtitle loading and translation.
 */
var iddomain = "anistream";
var BASEURL = "https://anistream.one";
var GRAPHQL = "https://graphql.animex.one/graphql";
var REST = "https://api.anistream.one/rest/api";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/157.0.0.0 Safari/537.36";

function _s(v) { return v == null ? "" : String(v); }
function _j(v, d) { try { return typeof v === "string" ? JSON.parse(v) : (v || d); } catch(e) { return d; } }
function _request(method, url, body, customHeaders) {
  if (typeof httpRequest !== "function") {
    console.log("[AniStream] httpRequest is not defined");
    return "";
  }
  try {
    var headers = {
      "User-Agent": UA,
      "Accept": "application/json, text/plain, */*",
      "Referer": "https://anistream.one/",
      "X-VAX-YB": "deo_co_gi_de_coi"
    };
    if (customHeaders && typeof customHeaders === "object") {
      for (var k in customHeaders) {
        if (customHeaders.hasOwnProperty(k)) headers[k] = customHeaders[k];
      }
    }
    var r = httpRequest(url, { method: method || "GET", headers: headers, body: body || null });
    var ok = r && (r.isSuccessful || r.status >= 200 && r.status < 300);
    console.log("[AniStream] " + (method || "GET") + " " + url.slice(0, 80) + " → status=" + (r ? r.status : "null") + " ok=" + ok);
    return ok ? _s(r.body) : "";
  } catch(e) {
    console.log("[AniStream] httpRequest exception: " + e.message);
    return "";
  }
}
function _gql(query) {
  var raw = _request("POST", GRAPHQL, JSON.stringify({ query: query }), {
    "Content-Type": "application/json"
  });
  var j = _j(raw, {});
  return j && j.data ? j.data : null;
}
function _id(raw) {
  raw = _s(raw).trim();
  var m = raw.match(/^([a-z]+):(.*)$/i);
  if (!m) return { kind: "anilist", value: raw };
  var k = m[1].toLowerCase();
  if (k === "ani" || k === "anime") k = "anilist";
  if (k === "myanimelist") k = "mal";
  return { kind: k, value: m[2] };
}
function _nodeArg(x) {
  var n = _id(x), v = n.value;
  if (n.kind === "anilist" && !/^\d+$/.test(v)) return 'id:"' + v.replace(/"/g, "") + '"';
  if (/^tt\d+$/i.test(v)) return 'imdbId:"' + v + '"';
  if (n.kind === "mal") return "malId:" + Number(v);
  if (n.kind === "kitsu") return "kitsuId:" + Number(v);
  if (n.kind === "tmdb") return 'tmdbId:"' + v.replace(/"/g, "") + '"';
  if (n.kind === "imdb") return 'imdbId:"' + (/^tt/i.test(v) ? v : "tt" + v) + '"';
  return "anilistId:" + Number(v);
}
function _resolve(raw) {
  if (!raw) return null;
  var d = _gql("query{anime(" + _nodeArg(raw) + "){id titleRomaji titleEnglish format episodeCount anilistId malId tmdbId imdbId}}");
  return d && d.anime ? d.anime : null;
}
function _episodeUrl(nodeId, ep, type, provider) {
  return REST + "/sources?id=" + encodeURIComponent(nodeId) + "&epNum=" + ep +
    "&type=" + type + (provider ? "&providerId=" + encodeURIComponent(provider) : "");
}
function getManifest() {
  return JSON.stringify({ id: "anistream", name: "AniStream [ANIME]", version: "1.1",
    description: "Anime provider AniStream", baseUrl: BASEURL,
    iconUrl: "https://vaxplugins.alokillgtv05.workers.dev/img/icon2/anistream.png",
    playerType: "exoplayer", type: "ANIME", isEnabled: true, isAdult: false,
    adblock: true, subtitleCat: false });
}
function getHomeSections() { return JSON.stringify([
  { slug: "anistream_catalog", title: "Anime mới", type: "Grid" },
  { slug: "anistream_catalog", title: "Anime nổi bật", type: "Horizontal" }
]); }
function getLISTmenu() { return JSON.stringify([{ link: "anistream_catalog", name: "Anime mới" }]); }
function getPrimaryCategories() { return JSON.stringify([{ slug: "anistream_catalog", title: "Anime mới", type: "Grid" }]); }
function getFilterConfig() { return JSON.stringify({ category: [{ slug: "anistream_catalog", title: "Anime mới" }] }); }
function getUrlList(slug, filtersJson) {
  var page = Number((_s(filtersJson).match(/page[^0-9]*(\d+)/i) || [])[1] || 1);
  var offset = (page - 1) * 24;
  var q = 'query{catalogAnime(limit:24,offset:' + offset + '){items{id anilistId malId kitsuId tmdbId imdbId titleRomaji titleEnglish coverImage backdropUrl description episodeCount status format seasonYear} totalPages currentPage}}';
  var u = GRAPHQL + "?query=" + encodeURIComponent(q) + "|Referer=https://anistream.one/&User-Agent=" + encodeURIComponent(UA);
  console.log("[AniStream] getUrlList page=" + page);
  return u;
}
function getUrlSearch(keyword, filtersJson) {
  var page = Number((_s(filtersJson).match(/page[^0-9]*(\d+)/i) || [])[1] || 1);
  var offset = (page - 1) * 24;
  var word = _s(keyword).replace(/"/g, "\\\"");
  var q = 'query{searchAnime(query:"' + word + '",limit:24,offset:' + offset + '){items{id anilistId malId kitsuId tmdbId imdbId titleRomaji titleEnglish coverImage backdropUrl description episodeCount status format seasonYear} totalPages currentPage}}';
  var u = GRAPHQL + "?query=" + encodeURIComponent(q) + "|Referer=https://anistream.one/&User-Agent=" + encodeURIComponent(UA);
  console.log("[AniStream] getUrlSearch kw=" + keyword + " page=" + page);
  return u;
}
function _nodeItem(n) {
  var cover = n.coverImage || {}, poster = "";
  if (typeof cover === "string") {
    poster = cover;
  } else if (typeof cover === "object") {
    poster = cover.extraLarge || cover.large || cover.medium || "";
  }
  return { id: _s(n.id), title: n.titleEnglish || n.titleRomaji || "Anime", originName: n.titleRomaji || "",
    posterUrl: poster, backdropUrl: n.backdropUrl || poster, description: n.description || "",
    year: n.seasonYear || "", quality: n.format || "", episode_current: n.episodeCount ? "Tập " + n.episodeCount : "",
    lang: n.status || "", datasend: JSON.stringify({ id: n.id, anilistId: n.anilistId, malId: n.malId,
      kitsuId: n.kitsuId, tmdbId: n.tmdbId, imdbId: n.imdbId, title: n.titleEnglish || n.titleRomaji,
      posterUrl: poster, episodeCount: n.episodeCount || 1 }) };
}
function parseListResponse(raw, url) {
  try {
    var j = _j(raw, {});
    var data = j && j.data ? j.data : null;
    var container = data && (data.catalogAnime || data.searchAnime);
    var items = container && Array.isArray(container.items) ? container.items : [];
    var totalPages = container && container.totalPages || 1;
    var currentPage = container && container.currentPage || 1;

    // Fallback: nếu raw từ bên ngoài rỗng thì gọi httpRequest nội bộ
    if (!items.length) {
      console.log("[AniStream] raw list rỗng → fallback query nội bộ");
      var searchWord = (_s(url).match(/query=query\{searchAnime\(query:"([^"]+)"/) || [])[1];
      if (searchWord) {
        var r = _gql('query{searchAnime(query:"' + searchWord + '",limit:24,offset:0){items{id anilistId malId kitsuId tmdbId imdbId titleRomaji titleEnglish coverImage backdropUrl description episodeCount status format seasonYear} totalPages currentPage}}');
        container = r && r.searchAnime;
      } else {
        var r = _gql('query{catalogAnime(limit:24,offset:0){items{id anilistId malId kitsuId tmdbId imdbId titleRomaji titleEnglish coverImage backdropUrl description episodeCount status format seasonYear} totalPages currentPage}}');
        container = r && r.catalogAnime;
      }
      items = container && Array.isArray(container.items) ? container.items : [];
      totalPages = container && container.totalPages || 1;
      currentPage = container && container.currentPage || 1;
    }

    console.log("[AniStream] parseListResponse items=" + items.length + " pages=" + totalPages);
    return JSON.stringify({
      items: items.map(_nodeItem),
      pagination: { currentPage: currentPage, totalPages: totalPages }
    });
  } catch(e) {
    console.log("[AniStream] parseListResponse err: " + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}
function parseSearchResponse(raw, url) { return parseListResponse(raw, url); }
function _b64(str) {
  if (typeof BASE64 !== "undefined" && BASE64.encode) return BASE64.encode(str);
  if (typeof btoa === "function") {
    try { return btoa(unescape(encodeURIComponent(str))); } catch(e) {}
  }
  return "";
}

function _fetchSubtitles(title, episode, existingTracks) {
  var list = [];
  var seen = {};

  function addSub(url, lang, mime) {
    if (!url || seen[url]) return;
    seen[url] = true;
    list.push({
      url: url,
      lang: lang || "Vietsub",
      mimeType: mime || "text/vtt"
    });
  }

  // 1. Thêm các track phụ đề gốc từ nguồn AniStream (nếu có)
  if (Array.isArray(existingTracks)) {
    existingTracks.forEach(function(t) {
      if (!t || !t.url) return;
      var lang = t.lang || t.label || "Subtitle";
      // Nếu là tiếng Anh và chưa có Vietsub, dịch tự động qua Cloudflare worker dịch như NovaHD
      if (/english|eng/i.test(lang) && !/viet/i.test(lang)) {
        var enc = _b64(t.url);
        if (enc) {
          addSub("https://trans.alokillgtv02.workers.dev/?sub_url=" + enc + "&sl=auto&tl=vi&cache=false", "[AI] Vietsub", "text/vtt");
        }
      }
      addSub(t.url, lang, "text/vtt");
    });
  }

  // 2. Tự động lấy kho phụ đề Vietsub từ worker getsubtitle (giống NovaHD)
  if (title) {
    var subWorkerUrl = "https://getsubtitle.alokillgtv.workers.dev/?title=" + encodeURIComponent(title) + "&episode=" + (episode || 1);
    console.log("[AniStream] Lấy sub worker: " + subWorkerUrl);
    var rawSubs = _request("GET", subWorkerUrl);
    var parsedSubs = _j(rawSubs, []);
    var subArr = Array.isArray(parsedSubs) ? parsedSubs : (parsedSubs.subtitles || parsedSubs.subs || []);

    if (Array.isArray(subArr) && subArr.length) {
      console.log("[AniStream] getsubtitle trả về " + subArr.length + " phụ đề");
      subArr.forEach(function(item) {
        var subUrl = item.url || item.file || item.src || "";
        if (!subUrl) return;
        var sname = item.name || item.label || item.lang || "Vietsub";
        var mime = item.mimetype || item.mimeType || (/\.vtt(?:\?|$)/i.test(subUrl) ? "text/vtt" : "application/x-subrip");

        // Dịch phụ đề tiếng Anh sang tiếng Việt nếu cần
        if (/english|eng/i.test(sname) && !/viet/i.test(sname)) {
          var enc = _b64(subUrl);
          if (enc) {
            subUrl = "https://trans.alokillgtv02.workers.dev/?sub_url=" + enc + "&sl=auto&tl=vi&cache=false";
            sname = "[AI] Vietsub";
            mime = "text/vtt";
          }
        }
        addSub(subUrl, sname, mime);
      });
    }
  }

  // 3. Sắp xếp thứ tự ưu tiên chuẩn NovaHD: Vietsub người dịch > SubSense > AI Vietsub > English
  function getPri(name) {
    var s = String(name || "").toUpperCase();
    if (s.indexOf("VAX") > -1 && s.indexOf("ENGLISH") === -1) return 1;
    if (s.indexOf("WYZIE") > -1 && s.indexOf("ENGLISH") === -1) return 2;
    if ((s.indexOf("OPENSUB") > -1 || s.indexOf("SUBSENSE") > -1 || s.indexOf("NGƯỜI") > -1)
        && s.indexOf("AI") === -1 && s.indexOf("ENGLISH") === -1) return 3;
    if (s.indexOf("VIET") > -1 && s.indexOf("AI") === -1) return 3;
    if (s.indexOf("AI") > -1) return 4;
    if (s.indexOf("ENGLISH") > -1 || s.indexOf("ENG") > -1) return 5;
    return 6;
  }
  list.sort(function(a, b) { return getPri(a.lang) - getPri(b.lang); });
  console.log("[AniStream] Tổng phụ đề đã nạp: " + list.length);
  return list;
}

function getUrlDetail(slug, datasend) {
  var s = _s(slug).trim();
  // Nếu là tập phim (URL sources đã được tạo sẵn), trả lại URL kèm Pipe Header để Native fetch
  if (/^https?:\/\/api\.anistream\.one\/rest\/api\/sources/i.test(s)) {
    console.log("[AniStream] getUrlDetail episode source: " + s);
    return s + "|Referer=https://anistream.one/&User-Agent=" + encodeURIComponent(UA);
  }

  var d = _j(datasend, {}), raw = d.anilistId || d.malId || d.kitsuId || d.tmdbId || d.imdbId || d.id || slug;
  console.log("[AniStream] getUrlDetail id=" + _s(raw));
  var node = _resolve(raw);
  if (!node || !node.id) return JSON.stringify({ id: _s(slug), title: "AniStream", servers: [] });
  var count = Number(node.episodeCount) || 1, eps = [];
  var animeTitle = node.titleEnglish || node.titleRomaji || "Anime";
  var serverData = _j(_request("GET", REST + "/servers?id=" + encodeURIComponent(node.id) + "&epNum=1"), {});
  var provider = serverData.subProviders && serverData.subProviders[0];
  if (!provider || !provider.id) provider = serverData.dubProviders && serverData.dubProviders[0];
  for (var i = 1; i <= count; i++) {
    var sourceUrl = provider && provider.id ? _episodeUrl(node.id, i, "sub", provider.id) : "";
    eps.push({ id: sourceUrl, name: "Tập " + i, slug: "ep-" + i,
      datasend: JSON.stringify({ nodeId: node.id, episode: i, providerId: provider && provider.id || "", title: animeTitle }) });
  }
  return JSON.stringify({ id: _s(slug), title: node.titleRomaji || node.titleEnglish || "AniStream",
    episode_current: "Tập " + count, servers: [{ name: "AniStream", episodes: eps }] });
}
function parseMovieDetail(raw, url) { return _s(raw); }
function parseDetailResponse(raw, url, datasend) {
  var data = _j(raw, {});
  // Fallback: nếu raw từ OkHttp rỗng hoặc không có sources, tự fetch lại bằng httpRequest nội bộ
  if (!data || !data.sources || !data.sources.length) {
    console.log("[AniStream] parseDetailResponse raw rỗng → fallback fetch nội bộ: " + _s(url));
    var cleanUrl = _s(url).split("|")[0];
    if (/^https?:\/\//i.test(cleanUrl)) {
      data = _j(_request("GET", cleanUrl), {});
    }
  }

  var source = data.sources && data.sources[0];
  if (!source || !source.url) {
    console.log("[AniStream] Không tìm thấy source trong: " + _s(raw).slice(0, 150));
    return JSON.stringify({ url: "", mimeType: "", isEmbed: false, headers: {}, subtitles: [] });
  }

  var cleanEpUrl = _s(url).split("|")[0];
  var epMatch = cleanEpUrl.match(/[?&]epNum=(\d+)/i);
  var episodeNum = epMatch ? parseInt(epMatch[1], 10) : 1;
  var idMatch = cleanEpUrl.match(/[?&]id=([^&]+)/i);
  var animeId = idMatch ? decodeURIComponent(idMatch[1]) : "";

  // Tên anime từ datasend hoặc suy từ id
  var d = _j(datasend, {});
  var animeTitle = d.title || (animeId ? animeId.replace(/-[a-z0-9]+$/i, "").replace(/-/g, " ") : "");

  // Lấy phụ đề: bao gồm tracks gốc, getsubtitle worker và dịch tự động
  var subtitles = _fetchSubtitles(animeTitle, episodeNum, data.tracks);

  var headers = data.headers || { "User-Agent": UA, "Referer": "https://anistream.one/" };
  console.log("[AniStream] parseDetailResponse thành công stream=" + source.url.slice(0, 100) + " subs=" + subtitles.length);

  return JSON.stringify({
    url: source.url,
    mimeType: /\.mp4(?:[?#]|$)/i.test(source.url) ? "video/mp4" : "application/x-mpegURL",
    isEmbed: false,
    headers: headers,
    subtitles: subtitles
  });
}
function parseEmbedResponse(raw) { return parseDetailResponse(raw, ""); }
function getStreamLink(id, datasend) {
  var rawId = _s(id).trim();
  if (/^https?:\/\/api\.anistream\.one\/rest\/api\/sources/i.test(rawId)) {
    var cleanSrcUrl = rawId.split("|")[0];
    var body = _request("GET", cleanSrcUrl);
    return parseDetailResponse(body, rawId, datasend);
  }
  var m = rawId.match(/^anistream:\/\/([^/]+)\/(\d+)/i);
  if (!m) return JSON.stringify({ url: "", mimeType: "", isEmbed: false, subtitles: [] });
  var nodeId = m[1], ep = Number(m[2]) || 1;
  console.log("[AniStream] getStreamLink node=" + nodeId + " ep=" + ep);
  var servers = _j(_request("GET", REST + "/servers?id=" + encodeURIComponent(nodeId) + "&epNum=" + ep), {});
  var lists = [{ a: servers.subProviders || [], t: "sub" }, { a: servers.dubProviders || [], t: "dub" }];
  for (var x = 0; x < lists.length; x++) {
    for (var y = 0; y < lists[x].a.length; y++) {
      var p = lists[x].a[y]; if (!p || !p.id) continue;
      var src = _j(_request("GET", _episodeUrl(nodeId, ep, lists[x].t, p.id)), {});
      var item = src.sources && src.sources[0];
      if (item && item.url) {
        console.log("[AniStream] source provider=" + p.id + " url=" + item.url.slice(0, 120));
        var subs = _fetchSubtitles(nodeId.replace(/-[a-z0-9]+$/i, "").replace(/-/g, " "), ep, src.tracks);
        return JSON.stringify({ url: item.url,
          mimeType: /\.mp4(?:[?#]|$)/i.test(item.url) ? "video/mp4" : "application/x-mpegURL",
          isEmbed: false, headers: src.headers || { "User-Agent": UA, "Referer": "https://anistream.one/" },
          subtitles: subs });
      }
    }
  }
  return JSON.stringify({ url: "", mimeType: "", isEmbed: false, subtitles: [] });
}
