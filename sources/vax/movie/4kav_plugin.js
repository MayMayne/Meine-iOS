if (typeof getparam !== "function") { var getparam = function(u, k) { try { var q = String(u || "").split("?")[1] || ""; q = q.split("#")[0]; var ps = q.split("&"); for (var i = 0; i < ps.length; i++) { var eq = ps[i].indexOf("="); var kk = eq >= 0 ? decodeURIComponent(ps[i].slice(0, eq)) : decodeURIComponent(ps[i]); if (kk === k) return eq >= 0 ? decodeURIComponent(ps[i].slice(eq + 1).replace(/\+/g, " ")) : ""; } } catch (e) {} return ""; }; }
if (typeof getParam !== "function") { var getParam = getparam; }
var iddomain = "bilutv"
BASEURL = "https://4k-av.com"
NEWDOMAIN = false;
var popup_html = "";
BASELINK = BASEURL;
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "4kav",
      "name": "4KAV [MOVIE]",
      "version": "1.2",
      "author": "Alokillgtv",
      "info": "Nguồn 4K nước ngoài.",
      "baseUrl": BASEURL,
      "headers":{
          "X-VAX-YB": "deo_co_gi_de_coi"
      },
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/4kav.png",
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

// ===== HÀM MENU LIST BEGIN ======

function getHomeSections() {

      return JSON.stringify([
          {"slug": "/vi/movie","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/vi/tv","title": "Phim Bộ","type": "Horizontal"},
          {"slug": "/vi/","title": "Phim Mới","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
function getLISTmenu() {
    try{
      return `[{
    "link": "/vi/tag/Action/",
    "name": "Hành Động"
}, {
    "link": "/vi/tag/Drama/",
    "name": "Gia Đình"
}, {
    "link": "/vi/tag/Adventure/",
    "name": "Phiêu Lưu"
}, {
    "link": "/vi/tag/Comedy/",
    "name": "Hài"
}, {
    "link": "/vi/tag/China's/",
    "name": "Trung Quốc"
}, {
    "link": "/vi/tag/horror/",
    "name": "Kinh Dị"
}, {
    "link": "/vi/tag/war/",
    "name": "Chiến Tranh"
}, {
    "link": "/vi/tag/Sci-Fi/",
    "name": "Sci-Fi"
}, {
    "link": "/vi/tag/animation/",
    "name": "Hoạt Hình"
}, {
    "link": "/vi/tag/korean/",
    "name": "Hàn Quốc"
}, {
    "link": "/vi/tag/Crime/",
    "name": "Bạo Lực"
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
    var paramPage = "page-";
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

        if (page > 1) {
            // Chỉ khi charparam = true MỚI tiến hành ghép ? hoặc &
            if (charparam === true) {
                var prefix = resultUrl.indexOf("?") > -1 ? "&" : "?";
                resultUrl += prefix + paramPage + page  + ".html";
            } else {
                // Khi charparam = false: Ghép trực tiếp không có ? hay &
                resultUrl += paramPage + page  + ".html";
            }
        }
        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
        console.log("listURL\n" + finalUrl)
        return finalUrl;
    } catch (e) {
        log("getUrlList[err]:\n " + e);
        return BASEURL;
    }
}
 
function getUrlSearch(keyword, filtersJson) {
      var paramSearch = "/vi/s?y=";
      var charsearch = ""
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
          
          var resultUrl = BASELINK + paramSearch + encodedKeyword
  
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
        if(url.indexOf("s?y") > -1){
          var totalpage = 1
        }
        else{
          var totalpage = 9999
        }
        var $doc = _$(html);
        var items = [];
        $doc.find(".NTMitem").each(function() {
            var id = this.find("a").attr("href");
            if (id.indexOf("http") == -1) {
                id = BASELINK + id;
            }
            if(url.indexOf("s?y") > -1){
              var title = this.find("h3").text();
              var match = title.split("/");
              if (match && match[0]) {
                  title = match[0].trim()
              }
            }
            else{
              var title = this.find("h2").text();
            }
            
          
            /*
    
*/
            var poster = this.find(".poster img").attr("src");
            var background = poster;
            var quality = this.find(".resyear label:first").text().replace("4K HDR","4K").replace("4K 60FPS","4K");
            var episode_current = this.find(".resyear label:last").text();;
            var year = "";
            var lang = this.find(".tags span").textAll(" - ");
            id = id + "?title=" + encodeURI(title) + "&quality=" + encodeURI(quality) + "&year=" + episode_current;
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
        log("sortEpisodesByName[err]:\n " + e);
        return data;
    }
}
// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
function parseMovieDetail(html, url) {
    log("parseMovieDetail[url]: \n" + url);
    try {
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
        var $doc = _$(html);
        var quality = getparam(url, "quality");
        var year = $doc.find("#MainContent_videodetail a:last").text();
        var title = getparam(url, "title");
        var check = $doc.find(".screenshot span:last").text();
        var match = title.match(/^S\d+E|^EP/i);
        var season = "";
        if(check && check[1]){
            season = 1
        }
        
        match = title.match(/^(.+?)\s(?:Season|Seasion|EP|Complete)/i);
        if (match && match[1]) {
            title = match[1]
        }

        var id = url;
        var posterUrl = $doc.find("#MainContent_poster img").attr("src");
        var backdropUrl = $doc.find(".screenshot img:first").attr("src");;
        var originName = title;
        var description = $doc.find(".videodesc").text();
        var director = "";
        var casts = "";
        var merge = [];
        $doc.find("#MainContent_tags").find("a").each(function() {
            merge.push("[" + this.text() + "](" + this.attr("href") + ")");
        })
        var category = merge.join(", ");
        category
        // menu category
        var duration = $doc.find("#MainContent_videodetail span:eq(2)").text().replace("Chiều dài: ", "");
        var status = "";
        var episode_current = "";
        var rating = "";
        var country = "";
        var lang = "";
        var extra = ""; //BASEAPI + "/sources?type="+tags+"&tmdbId=" + 
        
       
        var split = quality.split("/");
        var qt1 = "";
        var qt2 = "";
        if (split) {
            qt1 = split[0];
            qt2 = split[1]
        } else {
            qt1 = quality
        }

        if (season) {
            var servers = [];
            var episodes = [];
            $doc.find("#rtlist li").each(function() {
                var link = this.find("a").attr("href");
                var name = this.find(".screenshot span").text();
                console.log(name)
                var match = name.match(/S(\d+)E(\d+)/i);
                var match2 = name.match(/EP(\d+)/i);
                var slug = "";
                if (match && match[1] && match[2]) {
                    var ep = match[2].replace(/^0/, "");
                    var ss = match[1].replace(/^0/, "");
                    name = "Phần " + ss + " Tập " + ep;
                    slug = "s" + ss + "-e" + ep
                }
                if(match2 && match2[1]){
                    var ep = match2[1].replace(/^0/, "");
                    var ss = 1;
                    name = "Phần " + ss + " Tập " + ep;
                    slug = "s" + ss + "-e" + ep
                }
                link = BASELINK + link + "?title=" + encodeURI(title) + "&year=" + year + "&season=" + ss + "&episode=" + ep + "&type=tv";
                var ids = [];
                if (qt2) {
                    ids.push({
                        url: link + "&quality=" + qt1,
                        name: "Bản " + qt1
                    }, {
                        url: link + "&quality=" + qt2,
                        name: "Bản " + qt2
                    })
                }
                episodes.push({
                    id: link + "&quality=" + qt1,
                    name: name,
                    slug: slug,
                    ids: ids
                })
            })
            servers.push({
                name: "Server",
                episodes: episodes
            })
          servers = sortEpisodesByName(servers)
        } 
        else {
            var servers = [];
            var episodes = [];
            var beginnumber = 0;
            var slug = "full"; // Chuyển khai báo slug ra ngoài để cả 2 nhánh đều dùng được
            if($doc.find("#rtlist li").length == 0){
           
                
                    var base = $doc.find('link[rel="canonical"]').attr("href");
                    var linkbase = base + "?title=" + encodeURI(title.toLowerCase()) + "&year=" + year + "&type=mv";
                    var ids = [];
                    if (qt2) {
                        ids.push({
                            url: linkbase + "&quality=" + qt1,
                            name: "Bản " + qt1
                        }, {
                            url: linkbase + "&quality=" + qt2,
                            name: "Bản " + qt2
                        })
                    }
                    
                    // === SỬA Ở ĐÂY: Dùng unshift thay vì push ===
                    console.log("linkbase\n" + linkbase + "&quality=" + qt1)
                    episodes.unshift({
                        id: linkbase + "&quality=" + qt1,
                        name: title.toUpperCase(),
                        slug: slug, 
                        ids: ids
                    });
                    
                
            }
          
            $doc.find("#rtlist li").each(function() {
                var link = this.find("a").attr("href");
                
                if(!link){
                    var base = $doc.find('link[rel="canonical"]').attr("href");
                    var linkbase = base + "?title=" + encodeURI(title.toLowerCase()) + "&year=" + year + "&type=mv";
                    var ids = [];
                    if (qt2) {
                        ids.push({
                            url: linkbase + "&quality=" + qt1,
                            name: "Bản " + qt1
                        }, {
                            url: linkbase + "&quality=" + qt2,
                            name: "Bản " + qt2
                        })
                    }
                    
                    // === SỬA Ở ĐÂY: Dùng unshift thay vì push ===
                    console.log("linkbase\n" + linkbase + "&quality=" + qt1)
                    episodes.unshift({
                        id: linkbase + "&quality=" + qt1,
                        name: title.toUpperCase(),
                        slug: slug, 
                        ids: ids
                    });
                    
                } else {
                  console.log("Link thực tế: " + link);
                  var name = "";
                  var match = link.match(/movie\/\d+\-([\s\S]+)\//i);
                  
                  if (match && match[1]) {
                      name = match[1].replace(/\-/g, " ").toUpperCase();
                  }
                  
                  link = BASELINK + link + "?title=" + encodeURI(name.toLowerCase()) + "&year=" + year + "&type=mv";
                  var ids = [];
                  if (qt2) {
                      ids.push({
                          url: link + "&quality=" + qt1,
                          name: "Bản " + qt1
                      }, {
                          url: link + "&quality=" + qt2,
                          name: "Bản " + qt2
                      })
                  }
                  episodes.push({
                      id: link + "&quality=" + qt1,
                      name: name,
                      slug: slug,
                      ids: ids
                  })
                }
            })
            servers.push({
                name: "Server",
                episodes: episodes
            })
        }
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
      var $doc = _$(html);
      var stream = $doc.find("#video1 source").attr("src");
      console.log("StreamGoc\n" + stream)
      var base = $doc.find('link[rel="canonical"]').attr("href");
      // https://www.4k-av.com/movie/000597-iron-man-3/720P/adpukg.m3u8
      // https://www.4k-av.com/movie/000597-iron-man-3/720P/adpukg.m3u8
      // https://4k-av.com/movie/000597-iron-man-3/
      var endfile = stream.match(/([\s\S]+)\/\w+\/([\s\S]+\.m3u8)/);
      var begin = "";
      var file = "";
      var quality = getparam(url,"quality")
      if(endfile && endfile[1] && endfile[2]){
          begin = endfile[1];
          file = endfile[2];
          stream = begin + "/" + quality + "/" + file
      }
      // https://4k-av.com/vi/movie/000408-star-wars-episode-i-the-phantom-menace/?title=Star%20Wars:&year=2005&season=1&episode=1&type=tv&quality=4K

      var type = getparam(url,"type");
      var season = "";
      var episode = "";
      var year = getparam(url,"year");
      var title = getparam(url,"title").replace(/\:$|\,$|\.$|\!$/,"");
      if(type == "tv"){
        type = "&type=tv"
        season = "&season=" + getparam(url,"season");
        episode = "&episode=" + getparam(url,"episode");
      }
      else{
        type = "&type=movie"
      }
      toast("Đang lấy thông tin phim... Xin hãy chờ...")
      var worker = "https://moviedb.alokillgtv.workers.dev/?name="+encodeURI(title)+"&year=" + year + season + episode;
      var res = httpRequest(worker, {
          method: "GET",
          headers: {
              "X-VAX-YB": "deo_co_gi_de_coi"
          }
      });
      console.log("dataTMDB:\n" + res.body);
      var $data = JSON.parse(res.body);
      var subtitlesData = [];
      var subtitleList = [];
      if($data.tmdb_id){
        toast("Đang tiến hành lấy subtitle cho phim, vui lòng chờ... Quá trình này hơi tốn thời gian một tí... Phim không có lỗi đâu.")
        var tmdb_id = $data.tmdb_id;
        var raw_imdb_id = $data.raw_imdb_id;
        var subApiUrl = "https://getsubtitle.alokillgtv.workers.dev/?id=" + tmdb_id + "&imdb_id=" + raw_imdb_id + type + "&tmdb=" + tmdb_id + season + episode
       var res = httpRequest(subApiUrl, {
          method: "GET",
          headers: {
              "X-VAX-YB": "deo_co_gi_de_coi"
          }
        });
        var html = res.body;
        var rawParsed = null;
        try {
            rawParsed = (typeof html === "object") ? html : JSON.parse(html);
        } catch (eJson) {
            console.log("Không thể parse JSON Subtitles:", eJson);
        }

        
        if (Array.isArray(rawParsed)) {
            subtitlesData = rawParsed;
        } else if (rawParsed && Array.isArray(rawParsed.subtitles)) {
            subtitlesData = rawParsed.subtitles;
        } else if (rawParsed && Array.isArray(rawParsed.subs)) {
            subtitlesData = rawParsed.subs;
        }

        // 3. Map danh sách phụ đề

        toast("Đang tiến hàng dịch phụ đề tiếng anh để dự phòng.")
        subtitlesData.forEach(function(item) {
            var itemUrl = item.url || item.file || item.src || "";
            var sname = item.name || item.display || item.label || "Subtitle";
            if (!itemUrl) return;
            if (sname.match(/english|eng/i)){
              itemUrl = "https://trans.alokillgtv02.workers.dev/?sub_url="+BASE64.encode(itemUrl)+"&sl=auto&tl=vi&cache=false";
              item.mimetype = "text/vtt"
              console.log("dịch subeng:\n" + itemUrl);
              sname = "[4. AI] Vietsub"
            }
            subtitleList.push({
                lang: sname,
                url: itemUrl,
                mimeType: item.mimetype || item.mimeType || "text/vtt"
            });
        });

        // 4. Sắp xếp ưu tiên phụ đề
        function getSubtitlePriority(langName) {
            var str = String(langName || "").toUpperCase();

            if (str.indexOf("VAX") > -1 && str.indexOf("ENGLISH") === -1) return 1;
            if (str.indexOf("WYZIE") > -1 && str.indexOf("ENGLISH") === -1) return 2;
            if ((str.indexOf("OPENSUB") > -1 || str.indexOf("SHEGUST") > -1) && str.indexOf("AI") === -1 && str.indexOf("ENGLISH") === -1) return 3;
            if (str.indexOf("AI") > -1) return 4;
            if (str.indexOf("ENGLISH") > -1 || str.indexOf("ENG") > -1) return 5;

            return 6;
        }

        subtitleList.sort(function(a, b) {
            return getSubtitlePriority(a.lang) - getSubtitlePriority(b.lang);
        });

        
        console.log("dataSub:\n" + res.body);
      }
      else{
        toast("Phim này không tìm được phụ đề.")
      }
      toast("Mọi thứ đã xong, tiến hành phát video mượt mà.")
      // subApiUrl = "https://getsubtitle.alokillgtv.workers.dev/?id=" + itemId + "&imdb_id=" + imdbId + "&type=tv&tmdb=" + tmdbId + "&season=" + (season || "1") + "&episode=" + (episode || "1") + mimeParam + "&stream=" + encodeURIComponent(encodedStream);
      console.log("parseDetailResponse fetch\n" + stream);
      var $return = JSON.stringify({
        url: stream,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": BASEURL,
          "Origin": BASEURL
        },
        subtitles: subtitleList,
        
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