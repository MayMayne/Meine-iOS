"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const ok = () => true;
const clean = (s) => String(s || "").replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "").replace(/^\d{1,3}\s*[-._)]\s*/, "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "").replace(/\s+-\s+topic$/i, "").replace(/\s+/g, " ").trim();
const fold = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ").trim();

function splitTA(raw) {
  const q = clean(raw), p = q.split(/\s+[-–—|]\s+/);
  return p.length >= 2 ? { t: p[0].trim(), a: p.slice(1).join(" ").trim(), ex: true } : { t: q, a: "", ex: false };
}

function tokHit(q, t, a) {
  const c = fold(t + " " + a), ws = fold(q).split(/\s+/).filter((w) => w.length >= 2);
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
  const w = sp.t.split(/\s+/), m = Math.floor(w.length / 2);
  return w.length >= 2 ? { t: w.slice(0, m).join(" "), a: w.slice(m).join(" ") } : { t: sp.t, a: "" };
}

function artOk(want, cand) {
  const t = fold(String(want || "").replace(/\b(feat|ft|prod)\b.*$/i, "")), c = fold(cand);
  if (!t) return true;
  if (!c) return false;
  if (c.includes(t) || t.includes(c)) return true;
  const ws = t.split(/\s+/).filter((w) => w.length >= 2), cs = c.split(/\s+/);
  return ws.length > 0 && ws.every((w) => cs.includes(w));
}

async function queryCx(t, a) {
  if (!t) return [];
  const params = { title: clean(t) };
  if (a) params.artist = String(a).trim();
  try {
    const r = await axios.get("https://api.lrc.cx/jsonapi", { params, headers: { "User-Agent": UA }, timeout: 5000, validateStatus: ok });
    if (r.status !== 200) return [];
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    return Array.isArray(j) ? j : [];
  } catch { return []; }
}

function mapCx(list, wt, wa) {
  const out = [], seen = {};
  for (let i = 0; i < list.length; i++) {
    const it = list[i];
    if (!it || (!it.lrc_ttml && !it.lrc) || !artOk(wa, it.artist)) continue;
    const t = String(it.title || wt), a = String(it.artist || wa || "");
    const dur = it.duration ? (Number(it.duration) > 1000 ? Math.round(Number(it.duration) / 1000) : Math.round(Number(it.duration))) : 0;
    const k = (t + "|" + a + "|" + dur).toLowerCase();
    if (seen[k]) continue;
    seen[k] = true;
    out.push({ id: "migu_cx_" + (it.id || i), title: t, artist: a, album: String(it.album || ""), duration: dur, _r: String(it.lrc_ttml || it.lrc || "").trim() });
  }
  return out.sort((a, b) => b._r.includes("<tt") - a._r.includes("<tt"));
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = await resolvePair(q);
  let out = mapCx(await queryCx(p.t, p.a), p.t, p.a);
  if (!out.length && p.a) out = mapCx(await queryCx(p.t, ""), p.t, p.a);
  if (!out.length && p.t !== q) out = mapCx(await queryCx(q, ""), q, "");
  return { isEnd: true, data: out.slice(0, 8) };
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  if (item._r) return { rawLrc: String(item._r).trim() };
  const sp = item.artist ? { t: clean(item.title || item.name), a: String(item.artist).trim() } : splitTA(item.title || item.name);
  if (!sp.t) return { rawLrc: "" };
  let out = mapCx(await queryCx(sp.t, sp.a), sp.t, sp.a);
  if (!out.length && sp.a) out = mapCx(await queryCx(sp.t, ""), sp.t, sp.a);
  return { rawLrc: out.length ? out[0]._r : "" };
}

module.exports = {
  platform: "MiGu Lyrics",
  version: "1.1.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_migu.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
