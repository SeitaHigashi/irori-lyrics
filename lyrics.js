.pragma library
// Lyrics parsing and word layout (plain JS, so node can test it: test.js).

function sorted(lines) { return lines.sort((a, b) => a.t - b.t); }

// LRC: "[mm:ss.xx]text", several time tags per line allowed; [offset:±ms] shifts every line.
// Enhanced LRC: "<mm:ss.xx>" tags in the text give each word's start.
function lrc(text) {
  const out = [];
  let shift = 0;
  const sec = (m, s) => parseInt(m) * 60 + parseFloat(s.replace(":", "."));
  for (const raw of String(text).split(/\r?\n/)) {
    const o = raw.match(/^\[offset:\s*([+-]?\d+)\]/i);
    if (o) { shift = parseInt(o[1]) / 1000; continue; }
    const tags = [];
    let rest = raw, m;
    while ((m = rest.match(/^\[(\d+):(\d+(?:[.:]\d+)?)\]/))) {
      tags.push(sec(m[1], m[2]));
      rest = rest.slice(m[0].length);
    }
    const line = rest.replace(/<\d+:\d+(?:\.\d+)?>/g, "").trim() || "♪";
    const parts = rest.trim().split(/<(\d+):(\d+(?:\.\d+)?)>/);
    // A tag with no text after it, at the end of the line: when the line is over.
    const n = parts.length, end = n > 1 && !parts[n - 1] ? Math.max(0, sec(parts[n - 3], parts[n - 2]) - shift) : undefined;
    for (const t of tags) {
      const e = { t: Math.max(0, t - shift), text: line };
      // Word and end tags are absolute times, so they only fit a line with a single time tag.
      if (parts.length > 1 && tags.length === 1) {
        if (end !== undefined) e.end = end;
        const words = parts[0] ? [{ t: e.t, text: parts[0] }] : [];
        for (let k = 1; k + 2 < parts.length; k += 3)
          if (parts[k + 2]) words.push({ t: Math.max(0, sec(parts[k], parts[k + 1]) - shift), text: parts[k + 2] });
        if (words.length) e.words = words;
      }
      out.push(e);
    }
  }
  return sorted(out);
}

// A YAML scalar as Lyricsfile writers put it: plain, 'single' or "double" quoted.
function scalar(s) {
  s = s.trim();
  if (s[0] === "'") return s.slice(1, s.lastIndexOf("'")).replace(/''/g, "'");
  if (s[0] === '"') {
    try { return JSON.parse(s.slice(0, s.lastIndexOf('"') + 1)); } catch (e) { return null; }
  }
  return s;
}

// The `lines` of a Lyricsfile 1.0 (github.com/tranxuanthang/lyricsfile): text, start_ms and words[].
// Not a YAML parser: anything it can't read drops that line's words, or all of it (→ the LRC is used).
// Returns [] unless at least one line has word times.
function lyricsfile(src) {
  src = String(src ?? "");
  if (!/^version:\s*['"]?1\.0['"]?\s*$/m.test(src)) return [];
  const lines = [];
  let inLines = false, line = null, word = null, wordsAt = -1;
  for (const raw of src.split(/\r?\n/)) {
    if (/^\S/.test(raw) && !raw.startsWith("-")) { inLines = /^lines:\s*$/.test(raw); continue; }
    if (!inLines) continue;
    const m = raw.match(/^(\s*)(- )?\s*([a-z_]+):(?:\s(.*))?$/);
    if (!m) continue;
    const indent = m[1].length, item = !!m[2], k = m[3], v = m[4] ?? "";
    if (item && (wordsAt < 0 || indent < wordsAt)) { line = { words: [] }; lines.push(line); word = null; wordsAt = -1; }
    else if (item) { word = {}; line.words.push(word); }
    if (!line) continue;
    if (k === "words") { wordsAt = indent + (item ? 2 : 0); word = null; continue; }
    // A key back at the line's depth ends the word list.
    if (!item && word && indent <= wordsAt) { word = null; wordsAt = -1; }
    const to = word ?? line;
    if (k === "text") to.text = scalar(v);
    else if (k === "start_ms") to.t = parseInt(v) / 1000;
    else if (k === "end_ms") to.end = parseInt(v) / 1000;
  }
  let any = false;
  const out = [];
  for (const l of lines) {
    if (!isFinite(l.t)) return [];
    const e = { t: l.t, text: String(l.text ?? "").trim() || "♪" };
    const ok = l.words.length && l.words.every(w => typeof w.text === "string" && isFinite(w.t));
    if (ok && l.words.map(w => w.text).join("").trim() === e.text) { e.words = l.words; any = true; }
    const end = l.end ?? l.words[l.words.length - 1]?.end;
    if (isFinite(end)) e.end = end;
    out.push(e);
  }
  return any ? sorted(out) : [];
}

// When each line becomes the current one (`from`, up to its own start `t`): as soon as the line before it is over,
// or 2 s ahead after the intro or a break of 5 s or more, which show ♪. A shorter ♪ line is dropped. A line with
// no known end stays until the next one starts; nothing is guessed.
function breaks(lines) {
  const out = [];
  let over = 0;   // when the line before is over (undefined: unknown)
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i], next = lines[i + 1];
    if (l.text === "♪") {
      const start = over ?? l.t;
      over = start;   // a short one: the next line takes over where the break began
      if (next && next.t - start < 5) continue;
      out.push({ t: start, from: start, text: "♪" });
      over = next ? next.t - 2 : undefined;
      continue;
    }
    let from = l.t;
    if (over !== undefined && l.t - over < 5) from = Math.min(over, l.t);
    else if (over !== undefined) {   // the intro (index -1 is ♪) or a long break with no ♪ line of its own
      if (out.length) out.push({ t: over, from: over, text: "♪" });
      from = l.t - 2;
    }
    out.push(Object.assign({}, l, { from }));
    over = l.end;
  }
  return out;
}

// Words sung at `pos`: how many have started.
function sung(words, pos) {
  let n = 0;
  while (words && n < words.length && words[n].t <= pos) n++;
  return n;
}

// Rows for a line of `max` px: break between words, never inside one that is split into syllables
// (CJK text, which has no spaces, breaks between any two segments). width(text) measures.
// Returns rows of { text, i } (i = the word's index in the line).
function rows(words, max, width) {
  const cjk = /[\u3000-\u30ff\u3400-\u9fff\uac00-\ud7af\uff00-\uffef]/;
  const chunks = [];
  words.forEach((w, i) => {
    const prev = i ? words[i - 1].text : "";
    if (!i || /\s$/.test(prev) || cjk.test(prev.slice(-1)) || cjk.test(w.text[0] ?? "")) chunks.push([]);
    chunks[chunks.length - 1].push({ text: w.text, i });
  });
  const out = [];
  let row = [], used = 0;
  for (const c of chunks) {
    const all = c.map(w => w.text).join("");
    if (row.length && used + width(all.replace(/\s+$/, "")) > max + 1) { out.push(row); row = []; used = 0; }
    row = row.concat(c);
    used += width(all);
  }
  if (row.length) out.push(row);
  return out;
}

// A player that reports no position: still 0 more than 6 s into the track, and never above 0.
function silent(position, seen, since, now) {
  return position === 0 && !seen && since > 0 && now - since > 6000;
}

// ---- PetitLyrics ----
// The app API answers a form POST with XML; <lyricsData> is base64 and holds one of three payloads:
// plain UTF-8, an LSY binary with line timestamps only (words come from the plain-text tier), or a WSY
// (<wsy>) XML with a time per word. Nothing below needs a browser or Qt: node tests exercise it directly.

const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

function b64(s) {
  const out = [];
  let buf = 0, bits = 0;
  for (let i = 0; i < s.length; i++) {
    const ch = s.charCodeAt(i);
    if (ch === 61) break;                       // '='
    if (ch <= 32 || ch > 126) continue;         // whitespace in folded base64
    const v = B64.indexOf(s[i]);
    if (v < 0) continue;
    buf = (buf << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((buf >> bits) & 0xff);
      buf &= (1 << bits) - 1;
    }
  }
  return out;
}

function utf8(bytes) {
  let out = "";
  for (let i = 0; i < bytes.length; ) {
    const b = bytes[i++];
    if (b < 0x80) out += String.fromCharCode(b);
    else if (b < 0xe0) out += String.fromCharCode(((b & 0x1f) << 6) | (bytes[i++] & 0x3f));
    else if (b < 0xf0) out += String.fromCharCode(((b & 0x0f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f));
    else {
      const cp = ((b & 0x07) << 18) | ((bytes[i++] & 0x3f) << 12) | ((bytes[i++] & 0x3f) << 6) | (bytes[i++] & 0x3f);
      const c = cp - 0x10000;
      out += String.fromCharCode(0xd800 + (c >> 10), 0xdc00 + (c & 0x3ff));
    }
  }
  return out;
}

function codePoint(n) {
  if (n <= 0xffff) return String.fromCharCode(n);
  n -= 0x10000;
  return String.fromCharCode(0xd800 + (n >> 10), 0xdc00 + (n & 0x3ff));
}

function xmlText(s) {
  return String(s).replace(/&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);/g, (m, e) => {
    if (e[0] === "#") {
      const n = e[1] === "x" || e[1] === "X" ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
      return isFinite(n) ? codePoint(n) : m;
    }
    return { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" }[e] ?? m;
  });
}

function xmlTag(s, name) {
  const m = new RegExp("<" + name + "(?:\\s[^>]*)?>([\\s\\S]*?)</" + name + ">").exec(s);
  return m ? xmlText(m[1]) : null;
}

// The <song> records in a PetitLyrics API response.
function petitSongs(xml) {
  const out = [];
  const re = /<song(?:\s[^>]*)?>([\s\S]*?)<\/song>/g;
  let m;
  while ((m = re.exec(xml))) {
    const b = m[1];
    out.push({
      lyricsId: xmlTag(b, "lyricsId") ?? "",
      title: xmlTag(b, "title") ?? "",
      artist: xmlTag(b, "artist") ?? "",
      album: xmlTag(b, "album") ?? "",
      duration: Number(xmlTag(b, "duration") ?? 0),
      lyricsType: Number(xmlTag(b, "lyricsType") ?? 0),
      lyricsData: xmlTag(b, "lyricsData") ?? "",
    });
  }
  return out;
}

// LRC wants mm:ss.xx; LSY times are centiseconds and WSY times are milliseconds.
function lrcTime(sec) {
  const cs = Math.max(0, Math.round(sec * 100));
  const m = Math.floor(cs / 6000), s = Math.floor((cs % 6000) / 100), c = cs % 100;
  return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s + "." + (c < 10 ? "0" : "") + c;
}

// The LSY blob's 16-bit timestamps roll over every ~10.9 minutes (65536 centiseconds); unwrap them.
// Returns seconds, or null if the blob is not a well-formed LSY payload.
function lsyTimes(b) {
  if (b.length < 0xcc) return null;
  const magic = "MHDROBJT";
  for (let i = 0; i < magic.length; i++) if (b[i] !== magic.charCodeAt(i)) return null;
  const n = (b[0x38] | (b[0x39] << 8) | (b[0x3a] << 16) | (b[0x3b] << 24)) >>> 0;
  if (n < 1 || n > 10000) return null;
  const slot = b[0x42] | (b[0x43] << 8);
  if (slot > 0 && b.length !== 0xcc + 2 * n + slot * n) return null;
  if (b.length < 0xcc + 2 * n) return null;
  let key = b[0x1a] | (b[0x1b] << 8);
  if (b[0x19]) {
    key = ((key & 0x0003) | ((key & 0x000c) << 2) | ((key & 0x0030) >> 2) |
      ((key & 0x00c0) << 2) | ((key & 0x0300) >> 2) | ((key & 0x0c00) << 2) |
      ((key & 0x3000) >> 2) | (key & 0xc000)) & 0xffff;
  }
  const out = [];
  let wraps = 0, prev = 0;
  for (let i = 0; i < n; i++) {
    const cs = (b[0xcc + 2 * i] | (b[0xcc + 2 * i + 1] << 8)) ^ key;
    if (i > 0 && cs < prev) wraps++;
    prev = cs;
    out.push((cs + wraps * 65536) / 100);
  }
  return out;
}

// WSY (<wsy>) lines and words → LRC with <mm:ss.xx> word tags.
function wsyLrc(xml) {
  const out = [];
  const re = /<line(?:\s[^>]*)?>([\s\S]*?)<\/line>/g;
  let m;
  while ((m = re.exec(xml))) {
    const b = m[1], lineStr = xmlTag(b, "linestring") ?? "";
    const words = [];
    const wre = /<word(?:\s[^>]*)?>([\s\S]*?)<\/word>/g;
    let w;
    while ((w = wre.exec(b))) {
      const wb = w[1];
      const start = Number(xmlTag(wb, "starttime"));
      const end = Number(xmlTag(wb, "endtime"));
      if (!isFinite(start)) continue;
      words.push({ start: start / 1000, end: isFinite(end) ? end / 1000 : start / 1000, text: xmlTag(wb, "wordstring") ?? "" });
    }
    if (!words.length) continue;
    words.sort((a, b) => a.start - b.start);
    // Put the separators from <linestring> on the word before them ("Hello " not "Hello" + " world").
    const parts = [];
    let pos = 0;
    for (let i = 0; i < words.length; i++) {
      const text = words[i].text;
      const idx = text ? lineStr.indexOf(text, pos) : -1;
      let piece;
      if (idx >= 0) {
        const next = i + 1 < words.length ? words[i + 1].text : "";
        let end = lineStr.length;
        if (next) {
          const ni = lineStr.indexOf(next, idx + text.length);
          if (ni >= 0) end = ni; else end = idx + text.length;
        }
        piece = lineStr.slice(idx, end);
        pos = end;
      } else {
        piece = text + (i + 1 < words.length ? " " : "");
      }
      parts.push(piece);
    }
    let lrc = "[" + lrcTime(words[0].start) + "]";
    for (let i = 0; i < words.length; i++) lrc += "<" + lrcTime(words[i].start) + ">" + parts[i];
    const last = words[words.length - 1];
    if (isFinite(last.end)) lrc += "<" + lrcTime(last.end) + ">";
    out.push(lrc);
  }
  return out.length ? out.join("\n") : null;
}

// Base64 <lyricsData>: { kind: "plain", plain } | { kind: "wsy", synced } | { kind: "lsy", times }.
function petitPayload(data) {
  const bytes = b64(String(data ?? ""));
  if (!bytes.length) return null;
  const text = utf8(bytes);
  const head = text.replace(/^\uFEFF/, "").replace(/^\s+/, "");
  if (head.startsWith("<wsy")) {
    const synced = wsyLrc(head);
    return synced ? { kind: "wsy", synced, plain: "" } : null;
  }
  const times = lsyTimes(bytes);
  if (times) return { kind: "lsy", times };
  if (bytes.length && bytes.indexOf(0) >= 0) return null;
  return { kind: "plain", synced: "", plain: text };
}

// Plain-text tier + LSY line times → LRC. The text's trailing newline is not a lyric line, and the
// counts must agree: pairing the wrong lines is worse than showing plain text.
function petitLrc(text, times) {
  const lines = String(text).replace(/\r\n?/g, "\n").split("\n");
  while (lines.length && !lines[lines.length - 1].trim()) lines.pop();
  const t = times.slice();
  while (t.length > lines.length) t.pop();
  if (!t.length || t.length !== lines.length) return null;
  return lines.map((line, i) => "[" + lrcTime(t[i]) + "]" + line).join("\n");
}

// ---- Matching a result to the playing track ----
// Match levels: 4 exact title + artist, length within 2 s; 3 same or near-exact title/artist within 5 s;
// 2 exact title + artist (other length), or near-exact title + artist; 1 fuzzy; 0 different song.
function norm(s) {
  s = String(s ?? "");
  if (s.normalize) s = s.normalize("NFKC");
  // Whitespace and punctuation, but not Japanese text marks such as 々, 〆 and 〇.
  return s.toLowerCase().replace(/[\s\u2000-\u206f\u3000-\u3003\u3008-\u301f\u3030\u303d\u30fb\uff01-\uff0f\uff1a-\uff20\uff3b-\uff40\uff5b-\uff65\x21-\x2f\x3a-\x40\x5b-\x60\x7b-\x7e]/g, "");
}

function baseTitle(s) {
  s = String(s ?? "");
  if (s.normalize) s = s.normalize("NFKC");
  return s.replace(/\([^()]*\)|\[[^\[\]]*\]|（[^（）]*）|【[^【】]*】/g, " ");
}

function chars(s) {
  const out = [];
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) { out.push(s.slice(i, i + 2)); i++; }
    else out.push(s[i]);
  }
  return out;
}

function sim(a, b) {
  if (!a || !b) return 0;
  if (a === b) return 1;
  const x = chars(a), y = chars(b);
  let prev = [];
  for (let j = 0; j <= y.length; j++) prev[j] = j;
  for (let i = 1; i <= x.length; i++) {
    const cur = [i];
    for (let j = 1; j <= y.length; j++) cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] === y[j - 1] ? 0 : 1));
    prev = cur;
  }
  return 1 - prev[y.length] / Math.max(x.length, y.length);
}

// track: { title, artist, length (s) }; cand: { title, artist, duration (s) }.
function match(track, cand) {
  const ts = Math.max(sim(norm(track.title), norm(cand.title)), sim(norm(baseTitle(track.title)), norm(baseTitle(cand.title))));
  const as = sim(norm(track.artist), norm(cand.artist));
  let dur = 0.5;   // unknown
  if (track.length > 0 && cand.duration > 0) {
    const d = Math.abs(track.length - cand.duration);
    dur = d <= 2 ? 1 : d <= 5 ? 0.7 : d <= 10 ? 0.35 : 0;
  }
  const score = ts * 200 + as * 100 + dur * 50;
  const exact = ts >= 0.99 && as >= 0.99;
  let level = 0;
  if (exact) level = dur >= 0.99 ? 4 : dur >= 0.7 ? 3 : dur > 0 ? 2 : 1;
  else if (ts >= 0.85 && as >= 0.85) level = dur >= 0.7 ? 3 : 2;
  else if (ts >= 0.75 && as >= 0.5) level = 1;
  return { level, score };
}

// Between an LRCLIB and a PetitLyrics result, the higher match level wins; a tie goes to PetitLyrics.
function pickBest(lrclib, petit) {
  if (!lrclib) return petit || null;
  if (!petit) return lrclib;
  return petit.level >= lrclib.level ? petit : lrclib;
}
