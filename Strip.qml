import QtQuick
import QtQuick.Window

// What State keeps open under the center island while synced lyrics play (api.hold). Settings › Strip:
//   "2 lines": the current line in the accent colour and the next one dimmed, 360px wide.
//   "1 line": the current line only, 360px wide.
//   "Track + line": no strip: this stands in for the island's own row (api.hold row) as one line of
//     ♪ title, artist | current lyric.
//   "Lyric only": also the island's row, holding only the current lyric, centred.
// A lyric is never cut with …: a line that doesn't fit wraps. The width never changes from line to line
// (Track + line: set once per track from its widest line, up to 60% of the screen; artist, then title
// shrink with … first, the title down to 120px). A click opens the panel.
Item {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme
  readonly property string style: st?.stripStyle ?? "2 lines"
  readonly property bool inline: style === "Track + line"
  readonly property bool lyricOnly: style === "Lyric only"
  readonly property bool flush: inline || lyricOnly   // PluginPanel: no padding, this is the row

  // Track + line widths (px): the fixed parts, the widest lyric of the track, and the cap.
  readonly property real cap: Math.max(360, Screen.width * 0.6)
  readonly property int fixedW: 14 + 14 + 10 + 10 + 10 + 1 + 10 + 16   // pads, ♪, gaps, divider
  property real lyricW: 0
  function measure() {
    let w = 0;
    for (const l of st?.lines ?? []) w = Math.max(w, lyricMetrics.advanceWidth(l.text));
    lyricW = Math.ceil(w);
  }
  Component.onCompleted: measure()
  Connections { target: root.st; function onLinesChanged() { root.measure(); } }
  FontMetrics { id: lyricMetrics; font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold }
  FontMetrics { id: titleMetrics; font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.Medium }
  FontMetrics { id: artistMetrics; font.family: root.t.font; font.pixelSize: root.t.textLg }
  readonly property real titleW: Math.ceil(titleMetrics.advanceWidth(st?.title ?? "")) + 1
  readonly property real artistW: Math.ceil(artistMetrics.advanceWidth(st?.artist ?? "")) + 1
  // The title keeps at least 120px (all of it when shorter); the lyric gets what it needs of the rest
  // (wrapping past that), and what is left goes to the rest of the title, then the artist.
  readonly property real titleMin: Math.min(titleW, 120)
  readonly property real lyricRoom: Math.max(120, Math.min(lyricW + 1, cap - fixedW - titleMin))
  readonly property real titleRoom: Math.max(titleMin, Math.min(titleW, cap - fixedW - lyricRoom))
  readonly property real artistRoom: Math.max(0, Math.min(artistW, cap - fixedW - lyricRoom - titleRoom))
  readonly property real inlineW: Math.ceil(fixedW + lyricRoom + titleRoom + artistRoom)
  // Lyric only: the widest line plus 20px each side, up to the cap (longer lines wrap).
  readonly property real onlyW: Math.ceil(Math.max(200, Math.min(cap, lyricW + 1 + 40)))

  // The host stretches this item to the panel; the panel takes its width from implicitWidth.
  implicitWidth: inline ? inlineW : lyricOnly ? onlyW : 360
  implicitHeight: inline ? Math.max(t.islandHeight, inlineLyric.implicitHeight + 12)
                : lyricOnly ? Math.max(t.islandHeight, onlyLyric.implicitHeight + 12) : stack.implicitHeight

  // A line change: the old line fades out and the new one fades in (none with reduced motion).
  property string shownCur: st?.current ?? ""
  property string shownNext: st?.next ?? ""
  property int shownLine: st?.index ?? -1
  readonly property var shownWords: st?.wordsAt(shownLine) ?? null
  // Fading out, the old line stays fully sung.
  readonly property int shownSung: !st || st.at.line < shownLine ? 0 : st.at.line === shownLine ? st.at.words : (shownWords?.length ?? 0)
  readonly property bool shownWaiting: !!st && st.at.line === shownLine && st.at.waiting   // shown before it starts: dim
  function show() { shownCur = st.current; shownNext = st.next; shownLine = st.index; }
  component Words: WordText {
    words: root.shownWords ?? []
    sung: root.shownSung
    color: root.t.accent
    dim: root.t.fgDim
    family: root.t.font
    pixelSize: root.t.textLg
    animate: !root.api.reduceMotion
    fade: root.t.motionFast ?? 120
  }
  Connections {
    target: root.st
    function onCurrentChanged() { root.change(); }
    function onIndexChanged() { root.change(); }   // the same text twice in a row: its words start over
  }
  function change() {
    if (api.reduceMotion || !api.active) show();
    else swap.restart();
  }
  SequentialAnimation {
    id: swap
    NumberAnimation { targets: [stack, inlineLyric, onlyLyric]; property: "opacity"; to: 0; duration: root.t.animMs / 2; easing.type: Easing.InCubic }
    ScriptAction { script: root.show() }
    NumberAnimation { targets: [stack, inlineLyric, onlyLyric]; property: "opacity"; to: 1; duration: root.t.animMs / 2; easing.type: Easing.OutCubic }
  }

  // ---- 2 lines / 1 line ----
  Column {
    id: stack
    visible: !root.inline && !root.lyricOnly
    width: parent.width
    spacing: 3
    Text {
      visible: !root.shownWords
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      textFormat: Text.PlainText; text: root.shownCur
      font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold
      color: root.shownWaiting ? root.t.fgDim : root.t.accent
    }
    Words {
      visible: !!root.shownWords
      width: parent.width
    }
    Text {
      visible: root.style === "2 lines" && text !== ""
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      textFormat: Text.PlainText; text: root.shownNext
      font.family: root.t.font; font.pixelSize: root.t.textMd
      color: root.t.fgDim
    }
  }

  // ---- Track + line ----
  Row {
    visible: root.inline
    x: 14
    height: parent.height
    spacing: 10
    Text {
      anchors.verticalCenter: parent.verticalCenter
      width: 14
      text: String.fromCodePoint(0xF075A)   // music
      font.family: root.t.mono; font.pixelSize: root.t.iconMd; color: root.t.fg
    }
    Text {
      visible: root.titleRoom >= 12
      anchors.verticalCenter: parent.verticalCenter
      width: root.titleRoom
      elide: Text.ElideRight
      textFormat: Text.PlainText; text: root.st?.title ?? ""
      font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.Medium; color: root.t.fg
    }
    Text {
      visible: root.artistRoom >= 12
      anchors.verticalCenter: parent.verticalCenter
      width: root.artistRoom
      elide: Text.ElideRight
      textFormat: Text.PlainText; text: root.st?.artist ?? ""
      font.family: root.t.font; font.pixelSize: root.t.textLg; color: root.t.fgDim
    }
    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 1; height: 14; color: root.t.outline }
    Item {
      id: inlineLyric
      anchors.verticalCenter: parent.verticalCenter
      width: root.lyricRoom
      implicitHeight: root.shownWords ? inlineWords.implicitHeight : inlineText.implicitHeight
      height: implicitHeight
      Text {
        id: inlineText
        visible: !root.shownWords
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText; text: root.shownCur
        font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold
        color: root.shownWaiting ? root.t.fgDim : root.t.accent
      }
      Words { id: inlineWords; visible: !!root.shownWords; width: parent.width; centered: false }
    }
  }

  // ---- Lyric only ----
  Item {
    id: onlyLyric
    visible: root.lyricOnly
    x: 20
    width: parent.width - 40
    anchors.verticalCenter: parent.verticalCenter
    implicitHeight: root.shownWords ? onlyWords.implicitHeight : onlyText.implicitHeight
    height: implicitHeight
    Text {
      id: onlyText
      visible: !root.shownWords
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      textFormat: Text.PlainText; text: root.shownCur
      font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold
      color: root.shownWaiting ? root.t.fgDim : root.t.accent
    }
    Words { id: onlyWords; visible: !!root.shownWords; width: parent.width }
  }

  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.api.openPanel("Panel")
  }
}
