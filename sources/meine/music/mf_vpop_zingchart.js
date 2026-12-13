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
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/\s+/g, " ")
    .trim();
}

function normText(s) {
  return cleanText(s)
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/đ/g, "d")
    .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
    .trim();
}

function upgradeZingCover(url) {
  var u = String(url || "").trim();
  if (!u) return "";
  if (u.indexOf("//") === 0) u = "https:" + u;
  else if (u.indexOf("http://") === 0) u = u.replace("http://", "https://");
  else if (u.indexOf("http") !== 0) u = "https://photo-resize-zmp3.zmdcdn.me/" + u.replace(/^\/+/, "");
  return u.replace(/\/w\d+_r1x1_/g, "/w600_r1x1_").replace(/\/w\d+\//g, "/w600/");
}

function upgradeAppleCover(url) {
  var u = String(url || "").trim();
  if (!u) return "";
  return u.replace(/\/\d+x\d+bb\.(jpg|png|webp)/i, "/600x600bb.$1");
}

function upgradeNetEaseCover(url) {
  var u = String(url || "").trim().replace(/^http:\/\//i, "https://");
  if (!u) return "";
  if (u.indexOf("?") < 0) return u + "?param=500y500";
  return u;
}

function upgradeSCCover(url) {
  var u = String(url || "").trim();
  if (!u) return "";
  return u.replace("-large.", "-t500x500.").replace("-t200x200.", "-t500x500.").replace("-badge.", "-t500x500.");
}

async function getSCClientId() {
  if (cachedSCClientId) return cachedSCClientId;
  try {
    var htmlRes = await axios.get("https://soundcloud.com", { headers: { "User-Agent": DESKTOP_UA }, timeout: 6500 });
    var html = String(htmlRes.data || "");
    var scripts = html.match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
    var tail = scripts.slice(-4).reverse();
    for (var i = 0; i < tail.length; i++) {
      try {
        var jsRes = await axios.get(tail[i], { headers: { "User-Agent": DESKTOP_UA }, timeout: 5500 });
        var m = String(jsRes.data || "").match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
        if (m && m[1]) {
          cachedSCClientId = m[1];
          return cachedSCClientId;
        }
      } catch (e) {}
    }
  } catch (e) {}
  return null;
}

async function searchNetEaseSongs(query, limit) {
  try {
    var res = await axios.post(
      "https://music.163.com/api/cloudsearch/pc",
      "s=" + encodeURIComponent(query) + "&type=1&offset=0&limit=" + (limit || 10),
      {
        headers: {
          "User-Agent": UA,
          "Referer": "https://music.163.com/",
          "Content-Type": "application/x-www-form-urlencoded"
        },
        timeout: 6500
      }
    );
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
    var raw = (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
    return raw.map(function (s) {
      return {
        id: s.id,
        name: s.name,
        artists: s.ar || s.artists || [],
        album: s.al || s.album || {},
        duration: s.dt || s.duration || 0
      };
    });
  } catch (e) {
    return [];
  }
}

async function resolveNetEaseFullURL(wyId, quality) {
  if (!wyId) return null;
  var preferLossless = quality === "super" || quality === "flac" || quality === "lossless";

  // 1) KXWA Hi-Fi API (JSON -> Direct NetEase CDN FLAC / 320k MP3)
  var kQuals = preferLossless ? ["flac", "320k"] : ["320k", "128k"];
  for (var i = 0; i < kQuals.length; i++) {
    try {
      var kr = await axios.get("https://yy.kxwa.top/lx/api/", {
        params: { source: "wy", id: String(wyId), quality: kQuals[i] },
        headers: { "User-Agent": UA },
        timeout: 6500
      });
      var kd = kr.data;
      if (typeof kd === "string") { try { kd = JSON.parse(kd); } catch (e) {} }
      if (kd && Number(kd.code) === 200 && kd.url && String(kd.url).indexOf("http") === 0) {
        var check = await verifyAudioSize(String(kd.url));
        if (check) return { url: String(kd.url), headers: { "User-Agent": UA } };
      }
    } catch (e) {}
  }

  // 2) Bileizhen Hi-Fi API (302 -> Direct NetEase CDN FLAC / 320k MP3)
  var bLevels = preferLossless ? ["lossless", "exhigh"] : ["exhigh", "standard"];
  for (var j = 0; j < bLevels.length; j++) {
    try {
      var br = await axios.get("https://api.bileizhen.top/api/netease", {
        params: { id: String(wyId), level: bLevels[j] },
        headers: { "User-Agent": UA },
        maxRedirects: 0,
        validateStatus: function () { return true; },
        timeout: 6500
      });
      var loc = br.headers && (br.headers.location || br.headers.Location);
      if (loc && String(loc).indexOf("http") === 0) {
        var ok = await verifyAudioSize(String(loc));
        if (ok) return { url: String(loc), headers: { "User-Agent": UA } };
      }
    } catch (e) {}
  }

  return null;
}

async function verifyAudioSize(url) {
  if (!url || url.indexOf("/preview/") >= 0) return false;
  try {
    var r = await axios.head(url, {
      headers: { "User-Agent": UA },
      validateStatus: function () { return true; },
      timeout: 5000
    });
    if (r.status < 200 || r.status >= 400) return false;
    var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
    var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
    if (ct.indexOf("text/html") >= 0 || ct.indexOf("application/json") >= 0) return false;
    if (cl > 0 && cl < MIN_FULL_BYTES) return false;
    return true;
  } catch (e) {
    return false;
  }
}

async function resolveSoundCloudStrictFull(title, artist, targetDur) {
  var cid = await getSCClientId();
  if (!cid) return null;
  var queries = [];
  var fullQ = cleanText((title || "") + " " + (artist || ""));
  if (fullQ) queries.push(fullQ);
  if (title && cleanText(title) !== fullQ) queries.push(cleanText(title));

  var nTitle = normText(title);
  var nArtist = normText(artist);
  var wantRemix = /remix|cover|karaoke|sped up|slowed|mix|lofi|live|acoustic/.test(normText(fullQ));

  for (var qi = 0; qi < queries.length; qi++) {
    try {
      var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
        params: { q: queries[qi], limit: 14, client_id: cid },
        headers: { "User-Agent": DESKTOP_UA },
        timeout: 7000
      });
      var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
      var best = null;
      var bestScore = -999;

      for (var i = 0; i < col.length; i++) {
        var tr = col[i];
        if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
        var durSec = Math.round(Number(tr.duration || 0) / 1000);
        if (durSec < 60) continue; // Strictly reject 30s previews / short clips

        var tcs = (tr.media && Array.isArray(tr.media.transcodings)) ? tr.media.transcodings : [];
        var pick = null;
        for (var j = 0; j < tcs.length; j++) {
          var tc = tcs[j];
          if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
          var mime = String((tc.format && tc.format.mime_type) || "");
          if (mime.indexOf("ogg") >= 0) continue;
          if (tc.format && tc.format.protocol === "progressive") { pick = tc; break; }
          if (!pick && tc.format && tc.format.protocol === "hls") pick = tc;
        }
        if (!pick) continue;

        var tNorm = normText(tr.title);
        var uNorm = normText((tr.user && tr.user.username) || "");
        var score = 0;
        if (tNorm === nTitle) score += 70;
        else if (nTitle && tNorm.indexOf(nTitle) >= 0) score += 45;
        else if (nTitle) {
          var words = nTitle.split(" ").filter(function (w) { return w.length >= 2; });
          var hits = 0;
          for (var wi = 0; wi < words.length; wi++) if (tNorm.indexOf(words[wi]) >= 0) hits++;
          if (words.length > 0) score += Math.round((hits / words.length) * 35);
        }
        if (nArtist) {
          var firstArtist = nArtist.split(",")[0].trim();
          if (firstArtist && (tNorm.indexOf(firstArtist) >= 0 || uNorm.indexOf(firstArtist) >= 0)) score += 30;
        }
        if (!wantRemix && /\b(karaoke|beat|instrumental|sped up|slowed|nightcore|8d|1 hour|nonstop|mashup|megamix|dj mix|cover|piano version)\b/.test(tNorm)) {
          score -= 50;
        }
        if (targetDur > 0) {
          var diff = Math.abs(durSec - targetDur);
          if (diff <= 12) score += 40;
          else if (diff <= 25) score += 20;
          else if (durSec > targetDur * 1.55) score -= 75;
          else if (diff > 55) score -= 35;
        } else if (durSec > 480) {
          score -= 40;
        }

        if (score > bestScore) {
          bestScore = score;
          best = pick;
        }
      }

      if (best && bestScore >= 10) {
        var sep = best.url.indexOf("?") >= 0 ? "&" : "?";
        var sr = await axios.get(best.url + sep + "client_id=" + encodeURIComponent(cid), {
          headers: { "User-Agent": DESKTOP_UA },
          timeout: 6500
        });
        if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
          return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
        }
      }
    } catch (e) {}
  }
  return null;
}

async function resolveBilibiliFullM4A(title, artist) {
  var q = cleanText((title || "") + " " + (artist || ""));
  if (!q) return null;
  try {
    var sr = await axios.get("https://api.bilibili.com/x/web-interface/search/type", {
      params: { search_type: "video", keyword: q, page: 1 },
      headers: { "User-Agent": DESKTOP_UA, "Referer": "https://www.bilibili.com/", "Cookie": "buvid3=meine-vpop-1" },
      timeout: 6500
    });
    var list = (sr.data && sr.data.data && Array.isArray(sr.data.data.result)) ? sr.data.data.result : [];
    for (var i = 0; i < Math.min(list.length, 4); i++) {
      var bvid = list[i].bvid;
      if (!bvid) continue;
      var vr = await axios.get("https://api.bilibili.com/x/web-interface/view", {
        params: { bvid: bvid },
        headers: { "User-Agent": DESKTOP_UA, "Referer": "https://www.bilibili.com/" },
        timeout: 5500
      });
      var cid = vr.data && vr.data.data && vr.data.data.cid;
      if (!cid) continue;
      var pr = await axios.get("https://api.bilibili.com/x/player/playurl", {
        params: { bvid: bvid, cid: cid, fnval: 16, fnver: 0, fourk: 0 },
        headers: { "User-Agent": DESKTOP_UA, "Referer": "https://www.bilibili.com/" },
        timeout: 6000
      });
      var audios = pr.data && pr.data.data && pr.data.data.dash && Array.isArray(pr.data.data.dash.audio) ? pr.data.data.dash.audio : [];
      if (audios.length > 0) {
        audios.sort(function (a, b) { return (b.bandwidth || 0) - (a.bandwidth || 0); });
        var au = audios[0].baseUrl || audios[0].base_url;
        if (au && String(au).indexOf("http") === 0) {
          return {
            url: String(au),
            headers: { "Referer": "https://www.bilibili.com/", "User-Agent": DESKTOP_UA }
          };
        }
      }
    }
  } catch (e) {}
  return null;
}

async function fetchZingChartTop100() {
  var res = await axios.get("https://mp3.zing.vn/xhr/chart-realtime", {
    params: { songId: 0, videoId: 0, albumId: 0, chart: "song", time: -1 },
    headers: { "User-Agent": UA, "Referer": "https://zingmp3.vn/" },
    timeout: 8000
  });
  var songs = (res.data && res.data.data && Array.isArray(res.data.data.song)) ? res.data.data.song : [];
  return songs.map(function (s) {
    return {
      id: "zing_" + String(s.id || s.code || ""),
      title: cleanText(s.title || s.name || ""),
      artist: cleanText(s.artists_names || (s.performer || "V-Pop")),
      album: cleanText((s.album && s.album.title) || "BXH #zingchart Top 100"),
      artwork: upgradeZingCover(s.thumbnail || (s.album && s.album.thumbnail) || ""),
      duration: Number(s.duration || 0),
      _zingLrc: s.lyric || "",
      _src: "zing"
    };
  }).filter(function (x) { return x.title; });
}

async function fetchAppleTopVN() {
  var res = await axios.get("https://rss.applemarketingtools.com/api/v2/vn/music/most-played/50/songs.json", {
    headers: { "User-Agent": UA },
    timeout: 8000
  });
  var rows = (res.data && res.data.feed && Array.isArray(res.data.feed.results)) ? res.data.feed.results : [];
  return rows.map(function (r) {
    return {
      id: "applevn_" + String(r.id || ""),
      title: cleanText(r.name || ""),
      artist: cleanText(r.artistName || "V-Pop"),
      album: cleanText(r.collectionName || "Top 50 Apple Music Việt Nam"),
      artwork: upgradeAppleCover(r.artworkUrl100 || ""),
      duration: 0,
      _src: "apple"
    };
  }).filter(function (x) { return x.title; });
}

async function fetchSCVietnamPlaylist(query, albumLabel) {
  var cid = await getSCClientId();
  if (!cid) return [];
  var res = await axios.get("https://api-v2.soundcloud.com/search/tracks", {
    params: { q: query, limit: 35, client_id: cid },
    headers: { "User-Agent": DESKTOP_UA },
    timeout: 7500
  });
  var col = (res.data && Array.isArray(res.data.collection)) ? res.data.collection : [];
  var out = [];
  for (var i = 0; i < col.length; i++) {
    var tr = col[i];
    if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
    var durSec = Math.round(Number(tr.duration || 0) / 1000);
    if (durSec < 90 || durSec > 600) continue;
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
    out.push({
      id: "sc_" + String(tr.id),
      title: cleanText(tr.title),
      artist: cleanText((tr.user && tr.user.username) || "V-Pop"),
      album: albumLabel,
      artwork: upgradeSCCover(tr.artwork_url || (tr.user && tr.user.avatar_url) || ""),
      duration: durSec,
      _scTranscode: pick.url,
      _src: "sc"
    });
  }
  return out;
}

module.exports = {
  platform: "BXH Nhạc Việt · ZingChart",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "Bảng Xếp Hạng Việt Nam",
        data: [
          {
            id: "zing_vn_100",
            title: "#zingchart Top 100 Việt Nam",
            description: "100 bài hát thịnh hành nhất Việt Nam cập nhật theo thời gian thực · Full Track 320k/FLAC",
            coverImg: "https://photo-zmp3.zmdcdn.me/cover/3/2/a/3/32a35f4d26ee56366397c09953f6c269.jpg"
          },
          {
            id: "apple_vn_50",
            title: "Top 50 Apple Music Việt Nam",
            description: "50 ca khúc được nghe nhiều nhất tại Việt Nam trên Apple Music · Full Track",
            coverImg: "https://is1-ssl.mzstatic.com/image/thumb/Features125/v4/94/0b/17/940b175f-022d-8f03-7d56-0b44f796a1fa/mza_11245659492344699770.png/600x600bb.jpg"
          },
          {
            id: "vpop_hot_ballad",
            title: "Nhạc Trẻ & Ballad Việt Hot",
            description: "Tuyển tập V-Pop Ballad, Indie & Hit Việt nghe trọn bài không giới hạn",
            coverImg: "https://photo-resize-zmp3.zmdcdn.me/w600_r1x1_jpeg/cover/8/3/6/c/836cf31f036fb8f89b78cfd07cd78d94.jpg"
          },
          {
            id: "vpop_lofi_chill",
            title: "V-Pop Lofi & Chill Đêm Khuya",
            description: "Nhạc Việt Lofi, Acoustic & Chill thư giãn Full Track",
            coverImg: "https://photo-resize-zmp3.zmdcdn.me/w600_r1x1_jpeg/cover/4/5/4/9/45493e859cdf749c75a722b23338b9c1.jpg"
          }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "zing_vn_100";
    var list = [];
    if (id === "zing_vn_100") {
      list = await fetchZingChartTop100();
      if (!list.length) list = await fetchAppleTopVN();
    } else if (id === "apple_vn_50") {
      list = await fetchAppleTopVN();
    } else if (id === "vpop_hot_ballad") {
      list = await fetchSCVietnamPlaylist("nhac tre viet nam ballad hot 2025 2026", "Nhạc Trẻ & Ballad Việt Hot");
    } else if (id === "vpop_lofi_chill") {
      list = await fetchSCVietnamPlaylist("vpop lofi chill acoustic viet nam", "V-Pop Lofi & Chill");
    }
    return {
      isEnd: true,
      musicList: list
    };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var results = [];
    var seen = {};

    // 1) ZingMP3 Autocomplete (Page 1: ultra-accurate Vietnamese song titles & artists)
    if (p === 1) {
      try {
        var zr = await axios.get("https://ac.zingmp3.vn/v1/web/ac-suggestions", {
          params: { num: 12, query: q },
          headers: { "User-Agent": UA, "Referer": "https://zingmp3.vn/" },
          timeout: 5500
        });
        var items = (zr.data && zr.data.data && Array.isArray(zr.data.data.items)) ? zr.data.data.items : [];
        for (var i = 0; i < items.length; i++) {
          var grp = items[i];
          var arr = Array.isArray(grp.suggestions) ? grp.suggestions : [];
          for (var j = 0; j < arr.length; j++) {
            var s = arr[j];
            if (Number(s.type) !== 1 || !s.title) continue;
            var art = Array.isArray(s.artists) ? s.artists.map(function (a) { return a.name; }).join(", ") : cleanText(s.artistsNames || "V-Pop");
            var k = normText(s.title) + "|" + normText(art);
            if (seen[k]) continue;
            seen[k] = true;
            results.push({
              id: "zing_" + String(s.id || s.encodeId || (i + "_" + j)),
              title: cleanText(s.title),
              artist: cleanText(art || "V-Pop"),
              album: "ZingMP3 Việt Nam",
              artwork: upgradeZingCover(s.thumb || s.thumbnail || ""),
              duration: Number(s.duration || 0),
              _src: "zing"
            });
          }
        }
      } catch (e) {}
    }

    // 2) NetEase Search (FLAC/320k catalog including V-Pop, US-UK, K-Pop, C-Pop)
    try {
      var neSongs = await searchNetEaseSongs(q, 15);
      for (var n = 0; n < neSongs.length; n++) {
        var ns = neSongs[n];
        var nArt = (ns.artists || []).map(function (a) { return a.name; }).join(", ") || "Unknown";
        var nk = normText(ns.name) + "|" + normText(nArt);
        if (seen[nk]) continue;
        seen[nk] = true;
        results.push({
          id: "wy_" + String(ns.id),
          title: cleanText(ns.name),
          artist: cleanText(nArt),
          album: cleanText((ns.album && ns.album.name) || ""),
          artwork: upgradeNetEaseCover((ns.album && ns.album.picUrl) || ""),
          duration: Math.round(Number(ns.duration || 0) / 1000),
          _wyId: String(ns.id),
          _src: "wy"
        });
      }
    } catch (e) {}

    // 3) SoundCloud Strict Full-Track Supplement (great for indie V-Pop / new VN releases)
    if (results.length < 10) {
      var scItems = await fetchSCVietnamPlaylist(q, "SoundCloud Full-Track");
      for (var c = 0; c < scItems.length; c++) {
        var sc = scItems[c];
        var sk = normText(sc.title) + "|" + normText(sc.artist);
        if (seen[sk]) continue;
        seen[sk] = true;
        results.push(sc);
      }
    }

    return {
      isEnd: p >= 2 || results.length < 10,
      data: results
    };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem) return null;
    var title = cleanText(musicItem.title || "");
    var artist = cleanText(musicItem.artist || "");
    var dur = Number(musicItem.duration || 0);

    // Fast path 1: Direct SoundCloud full transcoding
    if (musicItem._scTranscode) {
      var cid = await getSCClientId();
      if (cid) {
        try {
          var sep = musicItem._scTranscode.indexOf("?") >= 0 ? "&" : "?";
          var sr = await axios.get(musicItem._scTranscode + sep + "client_id=" + encodeURIComponent(cid), {
            headers: { "User-Agent": DESKTOP_UA },
            timeout: 6500
          });
          if (sr.data && sr.data.url && String(sr.data.url).indexOf("http") === 0) {
            return { url: String(sr.data.url), headers: { "User-Agent": DESKTOP_UA } };
          }
        } catch (e) {}
      }
    }

    // Fast path 2: Known NetEase ID -> KXWA/Bileizhen 320k/FLAC
    var wyId = musicItem._wyId || (String(musicItem.id || "").indexOf("wy_") === 0 ? String(musicItem.id).slice(3) : "");
    if (wyId) {
      var directNe = await resolveNetEaseFullURL(wyId, quality);
      if (directNe) return directNe;
    }

    // Waterfall 1: Match on NetEase -> KXWA / Bileizhen 320k/FLAC (best audio quality)
    var q = cleanText(title + " " + artist);
    var neList = await searchNetEaseSongs(q, 6);
    var nTitle = normText(title);
    var nArtist = normText(artist).split(",")[0].trim();
    var matchedWy = null;
    var bestNeScore = -999;
    for (var i = 0; i < neList.length; i++) {
      var s = neList[i];
      var st = normText(s.name);
      var sa = normText((s.artists || []).map(function (a) { return a.name; }).join(" "));
      var sdur = Math.round(Number(s.duration || 0) / 1000);
      var sc = 0;
      if (st === nTitle) sc += 60;
      else if (st.indexOf(nTitle) >= 0 || nTitle.indexOf(st) >= 0) sc += 35;
      if (nArtist && (sa.indexOf(nArtist) >= 0 || nArtist.indexOf(sa) >= 0)) sc += 30;
      if (dur > 0 && sdur > 0) {
        var diff = Math.abs(sdur - dur);
        if (diff <= 10) sc += 30;
        else if (diff <= 25) sc += 12;
        else if (diff > 55) sc -= 50;
      }
      if (sc > bestNeScore) {
        bestNeScore = sc;
        matchedWy = s;
      }
    }
    if (matchedWy && bestNeScore >= 35) {
      var neResolved = await resolveNetEaseFullURL(String(matchedWy.id), quality);
      if (neResolved) return neResolved;
    }

    // Waterfall 2: SoundCloud STRICT FULL-TRACK (100% hit rate for V-Pop & ZingChart)
    var scResolved = await resolveSoundCloudStrictFull(title, artist, dur);
    if (scResolved) return scResolved;

    // Waterfall 3: Bilibili Full M4A
    var biliResolved = await resolveBilibiliFullM4A(title, artist);
    if (biliResolved) return biliResolved;

    return null;
  },

  getLyric: async function (musicItem) {
    if (!musicItem) return null;
    // 1) Official ZingMP3 LRC if embedded from ZingChart
    if (musicItem._zingLrc && String(musicItem._zingLrc).indexOf("http") === 0) {
      try {
        var zr = await axios.get(String(musicItem._zingLrc), { headers: { "User-Agent": UA }, timeout: 5500 });
        if (zr.data && typeof zr.data === "string" && zr.data.indexOf("[0") >= 0) {
          return { rawLrc: zr.data };
        }
      } catch (e) {}
    }
    // 2) LrcMux Word-Synced ELRC
    try {
      var lr = await axios.get("https://api.lrcmux.dev/api/lyrics", {
        params: {
          title: cleanText(musicItem.title || ""),
          artist: cleanText(musicItem.artist || ""),
          duration: Number(musicItem.duration || 0) || undefined
        },
        headers: { "User-Agent": UA },
        timeout: 6000
      });
      var ld = lr.data;
      if (ld && typeof ld === "object") {
        var lrc = ld.ttml || ld.richSyncedLyrics || ld.yrc || ld.krc || ld.qrc || ld.elrc || ld.syncedLyrics || ld.lrc || ld.plainLyrics || "";
        if (lrc) return { rawLrc: String(lrc) };
      }
    } catch (e) {}
    return null;
  }
};
