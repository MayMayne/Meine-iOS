"use strict";
const axios = require("axios");

const UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36";

function decodeEntities(s) {
  return String(s || "")
    .replace(/&#58;/g, ":")
    .replace(/&#46;/g, ".")
    .replace(/&#10;/g, "\n")
    .replace(/&#13;/g, "\r")
    .replace(/&#32;/g, " ")
    .replace(/&#38;|&amp;/g, "&")
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&#40;/g, "(")
    .replace(/&#41;/g, ")")
    .replace(/&#45;/g, "-")
    .replace(/&quot;/g, '"');
}

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac)[\)\]]/gi, "")
    .trim();
}

async function qqSearchSongs(keyword, limit) {
  try {
    const body = {
      comm: { ct: "19", cv: "1859", uin: "0" },
      req: {
        method: "DoSearchForQQMusicDesktop",
        module: "music.search.SearchCgiService",
        param: {
          grp: 1,
          num_per_page: limit || 8,
          page_num: 1,
          query: keyword,
          search_type: 0
        }
      }
    };
    const res = await axios.post("https://u.y.qq.com/cgi-bin/musicu.fcg", body, {
      headers: {
        "User-Agent": UA,
        "Referer": "https://y.qq.com/",
        "Content-Type": "application/json; charset=utf-8"
      },
      timeout: 6500
    });
    const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const list = d && d.req && d.req.data && d.req.data.body && d.req.data.body.song && d.req.data.body.song.list;
    return Array.isArray(list) ? list : [];
  } catch (e) {
    return [];
  }
}

async function fetchQQLyricByMid(songmid) {
  if (!songmid) return { rawLrc: "", translation: "" };
  try {
    const res = await axios.get("https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg", {
      params: {
        songmid: songmid,
        g_tk: "5381",
        format: "json",
        nobase64: "1"
      },
      headers: {
        "User-Agent": UA,
        "Referer": "https://y.qq.com/"
      },
      timeout: 6000
    });
    let d = res.data;
    if (typeof d === "string") {
      const m = d.match(/\{[\s\S]*\}/);
      d = m ? JSON.parse(m[0]) : JSON.parse(d);
    }
    const rawLrc = decodeEntities((d && d.lyric) || "").trim();
    const trans = decodeEntities((d && d.trans) || "").trim();
    if (rawLrc && trans && trans.indexOf("[0") >= 0) {
      return { rawLrc: rawLrc + "\n" + trans, translation: trans };
    }
    return { rawLrc: rawLrc, translation: "" };
  } catch (e) {
    return { rawLrc: "", translation: "" };
  }
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const songs = await qqSearchSongs(q, 10);
  const out = [];
  for (let i = 0; i < songs.length; i++) {
    const s = songs[i];
    if (!s || !s.mid) continue;
    const singers = Array.isArray(s.singer)
      ? s.singer.map(function (x) { return x && x.name; }).filter(Boolean).join(", ")
      : "";
    out.push({
      id: "qq_" + String(s.mid),
      songmid: String(s.mid),
      songid: String(s.id || ""),
      title: String(s.name || s.title || q),
      artist: singers,
      album: String((s.album && s.album.name) || ""),
      duration: Number(s.interval) || 0
    });
  }
  return { isEnd: true, data: out };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  let mid = musicItem.songmid || (String(musicItem.id || "").indexOf("qq_") === 0 ? String(musicItem.id).slice(3) : "");
  if (mid) {
    const direct = await fetchQQLyricByMid(mid);
    if (direct.rawLrc) return direct;
  }

  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const artist = String(musicItem.artist || musicItem.singer || "").trim();
  if (!title) return { rawLrc: "" };

  let songs = await qqSearchSongs((title + " " + artist).trim(), 6);
  if (!songs.length && artist) {
    songs = await qqSearchSongs(title, 6);
  }
  for (let i = 0; i < Math.min(songs.length, 3); i++) {
    if (!songs[i] || !songs[i].mid) continue;
    const lyr = await fetchQQLyricByMid(String(songs[i].mid));
    if (lyr.rawLrc && lyr.rawLrc.length > 15) return lyr;
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "QQ Music · Song Ngữ & LRC",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
