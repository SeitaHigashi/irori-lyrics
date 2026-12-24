pragma ComponentBehavior: Bound
import QtQuick

// The lyrics panel under the center island: every line, the current one kept a third from the top.
// A click on a line seeks there; scrolling by hand stops following for 4 s. Source and a ±0.5 s
// offset at the bottom; the gear shows the settings. It exists only while open.
Column {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme
  function ink(a) { return api?.theme?.ink ? api.theme.ink(a) : Qt.rgba(0, 0, 0, a); }
  readonly property color card: api?.theme?.card ?? "white"
  width: 420
  spacing: 10

  Component.onDestruction: if (st) st.settingsOpen = false

  component IconButton: Rectangle {
    id: ib
    property string label
    property int code: 0
    signal clicked()
    width: 28; height: 26; radius: 7
    color: hover.containsMouse ? root.ink(0.09) : root.ink(0.05)
    Text {
      anchors.centerIn: parent
      text: ib.code ? String.fromCodePoint(ib.code) : ib.label
      font.family: root.t.mono; font.pixelSize: ib.code ? root.t.iconMd : root.t.textMd; color: root.t.fg
    }
    MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ib.clicked() }
  }
  component Small: Text {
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
        text: root.st?.settingsOpen ? "Lyrics · Settings" : (root.st?.title || "Lyrics")
        font.family: root.t.font; font.pixelSize: root.t.textLg; font.weight: Font.DemiBold; color: root.t.fg
      }
      Text {
        visible: !root.st?.settingsOpen && !!root.st?.artist
        width: parent.width; elide: Text.ElideRight
        text: root.st?.artist ?? ""
        font.family: root.t.font; font.pixelSize: root.t.textSm; color: root.t.fgDim
      }
    }
    IconButton {
      anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
      code: root.st?.settingsOpen ? 0xF0156 : 0xF0493   // close / cog
      onClicked: root.st.settingsOpen = !root.st.settingsOpen
    }
  }

  // ---- Lyrics ----
  Item {
    visible: !root.st?.settingsOpen
    width: parent.width
    height: 300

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
        width: again.implicitWidth + 24; height: 28; radius: 8
        color: Qt.alpha(root.t.accent, againHover.containsMouse ? 0.2 : 0.12)
        Text { id: again; anchors.centerIn: parent; text: (root.st?.status === "error") ? "Retry" : "Search again"
          font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.accent }
        MouseArea { id: againHover; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.st.retry() }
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
          }
        }
        Text {
          id: words
          visible: !line.timed
          anchors.centerIn: parent
          width: parent.width - 32
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: list.synced ? line.modelData.text : line.modelData
          font.family: root.t.font
          font.pixelSize: line.cur ? root.t.textXl : root.t.textLg
          font.weight: line.cur ? Font.DemiBold : Font.Normal
          color: line.cur ? root.t.accent : !list.synced ? root.t.fg : root.ink(line.past ? 0.35 : 0.6)
          Behavior on font.pixelSize { enabled: !root.api.reduceMotion; NumberAnimation { duration: root.t.animMs } }
        }
        MouseArea {
          anchors.fill: parent
          enabled: list.synced && (root.st.player?.canSeek ?? false)
          cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
          onClicked: { root.st.seek(line.modelData.t); list.follow = true; }
        }
      }
    }
  }

  // ---- Footer: source + offset ----
  Item {
    visible: !root.st?.settingsOpen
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
      IconButton { label: "−"; height: 22; onClicked: root.st.setOffset(root.st.offset - 0.5) }
      Text {
        width: 48; height: 22
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        text: { const o = root.st?.offset ?? 0; return (o > 0 ? "+" : o < 0 ? "−" : "±") + Math.abs(o).toFixed(1) + " s"; }
        font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fg
      }
      IconButton { label: "+"; height: 22; onClicked: root.st.setOffset(root.st.offset + 0.5) }
    }
  }

  // ---- Settings ----
  Column {
    visible: root.st?.settingsOpen ?? false
    width: parent.width
    spacing: 8
    Text { text: "Auto show"; font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.fg }
    Rectangle {
      width: seg.implicitWidth + 6; height: 32; radius: 9
      color: root.ink(0.05)
      Row {
        id: seg
        anchors.centerIn: parent
        spacing: 3
        Repeater {
          model: ["While playing", "On track change", "Off"]
          Rectangle {
            id: opt
            required property string modelData
            readonly property bool on: (root.st?.autoShow ?? "While playing") === modelData
            width: optText.implicitWidth + 20; height: 26; radius: 7
            color: on ? root.card : "transparent"
            Text { id: optText; anchors.centerIn: parent; text: opt.modelData; font.family: root.t.font; font.pixelSize: root.t.textMd
              font.weight: opt.on ? Font.DemiBold : Font.Normal; color: root.t.fg }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.api.set("autoShow", opt.modelData) }
          }
        }
      }
    }
    Small { text: "The strip under the island. Never over a fullscreen window or in low battery mode." }
    Item { width: 1; height: 4 }
    Text { text: "Strip"; font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.fg }
    Rectangle {
      width: seg2.implicitWidth + 6; height: 32; radius: 9
      color: root.ink(0.05)
      Row {
        id: seg2
        anchors.centerIn: parent
        spacing: 3
        Repeater {
          model: ["2 lines", "1 line", "Track + line", "Lyric only"]
          Rectangle {
            id: opt2
            required property string modelData
            readonly property bool on: (root.st?.stripStyle ?? "2 lines") === modelData
            width: opt2Text.implicitWidth + 20; height: 26; radius: 7
            color: on ? root.card : "transparent"
            Text { id: opt2Text; anchors.centerIn: parent; text: opt2.modelData; font.family: root.t.font; font.pixelSize: root.t.textMd
              font.weight: opt2.on ? Font.DemiBold : Font.Normal; color: root.t.fg }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.api.set("strip", opt2.modelData) }
          }
        }
      }
    }
    Small { text: "Track + line puts the title, the artist and the current line in the island's own row; Lyric only puts just the current line there." }
    Item { width: 1; height: 4 }
    Item {
      width: parent.width
      height: 40
      Column {
        anchors.verticalCenter: parent.verticalCenter
        Text { text: "Show early"; font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.fg }
        Text { text: "Every track, on top of its own offset"; font.family: root.t.font; font.pixelSize: root.t.textSm; color: root.t.fgDim }
      }
      Row {
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        // Tenths of a second, 0.0 to 3.0.
        function step(d) { root.api.set("lead", Math.max(0, Math.min(30, Math.round((root.st?.lead ?? 0) * 10) + d)) / 10); }
        IconButton { label: "−"; height: 22; onClicked: parent.step(-1) }
        Text {
          width: 48; height: 22
          horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
          text: (root.st?.lead ?? 0).toFixed(1) + " s"
          font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fg
        }
        IconButton { label: "+"; height: 22; onClicked: parent.step(1) }
      }
    }
    Repeater {
      model: [
        { key: "wordByWord", name: "Word by word", sub: "When the lyrics have word times. Off uses less power" },
        { key: "localFirst", name: "Local .lrc first", sub: "A .lrc file beside the playing file" },
        { key: "online", name: "Online lookup (LRCLIB)", sub: "Once per track, then cached" }
      ]
      Item {
        id: sw
        required property var modelData
        readonly property bool on: root.api.settings[modelData.key] ?? true
        width: parent.width
        height: 40
        Column {
          anchors.verticalCenter: parent.verticalCenter
          Text { text: sw.modelData.name; font.family: root.t.font; font.pixelSize: root.t.textMd; font.weight: Font.Medium; color: root.t.fg }
          Text { text: sw.modelData.sub; font.family: root.t.font; font.pixelSize: root.t.textSm; color: root.t.fgDim }
        }
        Rectangle {
          anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
          width: 36; height: 20; radius: 10
          color: sw.on ? root.t.accent : root.ink(0.15)
          Rectangle {
            x: sw.on ? 18 : 2; y: 2; width: 16; height: 16; radius: 8
            color: root.api?.theme?.onAccent ?? "white"
            Behavior on x { NumberAnimation { duration: root.t.animMs } }
          }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.api.set(sw.modelData.key, !sw.on) }
      }
    }
  }
}
