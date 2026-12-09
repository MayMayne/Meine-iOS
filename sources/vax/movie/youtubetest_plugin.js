var iddomain = "youtube"
BASEURL = "https://vkey.vn/" + iddomain;
NEWDOMAIN = false;
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "youtubetest",
      "name": "Youtube [Embed Test]",
      "version": "2.5.0-beta",
      "author": "Alokillgtv",
      "info": "Bản thử nghiệm phát YouTube qua Embed Iframe trong movie.html",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/youtubetest.png",
      "isEnabled": true,
      "isAdult": false,
      "debug": false,
      "backgroundWebView": true,
      "adblock": false,
      "layoutType":"HORIZONTAL",
      "type": "VIDEO",
      "subtitleCat": false,
      "playerType": "embed"
    });
  }
  catch(e){
    // VERTICAL
    return JSON.stringify({
      "id": "loiapp",
      "name": "Plugin bị lỗi cài đặt",
      "version": "2.1",
      "info": "Plugin đang bị lỗi: \n" + e,
      "baseUrl": "http://vkey.vn/",
      "iconUrl": "https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/novahd.png",
      "isEnabled": true,
      "type": "MOVIE",
      "playerType": "exoplayer"
     });
  }
}
BASEURL = "https://youtube.alokillgtv02.workers.dev"
BASELINK = BASEURL;
// ===== HÀM MENU LIST BEGIN ======

function getHomeSections() {

      return JSON.stringify([
        {"slug": "/?filter=live","title": "Live","type": "HORIZONTAL"},
        {"slug": "https://example.com/?cate=true","title": "Chủ Đề","type": "Grid"},
          {"slug": "/?chart=trending&version=1","title": "Đang Thịnh Hành","type": "Grid"}
      ]);
  }
// Kết quả: "19/12/2025 - 18:00"
function catelist(){
  return `[
  {
    "id": "/?q=Phim%20H%C3%A0nh%20%C4%90%E1%BB%99ng&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimhanhdong.png",
    "title": "Phim Hành Động"
  },
  {
    "id": "/?q=Phim%20Kinh%20D%E1%BB%8B&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimkinhdi.png",
    "title": "Phim Kinh Dị"
  },
  {
    "id": "/?q=Phim%20Phi%C3%AAu%20L%C6%B0u&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimphieuluu.jpg",
    "title": "Phim Phiêu Lưu"
  },
  {
    "id": "/?q=Phim%20Trinh%20Th%C3%A1m&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimtrinhtham.png",
    "title": "Phim Trinh Thám"
  },
  {
    "id": "/?q=Phim%20Ho%E1%BA%A1t%20H%C3%ACnh&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimhoathinh.jpg",
    "title": "Phim Hoạt Hình"
  },
  {
    "id": "/?q=Phim%20Khoa%20H%E1%BB%8Dc%20Vi%E1%BB%85n%20T%C6%B0%E1%BB%9Fng&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimvientuong1.jpg",
    "title": "Phim Khoa Học Viễn Tưởng"
  },
  {
    "id": "/?q=Phim%20Vi%E1%BB%87t%20Nam&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimvietnam.jpg",
    "title": "Phim Việt Nam"
  },
  {
    "id": "/?q=Phim%20Trung%20Qu%E1%BB%91c&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimtrungquoc.jpg",
    "title": "Phim Trung Quốc"
  },
  {
    "id": "/?q=Phim%20H%C3%A0n%20Qu%E1%BB%91c&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimhanquoc.jpg",
    "title": "Phim Hàn Quốc"
  },
  {
    "id": "/?q=Phim%20Nh%E1%BA%ADt&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimnhat.jpg",
    "title": "Phim Nhật"
  },
  {
    "id": "/?q=Phim%20M%E1%BB%B9&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimmy.jpg",
    "title": "Phim Mỹ"
  },
  {
    "id": "/?q=Nh%E1%BA%A1c%20Rap&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/nhacrap.jpg",
    "title": "Nhạc Rap"
  },
  {
    "id": "/?q=Nh%E1%BA%A1c%20Tr%E1%BA%BB&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/nhactre.jpg",
    "title": "Nhạc Trẻ"
  },
  {
    "id": "/?q=Tin%20T%E1%BB%A9c&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/tintuc.jpg",
    "title": "Tin Tức"
  },
  {
    "id": "/?q=Nh%E1%BA%A1c%20Bolero&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/nhacbolero.jpg",
    "title": "Nhạc Bolero"
  },
  {
    "id": "/?q=Tom%20and%20Jerry&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/tomandjerry.jpg",
    "title": "Tom and Jerry"
  },
  {
    "id": "/?q=Doraemon%20HTV%203&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/doraemonhtv3.jpg",
    "title": "Doraemon HTV 3"
  },
  {
    "id": "/?q=Shin%20C%E1%BA%ADu%20B%C3%A9%20B%C3%BAt%20Ch%C3%AC&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/shincaubebutchi.jpg",
    "title": "Shin Cậu Bé Bút Chì"
  },
  {
    "id": "/?q=Nh%E1%BA%A1c%20Thi%E1%BA%BFu%20Nhi&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/nhacthieunhi.jpg",
    "title": "Nhạc Thiếu Nhi"
  },
  {
    "id": "/?q=Phim%20Ng%E1%BA%AFn&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/phimngan.jpg",
    "title": "Phim Ngắn"
  },
  {
    "id": "/?q=Truy%E1%BB%87n%20Ma&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/truyenma.jpg",
    "title": "Truyện Ma"
  },
  {
    "id": "/?q=Truy%E1%BB%87n%20Audio&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/truyenaudio.jpg",
    "title": "Truyện Audio"
  },
  {
    "id": "/?q=H%C3%A0i%20Paris%20By%20Night&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/haiparisbynight.jpg",
    "title": "Hài Paris By Night"
  },
  {
    "id": "/?q=C%C6%B0%E1%BB%9Di%20Xuy%C3%AAn%20Vi%E1%BB%87t&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/cuoixuyenviet.jpg",
    "title": "Cười Xuyên Việt"
  },
  {
    "id": "/?q=Th%E1%BB%83%20Thao&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/thethao.jpg",
    "title": "Thể Thao"
  },
  {
    "id": "/?q=Tin%20Th%E1%BA%BF%20Gi%E1%BB%9Bi&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/tinthegioi.jpg",
    "title": "Tin Thế Giới"
  },
  {
    "id": "/?q=Game%20Vi%E1%BB%87t%20Ho%C3%A1&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/gameviethoa.jpg",
    "title": "Game Việt Hoá"
  },
  {
    "id": "/?q=Tr%E1%BB%B1c%20Ti%E1%BA%BFp%20Game&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/tructiepgame.jpg",
    "title": "Trực Tiếp Game"
  },
  {
    "id": "/?q=Talk%20Show&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/talkshow.jpg",
    "title": "Talk Show"
  },
  {
    "id": "/?q=Show%20Truy%E1%BB%81n%20H%C3%ACnh&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/showtruyenhinh.jpg",
    "title": "Show Truyền Hình"
  },
  {
    "id": "/?q=%E1%BA%A8m%20Th%E1%BB%B1c&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/amthuc.jpg",
    "title": "Ẩm Thực"
  },
  {
    "id": "/?q=Du%20L%E1%BB%8Bch&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/dulich.jpg",
    "title": "Du Lịch"
  },
  {
    "id": "/?q=Live%20Show&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/liveshow.jpg",
    "title": "Live Show"
  },
  {
    "id": "/?id=@FAPtv2014&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/comnguoi1.jpg",
    "title": "Cơm Nguội"
  },
  {
    "id": "/?q=Karaoke%20Tone%20N%E1%BB%AF&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/karaoketonenu1.jpg",
    "title": "Karaoke Tone Nữ"
  },
  {
    "id": "/?q=Karaoke%20Tone%20Nam&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/karaoketonenam1.jpg",
    "title": "Karaoke Tone Name"
  },
  {
    "id": "/?q=Nhạc+Tiktok&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/nhactiktok1.jpg",
    "title": "Nhạc Tiktok"
  },
  {
    "id": "/?q=Review%20Phim&type=playlist",
    "img": "https://vaxplugin.alokillgtv.workers.dev/youtube/img/reviewphim1.jpg",
    "title": "Review Phim"
  }
]`
}
  // Hàm khởi tạo thẻ chủ đề
function getLISTmenu() {
  try {
    const list = JSON.parse(catelist());
    const formattedList = list.map(item => ({
      link: item.id,
      name: item.title
    }));
    
    return JSON.stringify(formattedList);
  } catch(e) {
    //log("getLISTmenu[err]:\n " + e);
    return `[
      {"link":"/","name":"Đang lỗi getLISTmenu()"}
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
            //console.log("slugfull:\n" + slug)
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
            } catch (e) { //log("getUrlList():\n" + e) 
            }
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
        
        return finalUrl
    } catch (e) {
        //log("getUrlList[err]:\n " + e);
        return BASEURL;
    }
}
 
function getUrlSearch(keyword, filtersJson) {
    var paramSearch = "/?q=";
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
                //log("getUrlList():\n" + e);
            }
        }

        var kw = (keyword || "").trim();
        var resultUrl = "";

        // ============================================================
        // 1. XỬ LÝ NẾU TỪ KHÓA LÀ MỘT LINK YOUTUBE FULL (URL)
        // ============================================================
        if (/^https?:\/\//i.test(kw) || kw.indexOf("youtube.com") > -1 || kw.indexOf("youtu.be") > -1) {
            
            // 1.1 Link chứa Playlist ID (Ví dụ: youtube.com/watch?v=...&list=PL12345 hoặc /playlist?list=PL12345)
            var playlistMatch = kw.match(/[?&]list=([^&]+)/);
            if (playlistMatch) {
                resultUrl = BASELINK + "/?id=" + encodeURIComponent(playlistMatch[1]) + "&page=" + page;
            } 
            // 1.2 Link Video (youtu.be, watch?v=, shorts/, embed/)
            else {
                var videoMatch = kw.match(/(?:youtu\.be\/|watch\?v=|shorts\/|embed\/)([a-zA-Z0-9_-]{11})/);
                if (videoMatch) {
                    resultUrl = BASELINK + paramSearch + videoMatch[1];
                }
                // 1.3 Link Kênh dạng Handle (youtube.com/@POPSAnime)
                else {
                    var handleMatch = kw.match(/\/@([^/?#&]+)/);
                    if (handleMatch) {
                        resultUrl = BASELINK + "/?id=" + encodeURIComponent("@" + handleMatch[1]) + "&page=" + page;
                    } 
                    // 1.4 Link Kênh dạng ID (youtube.com/channel/UC12345...)
                    else {
                        var channelMatch = kw.match(/\/channel\/(UC[a-zA-Z0-9_-]+)/);
                        if (channelMatch) {
                            resultUrl = BASELINK + "/?id=" + encodeURIComponent(channelMatch[1]) + "&page=" + page;
                        }
                    }
                }
            }
        }

        // ============================================================
        // 2. XỬ LÝ NẾU KHÔNG PHẢI LINK (TỪ KHÓA / ID TRỰC TIẾP)
        // ============================================================
        if (!resultUrl) {
            // 2.1 Mã Playlist trực tiếp (Bắt đầu bằng PL...)
            if (/^PL/i.test(kw)) {
                resultUrl = BASELINK + "/?id=" + encodeURIComponent(kw) + "&page=" + page;
            }
            // 2.2 Mã Kênh trực tiếp (@Name hoặc UC...)
            else if (kw.indexOf("@") === 0 || /^UC/i.test(kw)) {
                resultUrl = BASELINK + "/?id=" + encodeURIComponent(kw) + "&page=" + page;
            }
            // 2.3 Cú pháp tìm kiếm Playlist (Ví dụ: conan@playlist)
            else if (kw.toLowerCase().indexOf("@playlist") > -1) {
                var cleanKeyword = kw.replace(/@playlist/gi, "").trim();
                resultUrl = BASELINK + paramSearch + encodeURIComponent(cleanKeyword) + "&type=playlist&page=" + page;
            } 
            // 2.4 Tìm kiếm Video thông thường theo từ khóa
            else {
                resultUrl = BASELINK + paramSearch + encodeURIComponent(kw) + "&page=" + page;
            }
        }

        // Làm sạch các dấu slash dư thừa (trừ https://)
        var finalUrl = resultUrl.replace(/([^:]\/)\/+/g, "$1");

       // log("getUrlSearch[url]: \n" + finalUrl);
        return finalUrl;

    } catch (e) {
       // log("getUrlSearch[err]:\n " + e);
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
function formatYouTubeDate(isoString) {
  if (!isoString) return "";
  
  const date = new Date(isoString);
  
  // Lấy thời gian theo giờ địa phương (Việt Nam)
  const day = String(date.getDate()).padStart(2, '0');
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const year = date.getFullYear();
  
  const hours = String(date.getHours()).padStart(2, '0');
  const minutes = String(date.getMinutes()).padStart(2, '0');

  // Định dạng: DD/MM/YYYY - HH:mm
  return `${day}/${month}/${year} - ${hours}:${minutes}`;
}

// Ví dụ chạy thử:





function parseListResponse(html, url) {
   // console.log("url\n:" + url);
    try {
        var items = [];

        if (url.indexOf("cate=true") > -1) {
            // https://vaxplugin.alokillgtv.workers.dev/youtube/cate.json?debug=9780752
            var rawjs = catelist();
            var $data = JSON.parse(rawjs);
            $data.forEach(function(item) {
                items.push({
                    "id": item.id,
                    "title": item.title,
                    "quality": "",
                    "episode_current": "Playlist",
                    "posterUrl": item.img,
                    "backdropUrl": item.img,
                    isFolder: true,
                    "year": "",
                    "lang": ""
                });
            })
            // console.log(JSON.stringify(items))
            var result = JSON.stringify({
                "items": items,
                "datasend": datasend,
                "pagination": {
                    "currentPage": 1,
                    "totalPages": 1
                }
            });

            //console.log("Return List:\n" + result);
            return result
        } else {




            // Parse dữ liệu JSON nhận được từ Cloudflare Worker
            var responseData = JSON.parse(html);
            var datasend = BASE64.encode(html);
            // Lấy mảng dữ liệu (hỗ trợ cả dạng responseData.data hoặc responseData trực tiếp là mảng)
            var listData = responseData.data || responseData;
            var cache = responseData.cache_info;
            //console.log(JSON.stringify(cache))
            if (!Array.isArray(listData)) {
                listData = [];
            }





            listData.forEach(function(item) {
                // Check nếu item là Playlist
                var isPlaylist = item.type === "youtube#playlist" || item.playlistId || (item.url && item.url.indexOf("playlist") > -1);

                var id = "";
                var title = item.title || "Chưa có tiêu đề";
                //console.log(title);

                // =========================================================
                // SỬA LỖI LẤY THUMBNAIL (Bảo vệ chống crash khi maxres = undefined)
                // =========================================================
                var thumbs = item.thumbnails || {};
                var poster = (thumbs.maxres && thumbs.maxres.url) ||
                    (thumbs.high && thumbs.high.url) ||
                    (thumbs.medium && thumbs.medium.url) ||
                    (thumbs.default && thumbs.default.url) ||
                    "";

                var background = poster;
                var quality = "";
                var episode_current = "";
                var year = "";
                var lang = item.duration || "";

                if (isPlaylist) {
                    // 1. XỬ LÝ PLAYLIST
                    quality = "HD";
                    episode_current = item.itemCount ? item.itemCount + " Tập" : "Danh sách";

                    var playlistId = item.playlistId || item.id;
                    if (playlistId) {
                        var listplay = "https://youtube.alokillgtv02.workers.dev/?id=" + playlistId + "&type=playlist"
                        id = "https://youtube.alokillgtv02.workers.dev/#id=" + playlistId + "&type=playlist&listcat=true&fetch=all&original=" + encodeURI(listplay);
                    } else if (item.url) {
                        id = item.url;
                    }
                    lang = "Ngày Đăng: " + formatYouTubeDate(item.publishedAt) || "";
                } else {
                    // 2. XỬ LÝ VIDEO ĐƠN LẺ
                    quality = "HD";
                    episode_current = item.duration || "Full";
                    lang = "Ngày Đăng: " + formatYouTubeDate(item.publishedAt) || "";
                    var videoId = item.videoId || item.id;
                    if (videoId) {
                        id = "https://youtube.alokillgtv02.workers.dev/#id=" + videoId + "&original=" + encodeURI(url);
                    } else if (item.url) {
                        id = item.url;
                    }
                }

                // Push item vào danh sách
                if (title) {
                    items.push({
                        "id": id,
                        "title": title,
                        "quality": quality,
                        "episode_current": episode_current,
                        "posterUrl": poster,
                        "backdropUrl": background,
                        "year": year,
                        "lang": lang
                    });
                }

            });


            var result = JSON.stringify({
                "items": items,
                "datasend": datasend,
                "pagination": {
                    "currentPage": 1,
                    "totalPages": 9999
                }
            });

            //console.log("Return List:\n" + result);
            return result;
        }
    } catch (e) {
      //  console.log("parseListResponse[err]:\n " + e);
        return JSON.stringify({
            "items": [{
                "id": url || "error_url",
                "title": "Lỗi parse dữ liệu: " + e.message,
                "quality": "ERR",
                "episode_current": "0/0",
                "posterUrl": "",
                "backdropUrl": "",
                "year": "",
                "lang": ""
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
function parseMovieDetail(html, url, datasend) {
  //  log("parseMovieDetail[url]: \n" + url);
  //  log("parseMovieDetail[raw]: \n" + html);
  //  log("Datasend:\n" + datasend)
    try {        
        // === BƯỚC 2: TRÍCH XUẤT THÔNG TIN PHIM ===  
        var id = url;
        var posterUrl = "/1.png";
        var backdropUrl = "/1.png";
        var title = "Title";
        var originName = title;
        var description = "description";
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
            id: "link-page",
            name: "Tập-test",
            slug: "tap-1"
        })
        servers.push({
            name: "Server",
            episodes: [{
                id: "link-page",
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
            extra: extra || "",
            datasend: datasend
        });
    //  console.log("Return Movie:\n" + $return)
      return $return
    } catch (e) {
     //   log("parseMovieDetail[err]:\n " + e);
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

function parseDetailResponse(html, url, datasend) {
    console.log("parseDetailResponse: " + url);
    try {
        url = url.replace("#id", "?id");
        var idvd = getparam(url, "id");
// Lấy URL gốc đầy đủ (đã đổi # thành ?), cắt bỏ phần &original=... vì native không cần
// 👈 Lấy đúng URL gốc (không bị cắt ở & đầu tiên)
        var listUrl = "";
        var origIdx = url.indexOf("&original=");
        if (origIdx > -1) {
            listUrl = url.substring(origIdx + 10);
            try { listUrl = decodeURIComponent(listUrl); } catch(e) {}
        }
        var embedUrl = "https://www.youtube-nocookie.com/embed/" + idvd + "?autoplay=1&enablejsapi=1&controls=0&rel=0&iv_load_policy=3&playsinline=1";

        return JSON.stringify({
            url: embedUrl,
            mimeType: "text/html",
            isEmbed: true,
            autoClick: false,
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Referer": "https://www.youtube-nocookie.com/",
                "Origin": "https://www.youtube-nocookie.com",
                "Custom-Js": `(function(){
                  if (window.__VAX_YT_ROUTER__) return;
                  window.__VAX_YT_ROUTER__ = true;
                  var s = document.createElement("script");
                  s.src = "https://vaxplugin.alokillgtv02.workers.dev/tvtest/custom_router.js?t=" + Date.now();
                  (document.head || document.documentElement).appendChild(s);
                })();`
            },
            subtitles: [{ lang: "", url: "" }]
        });
    } catch (e) {
        console.log("parseDetailResponse[err]: " + e);
        return JSON.stringify({
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4",
            mimeType: "video/mp4",
            isEmbed: false, headers: {}, subtitles: []
        });
    }
}


function getCustomJS() {
    var jsUrl = `https://vaxplugin.alokillgtv.workers.dev/youtube/custom.js?time=${Date.now()}`;
  //  jsUrl = `http://localhost:8158/custom_test.js?time=${Date.now()}`;
 //   console.log("Script Get:\n" + jsUrl)
    try {
        // 2. Fetch nội dung file JS
        const jsResponse = httpRequest(jsUrl, { method: "GET" });
        let rawCode = "";

        if (jsResponse && jsResponse.isSuccessful) {
            rawCode = jsResponse.body;
        } else {
            console.error("Không thể lấy dữ liệu từ URL JS:", jsUrl);
            return function runJS() { return ""; };
        }

        // 3. ESCAPE CODE: Xử lý triệt để dấu ` và ${} để không bị lỗi cú pháp khi đặt vào template literal
        const escapedCode = rawCode
            .replace(/\\n/g, '\\\\n')   // Escape dấu gạch chéo ngược
            .replace(/\\b/g, '\\\\b')   // Escape dấu gạch chéo ngược
            .replace(/\\r/g, '\\\\r')   // Escape dấu gạch chéo ngược
            .replace(/\\s/g, '\\\\s')   // Escape dấu gạch chéo ngược   // Escape dấu gạch chéo ngược
            .replace(/`/g, '\`')      // Escape dấu backtick `
            .replace(/\${/g, '\\${');  // Escape cú pháp ${

        // 4. Khởi tạo hàm runJS() trả về mã script hoàn chỉnh

        return escapedCode

    } catch (err) {
        console.error("Lỗi trong quá trình xử lý JS:", err);
        return function runJS() { return ""; };
    }
}









  function parseEmbedResponse(html, url) {
  //  log("parseEmbedResponse [url]: " + url); //console.log("parseEmbedResponse [Raw]: " + html);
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
    //  console.log("Return Embed:\n" + $return)
      return $return
    } catch (e) {
   //   console.log("[Lỗi parseEmbedResponse]", e);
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
        //  log("getUrlDetail[url]: \n" + detailUrl);
          return detailUrl;
      } catch (e) {
       //   log("getUrlDetail[err]:\n " + e);
          return "";
      }
  }
  function getUrlCategories() { 
      try {
     //     log("getUrlCategories[url]: \n" + BASEURL);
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

