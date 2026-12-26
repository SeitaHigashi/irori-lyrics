pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Io
import "lyrics.js" as Lyrics
import Quickshell.Widgets

// The lyrics in irori's bottom island (a `sheet` part): artwork and track on the left, big lines on the right with
// the current one in the middle. Half size shows two lines before and after it, full size three. A click on a line
// seeks there; scrolling by hand shows every line and stops following for 4 s. It exists only while open.
Item {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme
  readonly property bool full: api.sheetSize === "full"
  readonly property var player: st?.player ?? null

  // Sound effect (full size only): on every bass hit the artwork bounces and sends out a ring of light that grows past
  // the screen. cava runs only while it shows: 4 mono bars up to 200 Hz of the system output.
  readonly property bool fx: api.settings.soundEffect ?? false
  readonly property bool wantFx: full && fx && !api.lowBattery && (st?.playing ?? false)
  property var beat: null
  property real hit: 0       // 0..1
  property var rings: []     // age of each ring in cava frames; 48 (1.6 s) to grow out
  onWantFxChanged: if (!wantFx) { beat = null; hit = 0; rings = []; }
  Process {
    running: root.wantFx
    command: ["sh", "-c", `exec cava -p /dev/stdin <<EOF
[general]
bars = 4
framerate = 30
higher_cutoff_freq = 200
[input]
method = pipewire
source = auto
[output]
method = raw
channels = mono
raw_target = /dev/stdout
data_format = ascii
ascii_max_range = 100
EOF`]
    stdout: SplitParser {
      onRead: line => {
        const v = line.split(";").filter(x => x !== "").map(Number);
        if (!v.length || !root.wantFx) return;
        root.beat = Lyrics.hit(root.beat, v.map(x => x / 100));
        // In steps of 1/32: a steady signal stops repainting.
        root.hit = Math.round(root.beat.v * 32) / 32;
        if (root.rings.length || root.beat.ring)
          root.rings = (root.beat.ring ? [0] : []).concat(root.rings.map(a => a + 1).filter(a => a < 48));
      }
    }
  }

  Component.onCompleted: if (st) st.stages++
  Component.onDestruction: if (st) st.stages--

  Row {
    anchors.fill: parent
    anchors.leftMargin: root.full ? root.width * 0.075 : 48
    anchors.rightMargin: anchors.leftMargin
    anchors.bottomMargin: 24
    spacing: root.full ? root.width * 0.06 : 48

    Column {
      id: side
      anchors.verticalCenter: parent.verticalCenter
      width: root.full ? Math.min(360, root.width * 0.225, root.height * 0.5) : Math.min(220, root.width * 0.2, root.height * 0.45)
      spacing: 12
      Item {
        id: cover
        width: side.width; height: width
        // Rings start at the artwork's edge; the lyrics and the track text are drawn over them.
        Repeater {
          model: 8
          Rectangle {
            required property int index
            readonly property real p: (root.rings[index] ?? 0) / 48
            readonly property real half: cover.width / 2 + 10 + p * root.width * 0.85
            visible: index < root.rings.length
            anchors.centerIn: parent
            width: half * 2; height: width
            radius: 18 + half / 2
            color: "transparent"
            border.width: 14 + 90 * (1 - p)
            border.color: Qt.alpha(root.t.accent, 0.5 * Math.pow(1 - p, 1.4))
          }
        }
        Item {
          anchors.fill: parent
          scale: 1 + 0.14 * root.hit
          transformOrigin: Item.Bottom   // grows upwards, clear of the track text
          RectangularShadow {
            anchors.fill: parent
            visible: root.wantFx
            radius: 14
            blur: 40 + 180 * root.hit
            spread: 8 + 72 * root.hit
            color: Qt.alpha(root.t.accent, 0.35 + 0.55 * root.hit)
          }
          ClippingRectangle {
            anchors.fill: parent
            radius: 14
            color: root.t.accent
            Text { anchors.centerIn: parent; visible: art.status !== Image.Ready; text: String.fromCodePoint(0xF075A)   // music
              font.family: root.t.mono; font.pixelSize: root.t.iconHero; color: root.t.onAccent }
            Image {
              id: art
              anchors.fill: parent
              source: root.player?.trackArtUrl ?? ""
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              sourceSize: Qt.size(720, 720)
            }
          }
        }
      }
      Column {
        width: side.width
        spacing: 2
        Text { width: parent.width; elide: Text.ElideRight; text: root.st?.title ?? ""; textFormat: Text.PlainText
          font.family: root.t.font; font.pixelSize: root.t.textXl; font.weight: Font.DemiBold; color: root.t.fg }
        Text { width: parent.width; elide: Text.ElideRight; text: root.st?.artist ?? ""; textFormat: Text.PlainText
          font.family: root.t.font; font.pixelSize: root.t.textLg; color: root.t.fgDim }
      }
      SeekBar { api: root.api; width: side.width }
      Item {
        width: side.width; height: 44
        visible: !!root.player
        Transport { api: root.api; big: true; anchors.centerIn: parent }
        Rectangle {   // Sound effect on / off
          visible: root.full
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: 40; height: 40; radius: 8
          color: root.fx ? root.t.accent : fxHover.containsMouse && fxHover.enabled ? root.t.ink(0.07) : "transparent"
          opacity: root.api.lowBattery ? 0.35 : 1
          Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(0xF147D)   // waveform
            font.family: root.t.mono; font.pixelSize: root.t.iconXl
            color: root.fx ? root.t.onAccent : root.t.fg
          }
          MouseArea { id: fxHover; anchors.fill: parent; hoverEnabled: true; enabled: !root.api.lowBattery; cursorShape: Qt.PointingHandCursor; onClicked: root.api.set("soundEffect", !root.fx) }
        }
      }
    }

    Item {
      width: parent.width - side.width - parent.spacing
      height: parent.height

      Text {
        visible: (root.st?.status ?? "") !== "ok"
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        wrapMode: Text.Wrap
        text: ({ loading: "Looking for lyrics…", none: "No lyrics found for this track", error: "Couldn't load lyrics" })[root.st?.status ?? ""] ?? "Nothing is playing"
        font.family: root.t.font; font.pixelSize: root.t.textDisplay; color: root.t.fgDim
      }

      ListView {
        id: list
        visible: (root.st?.status ?? "") === "ok"
        anchors.fill: parent
        clip: true
        readonly property bool synced: (root.st?.synced ?? false) && !root.st.noPosition
        readonly property int cur: root.st?.index ?? -1
        readonly property int span: root.full ? 3 : 2
        model: synced ? root.st.lines : (root.st?.plain?.length ? root.st.plain : (root.st?.lines ?? []).map(l => l.text))
        boundsBehavior: Flickable.StopAtBounds
        property bool follow: true
        // The current line's middle stays in the middle. Not highlightRangeMode: it doesn't re-centre when a line
        // wraps as it grows.
        topMargin: synced ? height / 2 : 0
        bottomMargin: topMargin
        highlightFollowsCurrentItem: false
        readonly property real target: currentItem ? currentItem.y + (currentItem.height - height) / 2 : NaN
        // Later, once the margin, the model and the current line of a new track are all in.
        function place() {
          glide.stop();
          if (!synced) contentY = originY;
          else if (!isNaN(target)) { glide.to = target; glide.start(); }
        }
        onTargetChanged: if (synced) Qt.callLater(place)
        onSyncedChanged: Qt.callLater(place)
        onModelChanged: Qt.callLater(place)
        NumberAnimation { id: glide; onFinished: if (list.synced && !isNaN(list.target)) list.contentY = list.target; target: list; property: "contentY"; easing.type: Easing.OutCubic; duration: root.api.reduceMotion ? 0 : root.t.animMs * 2 }
        currentIndex: synced && follow ? Math.max(0, cur) : -1
        onMovementStarted: { glide.stop(); follow = false; resume.stop(); }
        onMovementEnded: resume.restart()
        Timer { id: resume; interval: 4000; onTriggered: list.follow = true }

        delegate: Item {
          id: line
          required property var modelData
          required property int index
          readonly property bool isCur: list.synced && index === list.cur
          readonly property var timed: isCur ? root.st.wordsAt(index) : null
          width: list.width
          height: (wordLine.item?.implicitHeight ?? words.implicitHeight) + (root.full ? 28 : 16)
          opacity: !list.synced || !list.follow || Math.abs(index - Math.max(0, list.cur)) <= list.span ? 1 : 0
          Behavior on opacity { enabled: !root.api.reduceMotion; NumberAnimation { duration: root.t.animMs } }
          Loader {
            id: wordLine
            active: !!line.timed
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            sourceComponent: WordText {
              words: line.timed ?? []
              sung: root.st.at.line === line.index ? root.st.at.words : 0
              color: root.t.accent
              dim: root.t.ink(0.45)
              family: root.t.font
              pixelSize: root.full ? root.t.textStage : root.t.textDisplay
              centered: false
              rise: root.full ? 4 : 2
              animate: !root.api.reduceMotion
            }
          }
          Text {
            id: words
            visible: !line.timed
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: line.modelData.text ?? line.modelData   // a map or, unsynced, a string
            font.family: root.t.font
            font.pixelSize: line.isCur ? (root.full ? root.t.textStage : root.t.textDisplay) : (root.full ? root.t.textHuge : root.t.textXl)
            font.weight: line.isCur ? Font.DemiBold : Font.Medium
            color: line.isCur ? root.t.accent : !list.synced ? root.t.fg : root.t.ink(line.index < list.cur ? 0.55 : 0.75)
          }
          MouseArea {
            anchors.fill: parent
            enabled: list.synced && line.opacity > 0 && (root.player?.canSeek ?? false)
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: { root.st.seek(line.modelData.t); list.follow = true; }
          }
        }
      }
    }
  }
}
