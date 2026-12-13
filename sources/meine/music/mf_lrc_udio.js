"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
const axios_1 = require("axios");
const headers = {
    "user-agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/109.0.0.0 Safari/537.36 Edg/109.0.1518.61",
};
function formatMusicItem(it) {
    return {
        id: it.id,
        artist: it.artist,
        title: it.title,
        createdAt: it.created_at,
        artwork: it.image_path,
        url: it.song_path,
        duration: it.duration,
        mv: it.video_path,
        rawLrc: it.lyrics,
    };
}
async function searchMusic(query, page) {
    const pageSize = 30;
    const data = `{"searchQuery":{"sort":"plays","searchTerm":"${query}"},"pageParam":${page - 1},"pageSize":${pageSize},"trendingId":"93de406e-bdc1-40a6-befd-90637a362158"}`;
    const config = {
        method: "post",
        url: "https://www.udio.com/api/songs/search",
        headers: {
            "user-agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/106.0.0.0 Safari/537.36 Edg/106.0.0.0",
            host: "www.udio.com",
        },
        data: data,
    };
    const result = (await (0, axios_1.default)(config)).data.data;
    return {
        isEnd: result.length < pageSize,
        data: result.map(formatMusicItem),
    };
}
async function search(query, page, type) {
    if (type === "music") {
        return await searchMusic(query, page);
    }
}
async function getMediaSource(musicItem, quality) {
    if (quality !== "standard") {
        return;
    }
    return musicItem.url;
}
async function getTopLists() {
    return [
        {
            title: "趋势榜",
            data: [
                {
                    id: "today",
                    maxAgeInHours: 24,
                    type: "search",
                    title: "趋势榜 - 最近一天",
                },
                {
                    id: "1week",
                    maxAgeInHours: 168,
                    type: "search",
                    title: "趋势榜 - 最近一周",
                },
                {
                    id: "1month",
                    maxAgeInHours: 720,
                    type: "search",
                    title: "趋势榜 - 最近一月",
                },
                {
                    id: "alltime",
                    type: "search",
                    title: "趋势榜 - 全部时间",
                },
            ],
        },
        {
            title: "流派榜单",
            data: [
                {
                    id: "89f0089f-1bfe-4713-8070-5830a6161afb",
                    type: "playlist",
                    title: "爵士",
                },
                {
                    id: "935deb12-dc32-4005-a1fe-3c00c284ca52",
                    type: "playlist",
                    title: "乡村",
                },
                {
                    id: "6028ad08-68cb-406d-aa35-a4917b6467d6",
                    type: "playlist",
                    title: "流行",
                },
                {
                    id: "d033aa6e-655e-45d0-8138-dc9a0dc6b3a6",
                    type: "playlist",
                    title: "摇滚",
                },
            ],
        },
    ];
}
async function getTopListDetail(topListItem) {
    if (topListItem.type === "playlist") {
        const res = (await axios_1.default.get(`https://www.udio.com/api/playlists?id=${topListItem.id}`, {
            headers,
        })).data;
        const songList = res.playlists[0].song_list.join(",");
        const songs = (await axios_1.default.get(`https://www.udio.com/api/songs?songIds=${songList}`, {
            headers,
        })).data.songs;
        return {
            isEnd: true,
            musicList: songs.map(formatMusicItem),
        };
    }
    else if (topListItem.type === "search") {
        const pageSize = 30;
        const data = `{"searchQuery":{"sort":"plays","searchTerm":""${topListItem.maxAgeInHours
            ? `,"maxAgeInHours": ${topListItem.maxAgeInHours}`
            : ""}},"pageParam":0,"pageSize":${pageSize}}`;
        const config = {
            method: "post",
            url: "https://www.udio.com/api/songs/search",
            headers: {
                "user-agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/106.0.0.0 Safari/537.36 Edg/106.0.0.0",
                host: "www.udio.com",
            },
            data: data,
        };
        const songs = (await (0, axios_1.default)(config)).data.data;
        return {
            isEnd: true,
            musicList: songs.map(formatMusicItem),
        };
    }
}
async function getLyric(musicItem) {
    return {
        rawLrc: musicItem.rawLrc
    };
}
module.exports = {
    platform: "udio",
    author: "猫头猫",
    version: "0.0.0",
    supportedSearchType: ["music"],
    srcUrl: "https://gitee.com/maotoumao/MusicFreePlugins/raw/v0.1/dist/udio/index.js",
    cacheControl: "no-cache",
    search,
    getMediaSource,
    getTopListDetail,
    getTopLists,
    getLyric
};

/* __meine_lyric_resilient_wrap__ */
(function () {
  var mod = module.exports;
  if (!mod || typeof mod !== "object") return;
  var axiosRef = require("axios");
  var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15";
  if (Array.isArray(mod.supportedSearchType) && mod.supportedSearchType.indexOf("lyric") < 0) {
    mod.supportedSearchType.push("lyric");
  }
  var origSearch = mod.search;
  var origGetLyric = mod.getLyric;
  var origGetMedia = mod.getMediaSource;
  async function searchNetEaseFallback(q) {
    try {
      var res = await axiosRef.post(
        "https://music.163.com/api/cloudsearch/pc",
        "s=" + encodeURIComponent(String(q || "")) + "&type=1&offset=0&limit=10",
        { headers: { "User-Agent": UA, "Referer": "https://music.163.com/", "Content-Type": "application/x-www-form-urlencoded" }, timeout: 6000 }
      );
      var d = res.data;
      if (typeof d === "string") { try { d = JSON.parse(d.trim()); } catch (e) {} }
      var songs = (d && d.result && Array.isArray(d.result.songs)) ? d.result.songs : [];
      return songs.map(function (s) {
        return {
          id: "ne_fb_" + String(s.id || ""),
          title: String(s.name || ""),
          artist: (s.ar || s.artists || []).map(function (a) { return a.name; }).join(", "),
          album: (s.al && s.al.name) || "",
          duration: Math.round(Number(s.dt || 0) / 1000),
          _neFallbackId: String(s.id || "")
        };
      });
    } catch (e) { return []; }
  }
  async function resolveWyAudio(wyId) {
    if (!wyId) return null;
    for (var q of ["320k", "128k"]) {
      try {
        var kr = await axiosRef.get("https://yy.kxwa.top/lx/api/", { params: { source: "wy", id: String(wyId), quality: q }, headers: { "User-Agent": UA }, timeout: 6000 });
        var kd = kr.data;
        if (typeof kd === "string") { try { kd = JSON.parse(kd.trim()); } catch (e) {} }
        if (kd && Number(kd.code) === 200 && kd.url && /^https?:\/\//i.test(String(kd.url))) {
          return { url: String(kd.url), headers: { "User-Agent": UA } };
        }
      } catch (e) {}
    }
    try {
      var br = await axiosRef.get("https://api.bileizhen.top/api/netease", { params: { id: String(wyId), level: "exhigh" }, headers: { "User-Agent": UA }, maxRedirects: 0, validateStatus: function () { return true; }, timeout: 6000 });
      var loc = br.headers && (br.headers.location || br.headers.Location);
      if (loc && /^https?:\/\//i.test(String(loc))) return { url: String(loc), headers: { "User-Agent": UA } };
    } catch (e) {}
    return null;
  }
  if (typeof origSearch === "function") {
    mod.search = async function (query, page, type) {
      var res = null;
      try { res = await origSearch(query, page, type); } catch (e) {}
      if ((!res || !Array.isArray(res.data) || !res.data.length) && type === "lyric") {
        try { res = await origSearch(query, page, "music"); } catch (e2) {}
      }
      if ((!res || !Array.isArray(res.data) || !res.data.length)) {
        var fb = await searchNetEaseFallback(query);
        if (fb.length) return { isEnd: true, data: fb };
      }
      return res || { isEnd: true, data: [] };
    };
  }
  mod.getMediaSource = async function (musicItem, quality) {
    if (musicItem && musicItem._neFallbackId) {
      var u0 = await resolveWyAudio(musicItem._neFallbackId);
      if (u0) return u0;
    }
    if (typeof origGetMedia === "function") {
      try {
        var r = await origGetMedia(musicItem, quality);
        if (r && r.url && /^https?:\/\//i.test(String(r.url))) return r;
      } catch (e) {}
    }
    if (musicItem && (musicItem.title || musicItem.name)) {
      var q = String(musicItem.title || musicItem.name || "") + " " + String(musicItem.artist || "");
      var fb = await searchNetEaseFallback(q);
      if (fb.length && fb[0]._neFallbackId) {
        var u1 = await resolveWyAudio(fb[0]._neFallbackId);
        if (u1) return u1;
      }
    }
    return null;
  };
  mod.getLyric = async function (musicItem) {
    if (musicItem && musicItem._neFallbackId) {
      try {
        var lr0 = await axiosRef.get("https://music.163.com/api/song/lyric", {
          params: { id: musicItem._neFallbackId, lv: -1, tv: -1, yv: -1 },
          headers: { "User-Agent": UA, "Referer": "https://music.163.com/" },
          timeout: 6000
        });
        var lrc0 = (lr0.data && lr0.data.yrc && lr0.data.yrc.lyric) || (lr0.data && lr0.data.lrc && lr0.data.lrc.lyric) || "";
        if (lrc0 && lrc0.length > 15) return { rawLrc: String(lrc0) };
      } catch (e) {}
    }
    if (typeof origGetLyric === "function") {
      try {
        var r = await origGetLyric(musicItem);
        var txt = r && (r.rawLrc || r.lyric || "");
        if (txt && String(txt).length > 15) return r;
      } catch (e) {}
    }
    if (musicItem && (musicItem.title || musicItem.name)) {
      var t = String(musicItem.title || musicItem.name || "");
      var a = String(musicItem.artist || "");
      try {
        var lm = await axiosRef.get("https://api.lrcmux.dev/api/lyrics", {
          params: { title: t, artist: a },
          headers: { "User-Agent": UA },
          timeout: 6000
        });
        var ld = lm.data;
        var lt = (ld && (ld.ttml || ld.richSyncedLyrics || ld.yrc || ld.krc || ld.qrc || ld.elrc || ld.syncedLyrics || ld.lrc || ld.plainLyrics)) || "";
        if (lt && String(lt).length > 15) return { rawLrc: String(lt) };
      } catch (e2) {}
      try {
        var lm2 = await axiosRef.get("https://api.lrcmux.dev/api/lyrics", { params: { title: t }, headers: { "User-Agent": UA }, timeout: 6000 });
        var ld2 = lm2.data;
        var lt2 = (ld2 && (ld2.ttml || ld2.richSyncedLyrics || ld2.yrc || ld2.krc || ld2.qrc || ld2.elrc || ld2.syncedLyrics || ld2.lrc || ld2.plainLyrics)) || "";
        if (lt2 && String(lt2).length > 15) return { rawLrc: String(lt2) };
      } catch (e2b) {}
      var fb = await searchNetEaseFallback(t + " " + a);
      if (!fb.length) fb = await searchNetEaseFallback(t);
      if (fb.length) {
        try {
          var lr2 = await axiosRef.get("https://music.163.com/api/song/lyric", {
            params: { id: fb[0]._neFallbackId, lv: -1, tv: -1 },
            headers: { "User-Agent": UA, "Referer": "https://music.163.com/" },
            timeout: 6000
          });
          var lrc2 = (lr2.data && lr2.data.yrc && lr2.data.yrc.lyric) || (lr2.data && lr2.data.lrc && lr2.data.lrc.lyric) || "";
          if (lrc2 && lrc2.length > 15) return { rawLrc: String(lrc2) };
        } catch (e3) {}
      }
    }
    return { rawLrc: "" };
  };
})();
