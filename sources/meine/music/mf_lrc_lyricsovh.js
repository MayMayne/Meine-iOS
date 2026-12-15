"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.54 (https://github.com/MayMayne/Meine-iOS)";

function cleanNoise(s) {
  return String(s || "")
    .replace(/\.(mp3|flac|m4a|wav|aac|ogg|opus)$/i, "")
    .replace(/^\d{1,3}\s*[-._)]\s*/, "")
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric[s]?)|lyrics?\s*video|hd|4k|320\s*kbps|lossless|flac|feat\.?[^\)\]]*)[\)\]]/gi, "")
    .trim();
}

async function search(query, page, type) {
  const q = cleanNoise(query);
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const out = [];
  const seen = {};

  try {
    const res = await axios.get("https://itunes.apple.com/search", {
      params: { term: q, entity: "song", limit: 8 },
      headers: { "User-Agent": UA },
      timeout: 6000
    });
    const list = (res && res.data && res.data.results) || [];
    for (let i = 0; i < list.length; i++) {
      const it = list[i];
      if (!it || !it.trackName) continue;
      const artist = String(it.artistName || "");
      const key = (it.trackName + "|" + artist).toLowerCase();
      if (seen[key]) continue;
      seen[key] = true;
      out.push({
        id: "ovh_it_" + String(it.trackId || i),
        title: String(it.trackName),
        artist: artist,
        album: String(it.collectionName || ""),
        duration: it.trackTimeMillis ? Math.round(it.trackTimeMillis / 1000) : 0,
        artwork: String(it.artworkUrl100 || "")
      });
    }
  } catch (e) {}

  if (!out.length) {
    try {
      const res = await axios.get("https://api.deezer.com/search", {
        params: { q: q, limit: 8 },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      const list = (res && res.data && res.data.data) || [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.title) continue;
        const artist = String((it.artist && it.artist.name) || "");
        const key = (it.title + "|" + artist).toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;
        out.push({
          id: "ovh_dz_" + String(it.id || i),
          title: String(it.title),
          artist: artist,
          album: String((it.album && it.album.title) || ""),
          duration: Number(it.duration) || 0
        });
      }
    } catch (e) {}
  }

  return { isEnd: true, data: out };
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  const title = cleanNoise(musicItem.title || musicItem.name || "");
  const rawArtist = String(musicItem.artist || musicItem.singer || "").trim();
  const primaryArtist = rawArtist.split(/\s*(?:,|&|\/|\bfeat\.?|\bft\.?|\bx\b)\s*/i)[0].trim();
  if (!title) return { rawLrc: "" };

  // 1) Try synced LRC upgrade via LRCLIB first if available
  if (primaryArtist) {
    try {
      const lr = await axios.get("https://lrclib.net/api/get", {
        params: { track_name: title, artist_name: primaryArtist },
        headers: { "User-Agent": UA },
        timeout: 4500
      });
      const d = typeof lr.data === "string" ? JSON.parse(lr.data) : lr.data;
      if (d && d.syncedLyrics) {
        return { rawLrc: String(d.syncedLyrics).trim() };
      }
    } catch (e) {}
  }

  // 2) Official Lyrics.ovh REST API (`/v1/{artist}/{title}`)
  const artistCandidates = [primaryArtist, rawArtist].filter(Boolean);
  for (let i = 0; i < artistCandidates.length; i++) {
    try {
      const url = "https://api.lyrics.ovh/v1/" +
        encodeURIComponent(artistCandidates[i]) + "/" +
        encodeURIComponent(title);
      const res = await axios.get(url, {
        headers: { "User-Agent": UA },
        timeout: 5500
      });
      const d = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
      if (d && d.lyrics && String(d.lyrics).trim().length > 15) {
        return { rawLrc: String(d.lyrics).replace(/\r\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim() };
      }
    } catch (e) {}
  }

  return { rawLrc: "" };
}

module.exports = {
  platform: "Lyrics.ovh · US-UK & Global",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
