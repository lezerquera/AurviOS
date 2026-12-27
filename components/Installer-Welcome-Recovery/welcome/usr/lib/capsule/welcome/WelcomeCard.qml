import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
Button {
    id: card
    property string title: ""
    property string detail: ""
    property string symbol: "✦"
    property color accent: "#4DD8FF"
    signal activated()
    implicitHeight: 107
    hoverEnabled: true
    onClicked: activated()
    background: Rectangle {
        radius: 16
        color: card.enabled ? (card.hovered ? "#213449" : "#162435") : "#131B2A"
        border.color: card.enabled && card.hovered ? card.accent : "#415568"
        border.width: 1
        opacity: card.enabled ? 1.0 : 0.72
    }
    contentItem: RowLayout {
        anchors.margins: 14
        spacing: 12
        Rectangle {
            width: 40; height: 40; radius: 13; color: "#21394B"; border.color: card.accent
            Text { anchors.centerIn: parent; text: card.symbol; color: card.accent; font.pixelSize: 21 }
        }
        ColumnLayout { Layout.fillWidth: true; spacing: 5
            Text { text: card.title; font.pixelSize: 15; color: "#EFF6FD"; font.bold: true; elide: Text.ElideRight; Layout.fillWidth: true }
            Text { text: card.detail; font.pixelSize: 11; color: "#A9B7CA"; wrapMode: Text.WordWrap; Layout.fillWidth: true; maximumLineCount: 3; elide: Text.ElideRight }
        }
    }
}
