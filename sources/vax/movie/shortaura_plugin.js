var BASEURL = "https://phimora.com";
var UA = "Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36";
var AES_KEY = "QC6Ir2trghxRAyyyWZEOEFR4GgLhnfQ4A19I3QBlQkc=";

function phLog(message) {
  try { console.log("[Phimora] " + message); } catch (e) {}
}

function getManifest() {
  return JSON.stringify({
    id: "shortaura",
    name: "Short Aura [SHORT]",
    version: "1.0.5",
    author: "VAX",
    description: "Phim ngắn tổng hợp từ Short Aura",
    BASEURL: BASEURL,
    iconUrl: "https://vaxplugin.alokillgtv.workers.dev/img/icon2/shortaura.png",
    imageReferer: BASEURL + "/",
    isEnabled: true,
    isAdult: false,
    adblock: true,
    type: "shortfilm",
    layoutType: "VERTICAL",
    playerType: "exoplayer",
    subtitleCat: false,
    debug: true
  });
}

function cleanUrl(url) {
  var value = String(url || "");
  var pipe = value.indexOf("|");
  return pipe >= 0 ? value.substring(0, pipe) : value;
}

function pipeHeaders(url) {
  var value = String(url || "");
  var pipe = value.indexOf("|");
  var headers = {};
  if (pipe < 0) return headers;
  var extra = value.substring(pipe + 1);
  if (extra.indexOf("data:") === 0) return headers;
  var parts = extra.split("&");
  for (var i = 0; i < parts.length; i++) {
    var eq = parts[i].indexOf("=");
    if (eq > 0) headers[parts[i].substring(0, eq)] = parts[i].substring(eq + 1);
  }
  return headers;
}

function httpGet(url, extraHeaders, timeout) {
  if (typeof httpRequest !== "function") {
    phLog("httpRequest unavailable");
    return "";
  }
  try {
    var headers = {
      "Accept": "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8",
      "Accept-Language": "vi-VN,vi;q=0.9,en;q=0.8",
      "User-Agent": UA,
      "Referer": BASEURL + "/"
    };
    var custom = pipeHeaders(url);
    for (var key in custom) {
      if (Object.prototype.hasOwnProperty.call(custom, key)) headers[key] = custom[key];
    }
    if (extraHeaders) {
      for (var extra in extraHeaders) {
        if (Object.prototype.hasOwnProperty.call(extraHeaders, extra)) headers[extra] = extraHeaders[extra];
      }
    }
    var reqTimeout = (typeof timeout === "number" && timeout > 0) ? timeout : 6;
    var response = httpRequest(cleanUrl(url), { method: "GET", headers: headers, timeout: reqTimeout });
    phLog("HTTP " + (response ? response.status : "none") + " " + cleanUrl(url));
    if (!response || !response.isSuccessful) return "";
    return String(response.body || "");
  } catch (e) {
    phLog("HTTP error " + (e && e.message ? e.message : e));
    return "";
  }
}

function parseJson(raw) {
  try { return JSON.parse(String(raw || "{}")); }
  catch (e) { return null; }
}

function decodeHtml(text) {
  var value = String(text == null ? "" : text);
  return value
    .replace(/&amp;/g, "&")
    .replace(/&#x27;/g, "'")
    .replace(/&#39;/g, "'")
    .replace(/&quot;/g, '"')
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&nbsp;/g, " ");
}

function rscDecode(text) {
  var value = String(text == null ? "" : text);
  try { return JSON.parse('"' + value + '"'); }
  catch (e) {}
  return value
    .replace(/\\u([0-9a-fA-F]{4})/g, function (_, hex) {
      return String.fromCharCode(parseInt(hex, 16));
    })
    .replace(/\\\//g, "/")
    .replace(/\\"/g, '"');
}

function absoluteUrl(url) {
  var value = decodeHtml(String(url || "")).replace(/\\u0026/g, "&");
  if (!value) return "";
  if (value.indexOf("//") === 0) return "https:" + value;
  if (value.indexOf("http") === 0) return value;
  if (value.charAt(0) === "/") return BASEURL + value;
  return BASEURL + "/" + value;
}

function slugFromUrl(url) {
  var value = String(url || "").replace(/[?#].*$/, "");
  var match = value.match(/\/phim\/([^/]+)/i);
  if (match) return match[1];
  return value.replace(/^.*\/phim\//i, "").replace(/^\/+|\/+$/g, "");
}

function pageOf(url) {
  var value = String(url || "").replace(/&amp;/g, "&");
  var match = value.match(/[?&](?:amp;)?page=(\d+)/i) || value.match(/\/page\/(\d+)/i);
  return match ? Math.max(1, parseInt(match[1], 10) || 1) : 1;
}

function fallbackPages(html, current) {
  var value = String(html || "").replace(/&amp;/g, "&");
  var last = value.match(/aria-label="(?:Last|Cuối)"[^>]*href="([^"]+)"/i);
  if (last) {
    var page = pageOf(last[1]);
    if (page > 1) return page;
  }
  var pages = [];
  var re = /[?&](?:amp;)?page=(\d+)/gi;
  var match;
  while ((match = re.exec(value))) pages.push(parseInt(match[1], 10) || 0);
  re = /\/page\/(\d+)/gi;
  while ((match = re.exec(value))) pages.push(parseInt(match[1], 10) || 0);
  var max = current;
  for (var i = 0; i < pages.length; i++) {
    if (pages[i] > max) max = pages[i];
  }
  return max;
}

function listItemFromJson(url, name, image) {
  var id = slugFromUrl(url);
  if (!id) return null;
  return {
    id: id,
    title: rscDecode(name) || id,
    posterUrl: absoluteUrl(image),
    backdropUrl: absoluteUrl(image),
    quality: "SHORT",
    lang: "Vietsub"
  };
}

function parseItemList(html) {
  var value = String(html || "").replace(/\\"/g, '"').replace(/&amp;/g, "&");
  var start = value.indexOf('"@type":"ItemList"');
  if (start < 0) return [];
  var listStart = value.indexOf('"itemListElement":[', start);
  if (listStart < 0) return [];
  var listEnd = value.indexOf("]", listStart);
  if (listEnd < 0) return [];
  var chunk = value.substring(listStart, listEnd);
  var re = /"@type":"ListItem"[^}]*?"url":"([^"]+)"[^}]*?"name":"([^"]*)"[^}]*?"image":"([^"]*)"/g;
  var items = [];
  var seen = {};
  var match;
  while ((match = re.exec(chunk))) {
    var item = listItemFromJson(match[1], match[2], match[3]);
    if (item && !seen[item.id]) {
      seen[item.id] = true;
      items.push(item);
    }
  }
  return items;
}

function parseAnchorList(html) {
  var value = String(html || "");
  var re = /<a\b[^>]*?href="(\/phim\/[^"?#]+)"[^>]*>([\s\S]*?)<\/a>/gi;
  var items = [];
  var seen = {};
  var match;
  while ((match = re.exec(value))) {
    var href = match[1];
    if (/\/tap-\d+/i.test(href)) continue;
    var id = slugFromUrl(href);
    if (!id || seen[id]) continue;

    var attrs = match[0].substring(0, match[0].indexOf(">") + 1);
    var inner = match[2];
    var title = "";
    var tm = attrs.match(/aria-label="([^"]*)"/i);
    if (tm && tm[1]) title = decodeHtml(tm[1]);
    if (!title) {
      tm = inner.match(/<img[^>]*\balt="([^"]+)"/i);
      if (tm) title = decodeHtml(tm[1]);
    }
    if (!title) {
      tm = inner.match(/<span[^>]*class="[^"]*line-clamp[^"]*"[^>]*>([^<]+)<\/span>/i);
      if (tm) title = decodeHtml(tm[1]);
    }
    if (!title) {
      tm = inner.match(/<h[23][^>]*>[\s\S]*?<a[^>]*>([^<]+)<\/a>/i);
      if (tm) title = decodeHtml(tm[1]);
    }
    if (!title) {
      var plain = decodeHtml(inner.replace(/<[^>]+>/g, " ")).replace(/\s+/g, " ").trim();
      if (plain) title = plain.substring(0, 120);
    }
    if (!title || /^(Last|Cuối|Trước|Sau|Tiếp)$/i.test(title)) continue;

    var poster = "";
    var pm = inner.match(/<img[^>]*\bsrc="([^"]+)"/i);
    if (pm && pm[1] && pm[1].indexOf("data:") !== 0) poster = pm[1];
    if (!poster) {
      pm = inner.match(/<img[^>]*\bsrcSet="([^ ]+)/i) || inner.match(/<img[^>]*\bsrcset="([^ ]+)/i);
      if (pm) poster = pm[1];
    }

    seen[id] = true;
    items.push({
      id: id,
      title: title,
      posterUrl: absoluteUrl(poster),
      backdropUrl: absoluteUrl(poster),
      quality: "SHORT",
      lang: "Vietsub"
    });
  }
  return items;
}

function parseList(raw, url) {
  var html = String(raw || "");
  if (!html) html = httpGet(url);
  var items = parseItemList(html);
  if (!items.length) items = parseAnchorList(html);
  var current = pageOf(url);
  var total = fallbackPages(html, items.length ? current + 1 : current);
  phLog("list page=" + current + " items=" + items.length + " pages=" + total);
  return JSON.stringify({
    items: items,
    pagination: { currentPage: current, totalPages: total }
  });
}

function parseListResponse(raw, url) {
  return parseList(raw, url);
}

function parseSearchResponse(raw, url) {
  return parseList(raw, url);
}

function getHomeSections() {
  return JSON.stringify([
    { slug: "/the-loai/populer", title: "Thịnh hành", type: "Horizontal" },
    { slug: "/the-loai/newly-added", title: "Mới thêm", type: "Grid" }
  ]);
}

function getPrimaryCategories() {
  return JSON.stringify([
    { name: "Tất cả phim", slug: "/phim" },
    { name: "Thịnh hành", slug: "/the-loai/populer" },
    { name: "Mới thêm", slug: "/the-loai/newly-added" },
    { name: "Báo thù", slug: "/the-loai/revenge" },
    { name: "Tổng tài & CEO", slug: "/the-loai/rich-ceo" },
    { name: "Ngôn tình", slug: "/the-loai/romantik" },
    { name: "Kỳ ảo & siêu nhiên", slug: "/the-loai/fantasy" },
    { name: "Thân phận bí ẩn", slug: "/the-loai/gizli-kimlik" },
    { name: "Mạnh mẽ & Trở lại", slug: "/the-loai/power-comeback" },
    { name: "Cơ hội thứ hai", slug: "/the-loai/second-chance" },
    { name: "Nữ cường", slug: "/the-loai/guclu-kadin" },
    { name: "Gia đình", slug: "/the-loai/aile-dramasi" },
    { name: "Xuyên không", slug: "/the-loai/zaman-yolculugu" }
  ]);
}

function getFilterConfig() {
  return JSON.stringify({});
}

function addPage(url, page) {
  if (!page || page <= 1) return url;
  if (url.indexOf("?") >= 0) return url + "&page=" + page;
  return url.replace(/\/+$/, "") + "/page/" + page;
}

function getUrlList(slug, filtersJson) {
  var page = 1;
  try { page = Math.max(1, parseInt(parseJson(filtersJson || "{}").page, 10) || 1); }
  catch (e) { page = 1; }
  var path = String(slug || "/phim").replace(/&amp;/g, "&");
  if (path.indexOf("http") === 0) return addPage(path, page);
  if (path.charAt(0) !== "/") path = "/" + path;
  return addPage(BASEURL + path, page);
}

function getUrlSearch(keyword, filtersJson) {
  var page = 1;
  try { page = Math.max(1, parseInt(parseJson(filtersJson || "{}").page, 10) || 1); }
  catch (e) { page = 1; }
  var url = BASEURL + "/search?q=" + encodeURIComponent(String(keyword || "").slice(0, 100));
  return addPage(url, page);
}

function getUrlDetail(slug) {
  var value = String(slug || "");
  if (value.indexOf("http") === 0) return value;
  if (value.charAt(0) === "/") return BASEURL + value;
  return BASEURL + "/phim/" + value;
}

function detailMetaBlock(text) {
  var value = String(text || "");
  var match = value.match(/\\"@type\\":\\"TVSeries\\"[\s\S]*?\\"numberOfEpisodes\\":\d+/);
  if (!match) match = value.match(/"@type":"TVSeries"[\s\S]*?"numberOfEpisodes":\d+/);
  return match ? match[0] : "";
}

function detailString(block, key) {
  var value = String(block || "");
  var match = value.match(new RegExp('\\\\"' + key + '\\\\":\\\\"(.*?)\\\\"'));
  if (!match) match = value.match(new RegExp('"' + key + '":"(.*?)"'));
  return match ? rscDecode(match[1]) : "";
}

function collectSerials(text, target, seen) {
  var value = String(text || "");
  var patterns = [/\\"serial_number\\":(\d+)/g, /"serial_number":(\d+)/g];
  for (var p = 0; p < patterns.length; p++) {
    var match;
    while ((match = patterns[p].exec(value))) {
      var serial = parseInt(match[1], 10);
      if (serial > 0 && !seen[serial]) {
        seen[serial] = true;
        target.push(serial);
      }
    }
  }
}

function parseMovieDetail(raw, url) {
  var html = String(raw || "");
  var clean = cleanUrl(url);
  var source = html;

  if (!html || (html.indexOf("bookId") < 0 && html.indexOf("serial_number") < 0)) {
    var rsc = httpGet(clean, { "RSC": "1" });
    if (rsc && (rsc.indexOf("bookId") >= 0 || rsc.indexOf("serial_number") >= 0)) source = rsc;
  }
  if (!html) html = source;

  var slug = slugFromUrl(url) || "phim";
  var block = detailMetaBlock(source) || detailMetaBlock(html);
  var title = detailString(block, "name");
  var description = detailString(block, "description");
  var image = detailString(block, "image");

  var match;
  if (!title) {
    match = html.match(/<meta[^>]*property="og:title"[^>]*content="([^"]*)"/i);
    if (match) title = decodeHtml(match[1]).replace(/\s*[:|-]\s*Trọn Bộ[\s\S]*$/i, "");
  }
  if (!description) {
    match = html.match(/<meta[^>]*property="og:description"[^>]*content="([^"]*)"/i);
    if (match) description = decodeHtml(match[1]);
  }
  if (!image) {
    match = html.match(/<meta[^>]*property="og:image"[^>]*content="([^"]*)"/i);
    if (match) image = decodeHtml(match[1]);
  }

  match = source.match(/\\"bookId\\"\s*:\s*\\"([A-Za-z0-9_-]+)\\"/) || source.match(/"bookId"\s*:\s*"([A-Za-z0-9_-]+)"/);
  if (!match) match = html.match(/\\"bookId\\"\s*:\s*\\"([A-Za-z0-9_-]+)\\"/) || html.match(/"bookId"\s*:\s*"([A-Za-z0-9_-]+)"/);
  var bookId = match ? match[1] : slug;

  var serials = [];
  var seen = {};
  collectSerials(source, serials, seen);
  collectSerials(html, serials, seen);
  if (!serials.length) {
    var re = /\/tap-(\d+)/g;
    while ((match = re.exec(html))) {
      var fallback = parseInt(match[1], 10);
      if (fallback > 0 && !seen[fallback]) {
        seen[fallback] = true;
        serials.push(fallback);
      }
    }
  }
  serials.sort(function (a, b) { return a - b; });

  var episodes = [];
  if (bookId) {
    for (var i = 0; i < serials.length; i++) {
      var n = serials[i];
      episodes.push({
        id: BASEURL + "/api/episode-source/" + bookId + "/" + n + "?lang=vi&refresh=1"
          + "|Referer:" + BASEURL + "/",
        name: "Tập " + n,
        slug: "tap-" + n
      });
    }
  }

  phLog("detail slug=" + slug + " bookId=" + (bookId || "MISSING")
    + " episodes=" + episodes.length + " source=" + (source === html ? "html" : "rsc")
    + " htmlLength=" + html.length);
  return JSON.stringify({
    id: slug,
    title: title || slug,
    posterUrl: absoluteUrl(image),
    backdropUrl: absoluteUrl(image),
    description: description,
    quality: "HD",
    type: "shortfilm",
    episode_current: episodes.length ? String(episodes.length) + " tập" : "",
    servers: [{ name: "Short Aura", episodes: episodes }]
  });
}

function b64ToBytes(input) {
  var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  var map = {};
  for (var c = 0; c < chars.length; c++) map[chars.charAt(c)] = c;
  var str = String(input || "").replace(/-/g, "+").replace(/_/g, "/").replace(/[^A-Za-z0-9+/=]/g, "");
  var out = [];
  var acc = 0;
  var bits = 0;
  for (var i = 0; i < str.length; i++) {
    var ch = str.charAt(i);
    if (ch === "=") break;
    acc = (acc << 6) | (map[ch] || 0);
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((acc >> bits) & 255);
    }
  }
  return out;
}

function bytesToText(bytes) {
  var out = "";
  var i = 0;
  while (i < bytes.length) {
    var c = bytes[i++];
    if (c < 128) out += String.fromCharCode(c);
    else if (c < 224) out += String.fromCharCode(((c & 31) << 6) | (bytes[i++] & 63));
    else if (c < 240) out += String.fromCharCode(((c & 15) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63));
    else {
      var cp = ((c & 7) << 18) | ((bytes[i++] & 63) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63);
      cp -= 0x10000;
      out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023));
    }
  }
  return out;
}

var AES_SBOX = [0x63,0x7c,0x77,0x7b,0xf2,0x6b,0x6f,0xc5,0x30,0x01,0x67,0x2b,0xfe,0xd7,0xab,0x76,0xca,0x82,0xc9,0x7d,0xfa,0x59,0x47,0xf0,0xad,0xd4,0xa2,0xaf,0x9c,0xa4,0x72,0xc0,0xb7,0xfd,0x93,0x26,0x36,0x3f,0xf7,0xcc,0x34,0xa5,0xe5,0xf1,0x71,0xd8,0x31,0x15,0x04,0xc7,0x23,0xc3,0x18,0x96,0x05,0x9a,0x07,0x12,0x80,0xe2,0xeb,0x27,0xb2,0x75,0x09,0x83,0x2c,0x1a,0x1b,0x6e,0x5a,0xa0,0x52,0x3b,0xd6,0xb3,0x29,0xe3,0x2f,0x84,0x53,0xd1,0x00,0xed,0x20,0xfc,0xb1,0x5b,0x6a,0xcb,0xbe,0x39,0x4a,0x4c,0x58,0xcf,0xd0,0xef,0xaa,0xfb,0x43,0x4d,0x33,0x85,0x45,0xf9,0x02,0x7f,0x50,0x3c,0x9f,0xa8,0x51,0xa3,0x40,0x8f,0x92,0x9d,0x38,0xf5,0xbc,0xb6,0xda,0x21,0x10,0xff,0xf3,0xd2,0xcd,0x0c,0x13,0xec,0x5f,0x97,0x44,0x17,0xc4,0xa7,0x7e,0x3d,0x64,0x5d,0x19,0x73,0x60,0x81,0x4f,0xdc,0x22,0x2a,0x90,0x88,0x46,0xee,0xb8,0x14,0xde,0x5e,0x0b,0xdb,0xe0,0x32,0x3a,0x0a,0x49,0x06,0x24,0x5c,0xc2,0xd3,0xac,0x62,0x91,0x95,0xe4,0x79,0xe7,0xc8,0x37,0x6d,0x8d,0xd5,0x4e,0xa9,0x6c,0x56,0xf4,0xea,0x65,0x7a,0xae,0x08,0xba,0x78,0x25,0x2e,0x1c,0xa6,0xb4,0xc6,0xe8,0xdd,0x74,0x1f,0x4b,0xbd,0x8b,0x8a,0x70,0x3e,0xb5,0x66,0x48,0x03,0xf6,0x0e,0x61,0x35,0x57,0xb9,0x86,0xc1,0x1d,0x9e,0xe1,0xf8,0x98,0x11,0x69,0xd9,0x8e,0x94,0x9b,0x1e,0x87,0xe9,0xce,0x55,0x28,0xdf,0x8c,0xa1,0x89,0x0d,0xbf,0xe6,0x42,0x68,0x41,0x99,0x2d,0x0f,0xb0,0x54,0xbb,0x16];
var AES_RCON = [0x01,0x02,0x04,0x08,0x10,0x20,0x40,0x80,0x1b,0x36];
var AES_ROUND_KEYS = null;

function aesXtime(a) {
  return ((a << 1) ^ ((a & 0x80) ? 0x1b : 0)) & 255;
}

function aesSubWord(word) {
  return ((AES_SBOX[(word >>> 24) & 255] << 24)
    | (AES_SBOX[(word >>> 16) & 255] << 16)
    | (AES_SBOX[(word >>> 8) & 255] << 8)
    | AES_SBOX[word & 255]) >>> 0;
}

function aesExpandKey(key) {
  var w = [];
  var i;
  for (i = 0; i < 8; i++) {
    w[i] = ((key[4 * i] << 24) | (key[4 * i + 1] << 16) | (key[4 * i + 2] << 8) | key[4 * i + 3]) >>> 0;
  }
  for (i = 8; i < 60; i++) {
    var temp = w[i - 1];
    if (i % 8 === 0) {
      temp = (aesSubWord(((temp << 8) | (temp >>> 24)) >>> 0) ^ ((AES_RCON[i / 8 - 1] || 0) << 24)) >>> 0;
    } else if (i % 8 === 4) {
      temp = aesSubWord(temp);
    }
    w[i] = (w[i - 8] ^ temp) >>> 0;
  }
  return w;
}

function aesEncryptBlock(block, w) {
  var st = block.slice();

  function addRoundKey(round) {
    for (var c = 0; c < 4; c++) {
      var word = w[round * 4 + c];
      for (var r = 0; r < 4; r++) st[4 * c + r] ^= (word >>> (24 - 8 * r)) & 255;
    }
  }

  function subBytes() {
    for (var i = 0; i < 16; i++) st[i] = AES_SBOX[st[i]];
  }

  function shiftRows() {
    var copy = st.slice();
    for (var r = 1; r < 4; r++) {
      for (var c = 0; c < 4; c++) st[4 * c + r] = copy[4 * ((c + r) % 4) + r];
    }
  }

  function mixColumns() {
    for (var c = 0; c < 4; c++) {
      var a0 = st[4 * c];
      var a1 = st[4 * c + 1];
      var a2 = st[4 * c + 2];
      var a3 = st[4 * c + 3];
      var x0 = aesXtime(a0);
      var x1 = aesXtime(a1);
      var x2 = aesXtime(a2);
      var x3 = aesXtime(a3);
      st[4 * c] = x0 ^ (x1 ^ a1) ^ a2 ^ a3;
      st[4 * c + 1] = a0 ^ x1 ^ (x2 ^ a2) ^ a3;
      st[4 * c + 2] = a0 ^ a1 ^ x2 ^ (x3 ^ a3);
      st[4 * c + 3] = (x0 ^ a0) ^ a1 ^ a2 ^ x3;
    }
  }

  addRoundKey(0);
  for (var round = 1; round < 14; round++) {
    subBytes();
    shiftRows();
    mixColumns();
    addRoundKey(round);
  }
  subBytes();
  shiftRows();
  addRoundKey(14);
  return st;
}

function decryptAesGcm(encBase64) {
  var key = b64ToBytes(AES_KEY);
  var all = b64ToBytes(encBase64);
  if (all.length < 29) return "";
  var iv = all.slice(0, 12);
  var cipher = all.slice(12, all.length - 16);
  if (!AES_ROUND_KEYS) AES_ROUND_KEYS = aesExpandKey(key);
  var counter = iv.slice();
  counter.push(0, 0, 0, 1);
  var plain = [];
  for (var off = 0; off < cipher.length; off += 16) {
    var n = ((counter[12] << 24) | (counter[13] << 16) | (counter[14] << 8) | counter[15]) >>> 0;
    n = (n + 1) >>> 0;
    counter[12] = (n >>> 24) & 255;
    counter[13] = (n >>> 16) & 255;
    counter[14] = (n >>> 8) & 255;
    counter[15] = n & 255;
    var stream = aesEncryptBlock(counter, AES_ROUND_KEYS);
    for (var i = 0; i < 16 && off + i < cipher.length; i++) {
      plain.push(cipher[off + i] ^ stream[i]);
    }
  }
  return bytesToText(plain);
}

function _saProbeCandidate(candidate, isMp4) {
  if (typeof httpRequest !== "function") return null;
  var refOrigins = [BASEURL, "https://www.shorttv.live", ""];
  for (var ri = 0; ri < refOrigins.length; ri++) {
    var ro = refOrigins[ri];
    var hdrs = { "User-Agent": UA };
    if (ro) {
      hdrs["Referer"] = ro + "/";
      hdrs["Origin"] = ro;
    }
    if (isMp4) hdrs["Range"] = "bytes=0-63";
    try {
      var pr = httpRequest(candidate, { method: "GET", headers: hdrs, timeout: 3.5 });
      var st = pr ? Number(pr.status || (pr.isSuccessful ? 200 : 0)) : 0;
      if (st === 0) break;
      if (st === 200 || st === 206) {
        if (!isMp4 && pr.body && String(pr.body).indexOf("#EXTM3U") < 0 && /\.m3u8/i.test(candidate)) {
          continue;
        }
        delete hdrs["Range"];
        return hdrs;
      }
    } catch (eP) { break; }
  }
  return null;
}

function _saHasSources(res) {
  return !!(res && ((res.chain && res.chain.length) || (res.sources && res.sources.length)));
}

function parseDetailResponse(raw, url) {
  var text = String(raw || "");
  var data = text ? parseJson(text) : null;
  var result = data && (data.descriptor || data.data || data);
  if (!_saHasSources(result)) {
    text = httpGet(url, null, 6);
    data = text ? parseJson(text) : null;
    result = data && (data.descriptor || data.data || data);
  }
  if (!_saHasSources(result)) {
    var baseClean = cleanUrl(url);
    if (baseClean && baseClean.indexOf("refresh=1") < 0) {
      var retryUrl = baseClean + (baseClean.indexOf("?") >= 0 ? "&" : "?") + "refresh=1";
      text = httpGet(retryUrl, pipeHeaders(url), 6);
      data = text ? parseJson(text) : null;
      result = data && (data.descriptor || data.data || data);
    }
  }
  var streamUrl = "";
  var mimeType = "video/mp4";
  var subtitles = [];
  var streamHeaders = { "User-Agent": UA, "Referer": BASEURL + "/", "Origin": BASEURL };

  if (!result) {
    phLog("invalid episode response url=" + cleanUrl(url));
    return JSON.stringify({ url: "", mimeType: mimeType, isEmbed: false, headers: {}, subtitles: [] });
  }

  var chain = result.chain || result.sources || [];
  var decodedList = [];
  for (var i = 0; i < chain.length; i++) {
    var source = chain[i];
    if (!source || !source.enc) continue;
    var candidate = decryptAesGcm(source.enc);
    if (!candidate) continue;
    var sourceType = String(source.type || "").toLowerCase();
    var isMp4 = (sourceType === "mp4" || /\.mp4(?:$|\?)/i.test(candidate));
    decodedList.push({ url: candidate, type: sourceType, isMp4: isMp4 });
  }

  decodedList.sort(function(a, b) { return (b.isMp4 ? 1 : 0) - (a.isMp4 ? 1 : 0); });
  var chosen = null;
  if (decodedList.length === 1 && !decodedList[0].isMp4 &&
      /mydramawave\.com|crazymaplestudios\.com/i.test(decodedList[0].url)) {
    chosen = decodedList[0];
  } else {
    for (var ci = 0; ci < decodedList.length; ci++) {
      var item = decodedList[ci];
      var okHdrs = _saProbeCandidate(item.url, item.isMp4);
      if (okHdrs) {
        chosen = item;
        streamHeaders = okHdrs;
        break;
      }
    }
  }
  if (!chosen && decodedList.length > 0) {
    chosen = decodedList[decodedList.length - 1];
  }
  if (chosen) {
    streamUrl = chosen.url;
    if (/\.m3u8(?:$|\?)/i.test(streamUrl) || chosen.type === "hls" || chosen.type === "dramawave") {
      mimeType = "application/x-mpegURL";
    }
  }

  var subs = result.subtitles || [];
  if (result.subtitle) subs = [result.subtitle].concat(subs);
  for (var s = 0; s < subs.length; s++) {
    var sub = subs[s];
    if (!sub || !sub.enc) continue;
    var subUrl = decryptAesGcm(sub.enc);
    if (!subUrl) continue;
    subtitles.push({
      lang: sub.language === "en" ? "English" : "Tiếng Việt",
      language: sub.language || "vi",
      url: subUrl
    });
  }

  phLog("stream=" + (streamUrl ? "ok" : "EMPTY") + " mime=" + mimeType + " subtitles=" + subtitles.length);
  return JSON.stringify({
    url: streamUrl,
    mimeType: mimeType,
    isEmbed: false,
    headers: streamHeaders,
    subtitles: subtitles
  });
}

function getUrlCategories() { return ""; }
function getUrlCountries() { return ""; }
function getUrlYears() { return ""; }
function parseCategoriesResponse() { return "[]"; }
function parseCountriesResponse() { return "[]"; }
function parseYearsResponse() { return "[]"; }
