import QtQuick
Item {
    id: prism
    property real clock: 0
    property bool reducedMotion: false
    property bool active: true
    implicitWidth: 58; implicitHeight: 56
    Canvas {
        id: crystal
        width: 52; height: 52; anchors.centerIn: parent
        anchors.verticalCenterOffset: prism.active && !prism.reducedMotion ? Math.sin(prism.clock*2.5)*1.4 : 0
        onPaint: {
            const c=getContext("2d");c.reset();c.translate(width/2,height/2+3)
            function poly(p,fill,edge) {
                c.beginPath(); p.forEach((v,i)=>{if(i===0)c.moveTo(v[0],v[1]);else c.lineTo(v[0],v[1])})
                c.closePath();c.fillStyle=fill;c.fill()
                c.lineWidth=.85;c.strokeStyle=edge;c.stroke()
            }
            for(let i=0;i<3;i++){
                const y=(1-i)*8.8,k=17,d=9,z=4.2
                const a=["#9672ff","#4dc9fa","#64f9e3"][i]
                let g=c.createLinearGradient(-k,y,0,y+d);g.addColorStop(0,"#17667c");g.addColorStop(1,a)
                poly([[-k,y],[0,y+d],[0,y+d+z],[-k,y+z]],g,"#a1dff3")
                g=c.createLinearGradient(k,y,0,y+d);g.addColorStop(0,"#354970");g.addColorStop(1,a)
                poly([[k,y],[0,y+d],[0,y+d+z],[k,y+z]],g,"#a8c4ed")
                g=c.createLinearGradient(-k,y-d,k,y+d);g.addColorStop(0,a);g.addColorStop(1,"#6c8cbd")
                poly([[0,y-d],[k,y],[0,y+d],[-k,y]],g,"#b9faff")
            }
        }
    }
}
