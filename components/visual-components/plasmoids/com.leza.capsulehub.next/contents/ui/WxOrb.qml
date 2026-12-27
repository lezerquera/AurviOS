import QtQuick 2.15

// Orbe meteorológico circular: escena animada recortada en círculo
// con anillo luminoso cuyo color refleja la condición.
Item {
    id: root
    property string kind: "cloud"
    property bool night: false
    property color ringColor: "#A9DCE8"
    implicitWidth: 46
    implicitHeight: 46

    Rectangle { // halo exterior suave
        anchors.fill: parent
        anchors.margins: -5
        radius: width / 2
        color: "transparent"
        border.color: root.ringColor
        border.width: 7
        opacity: 0.16
        Behavior on border.color { ColorAnimation { duration: 600 } }
    }
    Rectangle { // anillo
        anchors.fill: parent
        radius: width / 2
        color: "transparent"
        border.color: root.ringColor
        border.width: 2
        opacity: 0.95
        Behavior on border.color { ColorAnimation { duration: 600 } }
    }
    Rectangle { // escena recortada en círculo
        anchors.fill: parent
        anchors.margins: 4
        radius: width / 2
        clip: true
        color: "#10151F"
        WeatherScene {
            anchors.fill: parent
            kind: root.kind
            night: root.night
        }
    }
}
