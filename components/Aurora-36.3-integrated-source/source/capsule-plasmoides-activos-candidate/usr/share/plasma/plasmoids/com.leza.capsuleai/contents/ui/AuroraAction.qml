import QtQuick
import QtQuick.Controls
import "AuroraDesignTokens.js" as T
Button {
    id:control
    property var interactionStyle:"aurora"
    property bool reducedMotion:false
    property bool secondary:false
    property color accent:T.active
    readonly property bool interactiveMotion:visible&&!reducedMotion
    readonly property bool animateHover:interactiveMotion
    readonly property bool orbeRimEngaged:hovered||down||visualFocus||actionRim.light>0
    implicitHeight:38
    focusPolicy:Qt.StrongFocus
    hoverEnabled:true
    Accessible.name:text
    contentItem:Text {
        text:control.text;color:control.enabled?(control.secondary?"#bce3e8":"#e9fcff"):"#849ba3"
        horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter
        font.pixelSize:control.secondary?12:13;font.weight:control.secondary?Font.Normal:Font.DemiBold;wrapMode:Text.Wrap
    }
    background:Rectangle {
        id:bg;radius:T.buttonRadius
        color:!control.enabled?"#171923":control.secondary?"#171923":"#202432"
        border.width:control.visualFocus?2:1
        scale:control.down&&!control.reducedMotion?0.985:1
        Behavior on color {enabled:control.interactiveMotion;ColorAnimation{duration:control.down?T.pressMs:T.hoverMs}}
        Behavior on scale {enabled:control.interactiveMotion;NumberAnimation{duration:T.pressMs;easing.type:Easing.OutCubic}}
        // Border's light uses the same finite interaction timings.
        property color rim:control.visualFocus?"#dafbff":"#535b70"
        border.color:rim
        Behavior on rim {enabled:control.interactiveMotion;ColorAnimation{duration:control.down?T.pressMs:T.hoverMs}}
        OrbeRim {
            interactionStyle:control.interactionStyle
            id:actionRim;anchors.fill:parent;corner:parent.radius
            active:control.enabled&&(control.hovered||control.down)
            suppressed:control.visualFocus||!control.enabled
            motionAllowed:control.interactiveMotion;pressed:control.down
        }
    }
}
