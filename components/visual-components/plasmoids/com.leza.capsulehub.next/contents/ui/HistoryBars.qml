import QtQuick 2.15

// Historial en vivo: barras finas con los últimos valores.
// Se alimenta con push(v); las barras suavizan su altura al actualizarse.
Item {
    id: root
    property var samples: []
    property int maxSamples: 26
    property color barColor: "#4DD9FF"

    function push(v) {
        var s = samples.slice(0)
        s.push(Math.max(0, Math.min(100, v)))
        while (s.length > root.maxSamples) s.shift()
        samples = s
    }

    implicitWidth: maxSamples * 5 - 2
    implicitHeight: 36

    Row {
        anchors.fill: parent
        spacing: 2
        Repeater {
            model: root.samples
            Rectangle {
                width: 3
                height: Math.max(2, root.height * modelData / 100)
                radius: 1.5
                color: root.barColor
                opacity: 0.85
                anchors.bottom: parent.bottom
                Behavior on height { NumberAnimation { duration: 350; easing.type: Easing.OutCubic } }
            }
        }
    }
}
