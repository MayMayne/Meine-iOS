/* ═══════════════════════════════════════════════════════════════
   TRUYENC PLUGIN — VAAPP NOVEL
   Site: https://truyenc.com
   Type: NOVEL (18+, truyện ma, truyện cười)
   Cơ chế:
     - List: bóc .d-flex trong .content (có link /truyen/)
     - Detail: fetch /truyen/{slug} → bóc .story-chap-item
     - Không pattern được URL → phải fetch detail mới có chapter list
     - Content: .story-content (đã clean ads/scripts)
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://truyenc.com";

/* ═══════════════════════════════════════════════════════════════
   COVER SVG GENERATOR
   ═══════════════════════════════════════════════════════════════ */
function _hashHue(str) {
    var h = 0, s = String(str || '');
    for (var i = 0; i < s.length; i++) h = ((h * 31) + s.charCodeAt(i)) | 0;
    return Math.abs(h) % 360;
}

function _escapeXml(s) {
    return String(s || '')
        .replace(/&/g, '&amp;').replace(/</g, '&lt;')
        .replace(/>/g, '&gt;').replace(/'/g, '&apos;');
}

function _wrapTitle(text, maxChars, maxLines) {
    var words = String(text || '').trim().split(/\s+/);
    var lines = [], cur = '';
    for (var i = 0; i < words.length; i++) {
        var w = words[i];
        var test = cur ? (cur + ' ' + w) : w;
        if (test.length > maxChars && cur) {
            lines.push(cur); cur = w;
            if (lines.length >= maxLines) {
                if (i < words.length - 1) {
                    var last = lines[lines.length - 1];
                    lines[lines.length - 1] = (last.length > maxChars - 3)
                        ? last.substring(0, maxChars - 3) + '...'
                        : last + '...';
                }
                return lines;
            }
        } else cur = test;
    }
    if (cur) lines.push(cur);
    return lines;
}

function _makeCoverSvg(title) {
    var t = String(title || 'Truyện').trim() || 'Truyện';
    var hue = _hashHue(t);
    var hue2 = (hue + 35) % 360;
    var hue3 = (hue + 180) % 360;

    var bg1    = 'hsl(' + hue  + ',50%,28%)';
    var bg2    = 'hsl(' + hue2 + ',45%,14%)';
    var accent = 'hsl(' + hue3 + ',85%,70%)';

    var W = 300, H = 450;
    var lines = _wrapTitle(t, 16, 6);

    var fs = 26;
    if (lines.length >= 5) fs = 20;
    else if (lines.length === 4) fs = 22;
    else if (lines.length <= 2) fs = 30;

    var lineH = fs + 8;
    var totalH = lines.length * lineH;
    var startY = (H - totalH) / 2 + fs;

    var esc = _escapeXml;
    var textSvg = '';
    for (var i = 0; i < lines.length; i++) {
        textSvg += "<text x='" + (W/2) + "' y='" + (startY + i * lineH) + "' text-anchor='middle' "
            + "font-family='Georgia,serif' font-size='" + fs + "' font-weight='700' "
            + "fill='#ffffff'>" + esc(lines[i]) + "</text>";
    }

    var svg = "<svg xmlns='http://www.w3.org/2000/svg' width='" + W + "' height='" + H + "' viewBox='0 0 " + W + " " + H + "'>"
        + "<defs><linearGradient id='bg' x1='0' y1='0' x2='1' y2='1'>"
        + "<stop offset='0' stop-color='" + bg1 + "'/>"
        + "<stop offset='1' stop-color='" + bg2 + "'/>"
        + "</linearGradient></defs>"
        + "<rect width='" + W + "' height='" + H + "' fill='url(#bg)'/>"
        + "<rect x='0' y='0' width='16' height='" + H + "' fill='rgba(0,0,0,0.4)'/>"
        + "<rect x='16' y='0' width='2' height='" + H + "' fill='" + accent + "' opacity='0.55'/>"
        + "<line x1='16' y1='55' x2='" + W + "' y2='55' stroke='" + accent + "' stroke-width='1' opacity='0.45'/>"
        + "<line x1='16' y1='" + (H-55) + "' x2='" + W + "' y2='" + (H-55) + "' stroke='" + accent + "' stroke-width='1' opacity='0.45'/>"
        + "<text x='" + ((W+16)/2) + "' y='38' text-anchor='middle' "
        + "font-family='Georgia,serif' font-size='13' letter-spacing='5' "
        + "fill='" + accent + "' opacity='0.95'>TRUYỆN</text>"
        + textSvg
        + "<text x='" + ((W+16)/2) + "' y='" + (H-24) + "' text-anchor='middle' "
        + "font-family='Georgia,serif' font-size='10' letter-spacing='2' "
        + "fill='" + accent + "' opacity='0.5'>TRUYENC.COM</text>"
        + "</svg>";

    try {
        if (window.BASE64 && window.BASE64.encode) {
            var b64 = window.BASE64.encode(svg);
            if (b64) return 'data:image/svg+xml;base64,' + b64;
        }
    } catch (e) {}

    return 'data:image/svg+xml;charset=utf-8,' + svg
        .replace(/%/g, '%25').replace(/#/g, '%23')
        .replace(/</g, '%3C').replace(/>/g, '%3E').replace(/&/g, '%26');
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _decodeHtmlEntities(s) {
    if (!s) return "";
    return String(s)
        .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
        .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, " ")
        .replace(/&ldquo;/g, '"').replace(/&rdquo;/g, '"')
        .replace(/&hellip;/g, "...")
        .replace(/&#(\d+);/g, function (m, d) { return String.fromCharCode(parseInt(d, 10)); });
}

function _extractStorySlug(href) {
    var s = String(href || "");
    var h = s.indexOf("#"); if (h >= 0) s = s.substring(0, h);
    s = s.split("?")[0];
    if (s.indexOf(BASEURL) === 0) s = s.substring(BASEURL.length);
    s = s.replace(/^\/+|\/+$/g, "");
    if (s.indexOf("truyen/") === 0) s = s.substring(7);
    return s;
}

function _slugFromApiUrl(apiUrl) {
    var s = String(apiUrl || "").split("|")[0];
    var h = s.indexOf("#"); if (h >= 0) s = s.substring(0, h);
    s = s.split("?")[0];
    if (s.indexOf(BASEURL) === 0) s = s.substring(BASEURL.length);
    s = s.replace(/^\/+|\/+$/g, "");
    if (s.indexOf("truyen/") === 0) s = s.substring(7);
    return s;
}

/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
    return JSON.stringify({
    iconUrl: "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/truyenc.png",
        "id": "truyenc",
        "name": "TruyenC",
        "version": "1.0.1",
        "author": "VAAPP",
        "description": "Đọc truyện online miễn phí — TruyenC.Com",
        "baseUrl": BASEURL,
        "imageReferer": BASEURL + "/",
        "referrer": BASEURL + "/",
        "isEnabled": true,
        "isAdult": true,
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
        { "slug": "/tim-truyen-18",    "title": "Truyện 18+",       "type": "Horizontal" },
        { "slug": "/truyen-sex",       "title": "Truyện Sex",       "type": "Horizontal" },
        { "slug": "/truyen-sac-hiep",  "title": "Truyện Sắc Hiệp",  "type": "Horizontal" },
        { "slug": "/truyen-co-that",   "title": "Truyện Có Thật",   "type": "Horizontal" },
        { "slug": "/truyen-h",         "title": "Truyện H",         "type": "Horizontal" },
        { "slug": "/truyen-kiem-hiep", "title": "Truyện Kiếm Hiệp", "type": "Horizontal" },
        { "slug": "/truyen-dam-hiep",  "title": "Truyện Dâm Hiệp",  "type": "Horizontal" },
        { "slug": "/truyen-voz",       "title": "Truyện Voz",       "type": "Horizontal" },
        { "slug": "/tim-truyen-ma",    "title": "Truyện Ma",        "type": "Horizontal" },
        { "slug": "/tim-truyen-cuoi",  "title": "Truyện Cười",      "type": "Horizontal" },
        { "slug": "/tim-truyen-audio", "title": "Truyện Audio",     "type": "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { "slug": "/tim-truyen-18",    "name": "Truyện 18+" },
        { "slug": "/truyen-sex",       "name": "Truyện Sex" },
        { "slug": "/truyen-sac-hiep",  "name": "Truyện Sắc Hiệp" },
        { "slug": "/truyen-co-that",   "name": "Truyện Có Thật" },
        { "slug": "/truyen-h",         "name": "Truyện H" },
        { "slug": "/truyen-kiem-hiep", "name": "Truyện Kiếm Hiệp" },
        { "slug": "/truyen-dam-hiep",  "name": "Truyện Dâm Hiệp" },
        { "slug": "/truyen-voz",       "name": "Truyện Voz" },
        { "slug": "/tim-truyen-ma",    "name": "Truyện Ma" },
        { "slug": "/tim-truyen-cuoi",  "name": "Truyện Cười" },
        { "slug": "/tim-truyen-audio", "name": "Truyện Audio" }
    ]);
}

function getFilterConfig() {
    return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}
    var base = slug || "/tim-truyen-18";
    if (base.indexOf("http") !== 0) {
        base = BASEURL + (base.charAt(0) === "/" ? base : "/" + base);
    }
    if (page > 1) return base + (base.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
    return base;
}

function getUrlSearch(keyword, filtersJson) {
    return ""; // Site không có search
}

function getUrlDetail(slug, datasend) {
    if (!slug) return "";
    var s = String(slug).split("|")[0];
    if (s.indexOf("http") === 0) return s;
    s = s.replace(/^\/+|\/+$/g, "");
    if (s.indexOf("truyen/") === 0) s = s.substring(7);
    return BASEURL + "/truyen/" + s;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
    try {
        if (html && html.length < 3000) {
            log("⚠️ HTML ngắn (" + html.length + " bytes): " + String(html).replace(/\s+/g, ' ').slice(0, 300));
        }

        var $doc = _$(html);
        var items = [];
        var seen = {};

        $doc.find(".d-flex").each(function () {
            var $self = this;

            // Tìm href trỏ tới /truyen/
            var href = "";
            var $allA = $self.find("a");
            $allA.each(function () {
                if (href) return;
                var h = this.attr("href") || "";
                if (h.indexOf("/truyen/") > -1) href = h;
            });
            if (!href || seen[href]) return;
            seen[href] = true;

            var slug = _extractStorySlug(href);
            if (!slug) return;

            // Title
            var $h2 = $self.find("h2").first();
            var title = $h2.length ? $h2.text().trim() : "";
            if (!title) return;

            // Poster
            var $img = $self.find("img.story-image").first();
            if (!$img.length) $img = $self.find("img").first();
            var poster = $img.length ? ($img.attr("src") || "") : "";

            // Description
            var $p = $self.find("p").first();
            var desc = $p.length ? $p.text().trim() : "";
            if (desc.length > 250) desc = desc.substring(0, 250) + "...";

            // Category badge
            var $badge = $self.find(".badge").first();
            var cat = $badge.length ? $badge.text().trim() : "";

            items.push({
                id: slug,
                title: title,
                posterUrl: poster || _makeCoverSvg(title),
                description: desc,
                quality: cat || "",
                episode_current: ""
            });
        });

        // Đếm tổng số trang từ pagination
        var totalPages = 1;
        $doc.find(".pagination a").each(function () {
            var h = this.attr("href") || "";
            var m = h.match(/page=(\d+)/);
            if (m) {
                var n = parseInt(m[1], 10);
                if (n > totalPages) totalPages = n;
            }
        });

        log("parseListResponse → " + items.length + " items | totalPages=" + totalPages);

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
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(html, apiUrl) {
    return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
    try {
        var slug = _slugFromApiUrl(apiUrl);
        log("parseMovieDetail slug=" + slug);

        var $doc = _$(html);

        // Title
        var title = "";
        var $h1 = $doc.find(".page-title h1").first();
        if ($h1 && $h1.length) title = $h1.text().trim();
        if (!title) {
            var m = html.match(/<title>([^<]+)<\/title>/i);
            if (m) title = _decodeHtmlEntities(m[1]).trim().replace(/\s*-\s*TruyenC\s*$/i, "").trim();
        }
        if (!title) title = "Truyện";

        // Poster
        var poster = "";
        var $img = $doc.find("img.story-image").first();
        if ($img && $img.length) poster = $img.attr("src") || "";

        // Author
        var author = "";
        var $author = $doc.find("h3.h6 b").first();
        if ($author && $author.length) author = $author.text().trim();

        // Status
        var status = "";
        var $status = $doc.find("p.h6").first();
        if ($status && $status.length) {
            var st = $status.text().trim();
            status = st.replace(/^Tình trạng:\s*/i, "").trim();
        }

        // Description: paragraph dài nhất trong intro card
        var desc = "";
        var $introCard = $doc.find(".card-full-left").first();
        if ($introCard.length) {
            $introCard.find("p").each(function () {
                var t = this.text().trim();
                if (t.length > desc.length && t.length > 50 &&
                    !t.match(/^(Tác giả|Tình trạng|Mới nhất|Truyện \d)/i)) {
                    desc = t;
                }
            });
        }
        if (desc.length > 800) desc = desc.substring(0, 800) + "...";

        // Chapters từ .story-chap-item
        var chapters = [];
        var seenUrls = {};
        $doc.find(".story-chap-item").each(function () {
            var href = this.attr("href") || "";
            if (!href || seenUrls[href]) return;
            seenUrls[href] = true;

            var name = this.find(".story-chap-name").text().trim();
            if (!name) name = this.text().trim();
            if (!name) name = "Chương " + (chapters.length + 1);

            var parts = href.replace(/\/$/, "").split("/");
            var chapterSlug = parts[parts.length - 1] || ("chap-" + (chapters.length + 1));

            chapters.push({
                id: href,
                url: href,
                name: name,
                slug: chapterSlug
            });
        });

        log("parseMovieDetail → " + chapters.length + " chapters");

        var cm = {
            mode: "server",
            totalChapters: chapters.length,
            totalPages: 1,
            pageSize: Math.max(chapters.length, 1),
            pageUrlPattern: BASEURL + "/truyen/" + slug,
            chapterUrlPattern: "",
            slug: slug,
            firstPageChapters: chapters,
            pageDirection: "asc"
        };

        return JSON.stringify({
            id: slug,
            title: title,
            posterUrl: poster || _makeCoverSvg(title),
            backdropUrl: poster || _makeCoverSvg(title),
            description: desc,
            category: "",
            casts: author,
            status: status,
            chapterMeta: cm,
            servers: [
                {
                    name: "Danh sách chương",
                    episodes: chapters,
                    chapterPagination: cm
                }
            ]
        });
    } catch (e) {
        log("parseMovieDetail err: " + e);
        return JSON.stringify({});
    }
}

function parseChapterPageResponse(html, url) {
    return JSON.stringify([]);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — Nội dung chương
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);
        var contentHtml = "";

        var $sc = $doc.find(".story-content").first();
        if ($sc && $sc.length) contentHtml = $sc.html() || "";

        if (!contentHtml || contentHtml.length < 100) {
            var $alt = $doc.find(".content.story-content").first();
            if ($alt && $alt.length) contentHtml = $alt.html() || "";
        }

        if (contentHtml) {
            // Cleanup: bỏ style/script/iframe/ad divs
            contentHtml = contentHtml
                .replace(/<style[\s\S]*?<\/style>/gi, "")
                .replace(/<script[\s\S]*?<\/script>/gi, "")
                .replace(/<iframe[\s\S]*?<\/iframe>/gi, "")
                .replace(/<noscript[\s\S]*?<\/noscript>/gi, "")
                .replace(/<!--[\s\S]*?-->/g, "")
                .replace(/<div[^>]*id=["']M837055[^"']*["'][^>]*>[\s\S]*?<\/div>/gi, "")
                .replace(/\son[a-z]+\s*=\s*"[^"]*"/gi, "")
                .replace(/\son[a-z]+\s*=\s*'[^']*'/gi, "");

            // Dọn các thẻ rỗng (lặp 3 lần để xử lý nested)
            for (var i = 0; i < 3; i++) {
                contentHtml = contentHtml
                    .replace(/<div[^>]*>\s*<\/div>/gi, "")
                    .replace(/<p[^>]*>\s*<\/p>/gi, "")
                    .replace(/<span[^>]*>\s*<\/span>/gi, "");
            }
        }

        if (!contentHtml || contentHtml.length < 50) {
            contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Không tìm thấy nội dung chương</p>';
        }

        log("parseDetailResponse → " + contentHtml.length + " chars");

        return JSON.stringify({
            isEmbed: false,
            content: contentHtml
        });
    } catch (e) {
        log("parseDetailResponse err: " + e);
        return JSON.stringify({
            isEmbed: false,
            content: '<p>Lỗi parse: ' + e + '</p>'
        });
    }
}

function parseEmbedResponse(html, url) {
    return JSON.stringify({ url: url, isEmbed: false });
}