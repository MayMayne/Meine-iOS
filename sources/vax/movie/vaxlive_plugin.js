var idgavang1 = "gavang1";
var idphalang1 = "phalang1";
var idchuoichientv = "chuoichientv";
var idcolatv1 = "colatv1";
var ids8tv1 = "s8tv1";
var idsaoketv = "saoketv";
var idgiovang1 = "giovang1";
var idkhoga1 = "khoga1";
var idsutbongtv = "sutbongtv";
var idvuasanco = "vuasanco";
var idxoilac1 = "xoilac1";
var idxoilac2 = "xoilac2";
var idpitsport = "pitsport";
var GAVANG_BASE = "https://gavangtv.page";
var GAVANG_FALLBACK_BASE = "https://gavangtv.page";
var PHALANG_BASE = "https://phalang1.tv";
var CHUOICHIEN_BASE = "https://chuoichientv.me";
var CHUOICHIEN_PLAYER_BASE = "https://fhd-01.cctvsignal.xyz";
var COLATV_BASE = "https://colatv55.live";
var COLATV_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/colatv.jpg";
var S8TV_BASE = "https://tlcoin.io";
var S8TV_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/s8tv.jpg";
var SAOKETV_BASE = "https://saoketvs.live";
var SAOKETV_LIVE_BASE = "https://live.saoketv.bid";
var SAOKETV_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/saoketv.jpg";
var GIOVANG_BASE = "https://giovang.uno";
var GIOVANG_API = "https://live-api.keonhacaitp.one";
var GIOVANG_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/giovangtv.jpg";
var KHOGA_BASE = "https://khoga1.live";
var KHOGA_API = KHOGA_BASE + "/api";
var KHOGA_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/khogatv.jpg";
var SUTBONG_BASE = "https://sutbongtve.cc";
var SUTBONG_ROOMS_API = "https://biz.vnres.co/api/live/livingRoom";
var SUTBONG_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/sutbongtv.jpg";
var VUASANCO_BASE = "https://www.livinginterior.in";
var VUASANCO_API = VUASANCO_BASE + "/api/proxy";
var VUASANCO_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/vuasanco.jpg";
var XOILAC_BASE = "https://xoilactzzd.com";
var XOILAC_API = XOILAC_BASE + "/wp-json/ba/v1";
var XOILAC_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/xoilactv.jpg";
var XOILAC2_BASE = "https://xoilac86.org";
var XOILAC2_API = "https://data-api.sportflowlivez.com";
var XOILAC2_SITE = "xoilac86";
var XOILAC2_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/xoilactv.jpg";
var FULLRACES_BASE = "https://fullraces.com";
var FULLRACES_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/fullrace.jpg";
var FULLMATCH_BASE = "https://fullmatchsports.cc";
var FULLMATCH_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/fullmatch.jpg";
var MOTOMUNDO_PAGE = "https://motomundo.net/2026/11/motogp-2026-round-20-qatargp-lusail-watch-online-free/";
var MOTOMUNDO_LOGO = "https://motomundo.net/wp-content/uploads/2026/11/0ETXPDl1-1170x640.webp";
var PITSPORT_BASE = "https://pitsport.st";
var PITSPORT_API = PITSPORT_BASE + "/api/v1";
var PITSPORT_EMBD_API = "https://api.embdlol.st/watch";
var PITSPORT_EMBD_ORIGIN = "https://embdlol.st";
var PITSPORT_LOGO = "https://pitsport.st/uploads/62a51a29e9950-4cdd9ede.jpg";
var STREAMFREE_BASE = "https://strmfree.st";
var STREAMFREE_MIRROR = "https://strmfree.link";
var STREAMFREE_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/strmfree.png";
var STREAMFREE_SPORTS = {
    soccer: "Bóng đá", basketball: "Bóng rổ", hockey: "Khúc côn cầu",
    combat: "Võ thuật", baseball: "Bóng chày", football: "Bóng bầu dục",
    racing: "Đua xe", tennis: "Tennis", cricket: "Cricket"
};
var NEWDOMAIN = true;
if (NEWDOMAIN && typeof httpRequest === "function") {
    try {
        var _dr = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
        if (_dr && _dr.isSuccessful) {
            var _dj = JSON.parse(_dr.body);
            if (_dj[idgavang1] && _dj[idgavang1].new) {
                var _gvNew = String(_dj[idgavang1].new).replace(/\/+$/, "");
                if (_gvNew.indexOf(".mobile") < 0) GAVANG_BASE = _gvNew;
            }
            if (_dj[idphalang1] && _dj[idphalang1].new) PHALANG_BASE = String(_dj[idphalang1].new).replace(/\/+$/, "");
            if (_dj[idchuoichientv] && _dj[idchuoichientv].new) CHUOICHIEN_BASE = String(_dj[idchuoichientv].new).replace(/\/+$/, "");
            if (_dj[idcolatv1] && _dj[idcolatv1].new) {
                COLATV_BASE = String(_dj[idcolatv1].new).replace(/\/+$/, "");
                COLATV_LOGO = COLATV_LOGO
            }
            if (_dj[ids8tv1] && _dj[ids8tv1].new) {
                S8TV_BASE = String(_dj[ids8tv1].new).replace(/\/+$/, "");
                S8TV_LOGO = S8TV_LOGO
            }
            if (_dj[idsaoketv] && _dj[idsaoketv].new) {
                SAOKETV_BASE = String(_dj[idsaoketv].new).replace(/\/+$/, "");
                SAOKETV_LOGO = SAOKETV_LOGO
            }
            if (_dj[idsaoketv] && _dj[idsaoketv].live) {
                SAOKETV_LIVE_BASE = String(_dj[idsaoketv].live).replace(/\/+$/, "");
            }
            if (_dj[idgiovang1] && _dj[idgiovang1].new) {
                GIOVANG_BASE = String(_dj[idgiovang1].new).replace(/\/+$/, "");
                GIOVANG_LOGO =  GIOVANG_LOGO
            }
            if (_dj[idkhoga1] && _dj[idkhoga1].new) {
                KHOGA_BASE = String(_dj[idkhoga1].new).replace(/\/+$/, "");
                KHOGA_API = KHOGA_BASE + "/api";
                KHOGA_LOGO = KHOGA_LOGO
            }
            if (_dj[idsutbongtv] && _dj[idsutbongtv].new) {
                SUTBONG_BASE = String(_dj[idsutbongtv].new).replace(/\/+$/, "");
                SUTBONG_LOGO =  SUTBONG_LOGO
            }
            if (_dj[idvuasanco] && _dj[idvuasanco].new) {
                VUASANCO_BASE = String(_dj[idvuasanco].new).replace(/\/+$/, "");
                VUASANCO_API = VUASANCO_BASE + "/api/proxy";
                VUASANCO_LOGO = VUASANCO_LOGO
            }
            if (_dj[idxoilac1] && _dj[idxoilac1].new) {
                XOILAC_BASE = String(_dj[idxoilac1].new).replace(/\/+$/, "");
                XOILAC_API = XOILAC_BASE + "/wp-json/ba/v1";
                XOILAC_LOGO = XOILAC_LOGO
            }
            if (_dj[idxoilac2] && _dj[idxoilac2].new) {
                XOILAC2_BASE = String(_dj[idxoilac2].new).replace(/\/+$/, "");
            }
            if (_dj[idxoilac2] && _dj[idxoilac2].site) {
                XOILAC2_SITE = String(_dj[idxoilac2].site);
            }
            if (_dj[idpitsport] && _dj[idpitsport].new) {
                PITSPORT_BASE = String(_dj[idpitsport].new).replace(/\/+$/, "");
                PITSPORT_API = PITSPORT_BASE + "/api/v1";
            }
        }
    } catch (e) {}
}
var PHALANG_API = "https://api.plapi202624081158.com";
var PHALANG_REFERER = "https://sv1.phalang.net/";
var CHUOICHIEN_API = "https://api-v2.chuoichientv.net/v2";
var COLATV_API = "https://api.cltvlv.com";
var COLATV_API_FALLBACK = "https://api.gvapi.cc";
var S8TV_API = S8TV_BASE + "/wp-json/s8-live/v1";
var SAOKETV_API = SAOKETV_LIVE_BASE + "/api";
var GIOVANG_LIVE_JSON = GIOVANG_API + "/storage/livestream/live.json";
var GIOVANG_ALL_JSON = GIOVANG_API + "/storage/livestream/all.json";
var LIVE_WORKER = "https://live.alokillgtv05.workers.dev";
var LIVE_KEY = "deo_co_gi_de_coi";
var BLANK_VIDEO = "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4";
var GAVANG_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/gavangtv.jpg";
var PHALANG_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/phalangtv.jpg";
var CHUOICHIEN_LOGO = "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/chuoichien.jpg";
var UA = "Mozilla/5.0 (Linux; Android 10; SM-G975F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36";
var VIRTUAL_SERVERS = 5;
var PROBE_CACHE = {};
var SUTBONG_ROOMS_CACHE = { exp: 0, rows: [] };
var D1_SENT = {};
var VAXLIVE_LIST_CACHE = {};
var VAXLIVE_DATASEND = {};
var VAXLIVE_LAST_SLUG = "";
var VAXLIVE_LAST_PAGE = 1;
var VAXLIVE_LAST_LIST_URL = "";

function getManifest() {
    return JSON.stringify({
        "id": "vaxlive",
        "name": "VAX LIVE",
        "version": "1.16.1",
        "author": "alokillgtv",
        "info": "Xem trực tiếp bóng đá, bóng rổ, tennis, bóng chuyền từ Gà Vàng TV, Phá Làng TV, Chuối Chiên TV, Cola TV, S8TV, SaokeTV, Giovang, Khô Gà TV, Sút Bóng TV, VuaSanCo, Xoilac, Xoilac86, PitSport (LIVE NOW & UPCOMING LIVE); StreamFree; các kênh thể thao quốc tế (Bóng đá, Bóng rổ, F1, MotoGP, UFC/Võ thuật, Đánh Golf, Tennis, Bóng bầu dục, Billiards/Poker...) và xem lại FullRaces, FullMatchSports.\nTự gộp các trận trùng tên thành nhiều server con, phản hồi nhanh không treo máy và tự xoay server khi lỗi.",
        "baseUrl": GAVANG_BASE,
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/vaxlive.png",
        "isEnabled": true,
        "isAdult": false,
        "layoutType": "Horizontal",
        "adblock": true,
        "type": "VIDEO",
        "subtitleCat": false,
        "playerType": "exoplayer",
        "debug": true
    });
}

function getHomeSections() {
    return JSON.stringify([
        { slug: "live-now", title: "Đang phát", type: "Grid" },
        { slug: "football", title: "Bóng đá", type: "Horizontal" },
        { slug: "basketball", title: "Bóng rổ", type: "Horizontal" },
        { slug: "tennis", title: "Tennis", type: "Horizontal" },
        { slug: "volleyball", title: "Bóng chuyền", type: "Horizontal" },
        { slug: "pitsport", title: "PitSport", type: "Horizontal" },
        { slug: "strmfree", title: "StreamFree", type: "Horizontal" },
        { slug: "motomundo", title: "MotoMundo • MotoGP LIVE", type: "Horizontal" }
    ]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { name: "Đang phát", slug: "live-now" },
        { name: "Bóng đá", slug: "football" },
        { name: "Bóng rổ", slug: "basketball" },
        { name: "Tennis", slug: "tennis" },
        { name: "Bóng chuyền", slug: "volleyball" },
        { name: "PitSport", slug: "pitsport" },
        { name: "StreamFree", slug: "strmfree" },
        { name: "MotoMundo • MotoGP LIVE", slug: "motomundo" }
    ]);
}

function getFilterConfig() {
    return JSON.stringify({});
}

function parseCategoriesResponse(apiResponseJson) {
    return apiResponseJson;
}

function extractCategorySlug(val) {
    if (!val) return "";
    if (typeof val === "string") {
        var s = val.trim();
        if (s.charAt(0) === "{" || s.charAt(0) === "[") {
            var parsed = safeJson(s, null);
            if (parsed) return extractCategorySlug(parsed);
        }
        return s;
    }
    if (isArray(val)) {
        for (var i = 0; i < val.length; i++) {
            var r = extractCategorySlug(val[i]);
            if (r) return r;
        }
        return "";
    }
    if (typeof val === "object") {
        return String(val.listSlug || val.vx_slug || val.slug || val.id || val.value || val.clicked || "").trim();
    }
    return "";
}

function getUrlList(slug, filtersJson) {
    var s = "";
    var page = 1;
    var rawSlug = String(slug || "").trim();
    if (rawSlug.charAt(0) === "{") {
        var slugObj = safeJson(rawSlug, null);
        if (slugObj) {
            if (slugObj.page) page = parseInt(slugObj.page, 10) || page;
            s = extractCategorySlug(slugObj.category) || extractCategorySlug(slugObj.cate) || extractCategorySlug(slugObj.folder) || extractCategorySlug(slugObj);
        }
    } else if (rawSlug.indexOf("|") >= 0) {
        var pipeParts = rawSlug.split("|");
        s = pipeParts[0].trim();
        var pipeObj = safeJson(pipeParts.slice(1).join("|"), null);
        if (pipeObj) {
            var ps = extractCategorySlug(pipeObj);
            if (ps) s = ps;
        }
    } else if (/^https?:\/\//i.test(rawSlug)) {
        var uq = parseKV(queryOf(rawSlug));
        s = uq.vx_slug || uq.slug || uq.vx_id || "";
    } else {
        s = rawSlug;
    }
    try {
        var f = JSON.parse(filtersJson || "{}");
        if (f && typeof f === "object") {
            page = parseInt(f.page, 10) || page || 1;
            var fc = extractCategorySlug(f.category) || extractCategorySlug(f.categories) || extractCategorySlug(f.cate) || extractCategorySlug(f.folder) || extractCategorySlug(f.subCategory) || extractCategorySlug(f.slug) || extractCategorySlug(f.id) || extractCategorySlug(f.vx_slug);
            if (fc && (!s || s === "football" || s === "basketball" || s === "tennis" || s === "volleyball" || s === "pitsport" || s === "pitsport-root" || s === "strmfree" || s === "strmfree-live" || s === "gavang-root" || s === "phalang-root" || s === "cola-root" || s === "s8tv-root" || s === "saoketv-root")) {
                s = fc;
            }
            if (!s && f.datasend) {
                var fds = extractCategorySlug(f.datasend);
                if (fds) s = fds;
            }
        }
    } catch (e) {
        if (!s && filtersJson && typeof filtersJson === "string") {
            s = String(filtersJson).trim();
        }
    }
    if (!s) s = "football";
    VAXLIVE_LAST_SLUG = s;
    VAXLIVE_LAST_PAGE = page;
    var outUrl = "";
    if (s === "live-now") {
        outUrl = LIVE_WORKER + "/live?limit=60&v=3&t=" + Date.now();
    } else if (s === "football" || s === "basketball" || s === "tennis" || s === "volleyball" || s === "pitsport" || s === "pitsport-root" || s === "cola-root" || s === "s8tv-root" || s === "saoketv-root" || s === "gavang-root" || s === "phalang-root") {
        outUrl = GAVANG_BASE + "/robots.txt?vx_slug=" + encodeURIComponent(s) + "&page=1";
    } else if (s === "motomundo") {
        outUrl = MOTOMUNDO_PAGE + "?vx_slug=motomundo&page=" + page;
    } else if (s === "pitsport-live" || s === "pitsport-upcoming") {
        outUrl = PITSPORT_API + "/live-now?vx_slug=" + encodeURIComponent(s) + "&page=" + page + "&t=" + Date.now();
    } else if (s === "strmfree" || s === "strmfree-live" || s === "strmfree-all") {
        outUrl = strmfreeHost() + "/streams?vx_slug=" + encodeURIComponent(s) + "&page=" + page;
    } else {
        var data = "vx_slug=" + encodeURIComponent(s) + "&page=" + page;
        if (s === "no-search") {
            outUrl = GAVANG_BASE + "/robots.txt?" + data;
        } else if (s === "s8tv-football") {
            outUrl = S8TV_API + "/fixtures?" + data + "&t=" + Date.now();
        } else if (s === "saoketv-football") {
            outUrl = saoketvListUrl(page);
        } else if (s === "giovang-football" || s === "giovang-basketball") {
            outUrl = GIOVANG_ALL_JSON + "?vx_slug=" + encodeURIComponent(s) + "&page=" + page + "&t=" + Date.now();
        } else if (s === "sutbong-football" || s === "sutbong-basketball") {
            outUrl = SUTBONG_BASE + "/?vx_slug=" + encodeURIComponent(s) + "&page=1&t=" + Date.now();
        } else if (s === "vuasanco-football") {
            outUrl = VUASANCO_BASE + "/robots.txt?vx_slug=" + encodeURIComponent(s) + "&page=" + page + "&t=" + Date.now();
        } else if (s === "xoilac1-football") {
            outUrl = XOILAC_BASE + "/robots.txt?vx_slug=" + encodeURIComponent(s) + "&page=" + page + "&t=" + Date.now();
        } else if (s === "xoilac2-football") {
            outUrl = XOILAC2_API + "/v1/football/" + encodeURIComponent(XOILAC2_SITE) + "/match/live?vx_slug=" + encodeURIComponent(s) + "&page=" + page + "&t=" + Date.now();
        } else if (s === "khoga-football" || s === "khoga-basketball" || s === "khoga-tennis" || s === "khoga-volleyball") {
            outUrl = khogaListUrl(s.replace("khoga-", ""), page);
        } else if (s.indexOf("colatv") === 0) {
            outUrl = COLATV_API + "/api/matches?" + data + "&t=" + Date.now();
        } else if (s.indexOf("gavang") === 0) {
            outUrl = GAVANG_BASE + "/?" + data;
        } else if (s.indexOf("phalang") === 0) {
            outUrl = PHALANG_BASE + "/robots.txt?" + data;
        } else if (s.indexOf("chuoichien") === 0) {
            outUrl = CHUOICHIEN_BASE + "/robots.txt?" + data;
        } else {
            outUrl = GAVANG_BASE + "/?" + data;
        }
    }
    VAXLIVE_LAST_LIST_URL = outUrl;
    return outUrl;
}

function getUrlSearch(keyword, filtersJson) {
    return GAVANG_BASE + "/robots.txt?vx_slug=no-search";
}

function getUrlDetail(slug, datasend) {
    var raw = String(slug || "");
    var id = cleanUrl(raw);
    var ds = datasend || "";
    if (!ds && id && VAXLIVE_DATASEND[id]) ds = VAXLIVE_DATASEND[id];
    if (ds) {
        var folder = parseFolderPayload(getData(raw, ds), id);
        if (folder && folder.items && folder.items.length && !folder.lazy) {
            return GAVANG_BASE + "/robots.txt?vx_id=" + encodeURIComponent(id);
        }
    }
    if (raw.indexOf("|") >= 0) return raw;
    return GAVANG_BASE + "/robots.txt?vx_id=" + encodeURIComponent(id);
}

function parseListResponseAll(html, apiUrl, datasend) {
    var ds = datasend;
    if (!ds) {
        var mm = String(apiUrl || "").match(/[?&]vx_id=([^&#]+)/);
        if (mm) try { ds = VAXLIVE_DATASEND[decodeURIComponent(mm[1])] || ""; } catch (e) {}
    }
    if (!ds && typeof window !== "undefined" && window.__LAST_DATASEND__) ds = window.__LAST_DATASEND__;
    var d = getData(apiUrl, ds);
    var q = parseKV(d);
    /* Không phụ thuộc datasend/query đã bị proxy biến đổi. Các endpoint
       PitSport luôn tự mô tả loại danh sách bằng vx_slug trên URL. */
    var directPit = String(apiUrl || "").match(/[?&]vx_slug=(pitsport-(?:live|upcoming))(?:&|$)/i);
    var directSf = String(apiUrl || "").match(/[?&]vx_slug=(strmfree(?:-live|-all)?)(?:&|$)/i);
    var slug = directPit ? directPit[1].toLowerCase() : (directSf ? directSf[1].toLowerCase() : (q.vx_slug || q.slug || ""));
    var folderPayload = parseFolderPayload(d);
    if (!slug && folderPayload && (folderPayload.listSlug || folderPayload.clicked)) {
        slug = folderPayload.listSlug || folderPayload.clicked || "";
    }
    if (!slug && VAXLIVE_LAST_SLUG) {
        slug = VAXLIVE_LAST_SLUG;
    }
    if (!slug && String(apiUrl || "").indexOf(LIVE_WORKER) === 0) slug = "live-now";
    if (!slug) slug = String(apiUrl || "").indexOf("phalang") >= 0 ? "phalang-root" : "gavang-root";
    var page = parseInt(q.page, 10) || VAXLIVE_LAST_PAGE || 1;

    if (slug === "no-search") return emptyList();
    if (slug === "live-now") return parseD1List(html, apiUrl);
    if (slug === "motomundo") return motomundoList();
    if (slug === "cola-root") return staticColaFolders();
    if (slug === "s8tv-root") return staticS8tvFolders();
    if (slug === "saoketv-root") return staticSaoketvFolders();
    if (slug === "football") return staticFolders("football");
    if (slug === "basketball") return staticFolders("basketball");
    if (slug === "tennis") return staticFolders("tennis");
    if (slug === "volleyball") return staticFolders("volleyball");
    if (slug === "pitsport" || slug === "pitsport-root") return staticFolders("pitsport");
    if (slug === "pitsport-live") return parsePitsportList(html, "live", page, "PitSport • LIVE NOW");
    if (slug === "pitsport-upcoming") return parsePitsportList(html, "upcoming", page, "PitSport • UPCOMING LIVE");
    if (slug === "strmfree" || slug === "strmfree-root") return staticFolders("strmfree");
    if (slug === "strmfree-live") return parseStrmfreeList(html, "live", page, "StreamFree • LIVE");
    if (slug === "strmfree-all") return parseStrmfreeList(html, "all", page, "StreamFree • Tất cả");
    if (slug === "gavang-root") return staticFolders("football");
    if (slug === "phalang-root") return staticFolders("football");
    if (slug === "gavang-football") return parseGavangList(html, "football");
    if (slug === "gavang-basketball") return parseGavangList(html, "basketball");
    if (slug === "phalang-football") return parsePhalangList("FOOTBALL", page, "Phá Làng TV • Bóng đá");
    if (slug === "phalang-basketball") return parsePhalangList("BASKETBALL", page, "Phá Làng TV • Bóng rổ");
    if (slug === "phalang-volleyball") return parsePhalangList("VOLLEYBALL", page, "Phá Làng TV • Bóng chuyền");
    if (slug === "chuoichien-football") return parseChuoichienList("football", page, "Chuối Chiên TV • Bóng đá");
    if (slug === "chuoichien-basketball") return parseChuoichienList("basketball", page, "Chuối Chiên TV • Bóng rổ");
    if (slug === "chuoichien-volleyball") return parseChuoichienList("volleyball", page, "Chuối Chiên TV • Bóng chuyền");
    if (slug === "colatv-football") return parseColatvList(html, "football", page, "Cola TV • Bóng đá");
    if (slug === "colatv-basketball") return parseColatvList(html, "basketball", page, "Cola TV • Bóng rổ");
    if (slug === "colatv-tennis") return parseColatvList(html, "tennis", page, "Cola TV • Tennis");
    if (slug === "colatv-volleyball") return parseColatvList(html, "volleyball", page, "Cola TV • Bóng chuyền");
    if (slug === "s8tv-football") return parseS8tvList(html, page, "S8TV • Bóng đá");
    if (slug === "saoketv-football") return parseSaoketvList(html, page, "SaokeTV • Bóng đá");
    if (slug === "giovang-football") return parseGiovangList(html, "football", page, "Giovang • Bóng đá");
    if (slug === "giovang-basketball") return parseGiovangList(html, "basketball", page, "Giovang • Bóng rổ");
    if (slug === "sutbong-football") return parseSutbongList(html, "football", page, "Sút Bóng TV • Bóng đá");
    if (slug === "sutbong-basketball") return parseSutbongList(html, "basketball", page, "Sút Bóng TV • Bóng rổ");
    if (slug === "vuasanco-football") return parseVuasancoList(html, "football", page, "VuaSanCo • Bóng đá");
    if (slug === "xoilac1-football") return parseXoilacList(html, "football", page, "Xoilac • Bóng đá");
    if (slug === "xoilac2-football") return parseXoilac2List(html, "football", page, "Xoilac86 • Bóng đá");
    if (slug === "khoga-football") return parseKhogaList(html, "football", page, "Khô Gà TV • Bóng đá");
    if (slug === "khoga-basketball") return parseKhogaList(html, "basketball", page, "Khô Gà TV • Bóng rổ");
    if (slug === "khoga-tennis") return parseKhogaList(html, "tennis", page, "Khô Gà TV • Tennis");
    if (slug === "khoga-volleyball") return parseKhogaList(html, "volleyball", page, "Khô Gà TV • Bóng chuyền");
    return emptyList();
}

function parseListResponse(html, apiUrl, datasend) {
    /* PitSport đã tự phân loại LIVE/UPCOMING ở parsePitsportList().
       Không chạy liveOnlyList() lần nữa vì lớp lọc chung có thể làm rỗng
       response khi native/WebView trả item thiếu cờ trạng thái. */
    var isPitSport = /[?&]vx_slug=pitsport-(?:live|upcoming)(?:&|$)/i.test(String(apiUrl || ""));
    var json = isPitSport
        ? parseListResponseAll(html, apiUrl, datasend)
        : liveOnlyList(parseListResponseAll(html, apiUrl, datasend));
    try {
        var data = safeJson(json, null);
        if (data && isArray(data.items)) {
            for (var i = 0; i < data.items.length; i++) {
                var it = data.items[i];
                if (it && it.id && it.datasend) VAXLIVE_DATASEND[String(it.id)] = it.datasend;
            }
        }
    } catch (e) {}
    return json;
}

function liveOnlyList(json) {
    var data = safeJson(json, null);
    if (!data || !isArray(data.items)) return json;
    var items = [];
    for (var i = 0; i < data.items.length; i++) {
        var it = data.items[i];
        if (!it) continue;
        if (it.isCategory || it.isFolder) {
            items.push(it);
            continue;
        }
        if (it.isReplay || it.isUpcoming || String(it.episode_current || "").toUpperCase() === "LIVE") items.push(it);
    }
    data.items = items;
    if (data.pagination && !data.pagination.totalPages) data.pagination.totalPages = 1;
    return JSON.stringify(data);
}

function parseSearchResponse(html, apiUrl, datasend) {
    return emptyList();
}

function parseMovieDetail(html, apiUrl, datasend) {
    var clean = cleanUrl(apiUrl);
    var ds = datasend || "";
    if (!ds) {
        var m = String(apiUrl || "").match(/[?&]vx_id=([^&#]+)/);
        if (m) {
            try { ds = VAXLIVE_DATASEND[decodeURIComponent(m[1])] || ""; } catch (e) {}
        }
    }
    if (!ds && typeof window !== "undefined" && window.__LAST_DATASEND__) ds = window.__LAST_DATASEND__;
    var d = getData(apiUrl, ds);
    var folder = parseFolderPayload(d, clean);
    if (folder) {
        if ((!folder.items || !folder.items.length) && folder.lazy) {
            var listSlug = folder.listSlug || folder.clicked || "";
            if (listSlug) {
                var listUrl = getUrlList(listSlug, JSON.stringify({ page: 1 }));
                var cachedList = VAXLIVE_LIST_CACHE[listSlug];
                if (!cachedList || cachedList.exp <= Date.now()) {
                    var res = null;
                    try { res = httpRequest(listUrl, { method: "GET", headers: { "User-Agent": UA }, timeout: 15000 }); } catch (e) {}
                    if (res && res.isSuccessful && res.body) {
                        var parsed = safeJson(parseListResponse(res.body, listUrl), null);
                        if (parsed && isArray(parsed.items) && parsed.items.length) {
                            var firstItem = parsed.items[0];
                            var itemFolder = firstItem && firstItem.datasend ? parseFolderPayload(getData("", firstItem.datasend), clean) : null;
                            var rawItems = (itemFolder && isArray(itemFolder.items) && itemFolder.items.length) ? itemFolder.items : parsed.items;
                            VAXLIVE_LIST_CACHE[listSlug] = { items: rawItems, exp: Date.now() + 20000 };
                        }
                    }
                }
                if (VAXLIVE_LIST_CACHE[listSlug] && VAXLIVE_LIST_CACHE[listSlug].items && VAXLIVE_LIST_CACHE[listSlug].items.length) {
                    folder.items = VAXLIVE_LIST_CACHE[listSlug].items;
                }
            }
        }
        var clicked = folder.clicked || clean;
        return buildFolderDetail(folder, clicked);
    }
    var q = parseKV(d);
    if (clean.indexOf(PHALANG_API + "/match/") === 0) {
        return parsePhalangDetail(html, clean, q);
    }
    return parseGavangDetail(html, clean, q);
}

function parseDetailResponse(html, apiUrl, datasend) {
    try {
        var clean = cleanUrl(apiUrl);
    var d = getData(apiUrl, datasend);
    var p = safeJson(d, null);
    var q = parseKV(queryOf(clean));
    var n = serverNumber(p, q);

    if (!p && isDirectMedia(clean)) {
        return streamJson(clean, { "User-Agent": UA }, false);
    }
    if (p && p.kind === "folder" && isArray(p.items)) {
        var built = safeJson(buildFolderDetail(p, clean), null);
        if (built && built.servers && built.servers[0] && built.servers[0].episodes[0]) {
            var firstEp = built.servers[0].episodes[0];
            return parseDetailResponse(html, firstEp.id, firstEp.datasend);
        }
    }
    if (p && p.kind === "chuoichien") return playChuoichien(p, n);
    if (p && p.kind === "colatv") return playColatv(p, n);
    if (p && p.kind === "s8tv") return playS8tv(p, n);
    if (p && p.kind === "saoketv") return playSaoketv(p, n);
    if (p && p.kind === "giovang") return playGiovang(p, n);
    if (p && p.kind === "khoga") return playKhoga(p, n);
    if (p && p.kind === "sutbong") return playSutbong(p, n);
    if (p && p.kind === "vuasanco") return playVuasanco(p, n);
    if (p && p.kind === "xoilac1") return playXoilac(p, n);
    if (p && p.kind === "xoilac2") return playXoilac2(p, n);
    if (p && p.kind === "pitsport") return playPitsport(p, n);
    if (p && p.kind === "strmfree") return playStrmfree(p, n);
    if (p && p.kind === "motomundo") return playMotomundo(p, n);
    if (p && p.kind === "fullraces") return playFullraces(p, n);
    if (p && p.kind === "fullmatch") return playFullmatch(p, n);
    if (p && (p.kind === "d1" || isArray(p.streams))) return playD1(p, n);
    if (p && (p.kind === "phalang" || p.u || p.source_live)) return playPhalang(p, n);
    if (clean.indexOf(PHALANG_API + "/match/") === 0) return playPhalangJson(html, clean, q, n);
        return playGavang(html, clean, p, q, n);
    } catch (e) {
        return streamJson(BLANK_VIDEO, null, true);
    }
}

function getStreamLink(episodeId, datasend) {
    try {
        return parseDetailResponse("", episodeId, datasend);
    } catch (e) {
        return streamJson(BLANK_VIDEO, null, true);
    }
}

function parseEmbedResponse(html, url) {
    var link = extractStreamFromUrl(url) || extractStreamFromHtml(html);
    if (link) {
        return JSON.stringify({
            url: link,
            isEmbed: false,
            mimeType: mimeOf(link),
            headers: mediaHeaders(url)
        });
    }
    return JSON.stringify({ url: "", isEmbed: false });
}

function staticFolders(slug) {
    var items = [];
    function lazy(slug, title, quality, poster) {
        var source = String(slug).split("-")[0];
        var sport = String(quality || "").toLowerCase();
        var base = { kind: "folder", source: source, sport: sport, title: title, logo: poster, lazy: true, listSlug: slug, items: [] };
        return folder(slug, title, quality, poster, payloadFor(base, slug));
    }
    if (slug === "football") {
        items.push(lazy("gavang-football", "Gà Vàng TV • Bóng đá", "Bóng đá", GAVANG_LOGO));
        items.push(lazy("phalang-football", "Phá Làng TV • Bóng đá", "Bóng đá", PHALANG_LOGO));
        items.push(lazy("chuoichien-football", "Chuối Chiên TV • Bóng đá", "Bóng đá", CHUOICHIEN_LOGO));
        items.push(lazy("colatv-football", "Cola TV • Bóng đá", "Bóng đá", COLATV_LOGO));
        items.push(lazy("s8tv-football", "S8TV • Bóng đá", "Bóng đá", S8TV_LOGO));
        items.push(lazy("saoketv-football", "SaokeTV • Bóng đá", "Bóng đá", SAOKETV_LOGO));
        items.push(lazy("giovang-football", "Giovang • Bóng đá", "Bóng đá", GIOVANG_LOGO));
        items.push(lazy("khoga-football", "Khô Gà TV • Bóng đá", "Bóng đá", KHOGA_LOGO));
        items.push(lazy("sutbong-football", "Sút Bóng TV • Bóng đá", "Bóng đá", SUTBONG_LOGO));
        items.push(lazy("vuasanco-football", "VuaSanCo • Bóng đá", "Bóng đá", VUASANCO_LOGO));
        items.push(lazy("xoilac1-football", "Xoilac • Bóng đá", "Bóng đá", XOILAC_LOGO));
        items.push(lazy("xoilac2-football", "Xoilac86 • Bóng đá", "Bóng đá", XOILAC2_LOGO));
    } else if (slug === "basketball") {
        items.push(lazy("gavang-basketball", "Gà Vàng TV • Bóng rổ", "Bóng rổ", GAVANG_LOGO));
        items.push(lazy("phalang-basketball", "Phá Làng TV • Bóng rổ", "Bóng rổ", PHALANG_LOGO));
        items.push(lazy("chuoichien-basketball", "Chuối Chiên TV • Bóng rổ", "Bóng rổ", CHUOICHIEN_LOGO));
        items.push(lazy("colatv-basketball", "Cola TV • Bóng rổ", "Bóng rổ", COLATV_LOGO));
        items.push(lazy("giovang-basketball", "Giovang • Bóng rổ", "Bóng rổ", GIOVANG_LOGO));
        items.push(lazy("khoga-basketball", "Khô Gà TV • Bóng rổ", "Bóng rổ", KHOGA_LOGO));
        items.push(lazy("sutbong-basketball", "Sút Bóng TV • Bóng rổ", "Bóng rổ", SUTBONG_LOGO));
    } else if (slug === "tennis") {
        items.push(lazy("colatv-tennis", "Cola TV • Tennis", "Tennis", COLATV_LOGO));
        items.push(lazy("khoga-tennis", "Khô Gà TV • Tennis", "Tennis", KHOGA_LOGO));
    } else if (slug === "volleyball") {
        items.push(lazy("phalang-volleyball", "Phá Làng TV • Bóng chuyền", "Bóng chuyền", PHALANG_LOGO));
        items.push(lazy("chuoichien-volleyball", "Chuối Chiên TV • Bóng chuyền", "Bóng chuyền", CHUOICHIEN_LOGO));
        items.push(lazy("colatv-volleyball", "Cola TV • Bóng chuyền", "Bóng chuyền", COLATV_LOGO));
        items.push(lazy("khoga-volleyball", "Khô Gà TV • Bóng chuyền", "Bóng chuyền", KHOGA_LOGO));
    } else if (slug === "pitsport") {
        var psLive = lazy("pitsport-live", "PitSport • LIVE NOW", "Đang phát", PITSPORT_LOGO);
        psLive.description = "Trực tiếp đa môn thể thao đang phát trên PitSport";
        items.push(psLive);
        var psUpcoming = lazy("pitsport-upcoming", "PitSport • UPCOMING LIVE", "Lịch sắp phát", PITSPORT_LOGO);
        psUpcoming.description = "Lịch trực tiếp các trận sắp phát trên PitSport";
        items.push(psUpcoming);
    } else if (slug === "strmfree") {
        var sfLive = lazy("strmfree-live", "StreamFree • LIVE", "Đang phát", STREAMFREE_LOGO);
        sfLive.description = "Trực tiếp NBA, NFL, UFC, bóng đá, F1... đang phát";
        items.push(sfLive);
        var sfAll = lazy("strmfree-all", "StreamFree • Tất cả", "Lịch & LIVE", STREAMFREE_LOGO);
        sfAll.description = "Toàn bộ trận đang và sắp phát trên StreamFree";
        items.push(sfAll);
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 20 }
    });
}

function staticColaFolders() {
    var items = [
        folder("colatv-football", "Cola TV • Bóng đá", "Bóng đá", COLATV_LOGO),
        folder("colatv-basketball", "Cola TV • Bóng rổ", "Bóng rổ", COLATV_LOGO),
        folder("colatv-tennis", "Cola TV • Tennis", "Tennis", COLATV_LOGO),
        folder("colatv-volleyball", "Cola TV • Bóng chuyền", "Bóng chuyền", COLATV_LOGO)
    ];
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 20 }
    });
}

function staticS8tvFolders() {
    var items = [
        folder("s8tv-football", "S8TV • Bóng đá", "Bóng đá", S8TV_LOGO)
    ];
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 20 }
    });
}

function staticSaoketvFolders() {
    var items = [
        folder("saoketv-football", "SaokeTV • Bóng đá", "Bóng đá", SAOKETV_LOGO)
    ];
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 20 }
    });
}

function parseD1List(html, apiUrl) {
    var data = safeJson(html, null);
    if (!data && typeof httpRequest === "function") {
        try {
            var res = httpRequest(apiUrl, {
                method: "GET",
                headers: { "User-Agent": UA }
            });
            if (res && res.isSuccessful) data = safeJson(res.body, null);
        } catch (e) {}
    }
    var list = isArray(data) ? data : (data && isArray(data.items) ? data.items : []);
    var baseItems = [];
    for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (!it) continue;
        var streams = normalizeStreams(it.streams);
        if (!streams.length) continue;
        var key = "d1:" + (it.id || it.match_key || hashKey(it.title || String(i)));
        baseItems.push({
            key: key,
            match_key: it.match_key || "",
            title: it.title || "Trực tiếp",
            thumb: it.thumb || "",
            streams: streams,
            page_url: baseUrl(it.page_url || ""),
            source: it.source || "",
            sport: it.sport || ""
        });
    }
    var base = {
        kind: "d1",
        source: "d1",
        sport: "",
        title: "Đang phát",
        logo: baseItems.length ? (baseItems[0].thumb || GAVANG_LOGO) : GAVANG_LOGO,
        items: baseItems
    };
    var items = [];
    for (var j = 0; j < baseItems.length; j++) {
        var m = baseItems[j];
        items.push({
            id: "vx-d1-" + hashKey(m.key),
            title: m.title,
            posterUrl: m.thumb || GAVANG_LOGO,
            description: "LIVE • " + (m.source || "VAX") + " • " + m.streams.length + " server",
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, m.key)
        });
    }
    if (!items.length) {
        var fallbacks = [
            function () { return safeJson(parsePitsportList("", "live", 1, "PitSport • LIVE NOW"), null); },
            function () { return safeJson(parseStrmfreeList("", "live", 1, "StreamFree • LIVE"), null); },
            function () { return safeJson(parsePitsportList("", "upcoming", 1, "PitSport • UPCOMING LIVE"), null); },
            function () { return safeJson(motomundoList(), null); }
        ];
        for (var fi = 0; fi < fallbacks.length; fi++) {
            try {
                var fb = fallbacks[fi]();
                if (fb && isArray(fb.items) && fb.items.length) {
                    return JSON.stringify(fb);
                }
            } catch (eFb) {}
        }
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 60 }
    });
}

function parseGavangList(html, sport) {
    var body = String(html || "");
    if ((!body || body.indexOf("match-card") < 0) && typeof httpRequest === "function") {
        var gavangDomains = [GAVANG_BASE];
        if (GAVANG_FALLBACK_BASE && gavangDomains.indexOf(GAVANG_FALLBACK_BASE) < 0) gavangDomains.push(GAVANG_FALLBACK_BASE);
        for (var gd = 0; gd < gavangDomains.length; gd++) {
            try {
                var res = httpRequest(gavangDomains[gd] + "/", {
                    method: "GET",
                    headers: { "User-Agent": UA },
                    timeout: 10000
                });
                if (res && res.isSuccessful && res.body && String(res.body).indexOf("match-card") >= 0) {
                    body = String(res.body);
                    GAVANG_BASE = gavangDomains[gd];
                    break;
                }
            } catch (e) {}
        }
    }
    html = body;
    var seen = {};
    var found = [];
    var re = /<a\s+href="(https?:\/\/[^"\/]+\/(truc-tiep|basketball)\/[^"]+)"[^>]*data-title="([^"]*)"/g;
    var m;
    while ((m = re.exec(html)) !== null) {
        found.push({ url: m[1], kind: m[2], title: decodeEntities(m[3]), index: m.index });
    }
    var matches = [];
    for (var i = 0; i < found.length; i++) {
        var it = found[i];
        if (sport === "football" && it.kind !== "truc-tiep") continue;
        if (sport === "basketball" && it.kind !== "basketball") continue;
        if (seen[it.url]) continue;

        var cardStart = html.lastIndexOf('class="match-card', it.index);
        var nextStart = html.indexOf('class="match-card', it.index);
        if (nextStart < 0) nextStart = Math.min(html.length, it.index + 9000);
        var block = html.substring(cardStart >= 0 ? cardStart : it.index, nextStart);

        if (!/bals-live-match/.test(block)) continue;
        seen[it.url] = true;

        var league = matchText(block, /<span[^>]*class="[^"]*bals-competition-name[^"]*"[^>]*>([\s\S]*?)<\/span>/);
        var poster = normalizeLink(firstTeamLogo(block)) || GAVANG_LOGO;
        var statusName = matchText(block, /<span[^>]*class="[^"]*bals-status-name[^"]*"[^>]*>([\s\S]*?)<\/span>/);
        var elapsed = matchText(block, /<span[^>]*class="[^"]*bals-elapsed-time[^"]*"[^>]*>([\s\S]*?)<\/span>/);
        var date = "";
        var dm = it.title.match(/ngày\s+(\d{1,2}\/\d{1,2}\/\d{4})/i);
        if (dm) date = dm[1];

        var liveMeta = statusName || "LIVE";
        if (elapsed && elapsed !== "-") liveMeta += " " + elapsed;
        var title = it.title.replace(/\s+lúc\s+\d{1,2}:\d{2}.*$/i, "");

        matches.push({
            key: it.url,
            url: it.url,
            title: title,
            thumb: poster,
            league: league || (it.kind === "basketball" ? "Bóng rổ" : "Bóng đá"),
            description: (league ? league : (it.kind === "basketball" ? "Bóng rổ" : "Bóng đá")) + " • " + liveMeta + (date ? " • " + date : ""),
            source: "gavang",
            sport: sport
        });
    }

    var folderTitle = sport === "basketball" ? "Gà Vàng TV • Bóng rổ" : "Gà Vàng TV • Bóng đá";
    var base = {
        kind: "folder",
        source: "gavang",
        sport: sport,
        title: folderTitle,
        logo: GAVANG_LOGO,
        items: matches.map(function (m) {
            return { url: m.url, title: m.title, thumb: m.thumb, league: m.league };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-gavang-" + hashKey(mm.url),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.url)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: 1, totalPages: 1, totalItems: items.length, itemsPerPage: 100 }
    });
}

function phalangMatchSlug(str) {
    var s = String(str || "").replace(/^\s+|\s+$/g, "").toLowerCase();
    var from = "àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđç·/_,:;";
    var to = "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyydc------";
    for (var i = 0; i < from.length; i++) {
        s = s.replace(new RegExp(from.charAt(i), "g"), to.charAt(i));
    }
    return s.replace(/[*+~.()'"!:@]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "");
}

function phalangWebUrl(it) {
    if (!it || !it.id) return PHALANG_REFERER;
    var pair = (it.team_1 || "") + "-vs-" + (it.team_2 || "");
    var slug = phalangMatchSlug(pair);
    var base = String(PHALANG_REFERER || "https://sv1.phalang.net/").replace(/\/+$/, "");
    return base + "/truc-tiep/" + (slug ? slug + "-" : "") + encodeURIComponent(String(it.id));
}

function parsePhalangList(sport, page, folderTitle) {
    var body = JSON.stringify({
        limit: 50,
        page: page || 1,
        order_asc: "start_date",
        queries: [{ field: "is_live", type: "equal", value: true }]
    });
    var res = httpRequest(PHALANG_API + "/matches/graph", {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            "Origin": PHALANG_BASE,
            "Referer": PHALANG_BASE + "/",
            "User-Agent": UA
        },
        body: body
    });
    var json = {};
    try {
        json = JSON.parse((res && res.body) || "{}");
    } catch (e) {
        json = {};
    }
    var list = json.data || json;
    if (!isArray(list) && list && isArray(list.data)) list = list.data;
    if (!isArray(list) && list && isArray(list.items)) list = list.items;
    if (!isArray(list)) list = [];
    var matches = [];
    for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (!it || !it.id) continue;
        if (sport && String(it.desc || "").toUpperCase().trim() !== sport) continue;
        var sourceLive = normalizeLink(decodeEntities(String(it.source_live || ""))).replace(/\\\//g, "/");
        if (!/^https?:\/\//i.test(sourceLive) && !it.live_integrated) continue;
        var title = it.title || ((it.team_1 || "") + " vs " + (it.team_2 || ""));
        var poster = normalizeLink(it.team_1_logo || it.team_2_logo || "") || PHALANG_LOGO;
        var time = formatPhalangTime(it.start_date);
        var apiUrl = PHALANG_API + "/match/" + encodeURIComponent(it.id) + "/live";
        var webUrl = phalangWebUrl(it);
        matches.push({
            key: "phalang:" + it.id,
            match_id: String(it.id),
            url: apiUrl,
            page_url: webUrl,
            api_url: apiUrl,
            source_live: sourceLive,
            live_integrated: !!it.live_integrated,
            title: title,
            thumb: poster,
            league: it.league || "",
            description: (it.league || "") + (time ? " • " + time : "") + (it.is_live ? " • LIVE" : ""),
            source: "phalang",
            sport: String(sport || "").toLowerCase()
        });
    }
    var integratedMatches = [];
    for (var im = 0; im < matches.length; im++) {
        if (matches[im].live_integrated) integratedMatches.push(matches[im]);
    }
    if (integratedMatches.length) matches = integratedMatches;
    var folderName = folderTitle || "Phá Làng TV";
    var base = {
        kind: "folder",
        source: "phalang",
        sport: String(sport || "").toLowerCase(),
        title: folderName,
        logo: PHALANG_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                url: m.url,
                page_url: m.page_url,
                api_url: m.api_url,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                source_live: m.source_live
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-phalang-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    var total = parseInt(json.total, 10) || items.length;
    var totalPages = Math.ceil(total / 50) || 1;
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: totalPages, totalItems: total, itemsPerPage: 50 }
    });
}

function parseChuoichienList(sport, page, folderTitle) {
    var apiUrl = CHUOICHIEN_API + "/matches?type=live&page=" + (page || 1) + "&limit=100";
    var res = httpRequest(apiUrl, {
        method: "GET",
        headers: {
            "Origin": CHUOICHIEN_BASE,
            "Referer": CHUOICHIEN_BASE + "/",
            "User-Agent": UA
        }
    });
    var json = safeJson((res && res.body) || "", {}) || {};
    var list = isArray(json.matches) ? json.matches : [];
    var streamHeaders = mediaHeaders(CHUOICHIEN_PLAYER_BASE + "/");
    var matches = [];

    for (var i = 0; i < list.length; i++) {
        var m = list[i];
        if (!m) continue;
        if (sport && String(m.sport || "").toLowerCase() !== sport) continue;

        var seenUrl = {};
        var groups = [];
        if (isArray(m.blvs)) groups = groups.concat(m.blvs);
        if (isArray(m.blvs_bonglau)) groups = groups.concat(m.blvs_bonglau);
        if (isArray(m.blvs_nguoitho)) groups = groups.concat(m.blvs_nguoitho);

        var streams = [];
        for (var g = 0; g < groups.length; g++) {
            var blv = groups[g];
            var rawStreams = blv && isArray(blv.streams) ? blv.streams : [];
            for (var s = 0; s < rawStreams.length; s++) {
                var st = rawStreams[s];
                var u = normalizeLink(String((st && (st.streamUrl || st.url)) || ""));
                if (!/^https?:\/\//i.test(u) || seenUrl[u]) continue;
                seenUrl[u] = true;
                streams.push({
                    url: u,
                    label: String((st && st.label) || ""),
                    headers: streamHeaders
                });
            }
        }
        if (!streams.length) continue;

        var home = m.teams && m.teams.home ? m.teams.home : null;
        var away = m.teams && m.teams.away ? m.teams.away : null;
        var league = m.league ? (m.league.name || "") : "";
        var title = "";
        if (home && away && (home.name || away.name)) {
            title = (home.name || "Đội nhà") + " vs " + (away.name || "Đội khách");
        } else {
            title = league || "Trực tiếp Chuối Chiên TV";
        }
        var thumb = normalizeLink((home && home.logo) || (away && away.logo) || (m.league && m.league.logo) || "") || CHUOICHIEN_LOGO;
        var time = formatPhalangTime(m.matchTime);
        var status = m.status ? String(m.status).toUpperCase() : "LIVE";
        var pageUrl = CHUOICHIEN_BASE + "/live/" + encodeURIComponent(String(m.externalId || m._id || ""));
        var key = "chuoichien:" + String(m._id || m.externalId || title);

        matches.push({
            key: key,
            title: title,
            thumb: thumb,
            league: league,
            streams: streams,
            page_url: pageUrl,
            source: "chuoichien",
            sport: sport || String(m.sport || "").toLowerCase(),
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + status + " • " + streams.length + " server"
        });
    }

    var base = {
        kind: "folder",
        source: "chuoichien",
        sport: sport,
        title: folderTitle || "Chuối Chiên TV",
        logo: CHUOICHIEN_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                streams: m.streams,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-chuoichien-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    var pg = json.pagination || {};
    var total = parseInt(pg.total, 10) || items.length;
    var totalPages = parseInt(pg.totalPages, 10) || Math.ceil(total / 100) || 1;
    var currentPage = parseInt(pg.page, 10) || page || 1;
    return JSON.stringify({
        items: items,
        pagination: { currentPage: currentPage, totalPages: totalPages, totalItems: total, itemsPerPage: 100 }
    });
}

function colatvSportId(sport) {
    if (sport === "basketball") return 2;
    if (sport === "tennis") return 3;
    if (sport === "volleyball") return 4;
    return 1;
}

function colatvHost() {
    return String(COLATV_BASE || "").replace(/^https?:\/\//i, "").replace(/\/.*$/, "");
}

function formatUnixTime(sec) {
    var n = parseInt(sec, 10) || 0;
    if (!n) return "";
    var d = new Date(n * 1000);
    if (isNaN(d.getTime())) return "";
    return pad2(d.getHours()) + ":" + pad2(d.getMinutes()) + " " + pad2(d.getDate()) + "/" + pad2(d.getMonth() + 1);
}

function colatvAddStream(out, seen, u) {
    u = normalizeLink(decodeEntities(String(u || "")).replace(/\\\//g, "/"));
    if (!/^https?:\/\//i.test(u)) return;
    if (!/\.m3u8(\?|$)/i.test(u)) return;
    if (seen[u]) return;
    seen[u] = 1;
    out.push(u);
}

function colatvFetchMatches() {
    if (typeof httpRequest !== "function") return null;
    var bases = [COLATV_API, COLATV_API_FALLBACK];
    for (var i = 0; i < bases.length; i++) {
        try {
            var res = httpRequest(bases[i] + "/api/matches?t=" + Date.now(), {
                method: "GET",
                headers: {
                    "X-Domain": colatvHost(),
                    "Referer": COLATV_BASE + "/",
                    "User-Agent": UA
                },
                timeout: 8000
            });
            if (!res || !res.isSuccessful) continue;
            var json = safeJson(res.body || "", null);
            if (json && json.code === "0000" && json.data) return json;
        } catch (e) {}
    }
    return null;
}

function parseColatvList(html, sport, page, folderTitle) {
    var json = safeJson(html, null);
    if (!json || json.code !== "0000" || !json.data) json = colatvFetchMatches();
    var data = (json && json.data) || {};
    var sid = colatvSportId(sport);
    var streamHeaders = mediaHeaders(COLATV_BASE + "/");
    var matches = [];

    for (var slug in data) {
        if (!Object.prototype.hasOwnProperty.call(data, slug)) continue;
        var m = data[slug];
        if (!m) continue;
        var msid = parseInt(m.sportId || m.sport_id, 10) || 0;
        if (msid !== sid) continue;
        var status = parseInt(m.matchStatus || m.match_status, 10) || 0;
        if (status === 3 || status === 8) continue;

        var urls = [];
        var seen = {};
        colatvAddStream(urls, seen, m.videoUrl || m.video_url || m.playStreamAddress2 || m.play_stream_address2);
        var anchors = isArray(m.anchorAppointmentVoList) ? m.anchorAppointmentVoList : [];
        for (var a = 0; a < anchors.length; a++) {
            var anchor = anchors[a] || {};
            colatvAddStream(urls, seen, anchor.playStreamAddress2 || anchor.play_stream_address2);
            var servers = isArray(anchor.servers) ? anchor.servers : [];
            for (var s = 0; s < servers.length; s++) colatvAddStream(urls, seen, servers[s]);
        }
        var topServers = isArray(m.servers) ? m.servers : [];
        for (var t = 0; t < topServers.length; t++) colatvAddStream(urls, seen, topServers[t]);
        if (!urls.length) continue;

        var home = m.homeTeamName || (m.home_team && m.home_team.name) || "";
        var away = m.awayTeamName || (m.away_team && m.away_team.name) || "";
        var league = m.competitionName || (m.competition && m.competition.name) || "";
        var title = home && away ? home + " vs " + away : (league || "Trực tiếp Cola TV");
        var thumb = normalizeLink(m.homeTeamLogo || m.awayTeamLogo || m.competitionLogo || "") || COLATV_LOGO;
        var start = parseInt(m.matchTime || m.match_time, 10) || 0;
        var time = formatUnixTime(start);
        var live = status === 2 || String(m.match_status || "").toLowerCase() === "live";
        if (!live) continue;
        var pageUrl = COLATV_BASE + "/truc-tiep/" + encodeURIComponent(slug);
        var key = "colatv:" + String(m.matchId || m.match_id || slug);
        var streams = [];
        for (var u = 0; u < urls.length; u++) {
            streams.push(urls[u]);
        }
        matches.push({
            key: key,
            match_key: slug,
            title: title,
            thumb: thumb,
            league: league,
            streams: streams,
            page_url: pageUrl,
            source: "colatv",
            sport: sport,
            start: start,
            live: live,
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + (live ? "LIVE" : "Sắp diễn ra") + " • " + streams.length + " server"
        });
    }

    matches.sort(function (a, b) {
        if (a.live !== b.live) return a.live ? -1 : 1;
        return (a.start || 0) - (b.start || 0);
    });

    var base = {
        kind: "folder",
        source: "colatv",
        sport: sport,
        title: folderTitle || "Cola TV",
        logo: COLATV_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_key: m.match_key,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                streams: m.streams,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: m.live
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-colatv-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: mm.live ? "LIVE" : "Sắp diễn ra",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: 1, totalItems: items.length, itemsPerPage: items.length || 20 }
    });
}

function s8tvUnixTime(value) {
    var m = String(value || "").match(/(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2}))?/);
    if (!m) return 0;
    return Math.floor(Date.UTC(parseInt(m[1], 10), parseInt(m[2], 10) - 1, parseInt(m[3], 10), parseInt(m[4], 10) - 7, parseInt(m[5], 10), parseInt(m[6] || "0", 10)) / 1000);
}

function s8tvFixtureStreams(fixture) {
    var out = [];
    var seen = {};
    if (!fixture) return out;
    var headers = mediaHeaders(S8TV_BASE + "/");
    var lists = [fixture.streams, fixture.OBS_stream_key];
    for (var i = 0; i < lists.length; i++) {
        var list = isArray(lists[i]) ? lists[i] : [];
        for (var j = 0; j < list.length; j++) {
            var s = list[j] || {};
            if (s.is_active === false) continue;
            var u = normalizeLink(decodeEntities(String(s.link_m3u8 || s.linkM3u8 || s.m3u8 || ""))).replace(/\\\//g, "/");
            if (!/^https?:\/\//i.test(u) || !/\.m3u8(\?|$)/i.test(u)) continue;
            if (seen[u]) continue;
            seen[u] = 1;
            out.push({ url: u, headers: headers, server: out.length + 1 });
        }
    }
    return out;
}

function s8tvFetchFixture(id) {
    if (!id || typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(S8TV_API + "/fixture/" + encodeURIComponent(id) + "?t=" + Date.now(), {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": S8TV_BASE + "/",
                "Origin": S8TV_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return null;
        var json = safeJson(res.body || "", null);
        return json && json.data ? json.data : null;
    } catch (e) {}
    return null;
}

function s8tvFetchHomeLive() {
    if (typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(S8TV_API + "/home-live?t=" + Date.now(), {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": S8TV_BASE + "/",
                "Origin": S8TV_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return null;
        var json = safeJson(res.body || "", null);
        return json && json.data ? json.data : null;
    } catch (e) {}
    return null;
}

function parseS8tvList(html, page, folderTitle) {
    var json = safeJson(html, null);
    var data = json && json.data;
    if (!isArray(data)) return emptyList();
    var now = Math.floor(Date.now() / 1000);
    var matches = [];

    for (var i = 0; i < data.length; i++) {
        var f = data[i] || {};
        if (!f.id || f.is_active === false) continue;
        var left = f.left_club || {};
        var right = f.right_club || {};
        var comp = f.competition || {};
        var title = f.title || ((left.name || "") && (right.name || "") ? left.name + " vs " + right.name : "Trực tiếp S8TV");
        var league = comp.name || "";
        var thumb = normalizeLink(f.thumbnail_url || left.avatar_url || right.avatar_url || comp.avatar_url || "") || S8TV_LOGO;
        var start = s8tvUnixTime(f.time);
        var live = f.time_type === "truc_tiep" || (start > 0 && now >= start && now - start < 14400);
        if (!live) continue;
        var streams = s8tvFixtureStreams(f);
        var streamKey = "";
        var raw = isArray(f.streams) ? f.streams : (isArray(f.OBS_stream_key) ? f.OBS_stream_key : []);
        for (var k = 0; k < raw.length; k++) {
            if (raw[k] && raw[k].is_active !== false && raw[k].stream_key) {
                streamKey = String(raw[k].stream_key);
                break;
            }
        }
        if (!streamKey) streamKey = "fixture-" + String(f.id);
        var pageUrl = S8TV_BASE + "/s8-live/" + encodeURIComponent(String(f.id)) + "/" + encodeURIComponent(streamKey) + "/";
        var time = formatUnixTime(start);
        var key = "s8tv:" + String(f.id);
        matches.push({
            key: key,
            match_key: String(f.id),
            fixture_id: String(f.id),
            stream_key: streamKey,
            title: title,
            thumb: thumb,
            league: league,
            streams: streams,
            page_url: pageUrl,
            source: "s8tv",
            sport: "football",
            start: start,
            live: live,
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + (live ? "LIVE" : "Sắp diễn ra")
        });
    }

    matches.sort(function (a, b) {
        if (a.live !== b.live) return a.live ? -1 : 1;
        return (a.start || 0) - (b.start || 0);
    });

    var base = {
        kind: "folder",
        source: "s8tv",
        sport: "football",
        title: folderTitle || "S8TV • Bóng đá",
        logo: S8TV_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_key: m.match_key,
                fixture_id: m.fixture_id,
                stream_key: m.stream_key,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                streams: m.streams,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: m.live
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-s8tv-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: mm.live ? "LIVE" : "Sắp diễn ra",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: 1, totalItems: items.length, itemsPerPage: items.length || 20 }
    });
}

function saoketvDate(offset) {
    var d = new Date(Date.now() + (parseInt(offset, 10) || 0) * 86400000 + 7 * 3600000);
    return d.toISOString().slice(0, 10);
}

function saoketvListUrl(page) {
    var from = saoketvDate(-1) + "T00:00:00+07:00";
    var to = saoketvDate(2) + "T23:59:59+07:00";
    var parts = [
        "vx_slug=saoketv-football",
        "lang=vi",
        "page=" + (parseInt(page, 10) || 1),
        "limit=50",
        "returnList=info",
        "returnList=livestreams",
        "isIncludedRelation=true",
        "sortMatchTime=asc",
        "statuses=LIVE",
        "statuses=UPCOMING",
        "livestreamsStatuses=LIVE",
        "livestreamsStatuses=UPCOMING",
        "fromDate=" + encodeURIComponent(from),
        "toDate=" + encodeURIComponent(to),
        "t=" + Date.now()
    ];
    return SAOKETV_API + "/matches/?" + parts.join("&");
}

function saoketvIndex(relation, key) {
    var out = {};
    var list = relation && isArray(relation[key]) ? relation[key] : [];
    for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (it && it.id !== undefined && it.id !== null) out[String(it.id)] = it;
    }
    return out;
}

function saoketvUnixTime(value) {
    var t = Date.parse(String(value || ""));
    return isNaN(t) ? 0 : Math.floor(t / 1000);
}

function saoketvStatusLive(status) {
    return status === 1 || status === 2 || status === 3 || status === 4 || status === 5 || status === -13;
}

function saoketvStreams(livestreams) {
    var out = [];
    var seen = {};
    var headers = mediaHeaders(SAOKETV_LIVE_BASE + "/");
    var links = livestreams && isArray(livestreams.links) ? livestreams.links : [];
    for (var i = 0; i < links.length; i++) {
        var l = links[i] || {};
        if (l.isStreaming === false) continue;
        var u = normalizeLink(decodeEntities(String(l.url || l.linkHls || ""))).replace(/\\\//g, "/");
        if (!/^https?:\/\//i.test(u)) continue;
        if (seen[u]) continue;
        seen[u] = 1;
        out.push({
            url: u,
            headers: headers,
            server: out.length + 1,
            source: "saoketv"
        });
    }
    return out;
}

function saoketvNormalizeMatch(match, relation) {
    if (!match || !match.info) return null;
    var info = match.info;
    var teams = saoketvIndex(relation, "teams");
    var comps = saoketvIndex(relation, "competitions");
    var home = teams[String(info.homeTeamId || "")] || {};
    var away = teams[String(info.awayTeamId || "")] || {};
    var comp = comps[String(info.competitionId || "")] || {};
    var id = String(match.id || info.id || "");
    if (!id) return null;
    var streams = saoketvStreams(match.livestreams);
    if (!streams.length) return null;
    var status = parseInt(info.statusId, 10);
    if (isNaN(status)) status = 0;
    var live = saoketvStatusLive(status);
    if (!live) return null;
    var start = saoketvUnixTime(info.matchTime);
    var title = (home.name && away.name) ? home.name + " vs " + away.name : (comp.name || "Trực tiếp SaokeTV");
    var thumb = normalizeLink(home.logo || away.logo || comp.logo || "") || SAOKETV_LOGO;
    var pageUrl = SAOKETV_LIVE_BASE + "/truc-tiep/" + encodeURIComponent(id);
    var time = formatUnixTime(start);
    return {
        key: "saoketv:" + id,
        match_key: id,
        match_id: id,
        title: title,
        thumb: thumb,
        league: comp.name || "",
        streams: streams,
        page_url: pageUrl,
        source: "saoketv",
        sport: "football",
        start: start,
        live: live,
        description: (comp.name ? comp.name + " • " : "") + (time ? time + " • " : "") + (live ? "LIVE" : "Sắp diễn ra") + " • " + streams.length + " server"
    };
}

function parseSaoketvList(html, page, folderTitle) {
    var json = safeJson(html, null);
    var data = json && json.data;
    if (!data) return emptyList();
    var list = isArray(data.matches) ? data.matches : [];
    var matches = [];
    for (var i = 0; i < list.length; i++) {
        var m = saoketvNormalizeMatch(list[i], data.relation || {});
        if (m) matches.push(m);
    }
    matches.sort(function (a, b) {
        if (a.live !== b.live) return a.live ? -1 : 1;
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "saoketv",
        sport: "football",
        title: folderTitle || "SaokeTV • Bóng đá",
        logo: SAOKETV_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_key: m.match_key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                streams: m.streams,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: m.live
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-saoketv-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: mm.live ? "LIVE" : "Sắp diễn ra",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    var total = parseInt(data.total, 10) || matches.length;
    return JSON.stringify({
        items: items,
        pagination: {
            currentPage: page || 1,
            totalPages: Math.max(1, Math.ceil(total / 50)),
            totalItems: total,
            itemsPerPage: 50
        }
    });
}

function saoketvFetchMatch(id) {
    if (!id || typeof httpRequest !== "function") return null;
    try {
        var url = SAOKETV_API + "/matches/" + encodeURIComponent(id) + "/?lang=vi&companyIds=2&returnList=info&returnList=livestreams&isIncludedRelation=true&t=" + Date.now();
        var res = httpRequest(url, {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": SAOKETV_LIVE_BASE + "/",
                "Origin": SAOKETV_LIVE_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return null;
        var json = safeJson(res.body || "", null);
        var data = json && json.data;
        if (!data) return null;
        var match = data.match && typeof data.match === "object" ? data.match : data;
        return saoketvNormalizeMatch(match, data.relation || {});
    } catch (e) {}
    return null;
}

function giovangSlug(str) {
    var s = String(str || "").replace(/^\s+|\s+$/g, "").toLowerCase();
    var from = "àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđç·/_,:;";
    var to = "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyydc------";
    for (var i = 0; i < from.length; i++) {
        s = s.replace(new RegExp(from.charAt(i), "g"), to.charAt(i));
    }
    return s.replace(/[^a-z0-9 -]/g, "").replace(/\s+/g, "-").replace(/-+/g, "-");
}

function giovangDetailUrl(item) {
    if (!item || !item.id) return "";
    var home = item.teams && item.teams.home ? item.teams.home.name : "";
    var away = item.teams && item.teams.away ? item.teams.away.name : "";
    var dayMonth = item.day_month || String(item.date || "").replace(/-/g, "/");
    var label = "truc tiep " + (home || "truc tiep") + " vs " + (away || "giovang") + "-" + dayMonth + "-" + "-" + item.id;
    return GIOVANG_BASE + "/" + giovangSlug(label) + "/";
}

function giovangStatusLive(item) {
    var code = String((item && item.status_code) || "").toUpperCase();
    return !!(item && (item.is_live === true || code === "LIVE" || code === "HT" || code === "PEN" || code === "ET"));
}

function giovangFetchLive() {
    if (typeof httpRequest !== "function") return [];
    try {
        var res = httpRequest(GIOVANG_LIVE_JSON + "?t=" + Date.now(), {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": GIOVANG_BASE + "/",
                "Origin": GIOVANG_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return [];
        var json = safeJson(res.body || "", null);
        return json && isArray(json.response) ? json.response : [];
    } catch (e) {}
    return [];
}

function giovangNormalizeMatch(item, sport) {
    if (!item || !item.id) return null;
    var code = String(item.status_code || "").toUpperCase();
    if (code === "FT") return null;
    var home = item.teams && item.teams.home ? item.teams.home : {};
    var away = item.teams && item.teams.away ? item.teams.away : {};
    var league = item.league || {};
    var title = (home.name && away.name) ? home.name + " vs " + away.name : (league.title || "Trực tiếp Giovang");
    var thumb = normalizeLink(home.logo || away.logo || league.icon || "") || GIOVANG_LOGO;
    var start = parseInt(item.time_start, 10) || 0;
    var live = giovangStatusLive(item);
    if (!live) return null;
    var time = formatUnixTime(start);
    var pageUrl = giovangDetailUrl(item);
    return {
        key: "giovang:" + String(item.id),
        match_id: String(item.id),
        title: title,
        thumb: thumb,
        league: league.title || "",
        page_url: pageUrl,
        source: "giovang",
        sport: sport,
        start: start,
        live: live,
        description: (league.title ? league.title + " • " : "") + (time ? time + " • " : "") + (live ? "LIVE" : "Sắp diễn ra")
    };
}

function parseGiovangList(html, sport, page, folderTitle) {
    var json = safeJson(html, null);
    var list = json && isArray(json.response) ? json.response.slice() : [];
    var liveList = giovangFetchLive();
    if (liveList.length) list = list.concat(liveList);
    var at = {};
    var matches = [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item || !item.id) continue;
        var type = String(item.type || "").toLowerCase();
        if (sport && type !== sport) continue;
        var id = String(item.id);
        if (at[id] !== undefined) {
            if (giovangStatusLive(item)) {
                var fresh = giovangNormalizeMatch(item, sport);
                if (fresh) matches[at[id]] = fresh;
            }
            continue;
        }
        var m = giovangNormalizeMatch(item, sport);
        if (!m) continue;
        at[id] = matches.length;
        matches.push(m);
    }
    matches.sort(function (a, b) {
        if (a.live !== b.live) return a.live ? -1 : 1;
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "giovang",
        sport: sport,
        title: folderTitle || "Giovang",
        logo: GIOVANG_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: m.live
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-giovang-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: mm.live ? "LIVE" : "Sắp diễn ra",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: 1, totalItems: items.length, itemsPerPage: items.length || 20 }
    });
}

function giovangFetchFixtureStreams(matchId, pageUrl) {
    var id = String(matchId || "").trim();
    if (!id && pageUrl) {
        var pm = String(pageUrl).replace(/\/+$/, "").match(/-([a-z0-9]+)$/i);
        if (pm) id = pm[1];
    }
    if (!id || typeof httpRequest !== "function") return [];
    try {
        var res = httpRequest(GIOVANG_API + "/api/fixtures/" + encodeURIComponent(id) + "?t=" + Date.now(), {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": pageUrl || (GIOVANG_BASE + "/"),
                "Origin": GIOVANG_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return [];
        var json = safeJson(res.body || "", null);
        var resp = json && json.response ? json.response : null;
        if (!resp) return [];
        var blvs = isArray(resp.blv) ? resp.blv : [];
        var out = [];
        var seen = {};
        var headers = mediaHeaders(pageUrl || (GIOVANG_BASE + "/"));
        for (var i = 0; i < blvs.length; i++) {
            var b = blvs[i] || {};
            var links = [b.mobile_stream_url, b.pc_stream_url, b.link_stream_hd, b.link_stream_sd];
            for (var k = 0; k < links.length; k++) {
                var u = normalizeLink(decodeEntities(String(links[k] || ""))).replace(/\\\//g, "/");
                if (!isDirectMedia(u) || seen[u]) continue;
                seen[u] = 1;
                out.push({ url: u, headers: headers, server: out.length + 1, source: "giovang" });
            }
        }
        return out;
    } catch (e) {}
    return [];
}

function giovangFetchStreams(pageUrl, matchId) {
    var apiStreams = giovangFetchFixtureStreams(matchId, pageUrl);
    var url = normalizeLink(pageUrl);
    if (!url || typeof httpRequest !== "function") return apiStreams;
    try {
        var res = httpRequest(url, {
            method: "GET",
            headers: {
                "Accept": "text/html,application/xhtml+xml",
                "Referer": GIOVANG_BASE + "/",
                "User-Agent": UA
            },
            timeout: 10000
        });
        if (!res || !res.isSuccessful) return apiStreams;
        var html = String(res.body || "");
        var out = apiStreams.slice();
        var seen = {};
        for (var s0 = 0; s0 < out.length; s0++) seen[out[s0].url] = 1;
        var headers = mediaHeaders(url || (GIOVANG_BASE + "/"));
        var attr = html.match(/data-blv=(['"])([\s\S]*?)\1/);
        var blvs = attr ? safeJson(decodeEntities(attr[2]), []) : [];
        if (!isArray(blvs)) blvs = [];
        for (var i = 0; i < blvs.length; i++) {
            var b = blvs[i] || {};
            var links = [b.mobile_stream_url, b.pc_stream_url, b.link_stream_hd, b.link_stream_sd];
            for (var k = 0; k < links.length; k++) {
                var u = normalizeLink(decodeEntities(String(links[k] || ""))).replace(/\\\//g, "/");
                if (!isDirectMedia(u) || seen[u]) continue;
                seen[u] = 1;
                out.push({ url: u, headers: headers, server: out.length + 1, source: "giovang" });
            }
        }
        if (!out.length) {
            var re = /https?:\\?\/\\?\/[^"'\s<>]+?\.m3u8(?:\?[^"'\s<>]*)?/gi;
            var m;
            while ((m = re.exec(html)) !== null) {
                var link = normalizeLink(decodeEntities(m[0])).replace(/\\\//g, "/");
                if (!isDirectMedia(link) || seen[link]) continue;
                seen[link] = 1;
                out.push({ url: link, headers: headers, server: out.length + 1, source: "giovang" });
            }
        }
        return out;
    } catch (e) {}
    return apiStreams;
}

function playGiovang(p, n) {
    var streams = normalizeStreams(p.streams);
    var pageUrl = String(p.page_url || "");
    var matchId = String(p.match_id || "");
    if (pageUrl || matchId) {
        var fetched = giovangFetchStreams(pageUrl, matchId);
        if (fetched.length) streams = fetched;
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = pageUrl || (GIOVANG_BASE + "/");
    var alive = probeCached("giovang|" + (matchId || pageUrl) + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("giovang", p.sport || "", pageUrl || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function khogaSportId(sport) {
    if (sport === "volleyball") return 2;
    if (sport === "basketball") return 3;
    if (sport === "tennis") return 4;
    return 1;
}

function khogaListUrl(sport, page) {
    return KHOGA_API + "/matches/?status=live&page_size=100&page=" + (parseInt(page, 10) || 1) + "&site=khoga&sport=" + khogaSportId(sport) + "&vx_slug=khoga-" + encodeURIComponent(sport) + "&t=" + Date.now();
}

function khogaAddStream(out, seen, value, headers) {
    var u = normalizeLink(decodeEntities(String(value || ""))).replace(/\\\//g, "/");
    if (!/^https?:\/\//i.test(u) || !/\.(m3u8|m3u9|mpd|mp4)(\?|$)/i.test(u)) return;
    if (u.toLowerCase().indexOf("phaohoa") >= 0 || seen[u]) return;
    seen[u] = 1;
    out.push({ url: u, headers: headers, server: out.length + 1, source: "khoga" });
}

function khogaStreams(match) {
    var out = [];
    var seen = {};
    if (!match) return out;
    var headers = mediaHeaders(KHOGA_BASE + "/");
    khogaAddStream(out, seen, match.primary_stream_url, headers);
    khogaAddStream(out, seen, match.backup_stream_url, headers);
    khogaAddStream(out, seen, match.stream_url, headers);
    var lists = [match.commentator_streams, match.commentators];
    for (var i = 0; i < lists.length; i++) {
        var list = isArray(lists[i]) ? lists[i] : [];
        for (var j = 0; j < list.length; j++) {
            var c = list[j] || {};
            var nested = c.commentator || {};
            khogaAddStream(out, seen, c.stream_url || nested.stream_url, headers);
            khogaAddStream(out, seen, c.backup_stream_url || nested.backup_stream_url, headers);
            khogaAddStream(out, seen, c.flv_stream_url || nested.flv_stream_url, headers);
        }
    }
    return out;
}

function khogaNormalizeMatch(match, sport) {
    if (!match || !match.id) return null;
    var status = String(match.status || "").toLowerCase();
    if (status !== "live" && match.is_live !== true) return null;
    var streams = khogaStreams(match);
    if (!streams.length) return null;
    var home = match.home_team || {};
    var away = match.away_team || {};
    var homeName = match.home_team_name || home.name || "";
    var awayName = match.away_team_name || away.name || "";
    var league = match.tournament_name || (match.tournament && match.tournament.name) || "";
    var title = homeName && awayName ? homeName + " vs " + awayName : (league || "Trực tiếp Khô Gà TV");
    var thumb = normalizeLink(match.thumbnail || match.home_team_logo || home.logo || match.away_team_logo || away.logo || "") || KHOGA_LOGO;
    var start = Date.parse(String(match.start_time || "")) || 0;
    if (start) start = Math.floor(start / 1000);
    var time = formatUnixTime(start);
    var pageUrl = KHOGA_BASE + "/truc-tiep/" + encodeURIComponent(String(match.slug || match.id));
    return {
        key: "khoga:" + String(match.id),
        match_id: String(match.id),
        title: title,
        thumb: thumb,
        league: league,
        streams: streams,
        page_url: pageUrl,
        source: "khoga",
        sport: sport || String(match.sport_slug || "").toLowerCase(),
        start: start,
        live: true,
        description: (league ? league + " • " : "") + (time ? time + " • " : "") + "LIVE • " + streams.length + " server"
    };
}

function parseKhogaList(html, sport, page, folderTitle) {
    var json = safeJson(html, null);
    var list = json && (isArray(json.results) ? json.results : (isArray(json) ? json : []));
    if (!isArray(list)) list = [];
    var matches = [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item) continue;
        if (sport && String(item.sport_slug || "").toLowerCase() !== sport) continue;
        var m = khogaNormalizeMatch(item, sport);
        if (m) matches.push(m);
    }
    matches.sort(function (a, b) {
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "khoga",
        sport: sport,
        title: folderTitle || "Khô Gà TV",
        logo: KHOGA_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                streams: m.streams,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: true
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-khoga-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: 1, totalItems: items.length, itemsPerPage: items.length || 20 }
    });
}

function khogaFetchMatch(id) {
    if (!id || typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(KHOGA_API + "/matches/" + encodeURIComponent(id) + "/?site=khoga&t=" + Date.now(), {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Referer": KHOGA_BASE + "/",
                "Origin": KHOGA_BASE,
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return null;
        var json = safeJson(res.body || "", null);
        if (!json) return null;
        return khogaNormalizeMatch(json.data || json, "");
    } catch (e) {}
    return null;
}

function playKhoga(p, n) {
    var streams = normalizeStreams(p.streams);
    var matchId = String(p.match_id || "").trim();
    if (!streams.length && matchId) {
        var fresh = khogaFetchMatch(matchId);
        if (fresh && fresh.streams && fresh.streams.length) streams = normalizeStreams(fresh.streams);
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (KHOGA_BASE + "/");
    var alive = probeCached("khoga|" + matchId + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("khoga", p.sport || "", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function sutbongSportId(sport) {
    return sport === "basketball" ? 2 : 1;
}

function sutbongLogo(value, sport) {
    var v = String(value || "").trim();
    if (!v) return SUTBONG_LOGO;
    if (/^(?:https?:)?\/\//i.test(v)) return normalizeLink(v);
    if (v.charAt(0) === "/") return SUTBONG_BASE + v;
    var base = sport === "basketball" ? "https://img.sportbo.live/basketball/team/" : "https://img.sportbo.live/livescore-img/team/";
    return base + v.replace(/^\/+/, "").replace(/^team\//i, "");
}

function sutbongMatches(html) {
    var m = String(html || "").match(/<script[^>]*id=["']matches-data["'][^>]*>([\s\S]*?)<\/script>/i);
    if (!m) return [];
    var list = safeJson(m[1], []);
    return isArray(list) ? list : [];
}

function parseSutbongList(html, sport, page, folderTitle) {
    var list = sutbongMatches(html);
    var sportId = sutbongSportId(sport);
    var matches = [];
    var seen = {};
    var rooms = sutbongRooms();
    var roomIds = {};
    for (var ri = 0; ri < rooms.length; ri++) {
        if (rooms[ri] && rooms[ri].id) roomIds[String(rooms[ri].id)] = 1;
    }
    for (var i = 0; i < list.length; i++) {
        var item = list[i];
        if (!item) continue;
        if (Number(item.sport_id) !== sportId) continue;
        if (Number(item.is_live) !== 1 || Number(item.is_finished) === 1) continue;
        var id = String(item.id || item.postid || "");
        if (!id) continue;
        var home = String(item.home_name || "");
        var away = String(item.away_name || "");
        var md = item.match_data || {};
        var league = String(md.competition_vi || md.competition_full || "");
        var start = parseInt(item.time, 10) || 0;
        var dedupe = home + "|" + away + "|" + start;
        if (seen[dedupe]) continue;
        if (rooms.length) {
            var anchors = md.anchors || [];
            var hasRoom = false;
            for (var ai = 0; ai < anchors.length; ai++) {
                var aid = String((anchors[ai] && (anchors[ai].uid || anchors[ai].roomNum)) || "");
                if (roomIds[aid]) { hasRoom = true; break; }
            }
            if (!hasRoom) continue;
        }
        seen[dedupe] = 1;
        var pageUrl = SUTBONG_BASE + "/truc-tiep/" + encodeURIComponent(String(item.post_name || id)) + "/";
        var title = home && away ? home + " vs " + away : (league || "Trực tiếp Sút Bóng TV");
        var thumb = sutbongLogo(item.home_logo || item.away_logo || "", sport);
        var time = formatUnixTime(start);
        matches.push({
            key: "sutbong:" + id,
            match_id: id,
            post_id: String(item.postid || id),
            title: title,
            thumb: thumb,
            league: league,
            page_url: pageUrl,
            sport: sport,
            start: start,
            live: true,
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + "LIVE"
        });
    }
    matches.sort(function (a, b) {
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "sutbong",
        sport: sport,
        title: folderTitle || "Sút Bóng TV",
        logo: SUTBONG_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                post_id: m.post_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                page_url: m.page_url,
                source: m.source || "sutbong",
                sport: m.sport,
                start: m.start,
                live: true
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-sutbong-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: page || 1, totalPages: 1, totalItems: items.length, itemsPerPage: items.length || 20 }
    });
}

function sutbongFetchDetail(pageUrl) {
    var url = normalizeLink(pageUrl);
    if (!url || typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(url, {
            method: "GET",
            headers: {
                "Accept": "text/html,application/xhtml+xml",
                "Referer": SUTBONG_BASE + "/",
                "User-Agent": UA
            },
            timeout: 8000
        });
        if (!res || !res.isSuccessful) return null;
        var html = String(res.body || "");
        var sm = html.match(/window\.streamData\s*=\s*(\{[\s\S]*?\})\s*;/);
        var sd = sm ? safeJson(sm[1], null) : null;
        var anchors = sd && isArray(sd.anchors) ? sd.anchors : [];
        var defaultUid = (html.match(/var\s+uid_s\s*=\s*['"]([^'"]+)['"]/) || [])[1] || "";
        if (!anchors.length && defaultUid) anchors = [{ uid: defaultUid, nickName: "BLV VIP" }];
        var postId = (html.match(/var\s+postId\s*=\s*(\d+)/) || [])[1] || (html.match(/data-post=["'](\d+)["']/) || [])[1] || "";
        return {
            anchors: anchors,
            player_host: sd && sd.playerHost ? String(sd.playerHost).replace(/\/+$/, "") : "https://live.inplyr.com",
            match_id: sd && sd.matchId ? String(sd.matchId) : "",
            post_id: postId,
            is_all: sd && (String(sd.isAllStreamBroadcast) === "1" || String(sd.isAllStreamBroadcast) === "true")
        };
    } catch (e) {}
    return null;
}

function sutbongRooms() {
    var now = Date.now();
    if (SUTBONG_ROOMS_CACHE.exp > now) return SUTBONG_ROOMS_CACHE.rows;
    var rows = [];
    if (typeof httpRequest === "function") {
        try {
            var res = httpRequest(SUTBONG_ROOMS_API + "?t=" + now, {
                method: "GET",
                headers: {
                    "Accept": "application/json",
                    "Referer": SUTBONG_BASE + "/",
                    "User-Agent": UA
                },
                timeout: 8000
            });
            if (res && res.isSuccessful) {
                var json = safeJson(res.body || "", null);
                rows = isArray(json) ? json : (json && isArray(json.data) ? json.data : []);
            }
        } catch (e) {}
    }
    SUTBONG_ROOMS_CACHE = { exp: now + 10000, rows: rows };
    return rows;
}

function sutbongHlsUrl(value) {
    var u = normalizeLink(decodeEntities(String(value || "")));
    if (!/^https?:\/\//i.test(u)) return "";
    u = u.replace(/^https:\/\/pull[0-9]+\.scstream\.net\//i, "https://pull.niues.live/");
    u = u.replace(/\.flv(?=([?#]|$))/i, ".m3u8");
    return /\.m3u8(\?|$)/i.test(u) ? u : "";
}

function sutbongActiveStreams(anchors) {
    var rooms = sutbongRooms();
    var byId = {};
    for (var i = 0; i < rooms.length; i++) {
        var r = rooms[i];
        if (r && r.id) byId[String(r.id)] = r;
    }
    var out = [];
    var seen = {};
    var headers = mediaHeaders(SUTBONG_BASE + "/");
    for (var j = 0; j < anchors.length; j++) {
        var a = anchors[j] || {};
        var room = byId[String(a.uid || "")];
        if (!room) continue;
        var u = sutbongHlsUrl(room.stream);
        if (!u || seen[u]) continue;
        seen[u] = 1;
        out.push({ url: u, headers: headers, server: out.length + 1, source: "sutbong" });
    }
    return out;
}

function sutbongAjaxStream(postId, blv) {
    if (!postId || !blv || typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(SUTBONG_BASE + "/wp-admin/admin-ajax.php", {
            method: "POST",
            headers: {
                "Accept": "application/json",
                "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                "X-Requested-With": "XMLHttpRequest",
                "Referer": SUTBONG_BASE + "/",
                "User-Agent": UA
            },
            body: "action=soco_get_stream&post_id=" + encodeURIComponent(postId) + "&blv=" + encodeURIComponent(blv),
            timeout: 6000
        });
        if (!res || !res.isSuccessful) return null;
        var json = safeJson(res.body || "", null);
        var data = json && json.success === true ? json.data : null;
        if (!data || !data.stream) return null;
        if (!(data.ok === true || String(data.ok) === "1" || String(data.ok) === "true")) return null;
        var u = sutbongHlsUrl(data.stream);
        return u ? { url: u, headers: mediaHeaders(SUTBONG_BASE + "/"), server: 1, source: "sutbong" } : null;
    } catch (e) {}
    return null;
}

function sutbongResolveStreams(detail) {
    if (!detail) return [];
    var streams = sutbongActiveStreams(detail.anchors || []);
    if (streams.length) return streams;
    var anchors = detail.anchors || [];
    for (var i = 0; i < anchors.length && i < 3; i++) {
        var one = sutbongAjaxStream(detail.post_id, anchors[i] && anchors[i].uid);
        if (one) streams.push(one);
    }
    return streams;
}

function playSutbong(p, n) {
    var pageUrl = p.page_url || "";
    var detail = sutbongFetchDetail(pageUrl);
    var streams = sutbongResolveStreams(detail);
    if (!streams.length) streams = normalizeStreams(p.streams);
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = pageUrl || (SUTBONG_BASE + "/");
    var key = "sutbong|" + String(p.match_id || "") + "|" + candidates.join("|");
    var alive = probeCached(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("sutbong", p.sport || "", pageUrl || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function vuasancoDate(offset) {
    var d = new Date(Date.now() + (parseInt(offset, 10) || 0) * 86400000 + 7 * 3600000);
    return d.toISOString().slice(0, 10).replace(/-/g, "");
}

function vuasancoIsLive(status) {
    var n = Number(status);
    return n === 2 || n === 3 || n === 4 || n === 5 || n === 7;
}

function vuasancoRequest(path, method, body) {
    if (typeof httpRequest !== "function") return null;
    try {
        var opts = {
            method: method || "GET",
            headers: {
                "Accept": "application/json",
                "Origin": VUASANCO_BASE,
                "Referer": VUASANCO_BASE + "/",
                "User-Agent": UA
            },
            timeout: 8000
        };
        if (body) {
            opts.headers["Content-Type"] = "application/json";
            opts.body = JSON.stringify(body);
        }
        var res = httpRequest(VUASANCO_API + path, opts);
        if (!res || !res.isSuccessful) return null;
        return safeJson(res.body || "", null);
    } catch (e) {}
    return null;
}

function vuasancoFetchDetail(matchId) {
    if (!matchId) return null;
    var json = vuasancoRequest("/data/lives/matches/" + encodeURIComponent(matchId), "GET");
    var data = json && (json.data || json.result);
    return data && typeof data === "object" ? data : null;
}

function vuasancoStreams(lives) {
    var out = [];
    var seen = {};
    var headers = mediaHeaders(VUASANCO_BASE + "/");
    var list = isArray(lives) ? lives : [];
    for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var urls = [item.linkHls, item.link, item.linkFlv];
        for (var j = 0; j < urls.length; j++) {
            var u = normalizeLink(decodeEntities(String(urls[j] || ""))).replace(/\\\//g, "/");
            if (!/^https?:\/\//i.test(u) || !/\.m3u8(\?|$)/i.test(u)) continue;
            if (seen[u]) continue;
            seen[u] = 1;
            out.push({ url: u, headers: headers, server: out.length + 1, source: "vuasanco" });
        }
    }
    return out;
}

function parseVuasancoList(html, sport, page, folderTitle) {
    var p = parseInt(page, 10) || 1;
    var json = vuasancoRequest("/data/lives/matches", "POST", {
        date: vuasancoDate(0),
        page: p,
        pageSize: 50,
        status: 2,
        timezone: "Asia/Ho_Chi_Minh"
    });
    var result = json && json.result ? json.result : null;
    var list = result && isArray(result.data) ? result.data : [];
    var matches = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var m = list[i];
        if (!m || !vuasancoIsLive(m.status)) continue;
        var id = String(m.matchId || "");
        if (!id || seen[id]) continue;
        seen[id] = 1;
        var home = m.home && m.home.name ? String(m.home.name) : "";
        var away = m.away && m.away.name ? String(m.away.name) : "";
        if (!home || !away) continue;
        var vcStreams = vuasancoStreams(m.lives);
        if (!vcStreams.length) continue;
        var league = m.league && m.league.name ? String(m.league.name) : "";
        var start = parseInt(m.matchTime, 10) || 0;
        var time = formatUnixTime(start);
        var title = home + " vs " + away;
        var slug = giovangSlug(home) + "-vs-" + giovangSlug(away) + "-" + id;
        var pageUrl = VUASANCO_BASE + "/truc-tiep/" + slug;
        var thumb = normalizeLink((m.home && m.home.logo) || (m.league && m.league.logo) || "") || VUASANCO_LOGO;
        matches.push({
            key: "vuasanco:" + id,
            match_id: id,
            title: title,
            thumb: thumb,
            league: league,
            page_url: pageUrl,
            source: "vuasanco",
            sport: "football",
            start: start,
            live: true,
            streams: vcStreams,
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + "LIVE"
        });
    }
    matches.sort(function (a, b) {
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "vuasanco",
        sport: "football",
        title: folderTitle || "VuaSanCo",
        logo: VUASANCO_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: true,
                streams: m.streams
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-vuasanco-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    var total = parseInt(result && result.totalElements, 10) || items.length;
    var totalPages = parseInt(result && result.totalPages, 10) || 1;
    return JSON.stringify({
        items: items,
        pagination: { currentPage: p, totalPages: totalPages, totalItems: total, itemsPerPage: 50 }
    });
}

function playVuasanco(p, n) {
    var streams = normalizeStreams(p.streams);
    if (!streams.length && p.match_id) {
        var detail = vuasancoFetchDetail(p.match_id);
        streams = vuasancoStreams(detail && detail.lives ? detail.lives : []);
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (VUASANCO_BASE + "/");
    var key = "vuasanco|" + String(p.match_id || "") + "|" + candidates.join("|");
    var alive = probeCached(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("vuasanco", "football", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function xoilacRequest(path, method, body) {
    if (typeof httpRequest !== "function") return null;
    try {
        var opts = {
            method: method || "GET",
            headers: {
                "Accept": "application/json",
                "Origin": XOILAC_BASE,
                "Referer": XOILAC_BASE + "/",
                "User-Agent": UA
            },
            timeout: 10000
        };
        if (body) {
            opts.headers["Content-Type"] = "application/json";
            opts.body = JSON.stringify(body);
        }
        var res = httpRequest(XOILAC_API + path, opts);
        if (!res || !res.isSuccessful) return null;
        return safeJson(res.body || "", null);
    } catch (e) {}
    return null;
}

function xoilacStreamsFromIds(ids) {
    var out = [];
    var seen = {};
    var headers = mediaHeaders(XOILAC_BASE + "/");
    var hosts = ["https://playback.livetl002.com", "https://playback.livetl004.com"];
    var list = isArray(ids) ? ids : [];
    for (var i = 0; i < list.length; i++) {
        var id = String(list[i] || "").replace(/[^a-z0-9]/gi, "");
        if (!id) continue;
        for (var j = 0; j < hosts.length; j++) {
            var u = hosts[j] + "/live/" + id + ".m3u8";
            if (seen[u]) continue;
            seen[u] = 1;
            out.push({ url: u, headers: headers, server: out.length + 1, source: "xoilac1" });
        }
    }
    return out;
}

function xoilacCardBlocks(html) {
    var out = [];
    var re = /<div\s+class="match-card[\s\S]*?(?=<div\s+class="match-card|$)/g;
    var m;
    while ((m = re.exec(String(html || "")))) out.push(m[0]);
    return out;
}

function xoilacParseCard(card, sport) {
    if (!card || String(card).indexOf("bals-live-match") < 0) return null;
    var id = matchAttr(card, /data-match-id="([^"]*)"/);
    if (!id) return null;
    var streamerRaw = matchAttr(card, /data-streamer-ids="([^"]*)"/);
    var streamerIds = [];
    try { streamerIds = JSON.parse(streamerRaw || "[]"); } catch (e) { streamerIds = []; }
    var streams = xoilacStreamsFromIds(streamerIds);
    if (!streams.length) return null;
    var home = matchText(card, /class="[^"]*bals-home-team-name[^"]*"[^>]*>([\s\S]*?)<\/div>/);
    var away = matchText(card, /class="[^"]*bals-away-team-name[^"]*"[^>]*>([\s\S]*?)<\/div>/);
    if (!home || !away) {
        var titleRaw = matchAttr(card, /data-title="([^"]*)"/);
        var vs = titleRaw.split(/\s+lúc\s+/i)[0].split(/\s+vs\s+/i);
        home = home || (vs[0] || "").trim();
        away = away || (vs[1] || "").trim();
    }
    if (!home || !away) return null;
    var league = matchText(card, /class="[^"]*bals-competition-name[^"]*"[^>]*>([\s\S]*?)<\/span>/);
    var href = matchAttr(card, /href="([^"]+)"/);
    var start = parseInt(matchAttr(card, /data-match-time="([^"]*)"/), 10) || 0;
    var logos = [];
    var lre = /<img[^>]*data-src="([^"]+)"/g;
    var lm;
    while ((lm = lre.exec(card))) logos.push(normalizeLink(decodeEntities(lm[1])));
    var thumb = logos[0] || XOILAC_LOGO;
    return {
        key: "xoilac1:" + id,
        match_id: id,
        title: home + " vs " + away,
        thumb: thumb,
        league: league,
        page_url: href || (XOILAC_BASE + "/truc-tiep/"),
        source: "xoilac1",
        sport: sport || "football",
        start: start,
        live: true,
        streams: streams,
        description: (league ? league + " • " : "") + (formatUnixTime(start) ? formatUnixTime(start) + " • " : "") + "LIVE"
    };
}

function parseXoilacList(html, sport, page, folderTitle) {
    var p = parseInt(page, 10) || 1;
    var json = xoilacRequest("/filter-matches", "POST", {
        date: null,
        league: null,
        offset: (p - 1) * 20,
        tab: "live",
        initial_load: false
    });
    var data = json && json.data ? json.data : null;
    var cards = xoilacCardBlocks(data && data.cards_html ? data.cards_html : "");
    var matches = [];
    var seen = {};
    for (var i = 0; i < cards.length; i++) {
        var m = xoilacParseCard(cards[i], sport);
        if (!m || seen[m.match_id]) continue;
        seen[m.match_id] = 1;
        matches.push(m);
    }
    matches.sort(function (a, b) {
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "xoilac1",
        sport: sport || "football",
        title: folderTitle || "Xoilac",
        logo: XOILAC_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: true,
                streams: m.streams
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-xoilac1-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    var total = parseInt(data && data.count, 10) || items.length;
    var totalPages = Math.ceil(total / 20) || 1;
    return JSON.stringify({
        items: items,
        pagination: { currentPage: p, totalPages: totalPages, totalItems: total, itemsPerPage: 20 }
    });
}

function xoilacDetailStreams(html) {
    var out = [];
    var seen = {};
    var headers = mediaHeaders(XOILAC_BASE + "/");
    var text = String(html || "");
    var blocks = text.split("commentator-card");
    for (var i = 0; i < blocks.length; i++) {
        var u = matchAttr(blocks[i], /data-stream-url="([^"]+)"/);
        if (!/^https?:\/\//i.test(u) || !/\.m3u8(\?|$)/i.test(u)) continue;
        if (seen[u]) continue;
        seen[u] = 1;
        out.push({ url: u, headers: headers, server: out.length + 1, source: "xoilac1" });
    }
    if (!out.length) {
        var re = /data-stream-url="([^"]+)"/g;
        var m;
        while ((m = re.exec(text))) {
            var url = decodeEntities(m[1]);
            if (!/^https?:\/\//i.test(url) || !/\.m3u8(\?|$)/i.test(url) || seen[url]) continue;
            seen[url] = 1;
            out.push({ url: url, headers: headers, server: out.length + 1, source: "xoilac1" });
        }
    }
    return out;
}

function playXoilac(p, n) {
    var streams = normalizeStreams(p.streams);
    if (!streams.length && p.page_url) {
        var html = "";
        try {
            var res = httpRequest(p.page_url || (XOILAC_BASE + "/"), {
                method: "GET",
                headers: {
                    "Accept": "text/html",
                    "Referer": XOILAC_BASE + "/",
                    "User-Agent": UA
                },
                timeout: 8000
            });
            if (res && res.isSuccessful) html = res.body || "";
        } catch (e) {}
        streams = xoilacDetailStreams(html);
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (XOILAC_BASE + "/");
    var key = "xoilac1|" + String(p.match_id || "") + "|" + candidates.join("|");
    var alive = probeCached(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("xoilac1", "football", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function xoilac2IsLive(status) {
    var n = Number(status);
    return n >= 2 && n <= 7;
}

function xoilac2Index(rows) {
    var map = {};
    var list = isArray(rows) ? rows : [];
    for (var i = 0; i < list.length; i++) {
        var r = list[i];
        if (r && r.id !== undefined && r.id !== null) map[String(r.id)] = r;
    }
    return map;
}

function xoilac2Request(path) {
    if (typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(XOILAC2_API + path, {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Origin": XOILAC2_BASE,
                "Referer": XOILAC2_BASE + "/",
                "User-Agent": UA
            },
            timeout: 10000
        });
        if (!res || !res.isSuccessful) return null;
        return safeJson(res.body || "", null);
    } catch (e) {}
    return null;
}

function xoilac2LiveJson(html) {
    var data = safeJson(html, null);
    if (data && isArray(data.matches)) return data;
    return xoilac2Request("/v1/football/" + encodeURIComponent(XOILAC2_SITE) + "/match/live?t=" + Date.now());
}

function parseXoilac2List(html, sport, page, folderTitle) {
    var p = parseInt(page, 10) || 1;
    var json = xoilac2LiveJson(html);
    var list = json && isArray(json.matches) ? json.matches : [];
    var teams = xoilac2Index(json && json.teams);
    var comps = xoilac2Index(json && json.competitions);
    var matches = [];
    var seen = {};
    for (var i = 0; i < list.length; i++) {
        var m = list[i];
        if (!m || !xoilac2IsLive(m.status_id)) continue;
        var id = String(m.id || "");
        if (!id || seen[id]) continue;
        seen[id] = 1;
        var teamHome = teams[String(m.home_team_id || "")] || {};
        var teamAway = teams[String(m.away_team_id || "")] || {};
        var home = teamHome.name ? String(teamHome.name) : "";
        var away = teamAway.name ? String(teamAway.name) : "";
        var titleRaw = String(m.title || "").replace(/\s+lúc\s+[\s\S]*$/i, "");
        var vs = titleRaw.split(/\s+vs\s+/i);
        home = home || (vs[0] || "").trim();
        away = away || (vs[1] || "").trim();
        if (!home || !away) continue;
        var comp = comps[String(m.competition_id || "")] || {};
        var league = comp.name ? String(comp.name) : "";
        var start = parseInt(m.match_time, 10) || 0;
        var slug = String(m.slug || "");
        if (!slug) continue;
        var pageUrl = /^https?:\/\//i.test(slug) ? slug : XOILAC2_BASE + (slug.charAt(0) === "/" ? "" : "/") + slug;
        var time = formatUnixTime(start);
        matches.push({
            key: "xoilac2:" + id,
            match_id: id,
            title: home + " vs " + away,
            thumb: XOILAC2_LOGO,
            league: league,
            page_url: pageUrl,
            source: "xoilac2",
            sport: "football",
            start: start,
            live: true,
            streams: [],
            description: (league ? league + " • " : "") + (time ? time + " • " : "") + "LIVE"
        });
    }
    matches.sort(function (a, b) {
        return (a.start || 0) - (b.start || 0);
    });
    var base = {
        kind: "folder",
        source: "xoilac2",
        sport: "football",
        title: folderTitle || "Xoilac86",
        logo: XOILAC2_LOGO,
        items: matches.map(function (m) {
            return {
                key: m.key,
                match_id: m.match_id,
                title: m.title,
                thumb: m.thumb,
                league: m.league,
                page_url: m.page_url,
                source: m.source,
                sport: m.sport,
                start: m.start,
                live: true,
                streams: m.streams
            };
        })
    };
    var items = [];
    for (var j = 0; j < matches.length; j++) {
        var mm = matches[j];
        items.push({
            id: "vx-xoilac2-" + hashKey(mm.key),
            title: mm.title,
            posterUrl: mm.thumb,
            description: mm.description,
            quality: "LIVE",
            episode_current: "LIVE",
            isCategory: false,
            datasend: payloadFor(base, mm.key)
        });
    }
    return JSON.stringify({
        items: items,
        pagination: { currentPage: p, totalPages: 1, totalItems: items.length, itemsPerPage: 50 }
    });
}

function xoilac2MediaUrls(body) {
    var out = [];
    var seen = {};
    var text = String(body || "").replace(/\\\//g, "/").replace(/\\u0026/gi, "&");
    var re = /https?:\/\/[^"'\s<>]+?\.(?:m3u8|flv)(?:\?[^"'\s<>]*)?/gi;
    var m;
    while ((m = re.exec(text))) {
        var u = normalizeLink(decodeEntities(m[0]));
        if (!/^https?:\/\//i.test(u) || seen[u]) continue;
        seen[u] = 1;
        out.push(u);
    }
    return out;
}

function xoilac2DetailSources(html) {
    var out = [];
    var seen = {};
    var text = String(html || "");
    var m = text.match(/list_stream\s*=\s*(\[[\s\S]*?\])\s*;/);
    if (m) {
        var arr = safeJson(m[1].replace(/\\\//g, "/"), []);
        if (isArray(arr)) {
            for (var i = 0; i < arr.length; i++) {
                var group = isArray(arr[i]) ? arr[i] : [arr[i]];
                for (var j = 0; j < group.length; j++) {
                    var u = normalizeLink(decodeEntities(String(group[j] || "").replace(/\\u0026/gi, "&")));
                    if (!/^https?:\/\//i.test(u) || seen[u]) continue;
                    seen[u] = 1;
                    out.push(u);
                }
            }
        }
    }
    if (!out.length) {
        var urls = xoilac2MediaUrls(text);
        for (var k = 0; k < urls.length; k++) {
            if (seen[urls[k]]) continue;
            seen[urls[k]] = 1;
            out.push(urls[k]);
        }
    }
    return out;
}

function xoilac2ResolveStreams(sources, referer) {
    var headers = mediaHeaders(referer);
    var channels = [];
    var out = [];
    var seen = {};
    for (var i = 0; i < sources.length; i++) {
        var u = sources[i];
        if (isDirectMedia(u)) {
            if (seen[u]) continue;
            seen[u] = 1;
            out.push({ url: u, headers: headers, server: out.length + 1, source: "xoilac2" });
        } else {
            channels.push(u);
        }
    }
    if (channels.length) {
        var responses = requestBatch(channels, headers);
        if ((!responses || !responses.length) && typeof httpRequest === "function") {
            responses = [];
            for (var chIdx = 0; chIdx < channels.length && chIdx < 4; chIdx++) {
                try {
                    responses.push(httpRequest(channels[chIdx], {
                        method: "GET",
                        headers: headers,
                        timeout: 5000
                    }));
                } catch (e) {}
            }
        }
        for (var j = 0; j < responses.length; j++) {
            var res = responses[j];
            if (!res || !res.isSuccessful) continue;
            var urls = xoilac2MediaUrls(res.body || "");
            for (var k = 0; k < urls.length; k++) {
                var url = urls[k];
                if (seen[url]) continue;
                seen[url] = 1;
                out.push({ url: url, headers: headers, server: out.length + 1, source: "xoilac2" });
            }
        }
    }
    return out;
}

function xoilac2FlvAlive(url, headers) {
    if (typeof httpRequest !== "function") return true;
    try {
        var res = httpRequest(url, {
            method: "HEAD",
            headers: headers,
            timeout: 6000
        });
        if (!res) return true;
        var ct = "";
        if (res.headers) ct = String(res.headers["content-type"] || res.headers["Content-Type"] || "").toLowerCase();
        if (res.isSuccessful) return !/text\/html|application\/xhtml/.test(ct);
        return res.status === 0 || res.status === 405;
    } catch (e) {}
    return true;
}

function probeXoilac2Media(candidates, referer) {
    return probeM3u8(candidates, referer);
}

function playXoilac2(p, n) {
    var html = "";
    try {
        var res = httpRequest(p.page_url || (XOILAC2_BASE + "/"), {
            method: "GET",
            headers: {
                "Accept": "text/html",
                "Referer": XOILAC2_BASE + "/",
                "User-Agent": UA
            },
            timeout: 10000
        });
        if (res && res.isSuccessful) html = res.body || "";
    } catch (e) {}
    var referer = p.page_url || (XOILAC2_BASE + "/");
    var streams = xoilac2ResolveStreams(xoilac2DetailSources(html), referer);
    if (!streams.length) streams = normalizeStreams(p.streams);
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var key = "xoilac2|" + String(p.match_id || "") + "|" + candidates.join("|");
    var alive = probeCachedMedia(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("xoilac2", "football", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function probeCachedMedia(key, candidates, referer) {
    var now = Date.now();
    var cached = PROBE_CACHE[key];
    if (cached && cached.exp > now) return cached.alive;
    var alive = probeXoilac2Media(candidates, referer);
    PROBE_CACHE[key] = {
        alive: alive,
        exp: now + (alive.length ? 20000 : 10000)
    };
    return alive;
}

/* ============================================================
   STREAMFREE (strmfree.link / strmfree.st / streamfree.top)
   Luồng: /streams -> item;  /api/v1/sources/{key} -> embed url;
   embed chứa const _0x {...} (token);  /get-stream-key/{key} ->
   server_name;  playlist {prefix}/{VARIANT}/index.m3u8?_t..;  mỗi
   segment = <tiktok PNG>#sf=<cdn1.strmfree.st/.../N.js> (TS sạch).
   Plugin bỏ phần TikTok, rewrite sang CDN .js -> m3u8Content.
   ============================================================ */
function strmfreeHost() {
    return String(STREAMFREE_BASE || "https://strmfree.st").replace(/\/+$/, "");
}

function strmfreeHeaders(referer) {
    return {
        "Accept": "*/*",
        "Referer": referer || (strmfreeHost() + "/"),
        "Origin": strmfreeHost(),
        "User-Agent": UA
    };
}

function strmfreeApiDomains() {
    if (typeof httpRequest !== "function") return [];
    try {
        var res = httpRequest(STREAMFREE_MIRROR + "/api/domains", {
            method: "GET", headers: { "Accept": "application/json", "User-Agent": UA }, timeout: 8000
        });
        if (res && res.isSuccessful && res.body) {
            var arr = safeJson(res.body, null);
            if (isArray(arr) && arr.length) {
                var out = [];
                for (var i = 0; i < arr.length; i++) {
                    var host = String(arr[i] || "").trim();
                    if (!host) continue;
                    if (host.indexOf("://") < 0) host = "https://" + host;
                    out.push(host.replace(/\/+$/, ""));
                }
                if (out.length) return out;
            }
        }
    } catch (e) {}
    return [];
}

function strmfreeGetJson(url, referer) {
    if (typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(url, { method: "GET", headers: strmfreeHeaders(referer), timeout: 12000 });
        if (res && res.isSuccessful && res.body) return safeJson(res.body, null);
    } catch (e) {}
    return null;
}

function strmfreeGetText(url, referer) {
    if (typeof httpRequest !== "function") return "";
    try {
        var res = httpRequest(url, { method: "GET", headers: strmfreeHeaders(referer), timeout: 12000 });
        if (res && res.isSuccessful && res.body) return String(res.body);
    } catch (e) {}
    return "";
}

/* Bóc object token `const _0x = {...}` trong trang embed. */
function strmfreeParseTokens(html) {
    var text = String(html || "");
    var m = text.match(/const\s+_0x\s*=\s*(\{[\s\S]*?\})\s*;/);
    if (!m || !m[1]) return null;
    return safeJson(m[1], null);
}

function strmfreeLive(timestampSec) {
    var ts = Number(timestampSec || 0);
    if (!ts || isNaN(ts)) return true;
    return (ts - 540) <= Math.floor(Date.now() / 1000);
}

function strmfreeFormatTime(timestampSec) {
    var n = Number(timestampSec || 0);
    if (!n || isNaN(n)) return "";
    var d = new Date(n * 1000 + 7 * 3600000);
    if (isNaN(d.getTime())) return "";
    return pad2(d.getUTCHours()) + ":" + pad2(d.getUTCMinutes()) + " " + pad2(d.getUTCDate()) + "/" + pad2(d.getUTCMonth() + 1);
}

/* Ghép tất cả stream từ /streams thành mảng item phẳng. */
function strmfreeCollectItems(rootJson) {
    var data = rootJson && rootJson.streams ? rootJson.streams : (rootJson || {});
    var out = [];
    for (var cat in data) {
        if (!Object.prototype.hasOwnProperty.call(data, cat)) continue;
        var arr = data[cat];
        if (!isArray(arr)) continue;
        for (var i = 0; i < arr.length; i++) {
            var s = arr[i];
            if (!s || !s.stream_key) continue;
            out.push({
                stream_key: String(s.stream_key),
                name: cleanTitle(s.name || s.stream_key),
                category: String(s.category || cat || "").toLowerCase(),
                league: cleanTitle(s.league || ""),
                timestamp: Number(s.match_timestamp || 0),
                thumb: s.thumbnail_url ? (strmfreeHost() + s.thumbnail_url) : STREAMFREE_LOGO,
                viewers: Number(s.viewers || 0),
                is_external: !!s.is_external
            });
        }
    }
    return out;
}

function parseStrmfreeList(html, mode, page, folderTitle) {
    var root = safeJson(html, null);
    if (!root || !root.streams) {
        root = strmfreeGetJson(strmfreeHost() + "/streams");
    }
    var all = strmfreeCollectItems(root);
    var wantLive = (mode === "live");
    var rows = [];
    for (var i = 0; i < all.length; i++) {
        var it = all[i];
        var live = strmfreeLive(it.timestamp);
        if (wantLive && !live) continue;
        rows.push(it);
    }
    /* Dựng item thô (giống pitsport) để buildFolderDetail -> buildEpisode
       tạo server play payload cho từng trận. */
    var baseItems = [];
    for (var b = 0; b < rows.length; b++) {
        var mb = rows[b];
        var liveB = strmfreeLive(mb.timestamp);
        var timeB = strmfreeFormatTime(mb.timestamp);
        var sportB = STREAMFREE_SPORTS[mb.category] || mb.category || "Thể thao";
        var titleB = mb.name + (mb.league ? " (" + mb.league + ")" : "");
        if (!liveB && timeB) titleB = "[" + timeB + "] " + titleB;
        baseItems.push({
            key: "strmfree:" + mb.category + ":" + mb.stream_key,
            stream_key: mb.stream_key,
            category: mb.category,
            title: titleB,
            thumb: mb.thumb || STREAMFREE_LOGO,
            league: mb.league || "",
            time: timeB,
            sport: mb.category,
            sport_name: sportB,
            isUpcoming: !liveB,
            source: "strmfree",
            streams: []
        });
    }

    var base = {
        kind: "folder",
        source: "strmfree",
        sport: "multi",
        title: folderTitle || (wantLive ? "StreamFree • LIVE" : "StreamFree"),
        logo: STREAMFREE_LOGO,
        items: baseItems
    };
    var items = [];
    for (var j = 0; j < baseItems.length; j++) {
        var m = baseItems[j];
        var desc = (m.isUpcoming ? ("SẮP LIVE " + (m.time || "")) : "LIVE") + " • " + m.sport_name + (m.league ? " • " + m.league : "") + " • StreamFree";
        items.push({
            id: "vx-strmfree-" + hashKey(m.category + ":" + m.stream_key),
            title: m.title,
            posterUrl: m.thumb || STREAMFREE_LOGO,
            description: desc,
            quality: m.sport_name,
            episode_current: m.isUpcoming ? (m.time ? ("SẮP LIVE " + m.time) : "UPCOMING") : "LIVE",
            isCategory: false,
            isUpcoming: m.isUpcoming,
            datasend: payloadFor(base, m.key)
        });
    }
    var p = parseInt(page, 10) || 1;
    var per = 60;
    var start = (p - 1) * per;
    return JSON.stringify({
        items: items.slice(start, start + per),
        pagination: {
            currentPage: p,
            totalPages: Math.max(1, Math.ceil(items.length / per)),
            totalItems: items.length,
            itemsPerPage: per
        }
    });
}

/* Resolve playlist đã rewrite sang CDN .js (TS sạch) cho ExoPlayer. */
function strmfreeResolvePlaylist(streamKey, category, wantQuality) {
    var key = String(streamKey || "").trim();
    if (!key) return null;
    var host = strmfreeHost();
    var embeds = [];
    var src = strmfreeGetJson(host + "/api/v1/sources/" + encodeURIComponent(key), host + "/player/" + (category || "") + "/" + key);
    if (src && isArray(src.sources)) {
        for (var i = 0; i < src.sources.length; i++) {
            var u = src.sources[i] && src.sources[i].url ? String(src.sources[i].url) : "";
            if (/^https?:\/\//i.test(u) && embeds.indexOf(u) < 0) embeds.push(u);
        }
    }
    if (!embeds.length) return null;

    /* Ưu tiên embed đúng quality nếu có, không thì lấy đầu. */
    var embedUrl = embeds[0];
    if (wantQuality) {
        for (var e = 0; e < embeds.length; e++) {
            if (new RegExp(wantQuality + "(?:\\?|$)", "i").test(embeds[e])) { embedUrl = embeds[e]; break; }
        }
    }
    var embedHtml = strmfreeGetText(embedUrl, host + "/");
    var tokens = strmfreeParseTokens(embedHtml);
    if (!tokens) return null;

    var mVar = embedUrl.match(/\/embed\/[^/]+\/([^/?#]+)/i);
    var variant = mVar ? mVar[1] : "";
    if (!variant || !tokens[variant]) {
        /* fallback: tìm variant đầu tiên khớp stream_key */
        for (var vk in tokens) {
            if (Object.prototype.hasOwnProperty.call(tokens, vk) && vk.indexOf(key) === 0) { variant = vk; break; }
        }
    }
    if (!variant || !tokens[variant]) return null;

    var sk = strmfreeGetJson(host + "/get-stream-key/" + encodeURIComponent(key), embedUrl);
    var serverName = sk && sk.server_name ? String(sk.server_name) : "origin";

    if (sk && sk.is_external && sk.external_url) {
        return { url: String(sk.external_url), headers: mediaHeaders(host + "/"), source: "strmfree" };
    }
    if (!sk || !serverName) serverName = "origin";
    /* cdn / origin / live-cdn: segment đã là CDN .js (TS sạch) → trả URL
       playlist gốc để ExoPlayer tự reload (live). Chỉ externalcdn mới có
       segment TikTok PNG → cần rewrite #sf= + m3u8Content. */
    var isExternal = (serverName === "externalcdn");
    var prefix = serverName === "origin" ? "/live/" : "/live-cdn/";
    if (isExternal) prefix = "/live-externalcdn/";

    var tk = tokens[variant];
    var plUrl = host + prefix + variant + "/index.m3u8" +
        "?_t=" + encodeURIComponent(tk._t || "") +
        "&_ta=" + encodeURIComponent(tk._ta || "") +
        "&_e=" + encodeURIComponent(tk._e || "") +
        "&_s=" + encodeURIComponent(tk._s || "") +
        "&_sa=" + encodeURIComponent(tk._sa || "");

    if (!isExternal) {
        /* Thử xác nhận playlist sống; nếu OK trả URL gốc cho player tự reload. */
        var probe = strmfreeGetText(plUrl, host + "/");
        if (probe && probe.indexOf("#EXTM3U") >= 0) {
            return { url: plUrl, headers: mediaHeaders(host + "/"), source: "strmfree" };
        }
        /* Probe fail: thử fallback prefix khác rồi mới bỏ. */
        var altPrefixes = ["/live-cdn/", "/live/", "/live-externalcdn/"];
        for (var p2 = 0; p2 < altPrefixes.length; p2++) {
            if (altPrefixes[p2] === prefix) continue;
            var altUrl = host + altPrefixes[p2] + variant + "/index.m3u8" +
                "?_t=" + encodeURIComponent(tk._t || "") + "&_ta=" + encodeURIComponent(tk._ta || "") +
                "&_e=" + encodeURIComponent(tk._e || "") + "&_s=" + encodeURIComponent(tk._s || "") +
                "&_sa=" + encodeURIComponent(tk._sa || "");
            var ptxt = strmfreeGetText(altUrl, host + "/");
            if (ptxt && ptxt.indexOf("#EXTM3U") >= 0) {
                if (/#sf=/.test(ptxt)) { plUrl = altUrl; isExternal = true; break; }
                return { url: altUrl, headers: mediaHeaders(host + "/"), source: "strmfree" };
            }
        }
    }

    var text = strmfreeGetText(plUrl, host + "/");
    if (!text || text.indexOf("#EXTM3U") < 0) {
        return null;
    }

    /* Master playlist: chọn child đầu tiên rồi tải tiếp. */
    if (/#EXT-X-STREAM-INF/i.test(text)) {
        var lns = text.split(/\r?\n/), child = "";
        for (var c = 0; c < lns.length; c++) {
            var ln = String(lns[c] || "").trim();
            if (ln && ln.charAt(0) !== "#") { child = resolveUrl(plUrl, ln); break; }
        }
        if (child) {
            var ctext = strmfreeGetText(child, host + "/");
            if (ctext && ctext.indexOf("#EXTM3U") >= 0) { text = ctext; plUrl = child; }
        }
    }

    /* Nếu playlist không còn #sf= thì segment đã là CDN sạch → trả URL gốc. */
    if (text.indexOf("#sf=") < 0) {
        return { url: plUrl, headers: mediaHeaders(host + "/"), source: "strmfree" };
    }

    var rewritten = strmfreeRewritePlaylist(text, plUrl);
    if (!rewritten || rewritten.indexOf("#EXTM3U") < 0) return null;
    return {
        url: plUrl,
        baseUrl: plUrl,
        m3u8Content: rewritten,
        headers: mediaHeaders(host + "/"),
        source: "strmfree"
    };
}

/* Đổi mỗi segment `<tiktok>#sf=<cdn .js>` thành URL CDN .js (TS sạch). */
function strmfreeRewritePlaylist(text, baseUrl) {
    var lines = String(text || "").split(/\r?\n/), out = [];
    for (var i = 0; i < lines.length; i++) {
        var raw = lines[i], line = raw.trim();
        if (!line) { out.push(raw); continue; }
        if (line.charAt(0) === "#") {
            /* URI="..." trong KEY/MAP cũng có thể chứa #sf */
            out.push(raw.replace(/URI="([^"]+)"/gi, function (all, uri) {
                return 'URI="' + strmfreeRewriteSegment(uri, baseUrl) + '"';
            }));
            continue;
        }
        out.push(strmfreeRewriteSegment(line, baseUrl));
    }
    return out.join("\n");
}

function strmfreeRewriteSegment(segUrl, baseUrl) {
    var s = String(segUrl || "").trim();
    if (!s) return s;
    var mark = s.indexOf("#sf=");
    if (mark > 0) {
        var ours = s.slice(mark + 4);
        try { ours = decodeURIComponent(ours); } catch (e) {}
        if (/^https?:\/\//i.test(ours)) return ours;
    }
    /* Không có #sf: giữ URL tuyệt đối theo base. */
    return resolveUrl(baseUrl, s);
}

function playStrmfree(p, n) {
    var key = String(p.stream_key || "").trim();
    var category = String(p.category || p.sport || "").trim();
    if (!key) return streamJson(BLANK_VIDEO, null, true);
    var st = strmfreeResolvePlaylist(key, category, "");
    if (!st) return streamJson(BLANK_VIDEO, null, true);
    if (st.m3u8Content) {
        return streamJsonContent(st.url, st.headers, st.m3u8Content, st.baseUrl);
    }
    return streamJson(st.url, st.headers, false);
}

function pitsportAssetUrl(u) {
    var s = String(u || "").trim();
    if (!s) return "";
    if (/^http:\/\/pitsport\.[^/]+\//i.test(s)) {
        return s.replace(/^http:\/\/pitsport\.[^/]+/i, PITSPORT_BASE);
    }
    if (s.indexOf("//") === 0) return "https:" + s;
    if (s.charAt(0) === "/") return PITSPORT_BASE + s;
    return s;
}

function pitsportFormatTime(sec) {
    var n = Number(sec || 0);
    if (!n || isNaN(n)) return "";
    if (n > 100000000000) n = Math.floor(n / 1000);
    var d = new Date(n * 1000 + 7 * 3600000);
    if (isNaN(d.getTime())) return "";
    return pad2(d.getUTCHours()) + ":" + pad2(d.getUTCMinutes()) + " " + pad2(d.getUTCDate()) + "/" + pad2(d.getUTCMonth() + 1);
}

function pitsportTitleOf(it) {
    if (!it) return "PitSport Live";
    var t = cleanTitle(it.titleText || "");
    if (!t && isArray(it.title)) {
        var parts = [];
        for (var i = 0; i < it.title.length; i++) {
            var seg = it.title[i];
            var txt = typeof seg === "string" ? cleanTitle(seg) : cleanTitle(seg && seg.text ? seg.text : "");
            if (txt) parts.push(txt);
        }
        t = parts.join(" vs ");
    }
    var sub = cleanTitle(it.subtitle || it.cardSubtitle || "");
    if (sub && t.toLowerCase().indexOf(sub.toLowerCase()) < 0) {
        t = t ? (t + " • " + sub) : sub;
    }
    return t || "PitSport Live";
}

function pitsportGetJson(url) {
    if (typeof httpRequest !== "function") return null;
    try {
        var res = httpRequest(url, {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Origin": PITSPORT_BASE,
                "Referer": PITSPORT_BASE + "/",
                "User-Agent": UA
            },
            timeout: 10000
        });
        if (res && res.isSuccessful && res.body) {
            return safeJson(res.body, null);
        }
    } catch (e) {}
    return null;
}

function parsePitsportList(html, mode, page, folderTitle) {
    var raw = safeJson(html, null);
    if (!raw || typeof raw !== "object" || !raw.data) {
        raw = pitsportGetJson(PITSPORT_API + "/live-now?t=" + Date.now());
    }
    var data = raw && raw.data ? raw.data : raw;
    var isUpMode = (mode === "upcoming");
    var list = isUpMode
        ? (data && isArray(data.upcoming) ? data.upcoming : [])
        : (data && isArray(data.live) ? data.live : []);
    /* API PitSport đôi lúc trả live=[] trong lần gọi đầu dù native vẫn
       đang có trận. Retry đồng bộ một lần để WebView không hiện danh sách 0. */
    if (!isUpMode && !list.length) {
        var retry = pitsportGetJson(PITSPORT_API + "/live-now?retry=1&t=" + Date.now());
        var retryData = retry && retry.data ? retry.data : retry;
        if (retryData && isArray(retryData.live) && retryData.live.length) {
            data = retryData;
            list = retryData.live;
        }
    }

    var baseItems = [];
    for (var i = 0; i < list.length; i++) {
        var it = list[i];
        if (!it) continue;
        var progId = String(it.programId || it.id || "");
        if (!progId) continue;
        var rawTitle = pitsportTitleOf(it);
        var league = cleanTitle(it.footer || it.cardFooter || it.competitionSlug || "PitSport");
        var timeStr = pitsportFormatTime(it.sessionStart);
        var thumb = pitsportAssetUrl(it.background || it.logo || "") || PITSPORT_LOGO;
        var pageUrl = PITSPORT_BASE + (it.href || ("/programs/" + progId));
        var isUpcoming = isUpMode || String(it.liveState || "").toLowerCase() === "upcoming";
        var displayTitle = isUpcoming
            ? ((timeStr ? "[" + timeStr + "] " : "") + rawTitle + (league ? " (" + league + ")" : ""))
            : (rawTitle + (league ? " (" + league + ")" : ""));
        var streamLabel = isUpcoming
            ? ("Lịch: " + (timeStr || "Sắp phát") + (it.hasVideo ? " • Có sẵn" : ""))
            : (league + (timeStr ? " • " + timeStr : ""));

        baseItems.push({
            key: "pitsport:" + progId,
            program_id: progId,
            match_id: progId,
            title: displayTitle,
            thumb: thumb,
            league: league,
            time: timeStr,
            stream_label: streamLabel,
            page_url: pageUrl,
            url: pageUrl,
            source: "pitsport",
            sport: String(it.competitionSlug || league || "multi").toLowerCase(),
            isUpcoming: isUpcoming,
            hasVideo: !!it.hasVideo,
            streams: []
        });
    }

    var base = {
        kind: "folder",
        source: "pitsport",
        sport: "multi",
        title: folderTitle || (isUpMode ? "PitSport • UPCOMING LIVE" : "PitSport • LIVE NOW"),
        logo: PITSPORT_LOGO,
        items: baseItems
    };

    var items = [];
    for (var j = 0; j < baseItems.length; j++) {
        var m = baseItems[j];
        var epCur = m.isUpcoming ? (m.time ? ("SẮP LIVE " + m.time) : "UPCOMING") : "LIVE";
        var desc = m.isUpcoming
            ? ("UPCOMING • " + (m.time || "Sắp phát") + " • " + (m.league || "PitSport") + (m.hasVideo ? " • Đã có link" : " • Chưa tới giờ phát"))
            : ("LIVE • " + (m.league || "PitSport") + (m.time ? " • " + m.time : "") + " • PitSport");
        items.push({
            id: "vx-pitsport-" + m.program_id,
            title: m.title,
            posterUrl: m.thumb || PITSPORT_LOGO,
            description: desc,
            quality: m.league || (m.isUpcoming ? "UPCOMING" : "LIVE"),
            episode_current: epCur,
            isCategory: false,
            isUpcoming: m.isUpcoming,
            datasend: payloadFor(base, m.key)
        });
    }

    var p = parseInt(page, 10) || 1;
    var per = 60;
    var start = (p - 1) * per;
    return JSON.stringify({
        items: items.slice(start, start + per),
        pagination: {
            currentPage: p,
            totalPages: Math.max(1, Math.ceil(items.length / per)),
            totalItems: items.length,
            itemsPerPage: per
        }
    });
}

function pitsportWatchStream(embedUrl) {
    var u = String(embedUrl || "").trim();
    if (!u) return null;
    if (isDirectMedia(u)) {
        return { url: u, headers: mediaHeaders(PITSPORT_EMBD_ORIGIN + "/"), source: "pitsport" };
    }
    var m = u.match(/\/embed\/([^/?&#]+)/i);
    if (!m || !m[1] || typeof httpRequest !== "function") return null;
    var watchId = m[1];
    try {
        var res = httpRequest(PITSPORT_EMBD_API, {
            method: "POST",
            headers: {
                "Accept": "application/json",
                "Content-Type": "application/json",
                "Origin": PITSPORT_EMBD_ORIGIN,
                "Referer": PITSPORT_EMBD_ORIGIN + "/",
                "User-Agent": UA
            },
            body: JSON.stringify({ watchId: watchId }),
            timeout: 10000
        });
        if (res && res.isSuccessful && res.body) {
            var j = safeJson(res.body, null);
            var hls = j && j.url ? String(j.url).trim() : "";
            if (/^https?:\/\//i.test(hls)) {
                return {
                    url: hls,
                    headers: mediaHeaders(PITSPORT_EMBD_ORIGIN + "/"),
                    source: "pitsport"
                };
            }
        }
    } catch (e) {}
    return null;
}

function pitsportCollectEmbedUrls(data, out) {
    if (!data || typeof data !== "object") return;
    var d = data.data ? data.data : data;
    if (d.video && d.video.embedUrl) {
        var v0 = String(d.video.embedUrl).trim();
        if (v0 && out.indexOf(v0) < 0) out.push(v0);
    }
    if (isArray(d.videos)) {
        for (var i = 0; i < d.videos.length; i++) {
            var vi = d.videos[i];
            var vu = vi && vi.embedUrl ? String(vi.embedUrl).trim() : "";
            if (vu && out.indexOf(vu) < 0) out.push(vu);
        }
    }
}

function pitsportResolveStreams(programId, pageUrl) {
    var pid = String(programId || "").trim();
    if (!pid && pageUrl) {
        var pm = String(pageUrl).match(/\/programs\/(\d+)/i);
        if (pm) pid = pm[1];
    }
    if (!pid) return [];
    var embeds = [];
    var playJson = pitsportGetJson(PITSPORT_API + "/programs/" + encodeURIComponent(pid) + "/play");
    pitsportCollectEmbedUrls(playJson, embeds);

    var progJson = pitsportGetJson(PITSPORT_API + "/programs/" + encodeURIComponent(pid));
    pitsportCollectEmbedUrls(progJson, embeds);

    var progData = progJson && progJson.data ? progJson.data : progJson;
    if (progData && isArray(progData.variants)) {
        var varCount = 0;
        for (var v = 0; v < progData.variants.length && varCount < 3; v++) {
            var vr = progData.variants[v];
            var vid = vr && vr.programId ? String(vr.programId) : "";
            if (!vid || vid === pid) continue;
            varCount++;
            var vPlay = pitsportGetJson(PITSPORT_API + "/programs/" + encodeURIComponent(vid) + "/play");
            pitsportCollectEmbedUrls(vPlay, embeds);
        }
    }

    var out = [];
    var seen = {};
    for (var k = 0; k < embeds.length && out.length < VIRTUAL_SERVERS; k++) {
        var st = pitsportWatchStream(embeds[k]);
        if (st && st.url && !seen[st.url]) {
            seen[st.url] = true;
            out.push(st);
        }
    }
    return out;
}

function motomundoEmbedUrls(html) {
    var text = String(html || "");
    var out = [];
    var re = /(?:data-src|src)=["']([^"']*embdlol\.st\/embed\/[^"']+)["']/gi;
    var m;
    while ((m = re.exec(text)) !== null) {
        var u = normalizeLink(decodeEntities(m[1]));
        if (out.indexOf(u) < 0) out.push(u);
    }
    return out;
}

function motomundoResolveStreams() {
    var html = foreignHtml(MOTOMUNDO_PAGE);
    var embeds = motomundoEmbedUrls(html);
    if (!embeds.length) embeds.push("https://embdlol.st/embed/01a1b00f-229c-71aa-b602-25bf6813652f");
    var out = [];
    for (var i = 0; i < embeds.length && out.length < VIRTUAL_SERVERS; i++) {
        var st = pitsportWatchStream(embeds[i]);
        if (st && st.url) {
            st.source = "motomundo";
            out.push(st);
        }
    }
    return normalizeStreams(out);
}

function probePlayableHls(candidates, referer) {
    var out = [];
    if (typeof httpRequest !== "function") return out;
    var headers = mediaHeaders(referer);
    for (var i = 0; i < candidates.length && out.length < VIRTUAL_SERVERS; i++) {
        var u = String(candidates[i] || "");
        if (!u) continue;
        try {
            var mr = httpRequest(u, { method: "GET", headers: headers, timeout: 5000 });
            if (!isHttpSuccess(mr) || !isM3u8Body(String(mr.body || ""))) continue;
            var lines = String(mr.body || "").split(/\r?\n/), seg = "";
            for (var j = 0; j < lines.length; j++) {
                var line = String(lines[j] || "").trim();
                if (!line || line.charAt(0) === "#" || /\.m3u8(?:[?#]|$)/i.test(line)) continue;
                seg = /^https?:\/\//i.test(line) ? line : u.replace(/[^/]+(?:\?.*)?$/, "") + line;
                break;
            }
            if (!seg) continue;
            var sr = httpRequest(seg, { method: "GET", headers: headers, timeout: 5000 });
            if (!isHttpSuccess(sr)) continue;
            var body = String(sr.body || "");
            var magic = body.slice(0, 16);
            /* Nếu là WebP thuần không có MPEG-TS sync byte 0x47 thì mới bỏ */
            if (/^RIFF[\s\S]{4}WEBP/i.test(magic)) {
                var isFakeTs = false;
                for (var wi = 12; wi < Math.min(body.length - 376, 512); wi++) {
                    if (body.charCodeAt(wi) === 0x47 && body.charCodeAt(wi + 188) === 0x47 && body.charCodeAt(wi + 376) === 0x47) {
                        isFakeTs = true;
                        break;
                    }
                }
                if (!isFakeTs) continue;
            }
            out.push({ url: u, headers: headers });
        } catch (e) {}
    }
    return out;
}

function playMotomundo(p, n) {
    var streams = normalizeStreams(p.streams);
    if (!streams.length) streams = foreignCachedStreams("motomundo|" + MOTOMUNDO_PAGE, motomundoResolveStreams);
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        if (streams[i].url && candidates.indexOf(streams[i].url) < 0) candidates.push(streams[i].url);
    }
    var referer = "https://embdlol.st/";
    /* Không chọn playlist chỉ vì manifest trả 200: Tonzoidio đôi lúc trả
       segment WebP/TikTok hoặc token 403. Kiểm tra media segment trước. */
    var alive = probePlayableHls(candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playPitsport(p, n) {
    var progId = String(p.program_id || p.match_id || "");
    var pageUrl = p.page_url || (progId ? (PITSPORT_BASE + "/programs/" + progId) : PITSPORT_BASE);
    var streams = normalizeStreams(p.streams);
    if (!streams.length) {
        streams = pitsportResolveStreams(progId, pageUrl);
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);

    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i] && streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    if (!candidates.length) return streamJson(BLANK_VIDEO, null, true);

    var referer = PITSPORT_EMBD_ORIGIN + "/";
    var pick = candidates[(n - 1) % candidates.length];
    if (pick && !p.isUpcoming) {
        reportAlive("pitsport", p.sport || "multi", pageUrl, p.title || "", p.thumb || "", [{ url: pick, headers: mediaHeaders(referer) }], referer);
    }
    return streamJson(pick || BLANK_VIDEO, mediaHeaders(referer), !pick);
}

function motomundoList() {
    var streamItems = [{
        key: "motomundo:motogp-2026-qatar",
        title: "MotoGP 2026 Round 20 • Qatar GP • Lusail",
        thumb: MOTOMUNDO_LOGO,
        league: "MotoGP",
        description: "MotoMundo • LIVE",
        source: "motomundo",
        sport: "motogp",
        page_url: MOTOMUNDO_PAGE,
        logo: MOTOMUNDO_LOGO,
        streams: []
    }];
    var base = {
        kind: "folder",
        source: "motomundo",
        sport: "motogp",
        title: "MotoMundo • MotoGP LIVE",
        logo: MOTOMUNDO_LOGO,
        items: streamItems
    };
    return JSON.stringify({ items: [{
        id: "vx-motomundo-motogp",
        title: streamItems[0].title,
        posterUrl: MOTOMUNDO_LOGO,
        description: "MotoMundo • MotoGP LIVE",
        quality: "LIVE",
        episode_current: "LIVE",
        isCategory: false,
        datasend: payloadFor(base, streamItems[0].key)
    }], pagination: { currentPage: 1, totalPages: 1, totalItems: 1, itemsPerPage: 20 } });
}

function foreignHtml(url) {
    var link = String(url || "");
    if (!/^https?:\/\//i.test(link)) return "";
    var host = link.split("/")[2] || "";
    try {
        var res = httpRequest(link, {
            method: "GET",
            headers: {
                "Accept": "text/html,application/xhtml+xml",
                "Referer": "https://" + host + "/",
                "User-Agent": UA
            },
            timeout: 6000
        });
        if (res && res.isSuccessful) return String(res.body || "");
    } catch (e) {}
    return "";
}

function foreignListJson(items, page, per) {
    var p = parseInt(page, 10) || 1;
    per = per || 60;
    var start = (p - 1) * per;
    return JSON.stringify({
        items: items.slice(start, start + per),
        pagination: {
            currentPage: p,
            totalPages: Math.max(1, Math.ceil(items.length / per)),
            totalItems: items.length,
            itemsPerPage: per
        }
    });
}

function foreignListItem(m, folderTitle, allItems) {
    var source = m.source || "fullmatch";
    var key = m.key || (source + ":" + (m.page_url || m.title || ""));
    var list = isArray(allItems) && allItems.length ? allItems : [m];
    var base = {
        kind: "folder",
        source: source,
        sport: m.sport || "",
        title: folderTitle || "Live Nước Ngoài",
        logo: m.logo || FULLMATCH_LOGO,
        items: list
    };
    return {
        id: "vx-" + source + "-" + hashKey(key),
        title: m.title,
        posterUrl: m.thumb || m.logo || "",
        description: m.description || "Replay",
        quality: "FULL",
        episode_current: "REPLAY",
        isCategory: false,
        isReplay: true,
        datasend: payloadFor(base, key)
    };
}

function fullracesItems(html, includeRe, excludeRe, label, sport) {
    var text = String(html || "");
    var starts = [];
    var find = /<div class="short_item\b/g;
    var hit;
    while ((hit = find.exec(text)) !== null) starts.push(hit.index);
    var out = [];
    for (var i = 0; i < starts.length; i++) {
        var block = text.slice(starts[i], i + 1 < starts.length ? starts[i + 1] : text.length);
        var href = matchAttr(block, /<div class="poster">[\s\S]*?<a[^>]+href="([^"]+)"/i);
        if (!href) href = matchAttr(block, /<h3><a[^>]+href="([^"]+)"/i);
        if (!href) continue;
        var title = matchText(block, /<h3><a[^>]*>([\s\S]*?)<\/a>/i);
        if (!title) continue;
        var league = matchText(block, /<div class="short_cat"><a[^>]*>([\s\S]*?)<\/a>/i);
        var thumb = matchAttr(block, /<div class="poster">[\s\S]*?<img[^>]+src="([^"]+)"/i);
        var desc = matchText(block, /<div class="short_descr">[\s\S]*?<p>([\s\S]*?)<\/p>/i);
        var hay = (title + " " + league).toLowerCase();
        if (includeRe && !includeRe.test(hay)) continue;
        if (excludeRe && excludeRe.test(hay)) continue;
        var pageUrl = resolveUrl(FULLRACES_BASE + "/", href);
        out.push({
            key: "fullraces:" + pageUrl,
            title: title,
            thumb: normalizeLink(thumb),
            league: league,
            description: (league ? league + " • " : "") + "Replay",
            source: "fullraces",
            sport: sport || "motorsport",
            page_url: pageUrl,
            tab: "",
            logo: FULLRACES_LOGO
        });
    }
    return out;
}

function fmsItems(html, label, sport, tab) {
    var text = String(html || "");
    var blocks = text.match(/<article\b[\s\S]*?<\/article>/gi) || [];
    var out = [];
    for (var i = 0; i < blocks.length; i++) {
        var block = blocks[i];
        var href = matchAttr(block, /<h[23][^>]*class="[^"]*entry-title[^"]*"[^>]*>[\s\S]*?<a[^>]+href="([^"]+)"/i);
        if (!href) href = matchAttr(block, /<h[23][^>]*>[\s\S]*?<a[^>]+href="([^"]+)"/i);
        if (!href) continue;
        var title = matchText(block, /<h[23][^>]*class="[^"]*entry-title[^"]*"[^>]*>([\s\S]*?)<\/h[23]>/i);
        if (!title) title = matchText(block, /<h[23][^>]*>([\s\S]*?)<\/h[23]>/i);
        if (!title) continue;
        var thumb = "";
        var imgs = block.match(/<img[^>]+>/gi) || [];
        for (var j = 0; j < imgs.length; j++) {
            var u = matchAttr(imgs[j], /(?:data-src|src)="([^"]+)"/i);
            if (/^https?:\/\//i.test(u) && u.indexOf("data:") < 0) {
                thumb = u;
                break;
            }
        }
        var pageUrl = resolveUrl(FULLMATCH_BASE + "/", href);
        out.push({
            key: "fullmatch:" + pageUrl,
            title: title,
            thumb: normalizeLink(thumb),
            league: label || "",
            description: (label ? label + " • " : "") + "Replay",
            source: "fullmatch",
            sport: sport || "football",
            page_url: pageUrl,
            tab: tab || "full-match",
            logo: FULLMATCH_LOGO
        });
    }
    return out;
}

function readJsString(s, pos) {
    var q = s.charAt(pos);
    if (q !== "'" && q !== '"') return null;
    var out = "";
    var i = pos + 1;
    while (i < s.length) {
        var ch = s.charAt(i);
        if (ch === "\\") {
            var n = s.charAt(i + 1);
            if (n === "n") out += "\n";
            else if (n === "r") out += "\r";
            else if (n === "t") out += "\t";
            else out += n;
            i += 2;
        } else if (ch === q) {
            return { value: out, end: i + 1 };
        } else {
            out += ch;
            i++;
        }
    }
    return null;
}

function unpackEvalPacker(html) {
    var s = String(html || "");
    var evalAt = s.indexOf("eval(function(p,a,c,k,e,d)");
    var at = s.indexOf("}('", evalAt >= 0 ? evalAt : 0);
    if (at < 0) return "";
    var payload = readJsString(s, at + 2);
    if (!payload) return "";
    var pos = payload.end;
    var rest = s.slice(pos);
    var meta = rest.match(/^\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*/);
    if (!meta) return "";
    var base = parseInt(meta[1], 10);
    var count = parseInt(meta[2], 10);
    pos += meta[0].length;
    var keys = readJsString(s, pos);
    if (!keys) return "";
    var words = keys.value.split("|");
    var dict = {};
    function enc(c) {
        return (c < base ? "" : enc(parseInt(c / base, 10))) + ((c = c % base) > 35 ? String.fromCharCode(c + 29) : c.toString(36));
    }
    for (var i = count - 1; i >= 0; i--) dict[enc(i)] = words[i] || enc(i);
    return payload.value.replace(/\b\w+\b/g, function (token) {
        return Object.prototype.hasOwnProperty.call(dict, token) ? dict[token] : token;
    });
}

function okRuUrls(html) {
    var s = decodeEntities(String(html || "")).replace(/\\\//g, "/");
    var re = /(?:https?:)?\/\/(?:www\.)?ok\.ru\/videoembed\/(\d+)/gi;
    var out = [];
    var m;
    while ((m = re.exec(s)) !== null) {
        var u = "https://ok.ru/videoembed/" + m[1];
        if (out.indexOf(u) < 0) out.push(u);
    }
    return out;
}

function okRuHeaders() {
    return {
        "Referer": "https://ok.ru/",
        "Origin": "https://ok.ru",
        "Accept": "*/*",
        "User-Agent": UA
    };
}

var OKRU_STREAM_CACHE = {};

function okRuStreams(embedUrl) {
    var url = String(embedUrl || "");
    if (!/^https?:\/\//i.test(url)) return [];
    var now = Date.now();
    var cached = OKRU_STREAM_CACHE[url];
    if (cached && cached.exp > now) return cached.streams;
    var html = foreignHtml(url);
    var out = [];
    var seen = {};
    function add(u) {
        u = normalizeLink(decodeEntities(String(u || ""))).replace(/\\\//g, "/").replace(/\\u0026/gi, "&");
        if (!/^https?:\/\//i.test(u) || seen[u]) return;
        seen[u] = 1;
        out.push({ url: u, headers: okRuHeaders(), server: out.length + 1, source: "okru" });
    }
    if (html) {
        var text = decodeEntities(html).replace(/\\u0026/gi, "&").replace(/\\\//g, "/");
        var hls = text.match(/"ondemandHls"\s*:\s*"([^"]+)"/i);
        if (!hls) hls = text.match(/"hlsManifestUrl"\s*:\s*"([^"]+)"/i);
        if (hls) add(hls[1]);
        var videoAt = text.indexOf('"videos":[');
        if (videoAt >= 0) {
            var vtext = text.slice(videoAt, videoAt + 40000);
            var vend = vtext.indexOf("]");
            if (vend > 0) vtext = vtext.slice(0, vend);
            var rank = { full: 0, hd: 1, sd: 2, low: 3, lowest: 4, mobile: 5 };
            var best = "";
            var bestRank = 999;
            var vr = /"name":"([^"]+)","url":"([^"]+)"/g;
            var vm;
            while ((vm = vr.exec(vtext)) !== null) {
                var vname = String(vm[1] || "").toLowerCase();
                var vrank = rank[vname] !== undefined ? rank[vname] : 50;
                if (vrank < bestRank) {
                    best = vm[2];
                    bestRank = vrank;
                }
            }
            if (best) add(best);
        }
        if (!out.length) {
            var direct = text.match(/https?:\/\/[^"'\s<>]+?\.m3u8(?:\?[^"'\s<>]*)?/i);
            if (direct) add(direct[0]);
        }
    }
    OKRU_STREAM_CACHE[url] = {
        streams: out,
        exp: now + (out.length ? 300000 : 60000)
    };
    return out;
}

var FOREIGN_STREAM_CACHE = {};

function foreignCachedStreams(key, loader) {
    var now = Date.now();
    var cached = FOREIGN_STREAM_CACHE[key];
    if (cached && cached.exp > now) return cached.streams;
    var streams = [];
    try { streams = loader() || []; } catch (e) { streams = []; }
    FOREIGN_STREAM_CACHE[key] = {
        streams: streams,
        exp: now + (streams.length ? 300000 : 60000)
    };
    return streams;
}

function fullracesStreams(pageUrl) {
    var html = foreignHtml(pageUrl);
    var urls = okRuUrls(html);
    var out = [];
    for (var i = 0; i < urls.length && i < 2; i++) {
        out = out.concat(okRuStreams(urls[i]));
        if (out.length >= 2) break;
    }
    if (!out.length) {
        var direct = extractStreamFromHtml(html);
        if (direct) out.push({ url: direct, headers: mediaHeaders(pageUrl), source: "fullraces" });
    }
    return normalizeStreams(out);
}

function fmsEmbedStreams(src) {
    var html = foreignHtml(src);
    if (!html) return [];
    var unpacked = unpackEvalPacker(html);
    var scan = (unpacked || "") + "\n" + html;
    var urls = okRuUrls(scan);
    var out = [];
    for (var i = 0; i < urls.length && i < 2; i++) {
        out = out.concat(okRuStreams(urls[i]));
        if (out.length >= 2) break;
    }
    if (!out.length) {
        var direct = extractStreamFromHtml(scan);
        if (direct) out.push({ url: direct, headers: mediaHeaders(src), source: "fullmatch" });
    }
    return out;
}

function fmsStreams(pageUrl, tab) {
    var url = appendQuery(pageUrl, "tab=" + encodeURIComponent(tab || "full-match"));
    var html = foreignHtml(url);
    var re = /<iframe\b[^>]*\bsrc=["']([^"']+)["']/gi;
    var m;
    var out = [];
    var count = 0;
    while ((m = re.exec(html)) !== null && count < 3) {
        var src = normalizeLink(decodeEntities(m[1]));
        if (!/^https?:\/\//i.test(src)) continue;
        if (/ko-fi\.com|facebook\.com|twitter\.com|youtube\.com|google\.com/i.test(src)) continue;
        count++;
        if (/ok\.ru\/videoembed/i.test(src)) out = out.concat(okRuStreams(src));
        else out = out.concat(fmsEmbedStreams(src));
        if (out.length >= 2) break;
    }
    if (!out.length) {
        var direct = extractStreamFromHtml(html);
        if (direct) out.push({ url: direct, headers: mediaHeaders(url), source: "fullmatch" });
    }
    return normalizeStreams(out);
}

function probeForeignMedia(candidates, referer) {
    var headers = mediaHeaders(referer);
    var out = [];
    for (var i = 0; i < candidates.length; i++) {
        var u = String(candidates[i] || "");
        if (!/^https?:\/\//i.test(u)) continue;
        out.push({ url: u, headers: headers });
    }
    return out;
}

function probeCachedForeign(key, candidates, referer) {
    var now = Date.now();
    var cached = PROBE_CACHE[key];
    if (cached && cached.exp > now) return cached.alive;
    var alive = probeForeignMedia(candidates, referer);
    PROBE_CACHE[key] = {
        alive: alive,
        exp: now + (alive.length ? 20000 : 10000)
    };
    return alive;
}

function playForeignStreams(p, n, source, streams) {
    streams = streams || [];
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i] && streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    if (!candidates.length) return streamJson(BLANK_VIDEO, null, true);
    var pageUrl = baseUrl(p.page_url || "");
    var referer = "https://ok.ru/";
    var key = source + "|" + pageUrl + "|" + candidates.join("|");
    var alive = probeCachedForeign(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive(source, p.sport || "", pageUrl, p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playFullraces(p, n) {
    var pageUrl = baseUrl(p.page_url || "");
    var streams = normalizeStreams(p.streams);
    if (!streams.length) {
        try { streams = foreignCachedStreams("fullraces|" + pageUrl, function () { return fullracesStreams(pageUrl); }); } catch (e) { streams = []; }
    }
    return playForeignStreams(p, n, "fullraces", streams);
}

function playFullmatch(p, n) {
    var pageUrl = baseUrl(p.page_url || "");
    var tab = p.tab || "full-match";
    var streams = normalizeStreams(p.streams);
    if (!streams.length) {
        try { streams = foreignCachedStreams("fullmatch|" + pageUrl + "|" + tab, function () { return fmsStreams(pageUrl, tab); }); } catch (e) { streams = []; }
    }
    return playForeignStreams(p, n, "fullmatch", streams);
}

function parseGavangDetail(html, url, q) {
    var title = matchText(html, /<h1[^>]*>([\s\S]*?)<\/h1>/);
    if (!title) title = matchAttr(html, /<meta[^>]*property="og:title"[^>]*content="([^"]*)"/);
    if (!title) title = matchText(html, /<title[^>]*>([\s\S]*?)<\/title>/);
    title = cleanTitle(title);
    var poster = normalizeLink(matchAttr(html, /<meta[^>]*property="og:image"[^>]*content="([^"]*)"/)) || GAVANG_LOGO;
    var description = matchText(html, /<h2[^>]*>([\s\S]*?)<\/h2>/);
    var league = matchText(html, /<span[^>]*class="[^"]*bals-competition-name[^"]*"[^>]*>([\s\S]*?)<\/span>/);
    var ids = [];
    for (var s = 1; s <= VIRTUAL_SERVERS; s++) {
        ids.push({
            name: "Server " + s,
            url: appendQuery(url, "vx_server=" + s)
        });
    }
    return JSON.stringify({
        id: url,
        title: title || "Trực tiếp Gà Vàng TV",
        posterUrl: "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/background.jpg",
        backdropUrl: "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/background.jpg",
        description: description || league || "Trực tiếp Gà Vàng TV",
        category: league || "",
        episode_current: "LIVE",
        servers: [{
            name: "Server live",
            episodes: [{
                name: "Trực tiếp",
                slug: "live",
                thumb: poster,
                id: ids[0].url,
                ids: ids
            }]
        }]
    });
}

function parsePhalangDetail(html, url, q) {
    var title = q.title || "Trực tiếp Phá Làng TV";
    var poster = normalizeLink(q.poster || "") || PHALANG_LOGO;
    var league = q.league || "";
    var time = q.time || "";
    var ids = [];
    for (var s = 1; s <= VIRTUAL_SERVERS; s++) {
        ids.push({
            name: "Server " + s,
            url: appendQuery(url, "vx_server=" + s)
        });
    }
    return JSON.stringify({
        id: url,
        title: title,
        posterUrl: "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/background.jpg",
        backdropUrl: "https://vaxplugins.alokillgtv05.workers.dev/tv/vaxlive/img/background.jpg",
        description: league + (time ? " • " + time : "") + " • Trực tiếp",
        category: league,
        episode_current: "LIVE",
        servers: [{
            name: "Server live",
            episodes: [{
                name: "Trực tiếp",
                slug: "live",
                thumb: poster,
                id: ids[0].url,
                ids: ids
            }]
        }]
    });
}

function parseFolderPayload(s) {
    s = String(s || "").trim();
    if (s.charAt(0) !== "{") return null;
    try {
        var o = JSON.parse(s);
        if (!o || o.vaxlive !== 2) return null;
    if (!isArray(o.items)) o.items = [];
        return o;
    } catch (e) {}
    return null;
}

function payloadFor(base, clicked) {
    return JSON.stringify({
        vaxlive: 2,
        kind: base.kind,
        source: base.source,
        sport: base.sport,
        title: base.title,
        logo: base.logo,
        clicked: clicked,
        lazy: !!base.lazy,
        listSlug: base.listSlug || "",
        items: base.items || []
    });
}

var B64URL = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
var B64STD = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function b64urlEncode(str) {
    var s;
    try { s = encodeURIComponent(String(str || "")); } catch (e) { s = String(str || ""); }
    var out = "";
    for (var i = 0; i < s.length; i += 3) {
        var c1 = s.charCodeAt(i);
        var c2 = s.charCodeAt(i + 1);
        var c3 = s.charCodeAt(i + 2);
        out += B64URL.charAt(c1 >> 2);
        out += B64URL.charAt(((c1 & 3) << 4) | ((isNaN(c2) ? 0 : c2) >> 4));
        if (isNaN(c2)) break;
        out += B64URL.charAt(((c2 & 15) << 2) | ((isNaN(c3) ? 0 : c3) >> 6));
        if (isNaN(c3)) break;
        out += B64URL.charAt(c3 & 63);
    }
    return out;
}

function b64urlDecode(str) {
    var s = String(str || "").replace(/-/g, "+").replace(/_/g, "/");
    var out = "";
    var buf = 0;
    var bits = 0;
    for (var i = 0; i < s.length; i++) {
        var v = B64STD.indexOf(s.charAt(i));
        if (v < 0) continue;
        buf = ((buf << 6) | v) & 0xFFFFFF;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out += String.fromCharCode((buf >> bits) & 255);
            buf &= (1 << bits) - 1;
        }
    }
    try { return decodeURIComponent(out); } catch (e) { return out; }
}

function payloadUrl(base, payload) {
    return appendQuery(base, "vx_payload=" + b64urlEncode(JSON.stringify(payload)));
}

function folderItemStreams(folder, m) {
    var source = folder.source || m.source || "";
    if (m.source && (folder.source === "fullraces" || folder.source === "fullmatch" || folder.source === "pitsport")) source = m.source;
    var existing = normalizeStreams(m.streams);
    if (existing.length) return existing;
    try {
        if (source === "pitsport") {
            var psId = m.program_id || m.match_id || m.id || "";
            return psId ? pitsportResolveStreams(psId, m.page_url || "") : [];
        }
        var pageUrl = baseUrl(m.page_url || "");
        if (!pageUrl) return [];
        if (source === "fullraces") {
            return foreignCachedStreams("fullraces|" + pageUrl, function () { return fullracesStreams(pageUrl); });
        }
        if (source === "fullmatch") {
            var tab = m.tab || "full-match";
            return foreignCachedStreams("fullmatch|" + pageUrl + "|" + tab, function () { return fmsStreams(pageUrl, tab); });
        }
    } catch (e) {}
    return [];
}

function buildFolderDetail(folder, clickedUrl) {
    var list = (folder.items || []).slice();
    var clicked = cleanUrl(clickedUrl);
    if (!list.length) {
        return JSON.stringify({
            id: folder.clicked || folder.listSlug || clicked || folder.title || "empty-folder",
            title: folder.title || "Danh sách trận",
            posterUrl: folder.logo || GAVANG_LOGO,
            backdropUrl: folder.logo || GAVANG_LOGO,
            description: (folder.title || "Nguồn này") + " • Hiện chưa có trận đang phát trực tiếp",
            category: "Trực tiếp",
            episode_current: "0 trận",
            servers: []
        });
    }
    var at = -1;
    for (var i = 0; i < list.length; i++) {
        if (itemMatches(list[i], clicked)) { at = i; break; }
    }
    if (at < 0 && folder.clicked) {
        for (var k = 0; k < list.length; k++) {
            if (itemMatches(list[k], folder.clicked)) { at = k; break; }
        }
    }
    if (at < 0) at = 0;
    if (at > 0) {
        var first = list.splice(at, 1)[0];
        list.unshift(first);
    }

    var special = folder.source === "fullraces" || folder.source === "fullmatch";
    if (special && list.length && typeof window === "undefined") {
        var clickedStreams = folderItemStreams(folder, list[0]);
        if (clickedStreams.length) list[0].streams = clickedStreams;
    }

    var episodes = [];
    for (var j = 0; j < list.length; j++) {
        var ep = buildEpisode(folder, list[j], episodes.length);
        if (ep) episodes.push(ep);
    }
    if (!episodes.length) {
        return JSON.stringify({
            id: folder.clicked || folder.listSlug || folder.title || "empty-folder",
            title: folder.title || "Danh sách trận",
            posterUrl: folder.logo || GAVANG_LOGO,
            backdropUrl: folder.logo || GAVANG_LOGO,
            description: (folder.title || "Nguồn này") + " • Hiện chưa có trận đang phát trực tiếp",
            category: "Trực tiếp",
            episode_current: "0 trận",
            servers: []
        });
    }

    var current = list[0];
    var unit = special ? "mục" : "trận";
    var title = current.title || folder.title || "Danh sách trận";
    var poster = current.thumb || folder.logo || "";
    var desc = (folder.title ? folder.title + " • " : "") + episodes.length + " " + unit + " • Tự chuyển server";
    return JSON.stringify({
        id: current.key || current.url || folder.title || title,
        title: title,
        posterUrl: poster,
        backdropUrl: poster,
        description: desc,
        category: current.league || "Trực tiếp",
        episode_current: episodes.length + " " + unit,
        servers: [{ name: "Danh sách trận", episodes: episodes }]
    });
}

function compactStreamUrls(raw) {
    var out = [];
    if (!isArray(raw)) return out;
    for (var i = 0; i < raw.length; i++) {
        var s = raw[i];
        var u = typeof s === "string" ? s : (s && (s.url || s.stream_url));
        u = String(u || "").trim();
        if (!/^https?:\/\//i.test(u)) continue;
        if (out.indexOf(u) < 0) out.push(u);
    }
    return out;
}

function buildEpisode(folder, m, idx) {
    var ids = [];
    var epId = "";
    var ds = "";
    var source = folder.source || m.source || "";
    if (m.source && (folder.source === "fullraces" || folder.source === "fullmatch")) source = m.source;

    if (source === "motomundo") {
        var mmStreams = compactStreamUrls(m.streams);
        for (var nm = 1; nm <= VIRTUAL_SERVERS; nm++) {
            var pm = {
                vaxlive: 2,
                kind: "motomundo",
                server: nm,
                source: "motomundo",
                title: m.title || "MotoMundo MotoGP LIVE",
                thumb: m.thumb || MOTOMUNDO_LOGO,
                page_url: MOTOMUNDO_PAGE,
                sport: "motogp",
                streams: mmStreams
            };
            ids.push({ name: "Server " + nm, url: payloadUrl(LIVE_WORKER + "/live?limit=1", pm) });
        }
        epId = ids[0].url;
    } else if (source === "chuoichien") {
        var cstreams = compactStreamUrls(m.streams);
        if (!cstreams.length) return null;
        for (var nc = 1; nc <= VIRTUAL_SERVERS; nc++) {
            var pc = {
                vaxlive: 2,
                kind: "chuoichien",
                server: nc,
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: m.page_url || "",
                sport: folder.sport || m.sport || "",
                streams: cstreams
            };
            ids.push({
                name: "Server " + nc,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pc)
            });
        }
        epId = ids[0].url;
    } else if (source === "colatv") {
        var vstreams = compactStreamUrls(m.streams);
        if (!vstreams.length) return null;
        for (var nv = 1; nv <= VIRTUAL_SERVERS; nv++) {
            var pv = {
                vaxlive: 2,
                kind: "colatv",
                server: nv,
                source: "colatv",
                match_key: m.match_key || matchKey(m.page_url || ""),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: folder.sport || m.sport || "",
                streams: vstreams
            };
            ids.push({
                name: "Server " + nv,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pv)
            });
        }
        epId = ids[0].url;
    } else if (source === "s8tv") {
        var s8streams = compactStreamUrls(m.streams);
        var s8fixture = m.fixture_id || m.id || "";
        if (!s8fixture) return null;
        for (var ns = 1; ns <= VIRTUAL_SERVERS; ns++) {
            var ps = {
                vaxlive: 2,
                kind: "s8tv",
                server: ns,
                source: "s8tv",
                fixture_id: String(s8fixture),
                stream_key: m.stream_key || "",
                match_key: m.match_key || String(s8fixture),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: folder.sport || m.sport || "football",
                streams: s8streams
            };
            ids.push({
                name: "Server " + ns,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", ps)
            });
        }
        epId = ids[0].url;
    } else if (source === "saoketv") {
        var skStreams = compactStreamUrls(m.streams);
        var skMatch = m.match_id || m.id || "";
        if (!skMatch) return null;
        for (var nk = 1; nk <= VIRTUAL_SERVERS; nk++) {
            var pk = {
                vaxlive: 2,
                kind: "saoketv",
                server: nk,
                source: "saoketv",
                match_id: String(skMatch),
                match_key: m.match_key || String(skMatch),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: folder.sport || m.sport || "football",
                streams: skStreams
            };
            ids.push({
                name: "Server " + nk,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pk)
            });
        }
        epId = ids[0].url;
    } else if (source === "giovang") {
        var gvMatch = m.match_id || m.id || "";
        var gvPage = m.page_url || "";
        if (!gvMatch && !gvPage) return null;
        for (var ng = 1; ng <= VIRTUAL_SERVERS; ng++) {
            var pg = {
                vaxlive: 2,
                kind: "giovang",
                server: ng,
                source: "giovang",
                match_id: String(gvMatch),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(gvPage),
                sport: folder.sport || m.sport || "football"
            };
            ids.push({
                name: "Server " + ng,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pg)
            });
        }
        epId = ids[0].url;
    } else if (source === "khoga") {
        var khStreams = compactStreamUrls(m.streams);
        var khId = m.match_id || m.id || "";
        if (!khId && !m.page_url) return null;
        for (var nh = 1; nh <= VIRTUAL_SERVERS; nh++) {
            var ph = {
                vaxlive: 2,
                kind: "khoga",
                server: nh,
                source: "khoga",
                match_id: String(khId),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: folder.sport || m.sport || "football",
                streams: khStreams
            };
            ids.push({
                name: "Server " + nh,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", ph)
            });
        }
        epId = ids[0].url;
    } else if (source === "sutbong") {
        var sbMatch = m.match_id || m.id || "";
        if (!sbMatch && !m.page_url) return null;
        for (var ns = 1; ns <= VIRTUAL_SERVERS; ns++) {
            var ps = {
                vaxlive: 2,
                kind: "sutbong",
                server: ns,
                source: "sutbong",
                match_id: String(sbMatch),
                post_id: String(m.post_id || ""),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: folder.sport || m.sport || "football",
                streams: compactStreamUrls(m.streams)
            };
            ids.push({
                name: "Server " + ns,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", ps)
            });
        }
        epId = ids[0].url;
    } else if (source === "vuasanco") {
        var vcMatch = m.match_id || m.id || "";
        if (!vcMatch && !m.page_url) return null;
        for (var nv = 1; nv <= VIRTUAL_SERVERS; nv++) {
            var pv = {
                vaxlive: 2,
                kind: "vuasanco",
                server: nv,
                source: "vuasanco",
                match_id: String(vcMatch),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: "football",
                streams: compactStreamUrls(m.streams)
            };
            ids.push({
                name: "Server " + nv,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pv)
            });
        }
        epId = ids[0].url;
    } else if (source === "xoilac1") {
        var xcMatch = m.match_id || m.id || "";
        if (!xcMatch && !m.page_url) return null;
        for (var nx = 1; nx <= VIRTUAL_SERVERS; nx++) {
            var px = {
                vaxlive: 2,
                kind: "xoilac1",
                server: nx,
                source: "xoilac1",
                match_id: String(xcMatch),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: "football",
                streams: compactStreamUrls(m.streams)
            };
            ids.push({
                name: "Server " + nx,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", px)
            });
        }
        epId = ids[0].url;
    } else if (source === "xoilac2") {
        var x2Match = m.match_id || m.id || "";
        if (!x2Match && !m.page_url) return null;
        for (var n2 = 1; n2 <= VIRTUAL_SERVERS; n2++) {
            var p2 = {
                vaxlive: 2,
                kind: "xoilac2",
                server: n2,
                source: "xoilac2",
                match_id: String(x2Match),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                sport: "football",
                streams: compactStreamUrls(m.streams)
            };
            ids.push({
                name: "Server " + n2,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", p2)
            });
        }
        epId = ids[0].url;
    } else if (source === "pitsport") {
        var psProg = m.program_id || m.match_id || m.id || "";
        if (!psProg && !m.page_url) return null;
        var psStreams = normalizeStreams(m.streams);
        for (var nps = 1; nps <= VIRTUAL_SERVERS; nps++) {
            var pps = {
                vaxlive: 2,
                kind: "pitsport",
                server: nps,
                source: "pitsport",
                program_id: String(psProg),
                match_id: String(psProg),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || (PITSPORT_BASE + "/programs/" + psProg)),
                sport: folder.sport || m.sport || "multi",
                isUpcoming: !!m.isUpcoming,
                streams: psStreams
            };
            ids.push({
                name: "Server " + nps,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", pps)
            });
        }
        epId = ids[0].url;
    } else if (source === "strmfree") {
        var sfKey = m.stream_key || "";
        if (!sfKey) return null;
        var sfCat = m.category || m.sport || "";
        for (var nsf = 1; nsf <= 3; nsf++) {
            var psf = {
                vaxlive: 2,
                kind: "strmfree",
                server: nsf,
                source: "strmfree",
                stream_key: String(sfKey),
                category: String(sfCat),
                title: m.title || "",
                thumb: m.thumb || "",
                sport: m.category || folder.sport || "",
                isUpcoming: !!m.isUpcoming,
                streams: []
            };
            ids.push({
                name: "Server " + nsf,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", psf)
            });
        }
        epId = ids[0].url;
    } else if (source === "fullraces" || source === "fullmatch") {
        var foreignPage = m.page_url || "";
        if (!foreignPage) return null;
        var foreignTab = m.tab || "full-match";
        var foreignStreams = normalizeStreams(m.streams);
        for (var nx = 1; nx <= VIRTUAL_SERVERS; nx++) {
            var px = {
                vaxlive: 2,
                kind: source,
                server: nx,
                source: source,
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(foreignPage),
                sport: folder.sport || m.sport || "",
                tab: m.tab || "",
                streams: foreignStreams
            };
            ids.push({
                name: "Server " + nx,
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", px)
            });
        }
        epId = ids[0].url;
    } else if (source === "d1") {
        var streams = normalizeStreams(m.streams);
        if (!streams.length) return null;
        var totalD1 = Math.min(VIRTUAL_SERVERS, streams.length);
        for (var n = 1; n <= totalD1; n++) {
            var p1 = {
                vaxlive: 2,
                kind: "d1",
                server: n,
                source: m.source || "d1",
                match_key: m.match_key || matchKey(m.page_url || ""),
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: baseUrl(m.page_url || ""),
                streams: streams
            };
            ids.push({
                name: "Server " + n + (streams[n - 1] && streams[n - 1].source ? " • " + streams[n - 1].source : ""),
                url: payloadUrl(LIVE_WORKER + "/live?limit=1", p1)
            });
        }
        epId = ids[0].url;
    } else if (source === "phalang") {
        var src = m.source_live || m.u || "";
        var apiUrl = m.api_url || m.url || "";
        var webUrl = m.page_url || PHALANG_REFERER;
        if (!src && !apiUrl) return null;
        for (var n2 = 1; n2 <= VIRTUAL_SERVERS; n2++) {
            var p2 = {
                vaxlive: 2,
                kind: "phalang",
                u: src,
                match_id: m.match_id || "",
                api_url: apiUrl,
                server: n2,
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: webUrl,
                sport: folder.sport || ""
            };
            ids.push({
                name: "Server " + n2,
                url: payloadUrl(apiUrl || webUrl || PHALANG_BASE, p2)
            });
        }
        epId = ids[0].url;
    } else {
        if (!m.url) return null;
        for (var n3 = 1; n3 <= VIRTUAL_SERVERS; n3++) {
            var p3 = {
                vaxlive: 2,
                kind: "gavang",
                server: n3,
                title: m.title || "",
                thumb: m.thumb || "",
                page_url: m.url,
                sport: folder.sport || ""
            };
            ids.push({
                name: "Server " + n3,
                url: payloadUrl(m.url, p3)
            });
        }
        epId = ids[0].url;
    }

    return {
        name: pad2(idx + 1) + ". " + (m.title || ("Trận " + (idx + 1))) + (m.stream_label ? " • " + m.stream_label : ""),
        slug: "tran-" + (idx + 1),
        backdrop: m.thumb || folder.logo || "",
        thumb: m.thumb || folder.logo || "",
        id: epId,
        datasend: ds,
        ids: ids
    };
}

function itemMatches(m, clicked) {
    if (!m || !clicked) return false;
    if (m.key && m.key === clicked) return true;
    if (m.url && sameMatchUrl(m.url, clicked)) return true;
    return false;
}

function mergeHeaders(base, extra) {
    var out = {};
    var k;
    if (base) for (k in base) if (Object.prototype.hasOwnProperty.call(base, k)) out[k] = base[k];
    if (extra) for (k in extra) if (Object.prototype.hasOwnProperty.call(extra, k)) out[k] = extra[k];
    return out;
}

function resolveUrl(base, rel) {
    var r = String(rel || "").trim();
    if (!r) return "";
    if (/^https?:\/\//i.test(r)) return r;
    if (r.indexOf("//") === 0) return "https:" + r;
    var b = String(base || "").replace(/#.*$/, "");
    var originMatch = b.match(/^https?:\/\/[^\/]+/i);
    var origin = originMatch ? originMatch[0] : "";
    if (r.charAt(0) === "/") return origin + r;
    var path = origin ? b.substring(origin.length) : b;
    path = path.replace(/[?#].*$/, "");
    var dir = path.substring(0, path.lastIndexOf("/") + 1);
    var parts = (dir + r).split("/");
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var p = parts[i];
        if (!p || p === ".") continue;
        if (p === "..") { if (out.length) out.pop(); continue; }
        out.push(p);
    }
    return origin + "/" + out.join("/");
}

function playlistUris(body) {
    var lines = String(body || "").split(/\r?\n/);
    var out = [];
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line || line.charAt(0) === "#") continue;
        out.push(line);
    }
    return out;
}

function isHttpSuccess(res) {
    if (!res) return false;
    if (res.isSuccessful === false) return false;
    var st = Number(res.status !== undefined ? res.status : res.statusCode);
    if (!isNaN(st) && st > 0 && (st < 200 || st > 299)) return false;
    return true;
}

function isM3u8Body(body) {
    var s = String(body || "").replace(/^\uFEFF/, "").replace(/^\s+/, "");
    return s.indexOf("#EXTM3U") === 0;
}

function validateHls(url, headers, depth, allowVod) {
    if (depth > 1) return false;
    var res = httpRequest(url, {
        method: "GET",
        headers: headers,
        timeout: 4000
    });
    if (!isHttpSuccess(res)) return false;
    var body = String(res.body || "");
    if (!isM3u8Body(body)) return false;
    if (/#EXT-X-ERROR/i.test(body)) return false;
    if (!allowVod && /#EXT-X-ENDLIST/i.test(body)) return false;
    var uris = playlistUris(body);
    return uris.length > 0;
}

function validateD1Stream(url, headers, allowVod) {
    if (typeof httpRequest !== "function") return true;
    if (typeof window !== "undefined" && typeof window.fetchAll !== "function") return true;
    var u = String(url || "");
    if (!/^https?:\/\//i.test(u)) return false;
    var h = headers || { "User-Agent": UA };
    try {
        if (/\.m3u8?(\?|#|$)/i.test(u) || /\/hls\//i.test(u)) {
            return validateHls(u, h, 0, allowVod);
        }
        var res = httpRequest(u, {
            method: "GET",
            headers: mergeHeaders(h, { "Range": "bytes=0-1023" }),
            timeout: 4000
        });
        if (!isHttpSuccess(res)) return false;
        if (isM3u8Body(res.body)) return validateHls(u, h, 0, allowVod);
        var ct = "";
        if (res.headers) ct = String(res.headers["content-type"] || res.headers["Content-Type"] || "").toLowerCase();
        if (/text\/html|application\/json/i.test(ct)) return false;
        var text = String(res.body || "");
        if (/^\s*</.test(text) || /stream not found|không tìm thấy/i.test(text)) return false;
        return true;
    } catch (e) {
        return false;
    }
}

function isMediaAlive(url, headers, allowVod) {
    if (typeof httpRequest !== "function") return true;
    if (typeof window !== "undefined" && typeof window.fetchAll !== "function") return true;
    var u = String(url || "");
    if (!/^https?:\/\//i.test(u)) return false;
    var h = headers || { "User-Agent": UA };
    try {
        var res = httpRequest(u, {
            method: "GET",
            headers: mergeHeaders(h, { "Range": "bytes=0-1023" }),
            timeout: 4000
        });
        if (!isHttpSuccess(res)) return false;
        var body = String(res.body || "");
        if (isM3u8Body(body)) {
            if (/#EXT-X-ERROR/i.test(body)) return false;
            if (!allowVod && /#EXT-X-ENDLIST/i.test(body)) return false;
            return playlistUris(body).length > 0;
        }
        var ct = "";
        if (res.headers) ct = String(res.headers["content-type"] || res.headers["Content-Type"] || "").toLowerCase();
        if (/text\/html|application\/json/i.test(ct)) return false;
        if (/^\s*</.test(body) || /stream not found|không tìm thấy/i.test(body)) return false;
        return true;
    } catch (e) {
        return false;
    }
}

function pickValidated(alive, n, allowVod, referer) {
    if (!alive || !alive.length) return null;
    var total = alive.length;
    var start = ((parseInt(n, 10) || 1) - 1) % total;
    if (start < 0) start = 0;
    var cand = alive[start];
    var url = cand && cand.url ? cand.url : String(cand || "");
    if (!/^https?:\/\//i.test(url)) return null;
    var hdr = cand && cand.headers && Object.keys(cand.headers).length ? cand.headers : mediaHeaders(referer || "");
    return { url: url, headers: hdr, source: (cand && cand.source) || "" };
}

function removeD1Stream(stream, p) {
    if (typeof httpRequest !== "function") return;
    var url = stream && stream.url ? stream.url : String(stream || "");
    if (!url) return;
    var source = (stream && stream.source) || (p && p.source) || "d1";
    var key = (p && p.match_key) || matchKey((p && p.page_url) || url);
    var server = parseInt(stream && stream.server, 10) || parseInt(p && p.server, 10) || 1;
    try {
        httpRequest(LIVE_WORKER + "/delete", {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "X-VAX-YB": LIVE_KEY
            },
            body: JSON.stringify({
                items: [{
                    source: source,
                    match_key: key,
                    server_idx: server,
                    stream_url: url
                }]
            }),
            timeout: 5000
        });
    } catch (e) {}
}

function playD1(p, n) {
    var streams = normalizeStreams(p.streams || (p.items && p.items[0] && p.items[0].streams));
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var s = streams[(n - 1) % streams.length];
    var headers = s.headers && Object.keys(s.headers).length ? s.headers : mediaHeaders(baseUrl(p.page_url || ""));
    if (!validateD1Stream(s.url, headers)) {
        removeD1Stream(s, p);
        return streamJson(BLANK_VIDEO, null, true);
    }
    return streamJson(s.url, headers, false);
}

function playChuoichien(p, n) {
    var streams = normalizeStreams(p.streams);
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = CHUOICHIEN_PLAYER_BASE + "/";
    var key = "chuoichien|" + (p.page_url || "") + "|" + candidates.join("|");
    var alive = probeCached(key, candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("chuoichien", p.sport || "", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playColatv(p, n) {
    var streams = normalizeStreams(p.streams);
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (COLATV_BASE + "/");
    var alive = probeCached("colatv|" + (p.page_url || "") + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("colatv", p.sport || "", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playS8tv(p, n) {
    var streams = normalizeStreams(p.streams);
    var fixtureId = String(p.fixture_id || "").trim();
    if (!streams.length && fixtureId) {
        var fixture = s8tvFetchFixture(fixtureId);
        var fetched = s8tvFixtureStreams(fixture);
        if (fetched.length) streams = fetched;
        if (!streams.length) {
            var home = s8tvFetchHomeLive();
            if (home && String(home.id) === fixtureId) streams = s8tvFixtureStreams(home);
        }
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (S8TV_BASE + "/");
    var alive = probeCached("s8tv|" + fixtureId + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("s8tv", p.sport || "football", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playSaoketv(p, n) {
    var streams = normalizeStreams(p.streams);
    var matchId = String(p.match_id || "").trim();
    if (!streams.length && matchId) {
        var fresh = saoketvFetchMatch(matchId);
        if (fresh && fresh.streams && fresh.streams.length) streams = normalizeStreams(fresh.streams);
    }
    if (!streams.length) return streamJson(BLANK_VIDEO, null, true);
    var candidates = [];
    for (var i = 0; i < streams.length; i++) {
        var u = streams[i].url;
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = p.page_url || (SAOKETV_LIVE_BASE + "/");
    var alive = probeCached("saoketv|" + matchId + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("saoketv", "football", p.page_url || candidates[0], p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function phalangFetchLiveUrls(liveApiUrl, refererPage) {
    var url = normalizeLink(liveApiUrl);
    if (!url || typeof httpRequest !== "function") return [];
    var ref = refererPage || PHALANG_REFERER;
    var orig = ref.indexOf("sv2.phalang") >= 0 ? "https://sv2.phalang.net" : "https://sv1.phalang.net";
    try {
        var res = httpRequest(url, {
            method: "GET",
            headers: {
                "Accept": "application/json",
                "Origin": orig,
                "Referer": ref,
                "User-Agent": UA
            },
            timeout: 6000
        });
        if (!res || !res.isSuccessful) return [];
        var json = safeJson(res.body || "", {}) || {};
        var keys = ["hd_1", "hd_2", "sd_1", "sd_2", "source"];
        var out = [];
        for (var i = 0; i < keys.length; i++) {
            var u = normalizeLink(decodeEntities(String(json[keys[i]] || ""))).replace(/\\\//g, "/");
            if (/^https?:\/\//i.test(u) && out.indexOf(u) < 0) out.push(u);
        }
        return out;
    } catch (e) {}
    return [];
}

function playPhalang(p, n) {
    var src = normalizeLink(decodeEntities(String(p.u || p.source_live || ""))).replace(/\\\//g, "/");
    var candidates = [];
    var referer = p.page_url && p.page_url.indexOf("api.") < 0 ? p.page_url : PHALANG_REFERER;
    var apiTarget = p.api_url || (p.page_url && p.page_url.indexOf("/match/") >= 0 ? p.page_url : "") || (p.url && p.url.indexOf("/match/") >= 0 ? p.url : "") || (p.match_id ? (PHALANG_API + "/match/" + encodeURIComponent(p.match_id) + "/live") : "");
    var apiUrls = phalangFetchLiveUrls(apiTarget, referer);
    for (var a = 0; a < apiUrls.length; a++) {
        if (candidates.indexOf(apiUrls[a]) < 0) candidates.push(apiUrls[a]);
    }
    if (src && candidates.indexOf(src) < 0) candidates.push(src);
    if (isArray(p.urls)) {
        for (var i = 0; i < p.urls.length; i++) {
            var u = String(p.urls[i] || "");
            if (u && candidates.indexOf(u) < 0) candidates.push(u);
        }
    }
    if (!candidates.length) return streamJson(BLANK_VIDEO, null, true);
    var alive = probeCached("phalang|" + (p.match_id || referer) + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) {
        reportAlive("phalang", p.sport || "", referer || src, p.title || "", p.thumb || "", alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playPhalangJson(html, clean, q, n) {
    var json = safeJson(html, {}) || {};
    var keys = ["hd_1", "hd_2", "sd_1", "sd_2", "source"];
    var candidates = [];
    for (var i = 0; i < keys.length; i++) {
        var u = normalizeLink(decodeEntities(String(json[keys[i]] || ""))).replace(/\\\//g, "/");
        if (u && candidates.indexOf(u) < 0) candidates.push(u);
    }
    var referer = PHALANG_REFERER;
    var alive = probeCached("phalang-api|" + clean + "|" + candidates.join("|"), candidates, referer);
    var pick = alive.length ? alive[(n - 1) % alive.length] : null;
    if (pick) reportAlive("phalang", "", clean, "", "", alive, referer);
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}

function playGavang(html, clean, p, q, n) {
    var pageUrl = (p && p.page_url) ? baseUrl(p.page_url) : baseUrl(clean);
    var sourceHtml = html;
    if (!gavangCandidates(sourceHtml).length && p && p.page_url) {
        try {
            var pageRes = httpRequest(p.page_url, {
                method: "GET",
                headers: { "User-Agent": UA, "Accept": "text/html,application/xhtml+xml" },
                timeout: 15000
            });
            if (pageRes && pageRes.isSuccessful && pageRes.body) sourceHtml = pageRes.body;
        } catch (e) {}
    }
    var candidates = gavangCandidates(sourceHtml);
    var referer = pageUrl || baseUrl(clean);
    var alive = probeCached("gavang|" + clean + "|" + candidates.join("|"), candidates, referer);
    var title = (p && p.title) || titleFromHtml(html);
    var thumb = (p && p.thumb) || thumbFromHtml(html);
    var sport = (p && p.sport) || "";
    var pick = pickValidated(alive, n, false);
    if (pick) {
        reportAlive("gavang", sport, clean, title, thumb, alive, referer);
    }
    return streamJson(pick ? pick.url : BLANK_VIDEO, pick ? pick.headers : null, !pick);
}
function gavangCandidates(html) {
    var out = [];
    function add(u) {
        u = normalizeLink(decodeEntities(String(u || "").trim()).replace(/\\\//g, "/"));
        if (!u) return;
        if (!/\.m3u8(\?|$)/i.test(u)) return;
        if (out.indexOf(u) < 0) out.push(u);
    }
    var re = /data-stream-url="([^"]+)"/g;
    var m;
    while ((m = re.exec(html)) !== null) add(m[1]);
    var re2 = /data-embed="([^"]+)"/g;
    while ((m = re2.exec(html)) !== null) add(extractStreamFromUrl(m[1]));
    if (!out.length) {
        var re3 = /https?:\\?\/\\?\/[^"'\s<>]+?\.m3u8(?:\?[^"'\s<>]*)?/gi;
        while ((m = re3.exec(html)) !== null) add(m[0].replace(/\\\//g, "/"));
    }
    return out.slice(0, 12);
}

function probeCached(key, candidates, referer) {
    var now = Date.now();
    var cached = PROBE_CACHE[key];
    if (cached && cached.exp > now) return cached.alive;
    var alive = probeM3u8(candidates, referer);
    PROBE_CACHE[key] = {
        alive: alive,
        exp: now + (alive.length ? 20000 : 10000)
    };
    return alive;
}

function requestBatch(urls, headers) {
    if (!urls.length) return [];
    var responses = null;
    try {
        if (typeof fetchAll === "function") {
            var requests = [];
            for (var i = 0; i < urls.length; i++) {
                requests.push({ url: urls[i], method: "GET", headers: headers });
            }
            responses = fetchAll(requests, { timeout: 8000 });
        }
    } catch (e) {
        responses = null;
    }
    if (responses && responses.length) {
        var hasBody = false;
        for (var b = 0; b < responses.length; b++) {
            if (responses[b] && String(responses[b].body || "").length) { hasBody = true; break; }
        }
        if (!hasBody) responses = null;
    }
    if (!responses || !responses.length) {
        return [];
    }
    return responses;
}

function probeM3u8(candidates, referer) {
    var urls = [];
    for (var i = 0; i < candidates.length; i++) {
        var u = String(candidates[i] || "");
        if (u && urls.indexOf(u) < 0) urls.push(u);
    }
    if (!urls.length) return [];
    var firstHeaders = mediaHeaders(referer);
    if (typeof fetchAll !== "function") {
        if (typeof httpRequest === "function") {
            var seqAlive = [];
            for (var sq = 0; sq < urls.length && sq < 8; sq++) {
                try {
                    var sqRes = httpRequest(urls[sq], {
                        method: "GET",
                        headers: firstHeaders,
                        timeout: 4500
                    });
                    if (isAliveM3u8(sqRes)) {
                        seqAlive.push({ url: urls[sq], headers: firstHeaders });
                        if (seqAlive.length >= 3) break;
                    } else {
                        var retryH = { "User-Agent": UA };
                        var sqRetry = httpRequest(urls[sq], {
                            method: "GET",
                            headers: retryH,
                            timeout: 3500
                        });
                        if (isAliveM3u8(sqRetry)) {
                            seqAlive.push({ url: urls[sq], headers: retryH });
                            if (seqAlive.length >= 3) break;
                        }
                    }
                } catch (e) {}
            }
            if (seqAlive.length) return seqAlive;
        }
        var outNoProbe = [];
        for (var np = 0; np < urls.length; np++) {
            outNoProbe.push({ url: urls[np], headers: firstHeaders });
        }
        return outNoProbe;
    }
    var responses = requestBatch(urls, firstHeaders);
    if (!responses || !responses.length) {
        var out2 = [];
        var h1 = mediaHeaders(referer);
        for (var np2 = 0; np2 < urls.length; np2++) {
            out2.push({ url: urls[np2], headers: h1 });
        }
        return out2;
    }
    var alive = [];
    var failed = [];
    for (var x = 0; x < urls.length; x++) {
        if (isAliveM3u8(responses[x])) alive.push({ url: urls[x], headers: firstHeaders });
        else failed.push(urls[x]);
    }
    if (failed.length && typeof fetchAll === "function") {
        var retryHeaders = { "User-Agent": UA };
        var retry = requestBatch(failed, retryHeaders);
        if (retry && retry.length) {
            for (var y = 0; y < failed.length; y++) {
                if (isAliveM3u8(retry[y])) alive.push({ url: failed[y], headers: retryHeaders });
            }
        }
    }
    if (!alive.length) {
        var out3 = [];
        var h2 = mediaHeaders(referer);
        for (var np3 = 0; np3 < urls.length; np3++) {
            out3.push({ url: urls[np3], headers: h2 });
        }
        return out3;
    }
    return alive;
}

function isAliveM3u8(res) {
    if (!isHttpSuccess(res)) return false;
    var body = String(res.body || "");
    if (isM3u8Body(body)) {
        var upper = body.toUpperCase();
        if (upper.indexOf("#EXT-X-ERROR") >= 0) return false;
        if (upper.indexOf("#EXT-X-ENDLIST") >= 0) return false;
        return true;
    }
    var ct = "";
    if (res.headers) ct = String(res.headers["content-type"] || res.headers["Content-Type"] || "").toLowerCase();
    if (/video\/x-flv|flv-application/i.test(ct)) return true;
    if (/^\s*FLV\x01/.test(body)) return true;
    return false;
}

function reportAlive(source, sport, pageUrl, title, thumb, alive, referer) {
    if (!alive || !alive.length) return;
    if (typeof httpRequest !== "function") return;
    var first = alive[0];
    var firstUrl = first && first.url ? first.url : String(first || "");
    var key = source + "|" + (pageUrl || firstUrl);
    var now = Date.now();
    if (D1_SENT[key] && now - D1_SENT[key] < 600000) return;
    D1_SENT[key] = now;
    var mk = matchKey(pageUrl || firstUrl);
    var items = [];
    for (var i = 0; i < alive.length; i++) {
        var a = alive[i];
        var u = a && a.url ? a.url : String(a || "");
        var h = a && a.headers ? a.headers : mediaHeaders(referer);
        items.push({
            source: source,
            sport: sport || "",
            match_key: mk,
            title: title || "",
            thumb: thumb || "",
            page_url: pageUrl || "",
            stream_url: u,
            server_idx: i + 1,
            headers: h
        });
    }
    try {
        httpRequest(LIVE_WORKER + "/upsert", {
            method: "POST",
            headers: {
                "Content-Type": "application/json",
                "X-VAX-YB": LIVE_KEY
            },
            body: JSON.stringify({ items: items }),
            timeout: 5000
        });
    } catch (e) {}
}

function streamJson(url, headers, isBlank) {
    var link = String(url || "");
    if (!link) link = BLANK_VIDEO;
    var blank = !!isBlank || link === BLANK_VIDEO;
    return JSON.stringify({
        url: link,
        isEmbed: false,
        mimeType: blank ? "video/mp4" : (mimeOf(link) || "application/x-mpegURL"),
        headers: blank ? { "User-Agent": UA } : (headers || { "User-Agent": UA })
    });
}

function streamJsonContent(url, headers, m3u8Content, baseUrl) {
    var link = String(url || "");
    var out = {
        url: link,
        isEmbed: false,
        mimeType: "application/x-mpegURL",
        headers: headers || { "User-Agent": UA }
    };
    if (m3u8Content && String(m3u8Content).indexOf("#EXTM3U") >= 0) {
        out.m3u8Content = String(m3u8Content);
        out.baseUrl = baseUrl || link;
    }
    return JSON.stringify(out);
}

function normalizeStreams(raw) {
    var out = [];
    if (!isArray(raw)) return out;
    for (var i = 0; i < raw.length; i++) {
        var s = raw[i];
        var u = typeof s === "string" ? s : (s && (s.url || s.stream_url));
        u = String(u || "").trim();
        if (!/^https?:\/\//i.test(u)) continue;
        var dup = false;
        for (var j = 0; j < out.length; j++) {
            if (out[j].url === u) { dup = true; break; }
        }
        if (dup) continue;
        out.push({ url: u, headers: (s && s.headers) || {}, server: (s && s.server) || 0, source: (s && s.source) || "" });
    }
    return out;
}

function serverNumber(p, q) {
    var n = 1;
    if (p && p.server !== undefined) n = parseInt(p.server, 10) || 1;
    if (q && q.vx_server !== undefined) n = parseInt(q.vx_server, 10) || 1;
    if (q && q.server !== undefined) n = parseInt(q.server, 10) || 1;
    if (n < 1) n = 1;
    return n;
}

function titleFromHtml(html) {
    var title = matchText(html, /<h1[^>]*>([\s\S]*?)<\/h1>/);
    if (!title) title = matchAttr(html, /<meta[^>]*property="og:title"[^>]*content="([^"]*)"/);
    if (!title) title = matchText(html, /<title[^>]*>([\s\S]*?)<\/title>/);
    return cleanTitle(title);
}

function thumbFromHtml(html) {
    return normalizeLink(matchAttr(html, /<meta[^>]*property="og:image"[^>]*content="([^"]*)"/)) || "";
}

function matchKey(s) {
    var clean = String(s || "").replace(/[?#].*$/, "").replace(/\/+$/, "");
    var m = clean.match(/\/(?:truc-tiep|basketball|match|live|s8-live)\/([^\/]+)/i);
    if (m) return m[1];
    return hashKey(clean);
}

function hashKey(s) {
    var str = String(s || "");
    var h = 5381;
    for (var i = 0; i < str.length; i++) {
        h = ((h << 5) + h) ^ str.charCodeAt(i);
    }
    return (h >>> 0).toString(36);
}

function queryOf(url) {
    var s = String(url || "");
    var i = s.indexOf("?");
    return i >= 0 ? s.substring(i + 1).split("#")[0] : "";
}

function safeJson(s, fallback) {
    try {
        return s ? JSON.parse(s) : fallback;
    } catch (e) {
        return fallback;
    }
}

function folder(slug, title, quality, poster, datasend) {
    return {
        id: slug,
        slug: slug,
        title: title,
        posterUrl: poster,
        quality: quality,
        description: quality,
        isFolder: true,
        datasend: datasend || ""
    };
}

function emptyList() {
    return JSON.stringify({
        items: [],
        pagination: { currentPage: 1, totalPages: 1, totalItems: 0, itemsPerPage: 20 }
    });
}

function getData(apiUrl, datasend) {
    var s = String(apiUrl || "");
    var qi = s.indexOf("?");
    var q = qi >= 0 ? parseKV(s.substring(qi + 1).split("#")[0]) : {};
    var d = datasend || "";
    if (d) {
        d = String(d).replace(/^\s+/, "");
        if (d.toLowerCase().indexOf("data:") === 0) d = d.substring(5);
        if (d.indexOf("%7B") === 0 || d.indexOf("%7b") === 0) {
            try { d = decodeURIComponent(d); } catch (e) {}
        }
        if (d.charAt(0) === "{") return d;
    }
    if (q.vx_payload) {
        var decoded = b64urlDecode(q.vx_payload);
        if (decoded && decoded.charAt(0) === "{") return decoded;
    }
    d = datasend || "";
    if (!d) {
        var i = s.indexOf("|");
        if (i >= 0) d = s.substring(i + 1);
    }
    if (!d) {
        if (q.vx_payload) d = q.vx_payload;
        else if (qi >= 0) d = s.substring(qi + 1).split("#")[0];
    }
    d = String(d || "").replace(/^\s+/, "");
    if (d.toLowerCase().indexOf("data:") === 0) d = d.substring(5);
    if (d.indexOf("%7B") === 0 || d.indexOf("%7b") === 0) {
        try { d = decodeURIComponent(d); } catch (e) {}
    }
    return d;
}

function appendQuery(url, query) {
    var s = String(url || "");
    if (!query) return s;
    return s + (s.indexOf("?") >= 0 ? "&" : "?") + query;
}

function baseUrl(url) {
    var s = cleanUrl(url);
    var i = s.indexOf("?");
    return i >= 0 ? s.substring(0, i) : s;
}

function cleanUrl(url) {
    var s = String(url || "");
    var i = s.indexOf("|");
    return i >= 0 ? s.substring(0, i) : s;
}

function parseKV(s) {
    var out = {};
    var parts = String(s || "").split("&");
    for (var i = 0; i < parts.length; i++) {
        if (!parts[i]) continue;
        var p = parts[i].split("=");
        var k = p[0];
        var v = p.length > 1 ? p.slice(1).join("=") : "";
        try {
            out[k] = decodeURIComponent(v);
        } catch (e) {
            out[k] = v;
        }
    }
    return out;
}

function matchAttr(html, re) {
    var m = String(html || "").match(re);
    return m ? decodeEntities(m[1]) : "";
}

function matchText(html, re) {
    var m = String(html || "").match(re);
    return m ? stripTags(decodeEntities(m[1])).replace(/\s+/g, " ").trim() : "";
}

function stripTags(s) {
    return String(s || "").replace(/<[^>]*>/g, " ");
}

function cleanTitle(s) {
    s = stripTags(decodeEntities(s)).replace(/\s+/g, " ").trim();
    s = s.replace(/^Link xem trực tiếp\s+/i, "");
    s = s.replace(/^Link xem trận đấu\s+/i, "");
    s = s.replace(/^Xem bóng đá\s+/i, "");
    s = s.replace(/^Xem bóng rổ\s+/i, "");
    s = s.replace(/\s+lúc\s+\d{1,2}:\d{2}\s+ngày\s+\d{1,2}\/\d{1,2}\/\d{4}/i, "");
    s = s.replace(/\s*\|\s*GavangTV.*$/i, "");
    s = s.replace(/\s*-\s*GavangTV.*$/i, "");
    return s;
}

function decodeEntities(s) {
    return String(s || "")
        .replace(/&#(\d+);/g, function (_, n) { return String.fromCharCode(parseInt(n, 10)); })
        .replace(/&#x([0-9a-f]+);/gi, function (_, n) { return String.fromCharCode(parseInt(n, 16)); })
        .replace(/&amp;/g, "&")
        .replace(/&quot;/g, '"')
        .replace(/&#039;/g, "'")
        .replace(/&apos;/g, "'")
        .replace(/&lt;/g, "<")
        .replace(/&gt;/g, ">")
        .replace(/&nbsp;/g, " ");
}

function normalizeLink(link) {
    var s = String(link || "").trim();
    if (s.indexOf("//") === 0) s = "https:" + s;
    s = s.replace(/\!(?:w\d+|small|medium|large)$/i, "");
    return s;
}

function isDirectMedia(link) {
    return /\.(m3u8|m3u9|mpd|mp4|mkv|flv)(\?|$)/i.test(String(link || ""));
}

function mimeOf(link) {
    var s = String(link || "").toLowerCase();
    if (s.indexOf(".m3u8") >= 0 || s.indexOf(".m3u9") >= 0) return "application/x-mpegURL";
    if (s.indexOf(".mpd") >= 0) return "application/dash+xml";
    if (s.indexOf(".mp4") >= 0) return "video/mp4";
    if (s.indexOf(".mkv") >= 0) return "video/x-matroska";
    if (s.indexOf(".flv") >= 0) return "video/x-flv";
    return "";
}

function mediaHeaders(referer) {
    var ref = referer || GAVANG_BASE + "/";
    var origin = GAVANG_BASE;
    if (ref.indexOf("phalang") >= 0) origin = "https://sv1.phalang.net";
    else if (ref.indexOf("chuoichien") >= 0) origin = CHUOICHIEN_BASE;
    else if (ref.indexOf("colatv") >= 0) origin = COLATV_BASE;
    else if (ref.indexOf("saoketv") >= 0) origin = SAOKETV_LIVE_BASE;
    else if (ref.indexOf("giovang") >= 0 || ref.indexOf(GIOVANG_BASE) >= 0) origin = GIOVANG_BASE;
    else if (ref.indexOf("khoga") >= 0 || ref.indexOf(KHOGA_BASE) >= 0) origin = KHOGA_BASE;
    else if (ref.indexOf("sutbong") >= 0 || ref.indexOf(SUTBONG_BASE) >= 0) origin = SUTBONG_BASE;
    else if (ref.indexOf("vuasanco") >= 0 || ref.indexOf(VUASANCO_BASE) >= 0) origin = VUASANCO_BASE;
    else if (ref.indexOf("xoilac86") >= 0 || ref.indexOf(XOILAC2_BASE) >= 0) origin = XOILAC2_BASE;
    else if (ref.indexOf("ok.ru") >= 0 || ref.indexOf("okcdn.ru") >= 0) origin = "https://ok.ru";
    else if (ref.indexOf("xoilac") >= 0 || ref.indexOf(XOILAC_BASE) >= 0) origin = XOILAC_BASE;
    else if (ref.indexOf(S8TV_BASE) >= 0 || ref.indexOf("tlcoin.io") >= 0) origin = S8TV_BASE;
    else if (ref.indexOf("embdlol") >= 0 || ref.indexOf(PITSPORT_EMBD_ORIGIN) >= 0) origin = PITSPORT_EMBD_ORIGIN;
    else if (ref.indexOf("pitsport") >= 0 || ref.indexOf(PITSPORT_BASE) >= 0) origin = PITSPORT_BASE;
    else if (ref.indexOf("strmfree") >= 0 || ref.indexOf("streamfree") >= 0 || ref.indexOf("cdn1.strmfree") >= 0) origin = strmfreeHost();
    return {
        "Referer": ref,
        "Origin": origin,
        "User-Agent": UA
    };
}

function extractStreamFromUrl(url) {
    var s = decodeEntities(String(url || ""));
    if (!s) return "";
    var keys = ["hls", "url", "m3u8", "src", "stream"];
    for (var i = 0; i < keys.length; i++) {
        var re = new RegExp("[?&]" + keys[i] + "=([^&]+)", "i");
        var m = s.match(re);
        if (m) {
            var v = "";
            try { v = decodeURIComponent(m[1]); } catch (e) { v = m[1]; }
            v = normalizeLink(decodeEntities(v));
            if (isDirectMedia(v)) return v;
        }
    }
    if (isDirectMedia(s)) return s;
    return "";
}

function extractStreamFromHtml(html) {
    var m = String(html || "").match(/https?:\\?\/\\?\/[^"'\s<>]+?\.(?:m3u8|flv)(?:\?[^"'\s<>]*)?/i);
    return m ? normalizeLink(m[0].replace(/\\\//g, "/")) : "";
}

function formatPhalangTime(s) {
    if (!s) return "";
    var str = String(s);
    var m = str.match(/(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})/);
    if (!m) return str;
    var iso = m[1] + "-" + m[2] + "-" + m[3] + "T" + m[4] + ":" + m[5] + ":00";
    if (!/[zZ]|[+-]\d{2}:?\d{2}$/.test(str)) iso += "Z";
    var d = new Date(iso);
    if (isNaN(d.getTime())) return m[4] + ":" + m[5] + " " + m[3] + "/" + m[2];
    var hh = d.getHours() < 10 ? "0" + d.getHours() : String(d.getHours());
    var mm = d.getMinutes() < 10 ? "0" + d.getMinutes() : String(d.getMinutes());
    var dd = d.getDate() < 10 ? "0" + d.getDate() : String(d.getDate());
    var mo = d.getMonth() + 1 < 10 ? "0" + (d.getMonth() + 1) : String(d.getMonth() + 1);
    return hh + ":" + mm + " " + dd + "/" + mo;
}

function firstTeamLogo(block) {
    var imgs = String(block || "").match(/<img[^>]*>/g) || [];
    for (var i = 0; i < imgs.length; i++) {
        if (!/card-team-logo/.test(imgs[i])) continue;
        var src = matchAttr(imgs[i], /(?:data-src|src)="([^"]+)"/);
        if (src && src.indexOf("data:image") !== 0) return src;
    }
    return "";
}

function pad2(n) {
    n = parseInt(n, 10) || 0;
    return n < 10 ? "0" + n : String(n);
}

function matchUrlKey(url) {
    var s = cleanUrl(url).replace(/[?#].*$/, "").replace(/\/+$/, "");
    return s.replace(/^https?:\/\/[^\/]+/i, "");
}

function sameMatchUrl(a, b) {
    var ka = matchUrlKey(a);
    var kb = matchUrlKey(b);
    return !!ka && ka === kb;
}

function isArray(v) {
    return Object.prototype.toString.call(v) === "[object Array]";
}
