/**
 * Plugin VAAPP: Coi Gì Đấy (Shorts / Reels)
 * Nguồn dữ liệu: Cloudflare D1 (Đồng bộ qua Userscript)
 * Trình phát: Webview Embed Facebook Reels & YouTube Iframe
 */

BASEURL = "https://coigiday.xyz";
BASESOURCE = "";
var D1_API = "https://data.drivepcthuan.workers.dev";

function getManifest() {
    return JSON.stringify({
        "id": "coigiday",
        "name": "Coi Gì Đấy",
        "version": "1.4",
        "info": "Phim ngắn 3D & Reels (Hỗ trợ ExoPlayer MP4 Facebook CDN & YouTube)",
        "BASEURL": "https://coigiday.xyz",
        "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/coigiday.png",
        "headers": {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
        },
        "isEnabled": true,
        "isAdult": false,
        "adblock": true,
        "type": "MOVIE",
       "layoutType":"HORIZONTAL",
        "author": "alokillgtv",
        "backgroundWebView": false,
        "sniffer": true,
        "playerType": "auto"
    });
}

function getHomeSections() {
    return JSON.stringify([{
        slug: 'home',
        title: 'Mới Cập Nhật',
        type: 'Grid',
        path: ''
    }]);
}

function getPrimaryCategories() {
    return JSON.stringify([
        { name: 'Đồ Họa 3D', slug: 'Đồ Họa 3D' },
        { name: 'Tu Tiên', slug: 'Tu Tiên' },
        { name: 'Hài Hước', slug: 'Hài Hước' },
        { name: 'Xuyên Không', slug: 'Xuyên Không' },
        { name: 'Main Có Não', slug: 'Main Có Não' },
        { name: 'Vả Mặt', slug: 'Vả mặt' }
    ]);
}

function getUrlList(slug, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = filters.page || 1;
    var cat = (slug === '' || slug === 'home') ? 'home' : slug;

    return D1_API + "/api/list?plugin=coigiday&category=" + encodeURIComponent(cat) + "&page=" + page;
}

function getUrlSearch(keyword, filtersJson) {
    var filters = JSON.parse(filtersJson || "{}");
    var page = filters.page || 1;
    return D1_API + "/api/list?plugin=coigiday&category=home&page=" + page;
}

function getUrlDetail(slug, datasend) {
    console.log("[CoiGiDay] getUrlDetail slug: " + slug);
    if (!slug) return "";

    // 1. Nếu là tập Facebook
    if (slug.indexOf("facebook.com") > -1 || slug.indexOf("fb.watch") > -1) {
        var cleanFbUrl = slug.trim();

        // NẾU slug đã là URL iframe embed (ví dụ do D1 lưu dạng embed trước đó)
        // -> Trích xuất URL gốc của reel / video từ tham số href=
        if (cleanFbUrl.indexOf("/plugins/video.php") > -1) {
            var hrefMatch = cleanFbUrl.match(/[?&]href=([^&]+)/i);
            if (hrefMatch && hrefMatch[1]) {
                cleanFbUrl = decodeURIComponent(hrefMatch[1]);
            }
        }

        var embedUrl = "https://www.facebook.com/plugins/video.php?height=314&href=" + encodeURIComponent(cleanFbUrl) + "&show_text=false&width=560&t=0";
        var headers = "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36\nReferer: https://www.facebook.com/";
        var finalUrl = embedUrl + "|header:" + headers;
        console.log("[CoiGiDay] getUrlDetail -> Clean FB: " + cleanFbUrl);
        console.log("[CoiGiDay] getUrlDetail -> Fetching Iframe URL: " + finalUrl);
        return finalUrl;
    }

    // 2. Nếu là YouTube:
    // Trả về URL có kèm |data:<url> để App chuyển thẳng xuống parseDetailResponse xử lý
    if (slug.indexOf("youtube.com") > -1 || slug.indexOf("youtu.be") > -1) {
        var cleanYtUrl = slug.trim();
        return cleanYtUrl + "|data:" + cleanYtUrl;
    }

    // 3. Khi mở trang chi tiết phim: 0ms nếu có sẵn datasend (không áp dụng cho URL tập phim http/https)
    if (!/^https?:\/\//i.test(slug) && datasend && datasend.indexOf('"servers"') > -1) {
        return datasend;
    }

    // 4. Lấy JSON chi tiết từ D1
    return D1_API + "/api/detail?plugin=coigiday&slug=" + encodeURIComponent(slug);
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function parseListResponse(htmlResponse, url) {
    try {
        var d1Data = JSON.parse(htmlResponse);
        if (d1Data && d1Data.items && Array.isArray(d1Data.items)) {
            return htmlResponse;
        }
    } catch(e) {}
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
}

function parseSearchResponse(htmlResponse, url) {
    return parseListResponse(htmlResponse, url);
}

function parseMovieDetail(htmlResponse, url, datasend) {
    // 1. Nếu htmlResponse trả về từ API /api/detail hoặc datasend
    var target = htmlResponse || datasend;
    if (target && typeof target === 'string') {
        try {
            var parsed = JSON.parse(target);
            if (parsed && (parsed.servers || parsed.title)) {
                return target;
            }
        } catch(e) {}
    }

    if (datasend && typeof datasend === 'string') {
        try {
            var pData = JSON.parse(datasend);
            if (pData && (pData.servers || pData.title)) {
                return datasend;
            }
        } catch(e) {}
    }

    return "null";
}

// ===== YOUTUBE VIP DIRECT RESOLVER =====
var YTVIP_CACHE = {};
var YTVIP_CLIENTS = [
    { id: "visionos", key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8", version: "1.02", nameId: "101", ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", client: { clientName: "VISIONOS", clientVersion: "1.02", deviceMake: "Apple", deviceModel: "RealityDevice17,1", osName: "visionOS", osVersion: "26.5.23O471", hl: "vi", gl: "VN", utcOffsetMinutes: 420 } },
    { id: "android", key: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w", version: "20.10.38", nameId: "3", ua: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip", client: { clientName: "ANDROID", clientVersion: "20.10.38", androidSdkVersion: 34, hl: "vi", gl: "VN" } },
    { id: "android_20_09", key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8", version: "20.09.36", nameId: "3", ua: "com.google.android.youtube/20.09.36 (Linux; U; Android 11) gzip", client: { clientName: "ANDROID", clientVersion: "20.09.36", androidSdkVersion: 30, hl: "vi", gl: "VN" } },
    { id: "ios", key: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc", version: "20.10.4", nameId: "5", ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_1 like Mac OS X;)", client: { clientName: "IOS", clientVersion: "20.10.4", deviceMake: "Apple", deviceModel: "iPhone16,2", osName: "iPhone", osVersion: "18.3.1.22D72", hl: "vi", gl: "VN" } }
];
function ytvipHttp(url, opts) { try { return typeof httpRequest === "function" ? httpRequest(url, opts || {}) : null; } catch (e) { return null; } }
function ytvipVideoId(value) { var s = String(value || ""), m = s.match(/(?:youtu\.be\/|watch\?v=|shorts\/|embed\/|live\/)([A-Za-z0-9_-]{11})/i); if (m) return m[1]; m = s.match(/^([A-Za-z0-9_-]{11})$/); return m ? m[1] : ""; }
function ytvipFetchVisitorData(id) { try { var r = ytvipHttp("https://www.youtube.com/watch?v=" + encodeURIComponent(id), { method: "GET", headers: { "User-Agent": "Mozilla/5.0", "Accept-Language": "en-US,en;q=0.9" } }); var m = String(r && r.body || "").match(/"visitorData":"([^"]+)/); return m ? m[1] : ""; } catch (e) { return ""; } }
function ytvipPlayer(c, id, visitor) { var url = "https://www.youtube.com/youtubei/v1/player?key=" + c.key + "&prettyPrint=false", h = { "Content-Type": "application/json", "Accept": "application/json", "User-Agent": c.ua, "X-YouTube-Client-Name": c.nameId, "X-YouTube-Client-Version": c.version, "Origin": "https://www.youtube.com", "Referer": "https://www.youtube.com/" }; if (visitor) h["X-Goog-Visitor-Id"] = visitor; try { var r = ytvipHttp(url, { method: "POST", headers: h, body: JSON.stringify({ context: { client: c.client }, videoId: id, contentCheckOk: true, racyCheckOk: true }) }); return r ? JSON.parse(String(r.body || r).replace(/^\uFEFF/, "")) : null; } catch (e) { return null; } }
function ytvipPickStream(data, c) { var sd = data && data.streamingData, list = sd && sd.formats || [], best = null, score = -1; if (sd && sd.hlsManifestUrl) return { url: sd.hlsManifestUrl, mimeType: "application/x-mpegURL", isEmbed: false, sniffer: true, headers: { "User-Agent": c.ua, "Referer": "https://www.youtube.com/", "Origin": "https://www.youtube.com" }, kind: "hls" }; for (var i = 0; i < list.length; i++) { var f = list[i], mime = String(f && f.mimeType || ""); if (!f || !f.url || mime.indexOf("video/mp4") !== 0 || !(f.audioQuality || f.audioChannels || /mp4a|opus/i.test(mime) || f.itag === 18 || f.itag === 22)) continue; var h = parseInt(f.height, 10) || parseInt(String(f.qualityLabel || ""), 10) || 0, n = h * 1000000 + (parseInt(f.averageBitrate || f.bitrate, 10) || 0); if (n > score) { score = n; best = f; } } return best ? { url: best.url, mimeType: "video/mp4", isEmbed: false, sniffer: true, headers: { "User-Agent": c.ua, "Referer": "https://www.youtube.com/", "Origin": "https://www.youtube.com" }, kind: "progressive" } : null; }
function ytvipResolve(videoId) { videoId = ytvipVideoId(videoId) || String(videoId || ""); if (!videoId) return null; var now = Date.now(), old = YTVIP_CACHE[videoId]; if (old && now - old.ts < 600000) return old.stream || null; var visitor = ytvipFetchVisitorData(videoId), stream = null; for (var i = 0; i < YTVIP_CLIENTS.length && !stream; i++) { var c = YTVIP_CLIENTS[i], data = ytvipPlayer(c, videoId, i === 0 ? visitor : ""); stream = ytvipPickStream(data, c); } YTVIP_CACHE[videoId] = { ts: now, stream: stream }; return stream; }

function parseDetailResponse(htmlResponse, fallbackUrl, datasend) {
    console.log("[CoiGiDay] parseDetailResponse fallbackUrl: " + fallbackUrl);
    console.log("[CoiGiDay] parseDetailResponse HTML length: " + (htmlResponse ? htmlResponse.length : 0));
    try {
        var rawHtml = htmlResponse || "";
        var _fbRaw = (fallbackUrl && /^https?:\/\//i.test(String(fallbackUrl))) ? String(fallbackUrl).split("|")[0] : "";
        var _dsRaw = (datasend && typeof datasend === "string" && datasend.trim().indexOf("{") !== 0) ? datasend : "";
        var targetUrl = _fbRaw || _dsRaw || fallbackUrl || "";

        if (/facebook\.com\//i.test(targetUrl) && !/browser_native_(?:hd|sd)_url|hd_src|sd_src|playable_url/i.test(rawHtml)) {
            try {
                var fbRes = httpRequest(targetUrl, {
                    method: "GET",
                    headers: {
                        "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                        "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                        "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8",
                        "Sec-Fetch-Dest": "document",
                        "Sec-Fetch-Mode": "navigate"
                    }
                });
                if (fbRes && fbRes.body && fbRes.body.length > 500) rawHtml = fbRes.body;
            } catch (eFb) {}
        }

        // 1. Bóc tách link MP4 từ HTML của Facebook (browser_native_*, hd_src, sd_src, playable_url)
        var streamMp4 = "";

        var nativeHd = rawHtml.match(/["']browser_native_hd_url["']\s*:\s*["']([^"']+)["']/i);
        if (nativeHd && nativeHd[1]) {
            streamMp4 = nativeHd[1];
            console.log("[CoiGiDay] Match browser_native_hd_url");
        }
        if (!streamMp4) {
            var nativeSd = rawHtml.match(/["']browser_native_sd_url["']\s*:\s*["']([^"']+)["']/i);
            if (nativeSd && nativeSd[1]) {
                streamMp4 = nativeSd[1];
                console.log("[CoiGiDay] Match browser_native_sd_url");
            }
        }
        if (!streamMp4) {
            var hdMatch = rawHtml.match(/["']hd_src(?:_no_ratelimit)?["']\s*:\s*["']([^"']+)["']/i);
            if (hdMatch && hdMatch[1]) {
                streamMp4 = hdMatch[1];
                console.log("[CoiGiDay] Match hd_src");
            }
        }
        if (!streamMp4) {
            var sdMatch = rawHtml.match(/["']sd_src(?:_no_ratelimit)?["']\s*:\s*["']([^"']+)["']/i);
            if (sdMatch && sdMatch[1]) {
                streamMp4 = sdMatch[1];
                console.log("[CoiGiDay] Match sd_src");
            }
        }
        if (!streamMp4) {
            var playMatch = rawHtml.match(/["']playable_url(?:_quality_hd)?["']\s*:\s*["']([^"']+)["']/i);
            if (playMatch && playMatch[1]) {
                streamMp4 = playMatch[1];
                console.log("[CoiGiDay] Match playable_url");
            }
        }
        if (!streamMp4) {
            var progressiveMatch = rawHtml.match(/https:\\\/\\\/video[^\s"'<>]+\.mp4\?[^\s"'<>]+xpv_progressive[^\s"'<>]+/i);
            if (progressiveMatch) {
                streamMp4 = progressiveMatch[0];
                console.log("[CoiGiDay] Match progressive mp4");
            }
        }

        if (streamMp4) {
            streamMp4 = streamMp4
                .replace(/\\u0025/g, '%')
                .replace(/\\u0026/g, '&')
                .replace(/&amp;/g, '&')
                .replace(/\\\//g, '/');

            console.log("[CoiGiDay] ✅ Bóc thành công MP4 URL:\n" + streamMp4);

            var result = JSON.stringify({
                url: streamMp4,
                mimeType: "video/mp4",
                isEmbed: false,
                headers: {
                    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36",
                    "Referer": "https://www.facebook.com/"
                }
            });
            console.log("[CoiGiDay] parseDetailResponse return: " + result);
            return result;
        } else {
            console.log("[CoiGiDay] ⚠️ KHÔNG tìm thấy streamMp4 trong HTML, trích 300 ký tự đầu:\n" + rawHtml.slice(0, 300));
        }

        // 2. Xử lý tập YouTube:
        var ytMatch = targetUrl.match(/(?:youtu\.be\/|v\/|u\/\w\/|embed\/|watch\?v=|\&v=)([a-zA-Z0-9_-]{11})/);
        var yId = ytMatch ? ytMatch[1] : "";

        if (yId) {
            var directStream = ytvipResolve(yId);
            if (directStream) {
                console.log("[CoiGiDay] YouTube dùng direct resolver: " + yId);
                return JSON.stringify(directStream);
            }
            console.log("[CoiGiDay] YouTube fallback WebView sniffer: " + yId);
            return JSON.stringify(buildYoutubeSniffer(yId));
        }

        // 3. Fallback: Nếu không bóc được MP4 thì phát dạng Sniffer Embed
        console.log("[CoiGiDay] Fallback to Embed URL: " + targetUrl);
        return JSON.stringify({
            url: targetUrl,
            isEmbed: true,
            headers: {
                "Sniffer": "true",
                "Referer": "https://www.facebook.com/",
                "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
            }
        });
    } catch (e) {
        console.log("[CoiGiDay] parseDetailResponse ERROR: " + e);
        return JSON.stringify({ url: fallbackUrl || "", isEmbed: true });
    }
}

function buildYoutubeSniffer(yId) {
    return {
        url: "https://m.youtube.com/watch?v=" + yId,
        mimeType: "",
        isEmbed: false,
        sniffer: true,
        backgroundWebView: true,
        kind: "pot_sniffer",
        headers: {
            "User-Agent": "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36",
            "Background-WebView": "true",
            "Block-Ads": "false",
            "Block-Redirects": "true",
            "Auto-Click": "false",
            "Custom-Js": buildYoutubeSnifferJs(yId)
        }
    };
}

function buildYoutubeSnifferJs(videoId, fallbackStream) {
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
