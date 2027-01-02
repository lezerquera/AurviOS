import QtQuick
import Aurvi.Studio 1.0 as Studio
// Finite scalar interpolation, with explicit cancellation and settling on
// reduced motion.  No geometry, pointer ownership, timer, or persistent motion.
QtObject {
    id:motionState
    property real targetValue:0
    property var spec: ({})
    property string role:"change"
    property bool motionAllowed:false
    property int baseMs:0
    property bool preserveHistoricalLinear:false
    readonly property real value:currentValue
    property real currentValue:0
    property bool ready:false
    readonly property bool running:track.running
    function settle() {
        track.stop()
        currentValue=targetValue
    }
    function retarget() {
        if(!ready)return
        track.stop()
        const ms=Studio.Motion.duration(spec,role,motionAllowed,baseMs)
        if(ms===0||Math.abs(currentValue-targetValue)<0.000001){currentValue=targetValue;return}
        track.from=currentValue
        track.to=targetValue
        track.duration=ms
        track.easing.type=preserveHistoricalLinear?Easing.Linear:Studio.Motion.easing(role)
        track.start()
    }
    // Explicit one-shot entrance from a genuine external event (not on
    // visible/reused delegates). If reduced, settle without starting.
    function enterFrom(startValue) {
        if(!ready||!motionAllowed||typeof startValue!=="number"||!Number.isFinite(startValue)){settle();return}
        track.stop();currentValue=startValue;retarget()
    }
    property NumberAnimation track: NumberAnimation {target:motionState;property:"currentValue"}
    onTargetValueChanged:retarget()
    onMotionAllowedChanged:if(ready)settle()
    Component.onCompleted:{settle();ready=true}
}
