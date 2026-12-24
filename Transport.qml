import QtQuick

// Previous, play / pause, next. A button the player can't do is dimmed. Shared by the panel and the bottom island.
Row {
  id: root
  required property var api
  readonly property var t: api.theme
  readonly property var player: api.state?.player ?? null
  property bool big: false   // the bottom island
  spacing: big ? 14 : 4

  component Button: Rectangle {
    id: b
    property int code
    property bool main: false
    property bool can: false
    signal clicked()
    anchors.verticalCenter: parent.verticalCenter
    width: root.big ? (main ? 44 : 40) : (main ? 32 : 30)
    height: width; radius: main ? width / 2 : 8
    color: main ? root.t.accent : hover.containsMouse && can ? root.t.ink(0.07) : "transparent"
    opacity: can ? 1 : 0.35
    Text {
      anchors.centerIn: parent
      text: String.fromCodePoint(b.code)
      font.family: root.t.mono; font.pixelSize: root.big ? root.t.iconXl : root.t.iconLg
      color: b.main ? root.t.onAccent : root.t.fg
    }
    MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; enabled: b.can; cursorShape: Qt.PointingHandCursor; onClicked: b.clicked() }
  }

  Button { code: 0xF04AE; can: root.player?.canGoPrevious ?? false; onClicked: root.player.previous() }
  Button { main: true; code: root.api.state?.playing ? 0xF03E4 : 0xF040A; can: root.player?.canTogglePlaying ?? false; onClicked: root.player.togglePlaying() }
  Button { code: 0xF04AD; can: root.player?.canGoNext ?? false; onClicked: root.player.next() }
}
