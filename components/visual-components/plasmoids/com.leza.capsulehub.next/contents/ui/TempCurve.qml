import QtQuick 2.15
import QtQuick.Shapes

// Curva de temperatura (24h): línea suave + relleno translúcido + punto "ahora"
// y etiquetas de máxima/mínima. Solo se redibuja cuando cambian los datos o el tamaño.
Item {
    id: root
    property var temps: []
    property color lineColor: "#FFD966"
    property int nowIndex: 0

    function rebuild() {
        linePath.path = [];
        fillPath.path = [];
        nowDot.visible = false;
        maxLabel.visible = false;
        minLabel.visible = false;
        if (!temps || temps.length < 2 || width <= 0 || height <= 0) return;
        var mn = Math.min.apply(null, temps);
        var mx = Math.max.apply(null, temps);
        if (mx - mn < 1) mx = mn + 1;
        var n = temps.length;
        var padL = 6, padR = 6, padT = 14, padB = 8;
        var px = function(i) { return padL + i * (width - padL - padR) / (n - 1); };
        var py = function(t) { return padT + (1 - (t - mn) / (mx - mn)) * (height - padT - padB); };
        var pts = [];
        for (var i = 0; i < n; i++) pts.push(Qt.point(px(i), py(temps[i])));
        linePath.path = pts;
        fillPath.path = pts.concat([Qt.point(width - padR, height), Qt.point(padL, height)]);
        var iMax = temps.indexOf(mx), iMin = temps.indexOf(mn);
        maxLabel.text = Math.round(mx) + "°";
        maxLabel.x = Math.max(0, Math.min(width - maxLabel.width, px(iMax) - maxLabel.width / 2));
        maxLabel.y = py(mx) - 13;
        maxLabel.visible = true;
        minLabel.text = Math.round(mn) + "°";
        minLabel.x = Math.max(0, Math.min(width - minLabel.width, px(iMin) - minLabel.width / 2));
        minLabel.y = py(mn) + 3;
        minLabel.visible = true;
        var ni = Math.max(0, Math.min(n - 1, nowIndex));
        nowDot.cx = px(ni);
        nowDot.cy = py(temps[ni]);
        nowDot.visible = true;
    }
    onTempsChanged: rebuild()
    onWidthChanged: rebuild()
    onHeightChanged: rebuild()
    Component.onCompleted: rebuild()

    Shape {
        anchors.fill: parent
        ShapePath {
            strokeColor: "transparent"
            fillColor: Qt.rgba(root.lineColor.r, root.lineColor.g, root.lineColor.b, 0.14)
            PathPolyline { id: fillPath }
        }
        ShapePath {
            strokeColor: root.lineColor
            strokeWidth: 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { id: linePath }
        }
    }
    Rectangle {
        id: nowDot
        property real cx: 0
        property real cy: 0
        visible: false
        width: 7; height: 7; radius: 3.5
        x: cx - 3.5; y: cy - 3.5
        color: "#EFFAFF"
        border.color: root.lineColor
        border.width: 2
    }
    Text {
        id: maxLabel
        visible: false
        font.pixelSize: 9
        font.bold: true
        color: root.lineColor
    }
    Text {
        id: minLabel
        visible: false
        font.pixelSize: 9
        color: "#9FAFC9"
    }
}
