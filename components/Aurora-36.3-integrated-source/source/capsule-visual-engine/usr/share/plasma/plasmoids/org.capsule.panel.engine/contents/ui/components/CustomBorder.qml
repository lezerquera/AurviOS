pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Effects
import org.kde.kirigami as Kirigami
import "../code/enum.js" as Enum

Rectangle {
    id: root
    anchors.fill: parent
    color: "transparent"
    property bool panelTouchingTop: false
    property bool panelTouchingBottom: false
    property bool panelTouchingLeft: false
    property bool panelTouchingRight: false
    // when true, hide the border touching the screen edge
    property bool flattenPanelBordersOnEdge: false
    property var cfgBorder
    Kirigami.Theme.colorSet: Kirigami.Theme[cfgBorder.color.systemColorSet]
    property color borderColor
    property var corners: {
        "topLeftRadius": 0,
        "topRightRadius": 0,
        "bottomLeftRadius": 0,
        "bottomRightRadius": 0
    }
    property bool horizontal: false
    property int unifyBgType: Enum.IslandSectionType.Default
    readonly property bool studioPrecisionWidth: root.cfgBorder?.studioPrecisionWidth === true
    // Preserve the native path until Studio explicitly requests a width.
    // The same inset circular path renders the full requested 0–2 px range,
    // without the native secondary/duplicate stroke or a mode switch at 1 px.
    Canvas {
        id: studioPrecisionContour
        anchors.fill: parent
        visible: root.studioPrecisionWidth
        antialiasing: true
        readonly property real deviceRatio: Math.max(1, Screen.devicePixelRatio)
        onDeviceRatioChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onAvailableChanged: if (available && visible) requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
            target: root
            function onCfgBorderChanged(){ studioPrecisionContour.requestPaint() }
            function onBorderColorChanged(){ studioPrecisionContour.requestPaint() }
            function onCornersChanged(){ studioPrecisionContour.requestPaint() }
            function onHorizontalChanged(){ studioPrecisionContour.requestPaint() }
            function onUnifyBgTypeChanged(){ studioPrecisionContour.requestPaint() }
            function onFlattenPanelBordersOnEdgeChanged(){ studioPrecisionContour.requestPaint() }
            function onPanelTouchingTopChanged(){ studioPrecisionContour.requestPaint() }
            function onPanelTouchingBottomChanged(){ studioPrecisionContour.requestPaint() }
            function onPanelTouchingLeftChanged(){ studioPrecisionContour.requestPaint() }
            function onPanelTouchingRightChanged(){ studioPrecisionContour.requestPaint() }
        }
        onPaint: {
            const c=getContext("2d"), w=width, h=height;
            c.clearRect(0,0,w,h);
            const lw=Number(root.cfgBorder.width);
            if(!visible || !Number.isFinite(lw) || lw<=0 || lw>2 || w<=lw || h<=lw)return;
            // At less than one physical pixel, rasterizers can quantize the straight
            // segments differently from curved segments. Draw a one-device-pixel
            // footprint and scale its alpha by coverage instead, retaining the
            // requested optical thickness at each screen DPR.
            const drawnWidth=Math.max(lw,1/deviceRatio);
            const coverage=lw/drawnWidth;
            const d=drawnWidth/2, x0=d,y0=d,x1=w-d,y1=h-d;
            const rmax=Math.min(x1-x0,y1-y0)/2;
            const radius=v=>Math.min(rmax,Math.max(0,Number(v)-d));
            const tl=radius(root.corners.topLeftRadius), tr=radius(root.corners.topRightRadius);
            const bl=radius(root.corners.bottomLeftRadius), br=radius(root.corners.bottomRightRadius);
            c.globalAlpha=coverage;
            c.beginPath();
            c.moveTo(x0+tl,y0);
            c.lineTo(x1-tr,y0); if(tr>0)c.arc(x1-tr,y0+tr,tr,-Math.PI/2,0,false);
            c.lineTo(x1,y1-br); if(br>0)c.arc(x1-br,y1-br,br,0,Math.PI/2,false);
            c.lineTo(x0+bl,y1); if(bl>0)c.arc(x0+bl,y1-bl,bl,Math.PI/2,Math.PI,false);
            c.lineTo(x0,y0+tl); if(tl>0)c.arc(x0+tl,y0+tl,tl,Math.PI,3*Math.PI/2,false);
            c.closePath();
            c.strokeStyle=root.borderColor;
            c.lineWidth=drawnWidth;
            c.lineJoin="miter";
            c.stroke();
            // Interior seams of a joined widget and screen-touching flat edges
            // must stay absent, including their fractional-pixel antialias samples.
            const start=root.unifyBgType===Enum.IslandSectionType.Start;
            const end=root.unifyBgType===Enum.IslandSectionType.End;
            const middle=root.unifyBgType===Enum.IslandSectionType.Middle;
            const pad=Math.min(Math.ceil(drawnWidth+1),Math.min(w,h)/2);
            const flatten=root.flattenPanelBordersOnEdge;
            const left=(root.horizontal && (end||middle)) || (flatten && root.panelTouchingLeft);
            const right=(root.horizontal && (start||middle)) || (flatten && root.panelTouchingRight);
            const top=(!root.horizontal && (end||middle)) || (flatten && root.panelTouchingTop);
            const bottom=(!root.horizontal && (start||middle)) || (flatten && root.panelTouchingBottom);
            if(left)c.clearRect(0,pad,pad,h-2*pad);
            if(right)c.clearRect(w-pad,pad,pad,h-2*pad);
            if(top)c.clearRect(pad,0,w-2*pad,pad);
            if(bottom)c.clearRect(pad,h-pad,w-2*pad,pad);
        }
    }

    Rectangle {
        id: customBorderTop
        width: parent.width
        visible: root.cfgBorder.customSides && root.cfgBorder.custom.widths.top
        height: root.cfgBorder.custom.widths.top
        color: root.borderColor
        anchors.top: parent.top
        antialiasing: true
    }
    Rectangle {
        id: customBorderBottom
        width: parent.width
        visible: root.cfgBorder.customSides && root.cfgBorder.custom.widths.bottom
        height: root.cfgBorder.custom.widths.bottom
        color: root.borderColor
        anchors.bottom: parent.bottom
        antialiasing: true
    }

    Rectangle {
        id: customBorderLeft
        height: parent.height
        visible: root.cfgBorder.customSides && root.cfgBorder.custom.widths.left
        width: root.cfgBorder.custom.widths.left
        color: root.borderColor
        anchors.left: parent.left
        antialiasing: true
    }
    Rectangle {
        id: customBorderRight
        height: parent.height
        visible: root.cfgBorder.customSides && root.cfgBorder.custom.widths.right
        width: root.cfgBorder.custom.widths.right
        color: root.borderColor
        anchors.right: parent.right
        antialiasing: true
    }

    Rectangle {
        id: normalBorder
        anchors.fill: parent
        color: "transparent"
        // the mask source needs to be hidden by default
        visible: false
        border {
            color: root.borderColor
            width: !root.cfgBorder.customSides ? root.cfgBorder.width || -1 : 0
            pixelAligned: false
        }
        topLeftRadius: root.corners.topLeftRadius
        topRightRadius: root.corners.topRightRadius
        bottomLeftRadius: root.corners.bottomLeftRadius
        bottomRightRadius: root.corners.bottomRightRadius
        antialiasing: true
    }

    // Mask to hide one (start/end) or two (middle) borders between widgets inside an island
    MultiEffect {
        visible: !root.studioPrecisionWidth
        source: normalBorder
        anchors.fill: normalBorder
        maskEnabled: true
        maskSource: islandBorderMask
        maskInverted: true
    }
    Item {
        id: islandBorderMask
        layer.enabled: true
        visible: false
        width: root.width
        height: root.height
        // island widget mask right/bottom
        Rectangle {
            id: rect1
            width: root.horizontal ? root.cfgBorder.width : root.width - (root.cfgBorder.width * 2)
            height: root.horizontal ? root.height - (root.cfgBorder.width * 2) : root.cfgBorder.width
            color: (root.unifyBgType === Enum.IslandSectionType.Start || root.unifyBgType === Enum.IslandSectionType.Middle) ? "black" : "transparent"
            anchors.right: root.horizontal ? parent.right : undefined
            anchors.bottom: !root.horizontal ? parent.bottom : undefined
            antialiasing: true
            x: root.horizontal ? 0 : root.cfgBorder.width
            y: root.horizontal ? root.cfgBorder.width : 0
        }
        // island widget mask left/top
        Rectangle {
            id: rect2
            width: root.horizontal ? root.cfgBorder.width : root.width - (root.cfgBorder.width * 2)
            height: root.horizontal ? root.height - (root.cfgBorder.width * 2) : root.cfgBorder.width
            color: (root.unifyBgType === Enum.IslandSectionType.Middle || root.unifyBgType === Enum.IslandSectionType.End) ? "black" : "transparent"
            anchors.left: root.horizontal ? parent.left : undefined
            anchors.top: !root.horizontal ? parent.top : undefined
            antialiasing: true
            x: root.horizontal ? 0 : root.cfgBorder.width
            y: root.horizontal ? root.cfgBorder.width : 0
        }
        // mask the border touching the screen edge
        Rectangle {
            id: edgeMaskTop
            width: parent.width - (root.cfgBorder.width * 2)
            height: root.cfgBorder.width
            anchors.top: parent.top
            color: (root.flattenPanelBordersOnEdge && root.panelTouchingTop) ? "black" : "transparent"
            antialiasing: true
            anchors.horizontalCenter: parent.horizontalCenter
        }
        Rectangle {
            id: edgeMaskBottom
            width: parent.width - (root.cfgBorder.width * 2)
            height: root.cfgBorder.width
            anchors.bottom: parent.bottom
            color: (root.flattenPanelBordersOnEdge && root.panelTouchingBottom) ? "black" : "transparent"
            antialiasing: true
            anchors.horizontalCenter: parent.horizontalCenter
        }
        Rectangle {
            id: edgeMaskLeft
            width: root.cfgBorder.width
            height: parent.height - (root.cfgBorder.width * 2)
            anchors.left: parent.left
            color: (root.flattenPanelBordersOnEdge && root.panelTouchingLeft) ? "black" : "transparent"
            antialiasing: true
            anchors.verticalCenter: parent.verticalCenter
        }
        Rectangle {
            id: edgeMaskRight
            width: root.cfgBorder.width
            height: parent.height - (root.cfgBorder.width * 2)
            anchors.right: parent.right
            color: (root.flattenPanelBordersOnEdge && root.panelTouchingRight) ? "black" : "transparent"
            antialiasing: true
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
