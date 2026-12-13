import QtQuick

// The center island's lyrics button: shown while the playing track has lyrics; a click opens the panel.
Item {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property bool shown: (st?.status ?? "") === "ok"
  implicitWidth: 26
  implicitHeight: api?.theme?.islandHeight ?? 32

  Rectangle {
    anchors.centerIn: parent
    width: 26; height: 24; radius: 7
    color: root.api.panelOpen ? Qt.alpha(root.api.theme.accent, 0.16) : "transparent"
    // Four lines of text, the last ones shorter.
    Column {
      anchors.centerIn: parent
      spacing: 2.5
      Repeater {
        model: [12, 8, 10, 6]
        Rectangle {
          required property int modelData
          width: modelData; height: 1.6; radius: 0.8
          color: root.api.panelOpen ? root.api.theme.accent : root.api.theme.fg
        }
      }
    }
  }
}
