import QtQuick
import QtQuick.Shapes
Item {
 id: graph
 property var values: []
 property color ink: "#40ffa6"
 property real lineWidth: 2
 property real fillOpacity: .27
 function path(area) {
   if (!values || values.length < 2) return "M0 0"
   let dx=width/(values.length-1), y=(v)=>height*(1-v/100), s="", first=-1, last=-1;
   for(let i=0;i<values.length;i++) {
     if(typeof values[i] !== "number" || values[i]<0 || values[i]>100) {
       if(area && first>=0) s+=" L"+(last*dx)+" "+height+" L"+(first*dx)+" "+height+" Z ";
       first=-1; last=-1; continue;
     }
     let x=i*dx, b=y(values[i]);
     if(first<0) {first=i;s+=" M"+x+" "+b;} else {let a=y(values[last]);s+=" C"+(x-dx*.52)+" "+a+" "+(x-dx*.48)+" "+b+" "+x+" "+b;}
     last=i;
   }
   if(area && first>=0) s+=" L"+(last*dx)+" "+height+" L"+(first*dx)+" "+height+" Z";
   return s || "M0 0";
 }
 Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
  ShapePath { strokeWidth: -1; fillGradient: LinearGradient { x1:0; y1:0; x2:0; y2:graph.height; GradientStop {position:0;color:Qt.rgba(graph.ink.r,graph.ink.g,graph.ink.b,graph.fillOpacity)} GradientStop {position:1;color:Qt.rgba(graph.ink.r,graph.ink.g,graph.ink.b,.08)} } PathSvg {path:graph.path(true)} }
  ShapePath { strokeColor: Qt.rgba(graph.ink.r,graph.ink.g,graph.ink.b,.065); strokeWidth: 5; fillColor:"transparent"; PathSvg {path:graph.path(false)} }
  ShapePath { strokeColor: graph.ink; strokeWidth: graph.lineWidth; fillColor:"transparent"; PathSvg {path:graph.path(false)} }
 }
}
