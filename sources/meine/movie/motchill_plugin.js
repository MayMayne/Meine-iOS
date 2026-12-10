// https://bilutv.asia
//BASEURL = "https://motchillze.im";
var iddomain = "motchill"
BASEURL = "https://motchillze.im";
var popup_html = "";
function getManifest() {
    return JSON.stringify({
        "id": "motchill",
        "name": "Phim Motchill [MOVIE]",
        "description": "Mochill Trang Xem Phim.",
      	"info": "[UPDATE 2.1 Fix lỗi do website đổi source.",
        "version": "2.4",
        "baseUrl": BASEURL,
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/motchill.png",
        "isEnabled": true,
        "type": "MOVIE",
        "author": "Alokillgtv",
        
        "playerType": "exoplayer"
    });
}


if (typeof httpRequest === "function") {
  var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
  if (res && res.isSuccessful) {
    var resobj = JSON.parse(res.body);
    if (resobj && resobj[iddomain] && resobj[iddomain].new && String(resobj[iddomain].new).indexOf("http") === 0) BASEURL = resobj[iddomain].new;   
  } else {
    BASEURL = "https://motchillze.im";
  }
} else {
  BASEURL = "https://motchillze.im";
}

BASELINK = BASEURL;
console.log("BASEURL " + BASEURL);


function log(msg) {
    if (typeof nativeLog !== 'undefined') {
        nativeLog("[motchille] " + msg);
    } else if (typeof console !== 'undefined' && console.log) {
        console.log("[motchille] " + msg);
    }
}
// popup_html: popup_html,
// https://yanhh3d.ac/moi-cap-nhat?page=2
// https://yanhh3d.ac/moi-cap-nhat?page=2
function getHomeSections() {
    try {
        var listurl = `
/danh-sach/phim-le@@Phim Lẻ@@false
/danh-sach/phim-bo@@Phim Bộ@@false
/danh-sach/phim-chieu-rap@@Phim Chiếu Rạp@@false
/danh-sach/hoat-hinh@@Hoạt Hình@@false
/danh-sach/tv-shows@@TV Shows@@false
/phim@@Phim Mới@@true
`;
        var menulist = buildMenu(listurl);
        return JSON.stringify(menulist);
    } catch (e) {
        log("getHomeSections[err]:\n " + e);
        return JSON.stringify([]);
    }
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

// ĐÃ SỬA: Lỗi cú pháp khai báo biến trong JSON.stringify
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

        // 1. Kiểm tra nếu slug là link tuyệt đối (chứa http)
        if (slug && slug.indexOf("http") > -1) {
            // Xử lý riêng cho link search tuyệt đối khi có phân trang
            if (slug.indexOf("search") > -1 && filtersJson) {
                var fixedJson1 = filtersJson
                    .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                    .replace(/:,/g, ':');
                try {
                    var filtersSearch = JSON.parse(fixedJson1);
                    var pageSearch = parseInt(filtersSearch.page) || 1;

                    if (pageSearch > 1) {
                        var keywordMatch = slug.match(/\?q=([^&]+)/i);
                        if (keywordMatch && keywordMatch[1]) {
                            var searchPageUrl = BASEURL + "/search/" + pageSearch + "?q=" + keywordMatch[1];
                            var resSearchUrl = searchPageUrl.replace(/([^:]\/)\/+/g, "$1");
                            log("getUrlList[url]: \n" + resSearchUrl);
                            return resSearchUrl;
                        }
                    }
                } catch (jsonErr) {}
            }
            return slug;
        }

        var page = 1;
        var path = slug || "";

        // 2. Xử lý an toàn filtersJson cho link tương đối
        if (filtersJson) {
            var fixedJson2 = filtersJson
                .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                .replace(/:,/g, ':');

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

        // 3. Ghép chuỗi URL kết quả cho link tương đối
        var resultUrl = BASEURL;
        if (path) {
            resultUrl += (path.indexOf("/") === 0 ? "" : "/") + path;
        }
        if (page > 1) {
            resultUrl += "/page/" + page;
        }

        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
        log("getUrlList[url]: \n" + finalUrl);
        return finalUrl;

    } catch (e) {
        log("getUrlList[err]:\n " + e);
        if (slug && slug.indexOf("http") > -1) {
            return slug;
        }
        var fallback = BASEURL + (slug ? (slug.indexOf("/") === 0 ? slug : "/" + slug) : "");
        var resFallback = fallback.replace(/([^:]\/)\/+/g, "$1");
        log("getUrlList[url]: \n" + resFallback);
        return resFallback;
    }
}

function getUrlSearch(keyword, filtersJson) {
    try {
        var page = 1;

        // 1. Giải mã filtersJson lấy trang đúng chuẩn hàm gốc
        if (filtersJson) {
            var fixedJson = filtersJson
                .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                .replace(/:,/g, ':');

            try {
                var filters = JSON.parse(fixedJson);
                page = parseInt(filters.page) || 1;
            } catch (jsonErr) {}
        }

        var encodedKeyword = encodeURIComponent(keyword || "");
        var resultUrl = BASEURL;

        // 2. Tạo đường dẫn tìm kiếm theo cấu trúc /search/{page}?q=
        if (page > 1) {
            resultUrl += "/page/" + page + "/?s=" + encodedKeyword;
        } else {
            resultUrl += "/?s=" + encodedKeyword;
        }

        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
        log("getUrlSearch[url]: \n" + finalUrl);
        return finalUrl;

    } catch (e) {
        log("getUrlSearch[err]:\n " + e);
        var fallback = BASEURL + "/search?q=" + encodeURIComponent(keyword || "");
        var resFallback = fallback.replace(/([^:]\/)\/+/g, "$1");
        log("getUrlSearch[url]: \n" + resFallback);
        return resFallback;
    }
}

function getUrlDetail(slug) {
    try {
        log("getUrlDetail[url]: \n" + slug);
        if (!slug) return "";
        if (slug.indexOf('http') === 0) return slug;
        var resUrl = BASEURL + "/" + slug;
        log("getUrlDetail[url]: \n" + resUrl);
        return resUrl;
    } catch (e) {
        log("getUrlDetail[err]:\n " + e);
        return "";
    }
}

function getUrlCategories() {
    try {
        log("getUrlCategories[url]: \n" + BASEURL);
        return BASEURL;
    } catch (e) {
        log("getUrlCategories[err]:\n " + e);
        return "";
    }
}

function getUrlCountries() {
    try {
        return "";
    } catch (e) {
        log("getUrlCountries[err]:\n " + e);
        return "";
    }
}

function getUrlYears() {
    try {
        return "";
    } catch (e) {
        log("getUrlYears[err]:\n " + e);
        return "";
    }
}

// =============================================================================
// PARSERS
// =============================================================================
function parseListResponse(html, $url) {
    try {
        log("parseListResponse[url]: \n" + $url);
        var items = [];

        /* Selector chính cho motchilln.mx: <li class="item"> */
        _$(html).find("li.item").each(function() {
            try {
                var $img = this.find("img");
                if (!$img.elements || $img.elements.length === 0) return;

                var $a = this.find("a");
                var href = $a.attr("href");
                if (!href) return;
                /* Chỉ nhận link phim */
                if (href.indexOf("/phim/") === -1 && href.indexOf("/xem-phim/") === -1) return;
                if (href.indexOf("http") == -1) {
                    href = BASEURL + (href.indexOf("/") === 0 ? "" : "/") + href;
                }

                var title = $a.attr("title") || this.find("h3.name-title a").attr("title") || "";
                if (!title) {
                    title = this.find("h3.name-title a").text() || this.find("h3").text() || "";
                }

                /* Ảnh dùng data-original (lazyload) hoặc src */
                var src = $img.attr("data-original") || $img.attr("src") || "";
                if (src && src.indexOf("http") == -1) {
                    src = BASEURL + (src.indexOf("/") === 0 ? "" : "/") + src;
                }
                //console.log("poster:\n" + src)
                var label = this.find(".label").text() || "";
                var original = this.find(".original-title-home").text() || "";

                if (href && title) {
                    items.push({
                        "id": href,
                        "title": String(title).trim(),
                        "posterUrl": String(src).replace(/&amp;/g, '&'),
                        "backdropUrl": String(src).replace(/&amp;/g, '&'),
                        "episode_current": String(label).trim(),
                        "lang": String(original).trim(),
                        "year": 0,
                        "quality": ""
                    });
                }
            } catch(err) {
               // log("[motchille] item err: " + err.message);
            }
        });

        /* Fallback nếu selector trên fail — regex toàn trang */
        if (items.length === 0) {
           // log("[motchille] ⚠ selector fail → regex fallback");
            var seen = {};
            var re = /<a\s+[^>]*href\s*=\s*["']([^"']*\/phim\/[^"']*)["'][^>]*title\s*=\s*["']([^"']+)["']/gi;
            var m;
            while ((m = re.exec(html)) !== null) {
                var href = m[1];
                var title = m[2];
                if (href.indexOf('http') === -1) {
                    href = BASEURL + (href.indexOf('/') === 0 ? '' : '/') + href;
                }
                if (seen[href]) continue;
                seen[href] = 1;

                var slice = html.slice(m.index, m.index + 1500);
                var imgM = slice.match(/<img[^>]*?(?:data-original|src)\s*=\s*["']([^"']+)["']/i);
                var src = imgM ? imgM[1] : '';
                if (src && src.indexOf('http') === -1) {
                    src = BASEURL + (src.indexOf('/') === 0 ? '' : '/') + src;
                }

                items.push({
                    "id": href,
                    "title": String(title).trim(),
                    "poster_url": src.replace(/&amp;/g, '&'),
                    "thumb_url": src.replace(/&amp;/g, '&'),
                    "poster": src.replace(/&amp;/g, '&'),
                    "backdrop": src.replace(/&amp;/g, '&'),
                    "posterUrl": src.replace(/&amp;/g, '&'),
                    "backdropUrl": src.replace(/&amp;/g, '&'),
                    "episode_current": "",
                    "lang": "",
                    "year": 0,
                    "quality": ""
                });
            }
          //  log("[motchille] regex fallback items=" + items.length);
        }

       // log("[motchille] parseListResponse FINAL items=" + items.length);

        return JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": 1,
                "totalPages": 999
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
            "pagination": {
                "currentPage": 1,
                "totalPages": 1
            }
        });
    }
}

function parseSearchResponse(html) {
    try {
        return parseListResponse(html);
    } catch (e) {
        log("parseSearchResponse[err]:\n " + e);
        return JSON.stringify({
            "items": [],
            "pagination": {
                "currentPage": 1,
                "totalPages": 1
            }
        });
    }
}

function transformMovieData(data) {
    try {
        const servers = [];
        
        if (data && data.servers && Array.isArray(data.servers)) {
            data.servers.forEach(function(server) {
                const episodeMap = {};
                
                if (server.items && Array.isArray(server.items)) {
                    server.items.forEach(function(item) {
                        // KIỂM TRA: Nếu link trống hoặc không bắt đầu bằng http/https (thiếu host) thì bỏ qua luôn
                        if (!item.link || (item.link.indexOf('http://') !== 0 && item.link.indexOf('https://') !== 0)) {
                            return;
                        }
                        
                        const slug = item.slug;
                        
                        /* 
                          Ưu tiên m3u8 hơn embed như cũ
                        */
                        if (!episodeMap[slug] || (item.type === 'm3u8' && episodeMap[slug].type === 'embed')) {
                            episodeMap[slug] = {
                                id: item.link,
                                name: item.name,
                                slug: item.slug,
                                type: item.type
                            };
                        }
                    });
                }
                
                // Chuyển đổi Map thành mảng kết quả
                const items = Object.values(episodeMap).map(function(ep) {
                    return {
                        id: ep.id,
                        name: ep.name,
                        slug: ep.slug
                    };
                });
                
                // Chỉ thêm server vào danh sách nếu server đó có ít nhất 1 tập phim hợp lệ
                if (items.length > 0) {
                    servers.push({
                        name: server.name,
                        episodes: items
                    });
                }
            });
        }
        
        return servers;
    } catch (e) {
        log("transformMovieData[err]:\n " + e);
        return [];
    }
}

// BẮT BUỘC: Khai báo biến này ở ngoài cùng của file script để đồng nhất ID giữa 2 lượt gọi
var cachedMovieDetailId = ""; 

function parseMovieDetail(html, url) {
    try {
        log("parseMovieDetail[url]: \n" + url);
        
        // ĐÃ SỬA: Kiểm tra bằng nội dung chuỗi. Nếu là JSON thì chắc chắn là Lượt 2 (extra)
        var isJsonCall = html && /^\s*[\{\[]/s.test(html);
        
        var id = "";
        var lname = "Đang cập nhật...";
        var limg = "";
        var ldes = "Không có mô tả.";
        var category = "";
        var episode_current = "";
        var quality = "";
        var year = 2026;
        var rating = 0;
        var servers = [];
        var extra = "";
        var lactor = "";
        var ldirec = "";
        var lduran = "";
        var status = "";
            // =============================================================================
            // LƯỢT 1: ĐỌC TRANG HTML CHI TIẾT
            // =============================================================================
            var idMatch = /<link\s+rel="canonical"\s+href="([^"]+)"/i.exec(html) ||
                /<meta\s+property="og:url"\s+content="([^"]+)"/i.exec(html);
            id = idMatch ? idMatch[1] : (url || "");
            
            // Lưu ID vào bộ nhớ tạm toàn cục để Lượt 2 lấy ra đối chiếu
            cachedMovieDetailId = id;
            
            var rmatch = html.match(/meta\s+property="og:image"\s+content="([^"]+)"/i);
            if (rmatch && rmatch[1]) limg = rmatch[1];
            
            rmatch = html.match(/meta\s+property="og:title"\s+content="([^"]+)"/i);
            if (rmatch && rmatch[1]) lname = rmatch[1];
            
            ldes = _$(html).find(".prose.prose-sm").text();
            lactor = _$(html).find('img[alt*="Ảnh diễn viên"]').closest(".block").parent().parent().text(' - ');
            category = _$(html).find('span:content("Thể loại:")').next().text(" - ").trim();
            
            var yearText = _$(html).find('span:content("Năm sản xuất:")').text().trim().replace("Năm sản xuất:", "");
            year = Number(yearText) || 2026;
            
            episode_current = _$(html).find('span:content("Tập")').text().trim();
            
            var ratingText = _$(html).find('span:content("đánh giá")').text().trim();
            var ratingMatch = ratingText.match(/(\d+(?:\.\d+)?)/);
            rating = ratingMatch ? parseFloat(ratingMatch[1]) : 0;
            
            quality = _$(html).find('span.bg-yellow-500').text().trim();
            
            var viewmv = _$(html).find(".btn-stream-link").attr("href");
            var res = httpRequest(viewmv, {
                method: "GET"
            });
            //console.log("raw:\n" + res.body)
            var servers = [];
            var episodes = [];
            var $doc = _$(res.body)
            $doc.find(".list-episode a").each(function(){
              episodes.push({
                id: this.attr("href"),
                name: "Tập " + this.text(),
                slug: "tap-" + this.text()
              })
            })
            servers.push({
              name: "Servers",
              episodes: episodes
            })
          console.log("servers:\n" + JSON.stringify(servers))
        return JSON.stringify({
            id: id, 
            title: lname,
            posterUrl: limg,
            backdropUrl: limg,
            description: ldes,
            quality: quality,
            year: year,
            rating: rating,
            status: status,
            category: category,
            episode_current: episode_current,
            servers: servers, 
            duration: lduran || "",
            casts: lactor || "",
            director: ldirec || ""
        });
        
    } catch (e) {
        log("parseMovieDetail[err]:\n " + e);
        return JSON.stringify({
            id: cachedMovieDetailId || url || "error",
            title: "error",
            servers: []
        });
    }
}

function _mcResolveStreamc(embedUrl) {
    if (typeof httpRequest !== "function") return null;
    var api = String(embedUrl || "").split("|")[0];
    if (!/^https?:\/\/[^/]*streamc\.xyz\/embed\.php/i.test(api)) return null;
    var ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
    var originM = api.match(/^(https?:\/\/[^/]+)/i);
    var apiOrigin = originM ? originM[1] : "https://embed.streamc.xyz";
    var refs = ["https://embed.streamc.xyz/", "https://phim.nguonc.com/", BASEURL + "/"];
    var boot = null;
    for (var ri = 0; ri < refs.length; ri++) {
        try {
            var ref = refs[ri];
            var rOrg = ref.replace(/\/+$/, "");
            var br = httpRequest(api, {
                method: "POST",
                headers: {
                    "Content-Type": "application/json",
                    "Accept": "application/json, text/plain, */*",
                    "User-Agent": ua,
                    "Referer": ref,
                    "Origin": apiOrigin
                },
                body: JSON.stringify({
                    action: "bootstrap",
                    referrer: ref,
                    frame_origins: [rOrg],
                    request_grant: true,
                    playlist_format: "hls",
                    bootstrap_format: "json",
                    pretty_url: true,
                    path_chunks: true
                })
            });
            if (br && br.status === 200 && br.body) {
                var jb = JSON.parse(br.body);
                if (jb && !jb.turnstileEnabled && jb.bootstrap) { boot = jb; break; }
            }
        } catch (e) {}
    }
    if (!boot) return null;
    var reqApi = boot.api || api;
    var ir = httpRequest(reqApi, {
        method: "POST",
        headers: {
            "Content-Type": "application/json",
            "Accept": "application/json, text/plain, */*",
            "User-Agent": ua,
            "Referer": "https://embed.streamc.xyz/",
            "Origin": apiOrigin
        },
        body: JSON.stringify({
            action: "issue",
            bootstrap: boot.bootstrap,
            turnstile_response: "",
            playlist_format: "hls",
            pretty_url: true,
            path_chunks: true,
            frame_origins: ["https://embed.streamc.xyz"]
        })
    });
    if (!ir || ir.status !== 200 || !ir.body) return null;
    var ji = JSON.parse(ir.body);
    if (!ji || !ji.playlist) return null;
    var plOrgM = String(ji.playlist).match(/^(https?:\/\/[^/]+)/i);
    var plOrigin = plOrgM ? plOrgM[1] : apiOrigin;
    var pr = httpRequest(ji.playlist, {
        method: "GET",
        headers: { "Accept": "*/*", "User-Agent": ua, "Referer": "https://embed.streamc.xyz/", "Origin": apiOrigin }
    });
    if (!pr || pr.status !== 200 || !pr.body) return null;
    var m3u8 = String(pr.body).replace(/^\uFEFF/, "").trim();
    if (m3u8.indexOf("#EXTM3U") !== 0) return null;
    var baseDir = ji.playlist.substring(0, ji.playlist.lastIndexOf("/") + 1);
    var lines = m3u8.split(/\r?\n/);
    for (var li = 0; li < lines.length; li++) {
        var t = lines[li].trim();
        if (!t) continue;
        if (t.charAt(0) !== "#" && !/^(https?:|data:|blob:)/i.test(t)) {
            lines[li] = t.charAt(0) === "/" ? (plOrigin + t) : (baseDir + t);
        }
    }
    return {
        m3u8Content: lines.join("\n"),
        baseUrl: ji.playlist,
        url: ji.playlist,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: { "User-Agent": ua, "Referer": plOrigin + "/", "Origin": plOrigin, "Accept": "*/*" },
        subtitles: []
    };
}

function parseDetailResponse(html, url) {
    try {
        log("parseDetailResponse[url]: \n" + url);

        /* 1. Ưu tiên giải mã trực tiếp embed*.streamc.xyz (không cần WebView/Sniffer!) */
        var streamcMatch = String(html || "").match(/(https?:\/\/embed\d*\.streamc\.xyz\/embed\.php\?hash=[a-zA-Z0-9]+)/i);
        if (streamcMatch && streamcMatch[1]) {
            var directSC = _mcResolveStreamc(streamcMatch[1]);
            if (directSC) return JSON.stringify(directSC);
        }

        /* 2. Tìm URL player streamvsmov trong HTML trang tập phim */
        var playerMatch = html.match(/(https:\/\/v\d+\.streamvsmov\.com\/video\/[a-f0-9\-]+)/i);
        if (!playerMatch) {
            var directM3u8 = html.match(/(https?:\/\/[^\s"'<>\\]+\.m3u8[^\s"'<>\\]*)/i);
            if (directM3u8) {
                return JSON.stringify({
                    url: directM3u8[1],
                    isEmbed: false,
                    mimeType: "application/x-mpegURL",
                    headers: {
                        "Referer": BASEURL + "/",
                        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
                    },
                    subtitles: []
                });
            }
            var iframeMatch = html.match(/<iframe[^>]+src=["'](https?:\/\/[^"']+)["']/i);
            var fallbackTarget = (iframeMatch && iframeMatch[1]) ? iframeMatch[1] : String(url || "").split("|")[0];
            return JSON.stringify({
                url: fallbackTarget,
                isEmbed: true,
                headers: {
                    "Referer": BASEURL + "/",
                    "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                    "Sniffer": "true"
                },
                subtitles: []
            });
        }
        var playerUrl = playerMatch[1];
        log("Player URL: " + playerUrl);

        /* Trả URL player → plugin-loader fetch tiếp tầng 2 */
        return JSON.stringify({
            url: playerUrl,
            isEmbed: false,
            mimeType: "application/x-mpegURL",
            headers: {
                "Referer": BASEURL,
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
            },
            subtitles: []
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

function parseEmbedResponse(html, url, datare) {
    try {
        log("parseEmbedResponse[url]: \n" + url);

        /* 1. Trích xuất videoHash từ HTML player */
        var hashMatch = html.match(/<div[^>]+id="rp-player"[^>]+data-hash="([^"]+)"/i);
        if (!hashMatch || !hashMatch[1]) {
            throw new Error("Không tìm thấy videoHash trong HTML player");
        }
        var videoHash = hashMatch[1];
        log("VideoHash: " + videoHash);

        /* 2. Lấy domain từ URL player để build m3u8 */
        var baseUrl = "https://v8.streamvsmov.com";
        var dm = url.match(/^(https:\/\/v\d+\.streamvsmov\.com)/i);
        if (dm) baseUrl = dm[1];

        var streamUrl = baseUrl + "/stream/" + videoHash + "/master.m3u8";
        log("Stream URL: " + streamUrl);

        /* 3. Trích xuất subtitles */
        var subtitles = [];
        var subtitlesMatch = html.match(/subtitles\s*:\s*(\[[\s\S]*?\])(?=\s*,\s*audios)/i);
        if (subtitlesMatch && subtitlesMatch[1]) {
            var subsArrayStr = subtitlesMatch[1];
            try {
                var fixedJson = subsArrayStr
                    .replace(/'/g, '"')
                    .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":');
                var subsArray = JSON.parse(fixedJson);
                subsArray.forEach(function(sub) {
                    if (sub.url) {
                        var fullSubUrl = sub.url;
                        if (fullSubUrl.indexOf('http') !== 0) {
                            fullSubUrl = baseUrl + (fullSubUrl.indexOf('/') === 0 ? '' : '/') + fullSubUrl;
                        }
                        subtitles.push({
                            url: fullSubUrl,
                            lang: sub.code || sub.name || 'unknown',
                            mimeType: 'text/vtt'
                        });
                    }
                });
            } catch (e) {
                log("Lỗi parse subtitles: " + e.message);
            }
        }
        log("Subtitles found: " + subtitles.length);

        /* 4. Return kết quả */
        return JSON.stringify({
            url: streamUrl,
            mimeType: "application/x-mpegURL",
            isEmbed: false,
            headers: {
                "Referer": baseUrl + "/",
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
            },
            subtitles: subtitles
        });

    } catch (e) {
        log("parseEmbedResponse[err]:\n " + e);
        return JSON.stringify({
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            mimeType: "video/mp4",
            isEmbed: false, headers: {}, subtitles: []
        });
    }
}


function sortEpisodesByName(data) {
    try {
        if (data && Array.isArray(data)) {
            data.forEach(server => {
                if (server.episodes && Array.isArray(server.episodes)) {
                    server.episodes.sort((a, b) => {
                        // Sử dụng Regex để tìm số đứng ngay sau chữ "Tập" (Không phân biệt hoa thường)
                        const matchA = a.name.match(/Tập\s*(\d+)/i);
                        const matchB = b.name.match(/Tập\s*(\d+)/i);

                        // Nếu tìm thấy số thì chuyển thành kiểu Int, nếu không thấy thì mặc định là 0
                        const numA = matchA ? parseInt(matchA[1], 10) : 0;
                        const numB = matchB ? parseInt(matchB[1], 10) : 0;

                        // Sắp xếp tăng dần: Số nhỏ xếp trước (lên trên), số lớn xếp sau (xuống dưới)
                        return numA - numB;
                    });
                }
            });
        }
        return data;
    } catch (e) {
        log("sortEpisodesByName[err]:\n " + e);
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
// https://k8s.onflixcdn.com/api/movies?sort=year_desc&limit=24&category=chien-tranh
function getLISTmenu() {
    return `
/danh-sach/phim-le@@Phim Lẻ
/danh-sach/phim-Bộ@@Phim Bộ
/the-loai/hanh-dong@@Hành Động
/the-loai/tinh-cam@@Tình Cảm
/the-loai/hai-huoc@@Hài Hước
/the-loai/co-trang@@Cổ Trang
/the-loai/tam-ly@@Tâm Lý
/the-loai/hinh-su@@Hình Sự
/the-loai/chien-tranh@@Chiến Tranh
/the-loai/the-thao@@Thể Thao
/the-loai/vo-thuat@@Võ Thuật
/the-loai/vien-tuong@@Viễn Tưởng
/the-loai/phieu-luu@@Phiêu Lưu
/the-loai/khoa-hoc@@Khoa Học
/the-loai/kinh-di@@Kinh Dị
/the-loai/am-nhac@@Âm Nhạc
/the-loai/than-thoai@@Thần Thoại
/the-loai/tai-lieu@@Tài Liệu
/the-loai/gia-dinh@@Gia Đình
/the-loai/chinh-kich@@Chính kịch
/the-loai/bi-an@@Bí ẩn
/the-loai/hoc-duong@@Học Đường
/the-loai/kinh-dien@@Kinh Điển
/the-loai/phim-18@@Phim 18+
/the-loai/hoat-hinh@@Anime & Hoạt Hình
/the-loai/tv-shows@@TV Shows
`
}

function buildMenu(listurl){let menulist=[];if (!listurl)return menulist;let lines=listurl.split('\n');for (let i=0;i < lines.length;i++){let line=lines[i].trim();if (!line||line.indexOf('@@')===-1)continue;let parts=line.split('@@');let link=parts[0]?parts[0].trim():"";let name=parts[1]?parts[1].trim():"";let check=parts[2]?parts[2].trim():undefined;if (!link||!name)continue;let item={};if (check==="false"){item={"slug":link,"title":name,"type":"Horizontal"};}else if (check==="true"){item={"slug":link,"title":name,"type":"Grid"};}else{item={"slug":link,"name":name};}menulist.push(item);}return menulist;}

/* Bundled Vax MiniJQ (:content / :first / :last / .closest) for Meine v5.28 */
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
