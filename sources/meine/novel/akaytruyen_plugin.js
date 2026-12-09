/* ═══════════════════════════════════════════════════════════════
   AKAYTRUYEN PLUGIN — VAAPP  (v1.0.4 — FIX order)
   - Thêm ?old_first=1 để chương cũ lên trước
   - pageSize = 50 (đúng với web)
   ═══════════════════════════════════════════════════════════════ */

function getManifest() {
    return JSON.stringify({
        id: "akaytruyen",
        name: "AkayTruyen",
        version: "1.0.5",
        author: "VAAPP Plugin",
        baseUrl: "https://akaytruyen.com",
        imageReferer: "https://akaytruyen.com/",
        iconUrl: "https://vaxplugin.alokillgtv02.workers.dev/img/icon2/akaytruyen.png",
        isEnabled: true,
        isAdult: false,
        type: "NOVEL",
        layoutType: "VERTICAL",
        readerElement: "#chapter-content",
        adblock: true,
        debug: true
    });
}

function getHomeSections() {
    return JSON.stringify([
        { slug: "/",                          title: "Trang Chủ",     type: "Horizontal" },
        { slug: "/the-loai/tien-hiep",        title: "Tiên Hiệp",     type: "Horizontal" },
        { slug: "/the-loai/huyen-huyen",      title: "Huyền Huyễn",   type: "Horizontal" },
        { slug: "/the-loai/co-dai",           title: "Cổ Đại",        type: "Horizontal" },
        { slug: "/the-loai/hai-huoc",         title: "Hài Hước",      type: "Horizontal" },
        { slug: "/the-loai/gia-tuong",        title: "Giả Tưởng",     type: "Horizontal" },
        { slug: "/the-loai/hien-dai",         title: "Hiện Đại",      type: "Horizontal" },
        { slug: "/the-loai/xuyen-khong",      title: "Xuyên Không",   type: "Horizontal" },
        { slug: "/the-loai/trung-sinh",       title: "Trùng Sinh",    type: "Horizontal" },
        { slug: "/the-loai/ngon-tinh",        title: "Ngôn Tình",     type: "Horizontal" },
        { slug: "/the-loai/tam-linh",         title: "Tâm Linh",      type: "Horizontal" },
        { slug: "/the-loai/hac-am",           title: "Hắc Ám",        type: "Horizontal" },
        { slug: "/the-loai/khoa-huyen",       title: "Khoa Huyễn",    type: "Horizontal" },
        { slug: "/the-loai/giai-tri",         title: "Giải Trí",      type: "Horizontal" },
        { slug: "/the-loai/nu-cuong",         title: "Nữ Cường",      type: "Horizontal" },
        { slug: "/the-loai/di-gioi",          title: "Dị Giới",       type: "Horizontal" },
        { slug: "/the-loai/tu-chan-sinh-hoc", title: "Tu Chân Sinh Học", type: "Horizontal" },
        { slug: "/the-loai/co-tich-bien-tau", title: "Cổ Tích Biến Tấu",  type: "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { slug: "/the-loai/co-dai",              name: "Cổ Đại" },
        { slug: "/the-loai/tien-hiep",           name: "Tiên Hiệp" },
        { slug: "/the-loai/huyen-huyen",         name: "Huyền Huyễn" },
        { slug: "/the-loai/goc-cam-ky-thi-hoa",  name: "Góc cầm kỳ thi họa" },
        { slug: "/the-loai/gia-tuong",           name: "Giả tưởng" },
        { slug: "/the-loai/hai-huoc",            name: "Hài Hước" },
        { slug: "/the-loai/tam-linh",            name: "Tâm Linh" },
        { slug: "/the-loai/kinh-di",             name: "Kinh Dị" },
        { slug: "/the-loai/hien-dai",            name: "Hiện Đại" },
        { slug: "/the-loai/noi-tam",             name: "Nội Tâm" },
        { slug: "/the-loai/ngon-tinh",           name: "Ngôn Tình" },
        { slug: "/the-loai/hoc-duong",           name: "Học Đường" },
        { slug: "/the-loai/xuyen-khong",         name: "Xuyên Không" },
        { slug: "/the-loai/event",               name: "EVENT" },
        { slug: "/the-loai/nu-cuong",            name: "Nữ Cường" },
        { slug: "/the-loai/trung-sinh",          name: "Trùng Sinh" },
        { slug: "/the-loai/vong-du",             name: "Võng Du" },
        { slug: "/the-loai/giai-tri",            name: "Giải Trí" },
        { slug: "/the-loai/khoa-huyen",          name: "Khoa Huyễn" },
        { slug: "/the-loai/hac-am",              name: "Hắc Ám" },
        { slug: "/the-loai/tu-chan-sinh-hoc",    name: "Tu Chân Sinh Học" },
        { slug: "/the-loai/co-tich-bien-tau",    name: "Cổ Tích biến tấu" },
        { slug: "/the-loai/di-gioi",             name: "Dị Giới" }
    ]);
}

function getFilterConfig() {
    return JSON.stringify({ category: JSON.parse(getPrimaryCategories()) });
}

function getUrlList(slug, filtersJson) {
    try {
        if (slug && slug.indexOf('http') === 0) return slug;
        var page = 1;
        try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
        var base = "https://akaytruyen.com";
        var path = slug || '/';
        if (path === '/' || path === '') {
            return page > 1 ? base + '/?page=' + page : base + '/';
        }
        if (path.charAt(0) !== '/') path = '/' + path;
        var url = base + path;
        if (page > 1) url += (url.indexOf('?') >= 0 ? '&' : '?') + 'page=' + page;
        return url;
    } catch(e) { return "https://akaytruyen.com"; }
}

function getUrlSearch(keyword, filtersJson) {
    var page = 1;
    try { page = parseInt(JSON.parse(filtersJson || '{}').page) || 1; } catch(e){}
    var url = "https://akaytruyen.com/tim-kiem?key_word=" + encodeURIComponent(keyword || '');
    if (page > 1) url += '&page=' + page;
    return url;
}

/* ⭐ FIX: Luôn thêm old_first=1 để lấy chương cũ lên đầu */
function getUrlDetail(slug, datasend) {
    if (!slug) return '';
    if (slug.indexOf('http') === 0) return slug;
    return "https://akaytruyen.com/truyen/" + slug + "?old_first=1";
}

/* ═══ PARSE LIST ═══ */
function parseListResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);
        var items = [];
        var seen = {};

        function addItem(id, title, poster, quality, epCurrent) {
            if (!id || !title || seen[id]) return;
            seen[id] = 1;
            items.push({
                id: id, title: title, posterUrl: poster || '',
                quality: quality || '', episode_current: epCurrent || '',
                year: '', lang: ''
            });
        }

        $doc.find('.story-item-wrapper').each(function() {
            var href = this.find('a').first().attr('href');
            var title = this.find('.story-name').text().trim();
            var poster = this.find('img').attr('src') || '';
            if (!href || !title) return;
            var id = href.replace('https://akaytruyen.com/truyen/', '').replace(/\/$/, '').split('/')[0];
            addItem(id, title, poster, this.find('.badge').first().text().trim(), '');
        });

        $doc.find('.list-truyen .row').each(function() {
            var a = this.find('.title-text-story a').first();
            var href = a.attr('href');
            var title = a.text().trim();
            if (!href || !title) return;
            var id = href.replace('https://akaytruyen.com/truyen/', '').replace(/\/$/, '').split('/')[0];
            var chapter = this.find('.col-chap .chapter-number').text().trim();
            addItem(id, title, '', '', chapter ? ('Chương ' + chapter) : '');
        });

        $doc.find('.story-item-full').each(function() {
            var a = this.find('.story-item-full-name-custom a, h3 a').first();
            var href = a.attr('href');
            var title = a.text().trim();
            var poster = this.find('.story-item-full__image img').attr('src') || '';
            if (!href || !title) return;
            var id = href.replace('https://akaytruyen.com/truyen/', '').replace(/\/$/, '').split('/')[0];
            addItem(id, title, poster, 'Full', this.find('.story-item-full-badge-custom').text().trim());
        });

        $doc.find('.story-item-list').each(function() {
            var a = this.find('.story-item-list__name a');
            var href = a.attr('href');
            var title = a.text().trim();
            var poster = this.find('.story-item-list__image img').attr('src') || '';
            if (!href || !title) return;
            var id = href.replace('https://akaytruyen.com/truyen/', '').replace(/\/$/, '').split('/')[0];
            addItem(id, title, poster, '', this.find('.story-item-list__chapter').text().trim());
        });

        if (items.length === 0) {
            $doc.find('a[href*="/truyen/"]').each(function() {
                var href = this.attr('href');
                if (!href || href.indexOf('/truyen/') < 0) return;
                var title = this.attr('title') || this.text().trim();
                if (!title || title.length > 200) return;
                var id = href.replace('https://akaytruyen.com/truyen/', '').replace(/\/$/, '').split('/')[0];
                addItem(id, title, this.find('img').attr('src') || '', '', '');
            });
        }

        return JSON.stringify({
            items: items,
            pagination: { currentPage: 1, totalPages: 9999, totalItems: items.length, itemsPerPage: 20 }
        });
    } catch(e) {
        return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
    }
}

function parseSearchResponse(html, apiUrl) {
    return parseListResponse(html, apiUrl);
}

/* ═══ PARSE MOVIE DETAIL ═══ */
function parseMovieDetail(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);

        var title = $doc.find('h3.story-name').first().text().trim()
                 || $doc.find('.story-name').first().text().trim();
        var poster = $doc.find('.book-3d img').first().attr('src')
                  || $doc.find('.story-carousel__slide img').first().attr('src')
                  || '';
        var author = $doc.find('.story-detail__bottom--info a').first().text().trim();
        var status = $doc.find('.story-detail__bottom--info .text-info').first().text().trim();

        var genreLinks = [];
        $doc.find('.story-detail__bottom--info a[href*="/the-loai/"]').each(function() {
            var name = this.text().trim();
            var href = (this.attr('href') || '').replace('https://akaytruyen.com', '');
            if (name && href) genreLinks.push('[' + name + '](' + href + ')');
        });

        var description = $doc.find('.story-detail__top--desc').text().trim();
        if (description.length > 4000) description = description.slice(0, 4000) + '...';

        // ⭐ Slug sạch — bỏ query, bỏ path con
        var slugPath = (apiUrl || '')
            .replace('https://akaytruyen.com/truyen/', '')
            .split('?')[0]           // Bỏ ?old_first=1
            .replace(/\/$/, '')
            .split('/')[0];

        // ─── Danh sách chương trang 1 (đã được old_first=1 sắp xếp cũ trước) ───
        var episodes = [];
        $doc.find('.chapter-card-mobile, .chapter-card-desktop').each(function() {
            var href = this.find('a').first().attr('href');
            var chapNum = this.find('.chapter-number').text().trim();
            var chapTitle = this.find('.chapter-title').text().trim();
            if (!href) return;
            var fullUrl = href.indexOf('http') === 0 ? href : 'https://akaytruyen.com' + href;
            var slug = fullUrl.split('/').filter(Boolean).pop() || ('chuong-' + (episodes.length + 1));
            episodes.push({
                id: fullUrl,
                name: (chapNum || 'Chương') + (chapTitle ? ': ' + chapTitle : ''),
                slug: slug
            });
        });

        // ─── Tổng số trang ───
        var totalPages = 1;
        var maxPage = $doc.find('.input-paginate').attr('max');
        if (maxPage) totalPages = parseInt(maxPage, 10) || 1;

        // ⭐ pageSize = 50 (đúng với web akaytruyen)
        // ⭐ pageUrlPattern có old_first=1 để giữ thứ tự cũ trước khi phân trang
        var chapterMeta = {
            mode: 'server',
            totalPages: totalPages,
            pageSize: 50,
            pageUrlPattern: 'https://akaytruyen.com/truyen/' + slugPath + '?old_first=1&page={page}',
            chapterUrlPattern: 'https://akaytruyen.com/' + slugPath + '/{slug}',
            slug: slugPath,
            firstPageChapters: episodes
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
            episode_current: '',
            chapterMeta: chapterMeta,
            servers: [
                {
                    name: "Danh sách chương",
                    episodes: episodes,
                    chapterPagination: chapterMeta
                }
            ]
        });
    } catch(e) {
        return JSON.stringify({
            id: apiUrl || 'error',
            title: 'Lỗi parse: ' + e.message,
            chapterMeta: null,
            servers: []
        });
    }
}

/* ═══ PARSE CHAPTER PAGE ═══ */
function parseChapterPageResponse(html, url) {
    try {
        var $doc = _$(html);
        var list = [];
        $doc.find('.chapter-card-mobile, .chapter-card-desktop').each(function() {
            var href = this.find('a').first().attr('href');
            var chapNum = this.find('.chapter-number').text().trim();
            var chapTitle = this.find('.chapter-title').text().trim();
            if (!href) return;
            var fullUrl = href.indexOf('http') === 0 ? href : 'https://akaytruyen.com' + href;
            var slug = fullUrl.split('/').filter(Boolean).pop() || ('chuong-' + (list.length + 1));
            list.push({
                id: fullUrl,
                name: (chapNum || 'Chương') + (chapTitle ? ': ' + chapTitle : ''),
                slug: slug
            });
        });
        return JSON.stringify(list);
    } catch(e) {
        return JSON.stringify([]);
    }
}

/* ═══ PARSE DETAIL RESPONSE ═══ */
function parseDetailResponse(html, apiUrl, datasend) {
    try {
        var $doc = _$(html);

        var contentEl = $doc.find('#chapter-content');
        var contentHtml = contentEl.html() || '';

        if (!contentHtml || contentHtml.length < 50) {
            contentEl = $doc.find('.chapter-content, .reading-content');
            contentHtml = contentEl.html() || '';
        }

        if (!contentHtml || contentHtml.length < 50) {
            contentHtml = '<p style="text-align:center;padding:40px;color:#888">🔒 Không tìm thấy nội dung chương</p>';
        }

        var chapterTitle = $doc.find('h1.custom-text').first().text().trim()
                        || $doc.find('.custom-text').first().text().trim()
                        || '';

        return JSON.stringify({
            isEmbed: false,
            content: contentHtml,
            title: chapterTitle,
            bookTitle: $doc.find('.chapter-nav strong a').first().text().trim() || ''
        });
    } catch(e) {
        return JSON.stringify({
            isEmbed: false,
            content: '<p>Lỗi parse: ' + e.message + '</p>'
        });
    }
}

function parseEmbedResponse(html, url) {
    return JSON.stringify({ url: url, isEmbed: false });
}