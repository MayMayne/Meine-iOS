"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.28 (https://github.com/MayMayne/Meine-iOS)";
const MEGALOBIZ_BASE = "https://api.megalobiz.com/api/public/v1";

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
  // First 2-3 words of query are typically the song title in Meine (`title artist`)
  const titleHint = qTokens.slice(0, Math.min(3, qTokens.length));
  return rows
    .map(r => {
      const tFold = foldVN(r.title || "");
      const aFold = foldVN(r.artist || "");
      const combined = (tFold + " " + aFold).trim();
      let score = 0;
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
  // Also try first 3 words (title-focused) if query is long (e.g. "Lạc Trôi Sơn Tùng M-TP")
  const words = folded.split(/\s+/).filter(Boolean);
  if (words.length >= 4) queries.push(words.slice(0, 3).join(" "));

  const byId = {};
  const all = [];
  for (let i = 0; i < queries.length; i++) {
    try {
      const res = await axios.get(MEGALOBIZ_BASE + "/search", {
        params: { q: queries[i], limit: 10 },
        headers: { "User-Agent": UA },
        timeout: 6500
      });
      const obj = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      const rows = (obj && Array.isArray(obj.results)) ? obj.results : [];
      for (let j = 0; j < rows.length; j++) {
        const row = rows[j];
        if (!row || !row.id || byId[row.id]) continue;
        byId[row.id] = true;
        all.push(row);
      }
      const rankedNow = rankRows(all, q);
      if (rankedNow.length > 0 && i >= 0) {
        // Stop early if we already have a strong title match
        const topFold = foldVN(rankedNow[0].title || "");
        const firstTwo = words.slice(0, Math.min(2, words.length)).join(" ");
        if (firstTwo && topFold.indexOf(firstTwo) >= 0) return rankedNow;
      }
    } catch (e) {}
  }
  return rankRows(all, q);
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const rows = await queryMegalobiz(q);
  const data = rows.map(function (r) {
    return {
      id: String(r.id),
      title: String(r.title || q),
      artist: String(r.artist || ""),
      duration: Number(r.duration) || 0,
      lrcUrl: r.lrc_url ? String(r.lrc_url) : (MEGALOBIZ_BASE + "/lrc/" + String(r.id) + "?format=lrc"),
      pageUrl: r.url ? String(r.url) : ""
    };
  });
  return { isEnd: true, data: data };
}

async function fetchLrcById(id, explicitUrl) {
  const target = explicitUrl || (MEGALOBIZ_BASE + "/lrc/" + encodeURIComponent(String(id)) + "?format=lrc");
  try {
    const res = await axios.get(target, {
      headers: { "User-Agent": UA },
      timeout: 8000
    });
    if (typeof res.data === "string" && res.data.trim().length > 10) {
      return res.data.trim();
    }
    if (res.data && typeof res.data === "object") {
      const txt = res.data.lrc || res.data.lyrics || "";
      if (txt) return String(txt).trim();
    }
  } catch (e) {}
  return "";
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };

  if (musicItem.lrcUrl || (/^\d+$/.test(String(musicItem.id || "")))) {
    const direct = await fetchLrcById(musicItem.id, musicItem.lrcUrl);
    if (direct) return { rawLrc: direct };
  }

  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const q = (title + " " + artist).trim();
  if (!q) return { rawLrc: "" };

  const rows = await queryMegalobiz(q);
  if (rows.length > 0) {
    const best = rows[0];
    const lrc = await fetchLrcById(best.id, best.lrc_url);
    if (lrc) return { rawLrc: lrc };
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
