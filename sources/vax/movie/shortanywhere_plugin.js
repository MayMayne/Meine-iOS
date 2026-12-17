var BASEURL = "https://anyshort.net";
var API = BASEURL + "/v1";
var LANG = "vi";
var DEVICE_ID = "vax-anyshort-webview";
var ACCESS_TOKEN = "";
var TOKEN_EXPIRES = 0;
var TITLE_CACHE = {};
var EPISODE_CACHE = {};
var HOME_CACHE = null;
var ANYSHORT_RESPONSE_CACHE = {};

function getManifest() {
  return JSON.stringify({
    id: "shortanywhere",
    name: "Short Anywhere [SHORT]",
    version: "1.0.3",
    author: "VAX",
    description: "Phim ngắn đa ngôn ngữ từ Short Anywhere",
    baseUrl: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/shortanywhere.png",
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

function logAnyShort(message) {
  try { console.log("[AnyShort] " + message); } catch (e) {}
}

function parseJson(raw, fallback) {
  try { return typeof raw === "string" ? JSON.parse(raw) : (raw || fallback); }
  catch (e) { return fallback; }
}

function requestApi(path, method, body) {
  if (typeof httpRequest !== "function") return null;
  var requestUrl = API + path;
  try {
    for (var attempt = 0; attempt < 2; attempt++) {
      var headers = {
        "Accept": "application/json",
        "User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36",
        "Origin": BASEURL,
        "Referer": BASEURL + "/vi/"
      };
      if (ACCESS_TOKEN) headers.Authorization = "Bearer " + ACCESS_TOKEN;
      if (body) headers["Content-Type"] = "application/json";
      logAnyShort("HTTP " + (method || "GET") + " " + path + (attempt ? " retry=" + attempt : ""));
      var response = httpRequest(requestUrl, {
        method: method || "GET",
        headers: headers,
        body: body ? JSON.stringify(body) : undefined
      });
      if (response && response.isSuccessful) {
        logAnyShort("HTTP " + response.status + " " + path + " bytes=" + String(response.body || "").length);
        return parseJson(response.body, null);
      }
      logAnyShort("HTTP fail " + path + " status=" + (response ? response.status : "no response")
        + " body=" + String(response && response.body || "").slice(0, 180));
      if (!response || response.status !== 401 || method === "POST" || attempt > 0) break;
      ACCESS_TOKEN = "";
      TOKEN_EXPIRES = 0;
      if (!ensureSession()) break;
    }
  } catch (e) {
    logAnyShort("request error: " + (e.message || e));
  }
  return null;
}

function httpGetAnyShort(path) {
  if (!path || path.indexOf("/v1/") === 0) {
    logAnyShort("invalid API path: " + String(path));
    return "";
  }
  if (!ensureSession()) {
    logAnyShort("session unavailable before " + path);
    return "";
  }
  var response = requestApi(path, "GET");
  if (!response && !ensureSession()) return "";
  if (!response) response = requestApi(path, "GET");
  return response ? JSON.stringify(response) : "";
}

function httpGetAnyShortBatch(paths) {
  var list = Array.isArray(paths) ? paths : [];
  if (!list.length) return [];
  if (typeof fetchAll !== "function") {
    return list.map(function(p) { return httpGetAnyShort(p); });
  }
  if (!ensureSession()) return list.map(function() { return ""; });
  var out = list.map(function() { return ""; });
  for (var attempt = 0; attempt < 2; attempt++) {
    var headers = {
      "Accept": "application/json",
      "User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36",
      "Origin": BASEURL,
      "Referer": BASEURL + "/vi/"
    };
    if (ACCESS_TOKEN) headers.Authorization = "Bearer " + ACCESS_TOKEN;
    var reqs = [];
    var idxMap = [];
    for (var i = 0; i < list.length; i++) {
      if (out[i] || !list[i] || list[i].indexOf("/v1/") === 0) continue;
      reqs.push({ url: API + list[i], method: "GET", headers: headers, timeout: 8 });
      idxMap.push(i);
    }
    if (!reqs.length) break;
    var resList = [];
    try { resList = fetchAll(reqs) || []; } catch (e) { resList = []; }
    var needAuth = false;
    for (var j = 0; j < reqs.length; j++) {
      var r = resList[j];
      var origIdx = idxMap[j];
      if (r && r.isSuccessful && r.body) {
        var parsed = parseJson(r.body, null);
        if (parsed) out[origIdx] = JSON.stringify(parsed);
      } else if (r && r.status === 401) {
        needAuth = true;
      }
    }
    if (!needAuth || attempt > 0) break;
    ACCESS_TOKEN = "";
    TOKEN_EXPIRES = 0;
    if (!ensureSession()) break;
  }
  return out;
}

function ensureSession() {
  if (ACCESS_TOKEN && Date.now() < TOKEN_EXPIRES) return true;
  logAnyShort("creating anonymous session");
  var result = requestApi("/auth/session", "POST", {
    platform: "web",
    device_id: DEVICE_ID
  });
  var data = result && result.data;
  if (!data || !data.access_token) {
    logAnyShort("session failed: " + JSON.stringify(result || {}));
    return false;
  }
  ACCESS_TOKEN = data.access_token;
  TOKEN_EXPIRES = Date.now() + Math.max(60, Number(data.expires_in || 1800) - 60) * 1000;
  logAnyShort("session ready expires_in=" + (data.expires_in || 1800));
  return true;
}

function api(path) {
  if (!ensureSession()) return null;
  var result = requestApi(path, "GET");
  return result;
}

var NATIVE_URL = "https://example.com/";

function makeNativeUrl(path) {
  return NATIVE_URL + "?anyshort=" + encodeURIComponent(path);
}

function getApiPath(url) {
  var match = String(url || "").match(/[?&]anyshort=([^&]+)/);
  if (match) {
    try { return decodeURIComponent(match[1]); } catch (e) { return match[1]; }
  }
  return String(url || "").replace(BASEURL, "");
}

function getSectionFromUrl(url) {
  var path = getApiPath(url);
  var match = path.match(/[?&]section=([^&]+)/);
  if (!match) return "";
  try { return decodeURIComponent(match[1]); } catch (e) { return match[1]; }
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "home-spotlight", title: "Đề xuất cho bạn", type: "Horizontal" },
    { slug: "home-new", title: "Mới cập nhật", type: "Grid" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Mới cập nhật", slug: "home-new" },
    { name: "Đề xuất cho bạn", slug: "home-spotlight" },
    { name: "Ngôn tình hiện đại", slug: "collection-1" },
    { name: "Vương giả trở về", slug: "collection-3" },
    { name: "Phục thù", slug: "tag-137" },
    { name: "Giới thượng lưu", slug: "tag-3" },
    { name: "Quả báo", slug: "tag-215" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({ sort: [
    { name: "Mới nhất", value: "newest" },
    { name: "Phổ biến", value: "popular" }
  ] });
}

var COLLECTION_PAGE_CACHE = {};

function getUrlList(slug, filtersJson) {
  var filters = parseJson(filtersJson, {}) || {};
  var page = parseInt(filters.page, 10) || 1;
  var s = String(slug || "");
  if (s && s.indexOf("http") === 0) return s;

  // 1. Phân loại collections
  if (s.indexOf("collection-") === 0) {
    var collectionId = s.substring(11);
    if (!/^\d+$/.test(collectionId)) return "";
    var colCacheKey = "col_" + collectionId;
    COLLECTION_PAGE_CACHE[colCacheKey] = COLLECTION_PAGE_CACHE[colCacheKey] || { 1: "" };
    var colCursor = (page > 1 && COLLECTION_PAGE_CACHE[colCacheKey][page]) ? COLLECTION_PAGE_CACHE[colCacheKey][page] : "";
    return makeNativeUrl("/collections/" + encodeURIComponent(collectionId)
      + "?lang=" + LANG + "&limit=30" + (colCursor ? "&cursor=" + encodeURIComponent(colCursor) : "")
      + "&page=" + page);
  }

  // 2. Phân loại tags
  if (s.indexOf("tag-") === 0) {
    var tagId = s.substring(4);
    var sort = encodeURIComponent(filters.sort || "popular");
    return makeNativeUrl("/tags/" + encodeURIComponent(tagId)
      + "/titles?lang=" + LANG + "&sort=" + sort + "&limit=30&page=" + page);
  }

  // 3. Phân loại home (Mới cập nhật / Đề xuất)
  if (s === "home-spotlight") {
    if (page > 1) {
      return makeNativeUrl("/browse?lang=" + LANG + "&sort=popular&limit=30&page=" + page);
    }
    return makeNativeUrl("/home?lang=" + LANG + "&section=" + encodeURIComponent(s));
  }
  if (s === "home-new") {
    // Trang 1 có thể dùng /home hoặc /browse, trang 2+ dùng /browse?sort=newest&page=N
    if (page > 1) {
      return makeNativeUrl("/browse?lang=" + LANG + "&sort=newest&limit=30&page=" + page);
    }
    return makeNativeUrl("/browse?lang=" + LANG + "&sort=newest&limit=30&page=1");
  }
  if (s.indexOf("home-") === 0) {
    if (page > 1) {
      return makeNativeUrl("/browse?lang=" + LANG + "&sort=newest&limit=30&page=" + page);
    }
    return makeNativeUrl("/home?lang=" + LANG + "&section=" + encodeURIComponent(s));
  }

  // 4. Mặc định /browse
  return makeNativeUrl("/browse?lang=" + LANG + "&sort=newest&limit=30&page=" + page);
}

function getUrlSearch(keyword, filtersJson) {
  var filters = parseJson(filtersJson, {}) || {};
  var page = parseInt(filters.page, 10) || 1;
  return makeNativeUrl("/search?lang=" + LANG + "&q=" + encodeURIComponent(keyword || "")
    + "&limit=30&page=" + page);
}

function getUrlDetail(slug) {
  if (!slug) return "";
  if (String(slug).indexOf(NATIVE_URL) === 0) {
    return makeNativeUrl(getApiPath(slug));
  }
  if (String(slug).indexOf("/episodes/") >= 0 && String(slug).indexOf("/play") >= 0) {
    var directEpisode = String(slug).match(/\/episodes\/(\d+)\/play/);
    return directEpisode ? makeNativeUrl("/episodes/" + directEpisode[1] + "/play?lang=" + LANG) : "";
  }
  var id = String(slug).match(/(?:title-)?(\d+)(?:\D*$)/);
  if (!id) id = String(slug).match(/\d+/);
  if (!id) return "";
  var episodeMatch = String(slug).match(/\/episodes\/(\d+)\/play/);
  var path = episodeMatch
    ? "/episodes/" + episodeMatch[1] + "/play?lang=" + LANG
    : "/titles/" + id[1] + "?lang=" + LANG;
  return makeNativeUrl(path);
}

function mapTitle(item) {
  if (!item || !item.title_id) return null;
  var id = String(item.title_id);
  TITLE_CACHE[id] = item;
  return {
    id: id,
    title: item.name || "",
    posterUrl: item.cover_url || "",
    backdropUrl: item.cover_url || "",
    description: "",
    quality: "SHORT",
    episode_current: (item.total_episodes || "") + " tập" + (item.is_completed ? " · Hoàn thành" : ""),
    year: "",
    lang: item.primary_language || LANG
  };
}

function parseListResponse(raw, url) {
  try {
    var apiPath = getApiPath(url);
    var cached = ANYSHORT_RESPONSE_CACHE[url];
    if (!cached) {
      cached = httpGetAnyShort(apiPath);
      if (cached) ANYSHORT_RESPONSE_CACHE[url] = cached;
    }
    var result = JSON.parse(cached || raw || "{}");
    var data = result.data;
    var items = [], currentPage = 1, totalPages = 1;
    var section = getSectionFromUrl(url);

    // Lấy page từ query url nếu có
    var urlPageMatch = apiPath.match(/[?&]page=(\d+)/);
    var reqPage = urlPageMatch ? parseInt(urlPageMatch[1], 10) : 1;

    if (apiPath.indexOf("/home?") >= 0 && data) {
      HOME_CACHE = {};
      var rails = data.rails || [];
      for (var r = 0; r < rails.length; r++) {
        var rail = rails[r];
        var key = rail.kind === "auto" ? "home-new" : ("tag-" + rail.ref);
        HOME_CACHE[key] = { next: rail.next || "" };
        if (section && key === section) items = rail.items || [];
      }
      if (section === "home-spotlight" && data.spotlight) items = data.spotlight.items || [];
      if (section === "home-new") {
        var newestRail = rails.filter(function(rail) { return rail && rail.kind === "auto"; })[0];
        items = newestRail ? (newestRail.items || []) : [];
      }
      currentPage = 1;
      totalPages = 9999;
    } else if (apiPath.indexOf("/search?") >= 0) {
      items = Array.isArray(data) ? data : (data && data.items) || [];
      var searchPage = result.page || {};
      currentPage = reqPage;
      totalPages = searchPage.has_more ? 9999 : reqPage;
    } else if (apiPath.indexOf("/collections/") >= 0) {
      var colData = data || {};
      items = Array.isArray(colData.items) ? colData.items : (Array.isArray(data) ? data : []);
      var colIdMatch = apiPath.match(/\/collections\/(\d+)/);
      var cId = colIdMatch ? colIdMatch[1] : "";
      var cNext = colData.next || "";
      if (cId) {
        var colKey = "col_" + cId;
        COLLECTION_PAGE_CACHE[colKey] = COLLECTION_PAGE_CACHE[colKey] || {};
        if (cNext) {
          COLLECTION_PAGE_CACHE[colKey][reqPage + 1] = cNext;
        }
      }
      currentPage = reqPage;
      totalPages = cNext ? (reqPage + 10) : reqPage;
    } else {
      // Tags hoặc Browse
      items = Array.isArray(data) ? data : (data && data.items) || [];
      var pageObj = result.page || {};
      currentPage = parseInt(pageObj.page, 10) || reqPage || 1;
      totalPages = parseInt(pageObj.pages, 10) || (pageObj.next || pageObj.has_more ? (currentPage + 10) : currentPage);
    }

    var mapped = [];
    for (var i = 0; i < items.length; i++) {
      var item = mapTitle(items[i]);
      if (item) mapped.push(item);
    }
    return JSON.stringify({ items: mapped, pagination: { currentPage: currentPage, totalPages: totalPages } });
  } catch (e) {
    logAnyShort("parse list error: " + (e.message || e));
    return JSON.stringify({ items: [], pagination: { currentPage: 1, totalPages: 1 } });
  }
}

function parseSearchResponse(raw, url) {
  return parseListResponse(raw, url);
}

function parseMovieDetail(raw, url) {
  try {
    var response = parseJson(raw, null);
    var detailPath = getApiPath(url);
    logAnyShort("detail start url=" + String(url || "").slice(0, 180) + " apiPath=" + detailPath);
    var pathTitleId = detailPath.match(/\/titles\/(\d+)/);
    var episodeRaw = "";
    if ((!response || !response.data) && pathTitleId && pathTitleId[1]) {
      var batchEpPath = "/titles/" + pathTitleId[1] + "/episodes?lang=" + LANG + "&limit=200";
      var batchRes = httpGetAnyShortBatch([detailPath, batchEpPath]);
      response = parseJson(batchRes[0], {});
      episodeRaw = batchRes[1] || "";
    } else if (!response || !response.data) {
      response = parseJson(httpGetAnyShort(detailPath), {});
    } else {
      response = response || {};
    }
    var title = response.data || {};
    var titleId = String(title.title_id || (pathTitleId && pathTitleId[1]) || "");
    if (!titleId) {
      logAnyShort("detail missing title_id response=" + String(raw || "").slice(0, 220));
      return JSON.stringify({ id: "", title: "", servers: [] });
    }
    logAnyShort("detail OK id=" + titleId + " title=" + (title.name || "")
      + " responseKeys=" + Object.keys(title).join(","));
    TITLE_CACHE[titleId] = title;
    var episodePath = "/titles/" + titleId + "/episodes?lang=" + LANG + "&limit=200";
    if (!episodeRaw) episodeRaw = httpGetAnyShort(episodePath);
    var episodeResponse = parseJson(episodeRaw, null);
    var episodes = episodeResponse && Array.isArray(episodeResponse.data) ? episodeResponse.data
      : (episodeResponse && episodeResponse.data && Array.isArray(episodeResponse.data.items) ? episodeResponse.data.items : []);
    logAnyShort("episodes id=" + titleId + " count=" + episodes.length
      + " response=" + String(episodeRaw || "").slice(0, 220));
    EPISODE_CACHE[titleId] = {};
    var episodeList = [];
    for (var i = 0; i < episodes.length; i++) {
      var ep = episodes[i];
      if (!ep || !ep.episode_id) continue;
      var epId = String(ep.episode_id);
      EPISODE_CACHE[titleId][epId] = { number: ep.episode_no, playable: ep.has_streams !== false };
      episodeList.push({
        id: makeNativeUrl("/episodes/" + epId + "/play?lang=" + LANG),
        name: "Tập " + (ep.episode_no || i + 1),
        slug: "ep-" + String(ep.episode_no || i + 1),
        datasend: epId
      });
    }
    var tags = (title.tags || []).map(function(tag) {
      return "[" + (tag.name || "") + "](/vi/tag/" + (tag.tag_id || "") + "/" + (tag.slug || "") + ")";
    }).filter(Boolean).join(", ");
    var detailResult = {
      id: titleId,
      title: title.name || "",
      originName: title.name || "",
      posterUrl: title.cover_url || "",
      backdropUrl: title.cover_url || "",
      description: title.description || "",
      year: title.published_at ? String(title.published_at).substring(0, 4) : "",
      quality: "SHORT",
      status: title.is_completed ? "Hoàn thành" : "Đang cập nhật",
      category: tags,
      episode_current: episodes.length + " tập",
      servers: [{ name: "AnyShort", episodes: episodeList }]
    };
    logAnyShort("detail result serverCount=" + detailResult.servers.length + " episodeCount=" + episodeList.length);
    return JSON.stringify(detailResult);
  } catch (e) {
    logAnyShort("parse detail error: " + (e.message || e));
    return JSON.stringify({ id: "", title: "", servers: [] });
  }
}

function normalizeSubtitles(value) {
  if (!Array.isArray(value)) return [];
  return value.map(function(item) {
    if (typeof item === "string") return { lang: "Phụ đề", url: item };
    if (!item || typeof item !== "object") return null;
    var subtitleUrl = item.url || item.src || item.file || item.subtitle_url || item.vtt;
    if (!subtitleUrl) return null;
    return {
      lang: item.lang || item.language || item.label || item.name || "Phụ đề",
      url: subtitleUrl,
      mimeType: item.mimeType || item.mime_type || ""
    };
  }).filter(Boolean);
}

function parseDetailResponse(raw, url, datasend) {
  try {
    var response = parseJson(raw, null);
    var playPath = getApiPath(url);
    var knownEpId = String(datasend || ((playPath.match(/\/episodes\/(\d+)/) || [])[1] || ""));
    var subRaw = "";
    var fetchedSub = false;
    var fetchedPlay = false;
    if ((!response || !response.data) && knownEpId) {
      var batchStream = httpGetAnyShortBatch([playPath, "/episodes/" + knownEpId + "/subtitles?lang=" + LANG]);
      response = parseJson(batchStream[0], {});
      subRaw = batchStream[1] || "";
      fetchedPlay = true;
      fetchedSub = true;
    } else if (!response || !response.data) {
      response = parseJson(httpGetAnyShort(playPath), {});
      fetchedPlay = true;
    }
    var data = response.data || response;
    if (!fetchedPlay && !data.selected && !data.streams && url) {
      var authorized = parseJson(httpGetAnyShort(playPath), null);
      if (authorized) {
        response = authorized;
        data = response.data || response;
      }
    }
    var selected = data.selected || {};
    var streams = data.streams || [];
    var stream = selected.url ? selected : (streams[0] || {});
    if (!stream.url) return JSON.stringify({ url: "", isEmbed: false });
    var subtitles = normalizeSubtitles(data.subtitles || response.subtitles || []);
    var episodeId = String(data.episode_id || knownEpId);
    if (!subtitles.length && episodeId) {
      var subtitleResponse = fetchedSub ? parseJson(subRaw, null) : parseJson(httpGetAnyShort("/episodes/" + episodeId + "/subtitles?lang=" + LANG), null);
      var subtitleData = subtitleResponse && (subtitleResponse.data || subtitleResponse.subtitles);
      subtitles = normalizeSubtitles(Array.isArray(subtitleData) ? subtitleData : []);
      logAnyShort("subtitles episode=" + episodeId + " count=" + subtitles.length
        + " response=" + String(subtitleResponse ? JSON.stringify(subtitleResponse) : "null").slice(0, 220));
    }
    return JSON.stringify({
      url: stream.url,
      isEmbed: false,
      mimeType: stream.protocol === "hls" || /\.m3u8(?:\?|$)/i.test(stream.url)
        ? "application/x-mpegURL" : "video/mp4",
      orientation: "portrait",
      headers: {
        "Referer": BASEURL + "/",
        "Origin": BASEURL,
        "User-Agent": "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36"
      },
      subtitles: subtitles
    });
  } catch (e) {
    logAnyShort("parse stream error: " + (e.message || e));
    return JSON.stringify({ url: "", isEmbed: false });
  }
}

function fetchPlayResponse(url) {
  try {
    var path = getApiPath(url);
    return httpGetAnyShort(path);
  } catch (e) {
    logAnyShort("play fetch error: " + (e.message || e));
    return "";
  }
}

function parseCategoriesResponse(raw) {
  try {
    var result = parseJson(httpGetAnyShort("/tags?lang=" + LANG + "&limit=100"), null) || JSON.parse(raw || "{}");
    var tags = result.data || [];
    return JSON.stringify(tags.map(function(tag) {
      return { name: tag.name || "", slug: String(tag.tag_id || "") };
    }));
  } catch (e) { return "[]"; }
}

function getUrlCategories() { return makeNativeUrl("/tags?lang=" + LANG + "&limit=100"); }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }
