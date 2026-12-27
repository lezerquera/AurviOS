import QtQuick

// Exterior de Pulso Aurora: velos difusos, no conectores ni partículas.
// La fase solo dirige la deriva visual; no representa progreso.
Item {
    id: field
    property string phase: "preview"
    property real clock: 0
    property bool animate: visible
    property bool reducedMotion: false
    property real orbRadius: 60
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    readonly property real strength: phase === "install" ? 1.48 :
        ["check","hooks","keys","integrity"].includes(phase) ? 0.58 : phase === "download" ? 1.20 : 0.48
    property real amplitude: strength
    Behavior on amplitude { enabled: !field.reducedMotion; NumberAnimation { duration: 450; easing.type: Easing.InOutSine } }
    property real travel: 0
    readonly property real conductionPhase: reducedMotion ? 0 : travel * 4.2
    property real lastClock: 0
    onClockChanged: {
        const dt=Math.min(0.12,Math.max(0,clock-lastClock))
        lastClock=clock
        if (!animate || !visible || reducedMotion) return
        travel += dt * (phase==="install" ? 0.56 : phase==="download" ? 0.50 :
                    ["hooks","check","keys","integrity"].includes(phase) ? 0.20 : 0.04)
    }
    onAmplitudeChanged: if (visible) sky.requestPaint()
    onPhaseChanged: if (visible) sky.requestPaint()
    onReducedMotionChanged: if (visible) sky.requestPaint()
    onVisibleChanged: if (visible) sky.requestPaint()
    Canvas {
        id: sky
        anchors.centerIn: parent
        width: Math.min(field.width,800)
        height: Math.min(field.height,160)
        canvasSize: Qt.size(width,height)
        transform: Scale {
            origin.x: sky.width/2; origin.y: sky.height/2
            xScale: field.width/Math.max(1,sky.width)
            yScale: field.height/Math.max(1,sky.height)
        }
        renderStrategy: Canvas.Immediate
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
        Timer {
            interval: field.software ? 100 : 50
            running: field.animate && field.visible && !field.reducedMotion
            repeat: true
            onTriggered: sky.requestPaint()
        }
        onPaint: {
            const c=getContext("2d")
            c.reset()
            const w=canvasSize.width, h=canvasSize.height
            if(w<2 || h<2 || field.width<2) return
            const mid=w*.5, cy=h*.5
            const gap=Math.min(w*.17,field.orbRadius*w/field.width*.12)
            const move=field.reducedMotion ? .22 : field.travel
            const time=field.reducedMotion ? 2.1 : field.clock
            const energy=field.amplitude
            const pulse=field.conductionPhase
            const n=field.software ? 32 : 48
            function rgba(rgb,a) {
                return "rgba("+Math.round(rgb[0])+","+Math.round(rgb[1])+","+Math.round(rgb[2])+","+Math.max(0,Math.min(1,a))+")"
            }
            // La forma amplia se pliega y respira. Los gradientes
            // horizontales recogen el verde/cian/violeta/magenta de Aurora.
            for (const side of [-1,1]) {
                const x0=mid+side*gap, L=Math.max(1,mid-gap), end=x0+side*L
                // El mismo pulso recorre el lado de entrada, el núcleo y la salida.
                // Su cadencia es una metáfora de actividad; no mide bytes ni progreso.
                function gain(v) {
                    const x=side*(gap+L*v)/mid
                    return .78+.22*(.5+.5*Math.cos(pulse-4.7*x-(side>0?.52:0)))
                }
                // El campo cruza el contorno del orbe y se funde bajo el núcleo;
                // el color en esa transición respira con su misma paleta.
                const blend=.5+.5*Math.sin(time*.45+side*.7)
                const near=side<0?[67+10*blend,235-18*blend,189+66*blend]
                                  :[77+89*blend,217-115*blend,255]
                const middle=side<0?[35,220,190]:[166,102,255]
                const far=side<0?[64,255,166]:[255,102,217]
                for (let ribbon=0;ribbon<3;ribbon++) {
                    function taper(v) {
                        return .32+.68*Math.pow(Math.sin(Math.PI*Math.min(1,v)*.86),.58)
                    }
                    function center(v) {
                        const bend=v*5.8-side*move*1.9
                        const breathing=Math.sin(time*.29+ribbon*1.8)*h*.018
                        return cy+breathing+taper(v)*h*(.76+.28*energy)*(
                          .17*Math.sin(bend+ribbon*.72+side*.45)
                          +.088*Math.sin(v*12.8+side*move*.83+ribbon*.96)
                          +(ribbon-1)*.090)
                    }
                    // No contornos: varias capas de área con distinta
                    // opacidad aproximadamente gaussiana producen un velo.
                    const layers=field.software?8:12
                    const broad=(.145+.047*(ribbon===1?1:0))*h*(.86+.16*energy)
                    for(let layer=layers;layer>=1;layer--){
                        const f=layer/layers
                        const a=(.022+.100*(1-f)*(1-f))*energy*(ribbon===1?1.12:.82)
                        const g=c.createLinearGradient(x0,0,end,0)
                        g.addColorStop(0,rgba(near,0))
                        g.addColorStop(.045,rgba(near,a*.64*gain(.045)))
                        g.addColorStop(.14,rgba(near,a*.98*gain(.14)))
                        g.addColorStop(.31,rgba(near,a*gain(.31)))
                        g.addColorStop(.57,rgba(middle,a*.90*gain(.57)))
                        g.addColorStop(.82,rgba(far,a*.76*gain(.82)))
                        g.addColorStop(1,rgba(far,0))
                        function half(v){return broad*f*(.35+.65*taper(v))}
                        c.beginPath()
                        for(let k=0;k<=n;k++){
                            const v=k/n
                            const x=x0+side*L*v
                            const y=center(v)-half(v)
                            if(k===0)c.moveTo(x,y);else c.lineTo(x,y)
                        }
                        for(let k=n;k>=0;k--){
                            const v=k/n
                            c.lineTo(x0+side*L*v,center(v)+half(v))
                        }
                        c.closePath()
                        c.fillStyle=g
                        c.fill()
                    }
                }
            }
        }
    }
}

