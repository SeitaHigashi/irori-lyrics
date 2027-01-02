pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// The large wallpaper lyric (desktop `widget` item, 3×3): display only, with no frame, artwork or playback
// controls. The title sits at the top-left; the current line is centred in the large type scale with the
// previous and next lines around it. PosterPalette adapts the type, outline and shadow colours to the piece
// of wallpaper behind the widget, keeping the glyphs readable without drawing a card or scrim.
Item {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme

  implicitWidth: t.widgetW(3)
  implicitHeight: t.widgetH(3)

  readonly property int pad: 24
  readonly property int textWidth: Math.max(0, width - 2 * pad)

  // Colours are adapted to the piece of wallpaper behind this widget, not just the wallpaper-wide theme.
  PosterPalette {
    id: backdrop
    api: root.api
    boxWidth: root.width
    boxHeight: root.height
  }
  readonly property color accent: backdrop.accent
  readonly property color neutral: backdrop.neutral
  readonly property color dim: backdrop.dim
  readonly property color outline: backdrop.outline

  // A crisp 1px rim and a soft shadow dropped a little below the glyphs lift the text off the wallpaper.
  layer.enabled: true
  layer.effect: MultiEffect {
    shadowEnabled: true
    shadowColor: backdrop.shadow
    shadowBlur: 0.5
    shadowVerticalOffset: 3
    shadowOpacity: 0.9
  }

  readonly property var lines: st?.lines ?? []
  readonly property bool synced: !!st && st.synced && !st.noPosition
  readonly property int cur: st?.index ?? -1
  readonly property string prevText: synced && cur > 0 ? (lines[cur - 1]?.text ?? "") : ""
  readonly property string nextText: synced ? (st.next ?? "") : ""
  readonly property string curText: synced ? (st.current ?? "") : ""
  readonly property var timedWords: synced ? st.wordsAt(cur) : null
  readonly property bool timed: !!timedWords
  readonly property int sung: timed && st.at.line === cur ? st.at.words : 0
  readonly property bool waiting: synced && st.at.line === cur && st.at.waiting

  readonly property string title: st?.title ?? ""
  readonly property string artist: st?.artist ?? ""
  readonly property bool showHeader: title !== "" || artist !== ""

  readonly property string statusText: {
    if (!st) return "Nothing playing";
    switch (st.status) {
    case "loading": return "Looking for lyrics…";
    case "none": return st.online && !api.pauseSync ? "No lyrics found for this track"
      : "No lyrics on this computer (online lookup is off)";
    case "error": return "Couldn't load lyrics";
    case "ok":
      if (st.noPosition) return "This player doesn't report its position";
      return st.synced ? "" : "Lyrics aren't synced";
    default: return "Nothing playing";
    }
  }

  // At 56 px a line of three or more rows would cover the header; use the smaller steps of the type scale
  // for those long lines instead. Hidden Text items give us the wrapped row count.
  readonly property int currentSize: measureStage.lineCount <= 2 ? root.t.textStage
    : measureHuge.lineCount <= 4 ? root.t.textHuge : root.t.textDisplay

  Text {
    id: measureStage
    visible: false
    width: root.textWidth
    text: root.curText
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    font.family: root.t.font
    font.pixelSize: root.t.textStage
    font.weight: Font.DemiBold
  }
  Text {
    id: measureHuge
    visible: false
    width: root.textWidth
    text: root.curText
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    font.family: root.t.font
    font.pixelSize: root.t.textHuge
    font.weight: Font.DemiBold
  }

  Item {
    id: content
    anchors.fill: parent
    anchors.margins: root.pad

    // Title, artist (top-left).
    Row {
      id: header
      visible: root.showHeader
      width: parent.width
      height: 20
      spacing: 8

      Text {
        id: titleText
        visible: root.title !== ""
        width: Math.min(implicitWidth, root.artist !== "" ? parent.width * 0.6 : parent.width)
        elide: Text.ElideRight
        text: root.title
        textFormat: Text.PlainText
        font.family: root.t.font
        style: Text.Outline
        styleColor: root.outline
        font.pixelSize: root.t.textLg
        font.weight: Font.DemiBold
        color: root.neutral
      }
      Text {
        id: dot
        visible: root.title !== "" && root.artist !== ""
        text: "·"
        textFormat: Text.PlainText
        font.family: root.t.font
        style: Text.Outline
        styleColor: root.outline
        font.pixelSize: root.t.textLg
        color: root.dim
      }
      Text {
        id: artistText
        visible: root.artist !== ""
        width: Math.min(implicitWidth, Math.max(0, parent.width - titleText.width
          - (dot.visible ? dot.width + 16 : 0)))
        elide: Text.ElideRight
        text: root.artist
        textFormat: Text.PlainText
        font.family: root.t.font
        style: Text.Outline
        styleColor: root.outline
        font.pixelSize: root.t.textLg
        color: root.dim
      }
    }

    // Previous, current and next line, centred as a group.
    Column {
      id: lyricColumn
      visible: root.statusText === ""
      width: parent.width
      y: Math.round((parent.height - height) / 2)
      spacing: 0

      Text {
        id: prevLine
        visible: root.prevText !== ""
        width: parent.width
        text: root.prevText
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        maximumLineCount: 1
        font.family: root.t.font
        style: Text.Outline
        styleColor: root.outline
        font.pixelSize: root.t.textXl
        font.weight: Font.Normal
        color: root.dim
      }
      Item {
        width: 1
        height: prevLine.visible ? 4 : 0
        visible: prevLine.visible
      }

      Item {
        id: currentSlot
        width: lyricColumn.width
        height: root.timed ? wordLine.implicitHeight : curPlain.implicitHeight

        WordText {
          id: wordLine
          visible: root.timed
          width: currentSlot.width
          words: root.timedWords ?? []
          sung: root.sung
          color: root.accent
          dim: root.dim
          family: root.t.font
          pixelSize: root.currentSize
          weight: Font.DemiBold
          centered: true
          animate: !root.api.reduceMotion
          fade: root.t.motionFast ?? 120
          outlined: true
          outlineColor: root.outline
        }
        Text {
          id: curPlain
          visible: !root.timed
          width: currentSlot.width
          text: root.curText
          textFormat: Text.PlainText
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          font.family: root.t.font
          style: Text.Outline
          styleColor: root.outline
          font.pixelSize: root.currentSize
          font.weight: Font.DemiBold
          color: root.waiting ? root.dim : root.accent
        }
      }

      Item {
        width: 1
        height: nextLine.visible ? 6 : 0
        visible: nextLine.visible
      }
      Text {
        id: nextLine
        visible: root.nextText !== ""
        width: parent.width
        text: root.nextText
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        maximumLineCount: 1
        font.family: root.t.font
        style: Text.Outline
        styleColor: root.outline
        font.pixelSize: root.t.textXl
        font.weight: Font.Normal
        color: root.dim
      }
    }

    Text {
      visible: root.statusText !== ""
      anchors.centerIn: parent
      width: parent.width
      text: root.statusText
      textFormat: Text.PlainText
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      font.family: root.t.font
      style: Text.Outline
      styleColor: root.outline
      font.pixelSize: root.t.textXl
      font.weight: Font.Medium
      color: root.dim
    }
  }
}
