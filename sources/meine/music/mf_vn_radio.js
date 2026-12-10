"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var API_BASES = [
  "https://de1.api.radio-browser.info/json/stations",
  "https://fr1.api.radio-browser.info/json/stations",
  "https://nl1.api.radio-browser.info/json/stations"
];

function cleanText(s) {
  return String(s || "").replace(/\s+/g, " ").trim();
}

function mapStation(st) {
  var streamUrl = String(st.url_resolved || st.url || "").trim();
  if (!streamUrl || streamUrl.indexOf("http") !== 0) return null;
  if (/\.pls(\?|$)/i.test(streamUrl)) return null;
  var bitrate = Number(st.bitrate || 0);
  var tags = cleanText(st.tags || "").split(",").slice(0, 3).map(cleanText).filter(Boolean).join(" · ");
  var subtitle = (bitrate > 0 ? bitrate + "kbps" : "Live 24/7") + (tags ? " · " + tags : "");
  return {
    id: String(st.stationuuid || streamUrl),
    title: cleanText(st.name || "Vietnam Radio"),
    artist: subtitle,
    album: cleanText(st.country || "Việt Nam Radio 24/7"),
    artwork: String(st.favicon || "").indexOf("http") === 0 ? String(st.favicon) : "",
    duration: 0,
    _streamUrl: streamUrl
  };
}

async function fetchRadio(path, params) {
  for (var i = 0; i < API_BASES.length; i++) {
    try {
      var res = await axios.get(API_BASES[i] + path, {
        params: params,
        headers: { "User-Agent": "MeineAudio/5.28 (iOS)" },
        timeout: 7000
      });
      if (Array.isArray(res.data) && res.data.length > 0) {
        return res.data.map(mapStation).filter(Boolean);
      }
    } catch (e) {}
  }
  return [];
}

module.exports = {
  platform: "Radio Việt Nam 24/7",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Phát Thanh & Nhạc Sống 24/7",
        data: [
          { id: "vn_top", title: "Radio Việt Nam (VOV · Bolero · V-Pop)", description: "Các kênh phát thanh & nhạc Việt phát trực tiếp 24/7 chất lượng cao", coverImg: "" },
          { id: "lofi_247", title: "Lofi & Chill Radio 24/7", description: "Kênh nhạc Lofi, Study & Jazz phát liên tục không quảng cáo", coverImg: "" },
          { id: "jpop_kpop_247", title: "Anime · K-Pop · J-Pop Radio 24/7", description: "Kênh phát nhạc Anime, K-Pop & J-Pop quốc tế 24/7", coverImg: "" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "vn_top";
    var list = [];
    if (id === "vn_top") {
      list = await fetchRadio("/bycountrycodeexact/VN", { limit: 40, order: "clickcount", reverse: "true", hidebroken: "true" });
    } else if (id === "lofi_247") {
      list = await fetchRadio("/bytag/lofi", { limit: 35, order: "clickcount", reverse: "true", hidebroken: "true" });
    } else if (id === "jpop_kpop_247") {
      list = await fetchRadio("/bytag/kpop", { limit: 35, order: "clickcount", reverse: "true", hidebroken: "true" });
    }
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var list = await fetchRadio("/search", { name: q, limit: 25, order: "clickcount", reverse: "true", hidebroken: "true" });
    return { isEnd: true, data: list };
  },

  getMediaSource: async function (musicItem) {
    if (!musicItem || !musicItem._streamUrl) return null;
    return { url: String(musicItem._streamUrl), headers: { "User-Agent": UA } };
  }
};
