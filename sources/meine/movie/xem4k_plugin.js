var iddomain = "xemplay"
BASEURL = "https://vkey.vn/" + iddomain;
NEWDOMAIN = true;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "xem4k",
      "name": "Xem 4K [MOVIE]",
      "version": "1.1",
      "author": "Alokillgtv",
      "info": "Nguồn phim siêu xịn, rất nhiêù phim và xem rất mượt nhé.",
      "BASEURL": BASEURL,
      "headers":{
          "X-VAX-YB": "deo_co_gi_de_coi"
      },
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/xem4k.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "MOVIE",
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

if (NEWDOMAIN) {
    if (typeof httpRequest === "function") {
        var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json?debug=9780752&time=2323", {
            method: "GET"
        });
        console.log(res.body)
        if (res && res.isSuccessful) {
            var resobj = JSON.parse(res.body);
            if (resobj[iddomain]) {
                BASEURL = resobj[iddomain].new;
            } else {
                BASEURL = "https://vkey.vn/" + iddomain;
            }
        } else {
            BASEURL = "https://vkey.vn/" + iddomain;
        }
    } else {
        BASEURL = "https://vkey.vn/" + iddomain;
    }
} 

BASELINK = BASEURL;
console.log("BASEURL " + BASEURL);
// ===== HÀM MENU LIST BEGIN ======

function getHomeSections() {

      return JSON.stringify([
          {"slug": "/browse?type=phim-le","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/browse?type=phim-bo","title": "Phim Bộ","type": "Horizontal"},
          {"slug": "/browse?type=hoat-hinh","title": "Phim Hoạt Hình","type": "Horizontal"},
          {"slug": "/browse?type=tv-shows","title": "TV Show","type": "Horizontal"},
          {"slug": "/browse?type=phim-moi-cap-nhat&view=grid","title": "Phim Mới","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
function getLISTmenu() {
    try{
      return `[{
    "link": "/browse?type=phim-moi-cap-nhat&sort_lang=thuyet-minh&view=grid",
    "name": "Thuyết minh"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&sort_lang=vietsub&view=grid",
    "name": "Vietsub"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&sort_lang=song-ngu&view=grid",
    "name": "Song ngữ"
}, {
    "link": "/browse?view=filters",
    "name": "Bộ lọc đầy đủ"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=hanh-dong&view=grid",
    "name": "Hành Động"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=hoat-hinh&view=grid",
    "name": "Hoạt Hình"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=tinh-cam&view=grid",
    "name": "Tình Cảm"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=hai-huoc&view=grid",
    "name": "Hài Hước"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=co-trang&view=grid",
    "name": "Cổ Trang"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=tam-ly&view=grid",
    "name": "Tâm Lý"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=hinh-su&view=grid",
    "name": "Hình Sự"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=chien-tranh&view=grid",
    "name": "Chiến Tranh"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=the-thao&view=grid",
    "name": "Thể Thao"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=vo-thuat&view=grid",
    "name": "Võ Thuật"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=sinh-ton&view=grid",
    "name": "Sinh Tồn"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=kinh-di&view=grid",
    "name": "Kinh Dị"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=than-thoai&view=grid",
    "name": "Thần Thoại"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=vien-tuong&view=grid",
    "name": "Viễn Tưởng"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=phieu-luu&view=grid",
    "name": "Phiêu Lưu"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=khoa-hoc&view=grid",
    "name": "Khoa Học"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=bi-an&view=grid",
    "name": "Bí Ẩn"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=hoc-duong&view=grid",
    "name": "Học Đường"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=gia-dinh&view=grid",
    "name": "Gia Đình"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=chinh-kich&view=grid",
    "name": "Chính Kịch"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=am-nhac&view=grid",
    "name": "Âm Nhạc"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=thanh-xuan&view=grid",
    "name": "Thanh Xuân"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=tai-lieu&view=grid",
    "name": "Tài Liệu"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=tre-em&view=grid",
    "name": "Trẻ Em"
}, {
    "link": "/browse?type=phim-moi-cap-nhat&category=phim-18&view=grid",
    "name": "Phim 18+"
}]`;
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
      var paramSearch = "/browse?q=";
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
function parseListResponse(html, url) {
    try {
        var $doc = _$(html);
        var items = [];
        $doc.find(".snap-start").each(function() {
            var id = this.find("a").attr("href");
            id = getFlink(id);
            var title = this.find("img").attr("alt");
            var poster = this.find("img").attr("src");
            poster = getFlink(poster);
            var background = poster;
            var quality = this.find("a span").text();
            var episode_current = "";
            var year = "";
            var lang = this.find("p:last").text().replace("<!-- --> · ", " - ");
            if (title.length > 1) {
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
                "totalPages": 9999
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
function toApiUrl(pageUrl) {
    // Tách origin + path + query
    var m = pageUrl.match(/^(https?:\/\/[^\/]+)\/phim\/([^\/]+)\/([^\/?]+)(?:\?(.*))?$/);
    if (!m) return pageUrl;

    var origin      = m[1];
    var movieSlug   = m[2];
    var episodeSlug = m[3];
    var query       = m[4] || '';

    // Mặc định
    var play = 'hls';
    var lang = 'vietsub';
    var sv   = 'vip1';

    // Bóc từng cặp key=value trong query
    if (query) {
        var re = /([^&=]+)=([^&]*)/g;
        var kv;
        while ((kv = re.exec(query)) !== null) {
            var key = decodeURIComponent(kv[1]);
            var val = decodeURIComponent(kv[2]);
            if (key === 'play') play = val;
            else if (key === 'lang') lang = val;
            else if (key === 'sv')   sv   = val;
        }
    }

    return origin + '/api/movies/' + movieSlug + '/play'
         + '?sv='   + encodeURIComponent(sv)
         + '&lang=' + encodeURIComponent(lang)
         + '&play=' + encodeURIComponent(play)
         + '&episode=' + encodeURIComponent(episodeSlug);
}

function parseMovieDetail(html, url) {
    log("parseMovieDetail[url]: \n" + url);
    try {
        var $doc = _$(html);
        var main = $doc.find("h1:first").parent().parent().parent()

        var id = url;
        var posterUrl = main.find("img").attr("src");
        var backdropUrl = posterUrl;
        var title = main.find("h1").text();
        var originName = title;
        var description = main.find("p:eq(2)").text();
        var director = "";
        var casts = "";
        var category = "";
        // menu category
        var duration = "";
        var status = "";
        var episode_current = "";
        var year = "";
        var quality = "";
        var rating = "";
        var country = "";
        var lang = "";
        var extra = ""; //BASEAPI + "/sources?type="+tags+"&tmdbId=" + $data.tmdbId;

        var listEpi = $doc.find('section:content("Máy|chủ")')
        var typeMV1 = "?play=hls&lang=vietsub";
        var maychu1 = "&sv=vip1";
        var typeMV2 = "";
        var maychu2 = "";
        if (listEpi.html().match(/thuyết minh|thuyet-minh/)) {
            typeMV2 = "?play=hls&lang=thuyet-minh";
        }
        if (listEpi.html().match(/máy chủ 2|sv=vip2/)) {
            maychu2 = "&sv=vip2";
        }
        var servers = [];
        var episodes = [];
        var episodes2 = [];
        listEpi.find(".nf-scroll a").each(function(index, item) {
            var id = getFlink(this.attr("href")) + typeMV1 + maychu1;
            var slug = "tap-" + (index + 1);
            var name = this.text();
            var update = [];
            if (typeMV2) {
                update.push({
                    url: id,
                    name: "Vietsub"
                }, {
                    url: getFlink(this.attr("href")) + typeMV2 + maychu1,
                    name: "Thuyết Minh"
                })
            }
            episodes.push({
                id: id,
                name: name,
                slug: slug,
                ids: update
            })
        })
        servers.push({
            name: "Server",
            episodes: episodes
        })
        servers.forEach(function(server) {
            server.episodes.forEach(function(ep) {
                ep.id = toApiUrl(ep.id);

                if (Array.isArray(ep.ids)) {
                    ep.ids.forEach(function(item) {
                        item.url = toApiUrl(item.url);
                    });
                }
            });
        });

        servers;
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

function getSubtitleMimeType(url) {
    if (!url) return "text/vtt";

    // Bỏ query string và hash
    var cleanUrl = url.split("#")[0].split("?")[0];

    // Lấy phần mở rộng
    var m = cleanUrl.match(/\.([a-z0-9]+)$/i);
    var ext = m ? m[1].toLowerCase() : "";

    switch (ext) {
        case "vtt":
            return "text/vtt";

        case "srt":
            return "application/x-subrip";           // phổ biến nhất
            // hoặc: "text/srt"

        case "ass":
            return "text/x-ssa";                      // ASS/SSA
        case "ssa":
            return "text/x-ssa";

        case "sub":
            return "text/x-microdvd";                 // MicroDVD

        case "smi":
        case "sami":
            return "text/smi";

        case "ttml":
        case "dfxp":
            return "application/ttml+xml";

        case "json":
            return "application/json";

        case "txt":
            return "text/plain";

        default:
            return "text/vtt";                        // fallback an toàn
    }
}


  function parseDetailResponse(html, url) {
     console.log("parseDetailResponse dang xu ly: " + url);
    try {
      var $data = JSON.parse(html)
      var stream = $data.data.url
      var subUrl = $data.data.subtitleUrl;
      var subTrack = $data.data.subtitleTracks;
      var subMime = getSubtitleMimeType(subUrl);
      var subFile = [];
      console.log("subTrack\n" + subTrack);
      console.log("subMime\n" + subMime);
      if(subUrl){
        subFile.push({
          lang: "Tiếng Việt",
          url: subUrl,
          mimeType: subMime
        })
      }
      var $return = JSON.stringify({
        url: BASEURL + stream,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": BASEURL,
          "Origin": BASEURL
        },
        subtitles: subFile,
        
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

function getFlink(link){
    if(link && link.indexOf("http") == -1){
        return BASEURL + link
    }
    else{
        return link
    }
}
// ==== HIDEMENU ====