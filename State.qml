import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "lyrics.js" as Lyrics

// Shared by the element, the strip and the panel: the playing track's lyrics and the current line.
// Lyrics come from a .lrc beside the playing file, else LRCLIB (lrclib.net, no key), and are cached
// per track in ~/.cache/irori/lyrics/ (misses too, rechecked after 7 days), so a track is looked up once.
// Power: the line timer runs only while a part is on screen (api.active) and the track plays. It is a
// single shot to the next word's (or line's) start that re-reads the player's position each time, never a poll.
QtObject {
  id: s
  required property var api

  // Settings (the panel's gear)
  readonly property string autoShow: api.settings.autoShow ?? "While playing"   // / "On track change" / "Off"
  readonly property bool localFirst: api.settings.localFirst ?? true
  readonly property bool online: api.settings.online ?? true
  readonly property string stripStyle: api.settings.strip ?? "2 lines"   // / "1 line" / "Track + line" / "Lyric only"
  readonly property bool wordByWord: api.settings.wordByWord ?? true
  readonly property real lead: api.settings.lead ?? 0   // seconds every track is shown early
  onLeadChanged: resync()
  property int stages: 0   // open bottom islands (Stage.qml); the strip would only repeat them

  // The player: a playing one, else the one that played last (so a pause doesn't move to another), else the first.
  readonly property var players: Mpris.players.values
  readonly property MprisPlayer playingPlayer: players.find(p => p.isPlaying) ?? null
  property MprisPlayer last: null
  onPlayingPlayerChanged: if (playingPlayer) last = playingPlayer
  readonly property MprisPlayer player: playingPlayer ?? (players.includes(last) ? last : players[0] ?? null)
  readonly property bool playing: player?.isPlaying ?? false
  readonly property string title: player?.trackTitle ?? ""
  readonly property string artist: player?.trackArtist ?? ""
  readonly property string album: player?.trackAlbum ?? ""
  readonly property real length: player?.length ?? 0
  readonly property string url: player?.metadata?.["xesam:url"] ?? ""
  readonly property string track: title ? artist + "\n" + title + "\n" + Math.round(length) : ""

  // "" (no track) | "loading" | "ok" | "none" (nothing found) | "error" (couldn't ask)
  property string status: ""
  property string source: ""       // "local" / "LRCLIB"
  property var lines: []           // synced: [{ t: seconds, text, words?: [{ t, text }] }], sorted
  property var plain: []           // unsynced: [text]
  readonly property bool synced: status === "ok" && lines.length > 0
  property real offset: 0          // seconds added to the position (per track, kept in the cache)
  property bool noPosition: false  // the player plays but never reports a position
  property int index: -1           // current line (synced)
  property var at: ({ line: -1, words: 0, waiting: false })   // the current line, how many of its words are sung, and whether it has yet to start
  // Low battery mode goes back to whole lines.
  readonly property bool words: wordByWord && !api.lowBattery
  readonly property bool hasWords: lines.some(l => !!l.words)
  onWordsChanged: resync()
  // The words to animate on line i, or null: it lights up whole.
  function wordsAt(i) { return words && !noPosition ? (lines[i]?.words ?? null) : null; }
  readonly property string current: index >= 0 && index < lines.length ? lines[index].text : (synced ? "♪" : "")
  readonly property string next: synced && index + 1 < lines.length ? lines[index + 1].text : ""

  readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/irori/lyrics"
  readonly property string agent: "irori-lyrics (https://github.com/SeitaHigashi/irori-lyrics)"
  Component.onCompleted: {
    last = playingPlayer;
    Quickshell.execDetached(["mkdir", "-p", cacheDir]);
  }

  // ---- Showing the strip (api.hold) ----
  // While playing: held as long as synced lyrics play. On track change: held for 4 s after a new track.
  // Low battery mode and Off: never on its own. After a pause it stays for 3 s.
  property bool burst: false
  readonly property bool wantHold: synced && !noPosition && !api.lowBattery && playing && stages === 0
    && (autoShow === "While playing" || (autoShow === "On track change" && burst))
  function holdStrip() { api.hold?.("Strip", true, { row: stripStyle === "Track + line" || stripStyle === "Lyric only" }); }
  onWantHoldChanged: if (wantHold) { release.stop(); holdStrip(); } else if (stages) api.hold?.("Strip", false); else release.restart()
  onStripStyleChanged: if (wantHold) holdStrip()
  property Timer release: Timer { interval: 3000; onTriggered: s.api.hold?.("Strip", false) }
  property Timer burstEnd: Timer { interval: 4000; onTriggered: s.burst = false }

  // ---- Loading ----
  // The title changes before the URL, so wait for the rest of the metadata before reading beside the file.
  onTrackChanged: Qt.callLater(load)
  // Some players send the file's URL after the title: look again once it arrives.
  onUrlChanged: if (localFirst && (source === "local" || status !== "ok")) Qt.callLater(load)
  onLocalFirstChanged: load()
  onOnlineChanged: if (status !== "ok") load()
  property int gen: 0

  function key() {
    // A file name for the cache from artist, title and length (FNV-1a, two 32-bit halves).
    let a = 0x811c9dc5, b = 0x01000193 ^ 0x5bd1e995;
    for (let i = 0; i < track.length; i++) {
      const c = track.charCodeAt(i);
      a = Math.imul(a ^ c, 0x01000193) >>> 0;
      b = Math.imul(b ^ c, 0x01000193 + 0x2c) >>> 0;
    }
    return a.toString(16).padStart(8, "0") + b.toString(16).padStart(8, "0");
  }
  function cachePath() { return cacheDir + "/" + key() + ".json"; }

  function reset() {
    lines = []; plain = []; index = -1; at = { line: -1, words: 0, waiting: false }; offset = 0; noPosition = false; source = "";
    seen = false; playSince = playing ? Date.now() : 0;   // the 6 s below count per track, not per play
    lineTimer.stop();
  }
  function load() {
    gen++;
    reset();
    if (!track) { status = ""; return; }
    status = "loading";
    burst = autoShow === "On track change";
    if (burst) burstEnd.restart();
    readCache(gen);
  }
  function retry() {
    Quickshell.execDetached(["rm", "-f", cachePath()]);
    load();
  }

  // Cache: { source, synced, words, plain, offset, at } (source "none" = a miss; words = the Lyricsfile, if
  // it has word times). An LRCLIB entry from before `words` is looked up once more, keeping its offset.
  function readCache(g) {
    fileText(cachePath(), text => {
      if (g !== gen) return;
      let c = null;
      try { c = JSON.parse(text); } catch (e) {}
      const local = localFirst && url.startsWith("file://");
      if (c?.source === "LRCLIB" && c.words === undefined && online && !api.pauseSync) { ask(g, c); return; }
      // A .lrc entry holds only for the file it was read beside (an older one may hold the previous track's).
      if (c?.source === "local" && c.url !== url) {
        if (local) readLocal(g, null, c.offset); else ask(g);
        return;
      }
      if (c && c.source !== "none") { use(c); return; }
      if (local) { readLocal(g, c); return; }
      if (c && Date.now() - (c.at ?? 0) < 7 * 86400000) { use(c); return; }
      ask(g);
    });
  }
  function readLocal(g, miss, offset) {
    const path = decodeURIComponent(url.slice(7)).replace(/\.[^./]+$/, "") + ".lrc";
    fileText(path, text => {
      if (g !== gen) return;
      if (text && /\[\d+:\d+/.test(text)) store({ source: "local", url: url, synced: text, plain: "", offset: offset });
      else if (miss && Date.now() - (miss.at ?? 0) < 7 * 86400000) use(miss);
      else ask(g);
    });
  }
  // LRCLIB: /api/get with every field (exact match), else /api/search by title + artist, a length within 2 s.
  // An exact match without word times is also searched once, for a record that has them.
  // old: the cached entry being looked up again; it stays if nothing better comes.
  function ask(g, old) {
    if (!online || api.pauseSync) { status = "none"; return; }
    const q = o => Object.keys(o).map(k => k + "=" + encodeURIComponent(o[k])).join("&");
    const save = r => store({ source: "LRCLIB", synced: r.syncedLyrics ?? "", plain: r.plainLyrics ?? "",
      words: r.hasWordSync ? r.lyricsfile ?? "" : "", offset: old?.offset });
    const has = r => !!(r && (r.syncedLyrics || r.plainLyrics));
    const fail = () => { if (g !== gen) return; if (old) use(old); else status = "error"; };
    const search = exact => get("https://lrclib.net/api/search?" + q({ track_name: title, artist_name: artist }), (code, j) => {
      if (g !== gen) return;
      if (code !== 200 || !Array.isArray(j)) { if (exact) save(exact); else fail(); return; }
      const near = j.filter(r => !length || Math.abs((r.duration ?? 0) - length) <= 2);
      const r = near.find(r => r.hasWordSync && has(r)) ?? (exact?.syncedLyrics ? exact : null)
        ?? near.find(r => r.syncedLyrics) ?? exact ?? near.find(r => r.plainLyrics);
      if (r) save(r);
      else if (old) store(Object.assign(old, { words: "" }));
      else store({ source: "none" });
    });
    if (!length || !album) { search(null); return; }
    get("https://lrclib.net/api/get?" + q({ track_name: title, artist_name: artist, album_name: album, duration: Math.round(length) }), (code, j) => {
      if (g !== gen) return;
      if (code === 200 && has(j)) { if (j.hasWordSync) save(j); else search(j); }
      else if (code === 404 || code === 200) search(null);
      else fail();
    });
  }
  function get(u, done) {
    const x = new XMLHttpRequest();
    x.open("GET", u);
    x.setRequestHeader("User-Agent", agent);
    x.setRequestHeader("Lrclib-Client", agent);
    x.timeout = 10000;
    x.onreadystatechange = () => {
      if (x.readyState !== XMLHttpRequest.DONE) return;
      let j = null;
      try { j = JSON.parse(x.responseText); } catch (e) {}
      done(x.status, j);
    };
    x.send();
  }
  function store(c) {
    c.at = Date.now();
    c.offset = c.offset ?? 0;
    writer.path = cachePath();
    writer.setText(JSON.stringify(c));
    use(c);
  }
  function setOffset(v) {
    offset = Math.round(v * 10) / 10;
    fileText(cachePath(), text => {
      let c = null;
      try { c = JSON.parse(text); } catch (e) {}
      if (!c) return;
      c.offset = offset;
      writer.path = cachePath();
      writer.setText(JSON.stringify(c));
    });
    resync();
  }

  function use(c) {
    if (!c || c.source === "none") { status = "none"; return; }
    source = c.source;
    offset = c.offset ?? 0;
    const timed = Lyrics.lyricsfile(c.words);
    lines = Lyrics.breaks(timed.length ? timed : Lyrics.lrc(c.synced ?? ""));
    plain = lines.length ? [] : String(c.plain ?? "").split("\n");
    status = lines.length || plain.join("").trim() ? "ok" : "none";
    resync();
  }
  // ---- Following the position ----
  // One timer to the next word's or line's start; position read fresh each time (the player's own clock).
  readonly property bool following: synced && api.active
  onFollowingChanged: resync()
  onPlayingChanged: { playSince = playing ? Date.now() : 0; resync(); }
  property Connections watch: Connections {
    target: s.player
    function onPositionChanged() { s.resync(); }   // seeks (and irori's own refreshes)
    function onRateChanged() { s.resync(); }
  }
  property double playSince: 0
  property bool seen: false   // this track has reported a position above 0
  function resync() {
    lineTimer.stop();
    if (!following || !player) return;
    const pos = player.position + offset + lead;
    if (player.position > 0) seen = true;
    if (playing && length > 0 && Lyrics.silent(player.position, seen, playSince, Date.now())) noPosition = true;
    let i = -1;
    for (let k = 0; k < lines.length && lines[k].from <= pos; k++) i = k;
    const w = wordsAt(i), n = Lyrics.sung(w, pos);
    const waiting = i >= 0 && pos < lines[i].t;
    at = { line: i, words: n, waiting };   // before index, so a new line never shows the last one's count
    index = i;
    const next = Math.min(w && n < w.length ? w[n].t : Infinity, waiting ? lines[i].t : Infinity,
      i + 1 < lines.length ? lines[i + 1].from : Infinity);
    if (!playing || next === Infinity) return;
    const rate = player.rate > 0 ? player.rate : 1;
    lineTimer.interval = Math.max(30, Math.ceil((next - pos) / rate * 1000) + 20);
    lineTimer.start();
  }
  onPlayerChanged: playSince = playing ? Date.now() : 0
  property Timer lineTimer: Timer { onTriggered: s.resync() }

  function seek(t) {
    if (!player?.canSeek) return;
    player.position = Math.max(0, t - offset);
    resync();
  }

  // The seek bar: the player's own seconds, no lyric offset.
  function seekTo(seconds) {
    if (!player?.canSeek) return;
    player.position = Math.max(0, seconds);
    resync();
  }

  // ---- Files ----
  property FileView reader: FileView { blockLoading: true; printErrors: false }
  property FileView writer: FileView { printErrors: false; atomicWrites: true }
  function fileText(path, done) {
    reader.path = "";
    reader.path = path;
    done(reader.text() ?? "");
  }

  // ---- For AI tools (tools/Current.qml) ----
  // Answers from the song the player has now. A lookup that is still running is waited for (8 s at most);
  // the lyrics come from the same cache / .lrc / LRCLIB path as the strip, so nothing extra is fetched.
  property var aiWaiting: []
  onStatusChanged: if (status !== "loading" && aiWaiting.length) Qt.callLater(aiFlush)
  property Timer aiTimeout: Timer { interval: 8000; onTriggered: s.aiFlush() }
  function aiFlush() {
    aiTimeout.stop();
    const q = aiWaiting; aiWaiting = [];
    for (const f of q) f();
  }
  function aiReady(done) {
    if (status !== "loading") { done(); return; }
    aiWaiting = aiWaiting.concat([done]);
    aiTimeout.restart();
  }
  // all: the whole text too (cut at 6000 characters). → { error } or { data }.
  function aiNow(all) {
    if (!player || !track) return { error: "nothing is playing" };
    const o = { title, artist, playing };
    if (status === "loading") { o.found = false; o.reason = "still searching for the lyrics, ask again in a moment"; return { data: o }; }
    if (status !== "ok") {
      o.found = false;
      o.reason = status === "error" ? "the lyrics lookup failed (network?)" : "no lyrics found for this song";
      return { data: o };
    }
    o.found = true; o.source = source; o.synced = synced;
    if (synced) {
      player.positionChanged();   // the position is only re-read on this signal
      const pos = player.position + offset;
      let i = -1;
      for (let k = 0; k < lines.length && lines[k].t <= pos; k++) i = k;
      o.position_s = Math.round(pos);
      o.current = i >= 0 ? lines[i].text : "(before the first line)";
      if (i > 0) o.previous = lines[i - 1].text;
      if (i + 1 < lines.length) o.next = lines[i + 1].text;
    } else {
      o.note = "these lyrics have no timestamps, so the current line is unknown";
    }
    if (all) {
      const text = (synced ? lines.map(l => l.text) : plain).join("\n");
      o.lyrics = text.length > 6000 ? text.slice(0, 6000) + "…" : text;
    }
    return { data: o };
  }
}
