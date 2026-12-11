if (typeof decodeHTMLtext !== "function") {
  function decodeHTMLtext(s) {
    return String(s || "")
      .replace(/&#x([0-9a-fA-F]+);/g, function(_, h) { return String.fromCharCode(parseInt(h, 16)); })
      .replace(/&#(\d+);/g, function(_, d) { return String.fromCharCode(parseInt(d, 10)); })
      .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
      .replace(/&quot;/g, '"').replace(/&#039;|&apos;/g, "'").replace(/&nbsp;/g, " ");
  }
}

/* ═══════════════════════════════════════════════════════════════
   METRUYENHOT.ME PLUGIN v3 — VAAPP NOVEL
   Fix: regex tổng hợp 3 format list
     1. Home: <div class="book-item"><a><img><h3><div class=name-book>
     2. Search: <div class="full"><a><img><h3><div class=name-book>
     3. List:  <td class=image><a><img></a>...<h3 class=rv-home-a-title><a>TITLE</a>
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://metruyenhot.me";
var UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";

/* ─── MANIFEST ─── */
function getManifest() {
  return JSON.stringify({
    "id": "metruyenhot",
    "name": "MeTruyenHot",
    "version": "3.0.1",
    "author": "VAAPP",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/metruyenhot.png",
    "info": "MeTruyenHot - Đọc truyện chữ online miễn phí",
    "isEnabled": true,
    "isAdult": false,
    "type": "NOVEL",
    "layoutType": "VERTICAL",
    "playerType": "exoplayer",
    "adblock": true,
    "debug": true
  });
}

/* ─── HOME SECTIONS ─── */
function getHomeSections() {
  return JSON.stringify([
    { "slug": "/danh-sach/truyen-moi-cap-nhat/", "title": "Truyện Mới Cập Nhật", "type": "Grid" },
    { "slug": "/danh-sach/truyen-hot/",          "title": "Truyện Hot",          "type": "Grid" },
    { "slug": "/danh-sach/truyen-full/",         "title": "Truyện Full",         "type": "Grid" },
    { "slug": "/danh-sach/ngon-tinh-hay/",       "title": "Ngôn Tình Hay",       "type": "Grid" },
    { "slug": "/danh-sach/tien-hiep-hay/",       "title": "Tiên Hiệp Hay",       "type": "Grid" }
  ]);
}

/* ─── CATEGORIES ─── */
function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "/the-loai/ngon-tinh/",    "name": "Ngôn Tình" },
    { "slug": "/the-loai/dam-my/",       "name": "Đam Mỹ" },
    { "slug": "/the-loai/tong-tai/",     "name": "Tổng Tài" },
    { "slug": "/the-loai/do-thi/",       "name": "Đô Thị" },
    { "slug": "/the-loai/he-thong/",     "name": "Hệ Thống" },
    { "slug": "/the-loai/huyen-huyen/",  "name": "Huyền Huyễn" },
    { "slug": "/the-loai/tien-hiep/",    "name": "Tiên Hiệp" },
    { "slug": "/the-loai/trong-sinh/",   "name": "Trọng Sinh" },
    { "slug": "/the-loai/xuyen-khong/",  "name": "Xuyên Không" },
    { "slug": "/the-loai/quan-truong/",  "name": "Quan Trường" },
    { "slug": "/the-loai/cung-dau/",     "name": "Cung Đấu" },
    { "slug": "/the-loai/co-dai/",       "name": "Cổ Đại" },
    { "slug": "/the-loai/kiem-hiep/",    "name": "Kiếm Hiệp" },
    { "slug": "/the-loai/linh-di/",      "name": "Linh Dị" },
    { "slug": "/the-loai/mat-the/",      "name": "Mạt Thế" }
  ]);
}

function getFilterConfig() {
  var cats = JSON.parse(getPrimaryCategories());
  return JSON.stringify({ category: cats });
}

/* ─── URL BUILDERS ─── */
function getUrlList(slug, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  slug = String(slug || "").replace(/^\/+|\/+$/g, "");
  if (slug.indexOf("http") === 0) {
    if (page > 1) return slug + (slug.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
    return slug;
  }
  var url = BASEURL + "/" + slug + "/";
  if (page > 1) url += "?page=" + page;
  return url;
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  var url = BASEURL + "/tim-truyen?q=" + encodeURIComponent(keyword || "");
  if (page > 1) url += "&page=" + page;
  return url;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return "";
  if (slug.indexOf("http") === 0) return slug;
  return BASEURL + "/" + String(slug).replace(/^\/+|\/+$/g, "") + "/";
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _absUrl(u) {
  if (!u) return "";
  u = String(u).trim();
  if (u.indexOf("http") === 0) return u;
  if (u.indexOf("//") === 0) return "https:" + u;
  if (u.indexOf("/") === 0) return BASEURL + u;
  return BASEURL + "/" + u;
}

var EXCLUDE_SLUGS = /^(tim-truyen|tim-kiem-truyen|the-loai|danh-sach|review|contact|privacy-policy|terms|content-rules|confidental|gioi-thieu|ban-quyen|bao-loi|chinh-sach-bao-mat|dieu-khoan-su-dung|lich-su|cdn-cgi|tag|author|tac-gia|page)$/i;

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST — regex tổng hợp 3 format
   ═══════════════════════════════════════════════════════════════ */
function _parseBookItems(html) {
  var items = [];
  var seen = {};

  function addItem(slug, title, poster) {
    if (!slug || !title) return;
    slug = String(slug).toLowerCase().trim();
    if (slug.length < 3) return;
    if (!/^[a-z0-9][a-z0-9\-]*$/.test(slug)) return;
    if (EXCLUDE_SLUGS.test(slug)) return;
    if (seen[slug]) return;
    seen[slug] = 1;
    items.push({
      id: slug,
      title: decodeHTMLtext(title.trim()),
      posterUrl: _absUrl(poster),
      episode_current: "",
      quality: "",
      year: "",
      lang: ""
    });
  }

  /* ⭐ Regex tổng hợp:
       <a href="/slug/"><img ... data-src|src="..."> ... <h3 class=...><a>NAME</a>
       hoặc <h3>...<div class=name-book>NAME</div>
  */
  var re = /<a\s[^>]*href="\/([a-z0-9][a-z0-9\-]{2,})\/"[^>]*>\s*<img[^>]*?(?:data-src|src)="([^"]+)"[\s\S]{0,2000}?<(?:h3[^>]*>\s*<a[^>]*>|div\s+class="?name-book"?[^>]*>)([^<]+)/gi;

  var m;
  var matched = 0;
  while ((m = re.exec(html)) !== null) {
    matched++;
    if (matched > 500) break;
    var poster = m[2];
    if (/logo|icon|favicon|banner|avatar|pixel|blank|loading/i.test(poster)) continue;
    addItem(m[1], m[3], poster);
  }
  console.log("[metruyenhot] regex1 matched=" + matched + " → items=" + items.length);

  /* ⭐ Fallback 1: <a class="book-name" href="/slug/">TITLE</a> (mục Truyện mới cập nhật trên home) */
  var reT = /<a\s+class="?book-name"?[^>]*href="\/([a-z0-9][a-z0-9\-]{2,})\/"[^>]*>([^<]+)<\/a>/gi;
  var mt;
  var mT = 0;
  while ((mt = reT.exec(html)) !== null) {
    mT++;
    if (mT > 500) break;
    addItem(mt[1], mt[2], "");
  }
  console.log("[metruyenhot] regex2 (book-name) matched=" + mT + " → items=" + items.length);

  /* ⭐ Fallback 2: chỉ match rv-home-a-title nếu vẫn rỗng */
  if (items.length === 0) {
    var reF = /<h3[^>]*class="?[^"]*rv-home-a-title[^"]*"?[^>]*>\s*<a\s[^>]*href="\/([a-z0-9][a-z0-9\-]{2,})\/"[^>]*>([^<]+)<\/a>/gi;
    var mf;
    var mF = 0;
    while ((mf = reF.exec(html)) !== null) {
      mF++;
      if (mF > 500) break;
      addItem(mf[1], mf[2], "");
    }
    console.log("[metruyenhot] fallback rv-title matched=" + mF + " → items=" + items.length);
  }

  return items;
}

function parseListResponse(html, apiUrl) {
  console.log("[metruyenhot] parseList url=" + apiUrl + " | htmlLen=" + (html ? html.length : 0));
  var items = _parseBookItems(html);

  var page = 1;
  var m = apiUrl.match(/[?&]page=(\d+)/);
  if (m) page = parseInt(m[1], 10);

  return JSON.stringify({
    items: items,
    pagination: { currentPage: page, totalPages: 9999 }
  });
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   Parse chapters (regex on raw HTML)
   ═══════════════════════════════════════════════════════════════ */
function _parseChaptersRaw(html) {
  var arr = [];
  var seen = {};

  /* <a href="/slug/chuong-N/" title="...">NAME</a> */
  var re = /<a\s[^>]*href="([^"]*\/chuong-(\d+)\/?)"[^>]*>([\s\S]*?)<\/a>/gi;
  var m;
  while ((m = re.exec(html)) !== null) {
    var href = m[1];
    var n = parseInt(m[2], 10);
    if (!n || n <= 0 || n > 99999) continue;
    if (seen[n]) continue;
    seen[n] = 1;
    var name = m[3].replace(/<[^>]+>/g, "").trim();
    if (!name) name = "Chương " + n;
    arr.push({ n: n, href: href, name: name });
  }
  return arr;
}

function _getLastPage(html) {
  /* Nút .nexts trỏ tới trang cuối */
  var m = html.match(/class="nexts"[\s\S]{0,300}?page=(\d+)/i);
  if (m) return parseInt(m[1], 10);

  /* Fallback: max page number */
  var max = 1;
  var re = /[?&]page=(\d+)/g;
  var mm;
  while ((mm = re.exec(html)) !== null) {
    var p = parseInt(mm[1], 10);
    if (p > max && p < 5000) max = p;
  }
  return max;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  console.log("[metruyenhot] parseMovieDetail url=" + apiUrl);

  var slugM = apiUrl.match(/metruyenhot\.me\/([^\/\?]+)/);
  var slug = slugM ? slugM[1] : "";

  /* Title */
  var title = "";
  var tm = html.match(/<h1\s+class="?title"?[^>]*>[\s\S]*?<a[^>]*>([^<]+)<\/a>/i);
  if (tm) title = tm[1].trim();
  if (!title) {
    var tm2 = html.match(/<h1[^>]*>([^<]+)<\/h1>/i);
    if (tm2) title = tm2[1].trim();
  }
  if (!title) {
    var tm3 = html.match(/<title>([^<]+)<\/title>/i);
    if (tm3) title = tm3[1].split(" - ")[0].trim();
  }
  title = decodeHTMLtext(title);

  /* Cover */
  var cover = "";
  var cm = html.match(/<div class="wrap-detail[\s\S]{0,500}?<img[^>]*(?:data-src|src)="([^"]+)"/i);
  if (cm) cover = cm[1];
  if (!cover) {
    var ogm = html.match(/<meta\s+property="og:image:url"\s+content="([^"]+)"/i);
    if (ogm) cover = ogm[1];
  }
  cover = _absUrl(cover);

  /* Author */
  var author = "";
  var am = html.match(/<span\s+itemprop="author"[^>]*>([^<]+)<\/span>/i);
  if (am) author = decodeHTMLtext(am[1].trim());

  /* Genres */
  var genres = [];
  var gre = /<span\s+itemprop="?genre"?[^>]*>([^<]+)<\/span>/gi;
  var gm;
  while ((gm = gre.exec(html)) !== null) {
    var g = decodeHTMLtext(gm[1].trim());
    if (g && genres.indexOf(g) < 0) genres.push(g);
  }

  /* Status */
  var status = "";
  var sm = html.match(/<p>\s*Trạng thái:\s*<span\s+class="?status"?[^>]*>([^<]+)<\/span>/i);
  if (sm) status = sm[1].trim();

  /* Description */
  var description = "";
  var dm = html.match(/<span\s+itemprop="description"[^>]*>([\s\S]*?)<\/span>/i);
  if (dm) description = dm[1].replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
  if (!description) {
    var dm2 = html.match(/<meta\s+name="description"\s+content="([^"]+)"/i);
    if (dm2) description = dm2[1];
  }
  description = decodeHTMLtext(description);

  /* Parse chapters */
  var chaptersPage1 = _parseChaptersRaw(html);
  var maxN = 0;
  for (var i = 0; i < chaptersPage1.length; i++) {
    if (chaptersPage1[i].n > maxN) maxN = chaptersPage1[i].n;
  }

  var lastPage = _getLastPage(html);
  console.log("[metruyenhot] page1 chapters=" + chaptersPage1.length
    + " | maxN=" + maxN + " | lastPage=" + lastPage);

  if (lastPage > 1 && maxN < 50000) {
    var lastUrl = BASEURL + "/" + slug + "/?page=" + lastPage;
    console.log("[metruyenhot] fetch last page: " + lastUrl);
    var res = httpRequest(lastUrl, {
      method: "GET",
      headers: {
        "User-Agent": UA,
        "Referer": BASEURL + "/" + slug + "/",
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Accept-Language": "vi-VN,vi;q=0.9"
      }
    });
    if (res && res.isSuccessful && res.body && res.body.length > 1000) {
      var lastChapters = _parseChaptersRaw(res.body);
      var newMax = maxN;
      for (var j = 0; j < lastChapters.length; j++) {
        if (lastChapters[j].n > newMax) newMax = lastChapters[j].n;
      }
      console.log("[metruyenhot] last page: " + lastChapters.length + " links | newMax=" + newMax);
      maxN = newMax;
    } else {
      console.log("[metruyenhot] last page FAIL status=" + (res ? res.status : "?")
        + " bodyLen=" + (res && res.body ? res.body.length : 0));
    }
  }

  /* Fallback estimate */
  if (maxN === 0 && lastPage > 1) {
    maxN = lastPage * 50;
    console.log("[metruyenhot] estimate maxN=" + maxN);
  }

  /* Sinh chapters */
  var allChapters = [];
  for (var k = 1; k <= maxN; k++) {
    allChapters.push({
      id: BASEURL + "/" + slug + "/chuong-" + k + "/",
      name: "Chương " + k,
      slug: "chuong-" + k
    });
  }

  console.log("[metruyenhot] DETAIL: title=" + title
    + " | chapters=" + maxN
    + " | pages=" + lastPage
    + " | genres=" + genres.length);

  return JSON.stringify({
    id: slug,
    title: title,
    posterUrl: cover,
    backdropUrl: cover,
    description: description,
    casts: author,
    category: genres.join(", "),
    status: status,
    episode_current: maxN > 0 ? (maxN + " chương") : "",
    chapterMeta: {
      mode: "pattern",
      totalChapters: maxN,
      tabSize: 100,
      slug: slug,
      chapterUrlPattern: BASEURL + "/{slug}/chuong-{N}/"
    },
    servers: [{
      name: "Danh sách chương",
      episodes: allChapters
    }]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE (NỘI DUNG CHƯƠNG)
   ═══════════════════════════════════════════════════════════════ */
function _decodeObfuscatedP(content) {
  return content.replace(/<p([^>]*)><\/p>/g, function(m, attrs) {
    var re = /\s([a-zA-Z][a-zA-Z0-9_-]+)="([^"]*)"/g;
    var am;
    var last = null;
    while ((am = re.exec(attrs)) !== null) {
      var name = am[1].toLowerCase();
      if (name === "class" || name === "style") continue;
      if (name.indexOf("on") === 0) continue;
      last = am[2];
    }
    if (last && last.indexOf("&nbsp;") >= 0) return "<p>" + last + "</p>";
    if (last && last.length > 20) return "<p>" + last + "</p>";
    return m;
  });
}

function parseDetailResponse(html, apiUrl, datasend) {
  var contentHtml = "";

  var cm = html.match(/<div\s+class="[^"]*chapter-c[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
  if (cm) contentHtml = cm[1];

  if (!contentHtml) {
    var cm2 = html.match(/<div\s+id="j_content"[\s\S]*?<div\s+class="[^"]*content[^"]*"[^>]*>([\s\S]*?)<\/div>/i);
    if (cm2) contentHtml = cm2[1];
  }

  contentHtml = _decodeObfuscatedP(contentHtml);

  contentHtml = contentHtml
    .replace(/<span\s+class="show-bs"[\s\S]*?<\/span>/gi, "")
    .replace(/<div\s+id="content-metruyenhot"[^>]*><\/div>/gi, "")
    .replace(/<div\s+id="show_ads[^"]*"[^>]*>[\s\S]*?<\/div>/gi, "")
    .replace(/<style[\s\S]*?<\/style>/gi, "")
    .replace(/<script[\s\S]*?<\/script>/gi, "")
    .replace(/&nbsp;/g, " ")
    .replace(/\n{3,}/g, "\n\n")
    .trim();

  /* Extract từ shadow DOM script (4 đoạn cuối) */
  try {
    var sM = html.match(/var\s+contentS\s*=\s*'((?:[^'\\]|\\.)*)';/);
    if (sM) {
      var sc = sM[1]
        .replace(/\\'/g, "'")
        .replace(/\\"/g, '"')
        .replace(/\\n/g, "\n")
        .replace(/\\t/g, "\t")
        .replace(/\\\\/g, "\\");
      sc = sc.replace(/<style[\s\S]*?<\/style>/gi, "");
      sc = _decodeObfuscatedP(sc);
      if (sc.trim().length > 50) contentHtml += sc;
    }
  } catch(e) {
    console.log("[metruyenhot] shadow extract err: " + e.message);
  }

  if (!contentHtml || contentHtml.replace(/<[^>]+>/g, "").trim().length < 50) {
    var ps = [];
    var pre = /<p[^>]*>([\s\S]*?)<\/p>/g;
    var pm;
    while ((pm = pre.exec(html)) !== null) {
      var t = pm[1].replace(/<[^>]+>/g, "").trim();
      if (t.length > 30 && !/truyenhot|quảng cáo|advertisement/i.test(t)) {
        ps.push("<p>" + pm[1].trim() + "</p>");
      }
    }
    if (ps.length > 0) contentHtml = ps.join("\n");
  }

  if (!contentHtml || contentHtml.replace(/<[^>]+>/g, "").trim().length < 30) {
    contentHtml = "<p>Không tải được nội dung chương. Vui lòng thử lại.</p>";
  }

  console.log("[metruyenhot] content len=" + contentHtml.length
    + " | url=" + (apiUrl || "").slice(0, 80));

  return JSON.stringify({
    isEmbed: false,
    content: contentHtml
  });
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}