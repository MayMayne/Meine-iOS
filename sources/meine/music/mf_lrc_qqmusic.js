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

function foldText(s) {
  return String(s || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[đĐ]/g, "d")
    .toLowerCase()
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function artistMatches(targetArtist, candidateArtist) {
  const cleanTarget = String(targetArtist || "").replace(/\b(feat|ft|prod)\b.*$/i, "");
  const t = foldText(cleanTarget);
  const c = foldText(candidateArtist || "");
  if (!t) return true;
  if (!c) return false;
  if (c.indexOf(t) >= 0 || t.indexOf(c) >= 0) return true;
  const tTokens = t.split(/\s+/).filter(function (w) { return w.length >= 2; });
  const cTokens = c.split(/\s+/);
  return tTokens.length > 0 && tTokens.every(function (tok) { return cTokens.indexOf(tok) >= 0; });
}

function hasRealLyricLines(raw) {
  const txt = String(raw || "").trim();
  if (txt.length < 50) return false;
  const lines = txt.split(/\r?\n/);
  let real = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line || /^\[(?:ti|ar|al|by|offset|kana|total|language):/i.test(line)) continue;
    const stripped = line.replace(/^\[[0-9:.\-]+\]\s*/, "").trim();
    if (!stripped) continue;
    if (/^(?:作词|作曲|编曲|制作|混音|母带|录音|和声|吉他|贝斯|鼓|弦乐|监制|统筹|出品|发行|OP|SP|Lyrics?\s*by|Composed?\s*by|Produced?\s*by|Arranged?\s*by)\s*[:：]/i.test(stripped)) {
      continue;
    }
    real++;
    if (real >= 3) return true;
  }
  return false;
}

async function qqSearchSongs(keyword, limit) {
  const attempts = [
    {
      comm: {
        ct: "11",
        cv: "1003006",
        v: "1003006",
        os_ver: "15.0",
        phonetype: "iPhone16,2",
        tmeAppID: "qqmusic"
      },
      req: {
        method: "DoSearchForQQMusicLite",
        module: "music.search.SearchCgiService",
        param: {
          search_id: String(Math.floor(Math.random() * 9e15)),
          remoteplace: "search.ios.keyboard",
          grp: 1,
          highlight: 0,
          nqc_flag: 0,
          page_id: 1,
          num_per_page: limit || 10,
          page_num: 1,
          query: keyword,
          search_type: 0
        }
      }
    },
    {
      comm: { ct: 19, cv: "1859", uin: "0" },
      req: {
        method: "DoSearchForQQMusicDesktop",
        module: "music.search.SearchCgiService",
        param: {
          grp: 1,
          num_per_page: limit || 10,
          page_num: 1,
          query: keyword,
          search_type: 0
        }
      }
    }
  ];
  for (let m = 0; m < attempts.length; m++) {
    try {
      const res = await axios.post("https://u.y.qq.com/cgi-bin/musicu.fcg", attempts[m], {
        headers: {
          "User-Agent": UA,
          "Referer": "https://y.qq.com/",
          "Content-Type": "application/json"
        },
        timeout: 5500
      });
      const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      const b = d && d.req && d.req.data && d.req.data.body;
      const list = (b && Array.isArray(b.item_song) && b.item_song.length ? b.item_song : null)
        || (b && b.song && Array.isArray(b.song.list) && b.song.list.length ? b.song.list : null);
      if (list && list.length) return list;
    } catch (e) {}
  }
  return [];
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
      timeout: 5500
    });
    let d = res.data;
    if (typeof d === "string") {
      const m = d.match(/\{[\s\S]*\}/);
      d = m ? JSON.parse(m[0]) : JSON.parse(d);
    }
    const rawLrc = decodeEntities((d && d.lyric) || "").trim();
    const trans = decodeEntities((d && d.trans) || "").trim();
    if (!hasRealLyricLines(rawLrc)) return { rawLrc: "", translation: "" };
    if (rawLrc && trans && trans.indexOf("[0") >= 0) {
      return { rawLrc: rawLrc + "\n" + trans, translation: trans };
    }
    return { rawLrc: rawLrc, translation: "" };
  } catch (e) {
    return { rawLrc: "", translation: "" };
  }
}

function singersString(s) {
  return Array.isArray(s && s.singer)
    ? s.singer.map(function (x) { return x && x.name; }).filter(Boolean).join(", ")
    : "";
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const songs = await qqSearchSongs(q, 10);
  const out = [];
  for (let i = 0; i < songs.length; i++) {
    const s = songs[i];
    const mid = s && (s.mid || s.songmid);
    if (!mid) continue;
    const singers = singersString(s);
    out.push({
      id: "qq_" + String(mid),
      songmid: String(mid),
      songid: String(s.id || s.songid || ""),
      title: String(s.name || s.title || s.songname || q),
      artist: singers,
      album: String((s.album && s.album.name) || s.albumname || ""),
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

  let songs = await qqSearchSongs((title + " " + artist).trim(), 8);
  if (!songs.length && artist) {
    songs = await qqSearchSongs(title, 8);
  }
  if (artist) {
    songs = songs.filter(function (s) { return s && artistMatches(artist, singersString(s)); });
  }
  for (let i = 0; i < Math.min(songs.length, 4); i++) {
    const candMid = songs[i] && (songs[i].mid || songs[i].songmid);
    if (!candMid) continue;
    const lyr = await fetchQQLyricByMid(String(candMid));
    if (lyr.rawLrc) return lyr;
  }
  return { rawLrc: "" };
}

module.exports = {
  platform: "QQ Music · Song Ngữ & LRC",
  version: "1.1.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
