import QtQuick 2.15
import QtQuick.Controls 2.15
import Aurvi.Studio 1.0 as Studio
import QtQuick.Layouts 1.15
Button {
    id: card
    property var appSpec: null
    property bool appMotionAllowed: true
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
        color: card.enabled ? "#162435" : "#131B2A"
        border.color: card.visualFocus ? "#f0faff" : "#415568"
        border.width: card.visualFocus ? 2 : 1
        opacity: card.enabled ? 1.0 : 0.72
        Studio.InteractionRim { anchors.fill: parent; corner: parent.radius; spec: card.appSpec; active: card.enabled && (card.hovered || card.down); suppressed: card.visualFocus || !card.enabled; pressed: card.down; motionAllowed: card.appMotionAllowed }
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
