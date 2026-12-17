"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const HEADERS = {
  "User-Agent": UA,
  Referer: "https://music.163.com/"
};

function clean(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s+[-–—|]\s+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function parseJson(d) {
  if (typeof d === "string") { try { return JSON.parse(d.trim()); } catch (e) { return null; } }
  return d;
}

async function searchSongs(keyword, limit, offset) {
  if (!keyword) return [];
  try {
    const body = "s=" + encodeURIComponent(keyword) + "&type=1&offset=" + (offset || 0) + "&limit=" + (limit || 10);
    const res = await axios.post("https://music.163.com/api/cloudsearch/pc", body, {
      headers: Object.assign({}, HEADERS, { "Content-Type": "application/x-www-form-urlencoded" }),
      timeout: 5500,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return [];
    const d = parseJson(res.data);
    return (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
  } catch (e) { return []; }
}

async function search(query, page, type) {
  const q = clean(query);
  if (!q) return { isEnd: true, data: [] };
  const p = Math.max(1, Number(page) || 1);
  const limit = 10;
  const songs = await searchSongs(q, limit, (p - 1) * limit);
  const out = songs.filter(function (s) { return s && s.id && s.name; }).map(function (s) {
    const ar = Array.isArray(s.ar || s.artists) ? (s.ar || s.artists) : [];
    const al = s.al || s.album || {};
    const dt = Number(s.dt || s.duration || 0);
    return {
      id: String(s.id),
      title: String(s.name),
      artist: ar.map(function (a) { return a.name; }).filter(Boolean).join(", "),
      album: String(al.name || ""),
      artwork: al.picUrl ? String(al.picUrl).replace(/^http:\/\//i, "https://") : "",
      duration: dt > 1000 ? Math.round(dt / 1000) : Math.round(dt)
    };
  });
  return { isEnd: out.length < limit, data: out };
}

async function fetchLyricById(id) {
  if (!id) return { rawLrc: "" };
  try {
    const res = await axios.get("https://music.163.com/api/song/lyric", {
      params: { id: String(id), lv: -1, tv: -1, yv: -1, ytv: -1, rv: -1 },
      headers: HEADERS,
      timeout: 5500,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return { rawLrc: "" };
    const d = parseJson(res.data);
    const yrc = (d && d.yrc && d.yrc.lyric) ? String(d.yrc.lyric).trim() : "";
    const lrc = (d && d.lrc && d.lrc.lyric) ? String(d.lrc.lyric).trim() : "";
    const ytlrc = (d && d.ytlrc && d.ytlrc.lyric) ? String(d.ytlrc.lyric).trim() : "";
    const tlrc = (d && d.tlyric && d.tlyric.lyric) ? String(d.tlyric.lyric).trim() : "";
    const rawLrc = yrc || lrc;
    if (!rawLrc) return { rawLrc: "" };
    const translation = yrc ? (ytlrc || tlrc) : tlrc;
    return { rawLrc: rawLrc, translation: translation || undefined };
  } catch (e) { return { rawLrc: "" }; }
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  let wyId = musicItem.id && /^\d+$/.test(String(musicItem.id)) ? String(musicItem.id) : "";
  if (!wyId) {
    const q = clean((musicItem.title || musicItem.name || "") + " " + (musicItem.artist || musicItem.singer || ""));
    const songs = q ? await searchSongs(q, 5, 0) : [];
    if (songs.length > 0 && songs[0].id) wyId = String(songs[0].id);
  }
  if (!wyId) return { rawLrc: "" };
  return await fetchLyricById(wyId);
}

module.exports = {
  platform: "WangYi Cloud Lyrics",
  version: "1.1.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_wangyi.js",
  supportedSearchType: ["music", "lyric"],
  search: search,
  getLyric: getLyric
};
