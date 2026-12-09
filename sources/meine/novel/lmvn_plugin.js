/* ═══════════════════════════════════════════════════════════════
   LMVN TRUYỆN PLUGIN — VAAPP NOVEL
   Site: https://lmvn.com/truyen
   Type: NOVEL
   Cơ chế: fetch trang detail → bóc list chapter trong fieldset
   URL chapter: ?func=viewpost&id={slug}&ssid={ssid}
   ═══════════════════════════════════════════════════════════════ */

var BASEURL = "https://lmvn.com/truyen";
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
        "id": "lmvn",
        "name": "LMVN Truyện",
        "version": "1.0.1",
        "author": "VAAPP",
        "description": "Kho truyện online tổng hợp — Liên Mạng Việt Nam (LMVN)",
        "baseUrl": BASEURL,
        "imageReferer": BASEURL + "/",
        "iconUrl": "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/lmvn.png",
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
        { "slug": "cat=1",  "title": "Truyện Ngắn",              "type": "Horizontal" },
        { "slug": "cat=2",  "title": "Truyện Dài",                "type": "Horizontal" },
        { "slug": "cat=3",  "title": "Bài Viết",                  "type": "Horizontal" },
        { "slug": "cat=4",  "title": "Lịch Sử",                   "type": "Horizontal" },
        { "slug": "cat=5",  "title": "Cổ Tích",                   "type": "Horizontal" },
        { "slug": "cat=6",  "title": "Kiếm Hiệp",                 "type": "Horizontal" },
        { "slug": "cat=7",  "title": "Trung Hoa",                 "type": "Horizontal" },
        { "slug": "cat=8",  "title": "Tiếu Lâm",                  "type": "Horizontal" },
        { "slug": "cat=9",  "title": "Khoa Học",                  "type": "Horizontal" },
        { "slug": "cat=10", "title": "Tuổi Học Trò",              "type": "Horizontal" },
        { "slug": "cat=11", "title": "Kinh Dị, Ma Quái",          "type": "Horizontal" },
        { "slug": "cat=12", "title": "Trinh Thám, Hình Sự",       "type": "Horizontal" },
        { "slug": "cat=13", "title": "Cổ Văn Việt Nam",           "type": "Horizontal" },
        { "slug": "cat=14", "title": "Tập Truyện Ngắn",           "type": "Horizontal" },
        { "slug": "cat=15", "title": "Suy Ngẫm, Làm Người",       "type": "Horizontal" },
        { "slug": "cat=16", "title": "Nhân Vật Lịch Sử",          "type": "Horizontal" },
        { "slug": "cat=17", "title": "Triết Học, Kinh Tế",        "type": "Horizontal" },
        { "slug": "cat=18", "title": "Y Học, Sức Khỏe",           "type": "Horizontal" },
        { "slug": "cat=19", "title": "Tình Cảm, Xã Hội",          "type": "Horizontal" },
        { "slug": "cat=20", "title": "Phiêu Lưu, Mạo Hiểm",       "type": "Horizontal" },
        { "slug": "cat=21", "title": "Hồi Ký, Tuỳ Bút",           "type": "Horizontal" },
        { "slug": "cat=22", "title": "VH Cổ Điển Nước Ngoài",     "type": "Horizontal" },
        { "slug": "cat=23", "title": "Tiểu Thuyết",               "type": "Horizontal" },
        { "slug": "cat=24", "title": "Tôn Giáo, Chính Trị",       "type": "Horizontal" },
        { "slug": "cat=25", "title": "Truyện Tranh",              "type": "Horizontal" },
        { "slug": "cat=26", "title": "Cuộc Chiến VN",             "type": "Horizontal" },
        { "slug": "cat=27", "title": "Kịch, Kịch Bản",            "type": "Horizontal" },
        { "slug": "cat=28", "title": "Khoa Học Huyền Bí",         "type": "Horizontal" },
        { "slug": "cat=29", "title": "Truyện Người Lớn",          "type": "Horizontal" },
        { "slug": "cat=30", "title": "Truyện Đọc Audio",          "type": "Horizontal" },
        { "slug": "cat=31", "title": "Tuyển Tập Thơ",             "type": "Horizontal" },
        { "slug": "cat=32", "title": "Truyện Chưa Qua Kiểm Duyệt","type": "Horizontal" },
        { "slug": "cat=33", "title": "Mẹo Vặt",                   "type": "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    var sections = JSON.parse(getHomeSections());
    return JSON.stringify(sections.map(function (s) {
        return { "slug": s.slug, "name": s.title };
    }));
}

function getFilterConfig() {
    var cats = JSON.parse(getPrimaryCategories());
    return JSON.stringify({ category: cats });
}

/* ═══════════════════════════════════════════════════════════════
   URL BUILDERS
   ═══════════════════════════════════════════════════════════════ */
function getUrlList(slug, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || "{}").page) || 1; } catch (e) {}

    var cat = "";
    if (slug && typeof slug === "string") {
        var m = String(slug).match(/cat=(\d+)/);
        if (m) cat = m[1];
        else if (/^\d+$/.test(slug.trim())) cat = slug.trim();
    }

    return BASEURL + "/index.php?func=main&cat=" + cat
         + "&a=&b=&sortby=&sorttypes=desc&tacgiaID=&page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
    return BASEURL + "/index.php?func=search&keyword=" + encodeURIComponent(keyword || "");
}

function getUrlDetail(slug, datasend) {
    if (!slug) return "";
    var clean = String(slug).split("|")[0];
    if (clean.indexOf("http") === 0) return clean;

    /* slug có thể là "id=XXX" hoặc chỉ "XXX" */
    var m = clean.match(/[?&]?id=([^&#]+)/);
    var id = m ? m[1] : clean;
    return BASEURL + "/index.php?func=viewpost&id=" + id;
}

/* ═══════════════════════════════════════════════════════════════
   HELPERS
   ═══════════════════════════════════════════════════════════════ */
function _extractIdFromApiUrl(apiUrl) {
    if (!apiUrl) return "";
    var clean = String(apiUrl).split("|")[0];
    var m = clean.match(/[?&]id=([^&#]+)/);
    return m ? m[1] : "";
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
        .replace(/&#(\d+);/g, function (m, d) { return String.fromCharCode(parseInt(d, 10)); });
}

function _stripTags(s) {
    return String(s || "").replace(/<[^>]+>/g, "").replace(/\s+/g, " ").trim();
}

/* ═══════════════════════════════════════════════════════════════
   PARSE LIST (trang chủ / search / danh mục)
   Cấu trúc: mỗi <tr> có 3 <td class='ucell'>
     1. Link truyện + số tập
     2. Tác giả
     3. Thể loại
   ═══════════════════════════════════════════════════════════════ */
function _parseStoryList(html) {
    var items = [];
    var seen = {};

    var rowRe = /<tr[\s>][\s\S]*?<\/tr>/gi;
    var rows = html.match(rowRe) || [];

    for (var i = 0; i < rows.length; i++) {
        var row = rows[i];

        var idM = row.match(/viewpost&(?:amp;)?id=([A-Za-z0-9]+)/);
        if (!idM) continue;
        var id = idM[1];
        if (seen[id]) continue;

        var titleM = row.match(/viewpost&(?:amp;)?id=[A-Za-z0-9]+['"][^>]*>\s*<b>([\s\S]*?)<\/b>/i);
        var title = titleM ? _decodeHtmlEntities(_stripTags(titleM[1])) : "";
        if (!title) continue;

        seen[id] = true;

        var totalM = row.match(/\(\s*<b>\s*(\d+)\s*<\/b>\s*tập\s*\)/i);
        var total = totalM ? parseInt(totalM[1], 10) : 0;

        var authorM = row.match(/<td[^>]*class=['"]ucell['"][^>]*>\s*<a href=['"][^'"]*keyword=[^'"]*['"][^>]*>([^<]+)<\/a>/i);
        var author = authorM ? _decodeHtmlEntities(authorM[1]).trim() : "";

        var catM = row.match(/<a href=['"][^'"]*cat=(\d+)[^'"]*['"][^>]*>([^<]+)<\/a>/i);
        var catName = catM ? _decodeHtmlEntities(catM[2]).trim() : "";

        items.push({
            id: id,
            title: "",
            posterUrl: _makeCoverSvg(title),
            casts: author,
            quality: catName,
            datasend: JSON.stringify({ total: total })
        });
    }

    return items;
}

function _parseTotalPages(html) {
    var re = /[?&](?:amp;)?page=(\d+)/gi;
    var m, max = 1;
    while ((m = re.exec(html)) !== null) {
        var n = parseInt(m[1], 10);
        if (!isNaN(n) && n > max) max = n;
    }
    return max;
}

function parseListResponse(html, apiUrl, datasend) {
    try {
        var items = _parseStoryList(html);
        var totalPages = _parseTotalPages(html);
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
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(html, apiUrl) {
    return parseListResponse(html, apiUrl);
}

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTERS từ HTML detail
   - Bóc tất cả link viewpost&id={slug}&ssid={ssid}
   - Link có <b> = title truyện (bỏ)
   - Dedupe theo ssid
   - Chapter không có số → đánh số liên tục (để auto-sort App xếp cuối)
   ═══════════════════════════════════════════════════════════════ */
function _parseChapters(html, slug) {
    var chapters = [];
    var seen = {};
    var title = "";

    var re = /<a\s+href=['"]([^'"]*viewpost[^'"]*)['"][^>]*>([\s\S]*?)<\/a>/gi;
    var m;

    while ((m = re.exec(html)) !== null) {
        var href = _decodeHtmlEntities(m[1]);
        var raw = m[2];

        var idM = href.match(/[?&]id=([A-Za-z0-9]+)/);
        var ssidM = href.match(/[?&]ssid=(\d+)/);
        if (!idM || !ssidM) continue;

        var id = idM[1];
        var ssid = ssidM[1];

        if (slug && id !== slug) continue;
        if (seen[ssid]) continue;
        seen[ssid] = true;

        var name = _decodeHtmlEntities(_stripTags(raw));

        /* Link có <b> = title truyện (không phải chapter) */
        if (/<b[\s>]/i.test(raw)) {
            if (!title) title = name;
            continue;
        }

        /* Bỏ chapter trùng tên truyện (bản lặp của link title) */
        if (name === title) continue;

        chapters.push({
            _ssid: parseInt(ssid, 10),
            id: BASEURL + "/index.php?func=viewpost&id=" + id + "&ssid=" + ssid,
            url: BASEURL + "/index.php?func=viewpost&id=" + id + "&ssid=" + ssid,
            name: name || ("Chương " + ssid),
            slug: "ssid-" + ssid
        });
    }

    /* Sort theo ssid (dù App auto-sort lại, vẫn sort cho chắc) */
    chapters.sort(function (a, b) { return a._ssid - b._ssid; });

    /* Đánh số cho chapter không có số (VD "Chương kết") để auto-sort App xếp đúng cuối */
    for (var i = 0; i < chapters.length; i++) {
        var ch = chapters[i];
        if (!/\d/.test(ch.name)) {
            ch.name = "Chương " + (i + 1) + " - " + ch.name;
        }
        delete ch._ssid;
    }

    return { title: title, chapters: chapters };
}

/* ═══════════════════════════════════════════════════════════════
   PARSE MOVIE DETAIL
   ═══════════════════════════════════════════════════════════════ */
function parseMovieDetail(html, apiUrl, datasend) {
    try {
        log("parseMovieDetail url=" + String(apiUrl || "").slice(0, 120));

        var slug = _extractIdFromApiUrl(apiUrl);
        log("→ slug=" + slug);

        var parsed = _parseChapters(html, slug);
        var title = parsed.title;
        var chapters = parsed.chapters;

        log("→ title=" + title + " | chapters=" + chapters.length);

        /* Fallback title từ <title> nếu không bóc được từ <b> */
        if (!title || title.length < 2) {
            var $doc = _$(html);
            var titleTag = $doc.find("title").first();
            if (titleTag && titleTag.length) {
                title = titleTag.text().trim().replace(/\s*[-|]\s*Truyen\.com.*$/i, "").trim();
            }
        }
        if (!title) title = "Truyện";

        /* Description từ meta */
        var description = "";
        var descM = html.match(/<meta\s+name=['"]description['"]\s+content=['"]([^'"]+)['"]/i);
        if (descM) description = _decodeHtmlEntities(descM[1]).trim();
        if (description && description.length > 500) description = description.substring(0, 500) + "...";

        /* Nếu không có chapter nào → tạo 1 chapter "Đọc ngay" trỏ về detail */
        if (chapters.length === 0) {
            chapters.push({
                id: BASEURL + "/index.php?func=viewpost&id=" + slug,
                url: BASEURL + "/index.php?func=viewpost&id=" + slug,
                name: "Đọc ngay",
                slug: "full"
            });
        }

        /* chapterMeta kiểu server 1 trang */
        var detailUrl = BASEURL + "/index.php?func=viewpost&id=" + slug;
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
            posterUrl: _makeCoverSvg(title),
            backdropUrl: _makeCoverSvg(title),
            description: description,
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

/* ═══════════════════════════════════════════════════════════════
   PARSE CHAPTER PAGE (mode server, totalPages=1)
   ═══════════════════════════════════════════════════════════════ */
function parseChapterPageResponse(html, url) {
    try {
        log("parseChapterPageResponse url=" + String(url || "").slice(0, 120));
        var slug = _extractIdFromApiUrl(url);
        var parsed = _parseChapters(html, slug);
        log("→ " + parsed.chapters.length + " chapters");
        return JSON.stringify(parsed.chapters);
    } catch (e) {
        log("parseChapterPageResponse err: " + e);
        return JSON.stringify([]);
    }
}

/* ═══════════════════════════════════════════════════════════════
   HELPER: Bóc innerHTML của div theo id (balanced counting)
   ═══════════════════════════════════════════════════════════════ */
function _extractDivById(html, id) {
    var startRe = new RegExp("<div[^>]*id=['\"]" + id + "['\"][^>]*>", "i");
    var m = startRe.exec(html);
    if (!m) return "";
    var startPos = m.index + m[0].length;

    var depth = 1;
    var divRe = /<div\b[^>]*>|<\/div>/gi;
    divRe.lastIndex = startPos;

    var d;
    while ((d = divRe.exec(html)) !== null) {
        if (d[0].charAt(1) === "/") {
            depth--;
            if (depth === 0) return html.substring(startPos, d.index);
        } else {
            depth++;
        }
    }
    return html.substring(startPos);
}

/* ═══════════════════════════════════════════════════════════════
   HELPER: Bóc div theo attribute style chứa keyword (balanced)
   ═══════════════════════════════════════════════════════════════ */
function _extractDivByStyle(html, keyword) {
    var re = /<div\b[^>]*style=['"]([^'"]*)['"][^>]*>/gi;
    var m;
    var best = "";

    while ((m = re.exec(html)) !== null) {
        if (m[1].indexOf(keyword) < 0) continue;

        var startPos = m.index + m[0].length;
        var depth = 1;
        var divRe = /<div\b[^>]*>|<\/div>/gi;
        divRe.lastIndex = startPos;

        var d;
        while ((d = divRe.exec(html)) !== null) {
            if (d[0].charAt(1) === "/") {
                depth--;
                if (depth === 0) {
                    var inner = html.substring(startPos, d.index);
                    if (inner.length > best.length) best = inner;
                    break;
                }
            } else {
                depth++;
            }
        }
    }
    return best;
}

/* ═══════════════════════════════════════════════════════════════
   PARSE DETAIL RESPONSE — Bóc content từ #id8r63
   Cấu trúc site cũ:
     <div id='id8r63' class='font_N'>
        <div align='center'>Title<br></div>       ← meta
        <div align='center'>Author<br></div>      ← meta
        <div align='center'><br>Title<br></div>   ← meta
        <div style='padding:0 0 0 10px'>          ← CONTENT
           <br><br>Nội dung truyện...
        </div>
     </div>
   ═══════════════════════════════════════════════════════════════ */
function parseDetailResponse(html, apiUrl, datasend) {
    try {
        log("parseDetailResponse url=" + String(apiUrl || "").slice(0, 120));

        var contentHtml = "";

        /* ⭐ Bước 1: bóc toàn bộ #id8r63 (balanced) */
        var wrapperHtml = _extractDivById(html, "id8r63");
        log("→ #id8r63 length=" + wrapperHtml.length);

        /* ⭐ Bước 2: tìm div padding bên trong = content thật */
        if (wrapperHtml && wrapperHtml.length > 100) {
            var inner = _extractDivByStyle(wrapperHtml, "padding");
            if (inner && inner.length > 50) {
                contentHtml = inner;
                log("→ div[style*=padding] length=" + contentHtml.length);
            } else {
                contentHtml = wrapperHtml;
                log("→ fallback toàn #id8r63");
            }
        }

        /* ─── Fallback 1: div.font_2 / font_1 / font_3 toàn trang ─── */
        if (!contentHtml || contentHtml.length < 100) {
            var fontHtml = _extractDivById(html, "id8r63");
            if (fontHtml && fontHtml.length > contentHtml.length) contentHtml = fontHtml;
        }

        /* ─── Fallback 2: pattern </fieldset></td></tr></tbody></table> (như LMVN list chapter) ─── */
        if (!contentHtml || contentHtml.length < 100) {
            var reAfterChap = /<\/fieldset>\s*<\/td>\s*<\/tr>\s*<\/tbody>\s*<\/table>/gi;
            var mc = reAfterChap.exec(html);
            if (mc) {
                var rest = html.substring(mc.index + mc[0].length);
                var cutAt = rest.search(/<div[^>]*class=['"][^'"]*lab-pinned-child/i);
                if (cutAt > 0) rest = rest.substring(0, cutAt);
                var cutTbl = rest.search(/<table[\s>]/i);
                if (cutTbl > 0) rest = rest.substring(0, cutTbl);
                contentHtml = rest;
            }
        }

        /* ─── Cleanup ─── */
        if (contentHtml) {
            contentHtml = contentHtml
                /* Bỏ quảng cáo cpx24 / baonail */
                .replace(/<a[^>]*(?:cpx24|baonail)[^>]*>[\s\S]*?<\/a>/gi, "")
                .replace(/<img[^>]*(?:cpx24|baonail)[^>]*>/gi, "")
                /* Bỏ script/style/iframe/form/input/select */
                .replace(/<script[\s\S]*?<\/script>/gi, "")
                .replace(/<style[\s\S]*?<\/style>/gi, "")
                .replace(/<iframe[\s\S]*?<\/iframe>/gi, "")
                .replace(/<form[\s\S]*?<\/form>/gi, "")
                .replace(/<input[^>]*>/gi, "")
                .replace(/<select[\s\S]*?<\/select>/gi, "")
                /* Bỏ inline event handlers */
                .replace(/\son[a-z]+\s*=\s*"[^"]*"/gi, "")
                .replace(/\son[a-z]+\s*=\s*'[^']*'/gi, "")
                /* Bỏ div meta (align='center' chứa title/author) nếu còn */
                .replace(/<div[^>]*align=['"]center['"][^>]*>[\s\S]*?<\/div>/gi, "")
                /* Text quảng cáo đuôi */
                .replace(/Cpx24\.com\s*CPM\s*Program/gi, "")
                /* Gộp <br> rác */
                .replace(/(?:<br\s*[^>]*>\s*){4,}/gi, "<br><br>")
                /* Trim */
                .replace(/^\s+|\s+$/g, "");
        }

        /* ─── Nếu content thuần text (không có <p>) → wrap <p> ─── */
        if (contentHtml && !/<p[\s>]/i.test(contentHtml)) {
            var textClean = contentHtml
                .replace(/<br\s*[^>]*>/gi, "\n")
                .replace(/<[^>]+>/g, "");
            var paras = textClean.split(/\n+/)
                .map(function (p) { return p.trim(); })
                .filter(function (p) { return p.length > 15; })
                .map(function (p) { return "<p>" + _decodeHtmlEntities(p) + "</p>"; });
            contentHtml = paras.join("");
        } else if (contentHtml) {
            /* Content có HTML sẵn → decode entities trong text node */
            contentHtml = contentHtml.replace(/>([^<]+)</g, function (_, t) {
                return ">" + _decodeHtmlEntities(t) + "<";
            });
        }

        if (!contentHtml || contentHtml.length < 50) {
            contentHtml = '<p style="text-align:center;padding:40px;color:#888">' +
                          '🔒 Không tìm thấy nội dung chương</p>';
        }

        log("→ final content length=" + contentHtml.length);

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

/* ═══════════════════════════════════════════════════════════════
   EMBED FALLBACK
   ═══════════════════════════════════════════════════════════════ */
function parseEmbedResponse(html, url) {
    return JSON.stringify({ url: url, isEmbed: false });
}