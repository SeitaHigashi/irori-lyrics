import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "lyrics.js" as Lyrics

// Shared by the element, the strip and the panel: the playing track's lyrics and the current line.
// Lyrics come from a .lrc beside the playing file, else LRCLIB and PetitLyrics, and are cached per track
// in ~/.cache/irori/lyrics/ (misses too, rechecked after 7 days), so a track is looked up once.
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
  property string source: ""       // "local" / "LRCLIB" / "PetitLyrics"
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

  // Cache: { source, synced, words, plain, offset, at, v } (source "none" = a miss; words = the Lyricsfile,
  // if it has word times; v 2 = both online sources compared). Older entries are looked up once more.
  function readCache(g) {
    fileText(cachePath(), text => {
      if (g !== gen) return;
      let c = null;
      try { c = JSON.parse(text); } catch (e) {}
      const local = localFirst && url.startsWith("file://");
      // A .lrc entry holds only for the file it was read beside (an older one may hold the previous track's).
      if (c?.source === "local" && c.url !== url) {
        if (local) readLocal(g, null, c.offset); else ask(g);
        return;
      }
      if (c && c.source !== "local" && c.v !== 2 && online && !api.pauseSync) { ask(g, c); return; }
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
  function q(o) { return Object.keys(o).map(k => k + "=" + encodeURIComponent(o[k])).join("&"); }

  // LRCLIB: /api/get with every field (exact match), else /api/search by title + artist. Every candidate
  // is scored against the track; a missing length is not a reason to reject the search.
  function lrclib(t, done) {
    const has = r => !!(r && (r.syncedLyrics || r.plainLyrics));
    const quality = r => r.hasWordSync && r.lyricsfile ? 3 : r.syncedLyrics ? 2 : 1;
    let best = null;
    const offer = r => {
      if (!has(r)) return;
      const m = Lyrics.match(t, { title: r.trackName ?? "", artist: r.artistName ?? "", album: r.albumName ?? "", duration: r.duration ?? 0 });
      if (m.level < 2) return;
      const cand = {
        source: "LRCLIB", level: m.level, score: m.score,
        synced: r.syncedLyrics ?? "", plain: r.plainLyrics ?? "",
        words: r.hasWordSync ? r.lyricsfile ?? "" : "",
      };
      if (!best || m.level > best.level || (m.level === best.level && (m.score > best.score || (m.score === best.score && quality(r) > quality(best.r)))))
        best = Object.assign(cand, { r: r });
    };
    const search = exact => {
      get("https://lrclib.net/api/search?" + q({ track_name: t.title, artist_name: t.artist }), (code, j) => {
        if (code === 200 && Array.isArray(j)) {
          if (exact) offer(exact);
          for (const r of j) offer(r);
          done(best, true);
        } else if (best) {
          done(best, true);
        } else {
          done(null, code === 404);
        }
      });
    };
    if (!t.length || !t.album) { search(null); return; }
    get("https://lrclib.net/api/get?" + q({ track_name: t.title, artist_name: t.artist, album_name: t.album, duration: Math.round(t.length) }), (code, j) => {
      if (code === 200 && has(j)) {
        offer(j);
        if (j.hasWordSync && j.lyricsfile) { done(best, true); return; }
        search(j);
      } else if (code === 404 || code === 200) {
        search(null);
      } else {
        done(best, !!best);
      }
    });
  }

  // PetitLyrics (p0.petitlyrics.com, the app API; not a documented public API). The highest tier returns
  // WSY word times, an LSY line-timing blob, or plain text; LSY needs a second request for the words.
  function petitFields(t, tier) {
    return { clientAppId: "p1110417", terminalType: "10", lyricsType: String(tier),
      key_title: t.title, key_artist: t.artist, key_album: t.album };
  }
  function petitPost(body, done) {
    const x = new XMLHttpRequest();
    x.open("POST", "https://p0.petitlyrics.com/api/GetPetitLyricsData.php");
    x.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
    x.setRequestHeader("User-Agent", agent);
    x.timeout = 10000;
    x.onreadystatechange = () => {
      if (x.readyState !== XMLHttpRequest.DONE) return;
      let text = null;
      if (x.status === 200) { try { text = x.responseText; } catch (e) {} }
      done(x.status, text);
    };
    x.send(body);
  }
  function petit(t, done) {
    petitPost(q(petitFields(t, 3)), (code, xml) => {
      if (code !== 200 || !xml) { done(null, false); return; }
      let best = null;
      for (const s of Lyrics.petitSongs(xml)) {
        const m = Lyrics.match(t, { title: s.title, artist: s.artist, album: s.album, duration: (s.duration || 0) / 1000 });
        if (m.level < 2) continue;
        if (!best || m.level > best.level || (m.level === best.level && m.score > best.score))
          best = { s: s, level: m.level, score: m.score };
      }
      if (!best) { done(null, true); return; }
      const s = best.s;
      const payload = Lyrics.petitPayload(s.lyricsData);
      if (!payload) { done(null, true); return; }
      const base = { source: "PetitLyrics", level: best.level, score: best.score };
      if (payload.kind === "wsy") {
        done(Object.assign(base, { synced: payload.synced, plain: "", words: "" }), true);
        return;
      }
      if (payload.kind === "plain") {
        done(Object.assign(base, { synced: "", plain: payload.plain, words: "" }), true);
        return;
      }
      petitPost(q(petitFields(t, 1)), (code2, xml2) => {
        if (code2 !== 200 || !xml2) { done(null, false); return; }
        const s2 = Lyrics.petitSongs(xml2).find(x => x.lyricsId === s.lyricsId);
        if (!s2) { done(null, true); return; }
        const p2 = Lyrics.petitPayload(s2.lyricsData);
        const text = p2 && p2.kind === "plain" ? p2.plain : "";
        if (!text) { done(null, true); return; }
        const lrc = Lyrics.petitLrc(text, payload.times);
        done(Object.assign(base, lrc ? { synced: lrc, plain: "", words: "" } : { synced: "", plain: text, words: "" }), true);
      });
    });
  }

  // Ask both online sources, then keep the better match; on a tie, PetitLyrics wins.
  // old: the cached entry being looked up again; it stays if nothing better comes.
  function ask(g, old) {
    if (!online || api.pauseSync) { status = "none"; return; }
    const t = { title: title, artist: artist, album: album, length: length };
    let pending = 2, lr = null, pl = null, failed = 0;
    const settle = () => {
      if (--pending) return;
      if (g !== gen) return;
      const pick = Lyrics.pickBest(lr, pl);
      if (pick) {
        store({ source: pick.source, synced: pick.synced, plain: pick.plain, words: pick.words, offset: old?.offset });
        return;
      }
      const oldLyrics = old && old.source !== "none" ? old : null;
      if (oldLyrics) { use(oldLyrics); return; }
      if (failed === 2) status = "error";
      else store({ source: "none" });
    };
    lrclib(t, (r, ok) => { lr = r; if (!ok) failed++; settle(); });
    petit(t, (r, ok) => { pl = r; if (!ok) failed++; settle(); });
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
    c.v = 2;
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
  // the lyrics come from the same cache / .lrc / online lookup path as the strip, so nothing extra is fetched.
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
