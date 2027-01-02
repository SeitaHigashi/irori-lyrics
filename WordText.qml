pragma ComponentBehavior: Bound
import QtQuick
import "lyrics.js" as Lyrics

// The current line, word by word: the first `sung` words in `color`, the rest in `dim`, the word being sung
// raised by `rise` px. Set `width`; a line that doesn't fit wraps between words. `outlined` adds a 1px rim
// in `outlineColor` (used by Poster over the wallpaper).
Item {
  id: root
  required property var words
  required property int sung
  required property color color
  required property color dim
  property string family
  property int pixelSize
  property int weight: Font.DemiBold
  property bool centered: true
  property bool animate: true
  property int fade: 120   // irori's motionFast
  property real rise: 2
  property bool outlined: false
  property color outlineColor: "transparent"

  FontMetrics { id: fm; font.family: root.family; font.pixelSize: root.pixelSize; font.weight: root.weight }
  // fm.font is named so the rows are laid out again when the font changes.
  readonly property var rows: fm.font && words ? Lyrics.rows(words, width, s => fm.advanceWidth(s)) : []
  implicitHeight: column.implicitHeight

  Column {
    id: column
    width: parent.width
    Repeater {
      model: root.rows
      Row {
        id: row
        required property var modelData
        x: root.centered ? Math.max(0, (column.width - implicitWidth) / 2) : 0
        Repeater {
          model: row.modelData
          Text {
            id: word
            required property var modelData
            width: fm.font ? Math.min(fm.advanceWidth(modelData.text), root.width) : 0   // re-measured when the font changes
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: modelData.text
            font: fm.font
            style: root.outlined ? Text.Outline : Text.Normal
            styleColor: root.outlineColor
            color: modelData.i < root.sung ? root.color : root.dim
            Behavior on color { enabled: root.animate; ColorAnimation { duration: root.fade } }
            transform: Translate {
              y: root.animate && word.modelData.i === root.sung - 1 ? -root.rise : 0
              Behavior on y { enabled: root.animate; NumberAnimation { duration: root.fade } }
            }
          }
        }
      }
    }
  }
}
