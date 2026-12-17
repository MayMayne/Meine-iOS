var iddomain = "theshortfilmshow";
var BASEURL = "https://theshortfilmshow.com";
var BASEAPI = "https://api.theshortfilmshowcase.com";
var BASELINK = BASEAPI;

var CACHED_TOKEN = "";
var TOKEN_EXPIRE = 0;

var TOKEN_CACHE_KEY = "tsfs_token_v1";
var TOKEN_TTL_MS = 15 * 60 * 1000;

function getToken(force) {
    var now = Date.now();
    if (!force && CACHED_TOKEN && TOKEN_EXPIRE > now + 60000) {
        return CACHED_TOKEN;
    }
    if (!force && typeof localStorage !== "undefined" && localStorage && typeof localStorage.getItem === "function") {
        try {
            var raw = localStorage.getItem(TOKEN_CACHE_KEY);
            if (raw) {
                var parsed = JSON.parse(raw);
                if (parsed && parsed.t && parsed.exp > now) {
                    CACHED_TOKEN = String(parsed.t);
                    TOKEN_EXPIRE = parsed.exp;
                    return CACHED_TOKEN;
                }
            }
        } catch (eLs) {}
    }
    try {
        if (typeof httpRequest === "function") {
            var res = httpRequest("https://shortfilm.alokillgtv02.workers.dev/token?key=ranhquaha", {
                method: "GET",
                timeout: 7000
            });
            if (res && res.body) {
                var t = String(res.body).trim().replace(/^"|"$/g, "");
                if (t && t.length > 20) {
                    CACHED_TOKEN = t;
                    TOKEN_EXPIRE = now + TOKEN_TTL_MS;
                    try {
                        if (typeof localStorage !== "undefined" && localStorage && typeof localStorage.setItem === "function") {
                            localStorage.setItem(TOKEN_CACHE_KEY, JSON.stringify({ t: t, exp: TOKEN_EXPIRE }));
                        }
                    } catch (eSave) {}
                    return CACHED_TOKEN;
                }
            }
        }
    } catch (e) {
        if (typeof log === "function") log("getToken error: " + e);
    }
    return CACHED_TOKEN || "";
}

function getPluginHeaders() {
    var tok = getToken(false);
    return {
        "Accept": "application/json, text/plain, */*",
        "ngrok-skip-browser-warning": "skip-browser-warning",
        "x-client": "web",
        "token": tok
    };
}

function buildManifest() {
    return JSON.stringify({
        "id": "theshortfilmshow",
        "name": "Theshortfilmshow [SHORT]",
        "version": "1.4",
        "author": "Alokillgtv",
        "info": "Nguồn phim ngắn theshortfilmshow",
        "headers": getPluginHeaders(),
        "baseUrl": BASEURL,
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/theshortfilmshow.png",
        "isEnabled": true,
        "isAdult": false,
        "adblock": false,
        "type": "VIDEO",
        "subtitleCat": false,
        "popup_html": "",
        "debug": true,
        "playerType": "exoplayer"
    });
}

function getManifest() {
    try {
        return buildManifest();
    } catch (e) {
        return JSON.stringify({
            "id": "loiapp",
            "name": "Plugin bị lỗi cài đặt",
            "version": "2.0",
            "info": "Plugin đang bị lỗi: \n" + e,
            "baseUrl": "http://vkey.vn/",
            "iconUrl": "https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/novahd.png",
            "isEnabled": true,
            "type": "MOVIE",
            "playerType": "exoplayer"
        });
    }
}


// ===== HÀM MENU LIST BEGIN ======

function getHomeSections() {

      return JSON.stringify([
         // {"slug": "/danh-sach/phim-le.html","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/api/v1/home/list?type=newReleases&category[]=6892096b455458f3c962b3e6&limit=12","title": "Kinh Dị","type": "Horizontal"},
          {"slug": "/api/v1/home/list?limit=12&type=trending","title": "Xu Hướng","type": "Horizontal"},
          {"slug": "/api/v1/home/list?limit=24","title": "Phim Mới","type": "Grid"}
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
function getLISTmenu() {
    try{
      return `[
        {"link":"/api/v1/home/list?type=newReleases&category[]=6892096b455458f3c962b3e6&limit=24","name":"Kinh Dị"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=6890b4f051e3947a8de3f761&limit=24","name":"Hồi Hộp"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68920835455458f3c962b3c5&limit=24","name":"Siêu Nhiên"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68920a43455458f3c962b462&limit=24","name":"Kỳ Ảo"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=6892091f455458f3c962b3de&limit=24","name":"Hài Hước"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=689986d2ef4b66995c62aac4&limit=24","name":"Phiêu Lưu"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68920a08455458f3c962b45a&limit=24","name":"Lãng Mạng"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68920ace455458f3c962b472&limit=24","name":"Hoạt Hình"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68998867ef4b66995c62aafa&limit=24","name":"AI"},
        {"link":"/api/v1/home/list?type=newReleases&category[]=68998688ef4b66995c62aabc&limit=24","name":"Đẫm Máu"}
      ]`;
    } catch(e){
      log("getLISTmenu[err]:\n " + e);
      return `[
        {"link":"/","name":"Đang lỗi getLISTmenu()"},
      ]`;
    }
  }
 // getHomeSections(), getLISTmenu()
// ===== HÀM MENU LIST END ======

// ===== HÀM TẠO URL BEGIN ======

function getUrlList(slug, filtersJson) {
    var paramPage = "page=";
    var charparam = true; // Flag bật/tắt ghép dấu (? hoặc &)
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

        if (page > 0) {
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
        console.log("finalList\n" + finalUrl)
        return finalUrl;
    } catch (e) {
        log("getUrlList[err]:\n " + e);
        return BASEURL;
    }
}
 
function getUrlSearch(keyword, filtersJson) {
      var paramSearch = "/api/v1/home/search?search=";
      var charsearch = ""
      var paramPage = "&page=";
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
          
          var resultUrl = BASELINK + paramSearch + encodedKeyword + paramPage + page;
  
          var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
          
          log("getUrlSearch[url]: \n" + finalUrl);
          return finalUrl;
  
      } catch (e) {
          log("getUrlSearch[err]:\n " + e);
          return BASEURL;
      }
  }
 // getUrlList, getUrlSearch
// http://vkey.vn/animevv
// /quoc-gia/M%E1%BB%B9
// /top
//filtersJson = "{page:5}"
//getUrlList("/top", filtersJson)
//getUrlSearch("girl", filtersJson)
// ===== HÀM TẠO URL END ======

// ===== HÀM TẠO KHỐI LIST PHIM BEGIN ======
// Hàm chuyển đổi định dạng ngày tháng năm
function format_date_vietnamese(date_string) {
    if (!date_string) return '';
    
    // Nếu là dạng ISO (có chứa chữ T), lấy phần ngày YYYY-MM-DD phía trước
    var clean_date = date_string.indexOf('T') !== -1 ? date_string.split('T')[0] : date_string;
    
    var parts = clean_date.split('-');
    if (parts.length !== 3) return date_string;
    
    return parts[2] + '/' + parts[1] + '/' + parts[0];
}


function parseListResponse(html, url) {
    //console.log("rawList\n" + html)
    //console.log("rawURL\n" + url)
    try {
        var $data = JSON.parse(html);
        var items = [];
        var totalpage = 9999;
        if(url.indexOf("/search") > -1){
          var $list = $data.data;
          totalpage = 1;
        }
        else{
          var $list = $data.data.data
        }
        $list.forEach(function(item, index) {
            var idvd = item._id;
            var filmId = item.filmId;
            var project = item.project;
            var title = project.title;
            var quality = project.duration;
            var time = project.completionDate;
            var rating = project.rating;
            var poster = item.poster.url;
            var background = item.banner.url;
            var id = "https://api.theshortfilmshowcase.com/api/v1/home/getMovie?_id=" + idvd;
            var episode_current = "";
            if(rating){
              episode_current = rating + " ⭐";
            }
            
            var year = "";
            var lang = format_date_vietnamese(time);
            if (title.length > 1 && poster.length > 5) {
                items.push({
                    "id": id || "",
                    "title": title || "",
                    "quality": quality || "",
                    "episode_current": episode_current || "",
                    "posterUrl": poster || "",
                    "backdropUrl": background || "",
                    "year": year || "",
                    "lang": lang || ""
                });
            }
        })
        var $return = JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": 1,
                "totalPages": totalpage
            }
        });
        console.log("Return List:\n" + $return)
        return $return
    } catch (e) {
        log("parseListResponse[err]:\n " + e);
        return JSON.stringify({
            "items": [{
                "id": url || "error_url",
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
//html = sourceHTML;
//$data = parseJSDataIsolated(script);
// ===== HÀM TẠO KHỐI LIST PHIM END ======

// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
function parseMovieDetail(html, url) {
    log("parseMovieDetail[url]: \n" + url);
    log("parseMovieDetail[raw]: \n" + html);
    try {
        // === PARSE JSON ===
        var $data = JSON.parse(html);
        var d = $data.data || {};

        // === LẤY DỮ LIỆU ===
        var id       = d._id || url || "";
        var title    = (d.project && d.project.title) || "Title";
        var originName = title;

        var posterUrl   = (d.poster && d.poster.url) ? d.poster.url : "";
        var backdropUrl = (d.banner && d.banner.url) ? d.banner.url : posterUrl;

        var description = (d.project && d.project.synopsis) || "";

        // duration: "00:19:50"
        var duration = (d.project && d.project.duration) || "";

        // rating
        var rating = (d.project && d.project.rating != null) ? String(d.project.rating) : "";

        // genres -> category
        var category = "";
        if (d.project && d.project.genres && d.project.genres.length) {
            category = d.project.genres.map(function (g) { return g.name; }).join(", ");
        }

        // directors
        var director = "";
        if (d.project && d.project.directors && d.project.directors.length) {
            director = d.project.directors.join(", ");
        }

        // casts: không có field actors -> tạm dùng writers + producers
        var castList = [];
        if (d.project && d.project.writers)   castList = castList.concat(d.project.writers);
        if (d.project && d.project.producers) castList = castList.concat(d.project.producers);
        var casts = castList.join(", ");

        // country
        var country = (d.project && d.project.countryOrigin) || "";

        // language
        var lang = (d.project && d.project.language) || "VN";

        // year: từ completionDate "2026-07-17T04:00:00.000Z"
        var year = "";
        if (d.project && d.project.completionDate) {
            year = String(d.project.completionDate).substring(0, 4);
        }

        // quality, status, episode_current: không có trong JSON -> để trống
        var quality = "";
        var status = "";
        var episode_current = "";

        var extra = "";

        // === SERVERS ===
        var filmSlug = String(id || "video").replace(/[^a-zA-Z0-9_-]/g, "");
        var servers = [{
            name: "Server",
            episodes: [{
                id: url,
                name: "Xem Ngay",
                slug: filmSlug ? ("ep-" + filmSlug) : "fullVideo"
            }]
        }];

        var $return = JSON.stringify({
            id: id,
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
            servers: servers,
            duration: duration || "",
            casts: casts || "",
            director: director || "",
            country: country || "",
            lang: lang || "",
            extra: extra || ""
        });
        console.log("Return Movie:\n" + $return);
        return $return;
    } catch (e) {
        log("parseMovieDetail[err]:\n " + e);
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

function parseDetailResponse(html, url) {
    console.log("parseDetailResponse dang xu ly: " + url);
    try {
        var $data = JSON.parse(html);
        var idvd = ($data.data && $data.data._id) || "";
        if (!idvd && url) {
            var matchId = url.match(/[?&]_id=([^&]+)/);
            if (matchId) idvd = matchId[1];
        }
        var tok = getToken(false);
        console.log("parseToken len: " + (tok ? tok.length : 0));

        var reqHeaders = {
            "Accept": "application/json, text/plain, */*",
            "Content-Type": "application/json",
            "ngrok-skip-browser-warning": "skip-browser-warning",
            "x-client": "web",
            "token": tok
        };

        var res = httpRequest("https://api.theshortfilmshowcase.com/api/v1/playback/sign", {
            method: "POST",
            headers: reqHeaders,
            body: JSON.stringify({
                "uploadId": idvd,
                "assetType": "file"
            })
        });

        // Nếu token hết hạn hoặc lỗi 400 -> lấy lại token và retry 1 lần
        if (!res || !res.isSuccessful || res.status === 400 || res.status === 401) {
            console.log("parseDetailResponse sign fail, retry with fresh token...");
            tok = getToken(true);
            reqHeaders.token = tok;
            res = httpRequest("https://api.theshortfilmshowcase.com/api/v1/playback/sign", {
                method: "POST",
                headers: reqHeaders,
                body: JSON.stringify({
                    "uploadId": idvd,
                    "assetType": "file"
                })
            });
        }

        var stream = "";
        if (res && res.body) {
            try {
                var resdata = JSON.parse(res.body);
                if (resdata && resdata.success && resdata.signedUrl) {
                    stream = resdata.signedUrl;
                }
            } catch (errJson) {
                console.log("parseDetailResponse JSON err: " + errJson);
            }
        }

        // Subtitles
        var sublist = [];
        try {
            var res2 = httpRequest("https://api.theshortfilmshowcase.com/api/v1/home/subtitles/" + idvd + "?assetType=film", {
                method: "GET",
                headers: reqHeaders
            });
            if (res2 && res2.body) {
                var subdata = JSON.parse(res2.body);
                if (subdata && subdata.subtitles && Array.isArray(subdata.subtitles)) {
                    subdata.subtitles.forEach(function(itemsub) {
                        if (itemsub && itemsub.url) {
                            var subLabel = itemsub.label || itemsub.language || "Subtitle";
                            // Phụ đề gốc từ AWS
                            sublist.push({
                                lang: subLabel,
                                url: itemsub.url,
                                mimeType: "text/vtt"
                            });
                            // Thêm tùy chọn Vietsub dịch bởi worker nếu có phụ đề tiếng Anh
                            if (itemsub.language === "en") {
                                var aiSubUrl = "https://trans.alokillgtv02.workers.dev/?sub_url=" + BASE64.encode(itemsub.url) + "&sl=auto&tl=vi&cache=false";
                                sublist.unshift({
                                    lang: "[AI] Vietsub",
                                    url: aiSubUrl,
                                    mimeType: "text/vtt"
                                });
                            }
                        }
                    });
                }
            }
        } catch (subErr) {
            console.log("parseDetailResponse sub err: " + subErr);
        }

        var $return = JSON.stringify({
            url: stream,
            mimeType: "application/x-mpegURL",
            isEmbed: false,
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": "https://theshortfilmshow.com/",
                "Origin": "https://theshortfilmshow.com"
            },
            subtitles: sublist
        });
        console.log("Return Parse:\n" + $return);
        return $return;
    } catch (e) {
        console.log("parseDetailResponse[err]:\n " + e);
        return JSON.stringify({ 
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
            mimeType: "video/mp4", 
            isEmbed: false, headers: {}, subtitles: [] 
        });
    }
}

function parseEmbedResponse(html, url) {
    return JSON.stringify({ 
        url: url || "", 
        mimeType: "video/mp4", 
        isEmbed: false, 
        headers: {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            "Referer": BASEURL,
            "Origin": BASEURL
        }, 
        subtitles: [] 
    });
}
 // parseDetailResnse, parseEmbedResponse
// ===== HÀM TẠO XỬ LÝ STREAM PHIM END ======

// ==== HÀM TẠO CUSTOMpo SCRIPT BEGIN ====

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
  
}
// ==== HIDEMENU ====