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

function mapDeezerTrack(it, defaultAlbum) {
  if (!it || !it.title) return null;
  // Intentionally do NOT attach Deezer `preview` (30s clip) so player always gets full-length Hi-Fi tracks.
  return {
    id: "dz_" + String(it.id || ""),
    title: cleanText(it.title || ""),
    artist: cleanText((it.artist && it.artist.name) || "Unknown"),
    album: cleanText((it.album && it.album.title) || defaultAlbum || "Deezer"),
    artwork: (it.album && (it.album.cover_xl || it.album.cover_big || it.album.cover_medium)) || (it.artist && it.artist.picture_big) || "",
    duration: Number(it.duration || 0)
  };
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0 || url.indexOf("cdnt-preview.dzcdn.net") >= 0) return false;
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
        if (diff <= 10) sc += 25;
        else if (diff <= 25) sc += 10;
        else if (diff > 55) sc -= 45;
      }
      if (sc > bestScore) { bestScore = sc; best = s; }
    }
    if (!best || bestScore < 30) return null;
    var wyId = String(best.id);
    var kQuals = (quality === "super" || quality === "flac") ? ["flac", "320k"] : ["320k", "128k"];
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
    try {
      var br = await axios.get("https://api.bileizhen.top/api/netease", { params: { id: wyId, level: "exhigh" }, headers: { "User-Agent": UA }, maxRedirects: 0, validateStatus: function () { return true; }, timeout: 6000 });
      var loc = br.headers && (br.headers.location || br.headers.Location);
      if (loc && await verifyAudioSize(String(loc))) {
        return { url: String(loc), headers: { "User-Agent": UA } };
      }
    } catch (e) {}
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
      if (targetDur > 0) {
        var diff = Math.abs(durSec - targetDur);
        if (diff <= 12) score += 35;
        else if (diff <= 25) score += 15;
        else if (durSec > targetDur * 1.55) score -= 70;
      }
      if (score > bestScore) { bestScore = score; best = pick; }
    }
    if (!best || bestScore < 10) return null;
    var sep = best.url.indexOf("?") >= 0 ? "&" : "?";
    var sr = await axios.get(best.url + sep + "client_id=" + encodeURIComponent(cid), { headers: { "User-Agent": DESKTOP_UA }, timeout: 6500 });
    if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
      return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
    }
  } catch (e) {}
  return null;
}

module.exports = {
  platform: "Deezer Charts",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Deezer Charts (Việt Nam & Global)",
        data: [
          {
            id: "vn_1313621735",
            endpoint: "https://api.deezer.com/playlist/1313621735/tracks?limit=50",
            title: "Top Vietnam · Deezer",
            description: "BXH Deezer Việt Nam · Full Track 320k/FLAC (Không Preview 30s)",
            coverImg: "https://e-cdns-images.dzcdn.net/images/playlist/97c3114b341391c5910b9e0919d2dbdb/500x500-000000-80-0-0.jpg"
          },
          {
            id: "global_chart",
            endpoint: "https://api.deezer.com/chart/0/tracks?limit=50",
            title: "Deezer Global Top 50",
            description: "Top 50 ca khúc toàn cầu trên Deezer · Full Track",
            coverImg: "https://e-cdns-images.dzcdn.net/images/playlist/ba1e66857ea3059aa589c8bf5ed4f632/500x500-000000-80-0-0.jpg"
          },
          {
            id: "world_3155776842",
            endpoint: "https://api.deezer.com/playlist/3155776842/tracks?limit=50",
            title: "Top Worldwide",
            description: "Deezer Top Worldwide 100 · Full Track 320k",
            coverImg: "https://e-cdns-images.dzcdn.net/images/playlist/ba1e66857ea3059aa589c8bf5ed4f632/500x500-000000-80-0-0.jpg"
          }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var ep = (topListItem && topListItem.endpoint) || "https://api.deezer.com/chart/0/tracks?limit=50";
    try {
      var res = await axios.get(ep, { headers: { "User-Agent": UA }, timeout: 8000 });
      var rows = (res.data && Array.isArray(res.data.data)) ? res.data.data : [];
      var list = rows.map(function (r) { return mapDeezerTrack(r, topListItem && topListItem.title); }).filter(Boolean);
      if (list.length) return { isEnd: true, musicList: list };
    } catch (e) {}
    return { isEnd: true, musicList: [] };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var limit = 25;
    var index = (p - 1) * limit;
    try {
      var res = await axios.get("https://api.deezer.com/search", {
        params: { q: q, index: index, limit: limit },
        headers: { "User-Agent": UA },
        timeout: 8000
      });
      var rows = (res.data && Array.isArray(res.data.data)) ? res.data.data : [];
      var data = rows.map(function (r) { return mapDeezerTrack(r, ""); }).filter(Boolean);
      return { isEnd: data.length < limit, data: data };
    } catch (e) {
      return { isEnd: true, data: [] };
    }
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem) return null;
    var title = cleanText(musicItem.title || "");
    var artist = cleanText(musicItem.artist || "");
    var dur = Number(musicItem.duration || 0);

    var ne = await resolveViaNetEaseHiFi(title, artist, dur, quality);
    if (ne) return ne;

    var sc = await resolveViaSoundCloudFull(title, artist, dur);
    if (sc) return sc;

    return null;
  },

  getLyric: async function (musicItem) {
    if (!musicItem) return null;
    try {
      var lr = await axios.get("https://api.lrcmux.dev/api/lyrics", {
        params: { title: cleanText(musicItem.title || ""), artist: cleanText(musicItem.artist || ""), duration: Number(musicItem.duration || 0) || undefined },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      var ld = lr.data;
      if (ld && typeof ld === "object") {
        var lrc = ld.ttml || ld.richSyncedLyrics || ld.yrc || ld.krc || ld.qrc || ld.elrc || ld.syncedLyrics || ld.lrc || ld.plainLyrics || "";
        if (lrc) return { rawLrc: String(lrc) };
      }
    } catch (e) {}
    return null;
  }
};
