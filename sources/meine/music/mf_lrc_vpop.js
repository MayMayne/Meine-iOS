"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";

let cachedZingChart = null;
let cachedZingAt = 0;

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

function cleanTitle(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac|mv)[\)\]]/gi, "")
    .trim();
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

async function fetchPaxsenixVPop(title, artist) {
  if (!title) return "";
  const term = (title + (artist ? " " + artist : "")).trim();
  const countries = ["vn", ""];
  let bestId = "";
  for (let c = 0; c < countries.length && !bestId; c++) {
    try {
      const params = { term: term, media: "music", entity: "song", limit: 8 };
      if (countries[c]) params.country = countries[c];
      const sr = await axios.get("https://itunes.apple.com/search", { params: params, headers: { "User-Agent": "Meine-iOS/5.56" }, timeout: 4500 });
      const sd = typeof sr.data === "string" ? JSON.parse(sr.data) : sr.data;
      const list = (sd && Array.isArray(sd.results)) ? sd.results : [];
      const wantT = foldVN(title);
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.trackId || !it.trackName) continue;
        if (artist && !artistMatches(artist, it.artistName || "")) continue;
        const candT = foldVN(it.trackName);
        if (candT === wantT || candT.indexOf(wantT) >= 0 || wantT.indexOf(candT) >= 0) {
          bestId = String(it.trackId);
          break;
        }
      }
    } catch (e) {}
  }
  if (!bestId) return "";
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const pr = await axios.get("https://lyrics.paxsenix.org/apple-music/lyrics", {
        params: { id: bestId },
        headers: { "User-Agent": "Meine-iOS/5.56" },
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

async function getZingChartSongs() {
  const now = Date.now();
  if (cachedZingChart && now - cachedZingAt < 600000) return cachedZingChart;
  try {
    const res = await axios.get("https://mp3.zing.vn/xhr/chart-realtime", {
      params: { songId: 0, videoId: 0, albumId: 0, chart: "song", time: -1 },
      headers: { "User-Agent": UA, "Referer": "https://zingmp3.vn/" },
      timeout: 5500
    });
    const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const songs = (d && d.data && Array.isArray(d.data.song)) ? d.data.song : [];
    cachedZingChart = songs;
    cachedZingAt = now;
    return songs;
  } catch (e) {
    return cachedZingChart || [];
  }
}

async function search(query, page, type) {
  const q = cleanTitle(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const qFold = foldVN(q);
  const out = [];
  const seen = {};

  const zSongs = await getZingChartSongs();
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    if (!s || !s.lyric) continue;
    const t = String(s.title || s.name || "");
    const a = String(s.artists_names || s.performer || "");
    const comb = foldVN(t + " " + a);
    if (comb.indexOf(qFold) >= 0 || qFold.indexOf(foldVN(t)) >= 0) {
      const k = (t + "|" + a).toLowerCase();
      if (seen[k]) continue;
      seen[k] = true;
      out.push({
        id: "vpop_zing_" + String(s.id || i),
        title: t,
        artist: a,
        album: (s.album && s.album.title) || "ZingChart V-Pop",
        duration: Number(s.duration) || 0,
        _zingLrcUrl: String(s.lyric)
      });
    }
  }

  try {
    const lr = await axios.get("https://api.lrc.cx/jsonapi", {
      params: { title: q },
      headers: { "User-Agent": "Meine-iOS/5.56" },
      timeout: 5500
    });
    const arr = typeof lr.data === "string" ? JSON.parse(lr.data) : lr.data;
    if (Array.isArray(arr)) {
      for (let i = 0; i < arr.length; i++) {
        const r = arr[i];
        const rawTxt = r && (r.lrc_ttml && hasRealLyricLines(r.lrc_ttml) ? String(r.lrc_ttml) : (r.lrc && hasRealLyricLines(r.lrc) ? String(r.lrc) : ""));
        if (!rawTxt) continue;
        const t = String(r.title || q);
        const a = String(r.artist || "");
        const k = (t + "|" + a).toLowerCase();
        if (seen[k]) continue;
        seen[k] = true;
        out.push({
          id: "vpop_ttml_" + String(r.id || i),
          title: t,
          artist: a,
          album: String(r.album || ""),
          duration: r.duration ? (Number(r.duration) > 1000 ? Math.round(Number(r.duration) / 1000) : Math.round(Number(r.duration))) : 0,
          _raw: rawTxt
        });
      }
    }
  } catch (e) {}

  if (out.length < 6) {
    try {
      const res = await axios.get("https://lrclib.net/api/search", {
        params: { q: q },
        headers: { "User-Agent": "Meine-iOS/5.56" },
        timeout: 5500
      });
      const list = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      if (Array.isArray(list)) {
        for (let i = 0; i < list.length; i++) {
          const r = list[i];
          const rawTxt = r && (r.syncedLyrics || r.plainLyrics);
          if (!hasRealLyricLines(rawTxt)) continue;
          const t = String(r.trackName || r.name || q);
          const a = String(r.artistName || "");
          const k = (t + "|" + a).toLowerCase();
          if (seen[k]) continue;
          seen[k] = true;
          out.push({
            id: "vpop_lrc_" + String(r.id || i),
            title: t,
            artist: a,
            album: String(r.albumName || ""),
            duration: Math.round(Number(r.duration) || 0),
            _raw: String(rawTxt)
          });
        }
      }
    } catch (e) {}
  }

  return { isEnd: true, data: out.slice(0, 12) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && hasRealLyricLines(musicItem._raw)) {
    return { rawLrc: String(musicItem._raw).trim() };
  }
  if (musicItem._zingLrcUrl) {
    try {
      const zr = await axios.get(String(musicItem._zingLrcUrl), {
        headers: { "User-Agent": UA },
        timeout: 5000
      });
      if (typeof zr.data === "string" && hasRealLyricLines(zr.data)) {
        return { rawLrc: zr.data.trim() };
      }
    } catch (e) {}
  }

  const title = cleanTitle(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  if (!title) return { rawLrc: "" };

  const tFold = foldVN(title);
  const aFold = foldVN(artist).split(" ")[0] || "";
  const zSongs = await getZingChartSongs();
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    if (!s || !s.lyric) continue;
    const st = foldVN(s.title || s.name || "");
    const sa = foldVN(s.artists_names || "");
    if (st === tFold && (!aFold || sa.indexOf(aFold) >= 0)) {
      try {
        const zr = await axios.get(String(s.lyric), { headers: { "User-Agent": UA }, timeout: 5000 });
        if (typeof zr.data === "string" && hasRealLyricLines(zr.data)) {
          return { rawLrc: zr.data.trim() };
        }
      } catch (e) {}
    }
  }

  try {
    const lr = await axios.get("https://api.lrc.cx/jsonapi", {
      params: artist ? { title: title, artist: artist } : { title: title },
      headers: { "User-Agent": "Meine-iOS/5.56" },
      timeout: 5000
    });
    const rawArr = typeof lr.data === "string" ? JSON.parse(lr.data) : lr.data;
    const arr = Array.isArray(rawArr)
      ? rawArr.filter(function (x) {
          return x && artistMatches(artist, x.artist) && (hasRealLyricLines(x.lrc_ttml) || hasRealLyricLines(x.lrc));
        })
      : [];
    if (arr.length > 0) {
      const vi = arr.find(function (x) { return hasRealLyricLines(x.lrc_ttml) && String(x.lrc_ttml).indexOf('xml:lang="vi"') >= 0; });
      const pick = vi || arr.find(function (x) { return hasRealLyricLines(x.lrc_ttml); }) || arr[0];
      if (pick) {
        const txt = hasRealLyricLines(pick.lrc_ttml) ? pick.lrc_ttml : (pick.lrc || "");
        if (hasRealLyricLines(txt)) return { rawLrc: String(txt).trim() };
      }
    }
  } catch (e) {}

  const pax = await fetchPaxsenixVPop(title, artist);
  if (pax) return { rawLrc: pax };

  try {
    const res = await axios.get("https://lrclib.net/api/search", {
      params: artist ? { track_name: title, artist_name: artist } : { q: title },
      headers: { "User-Agent": "Meine-iOS/5.56" },
      timeout: 5000
    });
    const rawList = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const list = Array.isArray(rawList)
      ? rawList.filter(function (x) {
          return x && artistMatches(artist, x.artistName || x.artist) && (hasRealLyricLines(x.syncedLyrics) || hasRealLyricLines(x.plainLyrics));
        })
      : [];
    if (list.length > 0) {
      const synced = list.find(function (x) { return x && hasRealLyricLines(x.syncedLyrics); }) || list[0];
      const txt = (synced && hasRealLyricLines(synced.syncedLyrics)) ? synced.syncedLyrics : (synced && synced.plainLyrics);
      if (hasRealLyricLines(txt)) {
        return { rawLrc: String(txt).trim() };
      }
    }
  } catch (e) {}

  return { rawLrc: "" };
}

module.exports = {
  platform: "V-Pop Lyrics · Nhạc Việt",
  version: "1.1.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
