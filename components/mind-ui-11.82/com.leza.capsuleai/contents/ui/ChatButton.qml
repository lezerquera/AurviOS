import QtQuick
import QtQuick.Controls

Button {
    id: control
    font.pixelSize: 12
    implicitWidth: label.implicitWidth + 22
    implicitHeight: 32
    padding: 8
    hoverEnabled: true
    contentItem: Text {
        id: label
        text: control.text; font: control.font
        color: !control.enabled ? "#657e8a" : control.down ? "#ffffff" : "#d9edf7"
        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: 6
        color: !control.enabled ? "#101e2a" : control.down ? "#28485c" : control.hovered ? "#223c50" : control.flat ? "transparent" : "#172c3c"
        border.color: control.visualFocus ? "#67d9ec" : control.hovered ? "#5e9cae" : control.flat ? "transparent" : "#36576b"
    }
}
