/* Meine v5.28 JavaScriptCore DOMParser polyfill backed by native _$() */
if (typeof DOMParser === "undefined") {
  function __MNode(jq) {
    this._jq = jq;
  }
  __MNode.prototype.querySelector = function(sel) {
    if (!this._jq || !this._jq.length) return null;
    var r = this._jq.find(sel);
    return (r && r.length > 0) ? new __MNode(r.first()) : null;
  };
  __MNode.prototype.querySelectorAll = function(sel) {
    if (!this._jq || !this._jq.length) return [];
    var r = this._jq.find(sel);
    if (!r || !r.length) return [];
    var out = [];
    for (var i = 0; i < r.length; i++) out.push(new __MNode(r.eq(i)));
    return out;
  };
  __MNode.prototype.getElementById = function(id) {
    return this.querySelector("#" + String(id || "").replace(/^#/, ""));
  };
  __MNode.prototype.getAttribute = function(k) {
    if (!this._jq || !this._jq.length) return null;
    var v = this._jq.attr(k);
    return (v === undefined || v === null || v === "") ? null : String(v);
  };
  __MNode.prototype.remove = function() {
    if (this._jq && this._jq.remove) this._jq.remove();
  };
  Object.defineProperty(__MNode.prototype, "textContent", {
    get: function() { return this._jq ? String(this._jq.text() || "") : ""; }
  });
  Object.defineProperty(__MNode.prototype, "innerHTML", {
    get: function() { return this._jq ? String(this._jq.html() || "") : ""; }
  });
  Object.defineProperty(__MNode.prototype, "tagName", {
    get: function() { return (this._jq && this._jq.tagName) ? String(this._jq.tagName() || "").toUpperCase() : ""; }
  });
  Object.defineProperty(__MNode.prototype, "className", {
    get: function() { return this.getAttribute("class") || ""; }
  });
  Object.defineProperty(__MNode.prototype, "classList", {
    get: function() {
      var cls = (this.getAttribute("class") || "").split(/\s+/).filter(Boolean);
      return {
        contains: function(c) { return cls.indexOf(c) >= 0; },
        length: cls.length
      };
    }
  });
  Object.defineProperty(__MNode.prototype, "id", {
    get: function() { return this.getAttribute("id") || ""; }
  });
  Object.defineProperty(__MNode.prototype, "attributes", {
    get: function() {
      var list = [];
      try {
        var oh = (this._jq && this._jq.outerHtml) ? String(this._jq.outerHtml() || "") : "";
        var openTag = oh.match(/^<[^\s>]+([^>]*)>/);
        if (openTag && openTag[1]) {
          var re = /([a-zA-Z0-9_:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
          var m;
          while ((m = re.exec(openTag[1])) !== null) {
            list.push({ name: m[1], value: m[2] !== undefined ? m[2] : (m[3] || "") });
          }
        }
      } catch (e) {}
      return list;
    }
  });
  Object.defineProperty(__MNode.prototype, "children", {
    get: function() {
      if (!this._jq || !this._jq.children) return [];
      var ch = this._jq.children();
      var out = [];
      for (var i = 0; i < ch.length; i++) out.push(new __MNode(ch.eq(i)));
      return out;
    }
  });
  function DOMParser() {}
  DOMParser.prototype.parseFromString = function(html) {
    var root = (typeof _$ === "function") ? _$(String(html || "")) : null;
    return new __MNode(root);
  };
}

/* ═══════════════════════════════════════════════════════════════
   METRUYENHOTVN.COM — VAAPP NOVEL PLUGIN
   Type: NOVEL — Mode: pattern (chuong-N, linear 1→N)
   ═══════════════════════════════════════════════════════════════ */

const BASEURL = 'https://metruyenhotvn.com';
const TAB_SIZE = 100;
const CHAPTER_URL_PATTERN = BASEURL + '/{slug}/chuong-{N}/';
const DEFAULT_POSTER = 'https://i.ibb.co/8M1KZnV/cover-metruyenhot.png';

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */

function _padChapterNum(n) {
  const s = String(n);
  return s.length >= 2 ? s : '0' + s;
}

function _chapterUrl(slug, n) {
  return CHAPTER_URL_PATTERN
    .replace('{slug}', slug)
    .replace('{N}', _padChapterNum(n));
}

function _slugFromHref(href) {
  if (!href) return '';
  return String(href)
    .replace(BASEURL, '')
    .replace(/^\/+|\/+$/g, '')
    .split('?')[0]
    .split('#')[0];
}

function _absolute(href) {
  if (!href) return '';
  return href.startsWith('http') ? href : BASEURL + href;
}

function _qText(root, sel) {
  var el = root && root.querySelector ? root.querySelector(sel) : null;
  return el && el.textContent ? el.textContent.trim() : '';
}

/* Trích text từ <p> obfuscated (site ẩn text vào custom attribute) */
function _getParagraphText(el) {
  if (!el) return '';

  /* Tìm attribute dữ liệu (bỏ qua class / style / id / on*) */
  for (const attr of el.attributes) {
    const an = String(attr.name || '').toLowerCase();
    if (an !== 'class' && an !== 'style' && an !== 'id' && an.indexOf('on') !== 0) {
      const v = attr.value;
      if (v && v.trim()) return v.trim();
    }
  }
  return el.innerHTML.trim();
}

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */

function getManifest() {
  return JSON.stringify({
    id: 'metruyenhot',
    name: 'MeTruyenHot',
    version: '1.0.0',
    author: 'VAAPP Plugin',
    baseUrl: BASEURL,
    imageReferer: BASEURL + '/',
    iconUrl: 'https://metruyenhotvn.com/frontend/images/logo.png',
    isEnabled: true,
    isAdult: false,
    type: 'NOVEL',
    layoutType: 'VERTICAL',
    readerElement: '.chapter-c',
    adblock: true,
    debug: true
  });
}

/* ═══════════════════════════════════════════════════════════════
   HOME SECTIONS
   ═══════════════════════════════════════════════════════════════ */

function getHomeSections() {
  return JSON.stringify([
    { slug: '/danh-sach/truyen-moi-cap-nhat/', title: 'Mới Cập Nhật',    type: 'Horizontal' },
    { slug: '/danh-sach/truyen-hot/',          title: 'Truyện Hot',      type: 'Horizontal' },
    { slug: '/danh-sach/truyen-full/',         title: 'Truyện Full',     type: 'Horizontal' },
    { slug: '/danh-sach/ngon-tinh-hay/',       title: 'Ngôn Tình Hay',   type: 'Horizontal' },
    { slug: '/danh-sach/ngon-tinh-nguoc/',     title: 'Ngôn Tình Ngược', type: 'Horizontal' },
    { slug: '/danh-sach/dam-my-hay/',          title: 'Đam Mỹ Hay',      type: 'Horizontal' },
    { slug: '/danh-sach/kiem-hiep-hay/',       title: 'Kiếm Hiệp Hay',   type: 'Horizontal' },
    { slug: '/danh-sach/tien-hiep-hay/',       title: 'Tiên Hiệp Hay',   type: 'Horizontal' },
    { slug: '/danh-sach/truyen-teen-hay/',     title: 'Truyện Teen Hay', type: 'Horizontal' }
  ]);
}

/* ═══════════════════════════════════════════════════════════════
   PRIMARY CATEGORIES
   ═══════════════════════════════════════════════════════════════ */

function getPrimaryCategories() {
  const map = [
    ['sac',              'Sắc'],
    ['ngon-tinh',        'Ngôn Tình'],
    ['dam-my',           'Đam Mỹ'],
    ['do-thi',           'Đô Thị'],
    ['tong-tai',         'Tổng Tài'],
    ['o-re',             'Ở Rể'],
    ['phuc-thu',         'Phục Thù'],
    ['he-thong',         'Hệ Thống'],
    ['sang-van',         'Sảng Văn'],
    ['tu-luyen',         'Tu Luyện'],
    ['lot-xac',          'Lột Xác'],
    ['phan-dau',         'Phấn Đấu'],
    ['trung-sinh',       'Trùng Sinh'],
    ['cung-dau',         'Cung Đấu'],
    ['huyen-huyen',      'Huyền Huyễn'],
    ['kiem-hiep',        'Kiếm Hiệp'],
    ['lich-su',          'Lịch Sử'],
    ['mat-the',          'Mạt Thế'],
    ['co-dai',           'Cổ Đại'],
    ['ngot',             'Ngọt'],
    ['nguoc',            'Ngược'],
    ['nu-cuong',         'Nữ Cường'],
    ['nu-phu',           'Nữ Phụ'],
    ['quan-nhan',        'Quân Nhân'],
    ['dong-phuong',      'Đông Phương'],
    ['quan-su',          'Quân Sự'],
    ['quan-truong',      'Quan Trường'],
    ['sung',             'Sủng'],
    ['tien-hiep',        'Tiên Hiệp'],
    ['tieu-thuyet',      'Tiểu Thuyết'],
    ['tinh-yeu',         'Tình Yêu'],
    ['trong-sinh',       'Trọng Sinh'],
    ['truyen-ma-kinh-di','Truyện Ma - Kinh Dị'],
    ['truyen-ngan',      'Truyện Ngắn'],
    ['truyen-teen',      'Truyện Teen'],
    ['xuyen-khong',      'Xuyên Không'],
    ['bach-hop',         'Bách Hợp'],
    ['di-gioi',          'Dị Giới'],
    ['dien-van',         'Điền Văn'],
    ['gia-dau',          'Gia Đấu'],
    ['hai-hoc',          'Hài Hước'],
    ['hay-hot',          'Hay Hot'],
    ['hien-dai',         'Hiện Đại'],
    ['hoan-thanh',       'Hoàn Thành'],
    ['hoc-duong',        'Học Đường']
  ];
  return JSON.stringify(
    map.map(([s, n]) => ({ slug: `/the-loai/${s}/`, name: n }))
  );
}

function getFilterConfig() {
  return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   URL GENERATORS
   ═══════════════════════════════════════════════════════════════ */

function getUrlList(slug, filtersJson) {
  let page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch (e) {}
  let path = slug || '/danh-sach/truyen-moi-cap-nhat/';
  if (path.startsWith('http')) path = path.replace(BASEURL, '');
  if (!path.startsWith('/')) path = '/' + path;
  path = path.replace(/\/+$/, '');
  if (page > 1) return BASEURL + path + '?page=' + page;
  return BASEURL + path + '/';
}

function getUrlSearch(keyword, filtersJson) {
  let page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch (e) {}
  const kw = encodeURIComponent(keyword || '');
  let url = BASEURL + '/tim-truyen?q=' + kw;
  if (page > 1) url += '&page=' + page;
  return url;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.startsWith('http')) return slug;
  return BASEURL + '/' + String(slug).replace(/^\/+|\/+$/g, '') + '/';
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST — hỗ trợ 3 layout: table, grid .book-item, homepage
   ═══════════════════════════════════════════════════════════════ */

function parseListResponse(html, apiUrl, datasend) {
  try {
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const items = [];
    const seen = new Set();

    const push = (href, title, poster, extra) => {
      if (!href || !title) return;
      const full = _absolute(href);
      const slug = _slugFromHref(full);
      if (!slug || seen.has(slug)) return;
      seen.add(slug);
      items.push({
        id: slug,
        title: title.trim(),
        posterUrl: poster || DEFAULT_POSTER,
        quality: (extra && extra.quality) || '',
        episode_current: (extra && extra.chapter) || '',
        description: (extra && extra.author) || '',
        year: ''
      });
    };

    /* 1) List page table — `table.list-story-show tr` */
    doc.querySelectorAll('table.list-story-show tr').forEach(tr => {
      const a = tr.querySelector('.info h3.rv-home-a-title a, .info h3 a');
      if (!a) return;
      const img = tr.querySelector('img.image-book');
      const poster = img ? (img.getAttribute('data-src') || img.getAttribute('src') || '') : '';
      const chapA = tr.querySelector('.chap.pc a, .chap.mobile a');
      const chapter = chapA ? chapA.textContent.replace(/\s+/g, ' ').trim() : '';
      const authorEl = tr.querySelector('[itemprop="author"]');
      const author = authorEl ? authorEl.textContent.trim() : '';
      push(a.getAttribute('href'), a.textContent.trim(), poster, { chapter, author });
    });

    /* 2) Grid — `.book-item` (homepage truyện đề cử, hoàn thành, search) */
    doc.querySelectorAll('.book-item').forEach(el => {
      const a = el.querySelector('a.thumb') || el.querySelector('h3 a') || el.querySelector('.info > a');
      if (!a) return;
      const href = a.getAttribute('href');
      const titleEl = el.querySelector('.name-book') || el.querySelector('h3');
      const title = titleEl ? titleEl.textContent.trim() : '';

      const img = el.querySelector('img.image-book');
      const poster = img ? (img.getAttribute('data-src') || img.getAttribute('src') || '') : '';

      const chapEl = el.querySelector('.info .chap') || el.querySelector('.rate');
      const chapter = chapEl ? chapEl.textContent.replace(/\s+/g, ' ').trim() : '';

      push(href, title, poster, { chapter });
    });

    /* 3) Homepage newest table — `#rows-newest table tr` */
    doc.querySelectorAll('#rows-newest table tr').forEach(tr => {
      const a = tr.querySelector('.name .book-name');
      if (!a) return;
      const chapA = tr.querySelector('.chap a');
      const chapter = chapA ? chapA.getAttribute('title') || chapA.textContent.trim() : '';
      push(a.getAttribute('href'), a.textContent.trim(), '', { chapter });
    });

    return JSON.stringify({
      items,
      pagination: {
        currentPage: 1,
        totalPages: 9999,
        totalItems: items.length,
        itemsPerPage: 30
      }
    });
  } catch (e) {
    console.log('[metruyenhot] parseListResponse err: ' + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html, apiUrl, datasend) {
  return parseListResponse(html, apiUrl, datasend);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL — pattern mode
   ═══════════════════════════════════════════════════════════════ */

function parseMovieDetail(html, apiUrl, datasend) {
  const doc = new DOMParser().parseFromString(html, 'text/html');

  /* Title */
  let title = _qText(doc, '.title h1') || '';
  if (!title) {
    const m = html.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i);
    if (m) title = m[1].trim();
  }

  /* Poster */
  let poster = '';
  const img = doc.querySelector('.wrap-detail img, .summary_image img, img.lazyload');
  if (img) poster = img.getAttribute('src') || img.getAttribute('data-src') || '';
  if (!poster) {
    const m = html.match(/<meta[^>]+property="og:image[^"]*"[^>]+content="([^"]+)"/i);
    if (m) poster = m[1];
  }
  if (!poster) poster = DEFAULT_POSTER;

  /* Author */
  let author = _qText(doc, '[itemprop="author"]') || '';
  if (!author) {
    doc.querySelectorAll('.info p').forEach(p => {
      if (author) return;
      const t = p.textContent;
      if (t.includes('Tác giả')) {
        const span = p.querySelector('span');
        if (span) author = span.textContent.trim();
      }
    });
  }

  /* Genres */
  const genreLinks = [];
  doc.querySelectorAll('[itemprop="genre"]').forEach(a => {
    const name = a.textContent.trim();
    const href = (a.getAttribute('href') || '').replace(BASEURL, '');
    if (name && href) genreLinks.push(`[${name}](${href})`);
  });

  /* Status */
  const status = _qText(doc, '.status') || '';

  /* Description */
  let description = '';
  doc.querySelectorAll('.content1 p').forEach(p => {
    const t = p.textContent.trim();
    if (t) description += t + '\n\n';
  });
  if (!description) {
    description = _qText(doc, '.content1') || '';
  }
  description = description.trim();
  if (description.length > 4000) description = description.slice(0, 4000) + '...';

  /* Slug */
  const slugPath = _slugFromHref(apiUrl);

  /* ⭐ Đếm tổng chương: từ link "Mới nhất" trong .summary-content-chapter */
  let totalChapters = 0;
  const latestA = doc.querySelector('.summary-content-chapter .chapter-title, .l-chapter .chapter-title');
  if (latestA) {
    const m = (latestA.getAttribute('href') || '').match(/chuong-(\d+)/);
    if (m) totalChapters = parseInt(m[1], 10) || 0;
  }

  /* Fallback: từ danh sách chương trên trang (page 1) */
  if (totalChapters <= 0) {
    doc.querySelectorAll('.list-chap ul li a').forEach(a => {
      const m = (a.getAttribute('href') || '').match(/chuong-(\d+)/);
      if (m) {
        const n = parseInt(m[1], 10);
        if (n > totalChapters) totalChapters = n;
      }
    });
  }

  console.log(`[metruyenhot] detail slug=${slugPath} total=${totalChapters}`);

  /* Generate episodes */
  const episodes = [];
  for (let n = 1; n <= totalChapters; n++) {
    episodes.push({
      id: _chapterUrl(slugPath, n),
      name: `Chương ${n}`,
      slug: `chuong-${n}`
    });
  }

  const chapterMeta = {
    mode: 'pattern',
    totalChapters,
    tabSize: TAB_SIZE,
    slug: slugPath,
    chapterUrlPattern: CHAPTER_URL_PATTERN
  };

  return JSON.stringify({
    id: slugPath,
    title: title || 'Không có tiêu đề',
    posterUrl: poster,
    backdropUrl: poster,
    description,
    category: genreLinks.join(', '),
    casts: author,
    status,
    episode_current: totalChapters > 0 ? `${totalChapters} chương` : '',
    chapterMeta,
    servers: [{
      name: 'Danh sách chương',
      episodes,
      chapterPagination: chapterMeta
    }]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — giải obfuscated content
   ═══════════════════════════════════════════════════════════════ */

function parseDetailResponse(html, apiUrl, datasend) {
  try {
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const chapterC = doc.querySelector('.chapter-c');
    if (!chapterC) {
      console.log('[metruyenhot] no .chapter-c');
      return {};
    }

    /* ⭐ 1) Trích nội dung Shadow DOM từ <script> cuối trang */
    let shadowContent = '';
    const shadowMatch = html.match(/var\s+contentS\s*=\s*'((?:[^'\\]|\\.)*)'/);
    if (shadowMatch) {
      /* Unescape JS string literal */
      let raw = shadowMatch[1]
        .replace(/\\'/g, "'")
        .replace(/\\"/g, '"')
        .replace(/\\n/g, '\n')
        .replace(/\\r/g, '')
        .replace(/\\\//g, '/')
        .replace(/\\\\/g, '\\');

      /* Parse các <p> bên trong shadow */
      const sdoc = new DOMParser().parseFromString('<root>' + raw + '</root>', 'text/html');
      const root = sdoc.querySelector('root');
      const parts = [];
      if (root) {
        Array.from(root.querySelectorAll('p')).forEach(p => {
          const txt = _getParagraphText(p);
          if (txt && !p.classList.contains('ms-b')) {
            parts.push('<p>' + txt + '</p>');
          }
        });
      }
      shadowContent = parts.join('\n');
    }

    /* ⭐ 2) Parse nội dung chính của .chapter-c (giữ nguyên order) */
    const parts = [];
    const chNodes = chapterC.children ? Array.from(chapterC.children) : [];
    chNodes.forEach(el => {
      const tag = String(el.tagName || '').toUpperCase();
      /* Placeholder shadow → inject shadowContent */
      if (tag === 'DIV' && el.id === 'content-metruyenhot') {
        if (shadowContent) parts.push(shadowContent);
        return;
      }

      if (tag !== 'P') return;

      /* Skip junk "Bạn đang đọc truyện mới tại Metruyen_hot..." */
      if (el.classList && el.classList.contains('ms-b')) return;

      /* Bỏ các <p> chỉ chứa whitespace */
      const text = _getParagraphText(el);
      if (!text) return;

      parts.push('<p>' + text + '</p>');
    });

    if (!parts.length) {
      const rawSecMatch = html.match(/<div[^>]*class=["'][^"']*chapter-c[^"']*["'][^>]*>([\s\S]*?)<\/div>/i);
      const rawSec = rawSecMatch ? rawSecMatch[1] : (chapterC.innerHTML || '');
      if (rawSec) {
        const pRe = /<p\b([^>]*)>([\s\S]*?)<\/p>/gi;
        let pm;
        while ((pm = pRe.exec(rawSec)) !== null) {
          const attrs = pm[1] || '';
          if (/class=["'][^"']*ms-b/i.test(attrs)) continue;
          let txt = String(pm[2] || '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
          if (!txt) {
            const am = attrs.match(/\s+([a-z]{5,})=["']([^"']{2,})["']/i);
            if (am && am[1] !== 'style' && am[1] !== 'class' && am[1] !== 'onmousedown' && am[1] !== 'onselectstart' && am[1] !== 'oncopy' && am[1] !== 'oncut') {
              txt = am[2].trim();
            }
          }
          if (txt && !/metruyen_?hot|bạn đang đọc truyện/i.test(txt)) {
            parts.push('<p>' + txt + '</p>');
          }
        }
      }
      if (shadowContent) parts.push(shadowContent);
    }

    const content = parts.join('\n');

    if (!content || content.length < 50) {
      console.log('[metruyenhot] content too short: ' + content.length);
      return JSON.stringify({});
    }

    /* Title chương */
    let title = _qText(doc, '.rv-chapt-title h2') || '';
    if (!title) {
      const m = html.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i);
      if (m) title = m[1].trim();
    }

    /* Book title */
    const bookTitle = _qText(doc, '.rv-full-story-title h1, h1.rv-full-story-title') || '';

    console.log('[metruyenhot] content: ' + content.length + ' chars');

    return JSON.stringify({
      isEmbed: false,
      content,
      title,
      bookTitle
    });
  } catch (e) {
    console.log('[metruyenhot] parseDetailResponse err: ' + e.message);
    return JSON.stringify({});
  }
}