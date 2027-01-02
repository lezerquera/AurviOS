import org.kde.ki18n
import QtQuick
import QtQuick.Shapes
Item {
    id: root
    property var aurviStudioSurface: null
    signal activated()
    property bool active: false
    property bool busy: false
    property string orbSeverity: ""
    property real orbClock: 0
    property var hudOrbState: null
    // v0.2.0: cápsula más grande y ojo redibujado para que el diseño
    // se lea al tamaño real del widget (antes el detalle fino se perdía).
    implicitWidth: 176
    implicitHeight: 40
    property real breath: 0
    property real attention: mouse.containsMouse ? 1 : 0
    Behavior on attention { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
    SequentialAnimation on breath {
        loops: Animation.Infinite; running: root.visible
        NumberAnimation { to: 1; duration: 2100; easing.type: Easing.InOutSine }
        NumberAnimation { to: 0; duration: 2600; easing.type: Easing.InOutSine }
    }
    // El panel puede entregar más altura que la pedida: el bloque de
    // 176x40 se centra solo para no quedar pegado al borde superior.
    Item {
        id: content
        width: root.implicitWidth; height: 40
        anchors.centerIn: parent
        Rectangle {
            objectName: "aurviStudioOwnedSurface"
            x: root.aurviStudioSurface ? -content.x : 0
            y: root.aurviStudioSurface ? -content.y : 0
            width: root.aurviStudioSurface ? root.aurviStudioSurface.w : parent.width
            height: root.aurviStudioSurface ? root.aurviStudioSurface.h : parent.height
            radius: 10
            topLeftRadius: root.aurviStudioSurface ? root.aurviStudioSurface.tl : 10
            topRightRadius: root.aurviStudioSurface ? root.aurviStudioSurface.tr : 10
            bottomLeftRadius: root.aurviStudioSurface ? root.aurviStudioSurface.bl : 10
            bottomRightRadius: root.aurviStudioSurface ? root.aurviStudioSurface.br : 10
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#172d3b" }
                GradientStop { position: 0.48; color: "#141e2c" }
                GradientStop { position: 1; color: "#221c34" }
            }
            border.width: root.aurviStudioSurface ? 0 : 1
            border.color: Qt.rgba(0.55,0.83,1,0.08+root.attention*0.15)
            opacity: 0.88
            Rectangle {
                id: sweep
                x: 10; y: 4 + (root.aurviStudioSurface ? content.y : 0); width: 26; height: 32
                opacity: 0
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.5; color: Qt.rgba(0.45,0.95,1,0.55) }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
        CapsuleOrb {
            objectName: "capsuleOrbBar"
            x: 6; y: 0; width: 40; height: 40
            severity: root.orbSeverity
            lifeClock: root.visible ? root.orbClock : 0
            mode: root.hudOrbState ? root.hudOrbState.presenceState : "idle"
            working: root.hudOrbState ? root.hudOrbState.thinking : false
            responseEnergy: root.hudOrbState ? root.hudOrbState.responseEnergy : 0
            impulse: root.hudOrbState ? root.hudOrbState.impulse : 0
            impulseProgress: root.hudOrbState ? root.hudOrbState.impulseProgress : 1
            impulseKind: root.hudOrbState ? root.hudOrbState.impulseKind : "greet"
            pointerInside: mouse.containsMouse
        }
        Text {
            x: 62; y: 5
            width: parent.width-70
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.active ? "Aurvi Mind" : mouse.containsMouse ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "What shall we create?") : "Aurvi Mind"
            font.pixelSize: 12
            font.weight: Font.Medium
            color: mouse.containsMouse ? "#efffff" : "#cbdce9"
        }
        Text {
            x: 62; y: 21; width: parent.width-70
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.active ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Interface open") : mouse.containsMouse ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "An idea starts here") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Within reach")
            font.pixelSize: 9
            font.letterSpacing: 0.3
            color: "#93b5ca"
            opacity: 0.8+root.attention*0.2
        }
        Rectangle {
            x: 66; y: 36; width: parent.width-80; height: 3; radius: 1.5
            opacity: root.active ? 1 : 0.48+root.breath*0.32+root.attention*0.2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#004dd9ff" }
                GradientStop { position: 0.3; color: "#4dd9ff" }
                GradientStop { position: 0.65; color: "#cabaff" }
                GradientStop { position: 1; color: "#00a666ff" }
            }
        }
        Rectangle {
            id: ping1
            x: 4; y: -2; width: 44; height: 44; radius: 22
            color: "transparent"; border.color: "#4DD9FF"; border.width: 2
            opacity: 0
        }
        Rectangle {
            id: ping2
            x: 4; y: -2; width: 44; height: 44; radius: 22
            color: "transparent"; border.color: "#FF66D9"; border.width: 2
            opacity: 0
        }
        ParallelAnimation {
            id: hoverFx
            SequentialAnimation {
                ParallelAnimation {
                    NumberAnimation { target: ping1; property: "scale"; from: 0.35; to: 1.7; duration: 700; easing.type: Easing.OutCubic }
                    NumberAnimation { target: ping1; property: "opacity"; from: 0.8; to: 0; duration: 700; easing.type: Easing.OutCubic }
                }
            }
            SequentialAnimation {
                PauseAnimation { duration: 220 }
                ParallelAnimation {
                    NumberAnimation { target: ping2; property: "scale"; from: 0.35; to: 1.7; duration: 700; easing.type: Easing.OutCubic }
                    NumberAnimation { target: ping2; property: "opacity"; from: 0.8; to: 0; duration: 700; easing.type: Easing.OutCubic }
                }
            }
            SequentialAnimation {
                PauseAnimation { duration: 60 }
                ParallelAnimation {
                    NumberAnimation { target: sweep; property: "x"; from: 10; to: 140; duration: 750; easing.type: Easing.OutCubic }
                    SequentialAnimation {
                        NumberAnimation { target: sweep; property: "opacity"; to: 0.55; duration: 200 }
                        NumberAnimation { target: sweep; property: "opacity"; to: 0; duration: 550 }
                    }
                }
            }
        }
    }
    MouseArea {
        id: mouse; anchors.fill: parent; hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onEntered: hoverFx.restart()
        onClicked: root.activated()
    }
}
