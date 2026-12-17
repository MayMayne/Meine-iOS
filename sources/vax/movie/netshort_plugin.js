var BASEURL = "https://netshort.com";
var BASEAPI = "http://vkey.vn/novahd/api";
var BASELINK = BASEURL;
var popup_html = "";
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "netshort",
      "name": "Netshort [SHORT]",
      "version": "2.2",
      "author": "Alokillgtv",
      "info": "Nguồn phim ngắn của netshort",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/netshort.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": false,
      "type": "shortfilm",
      "subtitleCat": false,
      popup_html: popup_html,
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
           {"slug": "/vi/drama/all-plots","title": "Phim Mới","type": "Grid"}
      ]);
  }
  
  // Hàm khởi tạo thẻ chủ đề
  function getLISTmenu() {
    try{
      return `[{
    "link": "/vi/drama/all-plots",
    "name": "Phim Mới"
}, {
    "link": "/vi/drama/Ngh%E1%BB%8Bch%2520c%E1%BA%A3nh-1984208314792402961",
    "name": "Nghịch cảnh"
}, {
    "link": "/vi/drama/K%E1%BB%8Bch%2520t%C3%ADnh-1983832091029397515",
    "name": "Kịch tính"
}, {
    "link": "/vi/drama/C%E1%BB%95%2520%C4%91%E1%BA%A1i-1983832036533420044",
    "name": "Cổ đại"
}, {
    "link": "/vi/drama/Ng%E1%BB%8Dt%2520s%E1%BB%A7ng-1983832091151032332",
    "name": "Ngọt sủng"
}, {
    "link": "/vi/drama/B%C3%A1o%2520th%C3%B9-1983832036302733325",
    "name": "Báo thù"
}, {
    "link": "/vi/drama/Ng%C6%B0%E1%BB%A3c%2520t%C3%A2m-1983832091079729160",
    "name": "Ngược tâm"
}, {
    "link": "/vi/drama/Trinh%2520th%C3%A1m-1983832092497403916",
    "name": "Trinh thám"
}, {
    "link": "/vi/drama/Tr%C3%B9ng%2520sinh-1983832036273373197",
    "name": "Trùng sinh"
}, {
    "link": "/vi/drama/C%C6%B0%E1%BB%9Bi%2520tr%C6%B0%E1%BB%9Bc%2520y%C3%AAu%2520sau-1983832091939561484",
    "name": "Cưới trước yêu sau"
}, {
    "link": "/vi/drama/%C4%90%E1%BA%A1o%2520%C4%91%E1%BB%A9c%2520gia%2520%C4%91%C3%ACnh-1983832092405129228",
    "name": "Đạo đức gia đình"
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
    var paramPage = "/page/";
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
      var paramSearch = "/search/";
      var charsearch = "?search="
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
          
          var resultUrl = BASELINK + paramSearch + charsearch + encodedKeyword + "&page=" + page;
  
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
    if (url && url.indexOf("search") > -1) {
        try {
            var qMatch = url.match(/[?&]search=([^&#]*)/i);
            var pageMatch = url.match(/[?&]page=(\d+)/i);
            var keyword = qMatch ? decodeURIComponent(qMatch[1].replace(/\+/g, " ")).trim() : "";
            var curPage = pageMatch ? (parseInt(pageMatch[1], 10) || 1) : 1;

            if (!keyword) {
                return JSON.stringify({
                    "items": [],
                    "pagination": { "currentPage": 1, "totalPages": 1 }
                });
            }

            var searchRes = NS_CORE.webCall("/web/short_play/search/keyword/seo", {
                queryKeyword: keyword,
                pageQuery: { pageNum: curPage, pageSize: 20 }
            });
            var dataNode = searchRes && searchRes.data ? searchRes.data : {};
            var rawList = Array.isArray(dataNode) ? dataNode : (Array.isArray(dataNode.list) ? dataNode.list : []);
            var searchItems = [];

            for (var i = 0; i < rawList.length; i++) {
                var row = rawList[i] || {};
                var spId = String(row.shortPlayId || row.id || "").trim();
                var rawTitle = String(row.shortPlayNameNoHL || row.shortPlayName || "").replace(/<[^>]*>/g, "").trim();
                var spUrl = String(row.shortPlayNameUrl || row.shortPlayUrl || "").trim();
                if (!spUrl && spId) spUrl = "/vi/episode/" + spId;
                if (spUrl && spUrl.indexOf("http") === -1) {
                    spUrl = BASEURL + (spUrl.indexOf("/") === 0 ? "" : "/") + spUrl;
                }
                var cover = String(row.shortPlayCover || "").trim();
                var tags = "";
                if (Array.isArray(row.labelNameList)) {
                    tags = row.labelNameList.join(" - ");
                }
                if (rawTitle && spUrl) {
                    searchItems.push({
                        "id": spUrl,
                        "title": decodeHTMLtext(rawTitle),
                        "quality": "HD",
                        "episode_current": row.totalEpisode ? ("Full " + row.totalEpisode + " tập") : "",
                        "posterUrl": cover,
                        "backdropUrl": cover,
                        "year": "",
                        "lang": tags
                    });
                }
            }

            var totalCount = parseInt(dataNode.total || dataNode.totalCount || 0, 10);
            var totalPages = totalCount > 0 ? Math.ceil(totalCount / 20) : (searchItems.length >= 20 ? curPage + 1 : curPage);

            return JSON.stringify({
                "items": searchItems,
                "pagination": {
                    "currentPage": curPage,
                    "totalPages": Math.max(1, totalPages)
                }
            });
        } catch (errSearch) {
            log("parseListResponse[search_err]:\n " + errSearch);
            return JSON.stringify({
                "items": [],
                "pagination": { "currentPage": 1, "totalPages": 1 }
            });
        }
    }
    
    try {
        var $doc = _$(html);
        var items = [];
        $doc.find(".video-list-item").each(function() {
            var id = this.find("a").attr("href");
            if (id.indexOf("http") == -1) {
                id = BASEURL + id;
            }
            var name = this.find(".text-white a").text().trim();
            
            // Regex: Nhóm 1 là tùy chọn (optional), Nhóm 2 lấy phần còn lại
            const regex = /^(?:\((.*?)\)\s*)?(.*)$/i;
            
            const [, group1 = "", group2 = name] = name.match(regex) || [];
            
            var title = decodeHTMLtext(group2);
            var poster = this.find("img").attr("src");
            var background = poster;
            var quality = group1;

            var episode_current = "";
            var year = "";
            var lang = "";
            this.find("p a").each(function() {
                var menu = this.text();
                lang += menu + " - ";
            })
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
        // === BƯỚC 1: TRÍCH XUẤT THÔNG TIN PHIM TỪ HTML ===  
        var $doc = _$(html);
        var posterUrl = $doc.find('meta[property="og:image"]').attr("content") || "";
        var backdropUrl = posterUrl;
        var title = decodeHTMLtext($doc.find('meta[property="og:title"]').attr("content")) || "";
        var originName = title;
        var description = decodeHTMLtext($doc.find("h2:content('Tóm|tắt')").next().text()) || "";
        var director = "";
        var casts = "";
        var category = "";
        var duration = "";

        var epiMatch = (html || "").match(/numberOfEpisodes[^0-9]+(\d+)/);
        var maxEpi = epiMatch ? parseInt(epiMatch[1], 10) : 0;

        // Tách ID Video (shortPlayId)
        var matchId = (url || "").match(/(\d{17,20})(?:-ep-\d+)?(?:[/?#]|$)/i) || (url || "").match(/(\d{7,})/);
        var idvideo = matchId ? matchId[1] : "";

        if (!idvideo) {
            throw new Error("Không thể trích xuất ID video từ URL: " + url);
        }

        // === BƯỚC 2: TRÍCH XUẤT DANH SÁCH TẬP & EPISODE_ID TRỰC TIẾP TỪ HTML (TỨC THÌ, 0ms) ===
        var epMap = {};
        var epLockMap = {};
        if (html) {
            var reEp = /\\?"episodeId\\?"\s*:\s*\\?"(\d{7,})\\?"\s*,\s*\\?"episodeNo\\?"\s*:\s*(\d+)(?:\s*,\s*\\?"isLock\\?"\s*:\s*(true|false))?/g;
            var mEp;
            while ((mEp = reEp.exec(html)) !== null) {
                var eId = mEp[1];
                var eNo = parseInt(mEp[2], 10);
                var eLock = mEp[3];
                if (eNo > 0 && eId) {
                    epMap[eNo] = eId;
                    if (eLock === "true" || eLock === "false") {
                        epLockMap[eNo] = (eLock === "true");
                    }
                    if (eNo > maxEpi) maxEpi = eNo;
                    NS_CORE.cacheEpisodeId(idvideo, eNo, eId, epLockMap[eNo]);
                }
            }
            var reEpRev = /\\?"episodeNo\\?"\s*:\s*(\d+)\s*,\s*\\?"episodeId\\?"\s*:\s*\\?"(\d{7,})\\?"(?:\s*,\s*\\?"isLock\\?"\s*:\s*(true|false))?/g;
            var mEpRev;
            while ((mEpRev = reEpRev.exec(html)) !== null) {
                var eNo2 = parseInt(mEpRev[1], 10);
                var eId2 = mEpRev[2];
                var eLock2 = mEpRev[3];
                if (eNo2 > 0 && eId2) {
                    epMap[eNo2] = eId2;
                    if (eLock2 === "true" || eLock2 === "false") {
                        epLockMap[eNo2] = (eLock2 === "true");
                    }
                    if (eNo2 > maxEpi) maxEpi = eNo2;
                    NS_CORE.cacheEpisodeId(idvideo, eNo2, eId2, epLockMap[eNo2]);
                }
            }
        }

        // Chỉ gọi Web API khi HTML hoàn toàn không có thông tin số tập (maxEpi < 1)
        if (maxEpi < 1) {
            try {
                var apiData = NS_CORE.getDetailAndCacheEpisodes(idvideo);
                if (apiData) {
                    if (apiData.shortPlayName) {
                        title = decodeHTMLtext(String(apiData.shortPlayName).replace(/<[^>]*>/g, "").trim()) || title;
                        originName = title;
                    }
                    if (apiData.shortPlayCover && String(apiData.shortPlayCover).indexOf("http") === 0) {
                        posterUrl = String(apiData.shortPlayCover).trim();
                        backdropUrl = posterUrl;
                    }
                    if (apiData.shotIntroduce) {
                        description = decodeHTMLtext(String(apiData.shotIntroduce).replace(/<[^>]*>/g, "").trim()) || description;
                    }
                    if (apiData.shortPlayLabels && typeof apiData.shortPlayLabels === "object") {
                        var labelKeys = Object.keys(apiData.shortPlayLabels);
                        if (labelKeys.length > 0) category = labelKeys.join(", ");
                    }
                    if (Array.isArray(apiData.videoEpisodeInfos) && apiData.videoEpisodeInfos.length > 0) {
                        if (apiData.videoEpisodeInfos.length > maxEpi) {
                            maxEpi = apiData.videoEpisodeInfos.length;
                        }
                        for (var k = 0; k < apiData.videoEpisodeInfos.length; k++) {
                            var epInfo = apiData.videoEpisodeInfos[k] || {};
                            var epNo = parseInt(epInfo.episodeNo, 10) || (k + 1);
                            var epId = String(epInfo.episodeId || "").trim();
                            if (epId) {
                                epMap[epNo] = epId;
                                if (epNo > maxEpi) maxEpi = epNo;
                            }
                        }
                    }
                }
            } catch (apiErr) {
                log("parseMovieDetail[webApi fallback]: " + apiErr);
            }
        }

        if (maxEpi < 1) maxEpi = 1;

        var status = "Tập " + maxEpi;
        var episode_current = "Full " + maxEpi + " tập";
        var year = "";
        var quality = "1080p";
        var rating = "";
        var country = "";
        var lang = "Vietsub";
        var extra = "";

        var cleanBaseUrl = (url || "").split("?")[0].split("#")[0];
        var servers = [];
        var serverNames = ["Server 1 (App VIP)", "Server 2 (Dự phòng)"];

        for (var $h = 1; $h <= 2; $h++) {
            var episodes = [];
            for (var $j = 1; $j <= maxEpi; $j++) {
                var epIdParam = epMap[$j] ? ("&epid=" + encodeURIComponent(epMap[$j])) : "";
                var lockParam = epLockMap[$j] === true ? "&lock=1" : (epLockMap[$j] === false ? "&lock=0" : "");
                var streamApiUrl = cleanBaseUrl + "?idvideo=" + idvideo + "&ep=" + $j + epIdParam + lockParam;
                var name = "Tập " + $j;
                var slug = "tap-" + $j;

                var mainUrl = streamApiUrl + "&sv=" + $h + "&eq=1";
                episodes.push({
                    id: mainUrl,
                    name: name,
                    slug: slug,
                    ids: [{
                        url: streamApiUrl + "&sv=" + $h + "&eq=1",
                        name: "1080p"
                    }, {
                        url: streamApiUrl + "&sv=" + $h + "&eq=2",
                        name: "720p"
                    }, {
                        url: streamApiUrl + "&sv=" + $h + "&eq=3",
                        name: "540p"
                    }]
                });
            }

            servers.push({
                name: serverNames[$h - 1] || ("Server " + $h),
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
            servers: servers || [],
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
{
  var NS_CORE = (function () {
    var PUB_N_HEX = "da9a1732cb59f0d09613bf75e4c5f30d60b9fedfa8076c1a19fb243ea499c0bab17786414741f571bd6d019459715ecff8b98e77a49837186710b696b8a4c3f83df1933f13b752f98ffca71aa56dd4c0db890204cd740a524343487e93d00f97ce8ffaefff103905e55497d6d3aadeb1b69e36f89b7f1e9073bf23f7a6c220f9713ebb627a29554c11d414e5e38abc4afe48bf98ef0fdac9916e9b7bddfb1059d1a64c631f606bdf3c0a46cb16f12e42ffaab063536e57a4cf1ad0c06acc559401c8479aa48127a31b7da9b549281fddbd94dbcb3aee7396f8988eae177a8952dcb0b1715c0e781d7f996de8f701b381ea329a126a7f6f3d5a9a7784d4d617c3";
    var PRIV_P_HEX = "d5bf71da399c4746a94d48facd1aaa651a1134eba1e70ecaba3253ee922a2fc44e37091066a539e4f730c2aab0e1f6dd876c9b9aa3b9d2ab95a5044456830a9753fa83a47e375bb63f9497c7903bfa0369b4be225ad1af71f3e089a4d9c20eed404e8e3f2102b0a1762271ee892a75325e09062a7f878a988dead3b412d58795";
    var PRIV_Q_HEX = "a641f925285b57b66fc567a34832cf9df84caf684e7134b286610c66882475d1619877c655f8ad10eaa5c74be6b7d938ab581f45dd3a8f3a4953cad32b7cf641dc10978f8c1e12575bf16ef5e86f0561fecb2e1693f8c76917b28372bb8e6f0a1002f295dcde1e5fab5410c99daf1f61a429a6214e44797524846766c24ec179";
    var PRIV_DP_HEX = "02173244e1255f2918c4d1beea3ca588019e43773e892502e499536ad4f126b073d763f64e1ab59b40b3b063bd0128c9f7e61f0b7f2875200a81a7ae076e96aeee3a580946d6c1c5e18f5180b92f6cfd958e1801fc036b04e14ec3e9e1db5d0c030201b02a617d5ac6ee055140f4325b40c233d63c9315cef22c66cfaf137995";
    var PRIV_DQ_HEX = "24f8dadce6829998da763dbbd3dc68cb2a62734770da3febcb725d7d979cf40e61f3b3ff093349d94f351a82c885edea6a40288432d448f19f48e0fbe0d9e331762cc2678bb34c44dd0f6dab85cada99963dbcbc0c9ff048709aa41ca994dd2091baf6135990939496d714fca0f246ba41f5791a42fb7b3f0fa5da10c1f91d91";
    var PRIV_QI_HEX = "8a0a17e65dfd2c3b0281e694708e12f60ae469ab3f5ac2afdfb7aaa37a03f5093a54588c3392f966283a697271b803cb5636f7f1c68944f98f98e5cb4f69043f513587a3893a1121113c15214b5c073b0adb98eef4ba8bf3d6c2f96d2e4bb04fbe4e93730b3fb571c291009381bf6355771e676a31fba6b1be55bfe56807b794";

    var WEB_AES_KEY_STR = "d8HCWwa9J0RENcRAYE32MKKwyH1f7Zf7";
    var PRECOMPUTED_ENC_KEY_B64 = "bayQwnQEXJ3hGcViyF37W6XDpsDDd0ce0Dl4Co6DrMWwWKKxNzVOAmqkbDVv2ui/cqadf9WYY0Kq80ZHbxVx4rcffjuFgwvFeQklQGRQR2byPWpD0vmsEmqC1rladBa8vxaSCJXE2k+h4Yoh+2yPLXu9k9z/wPgQDUHR8Ociko0dxrAgi4mN99tslFJSVlSIFhShloNA/JhPQbZGMjkdo1GsBxu+EMWIKo//ODCuOd3H4pkiwNlSw3U6XuOhy9Q31djCVbqe2M16m/Z38e5xywc/PvBY1agshe/DBAQC+m5By8M4JiL+wzKYe39kZgF80HCr6QcNnx+TE+qU12x4eQ==";
    var APP_HOSTS = [
      "https://api.netshort.com/prod-app-api",
      "https://appsecapi.netshort.com/prod-app-api"
    ];

    var appToken = "";
    var deviceCode = "";
    var episodeCache = {};
    var episodeLockCache = {};
    var streamCache = {};
    var unwrapCache = {};

    function randomOf(chars, len) {
      var out = "";
      for (var i = 0; i < len; i++) {
        out += chars.charAt(Math.floor(Math.random() * chars.length));
      }
      return out;
    }

    function randomDeviceCode() {
      return randomOf("0123456789abcdef", 16);
    }

    deviceCode = randomDeviceCode();

    function parseHexLimbs(hex, limbCount) {
      var clean = hex.replace(/^0x/i, "");
      while (clean.length < limbCount * 4) clean = "0" + clean;
      var out = new Array(limbCount);
      for (var i = 0; i < limbCount; i++) {
        var pos = clean.length - (i + 1) * 4;
        out[i] = parseInt(clean.slice(pos, pos + 4), 16) || 0;
      }
      return out;
    }

    function bytesToLimbs(bytes, limbCount) {
      var out = new Array(limbCount);
      var len = bytes.length;
      for (var i = 0; i < limbCount; i++) {
        var bLowIdx = len - 1 - i * 2;
        var bHighIdx = bLowIdx - 1;
        var lo = bLowIdx >= 0 ? bytes[bLowIdx] : 0;
        var hi = bHighIdx >= 0 ? bytes[bHighIdx] : 0;
        out[i] = (hi << 8) | lo;
      }
      return out;
    }

    function limbsToBytes(limbs, byteLen) {
      var out = new Array(byteLen);
      var limbCount = byteLen >> 1;
      for (var i = 0; i < limbCount; i++) {
        var v = limbs[i] || 0;
        var bLowIdx = byteLen - 1 - i * 2;
        out[bLowIdx] = v & 0xff;
        out[bLowIdx - 1] = (v >>> 8) & 0xff;
      }
      return out;
    }

    var SCRATCH_PROD = new Array(260);
    for (var sp = 0; sp < 260; sp++) SCRATCH_PROD[sp] = 0;

    function modLimbs(prod, prodLen, n, k) {
      var nHi = n[k - 1];
      var nHi2 = nHi * 65536 + n[k - 2];
      prod[prodLen] = prod[prodLen] || 0;
      for (var i = prodLen; i >= k; i--) {
        var pi = prod[i] || 0;
        var pim1 = prod[i - 1] || 0;
        if (pi === 0 && pim1 < nHi) continue;
        var top3 = (pi * 65536 + pim1) * 65536 + (prod[i - 2] || 0);
        var q = (top3 / (nHi2 + 1)) | 0;
        if (q > 65535) q = 65535;
        var shift = i - k;
        if (q > 0) {
          var borrow = 0;
          for (var j = 0; j < k; j++) {
            var p = q * n[j] + borrow;
            var lo = p & 0xffff;
            borrow = p >>> 16;
            var diff = prod[shift + j] - lo;
            if (diff < 0) {
              diff += 65536;
              borrow++;
            }
            prod[shift + j] = diff;
          }
          prod[i] = pi - borrow;
        }
        while (true) {
          var ge = prod[i] > 0;
          if (!ge) {
            ge = true;
            for (var j3 = k - 1; j3 >= 0; j3--) {
              var aVal = prod[shift + j3], bVal = n[j3];
              if (aVal !== bVal) {
                ge = aVal > bVal;
                break;
              }
            }
          }
          if (!ge) break;
          var b2 = 0;
          for (var j2 = 0; j2 < k; j2++) {
            var d2 = prod[shift + j2] - n[j2] - b2;
            if (d2 < 0) {
              d2 += 65536;
              b2 = 1;
            } else {
              b2 = 0;
            }
            prod[shift + j2] = d2;
          }
          prod[i] -= b2;
        }
      }
      var out = new Array(k);
      for (var u = 0; u < k; u++) out[u] = prod[u];
      return out;
    }

    function mulMod(a, b, n, k) {
      var prod = SCRATCH_PROD;
      var maxZ = 2 * k;
      for (var z = 0; z <= maxZ; z++) prod[z] = 0;
      for (var i = 0; i < k; i++) {
        var ai = a[i];
        if (ai === 0) continue;
        var carry = 0;
        for (var j = 0; j < k; j++) {
          var t = prod[i + j] + ai * b[j] + carry;
          prod[i + j] = t & 0xffff;
          carry = t >>> 16;
        }
        prod[i + k] += carry;
      }
      return modLimbs(prod, maxZ, n, k);
    }

    function sqrMod(a, n, k) {
      var prod = SCRATCH_PROD;
      var maxZ = 2 * k;
      for (var z = 0; z <= maxZ; z++) prod[z] = 0;
      for (var i = 0; i < k; i++) {
        var ai = a[i];
        if (ai === 0) continue;
        var t = prod[2 * i] + ai * ai;
        prod[2 * i] = t & 0xffff;
        var carry = t >>> 16;
        var ai2 = ai << 1;
        for (var j = i + 1; j < k; j++) {
          var t2 = prod[i + j] + ai2 * a[j] + carry;
          prod[i + j] = t2 & 0xffff;
          carry = (t2 * 0.0000152587890625) | 0;
        }
        var pos = i + k;
        while (carry > 0) {
          var t3 = prod[pos] + carry;
          prod[pos] = t3 & 0xffff;
          carry = t3 >>> 16;
          pos++;
        }
      }
      return modLimbs(prod, maxZ, n, k);
    }

    function modPowLimbs(base, expHex, mod, k) {
      var clean = expHex.replace(/^0x/i, "").replace(/^0+/, "");
      var tbl = new Array(16);
      var one = new Array(k);
      for (var z = 0; z < k; z++) one[z] = 0;
      one[0] = 1;
      tbl[0] = one;
      tbl[1] = base;
      for (var w = 2; w < 16; w++) {
        tbl[w] = mulMod(tbl[w - 1], base, mod, k);
      }
      var res = one;
      for (var i = 0; i < clean.length; i++) {
        var nib = parseInt(clean.charAt(i), 16);
        res = sqrMod(res, mod, k);
        res = sqrMod(res, mod, k);
        res = sqrMod(res, mod, k);
        res = sqrMod(res, mod, k);
        if (nib > 0) {
          res = mulMod(res, tbl[nib], mod, k);
        }
      }
      return res;
    }

    var PUB_N = parseHexLimbs(PUB_N_HEX, 128);
    var PRIV_P = parseHexLimbs(PRIV_P_HEX, 64);
    var PRIV_Q = parseHexLimbs(PRIV_Q_HEX, 64);
    var PRIV_QI = parseHexLimbs(PRIV_QI_HEX, 64);

    function utf8ToBytes(str) {
      var out = [];
      for (var i = 0; i < str.length; i++) {
        var c = str.charCodeAt(i);
        if (c < 0x80) out.push(c);
        else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
        else if ((c & 0xfc00) === 0xd800 && i + 1 < str.length && (str.charCodeAt(i + 1) & 0xfc00) === 0xdc00) {
          c = 0x10000 + ((c & 0x03ff) << 10) + (str.charCodeAt(++i) & 0x03ff);
          out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 0x3f), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
        } else {
          out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
        }
      }
      return out;
    }

    function bytesToUtf8(bytes) {
      var out = "", i = 0;
      while (i < bytes.length) {
        var c = bytes[i++];
        if (c < 0x80) out += String.fromCharCode(c);
        else if (c > 0xbf && c < 0xe0) out += String.fromCharCode(((c & 0x1f) << 6) | (bytes[i++] & 0x3f));
        else if (c > 0xdf && c < 0xf0) out += String.fromCharCode(((c & 0x0f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f));
        else {
          var u = (((c & 0x07) << 18) | ((bytes[i++] & 0x3f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f)) - 0x10000;
          out += String.fromCharCode(0xd800 + (u >> 10), 0xdc00 + (u & 0x3ff));
        }
      }
      return out;
    }

    var B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    function bytesToB64(bytes) {
      var out = "";
      for (var i = 0; i < bytes.length; i += 3) {
        var b1 = bytes[i], b2 = i + 1 < bytes.length ? bytes[i + 1] : NaN, b3 = i + 2 < bytes.length ? bytes[i + 2] : NaN;
        out += B64_CHARS.charAt(b1 >> 2) +
               B64_CHARS.charAt(((b1 & 3) << 4) | (isNaN(b2) ? 0 : b2 >> 4)) +
               (isNaN(b2) ? "=" : B64_CHARS.charAt(((b2 & 15) << 2) | (isNaN(b3) ? 0 : b3 >> 6))) +
               (isNaN(b3) ? "=" : B64_CHARS.charAt(b3 & 63));
      }
      return out;
    }

    function b64ToBytes(str) {
      var clean = String(str || "").replace(/[^A-Za-z0-9+/]/g, "");
      var out = [];
      var buf = 0, bits = 0;
      for (var i = 0; i < clean.length; i++) {
        var idx = B64_CHARS.indexOf(clean.charAt(i));
        if (idx < 0) continue;
        buf = (buf << 6) | idx;
        bits += 6;
        if (bits >= 8) {
          bits -= 8;
          out.push((buf >> bits) & 0xff);
        }
      }
      return out;
    }

    function gmul(a, b) {
      var p = 0;
      for (var i = 0; i < 8; i++) {
        if (b & 1) p ^= a;
        var hi = a & 0x80;
        a = (a << 1) & 0xff;
        if (hi) a ^= 0x1b;
        b >>= 1;
      }
      return p;
    }

    var SBOX = new Array(256);
    var INV_SBOX = new Array(256);
    var RCON = [0x00, 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1b, 0x36];
    (function initAes() {
      var p = new Array(256), q = new Array(256);
      var x = 1;
      for (var i = 0; i < 255; i++) {
        p[i] = x;
        q[x] = i;
        x = gmul(x, 3);
      }
      SBOX[0] = 0x63;
      INV_SBOX[0x63] = 0;
      for (var j = 1; j < 256; j++) {
        var inv = p[(255 - q[j]) % 255];
        var s = inv;
        for (var r = 1; r <= 4; r++) s ^= ((inv << r) | (inv >>> (8 - r))) & 0xff;
        s = (s ^ 0x63) & 0xff;
        SBOX[j] = s;
        INV_SBOX[s] = j;
      }
    })();

    function expandKey(keyBytes) {
      var w = new Array(240);
      for (var k = 0; k < 32; k++) w[k] = keyBytes[k];
      for (var i = 8; i < 60; i++) {
        var t0 = w[(i - 1) * 4], t1 = w[(i - 1) * 4 + 1], t2 = w[(i - 1) * 4 + 2], t3 = w[(i - 1) * 4 + 3];
        if (i % 8 === 0) {
          var tmp = t0;
          t0 = SBOX[t1] ^ RCON[i / 8];
          t1 = SBOX[t2];
          t2 = SBOX[t3];
          t3 = SBOX[tmp];
        } else if (i % 8 === 4) {
          t0 = SBOX[t0]; t1 = SBOX[t1]; t2 = SBOX[t2]; t3 = SBOX[t3];
        }
        var p = (i - 8) * 4;
        w[i * 4] = w[p] ^ t0;
        w[i * 4 + 1] = w[p + 1] ^ t1;
        w[i * 4 + 2] = w[p + 2] ^ t2;
        w[i * 4 + 3] = w[p + 3] ^ t3;
      }
      return w;
    }

    function aesEncryptBlock(s, w, off) {
      var b = new Array(16);
      for (var i = 0; i < 16; i++) b[i] = s[off + i] ^ w[i];
      var t = new Array(16);
      for (var r = 1; r <= 14; r++) {
        t[0]=SBOX[b[0]]; t[1]=SBOX[b[5]]; t[2]=SBOX[b[10]]; t[3]=SBOX[b[15]];
        t[4]=SBOX[b[4]]; t[5]=SBOX[b[9]]; t[6]=SBOX[b[14]]; t[7]=SBOX[b[3]];
        t[8]=SBOX[b[8]]; t[9]=SBOX[b[13]]; t[10]=SBOX[b[2]]; t[11]=SBOX[b[7]];
        t[12]=SBOX[b[12]]; t[13]=SBOX[b[1]]; t[14]=SBOX[b[6]]; t[15]=SBOX[b[11]];
        var ro = r * 16;
        if (r < 14) {
          for (var c = 0; c < 4; c++) {
            var idx = c * 4;
            var a0 = t[idx], a1 = t[idx+1], a2 = t[idx+2], a3 = t[idx+3];
            b[idx]   = gmul(a0,2) ^ gmul(a1,3) ^ a2 ^ a3 ^ w[ro+idx];
            b[idx+1] = a0 ^ gmul(a1,2) ^ gmul(a2,3) ^ a3 ^ w[ro+idx+1];
            b[idx+2] = a0 ^ a1 ^ gmul(a2,2) ^ gmul(a3,3) ^ w[ro+idx+2];
            b[idx+3] = gmul(a0,3) ^ a1 ^ a2 ^ gmul(a3,2) ^ w[ro+idx+3];
          }
        } else {
          for (var k = 0; k < 16; k++) b[k] = t[k] ^ w[ro + k];
        }
      }
      return b;
    }

    function aesDecryptBlock(s, w, off) {
      var b = new Array(16);
      for (var i = 0; i < 16; i++) b[i] = s[off + i] ^ w[14 * 16 + i];
      var t = new Array(16);
      for (var r = 13; r >= 0; r--) {
        t[0]=INV_SBOX[b[0]]; t[1]=INV_SBOX[b[13]]; t[2]=INV_SBOX[b[10]]; t[3]=INV_SBOX[b[7]];
        t[4]=INV_SBOX[b[4]]; t[5]=INV_SBOX[b[1]]; t[6]=INV_SBOX[b[14]]; t[7]=INV_SBOX[b[11]];
        t[8]=INV_SBOX[b[8]]; t[9]=INV_SBOX[b[5]]; t[10]=INV_SBOX[b[2]]; t[11]=INV_SBOX[b[15]];
        t[12]=INV_SBOX[b[12]]; t[13]=INV_SBOX[b[9]]; t[14]=INV_SBOX[b[6]]; t[15]=INV_SBOX[b[3]];
        var ro = r * 16;
        for (var j = 0; j < 16; j++) t[j] ^= w[ro + j];
        if (r > 0) {
          for (var c = 0; c < 4; c++) {
            var idx = c * 4;
            var a0 = t[idx], a1 = t[idx+1], a2 = t[idx+2], a3 = t[idx+3];
            b[idx]   = gmul(a0,14) ^ gmul(a1,11) ^ gmul(a2,13) ^ gmul(a3,9);
            b[idx+1] = gmul(a0,9)  ^ gmul(a1,14) ^ gmul(a2,11) ^ gmul(a3,13);
            b[idx+2] = gmul(a0,13) ^ gmul(a1,9)  ^ gmul(a2,14) ^ gmul(a3,11);
            b[idx+3] = gmul(a0,11) ^ gmul(a1,13) ^ gmul(a2,9)  ^ gmul(a3,14);
          }
        } else {
          for (var k = 0; k < 16; k++) b[k] = t[k];
        }
      }
      return b;
    }

    function aesEncrypt(plainText, keyBytes) {
      var raw = utf8ToBytes(plainText);
      var padLen = 16 - (raw.length % 16);
      var padded = new Array(raw.length + padLen);
      for (var r = 0; r < raw.length; r++) padded[r] = raw[r];
      for (var i = raw.length; i < padded.length; i++) padded[i] = padLen;
      var w = expandKey(keyBytes);
      var out = new Array(padded.length);
      for (var j = 0; j < padded.length; j += 16) {
        var blk = aesEncryptBlock(padded, w, j);
        for (var u = 0; u < 16; u++) out[j + u] = blk[u];
      }
      return bytesToB64(out);
    }

    function aesDecrypt(b64Cipher, keyBytes) {
      var data = b64ToBytes(b64Cipher);
      var w = expandKey(keyBytes);
      var out = new Array(data.length);
      for (var i = 0; i < data.length; i += 16) {
        var blk = aesDecryptBlock(data, w, i);
        for (var u = 0; u < 16; u++) out[i + u] = blk[u];
      }
      var padLen = out[out.length - 1];
      var end = (padLen >= 1 && padLen <= 16) ? out.length - padLen : out.length;
      return bytesToUtf8(out.slice(0, end));
    }

    function wrapKey(keyBytes) {
      var msg = utf8ToBytes(bytesToB64(keyBytes));
      var k = 256;
      var psLen = k - msg.length - 3;
      var em = new Array(k);
      em[0] = 0x00;
      em[1] = 0x02;
      for (var i = 0; i < psLen; i++) {
        em[2 + i] = 1 + Math.floor(Math.random() * 255);
      }
      em[2 + psLen] = 0x00;
      for (var m = 0; m < msg.length; m++) {
        em[3 + psLen + m] = msg[m];
      }

      var base = bytesToLimbs(em, 128);
      var cur = base.slice();
      for (var s = 0; s < 16; s++) cur = mulMod(cur, cur, PUB_N, 128);
      cur = mulMod(cur, base, PUB_N, 128);
      return bytesToB64(limbsToBytes(cur, 256));
    }

    function unwrapKey(encKeyB64) {
      if (unwrapCache[encKeyB64]) return unwrapCache[encKeyB64];
      var cBytes = b64ToBytes(encKeyB64);
      var c = bytesToLimbs(cBytes, 128);
      var cp = modLimbs(c.slice(), 128, PRIV_P, 64);
      var cq = modLimbs(c.slice(), 128, PRIV_Q, 64);
      var m1 = modPowLimbs(cp, PRIV_DP_HEX, PRIV_P, 64);
      var m2 = modPowLimbs(cq, PRIV_DQ_HEX, PRIV_Q, 64);
      var diff = new Array(64);
      var borrow = 0;
      for (var i = 0; i < 64; i++) {
        var d = m1[i] - m2[i] - borrow;
        if (d < 0) { d += 65536; borrow = 1; } else { borrow = 0; }
        diff[i] = d;
      }
      if (borrow) {
        var carry = 0;
        for (var j = 0; j < 64; j++) {
          var sum = diff[j] + PRIV_P[j] + carry;
          diff[j] = sum & 0xffff;
          carry = sum >>> 16;
        }
      }
      var h = mulMod(PRIV_QI, diff, PRIV_P, 64);
      var m = new Array(128);
      for (var z = 0; z < 128; z++) m[z] = z < 64 ? m2[z] : 0;
      for (var a = 0; a < 64; a++) {
        var ha = h[a];
        if (ha === 0) continue;
        var c2 = 0;
        for (var b = 0; b < 64; b++) {
          var t = m[a + b] + ha * PRIV_Q[b] + c2;
          m[a + b] = t & 0xffff;
          c2 = t >>> 16;
        }
        var pos = a + 64;
        while (c2 > 0 && pos < 128) {
          var t2 = m[pos] + c2;
          m[pos] = t2 & 0xffff;
          c2 = t2 >>> 16;
          pos++;
        }
      }
      var em = limbsToBytes(m, 256);
      var idx = 2;
      while (idx < 256 && em[idx] !== 0) idx++;
      idx++;
      var b64Str = bytesToUtf8(em.slice(idx));
      var resBytes = b64ToBytes(b64Str);
      unwrapCache[encKeyB64] = resBytes;
      return resBytes;
    }

    function getHeader(res, name) {
      if (!res) return "";
      var target = String(name || "").toLowerCase();
      var hdrs = res.headers || res.responseHeaders || res.headerFields || null;
      if (hdrs) {
        if (typeof hdrs.get === "function") {
          var v = hdrs.get(name) || hdrs.get(target);
          if (v) return String(v).trim();
        }
        for (var k in hdrs) {
          if (Object.prototype.hasOwnProperty.call(hdrs, k) && String(k).toLowerCase() === target) {
            var val = hdrs[k];
            if (Array.isArray(val)) return String(val[0] || "").trim();
            if (val !== undefined && val !== null) return String(val).trim();
          }
        }
      }
      return "";
    }

    function cleanPayload(payload) {
      var out = {};
      if (!payload) return out;
      for (var k in payload) {
        if (Object.prototype.hasOwnProperty.call(payload, k)) {
          var v = payload[k];
          if (v !== null && v !== undefined) out[k] = v;
        }
      }
      return out;
    }

    var FIXED_KEY_BYTES = utf8ToBytes(WEB_AES_KEY_STR);

    function webCall(path, payload) {
      var jsonStr = JSON.stringify(cleanPayload(payload));
      var encBody = aesEncrypt(jsonStr, FIXED_KEY_BYTES);
      var res = httpRequest(BASEURL + "/prod-web-api" + path, {
        method: "POST",
        headers: {
          "Accept": "application/json, text/plain, */*",
          "Content-Type": "application/json;charset=utf-8",
          "Content-Language": "vi_VN",
          "OS": "4",
          "canary": "v1",
          "version": "1.2.0",
          "encrypt-key": PRECOMPUTED_ENC_KEY_B64,
          "Origin": BASEURL,
          "Referer": BASEURL + "/vi",
          "User-Agent": "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Mobile Safari/537.36"
        },
        body: encBody
      });
      if (!res || !res.body) return null;
      var encKey = getHeader(res, "encrypt-key");
      if (!encKey) return null;
      var decText = aesDecrypt(String(res.body).trim(), unwrapKey(encKey));
      return JSON.parse(decText);
    }

    function appCall(path, payload, token) {
      var jsonStr = JSON.stringify(cleanPayload(payload));
      var encBody = aesEncrypt(jsonStr, FIXED_KEY_BYTES);
      var headers = {
        "User-Agent": "okhttp/4.9.3",
        "Content-Type": "application/json;charset=utf-8",
        "encrypt-key": PRECOMPUTED_ENC_KEY_B64,
        "timestamp": String(Date.now()),
        "content-language": "vi"
      };
      var useToken = token !== undefined ? token : appToken;
      if (useToken) {
        headers["Authorization"] = "Bearer " + useToken;
      }

      for (var i = 0; i < APP_HOSTS.length; i++) {
        try {
          var res = httpRequest(APP_HOSTS[i] + path, {
            method: "POST",
            headers: headers,
            body: encBody
          });
          if (!res || !res.body) continue;
          var encKey = getHeader(res, "encrypt-key");
          if (!encKey) continue;
          var decText = aesDecrypt(String(res.body).trim(), unwrapKey(encKey));
          var parsed = JSON.parse(decText);
          if (parsed && typeof parsed === "object") return parsed;
        } catch (errHost) {
          log("appCall host err [" + APP_HOSTS[i] + "]: " + errHost);
        }
      }
      return null;
    }

    function appLogin(forceNew) {
      if (!forceNew && appToken) return appToken;
      if (forceNew || !deviceCode) deviceCode = randomDeviceCode();
      var res = appCall("/auth/login", {
        deviceCode: deviceCode,
        deviceId: deviceCode,
        model: "Pixel 7",
        os: "Android",
        osVer: "13",
        appVer: "2.2.9",
        source: "visitor"
      }, "");
      var tok = res && res.data && res.data.token ? String(res.data.token).trim() : "";
      if (tok) {
        appToken = tok;
      }
      return appToken;
    }

    function cacheEpisodeId(shortPlayId, episodeNo, episodeId, isLock) {
      if (shortPlayId && episodeNo > 0 && episodeId) {
        var key = shortPlayId + ":" + episodeNo;
        episodeCache[key] = String(episodeId).trim();
        if (isLock === true || isLock === false) {
          episodeLockCache[key] = isLock;
        }
      }
    }

    function getDetailAndCacheEpisodes(shortPlayId) {
      var res = webCall("/web/v4/short_play/detail_info/cascade_label", {
        type: "episode",
        language: "vi_VN",
        shortPlayId: String(shortPlayId)
      });
      if (!res || res.code !== 200 || !res.data) return null;
      var list = res.data.videoEpisodeInfos || [];
      for (var i = 0; i < list.length; i++) {
        var ep = list[i] || {};
        var no = parseInt(ep.episodeNo, 10);
        var eid = String(ep.episodeId || "").trim();
        if (no > 0 && eid) {
          var key = shortPlayId + ":" + no;
          episodeCache[key] = eid;
          if (typeof ep.isLock === "boolean") {
            episodeLockCache[key] = ep.isLock;
          }
        }
      }
      return res.data;
    }

    function resolveEpisodeId(shortPlayId, episodeNo, givenEpisodeId) {
      if (givenEpisodeId && String(givenEpisodeId).trim().length >= 6) {
        episodeCache[shortPlayId + ":" + episodeNo] = String(givenEpisodeId).trim();
        return String(givenEpisodeId).trim();
      }
      var key = shortPlayId + ":" + episodeNo;
      if (episodeCache[key]) return episodeCache[key];
      return "";
    }

    function appEpisode(shortPlayId, episodeId, episodeNo, token) {
      return appCall("/video/shortPlay/base/episode/detail_info", {
        shortPlayId: String(shortPlayId),
        episodeId: String(episodeId),
        episodeType: 1,
        episodeNo: parseInt(episodeNo, 10),
        codec: null,
        playClarity: "1080p",
        shortPlayPriceTemplateStrategyId: null
      }, token);
    }

    function voucherOf(epRes, shortPlayId, episodeNo) {
      if (!epRes || !epRes.data || !Array.isArray(epRes.data.episodeList)) return null;
      var list = epRes.data.episodeList;
      var targetNo = parseInt(episodeNo, 10);
      var hitItem = null;
      for (var i = 0; i < list.length; i++) {
        var item = list[i] || {};
        var iNo = parseInt(item.episodeNo, 10);
        var iId = String(item.episodeId || "").trim();
        if (iNo > 0 && iId) {
          episodeCache[shortPlayId + ":" + iNo] = iId;
        }
        var v = String(item.playVoucher || "").trim();
        if (v && v.indexOf("http") === 0) {
          streamCache[shortPlayId + ":" + iNo] = {
            url: v,
            quality: String(item.playClarity || "1080p").trim(),
            subtitles: mapSubtitles(item.subtitleList)
          };
          if (iNo === targetNo) hitItem = item;
        }
      }
      return hitItem;
    }

    function appUnlock(shortPlayId, episodeId, episodeNo) {
      var tok = appLogin(false);
      for (var attempt = 1; attempt <= 2; attempt++) {
        if (!tok) tok = appLogin(true);
        if (!tok) return false;
        var res = appCall("/user/shortPlay/userBase/unlock_free_ad_episode", {
          shortPlayId: String(shortPlayId),
          shortPlayEpisodeId: String(episodeId),
          shortPlayEpisodeNo: parseInt(episodeNo, 10)
        }, tok);
        if (res && res.code === 200 && res.data === true) {
          return true;
        }
        deviceCode = randomDeviceCode();
        tok = appLogin(true);
      }
      return false;
    }

    function mapSubtitles(subtitleList) {
      var subs = [];
      if (!Array.isArray(subtitleList)) return subs;
      for (var i = 0; i < subtitleList.length; i++) {
        var s = subtitleList[i] || {};
        var sUrl = String(s.url || "").trim();
        if (!sUrl || sUrl.indexOf("http") !== 0) continue;
        var langCode = String(s.subtitleLanguage || "").trim();
        var label = "Vietsub";
        if (langCode === "vi_VN") label = "Tiếng Việt";
        else if (langCode === "en_US") label = "English";
        else if (langCode === "zh_CN" || langCode === "zh_TW") label = "中文";
        else if (langCode === "th_TH") label = "ไทย";
        else if (langCode === "id_ID") label = "Indonesia";
        else if (langCode) label = langCode;
        subs.push({
          lang: label,
          url: sUrl,
          mimeType: sUrl.split("?")[0].toLowerCase().endsWith(".srt") ? "application/x-subrip" : "text/vtt"
        });
      }
      return subs;
    }

    function resolveStream(shortPlayId, episodeNo, givenEpisodeId, lockFlag) {
      var epNo = parseInt(episodeNo, 10) || 1;
      var cacheKey = shortPlayId + ":" + epNo;
      if (streamCache[cacheKey]) {
        return streamCache[cacheKey];
      }

      var epId = resolveEpisodeId(shortPlayId, epNo, givenEpisodeId);
      var isKnownLocked = (lockFlag === "1" || lockFlag === true || episodeLockCache[cacheKey] === true);

      // 1. Nếu tập KHÔNG bị đánh dấu khóa (tập miễn phí hoặc chưa rõ), thử Web API trước (chỉ 1 request):
      if (!isKnownLocked) {
        var webEp = webCall("/web/v4/short_play/episode_info", {
          shortPlayId: String(shortPlayId),
          episodeNo: epNo
        });
        if (webEp && webEp.code === 200 && webEp.data) {
          if (webEp.data.episodeId) {
            epId = String(webEp.data.episodeId).trim();
            episodeCache[cacheKey] = epId;
          }
          var wVoucher = String(webEp.data.playVoucher || "").trim();
          if (wVoucher && wVoucher.indexOf("http") === 0) {
            var webStream = {
              url: wVoucher,
              quality: String(webEp.data.playClarity || "1080p").trim(),
              subtitles: mapSubtitles(webEp.data.subtitleList)
            };
            streamCache[cacheKey] = webStream;
            return webStream;
          }
        }
      }

      if (!epId) {
        var webEpFallback = webCall("/web/v4/short_play/episode_info", {
          shortPlayId: String(shortPlayId),
          episodeNo: epNo
        });
        if (webEpFallback && webEpFallback.code === 200 && webEpFallback.data && webEpFallback.data.episodeId) {
          epId = String(webEpFallback.data.episodeId).trim();
          episodeCache[cacheKey] = epId;
        }
      }

      if (!epId) {
        getDetailAndCacheEpisodes(shortPlayId);
        epId = episodeCache[cacheKey] || "";
      }

      // 2. Tập VIP bị khóa -> Mở khóa miễn phí qua App API (mở khóa thẳng rồi lấy playVoucher)
      var tok = appLogin(false);
      if (tok && epId) {
        appUnlock(shortPlayId, epId, epNo);
        var epRes = appEpisode(shortPlayId, epId, epNo, appToken || tok);
        var hit = voucherOf(epRes, shortPlayId, epNo);
        if (hit && hit.playVoucher) {
          return streamCache[cacheKey] || {
            url: String(hit.playVoucher).trim(),
            quality: String(hit.playClarity || "1080p").trim(),
            subtitles: mapSubtitles(hit.subtitleList)
          };
        }
      }

      return null;
    }

    return {
      webCall: webCall,
      cacheEpisodeId: cacheEpisodeId,
      getDetailAndCacheEpisodes: getDetailAndCacheEpisodes,
      resolveStream: resolveStream
    };
  })();

  function getMimeType(targetUrl) {
    if (!targetUrl) return "video/mp4";
    var cleanUrl = targetUrl.split("?")[0].toLowerCase();
    if (cleanUrl.endsWith(".m3u8")) return "application/x-mpegURL";
    if (cleanUrl.endsWith(".mpd")) return "application/dash+xml";
    if (cleanUrl.endsWith(".vtt")) return "text/vtt";
    if (cleanUrl.endsWith(".srt")) return "application/x-subrip";
    return "video/mp4";
  }

  function getStreamLink(epUrl) {
    var u = String(epUrl || "");
    var getP = function(p) {
      var m = u.match(new RegExp("[?&]" + p + "=([^&#]*)", "i"));
      return m ? m[1] : "";
    };
    var idvideo = getP("idvideo");
    if (!idvideo) {
      var mId = u.match(/(\d{17,20})(?:-ep-\d+)?(?:[/?#]|$)/i) || u.match(/(\d{7,})/);
      if (mId) idvideo = mId[1];
    }
    if (!idvideo) return "";
    var qs = "stream=1&idvideo=" + idvideo + "&ep=" + (getP("ep") || "1");
    var epid = getP("epid");
    var lock = getP("lock");
    var sv = getP("sv");
    var eq = getP("eq");
    if (epid) qs += "&epid=" + epid;
    if (lock) qs += "&lock=" + lock;
    if (sv) qs += "&sv=" + sv;
    if (eq) qs += "&eq=" + eq;
    return "https://example.com/?" + qs;
  }

  function parseDetailResponse(html, url) {
    log("parseEmbedResponse [url]: " + url);
    try {
      function getQueryParam(targetUrl, param) {
        var match = (targetUrl || "").match(new RegExp("[?&]" + param + "=([^&#]*)", "i"));
        return match ? decodeURIComponent(match[1]) : "";
      }

      var idvideo = getQueryParam(url, "idvideo");
      if (!idvideo) {
        var mId = (url || "").match(/(\d{17,20})(?:-ep-\d+)?(?:[/?#]|$)/i) || (url || "").match(/(\d{7,})/);
        if (mId) idvideo = mId[1];
      }
      var ep = getQueryParam(url, "ep") || "1";
      var epid = getQueryParam(url, "epid");
      var lockFlag = getQueryParam(url, "lock");
      var sv = getQueryParam(url, "sv") || "1";
      var eq = getQueryParam(url, "eq") || "1";

      var baseReferer = typeof BASEURL !== "undefined" ? BASEURL : "https://netshort.com";

      // Ưu tiên lấy trực tiếp từ NetShort App/Web API khi chọn Server 1 (hoặc dự phòng sang Server 1 nếu Server 2 lỗi)
      if (idvideo && String(sv) !== "2") {
        try {
          var directHit = NS_CORE.resolveStream(idvideo, ep, epid, lockFlag);
          if (directHit && directHit.url) {
            return JSON.stringify({
              url: directHit.url,
              mimeType: getMimeType(directHit.url),
              isEmbed: false,
              headers: {
                "User-Agent": "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Mobile Safari/537.36",
                "Referer": baseReferer + "/",
                "Origin": baseReferer
              },
              subtitles: directHit.subtitles || []
            });
          }
        } catch (nsErr) {
          log("NS_CORE.resolveStream lỗi, chuyển sang dự phòng: " + nsErr);
        }
      }

      // Dự phòng cuối cùng qua dramafren nếu App/Web API đều lỗi
      var backupUrl = "https://cdn-netshort.dramafren.org/index.php?action=resolve_watch&id=" + idvideo + "&ep=" + ep + "&lang=vi&sv=" + sv + "&eq=" + eq;
      var res = httpRequest(backupUrl, {
        method: "GET",
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
          "Referer": "https://netshort.dramafren.org",
          "Origin": "https://netshort.dramafren.org"
        }
      });

      if (res && res.isSuccessful && res.body) {
        var responseData = JSON.parse(res.body);
        var index = parseInt(eq, 10) || 1;
        var sortedQualities = (responseData.qualities || []).slice().sort(function (a, b) {
          var resA = parseInt(((a.quality || "").match(/(\d+)p/) || [0, 0])[1], 10);
          var resB = parseInt(((b.quality || "").match(/(\d+)p/) || [0, 0])[1], 10);
          return resB - resA;
        });

        var stream = "";
        if (sortedQualities.length > 0) {
          var targetIndex = Math.max(0, Math.min(index - 1, sortedQualities.length - 1));
          stream = sortedQualities[targetIndex].url;
        } else {
          stream = responseData.videoUrl || "";
        }

        var subtitle = (responseData.subtitles || []).map(function (sub) {
          var subUrl = typeof sub === "string" ? sub : sub.url;
          return {
            lang: sub.lang || sub.name || "Vietsub",
            url: subUrl,
            mimeType: "text/vtt"
          };
        });

        if (stream) {
          return JSON.stringify({
            url: stream,
            mimeType: getMimeType(stream),
            isEmbed: false,
            headers: {
              "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
              "Referer": baseReferer,
              "Origin": baseReferer
            },
            subtitles: subtitle
          });
        }
      }

      throw new Error("Không lấy được stream từ cả App API lẫn server dự phòng");
    } catch (e) {
      console.log("[Lỗi parseDetailResponse]", e);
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
    console.log("parseEmbedResponse dang xu ly: " + url);
    try {
      if (html && html.trim().indexOf("{") === 0) {
        var parsed = JSON.parse(html);
        if (parsed && parsed.url && (parsed.mimeType || parsed.subtitles)) {
          return html;
        }
      }
      return parseDetailResponse(html, url);
    } catch (e) {
      console.log("parseEmbedResponse[err]:\n " + e);
      return JSON.stringify({
        url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
        mimeType: "video/mp4",
        isEmbed: false,
        headers: {},
        subtitles: []
      });
    }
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
