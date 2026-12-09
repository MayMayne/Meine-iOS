var BASEURL = "https://www.flextv.cc";
var BASEAPI = "http://vkey.vn/novahd/api";
var BASELINK = BASEURL;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "flextv",
      "name": "Flextv [SHORT]",
      "version": "2.3",
      "author": "Alokillgtv",
      "info": "Nguồn phim ngắn của Flextv (Direct dramafren)",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/flextv.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "shortfilm",
      "subtitleCat": false,
      popup_html: popup_html,
      "debug": true,
      "playerType": "exoplayer"
    });
  }
  catch(e){
    // VERTICAL
    return JSON.stringify({
      "id": "loiapp",
      "name": "Plugin bị lỗi cài đặt",
      "version": "2.0",
      "info": "Plugin đang bị lỗi: \n" + e,
      "baseUrl": "http://vkey.vn/",
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/novahd.png",
      "isEnabled": true,
      "type": "MOVIE",
      "playerType": "exoplayer"
     });
  }
}

// ===== HÀM MENU LIST BEGIN ======
{
// Tạo List phim ở menu Home
  function getHomeSections() {
      /* localStorage.clear(); // disabled: làm mất lịch sử/cache */
      return JSON.stringify([
           {"slug": "/vi/dramas/all-dramas","title": "Tất Cả Phim","type": "HORIZONTAL"},
           {"slug": "/vi/dramas/uy-hi%E1%BB%83m-d9yend8ox6","title": "Uy Hiểm","type": "HORIZONTAL"},
           {"slug": "/vi/dramas/t%C3%ACnh-y%C3%AAu-od4ekk2e7n","title": "Tình Yêu","type": "HORIZONTAL"},
           {"slug": "/vi/dramas/th%C3%A0nh-%C4%91%C3%B4-n9le3orez3","title": "Thành Đô","type": "Grid"}
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
  function getLISTmenu() {
    try{
      return `[{
    "link": "/vi/dramas/all-dramas",
    "name": "Tất Cả Phim"
},{
    "link": "/vi/dramas/uy-hi%E1%BB%83m-d9yend8ox6",
    "name": "Uy Hiểm"
}, {
    "link": "/vi/dramas/gi%E1%BA%A3-t%C6%B0%E1%BB%9Fng-91deg4enpg",
    "name": "Giả tưởng"
}, {
    "link": "/vi/dramas/th%C3%A0nh-%C4%91%C3%B4-n9le3orez3",
    "name": "Thành Đô"
}, {
    "link": "/vi/dramas/t%C3%ACnh-y%C3%AAu-od4ekk2e7n",
    "name": "Tình Yêu"
}, {
    "link": "/vi/dramas/thanh-xu%C3%A2n-5168rv3egy",
    "name": "Thanh Xuân"
}, {
    "link": "/vi/dramas/s%E1%BB%B1-tr%C6%B0%E1%BB%9Fng-th%C3%A0nh-pzjmyx7e6g",
    "name": "Sự Trưởng Thành"
}, {
    "link": "/vi/dramas/gia-%C4%91%C3%ACnh-vg08d9omy3",
    "name": "Gia Đình"
}, {
    "link": "/vi/dramas/khoa-h%E1%BB%8Dc-vi%E1%BB%85n-t%C6%B0%E1%BB%9Fng-5wke7jgedr",
    "name": "Khoa Học Viễn Tưởng"
}, {
    "link": "/vi/dramas/huy%E1%BB%81n-h%E1%BB%8Dc-0ngmjpxmk6",
    "name": "Huyền Học"
}, {
    "link": "/vi/dramas/v%C3%B5-hi%E1%BB%87p-36lew0omgd",
    "name": "Võ Hiệp"
}, {
    "link": "/vi/dramas/tr%C6%B0%E1%BB%9Fng-c%C3%B4ng-s%E1%BB%9F-3p9mvynmk1",
    "name": "Trưởng Công Sở"
}]`;
    } catch(e){
      log("getLISTmenu[err]:\n " + e);
      return `[
        {"link":"/","name":"Đang lỗi getLISTmenu()"},
      ]`;
    }
  }
} // getHomeSections(), getLISTmenu()
// ===== HÀM MENU LIST END ======

// ===== HÀM TẠO URL BEGIN ======
{
function getUrlList(slug, filtersJson) {
    var paramPage = "/";
    var charparam = false; // Flag bật/tắt ghép dấu (? hoặc &)
    try {
        if (slug && slug.indexOf("http") > -1) {
            return slug;
        }
        var page = 1;
        var path = slug || "";
        if (filtersJson) {
            var fixedJson2 = filtersJson
                .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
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
            } catch (e) { log("getUrlList():\n" + e) }
        }
        var resultUrl = BASELINK;
        if (path) {
            resultUrl += (path.indexOf("/") === 0 ? "" : "/") + path;
        }

        if (page > 0 && resultUrl.indexOf("page=") === -1) {
            // Chỉ khi charparam = true MỚI tiến hành ghép ? hoặc &
            if (charparam === true) {
                var prefix = resultUrl.indexOf("?") > -1 ? "&" : "?";
                resultUrl += prefix + paramPage + page;
            } else {
                // Khi charparam = false: Ghép trực tiếp không có ? hay &
                resultUrl += paramPage + page;
            }
        }
        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
        return finalUrl;
    } catch (e) {
        log("getUrlList[err]:\n " + e);
        return BASEURL;
    }
}
 
function getUrlSearch(keyword, filtersJson) {
      // https://www.flextv.cc/vi/search/3?searchValue=h%E1%BA%AFn
      var paramSearch = "/vi/search";
      var charsearch = "?searchValue="
      var paramPage = "";
      try {
          var page = 1;
          if (filtersJson) {
              var fixedJson = filtersJson
                  .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
              try {
                  var filters = JSON.parse(fixedJson);
                  page = parseInt(filters.page) || 1;
              } catch (e) {log("getUrlList():\n" + e)}
          }
          var encodedKeyword = encodeURIComponent(keyword || "");
          
          var resultUrl = BASELINK + paramSearch + "/" + page + charsearch + encodedKeyword;
  
          var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
          
          log("getUrlSearch[url]: \n" + finalUrl);
          return finalUrl;
  
      } catch (e) {
          log("getUrlSearch[err]:\n " + e);
          return BASEURL;
      }
  }
} // getUrlList, getUrlSearch
// http://vkey.vn/animevv
// /quoc-gia/M%E1%BB%B9
// /top
//filtersJson = "{page:5}"
//getUrlList("/top", filtersJson)
//getUrlSearch("girl", filtersJson)
// ===== HÀM TẠO URL END ======

// ===== HÀM TẠO KHỐI LIST PHIM BEGIN ======
function parseListResponse(html, url) {
    try {
        var items = [];
        var seen = {};

        // Helper thêm item chống trùng lặp
        function pushItem(id, title, poster, epCur) {
            if (!id || !title) return;
            if (id.indexOf("http") === -1) {
                id = (typeof BASEURL !== "undefined" ? BASEURL : "https://www.flextv.cc") + (id.indexOf("/") === 0 ? "" : "/") + id;
            }
            if (seen[id]) return;
            seen[id] = true;
            title = String(title).replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim();
            if (poster) {
                poster = String(poster).trim();
                // Bóc tách URL từ srcset nếu có dấu phẩy ngăn cách descriptor (vd: "url1 102w, url2 168w")
                if (/\s+\d+w/i.test(poster)) {
                    poster = poster.split(/\s+\d+w,?/)[0].trim();
                }
                // Chuẩn hoá ảnh thumbnail nhẹ để tránh tải ảnh gốc 4MB gây đơ giật/lỗi
                if (poster.indexOf("file-cdn.flextv.cc") !== -1) {
                    var baseImg = poster.split("?")[0];
                    poster = baseImg + "?image_process=resize,w_300/quality,Q_75/format,jpg";
                }
            }
            if (poster && poster.indexOf("//") === 0) {
                poster = "https:" + poster;
            }
            items.push({
                "id": id,
                "title": title,
                "quality": "",
                "episode_current": epCur || "",
                "posterUrl": poster || "",
                "backdropUrl": poster || "",
                "year": "",
                "lang": ""
            });
        }

        // 1. Quét JSON-LD (Dành cho trang /vi/drama/... top, mới, hot)
        var ldRegex = /<script[^>]*type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi;
        var ldMatch;
        while ((ldMatch = ldRegex.exec(html)) !== null) {
            try {
                var ldData = JSON.parse(ldMatch[1]);
                var list = ldData.itemListElement || (Array.isArray(ldData) ? ldData : [ldData]);
                if (Array.isArray(list)) {
                    for (var i = 0; i < list.length; i++) {
                        var it = list[i];
                        if (it && (it.url || it['@id']) && it.name) {
                            pushItem(it.url || it['@id'], it.name, it.image || "", "");
                        }
                    }
                }
            } catch (eLd) {}
        }

        // 2. Quét cấu trúc thẻ card mới: <article ...tag-drama-card...>
        var cardRegex = /<article[^>]*class=["'][^"']*tag-drama-card[^"']*["'][^>]*>([\s\S]*?)<\/article>/gi;
        var match;
        while ((match = cardRegex.exec(html)) !== null) {
            var cardContent = match[1];
            // Link & Title
            var titleMatch = cardContent.match(/<h3[^>]*class=["'][^"']*tag-drama-card__title[^"']*["'][^>]*>[\s\S]*?<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/i) ||
                             cardContent.match(/<a[^>]*href=["'](\/vi\/movie\/[^"']+)["'][^>]*title=["']([^"']+)["']/i) ||
                             cardContent.match(/<a[^>]*href=["'](\/vi\/movie\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/i);
            var imgMatch = cardContent.match(/(?:data-srcset|srcset|data-src|src)=["']([^"'\s>]+)/i);
            var epMatch = cardContent.match(/class=["'][^"']*tag-drama-card__episode[^"']*["'][^>]*>([\s\S]*?)<\/span>/i);

            if (titleMatch) {
                var cId = titleMatch[1];
                var cTitle = titleMatch[2];
                var cPoster = imgMatch ? imgMatch[1] : "";
                var cEp = epMatch ? epMatch[1].replace(/<[^>]*>/g, "").trim() : "";
                pushItem(cId, cTitle, cPoster, cEp);
            }
        }

        // 3. Quét cấu trúc trang search: <div class="search-play-item"...>
        var searchRegex = /<div[^>]*class=["'][^"']*search-play-item[^"']*["'][^>]*>([\s\S]*?)<\/div>\s*<\/div>/gi;
        var sMatch;
        while ((sMatch = searchRegex.exec(html)) !== null) {
            var sContent = sMatch[1];
            var sTitleM = sContent.match(/<a[^>]*href=["'](\/vi\/movie\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/i);
            var sImgM = sContent.match(/<img[^>]*src=["']([^"']+)["']/i);
            if (sTitleM) {
                pushItem(sTitleM[1], sTitleM[2], sImgM ? sImgM[1] : "", "");
            }
        }

        // 4. Fallback: Nếu vẫn chưa có items, quét các link /vi/movie/ có text
        if (items.length === 0) {
            var fallbackLinkReg = /<a[^>]*href=["'](\/vi\/movie\/[^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi;
            var fbM;
            while ((fbM = fallbackLinkReg.exec(html)) !== null) {
                var fHref = fbM[1];
                var fText = fbM[2].replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim();
                if (fText && fText.length > 2 && !/xem ngay|chi tiết|play/i.test(fText)) {
                    pushItem(fHref, fText, "", "");
                }
            }
        }

        return JSON.stringify({
            "items": items,
            "pagination": { "currentPage": 1, "totalPages": 9999 }
        });

    } catch (e) {
        if (typeof log === "function") log("parseListResponse[err]: " + e);
        return JSON.stringify({
            "items": [{ "id": url || "error_url", "title": "Lỗi: " + e, "posterUrl": "", "backdropUrl": "" }],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}

//html = sourceHTML;
//$data = parseJSDataIsolated(script);
// ===== HÀM TẠO KHỐI LIST PHIM END ======

// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
function getidvideo(html) {
    if (!html) return null;

    // Pattern 1: Nuxt 3 __NUXT_DATA__ array - tìm series_id_origin
    var nuxtMatch = html.match(/<script[^>]*id=["']__NUXT_DATA__["'][^>]*>([\s\S]*?)<\/script>/i);
    if (nuxtMatch && nuxtMatch[1]) {
        try {
            var rawArr = JSON.parse(nuxtMatch[1]);
            if (Array.isArray(rawArr)) {
                for (var i = 0; i < rawArr.length; i++) {
                    var el = rawArr[i];
                    if (el && typeof el === "object") {
                        if (el.series_id_origin !== undefined) {
                            var sid = el.series_id_origin;
                            var resolved = (typeof sid === "number" && sid < rawArr.length) ? rawArr[sid] : sid;
                            if (resolved && !isNaN(Number(resolved))) {
                                return String(resolved);
                            }
                        }
                    }
                }
            }
        } catch (eN) {}
    }

    // Pattern 2: Bắt ID đứng trước bất kỳ chuỗi thời gian nào ("... phút" hoặc "... mins") ngay trước {"video_url"
    var match = html.match(/(\d+)\s*,\s*"[^"]*"\s*,\s*\{\s*"video_url"/i);
    if (match && match[1]) {
        return match[1];
    }

    // Pattern 3: Fallback tìm trực tiếp key series_id_origin hoặc series_id trong khối script
    var mOrigin = html.match(/["']series_id_origin["']\s*,\s*(\d+)/i) ||
                  html.match(/["']series_id_origin["']\s*:\s*(\d+)/i) ||
                  html.match(/["'](?:series_id|drama_id)["']\s*:\s*(\d+)/i);
    if (mOrigin && mOrigin[1]) {
        return mOrigin[1];
    }

    return null;
}


function parseMovieDetail(html, url) {
    
    try {
        
            // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
            var $doc = _$(html);
            var id = url;
            var posterUrl = $doc.find('meta[property="og:image"]').attr("content") || "";
            if (posterUrl && posterUrl.indexOf("file-cdn.flextv.cc") !== -1) {
                posterUrl = posterUrl.split("?")[0] + "?image_process=resize,w_500/quality,Q_80/format,jpg";
            }
            var backdropUrl = posterUrl;
            var title = $doc.find('meta[property="og:title"]').attr("content") || "";
            var originName = title;
            var description = $doc.find('meta[property="og:description"]').attr("content") || "";
            var director = "";
            var casts = "";
            var category = "";
            var duration = "";
            
            var match = html.match(/Tổng cộng\s+(\d+)\s+tập/i);
            var maxEpi = 1;
            if (match && match[1]) {
                maxEpi = match[1];
            }
            var status = "Tập " + maxEpi;
            var episode_current = "";
            var year = "";
            var quality = "";
            var rating = "";
            var country = "";
            var lang = "";

            // Gọi hàm getidvideo gốc của bạn
            var idvideo = getidvideo(html);

            if (!idvideo) {
                throw new Error("Không thể trích xuất ID video từ URL: " + url);
            }

            var servers = [];
            var episodes = [];
            var extra = "https://flextv.dramafren.org/index.php?page=detail&id=" + idvideo;

            // Thử lấy danh sách tập trực tiếp từ HTML trang dramafren
            var fetchedEps = false;
            try {
                if (typeof httpRequest === "function") {
                    var detailResp = httpRequest(extra, {
                        method: "GET",
                        headers: {
                            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                            "Referer": "https://flextv.dramafren.org/"
                        }
                    });
                    var detailHtml = (detailResp && detailResp.body) ? detailResp.body : (typeof detailResp === "string" ? detailResp : "");
                    if (detailHtml) {
                        var regEp = /<a\s+[^>]*href=["']([^"']*page=watch[^"']*)["'][^>]*>\s*([\s\S]*?)\s*<\/a>/gi;
                        var mEp;
                        while ((mEp = regEp.exec(detailHtml)) !== null) {
                            var epNameText = (mEp[2] || "").replace(/<[^>]*>/g, "").trim();
                            if (/start\s*watching/i.test(epNameText)) continue;
                            var watchHref = (mEp[1] || "").trim();
                            if (watchHref.indexOf("http") !== 0) {
                                watchHref = "https://flextv.dramafren.org/" + watchHref.replace(/^\/+/, "");
                            }
                            var epNumMatch = epNameText.match(/\d+/);
                            var epNum = epNumMatch ? epNumMatch[0] : epNameText;
                            episodes.push({
                                id: watchHref,
                                slug: "tap-" + epNum,
                                name: "Tập " + epNum
                            });
                        }
                        if (episodes.length > 0) {
                            fetchedEps = true;
                        }
                    }
                }
            } catch (errEp) {
                if (typeof log === "function") log("Fetch dramafren detail error: " + errEp);
            }

            // Fallback nếu không fetch được HTML danh sách tập
            if (!fetchedEps || episodes.length === 0) {
                for (var $j = 1; $j <= maxEpi; $j++) {
                    var linkvd = "https://flextv.dramafren.org/index.php?page=watch&id=" + idvideo + "&no=" + $j;
                    episodes.push({
                        id: linkvd,
                        slug: "tap-" + $j,
                        name: "Tập " + $j
                    });
                }
            }

            servers.push({
              name: "Server Dramafren",
              episodes: episodes
            })
            var $return = JSON.stringify({
                id: url || "",
                title: title || "",
                originName: originName || "",
                posterUrl: posterUrl || "",
                backdropUrl: backdropUrl || "",
                description: description || "",
                quality: quality || "",
                year: year || "",
                rating: rating || "",
                status: status || "",
                category: category || "",
                episode_current: episode_current || "",
                servers: servers || [],
                duration: duration || "",
                casts: casts || "",
                director: director || "",
                country: country || "",
                lang: lang || "",
                extra: extra || ""
            });

            return $return;
        
    } catch (e) {
        if (typeof log === "function") log("parseMovieDetail[err]:\n " + e);
        return JSON.stringify({
            id: "error",
            title: "error",
            description: url + "\n" + e,
            servers: []
        });
    }
}

//var url = "https://novahd.cc/api/show/1413"
//var url = "http://vkey.vn/novahd/api/show/1413"
// https://novahd.cc/api/shows/1413
//var html = sourceHTML;
//JSON.parse(parseMovieDetail(sourceHTML, url))
// ===== HÀM TẠO KHỐI CHI TIẾT PHIM END ======

// ===== HÀM TẠO XỬ LÝ STREAM PHIM BEGIN ======
{
 function parseDetailResponse(html, url) {
    if (typeof log === "function") log("parseDetailResponse [url]: " + url);
    try {
        var pageHtml = html || "";

        // Nếu html rỗng hoặc không có atob (do app chưa fetch hoặc url được gọi độc lập), tự fetch qua httpRequest
        if ((!pageHtml || pageHtml.indexOf("atob") === -1) && typeof httpRequest === "function" && url && url.indexOf("http") === 0) {
            try {
                var resp = httpRequest(url, {
                    method: "GET",
                    headers: {
                        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                        "Referer": "https://flextv.dramafren.org/"
                    }
                });
                pageHtml = (resp && resp.body) ? resp.body : (typeof resp === "string" ? resp : pageHtml);
            } catch (fe) {
                if (typeof log === "function") log("httpRequest watch page error: " + fe);
            }
        }

        // Regex bắt cụm Base64 nằm giữa atob(" và ")
        var match = pageHtml.match(/atob\s*\(\s*["']([^"']+)["']\s*\)/);
        var realUrl = "";
        if (match && match[1]) {
            var base64Str = match[1];
            if (typeof BASE64 !== "undefined" && typeof BASE64.decode === "function") {
                realUrl = BASE64.decode(base64Str);
            } else if (typeof atob === "function") {
                realUrl = atob(base64Str);
            }
        }

        // Fallback kiểm tra nếu link mp4 nằm trực tiếp trong HTML
        if (!realUrl) {
            var directMp4 = pageHtml.match(/https?:\/\/[^"'\s]+\.mp4[^"'\s]*/i);
            if (directMp4 && directMp4[0]) {
                realUrl = directMp4[0];
            }
        }

        if (!realUrl) {
            throw new Error("Không thể trích xuất stream URL từ dramafren");
        }

        var $return = JSON.stringify({
            url: realUrl,
            mimeType: "video/mp4",
            isEmbed: false,
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": "https://flextv.dramafren.org/",
                "Origin": "https://flextv.dramafren.org"
            },
            subtitles: []
        });
        return $return;
    } catch (e) {
        if (typeof log === "function") log("[Lỗi parseDetailResponse] " + e);
        return JSON.stringify({ 
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
            mimeType: "video/mp4", 
            isEmbed: false,
            headers: {},
            subtitles: [] 
        });
    }
 }

 function parseEmbedResponse(html, url) {
    if (typeof log === "function") log("parseEmbedResponse [url]: " + url);
    return parseDetailResponse(html, url);
 }
} // parseDetailResponse, parseEmbedResponse
// ===== HÀM TẠO XỬ LÝ STREAM PHIM END ======

// ==== HÀM TẠO CUSTOMpo SCRIPT BEGIN ====
function rawJS(){
 function LOG(msg, check) {
    var logMsg = msg;
    if (window.SnifferBridge && typeof window.SnifferBridge.log === 'function') {
      window.SnifferBridge.log(logMsg);
      if (check === true) {
        window.SnifferBridge.toast(logMsg, 1000);
      }
    } else if (typeof console !== 'undefined' && console.log) {
      console.log(logMsg);
    }
  }
  try{
    LOG("Test");
  } catch(e){
    LOG("Lỗi CUSTOMJS: \n" + e);
  }
}
// ==== HÀM TẠO CUSTOM SCRIPT END ====


// ==== HIDEMENU ====
{
// ## Hàm Hỗ Trợ. Hide function
function iframe64(url){
  var html = `
  <html><style>body, html { margin: 0; padding: 0; width: 100%; height: 100%; background: #000; overflow: hidden; }iframe { width: 100%; height: 100%; object-fit: contain; }</style><body style='margin:0;padding:0;background:#000;'><iframe id='player' src='${url}' scrolling='no' frameborder='0' class='openloadvideo lab-pinned-child' allowfullscreen='true' webkitallowfullscreen='true' mozallowfullscreen='true' name='watch'></iframe></body></html>
  `;
  return "data:text/html;base64," + BASE64.encode(html);
  
}
  
  function getUrlDetail(slug) {
      try {
          if (!slug) return "";
          if (slug.indexOf('http') === 0) return slug;
          var detailUrl = BASEURL + "/" + slug;
          log("getUrlDetail[url]: \n" + detailUrl);
          return detailUrl;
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
  function parseCountriesResponse(html) {
      try {
          return "[]";
      } catch (e) {
          log("parseCountriesResponse[err]:\n " + e);
          return "[]";
      }
  }
  function parseYearsResponse(html) {
      try {
          return "[]";
      } catch (e) {
          log("parseYearsResponse[err]:\n " + e);
          return "[]";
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
              "pagination": {
                  "currentPage": 1,
                  "totalPages": 1
              }
          });
      }
  }
  // Tạo thẻ chủ đè ở menu home lấy dữ liệu ben dưới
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
  // Tạo thẻ chủ đề filter..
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
  // Hàm chuyển đổi text html %20 sang text thuần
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
  function log(msg) {console.log(msg);}
  
BASE64 = {
  encode: function (str) {
    try {
      if (!str) return "";

      // 1. Encode String ra mảng UTF-8 Bytes trước
      var utf8Bytes = [];
      for (var i = 0; i < str.length; i++) {
        var code = str.charCodeAt(i);
        if (code < 128) {
          utf8Bytes.push(code);
        } else if (code < 2048) {
          utf8Bytes.push((code >> 6) | 192, (code & 63) | 128);
        } else if (
          (code & 0xfc00) === 0xd800 &&
          i + 1 < str.length &&
          (str.charCodeAt(i + 1) & 0xfc00) === 0xdc00
        ) {
          // Ký tự Surrogate Pair
          code =
            0x10000 + ((code & 0x03ff) << 10) + (str.charCodeAt(++i) & 0x03ff);
          utf8Bytes.push(
            (code >> 18) | 240,
            ((code >> 12) & 63) | 128,
            ((code >> 6) & 63) | 128,
            (code & 63) | 128
          );
        } else {
          utf8Bytes.push(
            (code >> 12) | 224,
            ((code >> 6) & 63) | 128,
            (code & 63) | 128
          );
        }
      }

      // 2. Chuyển mảng UTF-8 Bytes thành chuỗi Base64
      var chars =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
      var encoded = "";
      var byte1, byte2, byte3;
      var b1, b2, b3, b4;

      for (var j = 0; j < utf8Bytes.length; j += 3) {
        byte1 = utf8Bytes[j];
        byte2 = j + 1 < utf8Bytes.length ? utf8Bytes[j + 1] : NaN;
        byte3 = j + 2 < utf8Bytes.length ? utf8Bytes[j + 2] : NaN;

        b1 = byte1 >> 2;
        b2 = ((byte1 & 3) << 4) | (isNaN(byte2) ? 0 : byte2 >> 4);
        b3 = isNaN(byte2)
          ? 64
          : ((byte2 & 15) << 2) | (isNaN(byte3) ? 0 : byte3 >> 6);
        b4 = isNaN(byte3) ? 64 : byte3 & 63;

        encoded +=
          chars.charAt(b1) +
          chars.charAt(b2) +
          chars.charAt(b3) +
          chars.charAt(b4);
      }

      return encoded;
    } catch (e) {
      console.log("[BASE64.encode Error]:", e.message || e);
      return "";
    }
  },

  decode: function (base64String) {
    try {
      if (!base64String) return "";

      // 1. Dọn dẹp chuỗi & xử lý nếu URL-encoded (ví dụ: %2B, %2F)
      var str = decodeURIComponent(base64String.trim());

      // Chuyển URL-safe base64 về base64 chuẩn
      str = str.replace(/-/g, "+").replace(/_/g, "/");

      // Bảng ký tự Base64
      var chars =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
      var output = [];
      var buffer = 0,
        bits = 0;

      // 2. Decode Base64 thành Mảng Byte
      for (var i = 0; i < str.length; i++) {
        var char = str.charAt(i);
        if (char === "=") break; // Bỏ qua padding
        var index = chars.indexOf(char);
        if (index === -1) continue; // Bỏ qua ký tự không hợp lệ

        buffer = (buffer << 6) | index;
        bits += 6;

        if (bits >= 8) {
          bits -= 8;
          output.push((buffer >> bits) & 0xff);
        }
      }

      // 3. Decode UTF-8 từ mảng Byte ra String
      var result = "";
      var j = 0;
      while (j < output.length) {
        var c = output[j++];
        if (c < 128) {
          result += String.fromCharCode(c);
        } else if (c > 191 && c < 224) {
          var c2 = output[j++];
          result += String.fromCharCode(((c & 31) << 6) | (c2 & 63));
        } else if (c > 223 && c < 240) {
          var c2 = output[j++];
          var c3 = output[j++];
          result += String.fromCharCode(
            ((c & 15) << 12) | ((c2 & 63) << 6) | (c3 & 63)
          );
        } else if (c >= 240) {
          var c2 = output[j++];
          var c3 = output[j++];
          var c4 = output[j++];
          var u =
            (((c & 7) << 18) | ((c2 & 63) << 12) | ((c3 & 63) << 6) | (c4 & 63)) -
            0x10000;
          result += String.fromCharCode(0xd800 + (u >> 10), 0xdc00 + (u & 0x3ff));
        }
      }

      return result;
    } catch (e) {
      console.log("[BASE64.decode Error]:", e.message || e);
      return "";
    }
  }
};

  function checkRaw(scriptStr, returnFixed) {
    try {
      if (!scriptStr || typeof scriptStr !== "string") {
        console.log(
          "[Lỗi escape runJS]\r\n\t Dữ liệu đầu vào không phải là chuỗi hợp lệ!",
        );
        return scriptStr || "";
      }
  
      var lines = scriptStr.split("\n");
      var fixedLines = [];
      var hasError = false;
  
      for (var i = 0; i < lines.length; i++) {
        var currentLine = lines[i];
        var lineNum = i + 1;
        var lineErrorFound = false; // 1. Kiểm tra lỗi escape newline/tab nguy hiểm nằm trần trong chuỗi quote
        // Trường hợp chưa được escape dạng '\\n' hoặc '\\t' trong chuỗi ghép
  
        if (/([^\\]|^)(\r\n|\r|\n)/.test(currentLine)) {
          console.log(
            "[Lỗi escape runJS]\r\n\t Phát hiện xuống dòng chưa escape ở Dòng " +
              lineNum +
              ": " +
              currentLine.trim(),
          );
          lineErrorFound = true;
        } // 2. Kiểm tra lỗi quên escape ký tự Tab trần không hợp lệ
  
        if (/\t/.test(currentLine) && !/\\t/.test(currentLine)) {
          console.log(
            "[Lỗi escape runJS]\r\n\t Phát hiện ký tự Tab trần ở Dòng " +
              lineNum +
              ": " +
              currentLine.trim(),
          );
          lineErrorFound = true;
        } // 3. Kiểm tra dấu xược ngược single trailing backlash ở cuối dòng (dễ làm gãy chuỗi)
  
        if (/([^\\])\\$/.test(currentLine)) {
          console.log(
            "[Lỗi escape runJS]\r\n\t Dấu Backslash (\\) cô đơn ở cuối Dòng " +
              lineNum +
              ": " +
              currentLine.trim(),
          );
          lineErrorFound = true;
        }
  
        if (lineErrorFound) {
          hasError = true;
        } // Tiến hành SỬA LỖI tự động nếu tham số returnFixed = true
  
        var fixedLine = currentLine;
        if (returnFixed) {
          // Chuẩn hóa ký tự xuống dòng và tab đặc biệt
          fixedLine = fixedLine.replace(/\r/g, "").replace(/\t/g, "  "); // Thay Tab trần bằng 2 khoảng trắng cho an toàn
        }
  
        fixedLines.push(fixedLine);
      } // 4. Kiểm tra cú pháp nhanh xem toàn bộ chuỗi có parse được JS không
  
      try {
        new Function(scriptStr);
      } catch (syntaxErr) {
        hasError = true;
        console.log(
          "[Lỗi escape runJS]\r\n\t 💥 LỖI CÚ PHÁP (SyntaxError) toàn cục: " +
            syntaxErr.message,
        );
      }
  
      if (!hasError) {
        console.log("[checkRaw] 🟢 Chuỗi Raw JS hoàn toàn sạch lỗi!");
      } // Trả về bản đã fix hoặc bản gốc theo tham số returnFixed
  
      return returnFixed ? fixedLines.join("\n") : scriptStr;
    } catch (e) {
      console.log(
        "[Lỗi escape runJS]\r\n\t Lỗi ngoại lệ trong hàm checkRaw: " + e.message,
      );
      return scriptStr; // Luôn an toàn: Fallback trả về chuỗi gốc chứ không làm sập script
    }
  }
  function decodeHTMLtext(str) {
      try {
          if (!str) return "";
          return str.replace(/&#(\d+);|&#x([0-9a-fA-F]+);/g, (match, dec, hex) => {
              if (dec) {
                  return String.fromCharCode(parseInt(dec, 10));
              }
              if (hex) {
                  return String.fromCharCode(parseInt(hex, 16));
              }
              return match;
          });
      } catch (e) {
          log("decodeHTMLEntities[err]:\n " + e);
      }
  }
  function clearJS(func) {
      if (typeof func !== "function") return "";
      
      // Lấy toàn bộ mã nguồn của hàm dưới dạng string
      var funcStr = func.toString();
      
      // Dùng Regex bóc tách lấy nội dung bên trong cặp ngoặc nhọn {} đầu tiên và cuối cùng
      var match = funcStr.match(/\{([\s\S]*)\}/);
      if (!match) return "";
      
      var innerCode = match[1].trim();
      
      // (Tùy chọn) Bạn có thể tận dụng luôn hàm checkRaw sẵn có trong template của bạn 
      // để nó tự động rà soát và fix các ký tự xuống dòng/tab nguy hiểm cho an toàn tuyệt đối:
      var safeCode = checkRaw(innerCode, true);
      
      return safeCode;
  }
}
// ==== HIDEMENU ====
