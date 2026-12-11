/* ═══════════════════════════════════════════════════════════════
   STORYA.CLICK PLUGIN v6 — VAAPP NOVEL
   Web đổi sang Next.js SSR, API /api/v1/* đã gỡ bỏ.
   - List/Search/Genre/Rankings: parse HTML (render server-side)
   - Detail:  /vi/stories/{slug}?order=asc  (100 chương/trang, ?cpage=N)
   - Chapter: /vi/stories/{slug}/{chap-slug}  -> div.reader-content
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://storya.click";
var PAGE_SIZE = 100;

/* ─── MANIFEST ─── */
function getManifest() {
  return JSON.stringify({
    "id": "storya",
    "name": "Storya",
    "version": "6.0.1",
    "author": "VAAPP",
    "baseUrl": BASEURL,
    "imageReferer": BASEURL + "/",
    "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/storya.png",
    "info": "Storya - Đọc truyện chữ online miễn phí",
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
    { "slug": "truyen-moi",     "title": "Truyện Mới",     "type": "Grid" },
    { "slug": "truyen-hot",     "title": "Hot Tuần",        "type": "Grid" },
    { "slug": "doc-nhieu",      "title": "Đọc Nhiều",       "type": "Grid" },
    { "slug": "moi-cap-nhat",   "title": "Mới Cập Nhật",    "type": "Grid" }
  ]);
}

/* ─── CATEGORIES (slug khớp /vi/genres/{slug}) ─── */
function getPrimaryCategories() {
  return JSON.stringify([
    { "slug": "tien-hiep",   "name": "Tiên Hiệp" },
    { "slug": "kiem-hiep",   "name": "Kiếm Hiệp" },
    { "slug": "ngon-tinh",   "name": "Ngôn Tình" },
    { "slug": "do-thi",      "name": "Đô Thị" },
    { "slug": "huyen-huyen", "name": "Huyền Huyễn" },
    { "slug": "xuyen-khong", "name": "Xuyên Không" },
    { "slug": "trong-sinh",  "name": "Trọng Sinh" },
    { "slug": "he-thong",    "name": "Hệ Thống" },
    { "slug": "co-dai",      "name": "Cổ Đại" },
    { "slug": "linh-di",     "name": "Linh Dị" },
    { "slug": "mat-the",     "name": "Mạt Thế" },
    { "slug": "quan-truong", "name": "Quan Trường" },
    { "slug": "lich-su",     "name": "Lịch Sử" },
    { "slug": "trinh-tham",  "name": "Trinh Thám" },
    { "slug": "vong-du",     "name": "Võng Du" }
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

  switch (slug) {
    case "truyen-moi":
    case "truyen-full":
      return BASEURL + "/vi/stories" + (page > 1 ? "?page=" + page : "");
    case "truyen-hot":
      return BASEURL + "/vi/rankings?tab=week";
    case "doc-nhieu":
      return BASEURL + "/vi/rankings";
    case "moi-cap-nhat":
      return BASEURL + "/vi/rankings?tab=latest";
  }
  /* thể loại — web không phân trang server-side (luôn 40 item) */
  return BASEURL + "/vi/genres/" + slug;
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
  return BASEURL + "/vi/search?q=" + encodeURIComponent(keyword || "") + "&page=" + page;
}

function getUrlDetail(slug, datasend) {
  if (!slug) return "";
  var s = String(slug);
  if (s.indexOf("http") === 0) {
    if (s.indexOf("order=") >= 0) return s;
    return s + (s.indexOf("?") >= 0 ? "&" : "?") + "order=asc";
  }
  /* order=asc -> danh sách chương chạy 1..100 (khớp firstPageChapters) */
  return BASEURL + "/vi/stories/" + s.replace(/^\/+/, "").replace(/\/+$/, "") + "?order=asc";
}

/* ─── HELPERS ─── */
function _absUrl(u) {
  if (!u) return "";
  u = String(u).trim();
  if (u.indexOf("http") === 0) return u;
  if (u.indexOf("//") === 0) return "https:" + u;
  if (u.indexOf("/") === 0) return BASEURL + u;
  return BASEURL + "/" + u;
}

function _decodeNextImage(url) {
  if (!url) return url;
  if (url.indexOf("/_next/image") >= 0) {
    var m = url.match(/[?&]url=([^&]+)/);
    if (m) { try { return decodeURIComponent(m[1]); } catch(e) { return url; } }
  }
  return url;
}

function _stripTags(s) {
  return String(s || "").replace(/<[^>]+>/g, " ").replace(/\s+/g, " ").trim();
}

function _clean(s) {
  s = _stripTags(s);
  try { return decodeHTMLtext(s); } catch(e) { return s; }
}

function _pageFromUrl(url) {
  var m = String(url || "").match(/[?&]page=(\d+)/);
  return m ? parseInt(m[1], 10) : 1;
}

/* ─── PAGINATION ───
   search: text "Trang X/Y"
   /vi/stories: có rel="next" (không rõ tổng) -> 999
   genres/rankings: không phân trang -> 1            */
function _parsePagination(html, url) {
  var cur = _pageFromUrl(url);
  var txt = String(html || "").replace(/<!--[\s\S]*?-->/g, " ");
  var m = txt.match(/Trang\s*(\d+)\s*\/\s*(\d+)/);
  if (m) return { currentPage: parseInt(m[1], 10) || cur, totalPages: parseInt(m[2], 10) || 1 };
  if (/rel="next"/.test(html || "")) return { currentPage: cur, totalPages: 999 };
  return { currentPage: cur, totalPages: 1 };
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST CARDS (grid + ranking)
   ═══════════════════════════════════════════════════════════════ */
function _parseCards(html) {
  var items = [], seen = {};
  var re = /<a[^>]*href="\/vi\/stories\/([a-z0-9][a-z0-9\-]*)"[^>]*>([\s\S]*?)<\/a>/g;
  var m;
  while ((m = re.exec(html || "")) !== null) {
    var slug = m[1];
    if (seen[slug]) continue;
    var inner = m[2];
    var title = "", poster = "";

    var imgM = inner.match(/<img[^>]*>/);
    if (imgM) {
      var tag = imgM[0];
      var alt = tag.match(/alt="([^"]*)"/);
      var src = tag.match(/(?:src|srcSet)="([^"]+)"/);
      if (alt) title = alt[1].trim();
      if (src) poster = _absUrl(_decodeNextImage(src[1].split(" ")[0]));
    }
    if (!title) {
      var t = _stripTags(inner);
      if (t.length >= 2) title = t;
    }
    if (!poster) {
      /* ranking: ảnh nằm trong cùng <li>, TRƯỚC anchor (cách ~4000 ký tự vì class dài) */
      var liStart = html.lastIndexOf("<li", m.index);
      if (liStart < 0) liStart = Math.max(0, m.index - 8000);
      var before = html.lastIndexOf("<img", m.index);
      if (before >= liStart && before >= 0) {
        var end = html.indexOf(">", before);
        if (end > before) {
          var tag2 = html.substring(before, end + 1);
          var src2 = tag2.match(/(?:src|srcSet)="([^"]+)"/);
          if (src2) poster = _absUrl(_decodeNextImage(src2[1].split(" ")[0]));
        }
      }
    }

    if (!title) continue;
    seen[slug] = 1;
    items.push({
      id: slug,
      title: _clean(title),
      posterUrl: poster,
      description: "", year: "", quality: "",
      episode_current: "", lang: ""
    });
  }
  return items;
}

function parseListResponse(html, apiUrl) {
  var items = _parseCards(html);
  var pg = _parsePagination(html, apiUrl);
  return JSON.stringify({ items: items, pagination: pg });
}

function parseSearchResponse(html, apiUrl) {
  return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER LIST  (<li id="ch-{order}">)
   ═══════════════════════════════════════════════════════════════ */
function _parseChapters(html, slug) {
  var items = [];
  var re = /<li id="ch-(\d+)"[\s\S]{0,900}?<a[^>]*href="(\/vi\/stories\/[^"]+?)"[\s\S]{0,700}?<span[^>]*>(\d+)<\/span>\s*<span[^>]*>([\s\S]*?)<\/span>/g;
  var m;
  while ((m = re.exec(html || "")) !== null) {
    var order = parseInt(m[3], 10) || parseInt(m[1], 10);
    var name = _clean(m[4]);
    var href = m[2];
    var chSlug = href.split("/").pop();
    items.push({
      id: BASEURL + href,
      name: "Chương " + order + (name ? ": " + name : ""),
      slug: chSlug,
      order: order
    });
  }
  /* trang mặc định trả MỚI NHẤT TRƯỚC -> luôn sort ASC theo số chương */
  items.sort(function(a, b) { return (a.order || 0) - (b.order || 0); });
  return items;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
  console.log("[storya] parseMovieDetail url=" + apiUrl);

  var slugM = String(apiUrl || "").match(/\/vi\/stories\/([^\/\?#]+)/);
  var slug = slugM ? slugM[1] : "";
  if (!slug) return JSON.stringify({ id: "", title: "Không tìm thấy truyện", chapterMeta: null, servers: [] });

  var title = slug;
  var titleM = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/);
  if (titleM) title = _clean(titleM[1]);
  if (!title) title = slug;

  var cover = "";
  var coverM = html.match(/<img[^>]+alt="[^"]*"[^>]*src="([^"]+)"/);
  if (coverM) cover = _absUrl(_decodeNextImage(coverM[1]));

  var status = "";
  if (html.indexOf(">Hoàn thành<") >= 0) status = "Hoàn thành";
  else if (html.indexOf(">Đang ra<") >= 0) status = "Đang ra";

  /* tổng chương: <dt>chương</dt><dd>313</dd> */
  var totalChapters = 0;
  var totalM = html.match(/>chương<\/dt>\s*<dd[^>]*>([\d.,]+)<\/dd>/);
  if (totalM) totalChapters = parseInt(totalM[1].replace(/[^\d]/g, ""), 10) || 0;

  /* thể loại */
  var genres = [];
  var gre = /href="\/vi\/genres\/[^"]+"[^>]*>([^<]{2,50})<\/a>/g;
  var gm;
  while ((gm = gre.exec(html)) !== null) {
    var g = _clean(gm[1]);
    if (g && genres.indexOf(g) < 0) genres.push(g);
  }

  /* mô tả: JSON-LD Book -> p mô tả -> meta */
  var description = "";
  try {
    var ldM = html.match(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g) || [];
    for (var i = 0; i < ldM.length; i++) {
      var raw = ldM[i].replace(/<\/?script[^>]*>/g, "");
      var obj = JSON.parse(raw);
      var node = (obj && obj["@type"] === "Book") ? obj
               : (obj && Array.isArray(obj["@graph"])) ? obj["@graph"].filter(function(x){ return x && x["@type"] === "Book"; })[0]
               : null;
      if (node && node.description) { description = String(node.description); break; }
    }
  } catch(e) {}
  if (!description) {
    var descM = html.match(/<p class="whitespace-pre-line leading-relaxed[^"]*"[^>]*>([\s\S]*?)<\/p>/);
    if (descM) description = _stripTags(descM[1]);
  }
  if (!description) {
    var descMeta = html.match(/<meta name="description" content="([^"]+)"/);
    if (descMeta) description = _clean(descMeta[1]);
  }

  /* danh sách chương (trang 1 — order=asc) */
  var rawChaps = _parseChapters(html, slug);

  if (!totalChapters && rawChaps.length) {
    totalChapters = rawChaps[rawChaps.length - 1].order || rawChaps.length;
  }
  if (!totalChapters) totalChapters = rawChaps.length;

  var episodes = rawChaps.map(function(ch) {
    return { id: ch.id, name: ch.name, slug: ch.slug };
  });

  var totalPages = Math.ceil(totalChapters / PAGE_SIZE) || 1;

  console.log("[storya] detail: title=" + title
    + " | chapters=" + episodes.length + "/" + totalChapters
    + " | totalPages=" + totalPages
    + " | genres=" + genres.length);

  return JSON.stringify({
    id: slug,
    title: title,
    posterUrl: cover,
    backdropUrl: cover,
    description: description,
    casts: "",
    category: genres.join(", "),
    status: status,
    episode_current: totalChapters > 0 ? (totalChapters + " chương") : "",
    chapterMeta: {
      mode: "server",
      totalPages: totalPages,
      totalChapters: totalChapters,
      pageSize: PAGE_SIZE,
      pageUrlPattern: BASEURL + "/vi/stories/{slug}?order=asc&cpage={page}",
      slug: slug,
      firstPageChapters: episodes.slice(0, PAGE_SIZE)
    },
    servers: [{ name: "Danh sách chương", episodes: episodes.slice(0, PAGE_SIZE) }]
  });
}

/* ═══════════════════════════════════════════════════════════════
   PARSE 1 TRANG DANH SÁCH CHƯƠNG (?order=asc&cpage=N)
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
  console.log("[storya] parseChapterPage url=" + String(url || "").slice(0, 140));

  var m = String(url || "").match(/\/vi\/stories\/([^\/\?#]+)/);
  if (!m) {
    console.log("[storya] parseChapterPage: URL không khớp");
    return JSON.stringify([]);
  }
  var list = _parseChapters(html, m[1]);
  console.log("[storya] parseChapterPage -> " + list.length + " chapters");
  return JSON.stringify(list);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE NỘI DUNG CHƯƠNG (div.reader-content)
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
  var contentHtml = "";

  var idx = String(html || "").indexOf('class="reader-content"');
  if (idx >= 0) {
    var sec = html.substring(idx);
    var gt = sec.indexOf(">");
    if (gt >= 0) sec = sec.substring(gt + 1);
    var end = sec.indexOf("</article>");
    if (end < 0) end = sec.length;
    else {
      /* giữ </div> đóng cuối trước </article> */
      end = Math.max(sec.lastIndexOf("</div>", end), 0);
    }
    contentHtml = sec.substring(0, end)
      .replace(/<script[\s\S]*?<\/script>/g, "")
      .replace(/\n{3,}/g, "\n\n")
      .trim();
    if (contentHtml.indexOf("</div>") < 0 && contentHtml.lastIndexOf("</p>") > 0) {
      contentHtml = contentHtml + "</div>";
    }
  }

  if (!contentHtml || contentHtml.length < 30) {
    contentHtml = "<div><p>Không tải được nội dung chương. Vui lòng thử lại.</p></div>";
  }

  console.log("[storya] content len=" + contentHtml.length);
  return JSON.stringify({ isEmbed: false, content: contentHtml });
}

function parseEmbedResponse(html, url) {
  return JSON.stringify({ url: url, isEmbed: false });
}
