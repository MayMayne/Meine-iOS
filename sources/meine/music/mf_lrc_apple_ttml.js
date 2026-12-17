"use strict";
const axios = require("axios");

const UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";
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
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyrics?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "")
    .replace(/\s+-\s+topic$/i, "")
    .replace(/\s+/g, " ")
    .trim();
}

function splitTitleArtist(raw) {
  const q = cleanNoise(raw);
  const parts = q.split(/\s+[-–—|]\s+/);
  if (parts.length >= 2) {
    return { title: parts[0].trim(), artist: parts.slice(1).join(" ").trim(), explicit: true };
  }
  return { title: q, artist: "", explicit: false };
}

function tokensMatch(q, title, artist) {
  const comb = foldVN(title + " " + artist);
  const toks = foldVN(q).split(/\s+/).filter(function (w) { return w.length >= 2; });
  if (!toks.length) return comb.indexOf(foldVN(q)) >= 0;
  let hit = 0;
  for (let i = 0; i < toks.length; i++) if (comb.indexOf(toks[i]) >= 0) hit++;
  return hit >= Math.ceil(toks.length * 0.5);
}

async function resolveQueryPair(raw) {
  const sp = splitTitleArtist(raw);
  if (sp.explicit) return { title: sp.title, artist: sp.artist, duration: 0 };
  try {
    const r = await axios.get("https://api.deezer.com/search", {
      params: { q: sp.title, limit: 3 },
      headers: { "User-Agent": UA },
      timeout: 3500,
      validateStatus: function () { return true; }
    });
    const list = (r.status === 200 && r.data && Array.isArray(r.data.data)) ? r.data.data : [];
    for (let i = 0; i < list.length; i++) {
      const it = list[i];
      if (!it || !it.title) continue;
      const art = (it.artist && it.artist.name) || "";
      if (tokensMatch(sp.title, it.title, art)) {
        return { title: String(it.title), artist: String(art), duration: Number(it.duration) || 0 };
      }
    }
  } catch (e) {}
  const w = sp.title.split(/\s+/);
  if (w.length === 2) return { title: w[0], artist: w[1], duration: 0 };
  if (w.length >= 3) {
    const mid = Math.floor(w.length / 2);
    return { title: w.slice(0, mid).join(" "), artist: w.slice(mid).join(" "), duration: 0 };
  }
  return { title: sp.title, artist: "", duration: 0 };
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
    if (/^(?:作词|作曲|编曲|制作|混音|母带|录音|和声|出品|发行|Lyrics?\s*by|Composed?\s*by|Produced?\s*by|Arranged?\s*by)\s*[:：]/i.test(stripped)) continue;
    real++;
    if (real >= 3) return true;
  }
  return false;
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

async function queryLrcCxJson(title, artist) {
  const params = {};
  if (title) params.title = cleanNoise(title);
  if (artist) params.artist = String(artist).trim();
  if (!params.title) return [];
  try {
    const res = await axios.get(LRCCX_BASE + "/jsonapi", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 5000,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return [];
    const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    return Array.isArray(list) ? list : [];
  } catch (e) { return []; }
}

function xmlEscape(s) {
  return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function fmtMs(ms) {
  const totalSec = Math.max(0, Number(ms) || 0) / 1000;
  const mins = Math.floor(totalSec / 60);
  const secs = (totalSec - mins * 60).toFixed(3);
  return (mins < 10 ? "0" + mins : String(mins)) + ":" + (Number(secs) < 10 ? "0" + secs : secs);
}

function convertPaxsenixToTTML(payload) {
  let root = payload;
  if (typeof root === "string") { try { root = JSON.parse(root); } catch (e) { return ""; } }
  if (!root) return "";
  if (root.ttml && hasRealLyricLines(root.ttml)) return String(root.ttml);
  if (root.ttmlContent && hasRealLyricLines(root.ttmlContent)) return String(root.ttmlContent);
  const arr = Array.isArray(root) ? root : (Array.isArray(root.content) ? root.content : null);
  if (!arr || arr.length < 3) return "";
  const typeStr = String(root.type || "").toLowerCase();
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
        const spaceSuffix = (!syl.part && j < row.text.length - 1) ? " " : "";
        spans.push('<span begin="' + fmtMs(Number(syl.timestamp) || bMs) + '" end="' + fmtMs(Number(syl.endtime) || eMs) + '">' + xmlEscape(syl.text) + "</span>" + spaceSuffix);
      }
      if (spans.length > 0) pTags.push('<p begin="' + fmtMs(bMs) + '" end="' + fmtMs(eMs) + '" ttm:agent="' + agent + '">' + spans.join("") + "</p>");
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
  const countries = ["vn", "us"];
  let bestId = "";
  let bestScore = -999;
  for (let c = 0; c < countries.length && !bestId; c++) {
    try {
      const sr = await axios.get("https://itunes.apple.com/search", {
        params: { term: term, media: "music", entity: "song", limit: 6, country: countries[c] },
        headers: { "User-Agent": UA },
        timeout: 4000
      });
      const sd = typeof sr.data === "string" ? JSON.parse(sr.data) : sr.data;
      const list = (sd && Array.isArray(sd.results)) ? sd.results : [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.trackId || !it.trackName) continue;
        const sc = scoreCandidate({ title: it.trackName, artist: it.artistName || "", duration: it.trackTimeMillis, lrc_ttml: "<tt><body><div><p>1</p><p>2</p><p>3</p></div></body></tt>________________________________" }, title, artist, duration);
        if (sc > bestScore) { bestScore = sc; bestId = String(it.trackId); }
      }
    } catch (e) {}
  }
  if (!bestId || bestScore < 40) return "";
  try {
    const pr = await axios.get("https://lyrics.paxsenix.org/apple-music/lyrics", {
      params: { id: bestId },
      headers: { "User-Agent": UA },
      timeout: 4000,
      validateStatus: function () { return true; }
    });
    if (pr.status >= 200 && pr.status < 300 && pr.data) {
      const ttml = convertPaxsenixToTTML(pr.data);
      if (hasRealLyricLines(ttml)) return ttml;
    }
  } catch (e) {}
  return "";
}

function rankAndMap(rawRows, title, artist, duration) {
  const scored = rawRows
    .map(function (r) { return { r: r, sc: scoreCandidate(r, title, artist, duration) }; })
    .filter(function (x) { return x.sc > -100; })
    .sort(function (a, b) { return b.sc - a.sc; });
  const seen = {};
  const out = [];
  for (let i = 0; i < scored.length; i++) {
    const r = scored[i].r;
    const t = String(r.title || title);
    const a = String(r.artist || artist || "");
    const dur = r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0;
    const key = (t + "|" + a + "|" + String(r.album || "") + "|" + dur).toLowerCase();
    if (seen[key]) continue;
    seen[key] = true;
    out.push({
      id: "lrccx_" + String(r.id || i),
      title: t,
      artist: a,
      album: String(r.album || ""),
      duration: dur,
      artwork: String(r.cover || ""),
      _ttml: (r.lrc_ttml && hasRealLyricLines(r.lrc_ttml)) ? String(r.lrc_ttml) : "",
      _lrc: (r.lrc && hasRealLyricLines(r.lrc)) ? String(r.lrc) : ""
    });
  }
  return out;
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const pair = await resolveQueryPair(q);
  let rows = await queryLrcCxJson(pair.title, pair.artist);
  let out = rankAndMap(rows, pair.title, pair.artist, pair.duration);
  if (!out.length && pair.artist) {
    rows = await queryLrcCxJson(pair.title, "");
    out = rankAndMap(rows, pair.title, pair.artist, pair.duration);
  }
  if (!out.length && pair.title !== q) {
    rows = await queryLrcCxJson(q, "");
    out = rankAndMap(rows, q, "", 0);
  }
  if (!out.length) {
    const paxTtml = await fetchPaxsenixFallback(pair.title, pair.artist, pair.duration);
    if (paxTtml) {
      out.push({
        id: "pax_ttml_0",
        title: pair.title,
        artist: pair.artist,
        album: "Apple Music TTML",
        duration: pair.duration,
        _ttml: paxTtml,
        _lrc: ""
      });
    }
  }
  return { isEnd: true, data: out.slice(0, 8) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._ttml && hasRealLyricLines(musicItem._ttml)) return { rawLrc: String(musicItem._ttml) };
  if (musicItem._lrc && hasRealLyricLines(musicItem._lrc)) return { rawLrc: String(musicItem._lrc) };

  let title = cleanNoise(musicItem.title || musicItem.name || "");
  let artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  if (!artist && title) {
    const sp = splitTitleArtist(title);
    title = sp.title;
    artist = sp.artist;
  }
  if (!title) return { rawLrc: "" };

  let rows = await queryLrcCxJson(title, artist);
  let out = rankAndMap(rows, title, artist, duration);
  if (!out.length && artist) {
    rows = await queryLrcCxJson(title, "");
    out = rankAndMap(rows, title, artist, duration);
  }
  if (out.length > 0) {
    const payload = out[0]._ttml || out[0]._lrc || "";
    if (payload) return { rawLrc: payload.trim() };
  }
  const pax = await fetchPaxsenixFallback(title, artist, duration);
  if (pax) return { rawLrc: pax };
  return { rawLrc: "" };
}

module.exports = {
  platform: "LrcApi · Apple Syllable TTML",
  version: "1.2.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_apple_ttml.js",
  supportedSearchType: ["music", "lyric"],
  search: search,
  getLyric: getLyric
};
