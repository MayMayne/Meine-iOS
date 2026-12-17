"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const HOSTS = ["https://api.betterlyrics.org/getLyrics", "https://lyrics-api.boidu.dev/getLyrics"];
const ok = () => true;
const clean = (s) => String(s || "").replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "").replace(/^\d{1,3}\s*[-._)]\s*/, "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "").replace(/\s+-\s+topic$/i, "").replace(/\s+/g, " ").trim();
const fold = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().trim();

function splitTA(raw) {
  const q = clean(raw), p = q.split(/\s+[-–—|]\s+/);
  return p.length >= 2 ? { t: p[0].trim(), a: p.slice(1).join(" ").trim() } : { t: q, a: "" };
}

function tokHit(q, t, a) {
  const c = fold(t + " " + a), ws = fold(q).split(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/).filter((w) => w.length >= 2);
  return ws.length ? ws.filter((w) => c.includes(w)).length >= Math.ceil(ws.length * 0.5) : c.includes(fold(q));
}

async function resolveMeta(t, a, d) {
  const q = clean((t || "") + " " + (a || ""));
  if (!q || (t && a && d > 10)) return { t: clean(t), a: String(a || "").trim(), d: Math.round(d || 0) };
  try {
    const r = await axios.get("https://api.deezer.com/search", { params: { q, limit: 3 }, headers: { "User-Agent": UA }, timeout: 3500, validateStatus: ok });
    for (const it of (r.status === 200 && r.data && r.data.data) || []) {
      const art = (it && it.artist && it.artist.name) || "";
      if (it && it.title && tokHit(q, it.title, art)) return { t: a ? clean(t) : String(it.title), a: a ? String(a).trim() : String(art), d: d > 10 ? Math.round(d) : (Number(it.duration) || 0) };
    }
  } catch {}
  return { t: clean(t), a: String(a || "").trim(), d: Math.round(d || 0) };
}

async function fetchTTML(s, a, d) {
  if (!s) return "";
  const params = { s };
  if (a) params.a = a;
  if (d > 10) params.d = Math.round(d);
  for (const h of HOSTS) {
    try {
      const r = await axios.get(h, { params, headers: { "User-Agent": UA, Accept: "application/json" }, timeout: 4500, validateStatus: ok });
      if (r.status === 401 || r.status === 404) return "";
      if (r.status === 200 && r.data) {
        const j = typeof r.data === "string" ? (r.data[0] === "{" ? JSON.parse(r.data) : { ttml: r.data }) : r.data;
        const raw = String((j && (j.ttml || j.lyrics)) || "").trim();
        return raw.length > 40 && (raw.includes("<tt") || raw.includes("<p") || raw.includes("[0")) ? raw : "";
      }
    } catch {}
  }
  return "";
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const sp = splitTA(q), m = await resolveMeta(sp.t, sp.a, 0);
  if (!m.a) return { isEnd: true, data: [] };
  const raw = await fetchTTML(m.t, m.a, m.d);
  return { isEnd: true, data: raw ? [{ id: "bl_" + fold(m.t + "_" + m.a).replace(/\s+/g, "_").slice(0, 40), title: m.t, artist: m.a, album: "", duration: m.d, _r: raw }] : [] };
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  if (item._r) return { rawLrc: String(item._r).trim() };
  const sp = item.artist ? { t: clean(item.title || item.name), a: String(item.artist).trim() } : splitTA(item.title || item.name);
  const m = await resolveMeta(sp.t, sp.a, Number(item.duration) || 0);
  return { rawLrc: await fetchTTML(m.t, m.a, m.d) };
}

module.exports = {
  platform: "BetterLyrics (Apple TTML)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_betterlyrics.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
