import QtQuick 2.15

// Icono meteorológico vectorial animado (nativo QML, sin dependencias).
// kind: clear | cloud | fog | rain | snow | storm
Item {
    id: ico
    property string kind: "cloud"
    property bool night: false
    width: 78
    height: 78

    // sol pequeño asomando tras la nube (parcialmente nublado de día)
    Rectangle {
        visible: kind === "cloud" && !night
        x: 10; y: 6; width: 24; height: 24; radius: 12
        color: "#FFD966"
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            NumberAnimation { to: 0.55; duration: 2200; easing.type: Easing.InOutSine }
            NumberAnimation { to: 1; duration: 2200; easing.type: Easing.InOutSine }
        }
    }

    // ---- despejado de día: sol con rayos rotando ----
    Item {
        anchors.fill: parent
        visible: kind === "clear" && !night
        Rectangle {
            x: 24; y: 21; width: 30; height: 30; radius: 15
            color: "#FFD966"
        }
        Rectangle {
            x: 18; y: 15; width: 42; height: 42; radius: 21
            color: "transparent"
            border.color: Qt.hsla(0.13, 1, 0.6, 0.35)
            border.width: 3
        }
        Item {
            anchors.fill: parent
            Repeater {
                model: 8
                Item {
                    anchors.fill: parent
                    rotation: index * 45
                    Rectangle {
                        width: 4; height: 11; radius: 2
                        color: "#FFD966"
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 4
                    }
                }
            }
            NumberAnimation on rotation { from: 0; to: 360; duration: 16000; loops: Animation.Infinite }
        }
    }

    // ---- despejado de noche: luna + estrellas ----
    Item {
        anchors.fill: parent
        visible: kind === "clear" && night
        Text {
            text: "🌙"
            font.pixelSize: 42
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -6
            SequentialAnimation on rotation {
                loops: Animation.Infinite
                NumberAnimation { to: 9; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { to: -9; duration: 2600; easing.type: Easing.InOutSine }
            }
        }
        Repeater {
            model: 5
            Rectangle {
                width: 3; height: 3; radius: 1.5
                color: "#EFFAFF"
                x: 8 + index * 14
                y: 6 + (index % 3) * 12
                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 350 }
                    NumberAnimation { to: 0.15; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }
    }

    // ---- base nubosa compartida (deriva suave siempre) ----
    Item {
        anchors.fill: parent
        visible: kind === "cloud" || kind === "fog" || kind === "rain" || kind === "snow" || kind === "storm"
            Item {
            id: puffs
            width: 78
            height: 78
            Rectangle { x: 14; y: 18; width: 50; height: 20; radius: 10; color: "#E8ECF7" }
            Rectangle { x: 24; y: 8; width: 26; height: 26; radius: 13; color: "#F2F5FC" }
            Rectangle { x: 44; y: 14; width: 20; height: 20; radius: 10; color: "#DFE4F2" }
            SequentialAnimation on x {
                loops: Animation.Infinite
                NumberAnimation { to: 4; duration: 3000; easing.type: Easing.InOutSine }
                NumberAnimation { to: -3; duration: 3000; easing.type: Easing.InOutSine }
            }
        }
    }

    // ---- lluvia ----
    Repeater {
        model: (kind === "rain" || kind === "storm") ? 3 : 0
        Rectangle {
            width: 5; height: 13; radius: 2.5
            color: "#4DD9FF"
            rotation: 12
            x: 22 + index * 15
            y: 18
            SequentialAnimation on y {
                loops: Animation.Infinite
                PauseAnimation { duration: index * 300 }
                NumberAnimation { from: 18; to: 36; duration: 850; easing.type: Easing.InQuad }
            }
            SequentialAnimation on opacity {
                loops: Animation.Infinite
                PauseAnimation { duration: index * 300 }
                NumberAnimation { from: 0; to: 1; duration: 180 }
                NumberAnimation { from: 1; to: 0; duration: 670 }
            }
        }
    }

    // ---- nieve ----
    Repeater {
        model: kind === "snow" ? 4 : 0
        Rectangle {
            width: 6; height: 6; radius: 3
            color: "#EFFAFF"
            x: 22 + index * 12
            y: 20
            SequentialAnimation on y {
                loops: Animation.Infinite
                PauseAnimation { duration: index * 400 }
                NumberAnimation { from: 20; to: 38; duration: 1500 + index * 250 }
            }
            SequentialAnimation on opacity {
                loops: Animation.Infinite
                PauseAnimation { duration: index * 400 }
                NumberAnimation { from: 0; to: 1; duration: 300 }
                NumberAnimation { from: 1; to: 0.1; duration: 1200 + index * 250 }
            }
        }
    }

    // ---- rayo (tormenta) ----
    Text {
        visible: kind === "storm"
        text: "⚡"
        font.pixelSize: 34
        x: 27
        y: 32
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            NumberAnimation { to: 1; duration: 120 }
            NumberAnimation { to: 0.2; duration: 200 }
            NumberAnimation { to: 1; duration: 90 }
            PauseAnimation { duration: 2300 }
        }
    }

    // ---- niebla: líneas deslizantes ----
    Repeater {
        model: kind === "fog" ? 3 : 0
        Rectangle {
            width: 44 - index * 6
            height: 4
            radius: 2
            color: "#B9C0D8"
            x: 17
            y: 34 + index * 7
            SequentialAnimation on x {
                loops: Animation.Infinite
                NumberAnimation { from: 13; to: 23; duration: 2100 + index * 450; easing.type: Easing.InOutSine }
                NumberAnimation { from: 23; to: 13; duration: 2100 + index * 450; easing.type: Easing.InOutSine }
            }
        }
    }

    // ---- estrellitas en noches nubladas ----
    Repeater {
        model: (night && (kind === "cloud" || kind === "fog")) ? 4 : 0
        Rectangle {
            width: 2.5; height: 2.5; radius: 1.2
            color: "#EFFAFF"
            x: 6 + index * 20
            y: 4 + (index % 2) * 8
            SequentialAnimation on opacity {
                loops: Animation.Infinite
                PauseAnimation { duration: index * 300 }
                NumberAnimation { to: 0.1; duration: 1000; easing.type: Easing.InOutSine }
                NumberAnimation { to: 0.9; duration: 1000; easing.type: Easing.InOutSine }
            }
        }
    }
}
