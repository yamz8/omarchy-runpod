import QtQuick
import Quickshell
import qs.Commons as Commons

// Omarchy's PanelSeparator, drawn a whole number of device pixels thick.
//
// PanelSeparator is one logical pixel tall. At a fractional scale such as
// 1.25 that is 1.25 device pixels, and a line that tall covers one row of
// pixels or two depending on where it falls, so two separators in the same
// panel can come out 1 px and 2 px thick. This draws the same colour and
// strength in exactly floor(scale) device pixels (1 at 1.25 and 1.5, 2 at 2),
// which is what PanelSeparator gives at whole-number scales, and keeps the
// one-logical-pixel slot so the layout around it doesn't move.
Item {
  id: root

  property color foreground: Commons.Color.foreground
  property real strength: 0.12

  readonly property real ratio: QsWindow.window && QsWindow.window.devicePixelRatio > 0
    ? QsWindow.window.devicePixelRatio : 1

  width: parent ? parent.width : implicitWidth
  implicitWidth: 100
  implicitHeight: 1
  height: 1

  Rectangle {
    width: parent.width
    height: Math.max(1, Math.floor(root.ratio)) / root.ratio
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, root.strength)
  }
}
