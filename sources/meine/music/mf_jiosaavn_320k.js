"use strict";

var axios = require("axios");

var UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1";

// --- Pure-JS DES-ECB Decryptor (zero CryptoJS.DES dependency, iOS JavaScriptCore compatible) ---
var DES_IP = [58,50,42,34,26,18,10,2,60,52,44,36,28,20,12,4,62,54,46,38,30,22,14,6,64,56,48,40,32,24,16,8,57,49,41,33,25,17,9,1,59,51,43,35,27,19,11,3,61,53,45,37,29,21,13,5,63,55,47,39,31,23,15,7];
var DES_FP = [40,8,48,16,56,24,64,32,39,7,47,15,55,23,63,31,38,6,46,14,54,22,62,30,37,5,45,13,53,21,61,29,36,4,44,12,52,20,60,28,35,3,43,11,51,19,59,27,34,2,42,10,50,18,58,26,33,1,41,9,49,17,57,25];
var DES_E = [32,1,2,3,4,5,4,5,6,7,8,9,8,9,10,11,12,13,12,13,14,15,16,17,16,17,18,19,20,21,20,21,22,23,24,25,24,25,26,27,28,29,28,29,30,31,32,1];
var DES_P = [16,7,20,21,29,12,28,17,1,15,23,26,5,18,31,10,2,8,24,14,32,27,3,9,19,13,30,6,22,11,4,25];
var DES_PC1 = [57,49,41,33,25,17,9,1,58,50,42,34,26,18,10,2,59,51,43,35,27,19,11,3,60,52,44,36,63,55,47,39,31,23,15,7,62,54,46,38,30,22,14,6,61,53,45,37,29,21,13,5,28,20,12,4];
var DES_PC2 = [14,17,11,24,1,5,3,28,15,6,21,10,23,19,12,4,26,8,16,7,27,20,13,2,41,52,31,37,47,55,30,40,51,45,33,48,44,49,39,56,34,53,46,42,50,36,29,32];
var DES_SHIFTS = [1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1];
var DES_S = [
  [14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7,0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0,15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13],
  [15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10,3,13,4,7,15,2,8,14,12,0,1,10,6,9,11,5,0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15,13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9],
  [10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8,13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7,1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12],
  [7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15,13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4,3,15,0,6,10,1,13,8,9,4,5,11,12,7,2,14],
  [2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9,14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14,11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3],
  [12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11,10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6,4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13],
  [4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1,13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2,6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12],
  [13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7,1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8,2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11]
];

function bytesToBits(bytes) {
  var bits = new Array(bytes.length * 8);
  for (var i = 0; i < bytes.length; i++) {
    for (var b = 0; b < 8; b++) bits[i * 8 + b] = (bytes[i] >> (7 - b)) & 1;
  }
  return bits;
}
function bitsToBytes(bits) {
  var out = [];
  for (var i = 0; i < bits.length; i += 8) {
    var v = 0;
    for (var b = 0; b < 8; b++) v = (v << 1) | (bits[i + b] & 1);
    out.push(v);
  }
  return out;
}
function permute(bits, table) {
  var out = new Array(table.length);
  for (var i = 0; i < table.length; i++) out[i] = bits[table[i] - 1];
  return out;
}
function leftShift(arr, n) { return arr.slice(n).concat(arr.slice(0, n)); }
function desSubkeys(keyStr) {
  var kb = [];
  for (var i = 0; i < 8; i++) kb.push(keyStr.charCodeAt(i) & 255);
  var kbits = permute(bytesToBits(kb), DES_PC1);
  var C = kbits.slice(0, 28), D = kbits.slice(28, 56);
  var keys = [];
  for (var r = 0; r < 16; r++) {
    C = leftShift(C, DES_SHIFTS[r]);
    D = leftShift(D, DES_SHIFTS[r]);
    keys.push(permute(C.concat(D), DES_PC2));
  }
  return keys;
}
function desDecryptBlock(blockBytes, subkeys) {
  var ip = permute(bytesToBits(blockBytes), DES_IP);
  var L = ip.slice(0, 32), R = ip.slice(32, 64);
  for (var r = 15; r >= 0; r--) {
    var expR = permute(R, DES_E);
    var x = new Array(48);
    for (var i = 0; i < 48; i++) x[i] = expR[i] ^ subkeys[r][i];
    var sOut = [];
    for (var s = 0; s < 8; s++) {
      var off = s * 6;
      var row = (x[off] << 1) | x[off + 5];
      var col = (x[off + 1] << 3) | (x[off + 2] << 2) | (x[off + 3] << 1) | x[off + 4];
      var val = DES_S[s][row * 16 + col];
      sOut.push((val >> 3) & 1, (val >> 2) & 1, (val >> 1) & 1, val & 1);
    }
    var f = permute(sOut, DES_P);
    var newR = new Array(32);
    for (var j = 0; j < 32; j++) newR[j] = L[j] ^ f[j];
    L = R;
    R = newR;
  }
  return bitsToBytes(permute(R.concat(L), DES_FP));
}
function b64DecodeBytes(str) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var clean = String(str || "").replace(/[^A-Za-z0-9+/=]/g, "");
  var bytes = [];
  for (var i = 0; i < clean.length; i += 4) {
    var a = chars.indexOf(clean.charAt(i));
    var b = chars.indexOf(clean.charAt(i + 1));
    var c = chars.indexOf(clean.charAt(i + 2));
    var d = chars.indexOf(clean.charAt(i + 3));
    bytes.push((a << 2) | (b >> 4));
    if (clean.charAt(i + 2) !== "=" && c >= 0) bytes.push(((b & 15) << 4) | (c >> 2));
    if (clean.charAt(i + 3) !== "=" && d >= 0) bytes.push(((c & 3) << 6) | d);
  }
  return bytes;
}
var SAAVN_SUBKEYS = desSubkeys("38346591");
function decryptSaavnUrl(encB64, want320) {
  try {
    var raw = b64DecodeBytes(encB64);
    if (!raw.length || raw.length % 8 !== 0) return "";
    var out = [];
    for (var i = 0; i < raw.length; i += 8) {
      var dec = desDecryptBlock(raw.slice(i, i + 8), SAAVN_SUBKEYS);
      for (var j = 0; j < 8; j++) out.push(dec[j]);
    }
    // Strip PKCS5/PKCS7 padding
    var pad = out[out.length - 1];
    if (pad >= 1 && pad <= 8) out = out.slice(0, out.length - pad);
    var url = "";
    for (var k = 0; k < out.length; k++) url += String.fromCharCode(out[k]);
    url = url.trim().replace(/^http:\/\//i, "https://");
    if (want320) url = url.replace(/_96\.mp4$/i, "_320.mp4").replace(/_160\.mp4$/i, "_320.mp4");
    else url = url.replace(/_96\.mp4$/i, "_160.mp4");
    return url;
  } catch (e) {
    return "";
  }
}

function cleanText(s) {
  return String(s || "")
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/\s+/g, " ")
    .trim();
}

function hdImage(url) {
  return String(url || "").replace(/^http:\/\//i, "https://").replace(/150x150|50x50/g, "500x500");
}

function mapSaavnSong(s) {
  var mi = s.more_info || {};
  var enc = mi.encrypted_media_url || s.encrypted_media_url || "";
  if (!enc) return null;
  var artists = "";
  if (mi.artistMap && Array.isArray(mi.artistMap.primary_artists) && mi.artistMap.primary_artists.length) {
    artists = mi.artistMap.primary_artists.map(function (a) { return cleanText(a.name); }).join(", ");
  } else {
    artists = cleanText(mi.singers || s.singers || s.subtitle || "JioSaavn");
  }
  return {
    id: String(s.id || ""),
    title: cleanText(s.title || s.song || ""),
    artist: cleanText(artists.split(" - ")[0] || "JioSaavn"),
    album: cleanText(mi.album || s.album || ""),
    artwork: hdImage(s.image || ""),
    duration: Number(mi.duration || s.duration || 0),
    _encUrl: enc,
    _has320: String(mi["320kbps"] || s["320kbps"] || "true") === "true"
  };
}

module.exports = {
  platform: "JioSaavn 320k AAC",
  author: "Meine Audio Team",
  version: "1.0.0",
  supportedSearchType: ["music"],
  cacheControl: "no-cache",

  getTopLists: async function () {
    return [
      {
        title: "JioSaavn 320kbps Full-Track Charts",
        data: [
          { id: "english_top", title: "International & English Pop 320k", description: "US-UK & Global Pop chất lượng 320kbps AAC trọn bài", coverImg: "https://c.saavncdn.com/editorial/EnglishTopSongs_20250101000000_500x500.jpg" },
          { id: "trending_global", title: "Trending Hits 320k", description: "Các bản hit thịnh hành nhất trên JioSaavn · 320k AAC Full Track", coverImg: "https://c.saavncdn.com/editorial/TrendingToday_20250101000000_500x500.jpg" },
          { id: "chill_lofi", title: "Chill & Acoustic 320k", description: "Nhạc Chill, Lofi & Acoustic chất lượng 320kbps AAC", coverImg: "https://c.saavncdn.com/editorial/Chillout_20250101000000_500x500.jpg" }
        ]
      }
    ];
  },

  getTopListDetail: async function (topListItem) {
    var id = (topListItem && topListItem.id) || "english_top";
    var qMap = {
      english_top: "english top pop hits 2025",
      trending_global: "trending top hits",
      chill_lofi: "lofi chill acoustic"
    };
    var r = await this.search(qMap[id] || qMap.english_top, 1, "music");
    return { isEnd: true, musicList: r.data || [] };
  },

  search: async function (query, page, type) {
    if (type && type !== "music") return { isEnd: true, data: [] };
    var q = cleanText(query);
    if (!q) return { isEnd: true, data: [] };
    var p = Number(page || 1);
    var res = await axios.get("https://www.jiosaavn.com/api.php", {
      params: {
        __call: "search.getResults",
        _format: "json",
        _marker: 0,
        cc: "in",
        includeMetaTags: 1,
        p: p,
        n: 25,
        q: q
      },
      headers: { "User-Agent": UA },
      timeout: 7500
    });
    var d = res.data;
    if (typeof d === "string") { try { d = JSON.parse(d); } catch (e) {} }
    var rows = (d && Array.isArray(d.results)) ? d.results : [];
    var data = [];
    for (var i = 0; i < rows.length; i++) {
      var item = mapSaavnSong(rows[i]);
      if (item && item.title) data.push(item);
    }
    return { isEnd: data.length < 20, data: data };
  },

  getMediaSource: async function (musicItem, quality) {
    if (!musicItem || !musicItem._encUrl) return null;
    var want320 = quality !== "low" && musicItem._has320 !== false;
    var url = decryptSaavnUrl(musicItem._encUrl, want320);
    if (!url || url.indexOf("http") !== 0) return null;
    return { url: url, headers: { "User-Agent": UA } };
  }
};
