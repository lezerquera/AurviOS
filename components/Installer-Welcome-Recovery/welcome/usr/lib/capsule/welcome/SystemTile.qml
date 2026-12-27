import QtQuick 2.15
import QtQuick.Layouts 1.15
Rectangle {
    id: tile
    property string label: ""
    property string value: ""
    property color accent: "#4DD8FF"
    implicitHeight: 74
    radius: 13; color: "#142234"; border.color: "#395066"; border.width: 1
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 13; spacing: 6
        Text { text: tile.label.toUpperCase(); color: tile.accent; font.pixelSize: 10; font.letterSpacing: 1.1 }
        Text { text: tile.value; color: "#EAF1F8"; font.pixelSize: 12; elide: Text.ElideRight; Layout.fillWidth: true }
    }
}
