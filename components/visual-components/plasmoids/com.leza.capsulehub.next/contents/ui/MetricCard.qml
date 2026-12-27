import QtQuick 2.15

// Tarjeta de métrica para el popup: % grande, barra horizontal
// e historial en vivo. push(v) alimenta el historial.
Rectangle {
    id: root
    property string label: "CPU"
    property real value: 0
    property color accent: "#4DD9FF"
    property color heat: value >= 85 ? "#FF66D9" : value >= 70 ? "#FFD966" : accent
    Behavior on heat { ColorAnimation { duration: 500 } }

    function push(v) { hist.push(v) }
    property alias samples: hist.samples

    radius: 10
    color: Qt.hsla(0.67, 0.08, 0.13, 0.55)
    border.color: Qt.hsla(0, 0, 1, 0.10)
    border.width: 1
    implicitWidth: 112
    implicitHeight: 122

    onValueChanged: { if (value < 85) alertGlow.opacity = 0 }

    Rectangle {
        id: alertGlow
        anchors.fill: parent
        anchors.margins: -3
        radius: 13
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
        Text {
            text: root.label
            font.pixelSize: 10
            font.bold: true
            font.letterSpacing: 2
            color: "#C9D8ED"
            anchors.horizontalCenter: parent.horizontalCenter
        }
        Text {
            text: Math.round(root.value) + "%"
            font.pixelSize: 24
            font.bold: true
            color: root.heat
            anchors.horizontalCenter: parent.horizontalCenter
            Behavior on color { ColorAnimation { duration: 500 } }
        }
        Item {
            width: 88
            height: 6
            anchors.horizontalCenter: parent.horizontalCenter
            Rectangle { anchors.fill: parent; radius: 3; color: Qt.hsla(0, 0, 1, 0.10) }
            Rectangle {
                width: parent.width * Math.min(100, Math.max(0, root.value)) / 100
                height: parent.height
                radius: 3
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.darker(root.heat, 1.30) }
                    GradientStop { position: 1; color: root.heat }
                }
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
        HistoryBars {
            id: hist
            maxSamples: 20
            barColor: root.accent
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }
}
