/*
 * HOTPLOT CONFIG - cập nhật cookie/header tại đây khi phiên hết hạn.
 * Cookie mẫu dưới đây là cookie phiên do người dùng cung cấp; cf_clearance
 * và hp_session thường hết hạn, không nên coi chúng là bí mật cố định.
 */
var HOTPLOT_CONFIG = {
  BASE_URL: 'https://hotplot.ai',
  API_URL: 'https://hotplot.ai/api/v1',
  LOCALE: 'vi',
  COOKIE: 'hp_anon=0440a86c-0824-d817-5327-5eb4f4bb3fd1; visitor_id=0440a86c-0824-d817-5327-5eb4f4bb3fd1; hp_device=f55d2e87b9ef7fc0379e10cdd62ce959; cf_clearance=CphdnOshaHC6NvONnMzxM3P7nRY_ZHee9F7fAenvtpyVim7qqOq0OgCUlAjopVcrBElnEV-cI2T_nP_yHX8drHzqYNKfKlFBNQBwZTkGF2VRW89QuCbeWmVxdyXDMjcYoa8tNQiPtbgCHsJBwm3ctsug2FdJ99lgkW6CSdFragmlGw9PpVduX9BcOkjgkTH-Z75CPE5vobY91Rsx_hNpknw673jR9tDdw5VnnFOyMxgUbvnpbG_UdBgLolW96SuYwCcnWv2OrGP2uTmfkIGGxwKCgGEmiX6JDEdFiG01dQsMveeHaDlmdzsKx5iT7uuAAQgvCeG0xFPuRcI; _ga=GA1.1.1141811250.1793698833; g_state={"i_l":0,"i_ll":1793698855590,"i_b":"7lmuGmeLNodv23oR2RLQl1Z8HhmTy9qGb1FybcPnVjI","i_e":{"enable_itp_optimization":24},"i_et":1793698855590}; hp_session=pfYz2yuemBmbZbZm6_J-WOkSUcg-WZ_GulyCkx7S5zw; _ga_XW84Y5W4D4=GS2.1.s1793698832$o1$g1$t1793698884$j8$l0$h0',
  USER_AGENT: 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 Chrome/127.0.0.0 Safari/537.36',
  REFERER: 'https://hotplot.ai/',
  ORIGIN: 'https://hotplot.ai'
};

var BASEURL = HOTPLOT_CONFIG.BASE_URL;
var HOTPLOT_API = HOTPLOT_CONFIG.API_URL;

function hpHeaders() {
  return {
    Accept: '*/*',
    'Content-Type': 'application/json',
    Cookie: HOTPLOT_CONFIG.COOKIE,
    Origin: HOTPLOT_CONFIG.ORIGIN,
    Referer: HOTPLOT_CONFIG.REFERER,
    'User-Agent': HOTPLOT_CONFIG.USER_AGENT
  };
}

function hpJson(raw, fallback) {
  try { return typeof raw === 'string' ? JSON.parse(raw) : (raw || fallback); }
  catch (e) { return fallback; }
}

function hpData(raw) {
  var j = hpJson(raw, {});
  return j && j.data ? j.data : j;
}

function hpImage(url) {
  if (!url) return '';
  return String(url).indexOf('http') === 0 ? url : BASEURL + url;
}

function hpAbsoluteUrl(value, base) {
  if (!value) return '';
  if (/^https?:\/\//i.test(value)) return value;
  try { return new URL(value, base).href; } catch (e) { return value; }
}

function hpPlaylistSubs(text, manifestUrl) {
  if (!text || text.indexOf('#EXT-X-MEDIA') < 0) return [];
  var out = [], lines = String(text).split(/\r?\n/);
  lines.forEach(function(line) {
    if (!/^#EXT-X-MEDIA:/i.test(line) || !/TYPE=SUBTITLES/i.test(line)) return;
    var uri = (line.match(/URI="([^"]+)"/i) || [])[1] || '';
    var lang = (line.match(/LANGUAGE="([^"]+)"/i) || [])[1] || 'vi';
    var name = (line.match(/NAME="([^"]+)"/i) || [])[1] || lang;
    if (uri) out.push({ url: hpAbsoluteUrl(uri, manifestUrl), lang: lang, language: lang, label: name });
  });
  return out;
}

function getManifest() {
  return JSON.stringify({
    id: 'shorthot', 
    name: 'Short Hot [SHORT]', 
    version: '1.0.2', 
    author: 'alokillgtv',
    BASEURL: BASEURL, 
    iconUrl: 'https://vaxplugin.alokillgtv.workers.dev/img/icon2/shorthot.png',
    isEnabled: true, type: 'shortfilm', playerType: 'exoplayer', 
    adblock: true, subtitleCat: false
  });
}

function getHomeSections() {
  return JSON.stringify([
    { slug: 'popular', title: 'Phổ biến', type: 'Horizontal' },
    { slug: 'latest', title: 'Mới cập nhật', type: 'Grid' }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
  ]);
}

function getUrlList(slug, filtersJson) {
  var f = hpJson(filtersJson, {}), page = parseInt(f.page, 10) || 1;
  var limit = parseInt(f.limit, 10) || 20;
  var offset = parseInt(f.offset, 10);
  if (isNaN(offset)) offset = (page - 1) * limit;
  var sort = slug === 'latest' ? 'latest' : 'popular';
  var q = HOTPLOT_API + '/shows?sort=' + encodeURIComponent(sort)
    + '&limit=' + limit + '&offset=' + offset + '&page=' + page
    + '&locale=' + HOTPLOT_CONFIG.LOCALE;
  if (String(slug).indexOf('genre:') === 0) {
    /* API /shows không nhận genre ổn định; lọc client-side từ response chung. */
    q += '|data:genre=' + encodeURIComponent(String(slug).substring(6));
  }
  return q;
}

function getUrlSearch(keyword, filtersJson) {
  var f = hpJson(filtersJson, {}), page = parseInt(f.page, 10) || 1;
  var limit = parseInt(f.limit, 10) || 20;
  var offset = parseInt(f.offset, 10);
  if (isNaN(offset)) offset = (page - 1) * limit;
  return HOTPLOT_API + '/search?q=' + encodeURIComponent(keyword || '')
    + '&locale=' + HOTPLOT_CONFIG.LOCALE + '&limit=' + limit
    + '&offset=' + offset + '&page=' + page;
}

function getUrlDetail(slug) {
  return HOTPLOT_API + '/pages/show?slug=' + encodeURIComponent(slug || '');
}

function hpItem(item) {
  item = item || {};
  var id = item.id || item.slug || '';
  return {
    id: item.slug || id,
    title: item.title || item.name || '',
    posterUrl: hpImage(item.poster_url || item.posterUrl || item.poster),
    backdropUrl: hpImage(item.backdrop_url || item.backdropUrl || item.hero_url),
    description: item.synopsis || item.description || '',
    episode_current: item.episodes_published ? String(item.episodes_published) : '',
    year: item.year || '',
    quality: item.genre_label || '',
    datasend: id
  };
}

function parseListResponse(raw) {
  var d = hpData(raw), items = d.items || d.shows || d.results || d.suggestions || [];
  if (!Array.isArray(items)) items = [];
  var genre = '';
  var sourceUrl = String(arguments[1] || '');
  var marker = sourceUrl.match(/\|data:genre=([^&]+)/i);
  if (marker) {
    try { genre = decodeURIComponent(marker[1]); } catch (e) { genre = marker[1]; }
  }
  if (genre) {
    var filtered = items.filter(function(item) {
      var values = [];
      if (item.genre) values = values.concat(Array.isArray(item.genre) ? item.genre : [item.genre]);
      if (item.genres) values = values.concat(Array.isArray(item.genres) ? item.genres : [item.genres]);
      values.push(item.genre_label || '');
      return values.some(function(v) { return String(v).toLowerCase().replace(/\s+/g, '-') === genre.toLowerCase(); });
    });
    /* Không làm trắng trang nếu API không gửi field genre trong item. */
    if (filtered.length) items = filtered;
  }
  return JSON.stringify({
    items: items.map(hpItem),
    pagination: {
      currentPage: d.page || d.current_page || (d.offset != null ? Math.floor(d.offset / 20) + 1 : 1),
      totalPages: d.total_pages || d.totalPages || (d.total ? Math.ceil(d.total / 20) : (d.has_more === false ? 1 : 999)),
      totalItems: d.total || d.total_items || 0,
      itemsPerPage: d.limit || 20,
      nextOffset: d.next_offset != null ? d.next_offset : null,
      hasMore: d.has_more !== false
    }
  });
}

function parseSearchResponse(raw, url) { return parseListResponse(raw, url); }

function hpEpisode(ep, index) {
  ep = ep || {};
  var id = ep.id || ep.episode_id || '';
  var no = ep.episode_no || ep.number || index + 1;
  return {
    id: 'hotplot:' + id,
    name: 'Tập ' + no,
    slug: 'ep-' + no + '-' + id,
    datasend: id
  };
}

function parseMovieDetail(raw, url) {
  var d = hpData(raw), show = d.show || d;
  var eps = show.episodes || d.episodes || [];
  if (!Array.isArray(eps)) eps = [];
  var episodes = eps.map(hpEpisode);
  return JSON.stringify({
    id: show.slug || show.id || '', title: show.title || show.name || '',
    originName: show.original_title || '', posterUrl: hpImage(show.poster_url || show.poster),
    backdropUrl: hpImage(show.backdrop_url || show.hero_url),
    description: show.synopsis || show.description || '',
    year: show.year || '', quality: show.genre_label || '',
    episode_current: show.episodes_published ? String(show.episodes_published) : '',
    servers: [{ name: 'HotPlot', episodes: episodes }]
  });
}

/* Native resolver: native httpRequest hỗ trợ POST đồng bộ. WebView dùng hook loader bên dưới. */
function hpStreamResult(raw) {
  var d = hpData(raw);
  var stream = d.playback_url || d.playbackUrl || d.manifest_url || d.manifestUrl || '';
  if (!stream) {
    var gate = d.gate || d.entitlement || d.delivery || 'UNKNOWN';
    console.log('[HotPlot] playback URL rỗng | gate=' + gate + ' | episode=' + (d.episode_id || ''));
    return JSON.stringify({
      url: '', isEmbed: false, headers: hpHeaders(),
      error: d.gate || d.error || 'PLAYBACK_URL_EMPTY'
    });
  }
  var subtitles = d.subtitles || d.subtitle_tracks || d.subtitleTracks || d.captions || [];
  if (!Array.isArray(subtitles)) subtitles = [];
  subtitles = subtitles.map(function(s) {
    if (typeof s === 'string') return { url: s, lang: 'vi', language: 'vi', label: 'Tiếng Việt' };
    return {
      url: s.url || s.src || s.file || s.uri || '',
      lang: s.lang || s.language || s.languageCode || 'vi',
      language: s.language || s.lang || 'vi',
      label: s.label || s.name || s.language || s.lang || 'Phụ đề'
    };
  }).filter(function(s) { return !!s.url; });
  return JSON.stringify({ url: stream, isEmbed: false, mimeType: 'application/x-mpegURL', headers: {
    Referer: HOTPLOT_CONFIG.REFERER, Origin: HOTPLOT_CONFIG.ORIGIN, Cookie: HOTPLOT_CONFIG.COOKIE,
    'User-Agent': HOTPLOT_CONFIG.USER_AGENT
  }, subtitles: subtitles });
}

function hpEpisodeId(value) {
  var s = String(value || '').trim();
  if (!s) return '';
  if (s.indexOf('hotplot:') === 0) s = s.substring(8);
  /* Datasend đôi khi đi qua dạng JSON hoặc URL có query episode_id. */
  if (s.charAt(0) === '{') {
    var j = hpJson(s, {});
    s = j.episode_id || j.episodeId || j.id || '';
  }
  var m = s.match(/[?&]episode_id=([0-9a-f-]{36})/i);
  return m ? m[1] : s;
}

function getStreamLink(id, datasend) {
  var episodeId = hpEpisodeId(datasend) || hpEpisodeId(id);
  if (!episodeId) return hpStreamResult({ gate: 'MISSING_EPISODE_ID' });
  var requestUrl = HOTPLOT_API + '/playback/sessions';
  var opts = {
    method: 'POST', headers: hpHeaders(),
    body: JSON.stringify({ episode_id: episodeId })
  };
  var r;
  if (typeof window !== 'undefined' && typeof window.vaxLocalFetch === 'function') {
    return window.vaxLocalFetch(requestUrl, opts).then(function(result) {
      var raw = result && result.text ? result.text : result;
      var out = hpJson(hpStreamResult(raw), {});
      if (!out.url || out.subtitles.length) return JSON.stringify(out);
      return window.vaxLocalFetch(out.url, { headers: hpHeaders() }).then(function(m) {
        out.subtitles = hpPlaylistSubs(m && m.text ? m.text : m, out.url);
        return JSON.stringify(out);
      }).catch(function() { return JSON.stringify(out); });
    });
  } else {
    r = httpRequest(requestUrl, opts);
    r = r && r.body ? r.body : r;
    var nativeOut = hpJson(hpStreamResult(r), {});
    if (nativeOut.url && !nativeOut.subtitles.length) {
      try {
        var playlist = httpRequest(nativeOut.url, { method: 'GET', headers: hpHeaders() });
        nativeOut.subtitles = hpPlaylistSubs(playlist && playlist.body ? playlist.body : playlist, nativeOut.url);
      } catch (e) {}
    }
    return JSON.stringify(nativeOut);
  }
}

function parseDetailResponse(raw, url, datasend) {
  /* Nếu native đã fetch được response playback thì không tạo session lần hai. */
  var parsed = hpJson(raw, null);
  var data = parsed && parsed.data ? parsed.data : parsed;
  if (data && (data.playback_url || data.playbackUrl || data.manifest_url || data.manifestUrl)) {
    return hpStreamResult(parsed);
  }
  return getStreamLink(url, datasend);
}
