import QtQuick

// Two original ribbon curves, the original horizontally interpolated palette,
// and a mathematically continuous transverse light profile. The texture is
// sampled as narrow non-overlapping cross-sections; it has no polygon rings.
Item {
    id: ribbon
    property real phase: 0
    property real light: 0.64
    property bool reducedMotion: false
    property bool software: false
    property real lastT: -999
    property real lastLight: -999
    property int lastWidth: 0
    property int lastHeight: 0
    property int renders: 0
    onPhaseChanged: if (visible && !reducedMotion) raster.requestPaint()
    onLightChanged: if (visible) raster.requestPaint()
    onReducedMotionChanged: if (visible) raster.requestPaint()
    onVisibleChanged: if (visible) { lastT = -999; raster.requestPaint() }

    Canvas {
        id: raster
        width: Math.max(1, Math.min(ribbon.software ? 128 : 192, Math.ceil(ribbon.width)))
        height: Math.max(1, Math.ceil(ribbon.height*3))
        smooth: true
        transform: Scale { xScale: ribbon.width / raster.width; yScale: ribbon.height / raster.height }
        property url texture: Qt.resolvedUrl("AuroraAmbientProfile.png")
        property var envs: []
        property var waves: []
        Component.onCompleted: loadImage(texture)
        onImageLoaded: if(visible) requestPaint()
        onWidthChanged: if(visible) requestPaint()
        onHeightChanged: if(visible) requestPaint()
        function setup(w) {
            envs = []; waves = []
            for (let x=0; x<w; x++) {
                const v=(x+.5)/w
                envs.push(Math.sin(Math.PI*v)); waves.push(v*8.3)
            }
        }
        onPaint: {
            if(!ribbon.visible || ribbon.width<2 || ribbon.height<2 || !isImageLoaded(texture)) return
            const c=getContext("2d"), w=Math.round(width), h=Math.round(height)
            const t=ribbon.reducedMotion ? .6 : ribbon.phase*.26
            if(ribbon.lastT===t && ribbon.lastLight===ribbon.light && ribbon.lastWidth===w && ribbon.lastHeight===h) return
            if(ribbon.lastWidth!==w || envs.length===0) setup(w)
            ribbon.lastT=t; ribbon.lastLight=ribbon.light; ribbon.lastWidth=w; ribbon.lastHeight=h
            c.reset()
            c.globalAlpha=ribbon.light
            const slice=192/w
            for(let x=0;x<w;x++){
                const env=envs[x], spread=h*.315*env, f=waves[x]-t
                if(spread<.05) continue
                const y0=h*.5+env*(Math.sin(f)*h*.19-h*.095)
                const y1=h*.5+env*(Math.sin(f+1.2)*h*.19+h*.095)
                c.drawImage(texture,x*slice,0,slice,256,x,y0-spread,1,2*spread)
                c.drawImage(texture,x*slice,0,slice,256,x,y1-spread,1,2*spread)
            }
            c.globalAlpha=1
            ribbon.renders++
        }
    }
}
