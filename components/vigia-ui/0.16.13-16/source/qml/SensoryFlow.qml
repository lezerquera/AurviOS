import QtQuick
Item {
 id: flow
 required property real sx
 required property real sy
 required property real ex
 required property real ey
 required property real coreX
 required property real coreY
 required property real coreRadius
 property real outwardAngle: 0
 property real level: -1
 property real phase: 0
 property real bend: 20
 property real slender: 1
 property color tint: "#4dd8ff"
 property real attention: 0
 readonly property real span: Math.hypot(ex-sx,ey-sy)
 readonly property real angle: Math.atan2(ey-sy,ex-sx)
 readonly property real startSlope: {
  let delta=outwardAngle*Math.PI/180-angle
  return Math.max(-1.5,Math.min(1.5,Math.sin(delta)/Math.max(.15,Math.cos(delta))))
 }
 width: span+32
 height: Math.max(100,Math.abs(bend)*2+Math.abs(startSlope)*span*.30+146)
 x:(sx+ex-width)/2; y:(sy+ey-height)/2
 rotation: angle*180/Math.PI
 ShaderEffect {
  anchors.fill:parent
  property vector2d dimensions: Qt.vector2d(width,height)
  property real phase: flow.phase
  property real level: flow.level
  property real bend: flow.bend
  property real slender: flow.slender
  property color tint: flow.tint
  property real attention: flow.attention
  property real startSlope: flow.startSlope
  property vector2d coreLocal: Qt.vector2d(16+(flow.coreX-flow.sx)*Math.cos(flow.angle)+(flow.coreY-flow.sy)*Math.sin(flow.angle),height/2-(flow.coreX-flow.sx)*Math.sin(flow.angle)+(flow.coreY-flow.sy)*Math.cos(flow.angle))
  property real coreRadius: flow.coreRadius
  fragmentShader:"qrc:/shaders/sensoryflow.frag.qsb"
 }
}
