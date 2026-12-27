import QtQuick
import QtQuick.Controls as C
import QtQuick.Shapes
Item {
 id: node
 required property string name
 required property string glyph
 required property color ink
 required property string primary
 required property string secondary
 property string tertiary: ""
 property string outputSide: "east"
 property real fraction: -1
 property var samples: []
 property bool hasData: false
 property bool signalAvailable: hasData
 readonly property real connectorX: outputSide==="east" ? node.width : outputSide==="west" ? 0 : node.width/2
 readonly property real connectorY: outputSide==="north" ? 0 : node.height/2
 signal activated()
 width:286;height:108
 Rectangle {anchors.fill:parent;anchors.margins:-1;x:0;y:8;radius:height/2;color:Qt.rgba(0,0,0,.16)}
 Rectangle {anchors.fill:parent;radius:height/2;color:Qt.rgba(node.ink.r,node.ink.g,node.ink.b,.028);border.color:Qt.rgba(node.ink.r,node.ink.g,node.ink.b,.21);border.width:1}
 Glass {anchors.fill:parent;tint:node.ink;corner:node.height/2;strength:1}
 Rectangle {x:9;y:10;width:88;height:88;radius:44;z:1;color:"#bd111923";border.color:Qt.rgba(node.ink.r,node.ink.g,node.ink.b,.28)
  Shape {anchors.fill:parent;preferredRendererType:Shape.CurveRenderer;visible:node.fraction>=0
   ShapePath {strokeWidth:5;strokeColor:Qt.rgba(node.ink.r,node.ink.g,node.ink.b,.15);fillColor:"transparent";PathAngleArc {centerX:44;centerY:44;radiusX:39;radiusY:39;startAngle:-90;sweepAngle:360}}
   ShapePath {strokeWidth:5;strokeColor:node.ink;capStyle:ShapePath.RoundCap;fillColor:"transparent";PathAngleArc {centerX:44;centerY:44;radiusX:39;radiusY:39;startAngle:-90;sweepAngle:Math.max(0,Math.min(1,node.fraction))*360}}
  }
  Glyph {anchors.centerIn:parent;width:42;height:42;name:node.glyph;ink:node.hasData?node.ink:"#8492a4";weight:1.5}
 }
 // Keep text and history inside the curved right edge of the capsule.
 readonly property real contentX: 108
 readonly property real safeWidth: width-contentX-32
 Label {z:1;x:node.contentX;y:13;width:node.safeWidth;height:21;text:node.name;color:"#edf3fa";font.pixelSize:17;font.weight:Font.DemiBold;elide:Text.ElideRight;textFormat:Text.PlainText}
 Label {z:1;x:node.contentX;y:35;width:node.width-node.contentX-20;height:31;text:node.primary;font.pixelSize:node.primary.length>12?21:26;font.weight:Font.DemiBold;elide:Text.ElideRight;color:node.hasData?"#f7faff":"#b1bdcd";textFormat:Text.PlainText}
 Label {z:1;x:node.contentX;y:66;width:node.safeWidth;height:19;text:node.secondary;font.pixelSize:14;color:"#d1deed";elide:Text.ElideRight;textFormat:Text.PlainText}
 Label {z:1;x:node.contentX;y:85;width:node.width-node.contentX-43;height:17;text:node.tertiary;font.pixelSize:13;color:"#c0cfe0";elide:Text.ElideRight;textFormat:Text.PlainText;visible:node.tertiary!==""}
 Graph {z:1;visible:node.samples.length>1&&node.tertiary==="";x:node.contentX;y:88;width:node.width-node.contentX-45;height:10;clip:true;values:node.samples;ink:node.ink;lineWidth:1.4;fillOpacity:.13}

 // The contact is part of the glass edge, not a free-standing dot.
 // connectorX/Y are the exact same coordinates consumed by SensoryFlow.
 Item {
  id: socket
  z: 2
  x: node.connectorX-14; y: node.connectorY-14
  width: 28; height: 28
  readonly property color contactInk: node.signalAvailable ? node.ink : "#748094"
  Rectangle { // recessed neck: extends INTO the capsule
   x: node.outputSide==="east" ? 2 : node.outputSide==="west" ? 14 : 10
   y: node.outputSide==="north" ? 14 : 10
   width: node.outputSide==="north" ? 8 : 12
   height: node.outputSide==="north" ? 12 : 8
   radius: 4; color: "#17232c"; border.color: socket.contactInk; border.width: 1
  }
  Rectangle {x:3;y:3;width:22;height:22;radius:11;color:Qt.rgba(socket.contactInk.r,socket.contactInk.g,socket.contactInk.b,.09)}
  Rectangle {x:6;y:6;width:16;height:16;radius:8;color:"#111923";border.width:1.4;border.color:socket.contactInk}
  Rectangle {x:10.5;y:10.5;width:7;height:7;radius:3.5;color:socket.contactInk;opacity:node.signalAvailable?.95:.5}
 }
 MouseArea {id:hit;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:node.activated()}
 C.ToolTip.visible:hit.containsMouse
 C.ToolTip.delay:650
 C.ToolTip.text:node.name+" · "+node.primary+"\n"+node.secondary+(node.tertiary?"\n"+node.tertiary:"")+qsTr("\nOpen detailed information")
}
