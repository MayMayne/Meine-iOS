/* =============================================================================
 * XINK PLUGIN cho VAAPP
 * Nguồn: https://api.xink.pro
 * Loại:  MOVIE — Player: embed (WebView)
 * ============================================================================= */

var BASEURL = "https://api.xink.pro";
var SITEURL = "https://xink.pro";
var BASEAPI = BASEURL;
var BASELINK = BASEURL;
var UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 " +
         "(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36";

var EMBED_REF = "https://playembed.vip/";
var ONFLIX_XOR_KEY = "onflix_secure_stream_v2_2026";
// =============================================================================
// MANIFEST
// =============================================================================
function getManifest() {
  return JSON.stringify({
    id:          "film4",
    name:        "Film 4 [MOVIE]",
    description: "Phim HD tổng hợp",
    info: "Nguồn phim siêu chất lượng, subtitle rời đầy đủ.",
    version:     "1.0.23",
    author:      "Alokillgtv",
    BASEURL:     BASEURL,
    iconUrl:     "https://vaxplugin.alokillgtv.workers.dev/img/icon2/film4.png",
    isEnabled:   true,
    isAdult:     false,
    type:        "MOVIE",
    layoutType:  "VERTICAL",
    playerType:  "embedtoexoplay",
    subtitleCat: false,
  });
}

// =============================================================================
// HOME SECTIONS
// =============================================================================
function getHomeSections() {
  return JSON.stringify([
    { slug: "list:phim-bo",            title: "Phim Bộ",             type: "Horizontal" },
    { slug: "list:phim-le",            title: "Phim Lẻ",             type: "Horizontal" },
    { slug: "list:phim-chieu-rap",     title: "Phim Chiếu Rạp",      type: "Horizontal" },
    { slug: "list:phim-moi-cap-nhat",  title: "Phim Mới Cập Nhật",  type: "Grid" }
  ]);
}

// =============================================================================
// PRIMARY CATEGORIES
// =============================================================================
function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Phim Mới",       slug: "list:phim-moi-cap-nhat" },
    { name: "Đang Chiếu",     slug: "list:phim-dang-chieu" },
    { name: "Phim Bộ",        slug: "list:phim-bo" },
    { name: "Phim Lẻ",        slug: "list:phim-le" },
    { name: "Chiếu Rạp",      slug: "list:phim-chieu-rap" },
    { name: "Hành Động",      slug: "genre:hanh-dong" },
    { name: "Tình Cảm",       slug: "genre:tinh-cam" },
    { name: "Kinh Dị",        slug: "genre:kinh-di" },
    { name: "Hài Hước",       slug: "genre:hai-huoc" },
    { name: "Cổ Trang",       slug: "genre:co-trang" },
    { name: "Viễn Tưởng",     slug: "genre:vien-tuong" },
    { name: "Hoạt Hình",      slug: "genre:hoat-hinh" },
    { name: "Học Đường",      slug: "genre:hoc-duong" },
    { name: "Lãng Mạn",       slug: "genre:lang-man" },
    { name: "Phiêu Lưu",      slug: "genre:phieu-luu" },
    { name: "Khoa Học",       slug: "genre:khoa-hoc" }
  ]);
}

// =============================================================================
// FILTER CONFIG
// =============================================================================
function getFilterConfig() {
  var cats = JSON.parse(getPrimaryCategories()).map(function (c) {
    return { name: c.name, value: c.slug };
  });

  var countries = [
    { name: "Việt Nam",     value: "viet-nam" },
    { name: "Trung Quốc",   value: "trung-quoc" },
    { name: "Hàn Quốc",     value: "han-quoc" },
    { name: "Nhật Bản",     value: "nhat-ban" },
    { name: "Thái Lan",     value: "thai-lan" },
    { name: "Âu Mỹ",        value: "au-my" },
    { name: "Hồng Kông",    value: "hong-kong" },
    { name: "Đài Loan",     value: "dai-loan" },
    { name: "Ấn Độ",        value: "an-do" },
    { name: "Anh",          value: "anh" },
    { name: "Pháp",         value: "phap" },
    { name: "Đức",          value: "duc" }
  ];

  var years = [];
  for (var y = 2026; y >= 2000; y--) {
    years.push({ name: String(y), value: String(y) });
  }

  return JSON.stringify({
    category: cats,
    country:  countries,
    year:     years
  });
}

// =============================================================================
// URL BUILDERS
// =============================================================================
function getUrlList(slug, filtersJson) {
  var page = 1;
  var filterCategory = "";
  var filterCountry  = "";
  var filterYear     = "";

  try {
    var fixed = (filtersJson || "{}")
      .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
      .replace(/:,/g, ":");
    var f = JSON.parse(fixed);
    page = parseInt(f.page) || 1;

    if (f.category) {
      filterCategory = (typeof f.category === "string")
        ? f.category
        : (Array.isArray(f.category) && f.category[0]
            ? (f.category[0].value || f.category[0].slug || "")
            : "");
    }
    if (f.country) {
      filterCountry = (typeof f.country === "string")
        ? f.country
        : (Array.isArray(f.country) && f.country[0]
            ? (f.country[0].value || f.country[0].slug || "")
            : "");
    }
    if (f.year) {
      filterYear = (typeof f.year === "string")
        ? f.year
        : (Array.isArray(f.year) && f.year[0]
            ? (f.year[0].value || f.year[0].slug || "")
            : "");
    }
  } catch (e) { /* ignore */ }

  // ⭐ Ưu tiên filter > slug
  if (filterCategory || filterCountry || filterYear) {
    // Áp dụng filter cho list mặc định (phim mới)
    var listType = "phim-moi-cap-nhat";
    // Nếu có category → dùng genre
    if (filterCategory) {
      var url = BASEURL + "/api/content/the-loai/" + encodeURIComponent(filterCategory)
              + "?page=" + page + "&limit=24";
      if (filterCountry) url += "&country=" + encodeURIComponent(filterCountry);
      if (filterYear)    url += "&year=" + encodeURIComponent(filterYear);
      return url;
    }
    // Chỉ có country
    if (filterCountry) {
      var url2 = BASEURL + "/api/content/quoc-gia/" + encodeURIComponent(filterCountry)
               + "?page=" + page + "&limit=24";
      if (filterYear) url2 += "&year=" + encodeURIComponent(filterYear);
      return url2;
    }
    // Chỉ có year
    if (filterYear) {
      return BASEURL + "/api/content/nam/" + encodeURIComponent(filterYear)
           + "?page=" + page + "&limit=24";
    }
  }

  // ⭐ Xử lý slug
  if (!slug) {
    return BASEURL + "/api/content/phim-moi-cap-nhat/page/" + page + "?limit=24";
  }

  if (slug.indexOf("list:") === 0) {
    var listSlug = slug.substring(5);
    return BASEURL + "/api/content/" + listSlug + "/page/" + page + "?limit=24";
  }

  if (slug.indexOf("genre:") === 0) {
    var g = slug.substring(6);
    return BASEURL + "/api/content/the-loai/" + encodeURIComponent(g)
         + "?page=" + page + "&limit=24";
  }

  if (slug.indexOf("country:") === 0) {
    var c = slug.substring(8);
    return BASEURL + "/api/content/quoc-gia/" + encodeURIComponent(c)
         + "?page=" + page + "&limit=24";
  }

  if (slug.indexOf("year:") === 0) {
    var y = slug.substring(5);
    return BASEURL + "/api/content/nam/" + encodeURIComponent(y)
         + "?page=" + page + "&limit=24";
  }

  // Fallback
  return BASEURL + "/api/content/phim-moi-cap-nhat/page/" + page + "?limit=24";
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try {
    var fixed = (filtersJson || "{}")
      .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
      .replace(/:,/g, ":");
    var f = JSON.parse(fixed);
    page = parseInt(f.page) || 1;
  } catch (e) { /* ignore */ }

  return BASEURL + "/api/content/tim-kiem?keyword=" + encodeURIComponent(keyword || "")
       + "&page=" + page + "&limit=24";
}

function getUrlDetail(slug, datasend) {
    try {
        if (!slug) return "";
        if (slug.indexOf('http') === 0) {
            log("getUrlDetail[url]: \n" + slug);
            return slug;
        }
        var detailUrl = BASEURL + "/api/content/phim/" + slug;
        log("getUrlDetail[url]: \n" + detailUrl);
        return detailUrl;
    } catch (e) {
        log("getUrlDetail[err]:\n " + e);
        return "";
    }
}
// =============================================================================
// PARSER: LIST
// =============================================================================
function parseListResponse(html, apiUrl) {
  try {
    var data  = JSON.parse(html);
    var items = [];
    var list  = data.items || [];

    list.forEach(function (it) {
      items.push({
        id:              it.slug || "",
        title:           it.name || "",
        posterUrl:       it.poster_url || it.thumb_url || "",
        backdropUrl:     it.thumb_url  || it.poster_url || "",
        quality:         it.quality || "HD",
        year:            parseInt(it.year) || 0,
        episode_current: it.episode_current || "",
        lang:            it.sub || it.lang || ""
      });
    });

    var pag = data.pagination || {};
    return JSON.stringify({
      items: items,
      pagination: {
        currentPage:  pag.currentPage || pag.current_page || 1,
        totalPages:   pag.totalPages || pag.total_pages || 1,
        totalItems:   pag.totalItems || pag.total_items || items.length,
        itemsPerPage: pag.totalItemsPerPage || pag.items_per_page || 24
      }
    });
  } catch (e) {
    return JSON.stringify({
      items: [],
      pagination: { currentPage: 1, totalPages: 1 }
    });
  }
}

function parseSearchResponse(html, url) {
  return parseListResponse(html, url);
}

// =============================================================================
// PARSER: MOVIE DETAIL
// =============================================================================
function parseMovieDetail(html, apiUrl, datasend) {
  try {
    var data  = JSON.parse(html);
    var movie = data.movie || {};

    if (!movie.slug) {
      return JSON.stringify({
        id:          apiUrl || "error",
        title:       "Không có dữ liệu",
        description: "Response thiếu trường movie.slug",
        servers:     []
      });
    }

    // ⭐ Servers: [ { server_name, server_data: [ { episode_id, name, slug, filename, link_embed } ] } ]
    var rawServers = data.episodes || [];
    var servers    = [];

    rawServers.forEach(function (srv, sIdx) {
      var srvName = srv.server_name || ("Server " + (sIdx + 1));
      var srvEps  = srv.server_data || [];
      var episodes = [];

      srvEps.forEach(function (ep, eIdx) {
        var link = ep.link_embed || "";
        if (!link) return;

        var epName = ep.filename || ("Tập " + (ep.name || (eIdx + 1)));
        var epId  = ep.episode_id || xinkExtractId(link);
        // ⭐ Native: mở thẳng trang player playembed (cùng origin với Custom-Js)
        //    thay vì trang xem-phim xink.pro (iframe cross-origin → sniffer không thấy mạng).
        var watch = link || (epId ? (SITEURL + "/xem-phim/" + movie.slug + "?ep=" + epId) : "");
        if (watch && watch.indexOf("http") !== 0) {
          watch = "https://playembed.vip" + (watch.charAt(0) === "/" ? "" : "/") + watch;
        }
        // ⭐ Slug unique: kèm server index để tránh trùng "1", "2" giữa các server
        var epSlug = "s" + (sIdx + 1) + "-e" + (eIdx + 1) + "-" + (ep.slug || ep.name || "");

        episodes.push({
          id:   watch,                                                           // trang player playembed
          name: epName,
          slug: epSlug
        });
      });

      if (episodes.length > 0) {
        servers.push({ name: srvName, episodes: episodes });
      }
    });

    // Category (markdown link)
    var categoryMd = "";
    if (Array.isArray(movie.category) && movie.category.length > 0) {
      categoryMd = movie.category.map(function (c) {
        return "[" + (c.name || "").trim() + "](genre:" + (c.slug || "") + ")";
      }).join(", ");
    }

    // Country
    var countryMd = "";
    if (Array.isArray(movie.country) && movie.country.length > 0) {
      countryMd = movie.country.map(function (c) {
        return "[" + (c.name || "").trim() + "](country:" + (c.slug || "") + ")";
      }).join(", ");
    }

    // Casts / Director
    var castsStr = "";
    if (Array.isArray(movie.actor) && movie.actor.length > 0) {
      castsStr = movie.actor.join(", ");
    }
    var dirStr = "";
    if (Array.isArray(movie.director) && movie.director.length > 0) {
      dirStr = movie.director.join(", ");
    }

    return JSON.stringify({
      id:              movie.slug || "",
      title:           movie.name || "",
      originName:      movie.origin_name || "",
      posterUrl:       movie.poster_url || movie.thumb_url || "",
      backdropUrl:     movie.thumb_url  || movie.poster_url || "",
      description:     (movie.content || "").replace(/<[^>]*>/g, "").trim(),
      quality:         movie.quality || "HD",
      year:            parseInt(movie.year) || 0,
      rating:          movie.tmdb && movie.tmdb.vote_average
                         ? String(movie.tmdb.vote_average) : "",
      status:          movie.episode_current || movie.status || "",
      category:        categoryMd,
      country:         countryMd,
      episode_current: movie.episode_current || "",
      servers:         servers,
      duration:        movie.time || "",
      casts:           castsStr,
      director:        dirStr,
      lang:            movie.lang || ""
    });
  } catch (e) {
    return JSON.stringify({
      id:          apiUrl || "error",
      title:       "Lỗi tải chi tiết",
      description: e.message || String(e),
      servers:     []
    });
  }
}

// =============================================================================
// PARSER: DETAIL RESPONSE (fallback nếu App không bỏ qua fetch)
// =============================================================================
function rawJS(playerUrl) {
  return "(function(){if(window.__tpSn)return;window.__tpSn=1;window.__xDone=false;window.__xSent=false;" +
  "var L=function(x){try{console.log('[FILM4-SN] '+x);if(window.SnifferBridge&&SnifferBridge.log)SnifferBridge.log('[FILM4-SN] '+x)}catch(e){}};" +
  "function orig(){return (location.origin&&location.origin!=='null')?location.origin:'https://playembed.vip';}" +
  "function play(t,b,h){t=String(t||'').trim();if(window.__xDone||window.__xSent||t.indexOf('#EXTM3U')!==0)return false;window.__xDone=true;window.__xSent=true;try{if(window.SnifferBridge&&window.SnifferBridge.playM3u8Content)window.SnifferBridge.playM3u8Content(t,b||location.href,JSON.stringify(h||{}));else if(window.SnifferBridge&&window.SnifferBridge.play)window.SnifferBridge.play(b,JSON.stringify(h||{}));return true}catch(e){L(e);return false}}" +
  "function stream(u,ref){if(window.__xDone||window.__xSent)return;var h={'Referer':ref||location.href,'Origin':orig(),'User-Agent':navigator.userAgent};fetch(u,{headers:h,credentials:'include'}).then(function(r){return r.text()}).then(function(t){if(!play(t,u,h)&&!window.__xDone&&!window.__xSent&&window.SnifferBridge&&window.SnifferBridge.play){window.__xDone=true;window.__xSent=true;window.SnifferBridge.play(u,JSON.stringify(h))}})['catch'](L)}" +
  "function dec(p,iv,k){return crypto.subtle.digest('SHA-256',new TextEncoder().encode(k)).then(function(x){return crypto.subtle.importKey('raw',x,{name:'AES-GCM'},false,['decrypt'])}).then(function(x){var b=atob(p),a=new Uint8Array(b.length),v=new Uint8Array((iv.match(/.{1,2}/g)||[]).map(function(x){return parseInt(x,16)}));for(var i=0;i<b.length;i++)a[i]=b.charCodeAt(i);return crypto.subtle.decrypt({name:'AES-GCM',iv:v},x,a)}).then(function(x){return new TextDecoder().decode(x)})}" +
  "function got(d,u,k){if(!d||window.__xDone||window.__xSent)return;if(d.streamUrl)return stream(d.streamUrl,u);if(d.encrypted&&d.payload&&d.iv)dec(d.payload,d.iv,k||window.__onflix_session_token||'').then(function(x){x=String(x).trim();if(/^https?:\\/\\//i.test(x))stream(x,u);else play(x,u,{'Referer':u,'Origin':orig()})})['catch'](L)}" +
  "var F=window.fetch;window.fetch=function(i,o){var u=typeof i==='string'?i:i&&i.url,is=u&&u.indexOf('/api/stream')>=0,k='';try{var hh=o&&o.headers;k=hh&&hh.get?(hh.get('X-Turnstile-Session')||''):(hh&&(hh['X-Turnstile-Session']||hh['x-turnstile-session'])||'');if(!k&&i&&i.headers&&i.headers.get)k=i.headers.get('X-Turnstile-Session')||''}catch(e){}if(is)L('api/stream fetch '+u+' token='+(k?'YES':'NO'));return F.apply(this,arguments).then(function(r){if(is)r.clone().text().then(function(t){try{L('api/stream response '+r.status);got(JSON.parse(t),u,k)}catch(e){L('api json '+e)}});return r})};" +
  "var XO=XMLHttpRequest.prototype.open,XS=XMLHttpRequest.prototype.send,XH=XMLHttpRequest.prototype.setRequestHeader;XMLHttpRequest.prototype.open=function(m,u){this.__tpUrl=u;this.__tpTok='';return XO.apply(this,arguments)};XMLHttpRequest.prototype.setRequestHeader=function(n,v){try{if(String(n||'').toLowerCase()==='x-turnstile-session')this.__tpTok=String(v||'')}catch(e){}return XH.apply(this,arguments)};XMLHttpRequest.prototype.send=function(){var z=this;z.addEventListener('load',function(){var u=String(z.__tpUrl||'');if(u.indexOf('/api/stream')>=0){L('api/stream xhr '+z.status);try{got(JSON.parse(z.responseText),u,z.__tpTok||'')}catch(e){L('xhr json '+e)}}});return XS.apply(this,arguments)};" +
  "L('bridge installed')})();";
}

// =============================================================================
// SUBTITLE — nguồn chính: extras API (gota.edgecontent.site), phụ: scrape HTML
// =============================================================================
function extractOnflixSubtitles(html) {
    var subs = [];
    if (!html) return subs;

    // ⭐ Unescape Next.js RSC: \" → " ; \u0026 → & ; \\/ → /
    var src = String(html)
        .replace(/\\u0026/g, "&")
        .replace(/\\u003d/gi, "=")
        .replace(/\\\//g, "/")
        .replace(/\\"/g, '"')
        .replace(/\\\\/g, "\\");

    // ═══ 1. Sub tiếng Việt + đa ngôn ngữ (initialSubtitles) ═══
    var initMatch = src.match(/"initialSubtitles"\s*:\s*\[([\s\S]*?)\]\s*[,}]/);
    if (initMatch) {
        var arrStr = initMatch[1];
        var itemRe = /\{[^{}]*"language"\s*:\s*"([^"]+)"[^{}]*"subtitle_file"\s*:\s*"([^"]+)"[^{}]*\}/g;
        var m;
        while ((m = itemRe.exec(arrStr)) !== null) {
            if (m[1] && m[2]) subs.push({ lang: m[1], url: m[2], mimeType: "text/vtt" });
        }
    }

    // ═══ 2. Thumb.vtt (preview khi tua) ═══
    var vttMatch = src.match(/"vtt"\s*:\s*"(https?:[^"]+\.vtt[^"]*)"/);
    if (vttMatch && vttMatch[1]) subs.push({ lang: "Thumbnails Preview", url: vttMatch[1], mimeType: "text/vtt" });

    // ═══ 3. Sub gốc (extras) ═══
    var subMatch = src.match(/"sub"\s*:\s*"(https?:[^"]+)"/);
    if (subMatch && subMatch[1]) subs.push({ lang: "Sub gốc (extras)", url: subMatch[1], mimeType: "text/vtt" });

    log("Scrape HTML: " + subs.length + " sub");
    return subs;
}

// Giải mã chuỗi enc_XXX (hex XOR key lặp) — hàm d3 gốc của web
function onflixDecodeEnc(enc) {
  if (!enc) return "";
  if (enc.indexOf("enc_") !== 0) return enc;
  var hex = enc.substring(4);
  var out = "";
  try {
    for (var i = 0; i < hex.length; i += 2) {
      var b = parseInt(hex.substr(i, 2), 16) ^ ONFLIX_XOR_KEY.charCodeAt((i / 2) % ONFLIX_XOR_KEY.length);
      out += String.fromCharCode(b);
    }
    try { return decodeURIComponent(out); } catch (e) { return out; }
  } catch (e) {
    log("onflixDecodeEnc err: " + e);
    return "";
  }
}

// Bóc enc_ trong HTML Next.js (kể cả dạng escape RSC \"...\")
// Bóc enc_ trong HTML Next.js (kể cả dạng escape RSC \"...\", &quot;, \u0022)
function onflixExtractEnc(html) {
  if (!html) return "";
  var src = String(html);
  var m = src.match(/initialM3u8[\s\S]{0,40}?(enc_[0-9a-fA-F]{20,})/);
  if (m && m[1]) return m[1];
  m = src.match(/(enc_[0-9a-fA-F]{40,})/);
  return (m && m[1]) ? m[1] : "";
}

// ═══════════════════════════════════════════════════════════════
// HTML PLAYER — native httpRequest + vax.local để vượt Cloudflare
// ═══════════════════════════════════════════════════════════════
function xinkGetCookie(u) {
  try { if (typeof getCookie === "function") return String(getCookie(u) || ""); } catch (e) {}
  return "";
}

function xinkPageHeaders(cookie) {
  var h = {
    "User-Agent": UA,
    "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8",
    "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7",
    "Referer": EMBED_REF,
    "Upgrade-Insecure-Requests": "1",
    "Sec-Fetch-Dest": "document",
    "Sec-Fetch-Mode": "navigate",
    "Sec-Fetch-Site": "none",
    "Sec-Fetch-User": "?1"
  };
  if (cookie) h["Cookie"] = cookie;
  return h;
}

// Trang challenge Cloudflare / Turnstile?
function xinkIsChallengePage(b) {
  if (!b) return false;
  var s = String(b);
  var head = s.slice(0, 6000);
  if (/just a moment|cf-browser-verification|checking your browser|enable javascript and cookies|attention required|access denied|ddos-guard|turnstile|challenges\.cloudflare\.com|cf-error-details|please enable cookies|error 1015|error 1020/i.test(head)) return true;
  if (s.length < 16000 && /cloudflare/i.test(head) && /ray id|ie6 oldie|__cf_chl/i.test(head)) return true;
  return false;
}

// Trang thật? (loại trang challenge của Cloudflare)
function xinkIsRealPage(b) {
  if (!b || b.length < 512) return false;
  if (xinkIsChallengePage(b)) return false;
  return true;
}

function xinkFetchHtml(streamUrl) {
  if (!streamUrl || typeof httpRequest !== "function") return "";
  try {
    var r = httpRequest(streamUrl, {
      method: "GET",
      headers: xinkPageHeaders(xinkGetCookie(streamUrl)),
      timeout: 8000
    });
    if (!r) return "";
    var status = Number(r.status || r.statusCode) || 0;
    var b = (typeof r === "string") ? r : (r.body ? String(r.body) : "");
    log("page#1 httpRequest: status=" + (status || "?") + " len=" + b.length);
    if (status === 403 || status === 429 || status === 503 || xinkIsChallengePage(b)) {
      log("page#1: blocked (CF/Turnstile/" + status + ") → bail");
      return "";
    }
    if (onflixExtractEnc(b)) { log("page#1: enc_ OK"); return b; }
    if (xinkIsRealPage(b)) { log("page#1: page OK"); return b; }
  } catch (e) {
    log("page#1 err: " + e);
  }
  return "";
}

// ═══════════════════════════════════════════════════════════════
// EXTRAS SUBTITLE — nguồn chính (id playembed → gota.edgecontent.site)
// ═══════════════════════════════════════════════════════════════
function xinkExtractId(s) {
  var m = String(s || "").match(/\/(?:player|embed)\/([A-Za-z0-9]{16,})/i);
  if (m) return m[1];
  m = String(s || "").match(/[?&](?:ep|episode_id|id)=([A-Za-z0-9]{16,})/i);
  return m ? m[1] : "";
}

function xinkPlayerUrl(s) {
  var id = xinkExtractId(s);
  return id ? ("https://playembed.vip/player/" + id + "/sub") : "";
}

function xinkResolveStreamUrl(apiUrl) {
  var s = String(apiUrl || "");
  var p = "";
  try { if (typeof getparam === "function") p = getparam(s, "stream"); } catch (e) {}
  if (p) return p;
  var m = s.match(/[?&]stream=([^&]+)/i);
  if (m) { try { return decodeURIComponent(m[1]); } catch (e) { return m[1]; } }
  return s;
}

function xinkExtrasUrl(streamUrl) {
  var id = xinkExtractId(streamUrl);
  if (!id) return "";
  return "https://gota.edgecontent.site/" + id + "/extras";
}

function xinkFetchExtrasSubs(streamUrl) {
  var subs = [];
  var url = xinkExtrasUrl(streamUrl);
  if (!url) return subs;
  try {
    log("extras: " + url);
    var res = httpRequest(url, {
      method: "GET",
      headers: {
        "Accept": "application/json, text/plain, */*",
        "User-Agent": UA
      },
      timeout: 5000
    });
    if (!res || !res.isSuccessful || !res.body) { log("extras fetch fail"); return subs; }
    var data = JSON.parse(res.body);
    var arr = (data && data.subtitles) || [];
    var seen = {};
    for (var i = 0; i < arr.length; i++) {
      var it = arr[i] || {};
      var slug = String(it.slug || "").toLowerCase();
      var name = String(it.name || "");
      var lang = (slug === "tieng-viet" || /việt|vietnamese/i.test(name)) ? "vi"
               : (slug === "tieng-anh" || /english/i.test(name)) ? "en" : "";
      if (!lang || !it.url || seen[lang]) continue;
      seen[lang] = 1;
      subs.push({ lang: lang, name: name || lang, url: it.url, mimeType: "text/vtt" });
    }
    if (!subs.length) {
      for (var j = 0; j < arr.length; j++) {
        var x = arr[j] || {};
        if (x.url) subs.push({ lang: String(x.slug || "sub"), name: x.name || "", url: x.url, mimeType: "text/vtt" });
      }
    }
    log("extras subs: " + subs.length);
  } catch (e) {
    log("extras err: " + e);
  }
  return subs;
}

// ═══════════════════════════════════════════════════════════════
// Rewrite segment qua vax.local (kèm Referer) cho WebView / HLS.js
// ═══════════════════════════════════════════════════════════════
function xinkWrapSeg(u) {
  try {
    if (typeof window !== "undefined" && window.__VAX_LOCAL_OK !== true) return u;
    var payload = {
      url: u,
      headers: {
        "User-Agent": UA,
        "Accept": "*/*",
        "Accept-Language": "vi-VN,vi;q=0.9,en-US;q=0.8",
        "Referer": EMBED_REF,
        "Origin": "https://playembed.vip"
      },
      fallback: false
    };
    var b = btoa(unescape(encodeURIComponent(JSON.stringify(payload))));
    b = b.split("+").join("-").split("/").join("_");
    while (b.charAt(b.length - 1) === "=") b = b.slice(0, -1);
    return "https://vax.local/p?d=" + b;
  } catch (e) { return u; }
}

function xinkRewriteM3u8(m3u8, base) {
  var lines = String(m3u8 || "").split("\n"), out = [];
  for (var i = 0; i < lines.length; i++) {
    var l = lines[i].trim();
    if (!l) { out.push(lines[i]); continue; }
    if (l.charAt(0) === "#") {
      var m = l.match(/URI="([^"]+)"/);
      if (m && m[1]) {
        var u = m[1];
        if (u.indexOf("http") !== 0 && base) { try { u = new URL(u, base).href; } catch (e) {} }
        if (u.indexOf("http") === 0) out.push(lines[i].replace(/URI="[^"]+"/, 'URI="' + xinkWrapSeg(u) + '"'));
        else out.push(lines[i]);
      } else out.push(lines[i]);
    } else {
      var u2 = l;
      if (u2.indexOf("http") !== 0 && base) { try { u2 = new URL(u2, base).href; } catch (e) {} }
      out.push(u2.indexOf("http") === 0 ? xinkWrapSeg(u2) : u2);
    }
  }
  return out.join("\n");
}

// =============================================================================
// PARSER: DETAIL RESPONSE (episode → stream)
// =============================================================================
function parseDetailResponse(html, apiUrl, datasend) {
  var subs = [];
  var streamUrl = "";
  try {
    streamUrl = xinkResolveStreamUrl(apiUrl);
    var playerUrl = xinkPlayerUrl(streamUrl);
    var isWatchPage = /xink\.pro\/xem-phim\//i.test(streamUrl);
    log("stream: " + streamUrl);
    if (playerUrl) log("player: " + playerUrl);

    // ── 1. Sub: extras là nguồn chính ──
    subs = xinkFetchExtrasSubs(streamUrl);

    // ── 2. HTML player: chỉ gọi xinkFetchHtml tối đa 1 lần khi App chưa truyền HTML (và không phải trang challenge) ──
    var pageHtml = (typeof html === "string") ? html : "";
    var trimmedHtml = pageHtml.trim();
    var htmlMissing = (!trimmedHtml || trimmedHtml === streamUrl || trimmedHtml === String(apiUrl || "").split("|")[0].trim());
    if (!onflixExtractEnc(pageHtml) && !isWatchPage && !xinkIsChallengePage(pageHtml) && htmlMissing) {
      log("page(loader): empty → fetch once");
      var gotHtml = xinkFetchHtml(playerUrl || streamUrl);
      if (gotHtml && (onflixExtractEnc(gotHtml) || gotHtml.length > pageHtml.length)) pageHtml = gotHtml;
    } else if (xinkIsChallengePage(pageHtml)) {
      log("page(loader): CF/Turnstile challenge → skip retry");
    }

    // Sub scrape HTML chỉ là phụ
    if (!subs.length) subs = extractOnflixSubtitles(pageHtml);

    // ── 3. enc_ → master → media ──
    var enc = onflixExtractEnc(pageHtml);
    var masterUrl = enc ? onflixDecodeEnc(enc) : "";
    var playVid = "", mediaUrl = masterUrl;
    log("enc=" + (enc ? enc.slice(0, 14) + "…" : "NONE") + " | master=" + (masterUrl ? masterUrl.slice(0, 80) : "EMPTY"));

    if (masterUrl && masterUrl.indexOf("http") === 0) {
      log("masterUrl: " + masterUrl.slice(0, 120));
      try {
        var mRes = httpRequest(masterUrl, { method: "GET", headers: { "User-Agent": UA, "Referer": EMBED_REF } });
        var master = (mRes && mRes.isSuccessful && mRes.body) ? JSON.parse(mRes.body) : null;

        if (master && master.type === "master" && Array.isArray(master.qualities) && master.qualities.length) {
          var wantQid = -1;
          var qm = String(datasend || "").match(/qid=(\d+)/);
          if (qm) wantQid = parseInt(qm[1], 10);
          var quals = master.qualities.slice().sort(function (a, b) {
            var ra = parseInt(String(a.quality || "").replace(/\D/g, ""), 10) || a.bandwidth || 0;
            var rb = parseInt(String(b.quality || "").replace(/\D/g, ""), 10) || b.bandwidth || 0;
            return rb - ra;
          });
          var pick = quals[0];
          if (wantQid >= 0) {
            for (var qi = 0; qi < quals.length; qi++) {
              if (quals[qi].qid === wantQid) { pick = quals[qi]; break; }
            }
          }
          log("quality: " + pick.quality + " (qid=" + pick.qid + ")");
          mediaUrl = masterUrl + "&q=" + pick.qid;
          var medRes = httpRequest(mediaUrl, { method: "GET", headers: { "User-Agent": UA, "Referer": EMBED_REF } });
          var media = (medRes && medRes.isSuccessful && medRes.body) ? JSON.parse(medRes.body) : null;
          if (media && media.play_vid) { playVid = media.play_vid; log("play_vid len=" + playVid.length); }
          if (media && media.sub) {
            var has = false;
            for (var si = 0; si < subs.length; si++) { if (subs[si].url === media.sub) { has = true; break; } }
            if (!has) subs.push({ lang: "vi", name: "Sub gốc (extras)", url: media.sub, mimeType: "text/vtt" });
          }
        } else if (master && master.play_vid) {
          playVid = master.play_vid;
          log("master đã là media — play_vid len=" + playVid.length);
        }
      } catch (e) {
        log("master/media err: " + e);
      }
    } else {
      log("decode enc_ thất bại (HTML thiếu enc_ / bị Cloudflare)");
    }

    if (playVid && playVid.indexOf("#EXTM3U") !== 0) {
      log("play_vid mã hoá (" + playVid.length + " ký tự) → chuyển sang embed + Custom-Js");
    }

    // ── 3b. play_vid là URL CDN trực tiếp → native phát được ngay (không cần sniffer) ──
    if (playVid && /^https?:\/\//i.test(playVid)) {
      log("play_vid là URL trực tiếp: " + playVid.slice(0, 100));
      return JSON.stringify({
        url: playVid,
        isEmbed: false,
        mimeType: "application/x-mpegURL",
        headers: {
          "User-Agent": UA,
          "Referer": EMBED_REF,
          "Origin": "https://playembed.vip"
        },
        subtitles: subs
      });
    }

    // ── 4. Có m3u8 thô → trả về (m3u8Content cho native + blob URL cho WebView) ──
    //    play_vid mã hoá (base64url) KHÔNG dùng được → rơi xuống nhánh embed,
    //    Custom-Js sẽ bắt playlist đã giải mã từ player.
    if (playVid && playVid.indexOf("#EXTM3U") === 0) {
      var out = {
        m3u8Content: playVid,
        baseUrl: mediaUrl,
        mimeType: "application/x-mpegURL",
        isEmbed: false,
        headers: {
          "User-Agent": UA,
          "Referer": EMBED_REF,
          "Origin": "https://playembed.vip"
        },
        subtitles: subs
      };
      try {
        if (typeof window !== "undefined" && typeof Blob !== "undefined" && typeof URL !== "undefined" && URL.createObjectURL) {
          var rewritten = xinkRewriteM3u8(playVid, mediaUrl);
          out.url = URL.createObjectURL(new Blob([rewritten], { type: "application/vnd.apple.mpegurl" }));
        }
      } catch (e) { log("blob err: " + e); }
      if (!out.url) out.url = mediaUrl;
      return JSON.stringify(out);
    }

    // ── 5. Fallback: ưu tiên playembed (whitelist của WebView player) ──
    var embedUrl = playerUrl || streamUrl;
    var embRef   = playerUrl ? "https://playembed.vip/" : (isWatchPage ? "https://xink.pro/" : EMBED_REF);
    var embOrig  = (playerUrl ? "https://playembed.vip" : (isWatchPage ? "https://xink.pro" : "https://playembed.vip"));
    log("→ embed: " + embedUrl);
    // ⭐ isEmbed=false để App chạy Custom-Js trong EmbedSniffer (playerType
    //    embedtoexoplay). isEmbed=true sẽ khiến Custom-Js KHÔNG được thực thi.
    return JSON.stringify({
      url: embedUrl,
      mimeType: "text/html",
      isEmbed: false,
      headers: {
        "User-Agent": UA,
        "Referer": embRef,
        "Origin": embOrig,
        "Sniffer": "true",
        "Block-Ads": false,
        "Custom-Js": rawJS(playerUrl || xinkPlayerUrl(streamUrl))
      },
      subtitles: subs
    });
  } catch (e) {
    log("parseDetailResponse error: " + e);
    var _fallbackPlayer = xinkPlayerUrl(streamUrl) || streamUrl || "";
    return JSON.stringify({
      url: _fallbackPlayer,
      mimeType: "text/html",
      isEmbed: false,
      headers: {
        "User-Agent": UA,
        "Referer": EMBED_REF,
        "Origin": "https://playembed.vip",
        "Sniffer": "true",
        "Custom-Js": rawJS(_fallbackPlayer)
      },
      subtitles: subs || []
    });
  }
}



// =============================================================================
// CATEGORIES / COUNTRIES / YEARS
// =============================================================================
function parseCategoriesResponse(apiResponseJson) {
  return getPrimaryCategories();
}

function parseCountriesResponse(html) {
  var cfg = JSON.parse(getFilterConfig());
  return JSON.stringify(cfg.country || []);
}

function parseYearsResponse(html) {
  var cfg = JSON.parse(getFilterConfig());
  return JSON.stringify(cfg.year || []);
}

function getUrlCategories() { return BASEURL; }
function getUrlCountries()  { return ""; }
function getUrlYears()      { return ""; }

// =============================================================================
// LOG helper
// =============================================================================
function log(msg) {
  if (typeof console !== "undefined" && console.log) {
    console.log("[Xink] " + msg);
  }
}
