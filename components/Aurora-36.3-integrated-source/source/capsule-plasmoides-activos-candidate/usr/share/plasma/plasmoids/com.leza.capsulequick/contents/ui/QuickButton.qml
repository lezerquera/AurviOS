import Aurvi.Studio 1.0 as Studio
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
    property bool menuButton: false
    signal menuActivated()
    readonly property bool motionAllowed: !!host && host.interactionMotionAllowed
    readonly property var motionSpec: host ? host.interactionSpec : null
    Studio.MotionValue {
        id: pressMotion
        targetValue: btn.motionAllowed && mouse.pressed ? Studio.Motion.pressedScale : 1
        role: mouse.pressed ? "press" : "release"; spec: btn.motionSpec; motionAllowed: btn.motionAllowed
    }
    Studio.MotionValue {
        id: iconSizeMotion
        targetValue: mouse.containsMouse ? 24 : 22
        role: mouse.containsMouse ? "hover" : "release"; spec: btn.motionSpec; motionAllowed: btn.motionAllowed; baseMs:120
    }
    activeFocusOnTab: visible && enabled
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: activate()
    function activate() {
        if(!visible||!enabled)return;
        if(menuButton)menuActivated();
        else if(host)host.runCommand(command);
    }
    Keys.onReturnPressed: activate()
    Keys.onSpacePressed: activate()

    width: host?.narrowOutput ? 29 : 36
    height: 36

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: 11
        color: Qt.rgba(1, 1, 1, 0.07)
        border.width: btn.activeFocus ? 1 : 0
        border.color: Qt.rgba(1, 1, 1, 0.35)
        Behavior on color { ColorAnimation { duration: 120 } }
    }

    Text {
        anchors.centerIn: parent
        visible: btn.menuButton
        scale: pressMotion.value
        text: "⋯"
        color: "#dceef7"
        font.pixelSize: 24
        font.bold: true
    }
    Kirigami.Icon {
        visible: !btn.menuButton
        scale: pressMotion.value
        anchors.centerIn: parent
        width: iconSizeMotion.value
        height: width
        source: btn.iconName
    }

    Studio.InteractionRim {
        anchors.fill: parent
        corner: bg.radius; spec: btn.host ? btn.host.interactionSpec : null
        active: btn.enabled && (mouse.containsMouse || mouse.pressed); suppressed: btn.activeFocus
        pressed: mouse.pressed; motionAllowed: !!btn.host && btn.host.interactionMotionAllowed
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: if (btn.host) btn.host.showTip(btn.label)
        onExited: if (btn.host) btn.host.hideTip()
        onClicked: btn.activate()
    }
}
