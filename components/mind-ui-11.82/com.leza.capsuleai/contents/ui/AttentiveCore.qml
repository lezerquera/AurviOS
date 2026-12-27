import QtQuick

// AttentiveCore v1 — "cyber conciencia" para la tira del panel (40x40).
// Reemplazo directo de StripEye: misma interfaz pública
// (running, excited, severity, working).
// En Presence.qml, cambiar una sola línea:
//     StripEye {      →      AttentiveCore {
// StripEye.qml queda intacto: revertir es deshacer esa línea.
//
// Todo por transformación (posición/escala/opacidad),
// sin repintado continuo. Anillo, disco y brillos se pintan una sola vez
// (los brillos se repintan solo al cambiar la severidad).
//
// Gramática de reacción en 3 tiempos: orientar → evaluar → reposar.
// La severidad es gesto + ritmo, no solo color.
//
// NOTA: no animar root.scale — Presence.qml lo controla desde fuera
// (press/attention). La respiración va en el item interno "core".
Item {
    id: root
    property bool running: true
    property bool excited: false
    property string severity: ""   // "" | "info" | "warning" | "critical"
    property bool working: false

    // ---- estado interno (no tocar desde fuera) ----
    property real assessScale: 1
    property real rhythmScale: 1
    property real lidY: -40
    property real flowPhase: 0
    property real reactDx: 0
    property real reactDy: 0

    readonly property bool isInfo: severity === "info"
    readonly property bool isWarning: severity === "warning"
    readonly property bool isCritical: severity === "critical"

    readonly property var blobColors: isCritical ? ["#ff5a5a", "#ff8a5a", "#ffd166"]
        : isWarning ? ["#ffb02e", "#ff8a3d", "#ffd166"]
        : isInfo ? ["#7fb8ff", "#5a8aff", "#a8d8ff"]
        : ["#4dd9ff", "#a666ff", "#ff66d9"]
    readonly property string ringColor: isCritical ? "rgba(255,150,150,0.8)"
        : isWarning ? "rgba(255,200,110,0.75)"
        : isInfo ? "rgba(170,210,255,0.55)"
        : "rgba(140,220,235,0.55)"
    readonly property string discColor: isCritical ? "#200d0d"
        : isWarning ? "#1d1508"
        : isInfo ? "#0d1a2e" : "#0b1622"
    readonly property int flowDuration: isCritical ? 2400
        : isWarning ? 5200
        : root.working ? 2600
        : root.excited ? 6000 : 9000

    function hexA(hex, a) {
        const r = parseInt(hex.substring(1, 3), 16);
        const g = parseInt(hex.substring(3, 5), 16);
        const b = parseInt(hex.substring(5, 7), 16);
        return "rgba(" + r + "," + g + "," + b + "," + a + ")";
    }

    function paintBlob(cv, idx) {
        const c = cv.getContext("2d");
        c.reset();
        const col = root.blobColors[idx];
        const g = c.createRadialGradient(12, 8, 1, 12, 8, 11);
        g.addColorStop(0, hexA(col, 0.5));
        g.addColorStop(1, hexA(col, 0));
        c.fillStyle = g;
        c.fillRect(0, 0, cv.width, cv.height);
    }

    // Mirada: un vistazo suave a (x, y).
    function glance(x, y, dur) {
        gxAnim.stop(); gyAnim.stop();
        gxAnim.duration = dur; gyAnim.duration = dur;
        gxAnim.to = x; gyAnim.to = y;
        gxAnim.start(); gyAnim.start();
    }
    NumberAnimation { id: gxAnim; target: gazeT; property: "x"; duration: 170; easing.type: Easing.OutCubic }
    NumberAnimation { id: gyAnim; target: gazeT; property: "y"; duration: 170; easing.type: Easing.OutCubic }

    // Gramática orientar → evaluar → reposar.
    function react(dx, dy) {
        if (!root.running || reactAnim.running) return;
        root.reactDx = dx; root.reactDy = dy;
        reactAnim.start();
    }
    SequentialAnimation {
        id: reactAnim
        ScriptAction { script: glance(root.reactDx, root.reactDy, 150) }
        NumberAnimation { target: root; property: "assessScale"; to: 0.8; duration: 130 }
        PauseAnimation { duration: 340 }
        ScriptAction { script: glance(0, 0, 520) }
        NumberAnimation { target: root; property: "assessScale"; to: 1; duration: 420 }
    }

    onWorkingChanged: {
        flowAnim.restart();
        baseC.requestPaint();
        if (root.working) react(3.2, -2.6);   // vistazo "leyendo"
    }
    onSeverityChanged: {
        baseC.requestPaint();
        blobA.requestPaint(); blobB.requestPaint(); blobC.requestPaint();
        flowAnim.restart();
        warnPulse.stop(); critPulse.stop();
        root.rhythmScale = 1;
        if (root.isCritical) react(0, 0);        // clava la mirada al frente
        else if (root.isWarning) react(-3.4, 1.2);
    }
    onExcitedChanged: { flowAnim.restart(); }

    // ---- núcleo (respira; el párpado va fuera para no respirar con él) ----
    Item {
        id: core
        anchors.fill: parent

        SequentialAnimation on scale {
            loops: Animation.Infinite
            running: root.running
            NumberAnimation { from: 1.0; to: 1.035; duration: 2500; easing.type: Easing.InOutSine }
            NumberAnimation { from: 1.035; to: 1.0; duration: 2500; easing.type: Easing.InOutSine }
        }

        // Anillo cápsula + disco iris (pintado una vez).
        Canvas {
            id: baseC
            anchors.fill: parent
            onPaint: {
                const c = getContext("2d"); c.reset();
                const cx = 20, cy = 20;
                c.fillStyle = root.discColor;
                c.beginPath(); c.arc(cx, cy, 15, 0, Math.PI * 2); c.fill();
                c.strokeStyle = root.ringColor; c.lineWidth = 1.5;
                c.beginPath(); c.arc(cx, cy, 19, 0, Math.PI * 2); c.stroke();
                c.strokeStyle = "rgba(255,255,255,0.10)"; c.lineWidth = 1;
                c.beginPath(); c.arc(cx, cy, 15, 0, Math.PI * 2); c.stroke();
            }
        }

        // Flujo aurora: 3 brillos pintados una vez, oscilando de lado a lado.
        NumberAnimation {
            id: flowAnim
            target: root
            property: "flowPhase"
            from: 0; to: 6.2831853
            duration: root.flowDuration
            loops: Animation.Infinite
            running: root.running
        }
        Canvas {
            id: blobA
            width: 24; height: 16
            x: 8 + Math.sin(root.flowPhase) * 5
            y: 12 + Math.cos(root.flowPhase * 0.7) * 2
            opacity: root.working ? 0.95 : 0.7
            onPaint: paintBlob(blobA, 0)
        }
        Canvas {
            id: blobB
            width: 24; height: 16
            x: 8 + Math.sin(root.flowPhase + 2.1) * 5.5
            y: 12 + Math.cos(root.flowPhase * 0.75 + 1.3) * 2.2
            opacity: root.working ? 0.95 : 0.7
            onPaint: paintBlob(blobB, 1)
        }
        Canvas {
            id: blobC
            width: 24; height: 16
            x: 8 + Math.sin(root.flowPhase + 4.2) * 4.5
            y: 12 + Math.cos(root.flowPhase * 0.65 + 2.6) * 2
            opacity: root.working ? 0.95 : 0.7
            onPaint: paintBlob(blobC, 2)
        }

        // Pupilo: el núcleo de mirada.
        Item {
            id: pupil
            anchors.centerIn: parent
            width: 8; height: 8
            transform: Translate { id: gazeT; x: 0; y: 0 }
            scale: root.assessScale * root.rhythmScale
            property real pr: root.isCritical ? 3 : root.isWarning ? 3.6 : 4
            Rectangle {
                width: pupil.pr * 2; height: pupil.pr * 2
                anchors.centerIn: parent
                radius: width / 2
                color: root.isCritical ? "#ffd9d0"
                     : root.isWarning ? "#ffe9b8"
                     : root.isInfo ? "#eaf4ff" : "#efffff"
                opacity: (root.excited || root.working) ? 1.0 : 0.94
            }
            Rectangle {
                width: 3; height: 3
                anchors.centerIn: parent
                radius: 1.5
                color: "#ffffff"
                opacity: 0.9
            }
        }
    }

    // ---- párpado (fuera del núcleo) ----
    Rectangle {
        id: lid
        width: 40; height: 40
        y: root.lidY
        radius: 20
        color: "#05090f"
    }
    SequentialAnimation {
        id: blinkAnim
        NumberAnimation { target: root; property: "lidY"; to: 0; duration: 90; easing.type: Easing.InQuad }
        PauseAnimation { duration: 60 }
        NumberAnimation { target: root; property: "lidY"; to: -40; duration: 140; easing.type: Easing.OutQuad }
    }
    Timer {
        id: blinkTimer
        running: root.running && !root.isCritical   // en critical: ojo abierto de par en par
        repeat: true
        interval: 7000
        onTriggered: {
            interval = root.isWarning ? 3200 + Math.random() * 2200
                     : root.working ? 9000 + Math.random() * 3000
                     : 6000 + Math.random() * 3500;
            blinkAnim.start();
        }
    }

    // ---- sacadas ociosas: la mirada propia ----
    Timer {
        id: saccadeTimer
        running: root.running
        repeat: true
        interval: 4000
        onTriggered: {
            interval = root.working ? 700 + Math.random() * 800
                     : root.excited ? 1800 + Math.random() * 1800
                     : 3000 + Math.random() * 4000;
            if (reactAnim.running) return;   // no interrumpir una reacción
            const r = root.working ? 3.2 : 5;
            glance((Math.random() * 2 - 1) * r, (Math.random() * 2 - 1) * r, 170);
        }
    }

    // ---- ritmo de severidad (gesto + ritmo, no solo color) ----
    SequentialAnimation {   // warning: oleaje lento
        id: warnPulse
        loops: Animation.Infinite
        running: root.running && root.isWarning && !root.isCritical
        NumberAnimation { target: root; property: "rhythmScale"; from: 1.0; to: 1.16; duration: 600; easing.type: Easing.InOutSine }
        NumberAnimation { target: root; property: "rhythmScale"; from: 1.16; to: 1.0; duration: 600; easing.type: Easing.InOutSine }
    }
    SequentialAnimation {   // critical: doble latido
        id: critPulse
        loops: Animation.Infinite
        running: root.running && root.isCritical
        NumberAnimation { target: root; property: "rhythmScale"; to: 1.14; duration: 140 }
        NumberAnimation { target: root; property: "rhythmScale"; to: 1.04; duration: 110 }
        NumberAnimation { target: root; property: "rhythmScale"; to: 1.14; duration: 140 }
        NumberAnimation { target: root; property: "rhythmScale"; to: 1.0; duration: 240 }
    }
}
