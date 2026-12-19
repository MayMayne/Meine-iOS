"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";
const GRAPH = "https://graph.nhaccuatui.com";
const H = {
  "User-Agent": UA,
  Accept: "application/json",
  "Content-Type": "application/json",
  Origin: "https://www.nhaccuatui.com",
  Referer: "https://www.nhaccuatui.com/"
};

const cl = (s) => String(s || "")
  .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/gi, "")
  .replace(/^\d{1,3}\s*[-._)]\s*/, "")
  .replace(/\s*[\(\[](?:[^\)\]]*(?:original\s+soundtrack|soundtrack|\bost\b)|official|mv|music video|audio|lyrics?|hd|4k|flac|explicit|clean)[^\)\]]*[\)\]]/gi, "")
  .replace(/\s+-\s+topic$/i, "")
  .replace(/\s+/g, " ")
  .trim();

const fd = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/[đĐ]/g, "d").toLowerCase().trim();

const splitTA = (raw) => {
  const q = cl(raw), p = q.split(/\s+[-–—|]\s+/);
  return p.length > 1 ? { t: p[0].trim(), a: p.slice(1).join(" ").trim() } : { t: q, a: "" };
};

const artOf = (s) => {
  const arr = Array.isArray(s.artists) ? s.artists : (Array.isArray(s.artist) ? s.artist : []);
  if (arr.length) {
    const names = arr.map((a) => (a && a.name ? String(a.name).trim() : "")).filter(Boolean);
    if (names.length) return names.join(", ");
  }
  return String(s.artistName || "").trim();
};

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

function decryptRC4Hex(raw, keyStr) {
  const s = String(raw || "").trim();
  if (!s) return "";
  if (s.startsWith("[") || s.includes("\n[0") || s.includes("<tt")) return s;
  const hex = s.replace(/\s+/g, "");
  if (hex.length < 16 || hex.length % 2 !== 0 || !/^[0-9a-fA-F]+$/.test(hex)) return "";
  const cipher = new Array(hex.length / 2);
  for (let i = 0; i < cipher.length; i++) cipher[i] = parseInt(hex.substr(i * 2, 2), 16);
  const k = keyStr || "Lyr1cjust4nct";
  const keyBytes = [];
  for (let i = 0; i < k.length; i++) keyBytes.push(k.charCodeAt(i) & 0xff);
  const S = new Array(256);
  for (let i = 0; i < 256; i++) S[i] = i;
  let j = 0;
  for (let i = 0; i < 256; i++) {
    j = (j + S[i] + keyBytes[i % keyBytes.length]) & 255;
    const tmp = S[i]; S[i] = S[j]; S[j] = tmp;
  }
  const out = new Array(cipher.length);
  let i = 0; j = 0;
  for (let n = 0; n < cipher.length; n++) {
    i = (i + 1) & 255;
    j = (j + S[i]) & 255;
    const tmp = S[i]; S[i] = S[j]; S[j] = tmp;
    out[n] = cipher[n] ^ S[(S[i] + S[j]) & 255];
  }
  return decodeUTF8(out).trim();
}

const NOISE_RX = /\b(remix|lofi|lo-fi|edm|vinahouse|cover|acoustic|karaoke|instrumental|beat|sped\s*up|slowed|nightcore|mashup|piano\s*ver|live)\b/i;

function scoreSong(s, t, a) {
  const st = fd(s.name || s.title), sa = fd(artOf(s)), wt = fd(t), wa = fd(a), a0 = wa.split(/[\s,&]+/)[0] || "";
  let sc = st === wt ? 65 : (wt && (st.includes(wt) || wt.includes(st)) ? 35 : 0);
  if (wa && sa) sc += (sa.includes(wa) || wa.includes(sa)) ? 40 : (a0.length >= 2 && sa.includes(a0) ? 24 : 0);
  if (NOISE_RX.test(st) && !NOISE_RX.test(wt)) sc -= 30;
  return sc;
}

async function searchNCT(keyword) {
  try {
    const r = await axios.post(
      `${GRAPH}/api/v1/search/song?keyword=${encodeURIComponent(keyword)}&pageindex=1&pagesize=8&correct=false`,
      { keyword, pageindex: 1, pagesize: 8 },
      { headers: H, timeout: 5000, validateStatus: () => true }
    );
    if (!r || r.status !== 200 || !r.data) return [];
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const d = j && j.data;
    const list = Array.isArray(d) ? d : ((d && (Array.isArray(d.songs) ? d.songs : (Array.isArray(d.items) ? d.items : []))) || []);
    return list.filter((x) => x && x.key && (x.name || x.title));
  } catch { return []; }
}

async function fetchLyricForKey(songKey) {
  if (!songKey) return { rawLrc: "" };
  try {
    const r = await axios.get(`${GRAPH}/api/v1/song/lyric/detail`, {
      params: { songKey: String(songKey) },
      headers: H,
      timeout: 5000,
      validateStatus: () => true
    });
    if (!r || r.status !== 200 || !r.data) return { rawLrc: "" };
    const j = typeof r.data === "string" ? JSON.parse(r.data) : r.data;
    const d = j && j.data;
    if (!d) return { rawLrc: "" };
    const decKey = d.keyDecryptLyric || "Lyr1cjust4nct";
    const urls = [d.karaokeLyric, d.timedLyric].filter((u) => typeof u === "string" && u.startsWith("http"));
    let main = "";
    for (const u of urls) {
      const lr = await axios.get(u, { headers: { "User-Agent": UA, Referer: "https://www.nhaccuatui.com/" }, timeout: 4500, responseType: "text", validateStatus: () => true }).catch(() => null);
      if (lr && lr.status === 200 && typeof lr.data === "string") {
        const dec = decryptRC4Hex(lr.data, decKey);
        if (dec.length > 20 && (dec.includes("[0") || dec.includes("<tt"))) { main = dec; break; }
      }
    }
    let trans = "";
    if (main && typeof d.translationLyricUrl === "string" && d.translationLyricUrl.startsWith("http")) {
      const tr = await axios.get(d.translationLyricUrl, { headers: { "User-Agent": UA, Referer: "https://www.nhaccuatui.com/" }, timeout: 4000, responseType: "text", validateStatus: () => true }).catch(() => null);
      if (tr && tr.status === 200 && typeof tr.data === "string") {
        const dec = decryptRC4Hex(tr.data, decKey);
        if (dec.includes("[0")) trans = dec;
      }
    }
    return main ? { rawLrc: main, translation: trans || undefined } : { rawLrc: "" };
  } catch { return { rawLrc: "" }; }
}

async function search(query, page) {
  const q = cl(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };
  const sp = splitTA(q);
  const qs = sp.a ? [`${sp.t} ${sp.a}`, sp.t] : [sp.t];
  let rows = [];
  for (const kw of qs) {
    rows = await searchNCT(kw);
    if (rows.length) break;
  }
  rows.sort((a, b) => scoreSong(b, sp.t, sp.a) - scoreSong(a, sp.t, sp.a));
  return {
    isEnd: true,
    data: rows.slice(0, 8).map((s) => ({
      id: "nct_" + String(s.key),
      songKey: String(s.key),
      title: String(s.name || s.title || ""),
      artist: artOf(s),
      album: "NhacCuaTui",
      duration: Math.round(Number(s.duration) || 0),
      artwork: String(s.image || "")
    }))
  };
}

async function getLyric(it) {
  if (!it) return { rawLrc: "" };
  const key = it.songKey || (String(it.id || "").startsWith("nct_") ? String(it.id).slice(4) : "");
  if (key) {
    const res = await fetchLyricForKey(key);
    if (res.rawLrc) return res;
  }
  const sp = it.artist ? { t: cl(it.title || it.name), a: String(it.artist) } : splitTA(it.title || it.name);
  const qs = sp.a ? [`${sp.t} ${sp.a}`, sp.t] : [sp.t];
  for (const kw of qs) {
    const rows = (await searchNCT(kw)).sort((a, b) => scoreSong(b, sp.t, sp.a) - scoreSong(a, sp.t, sp.a));
    for (const s of rows.slice(0, 2)) {
      if (scoreSong(s, sp.t, sp.a) < 35) continue;
      const res = await fetchLyricForKey(s.key);
      if (res.rawLrc) return res;
    }
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "NhacCuaTui Lyrics (Synced LRC)",
  version: "1.0.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_nhaccuatui.js",
  supportedSearchType: ["music", "lyric"],
  search,
  getLyric
};
