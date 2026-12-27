import QtQuick
Item {
    id: root
    property real cpu: 0
    property real mem: 0
    property real sweep: 0
    property real lookX: 0
    property real lookY: 0
    // v0.7.0: severity ("" | "info" | "warning" | "critical") tiñe el anillo;
    // working (el asistente está pensando) acelera su movimiento.
    property string severity: ""
    property bool working: false
    property bool pointerInside: false
    property string mode: "idle"
    property real lifeClock: 0
    property real impulse: 0
    property real impulseProgress: 1
    property string impulseKind: "greet"
    property real responseEnergy: 0
    property color stateColor: mode === "approval" ? "#ffd166" : mode === "error" ? "#e8ab77" : mode === "waiting" ? "#b095ee" : "#7feaf4"
    Behavior on stateColor { ColorAnimation { duration: 420 } }
    Behavior on lookX { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    Behavior on lookY { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
    implicitWidth: 180; implicitHeight: 180
    onCpuChanged: requestPaint()
    onMemChanged: requestPaint()
    onSweepChanged: requestPaint()
    onSeverityChanged: requestPaint()
    onWorkingChanged: requestPaint()
    onLookXChanged: requestPaint()
    onLookYChanged: requestPaint()
    onLifeClockChanged: requestPaint()
    onImpulseChanged: requestPaint()
    onStateColorChanged: requestPaint()
    function requestPaint() { ring.requestPaint(); }
    // Launcher Particle Aura v2.1 — exact free-orbit recipe from CapsuleLauncherMotion,
    // adapted to HudRing. No assembly/shape formation.
    Item {
        id: particleAura
        anchors.centerIn: parent
        width: parent.width * 1.34
        height: parent.height * 1.34
        z: 2
        clip: false

        property real phase: 0
        property real shock: 0
        property real shockEpoch: 0
        property real lastResponseEnergy: 0

        function fireShockwave() {
            shock = 0
            shockEpoch += 1
            shockAnim.restart()
        }

        // A new AI submission/activity edge launches the visual wave.
        // responseEnergy is already part of HudRing's existing state contract.
        onVisibleChanged: {
            if (!visible) shock = 0
        }

        NumberAnimation {
            id: shockAnim
            target: particleAura
            property: "shock"
            from: 0
            to: 1
            duration: 1150
            easing.type: Easing.OutCubic
        }

        Connections {
            target: root
            function onResponseEnergyChanged() {
                var e = root.responseEnergy || 0
                if (e > 0.12 && particleAura.lastResponseEnergy <= 0.12)
                    particleAura.fireShockwave()
                particleAura.lastResponseEnergy = e
            }
        }

        NumberAnimation on phase {
            from: 0
            to: 6.2831853
            duration: 18000
            loops: Animation.Infinite
            paused: !particleAura.visible
        }

        Rectangle {
            id: shockWave
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * (0.10 + particleAura.shock * 0.90)
            height: width
            radius: width/2
            color: "transparent"
            border.width: 1.4
            border.color: "#bff6ff"
            opacity: particleAura.shock > 0 && particleAura.shock < 1
                     ? Math.sin(Math.PI * particleAura.shock) * 0.62 : 0
            scale: 1
        }

        Rectangle {
            anchors.centerIn: shockWave
            width: shockWave.width * 0.88
            height: width
            radius: width/2
            color: "transparent"
            border.width: 0.8
            border.color: "#a666ff"
            opacity: shockWave.opacity * 0.42
        }

        Item {
            id: auraEmblem
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.82
            height: width

            Repeater {
                model: 56
                Item {
                    id: particle
                    required property int index
                    property real a: index * Math.PI * 2 / 56
                    property real orbit: a + particleAura.phase * (index % 2 ? 1 : -1)
                    property real naturalRadius: auraEmblem.width * (0.25 + 0.16*Math.sin(a*3 + particleAura.phase*2))
                    // Shock front: particles are pushed toward the perimeter, then their
                    // normal moving field progressively takes control again.
                    // Strong physical response: fast blast outward, short perimeter hold,
                    // then a staggered elastic return so the cloud visibly reorganizes.
                    property real localShock: Math.max(0.0, Math.min(1.0,
                        particleAura.shock * 1.16 - (index % 9) * 0.012))
                    property real blast: localShock < 0.28
                        ? Math.sin((localShock / 0.28) * Math.PI / 2)
                        : (localShock < 0.56
                            ? 1.0
                            : Math.max(0.0, 1.0 - (localShock - 0.56) / 0.44))
                    property real shockRadius: auraEmblem.width * (0.57 + 0.055*Math.sin(a*5 + index))
                    property real elastic: localShock > 0.56
                        ? Math.sin((localShock - 0.56) * 20.0 + index*0.63) *
                          (1.0-localShock) * auraEmblem.width * 0.055
                        : 0.0
                    property real radius: naturalRadius * (1.0-blast) + shockRadius * blast + elastic

                    // During impact, particles also spread tangentially instead of merely
                    // scaling radially, making the wave visibly carry the cloud.
                    property real impactAngle: orbit +
                        blast * 0.16 * Math.sin(index*2.17 + particleAura.shock*8.0)
                    x: auraEmblem.width/2 + Math.cos(impactAngle)*radius
                    y: auraEmblem.height/2 + Math.sin(impactAngle)*radius
                    property color tint: index%3 === 0 ? "#c8aaff" : (index%3 === 1 ? "#70ebff" : "#d2fff4")

                    Rectangle {
                        anchors.centerIn: parent
                        width: 6
                        height: width
                        radius: width/2
                        color: particle.tint
                        opacity: 0.10
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: (particle.index%4 === 0 ? 2.5 : 1.6) + particle.blast * 1.25
                        height: width
                        radius: width/2
                        color: particle.tint
                        opacity: Math.min(1.0,
                            0.65 + particle.blast*0.28 +
                            0.35*Math.sin(particle.a*2 + particleAura.phase*3)*Math.sin(particle.a*2 + particleAura.phase*3))
                    }
                }
            }
        }
    }


    Canvas {
        id: ring; anchors.fill: parent
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        onPaint: {
            const c=getContext("2d");c.reset();
            const side=Math.min(width,height);c.translate(width/2,height/2);c.scale(side/180,side/180);
            // The phase is continuous across states; only its speed eases.
            const t=root.sweep;
            const breath=Math.sin(root.lifeClock*Math.PI*2/4.2);
            const A=root.severity==="warning", C=root.severity==="critical";
            const P=C?{
                glow0:"rgba(255,90,90,0.32)",glow1:"rgba(255,60,60,0.10)",
                tickHi:"#FF9A9A",tickLo:"#6b2a2a",ringBase:"#3a1212",
                arcs:["#FF5A5A","#FF8A5A","#FFD166"],arcIn:"#8a3a28",
                cpuBase:"#2e1313",cpu:"#FF5A5A",memBase:"#241010",mem:"#FF8A5A",
                dots:"#a04a2c",thin:"rgba(255,154,154,0.60)",
                core0:"#fff0ec",core1:"#FF9A8A",core2:"#8a3a28",core3:"#2a0b0b",
                coreStroke:"#FF9A9A"
            }:A?{
                glow0:"rgba(255,176,46,0.32)",glow1:"rgba(255,138,61,0.10)",
                tickHi:"#FFD166",tickLo:"#6b4a22",ringBase:"#3a2a12",
                arcs:["#FFB02E","#FF8A3D","#FFD166"],arcIn:"#8a5a28",
                cpuBase:"#2e2113",cpu:"#FFB02E",memBase:"#241a10",mem:"#FF8A3D",
                dots:"#a06a2c",thin:"rgba(255,209,102,0.60)",
                core0:"#fff8ec",core1:"#FFD166",core2:"#8a5a28",core3:"#2a1c0b",
                coreStroke:"#FFD166"
            }:{
                glow0:"rgba(139,244,255,0.30)",glow1:"rgba(40,198,228,0.08)",
                tickHi:"#75cad8",tickLo:"#244855",ringBase:"#123340",
                arcs:["#4DD9FF","#A666FF","#FF66D9"],arcIn:"#367988",
                cpuBase:"#183440",cpu:"#71e5ed",memBase:"#1e293b",mem:"#9f91d1",
                dots:"#438994",thin:"rgba(131,240,247,0.55)",
                core0:"#ecffff",core1:"#9beef4",core2:"#2c7586",core3:"#0b2637",
                coreStroke:"#a8f6ff"
            };
            function arc(r,a,b,color,lw){c.beginPath();c.arc(0,0,r,a,b);c.strokeStyle=color;c.lineWidth=lw;c.stroke();}
            const glow=c.createRadialGradient(0,0,3,0,0,65+breath*9);
            glow.addColorStop(0,P.glow0);glow.addColorStop(0.45,P.glow1);glow.addColorStop(1,"transparent");
            c.globalAlpha=Math.min(1,0.72+breath*0.25+root.impulse*0.3);
            c.fillStyle=glow;c.fillRect(-75,-75,150,150);c.globalAlpha=1;
            for(let i=0;i<72;i++) {
                const a=i*Math.PI/36;const r=i%6===0?77:81;
                c.beginPath();c.moveTo(Math.cos(a)*r,Math.sin(a)*r);c.lineTo(Math.cos(a)*84,Math.sin(a)*84);
                c.lineWidth=i%6===0?1.3:0.7;c.strokeStyle=i%6===0?P.tickHi:P.tickLo;c.stroke();
            }
            arc(71,0,Math.PI*2,P.ringBase,1);
            for(let i=0;i<3;i++) {
                const a=t*0.30+i*2.094;
                arc(70,a,a+1.38,P.arcs[i],2.5);
                arc(60,-t*0.45+i*2.094,-t*0.45+i*2.094+1.0,P.arcIn,1.2);
            }
            arc(50,0,Math.PI*2,P.cpuBase,3);
            arc(50,-Math.PI/2,-Math.PI/2+Math.max(0.015,root.cpu/100)*Math.PI*2,P.cpu,3);
            arc(44,0,Math.PI*2,P.memBase,2);
            arc(44,Math.PI/2,Math.PI/2+Math.max(0.015,root.mem/100)*Math.PI*2,P.mem,2);
            for(let i=0;i<12;i++)arc(34,t*0.15+i*Math.PI/6,t*0.15+i*Math.PI/6+0.30,P.dots,1);
            arc(25+breath*2.5,0,Math.PI*2,P.thin,1.2);
            if(root.mode==="approval" || root.mode==="waiting" || root.mode==="working" || root.mode==="error") {
                c.globalAlpha=root.mode==="approval" ? 0.6+0.2*breath : 0.7;
                if(root.mode==="approval" || root.mode==="error")arc(28,0,Math.PI*2,root.stateColor,1.2);
                else arc(30,-t*0.65,-t*0.65+2.2,root.stateColor,2.1);
                c.globalAlpha=1;
            }
            if(root.impulse>0.005) {
                const p=root.impulseProgress;
                const r=root.impulseKind==="send" ? (p<0.34 ? 67-p/0.34*43 : 24+(p-0.34)/0.66*46) : 25+p*45;
                c.globalAlpha=Math.min(1,root.impulse*1.3);
                arc(r,0,Math.PI*2,root.impulseKind==="approval" ? "#ffd166" : root.stateColor,2.4);
                if(root.impulseKind!=="typing") {
                    c.globalAlpha=root.impulse*0.5;
                    arc(Math.max(20,r-7),0,Math.PI*2,root.stateColor,1.4);
                }
                if(root.impulseKind==="typing" || root.impulseKind==="receive") {
                    const a=t*0.3+p*Math.PI*1.3;
                    c.globalAlpha=Math.min(1,root.impulse*1.5);
                    arc(70,a,a+0.55,root.stateColor,3.5);
                }
                c.globalAlpha=1;
            }
            // Rare, low-brightness glint: no random flashes or abrupt rotation changes.
            if(root.mode==="idle" && !root.pointerInside) {
                c.globalAlpha=Math.pow(Math.max(0,Math.sin(root.lifeClock*0.24)),18)*0.3;
                arc(60,t*0.2,t*0.2+0.13,P.core1,1.4);c.globalAlpha=1;
            }
            const curiosity=root.mode==="idle" && !root.pointerInside;
            const ox=root.lookX*11+(curiosity?Math.sin(root.lifeClock*0.63)*2.5:0);
            const oy=root.lookY*11+(curiosity?Math.sin(root.lifeClock*0.41)*1.7:0);
            const core=c.createRadialGradient(ox-2,oy-3,0,ox,oy,19);
            core.addColorStop(0,P.core0);core.addColorStop(0.22,P.core1);core.addColorStop(0.60,P.core2);core.addColorStop(1,P.core3);
            const intake=root.impulseKind==="send" && root.impulseProgress<0.34 ? -root.impulse : root.impulse*0.8;
            c.beginPath();c.arc(ox,oy,15+breath*2.3+intake*2+root.responseEnergy*1.8,0,Math.PI*2);c.fillStyle=core;c.fill();
            c.strokeStyle=P.coreStroke;c.lineWidth=0.6;c.stroke();
        }
    }
}
