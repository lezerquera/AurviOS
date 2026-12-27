import QtQuick 2.15
import org.kde.kirigami as Kirigami
import org.kde.plasma.core as PlasmaCore

// Botón circular de acción rápida con estética adaptativa:
// fondo sutil, píldora de hover con color de resaltado del tema
// y tooltip nativo de Plasma.
Item {
    id: btn

    property string iconName: ""
    property string label: ""
    property string command: ""
    property var host: null

    width: host?.narrowOutput ? 29 : 36
    height: 36

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 11
        color: mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(1, 1, 1, 0.07)
        border.width: mouse.containsMouse ? 1 : 0
        border.color: Qt.rgba(1, 1, 1, 0.35)
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    Kirigami.Icon {
        anchors.centerIn: parent
        width: mouse.containsMouse ? 24 : 22
        height: width
        source: btn.iconName
        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (btn.host) btn.host.showTip(btn.label)
        onExited: if (btn.host) btn.host.hideTip()
        onClicked: if (btn.host) btn.host.runCommand(btn.command)
    }
}
