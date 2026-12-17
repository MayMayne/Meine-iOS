"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const APP_UA = "MeineiOS/5.62 (https://github.com/MayMayne/Meine-iOS)";

function foldVN(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function clean(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyrics?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "")
    .replace(/\s+-\s+topic$/i, "")
    .replace(/\s+/g, " ")
    .trim();
}

function splitTitleArtist(raw) {
  const q = clean(raw);
  const p = q.split(/\s+[-–—|]\s+/);
  if (p.length >= 2) return { title: p[0].trim(), artist: p.slice(1).join(" ").trim(), explicit: true };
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

async function resolvePair(raw) {
  const sp = splitTitleArtist(raw);
  if (sp.explicit) return { title: sp.title, artist: sp.artist, duration: 0 };
  try {
    const r = await axios.get("https://api.deezer.com/search", {
      params: { q: sp.title, limit: 3 },
      headers: { "User-Agent": APP_UA },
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
  if (w.length >= 2) return { title: w.slice(0, Math.floor(w.length / 2)).join(" "), artist: w.slice(Math.floor(w.length / 2)).join(" "), duration: 0 };
  return { title: sp.title, artist: "", duration: 0 };
}

function titleAndArtistOk(wantT, wantA, candT, candA) {
  const wt = foldVN(wantT), wa = foldVN(wantA), ct = foldVN(candT), ca = foldVN(candA);
  if (!wt || !ct) return false;
  if (ct !== wt && ct.indexOf(wt) < 0 && wt.indexOf(ct) < 0) return false;
  if (!wa) return true;
  if (!ca) return false;
  const a0 = wa.split(/\s+/)[0];
  return ca.indexOf(wa) >= 0 || wa.indexOf(ca) >= 0 || (a0.length >= 2 && ca.indexOf(a0) >= 0);
}

function hasLyrics(raw) {
  const s = String(raw || "").trim();
  if (s.length < 40 || s.indexOf("<!") >= 0) return false;
  return s.indexOf("<tt") >= 0 || s.indexOf("<p") >= 0 || s.indexOf("[0") >= 0;
}

async function queryZingAc(title) {
  if (!title) return [];
  try {
    const r = await axios.get("https://ac.zingmp3.vn/v1/web/ac-suggestions", {
      params: { query: clean(title), num: 12 },
      headers: { "User-Agent": UA, Referer: "https://zingmp3.vn/" },
      timeout: 4500,
      validateStatus: function () { return true; }
    });
    if (r.status !== 200 || !r.data) return [];
    const d = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const items = (d && d.data && Array.isArray(d.data.items)) ? d.data.items : [];
    const out = [];
    for (let i = 0; i < items.length; i++) {
      const sug = (items[i] && Array.isArray(items[i].suggestions)) ? items[i].suggestions : [];
      for (let j = 0; j < sug.length; j++) {
        const s = sug[j];
        if (s && Number(s.type) === 1 && s.title && s.lyricLink) out.push(s);
      }
    }
    return out;
  } catch (e) { return []; }
}

async function queryLrcRed(title, artist, duration) {
  if (!title) return [];
  const params = { track: clean(title) };
  if (artist) params.artist = String(artist).trim();
  if (duration > 10) params.duration = Math.round(duration);
  try {
    const r = await axios.get("https://lrc.red/api/v1", {
      params: params,
      headers: { "User-Agent": APP_UA, Accept: "application/json" },
      timeout: 4500,
      validateStatus: function () { return true; }
    });
    if (r.status !== 200 || !r.data) return [];
    const d = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const arr = Array.isArray(d) ? d : (d && Array.isArray(d.results) ? d.results : []);
    return arr.filter(function (x) { return x && (x.lyricsUrl || x.isrc); });
  } catch (e) { return []; }
}

async function queryLrclib(q, title, artist) {
  try {
    const params = (title && artist) ? { track_name: title, artist_name: artist } : { q: q };
    const r = await axios.get("https://lrclib.net/api/search", {
      params: params,
      headers: { "User-Agent": APP_UA },
      timeout: 4500,
      validateStatus: function () { return true; }
    });
    if (r.status !== 200) return [];
    const list = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    return Array.isArray(list) ? list.filter(function (x) { return x && (x.syncedLyrics || x.plainLyrics); }) : [];
  } catch (e) { return []; }
}

async function search(query, page, type) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = await resolvePair(q);
  const out = [];
  const seen = {};

  // 1) Official Zing MP3 autocomplete lyricLink
  const zSongs = await queryZingAc(p.title);
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    const art = Array.isArray(s.artists) ? s.artists.map(function (a) { return a.name; }).join(", ") : String(s.artistsNames || "");
    if (!titleAndArtistOk(p.title, p.artist, s.title, art)) continue;
    const k = "z|" + foldVN(s.title) + "|" + foldVN(art);
    if (seen[k]) continue;
    seen[k] = true;
    out.push({
      id: "vpop_zing_" + String(s.id || i),
      title: String(s.title),
      artist: art,
      album: "Zing MP3",
      duration: Math.round(Number(s.duration) || 0),
      artwork: String(s.thumb || ""),
      _zingLrcUrl: String(s.lyricLink)
    });
  }

  // 2) Fallback: lrc.red/api/v1 (word-synced Apple TTML)
  if (out.length < 3) {
    const lrRows = await queryLrcRed(p.title, p.artist, p.duration);
    lrRows.sort(function (a, b) { return (b.timing_type === "word" ? 1 : 0) - (a.timing_type === "word" ? 1 : 0); });
    for (let i = 0; i < lrRows.length && out.length < 6; i++) {
      const r = lrRows[i];
      const t = String(r.track_name || r.title || p.title);
      const a = String(r.artist_name || r.artist || p.artist);
      const k = "r|" + foldVN(t) + "|" + foldVN(a) + "|" + Math.round(Number(r.duration) || 0);
      if (seen[k]) continue;
      seen[k] = true;
      out.push({
        id: "vpop_red_" + String(r.isrc || i),
        title: t,
        artist: a,
        album: String(r.album_name || ""),
        duration: Math.round(Number(r.duration) || 0),
        _ttmlUrl: String(r.lyricsUrl || ("https://lrc.red/s/" + r.isrc + ".ttml"))
      });
    }
  }

  // 3) Fallback: LRCLIB
  if (!out.length) {
    let lRows = await queryLrclib(q, p.title, p.artist);
    if (!lRows.length) lRows = await queryLrclib(q, "", "");
    for (let i = 0; i < lRows.length && out.length < 6; i++) {
      const r = lRows[i];
      out.push({
        id: "vpop_lrc_" + String(r.id || i),
        title: String(r.trackName || r.name || q),
        artist: String(r.artistName || ""),
        album: String(r.albumName || ""),
        duration: Math.round(Number(r.duration) || 0),
        _raw: String(r.syncedLyrics || r.plainLyrics || "")
      });
    }
  }

  return { isEnd: true, data: out.slice(0, 8) };
}

async function fetchText(url, referer) {
  if (!url) return "";
  try {
    const hdrs = { "User-Agent": referer ? UA : APP_UA };
    if (referer) hdrs.Referer = referer;
    const r = await axios.get(String(url), {
      headers: hdrs,
      timeout: 5000,
      responseType: "text",
      validateStatus: function () { return true; }
    });
    const txt = typeof r.data === "string" ? r.data.trim() : "";
    if (r.status === 200 && hasLyrics(txt)) return txt;
  } catch (e) {}
  return "";
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && hasLyrics(musicItem._raw)) return { rawLrc: String(musicItem._raw).trim() };
  if (musicItem._zingLrcUrl) {
    const txt = await fetchText(musicItem._zingLrcUrl, "https://zingmp3.vn/");
    if (txt) return { rawLrc: txt };
  }
  if (musicItem._ttmlUrl) {
    const txt = await fetchText(musicItem._ttmlUrl, "");
    if (txt) return { rawLrc: txt };
  }

  let title = clean(musicItem.title || musicItem.name || "");
  let artist = String(musicItem.artist || musicItem.singer || "").trim();
  const dur = Number(musicItem.duration) || 0;
  if (!artist && title) {
    const sp = splitTitleArtist(title);
    title = sp.title;
    artist = sp.artist;
  }
  if (!title) return { rawLrc: "" };

  const zSongs = await queryZingAc(title);
  for (let i = 0; i < zSongs.length; i++) {
    const s = zSongs[i];
    const art = Array.isArray(s.artists) ? s.artists.map(function (a) { return a.name; }).join(", ") : String(s.artistsNames || "");
    if (titleAndArtistOk(title, artist, s.title, art)) {
      const txt = await fetchText(s.lyricLink, "https://zingmp3.vn/");
      if (txt) return { rawLrc: txt };
    }
  }
  const lrRows = await queryLrcRed(title, artist, dur);
  for (let i = 0; i < Math.min(lrRows.length, 2); i++) {
    const url = lrRows[i].lyricsUrl || ("https://lrc.red/s/" + lrRows[i].isrc + ".ttml");
    const txt = await fetchText(url, "");
    if (txt) return { rawLrc: txt };
  }
  const lRows = await queryLrclib(title + " " + artist, title, artist);
  if (lRows.length > 0) {
    const txt = String(lRows[0].syncedLyrics || lRows[0].plainLyrics || "").trim();
    if (hasLyrics(txt)) return { rawLrc: txt };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "V-Pop Lyrics · Nhạc Việt",
  version: "1.2.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_vpop.js",
  supportedSearchType: ["music", "lyric"],
  search: search,
  getLyric: getLyric
};
