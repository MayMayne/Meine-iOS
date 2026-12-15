"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";
const LRCCX_BASE = "https://api.lrc.cx";

function fmtTime(ms) {
  const total = Math.max(0, Number(ms) || 0);
  const mins = Math.floor(total / 60000);
  const secs = Math.floor((total % 60000) / 1000);
  const cs = Math.floor((total % 1000) / 10);
  return (
    String(mins).padStart(2, "0") +
    ":" +
    String(secs).padStart(2, "0") +
    "." +
    String(cs).padStart(2, "0")
  );
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const out = [];
  const seen = {};

  // 0) Direct LrcApi JSON catalog (includes Apple Music Syllable TTML + LRC)
  try {
    const res = await axios.get(LRCCX_BASE + "/jsonapi", {
      params: { title: q },
      headers: { "User-Agent": UA },
      timeout: 6000
    });
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    if (Array.isArray(list)) {
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || (!it.lrc_ttml && !it.lrc)) continue;
        const title = String(it.title || q);
        const artist = String(it.artist || "");
        const key = (title + "|" + artist).toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;
        out.push({
          id: "lrcmux_cx_" + String(it.id || i),
          title: title,
          artist: artist,
          album: String(it.album || ""),
          duration: it.duration ? (Number(it.duration) > 1000 ? Math.round(Number(it.duration) / 1000) : Math.round(Number(it.duration))) : 0,
          artwork: String(it.cover || ""),
          isrc: it.isrc ? String(it.isrc) : "",
          _raw: it.lrc_ttml ? String(it.lrc_ttml) : String(it.lrc || "")
        });
      }
    }
  } catch (e) {}

  // 1) Resolve canonical artist + title + ISRC via Deezer public search
  if (out.length < 4) {
    try {
      const res = await axios.get("https://api.deezer.com/search", {
        params: { q: q, limit: 6 },
        headers: { "User-Agent": UA },
        timeout: 6500
      });
      const list = (res && res.data && res.data.data) || [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.title) continue;
        const artist = (it.artist && it.artist.name) || "";
        const key = (it.title + "|" + artist).toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;
        out.push({
          id: "lrcmux_" + String(it.id || i),
          title: String(it.title),
          artist: String(artist),
          album: (it.album && it.album.title) || "",
          duration: Number(it.duration) || 0,
          artwork: (it.album && (it.album.cover_medium || it.album.cover)) || "",
          isrc: it.isrc ? String(it.isrc) : ""
        });
      }
    } catch (e) {}
  }

  // 2) Fallback: Apple iTunes Search API if still empty
  if (out.length === 0) {
    try {
      const res = await axios.get("https://itunes.apple.com/search", {
        params: { term: q, entity: "song", limit: 6 },
        headers: { "User-Agent": UA },
        timeout: 6500
      });
      const list = (res && res.data && res.data.results) || [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.trackName) continue;
        const artist = it.artistName || "";
        const key = (it.trackName + "|" + artist).toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;
        out.push({
          id: "lrcmux_it_" + String(it.trackId || i),
          title: String(it.trackName),
          artist: String(artist),
          album: String(it.collectionName || ""),
          duration: it.trackTimeMillis ? Math.round(it.trackTimeMillis / 1000) : 0,
          artwork: String(it.artworkUrl100 || ""),
          isrc: ""
        });
      }
    } catch (e) {}
  }

  return { isEnd: true, data: out.slice(0, 10) };
}

async function fetchLrcMux(params) {
  const qParams = {};
  if (params && params.title) qParams.title = params.title;
  if (params && params.artist) qParams.artist = params.artist;
  if (!qParams.title) return "";

  try {
    const res = await axios.get(LRCCX_BASE + "/jsonapi", {
      params: qParams,
      headers: { "User-Agent": UA },
      timeout: 6500
    });
    const arr = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    if (Array.isArray(arr) && arr.length > 0) {
      const wordSync = arr.find(function (r) { return r && r.lrc_ttml && String(r.lrc_ttml).indexOf("<tt") >= 0; });
      if (wordSync) return String(wordSync.lrc_ttml).trim();
      const lineSync = arr.find(function (r) { return r && r.lrc && String(r.lrc).trim().length > 15; });
      if (lineSync) return String(lineSync.lrc).trim();
    }
  } catch (e) {}

  try {
    const res = await axios.get(LRCCX_BASE + "/lyrics", {
      params: qParams,
      headers: { "User-Agent": UA },
      timeout: 5500
    });
    const text = typeof res.data === "string" ? res.data.trim() : "";
    if (text && text.length > 15) return text;
  } catch (e) {}

  return "";
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) {
    return { rawLrc: String(musicItem._raw).trim() };
  }
  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();

  let lrc = "";
  if (title && artist) {
    lrc = await fetchLrcMux({ artist: artist, title: title });
  }
  if (!lrc && title) {
    lrc = await fetchLrcMux({ title: title });
  }
  return { rawLrc: lrc || "" };
}

module.exports = {
  platform: "LrcMux (Word-Synced)",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
