import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// Vector SquidCtl emblem from pkgbuild/squidctl.svg, rendered crisply at any bar scale.
Item {
  id: root

  property real iconSize: 16
  property color color: Commons.Color.foreground
  property color eyeColor: Commons.Color.background
  property bool showDot: false
  property color dotColor: "#3dd68c"

  implicitWidth: iconSize
  implicitHeight: iconSize
  width: iconSize
  height: iconSize

  // Ink bounding box of squid path in 64x64 artboard: x=16..48 (32), y=12..53.5 (41.5)
  readonly property real fit: iconSize / 42.0

  Shape {
    width: 64
    height: 64
    transform: [
      Translate { x: -16; y: -12 },
      Scale { xScale: root.fit; yScale: root.fit },
      Translate {
        x: (root.iconSize - 32 * root.fit) / 2
        y: (root.iconSize - 41.5 * root.fit) / 2
      }
    ]
    preferredRendererType: Shape.CurveRenderer
    layer.enabled: true
    layer.smooth: true
    layer.textureSize: Qt.size(Math.max(32, Math.round(root.iconSize * 3)), Math.max(32, Math.round(root.iconSize * 3)))

    ShapePath {
      strokeWidth: 0
      strokeColor: "transparent"
      fillColor: root.color
      PathSvg {
        path: "M32 12 C21 12 16 20 16 29 C16 35 19 39 23 41 L21 51 C21 52.5 23 53 24 51.5 L27 44 L29 52 C29.4 53.5 31.2 53.5 31.6 52 L32 45 L32.4 52 C32.8 53.5 34.6 53.5 35 52 L37 44 L40 51.5 C41 53 43 52.5 43 51 L41 41 C45 39 48 35 48 29 C48 20 43 12 32 12 Z"
      }
    }

    ShapePath {
      strokeWidth: 0
      strokeColor: "transparent"
      fillColor: root.eyeColor
      PathSvg {
        path: "M26 26 A3 3 0 1 0 26 32 A3 3 0 1 0 26 26 Z M38 26 A3 3 0 1 0 38 32 A3 3 0 1 0 38 26 Z"
      }
    }
  }

  // Subtle corner status indicator dot when active or starting
  Rectangle {
    visible: root.showDot
    width: Math.max(4, Math.round(root.iconSize * 0.28))
    height: width
    radius: width / 2
    color: root.dotColor
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.rightMargin: -1
    anchors.bottomMargin: -1
  }
}
