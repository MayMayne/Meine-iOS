"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var MIN_FULL_BYTES = 1200000;
var cachedSCClientId = null;
var spotifyCoverCache = {};

function cleanText(s) {
  return String(s || "")
    .replace(/<[^>]+>/g, "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function normText(s) {
  return cleanText(s)
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/đ/g, "d")
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function hdCover(u) {
  var s = String(u || "").trim().replace(/^http:\/\//i, "https://");
  if (!s) return "";
  s = s.replace(/\/\d+x\d+bb\.(jpg|png|webp)/i, "/600x600bb.$1");
  s = s.replace("ab67616d00001e02", "ab67616d0000b273");
  s = s.replace("ab67616d00004851", "ab67616d0000b273");
  return s;
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0 || url.indexOf("p.scdn.co/mp3-preview") >= 0) return false;
  try {
    var r = await axios.head(url, { headers: { "User-Agent": UA }, validateStatus: function () { return true; }, timeout: 5000 });
    if (r.status < 200 || r.status >= 400) return false;
    var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
    var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
    if (ct.indexOf("text/html") >= 0 || ct.indexOf("application/json") >= 0) return false;
    if (cl > 0 && cl < MIN_FULL_BYTES) return false;
    return true;
  } catch (e) { return false; }
}

async function resolveViaNetEaseHiFi(title, artist, targetDur, quality) {
  var q = cleanText(title + " " + artist);
  try {
    var res = await axios.post(
      "https://music.163.com/api/cloudsearch/pc",
      "s=" + encodeURIComponent(q) + "&type=1&offset=0&limit=8",
      { headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" }, timeout: 6500 }
    );
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
    var songs = (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
    var nTitle = normText(title);
    var nArtist = normText(artist).split(",")[0].trim();
    var best = null, bestScore = -999;
    for (var i = 0; i < songs.length; i++) {
      var s = songs[i];
      var st = normText(s.name);
      var artArr = s.ar || s.artists || [];
      var sa = normText(artArr.map(function (a) { return a.name; }).join(" "));
      var dur = Math.round(Number(s.dt || s.duration || 0) / 1000);
      var sc = 0;
      if (st === nTitle) sc += 65;
      else if (nTitle && (st.indexOf(nTitle) >= 0 || nTitle.indexOf(st) >= 0)) sc += 35;
      if (nArtist && (sa.indexOf(nArtist) >= 0 || nArtist.indexOf(sa) >= 0)) sc += 30;
      if (targetDur > 0 && dur > 0) {
        var diff = Math.abs(dur - targetDur);
        if (diff <= 10) sc += 25;
        else if (diff <= 25) sc += 10;
        else if (diff > 55) sc -= 45;
      }
      if (sc > bestScore) { bestScore = sc; best = s; }
    }
    if (!best || bestScore < 30) return null;
    var wyId = String(best.id);
    var preferFlac = quality === "super" || quality === "flac" || quality === "lossless";
    var kQuals = preferFlac ? ["flac", "320k"] : ["320k", "128k"];
    for (var k = 0; k < kQuals.length; k++) {
      try {
        var kr = await axios.get("https://yy.kxwa.top/lx/api/", { params: { source: "wy", id: wyId, quality: kQuals[k] }, headers: { "User-Agent": UA }, timeout: 6000 });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && await verifyAudioSize(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
      } catch (e) {}
    }
    // Skipped defunct NetEase redirector fallback
  } catch (e) {}
  return null;
}

function isTitleMatch(wantTitle, candTitle) {
  var wt = normText(wantTitle);
  var ct = normText(candTitle);
  if (!wt || !ct) return false;
  if (ct === wt || ct.indexOf(wt) >= 0 || wt.indexOf(ct) >= 0) return true;
  var wToks = wt.split(/\s+/).filter(function (w) { return w.length >= 2; });
  if (!wToks.length) return false;
  var hits = 0;
  for (var i = 0; i < wToks.length; i++) if (ct.indexOf(wToks[i]) >= 0) hits++;
  return hits * 2 >= wToks.length;
}

async function resolveViaKuWo(title, artist) {
  var q = cleanText(title + " " + artist);
  var nArtist = normText(artist).split(",")[0].trim();
  try {
    var r = await axios.get("https://search.kuwo.cn/r.s", {
      params: { all: q, ft: "music", rformat: "json", encoding: "utf8", pn: 0, rn: 6, vipver: 1, client: "kt" },
      headers: { "User-Agent": UA, "Referer": "https://www.kuwo.cn/" },
      timeout: 6000
    });
    var raw = typeof r.data === "string" ? r.data : JSON.stringify(r.data || {});
    var parsed = JSON.parse(raw.replace(/'/g, '"'));
    var list = parsed && Array.isArray(parsed.abslist) ? parsed.abslist : [];
    for (var i = 0; i < Math.min(5, list.length); i++) {
      var candTitle = String(list[i].SONGNAME || list[i].NAME || "");
      var candArtist = normText(String(list[i].ARTIST || ""));
      if (!isTitleMatch(title, candTitle)) continue;
      if (nArtist && candArtist && candArtist.indexOf(nArtist) < 0 && nArtist.indexOf(candArtist) < 0 && normText(candTitle) !== normText(title)) continue;
      var rid = String(list[i].MUSICRID || "").replace(/^MUSIC_/, "");
      if (!rid) continue;
      try {
        var kr = await axios.get("https://yy.kxwa.top/lx/api/", { params: { source: "kw", id: rid, quality: "320k" }, headers: { "User-Agent": UA }, timeout: 6000 });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && await verifyAudioSize(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
      } catch (e2) {}
    }
  } catch (e) {}
  return null;
}

async function getSCClientId() {
  if (cachedSCClientId) return cachedSCClientId;
  try {
    var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 6500 });
    var scripts = String(htmlRes.data || "").match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
    var tail = scripts.slice(-4).reverse();
    for (var i = 0; i < tail.length; i++) {
      try {
        var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 5500 });
        var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
        if (m && m[1]) { cachedSCClientId = m[1]; return cachedSCClientId; }
      } catch (e) {}
    }
  } catch (e) {}
  return null;
}

async function resolveViaSoundCloudFull(title, artist, targetDur) {
  var cid = await getSCClientId();
  if (!cid) return null;
  var q = cleanText(title + " " + artist);
  var nTitle = normText(title);
  var nArtist = normText(artist).split(",")[0].trim();
  var wantRemix = /remix|cover|karaoke|sped up|slowed|mix|lofi|live/.test(normText(q));
  try {
    var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
      params: { q: q, limit: 12, client_id: cid },
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 7000
    });
    var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
    var best = null, bestScore = -999;
    for (var i = 0; i < col.length; i++) {
      var tr = col[i];
      if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
      var durSec = Math.round(Number(tr.duration || 0) / 1000);
      if (durSec < 60) continue;
      var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
      var pick = null;
      for (var j = 0; j < tcs.length; j++) {
        var tc = tcs[j];
        if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
        if (String((tc.format && tc.format.mime_type) || "").indexOf("ogg") >= 0) continue;
        if (tc.format && tc.format.protocol === "progressive") { pick = tc; break; }
        if (!pick && tc.format && tc.format.protocol === "hls") pick = tc;
      }
      if (!pick) continue;
      var tNorm = normText(tr.title);
      var uNorm = normText((tr.user && tr.user.username) || "");
      var score = 0;
      if (tNorm === nTitle) score += 70;
      else if (nTitle && tNorm.indexOf(nTitle) >= 0) score += 45;
      if (nArtist && (tNorm.indexOf(nArtist) >= 0 || uNorm.indexOf(nArtist) >= 0)) score += 30;
      if (!wantRemix && /\b(karaoke|beat|instrumental|sped up|slowed|nightcore|8d|1 hour|nonstop|mashup|dj mix|cover)\b/.test(tNorm)) score -= 50;
      if (targetDur > 0) {
        var diff = Math.abs(durSec - targetDur);
        if (diff <= 12) score += 35;
        else if (diff <= 25) score += 15;
        else if (durSec > targetDur * 1.55) score -= 70;
        else if (diff > 55) score -= 30;
      } else if (durSec > 480) score -= 35;
      if (score > bestScore) { bestScore = score; best = pick; }
    }
    if (!best || bestScore < 25) return null;
    var sep = best.url.indexOf("?") >= 0 ? "&" : "?";
    var sr = await axios.get(best.url + sep + "client_id=" + encodeURIComponent(cid), { headers: { "User-Agent": DESKTOP_UA }, timeout: 6500 });
    if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
      return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
    }
  } catch (e) {}
  return null;
}

async function resolveViaJioSaavn(title, artist) {
  var q = cleanText(title + " " + artist);
  var nArtist = normText(artist).split(",")[0].trim();
  try {
    var r = await axios.get("https://saavn.dev/api/search/songs", { params: { query: q, limit: 6 }, headers: { "User-Agent": UA }, timeout: 6000 });
    var rows = (r.data && r.data.data && Array.isArray(r.data.data.results)) ? r.data.data.results : [];
    for (var i = 0; i < Math.min(5, rows.length); i++) {
      var candTitle = String(rows[i].name || rows[i].title || "");
      var primaryArts = (rows[i].artists && Array.isArray(rows[i].artists.primary))
        ? rows[i].artists.primary.map(function (a) { return a.name || ""; }).join(" ")
        : String(rows[i].primaryArtists || "");
      var candArtist = normText(primaryArts);
      if (!isTitleMatch(title, candTitle)) continue;
      if (nArtist && candArtist && candArtist.indexOf(nArtist) < 0 && nArtist.indexOf(candArtist) < 0 && normText(candTitle) !== normText(title)) continue;
      var dl = Array.isArray(rows[i].downloadUrl) ? rows[i].downloadUrl : [];
      var last = dl.length ? dl[dl.length - 1] : null;
      if (last && last.url && await verifyAudioSize(String(last.url))) {
        return { url: String(last.url), headers: { "User-Agent": UA } };
      }
    }
  } catch (e) {}
  return null;
}

async function fetchSpotifyTrackCover(trackId, fallbackCover) {
  if (!trackId) return fallbackCover;
  if (spotifyCoverCache[trackId]) return spotifyCoverCache[trackId];
  try {
    var r = await axios.get("https://open.spotify.com/oembed", {
      params: { url: "https://open.spotify.com/track/" + trackId },
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 3200
    });
    var d = r.data;
    if (typeof d === "string") { try { d = JSON.parse(d); } catch (e) {} }
    var thumb = d && d.thumbnail_url ? hdCover(d.thumbnail_url) : "";
    if (thumb) {
      spotifyCoverCache[trackId] = thumb;
      return thumb;
    }
  } catch (e) {}
  return fallbackCover;
}

async function fetchSpotifyEmbedPlaylist(playlistId, fallbackCover) {
  try {
    var res = await axios.get("https://open.spotify.com/embed/playlist/" + encodeURIComponent(playlistId), {
      headers: { "User-Agent": DESKTOP_UA, "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8" },
      timeout: 8000
    });
    var html = String(res.data || "");
    var m = html.match(/<script id="__NEXT_DATA__"[^>]*>([\s\S]*?)<\/script>/);
    if (!m || !m[1]) return [];
    var data = JSON.parse(m[1]);
    var entity = data && data.props && data.props.pageProps && data.props.pageProps.state && data.props.pageProps.state.data && data.props.pageProps.state.data.entity;
    var tracks = (entity && Array.isArray(entity.trackList)) ? entity.trackList : [];
    var cover = fallbackCover;
    if (entity && entity.coverArt && Array.isArray(entity.coverArt.sources) && entity.coverArt.sources[0] && entity.coverArt.sources[0].url) {
      cover = entity.coverArt.sources[0].url;
    } else if (entity && entity.visualIdentity && Array.isArray(entity.visualIdentity.image) && entity.visualIdentity.image[0] && entity.visualIdentity.image[0].url) {
      cover = entity.visualIdentity.image[0].url;
    }
    cover = hdCover(cover) || fallbackCover;

    var items = tracks.map(function (tr, idx) {
      var uri = String(tr.uri || ("sp_" + playlistId + "_" + idx));
      var tid = uri.indexOf("spotify:track:") === 0 ? uri.replace("spotify:track:", "") : "";
      var idPart = tid || ("row_" + playlistId + "_" + idx);
      return {
        id: "sp_" + idPart,
        _tid: tid,
        title: cleanText(tr.title || ""),
        artist: cleanText(String(tr.subtitle || "").replace(/\u00a0/g, " ")),
        album: cleanText((entity && entity.name) || "Spotify"),
        artwork: (tid && spotifyCoverCache[tid]) ? spotifyCoverCache[tid] : cover,
        duration: Math.round(Number(tr.duration || 0) / 1000)
      };
    }).filter(function (x) { return x.title; });

    // Hydrate real per-track 640x640 album artwork via Spotify oEmbed within safe JS budget (~5.5s)
    var deadline = Date.now() + 5500;
    var batchSize = 10;
    for (var i = 0; i < items.length && Date.now() < deadline; i += batchSize) {
      var slice = items.slice(i, i + batchSize);
      await Promise.all(slice.map(async function (it) {
        if (!it._tid || spotifyCoverCache[it._tid]) return;
        if (Date.now() >= deadline) return;
        it.artwork = await fetchSpotifyTrackCover(it._tid, cover);
      }));
    }

    return items.map(function (it) {
      return {
        id: it.id,
        title: it.title,
        artist: it.artist,
        album: it.album,
        artwork: it.artwork || cover,
        duration: it.duration
      };
    });
  } catch (e) { return []; }
}

module.exports = {
  platform: "Spotify",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Spotify Việt Nam & Toàn Cầu",
        data: [
          {
            id: "37i9dQZEVXbLdGSmz6xilI",
            title: "Top 50 - Việt Nam",
            description: "Spotify Daily Top Songs Vietnam · Full Track 320k/FLAC (No Previews)",
            coverImg: "https://charts-images.scdn.co/assets/locale_en/regional/daily/region_vn_default.jpg"
          },
          {
            id: "37i9dQZEVXbK4fwx2r07XW",
            title: "Viral 50 - Việt Nam",
            description: "Các ca khúc lan truyền nhanh nhất tại Việt Nam trên Spotify",
            coverImg: "https://charts-images.scdn.co/assets/locale_en/viral/daily/region_vn_default.jpg"
          },
          {
            id: "37i9dQZF1DX0F4i7Q9pshJ",
            title: "Hot Hits Vietnam",
            description: "Những ca khúc V-Pop & quốc tế hot nhất Việt Nam",
            coverImg: "https://charts-images.scdn.co/assets/locale_en/regional/daily/region_vn_default.jpg"
          },
          {
            id: "37i9dQZEVXbMDoHDwVN2tF",
            title: "Top 50 - Global",
            description: "Spotify Daily Top 50 Worldwide · Full Track 320k/FLAC",
            coverImg: "https://charts-images.scdn.co/assets/locale_en/regional/daily/region_global_default.jpg"
          },
          {
            id: "37i9dQZEVXbLiRSasKsNU9",
            title: "Viral 50 - Global",
            description: "Top 50 Viral Toàn Cầu · Full Track",
            coverImg: "https://charts-images.scdn.co/assets/locale_en/viral/daily/region_global_default.jpg"
          }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var pid = (topListItem && topListItem.id) || "37i9dQZEVXbLdGSmz6xilI";
    var cov = (topListItem && topListItem.coverImg) || "https://charts-images.scdn.co/assets/locale_en/regional/daily/region_vn_default.jpg";
    var list = await fetchSpotifyEmbedPlaylist(pid, cov);
    if (!list.length) {
      try {
        var r = await axios.get("https://rss.applemarketingtools.com/api/v2/vn/music/most-played/50/songs.json", { headers: { "User-Agent": UA }, timeout: 6500 });
        var rows = (r.data && r.data.feed && r.data.feed.results) || [];
        list = rows.map(function (x) {
          return { id: "sp_fb_" + x.id, title: cleanText(x.name), artist: cleanText(x.artistName), album: cleanText(x.collectionName || "Spotify"), artwork: hdCover(x.artworkUrl100), duration: 0 };
        });
      } catch (e) {}
    }
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var limit = 25;
    var offset = (p - 1) * limit;
    var out = [], seen = {};

    try {
      var res = await axios.get("https://itunes.apple.com/search", {
        params: { term: q, country: "vn", media: "music", entity: "song", limit: limit, offset: offset },
        headers: { "User-Agent": UA },
        timeout: 8000
      });
      var d = res.data;
      if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
      var rows = (d && Array.isArray(d.results)) ? d.results : [];
      rows.forEach(function (r) {
        var k = normText(r.trackName) + "|" + normText(r.artistName);
        if (!r.trackName || seen[k]) return;
        seen[k] = true;
        out.push({
          id: "sp_it_" + String(r.trackId || ""),
          title: cleanText(r.trackName || ""),
          artist: cleanText(r.artistName || ""),
          album: cleanText(r.collectionName || ""),
          artwork: hdCover(r.artworkUrl100 || r.artworkUrl60 || ""),
          duration: Math.round(Number(r.trackTimeMillis || 0) / 1000)
        });
      });
    } catch (e) {}

    if (out.length < 10) {
      try {
        var dz = await axios.get("https://api.deezer.com/search", { params: { q: q, index: offset, limit: limit }, headers: { "User-Agent": UA }, timeout: 6500 });
        var drows = (dz.data && Array.isArray(dz.data.data)) ? dz.data.data : [];
        drows.forEach(function (it) {
          var t = cleanText(it.title || ""), a = cleanText((it.artist && it.artist.name) || "");
          var k = normText(t) + "|" + normText(a);
          if (!t || seen[k]) return;
          seen[k] = true;
          out.push({
            id: "sp_dz_" + String(it.id || ""),
            title: t,
            artist: a,
            album: cleanText((it.album && it.album.title) || ""),
            artwork: (it.album && (it.album.cover_big || it.album.cover_medium)) || "",
            duration: Number(it.duration || 0)
          });
        });
      } catch (e2) {}
    }
    return { isEnd: out.length < limit, data: out };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem) return null;
    var title = cleanText(musicItem.title || "");
    var artist = cleanText(musicItem.artist || "");
    var dur = Number(musicItem.duration || 0);

    var ne = await resolveViaNetEaseHiFi(title, artist, dur, quality);
    if (ne) return ne;

    var kw = await resolveViaKuWo(title, artist);
    if (kw) return kw;

    var sc = await resolveViaSoundCloudFull(title, artist, dur);
    if (sc) return sc;

    var js = await resolveViaJioSaavn(title, artist);
    if (js) return js;

    return null;
  },

  getLyric: async function (musicItem) {
    if (!musicItem) return null;
    try {
      var lr = await axios.get("https://api.lrc.cx/jsonapi", {
        params: { title: cleanText(musicItem.title || ""), artist: cleanText(musicItem.artist || ""), duration: Number(musicItem.duration || 0) || undefined },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      var ld = lr.data;
      if (Array.isArray(ld) && ld[0] && (ld[0].lrc_ttml || ld[0].lrc)) return { rawLrc: String(ld[0].lrc_ttml || ld[0].lrc) };
      if (typeof ld === "string" && ld.trim().length > 15) return { rawLrc: ld.trim() };
      if (ld && typeof ld === "object") {
        var lrc = ld.lrc_ttml || ld.ttml || ld.richSyncedLyrics || ld.yrc || ld.krc || ld.qrc || ld.elrc || ld.syncedLyrics || ld.lrc || ld.plainLyrics || "";
        if (lrc) return { rawLrc: String(lrc) };
      }
    } catch (e) {}
    return null;
  }
};
