BASEURL = "https://phimnganhdc.com";
var popup_html = "";
// https://www.xxxfiles.com/favicon-32x32.png
function getManifest() {
    return JSON.stringify({
        "id": "phimnganhdc",
        "name": "HDC [SHORT]",
        "description": "Phim ngắn trung quốc.",
        "version": "2.4",
        "baseUrl": "https://phimnganhdc.com",
      	"info":"Nguồn phim ngắn, hãy xem màn hình dọc cho thuận mắt hơn nhé.",
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/phimnganhdc.png",
        "isEnabled": true,
        "type": "shortfilm",
      "author": "Alokillgtv",
        popup_html: popup_html,
        "playerType": "exoplayer"
    });
}


// https://phimnganhdc.com/danh-sach/phim-hoan-thanh
// https://phimnganhdc.com/danh-sach/top-phim-ngay
// https://phimnganhdc.com/the-loai/phim-ngan
function getHomeSections() {
    var listurl = `
/danh-sach/phim-hoan-thanh@@Phim Đã Full@@false
/danh-sach/top-phim-ngay@@Top Trong Ngày@@false
/the-loai/phim-ngan@@Phim Mới@@true
`;
    var menulist = buildMenu(listurl);
    return JSON.stringify(menulist);
}

function getPrimaryCategories() {
    var listurl = getLISTmenu();
    var menulist = buildMenu(listurl);
    return JSON.stringify(menulist);
}

// ĐÃ SỬA: Lỗi cú pháp khai báo biến trong JSON.stringify
function getFilterConfig() {
    var listurl = getLISTmenu();
    var menulist = buildMenu(listurl);
    return JSON.stringify({
        category: menulist
    });
}

// =============================================================================
// URL GENERATION
// =============================================================================

function getUrlList(slug, filtersJson) {
    try {
        // 1. Kiểm tra nếu slug là link tuyệt đối (chứa http) và không có bộ lọc thì trả về luôn
        if (slug && slug.indexOf("http") > -1 || slug.indexOf("search") > -1) {
            // thường là link search sẽ bị trả về ở đây
            return slug;
        }
        let page = 1;
        let path = slug || "";
        
        // 2. Xử lý an toàn filtersJson nếu có truyền vào
        if (filtersJson) {
            // Nếu có số trang hoặc  có menu categ
            // Sửa lỗi nếu JSON thiếu dấu ngoặc kép ở key hoặc sai cú pháp cơ bản
            let fixedJson = filtersJson.replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
                .replace(/:,/g, ':');
            // Sửa lỗi nếu truyền kiểu {"page",24} thành {"page":24}
            
            try {
                let filters = JSON.parse(fixedJson);
                page = parseInt(filters.page) || 1;
                
                // Nếu có category trong JSON, ưu tiên lấy category làm đường dẫn (path)
                if (filters.category) {
                    if (Array.isArray(filters.category) && filters.category.length > 0) {
                        path = filters.category[0].slug;
                    } else if (typeof filters.category === 'string') {
                        path = filters.category;
                    }
                }
            } catch (jsonErr) {
                //console.log("JSON parse lỗi, dùng giá trị mặc định");
            }
        }
        
        
        // 4. Chuẩn hóa path (Xóa dấu gạch chéo thừa ở đầu/cuối để tránh nhân đôi dấu //)        
        // 5. Nối chuỗi URL kết quả
        let resultUrl = BASEURL;
        if (path) {
            resultUrl += path;
        }
        // https://www.tranny.one/recent/?mix=true&pageId=2&_=1783573720196
        if (page > 1) {
            resultUrl += "?page=" + page;
        }
        
        // Trả về kết quả, chỉ gộp dấu // ở phần path, giữ nguyên https://
        return resultUrl.replace(/([^:]\/)\/+/g, "$1");
        
    } catch (e) {
        // console.log("Lỗi hệ thống: " + e.message);
        // Trả về URL gốc an toàn nếu có lỗi
        let fallback = BASEURL + (slug ? "/" + slug : "");
        return fallback.replace(/([^:]\/)\/+/g, "$1");
    }
}
// https://phimnganhdc.com/the-loai/phim-ngan?page=5
// https://phimnganhdc.com/the-loai/phim-ngan?page=5
// https://phimnganhdc.com/?search=m%E1%BB%B9+nh%C3%A2n
//var BASEURL = "https://phimnganhdc.com";
// JSON lỗi cú pháp (thiếu nháy kép) của bạn
//var filtersJsonNoCat = '{page:11,category:[{"slug":"/the-loai/phim-ngan","name":"Thiếu niên"}]}'; 
//var filtersJsonNoCat = '{page:22}';
//console.log(getUrlList("", filtersJsonNoCat));


function getUrlSearch(keyword, filtersJson) {
    return BASEURL + "/?search=" + encodeURIComponent(keyword);
}

function getUrlDetail(slug) {
    if (!slug) return "";
    if (slug.indexOf('http') === 0) return slug;
    return BASEURL + "/" + slug;
}

function getUrlCategories() { return BASEURL; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

// =============================================================================
// PARSERS
// =============================================================================

//BASEURL = "https://motherless.xxx";
//var html = document.getElementsByTagName("html")[0].outerHTML;
//JSON.parse(parseListResponse(html));

function parseListResponse(html, $url) {
    try {``
        var items = [];
        
        _$(html).find(".item").each(function() {
            var href = this.find("a").attr("href");
            var title = this.find(".img-film").attr("title");
            var src = this.find(".img-film").attr("src");
            if(src.indexOf("http") == -1){
                src = BASEURL + src;
            }
            
            if (href && href.indexOf("http") > -1) {
                var cleanThumb = src.replace(/&amp;/g, '&');
                
                items.push({
                    "id": href,
                    "title": title.trim(),
                    "posterUrl": cleanThumb,
                    "backdropUrl": cleanThumb
                });
            }
        });
        
        return JSON.stringify({
            "items": items,
            "pagination": { "currentPage": 1, "totalPages": 999 }
        });
        
    } catch (e) {
        return JSON.stringify({
            "items": [{ "id": $url, "title": "Lỗi: " + e, "posterUrl": "", "backdropUrl": "" }],
            "pagination": { "currentPage": 1, "totalPages": 1 }
        });
    }
}
///*
//html = outerHTML;
//JSON.parse(parseListResponse(html));
// Bỏ dấu / ở đầu chuỗi
//*/


function parseSearchResponse(html) {
    return parseListResponse(html);
}



function parseMovieDetail(html,url) {
    var lurl = "";
    var limg = "";
    var lname = "Đang cập nhật...";
    var ldes = "Không có mô tả.";
    var year = 2026;
    var direc = "????";
    var cast = "????";
    var status = "????";
    var duration = "1:09:00 | 16 | 16";
    var rating = "????";
	var servers = [{}];
    var $info = "";
	var category = "";
	var country = "";
	var lang = "";
	var streamUrl = "";
    try{
        info = _$(html).find(".dinfo").html();
        limg = _$(html).find(".adspruce-streamlink").find("img").attr("src");
        if(limg.indexOf("http") == -1){
            limg = BASEURL + limg;
        }
        streamUrl = _$(html).find(".adspruce-streamlink").attr("href");
        lname = _$(html).find(".title").text();
        ldes = _$(html).find("#info-film").text().replace(/\s\s/g,"");
        //var poster = _$(html).find(".poster").html();
        //var lastserver = _$(html).find(".latest-episode").html();
        //ldes += "\r\n\r\n\r\n" + poster + "\r\n\r\n\r\n" + lastserver;
        status = _$(info).find("dt:content('Tình trạng')").next().text();
        year = _$(info).find("dt:content('Năm sản xuất')").next().text();
        cast = _$(info).find("dt:content('Diễn viên:')").next().text();
        duration = _$(info).find("dt:content('Thời lượng:')").next().text();
        category = _$(info).find("dt:content('Thể loại:')").next().text();
        country = _$(info).find("dt:content('Quốc gia:')").next().text();
        lang = _$(info).find("dt:content('Ngôn ngữ:')").next().text();	

        var servers = [];
        var $listserver = _$(html).find(".latest-episode").html();
        _$($listserver).find(".control-box").each(function(index, el) {
            var epi = [];
            var tap = 0;
            var nameserver = _$(el).find(".server-episode-block").text(); 
            if(nameserver.match(/vietsub/i)){
              nameserver = "Vietsub"
            }
            if(nameserver.match(/thuyết minh/i)){
              nameserver = "Thuyết Minh"
            }
            this.find(".list-episode").find("a").each(function(index, Bl) {
                tap += 1;
                var ahref = this.attr("href"); 
                var name = this.text();
                epi.push({ id: ahref, name: name, slug: "tap-" + tap});
            });
            servers.push({
               name: nameserver || "Server",
               episodes: epi
            });
        });
        servers = sortEpisodesByName(servers);
        return JSON.stringify({
            id: url,
            title: lname,
            posterUrl: limg,
            backdropUrl: limg,
            description: ldes,
            servers: servers,
            quality: "HD",
            year: year,
            status: status,
            duration: duration,
            casts: cast,
            director: direc,
            country: country,
            category: category,
            lang:lang
        });
  
  }
  catch (e) {
        return JSON.stringify({
        id: lurl,
        title: "Lỗi rồi bạn ơi. Tên miền đã bị đổi",
        posterUrl: limg,
        backdropUrl: limg,
        description: ldes,
        servers: servers,
        quality: "HD",
        year: year,
        status: status,
        duration: duration,
        casts: cast,
        director: direc
      });
    }
}


//BASEURL = "https://phimnganhdc.com";
//var html = outerHTML;
//var $url = "https://phimnganhdc.com/hot-babe-remy-cheats-with-bbc/";
//JSON.parse(parseMovieDetail(outerHTML,$url));

// https://phimnganhdc.com/dem-kinh-thanh-nho-em-xuyen-thanh-ban-gai-cu-doc-ac-cua-cau-chu-pha-san-35032
// https://phimnganhdc.com/dem-kinh-thanh-nho-em-xuyen-thanh-ban-gai-cu-doc-ac-cua-cau-chu-pha-san/tap-1-811897

function getCleanReferer(url) {
  try {
    var clean = decodeHtmlEntities(url);
    var qIndex = clean.indexOf('?');
    if (qIndex !== -1) {
      return clean.substring(0, qIndex);
    }
    return clean;
  } catch(e) {
    return url;
  }
}

// =============================================================================
// HELPER FUNCTIONS THEO CƠ CHẾ PHIMHDCS
// =============================================================================

function _decodeBase64Hdc(input) {
    var chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
    var str = String(input).replace(/=+$/, '');
    var output = '';
    for (var bc = 0, bs, buffer, idx = 0; buffer = str.charAt(idx++); ~buffer && (bs = bc % 4 ? bs * 64 + buffer : buffer, bc++ % 4) ? output += String.fromCharCode(255 & bs >> (-2 * bc & 6)) : 0) {
        buffer = chars.indexOf(buffer);
    }
    return output;
}

function _phcsJsonRequest(url, method, body, headers, timeout) {
    var reqTimeout = (typeof timeout === "number" && timeout > 0) ? timeout : 6;
    if (typeof httpRequest === "function") {
        try {
            var response = httpRequest(url, {
                method: method || "GET",
                body: body || undefined,
                headers: headers || { "User-Agent": "Mozilla/5.0", "Accept": "application/json,*/*" },
                timeout: reqTimeout
            });
            return response && response.isSuccessful ? String(response.body || "") : (typeof response === "string" ? response : (response && response.body ? String(response.body) : ""));
        } catch (e) { return ""; }
    }
    if (typeof fetch === "function") {
        try {
            var opts = {
                method: method || "GET",
                headers: headers || { "User-Agent": "Mozilla/5.0", "Accept": "application/json,*/*" }
            };
            if (body) opts.body = body;
            var r = fetch(url, opts);
            if (r && typeof r.text === "function") {
                return r.text();
            }
        } catch(e) { return ""; }
    }
    return "";
}

function _phcsAbsolutizeUrl(baseUrl, rel) {
    rel = String(rel || "").trim();
    if (!rel) return "";
    if (/^https?:\/\//i.test(rel)) return rel;
    if (rel.indexOf("//") === 0) return "https:" + rel;
    var m = String(baseUrl || "").match(/^(https?:\/\/[^\/]+)(\/[^?#]*)?/i);
    if (!m) return rel;
    var origin = m[1];
    var path = m[2] || "/";
    if (rel.charAt(0) === "/") return origin + rel;
    var dir = path.substring(0, path.lastIndexOf("/") + 1);
    return origin + dir + rel;
}

function _phcsRewriteManifestUrls(manifestText, baseUrl) {
    var lines = String(manifestText || "").split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
        var raw = lines[i].trim();
        if (!raw) continue;
        if (raw.charAt(0) === "#") {
            if (raw.indexOf('URI="') !== -1) {
                lines[i] = raw.replace(/URI="([^"]+)"/g, function(_, u) {
                    return 'URI="' + _phcsAbsolutizeUrl(baseUrl, u) + '"';
                });
            }
            continue;
        }
        lines[i] = _phcsAbsolutizeUrl(baseUrl, raw);
    }
    return lines.join("\n");
}

function _phcsExtractHdcSubtitlesFromHtml(htmlContent) {
    var subtitles = [];
    var seenLang = {};
    var html = String(htmlContent || "");

    var dualMatch = html.match(/window\.streamxDualSubtitleTracks\s*=\s*(\[[\s\S]*?\])\s*;/i);
    if (dualMatch) {
        try {
            var tracks = JSON.parse(dualMatch[1]);
            for (var i = 0; i < tracks.length; i++) {
                var tr = tracks[i];
                if (tr && (tr.file || tr.url)) {
                    var sUrl = String(tr.file || tr.url).trim();
                    var langName = String(tr.label || tr.language || "Vietsub").trim();
                    if (!seenLang[langName]) {
                        seenLang[langName] = true;
                        subtitles.push({
                            lang: langName,
                            url: sUrl,
                            mimeType: "text/vtt",
                            isAutoTranslated: false
                        });
                    }
                }
            }
        } catch (e) {}
    }

    var subRe = /\[([^\]]+)\](https?:\/\/[^"',;\s\\]+)/g;
    var sm;
    while ((sm = subRe.exec(html)) !== null) {
        var label = sm[1].trim();
        var sUrl2 = sm[2].trim();
        if (!seenLang[label]) {
            seenLang[label] = true;
            subtitles.push({
                lang: label,
                url: sUrl2,
                mimeType: "application/x-subrip",
                isAutoTranslated: false
            });
        }
    }
    return subtitles;
}

function _phcsResolveTikTokInfo(tiktokUrl, pageRef) {
    if (!tiktokUrl) return null;
    var origin = "https://tiktok.phimhdc.com";
    var ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36";
    var ref = pageRef || "https://phimnganhdc.com/";

    var embedHtml = _phcsJsonRequest(tiktokUrl, "GET", "", {
        "User-Agent": ua,
        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        "Referer": ref,
        "Sec-Fetch-Dest": "iframe",
        "Sec-Fetch-Mode": "navigate",
        "Sec-Fetch-Site": "cross-site"
    });
    var decodedHtml = String(embedHtml || "").replace(/&amp;/gi, "&");
    var keyMatch = decodedHtml.match(/edgeplayer\.html[^"']*[?&]key=([a-zA-Z0-9_-]+)/i)
        || decodedHtml.match(/[?&]key=([a-zA-Z0-9_-]+)/i)
        || String(tiktokUrl).match(/\/embed\/([a-zA-Z0-9_-]+)/i);
    var key = keyMatch ? keyMatch[1] : "";
    if (!key) return null;

    var edgePage = origin + "/edgeplayer.html?pv=18&key=" + encodeURIComponent(key) + "&delivery=proxy";
    var guardRaw = _phcsJsonRequest(origin + "/api/js-token?name=play_guard&jobId=" + encodeURIComponent(key), "GET", "", {
        "User-Agent": ua,
        "Accept": "application/json",
        "Referer": edgePage,
        "Origin": origin,
        "X-Requested-With": "XMLHttpRequest",
        "Sec-Fetch-Dest": "empty",
        "Sec-Fetch-Mode": "cors",
        "Sec-Fetch-Site": "same-origin"
    });
    var guard = "";
    try { guard = JSON.parse(guardRaw).token || ""; } catch (e) {}

    var subtitles = [];
    if (guard) {
        var subMetaRaw = _phcsJsonRequest(origin + "/video/" + encodeURIComponent(key) + "/subtitles.json?v=20261016-submeta1", "GET", "", {
            "User-Agent": ua,
            "Accept": "application/json,*/*",
            "Referer": edgePage,
            "Origin": origin,
            "Sec-Fetch-Dest": "empty",
            "Sec-Fetch-Mode": "cors",
            "Sec-Fetch-Site": "same-origin"
        });
        try {
            var subMeta = JSON.parse(subMetaRaw);
            var tracks = (subMeta && subMeta.tracks) ? subMeta.tracks : [];
            for (var i = 0; i < tracks.length; i++) {
                var t = tracks[i];
                if (!t || !t.id) continue;
                var vttUrl = origin + "/video/" + encodeURIComponent(key) + "/subtitles/" + encodeURIComponent(t.id) + ".vtt?pg=" + encodeURIComponent(guard) + "&line=84&subenc=0";
                subtitles.push({
                    lang: String(t.label || t.lang || t.id).trim(),
                    url: vttUrl,
                    mimeType: "text/vtt",
                    isAutoTranslated: false
                });
            }
        } catch (e) {}
    }

    return {
        key: key,
        guard: guard,
        edgeUrl: edgePage,
        subtitles: subtitles
    };
}

function _phcsResolveTikTokDirect(tiktokUrl, pageRef) {
    var info = _phcsResolveTikTokInfo(tiktokUrl, pageRef);
    if (!info || !info.key || !info.guard) return null;

    var origin = "https://tiktok.phimhdc.com";
    var ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36";
    var postBody = JSON.stringify({ jobId: info.key, delivery: "proxy" });

    var resRaw = _phcsJsonRequest(origin + "/api/master-inline", "POST", postBody, {
        "User-Agent": ua,
        "Accept": "application/json",
        "Content-Type": "application/json",
        "X-Requested-With": "XMLHttpRequest",
        "X-Play-Guard": info.guard,
        "Referer": info.edgeUrl,
        "Origin": origin
    });

    try {
        var resObj = JSON.parse(resRaw);
        if (resObj && resObj.ok && resObj.manifest && resObj.manifest.indexOf("#EXTM3U") !== -1) {
            var manifest = resObj.manifest;
            var rewritten = _phcsRewriteManifestUrls(manifest, origin + "/hls/" + info.key + "/master.m3u8");
            return {
                url: origin + "/hls/" + info.key + "/master.m3u8",
                baseUrl: origin + "/hls/" + info.key + "/master.m3u8",
                m3u8Content: rewritten,
                isEmbed: false,
                mimeType: "application/x-mpegURL",
                headers: {
                    "User-Agent": ua,
                    "Referer": origin + "/",
                    "Origin": origin
                },
                subtitles: info.subtitles || []
            };
        }
    } catch (e) {}
    return null;
}

function _phcsResolveStreamcDirect(embedUrl, subtitles) {
    if (!embedUrl || embedUrl.indexOf("streamc.xyz") === -1) return null;
    var originMatch = String(embedUrl).match(/^https?:\/\/[^\/]+/i);
    if (!originMatch) return null;
    var origin = originMatch[0];
    var ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36";

    var bootBody = JSON.stringify({
        action: "bootstrap",
        referrer: "https://embed.streamc.xyz/",
        frame_origins: ["https://embed.streamc.xyz"],
        request_grant: true,
        playlist_format: "hls",
        pretty_url: true,
        path_chunks: true,
        bootstrap_format: "json"
    });

    var bootRaw = _phcsJsonRequest(embedUrl, "POST", bootBody, {
        "User-Agent": ua,
        "Accept": "application/json",
        "Content-Type": "application/json",
        "Origin": origin,
        "Referer": embedUrl
    }, 5);

    var bootData = null;
    try { bootData = JSON.parse(bootRaw); } catch (e) {}
    if (!bootData || bootData.turnstileEnabled) return null;

    var rawPlaylist = (bootData.preissued && bootData.preissued.playlist) ? bootData.preissued.playlist : (bootData.playlist || "");
    if (!rawPlaylist && bootData.bootstrap) {
        var requestApi = bootData.api || embedUrl;
        var issueRaw = _phcsJsonRequest(requestApi, "POST", JSON.stringify({
            action: "issue",
            bootstrap: bootData.bootstrap,
            turnstile_response: "",
            playlist_format: "hls",
            pretty_url: true,
            path_chunks: true,
            frame_origins: ["https://embed.streamc.xyz"]
        }), {
            "User-Agent": ua,
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Origin": origin,
            "Referer": "https://embed.streamc.xyz/"
        }, 5);

        var issueData = null;
        try { issueData = JSON.parse(issueRaw); } catch (e) {}
        if (issueData && issueData.playlist) rawPlaylist = issueData.playlist;
    }
    if (!rawPlaylist) return null;

    var playlistUrl = _phcsAbsolutizeUrl(embedUrl, rawPlaylist);
    var manifestText = _phcsJsonRequest(playlistUrl, "GET", "", {
        "User-Agent": ua,
        "Accept": "*/*",
        "Origin": origin,
        "Referer": "https://embed.streamc.xyz/"
    }, 5);
    if (!manifestText || manifestText.indexOf("#EXTM3U") === -1) return null;

    var rewritten = _phcsRewriteManifestUrls(manifestText, playlistUrl);
    var safePlaylistUrl = playlistUrl.indexOf(".m3u8") !== -1 ? playlistUrl : (playlistUrl + "#.m3u8");
    return {
        url: safePlaylistUrl,
        baseUrl: playlistUrl,
        m3u8Content: rewritten,
        isEmbed: false,
        mimeType: "application/x-mpegURL",
        headers: {
            "User-Agent": ua,
            "Referer": "https://embed.streamc.xyz/",
            "Origin": origin
        },
        subtitles: subtitles || []
    };
}

function _buildSnifferJsHdc() {
    return [
        "(function() {",
        "  'use strict';",
        "  if (window.__SNIFFER_INIT__) return;",
        "  window.__SNIFFER_INIT__ = true;",
        "",
        "  // Giả lập chạy trong iframe để chặn check: if (window.parent === window) location.replace('https://phimhdc.com/')",
        "  try {",
        "    var fakeParent = { frames: [], postMessage: function(){}, location: { href: 'https://phimnganhdc.com/' } };",
        "    if (window.parent === window) {",
        "      try { Object.defineProperty(window, 'parent', { get: function() { return fakeParent; }, configurable: true }); } catch(e) {}",
        "    }",
        "    if (window.top === window) {",
        "      try { Object.defineProperty(window, 'top', { get: function() { return fakeParent; }, configurable: true }); } catch(e) {}",
        "    }",
        "    try { Object.defineProperty(document, 'referrer', { get: function() { return 'https://phimnganhdc.com/'; }, configurable: true }); } catch(e) {}",
        "  } catch(e) {}",
        "",
        "  // Block redirect về trang chủ và popup ads",
        "  try {",
        "    var allow = function(u) {",
        "      if (!u) return false;",
        "      var s = String(u).toLowerCase().trim();",
        "      if (/^https?:\\/\\/(www\\.)?phim(ngan)?hdc(ss)?\\.com\\/?([?#].*)?$/.test(s)) return false;",
        "      return s.indexOf('streamxemphimhd') !== -1 || s.indexOf('tiktok.phimhdc') !== -1 ||",
        "             s.indexOf('edgeplayer.html') !== -1 || s.indexOf('cloudflare') !== -1 ||",
        "             s.indexOf('blob:') === 0 || s.indexOf('data:') === 0;",
        "    };",
        "    window.open = function(u) { return allow(u) ? window : null; };",
        "    var oa = window.location.assign;",
        "    window.location.assign = function(u) { if (allow(u) && oa) oa.call(window.location, u); };",
        "    var or = window.location.replace;",
        "    window.location.replace = function(u) { if (allow(u) && or) or.call(window.location, u); };",
        "  } catch(e) {}",
        "",
        "  // Dark background",
        "  try {",
        "    var st = document.createElement('style');",
        "    st.textContent = 'html,body{background:#000!important;color:#fff!important}';",
        "    (document.head || document.documentElement).appendChild(st);",
        "  } catch(e) {}",
        "",
        "  var done = false;",
        "  function dispatch(url, hdrs) {",
        "    if (!url || done) return;",
        "    var s = String(url).trim();",
        "    if (s.indexOf('.m3u8') === -1 && s.indexOf('/hls/') === -1 && s.indexOf('master.txt') === -1 && s.indexOf('.mp4') === -1) return;",
        "    done = true;",
        "    try {",
        "      if (window.SnifferBridge && typeof window.SnifferBridge.play === 'function') {",
        "        window.SnifferBridge.play(s, hdrs ? JSON.stringify(hdrs) : '');",
        "      }",
        "    } catch(e) {}",
        "  }",
        "",
        "  // Hook fetch",
        "  try {",
        "    if (window.fetch) {",
        "      var of = window.fetch;",
        "      window.fetch = function() {",
        "        var a = arguments;",
        "        var ru = (typeof a[0] === 'string') ? a[0] : (a[0] && a[0].url ? a[0].url : '');",
        "        if (ru) dispatch(ru);",
        "        return of.apply(this, a).then(function(res) {",
        "          try {",
        "            if (ru.indexOf('do=getVideo') !== -1 && res && res.clone) {",
        "              res.clone().text().then(function(t) {",
        "                try {",
        "                  var d = JSON.parse(t);",
        "                  var u = d.securedLink || d.videoSource || (d.videoSources && d.videoSources[0] ? d.videoSources[0].file : '');",
        "                  if (u) dispatch(u);",
        "                } catch(e) {}",
        "              }).catch(function(){});",
        "            }",
        "          } catch(e) {}",
        "          return res;",
        "        });",
        "      };",
        "    }",
        "  } catch(e) {}",
        "",
        "  // Hook XMLHttpRequest",
        "  try {",
        "    if (typeof XMLHttpRequest !== 'undefined') {",
        "      var oo = XMLHttpRequest.prototype.open;",
        "      var os = XMLHttpRequest.prototype.send;",
        "      XMLHttpRequest.prototype.open = function(m, u) {",
        "        this._ru = u;",
        "        if (u) dispatch(u);",
        "        return oo.apply(this, arguments);",
        "      };",
        "      XMLHttpRequest.prototype.send = function() {",
        "        var self = this;",
        "        var prev = self.onreadystatechange;",
        "        self.onreadystatechange = function() {",
        "          try {",
        "            if (self.readyState === 4 && self.status === 200 && self._ru && self._ru.indexOf('do=getVideo') !== -1) {",
        "              var d = JSON.parse(self.responseText);",
        "              var u = d.securedLink || d.videoSource || (d.videoSources && d.videoSources[0] ? d.videoSources[0].file : '');",
        "              if (u) dispatch(u);",
        "            }",
        "          } catch(e) {}",
        "          if (prev) return prev.apply(this, arguments);",
        "        };",
        "        return os.apply(this, arguments);",
        "      };",
        "    }",
        "  } catch(e) {}",
        "",
        "  // Scan video elements",
        "  var sc = 0;",
        "  var tm = setInterval(function() {",
        "    if (done || sc++ > 30) { clearInterval(tm); return; }",
        "    try {",
        "      var vs = document.querySelectorAll('video');",
        "      for (var i = 0; i < vs.length; i++) {",
        "        if (vs[i].src) dispatch(vs[i].src);",
        "        var ss = vs[i].querySelectorAll('source');",
        "        for (var j = 0; j < ss.length; j++) { if (ss[j].src) dispatch(ss[j].src); }",
        "      }",
        "    } catch(e) {}",
        "  }, 500);",
        "",
        "})();"
    ].join("\n");
}

function parseDetailResponse(html, url) {
    try {
        var pageHtml = html || "";
        var refUrl = getCleanReferer(url || "");

        // Thu thập tất cả các candidate server từ các thẻ data-link VÀ giải mã realObj (_0xS)
        var servers = [];
        var seenLinks = {};
        function _addServer(sName, sLink) {
            if (!sLink || sLink.indexOf("http") !== 0 || seenLinks[sLink]) return;
            seenLinks[sLink] = 1;
            servers.push({ name: sName || "Server", link: sLink });
        }
        var tagMatch = pageHtml.match(/<a[^>]*data-link=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi) || [];
        for (var i = 0; i < tagMatch.length; i++) {
            var t = tagMatch[i];
            var lMatch = t.match(/data-link=["']([^"']+)["']/i);
            if (lMatch && lMatch[1]) {
                _addServer(t.replace(/<[^>]+>/g, "").trim().replace(/\s+/g, " "), lMatch[1].trim());
            }
        }
        try {
            var realM = pageHtml.match(/realObj\s*=\s*JSON\.parse\s*\(\s*atob\s*\(\s*["']([A-Za-z0-9+/=]+)["']\s*\)\s*\)/);
            var saltM = pageHtml.match(/const\s+_0xS\s*=\s*["']([^"']*)["']/);
            var salt = saltM ? saltM[1] : "";
            var decB64 = function(b64) {
                if (typeof BASE64 !== "undefined" && typeof BASE64.decode === "function") return BASE64.decode(b64);
                if (typeof atob === "function") return atob(b64);
                return "";
            };
            var dataMap = null;
            if (realM && realM[1]) {
                try { dataMap = JSON.parse(decB64(realM[1])); } catch (e0) {}
            }
            if (!dataMap) {
                var oM = pageHtml.match(/const\s+_0xData\s*=\s*(\{[\s\S]*?\})\s*;/);
                if (oM && oM[1]) {
                    try { dataMap = JSON.parse(oM[1]); } catch (e1) {}
                }
            }
            if (dataMap && typeof dataMap === "object") {
                for (var dk in dataMap) {
                    if (!Object.prototype.hasOwnProperty.call(dataMap, dk)) continue;
                    var arr = dataMap[dk];
                    if (!Array.isArray(arr)) continue;
                    var rev = arr.join("").split("").reverse().join("");
                    if (salt) rev = rev.split(salt).join("");
                    var u = decB64(rev);
                    if (u && u.indexOf("http") === 0) _addServer("SV-" + dk, u.trim());
                }
            }
        } catch (eDec) {}

        var hdcCandidate = null;
        var tiktokCandidate = null;
        var streamcCandidate = null;
        var otherCandidate = null;

        for (var sIdx = 0; sIdx < servers.length; sIdx++) {
            var item = servers[sIdx];
            var candUrl = item.link;
            if (candUrl.indexOf("streamxemphimhd") !== -1) {
                if (!hdcCandidate) hdcCandidate = item;
            } else if (candUrl.indexOf("tiktok.phimhdc") !== -1 || candUrl.indexOf("tk.") !== -1) {
                if (!tiktokCandidate) tiktokCandidate = item;
            } else if (candUrl.indexOf("streamc.xyz") !== -1) {
                if (!streamcCandidate) streamcCandidate = item;
            } else {
                if (!otherCandidate) otherCandidate = item;
            }
        }

        // 1. Thử TikTok Direct (bóc m3u8Content trực tiếp phát qua ExoPlayer + TiktokPngInterceptor native)
        if (tiktokCandidate) {
            var tkDirect = _phcsResolveTikTokDirect(tiktokCandidate.link, refUrl);
            if (tkDirect && tkDirect.m3u8Content) {
                return JSON.stringify(tkDirect);
            }
        }

        // 2. Thử StreamC trực tiếp (nếu có)
        if (streamcCandidate) {
            var scDirect = _phcsResolveStreamcDirect(streamcCandidate.link, []);
            if (scDirect && scDirect.url) {
                return JSON.stringify(scDirect);
            }
        }

        // 3. Thử TikTok info bóc key & phụ đề nếu chưa có
        var tkInfo = null;
        var tkSubs = [];
        if (tiktokCandidate) {
            tkInfo = _phcsResolveTikTokInfo(tiktokCandidate.link, refUrl);
            if (tkInfo && tkInfo.subtitles) {
                tkSubs = tkInfo.subtitles;
            }
        }

        // 4. Fallback sang server chính (ưu tiên TikTok edgeplayer / StreamC / Other trước play.streamxemphimhd.site bị 403)
        var chosen = tiktokCandidate || streamcCandidate || otherCandidate || hdcCandidate;
        if (chosen) {
            var targetUrl = chosen.link;
            if (chosen === tiktokCandidate && tkInfo && tkInfo.edgeUrl) {
                targetUrl = tkInfo.edgeUrl;
            }
            if (targetUrl.indexOf("player.php") !== -1 && targetUrl.indexOf("link=") !== -1) {
                var pm = targetUrl.match(/[?&]link=([^&#]+)/i);
                if (pm && pm[1]) {
                    var directU = decodeURIComponent(pm[1]);
                    if (directU.indexOf("http") === 0) {
                        return JSON.stringify({
                            url: directU,
                            mimeType: /\.mp4/i.test(directU) ? "video/mp4" : "application/x-mpegURL",
                            isEmbed: false,
                            headers: { "User-Agent": "Mozilla/5.0", "Referer": refUrl || "https://phimnganhdc.com/" },
                            subtitles: tkSubs
                        });
                    }
                }
            }
            return JSON.stringify({
                url: targetUrl,
                mimeType: "text/html",
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
                    "Referer": refUrl || "https://phimnganhdc.com/",
                    "Sniffer": "true",
                    "Stream-Regex": ".*(\\.m3u8|\\.mp4|/hls/|master\\.txt).*",
                    "Custom-Js": _buildSnifferJsHdc(),
                    "Block-Ads": "true"
                },
                subtitles: tkSubs
            });
        }

        // 4. Fallback tìm iframe trực tiếp trong HTML
        var frame = _$(pageHtml).find("iframe").attr("src");
        if (frame) {
            if (frame.indexOf("//") === 0) frame = "https:" + frame;
            return JSON.stringify({
                url: frame,
                mimeType: "text/html",
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                    "Referer": refUrl || "https://phimnganhdc.com/",
                    "Sniffer": "true",
                    "Custom-Js": _buildSnifferJsHdc(),
                    "Block-Ads": "true"
                },
                subtitles: []
            });
        }

        return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
    } catch (e) {
        return JSON.stringify({ url: "", isEmbed: false, headers: {}, subtitles: [] });
    }
}

function parseEmbedResponse(html, url, datasend) {
    try {
        var cleanUrl = url || "";

        // --- STREAMC.XYZ ---
        if (cleanUrl.indexOf("streamc.xyz") !== -1) {
            var scDirect = _phcsResolveStreamcDirect(cleanUrl, []);
            if (scDirect && scDirect.url) {
                return JSON.stringify(scDirect);
            }
        }

        // --- TIKTOK EMBED ---
        if (cleanUrl.indexOf("tiktok.phimhdc") !== -1) {
            var tkDirect = _phcsResolveTikTokDirect(cleanUrl);
            if (tkDirect && tkDirect.m3u8Content) {
                return JSON.stringify(tkDirect);
            }
            var tkInfo = _phcsResolveTikTokInfo(cleanUrl);
            if (tkInfo && tkInfo.edgeUrl) {
                return JSON.stringify({
                    url: tkInfo.edgeUrl,
                    mimeType: "text/html",
                    isEmbed: false,
                    headers: {
                        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
                        "Referer": "https://phimnganhdc.com/",
                        "Sniffer": "true",
                        "Custom-Js": _buildSnifferJsHdc(),
                        "Block-Ads": "true"
                    },
                    subtitles: tkInfo.subtitles || []
                });
            }
        }

        // --- STREAMXEMPHIMHD: getVideo JSON response ---
        if (cleanUrl.indexOf("do=getVideo") !== -1 || (html && html.indexOf("securedLink") !== -1 && html.indexOf("hls") !== -1)) {
            var jData = JSON.parse(html);
            var streamUrl = jData.securedLink || jData.videoSource || (jData.videoSources && jData.videoSources.length > 0 ? jData.videoSources[0].file : "");
            if (streamUrl) {
                return JSON.stringify({
                    url: streamUrl,
                    isEmbed: false,
                    mimeType: "application/x-mpegURL",
                    headers: {
                        "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36",
                        "Referer": "https://play.streamxemphimhd.site/",
                        "Origin": "https://play.streamxemphimhd.site"
                    },
                    subtitles: []
                });
            }
        }

        // Generic iframe fallback
        var frame = _$(html).find("iframe").attr("src");
        if (frame) {
            if (frame.indexOf("//") === 0) frame = "https:" + frame;
            return JSON.stringify({
                url: frame,
                mimeType: "text/html",
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                    "Referer": getCleanReferer(cleanUrl),
                    "Sniffer": "true",
                    "Custom-Js": _buildSnifferJsHdc(),
                    "Block-Ads": "true"
                },
                subtitles: []
            });
        }

        if (cleanUrl && cleanUrl.indexOf("http") === 0) {
            return JSON.stringify({
                url: cleanUrl,
                mimeType: "text/html",
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
                    "Referer": getCleanReferer(cleanUrl),
                    "Sniffer": "true",
                    "Custom-Js": _buildSnifferJsHdc(),
                    "Block-Ads": "true"
                },
                subtitles: []
            });
        }

        return JSON.stringify({ 
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
            mimeType: "video/mp4", 
            isEmbed: false, 
            headers: {}, 
            subtitles: [] 
        });
    } catch (e) {
        return JSON.stringify({ 
            url: "https://vaxplugin.alokillgtv.workers.dev/blankvd.mp4", 
            mimeType: "video/mp4", 
            isEmbed: false, 
            headers: {}, 
            subtitles: [] 
        });
    }
}



function runJS() {
    return `
HTMLRAW = 0; // Lấy html raw để coi thử
BODYRAW = 0; //lấy body để coi thử
CSSBLOCK = 1; // bật tắt css block
VIDEOEND = 0; // ngưng phát video nếu ko có link
NUMBERRAW = 0; // Số lần cho in html
HOOK_NETWORK_AND_DOM = 1; // Hook bằng xhr hoặc dom

(function() {
    'use strict';
    
    console.log("[Anti-Redirect] Đã kích hoạt bảo vệ!");

    // 1. Chặn window.open (chặn mở tab/popup mới)
    window.open = function(url, target, features) {
        console.log("[Anti-Redirect] Đã chặn window.open ->", url);
        return null; // Trả về null để vô hiệu hóa
    };

    // 2. Chặn các phương thức chuyển hướng location
    try {
        var initialOrigin = window.location.origin;

        window.location.assign = function(url) {
            console.log("[Anti-Redirect] Đã chặn location.assign ->", url);
        };
        
        window.location.replace = function(url) {
            console.log("[Anti-Redirect] Đã chặn location.replace ->", url);
        };

        var originalLocation = window.location;
        Object.defineProperty(window, 'location', {
            configurable: true,
            enumerable: true,
            get: function() {
                return originalLocation;
            },
            set: function(val) {
                console.log("[Anti-Redirect] Đã chặn đổi location.href ->", val);
                return originalLocation.href;
            }
        });
    } catch (e) {
        console.log("[Anti-Redirect Warning] Không thể khóa location descriptor:", e.message);
    }

    // 3. Chặn sự kiện trước/khi chuyển trang (beforeunload trap)
    window.addEventListener('beforeunload', function(e) {
        e.stopPropagation();
    }, true);

    // 4. Bắt và chặn click vào thẻ <a> mở tab mới
    document.addEventListener('click', function(e) {
        var target = e.target;
        while (target && target.tagName !== 'A') {
            target = target.parentNode;
        }

        if (target && target.tagName === 'A') {
            var href = target.getAttribute('href');
            var targetAttr = target.getAttribute('target');

            if (targetAttr === '_blank' || (href && href.startsWith('javascript:'))) {
                console.log("[Anti-Redirect] Đã chặn click thẻ A nguy hiểm ->", href);
                e.preventDefault();
                e.stopPropagation();
                return false;
            }
        }
    }, true);

    // 5. Chặn tự động submit Form nhảy trang quảng cáo
    document.addEventListener('submit', function(e) {
        var form = e.target;
        if (form && form.getAttribute('target') === '_blank') {
            console.log("[Anti-Redirect] Đã chặn Form submit _blank");
            e.preventDefault();
            e.stopPropagation();
        }
    }, true);

})();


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

function envideo(){
  if(VIDEOEND == 1){
    window.SnifferBridge.play("https://google.com", "");
  }
}
  
(function injectCSS() {
  try {
    const cssStyle = "body,html,*{display:none!important,backgroud:black!important;opacity:0!important;z-index:-999999}";
    const styleElement = document.createElement('style');
    styleElement.type = 'text/css';
    styleElement.setAttribute('data-injected-by', 'custom-script');

    if (styleElement.styleSheet) {
      styleElement.styleSheet.cssText = cssStyle;
    } else {
      if(CSSBLOCK == 1){
        styleElement.appendChild(document.createTextNode(cssStyle));
      }
    }

    const targetNode = document.head || document.getElementsByTagName('head')[0] || document.documentElement;

    if (targetNode) {
      if(CSSBLOCK == 1){
        targetNode.appendChild(styleElement);
        bridgeLog("Chèn css ngay lập tức.")
      }
    } else {
      document.addEventListener('DOMContentLoaded', function () {
        (document.head || document.documentElement).appendChild(styleElement);
        setTimeout(function(){
          if(HTMLRAW == 1 && NUMBERRAW == 0){
            NUMBERRAW = 1;
            if(BODYRAW == 1){
              var rawhtml = document.getElementsByTagName("body")[0].outerHTML;
              bridgeLog("RAWHTML: " + rawhtml)
            }
            else{
              var rawhtml = document.getElementsByTagName("html")[0].outerHTML;
              bridgeLog("RAWHTML: " + rawhtml)
            }
          }
        },2000)
        bridgeLog("Chèn Css sau khi load xong")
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
  var domScanInterval = null;

  bridgeLog("Đang tiến hành tìm link Video, xin chờ....", true);

  timeoutTimer = setTimeout(function() {
    if (hasDispatchedAny === 0 && isFinished === 0) {
      isFinished = 1;
      if (domScanInterval) clearInterval(domScanInterval);
      bridgeLog("❌ [TIMEOUT] Đã quá 20 giây nhưng không tìm thấy M3U8/Blob!", false);
      bridgeLog("Không tìm thấy link video (Hết thời gian 20s).", true);
      
      if (window.SnifferBridge && typeof window.SnifferBridge.play === 'function') {
        envideo();
      }
    }
  }, 20000);

  function stopTimeout() {
    if (timeoutTimer) {
      clearTimeout(timeoutTimer);
      timeoutTimer = null;
    }
    if (domScanInterval) {
      clearInterval(domScanInterval);
      domScanInterval = null;
    }
  }

  function isValidM3U8(content) {
    if (typeof content !== 'string') return false;
    var trimmed = content.trim();
    return trimmed.indexOf('#EXTM3U') === 0 && 
          (trimmed.indexOf('#EXTINF') !== -1 || trimmed.indexOf('#EXT-X-STREAM-INF') !== -1);
  }

  function dispatchM3u8ToApp(m3u8Content) {
    if (!m3u8Content || hasDispatchedAny === 1) return;
    hasDispatchedAny = 1;
    isFinished = 1;
    stopTimeout();

    bridgeLog('🎯 [LOCAL-DISPATCH] Đã tìm thấy M3U8! Đang nạp vào Local Player...');
    bridgeLog("🎯 Bắt link thành công! Đang phát video...", true);

    try {
      if (window.SnifferBridge && typeof window.SnifferBridge.playM3u8Content === 'function') {
        window.SnifferBridge.playM3u8Content(m3u8Content, window.location.href);
      } else {
        bridgeLog('❌ SnifferBridge.playM3u8Content không khả dụng!');
      }
    } catch(e) {
      bridgeLog('❌ [DISPATCH ERROR]: ' + e.message);
    }
  }

  // =========================================================================
  // HOOK NETWORK (FETCH / XHR) VÀ SCAN DOM KHI HOOK_NETWORK_AND_DOM = 1
  // =========================================================================
  if (HOOK_NETWORK_AND_DOM === 1) {
    // 1. Hook Fetch API để chặn và bắt tập tin .m3u8 được tải qua Fetch
    try {
      if (typeof window.fetch !== 'undefined') {
        var originalFetch = window.fetch;
        window.fetch = function() {
          var args = arguments;
          return originalFetch.apply(this, args).then(function(response) {
            if (isFinished === 0 && response && response.clone) {
              var url = (typeof args[0] === 'string') ? args[0] : (args[0] && args[0].url ? args[0].url : '');
              var clone = response.clone();
              clone.text().then(function(text) {
                if (isValidM3U8(text)) {
                  bridgeLog('🎯 [NETWORK-FETCH] Tìm thấy M3U8 từ Fetch Request: ' + url);
                  dispatchM3u8ToApp(text);
                }
              }).catch(function(){});
            }
            return response;
          });
        };
        bridgeLog('🚀 [INIT] Đã Hook Fetch thành công.');
      }
    } catch (e) {
      bridgeLog('❌ [HOOK-FETCH-ERROR]: ' + e.message);
    }

    // 2. Hook XMLHttpRequest (XHR) để bắt tập tin .m3u8 được tải qua AJAX
    try {
      if (typeof XMLHttpRequest !== 'undefined') {
        var originalXHR = XMLHttpRequest.prototype.open;
        var originalSend = XMLHttpRequest.prototype.send;

        XMLHttpRequest.prototype.open = function(method, url) {
          this._url = url;
          return originalXHR.apply(this, arguments);
        };

        XMLHttpRequest.prototype.send = function() {
          this.addEventListener('load', function() {
            if (isFinished === 0 && this.responseText) {
              if (isValidM3U8(this.responseText)) {
                bridgeLog('🎯 [NETWORK-XHR] Tìm thấy M3U8 từ XHR Request: ' + (this._url || ''));
                dispatchM3u8ToApp(this.responseText);
              }
            }
          });
          return originalSend.apply(this, arguments);
        };
        bridgeLog('🚀 [INIT] Đã Hook XHR thành công.');
      }
    } catch (e) {
      bridgeLog('❌ [HOOK-XHR-ERROR]: ' + e.message);
    }

    // 3. Đọc DOM định kỳ để tìm thẻ <video> đã gán link Blob sẵn
    domScanInterval = setInterval(function() {
      if (isFinished === 1) return;
      var videos = document.getElementsByTagName('video');
      for (var i = 0; i < videos.length; i++) {
        var src = videos[i].src || videos[i].currentSrc;
        if (src && src.startsWith('blob:')) {
          bridgeLog('🔍 [DOM-SCAN] Đã phát hiện thẻ Video chứa Blob URL: ' + src);
          // Lưu ý: Nếu muốn gửi trực tiếp URL blob này về App phát lại trong WebView
          // bạn có thể thêm hàm gọi SnifferBridge tương ứng ở đây.
        }
      }
    }, 1000);
  }

  // =========================================================================
  // HOOK URL.createObjectURL (GIỮ NGUYÊN TỪ SCRIPT CŨ)
  // =========================================================================
  try {
    if (typeof URL !== 'undefined' && URL.createObjectURL) {
      var originalCreateObjectURL = URL.createObjectURL;
      
      URL.createObjectURL = function(blob) {
        var blobUrl = originalCreateObjectURL.apply(this, arguments);

        if (isFinished === 0 && blob && (blob instanceof Blob || blob instanceof File)) {
          var processContent = function(content) {
            if (isValidM3U8(content)) {
              bridgeLog('🎯 [FOUND-BLOB]: Phát hiện M3U8 từ Blob RAM!');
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
      
      bridgeLog('🚀 [INIT] Đã Hook URL.createObjectURL thành công.');
      setTimeout(function(){
          if(HTMLRAW == 1 && NUMBERRAW == 0){
            NUMBERRAW = 1;
            if(BODYRAW == 1){
              var rawhtml = document.getElementsByTagName("body")[0].outerHTML;
              bridgeLog("RAWHTML: " + rawhtml)
            }
            else{
              var rawhtml = document.getElementsByTagName("html")[0].outerHTML;
              bridgeLog("RAWHTML: " + rawhtml)
            }
          }
        },2000)
    }
  } catch (e) {
    bridgeLog('❌ [INIT-ERROR]: ' + e.message);
  }
})();
  `;
}

//BASEURL = "https://phimnganhdc.com";
//var html = outerHTML;
//var $url = "https://phimnganhdc.com/hot-babe-remy-cheats-with-bbc/";
//JSON.parse(parseDetailResponse(html, url))

function sortEpisodesByName(data) {
    if (!Array.isArray(data)) return data;

    // 1. Sắp xếp lại danh sách server: Server có tên chứa "vietsub" xuống dưới cùng
    data.sort((a, b) => {
        const nameA = (a.name || "").toLowerCase();
        const nameB = (b.name || "").toLowerCase();

        const isVietsubA = nameA.includes("vietsub");
        const isVietsubB = nameB.includes("vietsub");

        if (isVietsubA && !isVietsubB) return 1;  // a chứa vietsub -> đẩy xuống dưới
        if (!isVietsubA && isVietsubB) return -1; // b chứa vietsub -> đẩy b xuống dưới (a lên trên)
        return 0; // Nếu cả 2 cùng chứa hoặc cùng không chứa thì giữ nguyên vị trí
    });

    // 2. Sắp xếp danh sách tập theo số tập (như cũ)
    data.forEach(server => {
        if (server.episodes && Array.isArray(server.episodes)) {
            server.episodes.sort((a, b) => {
                const matchA = (a.name || "").match(/Tập\s*(\d+)/i);
                const matchB = (b.name || "").match(/Tập\s*(\d+)/i);
                
                const numA = matchA ? parseInt(matchA[1], 10) : 0;
                const numB = matchB ? parseInt(matchB[1], 10) : 0;
                
                return numA - numB;
            });
        }
    });

    return data;
}



function decodeHTMLEntities(text) {
    if (!text) return "";
    return text
        .replace(/&amp;/g, '&')
        .replace(/&lt;/g, '<')
        .replace(/&gt;/g, '>')
        .replace(/&quot;/g, '"')
        .replace(/&#39;/g, "'")
        .replace(/&#x27;/g, "'");
}

function parseCategoriesResponse(apiResponseJson) {
    var listurl = getLISTmenu();
    var menulist = buildMenu(listurl);
    return JSON.stringify(menulist);
}

function parseCountriesResponse(html) { return "[]"; }
function parseYearsResponse(html) { return "[]"; }

function getLISTmenu() {
    return `
/the-loai/phim-bo@@Phim Bộ
/quoc-gia/han-quoc@@Hàn quốc
/quoc-gia/trung-quoc@@Trung Quốc
/quoc-gia/thai-lan@@Thái Lan
/the-loai/huyen-huyen@@Huyền Huyễn
/the-loai/tien-hiep@@Tiên Hiệp
/the-loai/xuyen-khong@@Xuyên Không
/the-loai/chuyen-the@@Chuyển Thể
/the-loai/boy-love@@Boylove
/the-loai/pha-an@@Phá Án
/the-loai/boy-love@@Boyloves
/the-loai/dan-quoc@@Dân Quốc
/the-loai/y-khoa@@Y Khoa
/the-loai/ngon-tinh@@Ngôn Tình
/the-loai/nguoc-luyen@@Ngược Luyến
/the-loai/nghe-nghiep@@Nghề Nghiệp
/the-loai/do-thi@@Đô Thị
/the-loai/hien-dai@@Hiện Đại
/the-loai/toi-pham@@Tội Phạm
/the-loai/lang-man@@Lãng Mạn
/the-loai/phim-hai@@Phim Hài
/the-loai/khoa-hoc-vien-tuong@@Khoa Học Viễn Tưởng
/the-loai/gia-tuong@@Giả Tưởng
/the-loai/gay-can@@Gây Cấn
/the-loai/lich-su@@Lịch Sử
/the-loai/xuyen-sach@@Xuyên Sách
/the-loai/he-thong@@Hệ Thống
/the-loai/bao-thu@@Báo Thù
/the-loai/ky-ao@@Kỳ Ảo
/the-loai/ngot-sung@@Ngọt Sủng
/the-loai/va-mat-tra-nam@@Vả Mặt Tra Nam
/the-loai/trong-sinh@@Trọng Sinh
/the-loai/co-con@@Có con
/the-loai/cuoi-truoc-yeu-sau@@Cưới Trước Yêu Sau
/the-loai/truy-the@@Truy Thê
/the-loai/hanh-dong@@Hành động
/the-loai/hai-huoc@@Hài hước
/the-loai/hoc-duong@@Học đường
/the-loai/co-trang@@Cổ trang
/the-loai/kinh-di@@Kinh dị
/the-loai/tinh-cam@@Tình cảm
/the-loai/vo-thuat@@Võ thuật
/the-loai/phieu-luu@@Phiêu lưu
/the-loai/vien-tuong@@Viễn tưởng
/the-loai/chinh-kich@@Chính kịch
/the-loai/the-thao@@Thể thao
/the-loai/am-nhac@@Âm nhạc
/the-loai/khoa-hoc@@Khoa học
/the-loai/tam-ly@@Tâm lý
/the-loai/hinh-su@@Hình sự
/the-loai/bi-an@@Bí ẩn
/the-loai/gia-dinh@@Gia đình
/the-loai/hoat-hinh@@Hoạt hình
/the-loai/tv-shows@@TV Shows
`
}


// Hàm tách menu bằng list - ĐÃ TỐI ƯU: Không dùng Regex lặp để tránh treo app
function buildMenu(listurl) {
    let menulist = [];
    if (!listurl) return menulist;
    
    let lines = listurl.split('\n');
    for (let i = 0; i < lines.length; i++) {
        let line = lines[i].trim();
        if (!line || line.indexOf('@@') === -1) continue;
        
        let parts = line.split('@@');
        let link = parts[0] ? parts[0].trim() : "";
        let name = parts[1] ? parts[1].trim() : "";
        let check = parts[2] ? parts[2].trim() : undefined;

        if (!link || !name) continue;

        let item = {};
        if (check === "false") {
            item = { "slug": link, "title": name, "type": "Horizontal" };
        } else if (check === "true") {
            item = { "slug": link, "title": name, "type": "Grid" };
        } else {
            item = { "slug": link, "name": name };
        }
        menulist.push(item);
    }
    return menulist;
}
function _$(htmlOrBlock) {
    // 🔥 SỬA LỖI CHÍ MẠNG: Nếu vô tình bọc _$(this), trả về chính nó luôn chứ không bọc đè Object
    if (htmlOrBlock && typeof htmlOrBlock === 'object' && htmlOrBlock.elements) {
        return htmlOrBlock;
    }

    var instance = {
        sourceHtml: typeof htmlOrBlock === 'string' ? htmlOrBlock : '',
        elements: Array.isArray(htmlOrBlock) ? htmlOrBlock : (htmlOrBlock ? [htmlOrBlock] : []),

        find: function(selector) {
            var results = [];
            var contentFilter = "";
            if (selector.indexOf(":content(") !== -1) {
                var contentMatch = selector.match(/:content\((?:"([^"]*)"|'([^']*)'|([^)]*))\)/);
                if (contentMatch) {
                    contentFilter = contentMatch[1] || contentMatch[2] || contentMatch[3] || "";
                    selector = selector.replace(/:content\((?:"[^"]*"|'[^']*'|[^)]*)\)/, "");
                }
            }

            var attrNameFilter = "";
            var attrValueFilter = "";
            var hasAttrFilter = false;
            var attrMatch = selector.match(/\[([a-zA-Z0-9_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\]"']*))\]/);
            if (attrMatch) {
                hasAttrFilter = true;
                attrNameFilter = attrMatch[1];
                attrValueFilter = attrMatch[2] || attrMatch[3] || attrMatch[4] || "";
                selector = selector.replace(/\[.*?\]/, "");
            }

            var notSelector = "";
            if (selector.indexOf(":not(") !== -1) {
                var notMatch = selector.match(/:not\(([^)]+)\)/);
                if (notMatch) {
                    notSelector = notMatch[1];
                    selector = selector.replace(/:not\([^)]+\)/, "");
                }
            }

            var isFirstFilter = selector.indexOf(":first") !== -1;
            var isLastFilter = selector.indexOf(":last") !== -1;
            selector = selector.replace(/:first|:last/g, "");

            var isClass = selector.indexOf('.') === 0;
            var isId = selector.indexOf('#') === 0;
            var isAttrOnly = (selector === "" && hasAttrFilter);

            var targetClasses = [];
            var targetId = "";
            var targetTagName = "";

            if (isClass) {
                targetClasses = selector.split('.').filter(function(c) { return c.length > 0; });
            } else if (isId) {
                targetId = selector.substring(1);
            } else if (!isAttrOnly) {
                targetTagName = selector.toLowerCase();
            }

            for (var i = 0; i < this.elements.length; i++) {
                var currentHtml = this.elements[i];
                var pos = 0;
                var subResults = [];

                while ((pos = currentHtml.indexOf('<', pos)) !== -1) {
                    if (currentHtml.charAt(pos + 1) === '/' || currentHtml.charAt(pos + 1) === '!') {
                        pos++;
                        continue;
                    }

                    var endOpenTag = currentHtml.indexOf('>', pos);
                    if (endOpenTag === -1) break;

                    var fullOpenTag = currentHtml.substring(pos, endOpenTag + 1);
                    var spacePos = fullOpenTag.indexOf(' ');
                    var currentTagName = "";
                    if (spacePos === -1) {
                        currentTagName = fullOpenTag.substring(1, fullOpenTag.length - 1).toLowerCase();
                    } else {
                        currentTagName = fullOpenTag.substring(1, spacePos).toLowerCase();
                    }

                    var isMatched = false;

                    if (isClass) {
                        var classMatchStr = "";
                        var classPos = fullOpenTag.indexOf('class="');
                        if (classPos !== -1) {
                            var startQuote = classPos + 7;
                            classMatchStr = fullOpenTag.substring(startQuote, fullOpenTag.indexOf('"', startQuote));
                        } else {
                            classPos = fullOpenTag.indexOf("class='");
                            if (classPos !== -1) {
                                var startQuote = classPos + 7;
                                classMatchStr = fullOpenTag.substring(startQuote, fullOpenTag.indexOf("'", startQuote));
                            }
                        }
                        if (classMatchStr) {
                            var currentClasses = classMatchStr.split(/\s+/);
                            var matchCount = 0;
                            for (var c = 0; c < targetClasses.length; c++) {
                                if (currentClasses.indexOf(targetClasses[c]) !== -1) matchCount++;
                            }
                            if (matchCount === targetClasses.length) isMatched = true;
                        }
                    } else if (isId) {
                        var idMatchStr = "";
                        var idPos = fullOpenTag.indexOf('id="');
                        if (idPos !== -1) {
                            var startQuote = idPos + 4;
                            idMatchStr = fullOpenTag.substring(startQuote, fullOpenTag.indexOf('"', startQuote));
                        } else {
                            idPos = fullOpenTag.indexOf("id='");
                            if (idPos !== -1) {
                                var startQuote = idPos + 4;
                                idMatchStr = fullOpenTag.substring(startQuote, fullOpenTag.indexOf("'", startQuote));
                            }
                        }
                        if (idMatchStr === targetId) isMatched = true;
                    } else if (isAttrOnly) {
                        isMatched = true;
                    } else {
                        if (currentTagName === targetTagName) isMatched = true;
                    }

                    if (isMatched && hasAttrFilter) {
                        var searchStr1 = attrNameFilter + '="' + attrValueFilter + '"';
                        var searchStr2 = attrNameFilter + "='" + attrValueFilter + "'";
                        if (fullOpenTag.indexOf(searchStr1) === -1 && fullOpenTag.indexOf(searchStr2) === -1) {
                            isMatched = false;
                        }
                    }

                    if (isMatched) {
                        var startTagPos = pos;
                        var endTagPos = endOpenTag + 1;
                        var selfClosingTags = ['img', 'source', 'input', 'br', 'hr', 'link', 'meta'];

                        if (selfClosingTags.indexOf(currentTagName) === -1 && fullOpenTag.indexOf('/>') === -1) {
                            var depth = 1;
                            var scanPos = endOpenTag + 1;
                            var openStr = '<' + currentTagName;
                            var closeStr = '</' + currentTagName + '>';

                            while (depth > 0 && scanPos < currentHtml.length) {
                                var nextOpen = currentHtml.indexOf(openStr, scanPos);
                                var nextClose = currentHtml.indexOf(closeStr, scanPos);
                                if (nextClose === -1) { scanPos = currentHtml.length; break; }

                                if (nextOpen !== -1 && nextOpen < nextClose) {
                                    depth++;
                                    scanPos = nextOpen + openStr.length;
                                } else {
                                    depth--;
                                    scanPos = nextClose + closeStr.length;
                                    if (depth === 0) endTagPos = nextClose + closeStr.length;
                                }
                            }
                        }

                        var foundBlock = currentHtml.substring(startTagPos, endTagPos);

                        if (contentFilter) {
                            var pureText = foundBlock.replace(/<[^>]+>/g, "").trim();
                            if (pureText.indexOf(contentFilter) === -1) {
                                pos = endTagPos;
                                continue;
                            }
                        }

                        if (notSelector) {
                            var isNotClass = notSelector.indexOf('.') === 0;
                            var isNotId = notSelector.indexOf('#') === 0;
                            var notValue = notSelector.substring(1);

                            var hasNot = false;
                            if (isNotClass && fullOpenTag.indexOf('class="') !== -1 && fullOpenTag.indexOf(notValue) !== -1) hasNot = true;
                            if (isNotId && fullOpenTag.indexOf('id="') !== -1 && fullOpenTag.indexOf(notValue) !== -1) hasNot = true;

                            if (!hasNot) subResults.push(foundBlock);
                        } else {
                            subResults.push(foundBlock);
                        }

                        pos = endTagPos;
                    } else {
                        pos++;
                    }
                }

                if (isFirstFilter && subResults.length > 0) subResults = [subResults[0]];
                if (isLastFilter && subResults.length > 0) subResults = [subResults[subResults.length - 1]];

                results = results.concat(subResults);
            }

            var newInstance = _$(results);
            newInstance.sourceHtml = this.sourceHtml || currentHtml;
            return newInstance;
        },

        // 🎯 CHUẨN HÓA HÀM EACH: Hỗ trợ cả 2 cách viết (gọi thẳng `this` hoặc bọc `_$(el)`)
        each: function(callback) {
            for (var i = 0; i < this.elements.length; i++) {
                var childInstance = _$(this.elements[i]);
                childInstance.sourceHtml = this.sourceHtml;
                
                // Chuẩn jQuery: truyền vào (index, rawHtmlString)
                // Context 'this' vẫn giữ nguyên là childInstance để gọi trực tiếp phương thức
                callback.call(childInstance, i, this.elements[i]);
            }
            return this;
        },

        eq: function(index) {
            if (index < 0) index = this.elements.length + index;
            var matchedElement = this.elements[index];
            this.elements = matchedElement ? [matchedElement] : [];
            return this;
        },

        attr: function(attrName) {
            if (this.elements.length === 0) return "";
            var elem = this.elements[0];
            var searchStr = attrName + '="';
            var pos = elem.indexOf(searchStr);
            if (pos === -1) {
                searchStr = attrName + "='";
                pos = elem.indexOf(searchStr);
            }
            if (pos === -1) return "";

            var start = pos + searchStr.length;
            var quoteType = elem.charAt(start - 1);
            var end = elem.indexOf(quoteType, start);
            return end === -1 ? "" : elem.substring(start, end);
        },

        html: function() {
            if (this.elements.length === 0) return "";
            var elem = this.elements[0];
            var start = elem.indexOf('>') + 1;
            var end = elem.lastIndexOf('</');
            if (start > 0 && end > start) return elem.substring(start, end);
            return "";
        },

        text: function() {
            if (this.elements.length === 0) return "";
            var elem = this.elements[0];
            var start = elem.indexOf('>') + 1;
            var end = elem.lastIndexOf('</');
            if (start > 0 && end > start) {
                var content = elem.substring(start, end);
                return content.replace(/<\/?[^>]+(>|$)/g, "").trim();
            }
            return "";
        },

        next: function() {
            var results = [];
            if (!this.sourceHtml) return this;
            for (var i = 0; i < this.elements.length; i++) {
                var elem = this.elements[i];
                var idx = this.sourceHtml.indexOf(elem);
                if (idx === -1) continue;

                var scanPos = idx + elem.length;
                var nextOpen = this.sourceHtml.indexOf('<', scanPos);
                if (nextOpen !== -1) {
                    if (this.sourceHtml.charAt(nextOpen + 1) === '/') continue;

                    var endOpenTag = this.sourceHtml.indexOf('>', nextOpen);
                    if (endOpenTag === -1) continue;

                    var fullOpenTag = this.sourceHtml.substring(nextOpen, endOpenTag + 1);
                    var spacePos = fullOpenTag.indexOf(' ');
                    var currentTagName = (spacePos === -1) ? fullOpenTag.substring(1, fullOpenTag.length - 1).toLowerCase() : fullOpenTag.substring(1, spacePos).toLowerCase();

                    var startTagPos = nextOpen;
                    var endTagPos = endOpenTag + 1;
                    var selfClosingTags = ['img', 'source', 'input', 'br', 'hr', 'link', 'meta'];

                    if (selfClosingTags.indexOf(currentTagName) === -1 && fullOpenTag.indexOf('/>') === -1) {
                        var depth = 1;
                        var sPos = endOpenTag + 1;
                        var openStr = '<' + currentTagName;
                        var closeStr = '</' + currentTagName + '>';

                        while (depth > 0 && sPos < this.sourceHtml.length) {
                            var nOpen = this.sourceHtml.indexOf(openStr, sPos);
                            var nClose = this.sourceHtml.indexOf(closeStr, sPos);
                            if (nClose === -1) break;

                            if (nOpen !== -1 && nOpen < nClose) {
                                depth++;
                                sPos = nOpen + openStr.length;
                            } else {
                                depth--;
                                sPos = nClose + closeStr.length;
                                if (depth === 0) endTagPos = nClose + closeStr.length;
                            }
                        }
                    }
                    results.push(this.sourceHtml.substring(startTagPos, endTagPos));
                }
            }
            var nextInstance = _$(results);
            nextInstance.sourceHtml = this.sourceHtml;
            this.elements = results;
            return this;
        },

        parent: function() {
            var results = [];
            if (!this.sourceHtml) return this;
            for (var i = 0; i < this.elements.length; i++) {
                var elem = this.elements[i];
                var idx = this.sourceHtml.indexOf(elem);
                if (idx <= 0) continue;

                var scanPos = idx - 1;
                while (scanPos >= 0) {
                    var openTagPos = this.sourceHtml.lastIndexOf('<', scanPos);
                    if (openTagPos === -1) break;

                    if (this.sourceHtml.charAt(openTagPos + 1) !== '/' && this.sourceHtml.charAt(openTagPos + 1) !== '!') {
                        var endOpenTag = this.sourceHtml.indexOf('>', openTagPos);
                        if (endOpenTag !== -1 && endOpenTag > openTagPos) {
                            var fullOpenTag = this.sourceHtml.substring(openTagPos, endOpenTag + 1);
                            var spacePos = fullOpenTag.indexOf(' ');
                            var currentTagName = (spacePos === -1) ? fullOpenTag.substring(1, fullOpenTag.length - 1).toLowerCase() : fullOpenTag.substring(1, spacePos).toLowerCase();

                            var endTagPos = endOpenTag + 1;
                            var selfClosingTags = ['img', 'source', 'input', 'br', 'hr', 'link', 'meta'];

                            if (selfClosingTags.indexOf(currentTagName) === -1 && fullOpenTag.indexOf('/>') === -1) {
                                var depth = 1;
                                var sPos = endOpenTag + 1;
                                var openStr = '<' + currentTagName;
                                var closeStr = '</' + currentTagName + '>';

                                while (depth > 0 && sPos < this.sourceHtml.length) {
                                    var nOpen = this.sourceHtml.indexOf(openStr, sPos);
                                    var nClose = this.sourceHtml.indexOf(closeStr, sPos);
                                    if (nClose === -1) break;

                                    if (nOpen !== -1 && nOpen < nClose) {
                                        depth++;
                                        sPos = nOpen + openStr.length;
                                    } else {
                                        depth--;
                                        sPos = nClose + closeStr.length;
                                        if (depth === 0) endTagPos = nClose + closeStr.length;
                                    }
                                }
                            }

                            if (endTagPos >= idx + elem.length) {
                                var parentBlock = this.sourceHtml.substring(openTagPos, endTagPos);
                                if (results.indexOf(parentBlock) === -1) results.push(parentBlock);
                                break;
                            }
                        }
                    }
                    scanPos = openTagPos - 1;
                }
            }
            var parentInstance = _$(results);
            parentInstance.sourceHtml = this.sourceHtml;
            this.elements = results;
            return this;
        }
    };

    return instance;
};
