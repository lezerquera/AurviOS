import QtQuick

// MindField v1 — "conciencia artificial" para la ventana (180x180).
// Reemplazo directo de HudRing: misma interfaz pública
// (cpu, mem, sweep, lookX, lookY, severity, working, pointerInside,
//  mode, lifeClock, impulse, impulseProgress, impulseKind,
//  responseEnergy, stateColor).
// En HudPanel.qml, cambiar una sola línea:
//     HudRing {      →      MindField {
// HudRing.qml queda intacto: revertir es deshacer esa línea.
//
// NO es un ojo: es un campo mental visible. Plasma aurora en capas con
// profundidad, pulsos de pensamiento que convergen al núcleo, eventos
// de coherencia eventuales. La atención se lee como concentración de
// actividad (focusAngle), no como mirada. La severidad es gesto + ritmo.
//
// fieldC se repinta con lifeClock (33 ms, igual que HudRing); ringC
// solo al cambiar severidad/modo.
Item {
    id: root
    // ---- interfaz pública (idéntica a HudRing) ----
    property real cpu: 0
    property real mem: 0
    property real sweep: 0
    property real lookX: 0
    property real lookY: 0
    property string severity: ""   // "" | "info" | "warning" | "critical"
    property bool working: false
    property bool pointerInside: false
    property string mode: "idle"   // idle | approval | waiting | error | working
    property real lifeClock: 0
    property real impulse: 0
    property real impulseProgress: 1
    property string impulseKind: "greet"
    property real responseEnergy: 0
    property color stateColor: mode === "approval" ? "#ffd166" : mode === "error" ? "#e8ab77" : mode === "waiting" ? "#b095ee" : "#7feaf4"
    Behavior on stateColor { ColorAnimation { duration: 420 } }
    implicitWidth: 180; implicitHeight: 180

    function requestPaint() { ringC.requestPaint(); fieldC.requestPaint(); }

    // ---- estado interno ----
    property real focusAngle: 0.6   // hacia dónde se concentra la actividad
    property real shockT0: -10
    property real cohT0: -10
    property real lastRespE: 0
    property var pulses: []         // {a0,r0,a1,r1,t0,dur}
    property var ripples: []        // {x,y,t0}

    readonly property bool isInfo: severity === "info"
    readonly property bool isWarning: severity === "warning"
    readonly property bool isCritical: severity === "critical"

    function pal() {
        if (root.isCritical) return { blob: ["#ff5a5a", "#ff8a5a", "#ffd166"], pulse: "#ffe9e4",
            ring: "rgba(255,150,150,0.75)", deep: "#1a0c0c" };
        if (root.isWarning) return { blob: ["#ffb02e", "#ff8a3d", "#ffd166"], pulse: "#fff3d6",
            ring: "rgba(255,200,110,0.70)", deep: "#171106" };
        if (root.isInfo) return { blob: ["#7fb8ff", "#5a8aff", "#a8d8ff"], pulse: "#eaf4ff",
            ring: "rgba(170,210,255,0.55)", deep: "#0a1420" };
        return { blob: ["#4dd9ff", "#a666ff", "#ff66d9"], pulse: "#eaffff",
            ring: "rgba(140,220,235,0.55)", deep: "#08131c" };
    }

    function hexA(hex, a) {
        const r = parseInt(hex.substring(1, 3), 16);
        const g = parseInt(hex.substring(3, 5), 16);
        const b = parseInt(hex.substring(5, 7), 16);
        return "rgba(" + r + "," + g + "," + b + "," + a + ")";
    }

    function spawnPulse() {
        const now = root.lifeClock;
        const spread = root.working ? 3.0 : 1.6;
        const a0 = root.focusAngle + (Math.random() - 0.5) * spread + now * 0.03;
        const a1 = root.focusAngle + (Math.random() - 0.5) * 0.9;
        const r0 = 58 + Math.random() * 14;
        const r1 = root.isCritical ? 3 + Math.random() * 3 : 10 + Math.random() * 12;
        root.pulses.push({ a0: a0, r0: r0, a1: a1, r1: r1, t0: now,
            dur: root.working ? 1.1 + Math.random() * 0.9 : 1.8 + Math.random() * 1.4 });
        if (root.pulses.length > 14) root.pulses.shift();
    }

    onWorkingChanged: {
        if (root.working) root.focusAngle = Math.random() * Math.PI * 2;
        fieldC.requestPaint();
    }
    onSeverityChanged: {
        if (root.isWarning || root.isCritical) root.focusAngle = 0;
        ringC.requestPaint(); fieldC.requestPaint();
    }
    onModeChanged: ringC.requestPaint()
    onStateColorChanged: ringC.requestPaint()
    onLifeClockChanged: fieldC.requestPaint()
    onLookXChanged: { if (root.pointerInside) root.focusAngle = Math.atan2(root.lookY, root.lookX); }
    onLookYChanged: { if (root.pointerInside) root.focusAngle = Math.atan2(root.lookY, root.lookX); }
    onResponseEnergyChanged: {
        if (root.responseEnergy > 0.12 && root.lastRespE <= 0.12) root.shockT0 = root.lifeClock;
        root.lastRespE = root.responseEnergy;
    }

    Timer {
        id: pulseTimer
        running: root.visible
        repeat: true
        interval: 3000
        onTriggered: {
            interval = root.isCritical ? 900 + Math.random() * 700
                     : root.working ? 500 + Math.random() * 700
                     : root.isWarning ? 1800 + Math.random() * 1500
                     : 4000 + Math.random() * 4000;
            if (root.visible) spawnPulse();
        }
    }
    Timer {
        id: cohTimer
        running: root.visible
        repeat: true
        interval: 28000
        onTriggered: {
            interval = 25000 + Math.random() * 15000;
            if (!root.working && !root.isCritical && !root.isWarning) root.cohT0 = root.lifeClock;
        }
    }

    // ---- anillo cápsula (pintado una vez) ----
    Canvas {
        id: ringC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const side = Math.min(width, height);
            c.translate(width / 2, height / 2); c.scale(side / 180, side / 180);
            const P = pal();
            c.strokeStyle = P.ring; c.lineWidth = 1.6;
            c.beginPath(); c.arc(0, 0, 84, 0, Math.PI * 2); c.stroke();
            c.strokeStyle = "rgba(255,255,255,0.08)"; c.lineWidth = 1;
            c.setLineDash([4, 9]);
            c.beginPath(); c.arc(0, 0, 76, 0, Math.PI * 2); c.stroke();
            c.setLineDash([]);
            c.fillStyle = P.ring;
            for (let i = 0; i < 4; i++) {
                const a = i * Math.PI / 2 + Math.PI / 4;
                c.beginPath(); c.arc(Math.cos(a) * 84, Math.sin(a) * 84, 1.6, 0, Math.PI * 2); c.fill();
            }
            if (root.mode !== "idle") {
                c.globalAlpha = 0.75;
                c.strokeStyle = root.stateColor; c.lineWidth = 2.2;
                c.beginPath(); c.arc(0, 0, 84, 0, Math.PI * 2); c.stroke();
                c.globalAlpha = 1;
            }
        }
    }

    // ---- campo mental (dinámico) ----
    Canvas {
        id: fieldC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const side = Math.min(width, height);
            c.translate(width / 2, height / 2); c.scale(side / 180, side / 180);
            const now = root.lifeClock;
            const P = pal();
            // la atención inclina el campo (sin ojo que mire)
            const fox = root.lookX * 6, foy = root.lookY * 6;

            // 1. plasma profundo: 3 estratos a distinta profundidad/velocidad
            for (let i = 0; i < 3; i++) {
                const ph = now * (0.11 + i * 0.043) + i * 2.1 + root.sweep * 0.05;
                const bx = Math.cos(ph) * (26 - i * 6) + fox;
                const by = Math.sin(ph * 0.83) * (20 - i * 5) + foy;
                const g = c.createRadialGradient(bx, by, 2, bx, by, 34 - i * 7);
                g.addColorStop(0, hexA(P.blob[i], 0.30));
                g.addColorStop(1, hexA(P.blob[i], 0));
                c.fillStyle = g;
                c.fillRect(-90, -90, 180, 180);
            }

            // 2. pulsos de pensamiento: convergen al núcleo, con estela
            const keep = [];
            for (const pu of root.pulses) {
                const p = (now - pu.t0) / pu.dur;
                if (p >= 1) {
                    const ex = Math.cos(pu.a1) * pu.r1 + fox, ey = Math.sin(pu.a1) * pu.r1 + foy;
                    root.ripples.push({ x: ex, y: ey, t0: now });
                    continue;
                }
                keep.push(pu);
                const pe = 1 - Math.pow(1 - p, 2);
                for (let k = 3; k >= 1; k--) {
                    const pk = Math.max(0, p - k * 0.07);
                    const pke = 1 - Math.pow(1 - pk, 2);
                    const ak = pu.a0 + (pu.a1 - pu.a0) * pke;
                    const rk = pu.r0 + (pu.r1 - pu.r0) * pke;
                    c.globalAlpha = 0.26 * (1 - k / 4) * (root.working ? 1 : 0.8);
                    c.fillStyle = P.pulse;
                    c.beginPath();
                    c.arc(Math.cos(ak) * rk + fox, Math.sin(ak) * rk + foy, 2.6 - k * 0.5, 0, Math.PI * 2);
                    c.fill();
                }
                const ang = pu.a0 + (pu.a1 - pu.a0) * pe;
                const rad = pu.r0 + (pu.r1 - pu.r0) * pe;
                c.globalAlpha = 0.95;
                c.fillStyle = "#ffffff";
                c.beginPath(); c.arc(Math.cos(ang) * rad + fox, Math.sin(ang) * rad + foy, 2.8, 0, Math.PI * 2); c.fill();
            }
            c.globalAlpha = 1;
            root.pulses = keep;

            // 3. ondas de llegada
            const rkeep = [];
            for (const rp of root.ripples) {
                const age = now - rp.t0;
                if (age > 1.1) continue;
                rkeep.push(rp);
                c.globalAlpha = Math.max(0, 0.55 * (1 - age / 1.1));
                c.strokeStyle = P.pulse; c.lineWidth = 1.4;
                c.beginPath(); c.arc(rp.x, rp.y, 5 + age * 46, 0, Math.PI * 2); c.stroke();
            }
            c.globalAlpha = 1;
            root.ripples = rkeep;

            // 4. evento de coherencia: el campo se organiza un instante y se disuelve
            const cage = now - root.cohT0;
            let cohGlow = 0;
            if (cage < 2.2) {
                cohGlow = Math.sin(Math.PI * Math.min(1, cage / 2.2)) * 0.25;
                for (let i = 0; i < 3; i++) {
                    const rr = cage * 42 - i * 13;
                    if (rr > 2 && rr < 72) {
                        c.globalAlpha = 0.5 * (1 - rr / 72);
                        c.strokeStyle = P.pulse; c.lineWidth = 1.2;
                        c.beginPath(); c.arc(fox * 0.5, foy * 0.5, rr, 0, Math.PI * 2); c.stroke();
                    }
                }
                c.globalAlpha = 1;
            }

            // 5. singularidad: núcleo denso, no ojo
            const breath = Math.sin(now * Math.PI * 2 / 4.6);
            let coreR = 13 + breath * 2.2;
            let boost = (root.working ? 0.35 : 0) + (root.pointerInside ? 0.12 : 0) + cohGlow;
            if (root.isCritical) {
                const th = Math.pow(Math.max(0, Math.sin(now * 3.93)), 6);
                coreR = 10 + th * 7;
                boost += th * 0.5;
            }
            const cg = c.createRadialGradient(fox * 0.4, foy * 0.4, 0, fox * 0.4, foy * 0.4, coreR + 14);
            cg.addColorStop(0, "rgba(255,255,255," + Math.min(0.95, 0.72 + boost).toFixed(3) + ")");
            cg.addColorStop(0.25, hexA(P.blob[0], Math.min(0.85, 0.5 + boost * 0.4)));
            cg.addColorStop(1, hexA(P.blob[0], 0));
            c.fillStyle = cg;
            c.beginPath(); c.arc(fox * 0.4, foy * 0.4, coreR + 14, 0, Math.PI * 2); c.fill();
            c.globalAlpha = Math.min(1, 0.85 + boost);
            c.fillStyle = "#ffffff";
            c.beginPath(); c.arc(fox * 0.4, foy * 0.4, 2.6, 0, Math.PI * 2); c.fill();
            c.globalAlpha = 1;

            // 6. onda de choque al responder (flanco de responseEnergy)
            const sage = now - root.shockT0;
            if (sage < 1.15) {
                c.globalAlpha = Math.sin(Math.PI * Math.min(1, sage / 1.15)) * 0.6;
                c.strokeStyle = "#bff6ff"; c.lineWidth = 1.6;
                c.beginPath(); c.arc(0, 0, 8 + sage * 78, 0, Math.PI * 2); c.stroke();
                c.globalAlpha = 1;
            }
        }
    }
}
