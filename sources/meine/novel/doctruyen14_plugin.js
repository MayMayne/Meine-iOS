/* ═══════════════════════════════════════════════════════════════
   DOCTRUYEN14 PLUGIN — VAAPP NOVEL
   Site: https://doctruyen14.net
   Type: NOVEL (18+)
   Cơ chế: FETCH trang detail → bóc wp-pagenavi = list chương
     - Chương 1: {base}/{slug}/   (trang gốc, cũng là trang ch 1)
     - Chương N: {base}/{slug}/N/
     - Không pagenavi → 1 chương "Đọc ngay" URL = base
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://doctruyen14.net";
var IMG_DEFAULT = "https://lmvn.com/truyen/images/xinhxinh1.jpg";
/* ═══════════════════════════════════════════════════════════════
   COVER SVG GENERATOR — Tạo bìa sách từ tiêu đề
   ═══════════════════════════════════════════════════════════════ */

/* Hash title → hue 0-360 để mỗi truyện có màu riêng */
function _hashHue(str) {
    var h = 0;
    var s = String(str || '');
    for (var i = 0; i < s.length; i++) {
        h = ((h * 31) + s.charCodeAt(i)) | 0;
    }
    return Math.abs(h) % 360;
}

function _escapeXml(s) {
    return String(s || '')
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/'/g, '&apos;');
}

/* Chia title thành các dòng, tối đa maxLines dòng */
function _wrapTitle(text, maxChars, maxLines) {
    var words = String(text || '').trim().split(/\s+/);
    var lines = [];
    var cur = '';
    for (var i = 0; i < words.length; i++) {
        var w = words[i];
        var test = cur ? (cur + ' ' + w) : w;
        if (test.length > maxChars && cur) {
            lines.push(cur);
            cur = w;
            if (lines.length >= maxLines) {
                /* Còn chữ → thêm "..." vào dòng cuối */
                if (i < words.length - 1) {
                    var last = lines[lines.length - 1];
                    if (last.length > maxChars - 3) {
                        lines[lines.length - 1] = last.substring(0, maxChars - 3) + '...';
                    } else {
                        lines[lines.length - 1] = last + '...';
                    }
                }
                return lines;
            }
        } else {
            cur = test;
        }
    }
    if (cur) lines.push(cur);
    return lines;
}

/* Tạo SVG data URI làm poster */
function _makeCoverSvg(title) {
    var t = String(title || 'Truyện').trim();
    if (!t) t = 'Truyện';

    /* Màu dựa trên hash */
    var hue = _hashHue(t);
    var hue2 = (hue + 35) % 360;
    var hue3 = (hue + 180) % 360;

    var bg1    = 'hsl(' + hue  + ',50%,28%)';
    var bg2    = 'hsl(' + hue2 + ',45%,14%)';
    var accent = 'hsl(' + hue3 + ',85%,70%)';

    var W = 300, H = 450;
    var lines = _wrapTitle(t, 16, 6);

    /* Auto font size */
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
        var y = startY + i * lineH;
        textSvg += "<text x='" + (W/2) + "' y='" + y + "' text-anchor='middle' "
            + "font-family='Georgia,serif' font-size='" + fs + "' font-weight='700' "
            + "fill='#ffffff'>" + esc(lines[i]) + "</text>";
    }

    var svg = "<svg xmlns='http://www.w3.org/2000/svg' width='" + W + "' height='" + H + "' viewBox='0 0 " + W + " " + H + "'>"
        + "<defs>"
        + "<linearGradient id='bg' x1='0' y1='0' x2='1' y2='1'>"
        + "<stop offset='0' stop-color='" + bg1 + "'/>"
        + "<stop offset='1' stop-color='" + bg2 + "'/>"
        + "</linearGradient>"
        + "</defs>"
        + "<rect width='" + W + "' height='" + H + "' fill='url(#bg)'/>"
        /* Gáy sách bên trái */
        + "<rect x='0' y='0' width='16' height='" + H + "' fill='rgba(0,0,0,0.4)'/>"
        + "<rect x='16' y='0' width='2' height='" + H + "' fill='" + accent + "' opacity='0.55'/>"
        /* Đường kẻ trên/dưới */
        + "<line x1='16' y1='55' x2='" + W + "' y2='55' stroke='" + accent + "' stroke-width='1' opacity='0.45'/>"
        + "<line x1='16' y1='" + (H-55) + "' x2='" + W + "' y2='" + (H-55) + "' stroke='" + accent + "' stroke-width='1' opacity='0.45'/>"
        /* Label "TRUYỆN" */
        + "<text x='" + ((W+16)/2) + "' y='38' text-anchor='middle' "
        + "font-family='Georgia,serif' font-size='13' letter-spacing='5' "
        + "fill='" + accent + "' opacity='0.95'>TRUYỆN</text>"
        + textSvg
        /* Footer */
        + "<text x='" + ((W+16)/2) + "' y='" + (H-24) + "' text-anchor='middle' "
        + "font-family='Georgia,serif' font-size='10' letter-spacing='2' "
        + "fill='" + accent + "' opacity='0.5'>DOC TRUYEN 14</text>"
        + "</svg>";

    /* Encode base64 (ưu tiên), fallback URL-encode */
    try {
        if (window.BASE64 && window.BASE64.encode) {
            var b64 = window.BASE64.encode(svg);
            if (b64) return 'data:image/svg+xml;base64,' + b64;
        }
    } catch (e) {}

    var enc = svg
        .replace(/%/g, '%25')
        .replace(/#/g, '%23')
        .replace(/</g, '%3C')
        .replace(/>/g, '%3E')
        .replace(/&/g, '%26');
    return 'data:image/svg+xml;charset=utf-8,' + enc;
}
/* ═══════════════════════════════════════════════════════════════
   MANIFEST
   ═══════════════════════════════════════════════════════════════ */
function getManifest() {
    return JSON.stringify({
        "id": "doctruyen14",
        "name": "DocTruyen14",
        "version": "1.0.2",
        "author": "VAAPP",
        "description": "Đọc truyện sex, truyện ma, truyện teen, truyện tình cảm",
        "baseUrl": BASEURL,
        "imageReferer": BASEURL + "/",
        "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/doctruyen14.png",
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
        { "slug": "/truyen-sex-nguoi-lon/", "title": "Truyện Sex Người Lớn", "type": "Horizontal" },
        { "slug": "/truyen-ma/",            "title": "Truyện Ma",           "type": "Horizontal" },
        { "slug": "/truyen-teen/",          "title": "Truyện Teen",         "type": "Horizontal" },
        { "slug": "/truyen-tinh-cam/",      "title": "Truyện Tình Cảm",     "type": "Horizontal" },
        { "slug": "/truyen-cuoi/",          "title": "Truyện Cười",         "type": "Horizontal" },
        { "slug": "/truyen-gay/",           "title": "Truyện Gay",          "type": "Horizontal" },
        { "slug": "/truyen-les/",           "title": "Truyện Les",          "type": "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    var s = JSON.parse(getHomeSections());
    var out = [];
    for (var i = 0; i < s.length; i++) {
        out.push({ slug: s[i].slug, name: s[i].title });
    }
    return JSON.stringify(out);
}

function getFilterConfig() {
    return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _extractSlug(href) {
    var s = String(href || "");
    if (s.indexOf(BASEURL) === 0) s = s.substring(BASEURL.length);
    s = s.replace(/^\/+|\/+$/g, "");
    var q = s.indexOf("?");
    if (q >= 0) s = s.substring(0, q);
    var h = s.indexOf("#");
    if (h >= 0) s = s.substring(0, h);
    return s;
}

function _decodeHtmlEntities(s) {
    if (!s) return "";
    return String(s)
        .replace(/&amp;/g, "&")
        .replace(/&lt;/g, "<")
        .replace(/&gt;/g, ">")
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&nbsp;/g, " ")
        .replace(/&#8211;/g, "-")
        .replace(/&#8212;/g, "-")
        .replace(/&#8216;/g, "'")
        .replace(/&#8217;/g, "'")
        .replace(/&#8220;/g, '"')
        .replace(/&#8221;/g, '"')
        .replace(/&#(\d+);/g, function (m, d) { return String.fromCharCode(parseInt(d, 10)); });
}

/* Lấy slug phim từ apiUrl */
function _slugFromApiUrl(apiUrl) {
    var s = String(apiUrl || "").split("|")[0];
    if (s.indexOf(BASEURL) === 0) s = s.substring(BASEURL.length);
    s = s.replace(/^\/+|\/+$/g, "");
    /* Bỏ /N/ ở cuối nếu là chapter page */
    s = s.replace(/\/\d+$/, "");
    /* Bỏ query/hash */
    s = s.split("?")[0].split("#")[0];
    return s;
}

/* ═══════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}

    var base = slug || "/truyen-sex-nguoi-lon/";
    if (base.indexOf("http") !== 0) {
        base = BASEURL + (base.charAt(0) === "/" ? base : "/" + base);
    }
    if (base.charAt(base.length - 1) !== "/") base += "/";
    if (page > 1) return base + "page/" + page + "/";
    return base;
}

function getUrlSearch(keyword, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}
    var u = BASEURL + "/?s=" + encodeURIComponent(keyword || "");
    if (page > 1) u += "&paged=" + page;
    return u;
}

/* URL detail = base slug (cũng là chương 1) */
function getUrlDetail(slug, datasend) {
    if (!slug) return "";
    var s = String(slug).split("|")[0];
    if (s.indexOf("http") === 0) return s;
    s = s.replace(/^\/+|\/+$/g, "").replace(/\/\d+$/, "");
    return BASEURL + "/" + s + "/";
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST — bóc <article class="post"> trong trang category
   ═══════════════════════════════════════════════════════════════ */
function parseListResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);
        var items = [];
        var seen = {};

        $doc.find("article.post").each(function () {
            var $self = this;
            var $titleA = $self.find("a.entry-title").first();
            if (!$titleA || !$titleA.length) return;

            var href = $titleA.attr("href") || "";
            var title = $titleA.text().trim();
            if (!href || !title || seen[href]) return;
            seen[href] = true;

            var slug = _extractSlug(href);

            var desc = "";
            var $descEm = $self.find(".noi-dung-bv-danh-muc em").first();
            if ($descEm && $descEm.length) desc = $descEm.text().trim();
            if (desc.length > 250) desc = desc.substring(0, 250) + "...";

            var author = "";
            $self.find(".noi-dung-bv-danh-muc").each(function () {
                var text = this.text();
                if (/Tác\s*Giả/i.test(text)) {
                    var $a = this.find("a").first();
                    if ($a && $a.length) author = $a.text().trim();
                }
            });

            var cats = [];
            $self.find('a[rel="category tag"]').each(function () {
                var t = this.text().trim();
                if (t && cats.indexOf(t) < 0) cats.push(t);
            });

            items.push({
                id: slug,
                title: title,
                posterUrl: "",
                description: desc,
                casts: author,
                quality: cats.slice(0, 3).join(", ")
            });
        });

        /* Total pages từ .wp-pagenavi */
        var totalPages = 1;
        $doc.find(".wp-pagenavi a.page, .wp-pagenavi a.last").each(function () {
            var href = this.attr("href") || "";
            var m = href.match(/\/page\/(\d+)\/?/);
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


function _parseChapters(html, slug) {
    var baseSlug = String(slug || "").replace(/^\/+|\/+$/g, "").replace(/\/\d+$/, "");
    var baseUrl = BASEURL + "/" + baseSlug + "/";
    var escaped = baseSlug.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

    var totalCh = 1;
    var m;

    /* ─── 1) Bắt max từ href="/{slug}/{N}/" trong HTML ─── */
    if (baseSlug) {
        var reHref = new RegExp("href=[\"'](?:https?://[^\"']*?)?/" + escaped + "/(\\d+)/[\"']", "gi");
        while ((m = reHref.exec(html)) !== null) {
            var n = parseInt(m[1], 10);
            if (n > totalCh) totalCh = n;
        }
    }

    /* ─── 2) Fallback: bắt "Trang 1 of N" / "Trang 1 / N" ─── */
    if (totalCh <= 1) {
        var mp = html.match(/Trang\s+\d+\s+(?:of|của|trên|\/)\s+(\d+)/i);
        if (mp) {
            var n2 = parseInt(mp[1], 10);
            if (n2 > totalCh) totalCh = n2;
        }
    }

    /* ─── 3) Fallback: bất kỳ /{slug}/{N}/ trong toàn HTML (kể cả JSON-LD) ─── */
    if (totalCh <= 1 && baseSlug) {
        var reAny = new RegExp("/" + escaped + "/(\\d+)/", "g");
        while ((m = reAny.exec(html)) !== null) {
            var n3 = parseInt(m[1], 10);
            if (n3 > totalCh) totalCh = n3;
        }
    }

    log("_parseChapters → totalCh=" + totalCh);

    /* ─── Không có chương nào → "Đọc ngay" ─── */
    if (totalCh <= 1) {
        return [{
            id: baseUrl,
            url: baseUrl,
            name: "Đọc ngay",
            slug: "full"
        }];
    }

    /* ─── Có N chương → SINH ĐỦ 1..N theo pattern ─── */
    var chapters = [];
    for (var i = 1; i <= totalCh; i++) {
        var u = (i === 1) ? baseUrl : (baseUrl + i + "/");
        chapters.push({
            id: u,
            url: u,
            name: "Chương " + i,
            slug: "chuong-" + i
        });
    }
    return chapters;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL
   App fetch URL detail (base slug), trả về:
     - servers[0].episodes = toàn bộ chương bóc từ pagenavi
     - chapterMeta kiểu "server" 1 page duy nhất (giống truyen4u)
       → UI render tức thì từ firstPageChapters
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
    try {
        var slug = _slugFromApiUrl(apiUrl);
        log("parseMovieDetail slug=" + slug);

        var $doc = _$(html);

        /* ─── Title ─── */
        var title = "";
        var $h1 = $doc.find("h1.entry-title").first();
        if ($h1 && $h1.length) title = $h1.text().trim();

        if (!title) {
            var ogTitle = html.match(/<meta\s+property=["']og:title["'][^>]*content=["']([^"']+)["']/i);
            if (ogTitle) title = _decodeHtmlEntities(ogTitle[1]).trim();
        }
        if (!title) {
            var $t = $doc.find("title").first();
            if ($t && $t.length) title = $t.text().trim().replace(/\s*[-|]\s*[^|]*$/i, "").trim();
        }
        if (!title) title = "Truyện";

        /* ─── Description ─── */
        var desc = "";
        var ogDesc = html.match(/<meta\s+property=["']og:description["'][^>]*content=["']([^"']+)["']/i);
        if (ogDesc) desc = _decodeHtmlEntities(ogDesc[1]).trim();

        /* ─── Chapters từ wp-pagenavi ─── */
        var chapters = _parseChapters(html, slug);
        log("→ chapters=" + chapters.length + " (first=" + chapters[0].name + ")");

        /* ─── chapterMeta: mode server 1 page ─── */
        var detailUrl = BASEURL + "/" + slug + "/";
        var cm = {
            mode: "server",
            totalChapters: chapters.length,
            totalPages: 1,
            pageSize: Math.max(chapters.length, 1),
            pageUrlPattern: detailUrl,
            chapterUrlPattern: "",
            slug: slug,
            firstPageChapters: chapters,
            pageDirection: "asc"
        };

        return JSON.stringify({
            id: slug,
            title: title,
            posterUrl: "",
            backdropUrl: "",
            description: desc,
            category: "",
            casts: "",
            status: chapters.length + " chương",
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

/* App gọi khi cần fetch lại page danh sách chương (pageUrlPattern) */
function parseChapterPageResponse(html, url) {
    try {
        var slug = _slugFromApiUrl(url);
        var chapters = _parseChapters(html, slug);
        log("parseChapterPageResponse → " + chapters.length);
        return JSON.stringify(chapters);
    } catch (e) {
        log("parseChapterPageResponse err: " + e);
        return JSON.stringify([]);
    }
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — nội dung chương
   ═══════════════════════════════════════════════════════════════ */
/* Strip <div ... class="...matching...">...</div> safely across nested <div>s */
function _stripDivByClass(html, classRegex) {
    if (!html) return "";
    var out = "";
    var pos = 0;
    var openRe = /<div\b[^>]*class=["']([^"']*)["'][^>]*>/gi;
    var m;
    while ((m = openRe.exec(html)) !== null) {
        if (!classRegex.test(m[1])) continue;
        out += html.substring(pos, m.index);
        var depth = 1;
        var scanRe = /<\/?div\b[^>]*>/gi;
        scanRe.lastIndex = openRe.lastIndex;
        var sm;
        var endIdx = html.length;
        while ((sm = scanRe.exec(html)) !== null) {
            if (sm[0].charAt(1) === "/") {
                depth--;
                if (depth === 0) {
                    endIdx = scanRe.lastIndex;
                    break;
                }
            } else if (sm[0].charAt(sm[0].length - 2) !== "/") {
                depth++;
            }
        }
        pos = endIdx;
        openRe.lastIndex = endIdx;
    }
    return out + html.substring(pos);
}

function _cleanChapterHtml(rawHtml) {
    if (!rawHtml) return "";
    var h = String(rawHtml)
        .replace(/<script[\s\S]*?<\/script>/gi, "")
        .replace(/<style[\s\S]*?<\/style>/gi, "")
        .replace(/<template[\s\S]*?<\/template>/gi, "")
        .replace(/<iframe[\s\S]*?<\/iframe>/gi, "")
        .replace(/<form[\s\S]*?<\/form>/gi, "")
        .replace(/<nav[\s\S]*?<\/nav>/gi, "")
        .replace(/<h1\b[^>]*class=["'][^"']*entry-title[^"']*["'][^>]*>[\s\S]*?<\/h1>/gi, "");
    h = _stripDivByClass(h, /\b(?:mo-ta-truyen|wp-pagenavi|share|related|comment|navigation|paging|breadcrumb|page-links)\b/i);
    h = h
        .replace(/\son[a-z]+\s*=\s*"[^"]*"/gi, "")
        .replace(/\son[a-z]+\s*=\s*'[^']*'/gi, "")
        .trim();
    return h;
}

function _plainTextLen(html) {
    return String(html || "")
        .replace(/<[^>]+>/g, " ")
        .replace(/&nbsp;/gi, " ")
        .replace(/\s+/g, " ")
        .trim().length;
}

function parseDetailResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);
        var contentHtml = "";

        /* Ưu tiên container nội dung trực tiếp (KHÔNG gộp #content article vì bọc h1 + .mo-ta-truyen) */
        var primarySelectors = [
            ".entry-content",
            ".post-content",
            ".single-content",
            "article.post .entry-content",
            "article .entry-content",
            ".noi-dung-bv"
        ];

        for (var i = 0; i < primarySelectors.length; i++) {
            var $el = $doc.find(primarySelectors[i]).first();
            if ($el && $el.length) {
                var cleaned = _cleanChapterHtml($el.html() || "");
                if (_plainTextLen(cleaned) >= 40 || /<img\b/i.test(cleaned)) {
                    contentHtml = cleaned;
                    break;
                }
            }
        }

        /* Regex fallback cho <div class="entry-content"> nếu DOM parser thiếu */
        if (!contentHtml || (_plainTextLen(contentHtml) < 40 && !/<img\b/i.test(contentHtml))) {
            var ecStart = html.match(/<div\b[^>]*class=["'][^"']*\bentry-content\b[^"']*["'][^>]*>/i);
            if (ecStart) {
                var startIdx = ecStart.index + ecStart[0].length;
                var depth = 1;
                var scanRe = /<\/?div\b[^>]*>/gi;
                scanRe.lastIndex = startIdx;
                var sm;
                var endIdx = html.length;
                while ((sm = scanRe.exec(html)) !== null) {
                    if (sm[0].charAt(1) === "/") {
                        depth--;
                        if (depth === 0) {
                            endIdx = sm.index;
                            break;
                        }
                    } else if (sm[0].charAt(sm[0].length - 2) !== "/") {
                        depth++;
                    }
                }
                var ecClean = _cleanChapterHtml(html.substring(startIdx, endIdx));
                if (_plainTextLen(ecClean) >= 40 || /<img\b/i.test(ecClean)) {
                    contentHtml = ecClean;
                }
            }
        }

        /* Fallback cuối cùng: #content article / <article> (đã strip .mo-ta-truyen + h1.entry-title) */
        if (!contentHtml || (_plainTextLen(contentHtml) < 40 && !/<img\b/i.test(contentHtml))) {
            var $art = $doc.find("#content article").first();
            var rawArt = ($art && $art.length) ? ($art.html() || "") : "";
            if (!rawArt) {
                var m = html.match(/<article[^>]*>([\s\S]*?)<\/article>/i);
                if (m) rawArt = m[1];
            }
            contentHtml = _cleanChapterHtml(rawArt);
        }

        if (!contentHtml || (_plainTextLen(contentHtml) < 40 && !/<img\b/i.test(contentHtml))) {
            contentHtml = '<p style="text-align:center;padding:40px;color:#888">' +
                          '🔒 Không tìm thấy nội dung chương</p>';
        }

        log("→ content length=" + contentHtml.length);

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