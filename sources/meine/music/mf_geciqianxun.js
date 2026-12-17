"use strict";
const axios = require("axios");

const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function clean(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyrics?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "")
    .replace(/\s+-\s+topic$/i, "")
    .replace(/\s+/g, " ")
    .trim();
}

function splitTitleArtist(raw) {
  const q = clean(raw);
  const p = q.split(/\s+[-–—|]\s+/);
  if (p.length >= 2) return { title: p[0].trim(), artist: p.slice(1).join(" ").trim(), explicit: true };
  return { title: q, artist: "", explicit: false };
}

function tokensMatch(q, title, artist) {
  const comb = foldVN(title + " " + artist);
  const toks = foldVN(q).split(/\s+/).filter(function (w) { return w.length >= 2; });
  if (!toks.length) return comb.indexOf(foldVN(q)) >= 0;
  let hit = 0;
  for (let i = 0; i < toks.length; i++) if (comb.indexOf(toks[i]) >= 0) hit++;
  return hit >= Math.ceil(toks.length * 0.5);
}

async function resolvePair(raw) {
  const sp = splitTitleArtist(raw);
  if (sp.explicit) return { title: sp.title, artist: sp.artist };
  try {
    const r = await axios.get("https://api.deezer.com/search", {
      params: { q: sp.title, limit: 3 },
      headers: { "User-Agent": UA },
      timeout: 3500,
      validateStatus: function () { return true; }
    });
    const list = (r.status === 200 && r.data && Array.isArray(r.data.data)) ? r.data.data : [];
    for (let i = 0; i < list.length; i++) {
      const it = list[i];
      if (!it || !it.title) continue;
      const art = (it.artist && it.artist.name) || "";
      if (tokensMatch(sp.title, it.title, art)) return { title: String(it.title), artist: String(art) };
    }
  } catch (e) {}
  const w = sp.title.split(/\s+/);
  if (w.length >= 2) return { title: w.slice(0, Math.floor(w.length / 2)).join(" "), artist: w.slice(Math.floor(w.length / 2)).join(" ") };
  return { title: sp.title, artist: "" };
}

function artistMatches(targetArtist, candidateArtist) {
  const t = foldVN(String(targetArtist || "").replace(/\b(feat|ft|prod)\b.*$/i, ""));
  const c = foldVN(candidateArtist || "");
  if (!t) return true;
  if (!c) return false;
  if (c.indexOf(t) >= 0 || t.indexOf(c) >= 0) return true;
  const tTokens = t.split(/\s+/).filter(function (w) { return w.length >= 2; });
  const cTokens = c.split(/\s+/);
  return tTokens.length > 0 && tTokens.every(function (tok) { return cTokens.indexOf(tok) >= 0; });
}

async function queryCx(title, artist) {
  if (!title) return [];
  const params = { title: clean(title) };
  if (artist) params.artist = String(artist).trim();
  try {
    const res = await axios.get("https://api.lrc.cx/jsonapi", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 5000,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return [];
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(list) ? list : [];
  } catch (e) { return []; }
}

function mapCx(list, wantTitle, wantArtist) {
  const out = [];
  const seen = {};
  for (let i = 0; i < list.length; i++) {
    const r = list[i];
    if (!r || (!r.lrc_ttml && !r.lrc) || !artistMatches(wantArtist, r.artist)) continue;
    const t = String(r.title || wantTitle);
    const a = String(r.artist || wantArtist || "");
    const dur = r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0;
    const k = (t + "|" + a + "|" + dur).toLowerCase();
    if (seen[k]) continue;
    seen[k] = true;
    out.push({
      id: "cx:" + String(r.id || i),
      title: t,
      artist: a,
      album: String(r.album || ""),
      duration: dur,
      _raw: String(r.lrc_ttml || r.lrc || "").trim()
    });
  }
  out.sort(function (a, b) { return (b._raw.indexOf("<tt") >= 0 ? 1 : 0) - (a._raw.indexOf("<tt") >= 0 ? 1 : 0); });
  return out;
}

async function queryLrclib(title, artist, q) {
  try {
    const params = (title && artist) ? { track_name: title, artist_name: artist } : { q: q };
    const res = await axios.get("https://lrclib.net/api/search", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 5000,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return [];
    const rows = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(rows) ? rows.filter(function (r) { return r && (r.syncedLyrics || r.plainLyrics) && artistMatches(artist, r.artistName); }) : [];
  } catch (e) { return []; }
}

async function search(query, page, type) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = await resolvePair(q);
  let out = mapCx(await queryCx(p.title, p.artist), p.title, p.artist);
  if (!out.length && p.artist) out = mapCx(await queryCx(p.title, ""), p.title, p.artist);
  if (out.length < 3) {
    let lr = await queryLrclib(p.title, p.artist, q);
    if (!lr.length) lr = await queryLrclib("", "", q);
    for (let i = 0; i < lr.length && out.length < 8; i++) {
      const r = lr[i];
      out.push({
        id: "lrclib:" + String(r.id || i),
        title: String(r.trackName || r.name || q),
        artist: String(r.artistName || ""),
        album: String(r.albumName || ""),
        duration: Math.round(Number(r.duration) || 0),
        _raw: String(r.syncedLyrics || r.plainLyrics || "").trim()
      });
    }
  }
  return { isEnd: true, data: out.slice(0, 8) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) return { rawLrc: String(musicItem._raw).trim() };
  let title = clean(musicItem.title || musicItem.name || "");
  let artist = String(musicItem.artist || musicItem.singer || "").trim();
  if (!artist && title) {
    const sp = splitTitleArtist(title);
    title = sp.title;
    artist = sp.artist;
  }
  if (!title) return { rawLrc: "" };
  let out = mapCx(await queryCx(title, artist), title, artist);
  if (!out.length && artist) out = mapCx(await queryCx(title, ""), title, artist);
  if (out.length > 0) return { rawLrc: out[0]._raw };
  const lr = await queryLrclib(title, artist, (title + " " + artist).trim());
  if (lr.length > 0) return { rawLrc: String(lr[0].syncedLyrics || lr[0].plainLyrics || "").trim() };
  return { rawLrc: "" };
}

module.exports = {
  platform: "GeciQianXun · 歌词千寻",
  version: "1.2.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_geciqianxun.js",
  cacheControl: "no-store",
  supportedSearchType: ["music", "lyric"],
  search: search,
  getLyric: getLyric
};
