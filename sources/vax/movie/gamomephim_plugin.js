// https://www.xasiat.com
// https://bilutv.asia
var BASEURL = "https://gamomephim.org"; // ĐÃ SỬA: Cập nhật domain mới gamomephim.org
var iddomain = "gamomephim";
var NEWDOMAIN = true;
if (NEWDOMAIN && typeof httpRequest === "function") {
    try {
        var _vaxDomainRes = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
        if (_vaxDomainRes && _vaxDomainRes.isSuccessful) {
            var _vaxDomainObj = JSON.parse(_vaxDomainRes.body);
            if (_vaxDomainObj && _vaxDomainObj[iddomain] && _vaxDomainObj[iddomain].new) {
                if (_vaxDomainObj && _vaxDomainObj[iddomain] && _vaxDomainObj[iddomain].new && String(_vaxDomainObj[iddomain].new).indexOf("http") === 0) BASEURL = _vaxDomainObj[iddomain].new;
            }
        }
    } catch (e) {}
}
var popup_html = "";
function getManifest() {
    return JSON.stringify({
        "id": "gamomephim",
        "name": "Gà Mờ [SHORT]",
        "description": "Phim Ngắn Hay",
        "version": "2.3",
        "baseUrl": BASEURL,
      	"info": "",
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/gamomephim.png",
        "isEnabled": false,
        "type": "shortfilm",
        "author": "Alokillgtv",
        popup_html: popup_html,
        "playerType": "exoplayer"
    });
}

function log(msg) {
    if (typeof nativeLog !== 'undefined') {
        nativeLog("[gamomephim] " + msg);
    } else if (typeof console !== 'undefined' && console.log) {
        console.log("[gamomephim] " + msg);
    }
}

function getHomeSections() {
    return JSON.stringify([
        {
            "slug": "/the-loai/hai-huoc/",
            "title": "Phim Hài",
            "type": "Horizontal"
        },
       {
            "slug": "/the-loai/tra-xanh-nam/",
            "title": "Trà Xanh Nam",
            "type": "Horizontal"
        },
       {
            "slug": "/the-loai/co-trang/",
            "title": "Cổ Trang",
            "type": "Horizontal"
        },
        {
            "slug": "/the-loai/hien-dai/",
            "title": "Hiện Đại",
            "type": "Horizontal"
        },
        {
            "slug": "/danh-sach/phim-moi/",
            "title": "Phim Mới Cập Nhật",
            "type": "Grid"
        }
    ]);
}

function getPrimaryCategories() {
    try {
        var listurl = getLISTmenu();
        var menulist = buildMenu(listurl);
        return JSON.stringify(menulist);
    } catch (e) {
        log("getPrimaryCategories[err]:\n " + e);
        return JSON.stringify([]);
    }
}

function getFilterConfig() {
    try {
        var listurl = getLISTmenu();
        var menulist = buildMenu(listurl);
        return JSON.stringify({
            category: menulist
        });
    } catch (e) {
        log("getFilterConfig[err]:\n " + e);
        return JSON.stringify({ category: [] });
    }
}

// =============================================================================
// URL GENERATION
// =============================================================================
function getUrlList(slug, filtersJson) {
    try {
        log("getUrlList[url]: \n" + slug);
        if (slug && slug.indexOf("http") > -1) {
            if (slug.indexOf("search") > -1) {
                if (filtersJson) {
                    var fixedJson = filtersJson.replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
                    try {
                        var filters = JSON.parse(fixedJson);
                        var page = parseInt(filters.page) || 1;
                        if (page > 1) {
                            var resSearch = slug + "?from_videos=" + page + "&from_albums=" + page;
                            return resSearch;
                        } else {
                            return slug;
                        }
                    } catch (jsonErr) {
                        return slug;
                    }
                }
            }
            return slug;
        }
        
        var page = 1;
        var path = slug || "";
        
        if (filtersJson) {
            var fixedJson2 = filtersJson.replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
            try {
                var filters = JSON.parse(fixedJson2);
                page = parseInt(filters.page) || 1;
                if (filters.category) {
                    if (Array.isArray(filters.category) && filters.category.length > 0) {
                        path = filters.category[0].slug;
                    } else if (typeof filters.category === 'string') {
                        path = filters.category;
                    }
                }
            } catch (jsonErr) {}
        }
        
        if (path === "/phim-moi" || path === "phim-moi") path = "/danh-sach/phim-moi/";
        var resultUrl = BASEURL;
        if (path) {
            resultUrl += (path.charAt(0) === "/" ? "" : "/") + path;
        }
        if (page > 1) {
            resultUrl += (resultUrl.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
        }
        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
        log("getUrlList[url]: \n" + finalUrl);
        return finalUrl;
    } catch (e) {
        log("getUrlList[err]:\n " + e);
        if (slug && slug.indexOf("http") > -1) return slug;
        var fallback = BASEURL + (slug ? "/" + slug : "");
        return fallback.replace(/([^:]\/)\/+/g, "$1");
    }
}

function getUrlSearch(keyword, filtersJson) {
    try {
        var searchUrl = BASEURL + "/tim-kiem/" + encodeURIComponent(keyword || "");
        log("getUrlSearch[url]: \n" + searchUrl);
        return searchUrl;
    } catch (e) {
        log("getUrlSearch[err]:\n " + e);
        return BASEURL + "/tim-kiem/" + encodeURIComponent(keyword || "");
    }
}

function getUrlDetail(slug) {
    try {
        log("getUrlDetail[url]: \n" + slug);
        if (!slug) return "";
        if (slug.indexOf('http') === 0) return slug;
        var detailUrl = BASEURL + (slug.charAt(0) === "/" ? "" : "/") + slug;
        log("getUrlDetail[url]: \n" + detailUrl);
        return detailUrl;
    } catch (e) {
        log("getUrlDetail[err]:\n " + e);
        return "";
    }
}

function getUrlCategories() { 
    try { return BASEURL; } catch (e) { return ""; }
}

function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

// =============================================================================
// PARSERS
// =============================================================================
function parseListResponse(html, $url) {
    try {
        log("parseListResponse[url]: \n" + $url);
        var items = [];
        var seen = {};
        var calculatedPage = 1;
        if ($url && $url.indexOf("page=") > -1) {
            var matchPage = $url.match(/page=(\d+)/);
            if (matchPage) calculatedPage = parseInt(matchPage[1], 10) || 1;
        }
        var $doc = _$(html);
        $doc.find("a").each(function() {
            var rawHref = this.attr("href") || "";
            if (!rawHref || rawHref.indexOf("/xem/") === -1) return;
            var href = rawHref.indexOf("http") === 0 ? rawHref : (BASEURL + (rawHref.charAt(0) === "/" ? "" : "/") + rawHref);
            if (seen[href]) return;
            var imgEl = this.find("img");
            var src = imgEl.attr("src") || imgEl.attr("data-src") || "";
            if (!src) {
                var artImg = this.parent().find("img");
                src = artImg.attr("src") || artImg.attr("data-src") || "";
            }
            if (src && src.indexOf("http") !== 0) {
                src = BASEURL + (src.charAt(0) === "/" ? "" : "/") + src;
            }
            var title = this.attr("title") || this.attr("aria-label") || "";
            title = title.replace(/^Xem\s+/i, "").trim();
            if (!title) title = this.parent().find("h3, h2, [class*='title']").first().text().trim() || this.text().trim();
            if (!title) return;
            seen[href] = 1;
            var cleanThumb = (src || "").replace(/&amp;/g, '&');
            items.push({
                "id": href,
                "title": title,
                "posterUrl": cleanThumb,
                "backdropUrl": cleanThumb,
                "quality": "",
                "lang": "",
                "episode_current": ""
            });
        });
        
        return JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": calculatedPage,
                "totalPages": items.length >= 12 ? calculatedPage + 1 : calculatedPage
            }
        });
    } catch (e) {
        log("parseListResponse[err]:\n " + e);
        return JSON.stringify({
            "items": [{
                "id": $url || "error_url",
                "title": "Lỗi: " + e,
                "posterUrl": "",
                "backdropUrl": ""
            }],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}

function parseSearchResponse(html, url) {
    try {
        log("parseSearchResponse[url]: \n" + url);
        return parseListResponse(html, url);
    } catch (e) {
        log("parseSearchResponse[err]:\n " + e);
        return JSON.stringify({
            "items": [],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}

function parseQwikGamomeData(html) {
    try {
        var m = String(html || "").match(/<script[^>]*type=["']qwik\/json["'][^>]*>([\s\S]*?)<\/script>/i);
        if (!m || !m[1]) return null;
        var q = JSON.parse(m[1]);
        var objs = Array.isArray(q.objs) ? q.objs : [];
        function b36(ref) {
            if (typeof ref === "number") return ref;
            if (typeof ref !== "string") return -1;
            var s = ref.replace(/!.*$/, "").replace(/^\u0002|\u0003/, "");
            if (!s) return -1;
            return parseInt(s, 36);
        }
        function resolveSlot(ref, depth) {
            if (depth > 4) return undefined;
            if (typeof ref !== "string") return ref;
            var idx = b36(ref);
            if (isNaN(idx) || idx < 0 || idx >= objs.length) return undefined;
            var v = objs[idx];
            if (typeof v === "string" && /^\u0012/.test(v)) return undefined;
            return v;
        }
        for (var i = 0; i < objs.length; i++) {
            var o = objs[i];
            if (o && typeof o === "object" && !Array.isArray(o) && o.movieTitle !== undefined && o.slug !== undefined) {
                var slugVal = resolveSlot(o.slug, 0) || "";
                var titleVal = resolveSlot(o.movieTitle, 0) || "";
                var synVal = resolveSlot(o.synopsis, 0) || "";
                var yearVal = resolveSlot(o.year, 0) || 2026;
                var statusVal = resolveSlot(o.status, 0) || "";
                var epCountVal = parseInt(resolveSlot(o.episodeCount, 0), 10) || 0;
                var cardObj = resolveSlot(o.card, 0);
                var posterVal = "";
                if (cardObj && typeof cardObj === "object" && cardObj.poster !== undefined) {
                    posterVal = String(resolveSlot(cardObj.poster, 0) || "");
                }
                var epListRaw = resolveSlot(o.episodes, 0);
                var epCount = epCountVal || (Array.isArray(epListRaw) ? epListRaw.length : 0);
                var audios = [];
                if (Array.isArray(epListRaw)) {
                    for (var ei = 0; ei < epListRaw.length; ei++) {
                        var eo = resolveSlot(epListRaw[ei], 0);
                        if (eo && typeof eo === "object") {
                            var aRaw = resolveSlot(eo.audioType || eo.audio, 0);
                            if (typeof aRaw === "string" && audios.indexOf(aRaw) === -1) audios.push(aRaw);
                        }
                    }
                }
                if (!audios.length) {
                    var startAudio = resolveSlot(o.startAudio, 0);
                    audios.push(typeof startAudio === "string" && /THUYET_MINH/i.test(startAudio) ? "THUYET_MINH" : "VIETSUB");
                }
                return {
                    slug: String(slugVal),
                    title: String(titleVal),
                    description: String(synVal),
                    year: yearVal,
                    status: String(statusVal),
                    poster: posterVal,
                    episodeCount: epCount,
                    audios: audios
                };
            }
        }
    } catch (e) {
        log("parseQwikGamomeData err: " + e);
    }
    return null;
}

function parseMovieDetail(html, url) {
    try {
        log("parseMovieDetail[url]: \n" + url);
        var $doc = _$(html);
        var id = url;
        var slugM = String(url || "").match(/\/xem\/([^\/?#]+)/i);
        var slugFromUrl = slugM ? decodeURIComponent(slugM[1]) : "";
        var qData = parseQwikGamomeData(html);

        var lname = (qData && qData.title) || ($doc.find('meta[property="og:title"]').attr("content") || "").replace(/—\s*Gà Mờ.*$/i, "").replace(/^Tập\s*\d+\s*—\s*/i, "").trim() || "Đang cập nhật...";
        var limg = (qData && qData.poster) || $doc.find('meta[property="og:image"]').attr("content") || "";
        var ldes = (qData && qData.description) || $doc.find('meta[name="description"]').attr("content") || "Không có mô tả.";
        var year = (qData && qData.year) || 2026;
        var status = (qData && qData.status) || "";
        var targetSlug = (qData && qData.slug) || slugFromUrl;
        var epCount = (qData && qData.episodeCount) || 1;
        var audios = (qData && qData.audios && qData.audios.length) ? qData.audios : ["VIETSUB"];

        var servers = [];
        if (targetSlug) {
            for (var ai = 0; ai < audios.length; ai++) {
                var aKey = audios[ai];
                var isTM = /THUYET_MINH/i.test(aKey);
                var prefix = isTM ? "tm" : "sub";
                var srvName = isTM ? "Gà Mờ · Thuyết Minh" : "Gà Mờ · Vietsub";
                var eps = [];
                var maxEp = Math.max(1, epCount);
                for (var n = 1; n <= maxEp; n++) {
                    var mp4Url = "https://media-cdn.bid/" + encodeURIComponent(targetSlug) + "/" + prefix + "-tap-" + n + ".mp4";
                    eps.push({
                        id: mp4Url,
                        name: "Tập " + n,
                        slug: "tap-" + n + "-" + prefix
                    });
                }
                servers.push({ name: srvName, episodes: eps });
            }
        }
        if (servers.length === 0) {
            servers.push({ name: "Server Gà Mờ", episodes: [] });
        }

        return JSON.stringify({
            id: id,
            title: lname,
            posterUrl: limg,
            backdropUrl: limg,
            description: ldes,
            quality: "HD",
            year: year,
            rating: 0,
            status: status,
            category: "",
            episode_current: epCount ? (epCount + " tập") : "",
            servers: servers,
            duration: "",
            casts: "",
            director: "",
            extra: ""
        });
    } catch (e) {
        log("parseMovieDetail[err]:\n " + (e.stack || e));
        return JSON.stringify({
            id: url || "error",
            title: "Lỗi tải thông tin chi tiết",
            servers: []
        });
    }
}

function parseDetailResponse(html, url) {
    try {
        log("parseDetailResponse[url]: \n" + url);
        var streamUrl = String(url || "").split("|")[0].trim();
        var isHls = /\.m3u8(\?|$)/i.test(streamUrl);
        var refOrigin = String(BASEURL || "https://gamomephim.org").replace(/\/+$/, "");
        return JSON.stringify({
            "url": streamUrl,
            "isEmbed": false,
            "mimeType": isHls ? "application/x-mpegURL" : "video/mp4",
            "headers": {
                "Referer": refOrigin + "/",
                "Origin": refOrigin,
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
            },
            "subtitles": []
        });
    } catch (e) {
        log("parseDetailResponse[err]:\n " + e);
        return JSON.stringify({ 
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
            mimeType: "video/mp4", 
            isEmbed: false, headers: {}, subtitles: [] 
        });
    }
}

function getStreamLink(id, datasend) {
    return parseDetailResponse("", id);
}

function sortEpisodesByName(data) {
    try {
        if (data && Array.isArray(data)) {
            data.forEach(function(server) {
                if (server.episodes && Array.isArray(server.episodes)) {
                    server.episodes.sort(function(a, b) {
                        var matchA = a.name.match(/Tập\s*(\d+)/i);
                        var matchB = b.name.match(/Tập\s*(\d+)/i);
                        var numA = matchA ? parseInt(matchA[1], 10) : 0;
                        var numB = matchB ? parseInt(matchB[1], 10) : 0;
                        return numA - numB;
                    });
                }
            });
        }
        return data;
    } catch (e) {
        console.log("sortEpisodesByName[err]:\n " + e);
        return data;
    }
}

function parseCategoriesResponse(apiResponseJson) {
    try {
        var listurl = getLISTmenu();
        var menulist = buildMenu(listurl);
        return JSON.stringify(menulist);
    } catch (e) {
        log("parseCategoriesResponse[err]:\n " + e);
        return JSON.stringify([]);
    }
}


function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }

function getLISTmenu() {
    return "[{\"link\":\"/phim-moi\",\"name\":\"Phim Mới\"},{\"link\":\"/the-loai/co-trang\",\"name\":\"Cổ Trang\"},{\"link\":\"/the-loai/dan-quoc\",\"name\":\"Dân Quốc\"},{\"link\":\"/the-loai/hien-dai\",\"name\":\"Hiện Đại\"}]";
}

function buildMenu(menuStr, type) { 
    var menuArray = JSON.parse(menuStr); 
    let menulist = []; 
    if (!menuArray || !Array.isArray(menuArray)) return menulist; 
    var typeStr = type !== undefined ? String(type).trim() : undefined; 
    for (var i = 0; i < menuArray.length; i++) { 
        var item = menuArray[i]; 
        if (!item) continue; 
        var link = item.link ? String(item.link).trim() : ""; 
        var name = item.name ? String(item.name).trim() : ""; 
        if (!link || !name) continue; 
        var menuItem = {}; 
        if (typeStr === "false") { 
            menuItem = { "slug": link, "title": name, "type": "Horizontal" }; 
        } else if (typeStr === "true") { 
            menuItem = { "slug": link, "title": name, "type": "Grid" }; 
        } else { 
            menuItem = { "slug": link, "name": name }; 
        } 
        menulist.push(menuItem); 
    } 
    return menulist; 
}

function _$(param) {
    // -------------------------------------------------------------
    // 1. HELPER PARSER & UTILS
    // -------------------------------------------------------------
    function parseHTML(htmlString) {
        let nodes = [];
        let root = { id: 0, tag: "ROOT", attrs: {}, childrenIds: [], parentId: null };
        nodes.push(root);

        try {
            let html = (htmlString || "").trim();
            if (!html) return { root, nodes };

            const VOID_TAGS = new Set(["area","base","br","col","embed","hr","img","input","link","meta","param","source","track","wbr"]);
            let stack = [0];
            let tagRegex = /<(?:\/([a-zA-Z0-9_-]+)|([a-zA-Z0-9_-]+)([^>]*?)(\/)?)\s*>/g;
            
            let lastIndex = 0;
            let match;
            let maxIter = 50000;
            let iter = 0;

            while ((match = tagRegex.exec(html)) !== null && iter++ < maxIter) {
                let textBefore = html.slice(lastIndex, match.index).trim();
                let parentId = stack[stack.length - 1];

                if (textBefore) {
                    let textId = nodes.length;
                    nodes.push({ id: textId, tag: "#text", text: textBefore, attrs: {}, childrenIds: [], parentId: parentId });
                    nodes[parentId].childrenIds.push(textId);
                }

                lastIndex = tagRegex.lastIndex;
                let isCloseTag = !!match[1];
                let tagName = (match[1] || match[2] || "").toLowerCase();
                let attrStr = match[3] || "";
                let isSelfClosing = !!match[4] || VOID_TAGS.has(tagName);

                if (isCloseTag) {
                    for (let i = stack.length - 1; i > 0; i--) {
                        if (nodes[stack[i]].tag === tagName) {
                            stack.splice(i);
                            break;
                        }
                    }
                } else {
                    let attrs = {};
                    let attrRegex = /([a-zA-Z0-9_-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?/g;
                    let attrMatch;
                    while ((attrMatch = attrRegex.exec(attrStr)) !== null) {
                        attrs[attrMatch[1].toLowerCase()] = attrMatch[2] || attrMatch[3] || attrMatch[4] || "";
                    }

                    let nodeId = nodes.length;
                    let node = { id: nodeId, tag: tagName, attrs: attrs, childrenIds: [], parentId: parentId };
                    nodes.push(node);
                    nodes[parentId].childrenIds.push(nodeId);

                    if (!isSelfClosing) {
                        stack.push(nodeId);
                    }
                }
            }

            let remainingText = html.slice(lastIndex).trim();
            if (remainingText && stack.length > 0) {
                let parentId = stack[stack.length - 1];
                let textId = nodes.length;
                nodes.push({ id: textId, tag: "#text", text: remainingText, attrs: {}, childrenIds: [], parentId: parentId });
                nodes[parentId].childrenIds.push(textId);
            }
        } catch (err) {
            if (typeof window !== "undefined" && window.log) window.log("parseHTML error: " + err.message);
        }
        return { root, nodes };
    }

    function getNodeText(node, nodes, depth) {
        if (!node || (depth || 0) > 20) return "";
        if (node.tag === "#text") return node.text || "";
        let text = "";
        if (node.childrenIds) {
            for (let cid of node.childrenIds) {
                text += getNodeText(nodes[cid], nodes, (depth || 0) + 1) + " ";
            }
        }
        return text.trim();
    }

    // -------------------------------------------------------------
    // 2. QUERY ENGINE & SELECTOR MATCHING
    // -------------------------------------------------------------
    function matchSingleSelector(node, sel, nodes) {
        if (!node || node.tag === "#text" || node.tag === "ROOT") return false;

        let cleanSel = sel;
        
        // 1. Tách pseudo positional (:first, :last, :eq)
        cleanSel = cleanSel.replace(/:first|:last|:eq\([0-9]+\)/gi, "").trim();

        // 2. Tách pseudo :content(...)
        let pseudoContentArg = null;
        let contentMatch = cleanSel.match(/:content\((['"]?)(.*?)\1\)/i);
        if (contentMatch) {
            pseudoContentArg = contentMatch[2];
            cleanSel = cleanSel.replace(contentMatch[0], "").trim();
        }

        // 3. Khớp Selector gốc
        if (cleanSel && cleanSel !== "*") {
            let tagMatch = cleanSel.match(/^[a-zA-Z0-9_-]+/);
            if (tagMatch && node.tag !== tagMatch[0].toLowerCase()) return false;

            let idMatch = cleanSel.match(/#([a-zA-Z0-9_-]+)/);
            if (idMatch && (!node.attrs || node.attrs.id !== idMatch[1])) return false;

            // Class matching (hỗ trợ Tailwind)
            let classMatches = cleanSel.match(/\.([a-zA-Z0-9_\-\/\\:]+)/g);
            if (classMatches) {
                if (!node.attrs || !node.attrs.class) return false;
                let elClasses = node.attrs.class.split(/\s+/);
                for (let c of classMatches) {
                    let targetClass = c.substring(1);
                    if (!elClasses.includes(targetClass)) return false;
                }
            }

            let attrMatch = cleanSel.match(/\[([a-zA-Z0-9_-]+)(?:=['"]?(.*?)['"]?)?\]/);
            if (attrMatch) {
                let attrName = attrMatch[1].toLowerCase();
                let attrVal = attrMatch[2];
                if (!node.attrs || !(attrName in node.attrs)) return false;
                if (attrVal !== undefined && node.attrs[attrName] !== attrVal) return false;
            }
        }

        if (pseudoContentArg !== null) {
            let fullText = getNodeText(node, nodes, 0);
            let keywords = pseudoContentArg.split("|").map(k => k.trim().toLowerCase());
            let found = keywords.some(kw => fullText.toLowerCase().includes(kw));
            if (!found) return false;
        }

        return true;
    }

    function querySelectorAllSingleLevel(startNode, selector, nodes) {
        let results = [];
        function search(currentId, depth) {
            if (depth > 50) return;
            let current = nodes[currentId];
            if (!current) return;

            if (current.tag !== "ROOT" && current.tag !== "#text" && current.id !== startNode.id) {
                if (matchSingleSelector(current, selector, nodes)) {
                    results.push(current);
                }
            }
            if (current.childrenIds) {
                for (let cid of current.childrenIds) {
                    search(cid, depth + 1);
                }
            }
        }
        search(startNode.id, 0);

        if (selector.indexOf(":first") !== -1) return results.slice(0, 1);
        if (selector.indexOf(":last") !== -1) return results.slice(-1);
        
        let eqMatch = selector.match(/:eq\(([0-9]+)\)/i);
        if (eqMatch) {
            let idx = parseInt(eqMatch[1], 10);
            return results[idx] ? [results[idx]] : [];
        }

        return results;
    }

    function querySelectorAll(startNode, selector, nodes) {
        try {
            if (!startNode || !selector) return [];

            if (selector.indexOf(',') !== -1) {
                let groupSelectors = selector.split(',').map(s => s.trim());
                let resMap = new Map();
                for (let gSel of groupSelectors) {
                    let subRes = querySelectorAll(startNode, gSel, nodes);
                    for (let r of subRes) resMap.set(r.id, r);
                }
                return Array.from(resMap.values());
            }

            let spaceParts = selector.trim().split(/\s+/);
            if (spaceParts.length > 1) {
                let currentNodes = [startNode];
                for (let part of spaceParts) {
                    let nextLevelNodes = [];
                    let addedIds = new Set();
                    for (let cNode of currentNodes) {
                        let subResults = querySelectorAllSingleLevel(cNode, part, nodes);
                        for (let r of subResults) {
                            if (!addedIds.has(r.id)) {
                                addedIds.add(r.id);
                                nextLevelNodes.push(r);
                            }
                        }
                    }
                    currentNodes = nextLevelNodes;
                    if (currentNodes.length === 0) break;
                }
                return currentNodes;
            }

            return querySelectorAllSingleLevel(startNode, selector, nodes);
        } catch (err) {
            return [];
        }
    }

    // -------------------------------------------------------------
    // 3. MINIJQ CLASS CONSTRUCTOR & PROTOTYPE
    // -------------------------------------------------------------
    function MiniJQ(elements, nodesStore) {
        this.elements = Array.isArray(elements) ? elements : (elements ? [elements] : []);
        this.nodes = nodesStore || [];
        this.length = this.elements.length;
    }

    MiniJQ.prototype = {
        find: function(selector) {
            if (this.elements.length === 0) return new MiniJQ([], this.nodes);
            let matched = [];
            let addedIds = new Set();
            for (let el of this.elements) {
                let res = querySelectorAll(el, selector, this.nodes);
                for (let r of res) {
                    if (!addedIds.has(r.id)) {
                        addedIds.add(r.id);
                        matched.push(r);
                    }
                }
            }
            return new MiniJQ(matched, this.nodes);
        },

        text: function() {
            if (this.elements.length === 0) return "";
            return getNodeText(this.elements[0], this.nodes, 0);
        },

        html: function() {
            if (this.elements.length === 0) return "";
            let self = this;
            let serialize = function(nodeId, depth) {
                if (depth > 20) return "";
                let node = self.nodes[nodeId];
                if (!node) return "";
                if (node.tag === "#text") return node.text || "";
                let attrs = Object.entries(node.attrs || {}).map(([k, v]) => ` ${k}="${v}"`).join("");
                let childrenHTML = (node.childrenIds || []).map(cid => serialize(cid, depth + 1)).join("");
                return `<${node.tag}${attrs}>${childrenHTML}</${node.tag}>`;
            };
            return (this.elements[0].childrenIds || []).map(cid => serialize(cid, 0)).join("");
        },

        attr: function(name, value) {
            if (value !== undefined) {
                for (let el of this.elements) {
                    if (el && el.tag !== "#text") {
                        if (!el.attrs) el.attrs = {};
                        el.attrs[name] = value;
                    }
                }
                return this;
            }
            if (this.elements.length === 0 || !this.elements[0].attrs) return "";
            return this.elements[0].attrs[name] || "";
        },

        each: function(callback) {
            if (typeof callback !== 'function') return this;
            this.elements.forEach((el, index) => {
                let jqEl = new MiniJQ([el], this.nodes);
                callback.call(jqEl, index, jqEl);
            });
            return this;
        },

        textAll: function(delimiter) {
            if (delimiter === undefined) delimiter = " ";
            let texts = [];
            for (let el of this.elements) {
                texts.push(getNodeText(el, this.nodes, 0));
            }
            return texts.join(delimiter);
        },

        first: function() {
            return new MiniJQ(this.elements.length > 0 ? [this.elements[0]] : [], this.nodes);
        },

        last: function() {
            return new MiniJQ(this.elements.length > 0 ? [this.elements[this.elements.length - 1]] : [], this.nodes);
        },

        eq: function(index) {
            return new MiniJQ(this.elements[index] ? [this.elements[index]] : [], this.nodes);
        },

        parent: function() {
            let parents = [];
            let addedIds = new Set();
            for (let el of this.elements) {
                if (el && el.parentId !== null && el.parentId !== 0) {
                    let pNode = this.nodes[el.parentId];
                    if (pNode && !addedIds.has(pNode.id)) {
                        addedIds.add(pNode.id);
                        parents.push(pNode);
                    }
                }
            }
            return new MiniJQ(parents, this.nodes);
        },

        next: function() {
            let nexts = [];
            for (let el of this.elements) {
                if (!el || el.parentId === null) continue;
                let pNode = this.nodes[el.parentId];
                if (!pNode) continue;

                let siblings = pNode.childrenIds.map(cid => this.nodes[cid]).filter(c => c && c.tag !== "#text");
                let idx = siblings.findIndex(s => s.id === el.id);
                if (idx !== -1 && idx + 1 < siblings.length) {
                    nexts.push(siblings[idx + 1]);
                }
            }
            return new MiniJQ(nexts, this.nodes);
        },

        before: function() {
            let befores = [];
            for (let el of this.elements) {
                if (!el || el.parentId === null) continue;
                let pNode = this.nodes[el.parentId];
                if (!pNode) continue;

                let siblings = pNode.childrenIds.map(cid => this.nodes[cid]).filter(c => c && c.tag !== "#text");
                let idx = siblings.findIndex(s => s.id === el.id);
                if (idx > 0) {
                    befores.push(siblings[idx - 1]);
                }
            }
            return new MiniJQ(befores, this.nodes);
        },

        after: function() {
            return this.next();
        },

        closest: function(selector) {
            let matched = [];
            let addedIds = new Set();
            for (let el of this.elements) {
                let currParentId = el.parentId;
                let depth = 0;
                while (currParentId !== null && currParentId !== 0 && depth++ < 30) {
                    let curr = this.nodes[currParentId];
                    if (!curr) break;
                    if (matchSingleSelector(curr, selector, this.nodes)) {
                        if (!addedIds.has(curr.id)) {
                            addedIds.add(curr.id);
                            matched.push(curr);
                        }
                        break;
                    }
                    currParentId = curr.parentId;
                }
            }
            return new MiniJQ(matched, this.nodes);
        }
    };

    // -------------------------------------------------------------
    // 4. MAIN ENTRY POINT LOGIC FOR _$
    // -------------------------------------------------------------
    try {
        if (!param) return new MiniJQ([], []);
        if (param instanceof MiniJQ) return param;
        if (typeof param === "string") {
            let parsed = parseHTML(param);
            return new MiniJQ(parsed.root, parsed.nodes);
        }
        return new MiniJQ(param, []);
    } catch (err) {
        return new MiniJQ([], []);
    }
}
