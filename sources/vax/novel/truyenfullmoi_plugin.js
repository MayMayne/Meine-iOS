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
   TRUYENFULLMOI.NET — VAAPP NOVEL PLUGIN
   Type: NOVEL — Mode: pattern (chuong-N, linear 1→N)
   https://truyenfullmoi.net/cdn/medias/covers/1/1988-thieu-nien-ca-hanh-chu-moc-nam_cover_list.jpg
   https://truyenfullmoi.net/cdn/medias/covers/1/1147-chang-re-bac-si_cover_large.jpg
   ═══════════════════════════════════════════════════════════════ */

const BASEURL = 'https://truyenfullmoi.net';
const TAB_SIZE = 100;
const CHAPTER_URL_PATTERN = BASEURL + '/{slug}/chuong-{N}.html';
const DEFAULT_POSTER = BASEURL + '/cdn/img/pixel-cover.gif';

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */

function _slugFromHref(href) {
  if (!href) return '';
  let s = String(href).replace(/^https?:\/\/[^\/]+/i, '');
  s = s.replace(/\/chuong-\d+.*$/i, '');  // bỏ /chuong-N.html
  s = s.replace(/\.\d+\/?$/, '');         // bỏ .1147
  return s.replace(/^\/+|\/+$/g, '').split('?')[0].split('#')[0];
}

function _chapterUrl(slug, n) {
  return CHAPTER_URL_PATTERN.replace('{slug}', slug).replace('{N}', String(n));
}

function _absolute(href) {
  if (!href) return '';
  return href.startsWith('http') ? href : BASEURL + href;
}

function _qText(root, sel) {
  var el = root && root.querySelector ? root.querySelector(sel) : null;
  return el && el.textContent ? el.textContent.trim() : '';
}

function _qAttr(root, sel, attr) {
  var el = root && root.querySelector ? root.querySelector(sel) : null;
  return el ? (el.getAttribute(attr) || '') : '';
}

/* Extract chapter count từ span "N chương" */
function _extractChapterCount(root) {
  let found = 0;
  root.querySelectorAll('.author').forEach(sp => {
    if (found) return;
    const m = sp.textContent.match(/(\d+)\s*chương/i);
    if (m) found = parseInt(m[1], 10);
  });
  return found;
}

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */

function getManifest() {
  return JSON.stringify({
    id: 'truyenfullmoi',
    name: 'Truyện Full Mới',
    version: '1.0.1',
    author: 'VAAPP Plugin',
    baseUrl: BASEURL,
    imageReferer: BASEURL + '/',
    iconUrl: "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/truyenfullmoi.png",
    isEnabled: true,
    isAdult: false,
    type: 'NOVEL',
    layoutType: 'VERTICAL',
    readerElement: '#chapter-c',
    adblock: true,
    debug: true
  });
}

/* ═══════════════════════════════════════════════════════════════
   HOME SECTIONS
   ═══════════════════════════════════════════════════════════════ */

function getHomeSections() {
  return JSON.stringify([
    { slug: '/truyen-moi-cap-nhat/', title: 'Truyện Mới Cập Nhật', type: 'Horizontal' },
    { slug: '/truyen-hot/',          title: 'Truyện Hot',          type: 'Horizontal' },
    { slug: '/truyen-full/',         title: 'Truyện Full',         type: 'Horizontal' },
    { slug: '/truyen-ngon-tinh/',    title: 'Ngôn Tình',           type: 'Horizontal' },
    { slug: '/truyen-tien-hiep/',    title: 'Tiên Hiệp',           type: 'Horizontal' },
    { slug: '/truyen-kiem-hiep/',    title: 'Kiếm Hiệp',           type: 'Horizontal' },
    { slug: '/truyen-do-thi/',       title: 'Đô Thị',              type: 'Horizontal' },
    { slug: '/truyen-huyen-huyen/',  title: 'Huyền Huyễn',         type: 'Horizontal' },
    { slug: '/truyen-trong-sinh/',   title: 'Trọng Sinh',          type: 'Horizontal' },
    { slug: '/truyen-xuyen-khong/',  title: 'Xuyên Không',         type: 'Horizontal' }
  ]);
}

/* ═══════════════════════════════════════════════════════════════
   PRIMARY CATEGORIES
   ═══════════════════════════════════════════════════════════════ */

function getPrimaryCategories() {
  const map = [
    ['ngon-tinh',        'Ngôn Tình'],
    ['tien-hiep',        'Tiên Hiệp'],
    ['kiem-hiep',        'Kiếm Hiệp'],
    ['do-thi',           'Đô Thị'],
    ['quan-truong',      'Quan Trường'],
    ['vong-du',          'Võng Du'],
    ['khoa-huyen',       'Khoa Huyễn'],
    ['huyen-huyen',      'Huyền Huyễn'],
    ['di-gioi',          'Dị Giới'],
    ['di-nang',          'Dị Năng'],
    ['quan-su',          'Quân Sự'],
    ['lich-su',          'Lịch Sử'],
    ['xuyen-khong',      'Xuyên Không'],
    ['trong-sinh',       'Trọng Sinh'],
    ['trinh-tham',       'Trinh Thám'],
    ['tham-hiem',        'Thám Hiểm'],
    ['linh-di',          'Linh Dị'],
    ['sac',              'Sắc'],
    ['nguoc',            'Ngược'],
    ['sung',             'Sủng'],
    ['cung-dau',         'Cung Đấu'],
    ['nu-cuong',         'Nữ Cường'],
    ['gia-dau',          'Gia Đấu'],
    ['dong-phuong',      'Đông Phương'],
    ['hai-huoc',         'Hài Hước'],
    ['dien-van',         'Điền Văn'],
    ['co-dai',           'Cổ Đại'],
    ['mat-the',          'Mạt Thế'],
    ['truyen-teen',      'Truyện Teen'],
    ['tieu-thuyet',      'Tiểu Thuyết'],
    ['nu-phu',           'Nữ Phụ'],
    ['light-novel',      'Light Novel'],
    ['van-hoc-viet',     'Văn Học Việt'],
    ['dam-my',           'Đam Mỹ'],
    ['bach-hop',         'Bách Hợp'],
    ['doan-van',         'Đoản Văn'],
    ['khac',             'Khác']
  ];
  return JSON.stringify(
    map.map(([s, n]) => ({ slug: `/truyen-${s}/`, name: n }))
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
  let path = slug || '/truyen-moi-cap-nhat/';
  if (path.startsWith('http')) path = path.replace(BASEURL, '');
  if (!path.startsWith('/')) path = '/' + path;
  if (!path.endsWith('/')) path += '/';
  if (page > 1) return BASEURL + path + 'trang-' + page + '/';
  return BASEURL + path;
}

function getUrlSearch(keyword, filtersJson) {
  let page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch (e) {}
  const kw = encodeURIComponent(keyword || '');
  let url = BASEURL + '/tim-kiem?tukhoa=' + kw;
  if (page > 1) url += '&page=' + page;
  return url;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.startsWith('http')) return slug;
  return BASEURL + '/' + String(slug).replace(/^\/+|\/+$/g, '') + '/';
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST — đóng gói totalChapters vào datasend
   ═══════════════════════════════════════════════════════════════ */

function parseListResponse(html, apiUrl, datasend) {
  try {
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const items = [];
    const seen = new Set();

    const push = (href, title, poster, totalCh) => {
      if (!href || !title) return;
      const slug = _slugFromHref(href);
      if (!slug || seen.has(slug)) return;
      seen.add(slug);
      poster = poster.replace("cover_list","cover_large")
      const ds = totalCh > 0 ? JSON.stringify({ totalChapters: totalCh }) : '';
      items.push({
        id: slug,
        title: title.trim(),
        posterUrl: poster || DEFAULT_POSTER,
        quality: '',
        episode_current: totalCh > 0 ? totalCh + ' chương' : '',
        description: '',
        year: '',
        datasend: ds
      });
    };

    /* 1) List page table — `.list-truyen .row` */
    doc.querySelectorAll('.list-truyen .row').forEach(row => {
      const a = row.querySelector('h3.truyen-title a');
      if (!a) return;
      const poster = _qAttr(row, '[data-desk-image]', 'data-desk-image')
                  || _qAttr(row, '[data-image]', 'data-image')
                  || _qAttr(row, 'img', 'src') || '';
      push(a.getAttribute('href'), a.textContent.trim(), poster, _extractChapterCount(row));
    });

    /* 2) Homepage top picks — `.index-intro .item` */
    doc.querySelectorAll('.index-intro .item').forEach(el => {
      const a = el.querySelector('a');
      if (!a) return;
      const title = _qText(el, '.title h3')
                 || a.getAttribute('title') || '';
      const img = el.querySelector('img');
      const poster = img ? (img.getAttribute('lazysrc') || img.getAttribute('src') || '') : '';
      push(a.getAttribute('href'), title, poster, 0);
    });

    /* 3) Homepage thumbnail grid — `.list-thumbnail a` */
    doc.querySelectorAll('.list-thumbnail a').forEach(a => {
      const title = _qText(a, 'h3') || a.getAttribute('title') || '';
      const img = a.querySelector('[data-desk-image]');
      const poster = img ? (img.getAttribute('data-desk-image') || img.getAttribute('data-image') || '')
                         : _qAttr(a, 'img', 'src');
      const caption = _qText(a, 'small');
      const m = caption.match(/(\d+)\s*chương/i);
      push(a.getAttribute('href'), title, poster, m ? parseInt(m[1], 10) : 0);
    });

    return JSON.stringify({
      items,
      pagination: { currentPage: 1, totalPages: 9999, totalItems: items.length, itemsPerPage: 30 }
    });
  } catch (e) {
    console.log('[truyenfullmoi] parseListResponse err: ' + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html, apiUrl, datasend) {
  return parseListResponse(html, apiUrl, datasend);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL — pattern mode
   Ưu tiên totalChapters từ datasend; fallback parse HTML
   ═══════════════════════════════════════════════════════════════ */

function parseMovieDetail(html, apiUrl, datasend) {
  const doc = new DOMParser().parseFromString(html, 'text/html');

  /* Title */
  let title = '';
  const mt = html.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i);
  if (mt) title = mt[1].trim();
  if (!title) title = _qText(doc, '.title h1, h1.title') || '';

  /* Poster */
  let poster = '';
  const mp = html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i);
  if (mp) poster = mp[1];
  if (!poster) {
    const img = doc.querySelector('.book img, .summary_image img, img.lazyload');
    if (img) poster = img.getAttribute('src') || img.getAttribute('data-src') || '';
  }
  if (!poster) poster = DEFAULT_POSTER;
  poster = poster.replace("cover_list","cover_large")
  /* Author */
  const author = _qText(doc, '.author a, [itemprop="author"]') || '';

  /* Genres */
  const genreLinks = [];
  doc.querySelectorAll('.info a[itemprop="genre"], .book-info a[itemprop="genre"]').forEach(a => {
    const name = a.textContent.trim();
    const href = (a.getAttribute('href') || '').replace(BASEURL, '');
    if (name && href) genreLinks.push(`[${name}](${href})`);
  });

  /* Status */
  const status = _qText(doc, '.status2, .text-success, .info .text-info') || '';

  /* Description */
  let description = '';
  doc.querySelectorAll('.desc-text p, .description-summary p, .summary__content p').forEach(p => {
    const t = p.textContent.trim();
    if (t) description += t + '\n\n';
  });
  if (!description) {
    description = _qText(doc, '.desc-text, .description-summary') || '';
  }
  description = description.trim();
  if (description.length > 4000) description = description.slice(0, 4000) + '...';

  /* Slug */
  const slugPath = _slugFromHref(apiUrl);

  /* ⭐ Total chapters — ưu tiên datasend */
  let totalChapters = 0;
  if (datasend) {
    try {
      const o = JSON.parse(datasend);
      if (o && o.totalChapters) totalChapters = parseInt(o.totalChapters, 10) || 0;
    } catch (e) {}
  }

  /* Fallback: parse "N chương" trong HTML detail */
  if (totalChapters <= 0) {
    const m = html.match(/(\d+)\s*chương/i);
    if (m) totalChapters = parseInt(m[1], 10) || 0;
  }

  console.log(`[truyenfullmoi] detail slug=${slugPath} total=${totalChapters}`);

  /* Generate episodes */
  const episodes = [];
  for (let n = 1; n <= totalChapters; n++) {
    episodes.push({
      id: _chapterUrl(slugPath, n),
      name: 'Chương ' + n,
      slug: 'chuong-' + n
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
    episode_current: totalChapters > 0 ? totalChapters + ' chương' : '',
    chapterMeta,
    servers: [{
      name: 'Danh sách chương',
      episodes,
      chapterPagination: chapterMeta
    }]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — đọc #chapter-c
   ═══════════════════════════════════════════════════════════════ */

function parseDetailResponse(html, apiUrl, datasend) {
  try {
    const doc = new DOMParser().parseFromString(html, 'text/html');
    const c = doc.querySelector('#chapter-c.chapter-c, #chapter-c, .chapter-c');
    if (!c) {
      console.log('[truyenfullmoi] no #chapter-c');
      return JSON.stringify({});
    }

    /* Xoá quảng cáo + script */
    c.querySelectorAll('.ads, .adsbygoogle, ins.adsbygoogle, script, style, .ad-link').forEach(el => el.remove());

    let content = c.innerHTML;

    /* Chuẩn hoá: <br><br> → ngắt đoạn; gộp đầu/cuối */
    content = content
      .replace(/(<br\s*\/?>\s*){2,}/gi, '</p><p>')
      .replace(/^(?:\s*<br\s*\/?>\s*)+/i, '')
      .replace(/(?:\s*<br\s*\/?>\s*)+$/i, '')
      .trim();

    if (!content) return JSON.stringify({});

    /* Bọc trong <p> nếu chưa có */
    if (!/^\s*</.test(content) || !/<\/p>/i.test(content)) {
      content = '<p>' + content + '</p>';
    } else if (!content.startsWith('<p>')) {
      content = '<p>' + content + '</p>';
    }

    const title = _qText(doc, '.chapter-title') || '';
    const bookTitle = _qText(doc, 'a.truyen-title, .truyen-title') || '';

    console.log('[truyenfullmoi] content: ' + content.length + ' chars');

    return JSON.stringify({
      isEmbed: false,
      content,
      title,
      bookTitle
    });
  } catch (e) {
    console.log('[truyenfullmoi] parseDetailResponse err: ' + e.message);
    return JSON.stringify({});
  }
}

/* ═══════════════════════════════════════════════════════════════
   FALLBACK — chỉ chạy khi parseDetailResponse rỗng
   ═══════════════════════════════════════════════════════════════ */

async function getChapterContent(chapterUrl, datasend) {
  console.log('[truyenfullmoi] fallback: ' + chapterUrl);
  try {
    if (window.NovelAdapter && window.NovelAdapter.fetchUrl) {
      const raw = await window.NovelAdapter.fetchUrl(chapterUrl);
      if (raw) {
        const res = await parseDetailResponse(raw, chapterUrl, datasend);
        if (res && res.content) return { content: res.content };
      }
    }
  } catch (e) {
    console.log('[truyenfullmoi] fallback err: ' + e.message);
  }
  return null;
}