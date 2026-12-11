// =============================================================================
// ASUPNIMER [ANIME] — Plugin VAX Player
// Nguồn: Blogger feed (asup.autos / asupnimer.com)
//   - Danh sách / thể loại / tìm kiếm: /feeds/posts/default?alt=json
//   - Chi tiết + tập: block [id]...[/id] trong nội dung post
//   - Stream: chủ yếu YouTube (bản thuyết minh sẵn) + archive.org (audio dub)
// Resolver YouTube dùng chung (Plugins/movie/yt_resolver.js như thieunhi).
// =============================================================================

var BASEURL = "https://www.asup.autos";
var FALLBACK_BASEURL = "https://www.asupnimer.com";
var PAGE = 24;
var LOG = "[ASUP]";

var YT_RESOLVER_URL = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/yt_resolver.js";

function log(m) { try { console.log(LOG + " " + m); } catch (e) {} }
function logErr(m) { try { console.warn(LOG + " " + m); } catch (e) {} }

// =============================================================================
// MANIFEST
// =============================================================================
function getManifest() {
  return JSON.stringify({
    id: "asupnimer",
    name: "Asupnimer [ANIME]",
    version: "1.0.1",
    author: "alokillgtv",
    description: "Nguồn anime thuyết minh, độc đáo.",
    baseUrl: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/asupnimer.png",
    imageReferer: BASEURL + "/",
    isEnabled: true,
    isAdult: false,
    adblock: true,
    type: "ANIME",
    layoutType: "HORIZONTAL",
    playerType: "exoplayer",
    subtitleCat: false,
    debug: true
  });
}

// =============================================================================
// HTTP HELPERS
// =============================================================================
function httpGet(url) {
  try {
    if (typeof httpRequest !== "function") return "";
    var res = httpRequest(url, {
      method: "GET",
      headers: {
        "Accept": "application/json,text/html,*/*",
        "User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124.0.0.0 Mobile Safari/537.36"
      }
    });
    if (!res) return "";
    if (res.isSuccessful !== undefined) return res.isSuccessful ? String(res.body || "") : "";
    return String(res.body !== undefined ? res.body : res);
  } catch (e) { logErr("httpGet " + (e.message || e)); return ""; }
}

function safeJson(s) {
  try { return JSON.parse(String(s || "")); } catch (e) { return null; }
}

// =============================================================================
// YOUTUBE RESOLVER (nạp rời, cache phiên)
// =============================================================================
var _ytApi = null;
var _ytApiFailed = false;

function ytApi() {
  if (_ytApi) return _ytApi;
  if (_ytApiFailed) return null;
  var code = httpGet(YT_RESOLVER_URL);
  if (code && code.length > 5000) {
    try {
      var factory = new Function(code);
      var api = factory();
      if (api && typeof api.resolve === "function") {
        _ytApi = api;
        log("yt resolver loaded " + Math.round(code.length / 1024) + "KB");
        return _ytApi;
      }
    } catch (e) {
      logErr("yt resolver eval fail: " + (e.message || e));
      try {
        eval(code);
        if (typeof ytvipResolve === "function") {
          _ytApi = { resolve: ytvipResolve, playUrl: ytvipPlayUrl, videoId: ytvipVideoId, embed: ytvipEmbedSpec };
          log("yt resolver eval fallback OK");
          return _ytApi;
        }
      } catch (e2) { logErr("yt resolver eval fallback fail: " + (e2.message || e2)); }
    }
  }
  _ytApiFailed = true;
  logErr("yt resolver KHÔNG nạp được");
  return null;
}

function ytVideoId(s) {
  s = String(s || "");
  var m = s.match(/(?:youtu\.be\/|watch\?v=|embed\/|shorts\/|live\/)([A-Za-z0-9_-]{11})/i);
  if (m) return m[1];
  m = s.match(/[?&]v=([A-Za-z0-9_-]{11})/i);
  if (m) return m[1];
  m = s.match(/^([A-Za-z0-9_-]{11})$/);
  return m ? m[1] : "";
}

function ytEmbedUrl(vid) {
  return "https://www.youtube-nocookie.com/embed/" + vid +
    "?autoplay=1&rel=0&playsinline=1&modestbranding=1";
}

// =============================================================================
// MENU / CATEGORIES
// =============================================================================
var MANGA_GENRES = [
  { name: "Anime Mới", label: "anime-moi" },
  { name: "Anime Hot", label: "anime-hot" },
  { name: "Anime Sery", label: "anime-seri" },
  { name: "Hành Động", label: "hanh-dong" },
  { name: "Phiêu Lưu", label: "phieu-luu" },
  { name: "Hài Hước", label: "hai-huoc" },
  { name: "Fantasy", label: "fantasy" },
  { name: "Lãng Mạn", label: "lang-mang" },
  { name: "Học Đường", label: "hoc-duong" },
  { name: "Shounen", label: "shounen" },
  { name: "Seinen", label: "seinen" },
  { name: "Shoujo", label: "shoujo" },
  { name: "Mecha", label: "mecha" },
  { name: "Phép Thuật", label: "phep-thuat" },
  { name: "Siêu Năng Lực", label: "sieu-nang-luc" },
  { name: "Khoa Học", label: "khoa-hoc" },
  { name: "Kinh Dị", label: "kinh-di" },
  { name: "Bí Ẩn", label: "bi-an" },
  { name: "Harem", label: "harem" },
  { name: "Drama", label: "drama" },
  { name: "Thể Thao", label: "the-thao" },
  { name: "Viễn Tưởng", label: "vien-tuong" },
  { name: "Lịch Sử", label: "lich-su" },
  { name: "Nhật Bản", label: "nhat-ban" }
];

function getHomeSections() {
  return JSON.stringify([
    { slug: "feed:", title: "Mới Cập Nhật", type: "Grid" },
    { slug: "cat:anime-moi", title: "Anime Mới", type: "Horizontal" },
    { slug: "cat:anime-hot", title: "Anime Hot", type: "Horizontal" },
    { slug: "cat:anime-seri", title: "Anime Sery", type: "Horizontal" },
    { slug: "cat:hanh-dong", title: "Hành Động", type: "Horizontal" },
    { slug: "cat:fantasy", title: "Fantasy", type: "Horizontal" }
  ]);
}

function getPrimaryCategories() {
  var out = [{ name: "Tất Cả", slug: "home" }];
  for (var i = 0; i < MANGA_GENRES.length; i++) {
    out.push({ name: MANGA_GENRES[i].name, slug: "cat:" + MANGA_GENRES[i].label });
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
  var path = (label === null || label === undefined || label === "" || label === "home")
    ? "/feeds/posts/default"
    : "/feeds/posts/default/-/" + encodeURIComponent(label);
  return BASEURL + path + "?alt=json&max-results=" + PAGE + "&start-index=" + start;
}

function getUrlList(slug, filtersJson) {
  var page = 1;
  try {
    var f = JSON.parse(filtersJson || "{}");
    page = parseInt(f.page, 10) || 1;
    if (f.category) {
      var cat = Array.isArray(f.category) ? (f.category[0] && (f.category[0].slug || f.category[0])) : f.category;
      if (cat) slug = cat;
    }
  } catch (e) {}
  slug = String(slug || "home");

  if (slug === "home" || slug === "" || slug === "feed:") return feedUrl(null, page);
  if (slug.indexOf("cat:") === 0) return feedUrl(slug.substring(4), page);
  if (slug.indexOf("feed:") === 0) return feedUrl(null, page);
  return feedUrl(slug, page);
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || "{}").page, 10) || 1; } catch (e) {}
  var start = (page - 1) * PAGE + 1;
  return BASEURL + "/feeds/posts/default?alt=json&max-results=" + PAGE +
    "&start-index=" + start + "&q=" + encodeURIComponent(String(keyword || ""));
}

function getUrlDetail(slug) {
  var s = String(slug || "").split("|")[0];
  // Tập YouTube: trả URL oembed giả để app fetch 200 rồi gọi parseDetailResponse
  var ytv = s.match(/^ytvideo:([A-Za-z0-9_-]{11})$/);
  if (ytv) {
    return "https://www.youtube.com/oembed?format=json&videoId=" + ytv[1] +
      "&vaxplay=1&url=" + encodeURIComponent("https://www.youtube.com/watch?v=" + ytv[1]);
  }
  // URL bài viết thuộc chính site → fetch trang post để parse block [id]
  if (/^https?:\/\//i.test(s)) {
    if (/asupnimer\.com|asup\.autos|anichiu\.(blogspot\.com|click)|\.blogspot\.com/i.test(s)) {
      return s;
    }
    // URL stream/embed trực tiếp → trả nguyên
    return s;
  }
  // Slug bài viết: lấy feed theo tiêu đề để lấy nội dung block [id]
  return BASEURL + "/feeds/posts/default?alt=json&max-results=5&q=" + encodeURIComponent(s);
}

function getUrlCategories() { return feedUrl(null, 1); }

// =============================================================================
// LIST / SEARCH PARSER
// =============================================================================
function pageFromUrl(apiUrl) {
  var m = String(apiUrl || "").match(/start-index=(\d+)/);
  if (m) return Math.floor((parseInt(m[1], 10) - 1) / PAGE) + 1;
  return 1;
}

function extractContent(e) {
  if (!e) return "";
  if (e.content && e.content.$t) return String(e.content.$t);
  if (e.summary && e.summary.$t) return String(e.summary.$t);
  return "";
}

function extractPoster(content, e) {
  var c = String(content || "");
  var m = c.match(/<img[^>]+src=["']([^"']+)["']/i);
  if (m) return m[1].replace(/&amp;/g, "&");
  if (e && e.media$thumbnail && e.media$thumbnail.url) {
    return String(e.media$thumbnail.url).replace(/\/s\d+-c\//, "/s400/");
  }
  return "";
}

// Tên serie sạch: loại bỏ hậu tố [Tập XX Thuyết Minh]
function cleanTitle(t) {
  var s = String(t || "");
  s = s.replace(/\s*\[[^\]]*\]\s*$/g, "").trim();
  s = s.replace(/\s*\([^)]*\)\s*$/g, "").trim();
  return s || t;
}

function feedEntryToItem(e) {
  var title = e.title ? e.title.$t : "";
  var content = extractContent(e);
  var link = "";
  if (e.link) {
    for (var i = 0; i < e.link.length; i++) {
      if (e.link[i].rel === "alternate") { link = e.link[i].href; break; }
    }
  }
  if (!link) return null;
  if (!title || !String(title).trim()) return null;

  var name = cleanTitle(title);
  var poster = extractPoster(content, e);

  // Lọc bỏ bài thông báo/quảng cáo: phải thuộc một serie anime
  var isAnime = false;
  if (e.category) {
    for (var cc = 0; cc < e.category.length; cc++) {
      var term0 = e.category[cc].term || "";
      if (term0 === "anime" || term0.indexOf("zz-all-") === 0) { isAnime = true; break; }
    }
  }
  if (!isAnime) return null;
  var cats = [];
  if (e.category) {
    for (var c = 0; c < e.category.length; c++) {
      var term = e.category[c].term || "";
      if (term && term.indexOf("zz-all-") !== 0 && term.indexOf("zz") !== 0 &&
          !/^\d{4}$/.test(term) && term !== "anime") {
        cats.push(term);
      }
    }
  }
  var year = "";
  var ym = String(title).match(/\b(20\d{2})\b/);
  if (ym) year = ym[1];

  return {
    id: link,
    title: name,
    posterUrl: poster,
    backdropUrl: poster,
    quality: "HD",
    year: year,
    episode_current: "",
    lang: "Thuyết Minh",
    category: cats.join(", "),
    description: ""
  };
}

function parseListResponse(raw, apiUrl) {
  var items = [];
  var curPage = pageFromUrl(apiUrl);
  var totalPages = curPage + 1;
  try {
    var j = safeJson(raw);
    if (j && j.feed && j.feed.entry) {
      var entries = j.feed.entry;
      for (var i = 0; i < entries.length; i++) {
        var it = feedEntryToItem(entries[i]);
        if (it) items.push(it);
      }
      var tr = j.feed.openSearch$totalResults ? parseInt(j.feed.openSearch$totalResults.$t, 10) : 0;
      if (tr > 0) totalPages = Math.ceil(tr / PAGE);
    }
  } catch (e) { logErr("parseListResponse " + (e.message || e)); }

  log("list page=" + curPage + " items=" + items.length + " totalPages=" + totalPages);
  return JSON.stringify({
    items: items,
    pagination: { currentPage: curPage, totalPages: Math.max(curPage, totalPages), totalItems: items.length, itemsPerPage: PAGE }
  });
}

function parseSearchResponse(raw, apiUrl) { return parseListResponse(raw, apiUrl); }

// =============================================================================
// DETAIL — tách block [id]...[/id] chứa dữ liệu server/tập
// =============================================================================

// Cắt các section server: {Tên}(TS nguồn) ... [/TS ...]{/Tên}
function parseServerBlock(block) {
  var servers = [];
  if (!block) return servers;
  var re = /\{([^}]+)\}\(([^)]*)\)([\s\S]*?)\(([^)]*)\)\{\/([^}]+)\}/g;
  var m;
  while ((m = re.exec(block)) !== null) {
    var sname = String(m[1] || "").trim();
    var body = m[3] || "";
    if (!body) continue;

    var episodes = [];
    var lines = body.split("|");
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      if (!line) continue;
      var parts = line.split(";");
      var num = (parts[0] || "").trim();
      var url = (parts[1] || "").trim();
      var audio = "";
      var extra = "";
      for (var p = 2; p < parts.length; p++) {
        var seg = (parts[p] || "").trim();
        if (seg.indexOf("a=") === 0) audio = seg.substring(2).trim();
        else if (seg.indexOf("ad=") === 0) audio = audio || seg.substring(3).trim();
        else if (seg && !extra) extra = seg;
      }
      // chỉ nhận dòng có URL hợp lệ
      if (!url || url.indexOf("http") !== 0) continue;
      var epName = /^\d+$/.test(num) ? ("Tập " + num) : (num || ("Tập " + (i + 1)));
      episodes.push({
        num: num,
        url: url,
        audio: audio,
        name: epName
      });
    }
    if (episodes.length > 0) {
      servers.push({ name: cleanServerName(sname), episodes: episodes });
    }
  }
  return servers;
}

function pageTitle(html) {
  var h = String(html || "");
  var m = h.match(/<title>([^<]+)<\/title>/i);
  if (m) return m[1].trim();
  m = h.match(/content=['"]([^'"]+)['"]\s+property=['"]og:title['"]/i);
  if (m) return m[1].trim();
  m = h.match(/property=['"]og:title['"]\s+content=['"]([^'"]+)['"]/i);
  if (m) return m[1].trim();
  m = h.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  if (m) return m[1].replace(/<[^>]+>/g, "").trim();
  return "";
}

function cleanServerName(n) {
  var s = String(n || "").trim();
  s = s.replace(/^TT\s+/i, "").replace(/^TS\s+/i, "").trim();
  return s || "Server";
}

function cleanPageTitle(t) {
  var s = String(t || "");
  s = s.replace(/\s*-\s*Asupnimer.*$/i, "").replace(/\s*-\s*Asup.*$/i, "").trim();
  return cleanTitle(s) || s;
}

// Bóc block [id] / <id> trong HTML trang post
function extractIdBlock(html) {
  var h = String(html || "");
  var m = h.match(/\[id\]([\s\S]*?)\[\/id\]/i);
  if (m) return m[1];
  m = h.match(/<id>([\s\S]*?)<\/id>/i);
  if (m) return m[1];
  return "";
}

// Lấy feed entry khớp slug (URL post) từ JSON feed
function findEntryByUrl(feedJson, slug) {
  if (!feedJson || !feedJson.feed || !feedJson.feed.entry) return null;
  var entries = feedJson.feed.entry;
  if (!entries.length) return null;
  var target = String(slug || "").replace(/[?#].*$/, "").replace(/\/$/, "");
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i];
    if (!e.link) continue;
    for (var l = 0; l < e.link.length; l++) {
      if (e.link[l].rel !== "alternate") continue;
      var href = String(e.link[l].href || "").replace(/[?#].*$/, "").replace(/\/$/, "");
      if (href === target) return e;
      // so khớp theo phần cuối slug
      var a = href.split("/").pop();
      var b = target.split("/").pop();
      if (a && b && a === b) return e;
    }
  }
  return entries[0] || null;
}

function episodeToObj(ep) {
  // YouTube → id ytvideo:<vid> để parseDetailResponse resolve
  var yid = ytVideoId(ep.url) || (ep.url.indexOf("youtube") > -1 ? "" : "");
  if (yid) {
    return {
      id: "ytvideo:" + yid,
      name: ep.name,
      slug: "yt-" + ep.num
    };
  }
  // Link trực tiếp loadvid/hls/mp4
  return {
    id: ep.url + (ep.audio ? "|audio:" + ep.audio : ""),
    name: ep.name,
    slug: "ep-" + ep.num
  };
}

function buildDetailFromEntry(entry, slug) {
  var title = entry && entry.title ? entry.title.$t : cleanTitle(slug || "");
  var content = extractContent(entry);
  var poster = extractPoster(content, entry);

  // Ưu tiên block trong content (entry feed full)
  var block = extractIdBlock(content);
  var srvList = parseServerBlock(block);

  // Nếu content không có block (feed summary rỗng) → tự fetch trang post
  if (srvList.length === 0 && slug && String(slug).indexOf("http") === 0) {
    var pageHtml = httpGet(slug);
    block = extractIdBlock(pageHtml);
    srvList = parseServerBlock(block);
    if (!poster) poster = extractPoster(pageHtml, null);
  }

  var servers = [];
  for (var i = 0; i < srvList.length; i++) {
    var srv = srvList[i];
    // Bỏ qua server rỗng / trailer
    if (/trailer/i.test(srv.name)) continue;
    var eps = [];
    for (var k = 0; k < srv.episodes.length; k++) {
      eps.push(episodeToObj(srv.episodes[k]));
    }
    if (eps.length) servers.push({ name: srv.name, episodes: eps });
  }

  var name = cleanTitle(title);
  log("detail slug=" + String(slug).slice(-40) + " servers=" + servers.length
    + (servers[0] ? " eps=" + servers[0].episodes.length : ""));

  return {
    id: (slug && String(slug).indexOf("http") === 0) ? slug : (slug || ""),
    title: name,
    originName: title,
    posterUrl: poster,
    backdropUrl: poster,
    description: "",
    year: "",
    quality: "HD",
    lang: "Thuyết Minh",
    type: "ANIME",
    servers: servers
  };
}

function parseMovieDetail(raw, apiUrl, datasend) {
  try {
    var text = String(raw || "");
    var slug = "";
    // URL oembed YouTube? (không phải detail phim)
    var feedJson = safeJson(text);
    if (feedJson && feedJson.feed) {
      // text là feed JSON (getUrlDetail trả feed theo q)
      var q = String(apiUrl || "").match(/[?&]q=([^&]+)/);
      var wanted = q ? decodeURIComponent(q[1]) : "";
      var entry = findEntryByUrl(feedJson, wanted);
      // entry.content.$t thường đầy đủ block [id]
      return JSON.stringify(buildDetailFromEntry(entry, wanted));
    }

    // text là HTML trang post trực tiếp
    if (text.indexOf("<") > -1) {
      var block = extractIdBlock(text);
      if (block) {
        var t = pageTitle(text);
        var srv = parseServerBlock(block);
        var title = cleanPageTitle(t);
        var poster = extractPoster(text, null);
        var servers2 = [];
        for (var i = 0; i < srv.length; i++) {
          if (/trailer/i.test(srv[i].name)) continue;
          var eps = [];
          for (var k = 0; k < srv[i].episodes.length; k++) eps.push(episodeToObj(srv[i].episodes[k]));
          if (eps.length) servers2.push({ name: srv[i].name, episodes: eps });
        }
        return JSON.stringify({
          id: String(apiUrl || ""), title: title, originName: t,
          posterUrl: poster, backdropUrl: poster, description: "",
          quality: "HD", lang: "Thuyết Minh", type: "ANIME", servers: servers2
        });
      }
    }

    // Fallback: dùng slug trực tiếp để build
    if (apiUrl && String(apiUrl).indexOf("http") === 0) {
      var pageHtml = httpGet(apiUrl);
      var block2 = extractIdBlock(pageHtml);
      if (block2) {
        var t2 = pageTitle(pageHtml);
        var title2 = cleanPageTitle(t2) || String(apiUrl);
        var srv2 = parseServerBlock(block2);
        var servers3 = [];
        for (var a = 0; a < srv2.length; a++) {
          if (/trailer/i.test(srv2[a].name)) continue;
          var eps3 = [];
          for (var b = 0; b < srv2[a].episodes.length; b++) eps3.push(episodeToObj(srv2[a].episodes[b]));
          if (eps3.length) servers3.push({ name: srv2[a].name, episodes: eps3 });
        }
        return JSON.stringify({
          id: String(apiUrl), title: title2, originName: t2,
          posterUrl: extractPoster(pageHtml, null), backdropUrl: "", description: "",
          quality: "HD", lang: "Thuyết Minh", type: "ANIME", servers: servers3
        });
      }
    }
  } catch (e) { logErr("parseMovieDetail " + (e.message || e)); }
  return JSON.stringify({ id: "", title: "", servers: [] });
}

// =============================================================================
// STREAM — YouTube resolve (dùng chung resolver) + fallback embed
// =============================================================================
function parseDetailResponse(raw, url, datasend) {
  try {
    var target = String(url || "").split("|")[0];

    // YouTube episode: url dạng oembed...videoId=<id> hoặc ytvideo:<id>
    var vid = "";
    var ytv = target.match(/^ytvideo:([A-Za-z0-9_-]{11})$/);
    if (ytv) vid = ytv[1];
    if (!vid) {
      var ym = target.match(/[?&]videoId=([A-Za-z0-9_-]{11})/);
      if (ym) vid = ym[1];
    }
    if (!vid) {
      var yw = target.match(/[?&]v=([A-Za-z0-9_-]{11})/);
      if (yw) vid = yw[1];
    }
    if (!vid && /youtu\.?be|youtube\.com/i.test(target)) {
      vid = ytVideoId(target);
    }

    if (vid) {
      var api = ytApi();
      if (api) {
        try {
          var st = api.resolve(vid);
          if (st && st.url) {
            log("yt " + vid + " ok mime=" + (st.mimeType || "?"));
            return JSON.stringify({
              url: st.url,
              mimeType: st.mimeType !== undefined ? st.mimeType : "video/mp4",
              isEmbed: st.isEmbed === true,
              sniffer: st.sniffer !== false,
              headers: st.headers || {},
              subtitles: []
            });
          }
        } catch (eY) { logErr("yt resolve err: " + (eY.message || eY)); }
      }
      // Fallback: embed YouTube
      log("yt " + vid + " → embed fallback");
      return JSON.stringify({
        url: ytEmbedUrl(vid),
        mimeType: "",
        isEmbed: true,
        sniffer: true,
        headers: {},
        subtitles: []
      });
    }

    // Link trực tiếp (loadvid / archive / m3u8 / mp4)
    var clean = target.replace(/\|data:.*$/, "").split("#")[0];
    if (/\.(mp4|m3u8|m4a)([?#]|$)/i.test(clean)) {
      return JSON.stringify({
        url: clean,
        mimeType: /\.m3u8([?#]|$)/i.test(clean) ? "application/x-mpegURL" : "video/mp4",
        isEmbed: false,
        headers: { "Referer": BASEURL + "/", "User-Agent": "Mozilla/5.0" },
        subtitles: []
      });
    }

    // loadvid page → trả embed WebView
    if (/loadvid\.com\/videos\/play\//i.test(clean)) {
      return JSON.stringify({
        url: clean,
        mimeType: "",
        isEmbed: true,
        sniffer: true,
        headers: { "Referer": BASEURL + "/" },
        subtitles: []
      });
    }

    // Mặc định: coi như embed
    if (clean.indexOf("http") === 0) {
      return JSON.stringify({
        url: clean, mimeType: "", isEmbed: true, sniffer: true, headers: {}, subtitles: []
      });
    }
  } catch (e) { logErr("parseDetailResponse " + (e.message || e)); }
  return JSON.stringify({ url: "", mimeType: "", isEmbed: false, headers: {}, subtitles: [] });
}
