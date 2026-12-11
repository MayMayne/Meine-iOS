/* ═══════════════════════════════════════════════════════════════
   VAAPP NOVEL PLUGIN TEMPLATE
   2 CƠ CHẾ LẤY DANH SÁCH CHƯƠNG — CHỌN 1 TRONG 2
   ═══════════════════════════════════════════════════════════════
   
   ┌─ CHẾ ĐỘ 1: "pattern" ─────────────────────────────────────┐
   │  Dùng khi URL chương tuân theo pattern cố định:          │
   │    https://site.com/truyen-abc/chuong-1/                  │
   │    https://site.com/truyen-abc/chuong-2/                  │
   │    https://site.com/truyen-abc/chuong-999/                │
   │  → Generate 3820 chapters ngay, KHÔNG fetch gì            │
   │  → UI chia tab 100 chương/tab                             │
   │  → Nhanh nhất, nhưng chỉ dùng được khi web có pattern     │
   └────────────────────────────────────────────────────────────┘
   
   ┌─ CHẾ ĐỘ 2: "server" ──────────────────────────────────────┐
   │  Dùng khi web chia danh sách chương thành nhiều TRANG:    │
   │    https://site.com/truyen-abc/          (trang 1: c1-20) │
   │    https://site.com/truyen-abc/2/        (trang 2: c21-40)│
   │    https://site.com/truyen-abc/3/        (trang 3: c41-60)│
   │  → Lazy load: chỉ fetch trang 1 khi mở detail             │
   │  → UI chia tab 20 chương/tab (y như web)                  │
   │  → Khi user bấm tab khác → fetch thêm                     │
   └────────────────────────────────────────────────────────────┘
*/

/* ⭐═══════════ ĐỔI Ở ĐÂY: 'pattern' hoặc 'server' ═══════════ */
var CHAPTER_MODE = 'pattern';
/* ⭐══════════════════════════════════════════════════════════ */

var BASEURL = "https://webnovel.vn";

/* ─── Khi dùng "pattern", điền vào đây ─── */
/* Pattern URL chương, {slug} và {N} sẽ được thay */
var CHAPTER_URL_PATTERN = BASEURL + "/{slug}/chuong-{N}/";

/* ─── Khi dùng "server", điền vào đây ─── */
/* Pattern URL trang danh sách chương, {slug} và {page} sẽ được thay */
var CHAPTER_PAGE_URL_PATTERN = BASEURL + "/{slug}/{page}/";
var CHAPTER_PAGE_SIZE = 20;   /* Bao nhiêu chương / trang */

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
  return JSON.stringify({
    "id": "webnovel",
    "name": "WebNovel.vn",
    "version": "1.4.0",
    "author": "VAAPP Plugin",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://cdn.webnovel.vn/assets/images/webnovel.svg",
    "isEnabled": true,
    "isAdult": false,
    "type": "NOVEL",
    "layoutType": "VERTICAL",
    "readerElement": "#chapter-c",
    "adblock": true,
    "debug": true
  });
}

function getHomeSections() {
  return JSON.stringify([
    { "slug": "/truyen-moi-dang/",            "title": "Truyện Mới Đăng",  "type": "Horizontal" },
    { "slug": "/truyen-duoc-yeu-thich-nhat/", "title": "Truyện Yêu Thích", "type": "Horizontal" },
    { "slug": "/truyen-duoc-xem-nhieu-nhat/", "title": "Truyện Xem Nhiều", "type": "Horizontal" },
    { "slug": "/truyen-full/",                "title": "Truyện Full",      "type": "Horizontal" },
    { "slug": "/tien-hiep/",                  "title": "Tiên Hiệp",        "type": "Horizontal" },
    { "slug": "/kiem-hiep/",                  "title": "Kiếm Hiệp",        "type": "Horizontal" },
    { "slug": "/ngon-tinh/",                  "title": "Ngôn Tình",        "type": "Horizontal" },
    { "slug": "/xuyen-khong/",                "title": "Xuyên Không",      "type": "Horizontal" },
    { "slug": "/trong-sinh/",                 "title": "Trọng Sinh",       "type": "Horizontal" },
    { "slug": "/dien-van/",                   "title": "Điền Văn",         "type": "Horizontal" },
    { "slug": "/huyen-huyen/",                "title": "Huyền Huyễn",      "type": "Horizontal" },
    { "slug": "/co-dai/",                     "title": "Cổ Đại",           "type": "Horizontal" },
    { "slug": "/hien-dai/",                   "title": "Hiện Đại",         "type": "Horizontal" },
    { "slug": "/tong-tai/",                   "title": "Tổng Tài",         "type": "Horizontal" },
    { "slug": "/do-thi/",                     "title": "Đô Thị",           "type": "Horizontal" },
    { "slug": "/quan-truong/",                "title": "Quan Trường",      "type": "Horizontal" },
    { "slug": "/lich-su/",                    "title": "Lịch Sử",          "type": "Horizontal" },
    { "slug": "/thap-nien-60-70-80/",         "title": "Thập Niên 60-70-80","type": "Horizontal" },
    { "slug": "/he-thong/",                   "title": "Hệ Thống",         "type": "Horizontal" },
    { "slug": "/vong-du/",                    "title": "Võng Du",          "type": "Horizontal" },
    { "slug": "/sach-hay/",                   "title": "Sách Hay",         "type": "Horizontal" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/tien-hiep/",            "name": "Tiên Hiệp" },
    { "slug": "/kiem-hiep/",            "name": "Kiếm Hiệp" },
    { "slug": "/ngon-tinh/",            "name": "Ngôn Tình" },
    { "slug": "/xuyen-khong/",          "name": "Xuyên Không" },
    { "slug": "/trong-sinh/",           "name": "Trọng Sinh" },
    { "slug": "/dien-van/",             "name": "Điền Văn" },
    { "slug": "/huyen-huyen/",          "name": "Huyền Huyễn" },
    { "slug": "/co-dai/",               "name": "Cổ Đại" },
    { "slug": "/hien-dai/",             "name": "Hiện Đại" },
    { "slug": "/tong-tai/",             "name": "Tổng Tài" },
    { "slug": "/do-thi/",               "name": "Đô Thị" },
    { "slug": "/quan-truong/",          "name": "Quan Trường" },
    { "slug": "/lich-su/",              "name": "Lịch Sử" },
    { "slug": "/thap-nien-60-70-80/",   "name": "Thập Niên 60-70-80" },
    { "slug": "/he-thong/",             "name": "Hệ Thống" },
    { "slug": "/vong-du/",              "name": "Võng Du" },
    { "slug": "/tam-linh/",             "name": "Tâm Linh" },
    { "slug": "/kinh-doanh/",           "name": "Kinh Doanh" },
    { "slug": "/phat-trien-ban-than/",  "name": "Bản Thân" },
    { "slug": "/sach-hay/",             "name": "Sách Hay" }
  ]);
}

function getFilterConfig() {
  var cats = JSON.parse(getPrimaryCategories());
  return JSON.stringify({ category: cats });
}

function getUrlList(slug, filtersJson) {
  try {
    if (slug && slug.indexOf('http') === 0) return slug;
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
    var url = BASEURL + (slug || '/truyen-moi-dang/');
    if (page > 1) url += (url.indexOf('?') >= 0 ? '&' : '?') + 'page=' + page;
    return url;
  } catch(e) { return BASEURL; }
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  var url = BASEURL + '/tim-kiem/?tukhoa=' + encodeURIComponent(keyword || '');
  if (page > 1) url += '&page=' + page;
  return url;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/' + slug.replace(/^\/+/, '');
}

/* ─── PARSE LIST ─── */
function parseListResponse(html, apiUrl, datasend) {
  try {
    var $doc = _$(html);
    var items = [];

    $doc.find('.new__carousel-item').each(function() {
      var a = this.find('a').first();
      var href = a.attr('href');
      var title = this.find('.book-card__title').text().trim();
      var poster = this.find('img').attr('data-src') || this.find('img').attr('src');
      if (!href || !title) return;
      var id = href.replace(BASEURL, '').replace(/^\/|\/$/g, '');
      var status = this.find('.status__text').text().trim();
      var totalChap = this.find('.catx-meta__text').last().text().trim();
      items.push({
        id: id, title: title, posterUrl: poster || '',
        quality: status || '', episode_current: totalChap || '',
        year: '', lang: ''
      });
    });

    if (items.length === 0) {
      $doc.find('.ranking__card').each(function() {
        var a = this.find('a').first();
        var href = a.attr('href');
        var title = this.find('.ranking__name').text().trim();
        var poster = this.find('img').attr('src') || this.find('img').attr('data-src');
        if (!href || !title) return;
        var id = href.replace(BASEURL, '').replace(/^\/|\/$/g, '');
        var status = this.find('.status__text').text().trim();
        items.push({
          id: id, title: title, posterUrl: poster || '',
          quality: status || '', episode_current: '', year: '', lang: ''
        });
      });
    }

    if (items.length === 0) {
      $doc.find('.catx-card__wrapper').each(function() {
        var a = this.find('a').first();
        var href = a.attr('href');
        var title = this.find('.catx-card__title').text().trim();
        var poster = this.find('img').attr('data-src') || this.find('img').attr('src');
        if (!href || !title) return;
        var id = href.replace(BASEURL, '').replace(/^\/|\/$/g, '');
        var desc = this.find('.catx-card__desc').text().trim().slice(0, 100);
        items.push({
          id: id, title: title, posterUrl: poster || '',
          quality: '', episode_current: '', year: '', lang: '', description: desc
        });
      });
    }

    if (items.length === 0) {
      $doc.find('.blog-item').each(function() {
        var href = this.attr('href');
        var title = this.find('.blog-content h3').text().trim();
        if (!href || !title) return;
        var id = href.replace(BASEURL, '').replace(/^\/|\/$/g, '');
        items.push({
          id: id, title: title, posterUrl: '',
          quality: 'BLOG', episode_current: '', year: '', lang: ''
        });
      });
    }

    if (items.length === 0) {
      $doc.find('.book-listing').each(function() {
        var a = this.find('a').first();
        var href = a.attr('href');
        var title = this.find('.book-listing__title').text().trim();
        var poster = this.find('img').attr('data-src') || this.find('img').attr('src');
        if (!href || !title) return;
        var id = href.replace(BASEURL, '').replace(/^\/|\/$/g, '');
        var excerpt = this.find('.book-listing__excerpt').text().trim();
        items.push({
          id: id, title: title, posterUrl: poster || '',
          quality: '', episode_current: '', year: '', lang: '', description: excerpt
        });
      });
    }

    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: 9999, totalItems: items.length, itemsPerPage: 20 }
    });
  } catch(e) {
    return JSON.stringify({
      items: [{ id: apiUrl || 'error', title: 'Lỗi parse', posterUrl: '' }],
      pagination: { currentPage: 1, totalPages: 1 }
    });
  }
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER LIST — DÙNG CHUNG CHO CẢ 2 MODE
   Tách thành hàm riêng để tái sử dụng.
   ═══════════════════════════════════════════════════════════════ */
function _parseChapterList($doc) {
  var arr = [];
  $doc.find('.chapter-item__link').each(function() {
    var href = this.attr('href');
    var name = this.find('.chapter-item__title').text().trim();
    var idx = this.find('.chapter-item__index').text().trim();
    if (!href) return;
    var fullUrl = href.indexOf('http') === 0 ? href : BASEURL + href;
    var slug = fullUrl.split('/').filter(Boolean).pop() || ('chuong-' + (arr.length + 1));
    arr.push({
      id: fullUrl,
      name: name || ('Chương ' + (idx || (arr.length + 1))),
      slug: slug
    });
  });
  return arr;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL — ĐIỀU HƯỚNG 2 CHẾ ĐỘ Ở ĐÂY
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  log("parseMovieDetail mode=" + CHAPTER_MODE + " url=" + apiUrl);

  var $doc = _$(html);

  var title    = $doc.find('.book-detail__title').text().trim();
  var poster   = $doc.find('.book-detail__cover img').attr('src') || '';
  var author   = $doc.find('.book-detail__author a').text().trim();
  var status   = $doc.find('.book-detail__status .status__text').text().trim();

  var genreLinks = [];
  $doc.find('.book-detail__genres a').each(function() {
    var name = this.text().trim();
    var href = this.attr('href').replace(BASEURL, '');
    if (name) genreLinks.push('[' + name + '](' + href + ')');
  });
  var category = genreLinks.join(', ');

  var rating = '';
  var totalChaps = '';
  $doc.find('.book-detail__stat-text').each(function() {
    var t = this.text().trim();
    if (t.indexOf('chương') !== -1) totalChaps = t;
    else if (t.indexOf('.') !== -1 && !isNaN(parseFloat(t))) rating = t;
  });

  var description = $doc.find('.book-detail__summary').text().trim();
  if (description.length > 2000) description = description.slice(0, 2000) + '...';

  /* ─── Xác định slug ─── */
  var slugPath = apiUrl.replace(BASEURL, '').replace(/^\/+|\/+$/g, '').split('?')[0];

  /* ═══════════════════════════════════════════════════════════
     ĐIỀU HƯỚNG — CHẾ ĐỘ 'pattern'
     ═══════════════════════════════════════════════════════════ */
  var episodes = [];
  var chapterPagination = {};

  if (CHAPTER_MODE === 'pattern') {
    /* ─── Đếm tổng số chương ─── */
    var total = 0;
    var m = (totalChaps || '').match(/(\d+)/);
    if (m) total = parseInt(m[1], 10);

    /* Fallback: max index từ page 1 */
    if (total === 0) {
      $doc.find('.chapter-item__link').each(function() {
        var href = this.attr('href') || '';
        var mm = href.match(/chuong-(\d+)/);
        if (mm) {
          var n = parseInt(mm[1], 10);
          if (n > total) total = n;
        }
      });
    }

    log("pattern mode → generate " + total + " chapters");

    /* ─── Generate toàn bộ ─── */
    for (var n = 1; n <= total; n++) {
      var urlN = CHAPTER_URL_PATTERN
        .replace(/\{slug\}/g, slugPath)
        .replace(/\{N\}/g, String(n));
      episodes.push({
        id: urlN,
        name: 'Chương ' + n,
        slug: 'chuong-' + n
      });
    }

    chapterPagination = {
      mode: 'pattern',
      totalChapters: total,
      tabSize: 100
    };

  /* ═══════════════════════════════════════════════════════════
     ĐIỀU HƯỚNG — CHẾ ĐỘ 'server'
     ═══════════════════════════════════════════════════════════ */
  } else {
    /* Chỉ parse chapters trang hiện tại (page 1) */
    episodes = _parseChapterList($doc);
    log("server mode → page 1 has " + episodes.length + " chapters");

    /* ─── Xác định tổng số trang từ pagination ─── */
    var totalPages = 1;

    /* Tìm max từ attribute */
    $doc.find('.pagination__jump-btn').each(function() {
      var mx = this.attr('data-max');
      if (mx) totalPages = Math.max(totalPages, parseInt(mx, 10));
    });
    if (totalPages === 1) {
      $doc.find('.pagination__input').each(function() {
        var mx = this.attr('max');
        if (mx) totalPages = Math.max(totalPages, parseInt(mx, 10));
      });
    }
    /* Fallback: từ totalChaps */
    if (totalPages === 1 && totalChaps) {
      var mt = totalChaps.match(/(\d+)/);
      if (mt) {
        var tc = parseInt(mt[1], 10);
        totalPages = Math.ceil(tc / CHAPTER_PAGE_SIZE);
      }
    }

    log("server mode → totalPages=" + totalPages + " pageSize=" + CHAPTER_PAGE_SIZE);

    chapterPagination = {
      mode: 'server',
      totalPages: totalPages,
      pageSize: CHAPTER_PAGE_SIZE,
      pageUrlPattern: CHAPTER_PAGE_URL_PATTERN,
      chapterUrlPattern: CHAPTER_URL_PATTERN,
      slug: slugPath
    };
  }

  return JSON.stringify({
    id: slugPath,
    title: title || 'Không có tiêu đề',
    posterUrl: poster,
    backdropUrl: poster,
    description: description,
    category: category,
    casts: author,
    status: status,
    rating: rating,
    episode_current: totalChaps,
    servers: [
      {
        name: "Danh sách chương",
        episodes: episodes,
        chapterPagination: chapterPagination
      }
    ]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER PAGE RESPONSE — CHỈ DÙNG Ở CHẾ ĐỘ 'server'
   App gọi khi user bấm tab trang khác (page 2, 3, ...).
   Trả về MẢNG episodes của trang đó.
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
  log("parseChapterPageResponse: " + url);
  try {
    var $doc = _$(html);
    var list = _parseChapterList($doc);
    log("→ " + list.length + " chapters");
    return JSON.stringify(list);
  } catch(e) {
    log("parseChapterPageResponse err: " + e);
    return JSON.stringify([]);
  }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE (nội dung chương)
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
  try {
    var $doc = _$(html);

    var contentEl = $doc.find('#chapter-c');
    var contentHtml = contentEl.html() || '';

    if (!contentHtml || contentHtml.length < 100) {
      contentEl = $doc.find('.reader__content');
      contentHtml = contentEl.html() || '';
    }

    if (!contentHtml || contentHtml.length < 100) {
      var paragraphs = [];
      $doc.find('.reader__content p').each(function() {
        var t = this.text().trim();
        if (t.length > 10) paragraphs.push('<p>' + t + '</p>');
      });
      contentHtml = paragraphs.join('');
    }

    var chapterTitle = $doc.find('.reader__chapter').text().trim();
    var bookTitle = $doc.find('.reader__title a').text().trim();

    if (!contentHtml || contentHtml.length < 100) {
      contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Chương này cần mở khóa</p>';
    }

    return JSON.stringify({
      isEmbed: false,
      content: contentHtml,
      title: chapterTitle,
      bookTitle: bookTitle
    });
  } catch(e) {
    return JSON.stringify({
      isEmbed: false,
      content: '<p>Lỗi parse: ' + e + '</p>'
    });
  }
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}