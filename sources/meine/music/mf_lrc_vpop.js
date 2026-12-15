"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";

let cachedZingChart = null;
let cachedZingAt = 0;

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function cleanTitle(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac|mv)[\)\]]/gi, "")
    .trim();
}

async function getZingChartSongs() {
  const now = Date.now();
  if (cachedZingChart && now - cachedZingAt < 600000) return cachedZingChart;
  try {
    const res = await axios.get("https://mp3.zing.vn/xhr/chart-realtime", {
      params: { songId: 0, videoId: 0, albumId: 0, chart: "song", time: -1 },
      headers: { "User-Agent": UA, "Referer": "https://zingmp3.vn/" },
      timeout: 6500
    });
    const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const songs = (d && d.data && Array.isArray(d.data.song)) ? d.data.song : [];
    cachedZingChart = songs;
    cachedZingAt = now;
    return songs;
  } catch (e) {
    return cachedZingChart || [];
  }
}

async function search(query, page, type) {
  const q = cleanTitle(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const qFold = foldVN(q);
  const out = [];
  const seen = {};

  // 1) ZingChart Top 100 official LRC matches
  const zSongs = await getZingChartSongs();
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    if (!s || !s.lyric) continue;
    const t = String(s.title || s.name || "");
    const a = String(s.artists_names || s.performer || "");
    const comb = foldVN(t + " " + a);
    if (comb.indexOf(qFold) >= 0 || qFold.indexOf(foldVN(t)) >= 0) {
      const k = (t + "|" + a).toLowerCase();
      if (seen[k]) continue;
      seen[k] = true;
      out.push({
        id: "vpop_zing_" + String(s.id || i),
        title: t,
        artist: a,
        album: (s.album && s.album.title) || "ZingChart V-Pop",
        duration: Number(s.duration) || 0,
        _zingLrcUrl: String(s.lyric)
      });
    }
  }

  // 2) LrcApi (Apple Syllable TTML + LRC for Vietnamese tracks)
  try {
    const lr = await axios.get("https://api.lrc.cx/jsonapi", {
      params: { title: q },
      headers: { "User-Agent": "Meine-iOS/5.54" },
      timeout: 6000
    });
    const arr = typeof lr.data === "string" ? JSON.parse(lr.data) : lr.data;
    if (Array.isArray(arr)) {
      for (let i = 0; i < arr.length; i++) {
        const r = arr[i];
        if (!r || (!r.lrc_ttml && !r.lrc)) continue;
        const t = String(r.title || q);
        const a = String(r.artist || "");
        const k = (t + "|" + a).toLowerCase();
        if (seen[k]) continue;
        seen[k] = true;
        out.push({
          id: "vpop_ttml_" + String(r.id || i),
          title: t,
          artist: a,
          album: String(r.album || ""),
          duration: r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0,
          _raw: r.lrc_ttml ? String(r.lrc_ttml) : String(r.lrc || "")
        });
      }
    }
  } catch (e) {}

  // 3) LRCLIB Vietnamese fallback
  if (out.length < 6) {
    try {
      const res = await axios.get("https://lrclib.net/api/search", {
        params: { q: q },
        headers: { "User-Agent": "Meine-iOS/5.54" },
        timeout: 6000
      });
      const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      if (Array.isArray(list)) {
        for (let i = 0; i < list.length; i++) {
          const r = list[i];
          if (!r || (!r.syncedLyrics && !r.plainLyrics)) continue;
          const t = String(r.trackName || r.name || q);
          const a = String(r.artistName || "");
          const k = (t + "|" + a).toLowerCase();
          if (seen[k]) continue;
          seen[k] = true;
          out.push({
            id: "vpop_lrc_" + String(r.id || i),
            title: t,
            artist: a,
            album: String(r.albumName || ""),
            duration: Math.round(Number(r.duration) || 0),
            _raw: String(r.syncedLyrics || r.plainLyrics)
          });
        }
      }
    } catch (e) {}
  }

  return { isEnd: true, data: out.slice(0, 12) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) {
    return { rawLrc: String(musicItem._raw).trim() };
  }
  if (musicItem._zingLrcUrl) {
    try {
      const zr = await axios.get(String(musicItem._zingLrcUrl), {
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      if (typeof zr.data === "string" && zr.data.indexOf("[0") >= 0) {
        return { rawLrc: zr.data.trim() };
      }
    } catch (e) {}
  }

  const title = cleanTitle(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  if (!title) return { rawLrc: "" };

  const tFold = foldVN(title);
  const aFold = foldVN(artist).split(" ")[0] || "";
  const zSongs = await getZingChartSongs();
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    if (!s || !s.lyric) continue;
    const st = foldVN(s.title || s.name || "");
    const sa = foldVN(s.artists_names || "");
    if (st === tFold && (!aFold || sa.indexOf(aFold) >= 0)) {
      try {
        const zr = await axios.get(String(s.lyric), { headers: { "User-Agent": UA }, timeout: 5500 });
        if (typeof zr.data === "string" && zr.data.indexOf("[0") >= 0) {
          return { rawLrc: zr.data.trim() };
        }
      } catch (e) {}
    }
  }

  try {
    const lr = await axios.get("https://api.lrc.cx/jsonapi", {
      params: artist ? { title: title, artist: artist } : { title: title },
      headers: { "User-Agent": "Meine-iOS/5.54" },
      timeout: 6000
    });
    const arr = typeof lr.data === "string" ? JSON.parse(lr.data) : lr.data;
    if (Array.isArray(arr) && arr.length > 0) {
      const vi = arr.find(function (x) { return x && x.lrc_ttml && String(x.lrc_ttml).indexOf('xml:lang="vi"') >= 0; });
      const pick = vi || arr.find(function (x) { return x && (x.lrc_ttml || x.lrc); });
      if (pick) {
        const txt = pick.lrc_ttml || pick.lrc || "";
        if (txt) return { rawLrc: String(txt).trim() };
      }
    }
  } catch (e) {}

  try {
    const res = await axios.get("https://lrclib.net/api/search", {
      params: artist ? { track_name: title, artist_name: artist } : { q: title },
      headers: { "User-Agent": "Meine-iOS/5.54" },
      timeout: 6000
    });
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    if (Array.isArray(list)) {
      const synced = list.find(function (x) { return x && x.syncedLyrics; }) || list[0];
      if (synced && (synced.syncedLyrics || synced.plainLyrics)) {
        return { rawLrc: String(synced.syncedLyrics || synced.plainLyrics).trim() };
      }
    }
  } catch (e) {}

  return { rawLrc: "" };
}

module.exports = {
  platform: "V-Pop Lyrics · Nhạc Việt",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
