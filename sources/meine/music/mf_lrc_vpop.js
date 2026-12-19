"use strict";
const axios = require("axios");
const CryptoJS = require("crypto-js");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const APP_UA = "MeineiOS/6.66 (https://github.com/MayMayne/Meine-iOS)";
const ZING_KEY = "88265e23d4284f25963e6eedac8fbfa3";
const ZING_SECRET = "2aa2d1c561e809b267f3638c4a307aab";
const ZING_VER = "1.6.34";
const NCT_GRAPH = "https://graph.nhaccuatui.com";
const NCT_H = {
  "User-Agent": UA,
  Accept: "application/json",
  "Content-Type": "application/json",
  Origin: "https://www.nhaccuatui.com",
  Referer: "https://www.nhaccuatui.com/"
};

let zingCookie = "";
let zingCookieExp = 0;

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
    .replace(/\s*[\(\[](?:[^\)\]]*(?:original\s+soundtrack|soundtrack|\bost\b)|official\s*(?:music\s*)?(?:video|mv|audio|lyrics?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac|explicit|clean)[^\)\]]*[\)\]]/gi, "")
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
  if (s.length < 30 || s.indexOf("<!") >= 0) return false;
  return s.indexOf("<tt") >= 0 || s.indexOf("<p") >= 0 || s.indexOf("[0") >= 0;
}

function xmlEsc(s) {
  return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function fmtTTML(ms) {
  const safe = Math.max(0, Math.round(Number(ms) || 0));
  const m = Math.floor(safe / 60000);
  const s = Math.floor((safe % 60000) / 1000);
  const r = safe % 1000;
  return String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0") + "." + String(r).padStart(3, "0");
}

function zingSignedParams(path, base) {
  const p = Object.assign({}, base, { ctime: String(Math.floor(Date.now() / 1000)), version: ZING_VER });
  const keys = ["count", "ctime", "id", "page", "type", "version"].filter((k) => p[k] !== undefined);
  const sha = CryptoJS.SHA256(keys.map((k) => k + "=" + p[k]).join("")).toString(CryptoJS.enc.Hex);
  p.apiKey = ZING_KEY;
  p.sig = CryptoJS.HmacSHA512(path + sha, ZING_SECRET).toString(CryptoJS.enc.Hex);
  return p;
}

async function getZingCookie(force) {
  if (!force && zingCookie && Date.now() < zingCookieExp) return zingCookie;
  try {
    const r = await axios.get("https://zingmp3.vn/", { headers: { "User-Agent": UA }, timeout: 4500, validateStatus: () => true });
    const raw = r && r.headers && (r.headers["set-cookie"] || r.headers["Set-Cookie"]);
    const arr = Array.isArray(raw) ? raw : (typeof raw === "string" ? [raw] : []);
    const pairs = arr.map((c) => String(c || "").split(";")[0].trim()).filter((p) => p.includes("="));
    if (pairs.length) { zingCookie = pairs.join("; "); zingCookieExp = Date.now() + 20 * 60 * 1000; }
  } catch {}
  return zingCookie;
}

async function zingV2(path, params) {
  for (let i = 0; i < 2; i++) {
    const ck = await getZingCookie(i === 1);
    const hdrs = { "User-Agent": UA, Referer: "https://zingmp3.vn/", Origin: "https://zingmp3.vn", Accept: "application/json" };
    if (ck) hdrs.Cookie = ck;
    try {
      const r = await axios.get("https://zingmp3.vn" + path, { params: zingSignedParams(path, params), headers: hdrs, timeout: 5000, validateStatus: () => true });
      if (!r || r.status !== 200 || !r.data) continue;
      const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
      if (j && (j.err === -201 || j.err === -1023)) { zingCookie = ""; zingCookieExp = 0; continue; }
      if (j && j.err === 0) return j.data || null;
    } catch {}
  }
  return null;
}

function zingSentencesToTTML(sentences) {
  if (!Array.isArray(sentences) || !sentences.length) return "";
  const lines = [];
  for (const s of sentences) {
    const rawW = s && Array.isArray(s.words) ? s.words : [];
    const words = rawW.map((w) => ({ s: Math.max(0, Number(w.startTime) || 0), e: Math.max(0, Number(w.endTime) || 0), t: String((w && w.data) || "").trim() })).filter((w) => w.t);
    if (!words.length) continue;
    for (let i = 0; i < words.length; i++) {
      if (words[i].e <= words[i].s) {
        const nextS = i + 1 < words.length ? words[i + 1].s : words[i].s + 300;
        words[i].e = nextS > words[i].s + 40 ? nextS : words[i].s + 220;
      }
    }
    const lb = words[0].s, le = Math.max(lb + 200, words.reduce((m, w) => Math.max(m, w.e), lb + 200));
    const inner = words.length >= 2
      ? words.map((w) => `<span begin="${fmtTTML(w.s)}" end="${fmtTTML(w.e)}">${xmlEsc(w.t)}</span>`).join(" ")
      : xmlEsc(words[0].t);
    lines.push(`      <p begin="${fmtTTML(lb)}" end="${fmtTTML(le)}" ttm:agent="v1">${inner}</p>`);
  }
  if (lines.length < 2) return "";
  return `<?xml version="1.0" encoding="UTF-8"?>\n<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">\n  <head><metadata><ttm:agent type="person" xml:id="v1"/></metadata></head>\n  <body>\n    <div>\n${lines.join("\n")}\n    </div>\n  </body>\n</tt>`;
}

function decodeUTF8(bytes) {
  if (typeof TextDecoder !== "undefined") {
    try { return new TextDecoder("utf-8").decode(new Uint8Array(bytes)); } catch {}
  }
  let out = "";
  for (let i = 0; i < bytes.length; ) {
    const b0 = bytes[i++];
    if (b0 < 0x80) out += String.fromCharCode(b0);
    else if ((b0 & 0xe0) === 0xc0 && i < bytes.length) out += String.fromCharCode(((b0 & 0x1f) << 6) | (bytes[i++] & 0x3f));
    else if ((b0 & 0xf0) === 0xe0 && i + 1 < bytes.length) out += String.fromCharCode(((b0 & 0x0f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f));
    else if ((b0 & 0xf8) === 0xf0 && i + 2 < bytes.length) {
      let cp = ((b0 & 0x07) << 18) | ((bytes[i++] & 0x3f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f);
      cp -= 0x10000;
      out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
    }
  }
  return out;
}

function decryptNCTHex(raw, keyStr) {
  const s = String(raw || "").trim();
  if (!s) return "";
  if (s.startsWith("[") || s.includes("\n[0")) return s;
  const hex = s.replace(/\s+/g, "");
  if (hex.length < 16 || hex.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(hex)) return "";
  const cipher = new Array(hex.length / 2);
  for (let i = 0; i < cipher.length; i++) cipher[i] = parseInt(hex.substr(i * 2, 2), 16);
  const k = keyStr || "Lyr1cjust4nct";
  const kb = [];
  for (let i = 0; i < k.length; i++) kb.push(k.charCodeAt(i) & 0xff);
  const S = new Array(256);
  for (let i = 0; i < 256; i++) S[i] = i;
  let j = 0;
  for (let i = 0; i < 256; i++) { j = (j + S[i] + kb[i % kb.length]) & 255; const t = S[i]; S[i] = S[j]; S[j] = t; }
  const out = new Array(cipher.length);
  let i = 0; j = 0;
  for (let n = 0; n < cipher.length; n++) { i = (i + 1) & 255; j = (j + S[i]) & 255; const t = S[i]; S[i] = S[j]; S[j] = t; out[n] = cipher[n] ^ S[(S[i] + S[j]) & 255]; }
  return decodeUTF8(out).trim();
}

async function queryZingV2(title, artist) {
  const qs = artist ? [title + " " + artist, title] : [title];
  for (const q of qs) {
    const d = await zingV2("/api/v2/search", { q, type: "song", page: "1", count: "8" });
    const items = d && Array.isArray(d.items) ? d.items.filter((x) => x && x.encodeId && x.title) : [];
    if (items.length) return items;
  }
  return [];
}

async function queryNCT(title, artist) {
  const qs = artist ? [title + " " + artist, title] : [title];
  for (const kw of qs) {
    try {
      const r = await axios.post(`${NCT_GRAPH}/api/v1/search/song?keyword=${encodeURIComponent(kw)}&pageindex=1&pagesize=6&correct=false`, { keyword: kw, pageindex: 1, pagesize: 6 }, { headers: NCT_H, timeout: 4500, validateStatus: () => true });
      if (!r || r.status !== 200 || !r.data) continue;
      const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
      const d = j && j.data;
      const list = Array.isArray(d) ? d : ((d && (Array.isArray(d.songs) ? d.songs : (Array.isArray(d.items) ? d.items : []))) || []);
      if (list.length) return list;
    } catch {}
  }
  return [];
}

async function fetchZingLyric(eid) {
  const d = await zingV2("/api/v2/lyric/get/lyric", { id: String(eid) });
  if (!d) return "";
  if (Array.isArray(d.sentences) && d.sentences.length) {
    const ttml = zingSentencesToTTML(d.sentences);
    if (ttml) return ttml;
  }
  if (d.file) return await fetchText(d.file, "https://zingmp3.vn/");
  return "";
}

async function fetchNCTLyric(songKey) {
  try {
    const r = await axios.get(`${NCT_GRAPH}/api/v1/song/lyric/detail`, { params: { songKey: String(songKey) }, headers: NCT_H, timeout: 4500, validateStatus: () => true });
    if (!r || r.status !== 200 || !r.data) return "";
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const d = j && j.data;
    if (!d) return "";
    const key = d.keyDecryptLyric || "Lyr1cjust4nct";
    for (const u of [d.karaokeLyric, d.timedLyric]) {
      if (typeof u !== "string" || !u.startsWith("http")) continue;
      const lr = await axios.get(u, { headers: { "User-Agent": UA, Referer: "https://www.nhaccuatui.com/" }, timeout: 4500, responseType: "text", validateStatus: () => true }).catch(() => null);
      if (lr && lr.status === 200 && typeof lr.data === "string") {
        const dec = decryptNCTHex(lr.data, key);
        if (hasLyrics(dec)) return dec;
      }
    }
  } catch {}
  return "";
}

async function queryLrcRed(title, artist, duration) {
  if (!title) return [];
  const params = { track: clean(title) };
  if (artist) params.artist = String(artist).trim();
  if (duration > 10) params.duration = Math.round(duration);
  for (const host of ["https://lrc.red", "https://lyrics-api.binimum.org"]) {
    try {
      const r = await axios.get(host + "/api/v1", { params, headers: { "User-Agent": APP_UA, Accept: "application/json" }, timeout: 4500, validateStatus: () => true });
      if (r.status !== 200 || !r.data) continue;
      const d = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
      const arr = Array.isArray(d) ? d : (d && Array.isArray(d.results) ? d.results : []);
      const filtered = arr.filter((x) => x && (x.lyricsUrl || x.isrc));
      if (filtered.length) return filtered;
    } catch {}
  }
  return [];
}

async function queryLrclib(q, title, artist) {
  try {
    const params = (title && artist) ? { track_name: title, artist_name: artist } : { q };
    const r = await axios.get("https://lrclib.net/api/search", { params, headers: { "User-Agent": APP_UA }, timeout: 4500, validateStatus: () => true });
    if (r.status !== 200) return [];
    const list = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    return Array.isArray(list) ? list.filter((x) => x && (x.syncedLyrics || x.plainLyrics)) : [];
  } catch { return []; }
}

async function fetchText(url, referer) {
  if (!url) return "";
  try {
    const hdrs = { "User-Agent": referer ? UA : APP_UA };
    if (referer) hdrs.Referer = referer;
    const r = await axios.get(String(url), { headers: hdrs, timeout: 5000, responseType: "text", validateStatus: () => true });
    const txt = typeof r.data === "string" ? r.data.trim() : "";
    if (r.status === 200 && hasLyrics(txt)) return txt;
  } catch {}
  return "";
}

const NOISE_RX = /\b(remix|lofi|lo-fi|edm|vinahouse|cover|acoustic|karaoke|instrumental|beat|sped\s*up|slowed|nightcore|mashup|piano\s*ver|live)\b/i;

function rankSong(candTitle, candArtist, wantTitle, wantArtist) {
  const st = foldVN(candTitle), sa = foldVN(candArtist), wt = foldVN(wantTitle), wa = foldVN(wantArtist);
  let sc = st === wt ? 65 : (wt && (st.includes(wt) || wt.includes(st)) ? 35 : 0);
  if (wa && sa) {
    const a0 = wa.split(/\s+/)[0] || "";
    sc += (sa.includes(wa) || wa.includes(sa)) ? 40 : (a0.length >= 2 && sa.includes(a0) ? 24 : 0);
  }
  if (NOISE_RX.test(st) && !NOISE_RX.test(wt)) sc -= 35;
  return sc;
}

async function search(query, page) {
  const q = clean(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const p = splitTitleArtist(q);
  const out = [];
  const seen = {};

  // 1) Zing MP3 API v2 (Word-Synced Karaoke TTML + LRC)
  const zArtOf = (s) => (Array.isArray(s.artists) && s.artists.length ? s.artists.map((a) => a.name).join(", ") : String(s.artistsNames || ""));
  const zSongs = (await queryZingV2(p.title, p.artist)).sort((a, b) => rankSong(b.title, zArtOf(b), p.title, p.artist) - rankSong(a.title, zArtOf(a), p.title, p.artist));
  for (const s of zSongs) {
    const art = zArtOf(s);
    if (!titleAndArtistOk(p.title, p.artist, s.title, art)) continue;
    const k = "z|" + foldVN(s.title) + "|" + foldVN(art);
    if (seen[k]) continue;
    seen[k] = true;
    out.push({ id: "vpop_zing_" + s.encodeId, title: String(s.title), artist: art, album: "Zing MP3", duration: Math.round(Number(s.duration) || 0), artwork: String(s.thumbnailM || ""), _zingId: String(s.encodeId) });
    if (out.length >= 3) break;
  }

  // 2) NhacCuaTui Graph API (Official RC4 Synced LRC)
  const nArtOf = (s) => {
    const arr = Array.isArray(s.artists) ? s.artists : (Array.isArray(s.artist) ? s.artist : []);
    if (arr.length) {
      const names = arr.map((a) => (a && a.name ? String(a.name).trim() : "")).filter(Boolean);
      if (names.length) return names.join(", ");
    }
    return String(s.artistName || "");
  };
  const nSongs = (await queryNCT(p.title, p.artist)).sort((a, b) => rankSong(b.name || b.title, nArtOf(b), p.title, p.artist) - rankSong(a.name || a.title, nArtOf(a), p.title, p.artist));
  for (const s of nSongs) {
    const t = String(s.name || s.title || "");
    const art = nArtOf(s);
    if (!titleAndArtistOk(p.title, p.artist, t, art)) continue;
    const k = "n|" + foldVN(t) + "|" + foldVN(art);
    if (seen[k]) continue;
    seen[k] = true;
    out.push({ id: "vpop_nct_" + s.key, title: t, artist: art, album: "NhacCuaTui", duration: Math.round(Number(s.duration) || 0), artwork: String(s.image || ""), _nctKey: String(s.key) });
    if (out.length >= 6) break;
  }

  // 3) Fallback: lrc.red / binimum + LRCLIB
  if (out.length < 3) {
    const lrRows = await queryLrcRed(p.title, p.artist, 0);
    for (const r of lrRows.slice(0, 3)) {
      const t = String(r.track_name || r.title || p.title);
      const a = String(r.artist_name || r.artist || p.artist);
      out.push({ id: "vpop_red_" + String(r.isrc || out.length), title: t, artist: a, album: String(r.album_name || ""), duration: Math.round(Number(r.duration) || 0), _ttmlUrl: String(r.lyricsUrl || ("https://lrc.red/s/" + r.isrc + ".ttml")) });
    }
  }
  if (!out.length) {
    const lRows = await queryLrclib(q, p.title, p.artist);
    for (const r of lRows.slice(0, 4)) {
      out.push({ id: "vpop_lrc_" + String(r.id || out.length), title: String(r.trackName || r.name || q), artist: String(r.artistName || ""), album: String(r.albumName || ""), duration: Math.round(Number(r.duration) || 0), _raw: String(r.syncedLyrics || r.plainLyrics || "") });
    }
  }

  return { isEnd: true, data: out.slice(0, 8) };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._raw && hasLyrics(musicItem._raw)) return { rawLrc: String(musicItem._raw).trim() };
  if (musicItem._zingId) { const s = await fetchZingLyric(musicItem._zingId); if (s) return { rawLrc: s }; }
  if (musicItem._nctKey) { const s = await fetchNCTLyric(musicItem._nctKey); if (s) return { rawLrc: s }; }
  if (musicItem._ttmlUrl) { const s = await fetchText(musicItem._ttmlUrl, ""); if (s) return { rawLrc: s }; }

  let title = clean(musicItem.title || musicItem.name || "");
  let artist = String(musicItem.artist || musicItem.singer || "").trim();
  const dur = Number(musicItem.duration) || 0;
  if (!artist && title) { const sp = splitTitleArtist(title); title = sp.title; artist = sp.artist; }
  if (!title) return { rawLrc: "" };

  const zArtOf = (s) => (Array.isArray(s.artists) && s.artists.length ? s.artists.map((a) => a.name).join(", ") : String(s.artistsNames || ""));
  const zSongs = (await queryZingV2(title, artist)).sort((a, b) => rankSong(b.title, zArtOf(b), title, artist) - rankSong(a.title, zArtOf(a), title, artist));
  for (const s of zSongs.slice(0, 2)) {
    const art = zArtOf(s);
    if (titleAndArtistOk(title, artist, s.title, art)) {
      const txt = await fetchZingLyric(s.encodeId);
      if (txt) return { rawLrc: txt };
    }
  }
  const nArtOf = (s) => {
    const arr = Array.isArray(s.artists) ? s.artists : (Array.isArray(s.artist) ? s.artist : []);
    if (arr.length) {
      const names = arr.map((a) => (a && a.name ? String(a.name).trim() : "")).filter(Boolean);
      if (names.length) return names.join(", ");
    }
    return String(s.artistName || "");
  };
  const nSongs = (await queryNCT(title, artist)).sort((a, b) => rankSong(b.name || b.title, nArtOf(b), title, artist) - rankSong(a.name || a.title, nArtOf(a), title, artist));
  for (const s of nSongs.slice(0, 2)) {
    if (titleAndArtistOk(title, artist, s.name || s.title, nArtOf(s))) {
      const txt = await fetchNCTLyric(s.key);
      if (txt) return { rawLrc: txt };
    }
  }
  const lrRows = await queryLrcRed(title, artist, dur);
  for (const r of lrRows.slice(0, 2)) {
    const txt = await fetchText(r.lyricsUrl || ("https://lrc.red/s/" + r.isrc + ".ttml"), "");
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
  platform: "V-Pop Lyrics · Zing & NCT",
  version: "2.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_vpop.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
