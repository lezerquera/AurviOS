import org.kde.ki18n
import QtQuick 2.15
import org.kde.kirigami as Kirigami

// Panel flotante de Capsule Island: multimedia expandido, temporizador
// y última notificación. `island` es el main.qml raíz.
Item {
    id: panel

    property var island: null

    readonly property bool hasMedia: island !== null && island.mpris !== null && island.mpris.hasPlayer
    readonly property bool showTimer: island !== null && island.cfgTimer
    readonly property bool showLastNotif: island !== null && island.notif !== null && island.notif.lastTitle !== ""

    component CtrlBtn: Item {
        property string iconName: ""
        property int px: 26
        signal clicked()
        width: 46; height: 46
        Rectangle {
            anchors.fill: parent
            radius: 23
            color: cmouse.containsMouse ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(1, 1, 1, 0.08)
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: px; height: px
            source: iconName
        }
        MouseArea {
            id: cmouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    component PillBtn: Item {
        property string label: ""
        property bool primary: false
        signal clicked()
        width: 112; height: 32
        Rectangle {
            anchors.fill: parent
            radius: 16
            color: primary ? Qt.rgba(0.30, 0.85, 1.0, 0.28)
                           : (pmouse.containsMouse ? Qt.rgba(1, 1, 1, 0.20) : Qt.rgba(1, 1, 1, 0.08))
            border.width: primary ? 1 : 0
            border.color: Qt.rgba(0.30, 0.85, 1.0, 0.65)
            Behavior on color { ColorAnimation { duration: 120 } }
        }
        Text {
            anchors.centerIn: parent
            text: label
            color: "white"
            font.pixelSize: 12
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: pmouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: parent.clicked()
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: 20
        color: Qt.rgba(0.02, 0.04, 0.08, 0.96)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.14)
    }

    Column {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 16

        // Cabecera
        Item {
            width: parent.width
            height: 22
            Text {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: "Island"
                color: "white"
                font.pixelSize: 15
                font.weight: Font.Bold
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: "v1.1.0"
                color: Qt.rgba(1, 1, 1, 0.45)
                font.pixelSize: 11
            }
        }

        // ---------- multimedia ----------
        Column {
            width: parent.width
            spacing: 10
            visible: hasMedia

            Text { text: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "NOW PLAYING"); color: "#4DD8FF"; font.pixelSize: 10; font.weight: Font.Bold }

            Row {
                width: parent.width
                spacing: 12
                Rectangle {
                    width: 56; height: 56
                    radius: 12
                    clip: true
                    color: Qt.rgba(1, 1, 1, 0.08)
                    Image {
                        anchors.fill: parent
                        source: hasMedia ? island.mpris.artUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        visible: status === Image.Ready
                    }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: 28; height: 28
                        source: "audio-x-generic"
                        visible: !hasMedia || island.mpris.artUrl === ""
                    }
                }
                Column {
                    width: parent.width - 68
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        width: parent.width
                        text: hasMedia ? (island.mpris.track || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Music")) : ""
                        color: "white"
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: hasMedia ? (island.mpris.artist || island.mpris.identity || "") : ""
                        color: Qt.rgba(1, 1, 1, 0.65)
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
            }

            // seek
            Item {
                width: parent.width
                height: 22
                Text {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: hasMedia ? island.mmss(island.mpris.position) : "00:00"
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font.pixelSize: 10
                }
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: hasMedia ? island.mmss(island.mpris.length) : "00:00"
                    color: Qt.rgba(1, 1, 1, 0.55)
                    font.pixelSize: 10
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 46
                    anchors.rightMargin: 46
                    anchors.verticalCenter: parent.verticalCenter
                    height: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.18)
                    Rectangle {
                        width: parent.width * (hasMedia ? island.mpris.progress : 0)
                        height: parent.height
                        radius: 2
                        color: "#4DD8FF"
                        Behavior on width { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (mouse) => { if (hasMedia) island.mpris.seek(mouse.x / width) }
                    }
                }
            }

            // controles
            Item {
                width: parent.width
                height: 46
                Row {
                    anchors.centerIn: parent
                    spacing: 14
                    CtrlBtn {
                        iconName: "media-skip-backward"; px: 24
                        onClicked: if (hasMedia) island.mpris.previous()
                    }
                    CtrlBtn {
                        iconName: hasMedia && island.mpris.playing ? "media-playback-pause" : "media-playback-start"
                        px: 28
                        onClicked: if (hasMedia) island.mpris.playPause()
                    }
                    CtrlBtn {
                        iconName: "media-skip-forward"; px: 24
                        onClicked: if (hasMedia) island.mpris.next()
                    }
                }
            }
        }

        // ---------- temporizador ----------
        Column {
            width: parent.width
            spacing: 10
            visible: showTimer

            Text { text: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "TIMER"); color: "#4DD8FF"; font.pixelSize: 10; font.weight: Font.Bold }

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: island !== null ? island.mmss(island.timerRunning || island.timerTotal > 0 ? island.timerRemaining : 0) : "00:00"
                color: island !== null && island.timerRunning ? "#4DD8FF" : "white"
                font.pixelSize: 34
                font.weight: Font.Bold
            }

            Item {
                width: parent.width
                height: 28
                Row {
                    anchors.centerIn: parent
                    spacing: 6
                    Repeater {
                        model: [5, 10, 15, 25, 45, 60]
                        Rectangle {
                            width: 42; height: 26
                            radius: 13
                            color: chipMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.24) : Qt.rgba(1, 1, 1, 0.09)
                            Behavior on color { ColorAnimation { duration: 120 } }
                            Text {
                                anchors.centerIn: parent
                                text: modelData + "m"
                                color: "white"
                                font.pixelSize: 11
                            }
                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: island.timerStart(modelData)
                            }
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: 34
                Row {
                    anchors.centerIn: parent
                    spacing: 10
                    PillBtn {
                        label: island !== null && island.timerRunning ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Stop")
                              : (island !== null && island.timerRemaining > 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Continue") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Start"))
                        primary: true
                        onClicked: {
                            if (island === null) return
                            if (island.timerRunning) island.timerStop()
                            else if (island.timerRemaining > 0) island.timerRunning = true
                            else island.timerStart(0)
                        }
                    }
                    PillBtn {
                        label: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Restart")
                        onClicked: if (island !== null) island.timerReset()
                    }
                }
            }
        }

        // ---------- última notificación ----------
        Column {
            width: parent.width
            spacing: 6
            visible: showLastNotif

            Text { text: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "LAST NOTIFICATION"); color: "#4DD8FF"; font.pixelSize: 10; font.weight: Font.Bold }

            Row {
                width: parent.width
                spacing: 10
                Kirigami.Icon {
                    width: 24; height: 24
                    source: island !== null && island.notif !== null ? island.notif.lastIcon : "notifications"
                    anchors.verticalCenter: parent.verticalCenter
                }
                Column {
                    width: parent.width - 34
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width
                        text: island !== null && island.notif !== null ? island.notif.lastTitle : ""
                        color: "white"
                        font.pixelSize: 12
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: island !== null && island.notif !== null ? island.notif.lastBody : ""
                        color: Qt.rgba(1, 1, 1, 0.60)
                        font.pixelSize: 11
                        elide: Text.ElideRight
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
