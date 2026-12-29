import QtQuick

// Elapsed time, a bar to click or drag, and the length. Hidden when the player reports no position or length.
Row {
  id: root
  required property var api
  readonly property var t: api.theme
  readonly property var st: api.state
  readonly property var player: st?.player ?? null
  readonly property real length: st?.length ?? 0
  visible: length > 0 && !(st?.noPosition ?? false)
  height: 24
  spacing: 8

  // The position is computed on read; once a second is enough for the clock, and only while it shows and plays.
  property real position: 0
  function tick() { position = player?.position ?? 0; }
  Timer { running: root.api.active && root.visible && (root.st?.playing ?? false); repeat: true; triggeredOnStart: true; interval: 1000; onTriggered: root.tick() }
  Component.onCompleted: tick()
  onPlayerChanged: tick()
  Connections { target: root.player; function onPositionChanged() { root.tick(); } }
  Connections { target: root.st; function onTrackChanged() { root.tick(); } function onPlayingChanged() { root.tick(); } }
  function clock(s) { return Math.floor(s / 60) + ":" + String(Math.floor(s % 60)).padStart(2, "0"); }

  // While dragging, the bar follows the pointer; the player is moved once, on release.
  property real dragAt: -1
  readonly property real shown: dragAt >= 0 ? dragAt : position

  Text { id: now; anchors.verticalCenter: parent.verticalCenter; text: root.clock(root.shown)
    font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fgDim }
  Item {
    width: Math.max(0, root.width - now.width - total.width - 2 * root.spacing)
    height: parent.height
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width; height: 4; radius: 2
      color: root.t.ink(0.12)
      Rectangle { height: 4; radius: 2; color: root.t.accent; width: parent.width * Math.max(0, Math.min(1, root.shown / Math.max(1, root.length))) }
    }
    MouseArea {
      anchors.fill: parent
      enabled: root.player?.canSeek ?? false
      cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
      preventStealing: true
      // irori's Tab ring: ← → seek 5 s, Enter / Space do nothing.
      readonly property bool noClick: true
      function step(d) { const to = Math.max(0, Math.min(root.length, root.position + 5 * d)); root.st.seekTo(to); root.position = to; return false; }
      function at(x) { return Math.max(0, Math.min(1, x / width)) * root.length; }
      onPressed: mouse => root.dragAt = at(mouse.x)
      onPositionChanged: mouse => { if (pressed) root.dragAt = at(mouse.x); }
      onReleased: { root.st.seekTo(root.dragAt); root.position = root.dragAt; root.dragAt = -1; }
      onCanceled: root.dragAt = -1
    }
  }
  Text { id: total; anchors.verticalCenter: parent.verticalCenter; text: root.clock(root.length)
    font.family: root.t.mono; font.pixelSize: root.t.textSm; color: root.t.fgDim }
}
