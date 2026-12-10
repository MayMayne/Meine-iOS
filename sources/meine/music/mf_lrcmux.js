"use strict";
const axios = require("axios");

const UA = "Meine-iOS/5.28 (https://github.com/MayMayne/Meine-iOS)";
const LRCMUX_BASE = "https://api.lrcmux.dev";

function fmtTime(ms) {
  const total = Math.max(0, Number(ms) || 0);
  const mins = Math.floor(total / 60000);
  const secs = Math.floor((total % 60000) / 1000);
  const cs = Math.floor((total % 1000) / 10);
  return (
    String(mins).padStart(2, "0") +
    ":" +
    String(secs).padStart(2, "0") +
    "." +
    String(cs).padStart(2, "0")
  );
}

function jsonLinesToEnhancedLrc(data) {
  if (!data || !Array.isArray(data.lines) || !data.lines.length) return "";
  const out = [];
  for (let i = 0; i < data.lines.length; i++) {
    const line = data.lines[i];
    if (!line) continue;
    const text = String(line.text || "").trim();
    if (!text) continue;
    const start = line.start;
    if (start === undefined || start === null) {
      out.push(text);
      continue;
    }
    const lineTag = "[" + fmtTime(start) + "]";
    if (Array.isArray(line.words) && line.words.length > 0) {
      let body = "";
      for (let w = 0; w < line.words.length; w++) {
        const wd = line.words[w];
        if (!wd) continue;
        const wt = String(wd.text || "");
        if (wd.start !== undefined && wd.start !== null) {
          body += "<" + fmtTime(wd.start) + ">" + wt;
        } else {
          body += wt;
        }
      }
      out.push(lineTag + body.trimEnd());
    } else {
      out.push(lineTag + text);
    }
  }
  return out.join("\n").trim();
}

async function search(query, page, type) {
  const q = String(query || "").trim();
  if (!q || (page && page > 1)) return { isEnd: true, data: [] };

  const out = [];
  const seen = {};

  // 1) Resolve canonical artist + title + ISRC via Deezer public search
  try {
    const res = await axios.get("https://api.deezer.com/search", {
      params: { q: q, limit: 6 },
      headers: { "User-Agent": UA },
      timeout: 7000
    });
    const list = (res && res.data && res.data.data) || [];
    for (let i = 0; i < list.length; i++) {
      const it = list[i];
      if (!it || !it.title) continue;
      const artist = (it.artist && it.artist.name) || "";
      const key = (it.title + "|" + artist).toLowerCase();
      if (seen[key]) continue;
      seen[key] = true;
      out.push({
        id: "lrcmux_" + String(it.id || i),
        title: String(it.title),
        artist: String(artist),
        album: (it.album && it.album.title) || "",
        duration: Number(it.duration) || 0,
        artwork: (it.album && (it.album.cover_medium || it.album.cover)) || "",
        isrc: it.isrc ? String(it.isrc) : ""
      });
    }
  } catch (e) {}

  // 2) Fallback: Apple iTunes Search API if Deezer returned nothing
  if (out.length === 0) {
    try {
      const res = await axios.get("https://itunes.apple.com/search", {
        params: { term: q, entity: "song", limit: 6 },
        headers: { "User-Agent": UA },
        timeout: 7000
      });
      const list = (res && res.data && res.data.results) || [];
      for (let i = 0; i < list.length; i++) {
        const it = list[i];
        if (!it || !it.trackName) continue;
        const artist = it.artistName || "";
        const key = (it.trackName + "|" + artist).toLowerCase();
        if (seen[key]) continue;
        seen[key] = true;
        out.push({
          id: "lrcmux_it_" + String(it.trackId || i),
          title: String(it.trackName),
          artist: String(artist),
          album: String(it.collectionName || ""),
          duration: it.trackTimeMillis ? Math.round(it.trackTimeMillis / 1000) : 0,
          artwork: String(it.artworkUrl100 || ""),
          isrc: ""
        });
      }
    } catch (e) {}
  }

  // 3) Direct query split fallback ("Artist - Title" or "Title Artist")
  if (out.length === 0) {
    let title = q;
    let artist = "";
    const dash = q.split(/\s+[-–—]\s+/);
    if (dash.length >= 2) {
      artist = dash[0].trim();
      title = dash.slice(1).join(" - ").trim();
    } else {
      const words = q.split(/\s+/);
      if (words.length >= 2) {
        artist = words[words.length - 1];
        title = words.slice(0, -1).join(" ");
      }
    }
    if (title && artist) {
      out.push({ id: "lrcmux_raw", title: title, artist: artist, album: "", duration: 0, isrc: "" });
    }
  }

  return { isEnd: true, data: out };
}

async function fetchLrcMux(params) {
  // Prefer format=lrc (returns word-timed enhanced LRC `[mm:ss.xx]<mm:ss.xx>word` directly!)
  try {
    const res = await axios.get(LRCMUX_BASE + "/get", {
      params: Object.assign({}, params, { format: "lrc" }),
      headers: { "User-Agent": UA },
      timeout: 8000
    });
    const text = typeof res.data === "string" ? res.data.trim() : "";
    if (text && (text.indexOf("[0") >= 0 || text.indexOf("\n") >= 0) && text.indexOf('"status":4') < 0) {
      return text;
    }
  } catch (e) {}

  // Fallback to format=json (supports word & line timing)
  try {
    const res = await axios.get(LRCMUX_BASE + "/get", {
      params: Object.assign({}, params, { format: "json" }),
      headers: { "User-Agent": UA },
      timeout: 8000
    });
    const obj = typeof res.data === "string" ? JSON.parse(res.data) : res.data;
    const lrc = jsonLinesToEnhancedLrc(obj);
    if (lrc) return lrc;
  } catch (e) {}

  return "";
}

async function getLyric(musicItem) {
  if (!musicItem) return { rawLrc: "" };
  const title = String(musicItem.title || "").trim();
  const artist = String(musicItem.artist || "").trim();
  const isrc = String(musicItem.isrc || "").trim();
  const duration = Number(musicItem.duration) || 0;

  let lrc = "";
  if (title && artist) {
    const p = { artist: artist, title: title };
    if (duration > 10) p.duration = Math.round(duration);
    lrc = await fetchLrcMux(p);
    if (!lrc && duration > 10) {
      lrc = await fetchLrcMux({ artist: artist, title: title });
    }
  }
  if (!lrc && isrc) {
    lrc = await fetchLrcMux({ isrc: isrc });
  }
  return { rawLrc: lrc || "" };
}

module.exports = {
  platform: "LrcMux (Word-Synced)",
  version: "1.0.0",
  author: "Meine",
  supportedSearchType: ["lyric", "music"],
  search: search,
  getLyric: getLyric
};
