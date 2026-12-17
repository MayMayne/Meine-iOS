"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_4 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.4 Mobile/15E148 Safari/604.1";

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyrics?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[^\)\]]*[\)\]]/gi, "")
    .replace(/\s+[-–—|]\s+/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function decodeBase64Utf8(b64) {
  try {
    if (typeof Buffer !== "undefined") return Buffer.from(String(b64), "base64").toString("utf8");
    if (typeof atob === "function") return decodeURIComponent(escape(atob(String(b64))));
  } catch (e) {}
  return "";
}

async function kugouSearchSongs(keyword, limit) {
  try {
    const res = await axios.get("https://mobileservice.kugou.com/api/v3/search/song", {
      params: { format: "json", keyword: keyword, page: 1, pagesize: limit || 8, showtype: 1 },
      headers: { "User-Agent": UA },
      timeout: 5500,
      validateStatus: function () { return true; }
    });
    if (res.status !== 200) return [];
    const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const list = d && d.data && d.data.info;
    return Array.isArray(list) ? list : [];
  } catch (e) { return []; }
}

async function krcsSearch(keyword, durationSec, hash) {
  try {
    const params = { ver: "1", man: "yes", client: "mobi", keyword: keyword || "" };
    if (durationSec > 0) params.duration = String(Math.round(durationSec * 1000));
    if (hash) params.hash = String(hash);
    const sRes = await axios.get("https://krcs.kugou.com/search", {
      params: params,
      headers: { "User-Agent": UA },
      timeout: 5000,
      validateStatus: function () { return true; }
    });
    if (sRes.status !== 200) return [];
    const sd = typeof sRes.data === "string" ? JSON.parse(sRes.data) : sRes.data;
    return (sd && Array.isArray(sd.candidates)) ? sd.candidates : [];
  } catch (e) { return []; }
}

async function downloadKugouLrc(id, accesskey) {
  if (!id || !accesskey) return "";
  try {
    const dl = await axios.get("https://lyrics.kugou.com/download", {
      params: { ver: "1", client: "pc", id: String(id), accesskey: String(accesskey), fmt: "lrc", charset: "utf8" },
      headers: { "User-Agent": UA },
      timeout: 5000,
      validateStatus: function () { return true; }
    });
    if (dl.status !== 200) return "";
    const dd = typeof dl.data === "string" ? JSON.parse(dl.data) : dl.data;
    if (dd && dd.content) return decodeBase64Utf8(dd.content).trim();
  } catch (e) {}
  return "";
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const list = await kugouSearchSongs(q, 10);
  if (list.length > 0) {
    return {
      isEnd: true,
      data: list.map(function (it, idx) {
        return {
          id: "kgpro_" + String(it.hash || idx),
          hash: String(it.hash || ""),
          title: String(it.songname || it.filename || q),
          artist: String(it.singername || ""),
          album: String(it.album_name || ""),
          duration: Number(it.duration) || 0
        };
      })
    };
  }
  const cands = await krcsSearch(q, 0, "");
  return {
    isEnd: true,
    data: cands.slice(0, 8).map(function (c, idx) {
      return {
        id: "kgc_" + String(c.id || idx),
        _krcId: String(c.id || ""),
        _accesskey: String(c.accesskey || ""),
        title: String(c.song || q),
        artist: String(c.singer || ""),
        album: "",
        duration: c.duration ? Math.round(Number(c.duration) / 1000) : 0
      };
    })
  };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  if (musicItem._krcId && musicItem._accesskey) {
    const direct = await downloadKugouLrc(musicItem._krcId, musicItem._accesskey);
    if (direct) return { rawLrc: direct };
  }
  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  const duration = Number(musicItem.duration) || 0;
  const hash = musicItem.hash || (String(musicItem.id || "").indexOf("kgpro_") === 0 ? String(musicItem.id).slice(6) : "");

  if (hash) {
    const cands = await krcsSearch((title + " " + artist).trim() || title, duration, hash);
    if (cands.length > 0) {
      const lrc = await downloadKugouLrc(cands[0].id, cands[0].accesskey);
      if (lrc) return { rawLrc: lrc };
    }
  }
  if (!title) return { rawLrc: "" };
  const kw = (title + " " + artist).trim();
  let cands = await krcsSearch(kw, duration, "");
  if (!cands.length && artist) cands = await krcsSearch(title, duration, "");
  if (cands.length > 0) {
    const lrc = await downloadKugouLrc(cands[0].id, cands[0].accesskey);
    if (lrc && lrc.length > 15) return { rawLrc: lrc };
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "KuGou Pro · Synced LRC",
  version: "1.1.0",
  author: "Meine",
  srcUrl: "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music/mf_lrc_kugou_pro.js",
  supportedSearchType: ["music", "lyric"],
  search: search,
  getLyric: getLyric
};
