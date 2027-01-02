import QtQuick
import Qt5Compat.GraphicalEffects

Item {
    id: auroraClip
    property real topLeftRadius: 12
    property real topRightRadius: 12
    property real bottomLeftRadius: 12
    property real bottomRightRadius: 12
    property Item pointerTarget: parent
    property real decorSpeed: 1
    property bool decorPaused: false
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
    property real previousDecorSpeed: 1
    onDecorSpeedChanged: { auroraShader.phaseOffset += auroraShader.studioClock*(previousDecorSpeed-decorSpeed); previousDecorSpeed=decorSpeed }
    ShaderEffect {
        id: auroraShader
        anchors.fill: parent
        property real pointerX: hover.point.position.x / Math.max(1, auroraClip.pointerTarget.width)
        property real pointerY: hover.point.position.y / Math.max(1, auroraClip.pointerTarget.height)
        property vector2d pointer: Qt.vector2d(pointerX, pointerY)
        property real influence: hover.hovered ? 1 : 0
        property real aspect: width / Math.max(1, height)
        Behavior on influence { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
        Behavior on pointerX { NumberAnimation { duration: 100 } }
        Behavior on pointerY { NumberAnimation { duration: 100 } }
        property real studioClock: 0
        property real phaseOffset: 0
        property real phase: studioClock*auroraClip.decorSpeed+phaseOffset
        property real seed: Math.random() * 100
        fragmentShader: Qt.resolvedUrl("aurora.frag.qsb")
        NumberAnimation on studioClock {
            from: 0
            to: 6283.1853
            duration: 2094395
            loops: Animation.Infinite
            paused: !auroraClip.visible || auroraClip.decorPaused
        }
    }
}
