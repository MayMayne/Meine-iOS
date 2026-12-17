var BASEURL = "https://moviedb.alokillgtv.workers.dev";
var BASEAPI = "https://moviedb.alokillgtv.workers.dev";
var BASESV = "novahd";
var BASELINK = BASEURL;
var popup_html = "";
function getManifest() {
  return JSON.stringify({
    id: "novahd",
    name: "Nguồn NovaHD",
    description: "Nguồn phim NovaHD",
    "version": "2.7",
    "author": "Alokillgtv",
      "headers":{
          "X-VAX-YB": "deo_co_gi_de_coi"
      },
    info: "",
    BASEURL: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/novahd.png",
    isEnabled: true,
    "adblock": false,
    type: "MOVIE",
    "subtitleCat": false,
    playerType: "exoplayer"
  });
}
//     popup_html: popup_html,
// ===== HÀM MENU LIST BEGIN ======

// Tạo List phim ở menu Home
  //           {"slug": "/api/themoviedb?endpoint=tv/top_rated&language=vi-VN","title": "TV SHOW Hot","type": "Horizontal"},
  //           {"slug": "/api/themoviedb?endpoint=trending/movie/day&language=vi-VN","title": "Phim Mới","type": "Grid"}
  function getHomeSections() {
      return JSON.stringify([
          {"slug": "/api/themoviedb?endpoint=movie/now_playing&language=vi-VN","title": "Phim Chiếu Rạp","type": "Horizontal"},
          {"slug": "/api/themoviedb?endpoint=tv/top_rated&language=vi-VN","title": "TV SHOW Hot","type": "Horizontal"},
          {"slug": "/api/themoviedb?endpoint=movie/top_rated&language=vi-VN","title": "Phim Lẻ Hot","type": "Horizontal"},
           {"slug": "/api/themoviedb?endpoint=trending/movie/day&language=vi-VN","title": "Phim Mới","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
 function getLISTmenu() {
    try {
        return `[
            { "name": "Phim Thịnh Hành", "link": "/api/themoviedb?endpoint=trending/movie/day&language=vi-VN" },
            { "name": "Phim Đang Chiếu Rạp", "link": "/api/themoviedb?endpoint=movie/now_playing&language=vi-VN" },
            { "name": "Phim Lẻ Đánh Giá Cao", "link": "/api/themoviedb?endpoint=movie/top_rated&language=vi-VN" },
            { "name": "TV Show Thịnh Hành", "link": "/api/themoviedb?endpoint=trending/tv/day&language=vi-VN" },
            { "name": "TV Show Đang Phát Sóng", "link": "/api/themoviedb?endpoint=tv/on_the_air&language=vi-VN" },
            { "name": "TV Show Đánh Giá Cao", "link": "/api/themoviedb?endpoint=tv/top_rated&language=vi-VN" },
            { "name": "Phim Hành Động", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=28&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Phiêu Lưu", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=12&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Hoạt Hình", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=16&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Hài Hước", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=35&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Hình Sự", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=80&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Tài Liệu", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=99&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Chính Kịch", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=18&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Gia Đình", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=10751&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Cổ Trang / Khai Phá", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=36&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Kinh Dị", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=27&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Âm Nhạc", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=10402&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Bí Ẩn / Trinh Thám", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=9648&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Lãng Mạn", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=10749&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Viễn Tưởng (Sci-Fi)", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=878&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Giật Gân / Gián Điệp", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=53&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Chiến Tranh", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=10752&sort_by=popularity.desc&language=vi-VN" },
            { "name": "Phim Miền Tây (Western)", "link": "/api/themoviedb?endpoint=discover/movie&with_genres=37&sort_by=popularity.desc&language=vi-VN" }
        ]`;
    } catch (e) {
        if (typeof log === "function") log("getLISTmenu[err]:\n " + e);
        return `[{"link":"/","name":"Đang lỗi getLISTmenu()"}]`;
    }
}



 // getHomeSections(), getLISTmenu()
// ===== HÀM MENU LIST END ======

// ===== HÀM TẠO URL BEGIN ======

function getUrlList(slug, filtersJson) {
    var paramPage = "&page=";
    try {
        log("getUrlList[url]: \n" + slug);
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

        // Kiểm tra xem đã có dấu ? hay chưa để nối &page= hoặc ?page=
        if (page > 0 && resultUrl.indexOf("page=") === -1) {
            var hasQuery = resultUrl.indexOf("?") > -1;
            resultUrl += (hasQuery ? "&page=" : "?page=") + page;
        }

        // CHỈ làm sạch // ở phần Domain, không đụng vào phần query string (?)
        var parts = resultUrl.split("?");
        parts[0] = parts[0].replace(/([^:]\/)\/+/g, "$1");
        var finalUrl = parts.join("?");

        return finalUrl;
    } catch (e) {
        log("getUrlList[err]:\n " + e);
        return BASEURL;
    }
}
  
  function getUrlSearch(keyword, filtersJson) {
      var paramSearch = "/api/themoviedb?endpoint=search/multi&language=vi-VN&query=";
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
          
          var resultUrl = BASELINK + paramSearch + encodedKeyword;
          if (page > 1) {
              resultUrl += paramPage + page;
          }
  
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
function parseListResponse(html, $url) {
    log("ListGetURL:\n" + $url);
    try {
        if (!html) {
            return JSON.stringify({ "items": [], "pagination": { "currentPage": 1, "totalPages": 1 } });
        }

        var $data = (typeof html === 'object') ? html : JSON.parse(html);
        var items = [];

        var isTVList = false;
        if ($url && ($url.indexOf('endpoint=tv/') > -1 || $url.indexOf('endpoint=trending/tv') > -1 || $url.indexOf('discover/tv') > -1)) {
            isTVList = true;
        }

        var results = $data.results || $data.data || [];

        if (Array.isArray(results)) {
            results.forEach(function(item) {
                if (!item) return;

                var idvd = item.id + "&server="+BASESV+"&getsv=true";
                
                var isTV = isTVList || item.media_type === "tv" || item.first_air_date !== undefined || item.name !== undefined;
                var mediaType = isTV ? "tv" : "movie";

                // TMDB: Movie dùng 'title', TV Show dùng 'name'
                var title = item.name || item.title || item.original_name || item.original_title || ""; 
                
                var poster = item.poster_path ? ("https://image.tmdb.org/t/p/w500" + item.poster_path) : "";
                var background = item.backdrop_path ? ("https://image.tmdb.org/t/p/w780" + item.backdrop_path) : "";
                
                var releaseDate = item.first_air_date || item.release_date || "";
                var year = releaseDate ? releaseDate.split('-')[0] : "";
                var quality = year || "HD";
                var lang = item.original_language ? item.original_language.toUpperCase() : "";

                // ĐỂ PATH TƯƠNG ĐỐI (Không cộng BASELINK ở đây)
                var id = "/api/themoviedb?endpoint=" + mediaType + "/" + idvd + "&language=vi-VN";

                if (title && idvd) {
                    items.push({
                        "id": id,
                        "title": title,
                        "quality": quality,
                        "episode_current": isTV ? "Phim Bộ" : "Phim Lẻ",
                        "posterUrl": poster,
                        "backdropUrl": background,
                        "year": year,
                        "lang": lang
                    });
                }
            });
        }

        log("parseListResponse parsed count: " + items.length + " for " + $url);

        return JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": $data.page || 1,
                "totalPages": $data.total_pages || 1
            }
        });
    } catch (e) {
        log("parseListResponse[err]:\n " + e + "\nURL: " + $url);
        return JSON.stringify({
            "items": [],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}
// ===== HÀM TẠO KHỐI LIST PHIM END ======

// Bảng ánh xạ ID thể loại TMDB
var GENRE_MAP = {
  28: { name: "Hành Động", slug: "28" },
  12: { name: "Phiêu Lưu", slug: "12" },
  16: { name: "Hoạt Hình", slug: "16" },
  35: { name: "Hài Hước", slug: "35" },
  80: { name: "Hình Sự", slug: "80" },
  99: { name: "Tài Liệu", slug: "99" },
  18: { name: "Chính Kịch", slug: "18" },
  10751: { name: "Gia Đình", slug: "10751" },
  14: { name: "Phép Thuật / Kỳ Bào", slug: "14" },
  36: { name: "Lịch Sử", slug: "36" },
  27: { name: "Kinh Dị", slug: "27" },
  10402: { name: "Âm Nhạc", slug: "10402" },
  9648: { name: "Bí Ẩn / Trinh Thám", slug: "9648" },
  10749: { name: "Lãng Mạn", slug: "10749" },
  878: { name: "Viễn Tưởng", slug: "878" },
  10770: { name: "Phim Truyền Hình", slug: "10770" },
  53: { name: "Giật Gân", slug: "53" },
  10752: { name: "Chiến Tranh", slug: "10752" },
  37: { name: "Miền Tây", slug: "37" },
  // Thể loại dành riêng cho TV Show
  10759: { name: "Hành Động & Phiêu Lưu", slug: "10759" },
  10762: { name: "Trẻ Em", slug: "10762" },
  10763: { name: "Tin Tức", slug: "10763" },
  10764: { name: "Thực Tế", slug: "10764" },
  10765: { name: "Viễn Tưởng & Thần Thoại", slug: "10765" },
  10766: { name: "Phim Truyền Kỳ (Soap)", slug: "10766" },
  10767: { name: "Trò Truyện", slug: "10767" },
  10768: { name: "Chính Trị & Chiến Tranh", slug: "10768" }
};

/**
 * Chuyển mảng genre IDs thành chuỗi Markdown [tên](url)
 * @param {Array<number>} ids - Mảng chứa các ID thể loại
 * @param {string} baseUrl - Đường dẫn API gốc (mặc định trỏ về vercel endpoint)
 * @returns {string} Chuỗi danh sách thể loại phân cách bằng dấu phẩy
 */
function getGenres(ids = [], baseUrl = '/api/themoviedb?endpoint=discover/movie&with_genres=') {
  if (!Array.isArray(ids)) return '';

  return ids
    .map(id => {
      const genre = GENRE_MAP[id];
      if (!genre) return null;
      
      const url = `${baseUrl}${genre.slug}&sort_by=popularity.desc&language=vi-VN`;
      return `[${genre.name}](${url})`;
    })
    .filter(Boolean)
    .join(', ');
}

// --- VÍ DỤ SỬ DỤNG ---
//const input = [28, 80, 18, 53];
//const result = getGenres(input);

//console.log(result);



// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
// =========================================================
// 1. HÀM PARSE MOVIE DETAIL (XỬ LÝ DỮ LIỆU TMDB & NOVAHD)
// =========================================================
function parseMovieDetail(html, url, datasend) {
    try {
        var rawText = (typeof html === "object" && html !== null) ? JSON.stringify(html) : String(html || "").trim();
        var $data = null;
        if (rawText && rawText.charAt(0) === "{") {
            try { $data = JSON.parse(rawText); } catch (e1) { $data = null; }
        }
        if ((!$data || !$data.id) && typeof httpRequest === "function" && url && String(url).indexOf("http") === 0) {
            try {
                var retryRes = httpRequest(String(url), {
                    method: "GET",
                    headers: {
                        "X-VAX-YB": "deo_co_gi_de_coi",
                        "User-Agent": "VaxPlayer",
                        "Accept": "application/json"
                    }
                });
                var retryBody = retryRes ? String(retryRes.body || retryRes.text || "").trim() : "";
                if (retryBody && retryBody.charAt(0) === "{") {
                    $data = JSON.parse(retryBody);
                }
            } catch (eRetry) {}
        }
        var urlTmdbM = String(url || "").match(/endpoint=(movie|tv)\/(\d+)/i);
        if (!$data || !$data.id) {
            if (urlTmdbM && urlTmdbM[1].toLowerCase() === "movie") {
                var dsObj = null;
                try { if (datasend) dsObj = JSON.parse(String(datasend)); } catch (eDs) {}
                $data = {
                    id: urlTmdbM[2],
                    title: (dsObj && (dsObj.title || dsObj.name)) || "",
                    poster_path: "",
                    backdrop_path: "",
                    overview: (dsObj && dsObj.description) || ""
                };
            } else {
                return JSON.stringify({ id: url || "", title: "Lỗi", description: "TMDB detail worker unavailable", servers: [], extra: "" });
            }
        }
        var tmdbId = $data.id || (urlTmdbM ? urlTmdbM[2] : "");
        var isTV = (url && url.indexOf("endpoint=tv/") > -1) || $data.first_air_date !== undefined;

        var NUM_SERVERS = 10;
        var WORKER = "https://getsubtitle.alokillgtv.workers.dev/";
        var servers = [];

        if (isTV) {
            // ===== PHIM BỘ: 1 server chứa tất cả tập, mỗi tập có 5 sub-server qua ids =====
            var allEps = [];
            if ($data.seasons && Array.isArray($data.seasons)) {
                $data.seasons.forEach(function(s) {
                    var sNum = s.season_number !== undefined ? s.season_number : s.seasonNumber;
                    if (sNum === 0) return;
                    var epCount = s.episode_count || (s.episodes ? s.episodes.length : 0);
                    for (var e = 1; e <= epCount; e++) allEps.push({ season: sNum, episode: e });
                });
            }
            if (allEps.length === 0) allEps.push({ season: 1, episode: 1 });

            var episodes = allEps.map(function(ep) {
                var baseUrl = WORKER + "?type=tv&tmdb=" + tmdbId
                            + "&season=" + ep.season
                            + "&episode=" + ep.episode;

                var ids = [];
                for (var s = 1; s <= NUM_SERVERS; s++) {
                    ids.push({
                        name: "Server " + s,
                        url: baseUrl + "&server=" + s
                    });
                }

                return {
                    id: baseUrl + "&server=1",
                    name: "Mùa " + ep.season + " - Tập " + ep.episode,
                    slug: "s" + ep.season + "e" + ep.episode,
                    ids: ids
                };
            });

            servers.push({ name: "Nguồn Phim", episodes: episodes });

        } else {
            // ===== PHIM LẺ: 5 server ngoài, mỗi server 1 tập Full =====
              var baseUrl = WORKER + "?type=movie&tmdb=" + tmdbId;       
                servers.push({
                    name: "Server",
                    episodes: [{
                        id: baseUrl + "&server=1",
                        name: "Xem ngay",
                        slug: "full",
                        ids: [{
                          name: "Server 1",
                          url: baseUrl + "&server=1"
                        },{
                          name: "Server 2",
                          url: baseUrl + "&server=2"
                        },{
                          name: "Server 3",
                          url: baseUrl + "&server=3"
                        },{
                          name: "Server 4",
                          url: baseUrl + "&server=4"
                        },{
                          name: "Server 5",
                          url: baseUrl + "&server=5"
                        },{
                          name: "Server 6",
                          url: baseUrl + "&server=6"
                        },{
                          name: "Server 7",
                          url: baseUrl + "&server=7"
                        },{
                          name: "Server 8",
                          url: baseUrl + "&server=8"
                        },{
                          name: "Server 9",
                          url: baseUrl + "&server=9"
                        },{
                          name: "Server 10",
                          url: baseUrl + "&server=10"
                        }]
                    }]
                });
        }

        return JSON.stringify({
            id: url || "",
            title: $data.title || $data.name || "",
            posterUrl: $data.poster_path ? ("https://image.tmdb.org/t/p/w500" + $data.poster_path) : "",
            backdropUrl: $data.backdrop_path ? ("https://image.tmdb.org/t/p/w780" + $data.backdrop_path) : "",
            description: $data.overview || "",
            servers: servers,
            extra: ""
        });

    } catch (e) {
        return JSON.stringify({ id: url || "", title: "Lỗi", description: String(e), servers: [], extra: "" });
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
  try {
    console.log("sub\n" + html)
    var tmdbMatch = url.match(/[?&](?:tmdb|tmdb_id|tmdbId)=(\d+)/i);
    var seasonMatch = url.match(/[?&]season=(\d+)/i);
    var epMatch = url.match(/[?&]episode=(\d+)/i);
    var serverMatch = url.match(/[?&]server=(\d+)/i);
    var server = serverMatch ? serverMatch[1] : "1";
    var tmdbId = tmdbMatch ? tmdbMatch[1] : "";
    var season = seasonMatch ? seasonMatch[1] : "1";
    var episode = epMatch ? epMatch[1] : "1";

    var isTV = (url.indexOf("type=show") > -1) || (seasonMatch && epMatch);
    var subApiUrl = "";

    if (isTV) {
      subApiUrl = "https://novahd.cc/api/sources?type=tv&tmdbId=" + tmdbId + "&season=" + season + "&episode=" + episode + "&server=" + server
    } else {
      subApiUrl = "https://novahd.cc/api/sources?type=movie&tmdbId=" + tmdbId  + "&server=" + server
    }
    console.log("parseDetail subtile: \n" + subApiUrl);

    // 1) Try direct JSON fetch first (zero WebView when CF allows!)
    if (typeof httpRequest === "function") {
      try {
        var r = httpRequest(subApiUrl, {
          method: "GET",
          headers: {
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            "Referer": "https://novahd.cc/",
            "Accept": "application/json",
            "X-VAX-YB": "deo_co_gi_de_coi"
          }
        });
        if (r && r.status === 200 && r.body && String(r.body).trim().charAt(0) === "{") {
          var directOut = parseEmbedResponse(r.body, subApiUrl, JSON.stringify(html));
          if (directOut && directOut.indexOf("blankvd.mp4") === -1) return directOut;
        }
      } catch (eDirect) {}
    }

    // 2) Cloudflare-safe Sniffer fallback: wait for JSON body in WKWebView & extract stream URL cleanly
    var srvIdx = Math.max(0, (parseInt(server, 10) || 1) - 1);
    var novaSniffJS = "(function(){var done=false;function scan(){if(done)return;try{var t=(document.body&&(document.body.innerText||document.body.textContent)||'').trim();if(t&&t.charAt(0)==='{'){var j=JSON.parse(t);var arr=j.sources||j.data||[];if(Array.isArray(arr)&&arr.length){var pick=arr[" + srvIdx + "]||arr[0];var u=pick&&(pick.url||pick.streamUrl);if(u&&/^https?:\\/\\//i.test(u)){done=true;if(window.SnifferBridge&&window.SnifferBridge.play){window.SnifferBridge.play(u,JSON.stringify({'Referer':'https://novahd.cc/','Origin':'https://novahd.cc','User-Agent':navigator.userAgent}));}}}}}catch(e){}}scan();setInterval(scan,600);})();";

    return JSON.stringify({
      url: subApiUrl,
      mimeType: "text/html",
      isEmbed: true,
      headers: {
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
        "Referer": "https://novahd.cc/",
        "X-VAX-YB": "deo_co_gi_de_coi",
        "Sniffer": "true",
        "Custom-Js": novaSniffJS
      },
      datasend: JSON.stringify(html)
    });

  } catch (e) {
    return JSON.stringify({ 
      url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
      mimeType: "video/mp4", 
      isEmbed: false, headers: {}, subtitles: [] 
    });
  }
}

function getParam(url) {
    var params = {
        type: "",
        id: "",
        imdb_id: "",
        ttid: "",
        title: "",
        season: "",
        episode: "",
        server: "",
        tmdb: ""
    };

    if (!url || typeof url !== "string") return params;

    // Lấy phần query string sau dấu '?' (nếu có)
    var queryString = url.indexOf("?") > -1 ? url.split("?")[1] : url;

    // Tách các cặp key=value phân cách bởi dấu '&'
    var pairs = queryString.split("&");

    pairs.forEach(function(pair) {
        if (!pair) return;

        // Bóc tách key và value bằng RegExp
        var match = pair.match(/^([^=]+)=(.*)$/);
        if (match) {
            var key = match[1].trim();
            var rawValue = match[2].trim();

            // Decode value (xử lý unicode và khoảng trắng)
            var value = "";
            try {
                value = decodeURIComponent(rawValue);
            } catch (e) {
                value = rawValue;
            }

            // Gán giá trị vào object tương ứng nếu key tồn tại
            if (params.hasOwnProperty(key)) {
                params[key] = value;
            }
        }
    });

    return params;
}
  
// =========================================================
// 3. PARSE EMBED RESPONSE (GIỮ NGUYÊN CODE CỦA BẠN)
// =========================================================
function parseEmbedResponse(html, url, datasend) {
    console.log("parseEmbedResponse [url]: " + url);
    console.log("Datasend len: " + (datasend ? datasend.length : 0));

    try {
        // 1. Parse raw Nova JSON từ html
        if (!html) throw new Error("html rỗng");
        var raw = (typeof html === "object") ? html : JSON.parse(html);
        var sources = raw.sources || [];
        if (!Array.isArray(sources) || sources.length === 0) {
            throw new Error("Nova không có sources");
        }

        // 2. Lấy server index từ URL (server=1 hoặc server=1,1 đều bắt số đầu)
        var serverIdx = 1;
        var sMatch = url.match(/[?&]server=(\d+)/);
        if (sMatch) serverIdx = parseInt(sMatch[1], 10);
        var idx = serverIdx - 1;
        if (idx < 0 || idx >= sources.length) idx = 0;

        var selected = sources[idx];
        if (!selected || !selected.url) throw new Error("Server " + serverIdx + " không có URL");
        var streamUrl = selected.url;
        var fmt = (selected.type || "").toLowerCase();

        console.log("▶ Server " + (idx + 1) + "/" + sources.length + " - " + (selected.name || selected.provider || ""));

        // 3. MimeType
        var mimeType = "application/x-mpegURL";
        var cleanUrl = streamUrl.split("?")[0].toLowerCase();
        if (fmt === "mp4" || cleanUrl.endsWith(".mp4"))      mimeType = "video/mp4";
        else if (fmt === "dash" || cleanUrl.endsWith(".mpd")) mimeType = "application/dash+xml";
        else if (cleanUrl.endsWith(".mkv"))                  mimeType = "video/x-matroska";

        // 4. Parse datasend -> subtitle list (đã được worker getsubtitle trả về sẵn)
// 4. Parse datasend - xử lý cả trường hợp string lồng string
        var subtitleList = [];
        if (datasend) {
            try {
                var subData = datasend;
                // Parse lần 1
                if (typeof subData === "string") {
                    try { subData = JSON.parse(subData); } catch(e1) {}
                }
                // Nếu vẫn là string -> parse lần 2 (do bị bọc quote)
                if (typeof subData === "string") {
                    try { subData = JSON.parse(subData); } catch(e2) {}
                }
                // Nếu vẫn là string -> thử bỏ quote thủ công
                if (typeof subData === "string") {
                    try { subData = JSON.parse(subData.replace(/^"+|"+$/g, "")); } catch(e3) {}
                }
        
                if (Array.isArray(subData)) {
                    subData.forEach(function(item) {
                        var subUrl = item.url || item.file || item.src || "";
                        if (!subUrl) return;
                        var sname = item.name || item.label || item.lang || "Subtitle";
                        var subMime = item.mimetype || item.mimeType || "application/x-subrip";
        
                        if (/english|eng/i.test(sname) && !/viet/i.test(sname)) {
                            subUrl = "https://trans.alokillgtv02.workers.dev/?sub_url="
                                   + BASE64.encode(subUrl) + "&sl=auto&tl=vi&cache=false";
                            sname = "[4. AI] Vietsub";
                            subMime = "text/vtt";
                        }
        
                        subtitleList.push({
                            lang: sname,
                            url: subUrl,
                            mimeType: subMime
                        });
                    });
                } else {
                    console.log("datasend type: " + typeof subData);
                }
            } catch (eSub) {
                console.log("Parse datasend err: " + eSub);
            }
        }

        // 5. Sắp xếp ưu tiên sub
        function getPri(name) {
            var s = String(name || "").toUpperCase();
            if (s.indexOf("VAX") > -1 && s.indexOf("ENGLISH") === -1) return 1;
            if (s.indexOf("WYZIE") > -1 && s.indexOf("ENGLISH") === -1) return 2;
            if ((s.indexOf("OPENSUB") > -1 || s.indexOf("SHEGUST") > -1)
                && s.indexOf("AI") === -1 && s.indexOf("ENGLISH") === -1) return 3;
            if (s.indexOf("AI") > -1) return 4;
            if (s.indexOf("ENGLISH") > -1 || s.indexOf("ENG") > -1) return 5;
            return 6;
        }
        subtitleList.sort(function(a, b) { return getPri(a.lang) - getPri(b.lang); });

        console.log("▶ MimeType: " + mimeType + " | Subs: " + subtitleList.length);

        return JSON.stringify({
            url: streamUrl,
            mimeType: mimeType,
            isEmbed: false,
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": "https://novahd.cc/",
                "X-VAX-YB": "deo_co_gi_de_coi",
                "Origin": "https://novahd.cc"
            },
            skipTimes: [
                { start: 0, end: 32, type: "ad" }
            ],
            subtitles: subtitleList
        });

    } catch (e) {
        console.log("[Lỗi parseEmbedResponse]", e);
        return JSON.stringify({
            url: "",
            mimeType: "",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    }
}

} // parseDetailResponse, parseEmbedResponse
// ===== HÀM TẠO XỬ LÝ STREAM PHIM END ======

// ==== HÀM TẠO CUSTOM SCRIPT BEGIN ====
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
  function getUrlDetail(slug) {
      try {
          if (!slug) return "";
          if (slug.indexOf('http') === 0) return slug;
          var detailUrl = BASEURL  + slug;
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
          return "https://example.com"; 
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

function buildMenu(menuStr, type) { 
    try {
        var menuArray = JSON.parse(menuStr); 
        var menulist = []; 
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
    } catch (e) {
        if (typeof log === "function") log("buildMenu[err]:\n " + e);
        return [];
    }
}




function getPrimaryCategories() {
    try {
        var rawList = getLISTmenu();
        var menulist = buildMenu(rawList);
        return JSON.stringify(menulist);
    } catch (e) {
        if (typeof log === "function") log("getPrimaryCategories[err]:\n " + e);
        return JSON.stringify([]);
    }
}

// Tạo thẻ chủ đề filter cho App/Extension
function getFilterConfig() {
    try {
        var listurl = getLISTmenu();
        var menulist = buildMenu(listurl);
        return JSON.stringify({
            category: menulist
        });
    } catch (e) {
        if (typeof log === "function") log("getFilterConfig[err]:\n " + e);
        return JSON.stringify({ category: [] });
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

  

  // Hàm chuyển đổi text html %20 sang text thuần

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
