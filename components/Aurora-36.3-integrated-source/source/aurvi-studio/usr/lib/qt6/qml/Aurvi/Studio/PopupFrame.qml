// SPDX-License-Identifier: GPL-3.0-or-later
// AurviOS structural frame, independent of hover/selection and animation.
// One continuous optical contour, fractional DPR coverage as in Studio's CustomBorder.
import QtQuick
import QtQuick.Window
Item {
    id: frame
    property var style
    property bool fillSurface: true
    property color fillColor: "#101b29"
    readonly property real corner: Math.max(0, Math.min(style ? style.corner : 16, width/2, height/2))
    Rectangle {
        anchors.fill: parent
        radius: frame.corner
        color: frame.fillColor
        visible: frame.fillSurface
        antialiasing: true
    }
    Canvas {
        id: outline
        anchors.fill: parent
        antialiasing: true
        readonly property real deviceRatio: Math.max(1, Screen.devicePixelRatio)
        readonly property real requestedWidth: frame.style ? frame.style.edgeWidth : 1.5
        readonly property real strength: frame.style ? frame.style.edgeStrength : 1
        readonly property color edgeColor: frame.style ? frame.style.edgeColor : "#dceef7"
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onAvailableChanged: if (available) requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onDeviceRatioChanged: requestPaint()
        onRequestedWidthChanged: requestPaint()
        onStrengthChanged: requestPaint()
        onEdgeColorChanged: requestPaint()
        Connections { target: frame; function onCornerChanged() { outline.requestPaint() } }
        Component.onCompleted: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0,0,width,height)
            const lw = requestedWidth
            if (!Number.isFinite(lw) || lw <= 0 || strength <= 0 || width <= lw || height <= lw) return
            const drawn = Math.max(lw, 1/deviceRatio)
            const inset = drawn/2, right = width-inset, bottom = height-inset
            const r = Math.max(0, Math.min(frame.corner-inset, width/2-inset, height/2-inset))
            ctx.save()
            ctx.globalAlpha = strength * lw/drawn
            ctx.strokeStyle = edgeColor
            ctx.lineWidth = drawn
            ctx.beginPath()
            if (r <= 0) ctx.rect(inset,inset,right-inset,bottom-inset)
            else {
                ctx.moveTo(inset+r,inset)
                ctx.arcTo(right,inset,right,bottom,r)
                ctx.arcTo(right,bottom,inset,bottom,r)
                ctx.arcTo(inset,bottom,inset,inset,r)
                ctx.arcTo(inset,inset,right,inset,r)
                ctx.closePath()
            }
            ctx.stroke()
            ctx.restore()
        }
    }
}
