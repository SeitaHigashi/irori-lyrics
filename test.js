// node test.js
const assert = require("assert");
const src = require("fs").readFileSync(__dirname + "/lyrics.js", "utf8").replace(".pragma library", "");
const L = new Function(src + "; return { lrc, lyricsfile, sung, rows, silent, hit };")();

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
assert.deepStrictEqual(l[0], { t: 9.5, text: "Hello world", words: [{ t: 9.5, text: "Hello " }, { t: 10.5, text: "world" }] });
assert.deepStrictEqual(l.map(x => x.text), ["Hello world", "twice", "♪", "twice"]);

assert.strictEqual(L.sung(f[0].words, 11), 0);
assert.strictEqual(L.sung(f[0].words, 12.8), 2);
const w = s => s.map(text => ({ text }));
const r = (words, max) => L.rows(w(words), max * 10, s => s.length * 10).map(x => x.map(y => y.text).join(""));
assert.deepStrictEqual(r(["ab ", "cd ", "ef"], 5), ["ab cd ", "ef"]);
assert.deepStrictEqual(r(["ab ", "syl", "la", "ble"], 8), ["ab ", "syllable"]);
assert.deepStrictEqual(r(["夜", "を", "駆", "け"], 2), ["夜を", "駆け"]);
// position stuck at 0: only silent when the track never reported one
assert.strictEqual(L.silent(0, false, 1000, 8000), true);
assert.strictEqual(L.silent(0, false, 1000, 5000), false);
assert.strictEqual(L.silent(0, true, 1000, 8000), false);
assert.strictEqual(L.silent(3, false, 1000, 8000), false);
// hit: silence stays dark, a held note doesn't stay lit, each kick over it rings once
assert.strictEqual(L.hit(null, [0, 0, 0, 0]).v, 0);
let st = null, rings = 0, held = 0;
for (let i = 0; i < 300; i++) {
  st = L.hit(st, [i % 15 < 2 ? 0.9 : 0.1, 0.6, 0.1, 0]);
  if (i < 60) continue;
  if (st.ring) rings++;
  if (i % 15 === 12) held = Math.max(held, st.v);
}
assert.strictEqual(rings, 16);
assert.ok(held < 0.1);
// a hit that rises over several frames still rings once
st = null; rings = 0;
for (let i = 0; i < 120; i++) {
  st = L.hit(st, [[0.2, 0.33, 0.46, 0.6, 0.4][i % 20] ?? 0.1, 0.1, 0.1, 0]);
  if (i >= 40 && st.ring) rings++;
}
assert.strictEqual(rings, 4);
console.log("ok");
