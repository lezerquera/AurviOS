import QtQuick

// Ojo compacto JARVIS para la tira del panel (40x40).
// Cada Canvas se pinta una sola vez; la animación es por transformación
// (rotación/escala), sin repintado continuo.
//
// v0.7.0: semáforo de severidad del vigía (autorizado por el usuario).
// severity: "" (normal, intacto) | "info" (azul frío, calmo)
//           | "warning" (ámbar urgente) | "critical" (rojo urgente).
Item {
    id: root
    property bool running: true
    property bool excited: false
    property string severity: ""
    property bool working: false
    // v0.7.2: working = el asistente está pensando. Estado inconfundible
    // (barrido rápido + núcleo que late fuerte); la animación normal
    // queda intacta cuando es false.
    // v0.7.5: working también se refleja AL INSTANTE en color/brillo
    // (antes solo cambiaba la duración de animaciones en curso, que en QML
    // no aplica hasta terminar el ciclo — con respuestas de 1-2 s el cambio
    // nunca llegaba a verse). La severidad del vigía tiene prioridad.
    onSeverityChanged: { haloC.requestPaint(); arcsC.requestPaint(); sweepC.requestPaint() }
    // v0.7.7: "más movimiento al pensar" (Luis) — reiniciar las animaciones
    // hace el cambio de velocidad instantáneo, porque QML no aplica un
    // duration nuevo hasta que termina el ciclo en curso.
    onWorkingChanged: {
        sweepRot.restart(); arcsRot.restart(); matterMotion.restart();
        haloC.requestPaint(); arcsC.requestPaint(); sweepC.requestPaint()
    }

    // Halo + ticks gruesos + anillo interior (estático).
    Canvas {
        id: haloC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const cx = width / 2, cy = height / 2;
            const S = root.severity;
            const W = root.working && S === "";
            const halo = S === "critical" ? "rgba(255,90,90,0.38)"
                       : S === "warning"  ? "rgba(255,176,66,0.38)"
                       : S === "info"     ? "rgba(120,180,255,0.22)"
                       : W                ? "rgba(150,245,255,0.50)"
                       :                    "rgba(84,232,242,0.30)";
            const haloEdge = S === "critical" ? "rgba(255,90,90,0)"
                         : S === "warning"  ? "rgba(255,176,66,0)"
                         : S === "info"     ? "rgba(120,180,255,0)"
                         : W                ? "rgba(150,245,255,0)"
                         :                    "rgba(84,232,242,0)";
            const g = c.createRadialGradient(cx, cy, 4, cx, cy, 20);
            g.addColorStop(0, halo);
            g.addColorStop(1, haloEdge);
            c.fillStyle = g;
            c.beginPath(); c.arc(cx, cy, 20, 0, Math.PI * 2); c.fill();
            c.strokeStyle = S === "critical" ? "rgba(255,150,150,0.7)"
                          : S === "warning"  ? "rgba(255,200,110,0.7)"
                          : S === "info"     ? "rgba(170,210,255,0.55)"
                          : W                ? "rgba(215,250,255,0.9)"
                          :                    "rgba(140,220,235,0.55)";
            c.lineWidth = 2;
            for (let i = 0; i < 24; i++) {
                const a = i / 24 * Math.PI * 2;
                c.beginPath();
                c.moveTo(cx + Math.cos(a) * 16.5, cy + Math.sin(a) * 16.5);
                c.lineTo(cx + Math.cos(a) * 19, cy + Math.sin(a) * 19);
                c.stroke();
            }
            c.strokeStyle = S === "critical" ? "rgba(255,90,90,0.45)"
                          : S === "warning"  ? "rgba(255,176,66,0.45)"
                          : S === "info"     ? "rgba(120,180,255,0.30)"
                          : W                ? "rgba(170,245,255,0.65)"
                          :                    "rgba(84,232,242,0.35)";
            c.lineWidth = 1;
            c.beginPath(); c.arc(cx, cy, 12.5, 0, Math.PI * 2); c.stroke();
        }
    }
    // Arcos gruesos rotando lento (urgente en warning/critical).
    Canvas {
        id: arcsC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const cx = width / 2, cy = height / 2;
            c.lineWidth = 3; c.lineCap = "round";
            const segs = [[0.2, 1.45], [2.5, 3.6], [4.5, 5.7]];
            const S = root.severity;
            const aurora = S === "critical" ? ["#FF5A5A", "#FF8A5A", "#FFD166"]
                         : S === "warning"  ? ["#FFB02E", "#FF8A3D", "#FFD166"]
                         : S === "info"     ? ["#7FB8FF", "#5A8AFF", "#A8D8FF"]
                         :                    ["#4DD9FF", "#A666FF", "#FF66D9"];
            for (let i = 0; i < segs.length; i++) {
                c.strokeStyle = aurora[i];
                c.beginPath(); c.arc(cx, cy, 14.5, segs[i][0], segs[i][1]); c.stroke();
            }
        }
        NumberAnimation on rotation {
            id: arcsRot
            from: 0; to: 360
            duration: root.severity === "critical" ? 3500
                    : root.severity === "warning"  ? 5000
                    : root.severity === "info"     ? 10000
                    : (root.working ? 1200 : 14000)
            loops: Animation.Infinite; running: root.running
        }
    }
    // Barrido cometa, gira rápido (más rápido si está "pensando"; urgente en alerta).
    Canvas {
        id: sweepC
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d"); c.reset();
            const cx = width / 2, cy = height / 2;
            const S = root.severity;
            const W = root.working && S === "";
            c.strokeStyle = S === "critical" ? "rgba(255,220,200,0.95)"
                          : S === "warning"  ? "rgba(255,224,160,0.95)"
                          : S === "info"     ? "rgba(230,242,255,0.9)"
                          : W                ? "rgba(255,255,255,1.0)"
                          :                    "rgba(255,255,255,0.9)";
            c.lineWidth = W ? 2.6 : 2; c.lineCap = "round";
            c.beginPath(); c.arc(cx, cy, 11, -0.55, 0.15); c.stroke();
            c.strokeStyle = S === "critical" ? "rgba(255,120,100,0.45)"
                          : S === "warning"  ? "rgba(255,180,80,0.45)"
                          : S === "info"     ? "rgba(140,180,255,0.35)"
                          : W                ? "rgba(190,250,255,0.65)"
                          :                    "rgba(160,245,255,0.35)";
            c.beginPath(); c.arc(cx, cy, 11, -1.15, -0.6); c.stroke();
        }
        NumberAnimation on rotation {
            id: sweepRot
            from: 0; to: -360
            duration: root.severity === "critical" ? 700
                    : root.severity === "warning"  ? 900
                    : root.severity === "info"     ? 2400
                    : (root.working ? 500 : root.excited ? 1200 : 3600)
            loops: Animation.Infinite; running: root.running
        }
    }
    // Conscious Matter v1 — compact cyber-consciousness for the 40x40 bar icon.
    // One cohesive living field instead of individually readable particles.
    Item {
        id: consciousMatter
        anchors.centerIn: parent
        width: 21
        height: 21
        property real matterPhase: 0

        NumberAnimation on matterPhase {
            id: matterMotion
            from: 0
            to: 6.2831853
            duration: root.severity === "critical" ? 1500
                    : root.severity === "warning"  ? 2300
                    : root.working ? 2600
                    : root.excited ? 4300
                    : 8200
            loops: Animation.Infinite
            running: root.running
        }

        // Soft outer field: asymmetry changes slowly, so the eye reads one entity.
        Rectangle {
            id: fieldA
            anchors.centerIn: parent
            width: 13.8 + Math.sin(consciousMatter.matterPhase) * 1.4
            height: 12.0 + Math.cos(consciousMatter.matterPhase * 0.83) * 1.2
            radius: Math.min(width, height) * 0.42
            rotation: Math.sin(consciousMatter.matterPhase * 0.61) * 13
            color: root.severity === "critical" ? "#ff5a5a"
                 : root.severity === "warning"  ? "#ffbf47"
                 : root.severity === "info"     ? "#7fb8ff"
                 : "#58e7ff"
            opacity: root.working ? 0.22 : 0.16
            scale: root.working ? 0.91 : 1.0
        }

        Rectangle {
            id: fieldB
            anchors.centerIn: parent
            width: 10.5 + Math.cos(consciousMatter.matterPhase * 1.07) * 1.2
            height: 11.8 + Math.sin(consciousMatter.matterPhase * 0.91) * 1.0
            radius: Math.min(width, height) * 0.44
            x: (parent.width - width) / 2 + Math.sin(consciousMatter.matterPhase * 0.72) * 0.8
            y: (parent.height - height) / 2 + Math.cos(consciousMatter.matterPhase * 0.67) * 0.7
            rotation: -Math.cos(consciousMatter.matterPhase * 0.58) * 11
            color: root.severity === "critical" ? "#ffb0a5"
                 : root.severity === "warning"  ? "#ffe19a"
                 : root.severity === "info"     ? "#c5ddff"
                 : "#c59cff"
            opacity: root.working ? 0.31 : 0.23
        }

        // Dense internal matter. These lobes overlap into a single irregular body;
        // they are not intended to be perceived as separate particles.
        Repeater {
            model: 5
            delegate: Rectangle {
                required property int index
                readonly property var matterXs: [-2.4, 2.2, -1.1, 2.8, 0.2]
                readonly property var matterYs: [-1.7, -1.2, 2.4, 1.8, 0.1]
                readonly property real innerMotion: root.working ? 1.05 : 0.62
                width: index === 4 ? 5.4 : 4.6
                height: width * (0.88 + 0.10 * Math.sin(consciousMatter.matterPhase + index))
                radius: Math.min(width, height) * 0.46
                x: consciousMatter.width/2 - width/2
                   + matterXs[index] * (root.working ? 0.72 : 1.0)
                   + Math.sin(consciousMatter.matterPhase * (0.72 + index*0.06) + index*1.3) * innerMotion
                y: consciousMatter.height/2 - height/2
                   + matterYs[index] * (root.working ? 0.72 : 1.0)
                   + Math.cos(consciousMatter.matterPhase * (0.68 + index*0.05) + index*1.1) * innerMotion
                rotation: Math.sin(consciousMatter.matterPhase * 0.55 + index) * 18
                color: root.severity === "critical" ? (index % 2 ? "#ff7668" : "#ffe0da")
                     : root.severity === "warning"  ? (index % 2 ? "#ffc95c" : "#fff2c7")
                     : root.severity === "info"     ? (index % 2 ? "#80b9ff" : "#eef6ff")
                     : (index === 4 ? "#efffff" : index % 2 ? "#66edff" : "#c5a4ff")
                opacity: index === 4 ? 0.94 : 0.72
            }
        }

        // Tiny luminous seed gives the field a perceptual center without recreating
        // the old blue sphere.
        Rectangle {
            anchors.centerIn: parent
            width: root.working ? 3.0 : 2.5
            height: width
            radius: width / 2
            color: "#f4ffff"
            opacity: 0.86 + 0.12 * Math.pow(Math.sin(consciousMatter.matterPhase * 1.3), 2)
        }
    }

}
