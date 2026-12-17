"use strict";
const axios = require("axios");
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const AC = "https://ac.zingmp3.vn/v1/web/ac-suggestions", ZH = { "User-Agent": UA, Referer: "https://zingmp3.vn/" };
const cl = (s) => String(s || "").replace(/\s*[\(\[](?:official|mv|music video|audio|lyrics?|hd|4k|flac)[^\)\]]*[\)\]]|\s+-\s+topic$|\.(mp3|flac|m4a|wav|aac|ogg)$/gi, "").replace(/\s+/g, " ").trim();
const fd = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/đ/gi, "d").toLowerCase().trim();
const artOf = (s) => Array.isArray(s.artists) ? s.artists.map((a) => a.name).join(", ") : String(s.artistsNames || "");
const get = (u, params, headers, rt) => axios.get(u, { params, headers: headers || ZH, timeout: 4500, responseType: rt, validateStatus: () => true }).catch(() => null);
const splitTA = (raw) => { const q = cl(raw), p = q.split(/\s+[-–—|]\s+/); return p.length > 1 ? { t: p[0], a: p.slice(1).join(" "), ex: 1 } : { t: q, a: "" }; };

async function resolvePair(raw) {
  const sp = splitTA(raw);
  if (sp.ex) return sp;
  const r = await get("https://api.deezer.com/search", { q: sp.t, limit: 3 }, { "User-Agent": UA });
  const ws = fd(sp.t).split(/\s+/).filter(Boolean);
  for (const it of (r && r.data && r.data.data) || []) {
    const a = (it.artist && it.artist.name) || "", c = fd(it.title + " " + a);
    if (it.title && ws.filter((w) => c.includes(w)).length * 2 >= ws.length) return { t: it.title, a };
  }
  const w = sp.t.split(" ");
  return w.length > 1 ? { t: w.slice(0, -1).join(" "), a: w[w.length - 1] } : sp;
}

async function queryZing(title) {
  const r = title ? await get(AC, { query: cl(title), num: 12 }) : null;
  if (!r || r.status !== 200 || !r.data) return [];
  let j = r.data;
  if (typeof j === "string") { try { j = JSON.parse(j); } catch { return []; } }
  const out = [];
  for (const g of (j && j.data && j.data.items) || []) {
    for (const s of g.suggestions || []) if (s && Number(s.type) === 1 && s.title && s.lyricLink) out.push(s);
  }
  return out;
}

function score(s, t, a) {
  const st = fd(s.title), sa = fd(artOf(s)), wt = fd(t), wa = fd(a), a0 = wa.split(/[\s,&]+/)[0];
  let sc = st === wt ? 60 : (wt && (st.includes(wt) || wt.includes(st)) ? 30 : 0);
  if (wa && sa) sc += (sa.includes(wa) || wa.includes(sa)) ? 40 : (a0.length >= 2 && sa.includes(a0) ? 20 : 0);
  return sc;
}

async function fetchLrc(u) {
  const r = u ? await get(String(u), null, ZH, "text") : null;
  const s = r && r.status === 200 && typeof r.data === "string" ? r.data.trim() : "";
  return s.length > 30 && s.includes("[0") && !s.includes("<!") ? s : "";
}

async function search(query, page) {
  const q = cl(query);
  if (!q || page > 1) return { isEnd: true, data: [] };
  const p = await resolvePair(q), songs = (await queryZing(p.t)).sort((a, b) => score(b, p.t, p.a) - score(a, p.t, p.a));
  return { isEnd: true, data: songs.slice(0, 8).map((s, i) => ({ id: "zing_" + (s.id || s.encodeId || i), title: String(s.title), artist: artOf(s), album: "Zing MP3", duration: Math.round(Number(s.duration) || 0), artwork: String(s.thumb || ""), _u: String(s.lyricLink) })) };
}

async function getLyric(it) {
  if (!it) return { rawLrc: "" };
  const link = it._u || it.lyricLink || it._zingLrc || "";
  if (link) { const s = await fetchLrc(link); if (s) return { rawLrc: s }; }
  const sp = it.artist ? { t: cl(it.title || it.name), a: it.artist } : splitTA(it.title || it.name);
  const songs = (await queryZing(sp.t)).sort((a, b) => score(b, sp.t, sp.a) - score(a, sp.t, sp.a));
  return { rawLrc: songs.length && score(songs[0], sp.t, sp.a) >= 30 ? await fetchLrc(songs[0].lyricLink) : "" };
}

module.exports = { platform: "Zing MP3 Lyrics (V-Pop LRC)", version: "1.0.0", author: "Meine", srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_zingmp3.js", supportedSearchType: ["music", "lyric"], search, getLyric };
