/* ═══════════════════════════════════════════════════════════════════════
   SOTTRUYEN — Plugin Truyện Chữ
   Site : https://sottruyen.com  (Next.js + Laravel API)
   V1.3 — rewritten to use Laravel API for everything (no HTML parsing)

   ── API endpoints ──────────────────────────────────────────────────────
   • List   : GET /api/v1/stories?per_page=N&page=P[&genre=slug][&search=kw]
   • Detail : GET /api/v1/stories/<slug>
   • ChapLst: GET /api/v1/stories/<slug>/chapters?page=P   (50/trang)
   • ChapCnt: GET /api/v1/chapters/<slug>  → { data: { content: "<base64>" } }
   • Genres : GET /api/v1/genres
   ═══════════════════════════════════════════════════════════════════════ */

var BASEURL = "https://sottruyen.com";
var API = BASEURL + "/api/v1";

function log(msg) {
  try { console.log("[sottruyen] " + msg); } catch (e) {}
}



/* ═══════════════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════════════ */
function getManifest() {
  try {
    return JSON.stringify({
      "id": "sottruyen",
      "name": "SotTruyen [NOVEL]",
      "version": "1.3",
      "author": "Alokillgtv",
      "info": "Đọc truyện chữ từ SotTruyen.com — dùng Laravel API, nội dung chương base64 decode ra text.",
      "baseUrl": BASEURL,
      "imageReferer": BASEURL + "/",
      "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/sottruyen.png",
      "headers": {
        "Referer": BASEURL + "/",
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
      },
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "NOVEL",
      "layoutType": "VERTICAL",
      "playerType": "exoplayer",
      "subtitleCat": false
    });
  } catch (e) {
    return JSON.stringify({
      "id": "loiapp",
      "name": "Plugin bị lỗi cài đặt",
      "version": "2.0",
      "info": "Plugin đang bị lỗi: \n" + e,
      "baseUrl": "http://vkey.vn/",
      "iconUrl": "https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/novahd.png",
      "isEnabled": true,
      "type": "NOVEL",
      "playerType": "exoplayer"
    });
  }
}

/* ═══════════════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════════════ */
function abs(u) {
  if (!u) return "";
  u = String(u).trim();
  if (u.indexOf("http") === 0) return u;
  if (u.indexOf("//") === 0) return "https:" + u;
  if (u.indexOf("/") !== 0) u = "/" + u;
  return BASEURL + u;
}

function getPageArg(filtersJson) {
  if (!filtersJson) return 1;
  var s = String(filtersJson);
  var filters = null;
  try { filters = JSON.parse(s); } catch (e) {}
  if (!filters || typeof filters !== "object") {
    try {
      var fixed = s.replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:\s*,/g, ":null,");
      filters = JSON.parse(fixed);
    } catch (e) {}
  }
  if (filters && typeof filters === "object") {
    var n = parseInt(filters.page, 10) || parseInt(filters.paged, 10) || 0;
    if (n > 0) return n;
  }
  var m = s.match(/["']?(?:page|paged)["']?\s*[:=]\s*["']?(\d+)/i);
  return m ? (parseInt(m[1], 10) || 1) : 1;
}

function decodeBase64Utf8(b64) {
  if (!b64) return "";
  b64 = String(b64).trim();
  if (typeof atob === "function") {
    try {
      var bin = atob(b64);
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      return new TextDecoder("utf-8").decode(bytes);
    } catch (e) {}
  }
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var out = "";
  var bits = 0, val = 0;
  for (var i = 0; i < b64.length; i++) {
    var c = b64.charAt(i);
    if (c === "=") break;
    var idx = chars.indexOf(c);
    if (idx < 0) continue;
    val = (val << 6) | idx;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out += String.fromCharCode((val >> bits) & 0xff);
    }
  }
  return out;
}

function safeJson(s) {
  try { return JSON.parse(s); } catch (e) { return null; }
}

/* ═══════════════════════════════════════════════════════════════════════
   MENU
   ═══════════════════════════════════════════════════════════════════════ */
function getLISTmenu() {
  /* genres từ API — fetch động, fallback hardcoded */
  var genres = [];
  try {
    var res = httpRequest(API + "/genres", { method: "GET" });
    if (res && res.isSuccessful && res.body) {
      var j = JSON.parse(res.body);
      var arr = j.data || j;
      if (Array.isArray(arr)) {
        for (var i = 0; i < arr.length; i++) {
          var g = arr[i];
          if (g && g.slug && g.name) {
            genres.push({ "link": "/the-loai/" + g.slug, "name": g.name });
          }
        }
      }
    }
  } catch (e) { log("getLISTmenu[err]: " + e); }
  if (!genres.length) {
    /* fallback hardcoded */
    genres = [
      { "link": "/the-loai/co-dai", "name": "Cổ Đại" },
      { "link": "/the-loai/dam-my", "name": "Đam Mỹ" },
      { "link": "/the-loai/do-thi", "name": "Đô Thị" },
      { "link": "/the-loai/hien-dai", "name": "Hiện Đại" },
      { "link": "/the-loai/huyen-huyen", "name": "Huyền Huyễn" },
      { "link": "/the-loai/kiem-hiep", "name": "Kiếm Hiệp" },
      { "link": "/the-loai/ngon-tinh", "name": "Ngôn Tình" },
      { "link": "/the-loai/tien-hiep", "name": "Tiên Hiệp" },
      { "link": "/the-loai/trung-sinh", "name": "Trùng Sinh" },
      { "link": "/the-loai/xuyen-khong", "name": "Xuyên Không" }
    ];
  }
  return JSON.stringify(genres);
}

function buildMenu(menuStr, type) {
  var menuArray;
  try { menuArray = JSON.parse(menuStr); } catch (e) { return []; }
  if (!menuArray || !menuArray.length) return [];
  var out = [];
  for (var i = 0; i < menuArray.length; i++) {
    var it = menuArray[i];
    if (!it || !it.link || !it.name) continue;
    var slug = String(it.link).trim();
    if (slug.indexOf("/") !== 0) slug = "/" + slug;
    var name = String(it.name).trim();
    if (type === "list") out.push({ "slug": slug, "title": name, "type": "Grid" });
    else out.push({ "slug": slug, "name": name });
  }
  return out;
}

function getHomeSections() {
  try {
    return JSON.stringify([
      { "slug": "/", "title": "Truyện Mới", "type": "Horizontal" }
    ]);
  } catch (e) {
    return JSON.stringify([]);
  }
}

function getPrimaryCategories() {
  try { return JSON.stringify(buildMenu(getLISTmenu())); }
  catch (e) { return JSON.stringify([]); }
}

function getFilterConfig() {
  try {
    var menu = buildMenu(getLISTmenu(), "list");
    return JSON.stringify({ "category": menu });
  } catch (e) {
    return JSON.stringify({ "category": [] });
  }
}

/* ═══════════════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════════════ */
function slugFromPath(path) {
  /* /the-loai/co-dai/ → co-dai */
  var m = String(path || "").match(/\/the-loai\/([^/]+)/);
  return m ? m[1] : "";
}

function getUrlList(slug, filtersJson) {
  try {
    var page = getPageArg(filtersJson);
    var genre = slugFromPath(slug);
    var url = API + "/stories?per_page=20&page=" + page;
    if (genre) url += "&genre=" + encodeURIComponent(genre);
    return url;
  } catch (e) {
    log("getUrlList[err]: " + e);
    return API + "/stories?per_page=20&page=1";
  }
}

function getUrlSearch(keyword, filtersJson) {
  try {
    var page = getPageArg(filtersJson);
    var kw = encodeURIComponent(String(keyword || "").trim());
    if (!kw) return API + "/stories?per_page=20&page=1";
    return API + "/stories?search=" + kw + "&per_page=20&page=" + page;
  } catch (e) {
    log("getUrlSearch[err]: " + e);
    return API + "/stories?per_page=20&page=1";
  }
}

function getUrlDetail(slug, datasend) {
  try {
    if (!slug) return "";
    var s = String(slug).trim();
    if (s.indexOf("http") === 0) return s;
    /* slug có thể là /truyen/<slug> hoặc <slug> */
    s = s.replace(/^\/+/, "").replace(/\/+$/, "");
    if (s.indexOf("truyen/") === 0) s = s.replace(/^truyen\//, "");
    if (!s) return BASEURL + "/";
    return API + "/stories/" + encodeURIComponent(s);
  } catch (e) {
    log("getUrlDetail[err]: " + e);
    return "";
  }
}

function getUrlCategories() { return BASEURL; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

/* ═══════════════════════════════════════════════════════════════════════
   PARSE LIST  (Laravel API JSON)
   ═══════════════════════════════════════════════════════════════════════ */
function parseListResponse(html, url) {
  try {
    var j = safeJson(html);
    if (!j) {
      /* fallback: cào HTML nếu API không trả JSON */
      return parseListHtml(html, url);
    }
    var data = j.data || [];
    var meta = j.meta || {};
    var items = [];
    for (var i = 0; i < data.length; i++) {
      var st = data[i];
      if (!st) continue;
      var cover = st.cover_image_thumb || st.cover_image_medium || st.cover_image || "";
      var title = st.title || "";
      if (!title) continue;
      var slug = st.slug || "";
      items.push({
        "id": "/truyen/" + slug,
        "title": title,
        "posterUrl": cover,
        "backdropUrl": cover,
        "description": "",
        "year": "",
        "quality": st.status === "ongoing" ? "Đang ra" : (st.status || ""),
        "episode_current": (st.total_chapters || st.chapters_count || "") + "",
        "lang": "VI",
        "author": st.author || ""
      });
    }
    var totalPages = meta.last_page || 1;
    var currentPage = meta.current_page || getPageArg(url);
    return JSON.stringify({
      "items": items,
      "pagination": { "currentPage": currentPage, "totalPages": totalPages }
    });
  } catch (e) {
    log("parseListResponse[err]: " + e);
    return JSON.stringify({
      "items": [{ "id": url || "error", "title": "Lỗi: " + e, "posterUrl": "" }],
      "pagination": { "currentPage": 1, "totalPages": 1 }
    });
  }
}

/* fallback HTML parser (nếu API không dùng được) */
function parseListHtml(html, url) {
  try {
    var items = [];
    var re = /<a[^>]+href="\/truyen\/([^"]+)"[^>]*>([\s\S]*?)<\/a>/g;
    var m;
    while ((m = re.exec(html))) {
      var slug = m[1];
      var inner = m[2];
      var title = (inner.match(/<h3[^>]*>([^<]+)<\/h3>/) || [])[1] || "";
      if (!title) continue;
      var author = (inner.match(/<p[^>]*>([^<]+)<\/p>/) || [])[1] || "";
      var poster = (inner.match(/<img[^>]+src="([^"]+)"/) || [])[1] || "";
      items.push({
        "id": "/truyen/" + slug,
        "title": title.trim(),
        "posterUrl": abs(poster),
        "backdropUrl": abs(poster),
        "description": "",
        "year": "",
        "quality": "",
        "episode_current": "",
        "lang": "VI",
        "author": author.trim()
      });
    }
    var seen = {};
    var out = [];
    for (var i = 0; i < items.length; i++) {
      if (seen[items[i].id]) continue;
      seen[items[i].id] = 1;
      out.push(items[i]);
    }
    return JSON.stringify({
      "items": out,
      "pagination": { "currentPage": 1, "totalPages": 9999 }
    });
  } catch (e) {
    return JSON.stringify({ "items": [], "pagination": { "currentPage": 1, "totalPages": 1 } });
  }
}

function parseSearchResponse(html, url) {
  return parseListResponse(html, url);
}

/* ═══════════════════════════════════════════════════════════════════════
   PARSE DETAIL  (API Laravel)
   ═══════════════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, url, datasend) {
  try {
    log("parseMovieDetail html len=" + (html||"").length + " url=" + url);
    var sj = null;
    try { sj = JSON.parse(html); } catch (e) {}
    if (!sj || !sj.data) {
      var slug0 = String(url || "").replace(BASEURL, "").replace(/^\/+/, "").replace(/\/+$/, "");
      if (slug0.indexOf("truyen/") === 0) slug0 = slug0.replace(/^truyen\//, "");
      if (slug0.indexOf("api/") === 0) slug0 = slug0.replace(/^api\/v1\/stories\//, "");
      var storyUrl = API + "/stories/" + encodeURIComponent(slug0);
      log("fallback fetch: " + storyUrl);
      var res = httpRequest(storyUrl, { method: "GET" });
      if (!res || !res.isSuccessful || !res.body) throw new Error("API story fail: " + (res && res.status));
      sj = JSON.parse(res.body);
    }
    var st = sj.data || sj;
    if (!st || !st.slug) throw new Error("Thieu slug");

    var slug = st.slug;

    var slug = st.slug;
    var title = st.title || 'Không có tiêu đề';
    var author = st.author || '';
    var description = String(st.description || '')
      .replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
    if (description.length > 2000) description = description.slice(0, 2000);
    var cover = st.cover_image_medium || st.cover_image || st.cover_image_thumb || '';
    var status = st.status === 'completed' ? 'Hoàn thành'
               : st.status === 'ongoing'   ? 'Đang ra'
               : (st.status || '');
    var totalChapters = parseInt(st.total_chapters || 0, 10);

    log('slug=' + slug + ' total=' + totalChapters);

    /* ═══ Fetch chapters — /chapters?page=N (50/trang) ═══ */
    var PER_PAGE = 50;
    var totalPages = Math.ceil(totalChapters / PER_PAGE) || 1;
    if (totalPages > 200) totalPages = 200;

    var allChapters = [];

    /* Song song nếu có fetchAll, tuần tự nếu không */
    if (typeof fetchAll === 'function' && totalPages > 1) {
      var reqs = [];
      for (var p = 1; p <= totalPages; p++) {
        reqs.push({
          url: API + '/stories/' + encodeURIComponent(slug)
             + '/chapters?page=' + p + '&per_page=' + PER_PAGE,
          method: 'GET',
          headers: {
            'Accept': 'application/json',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            'Referer': BASEURL + '/'
          }
        });
      }
      log('fetchAll ' + reqs.length + ' requests');
      var responses = fetchAll(reqs);
      responses.forEach(function(res) {
        if (!res || !res.isSuccessful) return;
        var cj = safeJson(res.body);
        if (!cj) return;
        var arr = cj.data || [];
        if (Array.isArray(arr)) allChapters = allChapters.concat(arr);
      });
    } else {
      for (var p2 = 1; p2 <= totalPages; p2++) {
        var chUrl = API + '/stories/' + encodeURIComponent(slug)
                  + '/chapters?page=' + p2 + '&per_page=' + PER_PAGE;
        var res2 = httpRequest(chUrl, { method: 'GET' });
        if (!res2 || !res2.isSuccessful) break;
        var cj2 = safeJson(res2.body);
        if (!cj2) break;
        var arr2 = cj2.data || [];
        if (!arr2.length) break;
        allChapters = allChapters.concat(arr2);
      }
    }

    log('fetched ' + allChapters.length + ' chapters');

    /* ═══ Dedupe + sort ═══ */
    var seen = {};
    var unique = [];
    allChapters.forEach(function(ch) {
      var key = ch.id || ch.slug || ch.chapter_number;
      if (!key || seen[key]) return;
      seen[key] = 1;
      unique.push(ch);
    });
    unique.sort(function(a, b) {
      return parseInt(a.chapter_number || 0, 10) - parseInt(b.chapter_number || 0, 10);
    });

    /* ═══ Build episodes — id = API URL luôn ═══ */
    var episodes = unique.map(function(ch) {
      var chSlug = ch.slug || ('chuong-' + ch.chapter_number);
      return {
        id: API + '/chapters/' + encodeURIComponent(chSlug),  // ⭐ API URL
        name: ch.title || ('Chương ' + ch.chapter_number),
        slug: chSlug
      };
    });

    /* ⭐⭐⭐ CHÍNH LÀ CHỖ NÀY — PHẢI CÓ chapterMeta ⭐⭐⭐ */
    var chapterMeta = {
      mode: 'server',
      totalPages: 1,
      pageSize: episodes.length,
      slug: slug,
      totalChapters: episodes.length,
      firstPageChapters: episodes.slice()
    };

    return JSON.stringify({
      id: '/truyen/' + slug,
      title: title,
      posterUrl: cover,
      backdropUrl: cover,
      description: description,
      casts: author,
      status: status,
      episode_current: episodes.length + ' chương',
      category: '',
      chapterMeta: chapterMeta,        // ⭐ BẮT BUỘC
      servers: [{
        name: 'Danh sách chương (' + episodes.length + ')',
        episodes: episodes
      }]
    });

  } catch (e) {
    log('parseMovieDetail[err]: ' + (e.message || e));
    return JSON.stringify({
      id: 'error',
      title: 'Lỗi: ' + (e.message || e),
      chapterMeta: null,
      servers: []
    });
  }
}

/* ═══════════════════════════════════════════════════════════════════════
   PARSE CHAPTER CONTENT  (API → base64 decode)
   ═══════════════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, url, datasend) {
  try {
    var chapter = null;

    /* ⭐ html đã là JSON response (vì chapter URL = API URL) */
    var cj = safeJson(html);
    if (cj && (cj.data || cj.content || cj.slug)) {
      chapter = cj.data || cj;
    }

    /* Fallback: extract slug + fetch API */
    if (!chapter) {
      var chSlug = '';
      var m1 = String(url || '').match(/\/chapters\/([^/?#]+)/);
      if (m1) chSlug = decodeURIComponent(m1[1]);
      if (!chSlug) {
        var m2 = String(url || '').match(/\/truyen\/[^/]+\/([^/?#]+)\/?$/);
        if (m2) chSlug = decodeURIComponent(m2[1]);
      }
      if (!chSlug && datasend) chSlug = String(datasend);
      if (!chSlug) throw new Error('Không tìm thấy slug chương');

      var chUrl = API + '/chapters/' + encodeURIComponent(chSlug);
      var res = httpRequest(chUrl, { method: 'GET' });
      if (!res || !res.isSuccessful || !res.body) {
        throw new Error('API chapter fail: ' + (res && res.status));
      }
      var cj2 = JSON.parse(res.body);
      chapter = cj2.data || cj2;
    }

    /* ⭐ Decode base64 content */
    var content = chapter.content || '';
    if (content && /^[A-Za-z0-9+/=\s]{20,}$/.test(content.slice(0, 200))
        && content.indexOf(' ') === -1) {
      try { content = decodeBase64Utf8(content); }
      catch(e) { log('base64 decode fail: ' + e); }
    }

    /* ⭐ Clean HTML */
    content = String(content)
      .replace(/<br\s*\/?>/gi, '\n')
      .replace(/<\/p>/gi, '\n\n')
      .replace(/<[^>]+>/g, '')
      .replace(/&nbsp;/g, ' ')
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&#0?39;/g, "'")
      .replace(/\n{3,}/g, '\n\n')
      .trim();

    if (!content || content.length < 10) {
      throw new Error('Nội dung chương rỗng');
    }

    function _textToHtml(text) {
      return String(text || '')
        .split(/\n\s*\n/)
        .map(function(p) {
          p = p.trim();
          if (!p) return '';
          /* Escape HTML entities */
          p = p.replace(/&/g, '&amp;')
               .replace(/</g, '&lt;')
               .replace(/>/g, '&gt;')
               .replace(/"/g, '&quot;');
          /* \n đơn trong đoạn → <br> */
          p = p.replace(/\n/g, '<br>');
          return '<p>' + p + '</p>';
        })
        .filter(Boolean)
        .join('');
    }
    
    // Trong parseDetailResponse:
    return JSON.stringify({
      isEmbed: false,
      content: _textToHtml(content),   // ⭐ Đã là HTML
      title: chapter.title || '',
      bookTitle: (chapter.story && chapter.story.title) || ''
    });
  } catch (e) {
    log('parseDetailResponse[err]: ' + (e.message || e));
    return JSON.stringify({
      isEmbed: false,
      content: '<p>Lỗi: ' + (e.message || e) + '</p>',
      title: '',
      bookTitle: ''
    });
  }
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ "url": url, "isEmbed": false });
}

function parseCategoriesResponse(html) {
  try {
    var res = httpRequest(API + "/genres", { method: "GET" });
    if (res && res.isSuccessful && res.body) {
      var j = JSON.parse(res.body);
      var arr = j.data || j;
      var out = [];
      if (Array.isArray(arr)) {
        for (var i = 0; i < arr.length; i++) {
          var g = arr[i];
          if (g && g.slug && g.name) {
            out.push({ "slug": "/the-loai/" + g.slug, "name": g.name });
          }
        }
      }
      if (out.length) return JSON.stringify(out);
    }
  } catch (e) { log("parseCategoriesResponse[err]: " + e); }
  return JSON.stringify([]);
}

function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }
