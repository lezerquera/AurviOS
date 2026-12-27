import QtQuick 2.15

// Microescena meteorológica animada ("mini weather HUD") para el panel.
// Interfaz:
//   kind: valores reales de wmoToInfo() -> "clear" | "cloud" | "fog" | "rain" | "snow" | "storm"
//   night: true cuando is_day === 0
// Diseño volumétrico: degradados, sombras ambientales y brillos en capas.
// Solo transformaciones y opacidad. Sin Canvas, sin GIFs, sin polling propio.
// La geometría es relativa a width/height: sirve para la tira (120x34) y el popup (140x80).
Item {
    id: root
    property string kind: "cloud"
    property bool night: false
    property int dropCount: Math.max(3, Math.min(8, Math.round(width / 16)))
    property int flakeCount: Math.max(3, Math.min(7, Math.round(width / 18)))
    // diámetro de referencia para sol/luna: nunca excede el alto disponible
    property real discD: Math.min(width * 0.34, height * 0.92)
    // amanecer/atardecer en horas decimales (los fija el widget con datos reales)
    property real sunriseH: 6.5
    property real sunsetH: 18.5
    // nivel del destello del relámpago (0 salvo durante el flash) para iluminar la tira
    property real flashLevel: stormFx.live ? boltFlash.opacity : 0
    width: 46
    height: 30
    clip: true

    // tinte dorado según la hora local (transición lentísima, sin polling: solo reloj local)
    property real dawnAmt: 0
    property real duskAmt: 0
    function updateSkyTint() {
        var d = new Date();
        var h = d.getHours() + d.getMinutes() / 60;
        dawnAmt = Math.max(0, 1 - Math.abs(h - sunriseH) / 1.2);
        duskAmt = Math.max(0, 1 - Math.abs(h - sunsetH) / 1.2);
    }
    Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: updateSkyTint()
    }

    // ================= despejado =================
    Item {
        id: clearLayer
        anchors.fill: parent
        property bool active: root.kind === "clear"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05

        // ---- sol ----
        Item {
            id: sunGroup
            anchors.fill: parent
            property bool active: !root.night
            visible: active || opacity > 0
            opacity: active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
            property bool live: clearLayer.live && visible && opacity > 0.05

            Item { // resplandor en capas, pulso lento
                id: sunGlow
                anchors.fill: parent
                opacity: 0.8
                Repeater {
                    model: 3
                    Rectangle {
                        anchors.centerIn: parent
                        width: root.discD * (1.62 + index * 0.88)
                        height: width
                        radius: width / 2
                        color: Qt.rgba(1, 0.80, 0.25, 0.10 - index * 0.028)
                    }
                }
            }
            SequentialAnimation {
                running: sunGroup.live
                loops: Animation.Infinite
                NumberAnimation { target: sunGlow; property: "opacity"; to: 1.0; duration: 3500; easing.type: Easing.InOutSine }
                NumberAnimation { target: sunGlow; property: "opacity"; to: 0.55; duration: 3500; easing.type: Easing.InOutSine }
            }
            Rectangle { // disco con degradado cálido
                anchors.centerIn: parent
                width: root.discD
                height: width
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0; color: "#FFF0BD" }
                    GradientStop { position: 0.55; color: "#FFD966" }
                    GradientStop { position: 1; color: "#E9BA58" }
                }
            }
            Item { // corona de rayos orbitando despacio
                id: rayWheel
                anchors.centerIn: parent
                width: root.discD * 2.35
                height: width
                Repeater {
                    model: 8
                    Item { // cada rayo gira alrededor del centro de la rueda
                        anchors.fill: rayWheel
                        rotation: index * 45
                        Rectangle {
                            width: Math.max(2, root.discD * 0.15)
                            height: root.discD * 0.53
                            radius: width / 2
                            color: "#FFD966"
                            opacity: 0.9
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: root.discD * 0.03
                        }
                    }
                }
            }
            RotationAnimation {
                target: rayWheel
                from: 0; to: 360
                duration: 40000
                loops: Animation.Infinite
                running: sunGroup.live
            }
        }

        // ---- luna ----
        Item {
            id: moonGroup
            anchors.fill: parent
            property bool active: root.night
            visible: active || opacity > 0
            opacity: active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
            property bool live: clearLayer.live && visible && opacity > 0.05

            Repeater { // halo azulado en capas
                model: 2
                Rectangle {
                    anchors.centerIn: parent
                    width: root.discD * (1.53 + index * 0.76)
                    height: width
                    radius: width / 2
                    color: Qt.rgba(0.70, 0.80, 1.0, 0.10 - index * 0.035)
                }
            }
            Rectangle { // luna con degradado y cráteres
                anchors.centerIn: parent
                width: root.discD * 0.94
                height: width
                radius: width / 2
                gradient: Gradient {
                    GradientStop { position: 0; color: "#FAFCFF" }
                    GradientStop { position: 1; color: "#C3D0EC" }
                }
                Rectangle { width: parent.width * 0.28; height: width; radius: width / 2; color: "#A9B8DC"; opacity: 0.55; x: parent.width * 0.16; y: parent.height * 0.20 }
                Rectangle { width: parent.width * 0.20; height: width; radius: width / 2; color: "#A9B8DC"; opacity: 0.50; x: parent.width * 0.56; y: parent.height * 0.48 }
                Rectangle { width: parent.width * 0.15; height: width; radius: width / 2; color: "#A9B8DC"; opacity: 0.45; x: parent.width * 0.36; y: parent.height * 0.66 }
            }
            Repeater { // estrellas de dos tamaños, titileo escalonado
                model: [
                    { x: 0.06, y: 0.12, s: 0.030 },
                    { x: 0.20, y: 0.30, s: 0.052 },
                    { x: 0.33, y: 0.10, s: 0.034 },
                    { x: 0.47, y: 0.36, s: 0.056 },
                    { x: 0.60, y: 0.14, s: 0.030 },
                    { x: 0.74, y: 0.32, s: 0.050 },
                    { x: 0.88, y: 0.10, s: 0.034 }
                ]
                Rectangle {
                    id: star
                    width: Math.max(1.5, root.width * modelData.s)
                    height: width
                    radius: width / 2
                    color: "#EFFAFF"
                    x: root.width * modelData.x
                    y: root.height * modelData.y
                    opacity: 0.8
                    SequentialAnimation {
                        running: moonGroup.live
                        loops: Animation.Infinite
                        PauseAnimation { duration: index * 380 }
                        NumberAnimation { target: star; property: "opacity"; to: 0.2; duration: 1200 + (index % 3) * 350; easing.type: Easing.InOutSine }
                        NumberAnimation { target: star; property: "opacity"; to: 0.9; duration: 1400 + (index % 2) * 300; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }

    // ================= capa nubosa con parallax =================
    Item {
        id: cloudLayer
        anchors.fill: parent
        property bool active: root.kind === "cloud" || root.kind === "fog" || root.kind === "rain"
            || root.kind === "snow" || root.kind === "storm"
        property bool stormy: root.kind === "storm"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05

        // sol asomando tras la nube (parcialmente nublado de día)
        Item {
            id: sunPeek
            anchors.fill: parent
            property bool active: root.kind === "cloud" && !root.night
            visible: active || opacity > 0
            opacity: active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
            property bool live: cloudLayer.live && visible && opacity > 0.05
            Item {
                x: root.width * 0.10
                y: root.height * 0.04
                width: root.width * 0.36
                height: width
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * 1.9
                    height: width
                    radius: width / 2
                    color: Qt.rgba(1, 0.80, 0.25, 0.12)
                }
                Rectangle {
                    id: peekDisc
                    anchors.centerIn: parent
                    width: parent.width
                    height: width
                    radius: width / 2
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#FFF0BD" }
                        GradientStop { position: 1; color: "#FFD966" }
                    }
                    opacity: 0.95
                }
            }
            SequentialAnimation {
                running: sunPeek.live
                loops: Animation.Infinite
                NumberAnimation { target: peekDisc; property: "opacity"; to: 0.60; duration: 2600; easing.type: Easing.InOutSine }
                NumberAnimation { target: peekDisc; property: "opacity"; to: 0.95; duration: 2600; easing.type: Easing.InOutSine }
            }
        }

        // estrellitas en noches nubladas
        Item {
            id: cloudStars
            anchors.fill: parent
            property bool active: root.kind === "cloud" && root.night
            visible: active || opacity > 0
            opacity: active ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
            property bool live: cloudLayer.live && visible && opacity > 0.05
            Repeater {
                model: [
                    { x: 0.05, y: 0.08, s: 0.030 },
                    { x: 0.16, y: 0.20, s: 0.045 },
                    { x: 0.30, y: 0.08, s: 0.032 },
                    { x: 0.70, y: 0.10, s: 0.042 },
                    { x: 0.84, y: 0.22, s: 0.030 },
                    { x: 0.94, y: 0.08, s: 0.036 }
                ]
                Rectangle {
                    id: cstar
                    width: Math.max(1.5, root.width * modelData.s)
                    height: width
                    radius: width / 2
                    color: "#EFFAFF"
                    x: root.width * modelData.x
                    y: root.height * modelData.y
                    opacity: 0.7
                    SequentialAnimation {
                        running: cloudStars.live
                        loops: Animation.Infinite
                        PauseAnimation { duration: index * 700 }
                        NumberAnimation { target: cstar; property: "opacity"; to: 0.25; duration: 1500; easing.type: Easing.InOutSine }
                        NumberAnimation { target: cstar; property: "opacity"; to: 0.8; duration: 1500; easing.type: Easing.InOutSine }
                    }
                }
            }
        }

        // nube trasera: pequeña, azulada, lenta, a la derecha
        // (aspecto limitado para que no se estire como banda)
        Cloud {
            id: backCloud
            width: Math.min(root.width * 0.48, root.height * 1.15)
            height: root.height * 0.50
            y: root.height * 0.18
            x: root.width * 0.52
            opacity: 0.55
            topColor: cloudLayer.stormy ? "#8B96B8" : "#CBD5EC"
            bottomColor: cloudLayer.stormy ? "#5A6285" : "#98A4C4"
        }
        SequentialAnimation {
            running: cloudLayer.live
            loops: Animation.Infinite
            NumberAnimation { target: backCloud; property: "x"; from: root.width * 0.50; to: root.width * 0.64; duration: 13000; easing.type: Easing.InOutSine }
            NumberAnimation { target: backCloud; property: "x"; from: root.width * 0.64; to: root.width * 0.50; duration: 13000; easing.type: Easing.InOutSine }
        }

        // nube frontal: objeto contenido con cielo alrededor, deriva cruzando el centro
        Cloud {
            id: frontCloud
            width: Math.min(root.width * 0.66, root.height * 1.56)
            height: root.height * 0.68
            y: root.height * 0.36
            x: root.width * 0.03
            topColor: cloudLayer.stormy ? "#A7B1CC" : "#F7FAFF"
            bottomColor: cloudLayer.stormy ? "#6E7798" : "#C2CDE8"
        }
        SequentialAnimation {
            running: cloudLayer.live
            loops: Animation.Infinite
            NumberAnimation { target: frontCloud; property: "x"; from: root.width * -0.05; to: root.width * 0.30; duration: 8000; easing.type: Easing.InOutSine }
            NumberAnimation { target: frontCloud; property: "x"; from: root.width * 0.30; to: root.width * -0.05; duration: 8000; easing.type: Easing.InOutSine }
        }
    }

    // ================= lluvia =================
    Item {
        id: rainLayer
        anchors.fill: parent
        property bool active: root.kind === "rain" || root.kind === "storm"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05
        property int effDrops: root.kind === "storm" ? Math.max(2, Math.round(root.dropCount / 2)) : root.dropCount
        Repeater {
            model: rainLayer.effDrops
            Rectangle {
                id: drop
                width: Math.max(2, root.width * 0.035)
                height: root.height * 0.26
                radius: width / 2
                rotation: 14
                x: (index + 0.5) * root.width / Math.max(1, rainLayer.effDrops) + ((index * 37) % 7) - 3
                y: -height
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(0.55, 0.72, 1.0, 0.0) }
                    GradientStop { position: 0.6; color: Qt.rgba(0.55, 0.72, 1.0, 0.55) }
                    GradientStop { position: 1; color: "#8ADFFF" }
                }
                SequentialAnimation {
                    running: rainLayer.live
                    loops: Animation.Infinite
                    PauseAnimation { duration: index * 170 }
                    NumberAnimation { target: drop; property: "y"; from: -drop.height; to: root.height + 6; duration: 700; easing.type: Easing.InQuad }
                }
            }
        }
    }

    // ================= nieve =================
    Item {
        id: snowLayer
        anchors.fill: parent
        property bool active: root.kind === "snow"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05
        Repeater {
            model: root.flakeCount
            Item {
                x: (index + 0.6) * root.width / root.flakeCount
                y: 0
                width: 10
                height: root.height
                Item {
                    id: flake
                    y: -10
                    width: 10
                    height: 10
                    Rectangle { // halo suave
                        anchors.centerIn: parent
                        width: parent.width
                        height: width
                        radius: width / 2
                        color: Qt.rgba(1, 1, 1, 0.18)
                    }
                    Rectangle { // núcleo
                        anchors.centerIn: parent
                        width: Math.max(2.5, root.width * 0.055)
                        height: width
                        radius: width / 2
                        color: "#EFFAFF"
                        opacity: 0.95
                    }
                    SequentialAnimation {
                        running: snowLayer.live
                        loops: Animation.Infinite
                        PauseAnimation { duration: index * 320 }
                        NumberAnimation { target: flake; property: "y"; from: -10; to: root.height + 8; duration: 2600 + index * 350; easing.type: Easing.Linear }
                    }
                    SequentialAnimation {
                        running: snowLayer.live
                        loops: Animation.Infinite
                        NumberAnimation { target: flake; property: "x"; from: 0; to: 5; duration: 1300 + index * 150; easing.type: Easing.InOutSine }
                        NumberAnimation { target: flake; property: "x"; from: 5; to: 0; duration: 1300 + index * 150; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
    }

    // ================= tormenta: relámpago ocasional =================
    Item {
        id: stormFx
        anchors.fill: parent
        property bool active: root.kind === "storm"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05

        Rectangle { // destello ambiental breve
            id: boltFlash
            anchors.fill: parent
            color: "#EFFAFF"
            opacity: 0
        }
        Item { // rayo en zigzag con halo (solo visible durante el destello, sigue a la nube)
            id: bolt
            x: frontCloud.x + frontCloud.width * 0.55 - width / 2
            y: root.height * 0.50
            width: Math.max(10, root.width * 0.20)
            height: root.height * 0.44
            opacity: 0
            Rectangle { width: parent.width * 0.62; height: parent.height * 0.60; color: Qt.rgba(1, 0.85, 0.30, 0.20); x: parent.width * 0.19; y: -parent.height * 0.05; rotation: 16; radius: 2 }
            Rectangle { width: parent.width * 0.62; height: parent.height * 0.60; color: Qt.rgba(1, 0.85, 0.30, 0.20); x: parent.width * 0.14; y: parent.height * 0.40; rotation: -14; radius: 2 }
            Rectangle { width: parent.width * 0.30; height: parent.height * 0.55; color: "#FFE7A0"; x: parent.width * 0.35; y: 0; rotation: 16; radius: 1 }
            Rectangle { width: parent.width * 0.30; height: parent.height * 0.55; color: "#FFD966"; x: parent.width * 0.30; y: parent.height * 0.42; rotation: -14; radius: 1 }
        }
        SequentialAnimation {
            id: flashSeq
            ParallelAnimation {
                NumberAnimation { target: boltFlash; property: "opacity"; to: 0.22; duration: 90 }
                NumberAnimation { target: bolt; property: "opacity"; to: 0.95; duration: 90 }
            }
            ParallelAnimation {
                NumberAnimation { target: boltFlash; property: "opacity"; to: 0.0; duration: 140 }
                NumberAnimation { target: bolt; property: "opacity"; to: 0.0; duration: 140 }
            }
            ParallelAnimation {
                NumberAnimation { target: boltFlash; property: "opacity"; to: 0.13; duration: 70 }
                NumberAnimation { target: bolt; property: "opacity"; to: 0.7; duration: 70 }
            }
            ParallelAnimation {
                NumberAnimation { target: boltFlash; property: "opacity"; to: 0.0; duration: 240 }
                NumberAnimation { target: bolt; property: "opacity"; to: 0.0; duration: 240 }
            }
        }
        Timer { // relámpago ocasional, nunca parpadeo constante
            running: stormFx.live
            repeat: true
            interval: 7000
            onTriggered: {
                interval = 5000 + Math.random() * 6000;
                flashSeq.start();
            }
        }
    }

    // ================= niebla =================
    Item {
        id: fogLayer
        anchors.fill: parent
        property bool active: root.kind === "fog"
        visible: active || opacity > 0
        opacity: active ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        property bool live: visible && opacity > 0.05
        Repeater {
            model: 4
            Rectangle {
                id: band
                width: root.width * 1.6
                height: Math.max(3, root.height * 0.09)
                radius: height / 2
                color: Qt.rgba(0.82, 0.86, 0.94, 0.13)
                y: root.height * (0.24 + index * 0.18)
                x: -root.width * 0.3
                SequentialAnimation {
                    running: fogLayer.live
                    loops: Animation.Infinite
                    NumberAnimation { target: band; property: "x"; from: -root.width * 0.3; to: root.width * 0.0; duration: 6500 + index * 1400; easing.type: Easing.InOutSine }
                    NumberAnimation { target: band; property: "x"; from: root.width * 0.0; to: -root.width * 0.3; duration: 6500 + index * 1400; easing.type: Easing.InOutSine }
                }
            }
        }
    }

    // ================= tinte dorado de amanecer/atardecer =================
    // Veladura cálida sobre toda la escena; la opacidad se desliza en ~45s.
    Rectangle {
        anchors.fill: parent
        visible: dawnAmt > 0.02 || duskAmt > 0.02
        opacity: Math.max(dawnAmt, duskAmt) * 0.5
        Behavior on opacity { NumberAnimation { duration: 45000 } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: duskAmt >= dawnAmt ? "#783A91" : "#AA65B5" }
            GradientStop { position: 0.55; color: duskAmt >= dawnAmt ? "#C99175" : "#FFD099" }
            GradientStop { position: 1.0; color: "#00000000" }
        }
    }
}
