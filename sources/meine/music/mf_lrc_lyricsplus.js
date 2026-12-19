"use strict";
const axios = require("axios");
const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
const API = "https://lyricsplus.binimum.org/v2/lyrics/get", H = { "User-Agent": UA, Accept: "application/json" };
const cl = (s) => String(s || "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|flac)[^\)\]]*[\)\]]|\s+-\s+topic$|\.(mp3|flac|m4a|wav|aac|ogg)$/gi, "").replace(/\s+/g, " ").trim();
const fd = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/gi, "d").toLowerCase().trim();
const p2 = (n) => (n < 10 ? "0" : "") + n;
const fmt = (ms) => { const c = Math.round(Math.max(0, Number(ms) || 0) / 10); return `${p2(c / 6000 | 0)}:${p2((c % 6000) / 100 | 0)}.${p2(c % 100)}`; };
const get = (u, params) => axios.get(u, { params, headers: H, timeout: 5000, validateStatus: () => true }).catch(() => null);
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

function toElrc(d) {
  const ls = [], trs = [];
  for (const ln of (d && d.lyrics) || []) {
    if (!ln) continue;
    const tag = `[${fmt(ln.time)}]`;
    if (Array.isArray(ln.syllabus) && ln.syllabus.length) {
      const b = ln.syllabus.filter((s) => s && s.text != null).map((s) => `<${fmt(s.time != null ? s.time : ln.time)}>${s.text}`).join("");
      if (b.replace(/<[^>]+>/g, "").trim()) ls.push(tag + b);
    } else if (ln.text && String(ln.text).trim()) ls.push(tag + String(ln.text).trim());
    const tr = typeof ln.translation === "string" ? ln.translation : (ln.translations && Object.values(ln.translations).find((v) => typeof v === "string" && v.trim())) || "";
    if (tr.trim()) trs.push(tag + tr.trim());
  }
  return { rawLrc: ls.join("\n"), translation: trs.join("\n") };
}

async function fetchKpoe(t, a, d) {
  if (!t) return null;
  const p = { title: cl(t), source: "apple,lyricsplus,musixmatch,spotify,musixmatch-word" };
  if (a) p.artist = String(a).trim();
  if (d > 10) p.duration = Math.round(d);
  const r = await get(API, p);
  if (!r || r.status !== 200 || !r.data) return null;
  let j = r.data;
  try { if (typeof j === "string") j = JSON.parse(j); } catch { return null; }
  const c = toElrc(j), m = (j && j.metadata) || {};
  return c.rawLrc ? { title: m.title || t, artist: m.artist || a, album: m.album || "", ...c } : null;
}

async function search(query, page) {
  const q = cl(query);
  if (!q || page > 1) return { isEnd: true, data: [] };
  const p = await resolvePair(q), h = await fetchKpoe(p.t, p.a, p.d);
  return { isEnd: true, data: h ? [{ id: "kpoe_" + fd(`${h.title}_${h.artist}`).replace(/\s+/g, "_").slice(0, 40), title: h.title, artist: h.artist, album: h.album, duration: p.d, _r: h.rawLrc, _tr: h.translation }] : [] };
}

async function getLyric(it) {
  if (!it) return { rawLrc: "" };
  if (it._r) return { rawLrc: String(it._r).trim(), translation: it._tr || undefined };
  const sp = it.artist ? { t: cl(it.title || it.name), a: it.artist } : splitTA(it.title || it.name);
  const h = await fetchKpoe(sp.t, sp.a, Number(it.duration) || 0);
  return h ? { rawLrc: h.rawLrc, translation: h.translation || undefined } : { rawLrc: "" };
}

module.exports = { platform: "LyricsPlus (KPoe Word-Sync)", version: "1.1.0", author: "Meine", srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_lyricsplus.js", supportedSearchType: ["music", "lyric"], search, getLyric };
