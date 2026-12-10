/*!
 * @name         Meine Hi-Fi Full-Track Resolver
 * @description  Multi-engine 320k MP3 & Lossless FLAC full-track resolver (KXWA + Bileizhen + SoundCloud Strict Full). Zero 30s previews.
 * @version      1.0.0
 * @author       Meine Audio Team
 */

(function () {
  var lx = globalThis.lx;
  if (!lx) return;
  var EVENT_NAMES = lx.EVENT_NAMES;
  var request = lx.request;
  var on = lx.on;
  var send = lx.send;

  var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";
  var MIN_FULL_BYTES = 1200000; // >= 1.2MB guarantees full track, never 30s preview (~460KB)
  var cachedSCClientId = null;

  function httpReq(url, opts) {
    return new Promise(function (resolve) {
      try {
        request(url, opts || { method: "GET", timeout: 7500, headers: { "User-Agent": UA } }, function (err, resp, body) {
          if (err || !resp) return resolve({ status: 0, headers: {}, body: null, raw: "" });
          resolve({
            status: Number(resp.statusCode || 0),
            headers: resp.headers || {},
            body: body !== undefined ? body : resp.body,
            raw: resp.raw || ""
          });
        });
      } catch (e) {
        resolve({ status: 0, headers: {}, body: null, raw: "" });
      }
    });
  }

  function normText(s) {
    return String(s || "")
      .toLowerCase()
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .replace(/đ/g, "d")
      .replace(/[^a-z0-9\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]+/g, " ")
      .trim();
  }

  function parseIntervalSec(val) {
    if (typeof val === "number" && val > 0) return val > 10000 ? Math.round(val / 1000) : Math.round(val);
    var s = String(val || "").trim();
    var m = s.match(/^(\d+):(\d+)$/);
    if (m) return parseInt(m[1], 10) * 60 + parseInt(m[2], 10);
    return 0;
  }

  function mapQualityToKxwa(type) {
    var t = String(type || "320k").toLowerCase();
    if (t.indexOf("flac") >= 0 || t === "hires" || t === "lossless" || t === "sq") return ["flac", "320k"];
    return ["320k", "128k"];
  }

  function mapQualityToBileizhen(type) {
    var t = String(type || "320k").toLowerCase();
    if (t.indexOf("flac") >= 0 || t === "hires" || t === "lossless" || t === "sq") return ["lossless", "exhigh"];
    return ["exhigh", "standard"];
  }

  function verifyFullAudioURL(url) {
    if (!url || typeof url !== "string" || url.indexOf("http") !== 0) return Promise.resolve(false);
    if (url.indexOf("/preview/") >= 0 || url.indexOf("p.scdn.co/mp3-preview") >= 0 || url.indexOf("cdnt-preview.dzcdn.net") >= 0) {
      return Promise.resolve(false);
    }
    return httpReq(url, { method: "HEAD", timeout: 5500, headers: { "User-Agent": UA } }).then(function (r) {
      if (r.status < 200 || r.status >= 400) return false;
      var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
      var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
      if (ct.indexOf("text/html") >= 0 || ct.indexOf("application/json") >= 0) return false;
      if (cl > 0 && cl < MIN_FULL_BYTES) return false;
      return true;
    });
  }

  function tryKxwa(source, id, type) {
    if (!id) return Promise.resolve(null);
    var qualities = mapQualityToKxwa(type);
    var idx = 0;
    function next() {
      if (idx >= qualities.length) return Promise.resolve(null);
      var q = qualities[idx++];
      var u = "https://yy.kxwa.top/lx/api/?source=" + encodeURIComponent(source) + "&id=" + encodeURIComponent(String(id)) + "&quality=" + encodeURIComponent(q);
      return httpReq(u, { method: "GET", timeout: 6500, headers: { "User-Agent": UA } }).then(function (r) {
        var b = r.body;
        if (typeof b === "string" && b.charAt(0) === "{") {
          try { b = JSON.parse(b); } catch (e) {}
        }
        if (b && Number(b.code) === 200 && b.url && String(b.url).indexOf("http") === 0) {
          var audioUrl = String(b.url);
          return verifyFullAudioURL(audioUrl).then(function (ok) {
            return ok ? audioUrl : next();
          });
        }
        return next();
      });
    }
    return next();
  }

  function tryBileizhen(wyId, type) {
    if (!wyId) return Promise.resolve(null);
    var levels = mapQualityToBileizhen(type);
    var idx = 0;
    function next() {
      if (idx >= levels.length) return Promise.resolve(null);
      var lv = levels[idx++];
      var apiUrl = "https://api.bileizhen.top/api/netease?id=" + encodeURIComponent(String(wyId)) + "&level=" + encodeURIComponent(lv);
      // HEAD follows 302 to NetEase CDN and checks Content-Length >= 1.2MB without downloading audio bytes
      return httpReq(apiUrl, { method: "HEAD", timeout: 6500, headers: { "User-Agent": UA } }).then(function (r) {
        var cl = Number((r.headers && (r.headers["content-length"] || r.headers["Content-Length"])) || 0);
        var ct = String((r.headers && (r.headers["content-type"] || r.headers["Content-Type"])) || "").toLowerCase();
        if (r.status === 200 && cl >= MIN_FULL_BYTES && ct.indexOf("text/html") < 0) {
          return apiUrl;
        }
        return next();
      });
    }
    return next();
  }

  function searchNetEaseId(name, singer, targetDur) {
    var q = (String(name || "") + " " + String(singer || "")).trim();
    if (!q) return Promise.resolve(null);
    return httpReq("https://music.163.com/api/cloudsearch/pc", {
      method: "POST",
      timeout: 6000,
      headers: {
        "User-Agent": UA,
        "Referer": "https://music.163.com/",
        "Content-Type": "application/x-www-form-urlencoded"
      },
      body: "s=" + encodeURIComponent(q) + "&type=1&offset=0&limit=6"
    }).then(function (r) {
      var b = r.body;
      if (typeof b === "string" && b.trim().charAt(0) === "{") {
        try { b = JSON.parse(b.trim()); } catch (e) {}
      }
      var songs = b && b.result && Array.isArray(b.result.songs) ? b.result.songs : [];
      if (!songs.length) return null;
      var nTitle = normText(name);
      var nArtist = normText(singer);
      var best = null;
      var bestScore = -999;
      for (var i = 0; i < songs.length; i++) {
        var s = songs[i];
        var st = normText(s.name);
        var artArr = s.ar || s.artists || [];
        var sa = normText(artArr.map(function (a) { return a.name; }).join(" "));
        var dur = Math.round(Number(s.dt || s.duration || 0) / 1000);
        var score = 0;
        if (st === nTitle) score += 60;
        else if (st.indexOf(nTitle) >= 0 || nTitle.indexOf(st) >= 0) score += 35;
        if (nArtist && (sa.indexOf(nArtist) >= 0 || nArtist.indexOf(sa) >= 0)) score += 30;
        if (targetDur > 0 && dur > 0) {
          var diff = Math.abs(dur - targetDur);
          if (diff <= 10) score += 25;
          else if (diff <= 25) score += 10;
          else if (diff > 60) score -= 40;
        }
        if (score > bestScore) {
          bestScore = score;
          best = s;
        }
      }
      return best && bestScore >= 20 ? String(best.id) : null;
    });
  }

  function getSCClientId() {
    if (cachedSCClientId) return Promise.resolve(cachedSCClientId);
    return httpReq("https://soundcloud.com", { method: "GET", timeout: 6000, headers: { "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36" } }).then(function (r) {
      var html = String(r.raw || r.body || "");
      var scripts = html.match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"']+\.js/g) || [];
      var targets = scripts.slice(-4).reverse();
      var idx = 0;
      function scanNext() {
        if (idx >= targets.length) return Promise.resolve(null);
        return httpReq(targets[idx++], { method: "GET", timeout: 5500, headers: { "User-Agent": UA } }).then(function (jr) {
          var js = String(jr.raw || jr.body || "");
          var m = js.match(/client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']/);
          if (m && m[1]) {
            cachedSCClientId = m[1];
            return m[1];
          }
          return scanNext();
        });
      }
      return scanNext();
    });
  }

  function trySoundCloudStrictFull(name, singer, targetDur) {
    var q = (String(name || "") + " " + String(singer || "")).trim();
    if (!q) return Promise.resolve(null);
    return getSCClientId().then(function (cid) {
      if (!cid) return null;
      var u = "https://api-v2.soundcloud.com/search/tracks?q=" + encodeURIComponent(q) + "&limit=12&client_id=" + encodeURIComponent(cid);
      return httpReq(u, { method: "GET", timeout: 6500, headers: { "User-Agent": UA } }).then(function (r) {
        var b = r.body;
        if (typeof b === "string" && b.charAt(0) === "{") { try { b = JSON.parse(b); } catch (e) {} }
        var col = b && Array.isArray(b.collection) ? b.collection : [];
        var nQ = normText(q);
        var nTitle = normText(name);
        var nArtist = normText(singer);
        var wantRemix = /remix|cover|karaoke|sped up|slowed|mix|lofi|live/.test(nQ);
        var best = null;
        var bestScore = -999;

        for (var i = 0; i < col.length; i++) {
          var tr = col[i];
          if (!tr || tr.policy === "SNIP" || tr.monetization_model === "SUB_HIGH_TIER") continue;
          var durSec = Math.round(Number(tr.duration || 0) / 1000);
          if (durSec < 60) continue; // Reject 30s previews / tiny clips
          var tcs = tr.media && Array.isArray(tr.media.transcodings) ? tr.media.transcodings : [];
          var pick = null;
          for (var j = 0; j < tcs.length; j++) {
            var tc = tcs[j];
            if (!tc || !tc.url || tc.url.indexOf("/preview/") >= 0) continue;
            var mime = String((tc.format && tc.format.mime_type) || "");
            if (mime.indexOf("ogg") >= 0) continue; // iOS AVPlayer doesn't play ogg
            if (tc.format && tc.format.protocol === "progressive") { pick = tc; break; }
            if (!pick && tc.format && tc.format.protocol === "hls") pick = tc;
          }
          if (!pick) continue;

          var tNorm = normText(tr.title);
          var uNorm = normText((tr.user && tr.user.username) || "");
          var score = 0;
          if (tNorm === nTitle) score += 60;
          else if (nTitle && tNorm.indexOf(nTitle) >= 0) score += 40;
          if (nArtist && (tNorm.indexOf(nArtist) >= 0 || uNorm.indexOf(nArtist) >= 0)) score += 25;
          if (!wantRemix && /\b(karaoke|beat|instrumental|sped up|slowed|nightcore|8d|1 hour|mix|nonstop|mashup|cover)\b/.test(tNorm)) {
            score -= 45;
          }
          if (targetDur > 0) {
            var diff = Math.abs(durSec - targetDur);
            if (diff <= 15) score += 35;
            else if (diff <= 30) score += 15;
            else if (durSec > targetDur * 1.6) score -= 60;
            else if (diff > 60) score -= 30;
          } else if (durSec > 600) {
            score -= 35; // Penalize long DJ sets when searching normal songs
          }
          if (score > bestScore) {
            bestScore = score;
            best = { tc: pick, durSec: durSec };
          }
        }
        if (!best || bestScore < 5) return null;
        var sep = best.tc.url.indexOf("?") >= 0 ? "&" : "?";
        return httpReq(best.tc.url + sep + "client_id=" + encodeURIComponent(cid), { method: "GET", timeout: 6000, headers: { "User-Agent": UA } }).then(function (sr) {
          var sb = sr.body;
          if (typeof sb === "string" && sb.charAt(0) === "{") { try { sb = JSON.parse(sb); } catch (e) {} }
          return sb && sb.url && String(sb.url).indexOf("http") === 0 ? String(sb.url) : null;
        });
      });
    });
  }

  on(EVENT_NAMES.request, function (req) {
    var source = String((req && req.source) || "wy").toLowerCase();
    var action = String((req && req.action) || "musicUrl");
    var info = (req && req.info) || {};
    if (action !== "musicUrl") return Promise.reject(new Error("Unsupported action"));

    var quality = String(info.type || "320k");
    var m = info.musicInfo || {};
    var songId = String(m.songmid || m.id || m.hash || "").trim();
    var name = String(m.name || m.title || "").trim();
    var singer = String(m.singer || m.artist || "").trim();
    var durSec = parseIntervalSec(m.interval || m.duration || 0);

    // 1) Direct NetEase (wy) or KuWo (kw) via KXWA + Bileizhen
    if (source === "wy" && /^\d+$/.test(songId)) {
      return tryKxwa("wy", songId, quality).then(function (u1) {
        if (u1) return u1;
        return tryBileizhen(songId, quality);
      }).then(function (u2) {
        if (u2) return u2;
        return trySoundCloudStrictFull(name, singer, durSec);
      }).then(function (u3) {
        if (u3) return u3;
        return Promise.reject(new Error("No full-track stream found"));
      });
    }

    if (source === "kw" && /^\d+$/.test(songId)) {
      return tryKxwa("kw", songId, quality).then(function (u1) {
        if (u1) return u1;
        return searchNetEaseId(name, singer, durSec).then(function (wyId) {
          if (!wyId) return null;
          return tryKxwa("wy", wyId, quality).then(function (u2) {
            return u2 || tryBileizhen(wyId, quality);
          });
        });
      }).then(function (u3) {
        if (u3) return u3;
        return trySoundCloudStrictFull(name, singer, durSec);
      }).then(function (u4) {
        if (u4) return u4;
        return Promise.reject(new Error("No full-track stream found"));
      });
    }

    // 2) Cross-source match (tx/kg/mg/other) -> NetEase Hi-Fi -> SoundCloud Strict Full
    return searchNetEaseId(name, singer, durSec).then(function (wyId) {
      if (!wyId) return null;
      return tryKxwa("wy", wyId, quality).then(function (u1) {
        return u1 || tryBileizhen(wyId, quality);
      });
    }).then(function (u2) {
      if (u2) return u2;
      return trySoundCloudStrictFull(name, singer, durSec);
    }).then(function (u3) {
      if (u3) return u3;
      return Promise.reject(new Error("No full-track stream found"));
    });
  });

  send(EVENT_NAMES.inited, {
    status: true,
    openDevTools: false,
    sources: {
      wy: { name: "NetEase Hi-Fi", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k", "flac"] },
      kw: { name: "KuWo Hi-Fi", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k", "flac"] },
      tx: { name: "Cross Hi-Fi (TX)", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k", "flac"] },
      kg: { name: "Cross Hi-Fi (KG)", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k", "flac"] },
      mg: { name: "Cross Hi-Fi (MG)", type: "music", actions: ["musicUrl"], qualitys: ["128k", "320k", "flac"] }
    }
  });
})();
