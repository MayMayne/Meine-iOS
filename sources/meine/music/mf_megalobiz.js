"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";
const LRCLIB_BASE = "https://lrclib.net/api";

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function rankRows(rows, query) {
  const qFold = foldVN(query);
  const qTokens = qFold.split(/\s+/).filter(t => t.length >= 2);
  if (!qTokens.length) return rows;
  const titleHint = qTokens.slice(0, Math.min(3, qTokens.length));
  return rows
    .map(r => {
      const tFold = foldVN(r.title || "");
      const aFold = foldVN(r.artist || "");
      const combined = (tFold + " " + aFold).trim();
      let score = r._raw && String(r._raw).indexOf("[0") >= 0 ? 25 : 0;
      if (tFold === qFold) score += 100;
      else if (tFold && qFold.indexOf(tFold) >= 0) score += 55;
      else if (tFold && tFold.indexOf(titleHint.join(" ")) >= 0) score += 45;
      let titleHits = 0;
      for (const tok of titleHint) {
        if (tFold.indexOf(tok) >= 0) { titleHits++; score += 20; }
      }
      for (const tok of qTokens) {
        if (combined.indexOf(tok) >= 0) score += 8;
      }
      if (/karaoke|piano cover|instrumental|beat\b/i.test(String(r.title || "")) && !/karaoke|piano|instrumental/i.test(query)) {
        score -= 25;
      }
      return { r, score, titleHits };
    })
    .filter(x => x.titleHits > 0 || x.score >= 24)
    .sort((a, b) => b.score - a.score)
    .map(x => x.r);
}

async function queryMegalobiz(q) {
  const queries = [q];
  const folded = foldVN(q);
  if (folded && folded !== q.toLowerCase()) queries.push(folded);
  const words = folded.split(/\s+/).filter(Boolean);
  if (words.length >= 4) queries.push(words.slice(0, 3).join(" "));

  const byId = {};
  const all = [];
  for (let i = 0; i < queries.length; i++) {
    try {
      const res = await axios.get(LRCLIB_BASE + "/search", {
        params: { q: queries[i] },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      const rows = Array.isArray(res.data) ? res.data : [];
      for (let j = 0; j < rows.length; j++) {
        const row = rows[j];
        if (!row || !row.id || byId[row.id] || (!row.syncedLyrics && !row.plainLyrics)) continue;
        byId[row.id] = true;
        all.push({
          id: "lrc_" + String(row.id),
          lrclibId: row.id,
          title: row.trackName || row.name || q,
          artist: row.artistName || "",
          duration: Math.round(Number(row.duration) || 0),
          _raw: String(row.syncedLyrics || row.plainLyrics || "")
        });
      }
      if (all.length >= 4) break;
    } catch (e) {}
  }

  if (!all.length) {
    try {
      const cx = await axios.get("https://api.lrc.cx/jsonapi", {
        params: { title: q },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      const arr = Array.isArray(cx.data) ? cx.data : [];
      for (let j = 0; j < arr.length; j++) {
        const r = arr[j];
        if (!r || (!r.lrc && !r.lrc_ttml)) continue;
        all.push({
          id: "cx_" + String(r.id || j),
          title: r.title || q,
          artist: r.artist || "",
          duration: r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0,
          _raw: String(r.lrc || r.lrc_ttml || "")
        });
      }
    } catch (e) {}
  }
  return rankRows(all, q);
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const rows = await queryMegalobiz(q);
  return { isEnd: true, data: rows.slice(0, 12) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && String(musicItem._raw).trim()) {
    return { rawLrc: String(musicItem._raw).trim() };
  }
  if (musicItem.lrclibId) {
    try {
      const res = await axios.get(LRCLIB_BASE + "/get/" + encodeURIComponent(String(musicItem.lrclibId)), {
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      if (res.data && (res.data.syncedLyrics || res.data.plainLyrics)) {
        return { rawLrc: String(res.data.syncedLyrics || res.data.plainLyrics).trim() };
      }
    } catch (e) {}
  }

  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const q = (title + " " + artist).trim();
  if (!q) return { rawLrc: "" };

  const rows = await queryMegalobiz(q);
  if (rows.length > 0 && rows[0]._raw) {
    return { rawLrc: String(rows[0]._raw).trim() };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "Megalobiz",
  version: "1.1.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
