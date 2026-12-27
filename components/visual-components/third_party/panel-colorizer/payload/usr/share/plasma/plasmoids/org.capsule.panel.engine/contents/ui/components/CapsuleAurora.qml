import QtQuick
import Qt5Compat.GraphicalEffects

Item {
    id: auroraClip
    property real topLeftRadius: 12
    property real topRightRadius: 12
    property real bottomLeftRadius: 12
    property real bottomRightRadius: 12
    property Item pointerTarget: parent
    HoverHandler {
        id: hover
        parent: auroraClip.pointerTarget
        blocking: false
    }
    clip: true
    layer.enabled: true
    layer.effect: OpacityMask {
        maskSource: Rectangle {
            width: auroraClip.width
            height: auroraClip.height
            topLeftRadius: auroraClip.topLeftRadius
            topRightRadius: auroraClip.topRightRadius
            bottomLeftRadius: auroraClip.bottomLeftRadius
            bottomRightRadius: auroraClip.bottomRightRadius
            color: "white"
        }
    }
    ShaderEffect {
        anchors.fill: parent
        property real pointerX: hover.point.position.x / Math.max(1, auroraClip.pointerTarget.width)
        property real pointerY: hover.point.position.y / Math.max(1, auroraClip.pointerTarget.height)
        property vector2d pointer: Qt.vector2d(pointerX, pointerY)
        property real influence: hover.hovered ? 1 : 0
        property real aspect: width / Math.max(1, height)
        Behavior on influence { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
        Behavior on pointerX { NumberAnimation { duration: 100 } }
        Behavior on pointerY { NumberAnimation { duration: 100 } }
        property real phase: 0
        property real seed: Math.random() * 100
        fragmentShader: Qt.resolvedUrl("aurora.frag.qsb")
        NumberAnimation on phase {
            from: 0
            to: 6283.1853
            duration: 2094395
            loops: Animation.Infinite
            paused: !auroraClip.visible
        }
    }
}
