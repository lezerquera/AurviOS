import QtQuick
import QtQuick.Shapes

Item {
    id: root
    property color topColor: "#F7FAFF"
    property color bottomColor: "#C2CDE8"
    Behavior on topColor { ColorAnimation { duration: 600 } }
    Behavior on bottomColor { ColorAnimation { duration: 600 } }
    width: 100
    height: 60
    Shape {
        width: 100
        height: 60
        preferredRendererType: Shape.CurveRenderer
        transform: Scale { xScale: root.width / 100; yScale: root.height / 60 }
        ShapePath {
            strokeWidth: -1
            fillGradient: LinearGradient {
                x1: 0; y1: 10; x2: 0; y2: 53
                GradientStop { position: 0; color: root.topColor }
                GradientStop { position: 0.55; color: Qt.lighter(root.bottomColor, 1.13) }
                GradientStop { position: 1; color: root.bottomColor }
            }
            startX: 21; startY: 51
            PathCubic { x: 8; y: 38; control1X: 7; control1Y: 51; control2X: 3; control2Y: 44 }
            PathCubic { x: 24; y: 29; control1X: 10; control1Y: 30; control2X: 17; control2Y: 27 }
            PathCubic { x: 49; y: 12; control1X: 24; control1Y: 17; control2X: 36; control2Y: 7 }
            PathCubic { x: 66; y: 26; control1X: 58; control1Y: 12; control2X: 64; control2Y: 18 }
            PathCubic { x: 84; y: 31; control1X: 74; control1Y: 20; control2X: 83; control2Y: 24 }
            PathCubic { x: 94; y: 43; control1X: 95; control1Y: 30; control2X: 99; control2Y: 38 }
            PathCubic { x: 78; y: 51; control1X: 92; control1Y: 50; control2X: 87; control2Y: 52 }
            PathCubic { x: 21; y: 51; control1X: 61; control1Y: 53; control2X: 37; control2Y: 52 }
        }
    }
}
