import QtQuick
Item {
    id: strip
    property var evidence: ({stage:"idle",value:0,seq:0})
    property color orbTone: "#75e5ff"
    property bool compact: false
    property bool nativeSession: false
    property bool reducedMotion: false
    readonly property bool joined: evidence.stage!=="idle" && evidence.stage!=="plan"
    readonly property int count: compact ? 24 : 56
    readonly property real step: width/count
    property real merge: joined ? 1 : 0
    property real progress: Math.max(0,Math.min(1,evidence.value || 0))
    property real light: 0
    property int seen: 0
    Behavior on merge { NumberAnimation { duration: strip.reducedMotion ? 0 : 420; easing.type: Easing.InOutCubic } }
    Behavior on progress { NumberAnimation { duration: strip.reducedMotion ? 0 : 250; easing.type: Easing.OutCubic } }
    onEvidenceChanged: {
        const sequence = Number(evidence.seq) || 0
        if (sequence===seen) return
        seen=sequence
        if (visible && !reducedMotion && joined && !evidence.indeterminate && evidence.stage!=="result") burst.restart()
    }
    NumberAnimation { id: burst; target: strip; property: "light"; from: 0.9; to: 0; duration: 510; easing.type: Easing.OutQuad }
    SequentialAnimation {
        running: strip.visible && strip.joined && !!strip.evidence.indeterminate && !strip.reducedMotion
        loops: Animation.Infinite
        NumberAnimation { target: strip; property: "light"; to: 0.88; duration: 760; easing.type: Easing.InOutSine }
        NumberAnimation { target: strip; property: "light"; to: 0.28; duration: 760; easing.type: Easing.InOutSine }
        onStopped: strip.light=0
    }
    Repeater {
        model: strip.count
        Rectangle {
            required property int index
            readonly property real center: (index+0.5)*strip.step
            readonly property color hue: ["#40ffa6","#4dd9ff","#a666ff","#ff66d9"][Math.min(3,Math.floor(index*4/strip.count))]
            x: center-width/2; width: strip.step*(0.39+0.63*strip.merge)
            height: (strip.compact ? 5 : 10) - strip.merge*(strip.compact ? 2 : strip.nativeSession ? -2 : 6)
            y: (strip.height-height)/2; radius: 0.5*(1-strip.merge)*height
            color: hue
            opacity: 0.29 - 0.11*strip.merge + (center <= strip.width*strip.progress ? 0.8*strip.merge : 0)
        }
    }
    Rectangle {
        visible: strip.joined && strip.evidence.stage!=="result"
        width: strip.compact ? 7 : 14; height: width; radius: width/2
        x: Math.max(0,Math.min(strip.width-width,strip.width*strip.progress-width/2)); anchors.verticalCenter: parent.verticalCenter
        color: strip.orbTone; opacity: strip.reducedMotion ? 0.25 : strip.light*0.42
    }
    Rectangle {
        visible: strip.joined && strip.evidence.stage!=="result"
        width: strip.compact ? 3 : 5; height: width; radius: width/2
        x: Math.max(0,Math.min(strip.width-width,strip.width*strip.progress-width/2)); anchors.verticalCenter: parent.verticalCenter
        color: strip.orbTone; opacity: 0.50+0.35*strip.light
    }
}

