var iddomain = "1phim"
BASEURL = "https://www.baprang1.com";
var BASELINK = BASEURL;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "phimlongtieng",
      "name": "Phim Lồng Tiếng",
      "version": "2.7",
      "author": "Alokillgtv",
      "info": "",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/phimlongtieng.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "MOVIE",
      "subtitleCat": false,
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
{
// Tạo List phim ở menu Home
  function getHomeSections() {
      /* localStorage.clear(); // disabled: làm mất lịch sử/cache */
      return JSON.stringify([
          {"slug": "/index.php?do=phim&act=searchs&year=2026&phim_group=1","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/index.php?do=phim&act=searchs&year=2026&phim_group=2","title": "Phim Bộ","type": "Horizontal"},
          {"slug": "/search/ffvn/","title": "Lồng Tiếng FFVN","type": "Horizontal"},
          {"slug": "/search/uslt/","title": "Lồng Tiếng US","type": "Horizontal"},
          {"slug": "/phim-moi","title": "Phim Mới","type": "Grid"}
      ]);
  }


if (typeof httpRequest === "function") {
  var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json", { method: "GET", headers: { "User-Agent": "VaxPlayer", "Accept": "application/json" } });
  if (res && res.isSuccessful) {
    var resobj = JSON.parse(res.body);
    var candDomain = (resobj && resobj[iddomain] && resobj[iddomain].new) ? String(resobj[iddomain].new) : "";
    if (candDomain.indexOf("http") === 0 && candDomain.indexOf("baprangtv.com") === -1) {
      BASEURL = candDomain;
    } else {
      BASEURL = "https://www.baprang1.com";
    }
  } else {
    BASEURL = "https://www.baprang1.com";
  }
} else {
  BASEURL = "https://www.baprang1.com";
}

BASELINK = BASEURL;
console.log("BASEURL " + BASEURL);

  
  // Hàm khởi tạo thẻ chủ đề
  function getLISTmenu() {
    try{
      return `[
  {
    "link": "/index.php?do=phim&act=searchs&year=2026&phim_group=1",
    "name": "Phim Lẻ"
  },
    {
    "link": "/index.php?do=phim&act=searchs&year=2026&phim_group=2",
    "name": "Phim Bộ"
  },
    {
    "link": "/search/ffvn/",
    "name": "Lồng Tiếng FFVN"
  },
    {
    "link": "/search/uslt/",
    "name": "Lồng Tiếng US"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-hanh-dong",
    "name": "Phim Hành Động"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-vo-thuat",
    "name": "Phim Võ Thuật"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-tam-ly",
    "name": "Phim Tâm Lý"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-hai-huoc",
    "name": "Phim Hài Hước"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-hoat-hinh",
    "name": "Phim Hoạt Hình"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-phieu-luu",
    "name": "Phim Phiêu Lưu"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-kinh-di",
    "name": "Phim Kinh Dị"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-hinh-su",
    "name": "Phim Hình Sự"
  },
  {
    "link": "/index.php?do=phim&act=searchs&phim_theloai=phim-chien-tranh",
    "name": "Phim Chiến Tranh"
  },
  {
    "link": "/the-loai/phim-than-thoai/",
    "name": "Phim Thần Thoại"
  },
  {
    "link": "/the-loai/phim-vien-tuong/",
    "name": "Phim Viễn Tưởng"
  },
  {
    "link": "/the-loai/phim-co-trang/",
    "name": "Phim Cổ Trang"
  },
  {
    "link": "/the-loai/am-nhac/",
    "name": "Âm Nhạc"
  },
  {
    "link": "/the-loai/tv-show/",
    "name": "TV Show"
  }
]`;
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
      var paramPage = "page=";
      try {
          //log("getUrlList[url]: \n" + slug);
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
              } catch (e) {log("getUrlList():\n" + e)}
          }
          var resultUrl = BASELINK;
          if (path) {
              resultUrl += (path.indexOf("/") === 0 ? "" : "/") + path;
          }
          var _isSearchPath = /\/search\//i.test(resultUrl);
          if (page > 0 && resultUrl.indexOf("page") === -1 && resultUrl.indexOf("phim-moi") == -1 && !_isSearchPath) {
              
              if(resultUrl.indexOf("?") > -1){
                paramPage = "&" + paramPage;
              }
              else{
                paramPage = "?" + paramPage;
              }
              resultUrl += paramPage + page;
          }
          if (page > 0 && resultUrl.indexOf("phim-moi") > -1) {
              resultUrl += "-" + paramPage.replace("=","") + "-" + page + "/";
          }
          if (page > 0 && _isSearchPath) {
              resultUrl += page + "/";
          }
          var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
          return finalUrl;
      } catch (e) {
          log("getUrlList[err]:\n " + e);
          return BASEURL;
      }
  }
  
  function toSlug(str) {
    if (!str) return "";
    return str
        .toLowerCase()
        .normalize("NFD") // Tách chữ cái và dấu thanh
        .replace(/[\u0300-\u036f]/g, "") // Xóa các dấu thanh
        .replace(/đ/g, "d")
        .replace(/Đ/g, "d")
        .replace(/[^a-z0-9\s-]/g, "") // Xóa ký tự đặc biệt
        .trim()
        .replace(/\s+/g, "-") // Thay khoảng trắng bằng dấu -
        .replace(/-+/g, "-"); // Xóa dấu - trùng lặp
}

function getUrlSearch(keyword, filtersJson) {
    var paramSearch = "/search/";
    var paramPage = "/";
    try {
        var page = 1;
        if (filtersJson) {
            var fixedJson = filtersJson
                .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                .replace(/:,/g, ':');
            try {
                var filters = JSON.parse(fixedJson);
                page = parseInt(filters.page) || 1;
            } catch (e) {
                log("getUrlList():\n" + e);
            }
        }

        // Chuyển keyword từ "Xuyên Không" -> "xuyen-khong"
        var slugKeyword = toSlug(keyword || "");
        
        var resultUrl = BASELINK + paramSearch + slugKeyword;
        if (page > 1) {
            if (resultUrl.indexOf("danh-sach-phim") > -1) {
                paramPage = "/" + paramPage;
            } else {
                paramPage = "-" + paramPage;
            }
            resultUrl += paramPage + page;
        }

        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1") + "/";
        
        log("getUrlSearch[url]: \n" + finalUrl);
        return finalUrl;

    } catch (e) {
        log("getUrlSearch[err]:\n " + e);
        return BASEURL;
    }
}
}  // getUrlList, getUrlSearch
// http://vkey.vn/animevv
// /quoc-gia/M%E1%BB%B9
// /top
//filtersJson = "{page:5}"
//getUrlList("/top", filtersJson)
//getUrlSearch("girl", filtersJson)
// ===== HÀM TẠO URL END ======

// ===== HÀM TẠO KHỐI LIST PHIM BEGIN ======
function parseListResponse(html, $url) {
    console.log("listMV\n" + $url)
    try {
        var $doc = _$(html);
        var items = [];
        $doc.find(".list-film li").each(function() {
            var id = this.find("a").attr("href");
            var title = this.find("a").attr("title");
            //console.log("listMV " + title)
            var poster = this.find("img").attr("src");
            var background = poster;
            var quality = this.find(".HD").text();
            var episode_current = this.find(".status").text();
            var match = this.find(".name").text();
            var year = 2026
            if (match) {
                var ym = match.match(/(\d+)$/);
                if (ym) year = ym[1];
            }
            var lang = episode_current.replace(/\d+\/\d+/, "");

            if (title && title.length > 1 && poster && poster.length > 5) {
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
            //console.log("List item ["+$url+"]: \n" + JSON.stringify(items))

        })
        if (items.length === 0) {
            $doc.find("article.grid-item").each(function() {
                var $a = this.find("a.poster");
                if (!$a.length) $a = this.find("a");
                var id = $a.attr("href") || "";
                var title = $a.attr("data-title") || $a.attr("title") || this.find("img").attr("alt") || "";
                title = String(title).replace(/^Poster\s+/i, "").trim();
                var poster = this.find("img").attr("src") || this.find("img").attr("data-src") || "";
                var quality = this.find(".ep-tag b").text().trim() || $a.attr("data-ep") || "HD";
                var lang = this.find(".ep-tag em").text().trim() || "Vietsub";
                var year = $a.attr("data-year") || "2026";
                if (id && title && title.length > 1) {
                    if (id.indexOf("http") !== 0) id = BASELINK + (id.indexOf("/") === 0 ? "" : "/") + id;
                    items.push({
                        "id": id,
                        "title": title,
                        "quality": quality,
                        "episode_current": quality + (lang ? " " + lang : ""),
                        "posterUrl": poster,
                        "backdropUrl": poster,
                        "year": year,
                        "lang": lang
                    });
                }
            });
        }
        //console.log("List item ["+$url+"]: \n" + JSON.stringify(items))
        var $return = JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": 1,
                "totalPages": 9999
            }
        });
        //console.log("Return List:\n" + $return)
        return $return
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
//html = sourceHTML;
//$data = parseJSDataIsolated(script);
// ===== HÀM TẠO KHỐI LIST PHIM END ======

// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
function decodeHTMLtext(str) {
    if (!str) return "";
    return String(str)
        .replace(/&#(\d+);/g, function (_, dec) { return String.fromCharCode(parseInt(dec, 10)); })
        .replace(/&#x([0-9a-fA-F]+);/g, function (_, hex) { return String.fromCharCode(parseInt(hex, 16)); })
        .replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;/g, "'")
        .replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&nbsp;/g, " ").trim();
}
function getparam(url, key) {
    try {
        var q = String(url || "").split("?")[1] || "";
        q = q.split("#")[0];
        var parts = q.split("&");
        for (var i = 0; i < parts.length; i++) {
            var eq = parts[i].indexOf("=");
            var k = eq >= 0 ? decodeURIComponent(parts[i].slice(0, eq)) : decodeURIComponent(parts[i]);
            if (k === key) return eq >= 0 ? decodeURIComponent(parts[i].slice(eq + 1).replace(/\+/g, " ")) : "";
        }
    } catch (e) {}
    return "";
}

function parseMovieDetail(html, url) {
    log("parseMovieDetail[url]: \n" + url);
    try {
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
        var $doc = _$(html);
        var id = url;
        var posterUrl = $doc.find('meta[property="og:image"]').attr("content");
        var backdropUrl = posterUrl;
        var title = $doc.find('meta[property="og:title"]').attr("content");;
        var originName = title;
        var description = decodeHTMLtext($doc.find('.detail-content-main').text());
        var director = "";
        var casts = "";
        var category = $doc.find("dt:content('Genre:')").next().text();;
        // menu category
        var duration = "";
        var status = $doc.find("dt:content('Status:')").next().text();
        var episode_current = "episode_current";
        var year = $doc.find("dt:content('Year:')").next().text();
        var quality = "";
        var rating = "";
        var country = $doc.find("dt:content('Country:')").next().text();
        var lang = $doc.find("dt:content('Episode:')").next().text();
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

        function _bapBuildEpItem(href, rawLabel, idx) {
            var fullUrl = href.indexOf("http") === 0 ? href : (BASELINK + (href.indexOf("/") === 0 ? "" : "/") + href);
            var cleanText = String(rawLabel || "").replace(/\s+/g, " ").trim();
            var isFull = fullUrl.indexOf("tap-full") !== -1 || /^full$/i.test(cleanText);
            var epName = cleanText
                ? (isFull || /^tập\s/i.test(cleanText) ? cleanText : ("Tập " + cleanText))
                : (isFull ? "Full" : ("Tập " + (idx + 1)));
            var epSlug = isFull ? "tap-full" : ("tap-" + (idx + 1));
            return {
                name: epName,
                slug: epSlug,
                id: fullUrl + "?server=1",
                ids: [
                    { name: "Server 1", url: fullUrl + "?server=1" },
                    { name: "Server 2", url: fullUrl + "?server=2" },
                    { name: "Server 3", url: fullUrl + "?server=3" },
                    { name: "Server 4", url: fullUrl + "?server=4" }
                ]
            };
        }

        function _bapCollectGroup(selector, groupTitle) {
            var list = [];
            var seen = {};
            $doc.find(selector).each(function() {
                var cls = String(this.attr("class") || "");
                if (cls.indexOf("episode-button-locked") !== -1 || cls.indexOf("fd-poster") !== -1 || cls.indexOf("fd-btn") !== -1) return;
                var href = String(this.attr("href") || "").trim();
                if (!href || href === "#" || href.indexOf("javascript:") === 0) return;
                var fullUrl = href.indexOf("http") === 0 ? href : (BASELINK + (href.indexOf("/") === 0 ? "" : "/") + href);
                if (seen[fullUrl]) return;
                seen[fullUrl] = true;
                list.push(_bapBuildEpItem(fullUrl, this.text(), list.length));
            });
            if (list.length > 0) {
                servers.push({ name: groupTitle, episodes: list });
            }
        }

        _bapCollectGroup("#vp-src-sub a.fd-ep", "Vietsub");
        _bapCollectGroup("#vp-src-dub a.fd-ep", "Lồng Tiếng / Thuyết Minh");
        if (servers.length === 0) {
            _bapCollectGroup("a.fd-ep", "Phim Lồng Tiếng");
        }

        if (servers.length === 0) {
            var typeVD = $doc.find('.page-tap li:first a').attr("href") || "";
            $doc.find(".page-tap li").each(function(index) {
                var href = this.find("a").attr("href") || "";
                if (!href) return;
                var label = this.find("a").text();
                if (typeVD.indexOf("-full") === -1 && label && !/^tập/i.test(label.trim())) {
                    label = "Tập " + label.trim();
                }
                episodes.push(_bapBuildEpItem(href, label, index));
            });
            if (episodes.length === 0) {
                var seenEp = {};
                $doc.find("a").each(function() {
                    var cls = String(this.attr("class") || "");
                    if (cls.indexOf("fd-poster") !== -1 || cls.indexOf("fd-btn") !== -1 || cls.indexOf("episode-button-locked") !== -1) return;
                    var href = this.attr("href") || "";
                    if (href.indexOf("/tap-") === -1) return;
                    var fullUrl = href.indexOf("http") === 0 ? href : (BASELINK + (href.indexOf("/") === 0 ? "" : "/") + href);
                    if (seenEp[fullUrl]) return;
                    seenEp[fullUrl] = true;
                    var nm = (this.text() || "").trim();
                    if (/^(FHD|HD|CAM|4K|SD)$/i.test(nm) && fullUrl.indexOf("tap-full") !== -1) nm = "Full";
                    episodes.push(_bapBuildEpItem(fullUrl, nm, episodes.length));
                });
            }
            servers.push({
                name: "Phim Lồng Tiếng",
                episodes: episodes
            });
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
        //console.log("Return Movie:\n" + $return)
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
{
  function parseDetailResponse(html, url) {
  console.log("parseDetailResponse dang xu ly: " + url);
  try {
    var sourceHTML = html;
    var $doc = _$(sourceHTML);
    var stream = "";
    var mimeType = "video/mp4";
    var isEmbed = true;

    // Helper: 1 tầng decrypt. html -> link kế tiếp (vpm/play2/m3u8) hoặc "".
    // KHÔNG tự fetch lồng (native resolveEmbedChain sẽ fetch từng tầng — nhanh, ổn định).
    function _oneStep(pageHtml) {
      var du = extractAndDecryptM3u8(pageHtml);
      if (!du || du.indexOf("http") !== 0) return "";
      // play2.php?hash=<b64 m3u8> -> lấy m3u8 ngay
      if (du.indexOf("hash=") > -1) {
        var h = getparam(du, "hash");
        var m3u = h ? BASE64.decode(h) : "";
        if (m3u && m3u.indexOf("http") === 0) return m3u;
      }
      return du;
    }

    // ── BƯỚC 1: trang tập (tapN) chứa 1 khối CryptoJS -> vpm.php ──
    var next = _oneStep(sourceHTML);

    if (next) {
      if (next.indexOf(".m3u8") > -1) {
        stream = next; isEmbed = false; mimeType = "application/x-mpegURL";
      } else {
        // Trang trung gian (vpm/play2) -> isEmbed=true, native sẽ fetch tiếp + gọi parseEmbedResponse.
        stream = next; isEmbed = true; mimeType = "";
      }
    }

    // ── Dự phòng: nếu trang tập có sẵn #vb_server_list (không có CryptoJS) ──
    if (!stream) {
      var serverMatch = url.match(/server=(\d+)/i);
      var server = serverMatch ? parseInt(serverMatch[1], 10) : 1;

      var links = [];
      $doc.find("#vb_server_list span").each(function() {
        var string = this.attr("onclick") || "";
        var match = string.match(/["'](https?:\/\/[^"']+)["']/i);
        if (match && match[1]) {
          links.push(match[1].replace(/&amp;/g, "&"));
        }
      });

      function processLink(linkUrl) {
        if (!linkUrl) return "";
        if (linkUrl.indexOf("player-cdn.com") !== -1) {
          var vMatch = linkUrl.match(/[?&]v=([^&]+)/i);
          if (vMatch && vMatch[1]) {
            return "https://sc.k-20.xyz/stream/series/clbpx:lo2b09rr074-2q1390mfi:" + vMatch[1] + ".json";
          }
        }
        return linkUrl;
      }

      function getPriorityLink(linkArray) {
        if (!linkArray || linkArray.length === 0) return "";
        var p1 = linkArray.find(function(l) { return l.indexOf("1phim23.com") !== -1 || l.indexOf("1phim25.com") !== -1; });
        var p2 = linkArray.find(function(l) { return l.indexOf("cdn.loadvid.com") !== -1; });
        var p3 = linkArray.find(function(l) { return l.indexOf("player-cdn.com") !== -1; });
        if (p1) return p1;
        if (p2) return p2;
        if (p3) return p3;
        return linkArray[0];
      }

      if (server === 1) {
        var primelink = $doc.find("#vb_server_list .activelive").attr("data-url");
        if (primelink) {
          stream = processLink(primelink.replace(/&amp;/g, "&"));
        } else {
          stream = processLink(getPriorityLink(links));
        }
      } else {
        var targetIndex = server - 1;
        if (links.length > targetIndex && links[targetIndex]) {
          
          if (links[targetIndex].indexOf("player-cdn.com") !== -1) {
          var vMatch = links[targetIndex].match(/[?&]v=([^&]+)/i);
          if (vMatch && vMatch[1]) {
              stream = "https://player.abyssplayer.com/" + vMatch[1];
              mimeType = "text/html";
              isEmbed = true;
            }
          } else {
            stream = processLink(links[targetIndex]);
          }
          
        } else {
          stream = processLink(getPriorityLink(links));
        }
      }
    }

    var hdrs = {
      "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
      "Referer": BASEURL + "/",
      "Origin": BASEURL
    };
    if (!stream) {
      stream = url;
      isEmbed = true;
      mimeType = "text/html";
      hdrs["Sniffer"] = "true";
    }

    console.log("parseDetailResponse fetch\n" + stream);

    var $return = JSON.stringify({
      url: stream,
      mimeType: mimeType,
      isEmbed: isEmbed,
      headers: hdrs
    });

    console.log("Return Parse:\n" + $return);
    return $return;

  } catch (e) {
    console.log("parseDetailResponse[err]:\n " + e);
    return JSON.stringify({ 
      url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
      mimeType: "video/mp4", 
      isEmbed: false, 
      headers: {}, 
      subtitles: [] 
    });
  }
}

function extractAndDecryptM3u8(htmlString) {
  try {
    if (!htmlString || typeof htmlString !== "string") return "";
    var regex = /CryptoJSAesDecrypt\s*\(\s*['"`]([^'"`]+)['"`]\s*,\s*[`'"]?\s*(\{[\s\S]*?"ciphertext"[\s\S]*?\})\s*[`'"]?\s*\)/i;
    var match = htmlString.match(regex);
    if (!match) return "";

    var passphrase = match[1];
    var encryptedJsonStr = match[2].replace(/\\"/g, '"').replace(/\\\\/g, '\\');
    return CryptoJSAesDecrypt(passphrase, encryptedJsonStr);
  } catch (e) {
    console.error("Lỗi extractAndDecryptM3u8:", e);
    return "";
  }
}
  
function parseEmbedResponse(html, url) {
  console.log("parseEmbedResponse [url]: " + url);
  try {
    var stream = "";
    var mimeType = "application/x-mpegURL";
    var referer = BASEURL;
    var isEmbed = false;

    // 1 tầng: html hiện tại -> link kế tiếp. play2.php?hash -> bóc m3u8 luôn.
    function _oneStep(pageHtml) {
      var du = extractAndDecryptM3u8(pageHtml);
      if (!du || du.indexOf("http") !== 0) return "";
      if (du.indexOf("hash=") > -1) {
        var h = getparam(du, "hash");
        var m3u = h ? BASE64.decode(h) : "";
        if (m3u && m3u.indexOf("http") === 0) return m3u;
      }
      return du;
    }

    // 0. url đã là m3u8 / play2 hash trực tiếp
    if (url.indexOf(".m3u8") > -1) { stream = url; isEmbed = false; }
    else if (url.indexOf("hash=") > -1) {
      var h0 = getparam(url, "hash");
      var m0 = h0 ? BASE64.decode(h0) : "";
      if (m0 && m0.indexOf("http") === 0) { stream = m0; isEmbed = false; }
    }

    // 1. Decrypt trang hiện tại 1 tầng
    if (!stream) {
      var next = _oneStep(html);
      if (next) {
        if (next.indexOf(".m3u8") > -1) { stream = next; isEmbed = false; }
        else { stream = next; isEmbed = true; }  // vpm/play2 trung gian -> native fetch tiếp
      }
    }

    // 2. cdn.loadvid.com (trang player)
    if (!stream && url.indexOf("cdn.loadvid.com") > -1) {
      stream = url; referer = "https://cdn.loadvid.com"; isEmbed = true;
    }
    // 3. k-20 (JSON stream)
    if (!stream && url.indexOf("k-20") > -1) {
      try {
        var $data = typeof html === "string" ? JSON.parse(html) : html;
        if ($data && $data.streams && $data.streams.length > 0) {
          stream = $data.streams[0].url; isEmbed = false; mimeType = "video/mp4";
        }
      } catch (e2) {}
    }

    // Không ra media -> giữ isEmbed=true (KHÔNG nạp HTML vào player).
    if (!stream) { stream = url; isEmbed = true; }
    if (!/\.(m3u8|mp4|mpd)([?#]|$)/i.test(stream)) { isEmbed = true; }
    if (!isEmbed && stream.indexOf("http") === 0) {
      var mOrigin = stream.match(/^(https?:\/\/[^\/]+)/i);
      if (mOrigin && mOrigin[1]) referer = mOrigin[1];
    }

    console.log("parseEmbedResponse fetch\n" + stream + " | isEmbed=" + isEmbed);

    var $return = JSON.stringify({
      url: stream,
      mimeType: isEmbed ? "" : mimeType,
      isEmbed: isEmbed,
      headers: {
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
        "Referer": referer + "/",
        "Origin": referer
      }
    });

    console.log("Return Embed:\n" + $return);
    return $return;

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
  function log(msg) {console.log(msg);}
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
