import QtQuick
import QtQuick.Layouts
import "AuroraDesignTokens.js" as T
import "AuroraUpdateState.js" as M
Rectangle {
    id:root
    property var interactionStyle:"aurora"
    required property var reading
    property bool busy:false
    property bool reducedMotion:false
    property bool visitActive:true
    property bool detailsOpen:false
    property var translate:function(s,n){return n===undefined?s:s.replace("%1",String(n))}
    readonly property var view:M.read(reading,translate)
    readonly property bool motionAllowed:visible&&visitActive&&!reducedMotion
    readonly property bool isActivity:visible&&visitActive&&view.live
    property color accent:view.color
    property real hoverLight:mouseInside.hovered?1:0
    property real pressLight:action.down||details.down?1:0
    property real activityLight:0
    property real confirmationLight:0
    property real stateOpacity:1
    property string seenState:""
    property string seenOperation:""
    property string confirmedOperation:""
    property bool initialized:false
    readonly property bool confirmationRunning:confirmAnimation.running
    readonly property bool activityRunning:activityAnimation.running
    readonly property bool stateTransitionRunning:stateTransition.running
    readonly property bool hoverIn:mouseInside.hovered
    readonly property bool pressed:action.down||details.down
    property alias primary:action
    property alias disclosure:details
    signal requested(string route)
    function focusPrimary(){action.forceActiveFocus(Qt.TabFocusReason)}
    function refreshPresentation(){
        if(!initialized)return
        const v=view
        const next=v.state
        if(seenState!==next){
            seenState=next
            if(motionAllowed)stateTransition.restart()
        }
        if(v.operationKey&&v.live)seenOperation=v.operationKey
        if(v.verifiedKey&&v.verifiedKey!==confirmedOperation&&v.verifiedKey===seenOperation){
            confirmedOperation=v.verifiedKey;seenOperation=""
            // Never replay a cached receipt on opening the HUD. Only a matching
            // operation seen live in this instance can produce a pulse.
            if(motionAllowed)confirmAnimation.restart()
        } else if(!v.live&&v.state!=="pending"&&v.state!=="verifying")seenOperation=""
    }
    onViewChanged:refreshPresentation()
    Component.onCompleted: {seenState=view.state;initialized=true;if(view.live)seenOperation=view.operationKey||""}
    onMotionAllowedChanged: if(!motionAllowed) {confirmAnimation.stop();confirmationLight=0;stateTransition.stop();stateOpacity=1}
    Behavior on accent {enabled:root.motionAllowed;ColorAnimation{duration:T.stateMs}}
    Behavior on hoverLight {enabled:root.motionAllowed;NumberAnimation{duration:T.hoverMs;easing.type:Easing.OutCubic}}
    Behavior on pressLight {enabled:root.motionAllowed;NumberAnimation{duration:T.pressMs;easing.type:Easing.OutCubic}}
    NumberAnimation {id:stateTransition;target:root;property:"stateOpacity";from:0.64;to:1;duration:T.stateMs;easing.type:Easing.OutCubic}
    SequentialAnimation {
        id:confirmAnimation
        NumberAnimation{target:root;property:"confirmationLight";from:0;to:1;duration:180;easing.type:Easing.OutCubic}
        NumberAnimation{target:root;property:"confirmationLight";to:0;duration:320;easing.type:Easing.OutCubic}
    }
    SequentialAnimation {
        id:activityAnimation;running:root.isActivity&&root.motionAllowed;loops:Animation.Infinite
        NumberAnimation{target:root;property:"activityLight";from:0.20;to:0.68;duration:T.pulseMs;easing.type:Easing.InOutSine}
        NumberAnimation{target:root;property:"activityLight";to:0.20;duration:T.pulseMs;easing.type:Easing.InOutSine}
        onRunningChanged:if(!running)root.activityLight=0
    }
    radius:T.radius;implicitHeight:body.implicitHeight+32
    color:"#171923"
    border.width:1;border.color:"transparent"
    ReferenceVigiaGlass {anchors.fill:parent;corner:parent.radius;tint:root.accent}
    HoverHandler{id:mouseInside}
    OrbeRim {
            interactionStyle:root.interactionStyle
        anchors.fill:parent;corner:parent.radius
        active:mouseInside.hovered
        suppressed:root.confirmationLight>0 || action.orbeRimEngaged || details.orbeRimEngaged
        motionAllowed:root.motionAllowed
    }
    Rectangle{
        anchors.fill:parent;radius:root.radius;color:"transparent";border.width:root.confirmationLight>0?2:1
        border.color:root.confirmationLight>0?T.emerald:root.accent
        opacity:root.confirmationLight
    }
    Rectangle {
        anchors.fill:parent;anchors.margins:1;radius:root.radius-1
        opacity:root.confirmationLight*0.18
        gradient:Gradient{
            orientation:Gradient.Horizontal
            GradientStop{position:0;color:root.confirmationLight>0?T.emerald:root.accent}
            GradientStop{position:0.8;color:"transparent"}
        }
    }
    ColumnLayout {
        id:body;anchors.fill:parent;anchors.margins:16;spacing:11
        RowLayout {
            Layout.fillWidth:true;spacing:8
            Text{text:root.translate("UPDATES");color:"#b9d8de";font.pixelSize:11;font.letterSpacing:1.2;font.weight:Font.Medium}
            Item{Layout.fillWidth:true}
            Rectangle {
                implicitWidth:statusBadge.implicitWidth+18;implicitHeight:25;radius:12.5;color:"#202432"
                border.color:Qt.rgba(root.accent.r,root.accent.g,root.accent.b,0.55)
                Text{id:statusBadge;anchors.centerIn:parent;text:root.view.glyph;color:root.accent;font.pixelSize:11;font.weight:Font.DemiBold}
            }
        }
        RowLayout {
            Layout.fillWidth:true;spacing:12;opacity:root.stateOpacity
            Rectangle {
                implicitWidth:58;implicitHeight:58;radius:width/2;color:"#141722";border.width:1;border.color:root.accent
                Rectangle {
                    anchors.fill:parent;anchors.margins:1;radius:width/2;color:root.accent
                    opacity:root.isActivity?(root.reducedMotion?0.14:root.activityLight*0.24):0
                }
                Text {
                    anchors.centerIn:parent
                    text:root.view.count>0&&root.view.count<1000?String(root.view.count):root.view.glyph
                    font.pixelSize:24;font.weight:Font.Medium;color:root.accent
                }
            }
            ColumnLayout {
                Layout.fillWidth:true;spacing:3
                Text{
                    objectName:"localProposalTitle";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:root.view.count>=1000?root.view.count+" · "+root.view.title:root.view.title;color:root.accent
                    font.pixelSize:19;font.weight:Font.DemiBold
                    Accessible.role:Accessible.Heading;Accessible.name:root.view.accessTitle
                }
                Text{objectName:"localProposalReason";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:root.view.subtitle;color:T.body;font.pixelSize:13}
            }
        }
        RowLayout {
            Layout.fillWidth:true;spacing:8
            AuroraAction {
                interactionStyle:root.interactionStyle
                id:action;objectName:"localHomeUpdateCheck";Layout.fillWidth:true
                text:root.view.action;enabled:!root.busy;accent:root.accent;reducedMotion:!root.motionAllowed
                onClicked:root.requested(root.view.route)
            }
            AuroraAction {
                interactionStyle:root.interactionStyle
                id:details;objectName:"localHomeUpdateDetails";secondary:true;implicitWidth:root.width<370?80:99
                text:root.detailsOpen?root.translate("Hide"):root.translate("Details")
                accent:root.accent;reducedMotion:!root.motionAllowed
                Accessible.name:root.translate("Technical details")
                Accessible.description:root.detailsOpen?root.translate("Expanded"):root.translate("Collapsed")
                onClicked:root.detailsOpen=!root.detailsOpen
            }
        }
        Rectangle {
            visible:root.detailsOpen;Layout.fillWidth:true;implicitHeight:technical.implicitHeight+18;color:"#171923";radius:9;border.color:"#424959"
            ColumnLayout {
                id:technical;anchors.fill:parent;anchors.margins:9;spacing:4
                Text{Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.translate("Source: ")+root.view.source;color:"#cce9ed";font.pixelSize:12}
                Text{Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.view.evidence;color:T.body;font.pixelSize:12}
                Text{Layout.fillWidth:true;wrapMode:Text.Wrap;visible:!!root.view.phase;text:root.translate("Recorded stage: ")+root.view.phase;color:T.body;font.pixelSize:12}
                Text{Layout.fillWidth:true;wrapMode:Text.Wrap;visible:!!root.view.inventory&&root.view.state==="verified";text:root.view.inventory;color:T.body;font.pixelSize:12}
                Text{Layout.fillWidth:true;wrapMode:Text.Wrap;text:root.translate("The updater keeps its checks and receipts.");color:"#b9d1d9";font.pixelSize:11}
            }
        }
    }
}
