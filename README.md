# irori-lyrics

A plugin for [irori](https://github.com/SeitaHigashi/irori) that shows the playing track's lyrics and
follows the playback position. It reads the track and position over MPRIS, so it works with any player
(Spotify, mpv, Firefox, …).

- **Strip:** when a track with synced lyrics starts, a two-line strip opens under the center island: the
  current line in the accent colour and the next one dimmed. It stays while the track plays and closes a
  few seconds after a pause. Click it to open the panel. The *Strip* setting picks its form: *2 lines*,
  *1 line*, *Track + line* (the island's own row becomes ♪ title, artist | current line) or *Lyric only*
  (the island's row becomes just the current line, centred). Lyrics are never cut with …: long lines wrap.
- **Panel:** every line, the current one kept a third from the top. Click a line to seek there; scrolling
  by hand stops following for 4 seconds. At the bottom: where the lyrics came from and a ±0.5 s offset for
  lyrics that run early or late (kept per track).
- **Island button:** a small lyrics icon in the center island while the track has lyrics; it opens the panel.
- **Settings** (the panel's gear): *Auto show* (While playing / On track change / Off), *Strip*, *Local .lrc first*,
  *Online lookup (LRCLIB)*.

Needs irori with plugin API `hold()` (irori PR "Plugin API: hold").

## Where lyrics come from

1. A `.lrc` file next to the playing file (when the player reports a `file://` URL), if *Local .lrc first* is on.
2. [LRCLIB](https://lrclib.net), a free lyrics database that needs no key: an exact lookup by title, artist,
   album and length, else a search by title and artist with a length within 2 seconds.

Every result, including "not found", is cached in `~/.cache/irori/lyrics/`, so each track is looked up once
(a miss is checked again after 7 days). Lyrics without timestamps show as plain text in the panel, and the
strip doesn't open for them. Spotify's own lyrics are not available through its public API, so they aren't used.

## Power

Nothing runs while the strip and the panel are hidden. While they show, one single-shot timer wakes at the
start of the next line and re-reads the player's position, so there is no polling and the lines can't drift.
In irori's low battery mode the strip doesn't open on its own, line changes aren't animated, and nothing is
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

## License

MIT
