// Meine MusicFree Plugin — SpaceDJ Electronic Music (Direct MP3)
// Parses tokenized MP3 tracks from spacedj.cn homepage & style pages.
const axios = require("axios");

const BASE = "https://www.spacedj.cn";
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";

function absUrl(u) {
  const s = String(u || "").trim();
  if (!s) return "";
  if (/^https?:\/\//i.test(s)) return s;
  if (s.startsWith("//")) return "https:" + s;
  return BASE + (s.startsWith("/") ? s : "/" + s);
}

function unescapeJs(s) {
  return String(s || "").replace(/\\'/g, "'").replace(/\\"/g, '"').replace(/\\\\/g, "\\").trim();
}

function parseTracksFromHtml(html) {
  const out = [];
  const seen = new Set();
  const rx = /Add_Single_TPList\(\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'\s*,\s*'((?:\\'|[^'])*)'/g;
  let m;
  while ((m = rx.exec(String(html || ""))) !== null) {
    const title = unescapeJs(m[1]);
    const artwork = absUrl(unescapeJs(m[2]));
    const artistRaw = unescapeJs(m[3]);
    const bpm = unescapeJs(m[4]);
    const mp3 = absUrl(unescapeJs(m[6]));
    const id = unescapeJs(m[7]) || mp3;
    if (!title || !mp3 || seen.has(id)) continue;
    seen.add(id);
    out.push({
      id,
      title,
      artist: artistRaw || "SpaceDJ",
      album: bpm ? `SpaceDJ · ${bpm} BPM` : "SpaceDJ Electronic",
      artwork,
      url: mp3
    });
  }
  return out;
}

async function fetchPageTracks(path) {
  const url = absUrl(path || "/");
  const res = await axios.get(url, {
    headers: { "User-Agent": UA, Referer: BASE + "/" },
    timeout: 9000
  });
  const html = typeof res.data === "string" ? res.data : String(res.data || "");
  return parseTracksFromHtml(html);
}

async function getTopLists() {
  return [
    {
      title: "SpaceDJ 电子音乐",
      data: [
        { id: "home", title: "SpaceDJ 热门精选", path: "/" },
        { id: "single", title: "最新单曲", path: "/music/single" },
        { id: "guochao", title: "国潮 Mix / 中文 Bootleg", path: "/music/single?style_name=%E5%9B%BD%E6%BD%AEMix%2F%E4%B8%AD%E6%96%87Bootleg" },
        { id: "bounce", title: "Korea Bounce / 宇宙 Bounce", path: "/music/single?style_name=Korea+Bounce%2F%E5%AE%87%E5%AE%99Bounce" },
        { id: "house", title: "Tech House / 反拍 House", path: "/music/single?style_name=Tech+House%2F%E5%8F%8D%E6%8B%8DHouse" },
        { id: "hardstyle", title: "Hardstyle / Hard Bounce", path: "/music/single?style_name=Hardstyle%2FHard+Bounce%2FHard+Dance" }
      ]
    }
  ];
}

async function getTopListDetail(topListItem) {
  const path = (topListItem && topListItem.path) || "/";
  try {
    let list = await fetchPageTracks(path);
    if (!list.length && path !== "/") list = await fetchPageTracks("/");
    return { isEnd: true, musicList: list };
  } catch (e) {
    return { isEnd: true, musicList: [] };
  }
}

async function search(query, page, type) {
  if (type && type !== "music") return { isEnd: true, data: [] };
  if (Number(page) > 1) return { isEnd: true, data: [] };
  const q = String(query || "").trim().toLowerCase();
  try {
    const all = await fetchPageTracks("/");
    if (!q) return { isEnd: true, data: all };
    const matched = all.filter((t) =>
      t.title.toLowerCase().includes(q) || t.artist.toLowerCase().includes(q)
    );
    return { isEnd: true, data: matched.length ? matched : all };
  } catch (e) {
    return { isEnd: true, data: [] };
  }
}

async function getMediaSource(musicItem) {
  if (!musicItem || !musicItem.url) return null;
  return {
    url: String(musicItem.url),
    headers: { "User-Agent": UA, Referer: BASE + "/" }
  };
}

module.exports = {
  platform: "SpaceDJ",
  name: "Space DJ Electronic",
  version: "2.0.0",
  author: "Meine",
  cacheControl: "no-cache",
  supportedSearchType: ["music"],
  search,
  getTopLists,
  getTopListDetail,
  getMediaSource
};