import QtQuick 2.15
import QtQuick.Controls 2.15

Rectangle {
    id: card
    property string heading: ""
    property string description: ""
    property bool selected: false
    property color accent: "#4DD8FF"
    signal chosen()
    implicitHeight: 65
    radius: 13
    color: selected ? "#1B3547" : (area.containsMouse ? "#1A293A" : "#121E2F")
    border.width: selected ? 2 : 1
    border.color: selected ? accent : "#415568"
    Row {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 13
        Rectangle {
            width: 20; height: 20; radius: 10
            anchors.verticalCenter: parent.verticalCenter
            color: "transparent"; border.width: 2
            border.color: card.selected ? card.accent : "#74869D"
            Rectangle { anchors.centerIn: parent; width: 10; height: 10; radius: 5
                color: card.accent; visible: card.selected }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 45
            spacing: 3
            Text { text: card.heading; color: "#EFF6FD"; font.pixelSize: 13; font.bold: true }
            Text { width: parent.width; text: card.description; wrapMode: Text.WordWrap
                color: "#ACBDCF"; font.pixelSize: 11; maximumLineCount: 2; elide: Text.ElideRight }
        }
    }
    MouseArea { id: area; anchors.fill: parent; hoverEnabled: true; onClicked: card.chosen() }
}
