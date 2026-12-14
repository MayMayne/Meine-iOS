"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const axios_1 = require("axios");
const cheerio_1 = require("cheerio");

const UA = "Meine-iOS/5.28 (https://github.com/MayMayne/Meine-iOS)";
const MEGALOBIZ_BASE = "https://api.megalobiz.com/api/public/v1";

function _foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function _rankRows(rows, query) {
  const qFold = _foldVN(query);
  const qTokens = qFold.split(/\s+/).filter(t => t.length >= 2);
  if (!qTokens.length) return rows;
  const titleHint = qTokens.slice(0, Math.min(3, qTokens.length));
  return rows
    .map(r => {
      const tFold = _foldVN(r.title || "");
      const aFold = _foldVN(r.artist || "");
      const combined = (tFold + " " + aFold).trim();
      let score = 0;
      if (tFold === qFold) score += 100;
      else if (tFold && qFold.indexOf(tFold) >= 0) score += 55;
      else if (tFold && tFold.indexOf(titleHint.join(" ")) >= 0) score += 45;
      let titleHits = 0;
      for (const tok of titleHint) { if (tFold.indexOf(tok) >= 0) { titleHits++; score += 20; } }
      for (const tok of qTokens) { if (combined.indexOf(tok) >= 0) score += 8; }
      if (/karaoke|piano cover|instrumental|beat\b/i.test(String(r.title || "")) && !/karaoke|piano|instrumental/i.test(query)) score -= 25;
      return { r, score, titleHits };
    })
    .filter(x => x.titleHits > 0 || x.score >= 24)
    .sort((a, b) => b.score - a.score)
    .map(x => x.r);
}

async function _queryMegalobiz(q) {
  const queries = [q];
  const folded = _foldVN(q);
  if (folded && folded !== q.toLowerCase()) queries.push(folded);
  const words = folded.split(/\s+/).filter(Boolean);
  if (words.length >= 4) queries.push(words.slice(0, 3).join(" "));
  const byId = {}, all = [];
  for (let i = 0; i < queries.length; i++) {
    try {
      const res = await axios_1.default.get(MEGALOBIZ_BASE + "/search", {
        params: { q: queries[i], limit: 10 },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      const obj = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      const rows = (obj && Array.isArray(obj.results)) ? obj.results : [];
      for (let j = 0; j < rows.length; j++) {
        const row = rows[j];
        if (!row || !row.id || byId[row.id]) continue;
        byId[row.id] = true;
        all.push(row);
      }
      const rankedNow = _rankRows(all, q);
      if (rankedNow.length > 0) {
        const topFold = _foldVN(rankedNow[0].title || "");
        const firstTwo = words.slice(0, Math.min(2, words.length)).join(" ");
        if (firstTwo && topFold.indexOf(firstTwo) >= 0) return rankedNow;
      }
    } catch (e) {}
  }
  return _rankRows(all, q);
}

async function _fetchMegalobizLrc(id, explicitUrl) {
  const target = explicitUrl || (MEGALOBIZ_BASE + "/lrc/" + encodeURIComponent(String(id)) + "?format=lrc");
  try {
    const res = await axios_1.default.get(target, { headers: { "User-Agent": UA }, timeout: 7000 });
    if (typeof res.data === "string" && res.data.trim().length > 10) return res.data.trim();
    if (res.data && typeof res.data === "object") {
      const txt = res.data.lrc || res.data.lyrics || "";
      if (txt) return String(txt).trim();
    }
  } catch (e) {}
  return "";
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const data = [];
  const rows = await _queryMegalobiz(q);
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
    data.push({
      id: "megalobiz:" + String(r.id),
      megalobizId: String(r.id),
      lrcUrl: r.lrc_url ? String(r.lrc_url) : (MEGALOBIZ_BASE + "/lrc/" + String(r.id) + "?format=lrc"),
      title: String(r.title || q),
      artist: String(r.artist || ""),
      duration: Number(r.duration) || 0,
      _provider: "megalobiz"
    });
  }

  // Fallback: original GeciQianXun (so.lrcgc.com)
  try {
    const result = (await axios_1.default.get("https://so.lrcgc.com/", {
      params: { q: q },
      headers: { "User-Agent": UA },
      timeout: 5500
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

  return { isEnd: true, data };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };

  if (musicItem.lrcUrl || musicItem.megalobizId) {
    const lrc = await _fetchMegalobizLrc(musicItem.megalobizId, musicItem.lrcUrl);
    if (lrc) return { rawLrc: lrc };
  }

  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const q = (title + " " + artist).trim();
  if (q) {
    let rows = await _queryMegalobiz(q);
    if (!rows.length && title && artist) rows = await _queryMegalobiz(title);
    if (rows.length > 0) {
      const lrc = await _fetchMegalobizLrc(rows[0].id, rows[0].lrc_url);
      if (lrc) return { rawLrc: lrc };
    }
  }

  if (musicItem.id && String(musicItem.id).indexOf("http") === 0) {
    try {
      const res = (await axios_1.default.get(musicItem.id, { headers: { "User-Agent": UA }, timeout: 6000 })).data;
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
        timeout: 6000
      });
      const list = Array.isArray(res.data) ? res.data : [];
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
