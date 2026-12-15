"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[\)\]]/gi, "")
    .trim();
}

function decodeBase64Utf8(b64) {
  try {
    if (typeof Buffer !== "undefined") {
      return Buffer.from(String(b64), "base64").toString("utf8");
    }
    if (typeof atob === "function") {
      const bin = atob(String(b64));
      return decodeURIComponent(escape(bin));
    }
  } catch (e) {}
  return "";
}

async function kugouSearchSongs(keyword, limit) {
  try {
    const res = await axios.get("http://mobilecdn.kugou.com/api/v3/search/song", {
      params: {
        format: "json",
        keyword: keyword,
        page: 1,
        pagesize: limit || 8,
        showtype: 1
      },
      headers: { "User-Agent": UA },
      timeout: 6000
    });
    const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const list = d && d.data && d.data.info;
    return Array.isArray(list) ? list : [];
  } catch (e) {
    return [];
  }
}

async function fetchKugouLrcByHash(songTitle, durationSec, hash) {
  try {
    const params = {
      ver: "1",
      man: "yes",
      client: "mobi",
      keyword: songTitle || ""
    };
    if (durationSec > 0) params.duration = String(Math.round(durationSec * 1000));
    if (hash) params.hash = String(hash);

    const sRes = await axios.get("https://krcs.kugou.com/search", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 6000
    });
    const sd = typeof sRes.data === "string" ? JSON.parse(sRes.data) : sRes.data;
    const cands = (sd && Array.isArray(sd.candidates)) ? sd.candidates : [];
    if (!cands.length) return "";
    const best = cands[0];
    if (!best.id || !best.accesskey) return "";

    const dl = await axios.get("https://lyrics.kugou.com/download", {
      params: {
        ver: "1",
        client: "pc",
        id: String(best.id),
        accesskey: String(best.accesskey),
        fmt: "lrc",
        charset: "utf8"
      },
      headers: { "User-Agent": UA },
      timeout: 6000
    });
    const dd = typeof dl.data === "string" ? JSON.parse(dl.data) : dl.data;
    if (dd && dd.content) {
      return decodeBase64Utf8(dd.content).trim();
    }
  } catch (e) {}
  return "";
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const list = await kugouSearchSongs(q, 10);
  const out = list.map(function (it, idx) {
    return {
      id: "kgpro_" + String(it.hash || idx),
      hash: String(it.hash || ""),
      title: String(it.songname || it.filename || q),
      artist: String(it.singername || ""),
      album: String(it.album_name || ""),
      duration: Number(it.duration) || 0
    };
  });
  return { isEnd: true, data: out };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  const hash = musicItem.hash || (String(musicItem.id || "").indexOf("kgpro_") === 0 ? String(musicItem.id).slice(6) : "");

  if (hash && duration > 0) {
    const direct = await fetchKugouLrcByHash(title, duration, hash);
    if (direct) return { rawLrc: direct };
  }
  if (!title) return { rawLrc: "" };

  const kw = (title + " " + artist).trim();
  let songs = await kugouSearchSongs(kw, 5);
  if (!songs.length && artist) songs = await kugouSearchSongs(title, 5);
  for (let i = 0; i < Math.min(songs.length, 3); i++) {
    const s = songs[i];
    if (!s || !s.hash) continue;
    const lrc = await fetchKugouLrcByHash(s.songname || title, Number(s.duration) || duration, s.hash);
    if (lrc && lrc.length > 15) return { rawLrc: lrc };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "KuGou Pro · Synced LRC",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
