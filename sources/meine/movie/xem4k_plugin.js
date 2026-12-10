var iddomain = "xemplay"
BASEURL = "https://xemplay.uk";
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
        var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
        console.log(res.body)
        if (res && res.isSuccessful) {
            var resobj = JSON.parse(res.body);
            if (resobj[iddomain]) {
                if (resobj && resobj[iddomain] && resobj[iddomain].new && String(resobj[iddomain].new).indexOf("http") === 0) BASEURL = resobj[iddomain].new;
            } else {
                BASEURL = "https://xemplay.uk";
            }
        } else {
            BASEURL = "https://xemplay.uk";
        }
    } else {
        BASEURL = "https://xemplay.uk";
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
      var fullStream = (stream && String(stream).indexOf("http") === 0) ? String(stream) : (BASEURL + String(stream || ""));
      var $return = JSON.stringify({
        url: fullStream,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": BASEURL + "/",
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
    console.log("parseEmbedResponse [url]: " + url);
    try {
      var u = String(url || "").split("|")[0].trim();
      var body = String(html || "");
      if (body.indexOf("#EXTM3U") >= 0 || /\/api\/stream/i.test(u)) {
        return JSON.stringify({
          url: u,
          mimeType: "application/x-mpegURL",
          isEmbed: false,
          headers: {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            "Referer": BASEURL + "/",
            "Origin": BASEURL
          },
          subtitles: []
        });
      }
      var m3u8M = body.match(/https?:\/\/[^"'\s<>\\]+\.m3u8[^"'\s<>\\]*/i);
      if (m3u8M && m3u8M[0]) {
        return JSON.stringify({
          url: m3u8M[0],
          mimeType: "application/x-mpegURL",
          isEmbed: false,
          headers: { "Referer": BASEURL + "/", "Origin": BASEURL },
          subtitles: []
        });
      }
      return JSON.stringify({
        url: u || BASEURL,
        mimeType: "text/html",
        isEmbed: true,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": BASEURL + "/",
          "Origin": BASEURL,
          "Sniffer": "true"
        },
        subtitles: []
      });
    } catch (e) {
      console.log("[Lỗi parseEmbedResponse]", e);
      return JSON.stringify({
        url: String(url || BASEURL),
        mimeType: "text/html",
        isEmbed: true,
        headers: { "Referer": BASEURL + "/", "Sniffer": "true" },
        subtitles: []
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
