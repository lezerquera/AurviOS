import QtQuick
import org.kde.kirigami as Kirigami
Rectangle {
    id: button
    property string label: ''
    property string icon: ''
    property bool accent: false
    signal clicked()
    width: label ? Math.max(54, caption.implicitWidth + 26) : 40
    height: 34
    radius: height / 2
    color: mouse.containsMouse ? '#3b577184' : accent ? '#304dd8ff' : '#16ffffff'
    border.width: accent ? 1 : 0
    border.color: '#705cddff'
    scale: mouse.pressed ? 0.94 : 1
    Behavior on color { ColorAnimation { duration: 140 } }
    Behavior on scale { NumberAnimation { duration: 140 } }
    Text { id: caption; anchors.centerIn: parent; text: button.label; color: 'white'; font.pixelSize: 12 }
    Kirigami.Icon { anchors.centerIn: parent; width: 20; height: 20; source: button.icon; visible: !button.label }
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: label || icon
    Keys.onReturnPressed: clicked()
    Keys.onSpacePressed: clicked()
    MouseArea { id: mouse; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: button.clicked() }
}
