import org.kde.ki18n
import QtQuick
import org.kde.kirigami as Kirigami

// Presentation only. The caller owns admission, lifetime and persistent activity.
Item {
    id: sphere
    width: 44; height: 44
    property bool active: false
    property string mode: 'level' // level, progress, busy, status
    property real value: 0
    property bool muted: false
    property string caption: ''
    property bool reducedMotion: Kirigami.Units.longDuration <= 1
    property real attention: 0
    property real diameter: active ? 38 + attention : 0
    readonly property real paintedDiameter: Math.max(0, Math.min(44, diameter))
    readonly property real fillTarget: muted ? 0 : Math.max(0, Math.min(1, value))
    property real shownLevel: fillTarget
    Behavior on shownLevel { enabled: sphere.visible && !sphere.reducedMotion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
    Behavior on diameter { enabled: !sphere.reducedMotion; SpringAnimation { spring: 3; damping: 0.25; mass: 1; epsilon: 0.02 } }
    function pulse() { if (!active || reducedMotion) return; attention = 4; release.restart() }
    Timer { id: release; interval: 150; onTriggered: sphere.attention = 0 }
    onActiveChanged: if (!active) { release.stop(); attention = 0 }
    visible: paintedDiameter > 0.05
    Accessible.role: Accessible.Indicator
    Accessible.name: caption || (muted ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Audio muted") : Math.round(value * 100) + '%')
    Canvas {
        id: paint
        anchors.centerIn: parent
        width: sphere.paintedDiameter; height: width
        onWidthChanged: requestPaint()
        onPaint: {
            if (!sphere.visible || width < 1) return
            var c = getContext('2d'), w = width, r = w / 2
            c.clearRect(0,0,w,w); c.globalAlpha = 1; c.lineWidth = 1.25
            c.beginPath(); c.arc(r,r,Math.max(0,r-1),0,2*Math.PI)
            c.fillStyle = '#ed101b29'; c.fill()
            c.save(); c.clip()
            var g = c.createLinearGradient(0,w,w,0)
            g.addColorStop(0,'#40ffa6'); g.addColorStop(0.5,'#4dd9ff'); g.addColorStop(1,'#ff66d9')
            if (sphere.mode === 'level') {
                c.globalAlpha = 0.55; c.fillStyle = g
                c.fillRect(0,w*(1-sphere.shownLevel),w,w*sphere.shownLevel)
            }
            c.restore(); c.globalAlpha = 0.8; c.strokeStyle = g
            c.beginPath(); c.arc(r,r,Math.max(0,r-1),0,2*Math.PI); c.stroke()
            if (sphere.mode === 'progress') {
                c.globalAlpha = 1; c.lineWidth = 2
                c.beginPath(); c.arc(r,r,Math.max(0,r-3),-Math.PI/2,-Math.PI/2+2*Math.PI*sphere.shownLevel); c.stroke()
            }
        }
    }
    Connections {
        target: sphere
        function onShownLevelChanged() { if (sphere.visible) paint.requestPaint() }
        function onVisibleChanged() { if (sphere.visible) paint.requestPaint() }
        function onModeChanged() { if (sphere.visible) paint.requestPaint() }
    }
    Text {
        anchors.centerIn: parent
        opacity: Math.max(0, Math.min(1, (sphere.paintedDiameter-24)/8))
        text: sphere.mode === 'level' || sphere.mode === 'progress' ? (sphere.muted ? 'M' : Math.round(sphere.value*100)+'%') : sphere.caption
        color: '#eaf7ff'; font.pixelSize: 11; font.weight: Font.DemiBold
        textFormat: Text.PlainText
    }
    // No MouseArea: informational, never captures clicks when hidden or visible.
}
