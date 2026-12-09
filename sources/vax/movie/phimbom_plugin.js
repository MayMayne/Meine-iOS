var iddomain = "phimbom"
BASEURL = "https://phimbom.us";
NEWDOMAIN = true;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "phimbom",
      "name": "Phim Bom [MOVIE]",
      "version": "2.5",
      "author": "Alokillgtv",
      "info": "",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/phimbom.png",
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

if (NEWDOMAIN) {
    if (typeof httpRequest === "function") {
        var res = httpRequest("https://vaxplugin.alokillgtv.workers.dev/jsonStore/domain.json?debug=9780752&time=2323", {
            method: "POST"
        });
        if (res && res.isSuccessful) {
            var resobj = JSON.parse(res.body);
            if (resobj[iddomain]) {
                BASEURL = resobj[iddomain].new;
            }
        } 
    } 
} 
BASELINK = BASEURL;
console.log("BASEURL " + BASEURL);


// ===== HÀM MENU LIST BEGIN ======
{
function getparam(url, param) {
  var escapedparam = param.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  var regex = new RegExp('[?&]' + escapedparam + '=([^&#]*)');
  var match = url.match(regex);
  
  if (match) {
    return decodeURIComponent(match[1]);
  }
  
  return null;
}
// Tạo List phim ở menu Home
  function getHomeSections() {

      return JSON.stringify([
          {"slug": "/danh-sach/phim-chieu-rap.html","title": "Phim Chiếu Rạp","type": "Horizontal"},
          {"slug": "/danh-sach/phim-de-cu.html","title": "Phim Đề Cử","type": "Horizontal"},
          {"slug": "/danh-sach/phim-le.html","title": "Phim Lẻ","type": "Horizontal"},
          {"slug": "/danh-sach/phim-bo.html","title": "Phim Bộ","type": "Horizontal"},
          {"slug": "/danh-sach/phim-moi.html","title": "Phim Mới","type": "Grid"},
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
  function getLISTmenu() {
    try{
      return `[{
    "link": "/the-loai/phim-hanh-dong.html",
    "name": "Phim Hành Động"
}, {
    "link": "/the-loai/phim-vo-thuat.html",
    "name": "Phim Võ Thuật"
}, {
    "link": "/the-loai/phim-tinh-cam.html",
    "name": "Phim Tình Cảm"
}, {
    "link": "/the-loai/phim-hoat-hinh.html",
    "name": "Phim Hoạt Hình"
}, {
    "link": "/the-loai/phim-ma-kinh-di.html",
    "name": "Phim Ma Kinh Dị"
}, {
    "link": "/the-loai/phim-hai-huoc.html",
    "name": "Phim Hài Hước"
}, {
    "link": "/the-loai/phim-vien-tuong.html",
    "name": "Phim Viễn Tưởng"
}, {
    "link": "/the-loai/phim-than-thoai.html",
    "name": "Phim Thần Thoại"
}, {
    "link": "/the-loai/phim-co-trang.html",
    "name": "Phim Cổ Trang"
}, {
    "link": "/the-loai/phim-phieu-luu.html",
    "name": "Phim Phiêu Lưu"
}, {
    "link": "/the-loai/phim-chien-tranh.html",
    "name": "Phim Chiến Tranh"
}, {
    "link": "/the-loai/phim-chinh-kich.html",
    "name": "Phim Chính Kịch"
}, {
    "link": "/the-loai/phim-hinh-su.html",
    "name": "Phim Hình Sự"
}, {
    "link": "/the-loai/phim-truyen-hinh.html",
    "name": "Phim Truyền Hình"
}, {
    "link": "/the-loai/phim-trinh-tham.html",
    "name": "Phim Trinh Thám"
}, {
    "link": "/the-loai/phim-tam-ly.html",
    "name": "Phim Tâm Lý"
}, {
    "link": "/the-loai/phim-hoc-duong.html",
    "name": "Phim Học Đường"
}, {
    "link": "/the-loai/phim-xuyen-khong.html",
    "name": "Phim Xuyên Không"
}, {
    "link": "/the-loai/phim-lang-man.html",
    "name": "Phim Lãng Mạn"
}, {
    "link": "/the-loai/phim-kich-tinh.html",
    "name": "Phim Kịch Tính"
}, {
    "link": "/the-loai/phim-gia-dinh.html",
    "name": "Phim Gia Đình"
}, {
    "link": "/the-loai/phim-bi-an.html",
    "name": "Phim Bí Ẩn"
}, {
    "link": "/the-loai/phim-giat-gan.html",
    "name": "Phim Giật Gân"
}, {
    "link": "/the-loai/phim-tien-hiep.html",
    "name": "Phim Tiên Hiệp"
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
    var paramPage = "?page=";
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
 
function removeVietnameseTones(str) {
    if (!str) return "";
    str = str.replace(/à|á|ạ|ả|ã|â|ầ|ấ|ậ|ẩ|ẫ|ă|ằ|ắ|ặ|ẳ|ẵ/g, "a");
    str = str.replace(/è|é|ẹ|ẻ|ẽ|ê|ề|ế|ệ|ể|ễ/g, "e");
    str = str.replace(/ì|í|ị|ỉ|ĩ/g, "i");
    str = str.replace(/ò|ó|ọ|ỏ|õ|ô|ồ|ố|ộ|ổ|ỗ|ơ|ờ|ớ|ợ|ở|ỡ/g, "o");
    str = str.replace(/ù|ú|ụ|ủ|ũ|ư|ừ|ứ|ự|ử|ữ/g, "u");
    str = str.replace(/ỳ|ý|ỵ|ỷ|ỹ/g, "y");
    str = str.replace(/đ/g, "d");
    str = str.replace(/À|Á|Ạ|Ả|Ã|Â|Ầ|Ấ|Ậ|Ẩ|Ẫ|Ă|Ằ|Ắ|Ặ|Ẳ|Ẵ/g, "A");
    str = str.replace(/È|É|Ẹ|Ẻ|Ẽ|Ê|Ề|Ế|Ệ|Ể|Ễ/g, "E");
    str = str.replace(/Ì|Í|Ị|Ỉ|Ĩ/g, "I");
    str = str.replace(/Ò|Ó|Ọ|Ỏ|Õ|Ô|Ồ|Ố|Ộ|Ổ|Ỗ|Ơ|Ờ|Ớ|Ợ|Ở|Ỡ/g, "O");
    str = str.replace(/Ù|Ú|Ụ|Ủ|Ũ|Ư|Ừ|Ứ|Ự|Ử|Ữ/g, "U");
    str = str.replace(/Ỳ|Ý|Ỵ|Ỷ|Ỹ/g, "Y");
    str = str.replace(/Đ/g, "D");
    // Xóa các ký tự kết hợp dấu trong chuẩn Unicode tổ hợp
    str = str.replace(/\u0300|\u0301|\u0303|\u0309|\u0323/g, "");
    str = str.replace(/\u02C6|\u0306|\u031B/g, "");
    str = str.replace(/\s+/g, " ");
    str = str.replace(/\s/g, "-");
    return str;
}

function getUrlSearch(keyword, filtersJson) {
    var paramSearch = "/tim-kiem/";
    var charsearch = ".html";
    var paramPage = "?page=";
    try {
        var page = 1;
        if (filtersJson) {
            var fixedJson = filtersJson
                .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
            try {
                var filters = JSON.parse(fixedJson);
                page = parseInt(filters.page) || 1;
            } catch (e) { log("getUrlList():\n" + e) }
        }
        
        var cleanKeyword = removeVietnameseTones(keyword || "");
        var encodedKeyword = encodeURIComponent(cleanKeyword);
        
        var resultUrl = BASELINK + paramSearch  + encodedKeyword + charsearch + paramPage + page;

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
        var $doc = _$(html);
        var items = [];
        $doc.find(".list-item").each(function() {
            var id = this.find("a").attr("href");
            var title = this.find(".vie-name").text();
            var poster = this.find("img").attr("data-src");
            var background = poster;
            var quality = this.find(".quality").text();
            var episode_current = (this.find(".time").text() || "").trim();
            var year = this.find(".tv-series").text();
            var lang = this.find(".eng-name").text();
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
       // console.log("Return List:\n" + $return)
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
    try {
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  


        //JSON.parse(parseListResponse(html, url))
        if (url.indexOf("/phim/") > -1) {
            var $doc = _$(html);
            var id = url;
            var posterUrl = $doc.find(".left-content img").attr("data-src");
            var backdropUrl = posterUrl;
            var title = $doc.find(".left-content img").attr("alt");
            var originName = $doc.find(".eng-name").text();
            var description = $doc.find(".film-content p").text();
            var merge = [];
            $doc.find('.left-content li[itemprop="director"]').find("a").each(function() {
                merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
            });

            var director = merge.join(", ");

            merge = [];
            $doc.find('.left-content li[itemprop="actor"]').find("a").each(function() {
                merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
            });

            var casts = merge.join(", ");

            merge = [];
            $doc.find('.left-content li:content("Thể|loại:")').find("a").each(function() {
                merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
            });

            var category = merge.join(", ");

            merge = [];
            $doc.find('.left-content li[itemprop="countryOfOrigin"]').find("a").each(function() {
                merge.push("[" + this.attr("title") + "](" + this.attr("href") + ")");
            });

            var country = merge.join(", ");

            // menu category
            var duration = "";
            var status = $doc.find('li[itemprop="duration"] .time').text();
            var episode_current = "";
            var match = originName.match(/\((\d+)\)/i);
            var year = "";
            if (match && match[1]) {
                year = match[1];
            }

            var quality = $doc.find(".quality").text();
            var rating = $doc.find(".dt_rating_vgs").text();;
            var lang = "";
            var extra = $doc.find(".btn.btn-danger").attr("href");
            var servers = [];
        } else {
            console.log(url)
            var servers = [];
            var $doc = _$(html);
            var check = $doc.find(".list_episodes").length;
            // Trang xem-phim đổi cấu trúc: khối server có thể nằm trong .control-box
            // HOẶC đứng riêng (div.list-servers). Thử cả 2 để không bỏ sót tập.
            var $serverRoot = $doc.find(".control-box .list-servers .server");
            if (!$serverRoot.length) $serverRoot = $doc.find(".list-servers .server");
            $serverRoot.each(function() {
                var namesv = this.text().trim();
                var targetClass = this.attr("data-name");
                var episodes = [];
                if (check) {
                    $doc.find(".list_episodes." + targetClass).find("a").each(function() {
                        var epid = this.attr("data-episode-id");
                        var name = this.text().trim();
                        var href = this.attr("href");
                        var slug = "tap-" + name;
                        var link = href + "?episodeID=" + epid + "&server=";
                        var id = link + "1";
                        var ids = [{
                            url: id,
                            name: "Server 1"
                        }, {
                            url: link + "2",
                            name: "Server 2"
                        }, {
                            url: link + "3",
                            name: "Server 3"
                        }];

                        episodes.push({
                            id: id,
                            name: name,
                            slug: slug,
                            ids: ids
                        });
                    });
                } else {
                    var epid = $doc.find("#episodeid").attr("value");
                    var name = "Xem Ngay";
                    var slug = "tap-full";
                    var link = url + "?episodeID=" + epid + "&server=";
                    var id = link + "1";
                    var ids = [{
                        url: id,
                        name: "Server 1"
                    }, {
                        url: link + "2",
                        name: "Server 2"
                    }, {
                        url: link + "3",
                        name: "Server 3"
                    }];

                    episodes.push({
                        id: id,
                        name: name,
                        slug: slug,
                        ids: ids
                    });
                }
                servers.push({
                    name: namesv,
                    episodes: episodes
                });
            });
            extra = "";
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
        var $doc = _$(html);
        var serverParam = parseInt(getparam(url, "server")) || 1;
        var episodeIDParam = getparam(url, "episodeID") || "";
        var serverList = [];

        // Gom tất cả server có trong HTML vào mảng
        $doc.find("#clicksv span").each(function() {
            var js = this.attr("onclick") || "";
            var text = this.text().trim().toUpperCase();
            var match = js.match(/\((\d+)\,(\d+)\)/i);
            if (match && match[1] && match[2]) {
                serverList.push({
                    episodeSV: match[1],
                    episodeID: match[2],
                    name: text
                });
            }
        });

        // Sắp xếp lại danh sách: đẩy các server có tên GOO xuống cuối cùng, không ưu tiên
        serverList.sort(function(a, b) {
            var isGooA = a.name.indexOf("GOO") !== -1;
            var isGooB = b.name.indexOf("GOO") !== -1;
            if (isGooA && !isGooB) return 1;
            if (!isGooA && isGooB) return -1;
            return 0;
        });

        var streamUrl = "";

        if (serverList.length > 0) {
            // Xác định vị trí (index): ví dụ yêu cầu server 3 thì lấy index 2
            var targetIndex = serverParam - 1;
            if (targetIndex >= serverList.length) {
                targetIndex = serverList.length - 1;
            }
            if (targetIndex < 0) {
                targetIndex = 0;
            }
            var selected = serverList[targetIndex];
            streamUrl = "https://phimbom.us/ajax/server/load?episodeID=" + selected.episodeID + "&episodeSV=" + selected.episodeSV;
        } else if (episodeIDParam !== "") {
            var cookieStr = getSetCookie(url, {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": "https://phimbom.us/"
            }) || "";

            var res = httpRequest("https://phimbom.us/ajax/film/load", {
                method: "POST",
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                    "Referer": url,
                    "Origin": BASEURL,
                    "X-Requested-With": "XMLHttpRequest",
                    "Content-Type": "application/x-www-form-urlencoded; charset=UTF-8",
                    "Accept": "*/*",
                    "Cookie": cookieStr
                },
                body: "mediaplayer=1&episode_id=" + episodeIDParam
            });

            var iframeSrc = "";
            if (res && res.body) {
                console.log("Response POST thành công:\n" + res.body);
                var $embedDoc = _$(res.body);
                iframeSrc = $embedDoc.find("iframe").attr("src") || "";
            }

            if(iframeSrc){
              streamUrl = iframeSrc;
            }
            else{
              throw new Error("Khong tim thay iframe tu dong load");
            }

            var $returnFallback = JSON.stringify({
                url: streamUrl,
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                    "Referer": iframeSrc,
                    "Origin": BASEURL,
                    "Block-Ads": false,
                    "Custom-Js": runJS(iframeSrc)
                },
                datasend: 2
            });
            console.log("Return Direct POST:\n" + $returnFallback);
            return $returnFallback;
        }

        if (!streamUrl) {
            throw new Error("Khong tim thay server hop le trong HTML hoac URL");
        }

        var $return = JSON.stringify({
            url: streamUrl,
            isEmbed: true,
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": BASEURL,
                "Origin": BASEURL
            },
            datasend: 1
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




  
 function parseEmbedResponse(html, url, datasend) {
    log("parseEmbedResponse [url]: " + url); 
    try {
      var split = url.split("|");
      if(split && split[0]){
        url = split[0];
      }
      var $doc = _$(html);
      var mimeType = "";
      var isEmbed = false;
      var stream = url;
      var datasave = datasend;

      if (datasend == 0 || datasend == "0") {
        console.log("post HTML raw:\n" + html);
      }

      if (datasend == 1) {
        stream = $doc.find("iframe").attr("src") || url;
        var serverplayer = getparam(url, "episodeSV");
        console.log("Serverplayer: " + serverplayer);

        if (serverplayer == "3" || serverplayer == 3) {
          stream = stream.replace("https://hls.phimbom.cc/embed/", "https://hls.phimbom.cc/file/") + "/master.m3u8";
          isEmbed = false;
          mimeType = "application/x-mpegURL";
          console.log("Server 3 stream:\n" + stream);
        } 
        else if (serverplayer && serverplayer.match(/6|2/)) {
          var match = html.match(/file\:\s+["']([^"']+)["']/i);
          if (match && match[1]) {
            stream = match[1];
          }       

          if (stream.indexOf("blogspot.com") > -1 || stream.indexOf("blogger.com") > -1) {
            isEmbed = false;
            mimeType = "video/mp4";
            datasave = "google";
          } else {
            isEmbed = false;
            mimeType = "application/x-mpegURL";
          }
          
          console.log("Server " + serverplayer + " stream:\n" + stream);
        } 
        else {
          isEmbed = true;
          datasave = 2;
          console.log("iframe:\n" + stream + "\nraw\n" + html);
        }
      }

      if (datasend == 2) {
        if (url.indexOf("hls.phimbom.cc") > -1) {
          
        }
        console.log("Lớp 2 url\n" + url);
      }
      
      var $return = JSON.stringify({
        url: stream,
        mimeType: mimeType,
        isEmbed: isEmbed,
        headers: {
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": stream,
          "Origin": stream      
        },
        "datasend": datasave
      });

      console.log("Return Embed:\n" + $return);
      return $return;
    } catch (e) {
      console.log("[Lỗi parseEmbedResponse]", e);
      return JSON.stringify({ 
        url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
        mimeType: "video/mp4", 
        isEmbed: false, 
        headers: {}, 
        subtitles: [] 
      });
    }
}




} // parseDetailResnse, parseEmbedResponse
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

function runJS(referer) {
    return `
function bridgeLog(msg, check) {
    try {
      if (window.SnifferBridge && typeof window.SnifferBridge.log === 'function') {
        window.SnifferBridge.log(msg);
        if (check === true && typeof window.SnifferBridge.toast === 'function') {
          window.SnifferBridge.toast(msg, 1000);
        }
      } else if (typeof console !== 'undefined' && console.log) {
        console.log(msg);
      }
    } catch(e) {}
  }

(function injectCSS() {
  try {
    // 1. Khai báo nội dung CSS
    const cssStyle = "body,html,*{display:none!important;background:black!important;opacity:0!important;z-index:-999999}";

    // 2. Tạo thẻ <style>
    const styleElement = document.createElement('style');
    styleElement.type = 'text/css';
    styleElement.setAttribute('data-injected-by', 'custom-script');

    if (styleElement.styleSheet) {
      styleElement.styleSheet.cssText = cssStyle;
    } else {
      styleElement.appendChild(document.createTextNode(cssStyle));
    }

    // 3. Tìm vị trí để chèn
    const targetNode = document.head || document.getElementsByTagName('head')[0] || document.documentElement;

    if (targetNode) {
      targetNode.appendChild(styleElement);
      bridgeLog("Chèn css ngay lập tức.");
    } else {
      document.addEventListener('DOMContentLoaded', function () {
        (document.head || document.documentElement).appendChild(styleElement);
        bridgeLog("Chèn Css sau khi load xong");
      });
    }
  } catch (error) {
    bridgeLog('Không thể chèn CSS tự động, bỏ qua lỗi:', error);
  }
})();

(function initLocalBlobSniffer() {
  if (window.__BLOB_SNIFFER_INITIALIZED__) return;
  window.__BLOB_SNIFFER_INITIALIZED__ = 1;

  var hasDispatchedAny = 0;
  var isFinished = 0;
  var timeoutTimer = null;

  // =========================================================================
  // 1. GIỚI HẠN THỜI GIAN 20 GIÂY (TIMEOUT)
  // =========================================================================
  bridgeLog("Đang tiến hành tìm link Video, xin chờ....", true);

  timeoutTimer = setTimeout(function() {
    if (hasDispatchedAny === 0 && isFinished === 0) {
      isFinished = 1;
      bridgeLog("❌ [TIMEOUT] Đã quá 20 giây nhưng không tìm thấy Blob M3U8!", false);
      bridgeLog("Không tìm thấy link video (Hết thời gian 20s).", true);
      
      // Fallback khi không tìm thấy
      if (window.SnifferBridge && typeof window.SnifferBridge.play === 'function') {
        window.SnifferBridge.play("https://google.com", "");
      }
    }
  }, 20000);

  function stopTimeout() {
    if (timeoutTimer) {
      clearTimeout(timeoutTimer);
      timeoutTimer = null;
    }
  }

  // =========================================================================
  // 2. KIỂM TRA M3U8 HỢP LỆ
  // =========================================================================
  function isValidM3U8(content) {
    if (typeof content !== 'string') return false;
    var trimmed = content.trim();
    return trimmed.indexOf('#EXTM3U') === 0 && 
          (trimmed.indexOf('#EXTINF') !== -1 || trimmed.indexOf('#EXT-X-STREAM-INF') !== -1);
  }

  // =========================================================================
  // 3. HÀM XỬ LÝ VÀ GỬI M3U8 TỚI WORKER
  // =========================================================================
  async function processAndPlayM3u8(m3u8Content) {
    try {
      const workerUrl = "https://nguonc.alokillgtv.workers.dev/";
      
      // Kiểm tra tham số referer truyền vào từ AutoIt/JS wrapper
      const passedReferer = "${referer}";
      const finalReferer = (passedReferer && passedReferer !== "${referer}") ? passedReferer : window.location.href;

      // Nén m3u8Content sang Base64
      const base64Content = btoa(unescape(encodeURIComponent(m3u8Content)));

      // Gửi request POST tới Worker
      const response = await fetch(workerUrl, {
        method: "POST",
        headers: {
          "Content-Type": "application/json"
        },
        body: JSON.stringify({
          m3u8_base64: base64Content,
          referer: finalReferer
        })
      });

      if (!response.ok) {
        throw new Error("Worker response error status: " + response.status);
      }

      const data = await response.json();

      // Nếu Worker lưu cache thành công và trả về play_url
      if (data && data.play_url) {
        const headerJson = JSON.stringify({
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": finalReferer,
          "Origin": "https://phim.nguonc.com"
        });

        // Gọi lại hàm Native với đường dẫn play=true từ Worker
        if (window.SnifferBridge && typeof window.SnifferBridge.play === 'function') {
          window.SnifferBridge.play(data.play_url + "#.m3u8", headerJson);
        }
      } else {
        bridgeLog('❌ [WORKER ERROR]: Không nhận được play_url từ Worker');
      }
    } catch (error) {
      bridgeLog('❌ [PROCESS ERROR]: ' + error.message);
    }
  }

  // =========================================================================
  // 4. CHUYỂN NỘI DUNG M3U8 VỀ APP (LOCAL SERVER)
  // =========================================================================
  function dispatchM3u8ToApp(m3u8Content) {
    if (!m3u8Content || hasDispatchedAny === 1) return;
    hasDispatchedAny = 1;
    isFinished = 1;
    stopTimeout();

    bridgeLog('🎯 [LOCAL-DISPATCH] Đã tìm thấy M3U8! Đang gửi lên Worker...');
    bridgeLog("🎯 Bắt link thành công! Đang xử lý video...", true);

    try {
      if (window.SnifferBridge && typeof window.SnifferBridge.log === 'function') {
        window.SnifferBridge.log("M3U8\\n" + m3u8Content);
      }
      
      // Thực thi gửi m3u8 lên Worker
      //processAndPlayM3u8(m3u8Content);
      SnifferBridge.playM3u8Content(m3u8Content, JSON.stringify({"Origin":"https://phim.nguonc.com","Referer":"${referer}"}))
      
    } catch(e) {
      bridgeLog('❌ [DISPATCH ERROR]: ' + e.message);
    }
  }

  // =========================================================================
  // 5. HOOK URL.createObjectURL (BẮT TRỰC TIẾP DỮ LIỆU BLOB M3U8)
  // =========================================================================
  try {
    if (typeof URL !== 'undefined' && URL.createObjectURL) {
      var originalCreateObjectURL = URL.createObjectURL;
      
      URL.createObjectURL = function(blob) {
        var blobUrl = originalCreateObjectURL.apply(this, arguments);

        if (isFinished === 0 && blob && (blob instanceof Blob || blob instanceof File)) {
          var processContent = function(content) {
            if (isValidM3U8(content)) {
              dispatchM3u8ToApp(content);
            }
          };

          if (typeof blob.text === 'function') {
            blob.text().then(processContent).catch(function(){});
          } else {
            var reader = new FileReader();
            reader.onload = function(e) {
              processContent(e.target.result);
            };
            reader.readAsText(blob);
          }
        }

        return blobUrl;
      };
      
      bridgeLog('🚀 [INIT] Đã Hook thành công.');
    }
  } catch (e) {
    bridgeLog('❌ [INIT-ERROR]: ' + e.message);
  }
})();
  `;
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
