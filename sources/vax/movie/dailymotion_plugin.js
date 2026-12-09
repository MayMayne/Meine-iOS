var iddomain = "bilutv"
BASEURL = "https://dailymotion.com";
BASEAPI = "https://api.dailymotion.com";
BASELINK = BASEAPI;
NEWDOMAIN = false;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "dailymotion",
      "name": "Dailymotion [MOVIE]",
      "version": "1.2",
      "author": "Alokillgtv",
      "info": "",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/dailymotion.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "VIDEO",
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
      "iconUrl": "https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/novahd.png",
      "isEnabled": true,
      "type": "MOVIE",
      "playerType": "exoplayer"
     });
  }
}


// ===== HÀM MENU LIST BEGIN ======
// https://api.dailymotion.com/videos?channel=music&sort=visited-week&ams_country=VN&localization=vi_VN&limit=20&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time
function getHomeSections() {

      return JSON.stringify([
          {"slug": "/videos?limit=12&localization=vi_VN&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time&search=hài+hước","title": "Hài Hước","type": "Horizontal"},
          {"slug": "/videos?limit=12&localization=vi_VN&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time&search=phim+ngắn","title": "Phim Ngắn","type": "Horizontal"},
          {"slug": "/videos?limit=12&localization=vi_VN&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time&search=phim+hay","title": "Phim Hay","type": "Horizontal"},
          {"slug": "/videos?limit=12&localization=vi_VN&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time&search=nhạc+trẻ","title": "Nhạc Hay","type": "Horizontal"},
          {"slug": "/videos?sort=trending&language=vi&localization=vi_VN&limit=20&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time","title": "Video Xu Hướng","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
function getLISTmenu() {
    try{
      return `[
        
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
    var paramPage = "&page=";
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
      var paramSearch = "/videos?limit=50&fields=id,title,channel,owner,thumbnail_url,duration,views_total,created_time&search=";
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
 function format(value, type) {
     const num = Number(value);
     if (isNaN(num)) return '';

     switch (type) {
         // ===== Thời lượng (giây -> MM:SS hoặc HH:MM:SS) =====
         case 'duration': {
             const h = Math.floor(num / 3600);
             const m = Math.floor((num % 3600) / 60);
             const s = Math.floor(num % 60);
             const pad = (n) => String(n).padStart(2, '0');

             return h > 0 ?
                 `${h}:${pad(m)}:${pad(s)}` // 1:04:58
                 :
                 `${m}:${pad(s)}`; // 2:37
         }

         // ===== Unix timestamp (giây) -> ngày/tháng/năm giờ:phút =====
         case 'created_time': {
             const d = new Date(num * 1000); // đổi sang mili giây
             const pad = (n) => String(n).padStart(2, '0');
             return `${pad(d.getDate())}/${pad(d.getMonth() + 1)}/${d.getFullYear()} ${pad(d.getHours())}:${pad(d.getMinutes())}`;
         }

         // ===== Lượt xem -> K / M / B =====
         case 'views': {
             if (num < 1000) return String(num);

             const units = [{
                     limit: 1e9,
                     suffix: 'B'
                 },
                 {
                     limit: 1e6,
                     suffix: 'M'
                 },
                 {
                     limit: 1e3,
                     suffix: 'K'
                 },
             ];

             for (const {
                     limit,
                     suffix
                 }
                 of units) {
                 if (num >= limit) {
                     const short = (num / limit).toFixed(2).replace('.', ',');
                     return `${short}${suffix}`;
                 }
             }
         }

         default:
             return String(num);
     }
 }

 function parseListResponse(html, url) {
     console.log("listURL:\n" + url)
   //  console.log("listRAW:\n" + html)
     try {
         var $data = JSON.parse(html);
         var totalpage = $data.total;
         var items = [];
         $data.list.forEach(function(item, index) {
             var idvd = item.id;
             var title = item.title;
             var poster = item.thumbnail_url;
             var background = poster;
             var quality = format(item.duration, "duration");
             var episode_current = "👁️ " + format(item.views_total, "views")
             var year = "";
             var lang = format(item.created_time, "created_time");
             var id = "https://geo.dailymotion.com/videos/" + idvd + "?poster=" + poster + "&title=" + title;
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
         //console.log("List item ["+$url+"]: \n" + JSON.stringify(items))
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
   // log("parseMovieDetail[raw]: \n" + html);
    try {        
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
      var title = getparam(url,"title");
      var poster = getparam(url,"poster");
      
        var id = url;
        var posterUrl = poster;
        var backdropUrl = poster;
        var title = title;
        var originName = title;
        var description = title;
        var director = "director";
        var casts = "casts";
        var category = "category";
        // menu category
        var duration = "duration";
        var status = "status";
        var episode_current = "episode_current";
        var year = "year";
        var quality = "quality";
        var rating = "rating";
        var country = "country";
        var lang = "VN";
        var extra = ""; //BASEAPI + "/sources?type="+tags+"&tmdbId=" + $data.tmdbId;
        /*
        // menu casts
        var merge = [];
        $doc.find("#extras:content('Diễn|viên:')").find("a").each(function(){
        merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
        })
        var casts = merge.join(", ");
        */

        // menu casts
        /*
        // menu category
        var merge = [];
        $doc.find("#extras:content('Thể|loại:')").find("a").each(function(){
        merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
        })
        var category = merge.join(", ");
        */
        var servers = [];
        var episodes = [];
         episodes.push({
            id: "",
            name: "Tập-test",
            slug: "tap-1"
        })
        servers.push({
            name: "Server",
            episodes: [{
                id: url,
                name: "Xem Ngay",
                slug: "fullVideo"
            }]            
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
            servers: servers || "",
            duration: duration || "",
            casts: casts || "",
            director: director || "",
            country: country || "",
            lang: lang || "",
            extra: extra || ""
        });
      console.log("Return Movie:\n" + $return)
      return $return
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
      $data = JSON.parse(html)
      var stream = $data.stream.url;
      var $return = JSON.stringify({
        url: stream,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": "https://cdndirector.dailymotion.com/",
          "Origin": "https://cdndirector.dailymotion.com"
        },
        subtitles: [{
          lang: "",
          url: ""
        }],
        
      });
      console.log("Return Parse:\n" + $return)
      return $return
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
    log("parseEmbedResponse [url]: " + url); //console.log("parseEmbedResponse [Raw]: " + html);
    try {
      var stream = "";
      var customJS = clearJS(rawJS);
      // Mimetype application/x-mpegURL video/mp4
      console.log("parseEmbedResponse fetch\n" + stream);
  
      var $return = JSON.stringify({
        url: stream,
        mimeType: "",
        isEmbed: false,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": BASEURL,
          "Origin": BASEURL,
          "Block-Ads": false,
          "Block-Css": "",
          "Custom-Js": customJS
        },
        subtitles: [{
          lang: "",
          url: ""
        }],      
      });
      console.log("Return Embed:\n" + $return)
      return $return
    } catch (e) {
      console.log("[Lỗi parseEmbedResponse]", e);
      return JSON.stringify({ 
        url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
        mimeType: "video/mp4", 
        isEmbed: false, headers: {}, subtitles: [] 
      });
    }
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