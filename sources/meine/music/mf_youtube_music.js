"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var MIN_FULL_BYTES = 1200000;
var cachedSCClientId = null;

function cleanText(s) {
  return String(s || "")
    .replace(/<[^>]+>/g, "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function cleanSongTitle(raw) {
  var t = cleanText(raw)
    .replace(/\s*[\(\[](?:official\s*(?:music\s*)?(?:video|mv|audio|lyric(?:s)?)|lyrics?\s*video|visualizer|hd|4k|audio|mv)[\)\]]/gi, "")
    .replace(/\s*\|\s*.*$/, "")
    .trim();
  var dash = t.indexOf(" - ");
  if (dash > 0 && dash < 35) {
    var rhs = t.slice(dash + 3).trim();
    if (rhs.length >= 2) return rhs;
  }
  return t;
}

function normText(s) {
  return cleanSongTitle(s)
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/đ/g, "d")
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function parseDurationText(txt) {
  var parts = String(txt || "").trim().split(":").map(function (n) { return parseInt(n, 10) || 0; });
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return 0;
}

function walkRenderers(node, out) {
  if (!node || typeof node !== "object") return;
  if (node.videoRenderer && node.videoRenderer.videoId) {
    out.push(node.videoRenderer);
    return;
  }
  if (Array.isArray(node)) {
    for (var i = 0; i < node.length; i++) walkRenderers(node[i], out);
  } else {
    var keys = Object.keys(node);
    for (var k = 0; k < keys.length; k++) walkRenderers(node[keys[k]], out);
  }
}

async function searchYTM(query) {
  try {
    var res = await axios.post(
      "https://www.youtube.com/youtubei/v1/search?prettyPrint=false",
      {
        context: { client: { clientName: "WEB", clientVersion: "2.20241126.01.00", hl: "vi", gl: "VN" } },
        query: cleanText(query),
        params: "EgIQAQ%3D%3D"
      },
      { headers: { "Content-Type": "application/json", "User-Agent": DESKTOP_UA }, timeout: 8000 }
    );
    var vrs = [];
    walkRenderers(res.data, vrs);
    var seen = {}, list = [];
    for (var i = 0; i < vrs.length; i++) {
      var v = vrs[i];
      var vid = String(v.videoId || "");
      if (!vid || seen[vid]) continue;
      seen[vid] = true;
      var dur = parseDurationText(v.lengthText && v.lengthText.simpleText);
      var rawTitle = (v.title && v.title.runs && v.title.runs.map(function (r) { return r.text; }).join("")) || "";
      if (!rawTitle) continue;
      if (dur > 0 && (dur < 60 || dur > 540)) continue; // skip <60s previews and >9m mashup compilations
      if (/tuyển tập|liên khúc|những bản hit|full album|1 hour/i.test(rawTitle)) continue;
      var artist = (v.ownerText && v.ownerText.runs && v.ownerText.runs[0] && v.ownerText.runs[0].text) || "YouTube Music";
      artist = artist.replace(/\s*-\s*Topic$/i, "").replace(/\s*Official$/i, "").trim();
      var thumbs = (v.thumbnail && Array.isArray(v.thumbnail.thumbnails)) ? v.thumbnail.thumbnails : [];
      var art = thumbs.length ? String(thumbs[thumbs.length - 1].url || "") : ("https://i.ytimg.com/vi/" + vid + "/hqdefault.jpg");
      list.push({
        id: "yt_" + vid,
        videoId: vid,
        title: cleanText(rawTitle),
        artist: cleanText(artist),
        album: "YouTube Music",
        artwork: art,
        duration: dur
      });
    }
    return list;
  } catch (e) { return []; }
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0) return false;
  try {
    var r = await axios.head(url, { headers: { "User-Agent": UA }, validateStatus: function () { return true; }, timeout: 5000 });
    if (r.status < 200 || r.status >= 400) return false;
    var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
    var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
    if (ct.indexOf("text/html") >= 0 || ct.indexOf("application/json") >= 0) return false;
    if (cl > 0 && cl < MIN_FULL_BYTES) return false;
    return true;
  } catch (e) { return false; }
}

async function resolveViaNetEaseHiFi(title, artist, targetDur, quality) {
  var cTitle = cleanSongTitle(title);
  var queries = [cleanText(cTitle + " " + artist), cTitle];
  for (var qi = 0; qi < queries.length; qi++) {
    var q = queries[qi];
    if (!q) continue;
    try {
      var res = await axios.post(
        "https://music.163.com/api/cloudsearch/pc",
        "s=" + encodeURIComponent(q) + "&type=1&offset=0&limit=6",
        { headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" }, timeout: 6500 }
      );
      var d = res.data;
      if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
      var songs = (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
      if (!songs.length) continue;
      var nTitle = normText(cTitle);
      var best = null, bestScore = -999;
      for (var i = 0; i < songs.length; i++) {
        var s = songs[i];
        var st = normText(s.name);
        var sc = (st === nTitle) ? 65 : (nTitle && (st.indexOf(nTitle) >= 0 || nTitle.indexOf(st) >= 0) ? 40 : 15);
        var dur = Math.round(Number(s.dt || s.duration || 0) / 1000);
        if (targetDur > 0 && dur > 0) {
          var diff = Math.abs(dur - targetDur);
          if (diff <= 5) sc += 38;
          else if (diff <= 12) sc += 20;
          else if (diff <= 20) sc -= 10;
          else if (diff <= 35) sc -= 45;
          else sc -= 95;
        }
        if (sc > bestScore) { bestScore = sc; best = s; }
      }
      if (!best || bestScore < 25) continue;
      var wyId = String(best.id);
      var kQuals = (quality === "super" || quality === "flac") ? ["flac", "320k"] : ["320k", "128k"];
      for (var k = 0; k < kQuals.length; k++) {
        try {
          var kr = await axios.get("https://yy.kxwa.top/lx/api/", { params: { source: "wy", id: wyId, quality: kQuals[k] }, headers: { "User-Agent": UA }, timeout: 6000 });
          var kd = kr.data;
          if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
          if (kd && Number(kd.code) === 200 && kd.url && await verifyAudioSize(String(kd.url))) {
            return { url: String(kd.url), headers: { "User-Agent": UA } };
          }
        } catch (e) {}
      }
    // Skipped defunct NetEase redirector fallback
    } catch (e) {}
  }
  return null;
}

function isTitleMatch(wantTitle, candTitle) {
  var wt = normText(wantTitle);
  var ct = normText(candTitle);
  if (!wt || !ct) return false;
  if (ct === wt || ct.indexOf(wt) >= 0 || wt.indexOf(ct) >= 0) return true;
  var wToks = wt.split(/\s+/).filter(function (w) { return w.length >= 2; });
  if (!wToks.length) return false;
  var hits = 0;
  for (var i = 0; i < wToks.length; i++) if (ct.indexOf(wToks[i]) >= 0) hits++;
  return hits * 2 >= wToks.length;
}

async function resolveViaKuWo(title, artist) {
  var cTitle = cleanSongTitle(title);
  var q = cleanText(cTitle + " " + artist);
  try {
    var r = await axios.get("https://search.kuwo.cn/r.s", {
      params: { all: q, ft: "music", rformat: "json", encoding: "utf8", pn: 0, rn: 6, vipver: 1, client: "kt" },
      headers: { "User-Agent": UA, "Referer": "https://www.kuwo.cn/" },
      timeout: 6000
    });
    var raw = typeof r.data === "string" ? r.data : JSON.stringify(r.data || {});
    var parsed = JSON.parse(raw.replace(/'/g, '"'));
    var list = parsed && Array.isArray(parsed.abslist) ? parsed.abslist : [];
    for (var i = 0; i < Math.min(5, list.length); i++) {
      var candTitle = String(list[i].SONGNAME || list[i].NAME || "");
      if (!isTitleMatch(cTitle, candTitle)) continue;
      var rid = String(list[i].MUSICRID || "").replace(/^MUSIC_/, "");
      if (!rid) continue;
      try {
        var kr = await axios.get("https://yy.kxwa.top/lx/api/", { params: { source: "kw", id: rid, quality: "320k" }, headers: { "User-Agent": UA }, timeout: 6000 });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && await verifyAudioSize(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
      } catch (e2) {}
    }
  } catch (e) {}
  return null;
}

async function getSCClientId() {
  if (cachedSCClientId) return cachedSCClientId;
  try {
    var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 6500 });
    var scripts = String(htmlRes.data || "").match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
    var tail = scripts.slice(-4).reverse();
    for (var i = 0; i < tail.length; i++) {
      try {
        var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 5500 });
        var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
        if (m && m[1]) { cachedSCClientId = m[1]; return cachedSCClientId; }
      } catch (e) {}
    }
  } catch (e) {}
  return null;
}

async function resolveViaSoundCloudFull(title, artist) {
  var cid = await getSCClientId();
  if (!cid) return null;
  var cTitle = cleanSongTitle(title);
  var q = cleanText(cTitle + " " + artist);
  var nTitle = normText(cTitle);
  var nArtist = normText(artist).split(",")[0].trim();
  try {
    var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
      params: { q: q, limit: 12, client_id: cid },
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 7000
    });
    var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
    var best = null, bestScore = -999;
    for (var i = 0; i < col.length; i++) {
      var tr = col[i];
      if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
      if (Math.round(Number(tr.duration || 0) / 1000) < 60) continue;
      if (!isTitleMatch(cTitle, tr.title || "")) continue;
      var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
      var pick = null;
      for (var j = 0; j < tcs.length; j++) {
        var tc = tcs[j];
        if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
        if (String((tc.format && tc.format.mime_type) || "").indexOf("ogg") >= 0) continue;
        if (tc.format && tc.format.protocol === "progressive") { pick = tc; break; }
        if (!pick && tc.format && tc.format.protocol === "hls") pick = tc;
      }
      if (!pick) continue;
      var tNorm = normText(tr.title);
      var uNorm = normText((tr.user && tr.user.username) || "");
      var sc = (tNorm === nTitle) ? 70 : (nTitle && tNorm.indexOf(nTitle) >= 0 ? 45 : 25);
      if (nArtist && (tNorm.indexOf(nArtist) >= 0 || uNorm.indexOf(nArtist) >= 0)) sc += 30;
      if (sc > bestScore) { bestScore = sc; best = pick; }
    }
    if (!best || bestScore < 25) return null;
    var sep = best.url.indexOf("?") >= 0 ? "&" : "?";
    var sr = await axios.get(best.url + sep + "client_id=" + encodeURIComponent(cid), { headers: { "User-Agent": DESKTOP_UA }, timeout: 6000 });
    if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
      return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
    }
  } catch (e) {}
  return null;
}

module.exports = {
  platform: "YouTube Music",
  author: "Meine Audio Team",
  version: "1.0.1",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "YouTube Music Việt Nam & Toàn Cầu",
        data: [
          {
            id: "yt_vpop",
            title: "V-Pop Thịnh Hành YouTube VN",
            q: "Sơn Tùng M-TP HIEUTHUHAI Official Music Video",
            description: "Các ca khúc V-Pop lượt xem cao nhất trên YouTube Việt Nam · Full Track",
            coverImg: "https://i.ytimg.com/vi/6t-MjBazs3o/hqdefault.jpg"
          },
          {
            id: "yt_vinahouse",
            title: "Nhạc Trẻ Remix & Vinahouse Hot",
            q: "Tăng Duy Tân Hòa Minzy Official Audio",
            description: "Remix sôi động & Hit V-Pop Việt Nam · Full Track",
            coverImg: "https://i.ytimg.com/vi/xypzMU5mMPY/hqdefault.jpg"
          },
          {
            id: "yt_lofi_vn",
            title: "Lofi & Ballad Chill Việt Nam",
            q: "Đen Vâu Vũ Hà Anh Tuấn Official MV",
            description: "Ballad Acoustic & Rap Chill Việt Nam thịnh hành",
            coverImg: "https://i.ytimg.com/vi/FN7ALfpGxiI/hqdefault.jpg"
          },
          {
            id: "yt_global",
            title: "US-UK & Global Top Music",
            q: "Taylor Swift The Weeknd Official Audio",
            description: "Nhạc quốc tế mới phát hành nổi bật trên YouTube Music",
            coverImg: "https://i.ytimg.com/vi/kffacxfA7G4/hqdefault.jpg"
          }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var q = (topListItem && topListItem.q) || "Sơn Tùng M-TP Official MV";
    var list = await searchYTM(q);
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    if (Number(page || 1) > 1) return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var list = await searchYTM(q + " Official Audio");
    if (!list.length) list = await searchYTM(q);
    return { isEnd: true, data: list };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem) return null;
    var title = cleanSongTitle(musicItem.title || "");
    var artist = cleanText(musicItem.artist || "");
    var dur = Number(musicItem.duration || 0);

    var ne = await resolveViaNetEaseHiFi(title, artist, dur, quality);
    if (ne) return ne;

    var kw = await resolveViaKuWo(title, artist);
    if (kw) return kw;

    var sc = await resolveViaSoundCloudFull(title, artist);
    if (sc) return sc;

    var scTitle = await resolveViaSoundCloudFull(title, "");
    if (scTitle) return scTitle;

    return null;
  },

  getLyric: async function (musicItem) {
    if (!musicItem) return null;
    try {
      var lr = await axios.get("https://api.lrc.cx/jsonapi", {
        params: { title: cleanSongTitle(musicItem.title || ""), artist: cleanText(musicItem.artist || ""), duration: Number(musicItem.duration || 0) || undefined },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      var ld = lr.data;
      if (Array.isArray(ld) && ld[0] && (ld[0].lrc_ttml || ld[0].lrc)) return { rawLrc: String(ld[0].lrc_ttml || ld[0].lrc) };
      if (typeof ld === "string" && ld.trim().length > 15) return { rawLrc: ld.trim() };
      if (ld && typeof ld === "object") {
        var lrc = ld.lrc_ttml || ld.ttml || ld.richSyncedLyrics || ld.yrc || ld.krc || ld.qrc || ld.elrc || ld.syncedLyrics || ld.lrc || ld.plainLyrics || "";
        if (lrc) return { rawLrc: String(lrc) };
      }
    } catch (e) {}
    return null;
  }
};
