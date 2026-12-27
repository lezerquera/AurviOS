import QtQuick 2.15
// Vista de presentación vectorial: reproduce el estado de reposo de Island
// a partir de su estructura AuroraCapsule + IslandSurface, sin activar el plasmoide.
Item {
    id: preview
    implicitWidth: 300; implicitHeight: 116
    readonly property real factor: Math.min(width / 300, height / 116)
    Item {
        anchors.centerIn: parent
        width: 300; height: 116
        scale: preview.factor
        Rectangle {
            id: halo
            width: 270; height: 77; anchors.centerIn: parent
            radius: height / 2; color: "transparent"
            opacity: .22
            border.width: 9; border.color: "#4DD8FF"
        }
        Rectangle {
            id: borderCapsule
            width: 252; height: 67; anchors.centerIn: parent
            radius: height / 2; antialiasing: true
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {position: 0.0; color: "#40FFA6"}
                GradientStop {position: 0.35; color: "#4DD8FF"}
                GradientStop {position: 0.70; color: "#A666FF"}
                GradientStop {position: 1.0; color: "#FF66D9"}
            }
            Rectangle {
                anchors.fill: parent; anchors.margins: 2.0
                radius: height / 2; color: "#101B29"; opacity: .98
            }
            Row {
                anchors.centerIn: parent; spacing: 9
                Repeater {
                    model: 3
                    Rectangle {
                        width: 10; height: 10; radius: 5
                        color: "#94ECFA"; opacity: .95
                        Rectangle {anchors.centerIn: parent; width: 16; height: 16; radius: 8; color: "#4DD8FF"; opacity: .16}
                    }
                }
            }
        }
    }
}
