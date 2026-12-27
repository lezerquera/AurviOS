import QtQuick

// A single clipped paint keeps the aurora inside the curved silhouette.
// v1.3.0: la aurora respira (breath), florece al llegar una notificación
// (glowLevel) y un barrido de luz la cruza (sweepX/sweepLevel).
Item {
    id: aura
    default property alias content: holder.data
    property real capsuleRadius: 19
    property bool edgeOnly: false
    property bool safeEdgeInset: false  // opt-in, no afecta Satellite
    property color glassColor: Qt.rgba(0.015, 0.025, 0.045, 0.85)
    property color edgeColor: Qt.rgba(0.65, 0.87, 1, 0.32)
    property real edgeWidth: 1.0
    property real edgeAlphaBoost: 0.0
    // Efectos de "llegada" (0..1). Los anima IslandSurface.kickArrival().
    property real glowLevel: 0
    property real sweepX: -0.5
    property real sweepLevel: 0
    // Alerta persistente (v1.3.3): mientras hay un aviso visible la aurora
    // late más rápido y el filo brilla. 0..1 con transición suave.
    property real alert: 0
    Behavior on alert { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
    // Energía (v1.4.0 "Isla Viva"): 0..1, la aurora se agita y acelera
    // (carga de CPU, música sonando).
    property real energy: 0
    // Living semantic ACTING remains authoritative upstream. `acting` is only a
    // presentation envelope: even a 60 ms action leaves a readable visual gesture.
    property bool actingSemantic: false
    property real acting: 0
    Behavior on acting { NumberAnimation { duration: acting > 0 ? 150 : 280; easing.type: Easing.InOutCubic } }
    Timer {
        id: actingRelease
        interval: 650
        repeat: false
        onTriggered: if (!aura.actingSemantic) aura.acting = 0
    }
    onActingSemanticChanged: {
        if (actingSemantic) {
            actingRelease.stop()
            acting = 1
        } else if (acting > 0.001) {
            // Semantic work has ended; keep only the visual after-motion long enough
            // to be perceived, then relax. This does not alter Living truth.
            actingRelease.restart()
        }
    }
    Behavior on energy { NumberAnimation { duration: 1600; easing.type: Easing.InOutQuad } }
    // Aturdimiento (v1.4.0): 0..1, la aurora se apaga (sin red).
    property real dim: 0
    Behavior on dim { NumberAnimation { duration: 2200; easing.type: Easing.InOutQuad } }
    // Alerta ámbar (v1.4.0): 0..1, batería baja.
    property real amberAlert: 0
    Behavior on amberAlert { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    // Respiración lenta continua: 0..1.
    property real breath: 0
    onCapsuleRadiusChanged: paint.requestPaint()
    onGlassColorChanged: paint.requestPaint()
    SequentialAnimation on breath {
        running: aura.visible; loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: 2800; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 0; duration: 2800; easing.type: Easing.InOutSine }
    }
    Canvas {
        id: paint; anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            var c = getContext('2d'), w = width, h = height
            if (w < 2 || h < 2) return
            var r = Math.min(aura.capsuleRadius, h / 2, w / 2)
            // La energía acelera el tiempo de la aurora (v1.4.0).
            var t = Date.now() / 1000 * (1 + aura.energy * 1.6)
            // Sin c.reset(): no existe en el Canvas de Qt y abortaría el pintado.
            // El estado se fija explícito en cada repintado, no hace falta.
            c.clearRect(0, 0, w, h)
            c.beginPath(); c.moveTo(r, 0.5); c.lineTo(w-r, 0.5)
            c.quadraticCurveTo(w-0.5, 0.5, w-0.5, r); c.lineTo(w-0.5, h-r)
            c.quadraticCurveTo(w-0.5, h-0.5, w-r, h-0.5); c.lineTo(r, h-0.5)
            c.quadraticCurveTo(0.5, h-0.5, 0.5, h-r); c.lineTo(0.5, r)
            c.quadraticCurveTo(0.5, 0.5, r, 0.5); c.closePath()
            c.save(); c.clip(); c.fillStyle = aura.glassColor; c.fillRect(0,0,w,h)
            var colors = ['rgba(60,255,170,0.23)','rgba(65,207,255,0.25)','rgba(178,95,255,0.24)','rgba(255,117,200,0.12)']
            // Con dim la aurora se apaga; con energía brilla más (v1.4.0).
            // One breathing body: redistribute existing aurora, never add a core object.
            var compression = 1 - 0.08 * aura.breath
            var acting = aura.acting
            // ACTING organizes the existing aurora into a coherent directional flow.
            // At 0 this reduces exactly to the current relaxed body behavior.
            var drift = (1 - acting) * 0.045 * Math.sin(t / 24)
            var flowPhase = t * 1.55
            c.globalAlpha = Math.min(1, (0.96 + 0.3 * aura.alert + 0.25 * aura.energy) * (1 - 0.62 * aura.dim))
            for (var i=0; !aura.edgeOnly && i<4;i++) {
                var relaxedX = 0.5 + drift + compression * 0.40*Math.sin(t/(18+i*3.2)+i*2)
                // Four coherent streams travel left→right at staggered phases while acting.
                var stream = ((flowPhase + i * 0.23) % 1.45) - 0.22
                var actingX = 0.12 + stream * 0.76
                var x = w * (relaxedX * (1-acting) + actingX * acting)
                var spread = w * compression * (0.65 * (1-acting) + 0.27 * acting)
                var relaxedY = 0.5 + compression * (-0.08+0.28*Math.cos(t/(20+i*2.8)+i*1.7))
                var lane = 0.42 + (i % 2) * 0.16 + 0.025*Math.sin(flowPhase*3+i)
                var y = h * (relaxedY * (1-acting) + lane * acting)
                var g=c.createLinearGradient(x-spread,0,x+spread,0)
                g.addColorStop(0,'transparent'); g.addColorStop(0.5,colors[i]); g.addColorStop(1,'transparent')
                c.fillStyle=g; c.fillRect(0,0,w,h)
                // Nube vertical secundaria: evita que la aurora parezca una
                // textura plana cuando la isla crece a tarjeta.
                var vg=c.createRadialGradient(x,y,2,x,y,Math.max(h,w*0.22)*compression)
                vg.addColorStop(0, colors[(i+1)%colors.length])
                vg.addColorStop(1, 'rgba(0,0,0,0)')
                c.globalAlpha *= 0.36
                c.fillStyle=vg; c.fillRect(0,0,w,h)
                c.globalAlpha /= 0.36
            }
            c.globalAlpha = 1
            // ACTING pressure: a broad moving energy front belongs to the body, not a new object.
            if (acting > 0.01) {
                var frontX = (((flowPhase * 0.72) % 1.35) - 0.18) * w
                var fw = Math.max(18, w * 0.24)
                var fg = c.createLinearGradient(frontX-fw, 0, frontX+fw, 0)
                fg.addColorStop(0, 'rgba(90,225,255,0)')
                fg.addColorStop(0.45, 'rgba(90,225,255,' + (0.08*acting).toFixed(3) + ')')
                fg.addColorStop(0.62, 'rgba(120,255,205,' + (0.22*acting).toFixed(3) + ')')
                fg.addColorStop(1, 'rgba(120,255,205,0)')
                c.fillStyle = fg; c.fillRect(0,0,w,h)
            }
            // Bloom interior al llegar una notificación.
            if (aura.glowLevel > 0.01) {
                var rg = c.createRadialGradient(w/2, h/2, 4, w/2, h/2, w*0.55)
                rg.addColorStop(0, 'rgba(130,225,255,' + (0.5*aura.glowLevel).toFixed(3) + ')')
                rg.addColorStop(0.6, 'rgba(120,180,255,' + (0.22*aura.glowLevel).toFixed(3) + ')')
                rg.addColorStop(1, 'rgba(120,180,255,0)')
                c.fillStyle = rg; c.fillRect(0,0,w,h)
            }
            // Barrido de luz lateral.
            if (aura.sweepLevel > 0.01) {
                var sx = aura.sweepX * w, sw = w * 0.28
                var sg = c.createLinearGradient(sx-sw, 0, sx+sw, 0)
                sg.addColorStop(0, 'rgba(210,245,255,0)')
                sg.addColorStop(0.5, 'rgba(210,245,255,' + (0.55*aura.sweepLevel).toFixed(3) + ')')
                sg.addColorStop(1, 'rgba(210,245,255,0)')
                c.fillStyle = sg; c.fillRect(0,0,w,h)
            }
            c.restore()
            // El filo acompaña suavemente la misma respiración; las alertas existentes se conservan.
            // En alerta ámbar (batería baja) el filo late en naranja (v1.4.0).
            var alertBeat = aura.alert * (0.30 + 0.22 * Math.sin(t * 7))
            var actingPressure = acting * (0.08 + 0.045 * Math.sin(flowPhase * 2.4))
            var baseA = 0.36 + aura.edgeAlphaBoost + 0.025 * aura.breath + actingPressure + alertBeat
            var amb = aura.amberAlert * (0.45 + 0.25 * Math.sin(t * 5))
            var mix = Math.min(1, Math.max(0, amb))
            var cr = Math.round(165 * (1 - mix) + 255 * mix)
            var cg = Math.round(222 * (1 - mix) + 165 * mix)
            var cb = Math.round(255 * (1 - mix) + 70 * mix)
            c.strokeStyle = 'rgba(' + cr + ',' + cg + ',' + cb + ',' + Math.min(1, baseA + amb).toFixed(3) + ')'
            var edgeLW = aura.edgeWidth + acting * 0.35 + aura.alert * 0.8
            // Edge Continuity: protege sólo la mitad exterior del stroke.
            var siX = aura.safeEdgeInset ? Math.max(0.5, edgeLW / 2 + 0.50) : 0.5
            var siY = aura.safeEdgeInset ? Math.max(0.5, edgeLW / 2 + 0.15) : 0.5
            c.beginPath(); c.moveTo(r, siY); c.lineTo(w-r, siY)
            c.quadraticCurveTo(w-siX, siY, w-siX, r); c.lineTo(w-siX, h-r)
            c.quadraticCurveTo(w-siX, h-siY, w-r, h-siY); c.lineTo(r, h-siY)
            c.quadraticCurveTo(siX, h-siY, siX, h-r); c.lineTo(siX, r)
            c.quadraticCurveTo(siX, siY, r, siY); c.closePath()
            if (aura.edgeOnly) {
                var edgeGradient = c.createLinearGradient(0, 0, w, 0)
                edgeGradient.addColorStop(0, '#40ffa6')
                edgeGradient.addColorStop(0.5, '#4dd9ff')
                edgeGradient.addColorStop(1, '#ff66d9')
                c.strokeStyle = edgeGradient
                c.globalAlpha = 0.65
            }
            c.lineWidth = edgeLW; c.stroke()
        }
    }
    Timer { interval: 33; repeat: true; running: aura.visible; onTriggered: paint.requestPaint() }
    Item { id: holder; anchors.fill: parent }
}
