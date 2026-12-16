"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.56 (https://github.com/MayMayne/Meine-iOS)";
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

function hasRealLyricLines(raw) {
  const txt = String(raw || "").trim();
  if (txt.length < 60) return false;
  if (txt.indexOf("<tt") >= 0 && txt.indexOf("<p") >= 0) {
    const pMatches = txt.match(/<p\b/gi);
    return !!(pMatches && pMatches.length >= 3);
  }
  const lines = txt.split(/\r?\n/);
  let real = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || /^\[(?:ti|ar|al|by|offset|kana|total|language):/i.test(line)) continue;
    const stripped = line.replace(/^\[[0-9:.\-]+\]\s*/, "").trim();
    if (!stripped) continue;
    if (/^(?:作词|作曲|编曲|制作|混音|母带|录音|和声|出品|发行|Lyrics?\s*by|Composed?\s*by|Produced?\s*by|Arranged?\s*by)\s*[:：]/i.test(stripped)) {
      continue;
    }
    real++;
    if (real >= 3) return true;
  }
  return false;
}

function xmlEscape(s) {
  return String(s || "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function fmtMs(ms) {
  const totalSec = Math.max(0, Number(ms) || 0) / 1000;
  const mins = Math.floor(totalSec / 60);
  const secs = (totalSec - mins * 60).toFixed(3);
  return (mins < 10 ? "0" + mins : String(mins)) + ":" + (Number(secs) < 10 ? "0" + secs : secs);
}

function convertPaxsenixToTTML(payload) {
  let root = payload;
  if (typeof root === "string") {
    try { root = JSON.parse(root); } catch (e) { return ""; }
  }
  if (!root) return "";
  if (root.ttml && hasRealLyricLines(root.ttml)) return String(root.ttml);
  if (root.ttmlContent && hasRealLyricLines(root.ttmlContent)) return String(root.ttmlContent);
  const arr = Array.isArray(root) ? root : (Array.isArray(root.content) ? root.content : null);
  if (!arr || arr.length < 3) return "";
  const typeStr = String((root && root.type) || "").toLowerCase();
  if (typeStr === "none" || typeStr === "static" || typeStr === "plain") return "";

  const pTags = [];
  let nonZero = 0;
  for (let i = 0; i < arr.length; i++) {
    const row = arr[i];
    if (!row) continue;
    const bMs = Number(row.timestamp) || 0;
    const eMs = Number(row.endtime) || (bMs + 2500);
    if (bMs > 50) nonZero++;
    const agent = row.oppositeTurn ? "v2" : "v1";
    if (Array.isArray(row.text) && row.text.length > 0) {
      const spans = [];
      for (let j = 0; j < row.text.length; j++) {
        const syl = row.text[j];
        if (!syl || !syl.text) continue;
        const sb = Number(syl.timestamp) || bMs;
        const se = Number(syl.endtime) || eMs;
        const spaceSuffix = (!syl.part && j < row.text.length - 1) ? " " : "";
        spans.push('<span begin="' + fmtMs(sb) + '" end="' + fmtMs(se) + '">' + xmlEscape(syl.text) + "</span>" + spaceSuffix);
      }
      if (spans.length > 0) {
        pTags.push('<p begin="' + fmtMs(bMs) + '" end="' + fmtMs(eMs) + '" ttm:agent="' + agent + '">' + spans.join("") + "</p>");
      }
    } else if (typeof row.text === "string" && row.text.trim()) {
      pTags.push('<p begin="' + fmtMs(bMs) + '" end="' + fmtMs(eMs) + '" ttm:agent="' + agent + '">' + xmlEscape(row.text.trim()) + "</p>");
    }
  }
  if (nonZero < 2 || pTags.length < 3) return "";
  return '<?xml version="1.0" encoding="UTF-8"?><tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>' + pTags.join("") + "</div></body></tt>";
}

async function fetchPaxsenixFallback(title, artist, duration) {
  if (!title) return "";
  const term = (title + (artist ? " " + artist : "")).trim();
  const countries = /[àáảãạăắằẳẵặâấầẩẫậèéẻẽẹêếềểễệìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵđ]/i.test(term) ? ["vn", ""] : [""];
  let bestId = "";
  let bestScore = -999;
  for (let c = 0; c < countries.length; c++) {
    try {
      const params = { term: term, media: "music", entity: "song", limit: 8 };
      if (countries[c]) params.country = countries[c];
      const sr = await axios.get("https://itunes.apple.com/search", { params: params, headers: { "User-Agent": UA }, timeout: 4500 });
      const sd = typeof sr.data === "string" ? JSON.parse(sr.data) : sr.data;
      const list = (sd && Array.isArray(sd.results)) ? sd.results : [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.trackId || !it.trackName) continue;
        if (artist && !artistMatches(artist, it.artistName || "")) continue;
        const sc = scoreCandidate({ title: it.trackName, artist: it.artistName || "", duration: it.trackTimeMillis, lrc_ttml: "<tt><body><div><p>1</p><p>2</p><p>3</p></div></body></tt>________________________________" }, title, artist, duration);
        if (sc > bestScore) {
          bestScore = sc;
          bestId = String(it.trackId);
        }
      }
      if (bestId) break;
    } catch (e) {}
  }
  if (!bestId || bestScore < 40) return "";
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const pr = await axios.get("https://lyrics.paxsenix.org/apple-music/lyrics", {
        params: { id: bestId },
        headers: { "User-Agent": UA },
        timeout: 4500,
        validateStatus: function () { return true; }
      });
      if (pr.status === 503 || pr.status === 429) {
        if (attempt === 0) {
          await new Promise(function (r) { setTimeout(r, 450); });
          continue;
        }
        return "";
      }
      if (pr.status >= 200 && pr.status < 300 && pr.data) {
        const ttml = convertPaxsenixToTTML(pr.data);
        if (hasRealLyricLines(ttml)) return ttml;
      }
      break;
    } catch (e) {}
  }
  return "";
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
      timeout: 5500
    });
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(list) ? list : [];
  } catch (e) {
    return [];
  }
}

function artistMatches(targetArtist, candidateArtist) {
  const cleanTarget = String(targetArtist || "").replace(/\b(feat|ft|prod)\b.*$/i, "");
  const t = foldVN(cleanTarget);
  const c = foldVN(candidateArtist || "");
  if (!t) return true;
  if (!c) return false;
  if (c.indexOf(t) >= 0 || t.indexOf(c) >= 0) return true;
  const tTokens = t.split(/\s+/).filter(function (w) { return w.length >= 2; });
  const cTokens = c.split(/\s+/);
  return tTokens.length > 0 && tTokens.every(function (tok) { return cTokens.indexOf(tok) >= 0; });
}

function scoreCandidate(row, targetTitle, targetArtist, targetDuration) {
  if (!row) return -999;
  if (targetArtist && !artistMatches(targetArtist, row.artist || "")) return -999;
  const hasTTML = row.lrc_ttml && hasRealLyricLines(row.lrc_ttml);
  const hasLRC = row.lrc && hasRealLyricLines(row.lrc);
  if (!hasTTML && !hasLRC) return -999;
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
  if (hasTTML) score += 35;
  else if (hasLRC) score += 18;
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
    .filter(function (r) { return r && scoreCandidate(r, pair.title, pair.artist, 0) > -100; })
    .sort(function (a, b) {
      return scoreCandidate(b, pair.title, pair.artist, 0) - scoreCandidate(a, pair.title, pair.artist, 0);
    });
  const seen = {};
  const out = [];
  for (let i = 0; i < rows.length; i++) {
    const r = rows[i];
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
      _ttml: (r.lrc_ttml && hasRealLyricLines(r.lrc_ttml)) ? String(r.lrc_ttml) : "",
      _lrc: (r.lrc && hasRealLyricLines(r.lrc)) ? String(r.lrc) : ""
    });
  }
  if (!out.length) {
    const paxTtml = await fetchPaxsenixFallback(pair.title, pair.artist, 0);
    if (paxTtml) {
      out.push({
        id: "pax_ttml_0",
        title: pair.title,
        artist: pair.artist,
        album: "Apple Music TTML",
        duration: 0,
        _ttml: paxTtml,
        _lrc: ""
      });
    }
  }
  return { isEnd: true, data: out.slice(0, 12) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._ttml && hasRealLyricLines(musicItem._ttml)) {
    return { rawLrc: String(musicItem._ttml) };
  }
  if (musicItem._lrc && hasRealLyricLines(musicItem._lrc)) {
    return { rawLrc: String(musicItem._lrc) };
  }

  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  if (!title) return { rawLrc: "" };

  const rows = await queryLrcCxJson(title, artist);
  if (rows.length > 0) {
    const ranked = rows
      .filter(function (r) { return r && scoreCandidate(r, title, artist, duration) > -100; })
      .sort(function (a, b) {
        return scoreCandidate(b, title, artist, duration) - scoreCandidate(a, title, artist, duration);
      });
    if (ranked.length > 0) {
      const best = ranked[0];
      const payload = (best.lrc_ttml && hasRealLyricLines(best.lrc_ttml))
        ? String(best.lrc_ttml)
        : String(best.lrc || "");
      if (hasRealLyricLines(payload)) return { rawLrc: payload.trim() };
    }
  }

  const pax = await fetchPaxsenixFallback(title, artist, duration);
  if (pax) return { rawLrc: pax };

  return { rawLrc: "" };
}

module.exports = {
  platform: "LrcApi · Apple Syllable TTML",
  version: "1.1.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
