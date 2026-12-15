"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";
const LRCCX_BASE = "https://api.lrc.cx";

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[\)\]]/gi, "")
    .trim();
}

function parseQueryPair(rawQuery) {
  const q = cleanNoise(rawQuery);
  const dash = q.split(/\s+[-–—]\s+/);
  if (dash.length >= 2) {
    return { title: dash[0].trim(), artist: dash.slice(1).join(" ").trim() };
  }
  return { title: q, artist: "" };
}

async function queryLrcCxJson(title, artist) {
  const params = {};
  if (title) params.title = cleanNoise(title);
  if (artist) params.artist = String(artist).trim();
  if (!params.title) return [];
  try {
    const res = await axios.get(LRCCX_BASE + "/jsonapi", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 6500
    });
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(list) ? list : [];
  } catch (e) {
    return [];
  }
}

function scoreCandidate(row, targetTitle, targetArtist, targetDuration) {
  if (!row) return -999;
  const tFold = foldVN(row.title || "");
  const aFold = foldVN(row.artist || "");
  const wantT = foldVN(targetTitle || "");
  const wantA = foldVN(targetArtist || "");
  let score = 0;
  if (wantT && tFold === wantT) score += 80;
  else if (wantT && (tFold.indexOf(wantT) >= 0 || wantT.indexOf(tFold) >= 0)) score += 48;
  if (wantA && aFold) {
    const firstA = wantA.split(" ")[0];
    if (aFold.indexOf(wantA) >= 0 || wantA.indexOf(aFold) >= 0) score += 40;
    else if (firstA.length >= 2 && aFold.indexOf(firstA) >= 0) score += 20;
  }
  if (row.lrc_ttml && String(row.lrc_ttml).indexOf("<tt") >= 0) score += 35;
  else if (row.lrc && String(row.lrc).indexOf("[0") >= 0) score += 18;
  const durSec = row.duration ? (Number(row.duration) > 1000 ? Number(row.duration) / 1000 : Number(row.duration)) : 0;
  if (targetDuration > 10 && durSec > 10) {
    const diff = Math.abs(durSec - targetDuration);
    if (diff <= 4) score += 25;
    else if (diff <= 12) score += 10;
    else if (diff > 35) score -= 45;
  }
  return score;
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const pair = parseQueryPair(q);
  let rows = await queryLrcCxJson(pair.title, pair.artist);
  if (!rows.length && pair.artist) {
    rows = await queryLrcCxJson(q, "");
  }
  rows = rows
    .filter(function (r) { return r && (r.lrc_ttml || r.lrc); })
    .sort(function (a, b) {
      return scoreCandidate(b, pair.title, pair.artist, 0) - scoreCandidate(a, pair.title, pair.artist, 0);
    });
  const seen = {};
  const out = [];
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
    if (!r || (!r.lrc_ttml && !r.lrc)) continue;
    const title = String(r.title || pair.title);
    const artist = String(r.artist || pair.artist || "");
    const key = (title + "|" + artist + "|" + String(r.album || "")).toLowerCase();
    if (seen[key]) continue;
    seen[key] = true;
    const dur = r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0;
    out.push({
      id: "lrccx_" + String(r.id || i),
      title: title,
      artist: artist,
      album: String(r.album || ""),
      duration: dur,
      artwork: String(r.cover || ""),
      _ttml: r.lrc_ttml ? String(r.lrc_ttml) : "",
      _lrc: r.lrc ? String(r.lrc) : ""
    });
  }
  return { isEnd: true, data: out.slice(0, 12) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._ttml && String(musicItem._ttml).indexOf("<tt") >= 0) {
    return { rawLrc: String(musicItem._ttml) };
  }
  if (musicItem._lrc && String(musicItem._lrc).length > 12) {
    return { rawLrc: String(musicItem._lrc) };
  }

  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  if (!title) return { rawLrc: "" };

  let rows = await queryLrcCxJson(title, artist);
  if (!rows.length && artist) {
    rows = await queryLrcCxJson(title, "");
  }
  if (rows.length > 0) {
    const ranked = rows
      .filter(function (r) { return r && (r.lrc_ttml || r.lrc); })
      .sort(function (a, b) {
        return scoreCandidate(b, title, artist, duration) - scoreCandidate(a, title, artist, duration);
      });
    if (ranked.length > 0) {
      const best = ranked[0];
      const payload = (best.lrc_ttml && String(best.lrc_ttml).indexOf("<tt") >= 0)
        ? String(best.lrc_ttml)
        : String(best.lrc || "");
      if (payload.trim()) return { rawLrc: payload.trim() };
    }
  }

  try {
    const plainRes = await axios.get(LRCCX_BASE + "/lyrics", {
      params: artist ? { title: title, artist: artist } : { title: title },
      headers: { "User-Agent": UA },
      timeout: 5500
    });
    if (typeof plainRes.data === "string" && plainRes.data.trim().length > 15) {
      return { rawLrc: plainRes.data.trim() };
    }
  } catch (e) {}

  return { rawLrc: "" };
}

module.exports = {
  platform: "LrcApi · Apple Syllable TTML",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
