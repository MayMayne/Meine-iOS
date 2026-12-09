/* ═══════════════════════════════════════════════════════════════
   TRUYENDICH.SPACE — VAAPP NOVEL PLUGIN v1.3.1
   FIX:
   1. posterUrl PHẢI là full URL (ghép BASEURL)
   2. chapterMeta PHẢI có slug + chapterUrlPattern
   3. parseListResponse có nhiều fallback
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://truyendich.space";
var CHAPTER_URL_PATTERN = BASEURL + "/doc-truyen/{slug}/chuong-{N}";

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
  return JSON.stringify({
    "id": "truyendich",
    "name": "TruyenDich.AI",
    "version": "1.3.1",
    "author": "VAAPP Plugin",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/truyendich.png",
    "isEnabled": true,
    "isAdult": false,
    "type": "NOVEL",
    "layoutType": "VERTICAL",
    "readerElement": "#original-content-tab",
    "adblock": true,
    "debug": true
  });
}

/* ═══════════════════════════════════════════════════════════════
   HOME SECTIONS
   ═══════════════════════════════════════════════════════════════ */
function getHomeSections() {
  return JSON.stringify([
    { "slug": "/danh-sach/truyen-hot",     "title": "🔥 Truyện Hot",     "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-moi",     "title": "✨ Truyện Mới",     "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-full",    "title": "✅ Truyện Full",    "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-convert", "title": "🔄 Truyện Convert", "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-dich",    "title": "🌏 Truyện Dịch",    "type": "Horizontal" },
    { "slug": "/danh-sach/truyen-dich-ai", "title": "🤖 Truyện Dịch AI", "type": "Horizontal" }
  ]);
}

/* ═══════════════════════════════════════════════════════════════
   PRIMARY CATEGORIES
   ═══════════════════════════════════════════════════════════════ */
function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/the-loai/tien-hiep",   "name": "Tiên Hiệp" },
    { "slug": "/the-loai/kiem-hiep",   "name": "Kiếm Hiệp" },
    { "slug": "/the-loai/ngon-tinh",   "name": "Ngôn Tình" },
    { "slug": "/the-loai/do-thi",      "name": "Đô Thị" },
    { "slug": "/the-loai/huyen-huyen", "name": "Huyền Huyễn" },
    { "slug": "/the-loai/vong-du",     "name": "Võng Du" },
    { "slug": "/the-loai/khoa-huyen",  "name": "Khoa Huyễn" },
    { "slug": "/the-loai/he-thong",    "name": "Hệ Thống" },
    { "slug": "/the-loai/di-gioi",     "name": "Dị Giới" },
    { "slug": "/the-loai/lich-su",     "name": "Lịch Sử" },
    { "slug": "/the-loai/quan-su",     "name": "Quân Sự" },
    { "slug": "/the-loai/trinh-tham",  "name": "Trinh Thám" },
    { "slug": "/the-loai/tham-hiem",   "name": "Thám Hiểm" },
    { "slug": "/the-loai/linh-di",     "name": "Linh Dị" },
    { "slug": "/the-loai/mat-the",     "name": "Mạt Thế" },
    { "slug": "/the-loai/xuyen-nhanh", "name": "Xuyên Nhanh" },
    { "slug": "/the-loai/nu-cuong",    "name": "Nữ Cường" },
    { "slug": "/the-loai/cung-dau",    "name": "Cung Đấu" },
    { "slug": "/the-loai/dam-my",      "name": "Đam Mỹ" },
    { "slug": "/the-loai/bach-hop",    "name": "Bách Hợp" }
  ]);
}

/* ═══════════════════════════════════════════════════════════════
   URL GENERATORS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
  if (!slug) return BASEURL;
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + slug;
}

function getUrlSearch(keyword, filtersJson) {
  return BASEURL + '/tim-kiem?q=' + encodeURIComponent(keyword || '');
}

function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/doc-truyen/' + slug;
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _cleanText(str) {
  return String(str || '')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function _extractSlug(apiUrl) {
  if (!apiUrl) return '';
  return apiUrl
    .replace(BASEURL, '')
    .replace('/doc-truyen/', '')
    .replace(/\/$/, '')
    .split('?')[0]
    .split('|')[0];
}

/* ⭐ FIX: Ghép full URL cho ảnh */
function _fullImageUrl(url) {
  if (!url) return '';
  if (url.indexOf('http://') === 0 || url.indexOf('https://') === 0) return url;
  if (url.indexOf('//') === 0) return 'https:' + url;
  if (url.indexOf('/') === 0) return BASEURL + url;
  return BASEURL + '/' + url;
}

/* ⭐ FIX: Decode URL từ escaped (Next.js đôi khi escape) */
function _unescapeUrl(s) {
  if (!s) return s;
  return s
    .replace(/\\u002F/gi, '/')
    .replace(/\\u0026/gi, '&')
    .replace(/\\\//g, '/')
    .replace(/\\"/g, '"');
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST RESPONSE — 4 fallback
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
  console.log('[PLUGIN] parseListResponse: htmlLen=' + (html ? html.length : 0));
  try {
    var items = [];
    var seen = {};

    function addItem(slug, title, poster) {
      slug = (slug || '').trim();
      title = _cleanText(title || '').trim();
      if (!slug || !title || seen[slug]) return;
      if (title.length < 2 || title.length > 250) return;
      seen[slug] = true;
      items.push({
        id: slug,
        title: title,
        posterUrl: _fullImageUrl(poster)  /* ⭐ FULL URL */
      });
    }

    /* ─── Fallback 1: <a href="/doc-truyen/slug"> ... <h1-h6> ... </a> ─── */
    var re1 = /<a\b[^>]*\bhref="[^"]*?\/doc-truyen\/([^"\/?#]+)"[^>]*>([\s\S]{0,3000}?)<\/a>/g;
    var m1;
    while ((m1 = re1.exec(html)) !== null) {
      var slug1 = m1[1];
      if (seen[slug1]) continue;
      var block1 = m1[2];

      var title1 = '';
      var hM = block1.match(/<h[1-6]\b[^>]*>([\s\S]{1,300}?)<\/h[1-6]>/);
      if (hM) title1 = _cleanText(hM[1]);
      if (!title1) {
        var altM = block1.match(/<img\b[^>]*\balt="([^"]{3,200})"/);
        if (altM) title1 = _cleanText(altM[1]).replace(/^Ảnh\s*bìa\s*truyện\s*/i, '');
      }

      var poster1 = '';
      var imgM = block1.match(/<img\b[^>]*\bsrc="([^"]+)"/);
      if (imgM) poster1 = imgM[1];

      addItem(slug1, title1, poster1);
    }
    console.log('[PLUGIN] fallback 1 (a+h): ' + items.length + ' items');

    /* ─── Fallback 2: Mọi href chứa /doc-truyen/ (kể cả không có h tag) ─── */
    if (items.length === 0) {
      var re2 = /(?:href|data-href|data-url)="[^"]*?\/doc-truyen\/([^"\/?#]+)"/g;
      var m2;
      while ((m2 = re2.exec(html)) !== null) {
        var slug2 = m2[1];
        if (seen[slug2]) continue;
        var ctx2 = html.slice(m2.index, m2.index + 3000);

        var title2 = '';
        var hM2 = ctx2.match(/<h[1-6]\b[^>]*>([\s\S]{1,300}?)<\/h[1-6]>/);
        if (hM2) title2 = _cleanText(hM2[1]);
        if (!title2) {
          var altM2 = ctx2.match(/<img\b[^>]*\balt="([^"]{3,200})"/);
          if (altM2) title2 = _cleanText(altM2[1]).replace(/^Ảnh\s*bìa\s*truyện\s*/i, '');
        }
        if (!title2) {
          var titleAttrM2 = ctx2.match(/<a\b[^>]*\btitle="([^"]{2,200})"/);
          if (titleAttrM2) title2 = _cleanText(titleAttrM2[1]);
        }

        var poster2 = '';
        var imgM2 = ctx2.match(/<img\b[^>]*\bsrc="([^"]+)"/);
        if (imgM2) poster2 = imgM2[1];

        addItem(slug2, title2, poster2);
      }
      console.log('[PLUGIN] fallback 2 (any href): ' + items.length + ' items');
    }

    /* ─── Fallback 3: Parse từ __next_f push scripts (JSON) ─── */
    if (items.length === 0) {
      try {
        var scriptRe = /self\.__next_f\.push\(\[1,"([\s\S]*?)"\]\)/g;
        var sm;
        while ((sm = scriptRe.exec(html)) !== null) {
          var chunk = sm[1]
            .replace(/\\n/g, '\n')
            .replace(/\\"/g, '"')
            .replace(/\\u002F/gi, '/')
            .replace(/\\\\/g, '\\');

          /* Tìm cặp slug + title + image */
          var objRe = /"slug":"([^"]+)"[\s\S]{0,500}?"title":"([^"]+)"[\s\S]{0,800}?"image_url":"([^"]+)"/g;
          var om;
          while ((om = objRe.exec(chunk)) !== null) {
            addItem(om[1], om[2], om[3]);
          }

          /* Pattern khác: title trước, slug sau */
          if (items.length === 0) {
            var objRe2 = /"title":"([^"]+)"[\s\S]{0,500}?"slug":"([^"]+)"[\s\S]{0,800}?"image_url":"([^"]+)"/g;
            var om2;
            while ((om2 = objRe2.exec(chunk)) !== null) {
              addItem(om2[2], om2[1], om2[3]);
            }
          }
        }
        console.log('[PLUGIN] fallback 3 (next_f): ' + items.length + ' items');
      } catch(e3) {
        console.log('[PLUGIN] fallback 3 error: ' + e3.message);
      }
    }

    /* ─── Fallback 4: Lấy từ JSON-LD ─── */
    if (items.length === 0) {
      try {
        var ldRe = /<script[^>]*type="application\/ld\+json"[^>]*>([\s\S]*?)<\/script>/g;
        var lm;
        while ((lm = ldRe.exec(html)) !== null) {
          var raw = lm[1].trim();
          var obj;
          try { obj = JSON.parse(raw); } catch(e) { continue; }
          var arr = Array.isArray(obj) ? obj : [obj];
          arr.forEach(function(o) {
            if (o && (o['@type'] === 'Book' || o['@type'] === 'CreativeWork')) {
              var url = o.url || '';
              var slug = url.split('/doc-truyen/').pop() || '';
              slug = slug.split('/')[0].split('?')[0];
              addItem(slug, o.name || o.headline, o.image);
            }
          });
        }
        console.log('[PLUGIN] fallback 4 (JSON-LD): ' + items.length + ' items');
      } catch(e4) {
        console.log('[PLUGIN] fallback 4 error: ' + e4.message);
      }
    }

    console.log('[PLUGIN] parseListResponse TOTAL: ' + items.length + ' items');

    if (items.length === 0) {
      console.log('[PLUGIN][DEBUG] html slice: ' + html.slice(0, 2000));
    }

    return JSON.stringify({
      items: items,
      pagination: {
        currentPage: 1,
        totalPages: 1,
        totalItems: items.length,
        itemsPerPage: 50
      }
    });
  } catch(e) {
    console.log('[PLUGIN] parseListResponse ERROR: ' + e.message);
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
   PARSE MOVIE DETAIL
   ⭐⭐⭐ FIX: poster full URL + chapterMeta có slug/chapterUrlPattern ⭐⭐⭐
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  console.log('[PLUGIN] ========== parseMovieDetail ==========');
  console.log('[PLUGIN] htmlLen=' + (html ? html.length : 0) + ' | apiUrl=' + apiUrl);

  try {
    var slug = _extractSlug(apiUrl);
    console.log('[PLUGIN] slug=' + slug);

    /* ═══ 1. TITLE ═══ */
    var title = '';
    var titleM = html.match(/<h1\b[^>]*class="[^"]*text-3xl[^"]*"[^>]*>([^<]+)<\/h1>/);
    if (!titleM) titleM = html.match(/<h1\b[^>]*>([^<]+)<\/h1>/);
    if (titleM) title = _cleanText(titleM[1]);
    console.log('[PLUGIN] title=[' + title + ']');

    /* ═══ 2. POSTER ═══ */
    var poster = '';
    var posterM = html.match(/<img\b[^>]*\bsrc="(\/anh-bia\/[^"?]+)/);
    if (!posterM) posterM = html.match(/src="(https?:\/\/[^"]*anh-bia[^"]+)"/);
    if (posterM) poster = posterM[1];

    /* ⭐ FIX: full URL */
    poster = _fullImageUrl(poster);
    console.log('[PLUGIN] poster=' + poster);

    /* ═══ 3. AUTHOR ═══ */
    var author = '';
    var authorM = html.match(/Tác\s*giả[\s\S]{0,800}?<p\b[^>]*>([\s\S]*?)<\/p>/i);
    if (authorM) author = _cleanText(authorM[1]);
    console.log('[PLUGIN] author=[' + author + ']');

    /* ═══ 4. TOTAL CHAPTERS ═══ */
    var totalChapters = 0;

    /* P1 */
    var chapM1 = html.match(/Số\s*chương[\s\S]{0,800}?<p\b[^>]*>([\d,\.\s]+)<\/p>/i);
    if (chapM1) {
      totalChapters = parseInt(chapM1[1].replace(/[^\d]/g, ''), 10) || 0;
      console.log('[PLUGIN] totalChapters (p1): ' + totalChapters);
    }

    /* P2 */
    if (totalChapters === 0) {
      var chapM2 = html.match(/([\d][\d,\.]{1,10})\s*chương/i);
      if (chapM2) {
        totalChapters = parseInt(chapM2[1].replace(/[^\d]/g, ''), 10) || 0;
        console.log('[PLUGIN] totalChapters (p2): ' + totalChapters);
      }
    }

    /* P3 */
    if (totalChapters === 0) {
      var links = html.match(/\/chuong-(\d+)/g);
      if (links) {
        var maxN = 0;
        for (var i = 0; i < links.length; i++) {
          var n = parseInt(links[i].replace('/chuong-', ''), 10);
          if (n > maxN) maxN = n;
        }
        if (maxN > 0) {
          totalChapters = maxN;
          console.log('[PLUGIN] totalChapters (p3): ' + totalChapters);
        }
      }
    }

    /* P4 */
    if (totalChapters === 0) {
      var jsonLdM = html.match(/"numberOfPages"\s*:\s*(\d+)/);
      if (jsonLdM) {
        totalChapters = parseInt(jsonLdM[1], 10) || 0;
        console.log('[PLUGIN] totalChapters (p4): ' + totalChapters);
      }
    }

    /* P5 */
    if (totalChapters === 0) {
      var nextM = html.match(/latest_chapter_number["\\:\s]+(\d+)/);
      if (nextM) {
        totalChapters = parseInt(nextM[1], 10) || 0;
        console.log('[PLUGIN] totalChapters (p5): ' + totalChapters);
      }
    }

    console.log('[PLUGIN] ⭐ FINAL totalChapters=' + totalChapters);

    /* ═══ 5. DESCRIPTION ═══ */
    var description = '';
    var descM = html.match(/<div\b[^>]*class="[^"]*prose[^"]*"[^>]*>([\s\S]*?)<\/div>/);
    if (descM) description = _cleanText(descM[1]);
    if (description.length > 2000) description = description.slice(0, 2000) + '...';

    /* ═══ 6. BUILD EPISODES ═══ */
    var episodes = [];
    if (totalChapters > 0 && slug) {
      for (var n = 1; n <= totalChapters; n++) {
        var chapUrl = CHAPTER_URL_PATTERN
          .replace(/\{slug\}/g, slug)
          .replace(/\{N\}/g, String(n));
        episodes.push({
          id: chapUrl,
          name: 'Chương ' + n,
          slug: 'chuong-' + n
        });
      }
    }
    console.log('[PLUGIN] Generated ' + episodes.length + ' episodes');

    /* ═══ 7. chapterMeta ⭐ FIX: thêm slug + chapterUrlPattern ═══ */
    var chapterMeta = {
      mode: 'pattern',
      totalChapters: totalChapters,
      tabSize: 100,
      /* ⭐ UI cần 2 field này để build URL chương */
      slug: slug,
      chapterUrlPattern: CHAPTER_URL_PATTERN
    };

    /* ═══ 8. RETURN ═══ */
    return JSON.stringify({
      id: slug,
      title: title || 'Không có tiêu đề',
      posterUrl: poster,
      backdropUrl: poster,
      description: description,
      casts: author,
      status: '',
      episode_current: totalChapters > 0 ? (totalChapters + ' chương') : '',

      chapterMeta: chapterMeta,

      servers: [{
        name: "Danh sách chương",
        episodes: episodes,
        chapterPagination: chapterMeta
      }]
    });

  } catch(e) {
    console.log('[PLUGIN] parseMovieDetail ERROR: ' + e.message);
    return JSON.stringify({
      id: _extractSlug(apiUrl) || 'error',
      title: 'Lỗi parse: ' + e.message,
      posterUrl: '',
      chapterMeta: null,
      servers: []
    });
  }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — Nội dung chương
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
  console.log('[PLUGIN] parseDetailResponse: htmlLen=' + (html ? html.length : 0));
  try {
    var chapterTitle = '';
    var titleM = html.match(/<h1\b[^>]*>([^<]+)<\/h1>/);
    if (titleM) chapterTitle = _cleanText(titleM[1]);

    var contentHtml = '';

    /* C1 */
    var contentM = html.match(
      /<div\b[^>]*id="original-content-tab"[^>]*>([\s\S]*?)<\/div>\s*<\/section>/
    );
    if (contentM) contentHtml = contentM[1];

    /* C2 */
    if (!contentHtml || contentHtml.length < 100) {
      var proseM = html.match(
        /<section\b[^>]*class="[^"]*prose-novel[^"]*"[^>]*>([\s\S]*?)<\/section>/
      );
      if (proseM) contentHtml = proseM[1];
    }

    /* C3 */
    if (!contentHtml || contentHtml.length < 100) {
      var blockM = html.match(
        /<div\b[^>]*id="original-content-tab"[\s\S]*?(?=<\/section>|<\/article>|<\/main>)/
      );
      if (blockM) {
        var paragraphs = [];
        var pRe = /<p\b[^>]*>([\s\S]*?)<\/p>/g;
        var pm;
        while ((pm = pRe.exec(blockM[0])) !== null) {
          var txt = _cleanText(pm[1]);
          if (txt && txt.length > 3) paragraphs.push('<p>' + txt + '</p>');
        }
        contentHtml = paragraphs.join('');
      }
    }

    /* C4 */
    if (!contentHtml || contentHtml.length < 100) {
      var contentTagM = html.match(/<content>([\s\S]*?)<\/content>/);
      if (contentTagM) contentHtml = contentTagM[1];
    }

    contentHtml = contentHtml.replace(/<\/?content>/gi, '');
    contentHtml = contentHtml.replace(/<script[\s\S]*?<\/script>/gi, '');
    contentHtml = contentHtml.replace(/<style[\s\S]*?<\/style>/gi, '');
    contentHtml = contentHtml.replace(/<p\b[^>]*>\s*<\/p>/gi, '');
    contentHtml = contentHtml.trim();

    console.log('[PLUGIN] content length=' + contentHtml.length);

    if (!contentHtml || contentHtml.length < 50) {
      contentHtml = '<p style="text-align:center;padding:40px;color:#888">'
        + '🔒 Chương này chưa có nội dung hoặc cần mở khóa.'
        + '</p>';
    }

    return JSON.stringify({
      isEmbed: false,
      content: contentHtml,
      title: chapterTitle
    });

  } catch(e) {
    return JSON.stringify({
      isEmbed: false,
      content: '<p>Lỗi parse: ' + e.message + '</p>'
    });
  }
}

function parseChapterPageResponse(html, url) {
  return JSON.stringify([]);
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}