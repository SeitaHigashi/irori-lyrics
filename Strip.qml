import QtQuick

// The two-line strip under the center island while synced lyrics play (held by State through
// api.hold): the current line in the accent colour, the next one dimmed. A click opens the panel.
Item {
  id: root
  required property var api
  readonly property var st: api.state
  readonly property var t: api.theme
  width: 360
  implicitHeight: 40

  // A line change slides the pair up by one line (none with Low battery mode's reduced motion).
  property string shownCur: st?.current ?? ""
  property string shownNext: st?.next ?? ""
  Connections {
    target: root.st
    function onIndexChanged() {
      if (root.api.reduceMotion || !root.api.active) { root.shownCur = root.st.current; root.shownNext = root.st.next; return; }
      slide.restart();
    }
  }
  SequentialAnimation {
    id: slide
    NumberAnimation { target: pair; property: "y"; to: -10; duration: root.t.animMs / 2; easing.type: Easing.InCubic }
    ScriptAction { script: { root.shownCur = root.st.current; root.shownNext = root.st.next; pair.y = 10; } }
    NumberAnimation { target: pair; property: "y"; to: 0; duration: root.t.animMs / 2; easing.type: Easing.OutCubic }
  }

  Item {
    anchors.fill: parent
    clip: true
    Column {
      id: pair
      width: parent.width
      spacing: 3
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.shownCur
        font.family: root.t.font; font.pixelSize: 13; font.weight: Font.DemiBold
        color: root.t.accent
      }
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        elide: Text.ElideRight
        text: root.shownNext
        font.family: root.t.font; font.pixelSize: 12
        color: root.t.fgDim
      }
    }
  }
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: root.api.openPanel("Panel")
  }
}
