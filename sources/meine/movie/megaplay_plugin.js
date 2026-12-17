// MegaPlay — port luồng providers/megaplay.js của Nuvio
// Luồng: /stream/{ani|mal}/{id}/{episode}/{sub|dub} -> data-id
//        /stream/getSources?id=... -> file/tracks hoặc payload enc AES
var BASEURL = "https://megaplay.buzz";
var ANILIST = "https://graphql.anilist.co";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/122.0.0.0 Safari/537.36";
var ENC_KEY = "i?LMTAx0Q6,:}50U";
var ENC_IV = "W0;27ToaUpl_P%'c";

function getManifest() { return JSON.stringify({ id:"megaplay", name:"MegaPlay", description:"MegaPlay anime — direct HLS và subtitle.", version:"1.0.1", baseUrl:BASEURL, iconUrl:BASEURL+"/favicon.ico", type:"ANIME", author:"alokillgtv", isEnabled:true, adblock:false, playerType:"exoplayer" }); }
function getHomeSections() { return JSON.stringify([{slug:"popular",title:"Anime phổ biến",type:"Grid"},{slug:"airing",title:"Đang phát sóng",type:"Grid"},{slug:"search",title:"Tìm kiếm",type:"Grid"}]); }
function getPrimaryCategories(){return JSON.stringify([]);}
function getFilterConfig(){return JSON.stringify({});}
function getUrlList(slug, filtersJson){ return BASEURL + "/" + (slug === "airing" ? "" : ""); }
function getUrlSearch(keyword, filtersJson){ return "anilist:" + encodeURIComponent(keyword || ""); }
function getUrlDetail(slug, datasend){ return slug || ""; }

function extractMegaId(value) {
    var s = String(value || "");
    var m = s.match(/(?:^|[^a-z])(?:ani|anime|anilist|mal|myanimelist)[:\/_-](\d+)(?:[:\/_-](\d+))?/i);
    if (m) return { id: m[1], episode: parseInt(m[2] || "1", 10), prefix: /mal|myanimelist/i.test(m[0]) ? "mal" : "ani" };
    m = s.match(/[?&](?:id|animeId|anilistId|malId)=(\d+)/i);
    if (m) {
        var e = s.match(/[?&](?:episode|ep|episodeNumber)=(\d+)/i);
        return { id: m[1], episode: e ? parseInt(e[1], 10) : 1, prefix: /malId/i.test(m[0]) ? "mal" : "ani" };
    }
    // Cho phép datasend là JSON chứa id/episode.
    try {
        var j = typeof value === "string" ? JSON.parse(value) : value;
        if (j) {
            var id = j.anilistId || j.anilist_id || j.malId || j.mal_id || j.id;
            if (/^\d+$/.test(String(id || ""))) return { id: String(id), episode: parseInt(j.episode || j.ep || 1, 10), prefix: j.malId || j.mal_id ? "mal" : "ani" };
        }
    } catch (e) {}
    return null;
}

function req(url, opt) {
    if (typeof httpRequest !== "function") return null;
    opt = opt || {}; opt.headers = opt.headers || {}; opt.headers["User-Agent"] = opt.headers["User-Agent"] || UA;
    return httpRequest(url, opt);
}
function bodyOf(r){return r ? (r.body || r.text || "") : "";}
function json(s){try{return typeof s === "string" ? JSON.parse(s) : s;}catch(e){return null;}}
function clean(s){return String(s||"").replace(/<[^>]+>/g," ").replace(/\s+/g," ").trim();}
function abs(u){if(!u)return "";return /^https?:\/\//i.test(u)?u:BASEURL+"/"+String(u).replace(/^\/+/,"");}

function aniQuery(query, variables) {
    for (var attempt = 0; attempt < 2; attempt++) {
        var r=req(ANILIST,{method:"POST",headers:{"Content-Type":"application/json","Accept":"application/json"},body:JSON.stringify({query:query,variables:variables||{}})});
        var j=json(bodyOf(r));
        if (j && j.data) return j.data;
        if (r && Number(r.status || r.statusCode || 0) !== 429) break;
    }
    return null;
}
function jikanFallbackList(url) {
    try {
        var api = (url && url.indexOf("anilist:") === 0)
            ? ("https://api.jikan.moe/v4/anime?limit=25&q=" + encodeURIComponent(decodeURIComponent(url.substring(8))))
            : ("https://api.jikan.moe/v4/top/anime?limit=25" + (url && url.indexOf("airing") > -1 ? "&filter=airing" : "&filter=bypopularity"));
        var r = req(api, { headers: { "Accept": "application/json", "User-Agent": UA } });
        var j = json(bodyOf(r)), arr = (j && Array.isArray(j.data)) ? j.data : [];
        var out = [];
        for (var i = 0; i < arr.length; i++) {
            var a = arr[i];
            if (!a || !a.mal_id) continue;
            var img = (a.images && a.images.jpg && (a.images.jpg.large_image_url || a.images.jpg.image_url)) || "";
            out.push({
                id: "mal:" + a.mal_id,
                title: a.title_english || a.title || "Anime",
                originName: a.title_japanese || a.title || "",
                posterUrl: img, backdropUrl: img,
                description: clean(a.synopsis || ""),
                quality: "HD",
                episode_current: a.episodes ? (String(a.episodes) + " tập") : String(a.status || ""),
                year: a.year || ""
            });
        }
        return out;
    } catch (e) { return []; }
}
var SEARCH_Q="query($q:String){Page(perPage:30){media(search:$q,type:ANIME,sort:POPULARITY_DESC){id title{romaji english native}coverImage{large}description episodes status startDate{year}}}}";
var POPULAR_Q="query($sort:[MediaSort]){Page(perPage:30){media(type:ANIME,sort:$sort){id title{romaji english native}coverImage{large}description episodes status startDate{year}}}}";
function mediaItem(m){if(!m)return null;var t=m.title||{};return {id:"ani:"+m.id,title:t.english||t.romaji||t.native||"Anime",originName:t.romaji||t.native||"",posterUrl:m.coverImage&&m.coverImage.large||"",backdropUrl:m.coverImage&&m.coverImage.large||"",description:clean(m.description),quality:"HD",episode_current:m.episodes?String(m.episodes)+" tập":String(m.status||""),year:m.startDate&&m.startDate.year||""};}
function parseListResponse(htmlResponse,url){
    var d=url&&url.indexOf("anilist:")===0?aniQuery(SEARCH_Q,{q:decodeURIComponent(url.substring(7))}):aniQuery(POPULAR_Q,{sort:url&&url.indexOf("airing")>-1?["TRENDING_DESC"]:["POPULARITY_DESC"]});
    var a=d&&d.Page&&d.Page.media||[],items=[];for(var i=0;i<a.length;i++){var x=mediaItem(a[i]);if(x)items.push(x);}
    if(!items.length) items=jikanFallbackList(url);
    return JSON.stringify({items:items,pagination:{currentPage:1,totalPages:1}});
}
function parseSearchResponse(html,url){return parseListResponse(html,url);}

function parseMovieDetail(html,url){
    var id=String(url||"").match(/(?:ani:|anime\/)(\d+)/i);var aid=id?id[1]:String(url||"").replace(/\D/g,"");
    var q="query($id:Int){Media(id:$id,type:ANIME){id title{romaji english native}coverImage{large}description episodes startDate{year}streamingEpisodes{title} }}";
    var d=aniQuery(q,{id:parseInt(aid,10)}),m=d&&d.Media,x=mediaItem(m),eps=[];
    var tt=m&&m.title||{};var titleStr=tt.english||tt.romaji||tt.native||"";
    for(var i=1;i<=((m&&m.episodes)||1);i++){
        var ds=JSON.stringify({id:aid,episode:i,title:titleStr});
        eps.push({id:"ani:"+aid+":"+i,name:"Tập "+i,slug:"ani:"+aid+":"+i,datasend:ds});
    }
    if(!x)x={id:"ani:"+aid,title:"Anime",posterUrl:"",backdropUrl:"",description:"",year:""};
    x.servers=[{name:"MegaPlay SUB",episodes:eps},{name:"MegaPlay DUB",episodes:eps}];return JSON.stringify(x);
}

var _MP_KEY_CACHE="mp_enc_key_v1";
var _MP_KEY_TTL=60*60*1000;
var _mpKeyMem=null;
function loadAppEncKey(force){
    var now=Date.now();
    if(!force&&_mpKeyMem&&_mpKeyMem.exp>now) return _mpKeyMem.val;
    if(!force){
        try {
            if(typeof localStorage!=="undefined"&&localStorage&&typeof localStorage.getItem==="function"){
                var raw=localStorage.getItem(_MP_KEY_CACHE);
                if(raw){
                    var obj=JSON.parse(raw);
                    if(obj&&obj.exp>now&&obj.val&&obj.val.key&&obj.val.iv){_mpKeyMem=obj;return obj.val;}
                }
            }
        } catch(eLs) {}
    }
    try {
        var app=bodyOf(req(BASEURL+"/lib/app.main.js",{headers:{"Referer":BASEURL+"/"}}));
        var km=app.match(/DOMAINS_ENC_KEY\s*=\s*(?:"([^"\\]*(?:\\.[^"\\]*)*)"|'([^'\\]*(?:\\.[^'\\]*)*)')/), im=app.match(/DOMAINS_ENC_IV\s*=\s*(?:"([^"\\]*(?:\\.[^"\\]*)*)"|'([^'\\]*(?:\\.[^'\\]*)*)')/);
        var kv=km&&(km[1]||km[2]), ivv=im&&(im[1]||im[2]);
        if(kv&&ivv){
            var entry={val:{key:kv,iv:ivv},exp:now+_MP_KEY_TTL};
            _mpKeyMem=entry;
            try { if(typeof localStorage!=="undefined"&&localStorage&&typeof localStorage.setItem==="function") localStorage.setItem(_MP_KEY_CACHE,JSON.stringify(entry)); } catch(eSv) {}
            return entry.val;
        }
    } catch(e0) {}
    return null;
}

function padKey(s,n){s=String(s||"");var a=[];for(var i=0;i<n;i++)a.push(i<s.length?s.charCodeAt(i)&255:0);return a;}
function bytesHex(a){var s="";for(var i=0;i<a.length;i++)s+=(a[i]<16?"0":"")+a[i].toString(16);return s;}
function bytesB64(a){var raw="",table="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";for(var i=0;i<a.length;i++)raw+=String.fromCharCode(a[i]);if(typeof btoa==="function")return btoa(raw);var out="";for(var j=0;j<raw.length;j+=3){var n=(a[j]<<16)|((j+1<a.length?a[j+1]:0)<<8)|(j+2<a.length?a[j+2]:0);out+=table[(n>>18)&63]+table[(n>>12)&63]+(j+1<a.length?table[(n>>6)&63]:"=")+(j+2<a.length?table[n&63]:"=");}return out;}
function parsePlain(x){
    if(!x)return null;
    var s=String(x).trim();
    var o=json(s);if(o)return o;
    try { if(/^"[\s\S]*"$/.test(s)) return json(JSON.parse(s)); } catch(e) {}
    return null;
}
function tryDecryptWithKey(b64,kobj){
    try {
        if(typeof AesDecrypt==="function") {
            var kh=bytesHex(padKey(kobj.key,32));
            var ivb=bytesB64(padKey(kobj.iv,16));
            var x=AesDecrypt(kh,b64,ivb),o=parsePlain(x);if(o)return o;
            var y=AesDecrypt(kh,b64),p=parsePlain(y);if(p)return p;
        }
    } catch(e) { console.log("[MegaPlay] AES native thử lỗi: "+e); }
    try { if(typeof CryptoJSAesDecrypt==="function") { var y2=CryptoJSAesDecrypt(kobj.key,{ciphertext:b64});var p2=json(y2);if(p2)return p2; } } catch(e2) {}
    return null;
}
function decryptPayload(enc){
    // Nuvio dùng base64url; native AES nhận base64 chuẩn.
    var b64=String(enc||"").replace(/-/g,"+").replace(/_/g,"/");while(b64.length%4)b64+="=";
    var hadCache=!!(_mpKeyMem&&_mpKeyMem.exp>Date.now());
    if(!hadCache){
        try { if(typeof localStorage!=="undefined"&&localStorage&&localStorage.getItem(_MP_KEY_CACHE)) hadCache=true; } catch(eC) {}
    }
    var keys=[{key:ENC_KEY,iv:ENC_IV}];
    var liveKey=loadAppEncKey(false);
    if(liveKey) keys.unshift(liveKey);
    for(var i=0;i<keys.length;i++){
        var res=tryDecryptWithKey(b64,keys[i]);
        if(res)return res;
    }
    if(hadCache){
        var freshKey=loadAppEncKey(true);
        if(freshKey) return tryDecryptWithKey(b64,freshKey);
    }
    return null;
}
function sourceFile(o){if(!o)return "";if(typeof o.file==="string")return o.file;if(typeof o.url==="string")return o.url;if(typeof o.sources==="string")return o.sources;if(o.sources&&o.sources.file)return o.sources.file;if(Array.isArray(o.sources)&&o.sources.length)return o.sources[0].file||o.sources[0].url||"";return "";}
function pickTracks(o){return o&&Array.isArray(o.tracks)?o.tracks.filter(function(x){return x&&x.file;}):[];}
function subRank(s){var t=((s.label||s.title||s.name||"")+" "+(s.language||s.lang||"")).toLowerCase();if(/vietsub|vietnamese|tiếng việt|tieng viet|\bvi\b/.test(t))return 0;if(/engsub|english|\ben\b/.test(t))return 1;return 2;}
function getSources(dataId){
    var r=req(BASEURL+"/stream/getSources?id="+encodeURIComponent(dataId),{headers:{"Referer":BASEURL+"/stream/anime","Origin":BASEURL,"X-Requested-With":"XMLHttpRequest","Accept":"application/json"}}),o=json(bodyOf(r));if(!o)return null;
    var file=sourceFile(o),tracks=pickTracks(o);if(!file&&o.enc){var inner=decryptPayload(o.enc);if(inner){file=sourceFile(inner);tracks=pickTracks(inner);}}
    console.log("[MegaPlay] getSources id="+dataId+" file="+(file?"ok":"missing")+" tracks="+tracks.length);
    return file?{file:file,tracks:tracks.sort(function(a,b){return subRank(a)-subRank(b);})}:null;
}
function encodeSub(track){
    try {var r=req(track.file,{headers:{"Referer":BASEURL+"/","User-Agent":UA}}),raw=bodyOf(r);if(!raw)return "";if(/\.vtt/i.test(track.file))return track.file;
        var lines=raw.replace(/\r\n?/g,"\n").split("\n"),out=["WEBVTT",""];
        for(var i=0;i<lines.length;i++){if(lines[i].indexOf("Dialogue:")!==0)continue;var p=lines[i].substring(9).split(",");if(p.length<10)continue;function tm(x){var z=x.split(":");var s=parseFloat(z[2]||0);return String(z[0]||"0").padStart(2,"0")+":"+String(z[1]||"0").padStart(2,"0")+":"+String(Math.floor(s)).padStart(2,"0")+"."+String(Math.round((s%1)*1000)).padStart(3,"0");}out.push(tm(p[1])+" --> "+tm(p[2]),p.slice(9).join(",").replace(/\\N/g,"\n").replace(/\{[^}]*\}/g,""),"");}
        var b=typeof BASE64!=="undefined"&&BASE64.encode?BASE64.encode(out.join("\n")):"";return b?"data:text/vtt;base64,"+b:"";
    }catch(e){return "";}
}
function b64url(s){
    try { if(typeof BASE64!=="undefined"&&BASE64.encode)return BASE64.encode(s); } catch(e){}
    return "";
}
function buildSubtitles(tracks){
    var out=[], hasVi=false, english=[];
    for(var i=0;i<(tracks||[]).length;i++){
        var t=tracks[i]||{}, name=String(t.label||t.language||t.lang||"Subtitle");
        if(/vietnamese|vietsub|tiếng việt|tieng viet|\bvi\b/i.test(name)) hasVi=true;
        if(/english|engsub|\ben\b/i.test(name)) english.push(t);
        // MegaPlay đã trả VTT chuẩn: đưa URL thẳng, không fetch lại qua native
        // (fetch subtitle trước đây làm mất track khi CDN không trả body cho bridge).
        if(t.file) out.push({url:t.file,lang:name,mimeType:/\.vtt(?:\?|$)/i.test(t.file)?"text/vtt":"application/x-subrip"});
    }
    // Không có Vietsub thì tạo thêm bản dịch tự động từ English, theo cách NovaHD.
    if(!hasVi && english.length && b64url(english[0].file)){
        out.unshift({url:"https://trans.alokillgtv02.workers.dev/?sub_url="+b64url(english[0].file)+"&sl=auto&tl=vi&cache=false",lang:"[AI] Vietsub",mimeType:"text/vtt"});
    }
    return out;
}
function externalSubtitleList(title, episode){
    var out=[]; if(!title || typeof httpRequest!=="function") return out;
    try {
        var u="https://getsubtitle.alokillgtv.workers.dev/?title="+encodeURIComponent(title)+"&episode="+encodeURIComponent(episode||1);
        var r=req(u,{headers:{"X-VAX-YB":"deo_co_gi_de_coi","Accept":"application/json"}}),o=json(bodyOf(r));
        var a=Array.isArray(o)?o:(o&&Array.isArray(o.subtitles)?o.subtitles:(o&&Array.isArray(o.subs)?o.subs:[]));
        for(var i=0;i<a.length;i++){var x=a[i]||{},su=x.url||x.file||x.src||"",name=x.name||x.display||x.label||x.lang||"Subtitle";if(!su)continue;
            var isVi=/vietsub|vietnamese|tiếng việt|tieng viet|\bvi\b/i.test(name),isEn=/english|engsub|\ben\b/i.test(name);
            out.push({url:su,lang:name,mimeType:x.mimetype||x.mimeType||"text/vtt",_vi:isVi,_en:isEn});
        }
        out.sort(function(a,b){return (a._vi?0:a._en?1:2)-(b._vi?0:b._en?1:2);});
        console.log("[MegaPlay] subtitle worker title="+title+" count="+out.length);
    } catch(e){console.log("[MegaPlay] subtitle worker error: "+e);}
    return out;
}
function parseDetailResponse(html,url,datasend){
    try {
        var dsObj=typeof datasend==="string"?json(datasend):(datasend&&typeof datasend==="object"?datasend:null);
        var info=extractMegaId(url)||extractMegaId(datasend);
        if(!info&&dsObj&&dsObj.id) info={prefix:"ani",id:String(dsObj.id),episode:Number(dsObj.episode||1)||1};
        console.log("[MegaPlay] parseDetailResponse url="+url+" datasend="+String(datasend||"").substring(0,160));
        if(!info){console.log("[MegaPlay] Không nhận diện được id anime/episode");return JSON.stringify({url:"",subtitles:[]});}
        var aid=info.id,ep=info.episode;
        var audHint=dsObj?(String(dsObj.aud||dsObj.audio||"")):(String(datasend||""));
        var aud=/dub/i.test(audHint + " " + String(url||""))?"dub":"sub";
        var page=req(BASEURL+"/stream/"+info.prefix+"/"+aid+"/"+ep+"/"+aud,{headers:{"Referer":BASEURL+"/stream/anime"}}),h=bodyOf(page),idM=h.match(/data-id\s*=\s*["']?(\d+)["']?/i);
        console.log("[MegaPlay] stream page length="+h.length+" data-id="+(idM?idM[1]:"missing"));
        if(!idM)return JSON.stringify({url:"",subtitles:[]});var src=getSources(idM[1]);if(!src)return JSON.stringify({url:"",subtitles:[]});var ss=buildSubtitles(src.tracks);
        // MegaPlay tracks chỉ là English ở nhiều tập. Bổ sung nguồn subtitle
        // ngoài giống NovaHD: tìm theo title + episode, ưu tiên Vietsub.
        var title=(dsObj&&dsObj.title)?String(dsObj.title):"";
        if(!title){
            try { var td=aniQuery("query($id:Int){Media(id:$id,type:ANIME){title{english romaji native}}}",{id:parseInt(aid,10)});var tt=td&&td.Media&&td.Media.title||{};title=tt.english||tt.romaji||tt.native||""; } catch(eTitle) {}
        }
        var external=externalSubtitleList(title,ep), seenSub={};
        for(var si=0;si<ss.length;si++) seenSub[ss[si].url]=true;
        for(var ei=0;ei<external.length;ei++) if(!seenSub[external[ei].url]){delete external[ei]._vi;delete external[ei]._en;ss.push(external[ei]);}
        ss.sort(function(a,b){return subRank({label:a.lang})-subRank({label:b.lang});});
        console.log("[MegaPlay] subtitles="+ss.length+" vi="+(ss.length&&ss[0].lang));return JSON.stringify({url:src.file,mimeType:"application/x-mpegURL",isEmbed:false,headers:{"User-Agent":UA,"Referer":BASEURL+"/","Origin":BASEURL},subtitles:ss});
    }catch(e){console.log("[MegaPlay] stream error: "+e);return JSON.stringify({url:"",subtitles:[]});}
}
