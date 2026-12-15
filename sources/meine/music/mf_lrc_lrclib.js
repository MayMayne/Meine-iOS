"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";
const LRCLIB_BASE = "https://lrclib.net/api";

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[\)\]]/gi, "")
    .trim();
}

async function queryLrclib(params) {
  try {
    const res = await axios.get(LRCLIB_BASE + "/search", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 6500
    });
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(list) ? list : [];
  } catch (e) {
    return [];
  }
}

function rankLrclib(rows, query, targetDuration) {
  const qFold = foldVN(query);
  const tokens = qFold.split(/\s+/).filter(function (w) { return w.length >= 2; });
  return rows
    .filter(function (r) { return r && (r.syncedLyrics || r.plainLyrics); })
    .map(function (r) {
      const t = foldVN(r.trackName || r.name || "");
      const a = foldVN(r.artistName || "");
      const comb = (t + " " + a).trim();
      let sc = r.syncedLyrics ? 40 : 10;
      if (t === qFold || comb === qFold) sc += 70;
      else if (t && qFold.indexOf(t) >= 0) sc += 40;
      for (let i = 0; i < tokens.length; i++) {
        if (comb.indexOf(tokens[i]) >= 0) sc += 12;
      }
      const dur = Number(r.duration) || 0;
      if (targetDuration > 10 && dur > 10) {
        const diff = Math.abs(dur - targetDuration);
        if (diff <= 4) sc += 30;
        else if (diff <= 15) sc += 10;
        else if (diff > 40) sc -= 40;
      }
      return { r: r, sc: sc };
    })
    .sort(function (a, b) { return b.sc - a.sc; })
    .map(function (x) { return x.r; });
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  let rows = await queryLrclib({ q: q });
  const folded = foldVN(q);
  if (!rows.length && folded && folded !== q.toLowerCase()) {
    rows = await queryLrclib({ q: folded });
  }
  const ranked = rankLrclib(rows, q, 0);
  const out = ranked.slice(0, 12).map(function (r) {
    return {
      id: "lrclib_" + String(r.id || ""),
      lrclibId: r.id,
      title: String(r.trackName || r.name || q),
      artist: String(r.artistName || ""),
      album: String(r.albumName || ""),
      duration: Math.round(Number(r.duration) || 0),
      _synced: r.syncedLyrics ? String(r.syncedLyrics) : "",
      _plain: r.plainLyrics ? String(r.plainLyrics) : ""
    };
  });
  return { isEnd: true, data: out };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._synced && String(musicItem._synced).trim()) {
    return { rawLrc: String(musicItem._synced).trim() };
  }
  if (musicItem.lrclibId) {
    try {
      const byId = await axios.get(LRCLIB_BASE + "/get/" + encodeURIComponent(String(musicItem.lrclibId)), {
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const d = typeof byId.data === "string" ? JSON.parse(byId.data) : byId.data;
      const txt = d && (d.syncedLyrics || d.plainLyrics);
      if (txt) return { rawLrc: String(txt).trim() };
    } catch (e) {}
  }
  if (musicItem._plain && String(musicItem._plain).trim()) {
    return { rawLrc: String(musicItem._plain).trim() };
  }

  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  if (!title) return { rawLrc: "" };

  if (artist) {
    try {
      const getParams = { track_name: title, artist_name: artist };
      if (duration > 10) getParams.duration = Math.round(duration);
      const exact = await axios.get(LRCLIB_BASE + "/get", {
        params: getParams,
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const ed = typeof exact.data === "string" ? JSON.parse(exact.data) : exact.data;
      if (ed && (ed.syncedLyrics || ed.plainLyrics)) {
        return { rawLrc: String(ed.syncedLyrics || ed.plainLyrics).trim() };
      }
    } catch (e) {}
  }

  let rows = await queryLrclib(artist ? { track_name: title, artist_name: artist } : { q: title });
  if (!rows.length) rows = await queryLrclib({ q: (title + " " + artist).trim() });
  if (!rows.length) rows = await queryLrclib({ q: title });

  const ranked = rankLrclib(rows, title + " " + artist, duration);
  if (ranked.length > 0) {
    const best = ranked[0];
    const txt = best.syncedLyrics || best.plainLyrics || "";
    if (txt) return { rawLrc: String(txt).trim() };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "LRCLIB · Synced LRC",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
