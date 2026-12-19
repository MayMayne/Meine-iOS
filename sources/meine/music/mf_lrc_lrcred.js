"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const B = "https://lrc.red", H = { "User-Agent": UA, Accept: "application/json" };
const cl = (s) => String(s || "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|flac)[^\)\]]*[\)\]]|\s+-\s+topic$|\.(mp3|flac|m4a|wav|aac|ogg)$/gi, "").replace(/\s+/g, " ").trim();
const fd = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/gi, "d").toLowerCase().trim();
const jp = (d) => { try { return typeof d === "string" ? JSON.parse(d) : d; } catch { return null; } };
const uOf = (r) => r.lyricsUrl || (r.isrc ? `${B}/s/${r.isrc}.ttml` : "");
const get = (u, params, rt) => axios.get(u, { params, headers: rt ? { "User-Agent": UA } : H, timeout: 5000, responseType: rt, validateStatus: () => true }).catch(() => null);
const splitTA = (raw) => { const q = cl(raw), p = q.split(/\s+[-–—|]\s+/); return p.length > 1 ? { t: p[0], a: p.slice(1).join(" "), ex: 1 } : { t: q, a: "" }; };

async function resolvePair(raw) {
  const sp = splitTA(raw);
  if (sp.ex) return { ...sp, d: 0 };
  const r = await get("https://api.deezer.com/search", { q: sp.t, limit: 3 });
  const ws = fd(sp.t).split(/\s+/).filter(Boolean);
  for (const it of (r && r.data && r.data.data) || []) {
    const a = (it.artist && it.artist.name) || "", c = fd(it.title + " " + a);
    if (it.title && ws.filter((w) => c.includes(w)).length * 2 >= ws.length) return { t: it.title, a, d: Number(it.duration) || 0 };
  }
  const w = sp.t.split(" ");
  return w.length === 2 ? { t: w[0], a: w[1], d: 0 } : { t: sp.t, a: "", d: 0 };
}

async function fetchUrl(u) {
  const r = u ? await get(u, null, "text") : null;
  const s = r && r.status === 200 && typeof r.data === "string" ? r.data.trim() : "";
  return s.length > 40 && (s.includes("<tt") || s.includes("<p") || s.includes("[0")) ? s : "";
}

async function queryV1(t, a, d) {
  const p = { track: cl(t) };
  if (a) p.artist = String(a).trim();
  if (d > 10) p.duration = Math.round(d);
  if (!p.track) return [];
  for (const host of [B, "https://lyrics-api.binimum.org"]) {
    const r = await get(host + "/api/v1", p), j = r && r.status === 200 ? jp(r.data) : null;
    const arr = Array.isArray(j) ? j : ((j && j.results) || (j && j.lyricsUrl ? [j] : []));
    const filtered = Array.isArray(arr) ? arr.filter((x) => x && (x.lyricsUrl || x.isrc)) : [];
    if (filtered.length) return filtered;
  }
  return [];
}

async function search(query, page) {
  const q = cl(query);
  if (!q || page > 1) return { isEnd: true, data: [] };
  const p = await resolvePair(q);
  let rows = await queryV1(p.t, p.a, p.d);
  if (!rows.length) {
    const sr = await get(B + "/search.json", { q }), sd = sr && sr.status === 200 ? jp(sr.data) : null;
    rows = ((sd && sd.hits) || []).map((h) => ({ isrc: h.isrc, track_name: h.title, artist_name: h.artist, album_name: h.album, duration: h.duration, lyricsUrl: h.lyricsUrl, timing_type: "word" }));
  }
  rows.sort((a, b) => (b.timing_type === "word") - (a.timing_type === "word"));
  return { isEnd: true, data: rows.slice(0, 8).map((r, i) => ({ id: "lrcred_" + (r.isrc || r.id || i), title: String(r.track_name || r.title || p.t), artist: String(r.artist_name || r.artist || p.a), album: String(r.album_name || r.album || ""), duration: Math.round(Number(r.duration) || 0), isrc: String(r.isrc || ""), _u: String(uOf(r)) })) };
}

async function getLyric(it) {
  if (!it) return { rawLrc: "" };
  const u = it._u || (it.isrc ? `${B}/s/${it.isrc}.ttml` : "");
  if (u) { const s = await fetchUrl(u); if (s) return { rawLrc: s }; }
  const sp = it.artist ? { t: cl(it.title || it.name), a: it.artist } : splitTA(it.title || it.name);
  for (const r of (await queryV1(sp.t, sp.a, Number(it.duration) || 0)).slice(0, 2)) {
    const s = await fetchUrl(uOf(r));
    if (s) return { rawLrc: s };
  }
  return { rawLrc: "" };
}

module.exports = { platform: "LRC.red (Apple TTML)", version: "1.1.0", author: "Meine", srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_lrcred.js", supportedSearchType: ["music", "lyric"], search, getLyric };
