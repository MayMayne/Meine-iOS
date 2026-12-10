var BASEURL = "https://hdvnn.xyz";
var BASEAPI = "http://vkey.vn/novahd/api";
var BASELINK = BASEURL;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "hdvnn",
      "name": "HDVNN [MOVIE]",
      "version": "3.1.0",
      "author": "Alokillgtv",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/hdvnn.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "MOVIE",
      "subtitleCat": false,
      popup_html: popup_html,
      "playerType": "auto"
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
          {"slug": "/loc-phim/W1tdLFtdLFsxXSxbXV0=","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/loc-phim/W1tdLFtdLFsyXSxbXV0=","title": "Phim Bộ","type": "Horizontal"},
          {"slug": "/the-loai/phim-chieu-rap.html","title": "Phim Chiếu Rạp","type": "Horizontal"},
          {"slug": "/phim-moi-cap-nhap.html","title": "Phim Mới Cập Nhật","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
  function getLISTmenu() {
    try{
      return `[{"link":"/phim-moi-cap-nhap.html","name":"Phim Mới"},{"link":"/the-loai/phim-han-quoc.html","name":"Phim Hàn Quốc"},{"link":"/the-loai/phim-trung-quoc.html","name":"Phim Trung Quốc"},{"link":"/the-loai/phim-chau-a.html","name":"Phim Châu Á"},{"link":"/the-loai/phim-au-my.html","name":"Phim Âu-Mỹ"},{"link":"/the-loai/hh-trung-quoc.html","name":"HH Trung Quốc"},{"link":"/the-loai/anime-nhat-ban.html","name":"Anime Nhật Bản"},{"link":"/the-loai/phim-chieu-rap.html","name":"Phim Chiếu Rạp"},{"link":"/loc-phim/W1tdLFtdLFsxXSxbXV0=","name":"Phim Lẻ"},{"link":"/loc-phim/W1tdLFtdLFsyXSxbXV0=","name":"Phim Bộ"}]`;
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
      var paramPage = "?p=";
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
          if (page > 0 && resultUrl.indexOf("page=") === -1) {
              resultUrl += paramPage + page;
          }
          var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");
          return finalUrl;
      } catch (e) {
          log("getUrlList[err]:\n " + e);
          return BASEURL;
      }
  }
  
  function getUrlSearch(keyword, filtersJson) {
      var paramSearch = "/tim-kiem/";
      var paramPage = "?p=";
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
          
          var resultUrl = BASELINK + paramSearch + encodedKeyword + ".html";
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
} // getUrlList, getUrlSearch
// http://vkey.vn/animevv
// /quoc-gia/M%E1%BB%B9
// /top
//filtersJson = "{page:5}"
//getUrlList("/top", filtersJson)
//getUrlSearch("girl", filtersJson)
// ===== HÀM TẠO URL END ======

// ===== HÀM TẠO KHỐI LIST PHIM BEGIN ======
function parseListResponse(html, $url) {
    try {
      var $doc = _$(html);
      var items = [];
      $doc.find(".movie-item").each(function() {
          var id = this.find("a").attr("href");
          var title = this.find("a").attr("title");;
          var poster = this.find("img").attr("src");
          var background = poster;
          var quality = this.find(".score").text();
          var episode_current = this.find(".episode-latest").text();
          var year = "";
          var lang = "";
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
              "totalPages": 9999
          }
      });
      console.log("Return List:\n" + $return)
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
function parseMovieDetail(html, url) {
    log("parseMovieDetail[url]: \n" + url);
    try {
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
        var $doc = _$(html);
        var id = url;
        var posterUrl = $doc.find(".head img").attr("src");
        var backdropUrl = posterUrl;
        var title = $doc.find(".name_other div:last").text();
        var originName = $doc.find("h1").text();
        var description = $doc.find("h2:content('Nội|dung')").closest(".desc").find("p:last").text();
        var director = "";
        var casts = "";
        var merge = [];
        $doc.find(".list_cate:content('Thể|loại:')").find("a").each(function() {
            merge.push("[" + this.text() + "](" + this.attr("href") + ")");
        })
        var category = merge.join(", ");
        // menu category
        var duration = "";
        var status = $doc.find(".status div:last").text();
        var episode_current = "Tập " + $doc.find(".duration:content('Thới|lượng') div:last").text();
        var year = $doc.find(".update_time div:last").text();;
        var quality = "";
        var lang = $doc.find(".duration:content('Ngôn|ngữ') div:last").text();
        var rating = "";
        var country = "";
        var extra = ""; //BASEAPI + "/sources?type="+tags+"&tmdbId=" + 
        var servers = [];
        var episodes = [];
        if($doc.find(".list-item-episode a").length == 1){
          var link = $doc.find(".list-item-episode a").attr("href");
          episodes.push({
                id: link + "?server=1",
                name: "Xem ngay",
                slug: "full",
                ids: [{
                      name: "Google",
                      url: link + "?server=1"
                },{
                      name: "Dự Phòng",
                      url: link + "?server=2"
                },{
                      name: "Embed",
                      url: link + "?server=3"
                }]
          });
          servers.push({
                name: "Server",
                episodes: episodes
          })  
        }
        else{
          $doc.find(".list-item-episode a").each(function() {
            episodes.push({
                id: this.attr("href") + "?server=1",
                name: "Tập " + this.attr("title"),
                slug: "tap-" + this.attr("title")
            })
          })
          var episodes2 = episodes.map(item => {
            return {
                ...item, // Giữ nguyên name và slug
                id: item.id.replace("server=1", "server=2") // Cập nhật id
            };
            });
            var episodes3 = episodes.map(item => {
                return {
                    ...item, // Giữ nguyên name và slug
                     id: item.id.replace("server=1", "server=3") // Cập nhật id
                };
            });
            servers.push({
                name: "Google",
                episodes: episodes
            }, {
                name: "Dự Phòng",
                episodes: episodes2
            }, {
                name: "Embed",
                episodes: episodes3
            });
            servers = sortEpisodesByName(servers);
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


// =========================================================
// TẦNG 1: BÓC DỮ LIỆU HTML -> BẢO APP POST LÊN /server/ajax/player
// ---------------------------------------------------------
// LƯU Ý: hdvnn CHẶN 401 "Truy cập trái phép" nếu chưa ĐĂNG NHẬP.
// Source gốc (CloudStream HDVNN.cs3) dùng TÀI KHOẢN NHÚNG để login
// (GET /login lấy csrf -> POST action_login) rồi mới gọi ajax/player.
// httpRequest của engine + native POST dùng CHUNG cookie jar nên chỉ
// cần login 1 lần ở đây là các request sau tự có PHPSESSID/_accesstoken.
// =========================================================
var HDVNN_ACC_EMAIL = "il01j3bwlj@ooynib.com";
var HDVNN_ACC_PASS = "il01j3bwlj@ooynib.com";
var HDVNN_UA_MOBILE = "Mozilla/5.0 (Linux; Android 12; Pixel 6) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";

// URL hợp lệ = có scheme + host có dấu chấm + TLD (chặn URL cắt cụt như "https://video-downloads.").
function hdvnnValidUrl(u) {
  if (!u || typeof u !== "string") return false;
  return /^https?:\/\/[^\/\s]+\.[a-z]{2,}/i.test(u.trim());
}
// JSON player có ít nhất 1 link src_* hợp lệ? (hdvnn dùng nhiều họ: src_vnn_*, src_lt_*...).
function hdvnnHasSrc(d) {
  if (!d || typeof d !== "object") return false;
  for (var k in d) {
    if (Object.prototype.hasOwnProperty.call(d, k) && k.indexOf("src_") === 0 && hdvnnValidUrl(d[k])) return true;
  }
  return false;
}

// Lấy csrf-token từ HTML (meta hoặc input ẩn).
function hdvnnFindCsrf(html) {
  if (!html) return "";
  var m = String(html).match(/name=["']csrf-token["']\s+content=["']([^"']+)["']/i)
       || String(html).match(/content=["']([^"']+)["']\s+name=["']csrf-token["']/i);
  return m ? m[1] : "";
}

function hdvnnHttp(url, opts) {
  if (typeof httpRequest !== "function") return null;
  try {
    var r = httpRequest(url, opts || { method: "GET" });
    return r || null;
  } catch (e) {
    console.log("[hdvnn http] " + url + " -> " + e);
    return null;
  }
}

// Gọi qua PROXY WORKER (Cloudflare IP) — ĐÂY là cách webview/native gốc chạy được:
// hdvnn chặn IP lạ, nhưng IP Cloudflare của worker thì qua. Proxy trả {success,status,data}.
var HDVNN_PROXY = "https://tester.alokillgtv04.workers.dev/api/proxy";
var HDVNN_PROXY_TOKEN = "vax_yb_token_2030_1990";
function hdvnnProxyPost(targetUrl, bodyStr, headers) {
  if (typeof httpRequest !== "function") return null;
  try {
    var payload = JSON.stringify({
      targetUrl: targetUrl,
      method: "POST",
      customHeaders: headers || {},
      requestBody: bodyStr || "",
      fallbackOnError: true
    });
    var r = httpRequest(HDVNN_PROXY, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
        "X-VAX-YB": HDVNN_PROXY_TOKEN
      },
      body: payload,
      timeout: 25000
    });
    var raw = (r && r.body) || "";
    console.log("[hdvnn proxy] status=" + (r ? r.status : "null") + " len=" + raw.length);
    if (!raw) return null;
    // Bóc wrapper {success, status, data}
    var w = null;
    try { w = JSON.parse(raw); } catch (e) {}
    if (w && typeof w === "object" && Object.prototype.hasOwnProperty.call(w, "data")) {
      return typeof w.data === "string" ? w.data : JSON.stringify(w.data);
    }
    return raw;
  } catch (e) {
    console.log("[hdvnn proxy] loi: " + e);
    return null;
  }
}

// Đăng nhập bằng tài khoản nhúng. Trả true nếu đã có cookie phiên.
var HDVNN_LOGGED_IN = false;
function hdvnnEnsureLogin() {
  var base = "https://hdvnn.xyz";
  // Đã login thành công trong phiên engine này -> bỏ qua (cookie jar giữ phiên).
  if (HDVNN_LOGGED_IN) return true;
  // Nếu đã có cookie _accesstoken từ lần trước -> coi như đã login.
  try {
    var ck = (typeof getCookie === "function") ? String(getCookie(base + "/") || "") : "";
    if (/accesstoken/i.test(ck)) { HDVNN_LOGGED_IN = true; return true; }
  } catch (e) {}
  // 1) GET /login (vừa lấy csrf vừa nhận PHPSESSID ban đầu)
  var page = hdvnnHttp(base + "/login", {
    method: "GET",
    headers: { "User-Agent": HDVNN_UA_MOBILE, "Referer": base + "/", "Accept": "text/html,*/*" }
  });
  var csrf = hdvnnFindCsrf(page && page.body);
  if (!csrf) { console.log("[hdvnn login] không lấy được csrf trang /login"); return false; }
  // 2) POST action_login
  var body = "email=" + encodeURIComponent(HDVNN_ACC_EMAIL) +
             "&password=" + encodeURIComponent(HDVNN_ACC_PASS) +
             "&action_login=submit";
  var res = hdvnnHttp(base + "/login", {
    method: "POST",
    headers: {
      "User-Agent": HDVNN_UA_MOBILE,
      "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
      "X-CSRF-TOKEN": csrf,
      "X-Requested-With": "XMLHttpRequest",
      "Referer": base + "/login",
      "Origin": base
    },
    body: body
  });
  var ok = !!(res && (res.status === 200 || res.status === 302 || (res.headers && res.headers.location)));
  console.log("[hdvnn login] status=" + (res ? res.status : "null") + " ok=" + ok);
  if (ok) HDVNN_LOGGED_IN = true;
  return ok;
}

function parseDetailResponse(html, url) {
  console.log("parseDetailResponse [Tầng 1]: " + url);
  try {
    var base = "https://hdvnn.xyz";
    var $doc = _$(html);
    var movieID = $doc.find('input[name="movie_id"]').attr("value");
    var epID = $doc.find('input[name="Episode_id"]').attr("value");
    var referer = url.replace(/([\s\S]*)\?server=\d/i, "$1");
    var server = url.replace(/[\s\S]*\?server=(\d)/i, "$1");

    // Ưu tiên epID từ URL "episode-id-<số>.html" (chuẩn hơn input, phòng input thiếu).
    var mEp = referer.match(/episode-id-(\d+)/i);
    if (mEp) epID = mEp[1];

    var headers = {
      "User-Agent": HDVNN_UA_MOBILE,
      "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
      "Referer": referer,
      "Origin": base,
      "X-Requested-With": "XMLHttpRequest"
    };
    var postBody = "MovieID=" + movieID + "&EpisodeID=" + epID;

    // CÁCH CHẠY ĐƯỢC (như webview/native gốc): POST QUA PROXY WORKER (Cloudflare IP).
    // Không cần login/csrf — proxy dùng IP Cloudflare nên hdvnn không chặn.
    try {
      var proxyBody = hdvnnProxyPost(base + "/server/ajax/player", postBody, headers);
      console.log("[hdvnn] movie=" + movieID + " ep=" + epID + " proxyBody=" + String(proxyBody || "NULL").substring(0, 240));
      if (proxyBody) {
        var pj = null;
        try { pj = JSON.parse(proxyBody); } catch (eParse) {}
        if (pj && hdvnnHasSrc(pj)) {
          var parsed = parseEmbedResponse(proxyBody, base + "/server/ajax/player",
                          JSON.stringify({ run: 1, server: String(server) }));
          console.log("[hdvnn] proxy parsed=" + parsed.substring(0, 200));
          return parsed;
        }
        if (pj && pj.code && String(pj.code) !== "200") {
          console.log("[hdvnn] proxy code=" + pj.code + " msg=" + (pj.message || ""));
        }
      }
    } catch (eProxy) {
      console.log("[hdvnn] proxy loi: " + eProxy);
    }

    // Fallback (nếu proxy fail): đăng nhập tài khoản nhúng rồi tự POST trực tiếp.
    try {
      var csrf = "";
      if (hdvnnEnsureLogin()) {
        var epPage = hdvnnHttp(referer, {
          method: "GET",
          headers: { "User-Agent": HDVNN_UA_MOBILE, "Referer": base + "/" }
        });
        var epHtml = epPage && epPage.body;
        if (epHtml) {
          csrf = hdvnnFindCsrf(epHtml);
          var mOther = String(epHtml).match(/movie_id[:=]?\s*"?(\d+)/i);
          if (mOther) movieID = mOther[1];
        }
      }
      if (csrf) headers["X-CSRF-TOKEN"] = csrf;
      var playerResp = hdvnnHttp(base + "/server/ajax/player", {
        method: "POST", headers: headers,
        body: "MovieID=" + movieID + "&EpisodeID=" + epID
      });
      var pbody = (playerResp && playerResp.body) || "";
      var pj2 = null;
      try { pj2 = JSON.parse(pbody); } catch (eP2) {}
      if (pj2 && hdvnnHasSrc(pj2)) {
        return parseEmbedResponse(pbody, base + "/server/ajax/player",
                 JSON.stringify({ run: 1, server: String(server) }));
      }
    } catch (ePost) {
      console.log("[hdvnn] direct POST loi: " + ePost);
    }

    // Fallback: mở trực tiếp trang xem phim qua WebView Sniffer (có cookie/session trình duyệt)
    // thay vì gửi POST /server/ajax/player thiếu session dẫn tới lỗi 401 / blankvd.mp4.
    var watchUrl = (url && String(url).indexOf("http") === 0) ? String(url).split("|")[0] : (base + "/");
    var $return = JSON.stringify({
      url: watchUrl,
      mimeType: "text/html",
      isEmbed: true,
      headers: {
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1",
        "Referer": base + "/",
        "Origin": base,
        "Sniffer": "true"
      }
    });
    console.log("Return parse\n" + $return);
    return $return;
  } catch (e) {
    console.log("[Lỗi parseDetailResponse]", e);
    var fallbackWatch = (url && String(url).indexOf("http") === 0) ? String(url).split("|")[0] : (BASEURL + "/");
    return JSON.stringify({
      url: fallbackWatch,
      mimeType: "text/html",
      isEmbed: true,
      headers: { "Referer": BASEURL + "/", "Sniffer": "true" },
      subtitles: []
    });
  }
}

function parseEmbedResponse(html, url, datare) {
  console.log("datasend:" + datare);
  console.log("embed raw:" + (typeof html === "string" ? html.substring(0, 100) + "..." : html));
  
  try {    
    // 1. Ép kiểu & làm sạch datare an toàn
    var datasend = {};
    if (typeof datare === "string" && datare.trim().length > 0) {
      try {
        var cleanDatare = datare
          .replace(/'/g, '"')
          .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":');
        datasend = JSON.parse(cleanDatare);
      } catch (eDs) { datasend = {}; }
    } else if (typeof datare === "object" && datare !== null) {
      datasend = datare;
    }

    // Nếu native gọi parseEmbedResponse cho trang HTML tầng 2 mà không chuyển tiếp datasend:
    var rawStr = String(html || "").trim();
    if (!datasend.run) {
      datasend.run = (rawStr.indexOf("{") === 0 && rawStr.indexOf('"src_') >= 0) ? 1 : 2;
      if (!datasend.server) datasend.server = "1";
    }

    // ==================== TẦNG 1 (RUN == 1): NHẬN JSON API ====================
    if (datasend.run == 1 || datasend.run == "1") {
      // Chỉ JSON.parse(html) khi ở Tầng 1!
      var $data = typeof html === "string" ? JSON.parse(html) : (html || {});

      // URL "hợp lệ" = có scheme + host có dấu chấm + TLD (chặn URL cắt cụt như
      // "https://video-downloads." mà server trả cho vài tập cũ).
      var hdvnnValidUrl = function(u) {
        if (!u || typeof u !== "string") return false;
        u = u.trim();
        if (!/^https?:\/\/[^\/\s]+\.[a-z]{2,}/i.test(u)) return false;
        return true;
      };
      // Chọn link TỐT NHẤT từ JSON: quét MỌI field src_* (hdvnn dùng nhiều họ tên:
      // src_vnn_*, src_lt_*, src_go, src_pt, src_ok, src_vk, src_hy... — KHÔNG hardcode).
      // QUAN TRỌNG: link Google Photos (video4k/lh3) hay bị Google chặn 400 theo IP/expire
      // → KHÔNG bền. Hydrax/abyss (player.abyssplayer.com) được app xử lý native, ỔN ĐỊNH
      // nhất → xếp HẠNG CAO NHẤT. vk/ok là nhúng (webview) → hạng thấp.
      var hdvnnRank = function(k, v) {
        var u = String(v);
        if (/abyss|hydrax|abyssplayer/i.test(u)) return 100; // hydrax/abyss → AbyssPlayer (ổn định)
        if (/video4k\.lol|\/v\//i.test(u)) return 70;        // video4k → Google (hay bị 400)
        if (/aHR0cHM6Ly9saDMuZ29vZ2xl/i.test(u)) return 65;  // đã là base64 Google
        if (/vk\.com|ok\.ru/i.test(u)) return 30;             // nhúng vk/ok
        return 10;
      };
      var pickSrc = function(d) {
        var best = "", bestRank = -1;
        for (var k in d) {
          if (!Object.prototype.hasOwnProperty.call(d, k)) continue;
          if (k.indexOf("src_") !== 0) continue;
          var v = d[k];
          if (!hdvnnValidUrl(v)) continue;
          var r = hdvnnRank(k, v);
          if (r > bestRank) { bestRank = r; best = v; }
        }
        return best;
      };
      // Danh sách mọi src hợp lệ (đã xếp hạng) — dùng khi cần thử lần lượt.
      var allSrc = function(d) {
        var arr = [];
        for (var k in d) {
          if (!Object.prototype.hasOwnProperty.call(d, k)) continue;
          if (k.indexOf("src_") !== 0) continue;
          if (!hdvnnValidUrl(d[k])) continue;
          arr.push({ key: k, url: d[k], rank: hdvnnRank(k, d[k]) });
        }
        arr.sort(function(a, b) { return b.rank - a.rank; });
        return arr;
      };

      // SERVER 1/2: chọn link TỐT NHẤT theo hạng (video4k > google > vk/ok > abyss).
      // TRƯỚC ĐÂY ưu tiên src_hy (abyss) → abyss hay timeout 30s làm "lấy link vô cùng lâu".
      // Giờ luôn đi video4k trước (decode Google nhanh, bền).
      if (datasend.server == "1" || datasend.server == "2") {
        var embedUrl = pickSrc($data);
        if (embedUrl) {
          var needHtml = /video4k\.lol|\/v\/|abyss|hydrax|abyssplayer/i.test(embedUrl);
          return JSON.stringify({
            url: embedUrl,
            mimeType: needHtml ? "text/html" : "video/mp4",
            isEmbed: needHtml,
            headers: {
              "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
              "Referer": "https://hdvnn.xyz/",
              "Origin": "https://hdvnn.xyz"
            },
            datasend: JSON.stringify({ run: 2 })
          });
        }
      }


      // SERVER 3 (IFRAME DỰ PHÒNG)
      if (datasend.server == "3") {
        // Chọn link tốt nhất từ mọi src_* (hydrax/abyss > video4k > vk/ok).
        var embedUrl = pickSrc($data);
        if (embedUrl) {
          // GIỮ NGUYÊN hydrax gốc (player.abyssplayer.com) — KHÔNG đổi sang abysscdn
          // (abysscdn bị Cloudflare 403). AbyssPlayer native đọc player.abyssplayer.com.
          // Nếu là trang player (abyss/hydrax hoặc video4k) → isEmbed để app bóc tiếp.
          var needHtml3 = /video4k\.lol|\/v\/|abyss|hydrax|abyssplayer/i.test(embedUrl);
          console.log("server3:\n" + embedUrl)
          return JSON.stringify({
            url: embedUrl, 
            mimeType: needHtml3 ? "text/html" : "video/mp4",
            isEmbed: needHtml3, 
            headers: {
              "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
              "Origin": "https://hdvnn.xyz",
              "Referer": "https://hdvnn.xyz/"
            },
            datasend: JSON.stringify({ run: 2 })
          });
        }
      }
    }

    // ==================== TẦNG 2 (RUN == 2): NHẬN TRANG HTML PLAYER ====================
    if (datasend.run == 2 || datasend.run == "2") {
      console.log("Xử lý HTML Tầng 2...");
      var streamUrl = getLinkHTML(html);

      // Trả trực tiếp link stream (App GoogleVideoInterceptor tự xử lý)
      if (streamUrl) {
        console.log("Stream Tầng 2 thành công:\n" + streamUrl);
        return JSON.stringify({
          url: streamUrl, 
          mimeType: "video/mp4",
          isEmbed: false, 
          headers: {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
            "Origin": "https://hdvnn.xyz"
          },
          datasend: JSON.stringify({ run: 3 })
        });
      }
    }

    if (url && String(url).indexOf("http") === 0) {
      return JSON.stringify({
        url: String(url).split("|")[0],
        mimeType: "text/html",
        isEmbed: true,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": "https://hdvnn.xyz/",
          "Origin": "https://hdvnn.xyz",
          "Sniffer": "true"
        }
      });
    }

    return JSON.stringify({ url: "", isEmbed: false, headers: {} });

  } catch (e) {
    console.log("[Lỗi parseEmbedResponse]", e);
    if (url && String(url).indexOf("http") === 0) {
      return JSON.stringify({
        url: String(url).split("|")[0],
        mimeType: "text/html",
        isEmbed: true,
        headers: { "Referer": "https://hdvnn.xyz/", "Sniffer": "true" },
        subtitles: []
      });
    }
    return JSON.stringify({ url: "", mimeType: "", isEmbed: false, headers: {}, subtitles: [] });
  }
}





function getLinkHTML(inputContent, domain = 'https://cdn.hdvideo.homes') {
    let code = inputContent;

    // 0. CÁCH BỀN NHẤT (theo source gốc HDVNN): video4k nhúng link Google Photos
    //    dạng base64 "aHR0cHM6Ly9saDMuZ29vZ2xldXNlcmNvbnRlbnQuY29t..." (=https://lh3.googleusercontent.com...).
    //    Decode ra link thật (m18=360p / m37=720p / m22=1080p). CDN cdn.hdvideo.homes
    //    của plugin cũ đã chết (NXDOMAIN) nên ưu tiên Google Photos.
    const b64p = /aHR0cHM6Ly9saDMuZ29vZ2xldXNlcmNvbnRlbnQuY29t[A-Za-z0-9+/=_\-]*/g;
    let gm, bestGoogle = "", bestGoogleQ = -1;
    const gseen = {};
    while ((gm = b64p.exec(inputContent)) !== null) {
        let b = gm[0];
        try {
            let decoded = (typeof BASE64 !== "undefined" && BASE64.decode) ? BASE64.decode(b) : "";
            decoded = String(decoded || "");
            if (decoded.indexOf("http") === 0 && !gseen[decoded]) {
                gseen[decoded] = 1;
                // Chất lượng đọc từ ĐUÔI URL đã giải mã: =m22 (1080p) > =m37 (720p) > =m18 (360p)
                let qScore = 0;
                if (/=m22$/.test(decoded)) qScore = 1080;
                else if (/=m37$/.test(decoded)) qScore = 720;
                else if (/=m18$/.test(decoded)) qScore = 360;
                if (qScore > bestGoogleQ) { bestGoogleQ = qScore; bestGoogle = decoded; }
            }
        } catch (e) {}
    }
    if (bestGoogle) {
        console.log("[getLinkHTML] Google Photos " + bestGoogleQ + "p -> " + bestGoogle);
        return bestGoogle;
    }

    // 1. Tự động Unpack nếu input là HTML chứa eval packer
    const unpackRegex = /eval\s*\(\s*function\s*\([^\)]*\)\s*\{[\s\S]*?\}\s*\(\s*'((?:\\.|[^'])*)'\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*'((?:\\.|[^'])*)'\.split\('\|'\)/;
    const match = inputContent.match(unpackRegex);
    if (match) {
        let [, rawP, rawA, rawC, rawK] = match;
        let p = rawP.replace(/\\'/g, "'").replace(/\\\\/g, "\\");
        let a = parseInt(rawA, 10), c = parseInt(rawC, 10), k = rawK.split('|');
        function e(c) { return (c < a ? '' : e(Math.floor(c / a))) + ((c = c % a) > 35 ? String.fromCharCode(c + 29) : c.toString(36)); }
        let dict = {};
        while (c--) { let key = e(c); dict[key] = k[c] !== '' ? k[c] : key; }
        code = p.replace(/\b\w+\b/g, (token) => dict[token] !== undefined ? dict[token] : token);
    }

    // 2. Tìm label cao nhất (1080p) và lấy file path
    const sourceRegex = /['"]?label['"]?\s*:\s*['"](\d+)p['"][\s\S]*?['"]?file['"]?\s*:\s*['"]([^'"]+)['"]/g;
    let sourceMatch;
    let maxRes = -1;
    let bestPath = "";

    while ((sourceMatch = sourceRegex.exec(code)) !== null) {
        const res = parseInt(sourceMatch[1], 10);
        if (res > maxRes) {
            maxRes = res;
            bestPath = sourceMatch[2];
        }
    }

    if (!bestPath) return "";

    // 3. Đổi /stream/360/ thành /stream/1080/ đúng với độ phân giải cao nhất
    bestPath = bestPath.replace(/\/stream\/\d+\//, `/stream/${maxRes}/`);

    // Trả về duy nhất 1 chuỗi String
    return domain + bestPath;
}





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
  
  function sortEpisodesByName(data) {
      try {
          data.forEach(server => {
              if (server.episodes && Array.isArray(server.episodes)) {
                  server.episodes.sort((a, b) => {
                      const matchA = a.name.match(/Tập\s*(\d+)/i);
                      const matchB = b.name.match(/Tập\s*(\d+)/i);
  
                      const numA = matchA ? parseInt(matchA[1], 10) : 0;
                      const numB = matchB ? parseInt(matchB[1], 10) : 0;
  
                      return numA - numB;
                  });
              }
          });
          return data;
      } catch (e) {
          log("sortEpisodesByName[err]:\n " + e);
          return data;
      }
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
