"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
var DESKTOP_UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
var MIN_FULL_BYTES = 1200000;
var cachedSCClientId = null;

function cleanText(s) {
  return String(s || "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&apos;|&#39;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

function parseLooseJSON(txt) {
  if (txt && typeof txt === "object") return txt;
  var s = String(txt || "").trim();
  if (!s) return null;
  try { return JSON.parse(s); } catch (e) {}
  try {
    // KuWo r.s often returns single-quoted JSON
    return (new Function("return (" + s + ");"))();
  } catch (e) { return null; }
}

function kwCover(webPic) {
  var p = String(webPic || "").trim();
  if (!p) return "";
  if (p.indexOf("http") === 0) return p.replace(/^http:\/\//i, "https://");
  if (p.indexOf("120/") === 0) return "https://img4.kuwo.cn/star/albumcover/500/" + p.slice(4);
  return "https://img4.kuwo.cn/star/albumcover/" + p.replace(/^\/+/, "");
}

async function verifyAudio(url) {
  if (!url || url.indexOf("http") !== 0 || url.indexOf("/preview/") >= 0) return false;
  try {
    var r = await axios.head(url, { headers: { "User-Agent": UA }, validateStatus: function () { return true; }, timeout: 5500 });
    if (r.status < 200 || r.status >= 400) return false;
    var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
    var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
    if (ct.indexOf("text/html") >= 0 || ct.indexOf("application/json") >= 0) return false;
    if (cl > 0 && cl < MIN_FULL_BYTES) return false;
    return true;
  } catch (e) { return false; }
}

async function kwSearch(query, page) {
  var pn = Math.max(0, Number(page || 1) - 1);
  var res = await axios.get("https://search.kuwo.cn/r.s", {
    params: { all: query, ft: "music", rformat: "json", encoding: "utf8", rn: 30, pn: pn },
    headers: { "User-Agent": UA },
    timeout: 7000
  });
  var parsed = parseLooseJSON(res.data);
  var list = (parsed && Array.isArray(parsed.abslist)) ? parsed.abslist : [];
  return list.map(function (s) {
    var rid = String(s.MUSICRID || "").replace(/^MUSIC_/i, "");
    var title = cleanText(s.SONGNAME || s.NAME || "");
    var dur = Number(s.DURATION || 0);
    if (!rid || !title) return null;
    if (dur > 0 && dur < 90) return null; // Reject 30s-60s ringtone snippets
    if (/片段|铃声|试听/.test(title)) return null;
    return {
      id: rid,
      title: title,
      artist: cleanText(s.ARTIST || "KuWo"),
      album: cleanText(s.ALBUM || ""),
      artwork: kwCover(s.web_albumpic_short || s.hts_MVPIC || ""),
      duration: dur
    };
  }).filter(Boolean);
}

module.exports = {
  platform: "KuWo Hi-Fi (320k Full)",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "KuWo Hi-Fi Charts",
        data: [
          { id: "cpop_hot", title: "Nhạc Hoa & Douyin Hot 320k", description: "Các ca khúc Hoa ngữ & Douyin thịnh hành · Full Track", coverImg: "https://img4.kuwo.cn/star/albumcover/500/83/44/3835398153.jpg" },
          { id: "vpop_kw", title: "V-Pop & Nhạc Trẻ trên KuWo", description: "Tuyển chọn nhạc Việt & Pop châu Á Full Track", coverImg: "https://img4.kuwo.cn/star/albumcover/500/83/44/3835398153.jpg" },
          { id: "usuk_kw", title: "US-UK & K-Pop Hi-Fi", description: "Hit quốc tế Âu Mỹ & Hàn Quốc trên KuWo", coverImg: "https://img4.kuwo.cn/star/albumcover/500/83/44/3835398153.jpg" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "cpop_hot";
    var qMap = {
      cpop_hot: "周杰伦",
      vpop_kw: "Son Tung M-TP",
      usuk_kw: "Taylor Swift"
    };
    var list = await kwSearch(qMap[id] || qMap.cpop_hot, 1);
    return { isEnd: true, musicList: list };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var list = await kwSearch(q, Number(page || 1));
    return { isEnd: list.length < 15, data: list };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem || !musicItem.id) return null;
    var rid = String(musicItem.id).replace(/^MUSIC_/i, "");
    var preferFlac = quality === "super" || quality === "flac" || quality === "lossless";
    var quals = preferFlac ? ["flac", "320k", "128k"] : ["320k", "128k"];

    // 1) KXWA KuWo unified API
    for (var i = 0; i < quals.length; i++) {
      try {
        var r = await axios.get("https://yy.kxwa.top/lx/api/", {
          params: { source: "kw", id: rid, quality: quals[i] },
          headers: { "User-Agent": UA },
          timeout: 6500
        });
        var d = r.data;
        if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
        if (d && Number(d.code) === 200 && d.url && String(d.url).indexOf("http") === 0) {
          if (await verifyAudio(String(d.url))) {
            return { url: String(d.url), headers: { "User-Agent": UA } };
          }
        }
      } catch (e) {}
    }

    // 2) Cross-match NetEase Hi-Fi (KXWA / Bileizhen / GDStudio)
    try {
      var rawTitle = cleanText(musicItem.title || "").replace(/\([^)]*\)|\[[^\]]*\]|【[^】]*】/g, " ").trim() || cleanText(musicItem.title || "");
      var rawArtist = cleanText(musicItem.artist || "").split(/[\/,&]/)[0].trim();
      var q = cleanText(rawTitle + " " + rawArtist);
      var nr = await axios.post(
        "https://music.163.com/api/cloudsearch/pc",
        "s=" + encodeURIComponent(q) + "&type=1&offset=0&limit=3",
        { headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" }, timeout: 6000 }
      );
      var nd = nr.data;
      if (typeof nd === "string") { try { nd = JSON.parse(nd.trim()); } catch (e) {} }
      var first = nd && nd.result && Array.isArray(nd.result.songs) && nd.result.songs[0];
      if (first && first.id) {
        var kr = await axios.get("https://yy.kxwa.top/lx/api/", {
          params: { source: "wy", id: String(first.id), quality: preferFlac ? "flac" : "320k" },
          headers: { "User-Agent": UA },
          timeout: 6000
        });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && await verifyAudio(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
        var gr = await axios.get("https://music-api.gdstudio.xyz/api.php", {
          params: { types: "url", source: "netease", id: String(first.id), br: preferFlac ? "999" : "320" },
          headers: { "User-Agent": UA },
          timeout: 6000
        });
        var gd = gr.data;
        if (typeof gd === "string") { try { gd = JSON.parse(gd.trim()); } catch (e) {} }
        if (gd && gd.url && await verifyAudio(String(gd.url))) {
          return { url: String(gd.url), headers: { "User-Agent": UA } };
        }
        var br = await axios.get("https://api.bileizhen.top/api/netease", {
          params: { id: String(first.id), level: "exhigh" },
          headers: { "User-Agent": UA },
          maxRedirects: 0,
          validateStatus: function () { return true; },
          timeout: 6000
        });
        var loc = br.headers && (br.headers.location || br.headers.Location);
        if (loc && await verifyAudio(String(loc))) {
          return { url: String(loc), headers: { "User-Agent": UA } };
        }
      }
    } catch (e) {}

    // 3) SoundCloud Strict Full-Track fallback
    return await fallbackSoundCloud(musicItem.title || "", musicItem.artist || "");
  }
};

async function getSCClientId() {
  if (cachedSCClientId) return cachedSCClientId;
  try {
    var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 6000 });
    var scripts = String(htmlRes.data || "").match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
    var tail = scripts.slice(-4).reverse();
    for (var i = 0; i < tail.length; i++) {
      try {
        var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 5000 });
        var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
        if (m && m[1]) { cachedSCClientId = m[1]; return cachedSCClientId; }
      } catch (e) {}
    }
  } catch (e) {}
  return null;
}

async function fallbackSoundCloud(title, artist) {
  var cid = await getSCClientId();
  if (!cid) return null;
  try {
    var cleanTitle = cleanText(title).replace(/\([^)]*\)|\[[^\]]*\]|【[^】]*】/g, " ").trim() || cleanText(title);
    var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
      params: { q: cleanText(cleanTitle + " " + artist), limit: 8, client_id: cid },
      headers: { "User-Agent": DESKTOP_UA },
      timeout: 6500
    });
    var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
    for (var i = 0; i < col.length; i++) {
      var tr = col[i];
      if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
      if (Math.round(Number(tr.duration || 0) / 1000) < 60) continue;
      var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
      for (var j = 0; j < tcs.length; j++) {
        var tc = tcs[j];
        if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
        if (String((tc.format && tc.format.mime_type) || "").indexOf("ogg") >= 0) continue;
        var sep = tc.url.indexOf("?") >= 0 ? "&" : "?";
        var sr = await axios.get(tc.url + sep + "client_id=" + encodeURIComponent(cid), { headers: { "User-Agent": DESKTOP_UA }, timeout: 5500 });
        if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
          return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
        }
      }
    }
  } catch (e) {}
  return null;
}
