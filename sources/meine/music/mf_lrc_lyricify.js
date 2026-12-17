"use strict";
const axios = require("axios");
const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const ok = () => true;
const clean = (s) => String(s || "").replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "").replace(/^\d{1,3}\s*[-._)]\s*/, "").replace(/\s+[-–—|]\s+/g, " ").replace(/\s+/g, " ").trim();
const pad = (n) => (n < 10 ? "0" : "") + n;
const fmt = (ms) => { const cs = Math.round(Math.max(0, Number(ms) || 0) / 10); return pad(Math.floor(cs / 6000)) + ":" + pad(Math.floor((cs % 6000) / 100)) + "." + pad(cs % 100); };
const b64 = (s) => (typeof Buffer !== "undefined" ? Buffer.from(String(s), "utf8").toString("base64") : btoa(String(s))).replace(/=+$/, "");

function normalize(text) {
  const raw = String(text || "").trim();
  if (!raw || (!raw.includes("[type:LyricifyLines]") && !/^\[\d+,\d+\]/m.test(raw))) return raw;
  const out = [];
  for (const line of raw.split(/\r?\n/)) {
    const ln = line.trim();
    if (!ln || /^\[type:/i.test(ln)) continue;
    const m = ln.match(/^\[(\d+),(\d+)\](.*)$/);
    if (m && m[3].trim()) out.push("[" + fmt(m[1]) + "]" + m[3].trim());
    else if (/^\[\d{1,3}:\d{2}/.test(ln)) out.push(ln);
  }
  return out.join("\n");
}

async function dzSearch(q, limit) {
  try {
    const r = await axios.get("https://api.deezer.com/search", { params: { q: clean(q), limit: limit || 6 }, headers: { "User-Agent": UA }, timeout: 4500, validateStatus: ok });
    return (r.status === 200 && r.data && Array.isArray(r.data.data)) ? r.data.data : [];
  } catch { return []; }
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const list = await dzSearch(q, 6);
  return {
    isEnd: true,
    data: list.filter((x) => x && x.id && x.title).map((it) => ({
      id: "lyr_" + it.id,
      _dz: String(it.id),
      title: String(it.title),
      artist: String((it.artist && it.artist.name) || ""),
      album: String((it.album && it.album.title) || ""),
      duration: Math.round(Number(it.duration) || 0),
      artwork: String((it.album && (it.album.cover_medium || it.album.cover)) || ""),
      isrc: it.isrc ? String(it.isrc) : ""
    }))
  };
}

async function getLyric(item) {
  if (!item) return { rawLrc: "" };
  let isrc = String(item.isrc || "").trim();
  let dz = item._dz || (String(item.id || "").startsWith("lyr_") ? String(item.id).slice(4) : "");
  if (!isrc && !dz) {
    const q = clean((item.title || item.name || "") + " " + (item.artist || item.singer || ""));
    const list = q ? await dzSearch(q, 3) : [];
    if (list.length && list[0].id) dz = String(list[0].id);
  }
  if (!isrc && dz) {
    try {
      const tr = await axios.get("https://api.deezer.com/track/" + encodeURIComponent(dz), { headers: { "User-Agent": UA }, timeout: 4500, validateStatus: ok });
      if (tr.status === 200 && tr.data && tr.data.isrc) isrc = String(tr.data.isrc).trim();
    } catch {}
  }
  if (!isrc) return { rawLrc: "" };
  try {
    const u = "meine" + Math.random().toString(36).slice(2, 6);
    const r = await axios.get("https://api.lyricify.app/lyrics/get/mobile/new", { params: { username: u, isrc: b64(isrc) }, headers: { "User-Agent": UA, Accept: "application/json" }, timeout: 5000, validateStatus: ok });
    if (r.status !== 200 || !r.data) return { rawLrc: "" };
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const norm = normalize(j && j.text);
    if (norm.length > 20) return { rawLrc: norm };
  } catch {}
  return { rawLrc: "" };
}

module.exports = {
  platform: "Lyricify (ISRC Synced)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_lyricify.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
