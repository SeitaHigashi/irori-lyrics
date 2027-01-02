// node test.js
const assert = require("assert");
const src = require("fs").readFileSync(__dirname + "/lyrics.js", "utf8").replace(".pragma library", "");
const L = new Function(src + "; return { lrc, lyricsfile, breaks, sung, rows, silent, petitSongs, petitPayload, petitLrc, match, pickBest };")();

const yaml = `version: '1.0'
metadata:
  title: 'T'
lines:
  - text: 'It''s a line'
    start_ms: 12000
    end_ms: 15500
    words:
      - text: 'It''s '
        start_ms: 12000
      - text: "a "
        start_ms: 12800
        end_ms: 14000
      - text: line
        start_ms: 14000
  - text: no words here
    start_ms: 16000
plain: |
  - text: not a line
`;
const f = L.lyricsfile(yaml);
assert.strictEqual(f.length, 2);
assert.strictEqual(f[0].text, "It's a line");
assert.deepStrictEqual(f[0].words.map(w => w.t), [12, 12.8, 14]);
assert.strictEqual(f[1].words, undefined);
assert.strictEqual(f[1].text, "no words here");
// Block sequences at the parent's indent (another common YAML style).
const flat = yaml.replace(/^ {2}(?=- text|  )/gm, "").replace("metadata:\ntitle", "metadata:\n  title");
assert.deepStrictEqual(L.lyricsfile(flat), f);
assert.deepStrictEqual(L.lyricsfile(yaml.replace("'1.0'", "'2.0'")), []);
assert.deepStrictEqual(L.lyricsfile(""), []);
// Words that don't add up to the line are dropped.
assert.deepStrictEqual(L.lyricsfile(yaml.replace('"a "', '"b "')), []);

const l = L.lrc("[offset:+500]\n[00:10.00]<00:10.00>Hello <00:11.00>world<00:12.00>\n[00:13.00][00:20.00]twice\n[00:15.00]");
assert.deepStrictEqual(l[0], { t: 9.5, text: "Hello world", end: 11.5, words: [{ t: 9.5, text: "Hello " }, { t: 10.5, text: "world" }] });
assert.deepStrictEqual(l.map(x => x.text), ["Hello world", "twice", "♪", "twice"]);

assert.strictEqual(L.sung(f[0].words, 11), 0);
assert.strictEqual(L.sung(f[0].words, 12.8), 2);
const w = s => s.map(text => ({ text }));
const r = (words, max) => L.rows(w(words), max * 10, s => s.length * 10).map(x => x.map(y => y.text).join(""));
assert.deepStrictEqual(r(["ab ", "cd ", "ef"], 5), ["ab cd ", "ef"]);
assert.deepStrictEqual(r(["ab ", "syl", "la", "ble"], 8), ["ab ", "syllable"]);
assert.deepStrictEqual(r(["夜", "を", "駆", "け"], 2), ["夜を", "駆け"]);
// When a line is over the next one takes its place; 5 s or more of nothing is ♪ until 2 s before.
const b = x => L.breaks(x.map(([t, text, end]) => ({ t, text, end }))).map(y => [y.from, y.text]);
assert.deepStrictEqual(b([[3, "a", 5], [8, "b", 9], [20, "c"], [30, "d"]]), [[0, "a"], [5, "b"], [9, "♪"], [18, "c"], [30, "d"]]);
assert.deepStrictEqual(b([[10, "a"], [12, "♪"], [14, "b"], [16, "♪"], [30, "c"], [40, "♪"]]), [[8, "a"], [12, "b"], [16, "♪"], [28, "c"], [40, "♪"]]);
assert.strictEqual(L.lyricsfile(yaml.replace("start_ms: 12000\n    end_ms", "start_ms: 12000\n    end_ms"))[0].end, 15.5);
// position stuck at 0: only silent when the track never reported one
assert.strictEqual(L.silent(0, false, 1000, 8000), true);
assert.strictEqual(L.silent(0, false, 1000, 5000), false);
assert.strictEqual(L.silent(0, true, 1000, 8000), false);
assert.strictEqual(L.silent(3, false, 1000, 8000), false);

// PetitLyrics: response XML, payload kinds, and timings.
const b64 = (s) => Buffer.from(s, "utf8").toString("base64");
const songsXml = `<response><songs><song><lyricsId>123</lyricsId><title>夜 &amp; 朝</title><artist>人</artist>` +
  `<album>盤</album><duration>275069</duration><lyricsType>2</lyricsType><lyricsData>${b64("a\nb\n")}</lyricsData>` +
  `</song></songs></response>`;
const ps = L.petitSongs(songsXml);
assert.strictEqual(ps.length, 1);
assert.strictEqual(ps[0].title, "夜 & 朝");
assert.strictEqual(ps[0].duration, 275069);
assert.strictEqual(ps[0].lyricsType, 2);
assert.strictEqual(ps[0].lyricsData, b64("a\nb\n"));
assert.deepStrictEqual(L.petitSongs("<response/>"), []);

const wp = L.petitPayload(b64(`<wsy><line><linestring>Hello world</linestring>` +
  `<word><starttime>3790</starttime><wordstring>Hello</wordstring><endtime>4590</endtime></word>` +
  `<word><starttime>4600</starttime><wordstring>world</wordstring><endtime>5150</endtime></word>` +
  `</line></wsy>`));
assert.strictEqual(wp.kind, "wsy");
const wl = L.lrc(wp.synced);
assert.strictEqual(wl.length, 1);
assert.strictEqual(wl[0].text, "Hello world");
assert.strictEqual(wl[0].t, 3.79);
assert.strictEqual(wl[0].end, 5.15);
assert.deepStrictEqual(wl[0].words, [{ t: 3.79, text: "Hello " }, { t: 4.6, text: "world" }]);
assert.strictEqual(L.petitPayload(""), null);

const plain = L.petitPayload(b64("line 1\r\nline 2\r\n"));
assert.strictEqual(plain.kind, "plain");
assert.strictEqual(plain.plain, "line 1\r\nline 2\r\n");

// LSY: header offsets, key permutation, timestamps and rollover.
const lsy = Buffer.alloc(0xcc + 3 * 2 + 3 * 4);
lsy.write("MHDROBJT", 0, "ascii");
lsy[0x19] = 0;
lsy.writeUInt16LE(0x1234, 0x1a);
lsy.writeUInt32LE(3, 0x38);
lsy.writeUInt16LE(4, 0x42);
[65530, 10, 300].forEach((cs, i) => lsy.writeUInt16LE(cs ^ 0x1234, 0xcc + 2 * i));
const lp = L.petitPayload(lsy.toString("base64"));
assert.strictEqual(lp.kind, "lsy");
assert.deepStrictEqual(lp.times, [655.3, 655.46, 658.36]);
assert.strictEqual(L.petitLrc("a\nb\nc\n", [1, 2, 3]), "[00:01.00]a\n[00:02.00]b\n[00:03.00]c");
assert.strictEqual(L.petitLrc("a\nb\n", [1, 2, 3]), "[00:01.00]a\n[00:02.00]b");
assert.strictEqual(L.petitLrc("a\nb\n", [1]), null);
lsy[0x19] = 1;
lsy.writeUInt16LE(0x1234, 0x1a);
const k = 0x1234;
const permKey = ((k & 0x0003) | ((k & 0x000c) << 2) | ((k & 0x0030) >> 2) |
  ((k & 0x00c0) << 2) | ((k & 0x0300) >> 2) | ((k & 0x0c00) << 2) |
  ((k & 0x3000) >> 2) | (k & 0xc000)) & 0xffff;
[100, 200, 300].forEach((cs, i) => lsy.writeUInt16LE(cs ^ permKey, 0xcc + 2 * i));
assert.deepStrictEqual(L.petitPayload(lsy.toString("base64")).times, [1, 2, 3]);

// Match levels, and PetitLyrics on a tie.
const track = { title: "夜に駆ける", artist: "YOASOBI", length: 275.07 };
assert.strictEqual(L.match(track, { title: "夜に駆ける", artist: "YOASOBI", duration: 275.069 }).level, 4);
assert.strictEqual(L.match(track, { title: "夜に駆ける", artist: "YOASOBI", duration: 271 }).level, 3);
assert.strictEqual(L.match(track, { title: "夜に駆ける", artist: "YOASOBI", duration: 300 }).level, 1);
assert.strictEqual(L.match(track, { title: "Lemon", artist: "米津玄師", duration: 255 }).level, 0);
assert.strictEqual(L.match({ title: "Lemon", artist: "米津玄師", length: 255.5 }, { title: "Lemon (Remastered)", artist: "米津玄師", duration: 255 }).level, 4);
assert.strictEqual(L.match({ title: "Ｌｅｍｏｎ", artist: "米津玄師", length: 255.5 }, { title: "Lemon", artist: "米津玄師", duration: 255 }).level, 4);
assert.strictEqual(L.match({ title: "日々", artist: "人", length: 10 }, { title: "日", artist: "人", duration: 10 }).level, 0);
assert.strictEqual(L.match(track, { title: "夜に駆ける", artist: "YOASOBI" }).level, 2);
assert.deepStrictEqual(L.pickBest({ level: 4, source: "LRCLIB" }, { level: 4, source: "PetitLyrics" }), { level: 4, source: "PetitLyrics" });
assert.deepStrictEqual(L.pickBest({ level: 4, source: "LRCLIB" }, { level: 3, source: "PetitLyrics" }), { level: 4, source: "LRCLIB" });
assert.deepStrictEqual(L.pickBest(null, { level: 2 }), { level: 2 });
console.log("ok");
