"use strict";
const axios = require("axios");
const CryptoJS = require("crypto-js");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const ZING_HOME = "https://zingmp3.vn/";
const ZING_AC = "https://ac.zingmp3.vn/v1/web/ac-suggestions";
const API_KEY = "88265e23d4284f25963e6eedac8fbfa3";
const SECRET = "2aa2d1c561e809b267f3638c4a307aab";
const VERSION = "1.6.34";

let cachedCookie = "";
let cachedCookieExpiry = 0;

const cl = (s) => String(s || "")
  .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/gi, "")
  .replace(/^\d{1,3}\s*[-._)]\s*/, "")
  .replace(/\s*[\(\[](?:[^\)\]]*(?:original\s+soundtrack|soundtrack|\bost\b)|official|mv|music video|audio|lyrics?|hd|4k|flac|explicit|clean)[^\)\]]*[\)\]]/gi, "")
  .replace(/\s+-\s+topic$/i, "")
  .replace(/\s+/g, " ")
  .trim();

const fd = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().trim();

const artOf = (s) => {
  if (Array.isArray(s.artists) && s.artists.length) {
    const names = s.artists.map((a) => (a && a.name ? String(a.name).trim() : "")).filter(Boolean);
    if (names.length) return names.join(", ");
  }
  return String(s.artistsNames || "").trim();
};

const splitTA = (raw) => {
  const q = cl(raw), p = q.split(/\s+[-–—|]\s+/);
  return p.length > 1 ? { t: p[0].trim(), a: p.slice(1).join(" ").trim(), ex: 1 } : { t: q, a: "", ex: 0 };
};

const xmlEsc = (s) => String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

function fmtTTML(ms) {
  const safe = Math.max(0, Math.round(Number(ms) || 0));
  const m = Math.floor(safe / 60000);
  const s = Math.floor((safe % 60000) / 1000);
  const r = safe % 1000;
  return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}.${String(r).padStart(3, "0")}`;
}

function zingSignedParams(path, baseParams) {
  const p = Object.assign({}, baseParams, { ctime: String(Math.floor(Date.now() / 1000)), version: VERSION });
  const sigKeys = ["count", "ctime", "id", "page", "type", "version"].filter((k) => p[k] !== undefined);
  const sigInput = sigKeys.map((k) => `${k}=${p[k]}`).join("");
  const sha = CryptoJS.SHA256(sigInput).toString(CryptoJS.enc.Hex);
  const sig = CryptoJS.HmacSHA512(path + sha, SECRET).toString(CryptoJS.enc.Hex);
  p.apiKey = API_KEY;
  p.sig = sig;
  return p;
}

async function getZingCookie(force) {
  if (!force && cachedCookie && Date.now() < cachedCookieExpiry) return cachedCookie;
  try {
    const r = await axios.get(ZING_HOME, { headers: { "User-Agent": UA }, timeout: 5000, validateStatus: () => true });
    const rawSet = r && r.headers && (r.headers["set-cookie"] || r.headers["Set-Cookie"]);
    const list = Array.isArray(rawSet) ? rawSet : (typeof rawSet === "string" ? [rawSet] : []);
    const pairs = [];
    for (const c of list) {
      const part = String(c || "").split(";")[0].trim();
      if (part && part.includes("=")) pairs.push(part);
    }
    if (pairs.length) {
      cachedCookie = pairs.join("; ");
      cachedCookieExpiry = Date.now() + 20 * 60 * 1000;
    }
  } catch {}
  return cachedCookie;
}

async function zingV2(path, params) {
  for (let attempt = 0; attempt < 2; attempt++) {
    const ck = await getZingCookie(attempt === 1);
    const hdrs = { "User-Agent": UA, Referer: ZING_HOME, Origin: "https://zingmp3.vn", Accept: "application/json" };
    if (ck) hdrs.Cookie = ck;
    try {
      const r = await axios.get("https://zingmp3.vn" + path, {
        params: zingSignedParams(path, params),
        headers: hdrs,
        timeout: 5500,
        validateStatus: () => true
      });
      if (!r || r.status !== 200 || !r.data) continue;
      let j = r.data;
      if (typeof j === "string") { try { j = JSON.parse(j); } catch { continue; } }
      if (j && (j.err === -201 || j.err === -1023)) {
        cachedCookie = "";
        cachedCookieExpiry = 0;
        continue;
      }
      if (j && j.err === 0) return j.data || null;
    } catch {}
  }
  return null;
}

function sentencesToTTML(sentences) {
  if (!Array.isArray(sentences) || !sentences.length) return "";
  const lines = [];
  for (const s of sentences) {
    const rawW = s && Array.isArray(s.words) ? s.words : [];
    const words = [];
    for (const w of rawW) {
      const txt = String((w && w.data) || "").trim();
      if (!txt) continue;
      words.push({ s: Math.max(0, Number(w.startTime) || 0), e: Math.max(0, Number(w.endTime) || 0), t: txt });
    }
    if (!words.length) continue;
    for (let i = 0; i < words.length; i++) {
      if (words[i].e <= words[i].s) {
        const nextS = i + 1 < words.length ? words[i + 1].s : words[i].s + 300;
        words[i].e = nextS > words[i].s + 40 ? nextS : words[i].s + 220;
      }
    }
    const lb = words[0].s;
    const le = Math.max(lb + 200, words.reduce((m, w) => Math.max(m, w.e), lb + 200));
    if (words.length >= 2) {
      const spans = words.map((w) => `<span begin="${fmtTTML(w.s)}" end="${fmtTTML(w.e)}">${xmlEsc(w.t)}</span>`).join(" ");
      lines.push(`      <p begin="${fmtTTML(lb)}" end="${fmtTTML(le)}" ttm:agent="v1">${spans}</p>`);
    } else {
      lines.push(`      <p begin="${fmtTTML(lb)}" end="${fmtTTML(le)}" ttm:agent="v1">${xmlEsc(words[0].t)}</p>`);
    }
  }
  if (lines.length < 2) return "";
  return `<?xml version="1.0" encoding="UTF-8"?>\n<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">\n  <head><metadata><ttm:agent type="person" xml:id="v1"/></metadata></head>\n  <body>\n    <div>\n${lines.join("\n")}\n    </div>\n  </body>\n</tt>`;
}

const NOISE_RX = /\b(remix|lofi|lo-fi|edm|vinahouse|cover|acoustic|karaoke|instrumental|beat|sped\s*up|slowed|nightcore|mashup|piano\s*ver|live)\b/i;

function scoreSong(s, t, a) {
  const st = fd(s.title), sa = fd(artOf(s)), wt = fd(t), wa = fd(a), a0 = wa.split(/[\s,&]+/)[0] || "";
  let sc = st === wt ? 65 : (wt && (st.includes(wt) || wt.includes(st)) ? 35 : 0);
  if (wa && sa) sc += (sa.includes(wa) || wa.includes(sa)) ? 40 : (a0.length >= 2 && sa.includes(a0) ? 24 : 0);
  if (s.hasLyric) sc += 10;
  if (s.isOffical) sc += 5;
  if (NOISE_RX.test(st) && !NOISE_RX.test(wt)) sc -= 30;
  return sc;
}

async function fetchLrcUrl(u) {
  if (!u) return "";
  try {
    const r = await axios.get(String(u), { headers: { "User-Agent": UA, Referer: ZING_HOME }, timeout: 4500, responseType: "text", validateStatus: () => true });
    const s = r && r.status === 200 && typeof r.data === "string" ? r.data.trim() : "";
    return s.length > 30 && s.includes("[0") && !s.includes("<!") ? s : "";
  } catch { return ""; }
}

async function searchSongsV2(title, artist) {
  const qs = artist ? [`${title} ${artist}`, title] : [title];
  for (const q of qs) {
    const d = await zingV2("/api/v2/search", { q, type: "song", page: "1", count: "10" });
    const items = d && Array.isArray(d.items) ? d.items.filter((x) => x && x.encodeId && x.title) : [];
    if (items.length) return items.sort((x, y) => scoreSong(y, title, artist) - scoreSong(x, title, artist));
  }
  return [];
}

async function fetchLyricByEncodeId(eid) {
  if (!eid) return "";
  const d = await zingV2("/api/v2/lyric/get/lyric", { id: String(eid) });
  if (!d) return "";
  if (Array.isArray(d.sentences) && d.sentences.length) {
    const ttml = sentencesToTTML(d.sentences);
    if (ttml) return ttml;
  }
  if (d.file) return await fetchLrcUrl(d.file);
  return "";
}

async function queryAcFallback(title) {
  try {
    const r = await axios.get(ZING_AC, { params: { query: cl(title), num: 10 }, headers: { "User-Agent": UA, Referer: ZING_HOME }, timeout: 4500, validateStatus: () => true });
    if (!r || r.status !== 200 || !r.data) return [];
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const out = [];
    for (const g of (j && j.data && j.data.items) || []) {
      for (const s of g.suggestions || []) if (s && Number(s.type) === 1 && s.title && s.lyricLink) out.push(s);
    }
    return out;
  } catch { return []; }
}

async function search(query, page) {
  const q = cl(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const sp = splitTA(q);
  const songs = await searchSongsV2(sp.t, sp.a);
  if (songs.length) {
    return {
      isEnd: true,
      data: songs.slice(0, 8).map((s) => ({
        id: "zing_" + String(s.encodeId),
        encodeId: String(s.encodeId),
        title: String(s.title),
        artist: artOf(s),
        album: "Zing MP3",
        duration: Math.round(Number(s.duration) || 0),
        artwork: String(s.thumbnailM || s.thumbnail || "")
      }))
    };
  }
  const ac = (await queryAcFallback(sp.t)).sort((a, b) => scoreSong(b, sp.t, sp.a) - scoreSong(a, sp.t, sp.a));
  return {
    isEnd: true,
    data: ac.slice(0, 8).map((s, i) => ({
      id: "zing_" + (s.id || i),
      title: String(s.title),
      artist: artOf(s),
      album: "Zing MP3",
      duration: Math.round(Number(s.duration) || 0),
      artwork: String(s.thumb || ""),
      _u: String(s.lyricLink)
    }))
  };
}

async function getLyric(it) {
  if (!it) return { rawLrc: "" };
  const eid = it.encodeId || (String(it.id || "").startsWith("zing_") ? String(it.id).slice(5) : "");
  if (eid && !it._u) {
    const raw = await fetchLyricByEncodeId(eid);
    if (raw) return { rawLrc: raw };
  }
  if (it._u || it.lyricLink) {
    const raw = await fetchLrcUrl(it._u || it.lyricLink);
    if (raw) return { rawLrc: raw };
  }
  const sp = it.artist ? { t: cl(it.title || it.name), a: String(it.artist) } : splitTA(it.title || it.name);
  const songs = await searchSongsV2(sp.t, sp.a);
  for (const s of songs.slice(0, 2)) {
    if (scoreSong(s, sp.t, sp.a) < 35) continue;
    const raw = await fetchLyricByEncodeId(s.encodeId);
    if (raw) return { rawLrc: raw };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "Zing MP3 Lyrics (Karaoke & LRC)",
  version: "2.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_zingmp3.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
