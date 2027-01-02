pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// The colours Poster draws with. They come from the part of the wallpaper actually behind the widget (the
// wallpaper file and the desktop-widget placement live in irori's settings.json), so a widget on a dark
// corner of a light wallpaper still gets light, readable text. One of the generated light/dark accents is
// picked and keeps its hue, lifted or lowered only as far as the local background needs. The outline and
// shadow take dark and light shades of the local background itself. Falls back to the generated theme when
// sampling is not possible (missing wallpaper, placement or Quantizer result).
QtObject {
  id: root
  required property var api
  property real boxWidth: 0
  property real boxHeight: 0

  readonly property var t: api.theme
  readonly property var screen: {
    const screens = Quickshell.screens;
    return screens.find(s => s.name === root.api.monitor) ?? screens[0] ?? null;
  }
  readonly property string configPath: {
    const home = Quickshell.env("HOME") || "";
    const base = Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config");
    return base + "/irori/settings.json";
  }

  property var settings: ({})
  property string wallpaperPath: ""
  property var placement: null
  property color accentLight: root.t.accent
  property color accentDark: root.t.accent
  property int imageWidth: 0
  property int imageHeight: 0
  property var colors: []

  property FileView configFile: FileView {
    path: root.configPath
    blockLoading: true
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onTextChanged: root.readConfig()
    onLoaded: root.readConfig()
  }

  Component.onCompleted: readConfig()

  function readConfig() {
    let s = {};
    const raw = configFile.text() ?? "";
    try { s = raw ? JSON.parse(raw) : {}; } catch (e) { s = {}; }
    settings = s;
    wallpaperPath = typeof s.wallpaper === "string" ? s.wallpaper : "";
    const list = s.widgets && root.api.monitor ? s.widgets[root.api.monitor] : null;
    placement = Array.isArray(list) ? (list.find(e => e && e.name === "lyrics/widget:Poster") ?? null) : null;
    // The generated light and dark accents from the current theme, so the local background can pick the
    // matching one instead of only adjusting the active theme's accent. Manual accents get the same
    // lightened dark tone that ThemeGen derives for them.
    const themeWall = s.themeWall !== false;
    const light = themeWall
      ? (typeof s.accent === "string" && s.accent ? s.accent : root.t.accent)
      : (typeof s.manualAccent === "string" && s.manualAccent ? s.manualAccent : root.t.accent);
    accentLight = light;
    accentDark = themeWall && typeof s.accentDark === "string" && s.accentDark ? s.accentDark : Qt.lighter(accentLight, 1.7);
  }

  readonly property string wallpaperUrl: {
    const p = root.wallpaperPath;
    return p ? "file://" + p.split("/").map(encodeURIComponent).join("/") : "";
  }

  // Only used for its sourceSize (the original image dimensions), to map the widget box into image pixels.
  property Image wallpaperInfo: Image {
    source: root.wallpaperUrl
    asynchronous: true
    onSourceChanged: { root.imageWidth = 0; root.imageHeight = 0; }
    onStatusChanged: {
      if (status === Image.Ready) {
        root.imageWidth = sourceSize.width;
        root.imageHeight = sourceSize.height;
      } else if (status === Image.Error) {
        root.imageWidth = 0;
        root.imageHeight = 0;
      }
    }
  }

  // The wallpaper is shown by the compositor covering the monitor, centred. Convert the widget's box on the
  // (logical) monitor into source-image pixels. Handles fractional scaling and images of a different shape.
  readonly property rect sampleRect: {
    if (!root.screen || !root.placement || root.boxWidth <= 0 || root.boxHeight <= 0
      || root.imageWidth <= 0 || root.imageHeight <= 0) return Qt.rect(0, 0, 0, 0);
    const sw = root.screen.width, sh = root.screen.height;
    if (!(sw > 0 && sh > 0)) return Qt.rect(0, 0, 0, 0);
    const dpr = root.screen.devicePixelRatio > 0 ? root.screen.devicePixelRatio : 1;
    const devW = sw * dpr, devH = sh * dpr;
    const iw = root.imageWidth, ih = root.imageHeight;
    const scale = Math.max(devW / iw, devH / ih);
    const offX = (iw * scale - devW) / 2, offY = (ih * scale - devH) / 2;
    const wx = (Number(root.placement.x) || 0) * dpr, wy = (Number(root.placement.y) || 0) * dpr;
    let sx = (wx + offX) / scale, sy = (wy + offY) / scale;
    let sw2 = root.boxWidth * dpr / scale, sh2 = root.boxHeight * dpr / scale;
    sx = Math.max(0, Math.min(iw - 1, sx));
    sy = Math.max(0, Math.min(ih - 1, sy));
    sw2 = Math.max(1, Math.min(iw - sx, sw2));
    sh2 = Math.max(1, Math.min(ih - sy, sh2));
    return Qt.rect(Math.round(sx), Math.round(sy), Math.max(1, Math.round(sw2)), Math.max(1, Math.round(sh2)));
  }
  readonly property bool canSample: root.wallpaperUrl !== "" && root.sampleRect.width > 0 && root.sampleRect.height > 0
  onSampleRectChanged: root.colors = []
  onCanSampleChanged: if (!root.canSample) root.colors = []

  property ColorQuantizer quantizer: ColorQuantizer {
    source: root.canSample ? root.wallpaperUrl : ""
    imageRect: root.sampleRect
    depth: 3
    rescaleSize: 32
    onColorsChanged: root.colors = colors
  }

  readonly property bool sampled: root.canSample && root.colors.length > 0
  readonly property var computed: root.sampled ? root.localPalette(root.colors) : root.fallbackPalette()
  readonly property color accent: computed.accent
  readonly property color neutral: computed.neutral
  readonly property color dim: computed.dim
  readonly property color outline: computed.outline
  readonly property color shadow: computed.shadow
  readonly property color background: computed.bg
  readonly property bool localDark: computed.localDark === true

  function fallbackPalette() {
    const dark = root.t.fg
    const ink = root.t.dark ? root.t.onAccent : root.t.fg
    return {
      accent: root.t.accent,
      neutral: dark,
      dim: root.t.ink(0.7),
      outline: ink,
      shadow: withAlpha(ink, 0.82),
      bg: Qt.rgba(0, 0, 0, 0),
      localDark: root.t.dark
    }
  }

  function localPalette(list) {
    let r = 0, g = 0, b = 0;
    for (let i = 0; i < list.length; i++) { r += list[i].r; g += list[i].g; b += list[i].b; }
    const n = Math.max(1, list.length);
    const bg = Qt.rgba(r / n, g / n, b / n, 1);

    // Pick the generated light/dark accent that is stronger here, then lift or lower its lightness only
    // when it is still too close to this local background.
    const baseAccent = contrast(root.accentLight, bg) >= contrast(root.accentDark, bg) ? root.accentLight : root.accentDark;
    const accent = adjustAccent(baseAccent, bg, 3.0);
    const neutral = pickNeutral(bg);
    const darkShade = shade(bg, true), lightShade = shade(bg, false);
    const outline = contrast(darkShade, accent) >= contrast(lightShade, accent) ? darkShade : lightShade;
    const shadow = withAlpha(darkShade, 0.82);
    const a = dimAlpha(neutral, bg, 0.72, 4.5);
    return { accent: accent, neutral: neutral, dim: withAlpha(neutral, a), outline: outline, shadow: shadow,
      bg: bg, localDark: contrast(Qt.rgba(1, 1, 1, 1), bg) > contrast(Qt.rgba(0, 0, 0, 1), bg) }
  }

  function pickNeutral(bg) {
    const fg = root.t.fg, oa = root.t.onAccent;
    if (contrast(fg, bg) >= contrast(oa, bg)) return fg;
    return oa;
  }

  function adjustAccent(base, bg, target) {
    if (contrast(base, bg) >= target) return base;
    const hsl = rgbToHsl(base.r, base.g, base.b);
    if (contrast(Qt.rgba(1, 1, 1, 1), bg) >= contrast(Qt.rgba(0, 0, 0, 1), bg)) {
      if (contrast(Qt.rgba(1, 1, 1, 1), bg) < target) return Qt.rgba(1, 1, 1, 1);
      let lo = hsl[1], hi = 1;
      for (let i = 0; i < 24; i++) {
        const mid = (lo + hi) / 2;
        if (contrast(hslToColor(hsl[0], mid, hsl[2]), bg) >= target) hi = mid; else lo = mid;
      }
      return hslToColor(hsl[0], hi, hsl[2]);
    }
    if (contrast(Qt.rgba(0, 0, 0, 1), bg) < target) return Qt.rgba(0, 0, 0, 1);
    let lo = 0, hi = hsl[1];
    for (let i = 0; i < 24; i++) {
      const mid = (lo + hi) / 2;
      if (contrast(hslToColor(hsl[0], mid, hsl[2]), bg) >= target) lo = mid; else hi = mid;
    }
    return hslToColor(hsl[0], lo, hsl[2]);
  }

  // A dark and a light tint of the local background, used for the outline and the shadow.
  function shade(bg, dark) {
    const hsl = rgbToHsl(bg.r, bg.g, bg.b);
    const s = dark ? Math.min(1, hsl[2] * 1.1) : hsl[2];
    const l = dark ? Math.min(0.17, hsl[1] * 0.4) : Math.max(0.86, hsl[1]);
    return hslToColor(hsl[0], l, s);
  }

  // Lowest alpha at or above minAlpha whose blend over bg still reaches the small-text contrast target.
  function dimAlpha(neutral, bg, minAlpha, target) {
    if (contrast(blend(neutral, bg, minAlpha), bg) >= target) return minAlpha;
    if (contrast(neutral, bg) < target) return 1;
    let lo = minAlpha, hi = 1;
    for (let i = 0; i < 16; i++) {
      const mid = (lo + hi) / 2;
      if (contrast(blend(neutral, bg, mid), bg) >= target) hi = mid; else lo = mid;
    }
    return hi;
  }
  function blend(c, bg, a) { return Qt.rgba(c.r * a + bg.r * (1 - a), c.g * a + bg.g * (1 - a), c.b * a + bg.b * (1 - a), 1); }
  function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

  function luminance(c) {
    const lin = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  }
  function contrast(a, b) {
    const la = luminance(a), lb = luminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
  }
  function rgbToHsl(r, g, b) {
    const max = Math.max(r, g, b), min = Math.min(r, g, b);
    const l = (max + min) / 2;
    if (max === min) return [0, l, 0];
    const d = max - min;
    const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
    let h;
    if (max === r) h = (g - b) / d + (g < b ? 6 : 0);
    else if (max === g) h = (b - r) / d + 2;
    else h = (r - g) / d + 4;
    return [h / 6, l, s];
  }
  function hslToColor(h, l, s) {
    const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
    const p = 2 * l - q;
    const hue = v => {
      v = v < 0 ? v + 1 : v > 1 ? v - 1 : v;
      if (v < 1 / 6) return p + (q - p) * 6 * v;
      if (v < 1 / 2) return q;
      if (v < 2 / 3) return p + (q - p) * (2 / 3 - v) * 6;
      return p;
    };
    return Qt.rgba(hue(h + 1 / 3), hue(h), hue(h - 1 / 3), 1);
  }
}
