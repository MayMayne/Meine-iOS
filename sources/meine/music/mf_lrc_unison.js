"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const API = "https://unison.betterlyrics.org/lyrics";
const ok = () => true;
const clean = (s) => String(s || "").replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "").replace(/^\d{1,3}\s*[-._)]\s*/, "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "").replace(/\s+-\s+topic$/i, "").replace(/\s+/g, " ").trim();
const fold = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().trim();

function splitTA(raw) {
  const q = clean(raw), p = q.split(/\s+[-–—|]\s+/);
  return p.length >= 2 ? { t: p[0].trim(), a: p.slice(1).join(" ").trim(), ex: true } : { t: q, a: "", ex: false };
}

function tokHit(q, t, a) {
  const c = fold(t + " " + a), ws = fold(q).split(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/).filter((w) => w.length >= 2);
  return ws.length ? ws.filter((w) => c.includes(w)).length >= Math.ceil(ws.length * 0.5) : c.includes(fold(q));
}

async function resolvePair(raw) {
  const sp = splitTA(raw);
  if (sp.ex) return { t: sp.t, a: sp.a, d: 0 };
  try {
    const r = await axios.get("https://api.deezer.com/search", { params: { q: sp.t, limit: 3 }, headers: { "User-Agent": UA }, timeout: 3500, validateStatus: ok });
    for (const it of (r.status === 200 && r.data && r.data.data) || []) {
      const art = (it && it.artist && it.artist.name) || "";
      if (it && it.title && tokHit(sp.t, it.title, art)) return { t: String(it.title), a: String(art), d: Number(it.duration) || 0 };
    }
  } catch {}
  const w = sp.t.split(/\s+/);
  return w.length === 2 ? { t: w[0], a: w[1], d: 0 } : { t: sp.t, a: "", d: 0 };
}

async function fetchUnison(song, artist, dur) {
  if (!song) return null;
  const params = { song: clean(song) };
  if (artist) params.artist = String(artist).trim();
  if (dur > 10) params.duration = Math.round(dur);
  try {
    const r = await axios.get(API, { params, headers: { "User-Agent": UA, Accept: "application/json" }, timeout: 5000, validateStatus: ok });
    if (r.status !== 200 || !r.data) return null;
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const row = j && j.data;
    const raw = String((row && (row.lyrics || row.ttml || row.syncedLyrics || row.content)) || "").trim();
    if (!row || raw.length < 30) return null;
    return { id: "unison_" + String(row.id || row.videoId || fold(song)), title: String(row.song || song), artist: String(row.artist || artist), album: String(row.album || ""), duration: Math.round(Number(row.duration || dur) || 0), videoId: row.videoId ? String(row.videoId) : "", _r: raw };
  } catch { return null; }
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = await resolvePair(q), h = await fetchUnison(p.t, p.a, p.d);
  return { isEnd: true, data: h ? [h] : [] };
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  if (item._r) return { rawLrc: String(item._r).trim() };
  const sp = item.artist ? { t: clean(item.title || item.name), a: String(item.artist).trim() } : splitTA(item.title || item.name);
  const h = await fetchUnison(sp.t, sp.a, Number(item.duration) || 0);
  return { rawLrc: h ? h._r : "" };
}

module.exports = {
  platform: "Lyrics from Unison (TTML)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_unison.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
