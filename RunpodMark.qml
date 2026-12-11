import QtQuick
import QtQuick.Shapes
import qs.Commons as Commons

// Runpod's mark, drawn as one themed monochrome shape the way the GoDaddy
// plugin and the built-in Tailscale widget draw theirs: tinted by the bar, not
// Runpod's purple.
//
// Two forms, both Runpod's own, from logo/ in github.com/runpod/docs:
// - outline (the default): icon_square_white.svg, the cube in its hexagon,
//   168x184 units. At bar size its lines come out about one pixel thick,
//   fainter than the icons beside it, so it is drawn with a thin stroke of
//   its own colour on top: `weight` of the size, 0.6 px at the bar's 16.
//   Compared on the bar against the solid form and heavier strokes, this is
//   the one whose line weight matches its neighbours; heavier closes the gaps.
// - solid: IconDefault.svg, whose ink spans x 30-85.3, y 20-80 of 116x100.
//   Legible, but a filled block reads heavier than the bar's line icons.
// Either is centred in the square `size` box.
// The mark is Runpod's trademark; it is used only to say which service this
// plugin is for.
Item {
  id: root

  property real size: 16
  property color color: Commons.Color.foreground
  property bool outline: true
  // Extra line weight for the outline, as a fraction of `size`.
  property real weight: 0.0375

  readonly property real inkLeft: 30
  readonly property real inkTop: 20
  readonly property real inkWidth: 55.294
  readonly property real inkHeight: 60
  readonly property real unit: root.size / Math.max(root.inkWidth, root.inkHeight)

  implicitWidth: size
  implicitHeight: size
  width: size
  height: size

  Shape {
    visible: !root.outline
    x: (root.size - root.inkWidth * root.unit) / 2 - root.inkLeft * root.unit
    y: (root.size - root.inkHeight * root.unit) / 2 - root.inkTop * root.unit
    width: 116 * root.unit
    height: 100 * root.unit
    antialiasing: true
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      strokeWidth: 0
      strokeColor: "transparent"
      scale: Qt.size(root.unit, root.unit)

      PathSvg {
        path: "M45.2786 26.3054C32.9587 33.5325 32.1827 34.066 30.9216 36.1031C30.0485 37.5582 30 38.6738 30 51.7697C30 62.295 30.1455 66.0297 30.6305 66.6118C31.5521 67.8244 53.2816 80.1442 54.1547 79.9987C54.8822 79.8532 54.9793 78.4951 55.1248 66.5633C55.2218 55.941 55.1248 53.0793 54.5912 52.2548C54.2032 51.6727 49.7894 48.9565 44.7935 46.1433C39.7977 43.3301 35.3839 40.5654 34.9959 39.9834C34.1228 38.7223 34.5593 37.1217 35.8689 36.3942C36.645 36.0061 38.9246 36.3942 46.4427 38.3343C51.7295 39.6924 56.6769 40.808 57.4529 40.808C59.5871 40.808 81.6561 28.2456 81.6561 27.033C81.6561 26.2569 80.007 25.6749 70.0153 23.0557C63.6129 21.3581 57.841 20 57.1619 20C56.4829 20.0485 51.1475 22.8617 45.2786 26.3054Z"
      }
    }

    ShapePath {
      fillColor: root.color
      fillRule: ShapePath.WindingFill
      strokeWidth: 0
      strokeColor: "transparent"
      scale: Qt.size(root.unit, root.unit)

      PathSvg {
        path: "M75.6903 34.551L74.0897 35.5696L77.1454 37.3642C78.8431 38.3343 80.2012 39.4499 80.2012 39.8379C80.2012 40.2744 76.3209 42.7966 70.7915 45.9493C65.6501 48.8595 61.0908 51.7212 60.7513 52.2063C60.1692 52.9823 60.0722 55.6985 60.1692 66.4663C60.3148 78.4951 60.4118 79.8532 61.1393 79.9987C62.0124 80.1442 83.7419 67.8244 84.712 66.6118C85.1485 66.0297 85.294 62.3435 85.294 51.9637C85.294 41.584 85.1485 37.8978 84.712 37.3157C83.9359 36.3942 78.8431 33.5325 77.97 33.5325C77.582 33.5325 76.5634 34.0175 75.6903 34.551Z"
      }
    }
  }

  Shape {
    visible: root.outline
    readonly property real u: root.size / 184
    x: (root.size - 168 * u) / 2
    y: 0
    width: 168 * u
    height: 184 * u
    antialiasing: true
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
      fillColor: root.color
      fillRule: ShapePath.OddEvenFill
      strokeWidth: root.size * root.weight
      strokeColor: root.weight > 0 ? root.color : "transparent"
      joinStyle: ShapePath.RoundJoin
      scale: Qt.size(root.size / 184, root.size / 184)

      PathSvg {
        path: "M152.487 149.333C162.086 143.802 168 133.581 168 122.519L168 61.4805C168 50.4192 162.086 40.1981 152.487 34.6675L99.5133 4.148C89.9136 -1.38267 78.0863 -1.38266 68.4866 4.148L15.5133 34.6675C5.91365 40.1981 0 50.4192 0 61.4805L0 122.519C0 133.581 5.91367 143.802 15.5134 149.333L68.4867 179.852C78.0864 185.383 89.9137 185.383 99.5133 179.852L152.487 149.333ZM152.487 122.519C152.487 128.05 149.53 133.161 144.73 135.926L117.005 151.899C114.561 153.307 113.339 154.011 112.337 153.906C111.462 153.814 110.668 153.357 110.151 152.647C109.558 151.833 109.558 150.425 109.558 147.609L109.558 115.663C109.558 110.133 112.515 105.022 117.315 102.257L132.16 93.7043C134.198 92.5298 135.218 91.9426 135.958 91.1209C136.614 90.3938 137.108 89.5372 137.41 88.6068C137.751 87.5552 137.749 86.3808 137.745 84.0319L137.743 83.3264C137.737 79.813 137.734 78.0562 136.993 77.0408C136.346 76.155 135.354 75.5843 134.261 75.4703C133.009 75.3396 131.485 76.218 128.435 77.9747L109.558 88.8503C99.9587 94.3809 94.045 104.602 94.045 115.663L94.045 162.49C94.045 164.122 93.1727 165.63 91.7567 166.445C86.9568 169.211 81.0432 169.211 76.2433 166.445L23.27 135.926C18.4702 133.161 15.5134 128.05 15.5133 122.519L15.5134 91.0571C15.5134 88.2414 15.5134 86.8336 16.1059 86.0198C16.6227 85.3099 17.4171 84.8522 18.2916 84.7604C19.2942 84.6553 20.516 85.3591 22.9596 86.7669L50.1109 102.408C54.9106 105.174 57.8675 110.284 57.8675 115.815L57.8675 132.105C57.8675 134.454 57.8675 135.628 58.2104 136.679C58.5137 137.609 59.0098 138.465 59.6664 139.191C60.4086 140.011 61.4288 140.597 63.4694 141.767L64.0824 142.119C67.1346 143.871 68.6608 144.746 69.9127 144.613C71.0048 144.497 71.9964 143.925 72.6414 143.038C73.3809 142.021 73.3809 140.265 73.3809 136.751L73.3809 115.815C73.3809 104.754 67.4672 94.5326 57.8675 89.002L18.2224 66.1628C16.546 65.197 15.5133 63.4121 15.5133 61.4805C15.5133 55.9499 18.4702 50.8393 23.27 48.074L76.2433 17.5545C81.0432 14.7892 86.9568 14.7892 91.7567 17.5545L119.18 33.3541C121.624 34.762 122.846 35.4659 123.256 36.3849C123.614 37.1865 123.614 38.1019 123.256 38.9035C122.846 39.8225 121.624 40.5265 119.18 41.9343L91.3278 57.981C86.5279 60.7464 80.6143 60.7464 75.8144 57.981L60.2092 48.9904C58.6558 48.0955 57.8792 47.648 57.0526 47.4683C56.3212 47.3093 55.5647 47.303 54.8307 47.4497C54.0012 47.6155 53.2171 48.0498 51.6489 48.9186L49.7141 49.9904C46.5777 51.7278 45.0095 52.5965 44.4789 53.749C44.0162 54.7539 44.0065 55.9084 44.4522 56.9209C44.9633 58.0822 46.5166 58.9771 49.6233 60.7669L68.0577 71.3876C77.6574 76.9182 89.4847 76.9182 99.0844 71.3876L139.55 48.074C141.153 47.1507 143.127 47.1507 144.73 48.074C149.53 50.8393 152.487 55.9499 152.487 61.4805V122.519Z"
      }
    }
  }
}
