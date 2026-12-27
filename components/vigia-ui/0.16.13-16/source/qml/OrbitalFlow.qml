import QtQuick

ShaderEffect {
 id: flow
 required property real socketX
 required property real socketY
 required property real coreX
 required property real coreY
 required property bool upper
 property bool branch: false
 property real phase: 0
 property real level: -1
 property real formation: 0
 property color tint: "#4dd8ff"
 property color statusTint: "#40ffa6"
 property color joinedTint: "#6fdedd"
 property real attention: 0
 // Split a reference approach into a fixed part and a continuation, preserving
 // its tangent. The six branches meet the two continuations with that tangent.
 function point(x,y) {return Qt.vector2d(coreX+x,coreY+y)}
 function lerp(a,b,t) {return Qt.vector2d(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)}
 function extrap(a,b,k) {return Qt.vector2d(a.x+(a.x-b.x)*k,a.y+(a.y-b.y)*k)}
 function split(a,b,c,d,t) {
  const ab=lerp(a,b,t),bc=lerp(b,c,t),cd=lerp(c,d,t)
  const e=lerp(ab,bc,t),f=lerp(bc,cd,t),m=lerp(e,f,t)
  return [m,f,cd,d]
 }
 readonly property var intake: upper
  ? split(point(-147,-192),point(-147,-6),point(-112.2,52.6),point(-80,12),.27)
  : split(point(245,-192),point(245,-104),point(128.6,-60.2),point(83,-7),.49)
 // Each branch overlaps only the first short common segment. All six
 // branch weights fade under the two trunk weights, not across the arcs.
 readonly property var overlap: {
  const a=intake[0],b=intake[1],c=intake[2],d=intake[3],t=.11
  const ab=lerp(a,b,t),bc=lerp(b,c,t),cd=lerp(c,d,t)
  const e=lerp(ab,bc,t),f=lerp(bc,cd,t)
  return [a,ab,e,lerp(e,f,t)]
 }
 readonly property vector2d p0: branch?Qt.vector2d(socketX,socketY):intake[0]
 readonly property vector2d p1: branch?Qt.vector2d(socketX,socketY+(upper?58:55)):intake[1]
 readonly property vector2d p2: branch?extrap(intake[0],intake[1],.40):intake[2]
 readonly property vector2d p3: branch?overlap[0]:intake[3]
 readonly property vector2d p4: branch?overlap[1]:upper?point(-57,-17):point(59,21)
 readonly property vector2d p5: branch?overlap[2]:upper?point(-35,-49):point(32,46)
 readonly property vector2d p6: branch?overlap[3]:upper?point(-1,-48):point(1,47)
 readonly property vector2d p7: branch?p6:extrap(p6,p5,1)
 readonly property vector2d p8: branch?p6:upper?point(58,-39):point(-60,34)
 readonly property vector2d p9: branch?p6:upper?point(80,-21):point(-73,22)
 mesh: GridMesh {resolution:Qt.size(branch?64:96,1)}
 vertexShader:"qrc:/shaders/orbitalflow.vert.qsb"
 fragmentShader:"qrc:/shaders/orbitalflow.frag.qsb"
}
