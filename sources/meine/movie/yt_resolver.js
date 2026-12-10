// =============================================================================
// YT RESOLVER — tách từ youtube_plugin.js
// Nạp bằng httpRequest + new Function (xem thieunhi_plugin.js: ytApi()).
// Không dùng window/global; trả object API ở cuối file.
// =============================================================================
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
    var m = s.match(/(?:youtu\.be\/|watch\?v=|shorts\/|embed\/|live\/|native:|web:|ytvip:video:)([A-Za-z0-9_-]{11})/i);
    if (m) return m[1];
    m = s.match(/[?&]videoId=([A-Za-z0-9_-]{11})/i);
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
    var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
    /* WEB CHỦ youtube.com trước (giống native), watch là dự phòng */
    var sources = [
        "https://www.youtube.com/?hl=vi",
        "https://www.youtube.com/watch?v=" + encodeURIComponent(videoId) + "&hl=vi"
    ];
    for (var i = 0; i < sources.length; i++) {
        try {
            var response = ytvipHttp(sources[i], {
                method: "GET",
                headers: { "User-Agent": UA, "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8", "Cookie": "CONSENT=YES+cb" }
            });
            var body = response && response.body ? String(response.body) : "";
            var st = response && (response.status || (response.isSuccessful ? 200 : 0));
            var match = body.match(/"visitorData"\s*:\s*"([^"]+)/);
            if (match) { ytvipLog("visitorData OK from " + (i === 0 ? "youtube.com/home" : "youtube.com/watch") + " len=" + match[1].length); return match[1]; }
            ytvipLog("visitorData miss [" + (i === 0 ? "youtube.com/home" : "youtube.com/watch") + "] status=" + st + " bodyLen=" + body.length);
        } catch (e) {
            ytvipLog("visitorData err [" + i + "]: " + (e && e.message ? e.message : e));
        }
    }
    ytvipLog("visitorData NULL → visionOS sẽ bị UNPLAYABLE");
    return "";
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

    // ===== [1] VisionOS + visitorData → HLS 1080p (ưu tiên) =====
    var visitorData = ytvipFetchVisitorData(videoId);
    if (visitorData) {
        var visionData = ytvipPlayer(YTVIP_VISIONOS, videoId, visitorData);
        var visionStream = visionData && visionData.streamingData ? visionData.streamingData : null;
        ytvipLog("[2] visionos status=" + (visionData && visionData.playabilityStatus && visionData.playabilityStatus.status || "?")
            + " hls=" + (visionStream && visionStream.hlsManifestUrl ? "yes" : "no")
            + " adaptive=" + (visionStream && visionStream.adaptiveFormats ? visionStream.adaptiveFormats.length : 0));

        if (visionStream) {
            if (visionStream.hlsManifestUrl) {
                ytvipLog("[2] visionos HLS OK");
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
            ytvipLog("[3] " + client.id + " status=" + (playerData && playerData.playabilityStatus && playerData.playabilityStatus.status || "?")
                + " hls=" + (streamingData && streamingData.hlsManifestUrl ? "yes" : "no")
                + " formats=" + (streamingData && streamingData.formats ? streamingData.formats.length : 0));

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
                ytvipLog("[4] chọn PROGRESSIVE client=" + client.id + " itag=" + (progressive.itag || "?") + " mime=" + progressive.mimeType);
                break;
            }
        }
    }

    // Fallback cuối cho video bị khóa khu vực hoặc yêu cầu đăng nhập.
    if (!resolved) {
        resolved = ytvipEmbedSpec(videoId);
        resolved.sniffer = true;
        resolved.kind = "embed";
        ytvipLog("[5] fallback EMBED (mọi client fail)");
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
        mimeType: "",
        isEmbed: true,
        headers: {
            "User-Agent": YTVIP_CLIENTS[0].ua,
            "Referer": "https://www.youtube.com/",
            "Origin": "https://www.youtube.com"
        },
        subtitles: []
    };
}

/* URL oembed giả để app fetch 200 rồi gọi parseDetailResponse (giống youtube_plugin) */
function ytvipPlayUrl(videoId, forPlay) {
  return "https://www.youtube.com/oembed?format=json&videoId=" + videoId +
    (forPlay ? "&vaxplay=1" : "") +
    "&url=" + encodeURIComponent("https://www.youtube.com/watch?v=" + videoId);
}

// ===== EXPORT =====
return {
  videoId: ytvipVideoId,
  resolve: ytvipResolve,
  playUrl: ytvipPlayUrl,
  embed: ytvipEmbedSpec,
  embedUrl: ytvipEmbed,
  poster: ytvipPoster,
  param: ytvipParam,
  meta: YTVIP_META,
  cache: YTVIP_CACHE
};
