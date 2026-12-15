// Meine MusicFree Plugin — CCTV Music & Concerts (HLS)
// Clean native API integration: search.cctv.com + api.cntv.cn + vdn.apps.cntv.cn
const axios = require("axios");

const UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1";

function stripHtml(s) {
  return String(s || "").replace(/<[^>]+>/g, "").replace(/\s+/g, " ").trim();
}

function normalizeUrl(u) {
  const s = String(u || "").trim();
  if (!s) return "";
  if (/^https?:\/\//i.test(s)) return s;
  if (s.startsWith("//")) return "https:" + s;
  return s;
}

async function resolveGuidFromPage(pageUrl) {
  const res = await axios.get(pageUrl, { headers: { "User-Agent": UA }, timeout: 8000 });
  const html = typeof res.data === "string" ? res.data : JSON.stringify(res.data || "");
  const m = html.match(/guid\s*[:=]\s*["']([a-f0-9]{20,})["']/i)
    || html.match(/videoCenterId\s*[:=]\s*["']([a-f0-9]{20,})["']/i)
    || html.match(/pid=([a-f0-9]{20,})/i);
  return m ? m[1] : "";
}

async function resolveHlsByGuid(guid) {
  if (!guid) return null;
  const res = await axios.get("https://vdn.apps.cntv.cn/api/getHttpVideoInfo.do", {
    params: { pid: guid },
    headers: { "User-Agent": UA, Referer: "https://tv.cctv.com/" },
    timeout: 8000
  });
  const d = typeof res.data === "string" ? JSON.parse(res.data) : (res.data || {});
  const hls = normalizeUrl(d.hls_url || d.manifest?.hls_h5e_url || d.manifest?.hls_enc2_url || "");
  if (hls) {
    return { url: hls, headers: { "User-Agent": UA, Referer: "https://tv.cctv.com/" } };
  }
  const chapters = d.video?.chapters4 || d.video?.chapters3 || d.video?.chapters2 || d.video?.chapters || [];
  if (chapters[0]?.url) {
    return { url: normalizeUrl(chapters[0].url), headers: { "User-Agent": UA, Referer: "https://tv.cctv.com/" } };
  }
  return null;
}

async function search(query, page, type) {
  if (type && type !== "music") return { isEnd: true, data: [] };
  const q = String(query || "").trim() || "音乐";
  const p = Math.max(1, Number(page) || 1);
  try {
    const res = await axios.get("https://search.cctv.com/ifsearch.php", {
      params: { page: p, qtext: q, sort: "relevance", pageSize: 20, type: "video" },
      headers: { "User-Agent": UA, Referer: "https://search.cctv.com/" },
      timeout: 8000
    });
    const d = typeof res.data === "string" ? JSON.parse(res.data) : (res.data || {});
    const rows = Array.isArray(d.list) ? d.list : [];
    const data = rows.map((item) => ({
      id: String(item.id || item.urllink || Math.random()),
      title: stripHtml(item.all_title || item.title || "CCTV Music"),
      artist: stripHtml(item.channel || "CCTV-15 音乐频道"),
      album: stripHtml(item.column || "CCTV Music"),
      artwork: normalizeUrl(item.imglink || item.allImagUrl || ""),
      pageUrl: normalizeUrl(item.urllink || ""),
      guid: String(item.guid || "")
    })).filter((x) => x.pageUrl || x.guid);
    return { isEnd: rows.length < 20, data };
  } catch (e) {
    return { isEnd: true, data: [] };
  }
}

async function getTopLists() {
  return [
    {
      title: "CCTV 音乐精选",
      data: [
        { id: "cctv_music_hall", title: "CCTV 音乐厅", query: "CCTV音乐厅" },
        { id: "cctv_gala", title: "经典咏流传", query: "经典咏流传" },
        { id: "cctv_folk", title: "风华国乐", query: "风华国乐" },
        { id: "cctv_live", title: "全球中文音乐榜上榜", query: "全球中文音乐榜上榜" },
        { id: "cctv_concert", title: "交响音乐会", query: "交响音乐会" }
      ]
    }
  ];
}

async function getTopListDetail(topListItem) {
  const q = (topListItem && topListItem.query) || "CCTV音乐厅";
  const res = await search(q, 1, "music");
  return {
    isEnd: true,
    musicList: res.data || []
  };
}

async function getMediaSource(musicItem) {
  if (!musicItem) return null;
  let guid = String(musicItem.guid || "").trim();
  if (!guid && musicItem.pageUrl) {
    guid = await resolveGuidFromPage(musicItem.pageUrl);
  }
  if (!guid) return null;
  return await resolveHlsByGuid(guid);
}

module.exports = {
  platform: "CCTV Music Live (HLS)",
  name: "CCTV Music Live (HLS)",
  version: "2.0.0",
  author: "Meine",
  cacheControl: "no-cache",
  supportedSearchType: ["music"],
  search,
  getTopLists,
  getTopListDetail,
  getMediaSource
};