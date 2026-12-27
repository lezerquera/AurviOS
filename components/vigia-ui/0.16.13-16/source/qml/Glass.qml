import QtQuick
Item {
    id: panel
    property color tint: "#4dd8ff"
    property real corner: 23
    property real strength: .75
    ShaderEffect {
        anchors.fill: parent
        property vector2d dimensions: Qt.vector2d(width,height)
        property real corner: panel.corner
        property color tint: panel.tint
        property real strength: panel.strength
        fragmentShader: "qrc:/shaders/glass.frag.qsb"
    }
}
