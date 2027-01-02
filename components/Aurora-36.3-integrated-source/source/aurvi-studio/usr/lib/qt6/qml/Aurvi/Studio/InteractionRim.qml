import QtQuick
import QtQuick.Shapes
import Aurvi.Studio 1.0 as Studio
import "InteractionTokens.js" as T
Item {
    id:rim
    property var spec: ({})
    readonly property var effective:T.rimSpec(spec)
    readonly property var colors:effective.colors
    property real corner:17
    property bool active:false
    property bool suppressed:false
    property bool motionAllowed:false
    property bool pressed:false
    property real thickness:1.5
    // Same accredited 250/120 cadence, now cancellable at Instant.
    readonly property real light:lightMotion.value
    Studio.MotionValue {
        id:lightMotion
        targetValue:rim.active&&!rim.suppressed?1:0
        spec:rim.effective
        role:rim.pressed?"press":"hover"
        motionAllowed:rim.motionAllowed
    }
    visible: !suppressed && light>0 && width>2*thickness && height>2*thickness
    opacity:light*effective.rimOpacity
    function outline(inset) {
        const x=inset,y=inset,w=width-2*inset,h=height-2*inset
        const r=Math.max(0.01,Math.min(corner-inset,w/2,h/2))
        return "M "+(x+r)+" "+y+" H "+(x+w-r)+" A "+r+" "+r+" 0 0 1 "+(x+w)+" "+(y+r)+
               " V "+(y+h-r)+" A "+r+" "+r+" 0 0 1 "+(x+w-r)+" "+(y+h)+
               " H "+(x+r)+" A "+r+" "+r+" 0 0 1 "+x+" "+(y+h-r)+
               " V "+(y+r)+" A "+r+" "+r+" 0 0 1 "+(x+r)+" "+y+" Z "
    }
    Shape {
        preferredRendererType:Shape.CurveRenderer
        antialiasing:true
        anchors.fill:parent
        ShapePath {
            strokeWidth:-1
            fillRule:ShapePath.OddEvenFill
            fillGradient:LinearGradient {
                x1:0;y1:0;x2:0;y2:rim.height
                GradientStop{position:0.0;color:rim.colors[0]}
                GradientStop{position:0.35;color:rim.colors[1]}
                GradientStop{position:0.7;color:rim.colors[2]}
                GradientStop{position:1.0;color:rim.colors[3]}
            }
            PathSvg {path:rim.width>2*rim.thickness && rim.height>2*rim.thickness ? rim.outline(0)+rim.outline(rim.thickness):""}
        }
    }
}
