import QtQuick
import Aurvi.Studio 1.0 as Studio

ChatButton {
    id: control
    property var appSpec: null
    property bool appActive: false
    property bool appMotionAllowed: true
    background: Rectangle {
        radius: 6
        color: !control.enabled ? "#171923" : control.appActive ? (control.flat ? "transparent" : "#202432") :
               control.down ? "#29414c" : control.hovered ? Qt.rgba(240/255,250/255,1,0.06) : control.flat ? "transparent" : "#202432"
        border.color: control.visualFocus ? "#67d9ec" : control.appActive ? (control.flat ? "transparent" : Qt.rgba(240/255,250/255,1,0.16)) :
               control.hovered ? Qt.rgba(77/255,216/255,1,0.55) : control.flat ? "transparent" : Qt.rgba(240/255,250/255,1,0.16)
        Studio.InteractionRim {
            anchors.fill: parent; corner: parent.radius; spec: control.appSpec
            active: control.appActive && control.enabled && (control.hovered || control.down)
            suppressed: control.visualFocus || !control.enabled
            pressed: control.down; motionAllowed: control.appMotionAllowed
        }
    }
}
