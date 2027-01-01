pragma ComponentBehavior: Bound
import QtQuick

// The lyrics panel under the center island (widget grid 1x4): every line, the current one kept a third from the
// top. A click on a line seeks there; scrolling by hand stops following for 4 s. Source and a ±0.5 s offset at the
// bottom; the gear opens them in irori Settings. It exists only while open. The host gives it the widget's width
// and height, and the line list fills the space left between the header and the playback controls.
Column {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme
  function ink(a) { return api?.theme?.ink ? api.theme.ink(a) : Qt.rgba(0, 0, 0, a); }
  readonly property color card: api?.theme?.card ?? "white"
  spacing: 10
  // Height of the other visible children plus the spacing before `skip`.
  function restHeight(skip) {
    let h = 0;
    for (let i = 0; i < children.length; i++) {
      const c = children[i];
      if (c !== skip && c.visible && c.height > 0) h += c.height + spacing;
    }
    return h;
  }

  component IconButton: Rectangle {
    id: ib
    property string label
    property int code: 0
    property string tip
    signal clicked()
    width: 28; height: 26; radius: root.t.radiusSm ?? 7
    color: !root.api.feedback && hover.containsMouse ? root.ink(0.09) : root.ink(0.05)
    Text {
      anchors.centerIn: parent
      text: ib.code ? String.fromCodePoint(ib.code) : ib.label
      font.family: root.t.mono; font.pixelSize: ib.code ? root.t.iconMd : root.t.textMd; color: root.t.fg
    }
    MouseArea {
      id: hover
      anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked()
      Component.onCompleted: if (root.api.feedback) root.api.feedback(hover, { tip: ib.tip })
    }
  }
  component Small: Text {
    textFormat: Text.PlainText
    width: parent.width
    wrapMode: Text.Wrap
    font.family: root.t.font
    font.pixelSize: root.t.textSm
    color: root.t.fgDim
  }

  // ---- Header ----
  Item {
    width: parent.width
    height: 28
    Column {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - 40
      Text {
        width: parent.width; elide: Text.ElideRight
        textFormat: Text.PlainText; text: root.st?.title || "Lyrics"
        font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold; color: root.t.fg
      }
      Text {
        visible: !!root.st?.artist
        width: parent.width; elide: Text.ElideRight
        textFormat: Text.PlainText; text: root.st?.artist ?? ""
        font.family: root.t.font; font.pixelSize: root.t.textSm; color: root.t.fgDim
      }
    }
    IconButton {
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
      code: 0xF0493   // cog
      tip: "Settings"
      onClicked: root.api.openSettings()
    }
  }

  // ---- Lyrics ----
  Item {
    id: lyrics
    width: parent.width
    height: Math.max(0, root.height - root.restHeight(lyrics))

    // Status: loading, nothing found, couldn't ask, no track.
    Column {
      visible: (root.st?.status ?? "") !== "ok"
      anchors.centerIn: parent
      width: parent.width - 40
      spacing: 10
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: {
          switch (root.st?.status ?? "") {
          case "loading": return "Looking for lyrics…";
          case "none": return root.st.online && !root.api.pauseSync ? "No lyrics found for this track"
            : "No lyrics on this computer (online lookup is off)";
          case "error": return "Couldn't load lyrics";
          default: return "Nothing is playing";
          }
        }
        font.family: root.t.font; font.pixelSize: root.t.textLg; color: root.t.fgDim
      }
      Rectangle {
        visible: ["none", "error"].includes(root.st?.status ?? "")
        anchors.horizontalCenter: parent.horizontalCenter
        width: again.implicitWidth + 24; height: 28; radius: root.t.radiusSm ?? 8
        color: Qt.alpha(root.t.accent, !root.api.feedback && againHover.containsMouse ? 0.2 : 0.12)
        Text { id: again; anchors.centerIn: parent; text: (root.st?.status === "error") ? "Retry" : "Search again"
          font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.accent }
        MouseArea {
          id: againHover
          anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.st.retry()
          Component.onCompleted: if (root.api.feedback) root.api.feedback(againHover)
        }
      }
    }

    ListView {
      id: list
      visible: (root.st?.status ?? "") === "ok"
      anchors.fill: parent
      clip: true
      readonly property bool synced: (root.st?.synced ?? false) && !root.st.noPosition
      model: synced ? root.st.lines : (root.st?.plain?.length ? root.st.plain : (root.st?.lines ?? []).map(l => l.text))
      boundsBehavior: Flickable.StopAtBounds
      // Follow: the current line a third from the top, unless the list was scrolled by hand in the last 4 s.
      property bool follow: true
      currentIndex: synced && follow ? Math.max(0, root.st.index) : -1
      highlightRangeMode: synced && follow ? ListView.ApplyRange : ListView.NoHighlightRange
      preferredHighlightBegin: 90
      preferredHighlightEnd: 120
      highlightMoveDuration: root.api.reduceMotion ? 0 : root.t.animMs * 2
      highlightFollowsCurrentItem: true
      onMovementStarted: { follow = false; resume.stop(); }
      onMovementEnded: resume.restart()
      Timer { id: resume; interval: 4000; onTriggered: list.follow = true }
      header: Item { width: 1; height: list.synced ? 90 : 4 }
      footer: Item { width: 1; height: list.synced ? 180 : 4 }

      delegate: Item {
        id: line
        required property var modelData
        required property int index
        readonly property bool cur: list.synced && index === root.st.index
        readonly property bool past: list.synced && index < root.st.index
        readonly property var timed: cur ? root.st.wordsAt(index) : null
        readonly property int radius: root.t.radiusSm ?? 8   // of irori's hover layer
        width: list.width
        height: Math.max(30, (wordLine.item?.implicitHeight ?? words.implicitHeight) + 10)
        Loader {
          id: wordLine
          active: !!line.timed
          anchors.centerIn: parent
          width: parent.width - 32
          sourceComponent: WordText {
            words: line.timed ?? []
            sung: root.st.at.line === line.index ? root.st.at.words : 0
            color: root.t.accent
            dim: root.t.fgDim
            family: root.t.font
            pixelSize: root.t.textXl
            animate: !root.api.reduceMotion
            fade: root.t.motionFast ?? 120
          }
        }
        Text {
          id: words
          visible: !line.timed
          anchors.centerIn: parent
          width: parent.width - 32
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          textFormat: Text.PlainText; text: list.synced ? line.modelData.text : line.modelData
          font.family: root.t.font
          font.pixelSize: line.cur ? root.t.textXl : root.t.textLg
          font.weight: line.cur ? Font.DemiBold : Font.Normal
          color: line.cur ? (root.st.at.waiting ? root.t.fgDim : root.t.accent) : !list.synced ? root.t.fg : root.ink(line.past ? 0.35 : 0.6)
          Behavior on font.pixelSize { enabled: !root.api.reduceMotion; NumberAnimation { duration: root.t.animMs } }
        }
        MouseArea {
          id: lineHit
          Component.onCompleted: if (root.api.feedback) root.api.feedback(lineHit)
          anchors.fill: parent
          enabled: list.synced && (root.st.player?.canSeek ?? false)
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: { root.st.seek(line.modelData.t); list.follow = true; }
        }
      }
    }
  }

  // ---- Playback ----
  Item {
    visible: !!root.st?.player
    width: parent.width
    height: 40
    Rectangle { width: parent.width; height: 1; color: root.t.outline; opacity: 0.5 }
    Transport { id: transport; api: root.api; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 3 }
    SeekBar {
      api: root.api
      anchors.verticalCenter: transport.verticalCenter
      x: transport.width + 8
      width: parent.width - x
    }
  }

  // ---- Footer: source + offset ----
  Item {
    width: parent.width
    height: 26
    Rectangle { width: parent.width; height: 1; color: root.t.outline; opacity: 0.5 }
    Text {
      anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 3
      text: {
        const st = root.st;
        if (!st || st.status !== "ok") return "";
        if (st.noPosition) return "This player doesn't report its position";
        return (st.source === "local" ? "Local .lrc" : st.source) + (st.hasWords ? " · word synced" : st.synced ? " · synced" : " · not synced");
      }
      font.family: root.t.font; font.pixelSize: root.t.textSm; color: root.t.fgDim
    }
    Row {
      visible: (root.st?.synced ?? false) && !root.st.noPosition
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 3
      spacing: 4
      IconButton { label: "−"; tip: "Lyrics 0.5 s earlier"; height: 22; onClicked: root.st.setOffset(root.st.offset - 0.5) }
      Text {
        width: 48; height: 22
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        text: { const o = root.st?.offset ?? 0; return (o > 0 ? "+" : o < 0 ? "−" : "±") + Math.abs(o).toFixed(1) + " s"; }
        font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fg
      }
      IconButton { label: "+"; tip: "Lyrics 0.5 s later"; height: 22; onClicked: root.st.setOffset(root.st.offset + 0.5) }
    }
  }
}
