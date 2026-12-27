import QtQuick 2.15
import QtQuick.Layouts 1.15
import QtQuick.Controls 2.15 as QQC2
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.ShadowBackground | PlasmaCore.Types.ConfigurableBackground
    preferredRepresentation: fullRepresentation
    property int wheelDelta: 0

    TaskManager.VirtualDesktopInfo { id: desktopInfo }

    function currentIndex() {
        var ids = desktopInfo.desktopIds || [];
        var i = ids.indexOf(desktopInfo.currentDesktop);
        return i >= 0 ? i : 0;
    }
    function deskName(i) {
        var names = desktopInfo.desktopNames || [];
        return (names[i] !== undefined && names[i] !== "") ? names[i] : ("Escritorio " + (i + 1));
    }
    function shellQuote(v) {
        return "'" + String(v).replace(/'/g, "'\\''") + "'";
    }
    function runQdbus(args) {
        var script = "tool=\"$(command -v qdbus6 || command -v qdbus)\"; [ -n \"$tool\" ] && \"$tool\" " + args;
        executable.exec("sh -c " + shellQuote(script));
    }
    function changePage(i) {
        if (i < 0 || i >= desktopInfo.numberOfDesktops) return;
        runQdbus("org.kde.KWin /KWin org.kde.KWin.setCurrentDesktop " + (i + 1));
    }

    Plasma5Support.DataSource {
        id: executable
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => { disconnectSource(sourceName); }
        function exec(cmd) { if (cmd) connectSource(cmd); }
    }

    fullRepresentation: Item {
        Layout.minimumWidth: capsule.implicitWidth
        Layout.minimumHeight: capsule.implicitHeight
        Layout.preferredWidth: Layout.minimumWidth
        Layout.preferredHeight: Layout.minimumHeight

        Rectangle {
            id: capsule
            anchors.centerIn: parent
            implicitWidth: row.implicitWidth + 20
            implicitHeight: 34
            radius: 10
            color: Qt.hsla(0.67, 0.08, 0.10, 0.82)
            border.color: Qt.rgba(capsule.rimTint.r, capsule.rimTint.g, capsule.rimTint.b, 0.42 + capsule.arrival * 0.4)
            border.width: 1

            property color rimTint: "#4dd9ff"
            SequentialAnimation on rimTint {
                loops: Animation.Infinite
                running: capsule.visible
                ColorAnimation { to: "#a666ff"; duration: 4000 }
                ColorAnimation { to: "#40ffa6"; duration: 4000 }
                ColorAnimation { to: "#4dd9ff"; duration: 4000 }
            }
            CapsuleAurora {
                anchors.fill: parent
                anchors.margins: 1
                topLeftRadius: 9; topRightRadius: 9
                bottomLeftRadius: 9; bottomRightRadius: 9
                opacity: 0.68 + capsule.arrival * 0.25
            }
            property int selected: root.currentIndex()
            property bool ready: false
            property real arrival: 0
            Component.onCompleted: ready = true
            onSelectedChanged: if (ready) landing.restart()
            SequentialAnimation {
                id: landing
                PauseAnimation { duration: 220 }
                NumberAnimation { target: capsule; property: "arrival"; from: 0; to: 1; duration: 100 }
                NumberAnimation { target: capsule; property: "arrival"; to: 0; duration: 280; easing.type: Easing.OutCubic }
            }
            Item {
                id: track
                anchors.centerIn: parent
                width: row.implicitWidth
                height: 26
                Rectangle {
                    id: trail
                    x: capsule.selected * 41
                    width: 34; height: 26; radius: 5
                    color: "#a666ff"
                    opacity: Math.min(0.30, Math.abs(x - selector.x) / 34)
                    Behavior on x { enabled: capsule.ready; NumberAnimation { duration: 440; easing.type: Easing.OutCubic } }
                }
                Rectangle {
                    id: selector
                    x: capsule.selected * 41
                    width: 34; height: 26; radius: 5
                    color: "#183540"
                    scale: 1 + capsule.arrival * 0.045
                    border.width: 1
                    border.color: "#9fefff"
                    Behavior on x { enabled: capsule.ready; NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    CapsuleAurora {
                        anchors.fill: parent
                        anchors.margins: 1
                        topLeftRadius: 4; topRightRadius: 4
                        bottomLeftRadius: 4; bottomRightRadius: 4
                        opacity: 0.85
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -capsule.arrival * 3
                        radius: 5
                        color: "transparent"
                        border.width: 1; border.color: "#9ff5ff"
                        opacity: capsule.arrival * 0.6
                    }
                }
            }
            RowLayout {
                id: row
                anchors.centerIn: parent
                spacing: 7
                Repeater {
                    model: desktopInfo.numberOfDesktops
                    Item {
                        id: tile
                        property bool isActive: index === root.currentIndex()
                        Layout.preferredWidth: 34
                        Layout.preferredHeight: 26
                        Rectangle {
                            anchors.fill: parent
                            radius: 5
                            color: tile.isActive ? "transparent" : (mouse.containsMouse ? "#88283949" : "#55171e29")
                            border.width: 1
                            border.color: tile.isActive ? "transparent" : (mouse.containsMouse ? "#97cddd" : "#536071")
                            Behavior on color { ColorAnimation { duration: 180 } }
                            Behavior on border.color { ColorAnimation { duration: 180 } }
                        }
                        Rectangle {
                            x: 5; y: 6; width: 24; height: 1
                            color: tile.isActive ? "#b9faff" : "#72839b"
                            opacity: 0.6
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 8
                            text: index + 1
                            font.pixelSize: 12
                            font.weight: tile.isActive ? Font.DemiBold : Font.Normal
                            color: tile.isActive ? "#f0ffff" : "#aebfd3"
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        MouseArea {
                            id: mouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            QQC2.ToolTip.visible: containsMouse
                            QQC2.ToolTip.text: root.deskName(index)
                            QQC2.ToolTip.delay: 400
                            onClicked: root.changePage(index)
                        }
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: wheel => {
                    root.wheelDelta += wheel.angleDelta.y || wheel.angleDelta.x;
                    var n = desktopInfo.numberOfDesktops;
                    while (root.wheelDelta >= 120) { root.wheelDelta -= 120; root.changePage((root.currentIndex() + 1) % n); }
                    while (root.wheelDelta <= -120) { root.wheelDelta += 120; root.changePage((root.currentIndex() + n - 1) % n); }
                }
            }
        }
    }
}
