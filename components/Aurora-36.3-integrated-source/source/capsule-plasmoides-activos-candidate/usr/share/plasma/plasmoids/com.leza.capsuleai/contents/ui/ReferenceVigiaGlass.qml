import QtQuick
// Private comparison: direct reference to the exact Vigía static Glass shader.
// No timer, phase, input, live data, or persistent animation.
Item {
    id: panel
    property color tint: "#4dd8ff"
    property real corner: 23
    property real strength: .75
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    Rectangle {
        anchors.fill: parent
        visible: panel.software
        color: "transparent"
        radius: panel.corner
        border.width: 1
        border.color: Qt.rgba(240/255,250/255,1,0.16)
    }
    ShaderEffect {
        anchors.fill: parent
        visible: !panel.software
        property vector2d dimensions: Qt.vector2d(width,height)
        property real corner: panel.corner
        property color tint: panel.tint
        property real strength: panel.strength
        fragmentShader: Qt.resolvedUrl("reference-vigia-glass.frag.qsb")
    }
}
