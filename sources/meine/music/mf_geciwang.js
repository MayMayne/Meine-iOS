"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const axios_1 = require("axios");
const cheerio_1 = require("cheerio");

const UA = "Meine-iOS/5.28 (https://github.com/MayMayne/Meine-iOS)";
const LRCMUX_BASE = "https://api.lrcmux.dev";

function _fmtTime(ms) {
  const total = Math.max(0, Number(ms) || 0);
  const mins = Math.floor(total / 60000);
  const secs = Math.floor((total % 60000) / 1000);
  const cs = Math.floor((total % 1000) / 10);
  return String(mins).padStart(2, "0") + ":" + String(secs).padStart(2, "0") + "." + String(cs).padStart(2, "0");
}

function _jsonLinesToEnhancedLrc(data) {
  if (!data || !Array.isArray(data.lines) || !data.lines.length) return "";
  const out = [];
  for (let i = 0; i < data.lines.length; i++) {
    const line = data.lines[i];
    if (!line) continue;
    const text = String(line.text || "").trim();
    if (!text) continue;
    const start = line.start;
    if (start === undefined || start === null) { out.push(text); continue; }
    const tag = "[" + _fmtTime(start) + "]";
    if (Array.isArray(line.words) && line.words.length > 0) {
      let body = "";
      for (let w = 0; w < line.words.length; w++) {
        const wd = line.words[w];
        if (!wd) continue;
        const wt = String(wd.text || "");
        body += (wd.start !== undefined && wd.start !== null) ? ("<" + _fmtTime(wd.start) + ">" + wt) : wt;
      }
      out.push(tag + body.trimEnd());
    } else {
      out.push(tag + text);
    }
  }
  return out.join("\n").trim();
}

async function _fetchLrcMux(params) {
  try {
    const res = await axios_1.default.get(LRCMUX_BASE + "/get", {
      params: Object.assign({}, params, { format: "lrc" }),
      headers: { "User-Agent": UA },
      timeout: 7000
    });
    const text = typeof res.data === "string" ? res.data.trim() : "";
    if (text && (text.indexOf("[0") >= 0 || text.indexOf("\n") >= 0) && text.indexOf('"status":4') < 0) return text;
  } catch (e) {}
  try {
    const res = await axios_1.default.get(LRCMUX_BASE + "/get", {
      params: Object.assign({}, params, { format: "json" }),
      headers: { "User-Agent": UA },
      timeout: 7000
    });
    const obj = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const lrc = _jsonLinesToEnhancedLrc(obj);
    if (lrc) return lrc;
  } catch (e) {}
  return "";
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const data = [];
  // 1) Primary: LrcMux canonical lookup via Deezer / iTunes (supports EN/VN/JP/KR/CN word-synced lyrics)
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

  // 2) Fallback: original FollowLyrics (歌词网) for Chinese catalog coverage
  try {
    const result = (await axios_1.default.get("https://zh.followlyrics.com/search", {
      params: { name: q, type: "song" },
      headers: { "User-Agent": UA },
      timeout: 5500
    })).data;
    const $ = (0, cheerio_1.load)(result);
    const items = $(".table.table-striped > tbody").children("tr");
    items.each((index, el) => {
      const tds = $(el).children();
      const title = $(tds.get(0)).text().trim();
      const artist = $(tds.get(1)).text().trim();
      const album = $(tds.get(2)).text().trim();
      const id = $(tds.get(3)).children("a").attr("href");
      if (title && id) {
        data.push({ title, artist, album, id, _provider: "geciwang" });
      }
    });
  } catch (e) {}

  return { isEnd: true, data };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const duration = Number(musicItem.duration) || 0;
  const isrc = String(musicItem.isrc || "").trim();

  // 1) Try LrcMux word-synced lyrics first (with duration, then relaxed without duration)
  if (title && artist) {
    const p = { artist, title };
    if (duration > 10) p.duration = Math.round(duration);
    let lrc = await _fetchLrcMux(p);
    if (!lrc && duration > 10) {
      lrc = await _fetchLrcMux({ artist, title });
    }
    if (lrc) return { rawLrc: lrc };
  }
  if (isrc) {
    const lrc = await _fetchLrcMux({ isrc });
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
