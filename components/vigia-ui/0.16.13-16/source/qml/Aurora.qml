import QtQuick
ShaderEffect {
    property real phase: 0
    property real intensity: 0.9
    property color tint: "#40ffa6"
    property real monochrome: 0
    fragmentShader: "qrc:/shaders/aurora.frag.qsb"
}
