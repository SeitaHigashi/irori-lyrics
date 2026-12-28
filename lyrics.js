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
