import QtQuick
import QtQuick.Shapes
Item {
 id: card
 property string title: "CPU"
 property string glyph: "cpu"
 property string detail: qsTr("Unavailable")
 property string temperature: ""
 property real value: -1
 property color accent: "#40ffa6"
 property var curve: []
 Glass { anchors.fill:parent; tint:card.accent; corner:24 }
 Row { anchors.horizontalCenter:parent.horizontalCenter; y:13; spacing:9
  Glyph {name:card.glyph; width:29;height:29}
  Label {text:card.title;font.pixelSize:22;font.weight:Font.DemiBold;height:29}
 }
 Item { id:ring; width:118;height:118;anchors.horizontalCenter:parent.horizontalCenter;y:49
  Shape {anchors.fill:parent; preferredRendererType: Shape.CurveRenderer
   ShapePath {strokeColor:Qt.rgba(card.accent.r,card.accent.g,card.accent.b,.29);strokeWidth:13;fillColor:"transparent";PathAngleArc {centerX:59;centerY:59;radiusX:52;radiusY:52;startAngle:-90;sweepAngle:360}}
   ShapePath {strokeColor:Qt.rgba(card.accent.r,card.accent.g,card.accent.b,.07);strokeWidth:17;capStyle:ShapePath.RoundCap;fillColor:"transparent";PathAngleArc {centerX:59;centerY:59;radiusX:52;radiusY:52;startAngle:-90;sweepAngle:Math.max(0,card.value)*3.6}}
   ShapePath {strokeColor:card.accent;strokeWidth:13;capStyle:ShapePath.RoundCap;fillColor:"transparent";PathAngleArc {centerX:59;centerY:59;radiusX:52;radiusY:52;startAngle:-90;sweepAngle:Math.max(0,card.value)*3.6}}
  }
  Rectangle {visible:card.value>0;width:12;height:12;radius:6;color:Qt.lighter(card.accent,1.45);x:59+52*Math.cos((-90+card.value*3.6)*Math.PI/180)-6;y:59+52*Math.sin((-90+card.value*3.6)*Math.PI/180)-6}
  Label {anchors.centerIn:parent;text:card.value<0?"—":Math.round(card.value)+"%";font.pixelSize:28;font.weight:Font.DemiBold}
 }
 Label {anchors.horizontalCenter:parent.horizontalCenter;y:172;width:parent.width-10;horizontalAlignment:Text.AlignHCenter;elide:Text.ElideRight;text:card.detail;font.pixelSize:16}
 Row {anchors.horizontalCenter:parent.horizontalCenter;y:196;spacing:6;visible:card.temperature!==""
  Glyph {name:"temp";ink:card.accent;width:20;height:20}
  Label {text:card.temperature;font.pixelSize:16;height:20}
 }
 Graph {x:5;y:parent.height-47;width:parent.width-10;height:40;values:card.curve;ink:card.accent;fillOpacity:.25;lineWidth:1.4}
}
