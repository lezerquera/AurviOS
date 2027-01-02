import QtQuick
import QtQuick.Controls

Button {
    id: control
    property var interactionStyle:"aurora"
    property bool orbeRimOnly:false
    property bool orbeMotionAllowed:true
    readonly property bool orbeRimEngaged:orbeRimOnly&&(hovered||down||visualFocus||buttonRim.light>0)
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
        color: !control.enabled ? "#171923" : control.orbeRimOnly ? (control.flat?"transparent":"#202432") : control.down ? "#29414c" : control.hovered ? Qt.rgba(240/255,250/255,1,0.06) : control.flat ? "transparent" : "#202432"
        border.color: control.visualFocus ? "#67d9ec" : control.orbeRimOnly ? (control.flat?"transparent":Qt.rgba(240/255,250/255,1,0.16)) : control.hovered ? Qt.rgba(77/255,216/255,1,0.55) : control.flat ? "transparent" : Qt.rgba(240/255,250/255,1,0.16)
        OrbeRim {
            interactionStyle:control.interactionStyle
            id:buttonRim;anchors.fill:parent;corner:parent.radius
            active:control.orbeRimOnly&&control.enabled&&(control.hovered||control.down)
            suppressed:control.visualFocus||!control.enabled
            motionAllowed:control.orbeMotionAllowed;pressed:control.down
        }
    }
}
