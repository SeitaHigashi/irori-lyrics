pragma ComponentBehavior: Bound
import QtQuick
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

  Component.onCompleted: if (st) st.stages++
  Component.onDestruction: if (st) st.stages--

  // The position is computed on read; once a second is enough for the clock, and only while it shows and plays.
  property real position: 0
  function tick() { position = player?.position ?? 0; }
  Timer { running: root.api.active && (root.st?.playing ?? false); repeat: true; triggeredOnStart: true; interval: 1000; onTriggered: root.tick() }
  Connections { target: root.st; function onIndexChanged() { root.tick(); } function onTrackChanged() { root.tick(); } }
  function clock(s) { return Math.floor(s / 60) + ":" + String(Math.floor(s % 60)).padStart(2, "0"); }

  Row {
    anchors.fill: parent
    anchors.leftMargin: root.full ? root.width * 0.075 : 48
    anchors.rightMargin: anchors.leftMargin
    anchors.bottomMargin: 24
    spacing: root.full ? root.width * 0.06 : 48

    Column {
      id: side
      anchors.verticalCenter: parent.verticalCenter
      width: root.full ? Math.min(360, root.width * 0.225, root.height * 0.5) : Math.min(220, root.width * 0.2, root.height * 0.55)
      spacing: 12
      ClippingRectangle {
        width: side.width; height: width; radius: 14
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
      Column {
        width: side.width
        spacing: 2
        Text { width: parent.width; elide: Text.ElideRight; text: root.st?.title ?? ""; textFormat: Text.PlainText
          font.family: root.t.font; font.pixelSize: root.t.textXl; font.weight: Font.DemiBold; color: root.t.fg }
        Text { width: parent.width; elide: Text.ElideRight; text: root.st?.artist ?? ""; textFormat: Text.PlainText
          font.family: root.t.font; font.pixelSize: root.t.textLg; color: root.t.fgDim }
      }
      Row {
        visible: (root.st?.length ?? 0) > 0 && !(root.st?.noPosition ?? false)
        width: side.width
        spacing: 10
        Text { id: now; text: root.clock(root.position); font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fgDim }
        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: side.width - now.width - total.width - 20; height: 4; radius: 2
          color: root.t.ink(0.12)
          Rectangle { height: 4; radius: 2; color: root.t.accent; width: parent.width * Math.max(0, Math.min(1, root.position / Math.max(1, root.st?.length ?? 1))) }
        }
        Text { id: total; text: root.clock(root.st?.length ?? 0); font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fgDim }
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
