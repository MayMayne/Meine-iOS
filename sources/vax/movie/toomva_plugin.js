// ===== TOOMVA.COM VAX PLUGIN =====
var iddomain = "toomva";
BASEURL = "https://toomva.com";
NEWDOMAIN = false;
var popup_html = "";

// ===== MANIFEST =====
function getManifest() {
  try {
    return JSON.stringify({
      "id": "toomva",
      "name": "Toomva [MOVIE]",
      "version": "1.5",
      "author": "alokillgtv",
      "info": "Nguồn phim song ngữ Anh-Việt từ Toomva.com\nPhụ đề EN + VI tách rời (.vtt), có 2 server dự phòng.",
      "baseUrl": BASEURL,
       "iconUrl": "https://vaxplugin.alokillgtv.workers.dev/img/icon2/toomva.png",
      "isEnabled": true,
      "isAdult": false,
      "adblock": true,
      "type": "MOVIE",
      "subtitleCat": false,
      "debug": true,
      "playerType": "exoplayer"
    });
  } catch (e) {
    return JSON.stringify({ id: "loi", name: "Plugin lỗi: " + e, baseUrl: BASEURL });
  }
}

// ===== MENU =====
function getHomeSections() {
  return JSON.stringify([
    { slug: "/Video-Hai/c=30", title: "Video Hài", type: "Horizontal" },
    { slug: "/Giai-tri/c=57", title: "Giải Trí", type: "Horizontal" },
    { slug: "/Hoat-hinh/c=4", title: "Hoạt Hình", type: "Horizontal" },
    { slug: "/phim-bo/c=13", title: "Phim Bộ", type: "Grid" },
  ]);
}

function getLISTmenu() {
  return JSON.stringify([
    { link: "/phim-bo/c=13", name: "Phim Bộ" },
    { link: "/phim-hai/c=1", name: "Phim Hài" },
    { link: "/Gia-dinh/c=3", name: "Gia Đình" },
    { link: "/Hoat-hinh/c=4", name: "Hoạt Hình" },
    { link: "/Hanh-dong/c=5", name: "Hành Động" },
    { link: "/Hinh-su/c=6", name: "Hình Sự" },
    { link: "/Khoa-hoc-vien-tuong/c=7", name: "KH Viễn Tưởng" },
    { link: "/Phieu-luu/c=8", name: "Phiêu Lưu" },
    { link: "/Tam-ly/c=9", name: "Tâm Lý" },
    { link: "/Kinh-di/c=54", name: "Kinh Dị" }
  ]);
}

// ===== URL BUILDERS =====
function getUrlList(slug, filtersJson) {
  try {
    if (slug && slug.indexOf("http") === 0) return slug;
    var page = 1;
    var path = slug || "/phim-bo/c=13";
    if (filtersJson) {
      var fixed = filtersJson.replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":').replace(/:,/g, ':');
      try {
        var f = JSON.parse(fixed);
        page = parseInt(f.page) || 1;
        if (f.category) path = Array.isArray(f.category) ? f.category[0].slug : f.category;
      } catch (e) { log("getUrlList parse: " + e); }
    }
    var url = BASEURL + (path.indexOf("/") === 0 ? "" : "/") + path;
    if (page > 1) url += (url.indexOf("?") > -1 ? "&" : "?") + "page=" + page;
    return url.replace(/([^:]\/)\/+/g, "$1");
  } catch (e) {
    log("getUrlList[err]: " + e);
    return BASEURL + "/phim-bo/c=13";
  }
}

function getUrlSearch(keyword, filtersJson) {
  try {
    var kw = encodeURIComponent(keyword || "");
    // Format URL giống form search của toomva
    return BASEURL + "/search/video?s=" + kw
         + "&search_filmsle=0"
         + "&search_filmsbo=1"
         + "&search_learn=1"
         + "&search_songs=1"
         + "&search_videos=1"
         + "&search_posts=1";
  } catch (e) {
    log("getUrlSearch[err]: " + e);
    return BASEURL;
  }
}

function getUrlDetail(slug) {
  if (!slug) return "";
  if (slug.indexOf("http") === 0) return slug;
  return BASEURL + "/" + slug.replace(/^\//, "");
}

// ===== LIST PARSER (dùng cho cả archive + search) =====
function parseListResponse(html, url) {
  try {
    var $doc = _$(html);
    var items = [];

    // Selector bắt cả <div> và <article> vì trang search dùng <article>
    $doc.find(".grid-search-video").each(function () {
      var $c = this;
      var $a = $c.find(".search-video-img a").first();
      if (!$a.length) $a = $c.find("a").first();
      var href = $a.attr("href") || "";
      if (!href) return;

      var title = $c.find("h4.search-title-e").text().trim() || $a.attr("title") || "";
      var titleEn = $c.find("h5.search-title-v").text().trim() || "";
      var poster = $c.find(".search-video-img img").attr("src") || "";
      if (poster && poster.indexOf("http") !== 0) poster = BASEURL + poster;

      var time = $c.find(".show-time-second").text().trim();
      var eps = $c.find(".eps-user").text().trim();
      var views = $c.find(".search-views").text().trim();
      var songNgu = $c.find(".song_ngu_flag").length > 0;

      // Số tập / thời lượng
      var epCur = "";
      if (eps) epCur = eps + " tập";
      else if (time) epCur = time;

      items.push({
        id: href,
        title: title,
        quality: "HD",
        episode_current: epCur,
        posterUrl: poster,
        backdropUrl: poster,
        year: "",
        lang: songNgu ? "Song Ngữ" : "Vietsub",
        originalTitle: titleEn,
        views: views
      });
    });

    // Pagination — toomva dùng ?page=N
    var currentPage = 1;
    var totalPages = 9999;
    if(url.indexOf("/search/") > -1){
      totalPages = 1;
    }
    
    var $pg = $doc.find(".pagination");
    if ($pg.length) {
      var $active = $pg.find("li.active span");
      if ($active.length) currentPage = parseInt($active.text()) || 1;
      var $last = $pg.find("li a").last();
      if ($last.length) {
        var m = ($last.attr("href") || "").match(/page=(\d+)/);
        if (m) totalPages = parseInt(m[1]);
      }
    }

    return JSON.stringify({
      items: items,
      pagination: { currentPage: currentPage, totalPages: totalPages }
    });
  } catch (e) {
    log("parseListResponse[err]: " + e);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(html, url) {
  return parseListResponse(html, url);
}

// ===== DETAIL PARSER =====
function parseMovieDetail(html, url) {
  try {
    var $doc = _$(html);

    var title = $doc.find("h1.title.single").first().text().trim();
    var titleEn = $doc.find("h2.title.single").first().text().trim();

    // Poster — nằm trong <video poster="...">
    var poster = $doc.find("video#video").attr("poster") || "";
    if (poster && poster.indexOf("http") !== 0) poster = BASEURL + poster;

    // Description
    var description = $doc.find(".body.single p").first().text().trim();

    // Danh sách tập — các <a class="btn-episode"> trong #container2
    var episodes = [];
    $doc.find("#container2 a.btn-episode").each(function () {
      var $ep = this;
      var href = $ep.attr("href") || "";
      var name = $ep.text().trim() || "Tập";
      if (href) {
        episodes.push({
          id: href,
          name: "Tập " + name,
          slug: href
        });
      }
    });

    // Phim lẻ — không có tập
    if (episodes.length === 0) {
      episodes.push({
        id: url,
        name: "Xem Ngay",
        slug: url
      });
    }

    var servers = [{
      name: "Toomva",
      episodes: episodes
    }];

    return JSON.stringify({
      id: url,
      title: title,
      originName: titleEn,
      posterUrl: poster,
      backdropUrl: poster,
      description: description,
      quality: "HD",
      year: "",
      rating: "",
      status: episodes.length + " tập",
      category: "",
      episode_current: episodes.length + " tập",
      servers: servers,
      duration: "",
      casts: "",
      director: "",
      country: "US",
      lang: "Song Ngữ",
      extra: ""
    });
  } catch (e) {
    log("parseMovieDetail[err]: " + e);
    return JSON.stringify({
      id: "error", title: "error",
      description: url + "\n" + e,
      servers: [{ name: "Error", episodes: [] }]
    });
  }
}

// ===== STREAM PARSER =====
// URL worker của bạn
var M3U8_SET = "https://m3u8set.alokillgtv02.workers.dev";
var USE_PROXY = false;
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

// Slug ổn định từ URL m3u8 gốc — dùng hash djb2 → base36
function makeSlug(m3u8Url) {
  var h = 5381;
  for (var i = 0; i < m3u8Url.length; i++) {
    h = ((h << 5) + h + m3u8Url.charCodeAt(i)) | 0;
  }
  return (h >>> 0).toString(36);
}

var REFERER_TOOMVA = "https://toomva.com/";

// GET text với Referer toomva
function httpGetText(url) {
  var res = httpRequest(url, {
    method: "GET",
    headers: {
      "User-Agent": UA,
      "Referer": REFERER_TOOMVA,
      "Origin": "https://toomva.com",
      "Accept": "*/*"
    }
  });
  if (!res || !res.isSuccessful) return null;
  var text = res.body || "";
  if (text.charCodeAt(0) === 0xFEFF) text = text.substring(1);
  return text;
}

// Kiểm tra có phải master playlist không
function isMasterPlaylist(text) {
  return text.indexOf("#EXT-X-STREAM-INF") > -1;
}

// Parse master → mảng variant {bandwidth, resolution, url}
function parseMaster(text, baseUrl) {
  var lines = text.split(/\r?\n/);
  var variants = [];
  var current = null;

  for (var i = 0; i < lines.length; i++) {
    var t = lines[i].trim();
    if (!t) continue;

    if (t.indexOf("#EXT-X-STREAM-INF:") === 0) {
      current = { bandwidth: 0, resolution: "", url: "" };
      var bw = t.match(/BANDWIDTH=(\d+)/);
      if (bw) current.bandwidth = parseInt(bw[1]) || 0;
      var res = t.match(/RESOLUTION=(\d+x\d+)/);
      if (res) current.resolution = res[1];
      continue;
    }

    if (t.charAt(0) === "#") continue;

    if (current) {
      // Dòng này là URL của variant
      current.url = /^https?:\/\//i.test(t) ? t : baseUrl + t;
      variants.push(current);
      current = null;
    }
  }
  return variants;
}

// Tính điểm variant: ưu tiên RESOLUTION, fallback BANDWIDTH
function variantScore(v) {
  var w = 0, h = 0;
  if (v.resolution) {
    var m = v.resolution.match(/(\d+)x(\d+)/);
    if (m) { w = parseInt(m[1]); h = parseInt(m[2]); }
  }
  // Điểm = số pixel + bandwidth/1000 để phá tie
  return w * h * 1000 + v.bandwidth;
}

// Chọn variant cao nhất
function pickBestVariant(variants) {
  if (!variants || variants.length === 0) return null;
  var best = variants[0];
  var bestScore = variantScore(best);
  for (var i = 1; i < variants.length; i++) {
    var s = variantScore(variants[i]);
    if (s > bestScore) { bestScore = s; best = variants[i]; }
  }
  return best;
}

// ============================================================
// fetchFixAndUpload — có xử lý master playlist
// ============================================================
function fetchFixAndUpload(m3u8Url) {
  console.log("[m3u8] fetch: " + m3u8Url);

  var text = httpGetText(m3u8Url);
  if (!text || text.indexOf("#EXTM3U") === -1) {
    console.log("[m3u8] fetch failed or invalid");
    return null;
  }

  var currentUrl = m3u8Url;
  var base = m3u8Url.substring(0, m3u8Url.lastIndexOf("/") + 1);

  // === Nếu là MASTER → chọn variant cao nhất rồi fetch playlist con ===
  if (isMasterPlaylist(text)) {
    var variants = parseMaster(text, base);
    console.log("[m3u8] master detected — " + variants.length + " variants");
    for (var v = 0; v < variants.length; v++) {
      console.log("[m3u8]   variant #" + v + ": " + variants[v].resolution
        + " bw=" + variants[v].bandwidth + " → " + variants[v].url);
    }

    var best = pickBestVariant(variants);
    if (!best) {
      console.log("[m3u8] no variant found");
      return null;
    }
    console.log("[m3u8] picked: " + best.resolution + " (bw=" + best.bandwidth + ")");

    // Fetch playlist con
    var subText = httpGetText(best.url);
    if (!subText || subText.indexOf("#EXTM3U") === -1) {
      console.log("[m3u8] sub-playlist fetch failed");
      return null;
    }

    // Đổi base cho playlist con để resolve relative segment đúng
    currentUrl = best.url;
    base = best.url.substring(0, best.url.lastIndexOf("/") + 1);
    text = subText;

    // Log để biết variant con có phải lại là master không
    if (isMasterPlaylist(text)) {
      console.log("[m3u8] WARN: sub-playlist vẫn là master, dừng ở đây");
      return null;
    }
  }

  // === Rewrite segment (như cũ) ===
  var lines = text.split(/\r?\n/);
  var out = [];
  var maxDur = 0;
  var hasEndList = false;

  function wrapSegment(fullUrl) {
    if (USE_PROXY) {
      return M3U8_SET + "/?seg=" + encodeURIComponent(fullUrl);
    }
    return fullUrl;
  }

  for (var i = 0; i < lines.length; i++) {
    var raw = lines[i];
    var t = raw.trim();
    if (!t) continue;
    if (t.indexOf("#EXT-X-ALLOW-CACHE") === 0) continue;
    if (t.indexOf("#EXT-X-MEDIA-SEQUENCE") === 0) continue;

    if (t.indexOf("#EXTINF:") === 0) {
      var m = t.match(/#EXTINF:([\d.]+)/);
      if (m) {
        var d = parseFloat(m[1]);
        if (d > maxDur) maxDur = d;
      }
      out.push(t);
      continue;
    }
    if (t.indexOf("#EXT-X-ENDLIST") === 0) {
      hasEndList = true;
      out.push(t);
      continue;
    }
    if (t.charAt(0) === "#") {
      out.push(t.replace(/URI="([^"]+)"/g, function (mk, uri) {
        var full = /^https?:\/\//i.test(uri) ? uri : base + uri;
        return 'URI="' + wrapSegment(full) + '"';
      }));
    } else {
      var full = /^https?:\/\//i.test(t) ? t : base + t;
      out.push(wrapSegment(full));
    }
  }

  var targetDur = Math.ceil(maxDur);
  if (targetDur < 1) targetDur = 1;
  if (!hasEndList) out.push("#EXT-X-ENDLIST");

  var finalLines = ["#EXTM3U", "#EXT-X-VERSION:3", "#EXT-X-TARGETDURATION:" + targetDur];
  for (var j = 0; j < out.length; j++) {
    if (out[j].indexOf("#EXT-X-TARGETDURATION:") === 0) continue;
    if (out[j] === "#EXTM3U") continue;
    if (out[j] === "#EXT-X-VERSION:3") continue;
    finalLines.push(out[j]);
  }
  var fixed = finalLines.join("\n") + "\n";

  console.log("[m3u8] proxy=" + USE_PROXY + " targetDur=" + targetDur + " segs=" + out.length);

  var slug = makeSlug(m3u8Url);
  var up = httpRequest(M3U8_SET + "/?slug=" + slug, {
    method: "POST",
    headers: {
      "Content-Type": "text/plain; charset=utf-8",
      "User-Agent": UA
    },
    body: fixed
  });
  if (!up || !up.isSuccessful) return null;

  return M3U8_SET + "/?slug=" + slug + "&m3u8=true";
}
// Probe 1 subtitle: fetch 1KB đầu → detect format + charset
function detectSubtitleMeta(subUrl) {
  var result = {
    url: subUrl,
    format: "vtt",
    mimeType: "text/vtt"   // default an toàn
  };

  try {
    var res = httpRequest(subUrl, {
      method: "GET",
      headers: {
        "User-Agent": UA,
        "Referer": "https://toomva.com/",
        "Origin": "https://toomva.com",
        "Range": "bytes=0-1023",
        "Accept": "*/*"
      }
    });

    if (!res || !res.isSuccessful) {
      console.log("[sub] fetch failed: " + (res ? res.status : "no res"));
      return result;
    }

    // 1) Content-Type từ header server
    var ct = "";
    if (res.headers) {
      ct = (res.headers["Content-Type"] || res.headers["content-type"] || "").toString().toLowerCase();
    }

    // 2) Sniff nội dung 1KB đầu
    var head = (res.body || "").substring(0, 1024).replace(/^\uFEFF/, "");
    var headTrim = head.replace(/^\s+/, "");

    var isVtt = /^WEBVTT/i.test(headTrim) || head.indexOf("WEBVTT") > -1;
    var isSrt = /^\d+\s*\r?\n\d{2}:\d{2}:\d{2}[,.]\d{3}\s*-->/.test(headTrim);

    // Ưu tiên: sniff body > header > đoán theo đuôi URL
    if (isVtt) {
      result.format = "vtt";
      result.mimeType = "text/vtt";
    } else if (isSrt) {
      result.format = "srt";
      result.mimeType = "application/x-subrip";
    } else if (ct) {
      if (ct.indexOf("vtt") > -1) {
        result.format = "vtt";
        result.mimeType = "text/vtt";
      } else if (ct.indexOf("subrip") > -1 || ct.indexOf("srt") > -1) {
        result.format = "srt";
        result.mimeType = "application/x-subrip";
      } else {
        // Giữ nguyên content-type server, đảm bảo có charset
        result.mimeType = ct + (ct.indexOf("charset") === -1 ? "" : "");
      }
    } else {
      // Fallback theo đuôi URL
      var u = subUrl.split("?")[0].toLowerCase();
      if (u.indexOf(".vtt") > -1) {
        result.format = "vtt";
        result.mimeType = "text/vtt";
      } else if (u.indexOf(".srt") > -1) {
        result.format = "srt";
        result.mimeType = "application/x-subrip";
      }
    }

    console.log("[sub] " + subUrl.substring(subUrl.lastIndexOf("/") + 1)
      + " → " + result.format + " (" + result.mimeType + ")"
      + " ct=" + (ct || "none"));
  } catch (e) {
    log("detectSubtitleMeta[err]: " + e);
  }
  return result;
}

// ===== SUBTITLE FIX HELPERS =====

// Phát hiện mojibake kiểu UTF-8 đọc nhầm Latin-1 (tiếng Việt)
function looksLikeMojibake(s) {
  if (!s) return false;
  var pats = ["Ã", "Ä‘", "á»", "áº", "Æ°", "Æ¡", "Ã¢", "Ãª", "Ã´", "Ã ", "Ã¡", "Ã©", "Ã¬", "á»‡", "áº¡"];
  var hits = 0;
  for (var i = 0; i < pats.length; i++) {
    if (s.indexOf(pats[i]) > -1 && ++hits >= 2) return true;
  }
  return false;
}

// Fix mojibake: coi từng charCode < 256 như 1 byte, decode lại UTF-8
function fixMojibake(str) {
  if (!str || !looksLikeMojibake(str)) return str;
  try {
    var bytes = new Uint8Array(str.length);
    for (var i = 0; i < str.length; i++) {
      var c = str.charCodeAt(i);
      if (c > 255) return str; // không phải mojibake thuần → trả nguyên
      bytes[i] = c;
    }
    if (typeof TextDecoder !== "undefined") {
      return new TextDecoder("utf-8", { fatal: false }).decode(bytes);
    }
    // Fallback decode UTF-8 thủ công
    var out = "", j = 0;
    while (j < bytes.length) {
      var b1 = bytes[j++];
      if (b1 < 0x80) { out += String.fromCharCode(b1); continue; }
      if (b1 >= 0xC0 && b1 < 0xE0 && j < bytes.length) {
        var b2 = bytes[j++];
        out += String.fromCharCode(((b1 & 0x1F) << 6) | (b2 & 0x3F));
      } else if (b1 >= 0xE0 && b1 < 0xF0 && j + 1 < bytes.length) {
        var b2 = bytes[j++], b3 = bytes[j++];
        out += String.fromCharCode(((b1 & 0x0F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F));
      } else if (b1 >= 0xF0 && j + 2 < bytes.length) {
        var b2 = bytes[j++], b3 = bytes[j++], b4 = bytes[j++];
        var cp = ((b1 & 0x07) << 18) | ((b2 & 0x3F) << 12) | ((b3 & 0x3F) << 6) | (b4 & 0x3F);
        cp -= 0x10000;
        out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
      } else {
        out += String.fromCharCode(b1);
      }
    }
    return out;
  } catch (e) { return str; }
}

// Chuẩn hoá VTT: bỏ BOM, fix HTML entities, fix dấu phẩy SRT → dấu chấm, đảm bảo header WEBVTT
function normalizeVtt(text) {
  if (!text) return "";
  text = text.replace(/^\uFEFF/, "");
  // Fix HTML entities (kể cả double-encoded &amp;gt;)
  text = text
    .replace(/&amp;gt;/g, ">")
    .replace(/&amp;lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&lt;/g, "<")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'");
  // Chuẩn hoá line endings
  text = text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  // SRT timestamp -> VTT timestamp
  text = text.replace(/(\d{2}:\d{2}:\d{2}),(\d{3})/g, "$1.$2");

  var trimmed = text.replace(/^\s+/, "");
  if (!/^WEBVTT/.test(trimmed)) {
    text = "WEBVTT\n\n" + trimmed;
  }
  return text.replace(/\s+$/, "") + "\n";
}

// Encode string (UTF-8) -> base64 (hỗ trợ cả btoa lẫn Base64 Android)
function utf8ToBase64(str) {
  var bytes = [];
  for (var i = 0; i < str.length; i++) {
    var c = str.charCodeAt(i);
    if (c < 0x80) bytes.push(c);
    else if (c < 0x800) bytes.push(0xC0 | (c >> 6), 0x80 | (c & 0x3F));
    else if (c >= 0xD800 && c <= 0xDBFF && i + 1 < str.length) {
      var c2 = str.charCodeAt(++i);
      var cp = 0x10000 + ((c - 0xD800) << 10) + (c2 - 0xDC00);
      bytes.push(0xF0 | (cp >> 18), 0x80 | ((cp >> 12) & 0x3F),
                 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
    } else bytes.push(0xE0 | (c >> 12), 0x80 | ((c >> 6) & 0x3F), 0x80 | (c & 0x3F));
  }
  var bin = "";
  for (var k = 0; k < bytes.length; k++) bin += String.fromCharCode(bytes[k]);
  if (typeof btoa === "function") { try { return btoa(bin); } catch (e) {} }
  if (typeof Base64 !== "undefined" && Base64.encode) return Base64.encode(bin);
  return null;
}

// Fetch sub → fix mojibake → normalize VTT → trả về data URI base64
function fetchSubtitleAsDataUri(subUrl) {
  try {
    var res = httpRequest(subUrl, {
      method: "GET",
      headers: {
        "User-Agent": UA,
        "Referer": REFERER_TOOMVA,
        "Origin": "https://toomva.com",
        "Accept": "*/*"
      }
    });
    if (!res || !res.isSuccessful) return null;

    var raw = res.body || "";

    // Fix mojibake (thử 2 lần cho trường hợp double-encoded)
    var fixed = fixMojibake(raw);
    if (looksLikeMojibake(fixed)) {
      var f2 = fixMojibake(fixed);
      if (!looksLikeMojibake(f2)) fixed = f2;
    }

    var vtt = normalizeVtt(fixed);
    var b64 = BASE64.encode(vtt);
    if (!b64) return null;

    return { url: "data:text/vtt;base64," + b64, mimeType: "text/vtt" };
  } catch (e) {
    log("fetchSubtitleAsDataUri[err]: " + e);
    return null;
  }
}



// ===== parseDetailResponse (thay thế hoàn toàn) =====
function parseDetailResponse(html, url) {
  try {
    var stream = "";
    var mimeType = "";   // ← để RỖNG, tự detect bên dưới
    var $doc = _$(html);

    // 1. Tìm URL stream gốc
    var $source = $doc.find("video source").first();
    if ($source.length) {
      stream = $source.attr("src") || "";
      // ✅ Đọc type từ chính thẻ <source>
      var srcType = ($source.attr("type") || "").trim();
      if (srcType) mimeType = srcType;
    }

    if (!stream) {
      var m = html.match(/var\s+videoSrc\s*=\s*['"]([^'"]+)['"]/);
      if (m) stream = m[1];
    }
    if (!stream) {
      var m3u8 = html.match(/https?:\/\/[^\s"'<>\\]+\.m3u8[^\s"'<>\\]*/i);
      if (m3u8) stream = m3u8[0];
    }
    if (!stream) {
      // ⚠️ URL mp4 có thể chứa dấu SPACE (nhạc: "Britney Spears - ...")
      // → dùng regex cho phép space bằng cách match tới dấu quote
      var mp4 = html.match(/https?:\/\/[^"'<>\\]+?\.mp4[^"'<>\\]*/i);
      if (mp4) stream = mp4[0];
    }

    // 2. Detect mimeType từ URL nếu chưa có (fallback)
    if (!mimeType && stream) {
      var u = stream.split("?")[0].toLowerCase();
      if (u.indexOf(".m3u8") > -1)      mimeType = "application/x-mpegURL";
      else if (u.indexOf(".mp4") > -1)  mimeType = "video/mp4";
      else if (u.indexOf(".webm") > -1) mimeType = "video/webm";
      else if (u.indexOf(".mpd") > -1)  mimeType = "application/dash+xml";
      else                              mimeType = "application/x-mpegURL";
    }

    // 3. Encode dấu SPACE (và các ký tự nguy hiểm) trong URL
    if (stream) {
      stream = stream
        .replace(/ /g, "%20")
        .replace(/\[/g, "%5B").replace(/\]/g, "%5D");
    }

    // 4. CHỈ fix m3u8 khi thực sự là HLS
    var isHls = (mimeType === "application/x-mpegURL" || mimeType === "application/vnd.apple.mpegurl")
             || (stream.indexOf(".m3u8") > -1);
    if (isHls && stream) {
      console.log("m3u8 gốc:\n" + stream);
      var newUrl = fetchFixAndUpload(stream);
      if (newUrl) stream = newUrl;
    }

    // 5. Subtitles EN + VI
    // 3. Subtitles EN + VI — probe từng file
      var subs = [];
      var enMatch = html.match(/enpath\s*=\s*['"]([^'"]+)['"]/);
      var viMatch = html.match(/vipath\s*=\s*['"]([^'"]+)['"]/);
      
     function pushSub(lang, rawPath) {
        if (!rawPath || rawPath === "/") return;
        var url = rawPath.indexOf("http") === 0 ? rawPath : BASEURL + rawPath;
      
        // Ưu tiên nhúng base64 (tránh mojibake + entities + CORS)
        var embedded = fetchSubtitleAsDataUri(url);
        if (embedded && embedded.url) {
          subs.push({ lang: lang, url: embedded.url, mimeType: embedded.mimeType });
          console.log("[sub] " + lang + " → embedded VTT base64 ("
            + embedded.url.length + " chars)");
          return;
        }
      
        // Fallback: dùng URL gốc
        var meta = detectSubtitleMeta(url);
        subs.push({ lang: lang, url: url, mimeType: meta.mimeType });
        console.log("[sub] " + lang + " → fallback URL");
      }
      
      if (enMatch && enMatch[1]) pushSub("en", enMatch[1]);
      if (viMatch && viMatch[1]) pushSub("vi", viMatch[1]);

    console.log("[Toomva] stream: " + stream);
    console.log("[Toomva] mime: " + mimeType);
    console.log("[Toomva] subs: " + JSON.stringify(subs));

    var $return = JSON.stringify({
      url: stream,
      mimeType: mimeType,
      isEmbed: false,
      headers: {
        "User-Agent": UA,
        "Referer": "https://toomva.com/",
        "Origin": "https://toomva.com"
      },
      subtitles: subs
    });
    //console.log("Return Parse\n" + $return);
    return $return
  } catch (e) {
    log("parseDetailResponse[err]: " + e);
    return JSON.stringify({
      url: "", mimeType: "", isEmbed: false,
      headers: {}, subtitles: []
    });
  }
}

function parseEmbedResponse(html, url) {
  return parseDetailResponse(html, url);
}

// ===== HELPERS =====
function getUrlCategories() { return BASEURL; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function buildMenu(menuStr, type) {
  var arr = JSON.parse(menuStr);
  var out = [];
  if (!arr || !Array.isArray(arr)) return out;
  var t = type !== undefined ? String(type).trim() : undefined;
  for (var i = 0; i < arr.length; i++) {
    var it = arr[i];
    if (!it || !it.link || !it.name) continue;
    var link = String(it.link).trim(), name = String(it.name).trim();
    if (t === "false") out.push({ slug: link, title: name, type: "Horizontal" });
    else if (t === "true") out.push({ slug: link, title: name, type: "Grid" });
    else out.push({ slug: link, name: name });
  }
  return out;
}

function parseCategoriesResponse() {
  try { return JSON.stringify(buildMenu(getLISTmenu())); }
  catch (e) { return JSON.stringify([]); }
}
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }

function getPrimaryCategories() {
  try { return JSON.stringify(buildMenu(getLISTmenu())); }
  catch (e) { return JSON.stringify([]); }
}
function getFilterConfig() {
  try { return JSON.stringify({ category: buildMenu(getLISTmenu()) }); }
  catch (e) { return JSON.stringify({ category: [] }); }
}