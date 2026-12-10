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
if (typeof document === "undefined") {
  var document = {
    cookie: "",
    currentScript: null,
    head: { appendChild: function() {} },
    body: { appendChild: function() {} },
    getElementById: function() { return null; },
    createElement: function() { return { style: {}, setAttribute: function() {}, appendChild: function() {} }; }
  };
}

/* ═══════════════════════════════════════════════════════════════
   XTRUYEN.VN — VAAPP NOVEL PLUGIN v2.0.0
   Type: NOVEL | Mode: pattern | Decode: VM bytecode (iframe)
   ═══════════════════════════════════════════════════════════════ */

const BASEURL = 'https://xtruyen.vn';
const TAB_SIZE = 100;
const CHAPTER_URL_PATTERN = BASEURL + '/truyen/{slug}/chuong-{N}/';
const DEFAULT_POSTER = BASEURL + '/wp-content/uploads/xtruyendefault.png';
const ALPHA_STD = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const ALPHA_CUS = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_';

/* ═══════════════════════════════════════════════════════════════
   1. HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _pad(n) { var s = String(n); return s.length >= 2 ? s : '0' + s; }
function _chapterUrl(slug, n) { return CHAPTER_URL_PATTERN.replace('{slug}', slug).replace('{N}', _pad(n)); }
function _fixChapterUrl(url) {
  return String(url).replace(/\/chuong-(\d+)\/?$/, (m, n) => '/chuong-' + _pad(parseInt(n, 10)) + '/');
}
function _slugFromHref(href) {
  if (!href) return '';
  var s = String(href).trim();
  s = s.replace(/^https?:\/\/(?:[^\/]+\.)?xtruyen\.vn/i, '');
  s = s.replace(/^\/truyen\//, '');
  s = s.split('?')[0].split('#')[0].split('/')[0];
  return s;
}
function _abs(href) { return !href ? '' : (href.indexOf('http') === 0 ? href : BASEURL + href); }
function _fixImage(url) {
  if (!url || typeof url !== 'string') return url;
  if (url.indexOf('thumb.xtruyen.vn') > -1) url = url.replace('thumb.xtruyen.vn', 'img.xtruyen.vn');
  if (url.indexOf('xtruyen.vn/wp-content/uploads/') > -1) {
    var clean = url.split('?')[0];
    var m = clean.match(/\/uploads\/.*?\/([^\/]+?)\.(jpg|jpeg|png|webp|gif)$/i);
    if (m && m[1] && m[1] !== 'xtruyendefault') return 'https://img.xtruyen.vn/' + m[1] + '.webp';
  }
  return url;
}

/* ═══════════════════════════════════════════════════════════════
   2. PAKO LOADER (chỉ dùng cho format cũ)
   ═══════════════════════════════════════════════════════════════ */
var _pakoReady = null;
function _loadPako() {
  if (_pakoReady) return _pakoReady;
  _pakoReady = new Promise(function(resolve, reject) {
    if (typeof pako !== 'undefined') return resolve(pako);
    var s = document.createElement('script');
    s.src = 'https://cdn.jsdelivr.net/npm/pako@2.1.0/dist/pako.min.js';
    s.onload = function() { typeof pako !== 'undefined' ? resolve(pako) : reject(new Error('pako undef')); };
    s.onerror = function() { reject(new Error('load pako failed')); };
    document.head.appendChild(s);
  });
  return _pakoReady;
}

/* ═══════════════════════════════════════════════════════════════
   3. LEGACY DECODER — format cũ data_x + zlib
   ═══════════════════════════════════════════════════════════════ */
function _extractDataX(html) {
  if (!html) return null;
  var m = html.match(/const\s+data_x\s*=\s*"([^"]{50,})"/);
  if (m) return m[1];
  m = html.match(/data_x\s*=\s*['"]([^'"]{50,})['"]/);
  return m ? m[1] : null;
}
function _translateDataX(s) {
  var out = '';
  for (var i = 0; i < s.length; i++) {
    var idx = ALPHA_CUS.indexOf(s[i]);
    out += idx > -1 ? ALPHA_STD[idx] : s[i];
  }
  return out;
}
function _b64ToBytes(b64) {
  var padded = b64 + '='.repeat((4 - b64.length % 4) % 4);
  var bin = atob(padded);
  var bytes = new Uint8Array(bin.length);
  for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return bytes;
}
async function _decodeLegacy(html) {
  var dataX = _extractDataX(html);
  if (!dataX) return null;
  try {
    var pako = await _loadPako();
    var bytes = _b64ToBytes(_translateDataX(dataX));
    if (bytes.length < 4) return null;

    var isZlib = bytes[0] === 0x78 && (((bytes[0] << 8) | bytes[1]) % 31) === 0;
    var isGzip = bytes[0] === 0x1F && bytes[1] === 0x8B;

    function tryMode(opts) {
      try { return pako.inflate(bytes, Object.assign({ to: 'string' }, opts)); }
      catch(e) { return null; }
    }
    var text = isZlib ? (tryMode({}) || tryMode({ raw: true }) || tryMode({ gzip: true }))
             : isGzip ? (tryMode({ gzip: true }) || tryMode({}) || tryMode({ raw: true }))
             : (tryMode({ raw: true }) || tryMode({}) || tryMode({ gzip: true }));

    if (!text) return null;
    return _cleanHtml(text);
  } catch(e) {
    console.log('[xtruyen] legacy decode err: ' + (e.message || e));
    return null;
  }
}

/* ═══════════════════════════════════════════════════════════════
   4. CLOUDFLARE CHALLENGE DETECTOR
   ═══════════════════════════════════════════════════════════════ */
function _isCFChallenge(html) {
  if (!html) return true;
  // HTML chapter thật luôn > 100KB. Challenge < 20KB.
  if (html.length > 30000) return false;
  return /__cf_chl_rt_tk|__cf_chl_jschl_tk|challenge-platform|cf-browser-verification|cf-mitigated|Just a moment|Checking your browser/i.test(html);
}

/* ═══════════════════════════════════════════════════════════════
   5. IFRAME DECODER — format mới (VM bytecode)
   ═══════════════════════════════════════════════════════════════ */

/* 5a. Kill ads trong DOM iframe */
function _killAds(doc) {
  if (!doc) return;

  var SELECTORS = [
    '.aam-ad-container', '.aam-ad-wrapper', '.aam-content-ad',
    '.aam-content-wrapper', '.aam-CVttFt', '.aam-P0Dwmu',
    '[data-ad-id]', '[data-xads]', '[data-interval]',
    '[class^="aam-"]', '[class*=" aam-"]',
    '.xt-story-group-section', '.xt-story-group-slider',
    'section[data-group]', '.xt-card-slide', '.xt-group-card',
    '.xtruyen-bell-ad', '.xtruyen-popup-overlay',
    '.xtruyen-popup-content', '.xtruyen-bell-content',
    '.carousel', '.carousel-inner', '.carousel-item',
    '.tts-player-floating', '#tts-player',
    '.audio-player-xaudio', '#xaudio',
    '#xaudio-loading-overlay', '#tts-download-overlay',
    '#madara-comments', '.comments-area', '.manga-discussion',
    '#xtruyen-reactions', '.reaction-buttons', '#chapter_comment_ajax',
    '#manga-reading-nav-head', '#manga-reading-nav-foot',
    '.select-view', '.select-pagination',
    '.entry-header.footer', '.entry-header.header',
    '.c-breadcrumb-wrapper', '.c-breadcrumb',
    'button', '.btn-chapter-list',
    'script', 'style', 'noscript', 'iframe', 'link',
    'header.site-header', 'footer.site-footer',
    '.mobile-menu', '.c-togle__menu',
    '.xtruyen-feedback-overlay', '#xtruyen-feedback-overlay',
    '#fcm-notification-popup', '#fcm-guide-modal'
  ];

  SELECTORS.forEach(function(sel) {
    try { doc.querySelectorAll(sel).forEach(function(el){ try { el.remove(); } catch(e){} }); }
    catch(e){}
  });

  var AD_HOSTS = ['shopee', 'shope.ee', 'lazada', 'lazcdn', 'susercontent', 'tiki.vn', 's.tiki'];
  function _isAdUrl(s) {
    if (!s) return false;
    s = String(s).toLowerCase();
    for (var i = 0; i < AD_HOSTS.length; i++) if (s.indexOf(AD_HOSTS[i]) > -1) return true;
    return false;
  }

  /* Link quảng cáo */
  try {
    doc.querySelectorAll('a').forEach(function(a) {
      var href = a.getAttribute('href') || '';
      var onclick = a.getAttribute('onclick') || '';
      if (_isAdUrl(href) || _isAdUrl(onclick)
          || onclick.indexOf('aam_track') > -1
          || onclick.indexOf('closeQC') > -1
          || onclick.indexOf('playBtn_clk') > -1) {
        a.remove();
      }
    });
  } catch(e){}

  /* Img quảng cáo */
  try {
    doc.querySelectorAll('img').forEach(function(img) {
      var src = img.getAttribute('src') || '';
      var alt = (img.getAttribute('alt') || '').toLowerCase();
      var cls = (img.className || '').toLowerCase();
      if (_isAdUrl(src)
          || alt.indexOf('slider_') === 0
          || alt.indexOf('banner') > -1
          || alt.indexOf('quangcao') > -1
          || cls.indexOf('lab-') > -1
          || cls.indexOf('d-block w-100 rounded') > -1) {
        var p = img.parentNode;
        img.remove();
        if (p && p.tagName === 'A' && !p.querySelector('img, video, iframe') && !(p.textContent || '').trim()) p.remove();
      }
    });
  } catch(e){}

  /* Element có onclick ads */
  try {
    doc.querySelectorAll('[onclick*="aam_"], [onclick*="closeQC"], [onclick*="playBtn"]')
      .forEach(function(el){ el.remove(); });
  } catch(e){}

  /* Text rác đặc thù */
  try {
    doc.querySelectorAll('div, section, p, a, span').forEach(function(el) {
      var t = (el.textContent || '').trim();
      if (/X-TRUYỆN ANDROID APP|Tải xuống X-Truyện|NGHE MP3 AUDIO/i.test(t) && t.length < 500) el.remove();
    });
  } catch(e){}

  /* Xoá div rỗng (3 pass) */
  for (var pass = 0; pass < 3; pass++) {
    try {
      doc.querySelectorAll('div, span, p, section, aside, article').forEach(function(el) {
        var t = (el.textContent || '').trim();
        var hasMedia = el.querySelector('img, video, iframe, br, hr');
        if (!t && !hasMedia) el.remove();
      });
    } catch(e){}
  }

  /* Xoá HTML comment */
  try {
    var walker = doc.createTreeWalker(doc.body || doc, NodeFilter.SHOW_COMMENT, null);
    var arr = [], n;
    while ((n = walker.nextNode())) arr.push(n);
    arr.forEach(function(c){ try { c.remove(); } catch(e){} });
  } catch(e){}
}

/* 5b. Clean HTML string */
function _cleanHtml(html) {
  if (!html) return '';
  var s = String(html);
  s = s.replace(/style\s*=\s*"[^"]*(?:susercontent|lazcdn|shopee|lazada)[^"]*"/gi, '');
  s = s.replace(/\s*class="[^"]*\blab-(?:pinned|highlighted|inspect)[^"]*"/gi, '');
  s = s.replace(/\s+data-(?:ad-id|xads|interval|track|click|post-id)="[^"]*"/gi, '');
  s = s.replace(/\s+on(?:click|error|load|mouseover)\s*=\s*"[^"]*"/gi, '');
  s = s.replace(/\s+on(?:click|error|load|mouseover)\s*=\s*'[^']*'/gi, '');
  s = s.replace(/<a[^>]*>\s*<img[^>]*(?:susercontent|lazcdn|shopee|lazada)[^>]*>\s*<\/a>/gi, '');
  s = s.replace(/<div[^>]*class="[^"]*aam-[^"]*"[^>]*>[\s\S]*?<\/div>/gi, '');
  s = s.replace(/<script[\s\S]*?<\/script>/gi, '');
  s = s.replace(/<style[\s\S]*?<\/style>/gi, '');
  s = s.replace(/<iframe[\s\S]*?<\/iframe>/gi, '');
  s = s.replace(/<p[^>]*>\s*<\/p>/gi, '');
  s = s.replace(/(<br\s*\/?>\s*){3,}/gi, '<br><br>');
  s = s.replace(/&nbsp;(\s*&nbsp;){2,}/gi, ' ');
  s = s.replace(/\s{3,}/g, ' ');
  return s.trim();
}

/* 5c. Decode with iframe */
function _decodeWithIframe(html, baseUrl, timeoutMs) {
  timeoutMs = timeoutMs || 25000;
  return new Promise(function(resolve, reject) {
    /* History guard: chặn CF script crash do replaceState cross-origin */
    var guard = '<script>(function(){try{' +
      'var h=window.history;if(!h)return;' +
      'var r=h.replaceState,p=h.pushState;' +
      'try{h.replaceState=function(){try{return r.apply(h,arguments)}catch(e){}};}catch(e){}' +
      'try{h.pushState=function(){try{return p.apply(h,arguments)}catch(e){}};}catch(e){}' +
      '}catch(e){}})();<\/script>';

    var baseTag = '<base href="' + (baseUrl || BASEURL + '/') + '">';
    var patched = html.indexOf('<base') < 0
      ? html.replace(/<head([^>]*)>/i, '<head$1>' + baseTag + guard)
      : html.replace(/<head([^>]*)>/i, '<head$1>' + guard);

    var iframe = document.createElement('iframe');
    iframe.setAttribute('sandbox', 'allow-scripts allow-same-origin');
    iframe.style.cssText = 'position:fixed;left:-9999px;top:0;width:800px;height:600px;opacity:0;pointer-events:none;border:0;visibility:hidden;';
    document.body.appendChild(iframe);

    var _done = false;
    var _timeout = setTimeout(function() {
      if (_done) return; _done = true;
      try { iframe.remove(); } catch(e){}
      reject(new Error('Timeout decode'));
    }, timeoutMs);

    function _finish(r) {
      if (_done) return; _done = true;
      clearTimeout(_timeout);
      try { iframe.remove(); } catch(e){}
      r ? resolve(r) : reject(new Error('No content'));
    }

    try {
      var doc = iframe.contentDocument || iframe.contentWindow.document;
      doc.open(); doc.write(patched); doc.close();
    } catch(e) { _finish(null); return; }

    var tries = 0, MAX = timeoutMs / 250;
    var stable = 0, lastLen = 0;

    var poll = setInterval(function() {
      if (_done) { clearInterval(poll); return; }
      tries++;

      try {
        var cDoc = iframe.contentDocument;
        if (!cDoc || !cDoc.body) {
          if (tries > MAX) { clearInterval(poll); _finish(null); }
          return;
        }

        /* CF detect trong iframe body */
        var bodyLen = (cDoc.body.textContent || '').length;
        if (bodyLen < 2000 && tries > 20) {
          var bodyHTML = cDoc.body.innerHTML || '';
          if (bodyHTML.indexOf('__cf_chl') > -1
              || bodyHTML.indexOf('challenge-platform') > -1
              || bodyHTML.indexOf('Just a moment') > -1) {
            clearInterval(poll);
            console.log('[xtruyen] ⚠️ CF challenge trong iframe');
            _finish(null);
            return;
          }
        }

        var content = cDoc.getElementById('chapter-reading-content');
        if (!content) { if (tries > MAX) { clearInterval(poll); _finish(null); } return; }

        var loading = cDoc.getElementById('loading-box');
        var textLen = (content.textContent || '').length;

        if (!loading && textLen > 500) {
          if (textLen === lastLen) stable++;
          else stable = 0;
          lastLen = textLen;

          if (stable >= 2) {
            clearInterval(poll);
            _killAds(cDoc);
            var cleaned = _cleanHtml(content.innerHTML);
            console.log('[xtruyen] ✅ iframe decoded | ' + cleaned.length + ' chars');
            _finish(cleaned);
          }
        }
      } catch(e) {}

      if (tries > MAX) { clearInterval(poll); _finish(null); }
    }, 250);
  });
}

/* ═══════════════════════════════════════════════════════════════
   6. MANIFEST / SECTIONS / CATEGORIES
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
  return JSON.stringify({
    id: 'xtruyen',
    name: 'XTruyện',
    version: '2.0.1',
    author: 'VAAPP Plugin',
    baseUrl: BASEURL,
    imageReferer: BASEURL + '/',
    iconUrl: "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/xtruyen.png",
    isEnabled: true,
    isAdult: false,
    type: 'NOVEL',
    layoutType: 'VERTICAL',
    readerElement: '#chapter-reading-content',
    adblock: true,
    debug: true
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: '/truyen/?m_orderby=latest',         title: 'Mới Cập Nhật',     type: 'Horizontal' },
    { slug: '/truyen/?m_orderby=trending',       title: 'Truyện Hot',        type: 'Horizontal' },
    { slug: '/truyen/?m_orderby=views',          title: 'Xem Nhiều Nhất',    type: 'Horizontal' },
    { slug: '/truyen/?m_orderby=chapter-number', title: 'Nhiều Chương Nhất', type: 'Horizontal' },
    { slug: '/tag/truyenfull/?m_orderby=views',  title: 'Truyện Full',       type: 'Horizontal' },
    { slug: '/tag/audio/?m_orderby=views',       title: 'Truyện Audio',      type: 'Horizontal' },
    { slug: '/tag/c100/?m_orderby=views',        title: 'Dưới 100 Chương',   type: 'Horizontal' },
    { slug: '/tag/c500/?m_orderby=views',        title: 'Dưới 500 Chương',   type: 'Horizontal' },
    { slug: '/tag/c1000/?m_orderby=views',       title: 'Dưới 1000 Chương',  type: 'Horizontal' },
    { slug: '/tag/c1000up/?m_orderby=views',     title: 'Trên 1000 Chương',  type: 'Horizontal' }
  ]);
}

function getPrimaryCategories() {
  var map = [
    ['tien-hiep','Tiên Hiệp'],['kiem-hiep','Kiếm Hiệp'],['ngon-tinh','Ngôn Tình'],
    ['cung-dau','Cung Đấu'],['nu-cuong','Nữ Cường'],['gia-dau','Gia Đấu'],
    ['tong-tai','Tổng Tài'],['dong-phuong','Đông Phương'],['bach-hop','Bách Hợp'],
    ['do-thi','Đô Thị'],['hai-huoc','Hài Hước'],['dien-van','Điền Văn'],
    ['truyen-teen','Truyện Teen'],['mat-the','Mạt Thế'],['co-dai','Cổ Đại'],
    ['phuong-tay','Phương Tây'],['nu-phu','Nữ Phụ'],['light-novel','Light Novel'],
    ['doan-van','Đoản Văn'],['sung','Sủng'],['nguoc','Ngược'],
    ['vong-du','Võng Du'],['khoa-huyen','Khoa Huyễn'],['huyen-huyen','Huyền Huyễn'],
    ['di-gioi','Dị Giới'],['di-nang','Dị Năng'],['dam-my','Đam Mỹ'],
    ['quan-truong','Quan Trường'],['xuyen-nhanh','Xuyên Nhanh'],['trong-sinh','Trọng Sinh'],
    ['trinh-tham','Trinh Thám'],['tham-hiem','Thám Hiểm'],['linh-di','Linh Dị'],
    ['xuyen-khong','Xuyên Không'],['lich-su','Lịch Sử'],['quan-su','Quân Sự'],
    ['he-thong','Hệ Thống'],['viet-nam','Việt Nam'],['Hien-Dai','Hiện Đại'],['khac','Khác']
  ];
  return JSON.stringify(map.map(function(x) { return { slug: '/theloai/' + x[0] + '/?m_orderby=views', name: x[1] }; }));
}

function getFilterConfig() {
  return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   7. URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  var path = slug || '/truyen/?m_orderby=latest';
  if (path.indexOf('http') === 0) path = path.replace(BASEURL, '');
  if (path.charAt(0) !== '/') path = '/' + path;
  if (page > 1) {
    var sep = path.indexOf('?') > -1 ? '&' : '?';
    return BASEURL + path + sep + 'page=' + page;
  }
  return BASEURL + path;
}
function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  var kw = encodeURIComponent(keyword || '').replace(/%20/g, '+');
  var url = BASEURL + '/?s=' + kw + '&post_type=wp-manga';
  if (page > 1) url += '&paged=' + page;
  return url;
}
function getUrlDetail(slug, datasend) {
  if (!slug) return '';
  if (slug.indexOf('http') === 0) return slug;
  return BASEURL + '/truyen/' + String(slug).replace(/^\/+|\/+$/g, '') + '/';
}

/* ═══════════════════════════════════════════════════════════════
   8. PARSERS
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
  try {
    var doc = new DOMParser().parseFromString(html, 'text/html');
    var items = [], seen = {};

    function push(href, title, poster, extra) {
      if (!href || !title) return;
      var slug = _slugFromHref(_abs(href));
      if (!slug || seen[slug]) return;
      seen[slug] = 1;
      items.push({
        id: slug,
        title: title.trim(),
        posterUrl: _fixImage(poster || '') || DEFAULT_POSTER,
        quality: (extra && extra.quality) || '',
        episode_current: (extra && extra.chapter) || '',
        description: (extra && extra.author) || '',
        year: ''
      });
    }

    doc.querySelectorAll('.popular-item-wrap').forEach(function(el) {
      var a = el.querySelector('.widget-title a'); if (!a) return;
      var img = el.querySelector('.popular-img img');
      var poster = img ? (img.getAttribute('src') || img.getAttribute('data-src') || '') : '';
      var authorA = el.querySelector('.chapter.font-meta.author a');
      var author = authorA ? authorA.textContent.trim() : '';
      var chA = el.querySelector('.list-chapter .chapter-item .btn-link');
      var chapter = chA ? chA.textContent.replace(/\s+/g, ' ').trim() : '';
      push(a.getAttribute('href'), a.textContent.trim(), poster, { chapter: chapter, author: author });
    });

    doc.querySelectorAll('.page-item-detail').forEach(function(el) {
      var a = el.querySelector('.item-thumb a'); if (!a) return;
      var tEl = el.querySelector('.caption .font-narrow');
      var img = el.querySelector('.item-thumb img');
      var poster = img ? (img.getAttribute('src') || img.getAttribute('data-src') || '') : '';
      var chS = el.querySelector('.caption .button-chapter span');
      var chapter = chS ? chS.textContent.replace(/\s+/g, ' ').trim() : '';
      push(a.getAttribute('href'), tEl ? tEl.textContent.trim() : '', poster, { chapter: chapter });
    });

    return JSON.stringify({
      items: items,
      pagination: { currentPage: 1, totalPages: 9999, totalItems: items.length, itemsPerPage: 30 }
    });
  } catch(e) {
    console.log('[xtruyen] parseListResponse err: ' + e.message);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}
function parseSearchResponse(html, apiUrl, datasend) { return parseListResponse(html, apiUrl, datasend); }

function parseMovieDetail(html, apiUrl, datasend) {
  var doc = new DOMParser().parseFromString(html, 'text/html');

  var title = '';
  var tH1 = doc.querySelector('.post-title h1');
  if (tH1) title = tH1.textContent.trim();
  if (!title) {
    var m = html.match(/<meta[^>]+property="og:title"[^>]+content="([^"]+)"/i);
    if (m) title = m[1].trim();
  }

  var poster = '';
  var img = doc.querySelector('.summary_image img');
  if (img) poster = img.getAttribute('src') || '';
  if (!poster) {
    var mp = html.match(/<meta[^>]+property="og:image"[^>]+content="([^"]+)"/i);
    if (mp) poster = mp[1];
  }
  poster = _fixImage(poster) || DEFAULT_POSTER;

  var author = '';
  var aEl = doc.querySelector('.author-content a');
  if (aEl) author = aEl.textContent.trim();

  var genreLinks = [];
  doc.querySelectorAll('.genres-content a').forEach(function(a) {
    var n = a.textContent.trim();
    var h = (a.getAttribute('href') || '').replace(BASEURL, '');
    if (n && h) genreLinks.push('[' + n + '](' + h + ')');
  });

  var status = '';
  var stopped = false;
  doc.querySelectorAll('.post-content_item').forEach(function(item) {
    if (stopped) return;
    var h = item.querySelector('.summary-heading h3');
    if (h && h.textContent.trim() === 'Trạng thái') {
      var c = item.querySelector('.summary-content');
      status = c ? c.textContent.trim() : '';
      stopped = true;
    }
  });

  var paragraphs = [];
  doc.querySelectorAll('.description-summary .summary__content p').forEach(function(p) {
    var t = p.textContent.trim();
    if (t) paragraphs.push(t);
  });
  var description = paragraphs.join('\n\n');
  if (!description) {
    var dEl = doc.querySelector('.description-summary');
    description = dEl ? dEl.textContent.trim() : '';
  }
  if (description.length > 4000) description = description.slice(0, 4000) + '...';

  var slugPath = _slugFromHref(apiUrl);

  var totalChapters = 0;
  doc.querySelectorAll('#init-links a').forEach(function(a) {
    var m = (a.getAttribute('href') || '').match(/chuong-(\d+)/);
    if (m) { var n = parseInt(m[1], 10); if (n > totalChapters) totalChapters = n; }
  });
  if (totalChapters <= 0) {
    var latest = doc.querySelector('.summary-content-chapter .chapter-title');
    if (latest) {
      var m2 = latest.textContent.match(/(\d+)/);
      if (m2) totalChapters = parseInt(m2[1], 10) || 0;
    }
  }

  console.log('[xtruyen] detail slug=' + slugPath + ' total=' + totalChapters);

  var episodes = [];
  for (var n = 1; n <= totalChapters; n++) {
    episodes.push({ id: _chapterUrl(slugPath, n), name: 'Chương ' + n, slug: 'chuong-' + n });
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
    category: genreLinks.join(', '),
    casts: author,
    status: status,
    episode_current: totalChapters > 0 ? totalChapters + ' chương' : '',
    chapterMeta: chapterMeta,
    servers: [{ name: 'Danh sách chương', episodes: episodes, chapterPagination: chapterMeta }]
  });
}

function parseDetailResponse(html, apiUrl, datasend) {
  var title = '';
  var tm = html.match(/<h2[^>]*>\s*([^<]+?)\s*<\/h2>/);
  if (tm) title = tm[1].trim();

  var bookTitle = '';
  var bm = html.match(/<h1[^>]*id="chapter-heading"[^>]*>[\s\S]*?<a[^>]*>([^<]+)<\/a>/);
  if (bm) bookTitle = bm[1].trim();

  if (_isCFChallenge(html)) {
    return JSON.stringify({
      isEmbed: true,
      url: String(apiUrl || '').split('|')[0],
      headers: { 'Referer': BASEURL + '/' },
      title: title,
      bookTitle: bookTitle
    });
  }

  // Synchronous HTML reading-content extraction for Meine v5.28 JavaScriptCore
  try {
    var doc = new DOMParser().parseFromString(html, 'text/html');
    var c = doc.querySelector('.reading-content, .text-left, #chapter-reading-content, .entry-content');
    if (c) {
      c.querySelectorAll('script, style, .ads, ins').forEach(function(el) { el.remove(); });
      var inner = String(c.innerHTML || '').trim();
      if (inner.replace(/<[^>]+>/g, '').trim().length > 150) {
        return JSON.stringify({ isEmbed: false, content: inner, title: title, bookTitle: bookTitle });
      }
    }
  } catch (e) {}

  return JSON.stringify({
    isEmbed: true,
    url: String(apiUrl || '').split('|')[0],
    headers: { 'Referer': BASEURL + '/' },
    title: title,
    bookTitle: bookTitle
  });
}

/* ═══════════════════════════════════════════════════════════════
   9. FALLBACK
   ═══════════════════════════════════════════════════════════════ */
async function getChapterContent(chapterUrl, datasend) {
  var url = _fixChapterUrl(chapterUrl);
  console.log('[xtruyen] fallback: ' + url);
  try {
    if (!window.NovelAdapter || !window.NovelAdapter.fetchUrl) return null;
    var raw = await window.NovelAdapter.fetchUrl(url);
    if (!raw || _isCFChallenge(raw)) return null;

    var legacy = await _decodeLegacy(raw);
    if (legacy && legacy.length > 200) return { content: legacy };

    if (typeof document !== 'undefined') {
      var iframeContent = await _decodeWithIframe(raw, url, 20000);
      if (iframeContent && iframeContent.length > 200) return { content: iframeContent };
    }
  } catch(e) {
    console.log('[xtruyen] fallback err: ' + e.message);
  }
  return null;
}

/* ═══════════════════════════════════════════════════════════════
   10. PATCH — Cache content + Loading overlay
   ═══════════════════════════════════════════════════════════════ */
(function patchContentAndLoading() {
  if (window.__xtruyenPatchLoaded) return;
  window.__xtruyenPatchLoaded = true;

  /* ───────────────────────────────────────────────────────
     A. Content cache — chặn double fetch
     ─────────────────────────────────────────────────────── */
  window.__xtruyenContentCache = window.__xtruyenContentCache || {};

  function _installContentCache() {
    if (!window.NovelAPI || !window.NovelAPI.content) return false;
    if (window.NovelAPI.__xtruyenCached) return true;
    window.NovelAPI.__xtruyenCached = true;

    var orig = window.NovelAPI.content.bind(window.NovelAPI);
    window.NovelAPI.content = async function(chapterUrl, datasend) {
      var key = String(chapterUrl || '');
      var c = window.__xtruyenContentCache[key];

      if (c && Date.now() - c.ts < 300000) {
        console.log('[xtruyen] content cache HIT: ' + key.slice(-50));
        return c.data;
      }

      var d = await orig(chapterUrl, datasend);

      if (d && d.content && d.content.length > 100) {
        window.__xtruyenContentCache[key] = { ts: Date.now(), data: d };
        var keys = Object.keys(window.__xtruyenContentCache);
        if (keys.length > 20) delete window.__xtruyenContentCache[keys[0]];
      }
      return d;
    };

    console.log('[xtruyen] ✅ API.content cached');
    return true;
  }

  /* ───────────────────────────────────────────────────────
     B. Loading overlay
     ─────────────────────────────────────────────────────── */
  var OVERLAY_ID = 'xtruyen-chapter-loading';

  function _ensureOverlay() {
    var el = document.getElementById(OVERLAY_ID);
    if (el) return el;

    if (!document.getElementById('xtruyen-loading-css')) {
      var s = document.createElement('style');
      s.id = 'xtruyen-loading-css';
      s.textContent =
        '#' + OVERLAY_ID + '{position:fixed;inset:0;z-index:15000;' +
        'background:rgba(10,10,15,.92);backdrop-filter:blur(8px);' +
        '-webkit-backdrop-filter:blur(8px);' +
        'display:none;align-items:center;justify-content:center;' +
        'flex-direction:column;gap:20px;}' +
        '#' + OVERLAY_ID + '.visible{display:flex;}' +
        '#' + OVERLAY_ID + ' .xtl-spin{width:64px;height:64px;' +
        'border:5px solid rgba(168,85,247,.15);border-top-color:#a855f7;' +
        'border-radius:50%;animation:xtlSpin .9s linear infinite;}' +
        '#' + OVERLAY_ID + ' .xtl-text{color:#fff;font-size:14px;' +
        'font-weight:700;letter-spacing:2px;' +
        'background:linear-gradient(135deg,#a855f7,#4dabf7);' +
        '-webkit-background-clip:text;-webkit-text-fill-color:transparent;' +
        'background-clip:text;text-align:center;padding:0 20px;max-width:80vw;}' +
        '#' + OVERLAY_ID + ' .xtl-sub{color:#888;font-size:12px;' +
        'max-width:80vw;text-align:center;line-height:1.5;}' +
        '@keyframes xtlSpin{to{transform:rotate(360deg)}}';
      document.head.appendChild(s);
    }

    el = document.createElement('div');
    el.id = OVERLAY_ID;
    el.innerHTML =
      '<div class="xtl-spin"></div>' +
      '<div class="xtl-text" id="xtl-text-main">ĐANG TẢI CHƯƠNG...</div>' +
      '<div class="xtl-sub" id="xtl-text-sub">Đang giải mã nội dung...</div>';
    document.body.appendChild(el);
    return el;
  }

  function _show(main, sub) {
    var el = _ensureOverlay();
    if (main) { var m = el.querySelector('#xtl-text-main'); if (m) m.textContent = main; }
    if (sub)  { var s = el.querySelector('#xtl-text-sub');  if (s) s.textContent = sub;  }
    el.classList.add('visible');
  }

  function _hide() {
    var el = document.getElementById(OVERLAY_ID);
    if (el) el.classList.remove('visible');
  }

  /* Đợi reader render content xong */
  function _waitForRender(maxMs) {
    return new Promise(function(resolve) {
      var start = Date.now();
      function check() {
        var NR = window.NovelReader;
        if (NR && NR.isOpen && NR.isOpen()) {
          var c = document.getElementById('novel-content');
          if (c && (c.textContent || '').length > 200) {
            // Đợi thêm 1 nhịp cho layout ổn định
            setTimeout(function() { resolve(true); }, 200);
            return;
          }
        }
        if (Date.now() - start > maxMs) { resolve(false); return; }
        setTimeout(check, 80);
      }
      check();
    });
  }

  /* ───────────────────────────────────────────────────────
     C. Patch App.openChapter — hook loading
     ─────────────────────────────────────────────────────── */
  function _installLoadingPatch() {
    if (!window.NovelApp || !window.NovelApp.App) return false;
    var App = window.NovelApp.App;
    if (App.__xtruyenLoadingHooked) return true;
    App.__xtruyenLoadingHooked = true;

    var orig = App.openChapter.bind(App);
    App.openChapter = async function(globalIdx) {
      _show('ĐANG TẢI CHƯƠNG ' + (globalIdx + 1) + '...', 'Đang giải mã nội dung...');

      // Safety timeout — tránh treo overlay nếu có lỗi
      var safety = setTimeout(function() { _hide(); }, 25000);

      try {
        var p = orig.call(this, globalIdx);

        // Đợi content render trong reader
        await _waitForRender(20000);
        clearTimeout(safety);

        // Ẩn sau khi layout ổn
        setTimeout(_hide, 150);

        return await p;
      } catch (e) {
        clearTimeout(safety);
        _hide();
        throw e;
      }
    };

    console.log('[xtruyen] ✅ loading overlay patched');
    return true;
  }

  /* ───────────────────────────────────────────────────────
     D. Boot — retry cho tới khi API + App sẵn sàng
     ─────────────────────────────────────────────────────── */
  var tries = 0;
  var iv = setInterval(function() {
    tries++;
    var a = _installContentCache();
    var b = _installLoadingPatch();
    if (a && b) clearInterval(iv);
    if (tries > 200) clearInterval(iv);
  }, 100);

  /* E. Clean overlay khi reader đóng */
  setTimeout(function() {
    if (window.NovelReader && !window.NovelReader.__xtruyenClosePatched) {
      window.NovelReader.__xtruyenClosePatched = true;
      var origClose = window.NovelReader.close.bind(window.NovelReader);
      window.NovelReader.close = function() {
        _hide();
        return origClose.apply(this, arguments);
      };
    }
  }, 500);

})();