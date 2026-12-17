"use strict";
const axios = require("axios");
const UA = "SimpMusicLyrics/1.0";
const BASE = "https://api-lyrics.simpmusic.org/v1";
const H = { "User-Agent": UA, Accept: "application/json" };
const ok = () => true;
const NOISE = /speed\s*up|sped\s*up|slowed|reverb|remix|cover(?:ed)?|cove\s+r|karaoke|instrumental|beat|hoa\s*tau|piano|nightcore|\b8d\b|mashup|\blive\b|lan\s*song\s*xanh|acoustic|lo-?fi|chipmunk|espanol|subtitulado|kan_rom|vtuber|歌ってみた/i;
const clean = (s) => String(s || "").replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "").replace(/^\d{1,3}\s*[-._)]\s*/, "").replace(/\s+[-–—|]\s+/g, " ").replace(/\s+/g, " ").trim();
const fold = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().trim();

function score(r, qf, ws, wantN) {
  const t = fold(r.songTitle), a = fold(r.artistName), c = (t + " " + a).trim();
  let sc = ws.reduce((n, w) => n + (c.includes(w) ? 14 : 0), 0);
  if (t && qf.includes(t)) sc += 32;
  if (a && qf.includes(a)) sc += 28;
  sc += Number(r.durationSeconds) > 30 ? 15 : -20;
  if (!wantN && NOISE.test(c)) sc -= 55;
  if (t.length <= 32) sc += 10;
  else if (t.length > 48) sc -= 15;
  return sc;
}

async function searchRows(q) {
  try {
    const r = await axios.get(BASE + "/search", { params: { q, limit: 15 }, headers: H, timeout: 5000, validateStatus: ok });
    if (r.status !== 200 || !r.data) return [];
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const rows = (j && Array.isArray(j.data)) ? j.data : [];
    const qf = fold(q), ws = qf.split(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/).filter((w) => w.length >= 2), wn = NOISE.test(qf);
    return rows.filter((x) => x && x.videoId && x.songTitle).sort((a, b) => score(b, qf, ws, wn) - score(a, qf, ws, wn));
  } catch { return []; }
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const rows = await searchRows(q);
  return {
    isEnd: true,
    data: rows.slice(0, 8).map((r) => ({ id: "simp_" + r.videoId, videoId: String(r.videoId), title: String(r.songTitle || ""), artist: String(r.artistName || ""), album: String(r.albumName || ""), duration: Math.round(Number(r.durationSeconds) || 0) }))
  };
}

async function fetchVid(vid) {
  if (!vid) return "";
  try {
    const r = await axios.get(BASE + "/" + encodeURIComponent(vid), { headers: H, timeout: 5000, validateStatus: ok });
    if (r.status !== 200 || !r.data) return "";
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const arr = (j && Array.isArray(j.data)) ? j.data : (j && j.data ? [j.data] : []);
    for (const k of ["richSyncLyrics", "syncedLyrics", "plainLyric"]) {
      const hit = arr.find((x) => x && x[k] && String(x[k]).trim().length > 20);
      if (hit) return String(hit[k]).trim();
    }
  } catch {}
  return "";
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  let vid = item.videoId || (String(item.id || "").startsWith("simp_") ? String(item.id).slice(5) : "");
  if (vid) { const s = await fetchVid(vid); if (s) return { rawLrc: s }; }
  const q = clean((item.title || item.name || "") + " " + (item.artist || item.singer || ""));
  const rows = q ? await searchRows(q) : [];
  if (rows.length) { const s = await fetchVid(rows[0].videoId); if (s) return { rawLrc: s }; }
  return { rawLrc: "" };
}

module.exports = {
  platform: "SimpMusic Lyrics (V-Pop ELRC)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_simpmusic.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
