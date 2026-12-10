"use strict";

var axios = require("axios");

var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";

function cleanText(s) {
  return String(s || "")
    .replace(/<[^>]+>/g, "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/\s+/g, " ")
    .trim();
}

function fixPic(u) {
  var s = String(u || "").trim();
  if (!s) return "";
  if (s.indexOf("//") === 0) s = "https:" + s;
  else if (s.indexOf("http://") === 0) s = s.replace("http://", "https://");
  return s;
}

function parseDurStr(s) {
  var parts = String(s || "").split(":");
  if (parts.length === 2) return (parseInt(parts[0], 10) || 0) * 60 + (parseInt(parts[1], 10) || 0);
  if (parts.length === 3) return (parseInt(parts[0], 10) || 0) * 3600 + (parseInt(parts[1], 10) || 0) * 60 + (parseInt(parts[2], 10) || 0);
  return 0;
}

async function searchBili(keyword, page) {
  var res = await axios.get("https://api.bilibili.com/x/web-interface/search/type", {
    params: { search_type: "video", keyword: keyword, page: page || 1, page_size: 25 },
    headers: {
      "User-Agent": DESKTOP_UA,
      "Referer": "https://www.bilibili.com/",
      "Cookie": "buvid3=meine-bili-music-v1"
    },
    timeout: 7500
  });
  var list = (res.data && res.data.data && Array.isArray(res.data.data.result)) ? res.data.data.result : [];
  var out = [];
  for (var i = 0; i < list.length; i++) {
    var v = list[i];
    if (!v || !v.bvid) continue;
    var dur = parseDurStr(v.duration);
    if (dur > 0 && dur < 45) continue;
    out.push({
      id: String(v.bvid),
      bvid: String(v.bvid),
      title: cleanText(v.title),
      artist: cleanText(v.author || "Bilibili"),
      album: cleanText(v.typename || "Bilibili Audio"),
      artwork: fixPic(v.pic),
      duration: dur
    });
  }
  return out;
}

module.exports = {
  platform: "Bilibili Audio (OST & Cover)",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Bilibili Audio Full M4A",
        data: [
          { id: "vpop_mv", title: "V-Pop & Nhạc Việt Full MV Audio", description: "Âm thanh Full M4A từ các bản nhạc Việt & Cover chất lượng cao", coverImg: "https://i0.hdslb.com/bfs/archive/bili_music_vpop.jpg" },
          { id: "anime_ost", title: "Anime OST & J-Pop Hi-Res", description: "Nhạc phim Anime, OP/ED & J-Pop đầy đủ không cắt ghép", coverImg: "https://i0.hdslb.com/bfs/archive/bili_music_anime.jpg" },
          { id: "cpop_hot", title: "Nhạc Hoa (C-Pop) & Cổ Phong", description: "Nhạc Hoa, OST phim Trung Quốc & Cổ Phong Full M4A", coverImg: "https://i0.hdslb.com/bfs/archive/bili_music_cpop.jpg" },
          { id: "lofi_piano", title: "Piano, Lofi & Study Chill", description: "Nhạc không lời, Piano & Lofi thư giãn chất lượng cao", coverImg: "https://i0.hdslb.com/bfs/archive/bili_music_lofi.jpg" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "vpop_mv";
    var qMap = {
      vpop_mv: "V-Pop 越南歌曲 MV",
      anime_ost: "Anime OST OP ED Full Hi-Res",
      cpop_hot: "华语流行 热歌 MV",
      lofi_piano: "Lofi Piano Chill Music"
    };
    var list = await searchBili(qMap[id] || qMap.vpop_mv, 1);
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var list = await searchBili(q, Number(page || 1));
    return { isEnd: list.length < 15, data: list };
  },

  getMediaSource: async function (musicItem) {
    if (!musicItem) return null;
    var bvid = String(musicItem.bvid || musicItem.id || "");
    if (!bvid) return null;
    var vr = await axios.get("https://api.bilibili.com/x/web-interface/view", {
      params: { bvid: bvid },
      headers: { "User-Agent": DESKTOP_UA, "Referer": "https://www.bilibili.com/" },
      timeout: 6500
    });
    var cid = vr.data && vr.data.data && vr.data.data.cid;
    if (!cid) return null;
    var pr = await axios.get("https://api.bilibili.com/x/player/playurl", {
      params: { bvid: bvid, cid: cid, fnval: 16, fnver: 0, fourk: 0 },
      headers: { "User-Agent": DESKTOP_UA, "Referer": "https://www.bilibili.com/" },
      timeout: 6500
    });
    var audios = pr.data && pr.data.data && pr.data.data.dash && Array.isArray(pr.data.data.dash.audio) ? pr.data.data.dash.audio : [];
    if (!audios.length) return null;
    audios.sort(function (a, b) { return (b.bandwidth || 0) - (a.bandwidth || 0); });
    var url = audios[0].baseUrl || audios[0].base_url;
    if (!url || String(url).indexOf("http") !== 0) return null;
    return {
      url: String(url),
      headers: {
        "Referer": "https://www.bilibili.com/",
        "User-Agent": DESKTOP_UA
      }
    };
  }
};
