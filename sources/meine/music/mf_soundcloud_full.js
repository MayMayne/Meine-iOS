"use strict";

var axios = require("axios");

var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var cachedClientId = null;

function cleanText(s) {
  return String(s || "").replace(/\s+/g, " ").trim();
}

function hdCover(url) {
  var u = String(url || "").trim();
  if (!u) return "";
  return u.replace("-large.", "-t500x500.").replace("-t200x200.", "-t500x500.").replace("-badge.", "-t500x500.");
}

async function getClientId() {
  if (cachedClientId) return cachedClientId;
  var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 7000 });
  var scripts = String(htmlRes.data || "").match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
  var tail = scripts.slice(-5).reverse();
  for (var i = 0; i < tail.length; i++) {
    try {
      var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 6000 });
      var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
      if (m && m[1]) {
        cachedClientId = m[1];
        return cachedClientId;
      }
    } catch (e) {}
  }
  return null;
}

function pickFullTranscoding(tr) {
  if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") return null;
  var durSec = Math.round(Number(tr.duration || 0) / 1000);
  if (durSec < 60) return null; // Reject 30s previews & short clips
  var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
  var hlsPick = null;
  for (var i = 0; i < tcs.length; i++) {
    var tc = tcs[i];
    if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
    var mime = String((tc.format && tc.format.mime_type) || "");
    if (mime.indexOf("ogg") >= 0) continue; // Avoid OGG on iOS AVPlayer
    if (tc.format && tc.format.protocol === "progressive") return tc;
    if (!hlsPick && tc.format && tc.format.protocol === "hls") hlsPick = tc;
  }
  return hlsPick;
}

function mapTrack(tr, albumFallback) {
  var pick = pickFullTranscoding(tr);
  if (!pick) return null;
  return {
    id: String(tr.id),
    title: cleanText(tr.title),
    artist: cleanText((tr.user && tr.user.username) || "SoundCloud"),
    album: cleanText((tr.publisher_metadata && tr.publisher_metadata.album_title) || tr.genre || albumFallback || "SoundCloud Full-Track"),
    artwork: hdCover(tr.artwork_url || (tr.user && tr.user.avatar_url) || ""),
    duration: Math.round(Number(tr.duration || 0) / 1000),
    _tcUrl: pick.url
  };
}

async function queryFullTracks(query, limit, offset, albumLabel) {
  var cid = await getClientId();
  if (!cid) return [];
  var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
    params: { q: query, limit: limit || 30, offset: offset || 0, client_id: cid },
    headers: { "User-Agent": DESKTOP_UA },
    timeout: 7500
  });
  var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
  var out = [];
  for (var i = 0; i < col.length; i++) {
    var item = mapTrack(col[i], albumLabel);
    if (item) out.push(item);
  }
  return out;
}

module.exports = {
  platform: "SoundCloud Full-Track",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "SoundCloud Full-Track (Lọc 100% Bản Đầy Đủ)",
        data: [
          { id: "vpop_hot", title: "V-Pop & Nhạc Việt Full-Track", description: "Nhạc trẻ Việt Nam, Indie & Ballad trọn bài (đã lọc 100% bản preview 30s)", coverImg: "https://i1.sndcdn.com/artworks-000604569081-9t9d0m-t500x500.jpg" },
          { id: "vn_lofi", title: "Lofi & Chill Việt Nam", description: "Nhạc Lofi, Acoustic & Chill thư giãn trọn bài", coverImg: "https://i1.sndcdn.com/artworks-000557941620-0q0k0l-t500x500.jpg" },
          { id: "vinahouse", title: "Vinahouse & EDM Remix Việt", description: "Remix, Nonstop & EDM Việt chất lượng cao", coverImg: "https://i1.sndcdn.com/artworks-000512121011-2j3k4l-t500x500.jpg" },
          { id: "global_pop", title: "US-UK & Global Full-Track", description: "Pop, R&B & Electronic quốc tế trọn bài không giới hạn", coverImg: "https://i1.sndcdn.com/artworks-000632411220-8a1b2c-t500x500.jpg" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "vpop_hot";
    var queries = {
      vpop_hot: ["nhac tre viet nam", "V-Pop Full-Track", 420],
      vn_lofi: ["lofi chill viet nam", "Lofi & Chill Việt Nam", 600],
      vinahouse: ["vinahouse viet nam", "Vinahouse Remix", 0],
      global_pop: ["pop trending", "Global Full-Track", 420]
    };
    var cfg = queries[id] || queries.vpop_hot;
    var list = await queryFullTracks(cfg[0], 35, 0, cfg[1]);
    if (cfg[2] > 0) {
      var filtered = list.filter(function (x) { return x.duration > 0 && x.duration <= cfg[2]; });
      if (filtered.length >= 8) list = filtered;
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
    var list = await queryFullTracks(q, limit, offset, "SoundCloud Full-Track");
    return { isEnd: list.length < 10, data: list };
  },

  getMediaSource: async function (musicItem) {
    if (!musicItem) return null;
    var cid = await getClientId();
    if (!cid) return null;
    var tcUrl = musicItem._tcUrl || "";
    if (!tcUrl && musicItem.id) {
      try {
        var trRes = await axios.get("https://api-v2.soundcloud.com/tracks/" + encodeURIComponent(String(musicItem.id)), {
          params: { client_id: cid },
          headers: { "User-Agent": DESKTOP_UA },
          timeout: 6500
        });
        var pick = pickFullTranscoding(trRes.data);
        if (pick) tcUrl = pick.url;
      } catch (e) {}
    }
    if (!tcUrl || tcUrl.indexOf("/preview/") >= 0) return null;
    var sep = tcUrl.indexOf("?") >= 0 ? "&" : "?";
    var res = await axios.get(tcUrl + sep + "client_id=" + encodeURIComponent(cid), {
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 6500
    });
    if (res.data && res.data.url && String(res.data.url).indexOf("http") === 0) {
      return { url: String(res.data.url), headers: { "User-Agent": DESKTOP_UA } };
    }
    return null;
  }
};
