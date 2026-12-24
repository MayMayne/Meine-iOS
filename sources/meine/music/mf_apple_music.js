"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var MIN_FULL_BYTES = 1200000;
var cachedSCClientId = null;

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

function hdAppleArtwork(url) {
  var u = String(url || "").trim().replace(/^http:\/\//i, "https://");
  if (!u) return "";
  return u.replace(/\/\d+x\d+bb\.(jpg|png|webp)/i, "/600x600bb.$1");
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0 || url.indexOf("audio-ssl.itunes.apple.com") >= 0) return false;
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
      "s=" + encodeURIComponent(q) + "&type=1&offset=0&limit=6",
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
        if (diff <= 5) sc += 38;
        else if (diff <= 12) sc += 20;
        else if (diff <= 20) sc -= 10;
        else if (diff <= 35) sc -= 45;
        else sc -= 95;
      }
      if (sc > bestScore) { bestScore = sc; best = s; }
    }
    if (!best || bestScore < 25) return null;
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
        if (diff <= 5) score += 42;
        else if (diff <= 12) score += 24;
        else if (diff <= 20) score -= 12;
        else if (durSec > targetDur * 1.45 || diff > 35) score -= 85;
        else score -= 40;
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

async function fetchAppleStorefront(country, label) {
  try {
    var res = await axios.get("https://rss.applemarketingtools.com/api/v2/" + country + "/music/most-played/50/songs.json", {
      headers: { "User-Agent": UA },
      timeout: 7000
    });
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
    var rows = (d && d.feed && Array.isArray(d.feed.results)) ? d.feed.results : [];
    var mapped = rows.map(function (r) {
      return {
        id: "am_" + country + "_" + String(r.id || ""),
        title: cleanText(r.name || ""),
        artist: cleanText(r.artistName || ""),
        album: cleanText(r.collectionName || label),
        artwork: hdAppleArtwork(r.artworkUrl100 || ""),
        duration: 0
      };
    }).filter(function (x) { return x.title; });
    if (mapped.length) return mapped;
  } catch (e) {}

  if (country === "vn") {
    try {
      var zr = await axios.get("https://mp3.zing.vn/xhr/chart-realtime", {
        params: { songId: 0, videoId: 0, albumId: 0, chart: "song", time: -1 },
        headers: { "User-Agent": UA, "Referer": "https://zingmp3.vn/" },
        timeout: 7500
      });
      var zd = zr.data;
      if (typeof zd === "string") { try { zd = JSON.parse(zd.trim()); } catch (e) {} }
      var zsongs = (zd && zd.data && Array.isArray(zd.data.song)) ? zd.data.song : [];
      if (zsongs.length) {
        return zsongs.slice(0, 50).map(function (s) {
          return {
            id: "am_zing_" + String(s.id || ""),
            title: cleanText(s.title || s.name || ""),
            artist: cleanText(s.artists_names || s.performer || "V-Pop"),
            album: cleanText((s.album && s.album.title) || label),
            artwork: String(s.thumbnail || "").replace(/^http:\/\//i, "https://").replace(/\/w\d+_r1x1_/g, "/w600_r1x1_"),
            duration: Number(s.duration || 0)
          };
        }).filter(function (x) { return x.title; });
      }
    } catch (e2) {}
  }

  var nePid = { us: "60198", gb: "180106", kr: "745956260", jp: "71385702", vn: "3778678" }[country] || "3778678";
  try {
    var nr = await axios.get("https://music.163.com/api/playlist/detail", {
      params: { id: nePid },
      headers: { "User-Agent": UA, "Referer": "https://music.163.com/" },
      timeout: 7500
    });
    var nd = nr.data;
    if (typeof nd === "string") { try { nd = JSON.parse(nd.trim()); } catch (e) {} }
    var tracks = (nd && nd.result && Array.isArray(nd.result.tracks)) ? nd.result.tracks : [];
    return tracks.slice(0, 50).map(function (t) {
      return {
        id: "am_wy_" + String(t.id || ""),
        title: cleanText(t.name || ""),
        artist: cleanText((t.artists || []).map(function (a) { return a.name; }).join(", ") || "Unknown"),
        album: cleanText((t.album && t.album.name) || label),
        artwork: String((t.album && t.album.picUrl) || "").replace(/^http:\/\//i, "https://"),
        duration: Math.round(Number(t.duration || 0) / 1000)
      };
    }).filter(function (x) { return x.title; });
  } catch (e3) {}
  return [];
}

module.exports = {
  platform: "Apple Music",
  author: "Meine Audio Team",
  version: "1.0.1",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Apple Music Charts (Việt Nam & Quốc Tế)",
        data: [
          {
            id: "vn",
            title: "Apple Music Top 50: Việt Nam",
            description: "BXH Apple Music Việt Nam · Full Track 320k/FLAC (Không Preview 30s)",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/94/0b/17/940b175f-022d-8f03-7d56-0b44f796a1fa/mza_11245659492344699770.png/600x600bb.jpg"
          },
          {
            id: "us",
            title: "Apple Music Top 50: USA",
            description: "BXH Apple Music Hoa Kỳ · Full Track 320k/FLAC",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/8c/4e/b5/8c4eb570-898a-b1a1-0270-e1267978f327/mza_15505921700807474615.png/600x600bb.jpg"
          },
          {
            id: "gb",
            title: "Apple Music Top 50: UK",
            description: "BXH Apple Music Anh · Full Track",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/8c/4e/b5/8c4eb570-898a-b1a1-0270-e1267978f327/mza_15505921700807474615.png/600x600bb.jpg"
          },
          {
            id: "kr",
            title: "Apple Music Top 50: Hàn Quốc",
            description: "BXH Apple Music Korea · K-Pop Full Track",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/30/80/99/3080998f-c20e-a76f-b97d-63c46909c08e/mza_13049540574351073862.png/600x600bb.jpg"
          },
          {
            id: "jp",
            title: "Apple Music Top 50: Nhật Bản",
            description: "BXH Apple Music Japan · J-Pop & Anime Full Track",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features115/v4/b8/0d/e7/b80de72a-7dc1-891c-6a2b-358c84569e50/mza_548512497254695308.png/600x600bb.jpg"
          }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var country = (topListItem && topListItem.id) || "vn";
    var list = await fetchAppleStorefront(country, (topListItem && topListItem.title) || "Apple Music");
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var limit = 25;
    var offset = (p - 1) * limit;
    var data = [];
    try {
      var res = await axios.get("https://itunes.apple.com/search", {
        params: { term: q, country: "vn", media: "music", entity: "song", limit: limit, offset: offset },
        headers: { "User-Agent": UA },
        timeout: 7000
      });
      var d = res.data;
      if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
      var rows = (d && Array.isArray(d.results)) ? d.results : [];
      data = rows.map(function (r) {
        return {
          id: "am_search_" + String(r.trackId || ""),
          title: cleanText(r.trackName || ""),
          artist: cleanText(r.artistName || ""),
          album: cleanText(r.collectionName || ""),
          artwork: hdAppleArtwork(r.artworkUrl100 || r.artworkUrl60 || ""),
          duration: Math.round(Number(r.trackTimeMillis || 0) / 1000)
        };
      }).filter(function (x) { return x.title; });
    } catch (e) {}

    if (!data.length) {
      try {
        var nr = await axios.post(
          "https://music.163.com/api/cloudsearch/pc",
          "s=" + encodeURIComponent(q) + "&type=1&offset=" + offset + "&limit=" + limit,
          { headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" }, timeout: 6500 }
        );
        var nd = nr.data;
        if (typeof nd === "string") { try { nd = JSON.parse(nd.trim()); } catch (e) {} }
        var nsongs = (nd && nd.result && Array.isArray(nd.result.songs)) ? nd.result.songs : [];
        data = nsongs.map(function (s) {
          var artArr = s.ar || s.artists || [];
          var alb = s.al || s.album || {};
          return {
            id: "am_wy_" + String(s.id || ""),
            title: cleanText(s.name || ""),
            artist: cleanText(artArr.map(function (a) { return a.name; }).join(", ") || "Unknown"),
            album: cleanText(alb.name || ""),
            artwork: String(alb.picUrl || "").replace(/^http:\/\//i, "https://"),
            duration: Math.round(Number(s.dt || s.duration || 0) / 1000)
          };
        }).filter(function (x) { return x.title; });
      } catch (e2) {}
    }

    return { isEnd: data.length < limit, data: data };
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
