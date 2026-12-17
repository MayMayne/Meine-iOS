"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const BASE = "https://api.amll.dev/v1/lyrics";
const H = { "User-Agent": UA, Accept: "application/json" };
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
  if (sp.ex) return { t: sp.t, a: sp.a };
  try {
    const r = await axios.get("https://api.deezer.com/search", { params: { q: sp.t, limit: 3 }, headers: { "User-Agent": UA }, timeout: 3500, validateStatus: ok });
    for (const it of (r.status === 200 && r.data && r.data.data) || []) {
      const art = (it && it.artist && it.artist.name) || "";
      if (it && it.title && tokHit(sp.t, it.title, art)) return { t: String(it.title), a: String(art) };
    }
  } catch {}
  const w = sp.t.split(/\s+/);
  return w.length === 2 ? { t: w[0], a: w[1] } : { t: sp.t, a: "" };
}

async function queryAmll(t, a) {
  if (!t) return [];
  const params = { musicName: clean(t) };
  if (a) params.artistName = String(a).trim();
  try {
    const r = await axios.get(BASE + "/search", { params, headers: H, timeout: 5000, validateStatus: ok });
    if (r.status !== 200 || !r.data) return [];
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    return (j && j.data && Array.isArray(j.data.items)) ? j.data.items : [];
  } catch { return []; }
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = await resolvePair(q), items = await queryAmll(p.t, p.a);
  return {
    isEnd: true,
    data: items.slice(0, 8).map((it) => ({
      id: "amll_" + it.id,
      _aid: String(it.id),
      title: String((it.musicNames && it.musicNames[0]) || p.t),
      artist: Array.isArray(it.artistNames) ? it.artistNames.join(", ") : p.a,
      album: String((it.albumNames && it.albumNames[0]) || ""),
      duration: 0
    }))
  };
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  let aid = item._aid || (String(item.id || "").startsWith("amll_") ? String(item.id).slice(5) : "");
  if (!aid) {
    const sp = item.artist ? { t: clean(item.title || item.name), a: String(item.artist).trim() } : splitTA(item.title || item.name);
    const items = await queryAmll(sp.t, sp.a);
    if (items.length && items[0].id != null) aid = String(items[0].id);
  }
  if (!aid) return { rawLrc: "" };
  try {
    const r = await axios.get(BASE + "/get", { params: { id: aid, format: "ttml" }, headers: H, timeout: 5500, validateStatus: ok });
    if (r.status !== 200 || !r.data) return { rawLrc: "" };
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const raw = String((j && j.data && j.data.lyrics) || "").trim();
    if (raw.length > 40) return { rawLrc: raw };
  } catch {}
  return { rawLrc: "" };
}

module.exports = {
  platform: "AMLL TTML DB (Hand-Timed)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_amll.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
