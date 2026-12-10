"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

function cleanText(s) {
  return String(s || "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function mapTrack(t, albumFallback) {
  if (!t || !t.stream_url) return null;
  var dur = parseInt(t.duration, 10) || 0;
  if (dur > 0 && dur < 45) return null;
  return {
    id: String(t.id || ""),
    title: cleanText(t.title || ""),
    artist: cleanText((t.user && t.user.username) || "Hearthis DJ"),
    album: cleanText(t.genre || albumFallback || "Hearthis.at 320k"),
    artwork: String(t.artwork_url || t.thumb || (t.user && t.user.avatar_url) || "").replace(/^http:\/\//i, "https://"),
    duration: dur,
    _streamUrl: String(t.stream_url)
  };
}

module.exports = {
  platform: "Hearthis.at 320k (EDM & Remix)",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Hearthis.at 320k Full Sets & Remix",
        data: [
          { id: "vinahouse", title: "Vinahouse & Vietnam Remix", description: "Nonstop, Vinahouse & Remix Việt Nam Full 320kbps MP3", coverImg: "https://images.hearthis.at/1/2/9/-/500x500/w/12932422.jpg" },
          { id: "popular", title: "EDM & Club Thịnh Hành", description: "Các bản mix & track EDM nghe nhiều nhất trên Hearthis.at", coverImg: "https://images.hearthis.at/1/2/9/-/500x500/w/12932422.jpg" },
          { id: "lofi_chill", title: "Deep House & Chill Mix", description: "Deep House, Lo-Fi & Chillout chất lượng 320kbps", coverImg: "https://images.hearthis.at/1/2/9/-/500x500/w/12932422.jpg" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "vinahouse";
    var url = "https://api-v2.hearthis.at/feed/";
    var params = { type: "popular", page: 1, count: 20 };
    if (id === "vinahouse") {
      url = "https://api-v2.hearthis.at/search/";
      params = { t: "vinahouse", page: 1, count: 20 };
    } else if (id === "lofi_chill") {
      url = "https://api-v2.hearthis.at/search/";
      params = { t: "chill", page: 1, count: 20 };
    }
    var res = await axios.get(url, { params: params, headers: { "User-Agent": UA }, timeout: 8000 });
    var arr = Array.isArray(res.data) ? res.data : [];
    var list = arr.map(function (t) { return mapTrack(t, topListItem && topListItem.title); }).filter(Boolean);
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var res = await axios.get("https://api-v2.hearthis.at/search/", {
      params: { t: q, page: p, count: 20 },
      headers: { "User-Agent": UA },
      timeout: 8000
    });
    var arr = Array.isArray(res.data) ? res.data : [];
    var data = arr.map(function (t) { return mapTrack(t, "Hearthis.at 320k"); }).filter(Boolean);
    return { isEnd: data.length < 15, data: data };
  },

  getMediaSource: async function (musicItem) {
    if (!musicItem || !musicItem._streamUrl) return null;
    return { url: String(musicItem._streamUrl), headers: { "User-Agent": UA } };
  }
};
