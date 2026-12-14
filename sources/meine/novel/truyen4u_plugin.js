/* ═══════════════════════════════════════════════════════════════
   TRUYEN4U PLUGIN — VAAPP NOVEL
   Site: https://truyen4u.com
   Type: NOVEL
   Cơ chế lấy chương: FETCH trang detail → parse toàn bộ list
   (KHÔNG dùng pattern logic vì URL chương có ID ngẫu nhiên)
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://truyen4u.com";

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
    return JSON.stringify({
        "id": "truyen4u",
        "name": "Truyen4U",
        "version": "1.0.1",
        "author": "VAAPP",
        "description": "Đọc truyện chữ online tổng hợp — Truyen4U.Com",
        "baseUrl": BASEURL,
        "imageReferer": BASEURL + "/",
        "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/truyen4u.png",
        "referrer": BASEURL + "/",
        "isEnabled": true,
        "isAdult": false,
        "type": "NOVEL",
        "layoutType": "VERTICAL",
        "playerType": "exoplayer",
        "debug": true
    });
}

/* ═══════════════════════════════════════════════════════════════
   HOME SECTIONS
   ═══════════════════════════════════════════════════════════════ */
function getHomeSections() {
    return JSON.stringify([
        { "slug": "/?filter=new",             "title": "Truyện Mới Cập Nhật", "type": "Horizontal" },
        { "slug": "/the-loai/truyen-teen/",   "title": "Truyện Teen",         "type": "Horizontal" },
        { "slug": "/the-loai/fanfiction/",    "title": "Fan Fiction",         "type": "Horizontal" },
        { "slug": "/the-loai/lang-man/",      "title": "Lãng Mạn",            "type": "Horizontal" },
        { "slug": "/the-loai/ngon-tinh/",     "title": "Ngôn Tình",           "type": "Horizontal" },
        { "slug": "/the-loai/xuyen-khong/",   "title": "Xuyên Không",         "type": "Horizontal" },
        { "slug": "/the-loai/dam-my/",        "title": "Đam Mỹ",              "type": "Horizontal" },
        { "slug": "/the-loai/huyen-huyen/",   "title": "Huyền Huyễn",         "type": "Horizontal" },
        { "slug": "/the-loai/tien-hiep/",     "title": "Tiên Hiệp",           "type": "Horizontal" },
        { "slug": "/the-loai/kiem-hiep/",     "title": "Kiếm Hiệp",           "type": "Horizontal" },
        { "slug": "/the-loai/do-thi/",        "title": "Đô Thị",              "type": "Horizontal" },
        { "slug": "/the-loai/co-dai/",        "title": "Cổ Đại",              "type": "Horizontal" },
        { "slug": "/the-loai/hanh-dong/",     "title": "Hành Động",           "type": "Horizontal" },
        { "slug": "/the-loai/kinh-di/",       "title": "Kinh Dị",             "type": "Horizontal" },
        { "slug": "/the-loai/tam-linh/",      "title": "Tâm Linh",            "type": "Horizontal" },
        { "slug": "/the-loai/tieu-thuyet/",   "title": "Tiểu Thuyết",         "type": "Horizontal" }
    ]);
}

/* ═══════════════════════════════════════════════════════════════
   PRIMARY CATEGORIES
   ═══════════════════════════════════════════════════════════════ */
function getPrimaryCategories() {
    return JSON.stringify([
        { "slug": "/the-loai/truyen-teen/",    "name": "Truyện Teen" },
        { "slug": "/the-loai/fanfiction/",     "name": "Fan Fiction" },
        { "slug": "/the-loai/hu-cau/",         "name": "Hư Cấu" },
        { "slug": "/the-loai/tho-ca/",         "name": "Thơ Ca" },
        { "slug": "/the-loai/vien-tuong/",     "name": "Viễn Tưởng" },
        { "slug": "/the-loai/lang-man/",       "name": "Lãng Mạn" },
        { "slug": "/the-loai/chicklit/",       "name": "ChickLit" },
        { "slug": "/the-loai/hai-huoc/",       "name": "Hài Hước" },
        { "slug": "/the-loai/bi-an/",          "name": "Bí Ẩn" },
        { "slug": "/the-loai/kinh-di/",        "name": "Kinh Dị" },
        { "slug": "/the-loai/co-dien/",        "name": "Cổ Điển" },
        { "slug": "/the-loai/phieu-luu/",      "name": "Phiêu Lưu" },
        { "slug": "/the-loai/sieu-nhien/",     "name": "Siêu Nhiên" },
        { "slug": "/the-loai/tam-linh/",       "name": "Tâm Linh" },
        { "slug": "/the-loai/hanh-dong/",      "name": "Hành Động" },
        { "slug": "/the-loai/phi-tieu-thuyet/","name": "Phi Tiểu Thuyết" },
        { "slug": "/the-loai/truyen-ngan/",    "name": "Truyện Ngắn" },
        { "slug": "/the-loai/ma-ca-rong/",     "name": "Ma Cà Rồng" },
        { "slug": "/the-loai/ngau-nhien/",     "name": "Ngẫu Nhiên" },
        { "slug": "/the-loai/tieu-thuyet/",    "name": "Tiểu Thuyết" },
        { "slug": "/the-loai/nguoi-soi/",      "name": "Người Sói" },
        { "slug": "/the-loai/lich-su/",        "name": "Lịch Sử" },
        { "slug": "/the-loai/lgbt/",           "name": "LGBT" },
        { "slug": "/the-loai/thriller/",       "name": "Thriller" },
        { "slug": "/the-loai/dam-my/",         "name": "Đam Mỹ" },
        { "slug": "/the-loai/ngon-tinh/",      "name": "Ngôn Tình" },
        { "slug": "/the-loai/xuyen-khong/",    "name": "Xuyên Không" },
        { "slug": "/the-loai/do-thi/",         "name": "Đô Thị" }
    ]);
}

function getFilterConfig() {
    var cats = JSON.parse(getPrimaryCategories());
    return JSON.stringify({ category: cats });
}

/* ═══════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
    if (!slug) slug = "/?filter=new";
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}

    var url;
    if (slug.indexOf("http") === 0) {
        url = slug;
    } else {
        url = BASEURL + (slug.indexOf("/") === 0 ? slug : "/" + slug);
    }

    if (page > 1) {
        url += (url.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
    }
    return url;
}

function getUrlSearch(keyword, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}
    var url = BASEURL + "/tim-kiem/" + encodeURIComponent(keyword || "");
    if (page > 1) url += "?page=" + page;
    return url;
}

function getUrlDetail(slug, datasend) {
    if (!slug) return "";
    if (slug.indexOf("http") === 0) return slug;
    return BASEURL + "/" + slug.replace(/^\/+/, "");
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */

/* Chuẩn hóa slug từ URL: bỏ domain, query, hash, / ở 2 đầu */
function _extractSlug(href) {
    if (!href) return "";
    var s = String(href);
    if (s.indexOf(BASEURL) === 0) s = s.substring(BASEURL.length);
    s = s.replace(/^\/+|\/+$/g, "");
    var qi = s.indexOf("?");
    if (qi >= 0) s = s.substring(0, qi);
    var hi = s.indexOf("#");
    if (hi >= 0) s = s.substring(0, hi);
    return s;
}

/* Slug của chương = segment cuối của URL */
function _extractChapterSlug(href) {
    if (!href) return "";
    var s = String(href).split("?")[0].replace(/\/+$/, "");
    var segs = s.split("/").filter(function (x) { return x; });
    return segs[segs.length - 1] || "";
}

/* Parse story list từ `.storylist .story` (dùng cho cả home + search) */
function _parseStoryList($doc) {
    var items = [];
    var seen = {};

    $doc.find(".storylist .story").each(function () {
        var $self = this;
        var $a = $self.find("a.thumbnail").first();
        if (!$a || !$a.length) return;

        var href = $a.attr("href") || "";
        if (!href || seen[href]) return;
        if (/\/truyen-tranh[-_/]/i.test(href)) return;
        seen[href] = true;

        var title = $self.find("h2.crop-text-2 a").first().text().trim();
        if (!title) title = $self.find("h2 a").first().text().trim();
        if (!title) title = $a.attr("title") || "";

        var $img = $a.find("img").first();
        var poster = "";
        if ($img && $img.length) {
            poster = $img.attr("data-src") || $img.attr("src") || "";
        }

        var author = $self.find("p.user a").first().text().trim();
        var desc = $self.find("p.desc").first().text().trim();
        var partCount = $self.find("span.part-count").first().text().trim();

        var slug = _extractSlug(href);

        items.push({
            id: slug,
            title: title,
            posterUrl: poster,
            quality: partCount ? (partCount + " chương") : "",
            description: desc,
            casts: author
        });
    });

    return items;
}

/* Parse tổng số trang từ `.pagination-control .page a` */
function _parsePagination($doc, fallback) {
    var totalPages = fallback || 9999;
    $doc.find(".pagination-control .page a").each(function () {
        var href = this.attr("href") || "";
        var m = href.match(/[?&]page=(\d+)/);
        if (m) {
            var n = parseInt(m[1], 10);
            if (!isNaN(n) && n > totalPages) totalPages = n;
        }
    });
    return totalPages;
}

/* Bóc toàn bộ danh sách chương từ HTML detail page.
   Nguồn có 2 block .chapters (mới nhất + đầy đủ) → dedupe bằng href */
function _parseChapterList($doc) {
    var chapters = [];
    var seen = {};

    $doc.find(".chapters li.listc a, .chapters li a").each(function () {
        var href = this.attr("href") || "";
        var name = this.text().trim();
        if (!href || !name || seen[href]) return;
        seen[href] = true;

        chapters.push({
            id: href,
            url: href,
            name: name,
            slug: _extractChapterSlug(href)
        });
    });

    return chapters;
}

/* ═══════════════════════════════════════════════════════════════
   LIST PARSERS
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);
        var items = _parseStoryList($doc);
        var totalPages = _parsePagination($doc, 9999);

        log("parseListResponse → " + items.length + " items, totalPages=" + totalPages);

        return JSON.stringify({
            items: items,
            pagination: {
                currentPage: 1,
                totalPages: totalPages,
                totalItems: items.length,
                itemsPerPage: 20
            }
        });
    } catch (e) {
        log("parseListResponse err: " + e);
        return JSON.stringify({
            items: [],
            pagination: { currentPage: 1, totalPages: 1 }
        });
    }
}

function parseSearchResponse(html, apiUrl) {
    return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   DETAIL PARSER
   - Fetch HTML detail page 1 lần
   - Bóc toàn bộ danh sách chương trong 1 lượt (không phân trang)
   - Bơm thẳng vào firstPageChapters để UI render tức thì
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
    try {
        log("parseMovieDetail url=" + String(apiUrl || "").slice(0, 120));

        var $doc = _$(html);

        /* ─── Basic info ─── */
        var title = $doc.find("h1.title").first().text().trim()
                 || $doc.find("h1").first().text().trim();

        var posterUrl = $doc.find(".center.thumb img.cover").first().attr("src")
                     || $doc.find(".center.thumb img").first().attr("src")
                     || $doc.find("img[itemprop=image]").first().attr("src")
                     || "";

        var author = $doc.find("p.author a").first().text().trim();

        /* ─── Categories → markdown links ─── */
        var catList = [];
        $doc.find("p.story_categories a").each(function () {
            var name = this.text().trim();
            var href = this.attr("href") || "";
            var catSlug = _extractSlug(href);
            if (name && catSlug) {
                catList.push("[" + name + "](" + catSlug + ")");
            }
        });
        var category = catList.join(", ");

        /* ─── Status ─── */
        var status = $doc.find("p.story_completed").first().text().trim();

        /* ─── Description ─── */
        var description = "";
        var $descP = $doc.find(".description p").first();
        if ($descP && $descP.length) description = $descP.text().trim();

        /* ─── Chapters ─── */
        var chapters = _parseChapterList($doc);
        log("→ chapters=" + chapters.length);

        /* ─── Resolve slugPath ─── */
        var slugPath = "";
        if (apiUrl) {
            slugPath = _extractSlug(String(apiUrl).split("|")[0]);
        }
        if (!slugPath && chapters.length > 0) {
            var parts = _extractSlug(chapters[0].url).split("/");
            if (parts.length > 1) slugPath = parts[0];
        }
        log("→ slugPath=" + slugPath);

        /* ─── chapterMeta (server mode, 1 page duy nhất) ─── */
        var detailUrl = BASEURL + "/" + slugPath + "/";
        var cm = {
            mode: "server",
            totalChapters: chapters.length,
            totalPages: 1,
            pageSize: Math.max(chapters.length, 1),
            pageUrlPattern: detailUrl,   /* không có {page} → luôn trỏ về detail */
            chapterUrlPattern: "",
            slug: slugPath,
            firstPageChapters: chapters, /* ⭐ UI render tức thì, 0ms */
            pageDirection: "asc"
        };

        return JSON.stringify({
            id: slugPath,
            title: title || "Không có tiêu đề",
            posterUrl: posterUrl,
            backdropUrl: posterUrl,
            description: description,
            category: category,
            casts: author,
            status: status,
            chapterMeta: cm,   /* cho novel-api.js normalizeDetail */
            servers: [
                {
                    name: "Danh sách chương",
                    episodes: chapters,
                    chapterPagination: cm  /* tương thích bản native cũ */
                }
            ]
        });
    } catch (e) {
        log("parseMovieDetail err: " + e);
        return JSON.stringify({});
    }
}

/* ═══════════════════════════════════════════════════════════════
   CHAPTER PAGE PARSER
   App gọi khi cần fetch trang danh sách chương theo pageUrlPattern.
   Vì URL pattern = chính detail URL → parse lại chapter list y hệt.
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
    try {
        log("parseChapterPageResponse url=" + String(url || "").slice(0, 120));
        var $doc = _$(html);
        var chapters = _parseChapterList($doc);
        log("→ " + chapters.length + " chapters");
        return JSON.stringify(chapters);
    } catch (e) {
        log("parseChapterPageResponse err: " + e);
        return JSON.stringify([]);
    }
}

/* ═══════════════════════════════════════════════════════════════
   CHAPTER CONTENT PARSER
   Đọc nội dung chương từ `.chapter-content`
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
    try {
        log("parseDetailResponse url=" + String(apiUrl || "").slice(0, 120));

        var $doc = _$(html);

        /* ─── Chapter title ─── */
        var chapterTitle = $doc.find("h2.chapter-title#chapter").first().text().trim()
                        || $doc.find("h2.chapter-title").first().text().trim()
                        || $doc.find(".chapter-title").first().text().trim();

        /* ─── Book title (breadcrumb position 3) ─── */
        var bookTitle = "";
        var crumbs = [];
        $doc.find(".breadcrumb .breadcrumb-item").each(function () {
            crumbs.push(this.text().trim());
        });
        if (crumbs.length >= 3) bookTitle = crumbs[2];

        /* ─── Content ─── */
        var contentHtml = "";
        var $content = $doc.find(".chapter-content").first();
        if ($content && $content.length) {
            contentHtml = $content.html() || "";
        }

        /* Fallback selectors */
        if (!contentHtml || contentHtml.length < 50) {
            var $alt = $doc.find(".chapter-body").first();
            if ($alt && $alt.length) contentHtml = $alt.html() || "";
        }

        /* Cleanup rác cuối chương */
        if (contentHtml) {
            contentHtml = contentHtml
                .replace(/<p[^>]*class="chapter-end"[^>]*>[\s\S]*?<\/p>/gi, "")
                .replace(/<style[\s\S]*?<\/style>/gi, "")
                .replace(/<script[\s\S]*?<\/script>/gi, "");
        }

        if (!contentHtml || contentHtml.length < 50) {
            contentHtml = '<p style="text-align:center;padding:40px;color:#888">' +
                          '🔒 Không tìm thấy nội dung chương</p>';
        }

        return JSON.stringify({
            isEmbed: false,
            content: contentHtml,
            title: chapterTitle,
            bookTitle: bookTitle
        });
    } catch (e) {
        log("parseDetailResponse err: " + e);
        return JSON.stringify({
            isEmbed: false,
            content: '<p>Lỗi parse: ' + e + '</p>'
        });
    }
}

/* ═══════════════════════════════════════════════════════════════
   EMBED FALLBACK (không dùng nhưng cần cho API loader)
   ═══════════════════════════════════════════════════════════════ */
function parseEmbedResponse(html, url) {
    return JSON.stringify({ url: url, isEmbed: false });
}