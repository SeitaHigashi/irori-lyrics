# irori-lyrics

A plugin for [irori](https://github.com/SeitaHigashi/irori) that shows the playing track's lyrics and
follows the playback position. It reads the track and position over MPRIS, so it works with any player
(Spotify, mpv, Firefox, …). With several players it follows the one playing, and stays on it when paused.

- **Strip:** when a track with synced lyrics starts, a two-line strip opens under the center island: the
  current line in the accent colour and the next one dimmed. It stays while the track plays and closes a
  few seconds after a pause. Click it to open the panel. The *Strip* setting picks its form: *2 lines*,
  *1 line*, *Track + line* (the island's own row becomes ♪ title, artist | current line) or *Lyric only*
  (the island's row becomes just the current line, centred). Lyrics are never cut with …: long lines wrap.
- **When a line is over** the next one takes its place, dim until it is sung. The intro and breaks of 5 s or more
  show ♪ until 2 s before. The end of a line comes from the lyrics (end times in word-synced lyrics, empty
  timestamps in `.lrc`); without one the line stays until the next starts.
- **Word by word:** when the lyrics have word times, the current line starts dim and each word lights up as it
  is sung, rising a little while it is. Lines without word times light up whole; times are never guessed.
- **Panel:** every line, the current one kept a third from the top. Click a line to seek there; scrolling
  by hand stops following for 4 seconds. Under them: previous, play / pause, next and a seek bar (click or drag),
  also when no lyrics were found. At the bottom: where the lyrics came from and a ±0.5 s offset for
  lyrics that run early or late (kept per track).
- **Bottom island:** the expand button above the panel moves the lyrics to irori's bottom island, over the whole
  screen or half of it: artwork, track, seek bar and playback buttons on the left, the current line large in the middle. Click a line to seek;
  × or Esc closes it. At full size the button right of the playback buttons turns on *Sound effect*: light around
  the artwork that swells with the bass of whatever the computer plays (needs `cava`). Keybind: `qs ipc call sheet toggle lyrics/Stage`.
- **Desktop widgets:** two standalone items can be placed on the wallpaper (right click the wallpaper → **Desktop widgets…**). **Strip** is the small strip above: no frame, it sizes itself to the lyrics, and a click opens the panel. **Poster** is a large 3×3 lyric display (1160 × 320) with no frame, artwork or playback controls: the title sits at the top-left, the current line is large in the centre with the previous and next lines around it. Its colours adapt to the wallpaper directly behind the widget: it reads the wallpaper and the desktop-widget placement from irori's settings, samples that part of the wallpaper, picks the matching generated light/dark accent (adjusting it further only if it is still too close to the local background), picks a readable text colour, and takes its outline and dropped shadow from dark and light shades of the local background. If the wallpaper or placement cannot be read, it falls back to the generated theme. With *Auto-hide Poster* on (off by default) it draws only lyrics that are playing: while paused, with no track, while looking for lyrics, and when none were found or they aren't synced, nothing is shown; it can still be moved or removed in edit mode. Both need an irori build with plugin `widget` items; set *Auto show* to *Off* to keep only the widget.
- **Island button:** a small lyrics icon in the center island while the track has lyrics; it opens the panel.
- **Settings** (the panel's gear opens its page in irori Settings, also under Settings › Plugins; irori 0.20 or later): *Auto show* (While playing / On track change / Off), *Strip*, *Auto-hide Poster* (off), *Local .lrc first*,
  *Online lookup (LRCLIB, PetitLyrics)*, *Word by word*, *Sound effect* (off), *Show early* (0.0–3.0 s: every track is shown that much ahead, on top of
  its own offset).

Needs irori 0.45 or later (panel sizes on the widget grid, the strip's `autoSize` panel and the bottom island, `sheet` items).

## Where lyrics come from

1. A `.lrc` file (word tags `<mm:ss.xx>` are read) next to the playing file (when the player reports a `file://` URL), if *Local .lrc first* is on.
2. [LRCLIB](https://lrclib.net), a free lyrics database that needs no key: an exact lookup by title, artist,
   album and length, else a search by title and artist. A record with word times
   ([Lyricsfile](https://github.com/tranxuanthang/lyricsfile)) is preferred.
3. [PetitLyrics](https://petitlyrics.com) (プチリリ), through the app API (`p0.petitlyrics.com`): word-synced,
   line-synced or plain lyrics. This is not a documented public API and may change without notice.

Both online sources are asked for each track. Their results are scored against the track's title, artist and
length; the better match wins, and when both match at the same level PetitLyrics is preferred. A mismatch is
not used. Every result, including "not found", is cached in `~/.cache/irori/lyrics/`, so each track is looked up
once (a miss is checked again after 7 days). Lyrics without timestamps show as plain text in the panel, and the
strip doesn't open for them. Spotify's own lyrics are not available through its public API, so they aren't used.

## AI tools

With irori's AI tool registry (irori 0.7+), the plugin offers one tool to an AI (irori-agent, or any MCP client when
irori's MCP server is on). It only reads, so it runs without asking (Settings › AI tools).

| Tool | Does |
|---|---|
| `lyrics.current` | The line being sung now, with the previous and next line; `all` adds the whole lyrics |

It uses the song the media player on this computer has (the same player the strip follows) and the same cache,
`.lrc` file and online lookup. It waits up to 8 seconds for a lookup that is still running, and says so when no
lyrics were found. Unsynced lyrics have no current line.

## Power

Nothing runs while the strip and the panel are hidden. While they show, one single-shot timer wakes at the
start of the next word (or line) and re-reads the player's position, so there is no polling and the lines can't drift. The
bottom island also moves its clock once a second, only while it is open and the track plays.
*Sound effect* runs its own cava (30 fps) and redraws the glow, only at full size while the track plays.
In irori's low battery mode the strip doesn't open on its own, lines light up whole, line changes aren't animated, and nothing is
fetched online (the cache still works). The strip never shows over a fullscreen window.

## Install

```sh
git clone https://github.com/SeitaHigashi/irori-lyrics ~/.config/irori/plugins/lyrics
```

The folder must be named `lyrics` (the plugin id). Then in irori: **Settings › Plugins › Rescan**, and switch
**Lyrics** on.

### With Nix

The flake exports the plugin as `packages.<system>.default`, for irori's home-manager module:

```nix
{
  inputs.irori.url = "github:SeitaHigashi/irori";
  inputs.irori-lyrics = {
    url = "github:SeitaHigashi/irori-lyrics";
    inputs.irori.follows = "irori";
  };
  # in your home-manager configuration:
  imports = [ inputs.irori.homeManagerModules.default ];
  programs.irori.plugins = [ inputs.irori-lyrics.packages.${pkgs.system}.default ];
}
```

It still starts off: switch it on in Settings › Plugins.

## Develop

```sh
nix develop
qsdev up            # VM with this checkout at ~/.config/irori/plugins/lyrics
qsdev enable lyrics # first boot / fresh guest disk
qsdev reload        # after editing QML (9p does not forward inotify)
node test.js        # lyrics.js unit tests
plugin-lint         # irori's plugin components check + qmllint syntax check
```

## License

MIT
