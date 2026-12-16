"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const axios_1 = require("axios");
const cheerio_1 = require("cheerio");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";

function _foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff]+/g, " ")
    .trim();
}

async function _queryLiveCatalog(q) {
  const out = [];
  try {
    const res = await axios_1.default.get("https://api.lrc.cx/jsonapi", {
      params: { title: q },
      headers: { "User-Agent": UA },
      timeout: 5500
    });
    const rows = Array.isArray(res.data) ? res.data : [];
    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      if (!r || (!r.lrc_ttml && !r.lrc)) continue;
      out.push({
        id: "cx:" + String(r.id || i),
        title: String(r.title || q),
        artist: String(r.artist || ""),
        duration: r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0,
        _raw: String(r.lrc_ttml || r.lrc || ""),
        _provider: "lrccx"
      });
    }
  } catch (e) {}

  if (out.length < 4) {
    try {
      const res = await axios_1.default.get("https://lrclib.net/api/search", {
        params: { q: q },
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const rows = Array.isArray(res.data) ? res.data : [];
      for (let i = 0; i < rows.length; i++) {
        const r = rows[i];
        if (!r || (!r.syncedLyrics && !r.plainLyrics)) continue;
        out.push({
          id: "lrclib:" + String(r.id || i),
          title: String(r.trackName || r.name || q),
          artist: String(r.artistName || ""),
          duration: Math.round(Number(r.duration) || 0),
          _raw: String(r.syncedLyrics || r.plainLyrics || ""),
          _provider: "lrclib"
        });
      }
    } catch (e) {}
  }
  return out;
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const data = await _queryLiveCatalog(q);

  // Fallback: original GeciQianXun (so.lrcgc.com)
  if (data.length === 0) {
    try {
      const result = (await axios_1.default.get("https://so.lrcgc.com/", {
        params: { q: q },
        headers: { "User-Agent": UA },
        timeout: 5000
      })).data;
      const $ = (0, cheerio_1.load)(result);
      const results = $(".resultWrap").children();
      if (results.first().prop("tagName") === "DL") {
        const title = results.first().find("dt > a");
        const desc = results.first().find("dd > small");
        const descText = desc.text().replace(/[\s|\n]/g, "").split(/[歌手：|专辑:]/).filter(it => it.trim() !== "");
        const href = title.attr("href");
        if (href) {
          data.push({
            title: title.text(),
            id: href,
            artist: descText ? descText[0] : "",
            album: descText ? descText[1] : "",
            _provider: "geciqianxun"
          });
        }
      }
    } catch (e) {}
  }

  return { isEnd: true, data: data.slice(0, 12) };
}

function _artistMatches(targetArtist, candidateArtist) {
  const cleanTarget = String(targetArtist || "").replace(/\b(feat|ft|prod)\b.*$/i, "");
  const t = _foldVN(cleanTarget);
  const c = _foldVN(candidateArtist || "");
  if (!t) return true;
  if (!c) return false;
  if (c.indexOf(t) >= 0 || t.indexOf(c) >= 0) return true;
  const tTokens = t.split(/\s+/).filter(w => w.length >= 2);
  const cTokens = c.split(/\s+/);
  return tTokens.length > 0 && tTokens.every(tok => cTokens.includes(tok));
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) {
    return { rawLrc: String(musicItem._raw).trim() };
  }

  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const q = (title + " " + artist).trim();
  if (q) {
    let rows = (await _queryLiveCatalog(q)).filter(r => r && _artistMatches(artist, r.artist));
    if (!rows.length && title && artist) {
      rows = (await _queryLiveCatalog(title)).filter(r => r && _artistMatches(artist, r.artist));
    }
    if (rows.length > 0 && rows[0]._raw) {
      return { rawLrc: String(rows[0]._raw).trim() };
    }
  }

  if (musicItem.id && String(musicItem.id).indexOf("http") === 0) {
    try {
      const res = (await axios_1.default.get(musicItem.id, { headers: { "User-Agent": UA }, timeout: 5500 })).data;
      const $ = (0, cheerio_1.load)(res);
      const rawLrc = $("p#J_lyric").text().trim();
      if (rawLrc) return { rawLrc };
    } catch (e) {}
  }

  if (title) {
    try {
      const res = await axios_1.default.get("https://lrclib.net/api/search", {
        params: artist ? { track_name: title, artist_name: artist } : { q: title },
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const list = Array.isArray(res.data) ? res.data.filter(it => it && _artistMatches(artist, it.artistName || it.artist)) : [];
      for (const it of list) {
        const lrc = (it && (it.syncedLyrics || it.plainLyrics)) ? String(it.syncedLyrics || it.plainLyrics).trim() : "";
        if (lrc) return { rawLrc: lrc };
      }
    } catch (e) {}
  }

  return { rawLrc: "" };
}

module.exports = {
  platform: "Megalobiz · 歌词千寻",
  version: "1.1.0",
  srcUrl: "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music/mf_geciqianxun.js",
  cacheControl: "no-store",
  supportedSearchType: ["lyric"],
  search,
  getLyric
};
