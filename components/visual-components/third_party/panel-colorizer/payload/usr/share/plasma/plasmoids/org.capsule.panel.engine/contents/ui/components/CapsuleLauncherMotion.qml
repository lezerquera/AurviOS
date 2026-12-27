import QtQuick
import QtQuick.Shapes
Item {
    id: effect
    required property Item launcher
    required property Item hitTarget
    property Item originalIcon: null
    readonly property var outline: [[57.0, 7.0], [68.198, 11.597], [74.647, 22.117], [85.428, 27.813], [78.469, 30.191], [66.827, 33.874], [57.302, 41.698], [64.689, 51.227], [69.791, 62.374], [72.81, 74.282], [74.332, 85.332], [81.659, 93.915], [69.593, 90.898], [58.333, 94.182], [48.725, 92.275], [57.519, 83.481], [60.306, 71.472], [59.0, 59.331], [53.417, 48.453], [49.648, 53.11], [46.865, 65.127], [41.013, 76.101], [32.099, 84.584], [21.303, 90.364], [11.807, 92.723], [18.448, 82.207], [24.682, 71.467], [30.029, 60.239], [34.911, 48.814], [39.21, 37.143], [41.991, 25.044], [46.865, 13.816]]
    property real assembly: hover.hovered ? 1 : 0
    property real phase: 0
    property real bounce: 1
    property real burst: 0
    property real pulse: 1
    Behavior on assembly { NumberAnimation { duration: 650; easing.type: Easing.InOutCubic } }
    NumberAnimation on phase { from: 0; to: 6.2831853; duration: 18000; loops: Animation.Infinite; paused: !effect.visible }
    function findIcon(item, depth) {
        if (!item || depth > 8) return null;
        if (String(item).startsWith("Icon(") && item.source !== undefined) return item;
        for (let child of item.children || []) {
            let found = findIcon(child, depth + 1);
            if (found) return found;
        }
        return null;
    }
    Timer {
        interval: 500; running: !effect.originalIcon; repeat: true; triggeredOnStart: true
        onTriggered: {
            effect.originalIcon = effect.findIcon(effect.launcher, 0);
            if (effect.originalIcon) console.log("Capsule constellation: launcher icon connected");
        }
    }
    Binding { target: effect.launcher; property: "opacity"; value: 0; when: effect.originalIcon !== null; restoreMode: Binding.RestoreBindingOrValue }
    HoverHandler { id: hover; parent: effect.hitTarget; blocking: false }
    PointHandler {
        parent: effect.hitTarget
        acceptedButtons: Qt.LeftButton
        onActiveChanged: {
            if (active) { rebound.stop(); effect.bounce = 0.86; }
            else { rebound.restart(); flash.restart(); dispersal.restart(); }
        }
    }
    SequentialAnimation {
        id: rebound
        NumberAnimation { target: effect; property: "bounce"; to: 1.12; duration: 160; easing.type: Easing.OutCubic }
        NumberAnimation { target: effect; property: "bounce"; to: 1; duration: 300; easing.type: Easing.OutBack }
    }
    SequentialAnimation {
        id: dispersal
        NumberAnimation { target: effect; property: "burst"; to: 1; duration: 170; easing.type: Easing.OutCubic }
        NumberAnimation { target: effect; property: "burst"; to: 0; duration: 600; easing.type: Easing.InOutCubic }
    }
    NumberAnimation { id: flash; target: effect; property: "pulse"; from: 0; to: 1; duration: 750; easing.type: Easing.OutCubic }
    Item {
        id: visual
        parent: effect.hitTarget
        anchors.fill: parent
        z: 20
        visible: effect.originalIcon !== null
        Item {
            id: emblem
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.82
            height: width
            scale: effect.bounce
            Rectangle {
                anchors.centerIn: parent
                width: parent.width * (0.55 + effect.pulse * 0.65); height: width; radius: width/2
                color: "transparent"; border.width: 1.5; border.color: "#a6faff"
                opacity: (1-effect.pulse)*0.85
            }
            Shape {
                width: 100; height: 100
                transform: Scale { xScale: emblem.width/100; yScale: emblem.height/100 }
                opacity: effect.assembly * (1-effect.burst)
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeWidth: 2.0; strokeColor: "#8cefff"
                    joinStyle: ShapePath.RoundJoin
                    fillColor: "#183bc6db"
                    startX: 57; startY: 7
                    PathLine { x: 67; y: 10 }
                    PathLine { x: 73; y: 18 }
                    PathLine { x: 75; y: 23 }
                    PathLine { x: 88; y: 29 }
                    PathLine { x: 72; y: 31 }
                    PathLine { x: 63; y: 36 }
                    PathLine { x: 57; y: 42 }
                    PathLine { x: 67; y: 54 }
                    PathLine { x: 73; y: 72 }
                    PathLine { x: 72; y: 84 }
                    PathLine { x: 79; y: 88 }
                    PathLine { x: 82; y: 94 }
                    PathLine { x: 66; y: 90 }
                    PathLine { x: 55; y: 96 }
                    PathLine { x: 48; y: 93 }
                    PathLine { x: 58; y: 83 }
                    PathLine { x: 61; y: 68 }
                    PathLine { x: 58; y: 55 }
                    PathLine { x: 51; y: 45 }
                    PathLine { x: 48; y: 63 }
                    PathLine { x: 40; y: 78 }
                    PathLine { x: 28; y: 88 }
                    PathLine { x: 11; y: 94 }
                    PathLine { x: 23; y: 75 }
                    PathLine { x: 33; y: 54 }
                    PathLine { x: 40; y: 35 }
                    PathLine { x: 43; y: 20 }
                    PathLine { x: 48; y: 12 }
                    PathLine { x: 57; y: 7 }
                }
                ShapePath {
                    strokeWidth: 1.7; strokeColor: "#bba5ff"; fillColor: "transparent"
                    startX: 22; startY: 84
                    PathCubic { x: 47; y: 42; control1X: 39; control1Y: 71; control2X: 43; control2Y: 57 }
                    PathLine { x: 52; y: 29 }
                    PathLine { x: 62; y: 25 }
                }
                ShapePath {
                    strokeWidth: -1; fillColor: "#ddffff"
                    startX: 61; startY: 18
                    PathLine { x: 70; y: 23 }
                    PathLine { x: 65; y: 25 }
                    PathLine { x: 61; y: 18 }
                }
            }
            Repeater {
                model: 32
                Item {
                    id: particle
                    required property int index
                    property real a: index * Math.PI * 2 / 32
                    property real orbit: a + effect.phase * (index % 2 ? 1 : -1)
                    property real radius: emblem.width * (0.27 + 0.13*Math.sin(a*3 + effect.phase*2))
                    property real sx: (effect.outline[index][0]/100-0.5)*emblem.width
                    property real sy: (effect.outline[index][1]/100-0.5)*emblem.height
                    property real mix: effect.assembly*(1-effect.burst*0.8)
                    x: emblem.width/2 + (1-mix)*Math.cos(orbit)*radius + mix*sx
                    y: emblem.height/2 + (1-mix)*Math.sin(orbit)*radius + mix*sy
                    property color tint: index%3 === 0 ? "#c8aaff" : (index%3 === 1 ? "#70ebff" : "#d2fff4")
                    Rectangle {
                        anchors.centerIn: parent
                        width: 6; height: width; radius: width/2
                        color: particle.tint; opacity: 0.10
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: particle.index%4 === 0 ? 2.5 : 1.6; height: width; radius: width/2
                        color: particle.tint
                        opacity: 0.65 + 0.35*Math.sin(particle.a*2 + effect.phase*3)*Math.sin(particle.a*2 + effect.phase*3)
                    }
                }
            }
        }
    }
}
