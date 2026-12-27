import QtQuick

// Capa de efectos de "llegada" para la isla compacta (v1.3.2: explosión ampliada).
// Vive DELANTE de la superficie pero no intercepta clics (sin MouseArea).
// Todo fluye en lateral: el panel es una ventana de ~40px y nada puede
// desbordar por arriba/abajo, así que el halo, la onda y las chispas viajan
// a lo largo de la barra, en el lenguaje de la aurora.
Item {
    id: fx
    required property var island
    property real halo: 0        // 0..1 resplandor horizontal
    property real shock: 0       // 0..1 avance de la onda de choque
    property real shockAlpha: 0  // opacidad de la onda
    property var parts: []       // chispas {x,y,vx,vy,life,max,size,color}
    property bool partsAlive: false

    // Escucha interna (v1.3.5): ver nota en IslandSurface.
    Connections {
        target: fx.island
        function onArrivalKicked() { fx.burst() }
        // Mini-ráfaga para música y volumen (v1.4.0 "Isla Viva").
        function onSensePulsed(kind, level) {
            if (kind !== 'hour') fx.puff(level)
        }
    }

    // Ráfaga contenida: 8 chispas suaves, sin onda de choque.
    function puff(level) {
        var arr = []
        var cx = width / 2, cy = height / 2
        var colors = ['#40ffa6', '#4dd9ff', '#a666ff', '#ff66d9']
        var n = 8
        for (var i = 0; i < n; i++) {
            var dir = Math.random() < 0.5 ? -1 : 1
            arr.push({
                x: cx + (Math.random() * 60 - 30),
                y: cy + (Math.random() * 16 - 8),
                vx: dir * (40 + Math.random() * 120) * (0.5 + level),
                vy: (Math.random() * 2 - 1) * 22,
                life: 0, max: 0.45 + Math.random() * 0.4,
                size: 1.2 + Math.random() * 1.8,
                color: colors[(Math.random() * colors.length) | 0]
            })
        }
        parts = arr
        partsAlive = true
        puffAnim.restart()
    }

    SequentialAnimation {
        id: puffAnim
        NumberAnimation { target: fx; property: 'halo'; to: 0.55; duration: 140; easing.type: Easing.OutQuad }
        NumberAnimation { target: fx; property: 'halo'; to: 0; duration: 600; easing.type: Easing.InOutQuad }
    }

    function burst() {
        var arr = []
        var cx = width / 2, cy = height / 2
        var colors = ['#40ffa6', '#4dd9ff', '#a666ff', '#ff66d9', '#ffffff']
        for (var i = 0; i < 26; i++) {
            var dir = Math.random() < 0.5 ? -1 : 1
            arr.push({
                x: cx + (Math.random() * 44 - 22),
                y: cy + (Math.random() * 20 - 10),
                vx: dir * (60 + Math.random() * 220),
                vy: (Math.random() * 2 - 1) * 30,
                life: 0, max: 0.6 + Math.random() * 0.6,
                size: 1.6 + Math.random() * 2.8,
                color: colors[(Math.random() * colors.length) | 0]
            })
        }
        parts = arr
        partsAlive = true
        fxAnim.restart()
    }

    SequentialAnimation {
        id: fxAnim
        NumberAnimation { target: fx; property: 'halo'; to: 1; duration: 160; easing.type: Easing.OutQuad }
        ParallelAnimation {
            NumberAnimation { target: fx; property: 'shock'; from: 0; to: 1; duration: 950; easing.type: Easing.OutCubic }
            NumberAnimation { target: fx; property: 'shockAlpha'; from: 1; to: 0; duration: 950; easing.type: Easing.OutCubic }
            NumberAnimation { target: fx; property: 'halo'; to: 0; duration: 880; easing.type: Easing.InOutQuad }
        }
    }

    Canvas {
        id: cv; anchors.fill: parent
        onPaint: {
            var c = getContext('2d'), w = width, h = height
            if (w < 2 || h < 2) return
            c.clearRect(0, 0, w, h)
            var cx = w / 2, cy = h / 2
            // Halo horizontal con los colores de la aurora.
            if (fx.halo > 0.01) {
                var g = c.createLinearGradient(0, 0, w, 0)
                var a = (0.6 * fx.halo).toFixed(3)
                g.addColorStop(0, 'rgba(64,255,166,0)')
                g.addColorStop(0.35, 'rgba(77,217,255,' + a + ')')
                g.addColorStop(0.65, 'rgba(166,102,255,' + a + ')')
                g.addColorStop(1, 'rgba(255,102,217,0)')
                c.fillStyle = g; c.fillRect(0, 0, w, h)
            }
            // Onda de choque: óvalo (estadio) que se expande a lo largo de la barra.
            if (fx.shockAlpha > 0.01) {
                var iw = 56 + fx.shock * w * 0.48
                var r = h / 2 - 3
                c.beginPath()
                c.moveTo(cx - iw + r, 3)
                c.lineTo(cx + iw - r, 3)
                c.arc(cx + iw - r, cy, r, -Math.PI / 2, Math.PI / 2)
                c.lineTo(cx - iw + r, h - 3)
                c.arc(cx - iw + r, cy, r, Math.PI / 2, Math.PI * 1.5)
                c.closePath()
                c.strokeStyle = 'rgba(160,235,255,' + fx.shockAlpha.toFixed(3) + ')'
                c.lineWidth = 2.5
                c.stroke()
            }
            // Chispas.
            var ps = fx.parts
            for (var i = 0; i < ps.length; i++) {
                var p = ps[i]
                var pa = Math.max(0, 1 - p.life / p.max)
                if (pa <= 0) continue
                c.beginPath(); c.arc(p.x, p.y, p.size * 2.2, 0, Math.PI * 2)
                c.fillStyle = p.color; c.globalAlpha = pa * 0.25; c.fill()
                c.beginPath(); c.arc(p.x, p.y, p.size, 0, Math.PI * 2)
                c.globalAlpha = pa; c.fill()
                c.globalAlpha = 1
            }
        }
    }
    Timer {
        id: step; interval: 33; repeat: true
        running: fxAnim.running || fx.partsAlive || fx.halo > 0.01
        onTriggered: {
            if (fx.partsAlive) {
                var ps = fx.parts, alive = false, dt = 0.033
                for (var i = 0; i < ps.length; i++) {
                    var p = ps[i]
                    p.life += dt
                    if (p.life < p.max) {
                        alive = true
                        p.x += p.vx * dt; p.y += p.vy * dt
                        p.vx *= 0.985; p.vy *= 0.985
                    }
                }
                if (!alive) { fx.partsAlive = false; fx.parts = [] }
            }
            cv.requestPaint()
        }
    }
}
