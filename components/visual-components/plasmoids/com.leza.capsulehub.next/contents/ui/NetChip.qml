import QtQuick 2.15

// Chip de red para la tira: bajada/subida + barra de actividad.
// Misma geometría vertical que MeterChip (fila etiqueta/valor + barra)
// para que los cuatro chips queden perfectamente alineados.
// Sin Canvas; la barra se normaliza contra ~2 MB/s.
Item {
    id: root
    property string down: "--"
    property string up: "--"
    property real rate: 0
    property color accent: "#4DD9FF"

    property real comfort: 1
    implicitWidth: Math.round(73 + 39 * comfort)
    implicitHeight: 34

    Column {
        anchors.centerIn: parent
        spacing: 4
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.round(1 + 4 * root.comfort)
            Text {
                id: netLabel
                text: "NET"
                font.pixelSize: Math.round(8 + root.comfort)
                font.bold: true
                color: "#C9D8ED"
            }
            Text {
                text: "↓" + root.down + " ↑" + root.up
                font.pixelSize: Math.round(9 + 3 * root.comfort)
                font.bold: true
                color: root.accent
                anchors.baseline: netLabel.baseline
            }
        }
        Item {
            width: root.implicitWidth - 12
            height: 8
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle { anchors.fill: parent; radius: 4; color: Qt.hsla(0, 0, 1, 0.10) }
            Rectangle {
                width: parent.width * Math.max(0.05, Math.min(1, root.rate / 2097152))
                height: parent.height
                radius: 4
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.darker(root.accent, 1.35) }
                    GradientStop { position: 1; color: root.accent }
                }
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }
}
