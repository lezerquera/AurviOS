import QtQuick

// Misma composición del HUD; el contenedor solo determina su tamaño.
Item {
    id: root
    property alias motionAllowed: pulse.motionAllowed
    property alias mode: pulse.mode
    property alias conductorStyle: pulse.conductorStyle
    property alias conductionDrive: pulse.conductionDrive
    property alias conductionPhase: pulse.conductionPhase
    property alias severity: pulse.severity
    property alias working: pulse.working
    property alias lifeClock: pulse.lifeClock
    property alias responseEnergy: pulse.responseEnergy
    property alias lookX: pulse.lookX
    property alias lookY: pulse.lookY
    property alias pointerInside: pulse.pointerInside
    property alias impulse: pulse.impulse
    property alias impulseProgress: pulse.impulseProgress
    property alias impulseKind: pulse.impulseKind
    property alias sweep: pulse.sweep
    property real haloOpacity: 1.0
    property bool neutralApproval: false
    onLifeClockChanged: if (visible) stateHalo.requestPaint()
    onNeutralApprovalChanged: if (visible) stateHalo.requestPaint()
    function clearReady() { pulse.clearReady() }
    function fireReady() { pulse.fireReady() }
    PulseCore {
        id: pulse
        anchors.fill: parent
    }
    // Solo el HUD de actualizaciones pide aprobar con la identidad Aurora.
    // La propiedad base de PulseCore recupera su binding original al salir.
    Binding {
        target: pulse
        property: "stateColor"
        value: "#7feaf4"
        when: root.neutralApproval && root.mode === "approval" && root.severity !== "warning" && root.severity !== "critical"
        restoreMode: Binding.RestoreBindingOrValue
    }
    // Halo orgánico de Capsule AI.
    // No es un objeto que orbita: nace del propio PulseCore y expresa
    // energía/proyección del estado real.
    Canvas {
        id: stateHalo
        anchors.centerIn: parent
        // Keep the complete maximum halo inside its transparent surface.
        width: 320 * root.width / 134
        height: 320 * root.height / 134
        z: -1
        opacity: root.haloOpacity

        function haloProfile() {
            const s = root.mode
            if (s === "waiting")
                return { radius: 65, spread: 22, alpha: 0.58, pulse: 0.040, asym: 0.025 }
            if (s === "receiving")
                return { radius: 75 + 12 * root.responseEnergy, spread: 34 + 12 * root.responseEnergy,
                         alpha: 0.66 + 0.24 * root.responseEnergy, pulse: 0.095, asym: 0.045 }
            if (s === "working")
                return { radius: 82, spread: 39, alpha: 0.78, pulse: 0.070, asym: 0.065 }
            if (s === "approval")
                return { radius: 68, spread: 24, alpha: 0.60, pulse: 0.014, asym: 0.018 }
            if (s === "error")
                return { radius: 78, spread: 34, alpha: 0.76, pulse: 0.060, asym: 0.13 }
            return { radius: 61, spread: 20, alpha: 0.34, pulse: 0.022, asym: 0.020 }
        }

        onPaint: {
            const c = getContext("2d")
            c.reset()
            if (width <= 0 || height <= 0) return
            c.scale(width / 320, height / 320)
            const cx = 160
            const cy = 160
            const p = haloProfile()
            const t = root.lifeClock

            // Respiración común: el halo pertenece al mismo organismo.
            const breathe = Math.sin(t * 1.18)
            const receiveKick = root.mode === "receiving" ? root.responseEnergy : 0
            const rr = p.radius + breathe * p.radius * p.pulse + receiveKick * 3.5

            // Tres masas radiales ligeramente desplazadas: evita el aspecto
            // de "círculo glow" perfecto y hace que la luz parezca emanar.
            const layers = [
                {dx: Math.sin(t * 0.47) * 2.2, dy: Math.cos(t * 0.41) * 1.8, scale: 1.00, a: 1.00},
                {dx: Math.cos(t * 0.31 + 1.7) * 3.2, dy: Math.sin(t * 0.37 + 0.8) * 2.5, scale: 1.11, a: 0.58},
                {dx: Math.sin(t * 0.23 + 2.2) * 4.0, dy: Math.cos(t * 0.29 + 0.4) * 3.2, scale: 1.22, a: 0.32}
            ]

            for (let i = 0; i < layers.length; ++i) {
                const L = layers[i]
                const wobble = 1 + p.asym * Math.sin(t * (0.9 + i * 0.13) + i * 1.9)
                const r = (rr + p.spread * i * 0.20) * L.scale * wobble
                const g = c.createRadialGradient(cx + L.dx, cy + L.dy, Math.max(18, r * 0.42),
                                                 cx + L.dx, cy + L.dy, r)
                let a = p.alpha * L.a
                let inner = "rgba(77,217,255," + (a * 0.18).toFixed(3) + ")"
                let mid = "rgba(116,122,255," + (a * 0.68).toFixed(3) + ")"
                let outer = "rgba(255,102,217,0)"
                if (root.mode === "approval" && (!root.neutralApproval || root.severity === "warning" || root.severity === "critical")) {
                    mid = "rgba(255,209,102," + (a * 0.58).toFixed(3) + ")"
                } else if (root.mode === "error") {
                    mid = "rgba(255,138,92," + (a * 0.68).toFixed(3) + ")"
                }
                g.addColorStop(0.00, inner)
                g.addColorStop(0.50, mid)
                g.addColorStop(1.00, outer)
                c.fillStyle = g
                c.beginPath()
                c.arc(cx + L.dx, cy + L.dy, r, 0, Math.PI * 2)
                c.fill()
            }

            // Durante receiving, cada energía real de respuesta añade una
            // corona blanda; no gira ni simula actividad inexistente.
            if (root.mode === "receiving" && root.responseEnergy > 0.06) {
                const a = 0.12 + root.responseEnergy * 0.28
                c.strokeStyle = "rgba(125,243,255," + a.toFixed(3) + ")"
                c.lineWidth = 1.4 + root.responseEnergy * 1.8
                c.beginPath()
                c.arc(cx, cy, rr + 8 + root.responseEnergy * 8, 0, Math.PI * 2)
                c.stroke()
            }
        }
    }
}
