var BASEURL = "https://phimmini.com";
var NATIVE_URL = "https://example.com/";
var UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

function logPhimMini(message) {
  try { console.log("[PhimMini] " + message); } catch (e) {}
}

function getManifest() {
  return JSON.stringify({
    id: "minidrama",
    name: "Mini Drama [SHORT]",
    version: "1.0.5",
    author: "VAX",
    description: "Phim ngắn siêu chất lượng đến từ Minidrama.",
    BASEURL: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/minidrama.png",
    imageReferer: BASEURL + "/",
    isEnabled: true,
    isAdult: false,
    adblock: true,
    type: "shortfilm",
    layoutType: "VERTICAL",
    playerType: "exoplayer",
    subtitleCat: false,
    debug: true
  });
}

function abs(url) {
  if (!url) return "";
  url = String(url).replace(/&amp;/g, "&").replace(/\\\//g, "/");
  if (url.indexOf("http") === 0) return url;
  return BASEURL + (url.charAt(0) === "/" ? "" : "/") + url;
}

function decodeHtml(value) {
  return String(value || "")
    .replace(/&amp;/g, "&").replace(/&quot;/g, '"')
    .replace(/&#39;|&#x27;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">");
}

function parseNativePath(url) {
  var current = String(url || "");
  for (var i = 0; i < 4; i++) {
    var match = current.match(/[?&]phimmini=([^&]+)/);
    if (!match) break;
    var decoded;
    try { decoded = decodeURIComponent(match[1]); } catch (e) { decoded = match[1]; }
    if (!decoded || decoded === current) break;
    current = decoded;
  }
  return current;
}

function nativeUrl(path) {
  return NATIVE_URL + "?phimmini=" + encodeURIComponent(path);
}

function getPage(filtersJson) {
  try {
    var filters = JSON.parse(String(filtersJson || "{}"));
    return Math.max(1, parseInt(filters.page, 10) || 1);
  } catch (e) { return 1; }
}

function addPage(url, page) {
  if (page <= 1 || /[?&]page=\d+/i.test(url)) return url;
  return url + (url.indexOf("?") >= 0 ? "&" : "?") + "page=" + page;
}

function request(url, headers) {
  if (typeof httpRequest !== "function") return "";
  try {
    var reqHeaders = {
      "Accept": "text/html,application/xhtml+xml,application/json,*/*",
      "User-Agent": UA,
      "Referer": BASEURL + "/"
    };
    if (headers) {
      for (var k in headers) {
        if (headers.hasOwnProperty(k)) reqHeaders[k] = headers[k];
      }
    }
    var response = httpRequest(url, { method: "GET", headers: reqHeaders });
    logPhimMini("HTTP " + (response ? response.status : "no response") + " " + url);
    return response && response.isSuccessful ? String(response.body || "") : "";
  } catch (e) {
    logPhimMini("HTTP error " + (e.message || e));
    return "";
  }
}

function titleFromHtml(html) {
  var match = String(html || "").match(/<h1[^>]*>([\s\S]*?)<\/h1>/i);
  return match ? decodeHtml(match[1].replace(/<[^>]+>/g, "").trim()) : "";
}

function posterFromHtml(html) {
  var match = String(html || "").match(/property=["']og:image["'][^>]+content=["']([^"']+)/i);
  return match ? decodeHtml(match[1]) : "";
}

function slugFromUrl(url) {
  var match = String(url || "").match(/\/watch\/([^/?#]+)/i);
  return match ? match[1] : "";
}

function parseCards(html) {
  var items = [], seen = {};
  var cardBlocks = String(html || "").split(/class=["']card["']/i);
  for (var i = 1; i < cardBlocks.length; i++) {
    var block = cardBlocks[i];
    var hrefMatch = block.match(/href=["'](\/watch\/[^"'\s?#]+)/i);
    if (!hrefMatch) continue;

    var link = hrefMatch[1];
    var id = BASEURL + link;
    if (seen[id]) continue;
    seen[id] = 1;

    var titleMatch = block.match(/<h[1-6][^>]*class=["'][^"']*card__title[^"']*["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)<\/a>/i) ||
                     block.match(/<a[^>]+title=["']([^"']+)["'][^>]+href=["']\/watch\//i) ||
                     block.match(/alt=["']([^"']+)["']/i);
    var title = titleMatch ? decodeHtml(titleMatch[1].replace(/<[^>]+>/g, "").trim()) : slugFromUrl(id);

    var imgMatch = block.match(/<img[^>]+(?:src|data-src)=["']([^"']+)["']/i);
    var poster = imgMatch ? abs(imgMatch[1]) : "";

    items.push({
      id: id,
      title: title,
      posterUrl: poster,
      backdropUrl: poster,
      quality: "SHORT",
      lang: "vi"
    });
  }
  return items;
}

function parseListResponse(raw, url) {
  var html = request(parseNativePath(url)) || String(raw || "");
  var items = parseCards(html);
  var page = parseInt((parseNativePath(url).match(/[?&]page=(\d+)/i) || [])[1], 10) || 1;
  var hasNext = /<link[^>]+rel=["']next["']/i.test(html) || /[?&]page=\d+/i.test(html.match(/rel=["']next["'][^>]+href=["']([^"']+)/i) || "");
  logPhimMini("list page=" + page + " items=" + items.length + " next=" + hasNext);
  return JSON.stringify({ items: items, pagination: { currentPage: page, totalPages: hasNext ? 9999 : page } });
}

function parseSearchResponse(raw, url) { return parseListResponse(raw, url); }

function parseMovieDetail(raw, url) {
  var pageUrl = parseNativePath(url);
  var html = request(pageUrl) || String(raw || "");
  var slug = slugFromUrl(pageUrl);
  var movieId = (html.match(/data-movie-id=["'](\d+)/i) || [])[1] ||
                (html.match(/ajax_player\((\d+)/i) || [])[1] || "";
  var episodes = [], seen = {};
  var re = /href=["']([^"']*\/(?:watch|episode)\/[^"']+[?&]sv=([a-zA-Z0-9_-]*ep-(\d+))[^"']*)["']/gi;
  var match;
  while ((match = re.exec(html)) !== null) {
    var rawLink = match[1];
    var svCode = match[2];
    var number = parseInt(match[3], 10);
    if (!number || seen[number]) continue;
    seen[number] = 1;
    var epItem = {
      id: nativeUrl(abs(rawLink)),
      name: "Tập " + number,
      slug: svCode,
      number: number
    };
    if (movieId) epItem.datasend = movieId;
    episodes.push(epItem);
  }
  episodes.sort(function (a, b) { return a.number - b.number; });
  logPhimMini("detail slug=" + slug + " episodes=" + episodes.length);
  var poster = posterFromHtml(html);
  var description = (html.match(/<meta[^>]+name=["']description["'][^>]+content=["']([^"']+)/i) || [])[1] || "";
  return JSON.stringify({ id: BASEURL + "/watch/" + slug, title: titleFromHtml(html), posterUrl: poster,
    backdropUrl: poster, description: decodeHtml(description), quality: "SHORT", type: "shortfilm",
    servers: [{ name: "Mini Drama", episodes: episodes }] });
}

function parseSubtitlesFromM3u8(m3u8Url) {
  var subtitles = [];
  if (!m3u8Url || m3u8Url.indexOf(".m3u8") < 0) return subtitles;
  try {
    var content = request(m3u8Url);
    if (!content || content.indexOf("#EXTM3U") < 0) return subtitles;

    var baseUrl = m3u8Url.substring(0, m3u8Url.lastIndexOf("/") + 1);
    var lines = content.split("\n");
    var subPlaylists = [];

    for (var i = 0; i < lines.length; i++) {
      var line = lines[i];
      if (line.indexOf("TYPE=SUBTITLES") >= 0) {
        var nameMatch = line.match(/NAME="([^"]+)"/i);
        var langMatch = line.match(/LANGUAGE="([^"]+)"/i);
        var uriMatch = line.match(/URI="([^"]+)"/i);
        if (uriMatch) {
          var uri = uriMatch[1];
          if (uri.indexOf("http") !== 0) uri = baseUrl + uri;
          var lang = langMatch ? langMatch[1] : (nameMatch ? nameMatch[1] : "sub");
          var label = nameMatch ? nameMatch[1] : lang;
          subPlaylists.push({ label: label, lang: lang, uri: uri });
        }
      }
    }

    for (var j = 0; j < subPlaylists.length; j++) {
      var sp = subPlaylists[j];
      var spContent = request(sp.uri);
      if (spContent) {
        var vttMatch = spContent.match(/([^\r\n]+\.vtt[^\r\n]*)/i);
        if (vttMatch) {
          var vttFile = vttMatch[1].trim();
          var spBase = sp.uri.substring(0, sp.uri.lastIndexOf("/") + 1);
          var vttUrl = vttFile.indexOf("http") === 0 ? vttFile : spBase + vttFile;
          subtitles.push({
            url: vttUrl,
            lang: sp.lang,
            label: sp.label,
            mimeType: "text/vtt"
          });
        }
      }
    }
  } catch (e) {
    logPhimMini("parseSubtitles error: " + (e.message || e));
  }
  return subtitles;
}

function parseDetailResponse(raw, url, datasend) {
  var source = String(raw || "");
  var actualUrl = parseNativePath(url);
  if (source.indexOf("decrypt(") < 0 && actualUrl.indexOf("/watch/") >= 0) {
    var dsStr = String(datasend || "").trim();
    var movieId = /^\d+$/.test(dsStr) ? dsStr : "";
    var sv = (actualUrl.match(/[?&]sv=([^&]+)/i) || [])[1] || "";
    var fetchedHtml = false;
    if (!movieId || !sv) {
      var page = request(actualUrl);
      fetchedHtml = true;
      if (!movieId) {
        movieId = (page.match(/data-movie-id=["'](\d+)/i) || [])[1] || "";
      }
      if (!movieId) {
        movieId = (page.match(/ajax_player\((\d+)/i) || [])[1] || "";
      }
      if (!sv) {
        sv = (page.match(/ajax_player\(\d+\s*,\s*["']([^"']+)/i) || [])[1] || "sf-ep-1";
      }
    }
    if (movieId) {
      var player = request(BASEURL + "/api/movies/player?id=" + encodeURIComponent(movieId) + "&sv=" + encodeURIComponent(sv), {
        "X-Requested-With": "XMLHttpRequest",
        "Referer": actualUrl
      });
      if (!player && !fetchedHtml) {
        var pageFb = request(actualUrl);
        var fbId = (pageFb.match(/data-movie-id=["'](\d+)/i) || [])[1] || (pageFb.match(/ajax_player\((\d+)/i) || [])[1] || "";
        if (fbId && fbId !== movieId) {
          movieId = fbId;
          player = request(BASEURL + "/api/movies/player?id=" + encodeURIComponent(movieId) + "&sv=" + encodeURIComponent(sv), {
            "X-Requested-With": "XMLHttpRequest",
            "Referer": actualUrl
          });
        }
      }
      if (player) source = player;
      logPhimMini("player movie=" + movieId + " sv=" + sv + " bytes=" + source.length);
    }
  }
  var encoded = (source.match(/decrypt\(['"]([^'"]+)/i) || [])[1] || "";
  var stream = "";
  if (encoded) {
    try { stream = decodeURIComponent(escape(atob(encoded.replace(/\s/g, "")))); } catch (e) {}
  }
  if (!stream) {
    var direct = source.match(/https?:\/\/[^'"\s]+\.m3u8[^'"\s]*/i);
    stream = direct ? direct[0] : "";
  }
  var subtitles = parseSubtitlesFromM3u8(stream);
  logPhimMini("stream found=" + !!stream + " subs=" + subtitles.length + " url=" + String(url || "").slice(0, 120));
  return JSON.stringify({ url: stream, mimeType: "application/x-mpegURL", isEmbed: false,
    headers: { "Referer": BASEURL + "/", "User-Agent": UA }, subtitles: subtitles });
}

function getHomeSections() { return JSON.stringify([{ slug: "/", title: "Phim mới", type: "Grid" }]); }
function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Phim mới", slug: "/" },
    { name: "Khác", slug: "/category/khac" },
    { name: "Báo thù", slug: "/category/bao-thu" },
    { name: "Ngược luyến", slug: "/category/nguoc-luyen" },
    { name: "Phản công", slug: "/category/phan-cong" },
    { name: "Bí ẩn thân phận", slug: "/category/bi-an-than-phan" },
    { name: "Tâm lý", slug: "/category/tam-ly" },
    { name: "Gương vỡ lại lành", slug: "/category/guong-vo-lai-lanh" },
    { name: "Hiện Đại", slug: "/category/hien-dai" },
    { name: "Vả Mặt Xấu Xa", slug: "/category/va-mat-xau-xa" },
    { name: "Ngôn tình", slug: "/category/ngon-tinh" },
    { name: "Duyên định mệnh", slug: "/category/duyen-dinh-menh" },
    { name: "Che giấu thân phận", slug: "/category/che-giau-than-phan" },
    { name: "Huyền huyễn", slug: "/category/huyen-huyen" },
    { name: "Gia đình", slug: "/category/gia-dinh" },
    { name: "Nghịch cảnh", slug: "/category/nghich-canh" },
    { name: "Sủng ngọt", slug: "/category/sung-ngot" },
    { name: "Tổng tài", slug: "/category/tong-tai" },
    { name: "Xuyên không", slug: "/category/xuyen-khong" },
    { name: "Cưới trước yêu sau", slug: "/category/cuoi-truoc-yeu-sau" },
    { name: "Cổ đại", slug: "/category/co-dai" }
  ]);
}
function getFilterConfig() { return JSON.stringify({}); }
function getUrlList(slug, filtersJson) {
  var path = String(slug || "/");
  if (path.indexOf("http") !== 0) path = BASEURL + (path.charAt(0) === "/" ? path : "/" + path);
  return nativeUrl(addPage(path, getPage(filtersJson)));
}
function getUrlSearch(keyword, filtersJson) {
  return nativeUrl(addPage(BASEURL + "/search?q=" + encodeURIComponent(keyword || ""), getPage(filtersJson)));
}
function getUrlDetail(slug) {
  var value = String(slug || "");
  if (value.indexOf(NATIVE_URL + "?phimmini=") === 0) return value;
  return nativeUrl(value.indexOf("http") === 0 ? value : BASEURL + "/watch/" + value.replace(/^\//, ""));
}
function getUrlCategories() { return nativeUrl(BASEURL + "/category/bao-thu"); }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCategoriesResponse() { return "[]"; }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }
