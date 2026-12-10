"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var MIN_FULL_BYTES = 1200000;
var cachedSCClientId = null;

function cleanText(s) {
  return String(s || "").replace(/\s+/g, " ").trim();
}

function hdCover(url) {
  var u = String(url || "").trim().replace(/^http:\/\//i, "https://");
  if (!u) return "";
  return u.indexOf("?") < 0 ? u + "?param=500y500" : u;
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0) return false;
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

async function getSCClientId() {
  if (cachedSCClientId) return cachedSCClientId;
  try {
    var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 6000 });
    var scripts = String(htmlRes.data || "").match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
    var tail = scripts.slice(-4).reverse();
    for (var i = 0; i < tail.length; i++) {
      try {
        var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 5000 });
        var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
        if (m && m[1]) { cachedSCClientId = m[1]; return cachedSCClientId; }
      } catch (e) {}
    }
  } catch (e) {}
  return null;
}

async function fallbackSoundCloud(title, artist) {
  var cid = await getSCClientId();
  if (!cid) return null;
  try {
    var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
      params: { q: cleanText(title + " " + artist), limit: 8, client_id: cid },
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 6500
    });
    var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
    for (var i = 0; i < col.length; i++) {
      var tr = col[i];
      if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
      if (Math.round(Number(tr.duration || 0) / 1000) < 60) continue;
      var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
      for (var j = 0; j < tcs.length; j++) {
        var tc = tcs[j];
        if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
        if (String((tc.format && tc.format.mime_type) || "").indexOf("ogg") >= 0) continue;
        var sep = tc.url.indexOf("?") >= 0 ? "&" : "?";
        var sr = await axios.get(tc.url + sep + "client_id=" + encodeURIComponent(cid), { headers: { "User-Agent": DESKTOP_UA }, timeout: 5500 });
        if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
          return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
        }
      }
    }
  } catch (e) {}
  return null;
}

module.exports = {
  platform: "NetEase Hi-Fi (FLAC · 320k)",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Bảng Xếp Hạng Hi-Fi",
        data: [
          { id: "3778678", title: "BXH Nhạc Hot 200", description: "Top 200 ca khúc thịnh hành nhất · Hỗ trợ FLAC Lossless & 320k MP3", coverImg: "https://p2.music.126.net/pcYHpMkdC69VVvWiynNklA==/109951166952713766.jpg?param=500y500" },
          { id: "19723756", title: "BXH Đang Lên (Soaring 100)", description: "Top 100 bài hát tăng trưởng nhanh nhất hôm nay", coverImg: "https://p1.music.126.net/rIi7Qzy2i2Y_1Lan7plblg==/109951166952706342.jpg?param=500y500" },
          { id: "3779629", title: "BXH Nhạc Mới 100", description: "100 bài hát phát hành mới nổi bật nhất", coverImg: "https://p1.music.126.net/wVmyNS6b_0Nn-y6AX8UbpQ==/109951166952686384.jpg?param=500y500" },
          { id: "60198", title: "Billboard & US-UK Hot", description: "Nhạc Âu Mỹ đình đám chất lượng Hi-Fi", coverImg: "https://p2.music.126.net/EBRqPmY8k8qyVHyF8AyjdQ==/18641120139148117.jpg?param=500y500" },
          { id: "745956260", title: "K-Pop Thịnh Hành", description: "Top bài hát Hàn Quốc chất lượng cao", coverImg: "https://p1.music.126.net/u_8c2vL0g5B-zM37eS0f9A==/109951165611417794.jpg?param=500y500" },
          { id: "71385702", title: "ACG & Anime OST", description: "Nhạc phim Anime & Game chất lượng Lossless", coverImg: "https://p2.music.126.net/p5nS5v3-e6R3x7w2-k4Y2g==/109951165611412242.jpg?param=500y500" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var pid = (topListItem && topListItem.id) || "3778678";
    var res = await axios.get("https://music.163.com/api/playlist/detail", {
      params: { id: pid },
      headers: { "User-Agent": UA, "Referer": "https://music.163.com/" },
      timeout: 8000
    });
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d); } catch (e) {} }
    var tracks = (d && d.result && Array.isArray(d.result.tracks)) ? d.result.tracks : [];
    var musicList = tracks.slice(0, 100).map(function (t) {
      return {
        id: String(t.id),
        title: cleanText(t.name),
        artist: cleanText((t.artists || []).map(function (a) { return a.name; }).join(", ") || "Unknown"),
        album: cleanText((t.album && t.album.name) || ""),
        artwork: hdCover((t.album && t.album.picUrl) || ""),
        duration: Math.round(Number(t.duration || 0) / 1000)
      };
    }).filter(function (x) { return x.title; });
    return { isEnd: true, musicList: musicList };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var limit = 25;
    var offset = (p - 1) * limit;
    var res = await axios.post(
      "https://music.163.com/api/cloudsearch/pc",
      "s=" + encodeURIComponent(q) + "&type=1&offset=" + offset + "&limit=" + limit,
      {
        headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" },
        timeout: 7000
      }
    );
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
    var songs = (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
    var data = songs.map(function (s) {
      var artArr = s.ar || s.artists || [];
      var alb = s.al || s.album || {};
      return {
        id: String(s.id),
        title: cleanText(s.name),
        artist: cleanText(artArr.map(function (a) { return a.name; }).join(", ") || "Unknown"),
        album: cleanText(alb.name || ""),
        artwork: hdCover(alb.picUrl || ""),
        duration: Math.round(Number(s.dt || s.duration || 0) / 1000)
      };
    }).filter(function (x) { return x.title; });
    return { isEnd: data.length < limit, data: data };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem || !musicItem.id) return null;
    var wyId = String(musicItem.id);
    var preferLossless = quality === "super" || quality === "flac" || quality === "lossless";

    // 1) KXWA Hi-Fi (FLAC / 320k MP3)
    var kQuals = preferLossless ? ["flac", "320k"] : ["320k", "128k"];
    for (var i = 0; i < kQuals.length; i++) {
      try {
        var kr = await axios.get("https://yy.kxwa.top/lx/api/", {
          params: { source: "wy", id: wyId, quality: kQuals[i] },
          headers: { "User-Agent": UA },
          timeout: 6500
        });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && await verifyAudioSize(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
      } catch (e) {}
    }

    // 2) Bileizhen Hi-Fi (FLAC / 320k MP3)
    var bLevels = preferLossless ? ["lossless", "exhigh"] : ["exhigh", "standard"];
    for (var j = 0; j < bLevels.length; j++) {
      try {
        var br = await axios.get("https://api.bileizhen.top/api/netease", {
          params: { id: wyId, level: bLevels[j] },
          headers: { "User-Agent": UA },
          maxRedirects: 0,
          validateStatus: function () { return true; },
          timeout: 6500
        });
        var loc = br.headers && (br.headers.location || br.headers.Location);
        if (loc && await verifyAudioSize(String(loc))) {
          return { url: String(loc), headers: { "User-Agent": UA } };
        }
      } catch (e) {}
    }

    // 3) SoundCloud Strict Full fallback
    return await fallbackSoundCloud(musicItem.title || "", musicItem.artist || "");
  },

  getLyric: async function (musicItem) {
    if (!musicItem || !musicItem.id) return null;
    try {
      var res = await axios.get("https://music.163.com/api/song/lyric", {
        params: { id: String(musicItem.id), lv: -1, tv: -1 },
        headers: { "User-Agent": UA, "Referer": "https://music.163.com/" },
        timeout: 6000
      });
      var d = res.data;
      if (typeof d === "string") { try { d = JSON.parse(d); } catch (e) {} }
      var rawLrc = (d && d.lrc && d.lrc.lyric) ? String(d.lrc.lyric) : "";
      var translation = (d && d.tlyric && d.tlyric.lyric) ? String(d.tlyric.lyric) : "";
      if (rawLrc) return { rawLrc: rawLrc, translation: translation || undefined };
    } catch (e) {}
    return null;
  }
};
