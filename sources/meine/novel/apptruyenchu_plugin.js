/* ═══════════════════════════════════════════════════════════════
   APPTRUYENCHU.PRO — VAAPP NOVEL PLUGIN v11.0.0
   FIX: Chuyển sang chế độ 'server' để UI dùng đúng URL từ episodes
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://apptruyenchu.app";
var NEXT_ACTION_FETCH_CHAPTERS = "400d01a004c0ca007bde626a3b3185768e7ac2db38";
var _discoveredActionHtmlKey = "";
var PROXY_HOST_1 = "https://tester.alokillgtv04.workers.dev/api/proxy";
var PROXY_HOST_2 = "https://tester.alokillgtv.workers.dev/api/proxy";

/* ⭐ Tự cập nhật domain từ domain.json (giống yanhh3d/phimsexai).
   iddomain = "apptruyenchu" → đọc key "apptruyenchu" (hoặc "apptruyenchuhd").
   Không có / lỗi → giữ BASEURL mặc định (apptruyenchu.app). */
var iddomain = "apptruyenchu";
(function(){
  if (typeof httpRequest === "function") {
    try {
      var _res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
      if (_res && _res.isSuccessful) {
        var _resobj = JSON.parse(_res.body);
        var _d = (_resobj && _resobj[iddomain]) || (_resobj && _resobj[iddomain + "hd"]);
        if (_d && _d.new) BASEURL = String(_d.new).replace(/\/+$/, "");
      }
    } catch (e) {}
  } else if (typeof fetch === "function") {
    try {
      fetch("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json?debug=9780752&time=2323", { method: "POST" })
        .then(function (r) { return r.json(); })
        .then(function (resobj) {
          var _d = (resobj && resobj[iddomain]) || (resobj && resobj[iddomain + "hd"]);
          if (_d && _d.new) BASEURL = String(_d.new).replace(/\/+$/, "");
        }).catch(function () {});
    } catch (e) {}
  }
})();

/* Lưu trữ chapters toàn cục để parseChapterPageResponse dùng lại */
/* ⭐ Kích thước mỗi tab (số chương/tab) */
var _PAGE_SIZE = 100;

/* Cache chapters để parseChapterPageResponse dùng lại */
var _cachedChapters = [];
var _cachedSlug = '';
var _cachedTotalPages = 1;

/* ═══ MANIFEST ═══ */
function getManifest() {
  return JSON.stringify({
    "id": "apptruyenchu",
    "name": "App Truyện Chữ",
    "version": "11.0.5",
    "author": "VAAPP Plugin",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/apptruyenchu.png",
    "isEnabled": true,
    "isAdult": false,
    "type": "NOVEL",
    "layoutType": "VERTICAL",
    "readerElement": ".vip-chapter-content",
    "adblock": true,
    "debug": true
  });
}

function getHomeSections() {
  return JSON.stringify([
    { "slug": "/truyen",                  "title": "📚 Danh Sách",    "type": "Grid" },
    { "slug": "/truyen?sort=1",           "title": "🔥 Mới Cập Nhật", "type": "Grid" },
    { "slug": "/bang-xep-hang/doc-nhieu", "title": "📖 Đọc Nhiều",    "type": "Grid" },
    { "slug": "/bang-xep-hang/yeu-thich", "title": "💖 Yêu Thích",    "type": "Grid" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/truyen?cate=huyen-huyen", "name": "Huyền Huyễn" },
    { "slug": "/truyen?cate=tien-hiep",   "name": "Tiên Hiệp" },
    { "slug": "/truyen?cate=kiem-hiep",   "name": "Kiếm Hiệp" },
    { "slug": "/truyen?cate=do-thi",      "name": "Đô Thị" },
    { "slug": "/truyen?cate=ngon-tinh",   "name": "Ngôn Tình" },
    { "slug": "/truyen?cate=he-thong",    "name": "Hệ Thống" },
    { "slug": "/truyen?cate=tu-tien",     "name": "Tu Tiên" },
    { "slug": "/truyen?cate=trong-sinh",  "name": "Trọng Sinh" },
    { "slug": "/truyen?cate=xuyen-khong", "name": "Xuyên Không" },
    { "slug": "/truyen?cate=di-gioi",     "name": "Dị Giới" }
  ]);
}

function getUrlList(slug, filtersJson) {
  if (!slug) return BASEURL + "/truyen";
  if (slug.indexOf('http') === 0) return slug;

  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}

  var url = BASEURL + slug;
  if (page > 1) {
    url += (url.indexOf('?') >= 0 ? '&' : '?') + 'page=' + page;
  }
  return url;
}
function getUrlSearch(keyword, filtersJson) {
  return BASEURL + '/truyen?keyword=' + encodeURIComponent(keyword || '');
}
function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/truyen/' + slug.replace(/^\/+/, '');
}

/* ═══ HELPERS ═══ */
function _cleanText(str) {
  return String(str || '')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ')
    .replace(/\s+/g, ' ').trim();
}
function _extractSlug(apiUrl) {
  if (!apiUrl) return '';
  return apiUrl.replace(BASEURL, '').replace('/truyen/', '')
    .replace(/\/$/, '').split('?')[0].split('|')[0];
}
function _decodeNextImage(url) {
  if (!url) return url;
  if (url.indexOf('/_next/image') > -1) {
    var m = url.match(/[?&]url=([^&]+)/);
    if (m) { try { return decodeURIComponent(m[1]); } catch(e) {} }
  }
  return url;
}
function _fullImageUrl(url) {
  if (!url) return '';
  if (url.indexOf('http') === 0) return url;
  if (url.indexOf('//') === 0) return 'https:' + url;
  if (url.indexOf('/') === 0) return BASEURL + url;
  return BASEURL + '/' + url;
}
function _extractBookId(html) {
  if (!html) return '';
  /* Dạng escaped trong RSC payload: \"bookId\":\"<24hex>\" (site build mới) */
  var m = html.match(/\\"bookId\\"\s*:\s*\\"([0-9a-f]{24})\\"/);
  if (m) return m[1];
  m = html.match(/"bookId"\s*:\s*"([0-9a-f]{24})"/);
  if (m) return m[1];
  m = html.match(/\bbookId="([0-9a-f]{24})"/);
  if (m) return m[1];
  m = html.match(/bookId[^0-9a-f]{1,30}([0-9a-f]{24})/i);
  if (m) return m[1];
  return '';
}

/* ═══ SYNC POST qua proxy ═══ */
function _syncPostViaProxy(proxyHost, targetUrl, customHeaders, requestBody) {
  /* Direct native httpRequest POST first (zero CORS in Meine iOS VaxPluginEngine!) */
  if (typeof httpRequest === "function") {
    try {
      var dr = httpRequest(targetUrl, { method: "POST", headers: customHeaders || {}, body: requestBody });
      if (dr && dr.isSuccessful && dr.body && dr.body.length > 100) return dr.body;
    } catch (eDirect) {}
    try {
      var pBody = JSON.stringify({ targetUrl: targetUrl, method: "POST", customHeaders: customHeaders, requestBody: requestBody, fallbackOnError: true });
      var pr = httpRequest(proxyHost, { method: "POST", headers: { "Content-Type": "application/json" }, body: pBody });
      if (pr && pr.isSuccessful && pr.body) {
        try { var pw = JSON.parse(pr.body); if (pw && typeof pw === "object" && "data" in pw) return typeof pw.data === "string" ? pw.data : JSON.stringify(pw.data); } catch(e2) {}
        return pr.body;
      }
    } catch (eProxy) {}
  }
  try {
    var payload = JSON.stringify({
      targetUrl: targetUrl,
      method: 'POST',
      customHeaders: customHeaders,
      requestBody: requestBody,
      fallbackOnError: true
    });
    var xhr = new XMLHttpRequest();
    xhr.open('POST', proxyHost, false);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.send(payload);
    if (xhr.status < 200 || xhr.status >= 300) {
      console.log('[PLUGIN] sync proxy HTTP ' + xhr.status);
      return null;
    }
    var raw = xhr.responseText;
    try {
      var w = JSON.parse(raw);
      if (w && typeof w === 'object' && 'data' in w) {
        return typeof w.data === 'string' ? w.data : JSON.stringify(w.data);
      }
    } catch(e) {}
    return raw;
  } catch(e) {
    console.log('[PLUGIN] sync proxy err: ' + e.message);
    return null;
  }
}

/* ═══ SYNC GET (dùng khi cần tự tìm Next-Action ID từ JS chunk) ═══ */
function _syncGetText(targetUrl) {
  var hdrs = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': '*/*',
    'Referer': BASEURL + '/'
  };
  if (typeof httpRequest === "function") {
    try {
      var r = httpRequest(targetUrl, { method: "GET", headers: hdrs });
      if (r && r.isSuccessful && r.body) return String(r.body);
    } catch (e) {}
  }
  try {
    var xhr = new XMLHttpRequest();
    xhr.open('GET', targetUrl, false);
    xhr.send(null);
    if (xhr.status >= 200 && xhr.status < 300 && xhr.responseText) return xhr.responseText;
  } catch (e2) {}
  return null;
}

function _discoverNextActionId(html) {
  if (!html) return '';
  var chunkRe = /\/_next\/static\/chunks\/[^"'\\\s<>]+\.js/g;
  var chunks = [];
  var seen = {};
  var m;
  while ((m = chunkRe.exec(html)) !== null) {
    if (!seen[m[0]]) {
      seen[m[0]] = true;
      chunks.push(m[0]);
    }
  }
  if (!chunks.length) return '';
  var key = chunks.slice(0, 6).join('|');
  if (key === _discoveredActionHtmlKey) return '';
  _discoveredActionHtmlKey = key;

  /* Ưu tiên chunk cuối (thường là page chunk chứa fetchChaptersOfBook) */
  for (var i = chunks.length - 1; i >= 0; i--) {
    var c = chunks[i];
    if (c.indexOf('turbopack-') > -1) continue;
    var js = _syncGetText(BASEURL + c);
    if (!js || js.indexOf('fetchChaptersOfBook') === -1) continue;
    var rm = js.match(/createServerReference\)?\s*\(\s*["']([0-9a-f]{32,64})["'][^)]{0,200}["']fetchChaptersOfBook["']/);
    if (rm && rm[1]) {
      console.log('[PLUGIN] 🔄 discovered fetchChaptersOfBook Next-Action=' + rm[1] + ' from ' + c);
      return rm[1];
    }
  }
  return '';
}

function _parseRscChapters(rscText, slug) {
  var chapters = [];
  var seen = {};
  if (!rscText) return chapters;
  var m;
  var re = /"label"\s*:\s*"([^"]*?)"\s*,\s*"slugId"\s*:\s*"(chuong-(\d+)(-[^"]*)?)"\s*,\s*"number"\s*:\s*(\d+)/g;
  while ((m = re.exec(rscText)) !== null) {
    var label = m[1];
    var chapSlug = m[2];
    var num = parseInt(m[5] || m[3], 10);
    if (!num || seen[num]) continue;
    seen[num] = true;
    chapters.push({
      id: BASEURL + '/truyen/' + slug + '/' + chapSlug,
      name: label || ('Chương ' + num),
      slug: chapSlug,
      number: num
    });
  }
  if (chapters.length === 0) {
    var objRe = /\{[^{}]*"slugId"\s*:\s*"(chuong-(\d+)(?:-[^"]*)?)"[^{}]*\}/g;
    while ((m = objRe.exec(rscText)) !== null) {
      try {
        var o = JSON.parse(m[0]);
        var n2 = parseInt(o.number || m[2], 10);
        if (!n2 || !o.slugId || seen[n2]) continue;
        seen[n2] = true;
        chapters.push({
          id: BASEURL + '/truyen/' + slug + '/' + o.slugId,
          name: o.label || ('Chương ' + n2),
          slug: o.slugId,
          number: n2
        });
      } catch (e) {}
    }
  }
  chapters.sort(function(a, b){ return a.number - b.number; });
  return chapters;
}

function _parseHtmlChaptersFallback(html, slug) {
  var chapters = [];
  if (!html || !slug) return chapters;
  var seen = {};
  var esc = slug.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  var re = new RegExp('href="\\/truyen\\/' + esc + '\\/(chuong-(\\d+)(?:-[^"?#]*)?)"[^>]*>([\\s\\S]{0,400}?)<\\/a>', 'g');
  var m;
  while ((m = re.exec(html)) !== null) {
    var chapSlug = m[1];
    var num = parseInt(m[2], 10);
    if (!num || seen[num]) continue;
    var text = _cleanText(m[3] || '');
    if (text && text.length > 160) text = text.slice(0, 160);
    seen[num] = true;
    chapters.push({
      id: BASEURL + '/truyen/' + slug + '/' + chapSlug,
      name: (text && /chương|chuong/i.test(text)) ? text : ('Chương ' + num),
      slug: chapSlug,
      number: num
    });
  }
  chapters.sort(function(a, b){ return a.number - b.number; });
  return chapters;
}

function _postRscChapters(pageUrl, routerState, bookId, actionId) {
  var headers = {
    'accept': 'text/x-component',
    'accept-language': 'vi-VN,vi;q=0.9',
    'content-type': 'text/plain;charset=UTF-8',
    'next-action': actionId,
    'next-router-state-tree': routerState,
    'origin': BASEURL,
    'referer': pageUrl,
    'user-agent': 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
  };
  var bodyStr = JSON.stringify([bookId]);
  var rscText = _syncPostViaProxy(PROXY_HOST_1, pageUrl, headers, bodyStr);
  if (!rscText || rscText.length < 100) {
    rscText = _syncPostViaProxy(PROXY_HOST_2, pageUrl, headers, bodyStr);
  }
  return rscText;
}

/* ═══ RSC fetchChaptersOfBook — SYNC ═══ */
function _syncFetchRscChapters(slug, bookId, html) {
  if (!bookId) {
    console.log('[PLUGIN] ⚠️ Không có bookId');
    return null;
  }
  console.log('[PLUGIN] === SYNC RSC fetchChaptersOfBook ===');
  var pageUrl = BASEURL + '/truyen/' + slug;
  var routerState = JSON.stringify([
    "",
    { "children": ["truyen", { "children": [["slugId", slug, "d"], { "children": ["__PAGE__", {}] }] }] }
  ]);

  var rscText = _postRscChapters(pageUrl, routerState, bookId, NEXT_ACTION_FETCH_CHAPTERS);
  var chapters = _parseRscChapters(rscText, slug);

  if (chapters.length === 0 && html) {
    var discovered = _discoverNextActionId(html);
    if (discovered && discovered !== NEXT_ACTION_FETCH_CHAPTERS) {
      NEXT_ACTION_FETCH_CHAPTERS = discovered;
      rscText = _postRscChapters(pageUrl, routerState, bookId, NEXT_ACTION_FETCH_CHAPTERS);
      chapters = _parseRscChapters(rscText, slug);
    }
  }

  if (chapters.length === 0) {
    console.log('[PLUGIN] ❌ RSC fail');
    return null;
  }

  console.log('[PLUGIN] ✅ RSC extracted ' + chapters.length + ' chapters');
  if (chapters.length > 0) {
    console.log('[PLUGIN] first: ' + chapters[0].name + ' → ' + chapters[0].slug);
    console.log('[PLUGIN] last: ' + chapters[chapters.length-1].name + ' → ' + chapters[chapters.length-1].slug);
  }
  return chapters;
}

function parseListResponse(html, apiUrl, datasend) {
  console.log('[PLUGIN] parseListResponse: htmlLen=' + (html ? html.length : 0));
  try {
    var items = [];
    var seen = {};
    var re = /href="\/truyen\/([^"\/?#]+)"/g;
    var m;
    while ((m = re.exec(html)) !== null) {
      var slug = m[1];
      if (!slug || seen[slug]) continue;
      if (slug.indexOf('chuong-') === 0) continue;
      var ctx = html.slice(m.index, m.index + 3500);
      var title = '';
      var h2M = ctx.match(/<h2\b[^>]*>([\s\S]{1,300}?)<\/h2>/);
      if (h2M) title = _cleanText(h2M[1]);
      if (!title) {
        var altM = ctx.match(/<img\b[^>]*\balt="([^"]{3,200})"/);
        if (altM) title = _cleanText(altM[1]);
      }
      if (!title || title.length < 2 || title.length > 250) continue;
      var poster = '';
      var imgM = ctx.match(/<img\b[^>]*\bsrc="([^"]+)"/);
      if (imgM) poster = _decodeNextImage(imgM[1]);
      poster = _fullImageUrl(poster);
      seen[slug] = true;
      items.push({ id: slug, title: title, posterUrl: poster });
    }

    /* ⭐ Xác định trang hiện tại từ apiUrl */
    var currentPage = 1;
    var pageM = apiUrl.match(/[?&]page=(\d+)/);
    if (pageM) currentPage = parseInt(pageM[1], 10) || 1;

    /* ⭐ Ước lượng totalPages: nếu trang này có >= 20 item → còn trang sau */
    var totalPages = currentPage;
    if (items.length >= 20) {
      totalPages = currentPage + 1;  // giả sử còn ít nhất 1 trang nữa
    }

    console.log('[PLUGIN] parseListResponse: ' + items.length + ' items, page='
      + currentPage + ', totalPages=' + totalPages);

    return JSON.stringify({
      items: items,
      pagination: {
        currentPage: currentPage,
        totalPages: totalPages,
        totalItems: items.length,
        itemsPerPage: 20
      }
    });
  } catch(e) {
    console.log('[PLUGIN] parseListResponse ERROR: ' + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}
function parseSearchResponse(html, apiUrl, datasend) {
  return parseListResponse(html, apiUrl, datasend);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL — v13 (phân trang 100 chương/tab)
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  console.log('[PLUGIN] ========== parseMovieDetail v13 ==========');
  try {
    var slug = _extractSlug(apiUrl);
    console.log('[PLUGIN] slug=' + slug);

    var title = '';
    var titleM = html.match(/<h1\b[^>]*>([^<]+)<\/h1>/);
    if (titleM) title = _cleanText(titleM[1]);

    var poster = '';
    var posterM = html.match(/<meta\b[^>]*property="og:image"[^>]*content="([^"]+)"/);
    if (posterM) poster = posterM[1];
    poster = _fullImageUrl(poster);

    var author = '';
    var authorM = html.match(/class="[^"]*border-tertiary[^"]*"[^>]*>([^<]+)<\/div>/);
    if (authorM) author = _cleanText(authorM[1]);

    var description = '';
    var descM = html.match(/<article\b[^>]*class="[^"]*prose[^"]*"[^>]*>([\s\S]*?)<\/article>/);
    if (descM) description = _cleanText(descM[1]);
    if (description.length > 2000) description = description.slice(0, 2000) + '...';

    var totalChaptersMeta = 0;
    var chapM = html.match(/>([\d,\.]+)<\/p>\s*<p\b[^>]*>Chương<\/p>/);
    if (chapM) totalChaptersMeta = parseInt(chapM[1].replace(/[^\d]/g, ''), 10) || 0;

    var bookId = _extractBookId(html);
    console.log('[PLUGIN] bookId=' + (bookId || '(none)'));

    /* Lấy chapters qua RSC (tự dò Next-Action mới từ chunk nếu ID cũ hết hạn), fallback link HTML */
    var chapters = _syncFetchRscChapters(slug, bookId, html) || [];
    if (chapters.length === 0) {
      chapters = _parseHtmlChaptersFallback(html, slug);
    }
    console.log('[PLUGIN] ⭐ FINAL chapters=' + chapters.length);

    /* ⭐ Cache để parseChapterPageResponse dùng lại */
    _cachedChapters = chapters;
    _cachedSlug = slug;

    var totalChapters = chapters.length;
    var totalPages = Math.ceil(totalChapters / _PAGE_SIZE);
    if (totalPages < 1) totalPages = 1;
    _cachedTotalPages = totalPages;

    var firstPageChapters = chapters.slice(0, _PAGE_SIZE);

    /* ⭐⭐⭐ CHẾ ĐỘ 'server' VỚI PAGE_SIZE=100 ⭐⭐⭐ */
    var chapterMeta = {
      mode: 'server',
      totalPages: totalPages,
      pageSize: _PAGE_SIZE,
      pageUrlPattern: BASEURL + '/truyen/{slug}?pluginPage={page}',
      slug: slug,
      totalChapters: totalChapters,
      firstPageChapters: firstPageChapters
    };

    console.log('[PLUGIN] chapterMeta: totalPages=' + totalPages
      + ' pageSize=' + _PAGE_SIZE + ' totalChapters=' + totalChapters);

    /* ⭐ Preload tất cả pages vào S.chapterPages để tab click 0ms */
    setTimeout(function() {
      try {
        var appS = window.NovelApp && window.NovelApp.S;
        if (!appS) {
          console.log('[PLUGIN] preload: NovelApp.S không tồn tại');
          return;
        }
        if (appS.movie && appS.movie.id !== slug) {
          console.log('[PLUGIN] preload: slug đã đổi, bỏ qua');
          return;
        }
        appS.chapterPages = appS.chapterPages || {};
        for (var p = 0; p < totalPages; p++) {
          if (!appS.chapterPages[p + 1]) {
            appS.chapterPages[p + 1] = chapters.slice(p * _PAGE_SIZE, (p + 1) * _PAGE_SIZE);
          }
        }
        console.log('[PLUGIN] ✅ preloaded ' + totalPages + ' pages into S.chapterPages');
      } catch(e) {
        console.log('[PLUGIN] preload err: ' + e.message);
      }
    }, 80);

    return JSON.stringify({
      id: slug,
      title: title || 'Không có tiêu đề',
      posterUrl: poster,
      backdropUrl: poster,
      description: description,
      casts: author,
      status: '',
      episode_current: totalChaptersMeta > 0 ? (totalChaptersMeta + ' chương') : '',
      chapterMeta: chapterMeta,
      servers: [{
        name: "Danh sách chương",
        episodes: firstPageChapters,
        chapterPagination: chapterMeta
      }]
    });
  } catch(e) {
    console.log('[PLUGIN] parseMovieDetail ERROR: ' + e.message);
    return JSON.stringify({
      id: _extractSlug(apiUrl) || 'error',
      title: 'Lỗi: ' + e.message,
      posterUrl: '',
      chapterMeta: null,
      servers: []
    });
  }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER PAGE — v13 (trả về slice theo page)
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
  console.log('[PLUGIN] parseChapterPageResponse url=' + url);

  /* Extract page number từ fake query param ?pluginPage=N */
  var pageNum = 1;
  var m = url.match(/[?&]pluginPage=(\d+)/);
  if (m) pageNum = parseInt(m[1], 10) || 1;

  if (!_cachedChapters || _cachedChapters.length === 0) {
    console.log('[PLUGIN] ⚠️ no cached chapters');
    return JSON.stringify([]);
  }

  var start = (pageNum - 1) * _PAGE_SIZE;
  var end = start + _PAGE_SIZE;
  var slice = _cachedChapters.slice(start, end);

  console.log('[PLUGIN] returning page ' + pageNum + ' → ' + slice.length
    + ' chapters (idx ' + start + '-' + (end - 1) + ')');
  return JSON.stringify(slice);
}

/* ═══ PARSE DETAIL RESPONSE ═══ */
/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — FIX v12
   Content nằm trong div.whitespace-break-spaces.prose (plain text)
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
  try {
    var chapterTitle = '';
    var titleM = html.match(/<h1\b[^>]*>([^<]+)<\/h1>/);
    if (titleM) chapterTitle = _cleanText(titleM[1]);

    var contentHtml = '';

    /* ⭐ Selector chính: div.whitespace-break-spaces (unique) */
    var startM = html.match(/<div\b[^>]*class="[^"]*\bwhitespace-break-spaces\b[^"]*"[^>]*>/);
    if (startM) {
      var startIdx = startM.index + startM[0].length;

      /* End markers: bottom-chapter-nav hoặc </main> */
      var endIdx = html.indexOf('<div class="bottom-chapter-nav"', startIdx);
      if (endIdx < 0) endIdx = html.indexOf('</main>', startIdx);
      if (endIdx < 0) endIdx = html.length;

      var chunk = html.substring(startIdx, endIdx);

      /* Bỏ hết tag HTML bên trong (nếu có), convert <br> → \n */
      chunk = chunk.replace(/<br\s*\/?>/gi, '\n');
      chunk = chunk.replace(/<[^>]+>/g, '');

      /* Decode entities (KHÔNG decode &lt; &gt; để tránh phá HTML) */
      chunk = chunk
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&#x27;/g, "'")
        .replace(/&amp;/g, '&')
        .replace(/&nbsp;/g, ' ');

      /* Split blank lines → paragraphs */
      var paras = chunk.split(/\n\s*\n/).map(function(p){
        return p.trim();
      }).filter(function(p){
        return p.length > 0;
      });

      contentHtml = paras.map(function(p){
        return '<p>' + p + '</p>';
      }).join('');

      console.log('[PLUGIN] content extracted from whitespace-break-spaces: '
        + paras.length + ' paragraphs, ' + contentHtml.length + ' chars');
    }

    /* Fallback 1: vip-chapter-content (cho chương khác có thể dùng) */
    if (!contentHtml || contentHtml.length < 100) {
      var contentIdx = html.indexOf('vip-chapter-content');
      if (contentIdx > 0) {
        var endIdx2 = html.indexOf('bottom-chapter-nav', contentIdx);
        if (endIdx2 < 0) endIdx2 = contentIdx + 500000;
        var chunk2 = html.substring(contentIdx, endIdx2);
        var paragraphs = [];
        var pRe = /<p\b[^>]*>([\s\S]*?)<\/p>/g;
        var pm;
        while ((pm = pRe.exec(chunk2)) !== null) {
          var inner = pm[1].trim();
          if (!inner) continue;
          if (inner.indexOf('btn-unlock') > -1) continue;
          if (inner.indexOf('Chương này đã khoá') > -1) continue;
          paragraphs.push('<p>' + inner + '</p>');
        }
        contentHtml = paragraphs.join('');
      }
    }

    /* Fallback 2: article.prose */
    if (!contentHtml || contentHtml.length < 100) {
      var proseM = html.match(/<article\b[^>]*class="[^"]*prose[^"]*"[^>]*>([\s\S]*?)<\/article>/);
      if (proseM) contentHtml = proseM[1];
    }

    /* Clean */
    contentHtml = contentHtml.replace(/<script[\s\S]*?<\/script>/gi, '');
    contentHtml = contentHtml.replace(/<style[\s\S]*?<\/style>/gi, '');

    if (!contentHtml || contentHtml.length < 50) {
      contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Chương này cần đăng nhập.</p>';
    }

    console.log('[PLUGIN] parseDetailResponse → ' + contentHtml.length + ' chars');

    return JSON.stringify({
      isEmbed: false,
      content: contentHtml,
      title: chapterTitle
    });
  } catch(e) {
    console.log('[PLUGIN] parseDetailResponse ERROR: ' + e.message);
    return JSON.stringify({ isEmbed: false, content: '<p>Lỗi: ' + e.message + '</p>' });
  }
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}