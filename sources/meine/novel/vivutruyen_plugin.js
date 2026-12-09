/* ═══════════════════════════════════════════════════════════════
   VIVUTRuyEN.COM — VAAPP NOVEL PLUGIN v8.0.0
   - Native fetch không có x-requested-with → tự re-fetch qua /p
   - Cache META + TAB vào localStorage TTL 1 ngày
   - Tab 1 = web page cuối (chương 1-100)
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://vivutruyen.com";
var PROXY_P  = "https://tester.alokillgtv04.workers.dev/p";
var PROXY_P2 = "https://tester.alokillgtv.workers.dev/p";
var PROXY_API  = "https://tester.alokillgtv04.workers.dev/api/proxy";
var PROXY_API2 = "https://tester.alokillgtv.workers.dev/api/proxy";
var CACHE_TTL = 24 * 60 * 60 * 1000;

/* ═══════════════════════════════════════════════════════════════
   CACHE HELPERS
   ═══════════════════════════════════════════════════════════════ */

/* ─── Meta cache (bookId, totalPages, totalChapters) ─── */
function _cacheGetMeta(slug) {
  try {
    var raw = localStorage.getItem('vvt_meta_' + slug);
    if (!raw) return null;
    var o = JSON.parse(raw);
    if (!o || !o.ts || Date.now() - o.ts > CACHE_TTL) return null;
    return o;
  } catch(e) { return null; }
}
function _cacheSetMeta(slug, data) {
  try {
    data.ts = Date.now();
    localStorage.setItem('vvt_meta_' + slug, JSON.stringify(data));
  } catch(e) {}
}

/* ─── Per-tab cache (chapters list của từng page) ─── */
function _cacheGetTab(slug, page) {
  try {
    var raw = localStorage.getItem('vvt_tab_' + slug + '_' + page);
    if (!raw) return null;
    var o = JSON.parse(raw);
    if (!o || !o.ts || Date.now() - o.ts > CACHE_TTL) return null;
    return o.chapters || null;
  } catch(e) { return null; }
}
function _cacheSetTab(slug, page, chapters) {
  try {
    localStorage.setItem('vvt_tab_' + slug + '_' + page, JSON.stringify({
      ts: Date.now(),
      chapters: chapters
    }));
  } catch(e) {}
}

/* ─── Dọn cache hết hạn khi load plugin ─── */
(function _cleanOldCache() {
  try {
    var now = Date.now(), del = [];
    for (var i = 0; i < localStorage.length; i++) {
      var k = localStorage.key(i);
      if (k && (k.indexOf('vvt_meta_') === 0 || k.indexOf('vvt_tab_') === 0)) {
        try {
          var o = JSON.parse(localStorage.getItem(k));
          if (!o || !o.ts || now - o.ts > CACHE_TTL) del.push(k);
        } catch(e) { del.push(k); }
      }
    }
    del.forEach(function(k){ localStorage.removeItem(k); });
    if (del.length) console.log('[VVT] cleaned ' + del.length + ' stale cache');
  } catch(e) {}
})();

/* ═══════════════════════════════════════════════════════════════
   BASE64 + PROXY HELPERS
   ═══════════════════════════════════════════════════════════════ */

function _b64url(str) {
  try {
    return btoa(unescape(encodeURIComponent(str)))
      .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  } catch(e) { return ''; }
}

function _vvtHeaders(referer) {
  return {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Referer': referer || BASEURL + '/',
    'accept': '*/*',
    'accept-language': 'vi-VN,vi;q=0.9',
    'priority': 'u=1, i',
    'sec-ch-ua': '"Chromium";v="131", "Not_A Brand";v="24", "Microsoft Edge Simulate";v="131", "Lemur";v="131"',
    'sec-ch-ua-mobile': '?0',
    'sec-ch-ua-platform': '"Android"',
    'sec-fetch-dest': 'empty',
    'sec-fetch-mode': 'cors',
    'sec-fetch-site': 'same-origin',
    'x-requested-with': 'XMLHttpRequest'
  };
}

function _unwrapProxyResp(raw) {
  if (!raw) return '';
  try {
    var w = JSON.parse(raw);
    if (w && typeof w === 'object' && 'data' in w) {
      return typeof w.data === 'string' ? w.data : JSON.stringify(w.data);
    }
  } catch(e) {}
  return raw;
}

function _syncGetP(targetUrl, referer) {
  var payloadObj = {
    url: targetUrl,
    method: 'GET',
    headers: _vvtHeaders(referer),
    body: null,
    via: 'direct'
  };
  var b64 = _b64url(JSON.stringify(payloadObj));
  if (!b64) { console.log('[VVT] b64 fail'); return ''; }

  var ts = Date.now();
  var urls = [
    PROXY_P  + '?d=' + encodeURIComponent(b64) + '&_t=' + ts,
    PROXY_P2 + '?d=' + encodeURIComponent(b64) + '&_t=' + ts
  ];

  for (var i = 0; i < urls.length; i++) {
    try {
      var xhr = new XMLHttpRequest();
      xhr.open('GET', urls[i], false);
      xhr.send(null);
      if (xhr.status < 200 || xhr.status >= 300) {
        console.log('[VVT] /p#' + (i+1) + ' HTTP ' + xhr.status);
        continue;
      }
      var text = _unwrapProxyResp(xhr.responseText);
      if (text && text.length > 2000) {
        if (text.indexOf('contentstory') > -1 && text.indexOf('chapter-list') === -1) {
          console.log('[VVT] /p#' + (i+1) + ' HOMEPAGE');
          continue;
        }
        return text;
      }
    } catch(e) {
      console.log('[VVT] /p#' + (i+1) + ' err: ' + e.message);
    }
  }
  return '';
}

function _syncGetApi(targetUrl, referer) {
  var payload = {
    targetUrl: targetUrl,
    method: 'GET',
    customHeaders: _vvtHeaders(referer),
    requestBody: null,
    fallbackOnError: true
  };
  var urls = [PROXY_API, PROXY_API2];
  for (var i = 0; i < urls.length; i++) {
    try {
      var xhr = new XMLHttpRequest();
      xhr.open('POST', urls[i], false);
      xhr.setRequestHeader('Content-Type', 'application/json');
      xhr.send(JSON.stringify(payload));
      if (xhr.status < 200 || xhr.status >= 300) continue;
      var text = _unwrapProxyResp(xhr.responseText);
      if (text && text.length > 2000) {
        if (text.indexOf('contentstory') > -1 && text.indexOf('chapter-list') === -1) continue;
        return text;
      }
    } catch(e) {}
  }
  return '';
}

function _syncGet(targetUrl, referer) {
  var text = _syncGetP(targetUrl, referer);
  if (text && text.length > 2000) return text;
  console.log('[VVT] /p fail → thử /api');
  return _syncGetApi(targetUrl, referer);
}

/* ═══════════════════════════════════════════════════════════════
   MANIFEST / SECTIONS / CATEGORIES
   ═══════════════════════════════════════════════════════════════ */

function getManifest() {
  return JSON.stringify({
    "id": "vivutruyen", "name": "Vivu Truyện", "version": "8.0.1",
    "author": "VAAPP Plugin", "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/vivutruyen.png",
    "isEnabled": true, "isAdult": false, "type": "NOVEL",
    "layoutType": "VERTICAL", "readerElement": ".truyen",
    "adblock": true, "debug": true
  });
}

function getHomeSections() {
  return JSON.stringify([
    { "slug": "/the-loai/tat-ca",  "title": "Truyện Mới",  "type": "Grid" },
    { "slug": "/the-loai/tien-hiep",   "title": "Tiên Hiệp",     "type": "Grid" },
    { "slug": "/the-loai/kiem-hiep",   "title": "Kiếm Hiệp",     "type": "Grid" },
    { "slug": "/the-loai/huyen-huyen", "title": "Huyền Huyễn",   "type": "Grid" },
    { "slug": "/the-loai/do-thi",      "title": "Đô Thị",        "type": "Grid" },
    { "slug": "/the-loai/ngon-tinh",   "title": "Ngôn Tình",     "type": "Grid" },
    { "slug": "/the-loai/khoa-huyen",  "title": "Khoa Huyễn",    "type": "Grid" },
    { "slug": "/the-loai/xuyen-khong", "title": "Xuyên Không",   "type": "Grid" },
    { "slug": "/the-loai/trong-sinh",  "title": "Trọng Sinh",    "type": "Grid" },
    { "slug": "/the-loai/di-gioi",     "title": "Dị Giới",       "type": "Grid" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/the-loai/tien-hiep",   "name": "Tiên Hiệp" },
    { "slug": "/the-loai/kiem-hiep",   "name": "Kiếm Hiệp" },
    { "slug": "/the-loai/huyen-huyen", "name": "Huyền Huyễn" },
    { "slug": "/the-loai/do-thi",      "name": "Đô Thị" },
    { "slug": "/the-loai/ngon-tinh",   "name": "Ngôn Tình" },
    { "slug": "/the-loai/khoa-huyen",  "name": "Khoa Huyễn" },
    { "slug": "/the-loai/xuyen-khong", "name": "Xuyên Không" },
    { "slug": "/the-loai/trong-sinh",  "name": "Trọng Sinh" },
    { "slug": "/the-loai/di-gioi",     "name": "Dị Giới" },
    { "slug": "/the-loai/linh-di",     "name": "Linh Dị" },
    { "slug": "/the-loai/di-nang",     "name": "Dị Năng" },
    { "slug": "/the-loai/vo-hiep",     "name": "Võ Hiệp" },
    { "slug": "/the-loai/sac-hiep",    "name": "Sắc Hiệp" },
    { "slug": "/the-loai/he-thong",    "name": "Hệ Thống" },
    { "slug": "/the-loai/dong-nhan",   "name": "Đồng Nhân" },
    { "slug": "/the-loai/vong-du",     "name": "Võng Du" },
    { "slug": "/the-loai/chuyen-sinh", "name": "Chuyển Sinh" },
    { "slug": "/the-loai/huyen-ao",    "name": "Huyền Ảo" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */

function getUrlList(slug, filtersJson) {
  if (!slug) return BASEURL + "/";
  if (slug.indexOf('http') === 0) return slug;

  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}

  var base = BASEURL + (slug.charAt(0) === '/' ? slug : '/' + slug);
  base = base.replace(/\/+$/, '');

  if (page <= 1) return base + '/';

  /* vivutruyen path-based: /the-loai/tien-hiep/2 */
  return base + '/' + page;
}

function getUrlSearch(kw) {
  return BASEURL + '/search?k=' + encodeURIComponent(kw || '');
}

function getUrlDetail(slug) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/truyen/' + slug.replace(/^\/+/, '');
}

/* ═══════════════════════════════════════════════════════════════
   TEXT / URL HELPERS
   ═══════════════════════════════════════════════════════════════ */

function _cleanText(s) {
  return String(s || '').replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ')
    .replace(/&agrave;/g, 'à').replace(/&aacute;/g, 'á').replace(/&acirc;/g, 'â')
    .replace(/&atilde;/g, 'ã').replace(/&egrave;/g, 'è').replace(/&eacute;/g, 'é')
    .replace(/&ecirc;/g, 'ê').replace(/&igrave;/g, 'ì').replace(/&iacute;/g, 'í')
    .replace(/&ograve;/g, 'ò').replace(/&oacute;/g, 'ó').replace(/&ocirc;/g, 'ô')
    .replace(/&otilde;/g, 'õ').replace(/&ugrave;/g, 'ù').replace(/&uacute;/g, 'ú')
    .replace(/&yacute;/g, 'ý').replace(/&eth;/g, 'đ')
    .replace(/&#(\d+);/g, function(m, d){ return String.fromCharCode(parseInt(d,10)); })
    .replace(/\s+/g, ' ').trim();
}

function _fullUrl(url) {
  if (!url) return '';
  if (url.indexOf('http') === 0) return url;
  if (url.indexOf('//') === 0) return 'https:' + url;
  if (url.indexOf('/') === 0) return BASEURL + url;
  return BASEURL + '/' + url;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST
   ═══════════════════════════════════════════════════════════════ */

function parseListResponse(html, apiUrl) {
  try {
    /* 1. Cắt block <div class="truyen-list">...</div> */
    var listIdx = html.indexOf('class="truyen-list');
    if (listIdx < 0) {
      console.log('[VVT] ⚠️ không tìm thấy .truyen-list');
      return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
    var chunk = html.substring(listIdx);

    /* 2. Cắt trước pagination / tag block / clear */
    var cutMarkers = ['class="phan-trang"', 'class="tag tag-name', '<div style="clear: both"'];
    var minCut = chunk.length;
    for (var k = 0; k < cutMarkers.length; k++) {
      var ix = chunk.indexOf(cutMarkers[k]);
      if (ix > 0 && ix < minCut) minCut = ix;
    }
    chunk = chunk.substring(0, minCut);

    /* 3. Split theo từng item wrap */
    var items = [], seen = {};
    var parts = chunk.split(/<div\s+class="list-truyen-item-wrap[^"]*"\s*>/i);

    for (var i = 1; i < parts.length; i++) {
      var part = parts[i];
      if (!part || part.length < 40) continue;

      /* Lấy slug từ link <a href="/truyen/{slug}"> đầu tiên */
      var aM = part.match(/<a\s+[^>]*href="\/truyen\/([^"\/?#]+)"/i);
      if (!aM) continue;
      var slug = aM[1];
      if (!slug || seen[slug]) continue;

      /* Title: ưu tiên <h3><a>title</a></h3> */
      var title = '';
      var h3M = part.match(/<h3[^>]*>\s*<a[^>]*>([\s\S]*?)<\/a>/i);
      if (h3M) title = _cleanText(h3M[1]);
      if (!title) {
        var altM = part.match(/<img[^>]+alt="([^"]+)"/i);
        if (altM) title = _cleanText(altM[1]).replace(/\s*đọc online\s*$/i, '').trim();
      }
      if (!title || title.length < 2 || title.length > 250) continue;

      /* Poster từ img trong /upload/cover */
      var poster = '';
      var imgM = part.match(/<img[^>]+src="([^"]*\/upload\/cover[^"]+)"/i);
      if (imgM) poster = _fullUrl(imgM[1]);

      seen[slug] = true;
      items.push({ id: slug, title: title, posterUrl: poster });
    }

    /* 4. Pagination */
    var totalPages = 1, pm;
    var pgRe = /data-ci-pagination-page="(\d+)"/g;
    while ((pm = pgRe.exec(html)) !== null) {
      var n = parseInt(pm[1], 10);
      if (n > totalPages) totalPages = n;
    }
    if (totalPages === 1 && html.indexOf('rel="next"') > -1) totalPages = 2;

    /* 5. Current page — vivutruyen dùng path-based /{page} */
    var curPage = 1;
    var url = apiUrl || '';
    var slashPage = url.match(/\/(\d+)\/?$/);
    if (slashPage) curPage = parseInt(slashPage[1], 10);
    var queryPage = url.match(/[?&]page=(\d+)/);
    if (queryPage) curPage = parseInt(queryPage[1], 10);

    console.log('[VVT] parseList: ' + items.length + ' items | page ' + curPage + '/' + totalPages);
    return JSON.stringify({
      items: items,
      pagination: { currentPage: curPage, totalPages: totalPages, totalItems: items.length, itemsPerPage: 20 }
    });
  } catch(e) {
    console.log('[VVT] parseList ERR: ' + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTERS — hỗ trợ single + double quote
   ═══════════════════════════════════════════════════════════════ */

function _parseChapterItems(html, slug) {
  var chapters = [], seen = {};
  if (!html || !slug) return chapters;

  var slugEsc = slug.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  var urlFilter = new RegExp('^/truyen/' + slugEsc + '/chuong-');

  /* Regex 1: <a href="...">text</a> (single + double quote) */
  var re1 = /<a\s+[^>]*href\s*=\s*['"]([^'"]*\/chuong-[^'"]+)['"][^>]*>([\s\S]*?)<\/a>/gi;
  var m;
  while ((m = re1.exec(html)) !== null) {
    var href = m[1];
    var clean = href.replace(BASEURL, '');
    if (!urlFilter.test(clean)) continue;
    var numM = clean.match(/\/chuong-(\d+)(?:[-\/]|$)/);
    if (!numM) continue;
    var num = parseInt(numM[1], 10);
    if (!num || seen[num]) continue;
    seen[num] = true;
    chapters.push({
      id: _fullUrl(href),
      name: _cleanText(m[2]) || ('Chương ' + num),
      slug: clean.split('/').pop(),
      number: num
    });
  }

  /* Fallback: bắt mọi /truyen/{slug}/chuong-N… */
  if (chapters.length === 0) {
    var re2 = new RegExp('/truyen/' + slugEsc + '/chuong-(\\d+)([^"\'\\s<>]*)', 'gi');
    while ((m = re2.exec(html)) !== null) {
      var n2 = parseInt(m[1], 10);
      if (!n2 || seen[n2]) continue;
      seen[n2] = true;
      var fullSlug = 'chuong-' + m[1] + (m[2] || '');
      chapters.push({
        id: BASEURL + '/truyen/' + slug + '/' + fullSlug,
        name: 'Chương ' + n2,
        slug: fullSlug,
        number: n2
      });
    }
  }

  chapters.sort(function(a, b){ return a.number - b.number; });
  return chapters;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL
   ═══════════════════════════════════════════════════════════════ */

function parseMovieDetail(html, apiUrl) {
  console.log('[VVT] ========== parseMovieDetail v8 ==========');
  try {
    var slug = '';
    var slugM = apiUrl.match(/\/truyen\/([^\/?#]+)/);
    if (slugM) slug = slugM[1];
    console.log('[VVT] slug=' + slug);

    var title = '';
    var titleM = html.match(/<h1[^>]*>([^<]+)<\/h1>/);
    if (titleM) title = _cleanText(titleM[1]);

    var poster = '';
    var picM = html.match(/<div class="book-info-pic">[\s\S]*?<img[^>]+src="([^"]+)"/);
    if (picM) poster = _fullUrl(picM[1]);
    if (!poster) {
      var ogM = html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/);
      if (ogM) poster = ogM[1];
    }

    var author = '';
    var authorM = html.match(/Tác giả\s*[:：]\s*<a[^>]*>([^<]+)<\/a>/i);
    if (authorM) author = _cleanText(authorM[1]);

    var description = '';
    var descM = html.match(/<div itemprop="description">([\s\S]*?)<\/div>/);
    if (descM) description = _cleanText(descM[1]);
    if (description.length > 2000) description = description.slice(0, 2000) + '...';

    var totalChapters = 0;
    var totM = html.match(/Số chương\s*[:：]\s*(\d+)/i);
    if (totM) totalChapters = parseInt(totM[1], 10);

    var status = '';
    var stM = html.match(/<span class="label-status">([^<]+)<\/span>/);
    if (stM) status = _cleanText(stM[1]);

    var catArr = [], catRe = /<a\s+class="label-tag"[^>]*>([^<]+)<\/a>/g, catM;
    while ((catM = catRe.exec(html)) !== null) catArr.push(_cleanText(catM[1]));
    var category = catArr.join(', ');

    /* ─── Check META cache ─── */
    var cached = _cacheGetMeta(slug);
    var bookId, totalPages, tab1;

    if (cached && cached.totalPages >= 1) {
      bookId = cached.bookId;
      totalPages = cached.totalPages;
      console.log('[VVT] ⚡ META CACHE HIT totalPages=' + totalPages);
    } else {
      console.log('[VVT] cache MISS → parse meta');
      bookId = '';
      var slugEsc = slug.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      var bidM = html.match(new RegExp('/truyen/' + slugEsc + '/(\\d+)/'));
      if (bidM) bookId = bidM[1];
      console.log('[VVT] bookId=' + bookId);

      totalPages = 1; var pm;
      var pgRe = /data-ci-pagination-page="(\d+)"/g;
      while ((pm = pgRe.exec(html)) !== null) {
        var n = parseInt(pm[1], 10);
        if (n > totalPages) totalPages = n;
      }
      if (bookId) {
        var upRe = new RegExp('/truyen/' + slugEsc + '/' + bookId + '/(\\d+)', 'g');
        while ((pm = upRe.exec(html)) !== null) {
          var n2 = parseInt(pm[1], 10);
          if (n2 > totalPages) totalPages = n2;
        }
      }
      if (totalPages <= 1 && totalChapters > 100) totalPages = Math.ceil(totalChapters / 100);
      console.log('[VVT] totalPages=' + totalPages);

      _cacheSetMeta(slug, { bookId: bookId, totalPages: totalPages, totalChapters: totalChapters });
    }

    /* ─── Fetch tab 1 (= web page cuối, chương 1-100) ─── */
    tab1 = _cacheGetTab(slug, totalPages);
    if (tab1 && tab1.length > 0) {
      console.log('[VVT] ⚡ TAB 1 CACHE HIT: ' + tab1.length);
    } else {
      tab1 = [];
      if (bookId) {
        var lastUrl = BASEURL + '/truyen/' + slug + '/' + bookId + '/' + totalPages;
        console.log('[VVT] fetch page cuối: ' + lastUrl);
        var lastHtml = _syncGet(lastUrl, BASEURL + '/truyen/' + slug);
        console.log('[VVT] response len=' + (lastHtml ? lastHtml.length : 0));
        if (lastHtml && lastHtml.length > 3000) {
          tab1 = _parseChapterItems(lastHtml, slug);
          if (tab1.length > 0) _cacheSetTab(slug, totalPages, tab1);
        }
      }
      if (tab1.length === 0) tab1 = _parseChapterItems(html, slug);
    }

    if (tab1.length > 0) {
      console.log('[VVT] ⭐ tab1: ' + tab1.length + ' chapters ('
        + tab1[0].number + '-' + tab1[tab1.length-1].number + ')');
    } else {
      console.log('[VVT] ⚠️ tab1 EMPTY');
    }

    var chapterMeta = {
      mode: 'server',
      totalPages: totalPages,
      pageSize: 100,
      pageUrlPattern: BASEURL + '/truyen/{slug}/{page}',
      slug: slug + '/' + (bookId || '1'),
      pageDirection: 'desc',
      totalChapters: totalChapters || tab1.length,
      firstPageChapters: tab1
    };

    return JSON.stringify({
      id: slug,
      title: title || 'Không có tiêu đề',
      posterUrl: poster,
      backdropUrl: poster,
      description: description,
      casts: author,
      category: category,
      status: status,
      episode_current: totalChapters > 0 ? (totalChapters + ' chương') : '',
      chapterMeta: chapterMeta,
      servers: [{
        name: "Danh sách chương",
        episodes: tab1,
        chapterPagination: chapterMeta
      }]
    });
  } catch(e) {
    console.log('[VVT] ERR: ' + e.message);
    return JSON.stringify({ id: '', title: 'Lỗi: ' + e.message, posterUrl: '', chapterMeta: null, servers: [] });
  }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER PAGE — v8: check cache → native HTML → re-fetch /p
   ═══════════════════════════════════════════════════════════════ */

function parseChapterPageResponse(html, url) {
  console.log('[VVT] parseChapterPage url=' + url);

  /* Parse URL: /truyen/{slug}/{bookId}/{page} */
  var m = url.match(/\/truyen\/([^\/]+)\/(\d+)\/(\d+)/);
  if (!m) {
    console.log('[VVT] ⚠️ URL không khớp pattern /truyen/{slug}/{bookId}/{page}');
    return JSON.stringify([]);
  }
  var slug = m[1];
  var bookId = m[2];
  var page = parseInt(m[3], 10);
  console.log('[VVT] slug=' + slug + ' bookId=' + bookId + ' page=' + page);

  /* ⭐ Cache hit → trả ngay */
  var cached = _cacheGetTab(slug, page);
  if (cached && cached.length > 0) {
    console.log('[VVT] ⚡ TAB CACHE HIT: ' + cached.length);
    return JSON.stringify(cached);
  }

  /* Kiểm tra HTML native: nếu có chapter-list + chap-item → dùng luôn */
  var useNative = html && html.indexOf('chapter-list') > -1
                  && html.indexOf('chap-item') > -1;
  var workHtml = html;

  if (!useNative) {
    console.log('[VVT] ⚠️ native fetch không có chapter-list → re-fetch qua /p');
    var realUrl = BASEURL + '/truyen/' + slug + '/' + bookId + '/' + page;
    var reReferer = BASEURL + '/truyen/' + slug;
    var realHtml = _syncGet(realUrl, reReferer);
    console.log('[VVT] re-fetch len=' + (realHtml ? realHtml.length : 0));
    if (realHtml && realHtml.length > 3000 && realHtml.indexOf('chap-item') > -1) {
      workHtml = realHtml;
      console.log('[VVT] ✅ re-fetch OK');
    } else {
      console.log('[VVT] ❌ re-fetch fail, parse native HTML');
    }
  } else {
    console.log('[VVT] native fetch OK');
  }

  var chapters = _parseChapterItems(workHtml, slug);
  console.log('[VVT] → ' + chapters.length + ' chapters ('
    + (chapters[0] ? chapters[0].number : '?') + '-'
    + (chapters[chapters.length-1] ? chapters[chapters.length-1].number : '?') + ')');

  /* Cache lại cho lần sau */
  if (chapters.length > 0) {
    _cacheSetTab(slug, page, chapters);
  }

  return JSON.stringify(chapters);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — nội dung chương
   ═══════════════════════════════════════════════════════════════ */

function parseDetailResponse(html, apiUrl) {
  try {
    var chapterTitle = '';
    var tM = html.match(/<span class="current-chapter">([^<]+)<\/span>/);
    if (tM) chapterTitle = _cleanText(tM[1]);
    if (!chapterTitle) {
      var t2M = html.match(/<title>([^<]+)<\/title>/);
      if (t2M) chapterTitle = _cleanText(t2M[1]);
    }

    var contentHtml = '';
    var truyenM = html.match(/<div\s+class="truyen"[^>]*>([\s\S]*?)<\/div>/);
    if (truyenM) {
      var chunk = truyenM[1].replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '');
      chunk = chunk
        .replace(/&quot;/g, '"').replace(/&#39;/g, "'")
        .replace(/&amp;/g, '&').replace(/&nbsp;/g, ' ')
        .replace(/&agrave;/g, 'à').replace(/&aacute;/g, 'á').replace(/&acirc;/g, 'â')
        .replace(/&atilde;/g, 'ã').replace(/&egrave;/g, 'è').replace(/&eacute;/g, 'é')
        .replace(/&ecirc;/g, 'ê').replace(/&igrave;/g, 'ì').replace(/&iacute;/g, 'í')
        .replace(/&ograve;/g, 'ò').replace(/&oacute;/g, 'ó').replace(/&ocirc;/g, 'ô')
        .replace(/&otilde;/g, 'õ').replace(/&ugrave;/g, 'ù').replace(/&uacute;/g, 'ú')
        .replace(/&yacute;/g, 'ý').replace(/&eth;/g, 'đ')
        .replace(/&#(\d+);/g, function(mm, d){ return String.fromCharCode(parseInt(d,10)); })
        .replace(/&#x([0-9a-fA-F]+);/g, function(mm, h){ return String.fromCharCode(parseInt(h,16)); });

      var lines = chunk.split('\n');
      var paras = [], buf = '';
      for (var i = 0; i < lines.length; i++) {
        var ln = lines[i].replace(/[ \t]+/g, ' ').trim();
        if (ln) buf = buf ? (buf + ' ' + ln) : ln;
        else if (buf) { paras.push(buf); buf = ''; }
      }
      if (buf) paras.push(buf);
      paras = paras.filter(function(p, idx){
        if (idx < 3 && /^Chương\s+\d+/i.test(p)) return false;
        return true;
      });
      contentHtml = paras.map(function(p){ return '<p>' + p + '</p>'; }).join('');
    }

    if (!contentHtml || contentHtml.length < 50) {
      contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Không lấy được nội dung.</p>';
    }
    return JSON.stringify({ isEmbed: false, content: contentHtml, title: chapterTitle });
  } catch(e) {
    return JSON.stringify({ isEmbed: false, content: '<p>Lỗi: ' + e.message + '</p>' });
  }
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}