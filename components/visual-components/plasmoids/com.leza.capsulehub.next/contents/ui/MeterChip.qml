import QtQuick 2.15

// Chip horizontal para la tira del panel: etiqueta + % y barra con degradado,
// punta luminosa que sigue al relleno y color según la carga. Sin Canvas.
// Si value >= 85, un halo ámbar/rojo "respira" como alerta.
// Geometría vertical idéntica a NetChip: fila etiqueta/valor + barra.
Item {
    id: root
    property string label: "CPU"
    property real value: 0
    property color accent: "#4DD9FF"
    property color heat: value >= 85 ? "#FF66D9" : value >= 70 ? "#FFD966" : accent
    Behavior on heat { ColorAnimation { duration: 500 } }

    property real comfort: 1
    implicitWidth: Math.round(42 + 20 * comfort)
    implicitHeight: 34

    onValueChanged: { if (value < 85) alertGlow.opacity = 0 }

    Rectangle {
        id: alertGlow
        anchors.fill: parent
        anchors.margins: -4
        radius: 9
        color: "transparent"
        border.color: root.heat
        border.width: 1.5
        opacity: 0
        SequentialAnimation {
            running: root.value >= 85
            loops: Animation.Infinite
            NumberAnimation { target: alertGlow; property: "opacity"; to: 0.7; duration: 900; easing.type: Easing.InOutSine }
            NumberAnimation { target: alertGlow; property: "opacity"; to: 0.15; duration: 900; easing.type: Easing.InOutSine }
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 4
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Math.round(1 + 4 * root.comfort)
            Text {
                id: chipLabel
                text: root.label
                font.pixelSize: Math.round(8 + root.comfort)
                font.bold: true
                color: "#C9D8ED"
            }
            Text {
                text: Math.round(root.value) + "%"
                font.pixelSize: Math.round(10 + 3 * root.comfort)
                font.bold: true
                color: root.heat
                anchors.baseline: chipLabel.baseline
                Behavior on color { ColorAnimation { duration: 500 } }
            }
        }
        Item {
            width: root.implicitWidth - 12
            height: 8
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle { anchors.fill: parent; radius: 4; color: Qt.hsla(0, 0, 1, 0.10) }
            Rectangle {
                id: fill
                width: parent.width * Math.min(100, Math.max(0, root.value)) / 100
                height: parent.height
                radius: 4
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.darker(root.heat, 1.35) }
                    GradientStop { position: 1; color: root.heat }
                }
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
            Rectangle { // halo de la punta
                width: 12; height: 12; radius: 6
                color: root.heat
                opacity: 0.20
                x: Math.max(-3, fill.width - width / 2)
                anchors.verticalCenter: parent.verticalCenter
            }
            Rectangle { // punta luminosa que sigue al relleno
                width: 7; height: 7; radius: 3.5
                color: root.heat
                opacity: 0.95
                x: Math.max(0, fill.width - width / 2)
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
