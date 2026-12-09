/* ═══════════════════════════════════════════════════════════════
   TRUYENFULL.LIVE — VAAPP NOVEL PLUGIN
   Web:     https://truyenfull.live
   Type:    NOVEL
   Mode:    pattern (chương tuyến tính chuong-1 → chuong-N)
   Author:  VAAPP Plugin
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://truyenfull.live";
var TAB_SIZE = 100;
var CHAPTER_URL_PATTERN = BASEURL + "/{slug}/chuong-{N}/";
var POSTER_SIZE = "=w250-h360-c";

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
  return JSON.stringify({
    "id": "truyenfull",
    "name": "TruyenFull",
    "version": "1.2.1",
    "author": "VAAPP Plugin",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/truyenfull.png",
    "isEnabled": true,
    "isAdult": false,
    "type": "NOVEL",
    "layoutType": "VERTICAL",
    "readerElement": "#chapter-c",
    "adblock": true,
    "debug": true
  });
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */

/* Fix poster ngang → dọc */
function _fixPoster(url) {
  if (!url || typeof url !== 'string') return '';
  url = url.trim();
  if (!url) return '';
  if (url.indexOf('googleusercontent') === -1) return url;

  var replaced = url.replace(/=w\d+-h\d+-c/, POSTER_SIZE);
  if (replaced !== url) return replaced;

  replaced = url.replace(/=s\d+(-c)?/, POSTER_SIZE);
  if (replaced !== url) return replaced;

  if (url.indexOf('=') === -1) return url + POSTER_SIZE;
  return url;
}

/* ⭐ Đọc tổng chương từ datasend (đã đóng gói ở parseListResponse) */
function _getTotalFromDatasend(datasend) {
  if (!datasend) return 0;
  try {
    var obj = JSON.parse(datasend);
    if (obj && typeof obj.lastChapter === 'number' && obj.lastChapter > 0) {
      return obj.lastChapter;
    }
  } catch (e) {}
  return 0;
}

/* ⭐ Extract slug + last chapter từ URL chương cuối */
function _extractLastChapter(chapterUrl, slugPath) {
  if (!chapterUrl) return 0;
  var m = chapterUrl.match(/\/chuong-(\d+)\/?/);
  if (!m) return 0;
  var n = parseInt(m[1], 10);
  if (!n || n <= 0) return 0;
  return n;
}

/* ═══════════════════════════════════════════════════════════════
   HOME SECTIONS
   ═══════════════════════════════════════════════════════════════ */
function getHomeSections() {
  return JSON.stringify([
    { "slug": "/danh-sach/truyen-moi/",      "title": "Truyện Mới Cập Nhật", "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-hot/",      "title": "Truyện Hot",          "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-full/",     "title": "Truyện Full",         "type": "Horizontal" },
    { "slug": "/danh-sach/tien-hiep-hay/",   "title": "Tiên Hiệp Hay",       "type": "Horizontal" },
    { "slug": "/danh-sach/kiem-hiep-hay/",   "title": "Kiếm Hiệp Hay",       "type": "Horizontal" },
    { "slug": "/danh-sach/ngon-tinh-hay/",   "title": "Ngôn Tình Hay",       "type": "Horizontal" },
    { "slug": "/danh-sach/ngon-tinh-sung/",  "title": "Ngôn Tình Sủng",      "type": "Horizontal" },
    { "slug": "/danh-sach/ngon-tinh-nguoc/", "title": "Ngôn Tình Ngược",     "type": "Horizontal" },
    { "slug": "/danh-sach/dam-my-hay/",      "title": "Đam Mỹ Hay",          "type": "Horizontal" },
    { "slug": "/danh-sach/dam-my-hai/",      "title": "Đam Mỹ Hài",          "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-teen-hay/", "title": "Truyện Teen Hay",     "type": "Horizontal" }
  ]);
}

/* ═══════════════════════════════════════════════════════════════
   PRIMARY CATEGORIES
   ═══════════════════════════════════════════════════════════════ */
function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/the-loai/tien-hiep/",   "name": "Tiên Hiệp" },
    { "slug": "/the-loai/kiem-hiep/",   "name": "Kiếm Hiệp" },
    { "slug": "/the-loai/ngon-tinh/",   "name": "Ngôn Tình" },
    { "slug": "/the-loai/dam-my/",      "name": "Đam Mỹ" },
    { "slug": "/the-loai/quan-truong/", "name": "Quan Trường" },
    { "slug": "/the-loai/vong-du/",     "name": "Võng Du" },
    { "slug": "/the-loai/khoa-huyen/",  "name": "Khoa Huyễn" },
    { "slug": "/the-loai/he-thong/",    "name": "Hệ Thống" },
    { "slug": "/the-loai/huyen-huyen/", "name": "Huyền Huyễn" },
    { "slug": "/the-loai/di-gioi/",     "name": "Dị Giới" },
    { "slug": "/the-loai/di-nang/",     "name": "Dị Năng" },
    { "slug": "/the-loai/quan-su/",     "name": "Quân Sự" },
    { "slug": "/the-loai/lich-su/",     "name": "Lịch Sử" },
    { "slug": "/the-loai/xuyen-khong/", "name": "Xuyên Không" },
    { "slug": "/the-loai/xuyen-sach/",  "name": "Xuyên Sách" },
    { "slug": "/the-loai/xuyen-nhanh/", "name": "Xuyên Nhanh" },
    { "slug": "/the-loai/trong-sinh/",  "name": "Trọng Sinh" },
    { "slug": "/the-loai/trinh-tham/",  "name": "Trinh Thám" },
    { "slug": "/the-loai/tham-hiem/",   "name": "Thám Hiểm" },
    { "slug": "/the-loai/linh-di/",     "name": "Linh Dị" },
    { "slug": "/the-loai/nguoc/",       "name": "Ngược" },
    { "slug": "/the-loai/sung/",        "name": "Sủng" },
    { "slug": "/the-loai/cung-dau/",    "name": "Cung Đấu" },
    { "slug": "/the-loai/nu-cuong/",    "name": "Nữ Cường" },
    { "slug": "/the-loai/gia-dau/",     "name": "Gia Đấu" },
    { "slug": "/the-loai/do-thi/",      "name": "Đô Thị" },
    { "slug": "/the-loai/hai-huoc/",    "name": "Hài Hước" },
    { "slug": "/the-loai/dien-van/",    "name": "Điền Văn" },
    { "slug": "/the-loai/co-dai/",      "name": "Cổ Đại" },
    { "slug": "/the-loai/mat-the/",     "name": "Mạt Thế" },
    { "slug": "/the-loai/truyen-teen/", "name": "Truyện Teen" },
    { "slug": "/the-loai/light-novel/", "name": "Light Novel" },
    { "slug": "/the-loai/viet-nam/",    "name": "Việt Nam" },
    { "slug": "/the-loai/tuong-lai/",   "name": "Tương Lai" },
    { "slug": "/the-loai/giai-tri/",    "name": "Giải Trí" },
    { "slug": "/the-loai/doan-van/",    "name": "Đoản Văn" },
    { "slug": "/the-loai/truyen-ngan/", "name": "Truyện Ngắn" },
    { "slug": "/the-loai/khac/",        "name": "Khác" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({ "category": JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   URL GENERATORS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
  try {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch (e) {}
    var path = slug || '/danh-sach/truyen-moi/';
    if (path.indexOf('http') === 0) path = path.replace(BASEURL, '');
    path = path.replace(/^\/+/, '/').replace(/\/+$/, '');
    var url = BASEURL + path + '/';
    if (page > 1) url += 'trang-' + page + '/';
    return url;
  } catch (e) {
    return BASEURL + '/danh-sach/truyen-moi/';
  }
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch (e) {}
  var kw = encodeURIComponent(keyword || '');
  if (page > 1) return BASEURL + '/tim-kiem/trang-' + page + '/?tukhoa=' + kw;
  return BASEURL + '/tim-kiem/?tukhoa=' + kw;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/' + String(slug).replace(/^\/+/, '').replace(/\/+$/, '') + '/';
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST — ⭐ Đóng gói lastChapter vào datasend
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
  try {
    var $doc = _$(html);
    var items = [];
    var seen = {};

    function addItem(href, title, poster, extra) {
      if (!href || !title) return;
      var fullUrl = href.indexOf('http') === 0 ? href : BASEURL + href;
      var id = fullUrl
        .replace(BASEURL, '')
        .replace(/^\/+|\/+$/g, '')
        .split('?')[0]
        .split('#')[0];
      if (!id || seen[id]) return;
      seen[id] = 1;

      /* ⭐ Đóng gói lastChapter vào datasend */
      var ds = '';
      var lastCh = (extra && extra.lastChapter) || 0;
      if (lastCh > 0) {
        ds = JSON.stringify({ lastChapter: lastCh });
      }

      items.push({
        id: id,
        title: title,
        posterUrl: _fixPoster(poster || ''),
        quality: (extra && extra.quality) || '',
        episode_current: lastCh > 0 ? (lastCh + ' chương') : ((extra && extra.chapter) || ''),
        description: (extra && extra.author) || '',
        year: '',
        datasend: ds
      });
    }

    /* ⭐ Helper: parse last chapter từ khối .col-xs-2.text-info */
    function getLastChapterFromRow(row) {
      /* Ưu tiên selector .col-xs-2.text-info chứa link chương cuối */
      var found = 0;
      row.find('.col-xs-2.text-info a').each(function () {
        var href = this.attr('href') || '';
        var m = href.match(/\/chuong-(\d+)\/?/);
        if (m) {
          var n = parseInt(m[1], 10);
          if (n > found) found = n;
        }
      });
      /* Fallback: quét mọi <a> trong row */
      if (found === 0) {
        row.find('a').each(function () {
          var href = this.attr('href') || '';
          var m = href.match(/\/chuong-(\d+)\/?/);
          if (m) {
            var n = parseInt(m[1], 10);
            if (n > found) found = n;
          }
        });
      }
      return found;
    }

    /* 1) List chuẩn — .list-truyen .row */
    $doc.find('.list-truyen .row').each(function () {
      var a = this.find('.truyen-title a').first();
      var href = a.attr('href');
      var title = a.text().trim();
      if (!href || !title) return;

      var cover = this.find('img').attr('data-src')
               || this.find('img').attr('src')
               || this.find('.lazyimg').attr('data-image')
               || this.find('.lazyimg').attr('data-desk-image')
               || '';

      var author = (this.find('.author').text() || '').trim();
      var lastCh = getLastChapterFromRow(this);

      var labels = [];
      if (this.find('.label-full').length > 0) labels.push('Full');
      if (this.find('.label-hot').length > 0)  labels.push('Hot');
      if (this.find('.label-new').length > 0)  labels.push('New');

      addItem(href, title, cover, {
        quality: labels.join(' '),
        lastChapter: lastCh,
        author: author
      });
    });

    /* 2) Trang chủ — .index-intro .item */
    $doc.find('.index-intro .item').each(function () {
      var a = this.find('a').first();
      var href = a.attr('href');
      var title = this.find('.title h3').text().trim();
      var poster = this.find('img').attr('src') || this.find('img').attr('data-src') || '';
      var lastCh = getLastChapterFromRow(this);
      addItem(href, title, poster, { lastChapter: lastCh });
    });

    /* 3) Thumbnail grid — .list-thumbnail a */
    $doc.find('.list-thumbnail a').each(function () {
      var href = this.attr('href');
      var title = this.find('h3').text().trim();
      if (!href || !title) return;
      var cover = this.find('[data-image]').attr('data-image')
               || this.find('[data-desk-image]').attr('data-desk-image')
               || this.find('img').attr('src')
               || '';
      var caption = (this.find('small').text() || '').replace(/\s+/g, ' ').trim();
      /* Caption dạng "Full - 1077 chương" → parse số */
      var lastCh = 0;
      var mc = caption.match(/(\d+)\s*chương/i);
      if (mc) lastCh = parseInt(mc[1], 10) || 0;
      addItem(href, title, cover, { chapter: caption, lastChapter: lastCh });
    });

    return JSON.stringify({
      items: items,
      pagination: {
        currentPage: 1,
        totalPages: 9999,
        totalItems: items.length,
        itemsPerPage: 30
      }
    });
  } catch (e) {
    return JSON.stringify({
      items: [],
      pagination: { currentPage: 1, totalPages: 1 }
    });
  }
}

function parseSearchResponse(html, apiUrl, datasend) {
  return parseListResponse(html, apiUrl, datasend);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL — PATTERN MODE
   ⭐ Ưu tiên đọc lastChapter từ datasend (truyền từ list)
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  var $doc = _$(html);

  /* Title */
  var title = $doc.find('.col-info-desc .title').first().text().trim();
  if (!title) title = $doc.find('h3.title').first().text().trim();
  if (!title) {
    var mt = html.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i);
    if (mt) title = mt[1].trim();
  }

  /* Poster */
  var poster = '';
  var mp = html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i);
  if (mp) poster = mp[1];
  if (!poster) poster = $doc.find('.book img').first().attr('src') || '';
  poster = _fixPoster(poster);

  /* Author */
  var author = $doc.find('.info a[itemprop="author"]').first().text().trim();

  /* Genres */
  var genreLinks = [];
  $doc.find('.info a[itemprop="genre"]').each(function () {
    var name = this.text().trim();
    var href = (this.attr('href') || '').replace(BASEURL, '');
    if (name && href) genreLinks.push('[' + name + '](' + href + ')');
  });
  var category = genreLinks.join(', ');

  /* Status */
  var status = $doc.find('.info .text-success').first().text().trim();

  /* Description */
  var description = '';
  $doc.find('.desc-text p').each(function () {
    var t = this.text().trim();
    if (t && t.indexOf('truyen full') !== 0 && t.indexOf('truyenfull') !== 0) {
      description += t + '\n\n';
    }
  });
  if (!description) description = $doc.find('.desc-text').text().trim();
  description = description.replace(/\s+\n/g, '\n').trim();
  if (description.length > 4000) description = description.slice(0, 4000) + '...';

  /* Slug */
  var slugPath = (apiUrl || '')
    .replace(BASEURL, '')
    .replace(/^\/+|\/+$/g, '')
    .split('?')[0]
    .split('#')[0];

  /* ⭐ TỔNG SỐ CHƯƠNG — ưu tiên datasend, fallback đọc DOM */
  var totalChapters = _getTotalFromDatasend(datasend);

  if (totalChapters <= 0) {
    /* Fallback 1: đọc #total-page × pageSize (estimate) */
    var totalPages = 0;
    var tpVal = $doc.find('#total-page').first().attr('value');
    if (tpVal) totalPages = parseInt(tpVal, 10) || 0;

    var pageSize = $doc.find('.list-chapter li a').length;
    if (pageSize === 0) pageSize = 50;

    if (totalPages > 1) {
      /* Fetch trang cuối để đếm chính xác */
      try {
        var lastPageUrl = BASEURL + '/' + slugPath + '/trang-' + totalPages + '/';
        var res = httpRequest(lastPageUrl, { method: 'GET' });
        if (res && res.isSuccessful && res.body) {
          var $last = _$(res.body);
          var lastCount = $last.find('.list-chapter li a').length;
          if (lastCount > 0) {
            totalChapters = (totalPages - 1) * pageSize + lastCount;
          }
        }
      } catch (e) {}
      if (totalChapters <= 0) totalChapters = totalPages * pageSize;
    } else if (totalPages === 1) {
      totalChapters = $doc.find('.list-chapter li a').length;
    }

    /* Fallback cuối: đếm max chuong-N trong HTML trang detail (trang 1) */
    if (totalChapters <= 0) {
      var maxN = 0;
      $doc.find('.list-chapter li a').each(function () {
        var href = this.attr('href') || '';
        var m = href.match(/\/chuong-(\d+)\/?/);
        if (m) {
          var n = parseInt(m[1], 10);
          if (n > maxN) maxN = n;
        }
      });
      totalChapters = maxN;
    }
  }

  console.log('[truyenfull] detail slug=' + slugPath + ' totalChapters=' + totalChapters
    + ' (from ' + (datasend ? 'datasend' : 'DOM') + ')');

  /* ⭐ Generate episodes */
  var episodes = [];
  for (var n = 1; n <= totalChapters; n++) {
    var urlN = CHAPTER_URL_PATTERN
      .replace(/\{slug\}/g, slugPath)
      .replace(/\{N\}/g, String(n));
    episodes.push({
      id: urlN,
      name: 'Chương ' + n,
      slug: 'chuong-' + n
    });
  }

  var chapterMeta = {
    mode: 'pattern',
    totalChapters: totalChapters,
    tabSize: TAB_SIZE,
    slug: slugPath,
    chapterUrlPattern: CHAPTER_URL_PATTERN
  };

  return JSON.stringify({
    id: slugPath,
    title: title || 'Không có tiêu đề',
    posterUrl: poster,
    backdropUrl: poster,
    description: description,
    category: category,
    casts: author,
    status: status,
    episode_current: totalChapters > 0 ? (totalChapters + ' chương') : '',
    chapterMeta: chapterMeta,
    servers: [
      {
        name: "Danh sách chương",
        episodes: episodes,
        chapterPagination: chapterMeta
      }
    ]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER PAGE — không dùng ở pattern mode
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
  try {
    var $doc = _$(html);
    var arr = [];
    $doc.find('.list-chapter li a').each(function () {
      var href = this.attr('href');
      var name = (this.text() || '').replace(/\s+/g, ' ').trim();
      if (!href) return;
      var fullUrl = href.indexOf('http') === 0 ? href : BASEURL + href;
      var slug = fullUrl.replace(/\/$/, '').split('/').pop() || ('chuong-' + (arr.length + 1));
      arr.push({
        id: fullUrl,
        name: name || ('Chương ' + (arr.length + 1)),
        slug: slug
      });
    });
    return JSON.stringify(arr);
  } catch (e) {
    return JSON.stringify([]);
  }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER CONTENT
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
  try {
    var $doc = _$(html);

    var contentEl = $doc.find('#chapter-c');
    var contentHtml = contentEl.html() || '';

    if (!contentHtml || contentHtml.length < 100) {
      contentEl = $doc.find('.chapter-c');
      contentHtml = contentEl.html() || '';
    }

    if (!contentHtml || contentHtml.length < 100) {
      contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Không tải được nội dung chương</p>';
    }

    contentHtml = contentHtml
      .replace(/<div id="ads-chapter-top"><\/div>/gi, '')
      .replace(/<div id="ads-chapter-bottom"><\/div>/gi, '')
      .replace(/<script[\s\S]*?<\/script>/gi, '')
      .replace(/<style[\s\S]*?<\/style>/gi, '')
      .replace(/<iframe[\s\S]*?<\/iframe>/gi, '')
      .replace(/Chữ\s*to\s*Tối\s*Chữ\s*nhỏ/gi, '')
      .replace(/❊\s*❊\s*❊/g, '')
      .replace(/^[\s\u00a0]+/, '')
      .trim();

    var chapterTitle = $doc.find('.chapter-title').first().text().trim();
    var bookTitle = $doc.find('.truyen-title').first().text().trim();

    return JSON.stringify({
      isEmbed: false,
      content: contentHtml,
      title: chapterTitle,
      bookTitle: bookTitle
    });
  } catch (e) {
    return JSON.stringify({
      isEmbed: false,
      content: '<p>Lỗi parse: ' + ((e && e.message) || e) + '</p>'
    });
  }
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}