import QtQuick
import QtQuick.Shapes
Item {
 id: glyph
 property string name: "pulse"
 property color ink: "#eff6ff"
 property real weight: 1.8
 implicitWidth: 28; implicitHeight: 28
 readonly property var paths: ({
 "home":"M3 11 L12 3 L21 11 M5 10 V21 H10 V14 H14 V21 H19 V10",
 "pulse":"M1 12 H6 L9 4 L13 20 L16 10 L19 13 H23",
 "cpu":"M6 6 H18 V18 H6 Z M9 9 H15 V15 H9 Z M8 2 V6 M12 2 V6 M16 2 V6 M8 18 V22 M12 18 V22 M16 18 V22 M2 8 H6 M2 12 H6 M2 16 H6 M18 8 H22 M18 12 H22 M18 16 H22",
 "gpu":"M2 5 H22 V18 H2 Z M5 18 V22 M19 18 V22 M5 8 A3 3 0 1 0 11 8 A3 3 0 1 0 5 8 M14 8 A3 3 0 1 0 20 8 A3 3 0 1 0 14 8",
 "ram":"M2 6 H22 V18 H2 Z M6 10 H10 V14 H6 Z M14 10 H18 V14 H14 Z",
 "disk":"M5 3 H19 L22 15 V21 H2 V15 Z M2 15 H22 M16 18 H19",
 "list":"M7 5 H22 M7 12 H22 M7 19 H22 M2 5 H3 M2 12 H3 M2 19 H3",
 "wifi":"M2 8 Q12 -1 22 8 M5 12 Q12 5 19 12 M8 16 Q12 12 16 16 M12 20 H12.1",
 "temp":"M9 14 V5 A3 3 0 0 1 15 5 V14 A5 5 0 1 1 9 14 M12 7 V18",
 "history":"M3 21 H22 M5 18 V13 M10 18 V9 M15 18 V5 M20 18 V2",
 "shield":"M12 2 Q17 6 22 6 V12 Q21 19 12 23 Q3 19 2 12 V6 Q7 6 12 2 Z M7 12 L11 16 L17 9",
 "star":"M12 1 Q13 10 23 12 Q13 13 12 23 Q10 13 1 12 Q10 10 12 1 Z",
 "bell":"M5 17 H19 L17 13 V8 Q17 3 12 3 Q7 3 7 8 V13 Z M10 20 Q12 23 14 20",
 "gear":"M12 2 L15 3 L16 6 L20 6 L22 10 L19 12 L21 16 L18 20 L15 19 L12 22 L8 20 L8 17 L4 17 L2 12 L5 10 L4 6 L8 3 Z M8 12 A4 4 0 1 0 16 12 A4 4 0 1 0 8 12",
 "speed":"M3 19 A9 9 0 1 1 21 19 M12 16 L17 9",
 "capsule":"M5 19 Q1 15 5 10 L11 4 Q16 0 20 5 Q24 10 19 15 L13 21 Q9 25 5 19 Z M8 7 L17 16",
 "arrow":"M8 4 L16 12 L8 20"
 })
 Shape { preferredRendererType: Shape.CurveRenderer; width:24; height:24; scale: Math.min(glyph.width,glyph.height)/24; anchors.centerIn: parent
  ShapePath { strokeColor: glyph.ink; strokeWidth:glyph.weight; fillColor:"transparent"; capStyle:ShapePath.RoundCap; joinStyle:ShapePath.RoundJoin; PathSvg { path: glyph.paths[glyph.name] || glyph.paths.pulse } }
 }
}
