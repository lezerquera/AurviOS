import QtQuick
import QtQuick.Controls as C
Item {
    id: band
    property string name: ""
    property color ink: "#4dd8ff"
    property string current: "—"
    property var samples: []
    property int seconds: 60
    readonly property int count: samples.length
    function known(v) { return typeof v === "number" && isFinite(v) && v >= 0 && v <= 100 }
    Label { x: 4; y: 8; text: band.name; color: band.ink; font.pixelSize: 14 }
    Label { x: 4; y: 29; text: band.current; font.pixelSize: 22; font.weight: Font.DemiBold }
    Item {
        id: plot
        x: 104; y: 4; width: Math.max(0, band.width-x-40); height: band.height-8
        readonly property real gap: band.seconds === 30 ? 5 : 3
        readonly property real cellWidth: Math.max(0, (width-(band.count-1)*gap)/Math.max(1,band.count))
        Canvas {
            id: drawing
            anchors.fill: parent
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0,0,width,height)
                if (band.count === 0 || plot.cellWidth < 2 || height < 4) return
                const top = 1, h = height-2
                const w = plot.cellWidth-1
                const r = Math.min(w,h)/2
                function capsule(x) {
                    const y=top
                    ctx.beginPath()
                    ctx.moveTo(x+r,y)
                    ctx.lineTo(x+w-r,y)
                    ctx.quadraticCurveTo(x+w,y,x+w,y+r)
                    ctx.lineTo(x+w,y+h-r)
                    ctx.quadraticCurveTo(x+w,y+h,x+w-r,y+h)
                    ctx.lineTo(x+r,y+h)
                    ctx.quadraticCurveTo(x,y+h,x,y+h-r)
                    ctx.lineTo(x,y+r)
                    ctx.quadraticCurveTo(x,y,x+r,y)
                    ctx.closePath()
                }
                for(let i=0;i<band.count;i++) {
                    const x=0.5+i*(plot.cellWidth+plot.gap)
                    const v=band.samples[i]
                    const valid=band.known(v)
                    capsule(x)
                    ctx.fillStyle=valid ? Qt.rgba(band.ink.r,band.ink.g,band.ink.b,.045) : "#181b23"
                    ctx.fill()
                    if(valid && v>0) {
                        ctx.save()
                        capsule(x)
                        ctx.clip()
                        const filled=h*v/100
                        ctx.fillStyle=band.ink
                        ctx.fillRect(x,top+h-filled,w,filled)
                        ctx.restore()
                    }
                    capsule(x)
                    ctx.strokeStyle=valid ? Qt.rgba(band.ink.r,band.ink.g,band.ink.b,.42) : "#41434d"
                    ctx.lineWidth=1
                    ctx.stroke()
                    if(!valid) {
                        ctx.beginPath()
                        ctx.moveTo(x+w*.32,top+h/2)
                        ctx.lineTo(x+w*.68,top+h/2)
                        ctx.strokeStyle="#626775"
                        ctx.stroke()
                    }
                }
            }
        }
        Repeater {
            model: band.count
            delegate: Item {
                id: cell
                required property int index
                readonly property var reading: band.samples[index]
                x: index*(plot.cellWidth+plot.gap); width: plot.cellWidth; height: plot.height
                MouseArea { id: hover; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.NoButton }
                C.ToolTip.visible: hover.containsMouse
                C.ToolTip.delay: 350
                C.ToolTip.text: band.name+" · "+(band.known(cell.reading) ? Math.round(cell.reading)+" %" : qsTr("No data"))+" · hace "+((band.count-1-cell.index)*2)+" s"
            }
        }
    }
    Label { x: plot.x+plot.width+5; y: plot.y-2; text: "100 %"; font.pixelSize: 10; color: "#b5bed0" }
    Label { x: plot.x+plot.width+5; y: plot.y+plot.height/2-6; text: "50 %"; font.pixelSize: 10; color: "#b5bed0" }
    Label { x: plot.x+plot.width+5; y: plot.y+plot.height-11; text: "0 %"; font.pixelSize: 10; color: "#b5bed0" }
    onSamplesChanged: drawing.requestPaint()
    onInkChanged: drawing.requestPaint()
    onSecondsChanged: drawing.requestPaint()
}
