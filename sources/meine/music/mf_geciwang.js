"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const axios_1 = require("axios");
const cheerio_1 = require("cheerio");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";
const LRCCX_BASE = "https://api.lrc.cx";

function _foldVi(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff]+/g, " ")
    .trim();
}

function _artistMatches(targetArtist, candidateArtist) {
  const cleanTarget = String(targetArtist || "").replace(/\b(feat|ft|prod)\b.*$/i, "");
  const t = _foldVi(cleanTarget);
  const c = _foldVi(candidateArtist || "");
  if (!t) return true;
  if (!c) return false;
  if (c.indexOf(t) >= 0 || t.indexOf(c) >= 0) return true;
  const tTokens = t.split(/\s+/).filter(w => w.length >= 2);
  const cTokens = c.split(/\s+/);
  return tTokens.length > 0 && tTokens.every(tok => cTokens.includes(tok));
}

async function _fetchLrcMux(params) {
  const q = {};
  if (params && params.title) q.title = params.title;
  if (params && params.artist) q.artist = params.artist;
  if (!q.title) return "";
  const wantArtist = (params && params.artist) ? String(params.artist).trim() : "";

  try {
    const res = await axios_1.default.get(LRCCX_BASE + "/jsonapi", {
      params: q,
      headers: { "User-Agent": UA },
      timeout: 5500
    });
    const rawArr = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const arr = Array.isArray(rawArr) ? rawArr.filter(x => x && _artistMatches(wantArtist, x.artist)) : [];
    if (arr.length > 0) {
      const best = arr.find(x => x.lrc_ttml) || arr.find(x => x.lrc);
      if (best) return String(best.lrc_ttml || best.lrc).trim();
    }
  } catch (e) {}

  if (!wantArtist) {
    try {
      const res = await axios_1.default.get(LRCCX_BASE + "/lyrics", {
        params: q,
        headers: { "User-Agent": UA },
        timeout: 5000
      });
      const text = typeof res.data === "string" ? res.data.trim() : "";
      if (text && text.length > 15 && text.indexOf("<!DOCTYPE") < 0) return text;
    } catch (e) {}
  }
  return "";
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const data = [];
  // 0) Direct LrcApi catalog hits
  try {
    const cx = await axios_1.default.get(LRCCX_BASE + "/jsonapi", {
      params: { title: q },
      headers: { "User-Agent": UA },
      timeout: 5500
    });
    const list = Array.isArray(cx.data) ? cx.data : [];
    for (let i = 0; i < Math.min(list.length, 6); i++) {
      const it = list[i];
      if (!it || (!it.lrc_ttml && !it.lrc)) continue;
      data.push({
        id: "lrccx:" + String(it.id || i),
        title: String(it.title || q),
        artist: String(it.artist || ""),
        album: String(it.album || ""),
        duration: it.duration ? (Number(it.duration) > 1000 ? Math.round(Number(it.duration) / 1000) : Math.round(Number(it.duration))) : 0,
        _raw: String(it.lrc_ttml || it.lrc || ""),
        _provider: "lrccx"
      });
    }
  } catch (e) {}

  // 1) Deezer canonical lookup
  if (data.length < 4) {
    try {
      const res = await axios_1.default.get("https://api.deezer.com/search", {
        params: { q: q, limit: 4 },
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const list = (res && res.data && res.data.data) || [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.title) continue;
        data.push({
          id: "lrcmux:" + String(it.id || i),
          title: String(it.title),
          artist: String((it.artist && it.artist.name) || ""),
          album: String((it.album && it.album.title) || ""),
          duration: Number(it.duration) || 0,
          isrc: it.isrc ? String(it.isrc) : "",
          _provider: "lrcmux"
        });
      }
    } catch (e) {}
  }

  return { isEnd: true, data };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) {
    return { rawLrc: String(musicItem._raw).trim() };
  }
  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();

  if (title && artist) {
    const lrc = await _fetchLrcMux({ artist, title });
    if (lrc) return { rawLrc: lrc };
  } else if (title) {
    const lrc = await _fetchLrcMux({ title });
    if (lrc) return { rawLrc: lrc };
  }

  // 2) Fallback: FollowLyrics HTML page (preserve newlines cleanly)
  if (musicItem.id && String(musicItem.id).indexOf("http") === 0) {
    try {
      const res = (await axios_1.default.get(musicItem.id, { headers: { "User-Agent": UA }, timeout: 6000 })).data;
      const $ = (0, cheerio_1.load)(res);
      const rawLrc = $("div#lyrics").text().trim();
      if (rawLrc) return { rawLrc };
    } catch (e) {}
  }

  return { rawLrc: "" };
}

module.exports = {
  platform: "LrcMux · 歌词网",
  version: "1.1.0",
  srcUrl: "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music/mf_geciwang.js",
  cacheControl: "no-store",
  supportedSearchType: ["lyric"],
  search,
  getLyric
};
