import QtQuick

// PulseCore v1 — mezcla Concepto 1 + Concepto 3 ("Identidad visual de Capsule").
// Ventana 180x180. Reemplazo directo de HudRing: misma interfaz pública.
// Swap en HudPanel.qml:   HudRing {   →   PulseCore {
// HudRing.qml queda intacto (puerto seguro: revertir es deshacer esa línea).
//
// C1 "El núcleo que respira": núcleo de luz fría con bordes analíticamente
// suaves (SDF aproximado con gradientes en capas), textura interna de flujo
// = pensamiento visible, respiro de luminancia ~5 s, anillo-cápsula fino que
// lleva la gramática de estados, foco de actividad ("mirada sin ojo").
// C3 "El pulso mínimo": el color dice qué, el ritmo dice cuánto urge —
// oscilación de luminancia + ondas expansibles cuando algo ocurre.
// v1.6: el cuerpo del núcleo es AURORA CIRCULAR — bandas con la paleta
// aurora (verde→cyan→violeta→magenta) fluyendo de lado a lado, recortadas
// en la silueta amorfa. La mente de Capsule está hecha de su propia aurora.
// v1.7: no franjas planas sino cintas de luz con bloom y fusión aditiva —
// el comportamiento de luz real de la aurora de las barras.
// v1.8: receta exacta de tus barras (drawCanvas.js): cintas RELLENAS con
// gradiente vertical (halo + núcleo), "lighter", doble seno; partículas
// con la receta de órbita libre de tu lanzador (contrarrotación + choque).
// v1.9: composición final — TU AURORA tal cual (fondo dentro del círculo,
// su movimiento lleva los estados) + NEBULOSA PENSANTE delante (volumen).
// v2.1: nido oscuro entre ambas capas — figura y fondo ya no se mezclan.
// v2.2: estados por postura física: atención, concentración, acción, liberación y tensión.
//
// Gramática de 7 estados, mapeada a las entradas reales del widget:
//   calma     = idle, sin severidad
//   despierto = pointerInside (el mouse lo despierta)
//   atento    = foco de atención activo (mirada o impulso)
//   pensando  = working (el asistente piensa)
//   listo     = flanco de responseEnergy (respuesta entregada: destello + ondas)
//   aviso     = severity "warning" (inquietud/asimetría, color sólo como acento)
//   crítico   = severity "critical" (tensión y ruptura del ritmo, sin faro periódico)
Item {
    id: root
    property bool motionAllowed:true
    property bool motionReady:false
    onMotionAllowedChanged: if(!motionAllowed&&motionReady) Qt.callLater(function(){
        if(root.motionAllowed)return
        root.flashT0=-10; root.shockT0=-10; root.waves=[]
        root.stateColor=root.stateColorTarget
        root.updateStateTargets()
        root.fluidLookX=0;root.fluidLookY=0;
        root.renderedConductionDrive=root.conductionDrive;
        root.requestPaint()
    })
    // ---- interfaz pública (idéntica a HudRing) ----
    property real cpu: 0
    property real mem: 0
    property real sweep: 0
    property real lookX: 0
    property real lookY: 0
    property string severity: ""   // "" | "info" | "warning" | "critical"
    property bool working: false
    property bool conductorStyle: false
    property real conductionDrive: 0
    property real conductionPhase: 0
    property real renderedConductionDrive:conductionDrive
    onConductionDriveChanged:renderedConductionDrive=conductionDrive
    Behavior on renderedConductionDrive { enabled: root.motionAllowed && root.lifeClock > 0; NumberAnimation { duration: 450; easing.type: Easing.InOutSine } }
    property bool pointerInside: false
    property string mode: "idle"   // idle | approval | waiting | error | working
    property real lifeClock: 0
    property real impulse: 0
    property real impulseProgress: 1
    property string impulseKind: "greet"
    property real responseEnergy: 0
    // Opcional: permite distinguir concentración mental de acción externa sin romper la interfaz actual.
    // Valores previstos: "thinking" | "acting". Si el backend no lo usa, working = thinking.
    property string activityKind: "thinking"
    readonly property color stateColorTarget: mode === "approval" ? "#ffd166" : mode === "error" ? "#e8ab77" : mode === "waiting" ? "#b095ee" : "#7feaf4"
    property color stateColor:stateColorTarget
    onStateColorTargetChanged:stateColor=stateColorTarget
    Behavior on stateColor { enabled:root.motionAllowed; ColorAnimation { duration: 420 } }
    implicitWidth: 180; implicitHeight: 180

    function requestPaint() { ringC.requestPaint(); coreC.requestPaint(); }

    // ---- estado interno ----
    property real focusAngle: 0.6   // punto de atención ("mirada sin ojo")
    property real focusT0: -10      // cuándo se activó el foco
    property real flashT0: -10      // destello "listo"
    property real shockT0: -10      // origen de la única onda física breve (resolución)
    property real lastRespE: 0
    // Mirada física: filtro sin sobrepaso. El centro no persigue al mouse;
    // esta dirección sólo deforma la materia.
    property real fluidLookX: 0
    property real fluidLookY: 0
    property string previousMode: "idle"
    property var waves: []          // {t0, color, speed, maxR, width}

    // ---- modo demo: recorre los 7 estados (calma, despierto, atento,
    // pensando, listo, aviso, crítico) para evaluarlos sin backend.
    // Activar: property bool demo: true. Por defecto apagado.
    property bool demo: false
    property int demoStep: 0
    readonly property bool effWorking: demo ? demoStep === 3 : working
    readonly property string effSeverity: demo ? (demoStep === 5 ? "warning" : demoStep === 6 ? "critical" : "") : severity
    readonly property bool effPointer: demo ? (demoStep === 1 || demoStep === 2) : pointerInside

    // ---- transiciones suaves de estado ----
    // Todo lo que depende del estado pasa por estas propiedades con Behavior:
    // ningún parámetro salta, todo se desliza (~900 ms). Las fases de las
    // ondas se acumulan por dt en el pintado: jamás hay salto de fase.
    property real smEnergy: 0
    property real smFlow: 1
    property real smMorph: 1
    property real smFocus: 0       // orientación corporal: atención, no velocidad
    property real smContract: 0    // concentración hacia dentro
    property real smOutward: 0     // acción hacia fuera
    property real smUnease: 0      // irregularidad corporal para problema/alerta
    property real sevMix: 0       // 0 normal, 1 warning, 2 critical
    Behavior on smEnergy { enabled:root.motionAllowed; NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    Behavior on smFlow { enabled:root.motionAllowed; NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    Behavior on smMorph { enabled:root.motionAllowed; NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    Behavior on smFocus { enabled:root.motionAllowed; NumberAnimation { duration: 520; easing.type: Easing.OutCubic } }
    Behavior on smContract { enabled:root.motionAllowed; NumberAnimation { duration: 720; easing.type: Easing.InOutCubic } }
    Behavior on smOutward { enabled:root.motionAllowed; NumberAnimation { duration: 620; easing.type: Easing.InOutCubic } }
    Behavior on smUnease { enabled:root.motionAllowed; NumberAnimation { duration: 650; easing.type: Easing.InOutQuad } }
    Behavior on sevMix { enabled:root.motionAllowed; NumberAnimation { duration: 800; easing.type: Easing.InOutQuad } }
    property var bandPh1: [0, 0, 0, 0]
    property var bandPh2: [0, 0, 0, 0]
    property var morphPh: [0, 0, 0]
    property real lastT: 0

    function updateStateTargets() {
        // LifeMotion ya entrega estados reales. Cada uno cambia POSTURA,
        // no sólo velocidad/color.
        // Derivar juntas las transiciones; las propiedades hermanas QML pueden
        // seguir en el valor anterior mientras se propaga la severidad.
        const currentSeverity = root.demo ? (root.demoStep===5?"warning":root.demoStep===6?"critical":"") : root.severity;
        const critical = currentSeverity === "critical";
        const warning = currentSeverity === "warning";
        const waiting = root.mode === "waiting";
        const receiving = root.mode === "receiving";
        const approval = root.mode === "approval";
        const error = root.mode === "error";
        const acting = root.mode === "working" || (root.effWorking && root.activityKind === "acting");
        const thinking = waiting || (root.effWorking && !acting && !receiving);

        smFocus = root.effPointer || root.isAttentive || waiting || approval ? 1.0 : 0.0;

        // waiting = concentración hacia dentro
        // receiving = el cuerpo se abre con la llegada real de texto
        // working = energía proyectada hacia fuera
        // approval = postura contenida/expectante
        smContract = waiting ? 1.0 : approval ? 0.46 : thinking ? 0.72 : (critical ? 0.72 : 0.0);
        smOutward = receiving ? (0.48 + 0.52 * root.responseEnergy) : acting ? 1.0 : 0.0;
        smUnease = critical ? 1.0 : warning ? 0.48 : error ? 0.72 : 0.0;

        smEnergy = receiving ? (0.24 + 0.34 * root.responseEnergy)
                 : acting ? 0.40
                 : waiting ? 0.14
                 : approval ? 0.10
                 : critical ? 0.30
                 : warning ? 0.12 : 0.0;

        smFlow = receiving ? 1.16
               : acting ? 1.28
               : waiting ? 0.76
               : approval ? 0.50
               : error ? 0.70
               : critical ? 1.12
               : warning ? 0.94 : 1.0;

        smMorph = receiving ? 1.14
                : acting ? 1.20
                : waiting ? 0.66
                : approval ? 0.82
                : error ? 1.22
                : critical ? 1.34
                : warning ? 1.08 : 1.0;

        sevMix = critical ? 2 : warning ? 1 : 0;
    }

    function mixHex(h1, h2, t) {
        const r1 = parseInt(h1.substring(1, 3), 16), g1 = parseInt(h1.substring(3, 5), 16), b1 = parseInt(h1.substring(5, 7), 16);
        const r2 = parseInt(h2.substring(1, 3), 16), g2 = parseInt(h2.substring(3, 5), 16), b2 = parseInt(h2.substring(5, 7), 16);
        const r = Math.round(r1 + (r2 - r1) * t), g = Math.round(g1 + (g2 - g1) * t), b = Math.round(b1 + (b2 - b1) * t);
        return "#" + ((1 << 24) + (r << 16) + (g << 8) + b).toString(16).slice(1);
    }

    Component.onCompleted:{stateColor=stateColorTarget;updateStateTargets();motionReady=true}

    readonly property bool isInfo: effSeverity === "info"
    readonly property bool isWarning: effSeverity === "warning"
    readonly property bool isCritical: effSeverity === "critical"
    // "atento": hay un foco de atención reciente o la mirada se mueve
    readonly property bool isAttentive: (root.lifeClock - root.focusT0) < 6

    function pal() {
        if (root.isInfo) return { glow: "#7fb8ff", mid: "#5a8aff", ring: "rgba(170,210,255,0.6)",
            wave: "#a8d0ff", deep: "#0a1420", spark: "#d8ecff" };
        // mezcla eased normal→warning→critical (sevMix lleva Behavior)
        const t1 = Math.min(1, Math.max(0, root.sevMix));
        const t2 = Math.min(1, Math.max(0, root.sevMix - 1));
        const glow = mixHex(mixHex("#4dd9ff", "#ffb02e", t1), "#ff5a5a", t2);
        const mid = mixHex(mixHex("#a666ff", "#ff8a3d", t1), "#ff8a5a", t2);
        return { glow: glow, mid: mid, ring: hexA(glow, 0.7),
            wave: mixHex(mixHex("#bff6ff", "#ffcf6e", t1), "#ff6a5a", t2),
            deep: "#08131c", spark: mixHex(mixHex("#e6c8ff", "#ffe9b0", t1), "#ffd166", t2) };
    }

    function hexA(hex, a) {
        const r = parseInt(hex.substring(1, 3), 16);
        const g = parseInt(hex.substring(3, 5), 16);
        const b = parseInt(hex.substring(5, 7), 16);
        return "rgba(" + r + "," + g + "," + b + "," + a.toFixed(3) + ")";
    }

    function pushWave(color, speed, maxR, width) {
        if(!root.motionAllowed)return;
        root.waves.push({ t0: root.lifeClock, color: color, speed: speed, maxR: maxR, width: width });
        if (root.waves.length > 12) root.waves.shift();
    }

    function clearReady() {
        root.flashT0 = -10; root.shockT0 = -10; root.waves = [];
        coreC.requestPaint();
    }

    function fireReady() {
        if(!root.motionAllowed)return;
        // "listo": liberación breve. Una sola onda tenue; luego vuelve a respirar.
        root.flashT0 = root.lifeClock;
        root.shockT0 = root.lifeClock;
        pushWave("#9affc3", 78, 74, 1.5);
    }

    onResponseEnergyChanged: {
        root.lastRespE = root.responseEnergy;
        if (root.mode === "receiving") updateStateTargets();
        coreC.requestPaint();
    }
    onWorkingChanged: {
        if (root.working) { root.focusAngle = 0; root.focusT0 = root.lifeClock; }
        updateStateTargets();
        coreC.requestPaint();
    }
    onEffSeverityChanged: { updateStateTargets(); ringC.requestPaint(); coreC.requestPaint(); }
    onSevMixChanged: ringC.requestPaint()
    onModeChanged: {
        root.previousMode = root.mode;
        updateStateTargets();
        ringC.requestPaint();
        coreC.requestPaint();
    }
    onActivityKindChanged: { updateStateTargets(); coreC.requestPaint(); }
    onStateColorChanged: ringC.requestPaint()
    onPointerInsideChanged: { updateStateTargets(); coreC.requestPaint(); }
    onIsAttentiveChanged: { updateStateTargets(); coreC.requestPaint(); }
    onLifeClockChanged: {
        if(!root.motionAllowed)return
        const tx = root.effPointer ? root.lookX : 0.0
        const ty = root.effPointer ? root.lookY : 0.0
        // ~0.25–0.35 s visual lag at the normal UI tick; monotonic, no overshoot.
        const follow = root.effPointer ? 0.105 : 0.045
        root.fluidLookX += (tx - root.fluidLookX) * follow
        root.fluidLookY += (ty - root.fluidLookY) * follow
        coreC.requestPaint()
    }
    onLookXChanged: {
        if (root.pointerInside) root.focusT0 = root.lifeClock
    }
    onLookYChanged: {
        if (root.pointerInside) root.focusT0 = root.lifeClock
    }
    onImpulseChanged: {
        // cualquier impulso (saludo, tipeo, envío) orienta la atención
        if (root.impulse > 0.05) { root.focusAngle = 0; root.focusT0 = root.lifeClock; }
    }

    // Aviso/crítico ya no usan faros periódicos: la gravedad vive en la postura del cuerpo.
    // demo: un estado cada 4 s
    Timer {
        running: root.demo && root.visible && root.motionAllowed
        repeat: true
        interval: 4000
        onTriggered: {
            root.demoStep = (root.demoStep + 1) % 7
            const s = root.demoStep
            if (s === 1 || s === 2 || s === 3) {
                root.focusAngle = (s === 1 || s === 2) ? 0.35 : 0
                root.focusT0 = root.lifeClock
            } else if (s === 5 || s === 6) {
                root.focusAngle = 0
            }
            if (s === 4) root.fireReady()
            updateStateTargets()
            ringC.requestPaint()
        }
    }

    // ---- anillo-cápsula (pintado una vez) ----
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
            if (root.isCritical) {
                c.globalAlpha = 0.5;
                c.beginPath(); c.arc(0, 0, 79, 0, Math.PI * 2); c.stroke();
                c.globalAlpha = 1;
            }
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

    // ---- núcleo + pulsos (dinámico) ----
    Canvas {
        id: coreC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const side = Math.min(width, height);
            c.translate(width / 2, height / 2); c.scale(side / 180, side / 180);
            const now = root.lifeClock;
            const P = pal();

            // respiro de luminancia ~5 s (C1); en crítico lo pisa el doble pulso
            const breath = Math.sin(now * Math.PI * 2 / 5.0);
            // dt + fases acumuladas: el movimiento nunca salta aunque el estado cambie
            let dt = now - root.lastT;
            root.lastT = now;
            if (!(dt > 0 && dt < 0.25)) dt = 0.033;
            root.morphPh[0] += dt * 0.9 * root.smMorph;
            root.morphPh[1] += dt * 0.63 * root.smMorph;
            root.morphPh[2] += dt * 0.41 * root.smMorph;
            const sevT1 = Math.min(1, Math.max(0, root.sevMix));
            const sevT2 = Math.min(1, Math.max(0, root.sevMix - 1));
            // doble pulso crítico mezclado suavemente (nada aparece de golpe)
            const cph = (now % 1.4) / 1.4;
            const cth = (cph < 0.14 ? Math.exp(-cph * 22) : 0)
                      + (cph >= 0.24 && cph < 0.42 ? Math.exp(-(cph - 0.24) * 22) : 0);
            const calmR = 40 + breath * 2.5;
            // THINKING = inhalación/concentración. ACTING = leve expansión hacia fuera.
            // CRITICAL rompe el ritmo, pero no sustituye el cuerpo por un faro rojo.
            const critR = 38 + cth * 4;
            let coreR = calmR - root.smContract * 4.2 + root.smOutward * 2.4;
            coreR = coreR + (critR - coreR) * sevT2 * 0.55;
            const calmLum = 0.72 + breath * 0.20 + root.smFocus * 0.06 + root.smOutward * 0.08;
            let lum = calmLum + ((0.78 + cth * 0.20) - calmLum) * sevT2;

            // Orientación física del mismo cuerpo. Nunca es una mirada aleatoria.
            const lookMag = Math.min(1, Math.sqrt(root.fluidLookX * root.fluidLookX + root.fluidLookY * root.fluidLookY));
            const lookAngle = lookMag > 0.015 ? Math.atan2(root.fluidLookY, root.fluidLookX) : root.focusAngle;
            // El centro queda casi clavado. Sólo cede una fracción de píxel.
            const centerYield = 0.85 * root.smFocus * lookMag * (1 - root.smContract * 0.35);
            const postureFx = Math.cos(lookAngle) * centerYield;
            const postureFy = Math.sin(lookAngle) * centerYield;
            // La "curiosidad" vive en la deformación: el lado que mira se estira
            // y el opuesto se recoge suavemente.
            const lookDeform = 0.205 * root.smFocus * lookMag * (1 - root.smContract * 0.25);

            // 1. AURORA DE LOS WIDGETS — fondo dentro del círculo, detrás de la nebulosa.
            //    Tu receta de drawCanvas.js tal cual: cintas rellenas con gradiente
            //    vertical (halo + núcleo), fusión aditiva "lighter", doble seno.
            //    Su MOVIMIENTO lleva los estados: calma = deriva lenta,
            //    pensando = corriente rápida y amplia, aviso = ámbar pulsante,
            //    crítico = agitado y rojo.
            const aurH = 180;
            c.save();
            c.beginPath(); c.arc(0, 0, 80, 0, Math.PI * 2); c.clip();
            c.globalCompositeOperation = "lighter";
            const aBands = [
                { col: "#40FFA6", base: 0.74, thick: 0.36, f1: 0.035, s1: 0.90, f2: 0.073, s2: 0.55, p1: 0.0, p2: 1.7 },
                { col: "#4DD9FF", base: 0.60, thick: 0.32, f1: 0.028, s1: 0.70, f2: 0.063, s2: 0.80, p1: 2.1, p2: 0.4 },
                { col: "#A666FF", base: 0.46, thick: 0.30, f1: 0.040, s1: 1.10, f2: 0.053, s2: 0.62, p1: 4.2, p2: 2.9 },
                { col: "#FF66D9", base: 0.32, thick: 0.28, f1: 0.032, s1: 0.85, f2: 0.080, s2: 0.95, p1: 1.2, p2: 5.1 }
            ];
            // energía del estado: en los widgets viene del audio; aquí del estado.
            // Tu fórmula exacta de drawCanvas.js para alfa y amplitud.
            // tu fórmula exacta, con energía eased, fases acumuladas y más transparencia
            const alpha = (0.20 + 0.55 * Math.min(1, root.smEnergy * 1.5 + 0.10)) * 0.6;
            for (let bi = 0; bi < aBands.length; bi++) {
                const bd = aBands[bi];
                root.bandPh1[bi] += dt * bd.s1 * root.smFlow;
                root.bandPh2[bi] += dt * bd.s2 * root.smFlow;
                const idleAmp = 0.05 + 0.03 * Math.sin(now * 0.6 + bd.p2);
                let amp = aurH * Math.max(idleAmp, 0.06 + 0.24 * root.smEnergy);
                amp *= 1 + 0.10 * sevT1 * Math.sin(now * Math.PI * 2 / 3.2);
                const drift = Math.sin(now * 0.4 + bd.p1) * aurH * 0.045;
                const baseY = (bd.base - 0.5) * aurH + drift;
                const yAt = function(x) {
                    return baseY + Math.sin(x * bd.f1 + root.bandPh1[bi] + bd.p1) * amp
                                 + Math.sin(x * bd.f2 - root.bandPh2[bi] + bd.p2) * amp * 0.45;
                };
                // Fundir también los velos internos; capas de baja opacidad
                // eliminan los cantos duros de las dos bandas anteriores.
                const bPasses = root.conductorStyle ? [[2.35,.055],[2.05,.075],[1.75,.09],[1.45,.12],
                                 [1.18,.15],[.92,.18],[.68,.18],[.43,.16]] : [[2.1, 0.38], [1.0, 1.0]];
                for (let pi = 0; pi < bPasses.length; pi++) {
                    const half = (aurH * bd.thick * bPasses[pi][0]) / 2;
                    const a = Math.min(1, alpha * bPasses[pi][1]);
                    const R = amp * 1.5 + half;
                    const gy0 = baseY - R, gy1 = baseY + R;
                    const g = c.createLinearGradient(0, gy0, 0, gy1);
                    const cPos = Math.min(0.98, Math.max(0.02, (baseY - gy0) / Math.max(1, gy1 - gy0)));
                    g.addColorStop(0, hexA(bd.col, 0));
                    g.addColorStop(Math.max(0, cPos * 0.55), hexA(bd.col, a * 0.5));
                    g.addColorStop(cPos, hexA(bd.col, a));
                    g.addColorStop(Math.min(1, cPos + (1 - cPos) * 0.45), hexA(bd.col, a * 0.5));
                    g.addColorStop(1, hexA(bd.col, 0));
                    c.fillStyle = g;
                    c.beginPath();
                    const x0 = -90, x1 = 90;
                    let first = true;
                    for (let x = x0; x <= x1; x += 3) {
                        if (first) { c.moveTo(x, yAt(x) - half); first = false; }
                        else { c.lineTo(x, yAt(x) - half); }
                    }
                    for (let x = x1; x >= x0; x -= 3) { c.lineTo(x, yAt(x) + half); }
                    c.closePath(); c.fill();
                }
            }
            c.globalCompositeOperation = "source-over";
            // velo de severidad sobre la aurora (la tiñe sin matarla)
            c.beginPath(); c.arc(0, 0, 80, 0, Math.PI * 2);
            const washA = 0.14 * sevT2 + 0.08 * sevT1 * (1 - sevT2);
            if (washA > 0.004) { c.fillStyle = hexA(mixHex("#ffb02e", "#ff5a5a", sevT2), washA); c.fill(); }
            else if (root.isInfo) { c.fillStyle = "rgba(127,184,255,0.14)"; c.fill(); }
            // fundido del borde: la aurora se disuelve hacia el anillo
            c.globalCompositeOperation = "destination-in";
            const fade = c.createRadialGradient(0, 0, 58, 0, 0, 80);
            fade.addColorStop(0, "rgba(0,0,0,1)");
            fade.addColorStop(1, "rgba(0,0,0,0)");
            c.fillStyle = fade;
            c.fillRect(-90, -90, 180, 180);
            c.restore();

            // nido oscuro: separa la nebulosa de la aurora para que se distingan.
            // La nebulosa vive en la oscuridad, la aurora respira alrededor.
            const nest = c.createRadialGradient(0, 0, coreR * 0.3, 0, 0, coreR * 1.45);
            nest.addColorStop(0, root.conductorStyle ? "rgba(4,10,16,0.28)" : "rgba(4,10,16,0.92)");
            nest.addColorStop(0.7, root.conductorStyle ? "rgba(4,10,16,0.10)" : "rgba(4,10,16,0.55)");
            nest.addColorStop(1, "rgba(4,10,16,0)");
            c.fillStyle = nest;
            c.beginPath(); c.arc(0, 0, coreR * 1.45, 0, Math.PI * 2); c.fill();

            // Aurora como conductor: el núcleo recibe y transmite a la vez.
            // La energía visual depende de actividad, nunca de un progreso ficticio.
            const conduction = root.conductorStyle && root.working && root.mode === "working" && root.severity === "" ? Math.max(0,Math.min(1,root.renderedConductionDrive)) : 0;
            if (conduction > 0.001) {
                const breath = .68 + .32 * (.5 + .5*Math.cos(root.conductionPhase));
                for (const side of [-1,1]) {
                    const wave = .5 + .5*Math.cos(root.conductionPhase - (side>0?.52:-.38));
                    const offset=side*(coreR*(.18+.22*wave));
                    const y=coreR*.16*Math.sin(root.conductionPhase*.5+side*.65);
                    const spread=coreR*(1.24+.22*wave);
                    const g=c.createRadialGradient(offset,y,0,offset,y,spread);
                    const hue=side<0 ? "#40ffa6" : "#b398ff";
                    g.addColorStop(0,hexA(hue,.29*conduction*breath));
                    g.addColorStop(.38,hexA(hue,.17*conduction*breath));
                    g.addColorStop(1,hexA(hue,0));
                    c.fillStyle=g; c.beginPath();c.arc(offset,y,spread,0,Math.PI*2);c.fill();
                }
            }

            // 2. NEBULOSA PENSANTE — delante de la aurora: forma amorfa con volumen.
            //    Meseta luminosa (el brillo plano se lee como masa) + filo que la recorta.
            function traceBlob() {
                c.beginPath();
                for (let i = 0; i <= 64; i++) {
                    const a2 = i / 64 * Math.PI * 2;
                    const unease = root.smUnease;
                    const towardLook = Math.cos(a2 - lookAngle);
                    const directional = lookDeform * towardLook;
                    const rr = coreR * (1 + directional
                                          + (0.13 + 0.025 * unease) * Math.sin(3 * a2 + root.morphPh[0])
                                          + (0.08 + 0.018 * unease) * Math.sin(4 * a2 - root.morphPh[1])
                                          + (0.05 + 0.028 * unease) * Math.sin(7 * a2 + root.morphPh[2])
                                          + 0.018 * unease * Math.sin(11 * a2 + now * 1.7));
                    const px = postureFx + Math.cos(a2) * rr, py = postureFy + Math.sin(a2) * rr;
                    if (i === 0) c.moveTo(px, py); else c.lineTo(px, py);
                }
                c.closePath();
            }
            traceBlob();
            const body = c.createRadialGradient(postureFx * 0.35, postureFy * 0.35, 0, postureFx * 0.35, postureFy * 0.35, coreR * 1.15);
            body.addColorStop(0, "rgba(234,247,255," + (root.conductorStyle ? Math.min(0.94, lum + 0.07 + conduction*.10) : Math.min(0.98, lum + 0.18)).toFixed(3) + ")");
            body.addColorStop(0.5, hexA(P.glow, root.conductorStyle ? Math.min(0.78, lum * 0.74 + conduction*.12*(.72+.28*(.5+.5*Math.cos(root.conductionPhase)))) : Math.min(0.95, lum + 0.05)));
            body.addColorStop(0.75, hexA(P.glow, root.conductorStyle ? 0.48 : 0.8));
            body.addColorStop(root.conductorStyle ? 0.88 : 0.9, hexA(P.mid, root.conductorStyle ? 0.12 : 0.55));
            body.addColorStop(1, hexA(P.mid, root.conductorStyle ? 0.0 : 0.15));
            c.fillStyle = body;
            c.fill();
            traceBlob();
            if (!root.conductorStyle) { c.strokeStyle = hexA(P.glow, 0.85); c.lineWidth = 1.8; c.stroke(); }

            // 3. PARTICULAS ESTILO LANZADOR: órbita libre, contrarrotación,
            //    radio pulsante, halo + núcleo, onda de choque en eventos.
            {
                const nP = 26;
                const pPhase = now * (Math.PI * 2 / 16) * (1.0 + root.smOutward * 0.38 - root.smContract * 0.18);
                const shockAge = now - root.shockT0;
                const tints = ["#eaffff", "#e6c8ff", "#d2fff4"];
                for (let i = 0; i < nP; i++) {
                    const a = i / nP * Math.PI * 2;
                    const dir = (i % 2 === 0) ? 1 : -1;
                    const orbit = a + pPhase * dir;
                    const naturalR = 20 + 10 * Math.sin(a * 3 + pPhase * 2) - root.smContract * 3.2 + root.smOutward * 5.0;
                    const stagger = (i % 7) * 0.05;
                    const sh = shockAge < 1.4
                        ? Math.max(0, Math.sin(Math.PI * Math.min(1, Math.max(0, shockAge - stagger) / 1.0)))
                        : 0;
                    const elastic = sh > 0 ? Math.sin(shockAge * 14 + i * 1.3) * sh * 4 : 0;
                    const r = naturalR + sh * 16 + elastic;
                    const tang = sh * 0.25 * Math.sin(i * 2.3);
                    const px = Math.cos(orbit + tang) * r + Math.cos(lookAngle) * lookMag * root.smFocus * 1.15;
                    const py = Math.sin(orbit + tang) * r + Math.sin(lookAngle) * lookMag * root.smFocus * 1.15;
                    const tw = 0.4 + 0.6 * Math.abs(Math.sin(now * 1.7 + i * 2.1));
                    const bright = tw * (0.72 + root.smOutward * 0.28 + root.smContract * 0.08);
                    c.fillStyle = tints[i % 3];
                    c.globalAlpha = (root.conductorStyle ? 0.11 : 0.14) * bright;
                    c.beginPath(); c.arc(px, py, 5.2, 0, Math.PI * 2); c.fill();
                    c.globalAlpha = Math.min(1, (root.conductorStyle ? 0.46 : 0.7) * bright + sh * 0.3);
                    c.beginPath(); c.arc(px, py, 2.0 + (i % 3) * 0.5, 0, Math.PI * 2); c.fill();
                }
                c.globalAlpha = 1;
            }

            // punto caliente: el centro dentro del halo
            c.fillStyle = "#ffffff";
            c.globalAlpha = Math.min(1, lum + 0.1);
            c.beginPath(); c.arc(Math.cos(lookAngle) * lookMag * root.smFocus * 1.4, Math.sin(lookAngle) * lookMag * root.smFocus * 1.4, 4, 0, Math.PI * 2); c.fill();
            c.globalAlpha = 1;

            // 4. destello "listo" (C3): la respuesta llegó
            const fage = now - root.flashT0;
            if (fage < 1.0) {
                c.globalAlpha = Math.max(0, 0.32 * (1 - fage));
                const fg = c.createRadialGradient(0, 0, 0, 0, 0, coreR + 8);
                fg.addColorStop(0, "rgba(154,255,195,0.72)");
                fg.addColorStop(1, "rgba(125,255,176,0)");
                c.fillStyle = fg;
                c.beginPath(); c.arc(0, 0, coreR + 8, 0, Math.PI * 2); c.fill();
                c.globalAlpha = 1;
            }

            // 5. ondas expansibles (C3): el color dice qué, el ritmo dice cuánto urge
            const keep = [];
            for (const w of root.waves) {
                const age = now - w.t0;
                if (age < 0) { keep.push(w); continue; }  // onda programada (2ª de "listo")
                const r = coreR * 0.85 + age * w.speed;
                if (r > w.maxR) continue;
                keep.push(w);
                c.globalAlpha = Math.max(0, 0.6 * (1 - r / w.maxR));
                c.strokeStyle = w.color; c.lineWidth = w.width;
                c.beginPath(); c.arc(0, 0, r, 0, Math.PI * 2); c.stroke();
            }
            c.globalAlpha = 1;
            root.waves = keep;
        }
    }
}
