var iddomain = "youtube"
BASEURL = "https://vkey.vn/" + iddomain;
NEWDOMAIN = false;
// https://raw.githubusercontent.com/alokillgtv03/vaxplugins/main/img/phimchill.ico
function getManifest() {
  try{
    return JSON.stringify({
      "id": "youtube",
      "name": "YouTube",
      "version": "6.2",
      "author": "Alokillgtv",
      "info": "YouTube VIP: HLS native 1080p; video tách track được ghép bằng DASH native (ExoPlayer).",
      "baseUrl": BASEURL,
      "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/youtube.png",
      "isEnabled": true,
      "isAdult": false,
      "debug": true,
      "backgroundWebView": false,
      "sniffer": true,
      "adblock": false,
      "layoutType":"HORIZONTAL",
      "type": "VIDEO",
      "subtitleCat": false,
      "playerType": "auto"
    });
  }
  catch(e){
    // VERTICAL
    return JSON.stringify({
      "id": "youtubevip",
      "name": "YouTube VIP - lỗi cài đặt",
      "version": "1.1.3",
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
            var fullUrl = String(slug);
            if (filtersJson) {
                try {
                    var fullFilters = JSON.parse(filtersJson
                        .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                        .replace(/:,/g, ':'));
                    var fullPage = parseInt(fullFilters.page, 10) || 1;
                    if (fullPage > 0 && /[?&]page=\d+/i.test(fullUrl)) {
                        fullUrl = fullUrl.replace(/([?&]page=)\d+/i, '$1' + fullPage);
                    }
                } catch (eFull) {}
            }
            return fullUrl;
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
        var cleanPath = String(path || "").trim();
        if (!cleanPath || cleanPath === "/" || /^\/?the-loai\/youtube$/i.test(cleanPath) || /^youtube$/i.test(cleanPath)) {
            cleanPath = "/?chart=trending&version=1";
        } else if (cleanPath.indexOf("?") === -1) {
            var catSlug = cleanPath.replace(/^\/?the-loai\//i, "").replace(/-/g, " ").trim();
            cleanPath = catSlug ? ("/?q=" + encodeURIComponent(catSlug) + "&type=playlist") : "/?chart=trending&version=1";
        }
        var resultUrl = BASELINK;
        if (cleanPath) {
            resultUrl += (cleanPath.indexOf("/") === 0 ? "" : "/") + cleanPath;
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
        return BASEURL + "/?chart=trending&version=1";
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





// ===== YOUTUBE VIP: NATIVE RESOLVER =====
var YTVIP_CACHE = {};
var YTVIP_META = {};
var YTVIP_URL2ID = {};

function ytvipLog(msg) {
    try { console.log("[YoutubeVip] " + msg); } catch (e) {}
}

function ytvipHttp(url, opts) {
    try {
        if (typeof httpRequest === "function") return httpRequest(url, opts || {});
    } catch (e) {
        ytvipLog("http err: " + (e && e.message ? e.message : e));
    }
    return null;
}

function ytvipParam(url, name) {
    try {
        var m = String(url || "").match(new RegExp("[?&]" + name + "=([^&#]+)"));
        return m ? decodeURIComponent(m[1]) : "";
    } catch (e) { return ""; }
}

function ytvipVideoId(s) {
    s = String(s || "");
    /* Hỗ trợ id dạng worker hash: .../#id=VIDEOID&original=... (tab thịnh hành) */
    s = s.replace('#id=', '?id=');
    var m = s.match(/(?:youtu\.be\/|watch\?v=|shorts\/|embed\/|live\/|native:|web:|ytvip:video:)([A-Za-z0-9_-]{11})/i);
    if (m) return m[1];
    m = s.match(/[?&#](?:videoId|id)=([A-Za-z0-9_-]{11})(?:[&#]|$)/i);
    if (m) return m[1];
    m = s.match(/^([A-Za-z0-9_-]{11})$/);
    return m ? m[1] : "";
}

function ytvipTrim(s, n) {
    s = String(s || "").trim();
    return s.length > n ? s.slice(0, n - 1) + "..." : s;
}

function ytvipPoster(thumbs, id) {
    try {
        if (thumbs) {
            var keys = ["maxres", "standard", "high", "medium", "default"];
            for (var i = 0; i < keys.length; i++) {
                var t = thumbs[keys[i]];
                if (t && t.url) return t.url;
            }
        }
    } catch (e) {}
    return id ? "https://i.ytimg.com/vi/" + id + "/hqdefault.jpg" : "";
}

function ytvipDecodeDatasend(value) {
    var text = String(value || "");
    if (!text) return "";

    try {
        if (typeof BASE64 !== "undefined" && BASE64.decode) {
            return String(BASE64.decode(text) || "");
        }
    } catch (e) {
        ytvipLog("datasend decode error: " + (e && e.message ? e.message : e));
    }

    return "";
}

function ytvipYear(iso) {
    var m = String(iso || "").match(/^(\d{4})/);
    return m ? m[1] : "";
}

var YTVIP_VISIONOS = {
    id: "visionos",
    key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8",
    version: "1.02",
    nameId: "101",
    ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
    client: {
        clientName: "VISIONOS",
        clientVersion: "1.02",
        deviceMake: "Apple",
        deviceModel: "RealityDevice17,1",
        osName: "visionOS",
        osVersion: "26.5.23O471",
        hl: "vi",
        gl: "VN",
        utcOffsetMinutes: 420
    }
};

var YTVIP_CLIENTS = [
    {
        id: "ios",
        key: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
        version: "20.10.4",
        nameId: "5",
        ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_1 like Mac OS X;)",
        client: {
            clientName: "IOS",
            clientVersion: "20.10.4",
            deviceMake: "Apple",
            deviceModel: "iPhone16,2",
            osName: "iPhone",
            osVersion: "18.3.1.22D72",
            hl: "vi",
            gl: "VN"
        }
    },
    {
        id: "android",
        key: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w",
        version: "20.10.38",
        nameId: "3",
        ua: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
        client: {
            clientName: "ANDROID",
            clientVersion: "20.10.38",
            androidSdkVersion: 34,
            hl: "vi",
            gl: "VN"
        }
    },
    {
        id: "android_20_09",
        key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8",
        version: "20.09.36",
        nameId: "3",
        ua: "com.google.android.youtube/20.09.36 (Linux; U; Android 11) gzip",
        client: {
            clientName: "ANDROID",
            clientVersion: "20.09.36",
            androidSdkVersion: 30,
            hl: "vi",
            gl: "VN"
        }
    }
];

function ytvipFetchVisitorData(videoId) {
    try {
        var response = ytvipHttp("https://www.youtube.com/watch?v=" + encodeURIComponent(videoId), {
            method: "GET",
            headers: {
                "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36",
                "Accept-Language": "en-US,en;q=0.9"
            }
        });
        var body = response && response.body ? String(response.body) : "";
        var match = body.match(/"visitorData":"([^"]+)/);
        return match ? match[1] : "";
    } catch (e) {
        ytvipLog("visitorData err: " + (e && e.message ? e.message : e));
        return "";
    }
}

function ytvipB64Url(str) {
    try {
        return BASE64.encode(str).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
    } catch (e) { return ""; }
}

function ytvipViaLocal(playerUrl, headers, body) {
    try {
        if (typeof httpRequest !== "function") return null;
        var payload = {
            url: playerUrl,
            method: "POST",
            headers: headers || {},
            body: body || null,
            sessionId: "vaxpl_youtubevip",
            via: "direct"
        };
        var d = ytvipB64Url(JSON.stringify(payload));
        if (!d) return null;
        var res = httpRequest("https://vax.local/p?d=" + d, { method: "GET" });
        if (!res) return null;
        var ok = res.isSuccessful === true || res.isSuccess === true;
        if (!ok && res.status) {
            var st = parseInt(res.status, 10) || 0;
            if (st >= 200 && st < 300) ok = true;
        }
        if (!ok) return null;
        var txt = String(res.body || "").replace(/^\uFEFF/, "");
        try {
            var wrap = JSON.parse(txt);
            if (wrap && typeof wrap.data === "string") txt = wrap.data;
            else if (wrap && typeof wrap.body === "string") txt = wrap.body;
            else if (wrap && wrap.data && typeof wrap.data === "object") txt = JSON.stringify(wrap.data);
        } catch (e) {}
        if (!txt || txt.charAt(0) !== "{") return null;
        return JSON.parse(txt);
    } catch (e) {
        ytvipLog("local player err: " + (e && e.message ? e.message : e));
        return null;
    }
}

function ytvipPlayer(c, videoId, visitorData) {
    var body = JSON.stringify({
        context: { client: c.client },
        videoId: videoId,
        contentCheckOk: true,
        racyCheckOk: true
    });
    var playerUrl = "https://www.youtube.com/youtubei/v1/player?key=" + c.key + "&prettyPrint=false";
    var playerHeaders = {
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": c.ua,
        "X-YouTube-Client-Name": c.nameId,
        "X-YouTube-Client-Version": c.version,
        "Origin": "https://www.youtube.com",
        "Referer": "https://www.youtube.com/",
        "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8"
    };
    if (visitorData) {
        playerHeaders["X-Goog-Visitor-Id"] = visitorData;
    }
    var localData = ytvipViaLocal(playerUrl, playerHeaders, body);
    if (localData && localData.streamingData) {
        ytvipLog("player " + c.id + " via vax.local");
        return localData;
    }
    var res = ytvipHttp(playerUrl, { method: "POST", headers: playerHeaders, body: body });
    if (!res) return null;
    var ok = res.isSuccessful === true || res.isSuccess === true;
    if (!ok && res.status) {
        var st = parseInt(res.status, 10) || 0;
        if (st >= 200 && st < 300) ok = true;
    }
    if (!ok) {
        ytvipLog(c.id + " player status=" + (res.status || "?"));
        return null;
    }
    try {
        return JSON.parse(String(res.body || "").replace(/^\uFEFF/, ""));
    } catch (e) {
        ytvipLog(c.id + " player json err");
        return null;
    }
}

function ytvipQuery(obj) {
    var parts = [];
    for (var k in obj) {
        if (Object.prototype.hasOwnProperty.call(obj, k)) {
            parts.push(k + "=" + encodeURIComponent(String(obj[k] == null ? "" : obj[k])));
        }
    }
    return parts.join("&");
}

function ytvipInitRange(f) {
    if (!f || !f.initRange) return "";
    var a = f.initRange.start, b = f.initRange.end;
    if (a == null || b == null) return "";
    return String(a) + "-" + String(b);
}

function ytvipCodecRank(mime) {
    var m = String(mime || "").toLowerCase();
    if (m.indexOf("avc1") > -1) return 0;
    if (m.indexOf("hvc1") > -1 || m.indexOf("hev1") > -1) return 1;
    if (m.indexOf("av01") > -1) return 2;
    if (m.indexOf("vp9") > -1 || m.indexOf("vp09") > -1) return 3;
    return 4;
}

function ytvipXmlEsc(v) {
    return String(v == null ? "" : v).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function ytvipCodecOf(mime) {
    var m = String(mime || "").match(/codecs="([^"]+)"/i);
    return m ? m[1] : "";
}

function ytvipRangeOf(r) {
    if (!r || r.start == null || r.end == null) return "";
    return String(r.start) + "-" + String(r.end);
}

function ytvipBuildVideoAdaptationSet(mimeType, list, maxCount) {
    if (!list || !list.length) return "";
    var reps = [];
    var seenH = {};
    for (var i = 0; i < list.length && reps.length < (maxCount || 4); i++) {
        var vf = list[i];
        var vi = ytvipRangeOf(vf.initRange), vx = ytvipRangeOf(vf.indexRange);
        if (!vi || !vx) continue;
        var hk = String(vf.height || 0);
        if (seenH[hk]) continue;
        seenH[hk] = true;
        var vcodec = ytvipCodecOf(vf.mimeType);
        var vband = parseInt(vf.averageBitrate || vf.bitrate, 10) || 0;
        var fpsAttr = vf.fps ? (' frameRate="' + ytvipXmlEsc(vf.fps) + '"') : '';
        reps.push(
            '<Representation id="v_' + ytvipXmlEsc(vf.itag || i) + '" bandwidth="' + vband + '" width="' + (vf.width || 0) + '" height="' + (vf.height || 0) + '"' + fpsAttr + ' codecs="' + ytvipXmlEsc(vcodec) + '">' +
            '<BaseURL>' + ytvipXmlEsc(vf.url) + '</BaseURL>' +
            '<SegmentBase indexRange="' + vx + '"><Initialization range="' + vi + '"/></SegmentBase>' +
            '</Representation>'
        );
    }
    if (!reps.length) return "";
    return '<AdaptationSet mimeType="' + ytvipXmlEsc(mimeType) + '" segmentAlignment="true" subsegmentAlignment="true" startWithSAP="1" subsegmentStartsWithSAP="1">' +
        reps.join("") +
        '</AdaptationSet>';
}

function ytvipDashUrl(mp4Videos, webmVideos, a, durStr) {
    try {
        var ai = ytvipRangeOf(a.initRange), ax = ytvipRangeOf(a.indexRange);
        if (!ai || !ax) return "";
        // Đặt VP9 (2K/4K/1080p) và MP4 (avc1 1080p..360p) vào các AdaptationSet riêng theo container
        var webmSet = ytvipBuildVideoAdaptationSet("video/webm", webmVideos, 4);
        var mp4Set = ytvipBuildVideoAdaptationSet("video/mp4", mp4Videos, 4);
        if (!webmSet && !mp4Set) return "";
        var acodec = ytvipCodecOf(a.mimeType);
        var aband = parseInt(a.averageBitrate || a.bitrate, 10) || 0;
        var asr = a.audioSampleRate || a.audioSamplingRate || "";
        var mpd = '<?xml version="1.0" encoding="UTF-8"?>' +
            '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" mediaPresentationDuration="PT' + durStr + 'S" minBufferTime="PT1.5S" profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">' +
            '<Period>' +
            webmSet +
            mp4Set +
            '<AdaptationSet mimeType="audio/mp4" segmentAlignment="true" subsegmentAlignment="true" startWithSAP="1" subsegmentStartsWithSAP="1">' +
            '<Representation id="a_' + ytvipXmlEsc(a.itag || 0) + '" bandwidth="' + aband + '" codecs="' + ytvipXmlEsc(acodec) + '"' + (asr ? (' audioSamplingRate="' + ytvipXmlEsc(asr) + '"') : '') + '>' +
            '<BaseURL>' + ytvipXmlEsc(a.url) + '</BaseURL>' +
            '<SegmentBase indexRange="' + ax + '"><Initialization range="' + ai + '"/></SegmentBase>' +
            '</Representation></AdaptationSet>' +
            '</Period></MPD>';
        return "data:application/dash+xml;base64," + BASE64.encode(mpd).replace(/\s+/g, "");
    } catch (e) {
        ytvipLog("dash build err: " + (e && e.message ? e.message : e));
        return "";
    }
}

function ytvipSortVideos(arr, preferResolutionFirst) {
    arr.sort(function (a, b) {
        if (preferResolutionFirst) {
            var ha = parseInt(a.height, 10) || 0, hb = parseInt(b.height, 10) || 0;
            if (hb !== ha) return hb - ha;
            var ca = ytvipCodecRank(a.mimeType), cb = ytvipCodecRank(b.mimeType);
            if (ca !== cb) return ca - cb;
            return (parseInt(b.bitrate, 10) || 0) - (parseInt(a.bitrate, 10) || 0);
        }
        var ca2 = ytvipCodecRank(a.mimeType), cb2 = ytvipCodecRank(b.mimeType);
        if (ca2 !== cb2) return ca2 - cb2;
        var ha2 = parseInt(a.height, 10) || 0, hb2 = parseInt(b.height, 10) || 0;
        if (hb2 !== ha2) return hb2 - ha2;
        return (parseInt(b.bitrate, 10) || 0) - (parseInt(a.bitrate, 10) || 0);
    });
}

function ytvipBuildAdaptive(sd, c) {
    var mp4Videos = [], webmVideos = [], audios = [];
    var list = sd.adaptiveFormats || [];
    for (var i = 0; i < list.length; i++) {
        var f = list[i];
        if (!f || !f.url) continue;
        var mime = String(f.mimeType || "");
        if (!ytvipInitRange(f)) continue;
        if (mime.indexOf("video/mp4") === 0) mp4Videos.push(f);
        else if (mime.indexOf("video/webm") === 0 && /vp9|vp09/i.test(mime)) webmVideos.push(f);
        else if (mime.indexOf("audio/mp4") === 0) audios.push(f);
    }
    if ((!mp4Videos.length && !webmVideos.length) || !audios.length) return null;

    ytvipSortVideos(webmVideos, true);
    var hasVp9High = webmVideos.some(function (f) { return (parseInt(f.height, 10) || 0) >= 1440; });
    // Nếu đã có VP9 2K/4K phần cứng phổ biến -> ưu tiên avc1 trong mp4 để tránh máy thiếu phần cứng AV1 bị giật
    ytvipSortVideos(mp4Videos, !hasVp9High);
    audios.sort(function (a, b) {
        var ma = /mp4a/i.test(a.mimeType || "") ? 0 : 1;
        var mb = /mp4a/i.test(b.mimeType || "") ? 0 : 1;
        if (ma !== mb) return ma - mb;
        return (parseInt(b.bitrate, 10) || 0) - (parseInt(a.bitrate, 10) || 0);
    });

    var topV = webmVideos[0] || mp4Videos[0];
    var vFallback = mp4Videos[0] || webmVideos[0];
    var a = audios[0];
    var durMs = parseInt(topV.approxDurationMs, 10) || parseInt(a.approxDurationMs, 10) || 0;
    if (!durMs || !topV.contentLength || !a.contentLength) return null;
    var durStr = (durMs / 1000).toFixed(3);
    var vhost = "";
    try { vhost = (new URL(topV.url)).hostname; } catch (e) {}
    var streamHeaders = {
        "User-Agent": c.ua,
        "Referer": vhost ? ("https://" + vhost + "/") : "https://www.youtube.com/",
        "Origin": vhost ? ("https://" + vhost) : "https://www.youtube.com"
    };
    var dash = ytvipDashUrl(mp4Videos, webmVideos, a, durStr);
    ytvipLog("adaptive " + (topV.width || 0) + "x" + (topV.height || 0) + " dash=" + (dash ? "yes" : "no"));
    if (dash) {
        return {
            url: dash,
            mimeType: "application/dash+xml",
            isEmbed: false,
            kind: "dash",
            headers: streamHeaders,
            width: topV.width || 0,
            height: topV.height || 0
        };
    }
    var local = "https://vax.local/hls/master?" + ytvipQuery({
        v: vFallback.url,
        a: a.url,
        d: durMs,
        w: vFallback.width || 0,
        h: vFallback.height || 0,
        vsz: vFallback.contentLength || "",
        vinit: ytvipInitRange(vFallback),
        asz: a.contentLength || "",
        ainit: ytvipInitRange(a)
    });
    return {
        url: local,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        kind: "adaptive",
        headers: streamHeaders,
        width: vFallback.width || 0,
        height: vFallback.height || 0
    };
}

function ytvipPickProgressive(sd, c) {
    if (!sd) return null;
    var formats = sd.formats || [];
    var best = null, bestScore = -1;
    for (var i = 0; i < formats.length; i++) {
        var f = formats[i];
        if (!f || !f.url) continue;
        var mime = String(f.mimeType || "");
        var hasAudio = !!(f.audioQuality || f.audioChannels || /mp4a|opus/i.test(mime) || f.itag === 18 || f.itag === 22);
        if (!hasAudio) continue;
        var height = parseInt(f.height, 10) || parseInt(String(f.qualityLabel || ""), 10) || 0;
        var score = height * 1000000 + (parseInt(f.averageBitrate || f.bitrate, 10) || 0);
        if (score > bestScore) { bestScore = score; best = f; }
    }
    if (!best) return null;
    var phost = "";
    try {
        var phMatch = best.url.match(/^https?:\/\/([^\/?#]+)/i);
        if (phMatch) phost = phMatch[1];
    } catch (ePh) {}
    return {
        url: best.url,
        mimeType: String(best.mimeType || "video/mp4").split(";")[0],
        isEmbed: false,
        sniffer: true,
        headers: {
            "User-Agent": c.ua,
            "Referer": phost ? ("https://" + phost + "/") : "https://www.youtube.com/",
            "Origin": phost ? ("https://" + phost) : "https://www.youtube.com"
        },
        kind: "progressive"
    };
}

var YTVIP_MWEB_UA = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36";

function ytvipBuildPotSnifferJs(videoId, fallbackStream) {
    var fbUrl = (fallbackStream && fallbackStream.url) ? String(fallbackStream.url) : "";
    var fbHeaders = (fallbackStream && fallbackStream.headers) ? fallbackStream.headers : {};
    return "(function(){" +
        "if(window!==window.top)return;" +
        "if(window.__vaxYtBoot)return;window.__vaxYtBoot=true;" +
        "var VID=" + JSON.stringify(String(videoId || "")) + ";" +
        "var FB_URL=" + JSON.stringify(fbUrl) + ";" +
        "var FB_HDR=" + JSON.stringify(fbHeaders) + ";" +
        "var t0=Date.now(),tReady=0;" +
        "var sent=false,pot='',pendingPr=null,triggered=false;" +
        "function logP(m){try{console.log('[VaxYtPot] '+m);}catch(e){}}" +
        "logP('boot '+VID+' rs='+document.readyState);" +
        "function getCfg(){try{var yc=window.ytcfg;if(!yc)return null;return yc.data_||(typeof yc.d==='function'?yc.d():null);}catch(e){return null;}}" +
        "function cfgGet(cfg,k){try{if(cfg&&cfg[k]!=null)return cfg[k];if(window.ytcfg&&typeof window.ytcfg.get==='function')return window.ytcfg.get(k);}catch(e){}return '';}" +
        "function pbFields(u8){" +
            "var i=0,out=[];" +
            "while(i<u8.length){" +
                "var tag=0,sh=0;" +
                "while(i<u8.length){var b=u8[i++];tag|=(b&127)<<sh;sh+=7;if(!(b&128))break;}" +
                "var f=tag>>>3,w=tag&7;" +
                "if(w===0){while(i<u8.length&&(u8[i++]&128));}" +
                "else if(w===2){" +
                    "var len=0,s=0;" +
                    "while(i<u8.length){var b2=u8[i++];len|=(b2&127)<<s;s+=7;if(!(b2&128))break;}" +
                    "if(i+len>u8.length)break;" +
                    "out.push({f:f,buf:u8.subarray(i,i+len)});i+=len;" +
                "}else if(w===1)i+=8;else if(w===5)i+=4;else break;" +
            "}" +
            "return out;" +
        "}" +
        "function toB64Url(u8){" +
            "var s='';for(var i=0;i<u8.length;i++)s+=String.fromCharCode(u8[i]);" +
            "return btoa(s).replace(/\\+/g,'-').replace(/\\//g,'_').replace(/=+$/,'');" +
        "}" +
        "function scanSabrBody(body){" +
            "try{" +
                "if(!body||pot)return;" +
                "var u8=body instanceof Uint8Array?body:(body instanceof ArrayBuffer?new Uint8Array(body):null);" +
                "if(!u8&&ArrayBuffer.isView(body))u8=new Uint8Array(body.buffer,body.byteOffset,body.byteLength);" +
                "if(!u8||u8.length<80)return;" +
                "var top=pbFields(u8);" +
                "for(var i=0;i<top.length;i++){" +
                    "if(top[i].f===19){" +
                        "var sub=pbFields(top[i].buf);" +
                        "for(var j=0;j<sub.length;j++){" +
                            "if(sub[j].f===2&&sub[j].buf.length>60){pot=toB64Url(sub[j].buf);logP('pot sabr len='+pot.length);return;}" +
                        "}" +
                    "}" +
                "}" +
            "}catch(e){}" +
        "}" +
        "function xmlEsc(s){return String(s||'').replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/\"/g,'&quot;');}" +
        "function codecOf(m){var x=String(m||'').match(/codecs=\"([^\"]+)\"/i);return x?x[1]:'';}" +
        "function rngOf(r){return(r&&r.start!=null&&r.end!=null)?(r.start+'-'+r.end):'';}" +
        "function rankOf(m){m=String(m||'');if(/vp9\\.2|vp09\\.02/i.test(m))return 2;if(/vp9|vp09/i.test(m))return 0;if(/avc1/i.test(m))return 1;if(/mp4a/i.test(m))return 0;return 3;}" +
        "function patchUrl(u,nVal,potVal){" +
            "u=String(u||'');" +
            "if(/[?&]n=/.test(u))u=u.replace(/([?&])n=[^&]+/,'$1n='+encodeURIComponent(nVal));" +
            "else u+=(u.indexOf('?')>-1?'&':'?')+'n='+encodeURIComponent(nVal);" +
            "if(/[?&]pot=/.test(u))u=u.replace(/([?&])pot=[^&]+/,'$1pot='+encodeURIComponent(potVal));" +
            "else u+='&pot='+encodeURIComponent(potVal);" +
            "return u;" +
        "}" +
        "function buildSet(mimeType,list,maxC,nVal,potVal){" +
            "if(!list||!list.length)return '';" +
            "var reps=[],seen={};" +
            "for(var i=0;i<list.length&&reps.length<maxC;i++){" +
                "var f=list[i];" +
                "var vi=rngOf(f.initRange),vx=rngOf(f.indexRange);" +
                "if(!vi||!vx)continue;" +
                "var hk=String(f.height||0);" +
                "if(seen[hk])continue;seen[hk]=true;" +
                "var fps=f.fps?(' frameRate=\"'+xmlEsc(f.fps)+'\"'):'';" +
                "var bw=parseInt(f.averageBitrate||f.bitrate,10)||0;" +
                "reps.push('<Representation id=\"v_'+xmlEsc(f.itag||i)+'\" bandwidth=\"'+bw+'\" width=\"'+(f.width||0)+'\" height=\"'+(f.height||0)+'\"'+fps+' codecs=\"'+xmlEsc(codecOf(f.mimeType))+'\"><BaseURL>'+xmlEsc(patchUrl(f.url,nVal,potVal))+'</BaseURL><SegmentBase indexRange=\"'+vx+'\"><Initialization range=\"'+vi+'\"/></SegmentBase></Representation>');" +
            "}" +
            "return reps.length?('<AdaptationSet mimeType=\"'+xmlEsc(mimeType)+'\" segmentAlignment=\"true\" subsegmentAlignment=\"true\" startWithSAP=\"1\" subsegmentStartsWithSAP=\"1\">'+reps.join('')+'</AdaptationSet>'):'';" +
        "}" +
        "function stopWebVideos(){" +
            "try{var vs=document.querySelectorAll('video,audio');for(var i=0;i<vs.length;i++){vs[i].muted=true;vs[i].volume=0;vs[i].pause();if(sent){vs[i].removeAttribute('src');try{vs[i].load();}catch(e2){}}}}catch(e){}" +
        "}" +
        "function sendPlay(url,hdr){" +
            "if(sent)return;sent=true;stopWebVideos();" +
            "try{if(window.SnifferBridge&&window.SnifferBridge.play)window.SnifferBridge.play(url,JSON.stringify(hdr||{}));}catch(e){}" +
        "}" +
        "function deliverDash(nVal,potVal){" +
            "if(sent||!pendingPr)return;" +
            "try{" +
                "var sd=pendingPr.streamingData||{};var list=sd.adaptiveFormats||[];" +
                "var mp4=[],webm=[],aud=[];" +
                "for(var i=0;i<list.length;i++){" +
                    "var f=list[i];if(!f||!f.url||!rngOf(f.initRange)||!rngOf(f.indexRange))continue;" +
                    "var m=String(f.mimeType||'');" +
                    "if(m.indexOf('video/mp4')===0)mp4.push(f);" +
                    "else if(m.indexOf('video/webm')===0&&/vp9|vp09/i.test(m))webm.push(f);" +
                    "else if(m.indexOf('audio/mp4')===0)aud.push(f);" +
                "}" +
                "if((!mp4.length&&!webm.length)||!aud.length)return;" +
                "webm.sort(function(a,b){var ha=a.height||0,hb=b.height||0;if(hb!==ha)return hb-ha;var ra=rankOf(a.mimeType),rb=rankOf(b.mimeType);if(ra!==rb)return ra-rb;return(b.bitrate||0)-(a.bitrate||0);});" +
                "var hasVp9High=webm.some(function(x){return(x.height||0)>=1440;});" +
                "mp4.sort(function(a,b){" +
                    "if(hasVp9High){var ra=rankOf(a.mimeType),rb=rankOf(b.mimeType);if(ra!==rb)return ra-rb;}" +
                    "return(b.height||0)-(a.height||0)||(b.bitrate||0)-(a.bitrate||0);" +
                "});" +
                "aud.sort(function(a,b){var ra=rankOf(a.mimeType),rb=rankOf(b.mimeType);if(ra!==rb)return ra-rb;return(b.bitrate||0)-(a.bitrate||0);});" +
                "var a=aud[0];var topV=webm[0]||mp4[0];" +
                "var durMs=parseInt(topV.approxDurationMs,10)||parseInt(a.approxDurationMs,10)||0;" +
                "if(!durMs)return;" +
                "var durStr=(durMs/1000).toFixed(3);" +
                "var wSet=buildSet('video/webm',webm,6,nVal,potVal);" +
                "var mSet=buildSet('video/mp4',mp4,6,nVal,potVal);" +
                "if(!wSet&&!mSet)return;" +
                "var ai=rngOf(a.initRange),ax=rngOf(a.indexRange),abw=parseInt(a.averageBitrate||a.bitrate,10)||0;" +
                "var asr=a.audioSampleRate||a.audioSamplingRate||'';" +
                "var mpd='<?xml version=\"1.0\" encoding=\"UTF-8\"?><MPD xmlns=\"urn:mpeg:dash:schema:mpd:2011\" type=\"static\" mediaPresentationDuration=\"PT'+durStr+'S\" minBufferTime=\"PT1.5S\" profiles=\"urn:mpeg:dash:profile:isoff-on-demand:2011\"><Period>'+wSet+mSet+'<AdaptationSet mimeType=\"audio/mp4\" segmentAlignment=\"true\" subsegmentAlignment=\"true\" startWithSAP=\"1\" subsegmentStartsWithSAP=\"1\"><Representation id=\"a_'+xmlEsc(a.itag||0)+'\" bandwidth=\"'+abw+'\" codecs=\"'+xmlEsc(codecOf(a.mimeType))+'\"'+(asr?(' audioSamplingRate=\"'+xmlEsc(asr)+'\"'):'')+'><BaseURL>'+xmlEsc(patchUrl(a.url,nVal,potVal))+'</BaseURL><SegmentBase indexRange=\"'+ax+'\"><Initialization range=\"'+ai+'\"/></SegmentBase></Representation></AdaptationSet></Period></MPD>';" +
                "var b64=btoa(unescape(encodeURIComponent(mpd)));" +
                "logP('dash ok top='+(topV.height||0)+'p webm='+webm.length+' mp4='+mp4.length);" +
                "sendPlay('data:application/dash+xml;base64,'+b64+'#stream.mpd',{'User-Agent':navigator.userAgent,'Origin':'https://m.youtube.com','Referer':'https://m.youtube.com/'});" +
            "}catch(e){logP('dash err '+e);}" +
        "}" +
        "function checkVideoplaybackUrl(url){" +
            "if(!url||url.indexOf('googlevideo.com/videoplayback')===-1)return;" +
            "var mp=url.match(/[?&]pot=([^&]+)/);" +
            "if(mp&&!pot){pot=decodeURIComponent(mp[1]);logP('pot url len='+pot.length);}" +
            "if(url.indexOf('sabr=')===-1&&pendingPr&&!sent){" +
                "var mn=url.match(/[?&]n=([^&]+)/);" +
                "if(mn&&mp){deliverDash(decodeURIComponent(mn[1]),decodeURIComponent(mp[1]));}" +
            "}" +
        "}" +
        "var oFetch=window.fetch;" +
        "window.fetch=function(input,init){" +
            "try{" +
                "var url=typeof input==='string'?input:(input&&input.url)||'';" +
                "if(url.indexOf('googlevideo.com/videoplayback')>-1){" +
                    "if(url.indexOf('sabr=')>-1){" +
                        "if(init&&init.body)scanSabrBody(init.body);" +
                        "else if(typeof Request!=='undefined'&&input instanceof Request)input.clone().arrayBuffer().then(scanSabrBody).catch(function(){});" +
                    "}else{checkVideoplaybackUrl(url);}" +
                "}" +
            "}catch(e){}" +
            "return oFetch.apply(this,arguments);" +
        "};" +
        "var oOpen=XMLHttpRequest.prototype.open,oSend=XMLHttpRequest.prototype.send;" +
        "XMLHttpRequest.prototype.open=function(m,u){this.__vaxU=String(u||'');return oOpen.apply(this,arguments);};" +
        "XMLHttpRequest.prototype.send=function(b){" +
            "try{" +
                "if(this.__vaxU&&this.__vaxU.indexOf('googlevideo.com/videoplayback')>-1){" +
                    "if(this.__vaxU.indexOf('sabr=')>-1)scanSabrBody(b);" +
                    "else checkVideoplaybackUrl(this.__vaxU);" +
                "}" +
            "}catch(e){}" +
            "return oSend.apply(this,arguments);" +
        "};" +
        "var tm=setInterval(function(){" +
            "if(sent){clearInterval(tm);return;}" +
            "var mp=document.getElementById('movie_player')||document.querySelector('.html5-video-player');" +
            "if(!tReady&&document.readyState==='complete'&&mp){tReady=Date.now();logP('ready complete');}" +
            "try{var vs=document.querySelectorAll('video,audio');for(var i=0;i<vs.length;i++){vs[i].muted=true;vs[i].volume=0;if(vs[i].paused&&!triggered){try{vs[i].play().catch(function(){});}catch(e1){}}}}catch(e){}" +
            "if(!pot&&!triggered&&mp&&(Date.now()-t0)>1500){" +
                "try{if(mp.mute)mp.mute();if(mp.playVideo)mp.playVideo();var pb=document.querySelector('.ytp-large-play-button,.ytp-play-button,button[aria-label*=\"Play\"],button[aria-label*=\"Ph\"]');if(pb)pb.click();}catch(e){}" +
            "}" +
            "if(pot&&!triggered&&mp&&mp.loadVideoByPlayerVars){" +
                "var cfg=getCfg();" +
                "var apiKey=cfgGet(cfg,'INNERTUBE_API_KEY');" +
                "if(apiKey){" +
                    "triggered=true;" +
                    "var ver=cfgGet(cfg,'INNERTUBE_CLIENT_VERSION')||'2.20261117.01.00';" +
                    "var vd=cfgGet(cfg,'VISITOR_DATA')||'';" +
                    "var sts=parseInt(cfgGet(cfg,'STS'),10)||20770;" +
                    "logP('trigger player sts='+sts);" +
                    "oFetch('/youtubei/v1/player?key='+apiKey+'&prettyPrint=false',{" +
                        "method:'POST'," +
                        "headers:{'Content-Type':'application/json','X-YouTube-Client-Name':'2','X-YouTube-Client-Version':ver,'X-Goog-Visitor-Id':vd}," +
                        "body:JSON.stringify({context:{client:{clientName:'MWEB',clientVersion:ver,visitorData:vd,hl:'vi',gl:'VN'}},videoId:VID,playbackContext:{contentPlaybackContext:{signatureTimestamp:sts,html5Preference:'HTML5_PREF_WANTS'}},serviceIntegrityDimensions:{poToken:pot},contentCheckOk:true,racyCheckOk:true})" +
                    "}).then(function(r){return r.json();}).then(function(j){" +
                        "var sd=j&&j.streamingData;" +
                        "var isLv=!!(j&&j.videoDetails&&(j.videoDetails.isLiveContent||j.videoDetails.isLive));" +
                        "var af=sd&&sd.adaptiveFormats;" +
                        "var hasVodAf=!!(af&&af.some(function(f){return f&&f.url&&rngOf(f.initRange)&&rngOf(f.indexRange);}));" +
                        "if(sd&&sd.hlsManifestUrl&&(isLv||!hasVodAf)){" +
                            "logP('mweb live/hls ok');sendPlay(sd.hlsManifestUrl,{'User-Agent':navigator.userAgent,'Origin':'https://m.youtube.com','Referer':'https://m.youtube.com/'});return;" +
                        "}" +
                        "if(sd&&hasVodAf){" +
                            "logP('mweb pr ok af='+af.length);" +
                            "pendingPr=JSON.parse(JSON.stringify(j));" +
                            "delete j.streamingData.serverAbrStreamingUrl;" +
                            "delete j.streamingData.formats;" +
                            "mp.loadVideoByPlayerVars({raw_player_response:j,video_id:VID});" +
                        "}else if(sd&&sd.dashManifestUrl){" +
                            "logP('mweb dashUrl ok');sendPlay(sd.dashManifestUrl,{'User-Agent':navigator.userAgent,'Origin':'https://m.youtube.com','Referer':'https://m.youtube.com/'});" +
                        "}else{logP('mweb pr empty st='+(j&&j.playabilityStatus&&j.playabilityStatus.status||'')+' af='+(af?af.length:0));if(FB_URL)sendPlay(FB_URL,FB_HDR);}" +
                    "}).catch(function(e){logP('mweb pr err '+e);if(FB_URL)sendPlay(FB_URL,FB_HDR);});" +
                "}" +
            "}" +
            "var elapsedTotal=Date.now()-t0,elapsedReady=tReady?(Date.now()-tReady):0;" +
            "if(((tReady&&elapsedReady>10000)||elapsedTotal>25000)&&!sent&&FB_URL){" +
                "logP('timeout fallback pot='+(pot?pot.length:0)+' trig='+triggered);" +
                "clearInterval(tm);sendPlay(FB_URL,FB_HDR);" +
            "}" +
        "},150);" +
    "})();";
}

function ytvipPickStream(data, c, videoId) {
    try {
        if (!data) return null;
        var ps = data.playabilityStatus || {};
        var sd = data.streamingData || null;
        if (!sd) {
            if (ps.status && ps.status !== "OK") {
                ytvipLog("pick no streamingData status=" + ps.status + " reason=" + (ps.reason || ""));
            }
            return null;
        }
        var headers = {
            "User-Agent": c.ua,
            "Referer": "https://www.youtube.com/",
            "Origin": "https://www.youtube.com"
        };
        var isLive = !!(data.videoDetails && data.videoDetails.isLiveContent);
        // 1. Live stream dùng HLS native trực tiếp trên ExoPlayer (không cần WebView PO Token)
        if (isLive && sd.hlsManifestUrl) {
            return { url: sd.hlsManifestUrl, mimeType: "application/x-mpegURL", isEmbed: false, sniffer: true, headers: headers, kind: "hls" };
        }
        // 2. VOD dự phòng (HLS iOS hoặc Progressive MP4 Android) nếu sniffer PO Token timeout
        if (sd.hlsManifestUrl) {
            return { url: sd.hlsManifestUrl, mimeType: "application/x-mpegURL", isEmbed: false, sniffer: true, headers: headers, kind: "hls" };
        }
        var prog = ytvipPickProgressive(sd, c);
        if (prog) return prog;
        var adaptive = ytvipBuildAdaptive(sd, c);
        if (adaptive && adaptive.url) {
            return adaptive;
        }
    } catch (e) {
        ytvipLog("pick err: " + (e && e.message ? e.message : e));
    }
    return null;
}

function ytvipMakeManifestStream(url, mimeType, kind, clientObj) {
    return {
        url: url,
        mimeType: mimeType,
        isEmbed: false,
        sniffer: true,
        headers: {
            "User-Agent": clientObj.ua,
            "Referer": "https://www.youtube.com/",
            "Origin": "https://www.youtube.com"
        },
        kind: kind
    };
}

function ytvipResolve(videoId) {
    videoId = ytvipVideoId(videoId) || String(videoId || "");
    if (!videoId) return null;
    var now = Date.now();
    var cached = YTVIP_CACHE[videoId];
    if (cached) {
        if (cached.stream && now - cached.ts < 10 * 60 * 1000) return cached.stream;
        if (!cached.stream && now - cached.ts < 60 * 1000) return null;
    }
    var resolved = null;

    // VisionOS + visitorData: ưu tiên nguồn direct chất lượng cao.
    var visitorData = ytvipFetchVisitorData(videoId);
    if (visitorData) {
        var visionData = ytvipPlayer(YTVIP_VISIONOS, videoId, visitorData);
        var visionStream = visionData && visionData.streamingData ? visionData.streamingData : null;

        if (visionStream) {
            if (visionStream.hlsManifestUrl) {
                resolved = ytvipMakeManifestStream(
                    visionStream.hlsManifestUrl,
                    "application/x-mpegURL",
                    "hls",
                    YTVIP_VISIONOS
                );
                ytvipLog("resolve " + videoId + " visionos hls direct");
            } else {
                var visionAdaptive = ytvipBuildAdaptive(visionStream, YTVIP_VISIONOS);

                if (visionAdaptive && visionAdaptive.url) {
                    visionAdaptive.sniffer = true;
                    resolved = visionAdaptive;
                    ytvipLog("resolve " + videoId + " visionos adaptive dash");
                }
            }
        }
    }

    // Fallback Android/iOS: HLS hoặc progressive MP4 native.
    if (!resolved) {
        var fallbackClients = [YTVIP_CLIENTS[1], YTVIP_CLIENTS[2], YTVIP_CLIENTS[0]];

        for (var ci = 0; ci < fallbackClients.length && !resolved; ci++) {
            var client = fallbackClients[ci];
            var playerData = ytvipPlayer(client, videoId, "");
            var streamingData = playerData && playerData.streamingData ? playerData.streamingData : null;

            if (!streamingData) continue;

            if (streamingData.hlsManifestUrl) {
                resolved = ytvipMakeManifestStream(
                    streamingData.hlsManifestUrl,
                    "application/x-mpegURL",
                    "hls",
                    client
                );
                ytvipLog("resolve " + videoId + " fallback hls client=" + client.id);
                break;
            }

            var progressive = ytvipPickProgressive(streamingData, client);
            if (progressive) {
                resolved = progressive;
                ytvipLog("resolve " + videoId + " fallback progressive client=" + client.id);
                break;
            }
        }
    }

    // Fallback cuối cho video bị khóa khu vực hoặc yêu cầu đăng nhập.
    if (!resolved) {
        resolved = ytvipEmbedSpec(videoId);
        resolved.sniffer = true;
        resolved.kind = "embed";
        ytvipLog("resolve " + videoId + " fallback embed");
    }

    YTVIP_CACHE[videoId] = { ts: now, stream: resolved };
    YTVIP_URL2ID[resolved.url] = videoId;
    return resolved;
}

function ytvipDirectUrl(stream, includeHeaders) {
    var url = String((stream && stream.url) || "");
    if (!url) return "";
    var mime = String((stream && stream.mimeType) || "");
    if (stream && stream.kind === "adaptive") {
        if (includeHeaders === false) return url;
        var ah = stream.headers || {};
        var ap = [];
        for (var ak in ah) {
            if (Object.prototype.hasOwnProperty.call(ah, ak)) ap.push(ak + "=" + String(ah[ak]));
        }
        return ap.length ? (url + "|" + ap.join("&")) : url;
    }
    if (!/\.(m3u8|mp4|mpd)(\?|#|$)/i.test(url)) {
        url += "#" + (mime.indexOf("mpegURL") > -1 ? ".m3u8" : (mime.indexOf("dash") > -1 ? ".mpd" : ".mp4"));
    }
    if (includeHeaders === false) return url;
    var headers = (stream && stream.headers) || {};
    var parts = [];
    for (var k in headers) {
        if (Object.prototype.hasOwnProperty.call(headers, k)) parts.push(k + "=" + String(headers[k]));
    }
    return parts.length ? (url + "|" + parts.join("&")) : url;
}

function ytvipEmbed(videoId) {
    return "https://www.youtube-nocookie.com/embed/" + videoId + "?autoplay=1&rel=0&playsinline=1&modestbranding=1&vq=hd1080";
}

function ytvipEmbedSpec(videoId) {
    return {
        url: ytvipEmbed(videoId),
        mimeType: "text/html",
        isEmbed: true,
        headers: {
            "User-Agent": YTVIP_CLIENTS[0].ua,
            "Referer": "https://www.youtube.com/",
            "Origin": "https://www.youtube.com",
            "Sniffer": "true"
        },
        subtitles: []
    };
}

function ytvipPlayUrl(videoId, forPlay) {
    return "https://www.youtube.com/oembed?format=json&videoId=" + videoId +
        (forPlay ? "&vaxplay=1" : "") +
        "&url=" + encodeURIComponent("https://www.youtube.com/watch?v=" + videoId);
}

function ytvipServers(items) {
    var episodes = [], skipped = 0;
    for (var i = 0; i < items.length; i++) {
        var item = items[i] || {};
        var vid = item.videoId || (item.type !== "youtube#playlist" ? item.id : "");
        if (!ytvipVideoId(vid) || String(vid).length !== 11) { skipped++; continue; }
        var title = ytvipTrim(item.title || ("Video " + (i + 1)), 90);
        var poster = ytvipPoster(item.thumbnails, vid);
        YTVIP_META[vid] = {
            title: item.title || title,
            poster: poster,
            description: item.description || "",
            duration: item.duration || "",
            author: item.channelTitle || "",
            year: ytvipYear(item.publishedAt)
        };
        episodes.push({
            id: ytvipPlayUrl(vid, true),
            name: title,
            slug: "tap-" + (i + 1) + "-" + vid,
            thumb: poster,
            datasend: item.datasend || ""
        });
    }
    ytvipLog("servers items=" + items.length + " episodes=" + episodes.length + " skipped=" + skipped);
    if (!episodes.length) {
        episodes.push({ id: "", name: "Không có video", slug: "empty" });
    }
    return [{ name: "YouTube (ExoPlayer)", episodes: episodes }];
}

function ytvipVideoDetail(videoId, oe) {
    oe = oe || {};
    var meta = YTVIP_META[videoId] || {};
    var title = oe.title || meta.title || "YouTube Video";
    var author = oe.author_name || meta.author || "";
    var poster = oe.thumbnail_url || meta.poster || ("https://i.ytimg.com/vi/" + videoId + "/hqdefault.jpg");
    return JSON.stringify({
        id: "ytvip:video:" + videoId,
        title: title,
        originName: title,
        posterUrl: poster,
        backdropUrl: poster,
        description: meta.description || (author ? ("Kênh: " + author) : ""),
        quality: "HD",
        year: meta.year || "",
        rating: "",
        status: "Video",
        category: "YouTube",
        episode_current: meta.duration || "Full",
        duration: meta.duration || "",
        casts: author,
        director: "",
        country: "",
        lang: "YouTube",
        servers: ytvipServers([{
            videoId: videoId,
            title: title,
            thumbnails: { high: { url: poster } },
            description: meta.description || "",
            duration: meta.duration || "",
            channelTitle: author,
            publishedAt: ""
        }])
    });
}

function ytvipPlaylistDetail(json, playlistId) {
    var info = json.playlist_info || {};
    var items = Array.isArray(json.data) ? json.data : (Array.isArray(json.items) ? json.items : []);
    var first = items[0] || {};
    var poster = ytvipPoster(info.thumbnails, "") || ytvipPoster(first.thumbnails, first.videoId || "");
    var title = info.title || "YouTube Playlist";
    ytvipLog("playlist " + (playlistId || "-") + " items=" + items.length + " title=" + title);
    return JSON.stringify({
        id: "ytvip:pl:" + (playlistId || ""),
        title: title,
        originName: title,
        posterUrl: poster,
        backdropUrl: poster,
        description: info.channelTitle ? ("Kênh: " + info.channelTitle) : "",
        quality: "HD",
        year: ytvipYear(info.publishedAt),
        rating: "",
        status: "Playlist",
        category: "YouTube",
        episode_current: items.length + " video",
        duration: "",
        casts: info.channelTitle || "",
        director: "",
        country: "",
        lang: "YouTube",
        servers: ytvipServers(items)
    });
}

function parseListResponse(html, url) {
    try {
        if (url && url.indexOf("cate=true") > -1) {
            var rawjs = catelist();
            var data = JSON.parse(rawjs);
            var items = [];
            data.forEach(function (item) {
                items.push({
                    "id": item.id,
                    "title": item.title,
                    "quality": "",
                    "episode_current": "Thư Viện",
                    "posterUrl": item.img,
                    "backdropUrl": item.img,
                    "isFolder": true,
                    "isCategory": true,
                    "year": "",
                    "lang": ""
                });
            });
            return JSON.stringify({
                "items": items,
                "pagination": { "currentPage": 1, "totalPages": 1 }
            });
        }

        var responseData = JSON.parse(html);
        var listData = responseData.data || responseData;
        if (!Array.isArray(listData)) listData = [];
        var items = [];
        var sourcePlaylistId = ytvipParam(url, "id") || ytvipParam(url, "list") || "";
        var playlistData = [];
        if (sourcePlaylistId) {
            listData.forEach(function (entry) {
                if (!entry || entry.type === "youtube#playlist" || entry.playlistId) return;
                var entryId = ytvipVideoId(entry.videoId || entry.id || "");
                if (!entryId) return;
                playlistData.push({
                    videoId: entryId,
                    title: entry.title || "Video",
                    thumbnails: entry.thumbnails || {},
                    description: entry.description || "",
                    duration: entry.duration || "",
                    channelTitle: entry.channelTitle || "",
                    publishedAt: entry.publishedAt || ""
                });
            });
        }
        var playlistDatasend = sourcePlaylistId && playlistData.length ? JSON.stringify({
            kind: "youtube-playlist",
            playlistId: sourcePlaylistId,
            playlist_info: responseData.playlist_info || { title: responseData.title || "YouTube Playlist" },
            data: playlistData
        }) : "";
        listData.forEach(function (item, index) {
            if (!item) return;
            var isPlaylist = item.type === "youtube#playlist" ||
                (item.playlistId && !item.videoId) ||
                (item.url && String(item.url).indexOf("playlist") > -1);
            var title = item.title || "Chưa có tiêu đề";
            var poster = ytvipPoster(item.thumbnails, item.videoId || "");
            var quality = "HD";
            var episodeCurrent = item.duration || "Full";
            var lang = "Ngày Đăng: " + formatYouTubeDate(item.publishedAt);
            var year = ytvipYear(item.publishedAt);
            var id = "";

            if (isPlaylist) {
                var playlistId = item.playlistId || item.id;
                if (!playlistId) return;
                id = "/?id=" + encodeURIComponent(playlistId) + "&type=playlist";
                episodeCurrent = item.itemCount ? (item.itemCount + " video") : "Playlist";
            } else {
                var videoId = ytvipVideoId(item.videoId || item.id || "");
                if (!videoId) {
                    if (item.url) id = item.url;
                    else return;
                } else {
                    id = "https://www.youtube.com/oembed?format=json&videoId=" + videoId +
                        "&url=" + encodeURIComponent("https://www.youtube.com/watch?v=" + videoId);
                    YTVIP_META[videoId] = {
                        title: item.title || "",
                        poster: poster,
                        description: item.description || "",
                        duration: item.duration || "",
                        author: item.channelTitle || "",
                        year: year
                    };
                }
            }

            if (!id || !title) return;
            var itemDatasend = "";
            if (isPlaylist) {
                itemDatasend = JSON.stringify({
                    kind: "youtube-playlist",
                    playlistId: ytvipParam(id, "id") || "",
                    title: title
                });
            } else {
                var listPlaylistId = ytvipParam(url, "id") || ytvipParam(url, "list") || "";
                itemDatasend = JSON.stringify({
                    kind: "youtube-video",
                    videoId: ytvipVideoId(id),
                    playlistId: listPlaylistId,
                    title: title,
                    poster: poster,
                    duration: item.duration || "",
                    author: item.channelTitle || "",
                    year: year
                });
            }
            items.push({
                "id": id,
                "title": title,
                "quality": quality,
                "episode_current": episodeCurrent,
                "posterUrl": poster,
                "backdropUrl": poster,
                "year": year,
                "lang": lang,
                "datasend": itemDatasend,
                "isFolder": isPlaylist,
                "isCategory": isPlaylist
            });
        });

        var page = parseInt(responseData.page, 10) || parseInt(ytvipParam(url, "page"), 10) || 1;
        ytvipLog("list page=" + page + " items=" + items.length);
        return JSON.stringify({
            "items": items,
            "pagination": {
                "currentPage": page,
                "totalPages": responseData.nextPageToken || items.length >= 10 ? page + 1 : page
            }
        });
    } catch (e) {
        ytvipLog("list err: " + (e && e.message ? e.message : e));
        return JSON.stringify({
            "items": [{
                "id": url || "error_url",
                "title": "Lỗi parse dữ liệu: " + (e && e.message ? e.message : e),
                "quality": "ERR",
                "episode_current": "0/0",
                "posterUrl": "",
                "backdropUrl": "",
                "year": "",
                "lang": ""
            }],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}

//html = sourceHTML;
//$data = parseJSDataIsolated(script);
// ===== HÀM TẠO KHỐI LIST PHIM END ======

// ===== HÀM TẠO KHỐI CHI TIẾT PHIM BEGIN ======
function parseMovieDetail(html, url, datasend) {
    try {
        var raw = null;
        try { raw = JSON.parse(html); } catch (e) {}

        if (!raw && datasend) {
            try {
                raw = JSON.parse(String(datasend));
            } catch (eDirectData) {
                var decoded = ytvipDecodeDatasend(datasend);
                if (decoded) {
                    try {
                        raw = JSON.parse(decoded);
                        ytvipLog("detail dùng datasend decoded len=" + decoded.length);
                    } catch (eData) {
                        ytvipLog("detail datasend không phải JSON");
                    }
                }
            }
        }
        if (raw && raw.kind === "youtube-video" && raw.videoId) {
            YTVIP_META[raw.videoId] = {
                title: raw.title || "",
                poster: raw.poster || "",
                description: raw.description || "",
                duration: raw.duration || "",
                author: raw.author || "",
                year: raw.year || ""
            };
        }

        var playlistId = ytvipParam(url, "id") || ytvipParam(url, "list");
        ytvipLog("detail url=" + (url || "") + " playlist=" + (playlistId || "-") + " raw=" + (raw ? "json" : "html"));
        var isPlaylist = !!(raw && playlistId && (raw.playlist_info || Array.isArray(raw.data) || Array.isArray(raw.items)));

        if (isPlaylist) return ytvipPlaylistDetail(raw, playlistId);

        var videoId = ytvipVideoId(url);
        if (videoId) return ytvipVideoDetail(videoId, raw || {});

        if (raw && raw.videoId) return ytvipVideoDetail(raw.videoId, raw);

        return JSON.stringify({
            id: url || "error",
            title: "Không tải được YouTube",
            description: "Không nhận diện được video hoặc playlist.",
            posterUrl: "",
            backdropUrl: "",
            servers: []
        });
    } catch (e) {
        ytvipLog("detail err: " + (e && e.message ? e.message : e));
        return JSON.stringify({
            id: "error",
            title: "Lỗi YouTube",
            description: String(e && e.message ? e.message : e),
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
    try {
        var lookupUrl = String(url || "").split("|")[0].split("#")[0];
        var videoId = ytvipVideoId(url) || YTVIP_URL2ID[lookupUrl] || "";
        ytvipLog("parseDetail url=" + (url || "") + " id=" + (videoId || "-"));
        if (videoId) {
            var stream = ytvipResolve(videoId);
            if (stream && stream.url) {
                return JSON.stringify({
                    url: stream.url,
                    mimeType: stream.mimeType !== undefined ? stream.mimeType : "video/mp4",
                    isEmbed: stream.isEmbed === true,
                    sniffer: stream.sniffer !== false,
                    backgroundWebView: stream.backgroundWebView === true,
                    headers: stream.headers || {},
                    subtitles: []
                });
            }
        }
        return JSON.stringify({
            url: "",
            mimeType: "",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    } catch (e) {
        return JSON.stringify({
            url: "",
            mimeType: "",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    }
}

function getStreamLink(episodeId, datasend) {
    try {
        var videoId = ytvipVideoId(episodeId);
        if (!videoId) return "";
        var stream = ytvipResolve(videoId);
        if (!stream || !stream.url) return "";
        return JSON.stringify({
            url: stream.url,
            mimeType: stream.mimeType !== undefined ? stream.mimeType : "video/mp4",
            isEmbed: stream.isEmbed === true,
            sniffer: stream.sniffer !== false,
            backgroundWebView: stream.backgroundWebView === true,
            headers: stream.headers || {},
            subtitles: []
        });
    } catch (e) {
        return "";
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
            return "";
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
        return "";
    }
}









function parseEmbedResponse(html, url) {
    try {
        return JSON.stringify({
            url: "",
            mimeType: "",
            isEmbed: false,
            headers: {},
            subtitles: []
        });
    } catch (e) {
        return JSON.stringify({ url: "", mimeType: "", isEmbed: false, headers: {}, subtitles: [] });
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
 
function getUrlDetail(slug, datasend) {
    try {
        if (!slug) return "";
        slug = String(slug);
        if (slug.indexOf("ytvip:pl:") === 0) {
            var plId = slug.substring("ytvip:pl:".length);
            return BASEURL + "/?id=" + encodeURIComponent(plId) + "&type=playlist&fetch=all&max_pages=6&page=1";
        }
        if (slug.indexOf("http") === 0 && (slug.indexOf("type=playlist") > -1 || slug.indexOf("list=") > -1)) {
            return slug;
        }
        var detailData = null;
        if (datasend) {
            try { detailData = JSON.parse(String(datasend)); } catch (eDataDetail) {}
        }
        if (detailData && detailData.playlistId) {
            if (detailData.videoId) {
                YTVIP_META[detailData.videoId] = detailData;
            }
            return BASEURL + "/?id=" + encodeURIComponent(detailData.playlistId) + "&type=playlist&fetch=all&max_pages=6&page=1";
        }
        var videoId = ytvipVideoId(slug);
        if (videoId) {
            var oe = {};
            if (!YTVIP_META[videoId]) {
                try {
                    var res = ytvipHttp("https://www.youtube.com/oembed?format=json&url=" + encodeURIComponent("https://www.youtube.com/watch?v=" + videoId), { method: "GET" });
                    if (res && res.isSuccessful && res.body) {
                        oe = JSON.parse(String(res.body));
                    }
                } catch (eOe) {}
            }
            return ytvipVideoDetail(videoId, oe);
        }
        if (slug.indexOf("http") === 0) {
            return slug;
        }
        return BASEURL + "/?q=" + encodeURIComponent(slug) + "&type=playlist";
    } catch (e) {
        return "";
    }
}

  function getUrlCategories() { 
      try {
     //     log("getUrlCategories[url]: \n" + BASEURL);
          return BASEURL + "/?chart=trending&version=1"; 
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
              menuItem = { "slug": link, "link": link, "name": name, "title": name, "type": "Horizontal" };
          } else if (typeStr === "true") { 
              menuItem = { "slug": link, "link": link, "name": name, "title": name, "type": "Grid" };
          } else { 
              menuItem = { "slug": link, "link": link, "name": name, "title": name };
          } 
          menulist.push(menuItem); 
      } 
      return menulist; 
  }
  
}
// ==== HIDEMENU ====
