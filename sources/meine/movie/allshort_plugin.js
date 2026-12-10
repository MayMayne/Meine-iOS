var BASEURL = "https://any-drama.com";
var API = "https://api.any-drama.com";
var NATIVE_URL = "https://example.com/";
var UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36";

function logAnyDrama(message) {
  try { console.log("[AnyDrama] " + message); } catch (e) {}
}

function getManifest() {
  return JSON.stringify({
    id: "allshort",
    name: "All Short [SHORT]",
    version: "1.0.4",
    author: "alokillgtv",
    description: "Phim ngắn đa nguồn từ All Short, Lưu ý nguồn này chỉ có ngôn ngữ tiếng anh. Bạn cần dùng tính năng dịch bằng giọng nói để hiểu rõ",
    BASEURL: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/allshort.png",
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

function nativeUrl(url) {
  return NATIVE_URL + "?anydrama=" + encodeURIComponent(url);
}

function unwrap(url) {
  var value = String(url || "");
  for (var i = 0; i < 3; i++) {
    var match = value.match(/[?&]anydrama=([^&]+)/);
    if (!match) break;
    try { value = decodeURIComponent(match[1]); }
    catch (e) { value = match[1]; break; }
  }
  return value;
}

function parseJson(raw) {
  try { return JSON.parse(String(raw || "{}")); } catch (e) { return {}; }
}

function httpGet(url) {
  if (typeof httpRequest !== "function") return "";
  try {
    var response = httpRequest(url, {
      method: "GET",
      headers: {
        "Accept": "application/json",
        "User-Agent": UA,
        "Origin": BASEURL,
        "Referer": BASEURL + "/en/"
      }
    });
    logAnyDrama("HTTP " + (response ? response.status : "none") + " " + url);
    return response && response.isSuccessful ? String(response.body || "") : "";
  } catch (e) {
    logAnyDrama("HTTP error " + (e.message || e));
    return "";
  }
}

function apiPath(path) {
  var p = String(path || "/api/catalog/dramas?limit=30&offset=0");
  if (p.indexOf("http") === 0) return p;
  if (p.indexOf("/api/") !== 0) {
    p = "/api/catalog/dramas" + (p.indexOf("?") === 0 ? p : "?" + p.replace(/^&+/, ""));
  }
  // Thống nhất dùng limit & offset cho phân trang của AnyDrama
  p = p.replace(/([?&])take=\d+/g, "$1limit=30");
  p = p.replace(/([?&])skip=(\d+)/g, "$1offset=$2");
  if (p.indexOf("ui=") === -1) {
    p += (p.indexOf("?") >= 0 ? "&" : "?") + "ui=vi";
  }
  return API + p;
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "/api/catalog/dramas?sort=popular&limit=30&offset=0", title: "Phổ biến", type: "Horizontal" },
    { slug: "/api/catalog/dramas?limit=30&offset=0", title: "Mới cập nhật", type: "Grid" },
    { slug: "https://example.com/?cate=true", title: "Nguồn Phim", type: "Horizontal" }
  ]);
}

function getLISTmenu() {
  return JSON.stringify([
    { link: "/api/catalog/dramas?limit=30&offset=0", name: "Mới cập nhật" },
    { link: "/api/catalog/dramas?sort=popular&limit=30&offset=0", name: "Phổ biến" },
    { link: "/api/catalog/dramas?genre=romance&limit=30&offset=0", name: "Ngôn tình (Romance)" },
    { link: "/api/catalog/dramas?genre=revenge&limit=30&offset=0", name: "Báo thù (Revenge)" },
    { link: "/api/catalog/dramas?genre=fantasy&limit=30&offset=0", name: "Kỳ ảo (Fantasy)" },
    { link: "/api/catalog/dramas?genre=hidden-identity&limit=30&offset=0", name: "Ẩn danh (Hidden Identity)" },
    { link: "/api/catalog/dramas?genre=billionaire&limit=30&offset=0", name: "Tỷ phú (Billionaire)" },
    { link: "/api/catalog/dramas?genre=family-drama&limit=30&offset=0", name: "Gia đình (Family Drama)" },
    { link: "/api/catalog/dramas?genre=rebirth-time-travel&limit=30&offset=0", name: "Trọng sinh & Xuyên không" },
    { link: "/api/catalog/dramas?genre=ceo&limit=30&offset=0", name: "Tổng tài (CEO)" },
    { link: "/api/catalog/dramas?genre=historical&limit=30&offset=0", name: "Cổ trang (Historical)" },
    { link: "/api/catalog/dramas?genre=werewolf&limit=30&offset=0", name: "Người sói (Werewolf)" },
    { link: "/api/catalog/dramas?genre=mystery&limit=30&offset=0", name: "Bí ẩn (Mystery)" },
    { link: "/api/catalog/dramas?genre=mafia&limit=30&offset=0", name: "Hắc bang (Mafia)" },
    { link: "/api/catalog/dramas?genre=office-romance&limit=30&offset=0", name: "Tình công sở (Office Romance)" },
    { link: "/api/catalog/dramas?genre=supernatural&limit=30&offset=0", name: "Siêu nhiên (Supernatural)" },
    { link: "/api/catalog/dramas?genre=anime&limit=30&offset=0", name: "Hoạt hình (Anime)" },
    { link: "/api/catalog/dramas?genre=medical-drama&limit=30&offset=0", name: "Y khoa (Medical Drama)" },
    { link: "/api/catalog/dramas?genre=vampire&limit=30&offset=0", name: "Ma cà rồng (Vampire)" },
    { link: "/api/catalog/dramas?genre=action&limit=30&offset=0", name: "Hành động (Action)" },
    { link: "/api/catalog/dramas?genre=fantasy-romance&limit=30&offset=0", name: "Ngôn tình kỳ ảo" },
    { link: "/api/catalog/dramas?genre=sci-fi&limit=30&offset=0", name: "Viễn tưởng (Sci-Fi)" },
    { link: "/api/catalog/dramas?genre=thriller&limit=30&offset=0", name: "Giật gân (Thriller)" },
    { link: "/api/catalog/dramas?genre=comedy&limit=30&offset=0", name: "Hài hước (Comedy)" },
    { link: "/api/catalog/dramas?genre=cultivation-fantasy&limit=30&offset=0", name: "Tu tiên (Cultivation)" },
    { link: "/api/catalog/dramas?genre=apocalypse&limit=30&offset=0", name: "Mạt thế (Apocalypse)" },
    { link: "/api/catalog/dramas?genre=horror&limit=30&offset=0", name: "Kinh dị (Horror)" },
    { link: "/api/catalog/dramas?provider=pinedrama&limit=30&offset=0", name: "PineDrama" },
    { link: "/api/catalog/dramas?provider=dramabox&limit=30&offset=0", name: "DramaBox" },
    { link: "/api/catalog/dramas?provider=moboreels&limit=30&offset=0", name: "MoboReels" },
    { link: "/api/catalog/dramas?provider=freereels&limit=30&offset=0", name: "FreeReels" },
    { link: "/api/catalog/dramas?provider=reelshort&limit=30&offset=0", name: "ReelShort" },
    { link: "/api/catalog/dramas?provider=idrama&limit=30&offset=0", name: "iDrama" },
    { link: "/api/catalog/dramas?provider=goodshort&limit=30&offset=0", name: "GoodShort" },
    { link: "/api/catalog/dramas?provider=netshort&limit=30&offset=0", name: "NetShort" },
    { link: "/api/catalog/dramas?provider=joyreels&limit=30&offset=0", name: "JoyReels" },
    { link: "/api/catalog/dramas?provider=kalostv&limit=30&offset=0", name: "KalosTV" },
    { link: "/api/catalog/dramas?provider=happyshort&limit=30&offset=0", name: "HappyShort" },
    { link: "/api/catalog/dramas?provider=stardusttv&limit=30&offset=0", name: "StardustTV" },
    { link: "/api/catalog/dramas?provider=shortmax&limit=30&offset=0", name: "ShortMax" },
    { link: "/api/catalog/dramas?provider=flickreels&limit=30&offset=0", name: "FlickReels" },
    { link: "/api/catalog/dramas?provider=sereal&limit=30&offset=0", name: "Sereal+" },
    { link: "/api/catalog/dramas?provider=rapidtv&limit=30&offset=0", name: "RapidTV" },
    { link: "/api/catalog/dramas?provider=melolo&limit=30&offset=0", name: "Melolo" },
    { link: "/api/catalog/dramas?provider=flareflow&limit=30&offset=0", name: "FlareFlow" },
    { link: "/api/catalog/dramas?provider=flextv&limit=30&offset=0", name: "FlexTV" },
    { link: "/api/catalog/dramas?provider=dramawave&limit=30&offset=0", name: "DramaWave" },
    { link: "/api/catalog/dramas?provider=playlet&limit=30&offset=0", name: "Playlet" },
    { link: "/api/catalog/dramas?provider=dramabite&limit=30&offset=0", name: "Dramabite" },
    { link: "/api/catalog/dramas?provider=dotdrama&limit=30&offset=0", name: "DotDrama" },
    { link: "/api/catalog/dramas?provider=shortical&limit=30&offset=0", name: "Shortical" }
  ]);
}

function catelist() {
  return JSON.stringify([
    { id: "/api/catalog/dramas?provider=pinedrama&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/pinedrama.jpg", title: "PineDrama" },
    { id: "/api/catalog/dramas?provider=dramabox&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/dramashorts.jpg", title: "DramaBox" },
    { id: "/api/catalog/dramas?provider=moboreels&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/moboreels.jpg", title: "MoboReels" },
    { id: "/api/catalog/dramas?provider=freereels&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/freereels.jpg", title: "FreeReels" },
    { id: "/api/catalog/dramas?provider=reelshort&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/reelshort.jpg", title: "ReelShort" },
    { id: "/api/catalog/dramas?provider=idrama&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/idrama.jpg", title: "iDrama" },
    { id: "/api/catalog/dramas?provider=goodshort&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/goodshort.jpg", title: "GoodShort" },
    { id: "/api/catalog/dramas?provider=netshort&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/netshort.jpg", title: "NetShort" },
    { id: "/api/catalog/dramas?provider=joyreels&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/joyreels.jpg", title: "JoyReels" },
    { id: "/api/catalog/dramas?provider=kalostv&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/kalostv.jpg", title: "KalosTV" },
    { id: "/api/catalog/dramas?provider=happyshort&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/happyshort.jpg", title: "HappyShort" },
    { id: "/api/catalog/dramas?provider=stardusttv&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/stardust.jpg", title: "StardustTV" },
    { id: "/api/catalog/dramas?provider=shortmax&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/shortmax.jpg", title: "ShortMax" },
    { id: "/api/catalog/dramas?provider=flickreels&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/flickreels.jpg", title: "FlickReels" },
    { id: "/api/catalog/dramas?provider=sereal&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/sereal.jpg", title: "Sereal+" },
    { id: "/api/catalog/dramas?provider=rapidtv&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/rapidtv.jpg", title: "RapidTV" },
    { id: "/api/catalog/dramas?provider=melolo&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/melolo.jpg", title: "Melolo" },
    { id: "/api/catalog/dramas?provider=flareflow&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/flareflow.jpg?123", title: "FlareFlow" },
    { id: "/api/catalog/dramas?provider=flextv&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/flextv.jpg", title: "FlexTV" },
    { id: "/api/catalog/dramas?provider=dramawave&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/dramawave.jpg", title: "DramaWave" },
    { id: "/api/catalog/dramas?provider=playlet&limit=30&offset=0", img: BASEURL + "/providers/playlet.png", title: "Playlet" },
    { id: "/api/catalog/dramas?provider=dramabite&limit=30&offset=0", img: BASEURL + "/providers/dramabite.png", title: "Dramabite" },
    { id: "/api/catalog/dramas?provider=dotdrama&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/dotdrama.jpg", title: "DotDrama" },
    { id: "/api/catalog/dramas?provider=shortical&limit=30&offset=0", img: "https://vaxplugin.alokillgtv.workers.dev/img/shortflix/shortical.jpg", title: "Shortical" }
  ]);
}

function buildMenu(menuStr, type) {
  var menuArray = JSON.parse(menuStr);
  var menulist = [];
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
      menuItem = { slug: link, title: name, type: "Horizontal" };
    } else if (typeStr === "true") {
      menuItem = { slug: link, title: name, type: "Grid" };
    } else {
      menuItem = { slug: link, name: name };
    }
    menulist.push(menuItem);
  }
  return menulist;
}

function getPrimaryCategories() {
  try {
    var listurl = getLISTmenu();
    var menulist = buildMenu(listurl);
    return JSON.stringify(menulist);
  } catch (e) {
    logAnyDrama("getPrimaryCategories[err]: " + e);
    return JSON.stringify([]);
  }
}

function getFilterConfig() {
  try {
    var listurl = getLISTmenu();
    var menulist = buildMenu(listurl);
    return JSON.stringify({ category: menulist });
  } catch (e) {
    logAnyDrama("getFilterConfig[err]: " + e);
    return JSON.stringify({ category: [] });
  }
}

function getUrlList(slug, filtersJson) {
  try {
    var page = 1;
    var path = slug || "/api/catalog/dramas?limit=30&offset=0";
    if (filtersJson) {
      var fixedJson = String(filtersJson)
        .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
        .replace(/:,/g, ":");
      try {
        var filters = JSON.parse(fixedJson);
        page = parseInt(filters.page, 10) || 1;
        if (filters.category) {
          if (Array.isArray(filters.category) && filters.category.length > 0) {
            path = filters.category[0].slug || filters.category[0];
          } else if (typeof filters.category === "string") {
            path = filters.category;
          }
        }
      } catch (jsonErr) {}
    }

    if (String(path).indexOf("cate=true") > -1 || String(path).indexOf("base=cate") > -1) {
      return "https://example.com/?cate=true";
    }

    path = unwrap(path);
    // Tính offset theo trang (30 items/trang)
    var offset = Math.max(0, (page - 1) * 30);
    // Xoá tham số phân trang cũ và gán chuẩn limit & offset
    path = path.replace(/[?&](?:limit|take|offset|skip)=\d+/g, "");
    path += (path.indexOf("?") > -1 ? "&" : "?") + "limit=30&offset=" + offset;

    var fullUrl = apiPath(path);
    logAnyDrama("getUrlList url=" + fullUrl);
    return nativeUrl(fullUrl);
  } catch (e) {
    logAnyDrama("getUrlList[err]: " + e);
    return nativeUrl(apiPath("/api/catalog/dramas?limit=30&offset=0"));
  }
}

function getUrlSearch(keyword, filtersJson) {
  try {
    var page = 1;
    if (filtersJson) {
      var fixedJson = String(filtersJson)
        .replace(/([{,])\s*([a-zA-Z0-9_]+)\s*:/g, '$1"$2":')
        .replace(/:,/g, ":");
      try {
        var filters = JSON.parse(fixedJson);
        page = parseInt(filters.page, 10) || 1;
      } catch (e) {}
    }
    var offset = Math.max(0, (page - 1) * 30);
    var searchUrl = apiPath("/api/catalog/dramas?q=" + encodeURIComponent(keyword || "") + "&limit=30&offset=" + offset);
    logAnyDrama("getUrlSearch url=" + searchUrl);
    return nativeUrl(searchUrl);
  } catch (e) {
    logAnyDrama("getUrlSearch[err]: " + e);
    return nativeUrl(apiPath("/api/catalog/dramas?q=" + encodeURIComponent(keyword || "") + "&limit=30&offset=0"));
  }
}

function getUrlDetail(slug) {
  try {
    if (!slug) return "";
    var value = String(slug);
    // Chặn nếu là thư mục phân loại / nhà cung cấp
    if (value.indexOf("cate=true") > -1 || value.indexOf("/api/catalog/dramas?") > -1 || value === "dramas") {
      return getUrlList(value, "{}");
    }
    if (value.indexOf(NATIVE_URL + "?anydrama=") === 0) return value;
    var cleanSlug = unwrap(value).replace(/^.*\/watch\//, "").replace(/^.*\/dramas\//, "").replace(/[?#].*$/, "");
    if (!cleanSlug || cleanSlug === "dramas") return "";
    return nativeUrl(apiPath("/api/catalog/dramas/" + encodeURIComponent(cleanSlug)));
  } catch (e) {
    logAnyDrama("getUrlDetail[err]: " + e);
    return "";
  }
}

function getUrlCategories() {
  return BASEURL;
}

function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }

function parseCategoriesResponse() {
  return getPrimaryCategories();
}

function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }

function mapDrama(item) {
  if (!item || !item.slug) return null;
  var providerName = item.provider && item.provider.name ? item.provider.name : "SHORT";
  return {
    id: item.slug,
    title: item.title || item.slug,
    posterUrl: item.poster || "",
    backdropUrl: item.poster || "",
    description: item.synopsis || "",
    quality: providerName,
    episode_current: item.totalEpisodes ? item.totalEpisodes + " tập" : "Full",
    year: "",
    lang: item.language && (item.language.locale || item.language.name) || "Engsub"
  };
}

function parseListResponse(raw, url) {
  try {
    var rawUrl = String(url || "");
    if (rawUrl.indexOf("cate=true") > -1 || rawUrl.indexOf("base=cate") > -1) {
      var folderItems = [];
      var cateData = JSON.parse(catelist());
      for (var c = 0; c < cateData.length; c++) {
        var cate = cateData[c];
        folderItems.push({
          id: cate.id,
          title: cate.title,
          quality: "",
          episode_current: "Nguồn Phim",
          posterUrl: cate.img,
          backdropUrl: cate.img,
          isFolder: true,
          year: "",
          lang: ""
        });
      }
      return JSON.stringify({
        items: folderItems,
        pagination: { currentPage: 1, totalPages: 1 }
      });
    }

    var target = unwrap(rawUrl);
    var body = httpGet(target) || raw;
    var result = parseJson(body);
    var source = result.items || result.dramas || [];
    var items = [];
    for (var i = 0; i < source.length; i++) {
      var mapped = mapDrama(source[i]);
      if (mapped) items.push(mapped);
    }
    // AnyDrama trả về offset & total
    var limit = Number(result.limit || result.take || 30);
    var offset = Number(result.offset !== undefined ? result.offset : (result.skip || 0));
    var total = Number(result.total || 0);
    var page = Math.floor(offset / limit) + 1;
    var pages = total ? Math.ceil(total / limit) : (items.length >= limit ? page + 1 : page);
    logAnyDrama("list page=" + page + " items=" + items.length + " total=" + total);
    return JSON.stringify({
      items: items,
      pagination: { currentPage: page, totalPages: Math.max(1, pages) }
    });
  } catch (e) {
    logAnyDrama("parseListResponse[err]: " + e);
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(raw, url) {
  return parseListResponse(raw, url);
}

function parseMovieDetail(raw, url) {
  try {
    var target = unwrap(url);
    var match = target.match(/\/dramas\/([^/?#]+)/i);
    var slug = match ? decodeURIComponent(match[1]) : target.replace(/^.*\//, "").replace(/[?#].*$/, "");
    if (!slug || slug === "dramas" || slug.indexOf("limit=") > -1 || slug.indexOf("provider=") > -1) {
      logAnyDrama("parseMovieDetail skip non-movie slug=" + slug);
      return JSON.stringify({ id: "", title: "", servers: [] });
    }
    var detailUrl = apiPath("/api/catalog/dramas/" + encodeURIComponent(slug));
    var result = parseJson(httpGet(detailUrl) || raw);
    var episodes = [];
    var list = result.episodes || [];
    for (var i = 0; i < list.length; i++) {
      var episode = list[i];
      if (!episode || !episode.id) continue;
      episodes.push({
        id: nativeUrl(API + "/api/play/" + episode.id),
        name: episode.title || ("Tập " + episode.number),
        slug: "ep-" + episode.number
      });
    }
    var serverName = (result.provider && result.provider.name) || "AnyDrama";
    logAnyDrama("detail slug=" + slug + " episodes=" + episodes.length);
    return JSON.stringify({
      id: result.slug || slug,
      title: result.title || slug,
      posterUrl: result.poster || "",
      backdropUrl: result.poster || "",
      description: result.synopsis || "",
      quality: serverName,
      type: "shortfilm",
      servers: [{ name: serverName, episodes: episodes }]
    });
  } catch (e) {
    logAnyDrama("parseMovieDetail[err]: " + e);
    return JSON.stringify({ id: "", title: "", servers: [] });
  }
}

function parseDetailResponse(raw, url) {
  try {
    var target = unwrap(url);
    var result = parseJson(httpGet(target) || raw);
    var subtitles = [];
    var rawSubs = result.subtitles || [];
    for (var i = 0; i < rawSubs.length; i++) {
      var subtitle = rawSubs[i];
      if (!subtitle || !subtitle.url) continue;
      subtitles.push({
        language: subtitle.lang || "en",
        label: (subtitle.lang || "en").toUpperCase(),
        url: subtitle.url
      });
    }
    var streamUrl = String(result.url || "");
    logAnyDrama("play stream=" + !!streamUrl + " subtitles=" + subtitles.length);
    return JSON.stringify({
      url: streamUrl,
      mimeType: String(result.format || "mp4").toLowerCase() === "hls" ? "application/x-mpegURL" : "video/mp4",
      isEmbed: false,
      headers: {},
      subtitles: subtitles
    });
  } catch (e) {
    logAnyDrama("parseDetailResponse[err]: " + e);
    return JSON.stringify({ url: "", mimeType: "video/mp4", isEmbed: false, headers: {}, subtitles: [] });
  }
}
