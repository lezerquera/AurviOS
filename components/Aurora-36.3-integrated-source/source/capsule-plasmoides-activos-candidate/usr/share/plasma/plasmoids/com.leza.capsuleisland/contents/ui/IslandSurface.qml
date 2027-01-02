import org.kde.ki18n
pragma ComponentBehavior: Bound
import Aurvi.Studio 1.0 as Studio
import QtQuick
import org.kde.kirigami as Kirigami

// The compact header and expanded controls share one animated surface.
Item {
    id: surface
    // Persistent Living semantics are not a transient text presentation.
    // Admitted events use the existing header and its presentation lifecycle.
    required property var island
    property bool compactLegibility: false
    readonly property bool compactMedia: compactLegibility && reveal === 0 && media
    property bool paintBackground: true
    property bool animateWholeSurface: true
    property real closedHeight: 38
    property real reveal: 0
    property string mode: surface.island.islandMode
    readonly property var player: surface.island.mpris
    readonly property bool media: shownMode === 'media'
    readonly property bool timer: shownMode === 'timer' || shownMode === 'timerDone'
    readonly property bool notif: shownMode === 'notif'
    readonly property bool event: shownMode === 'event' && (surface.island.livingEvent.kind !== 'vigia' || surface.island.vigiaPrivacyAllowed)
    readonly property string eventPreview: {
        const message = String(surface.island.livingEvent.body || '')
        if (surface.island.livingEvent.kind !== 'vigia') return message
        if ((message.startsWith('Servicios fallidos system:') || message.startsWith('Failed system services:'))) return KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Failed system services")
        if ((message.startsWith('Servicios fallidos user:') || message.startsWith('Failed user services:'))) return KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Failed session services")
        return message
    }
    // Natural layout is measured independently of animated clipping/opacity.
    readonly property real expandedWidth: shownMode === 'notif' ? 480 : 380
    readonly property real naturalExpandedHeight: Math.max(128, (notif ? 14 : 96) + details.implicitHeight + (notif ? 20 : 62))
    readonly property bool detailsFit: width >= expandedWidth - 12 && height >= naturalExpandedHeight - 8
    readonly property real detailOpacity: (detailsFit ? 1 : 0) * contentOpacity * Math.max(0, (reveal - 0.38) / 0.62)
    property string shownMode: mode
    property real contentOpacity: 1
    onModeChanged: contentChange.restart()
    SequentialAnimation {
        id: contentChange
        NumberAnimation { target: surface; property: 'contentOpacity'; to: 0; duration: 75 }
        ScriptAction { script: surface.shownMode = surface.mode }
        NumberAnimation { target: surface; property: 'contentOpacity'; to: 1; duration: 150 }
    }

    // --- ACK de Vigía ---
    // La superficie informa PRESENTACIÓN; main.qml/IslandSenses hacen el ACK.
    // Se reevalúa cuando cambian event/shownMode/windowVisible/visible, así que
    // un evento que llega oculto y luego se muestra acaba presentándose.
    readonly property bool surfaceVisible: surface.visible
        && (!surface.Window.window || surface.Window.window.visible)
    readonly property bool vigiaPresentedNow: surface.event && surface.surfaceVisible
        && surface.contentOpacity >= 0.99 && surface.island.vigiaPrivacyAllowed
        && surface.island.livingEvent.kind === 'vigia'
        && !!surface.island.livingEvent.vigiaId
    readonly property string vigiaPresentedId: surface.vigiaPresentedNow
        ? String(surface.island.livingEvent.vigiaId) : ''
    // Protección contra duplicados: el mismo event_id solo se señala una vez.
    property string lastVigiaPresentedId: ''
    onVigiaPresentedIdChanged: {
        if (!surface.vigiaPresentedId) {
            surface.lastVigiaPresentedId = '';
            return;
        }
        if (surface.vigiaPresentedId && surface.vigiaPresentedId !== surface.lastVigiaPresentedId) {
            surface.lastVigiaPresentedId = surface.vigiaPresentedId
            surface.island.vigiaPresented(surface.vigiaPresentedId)
        }
    }
    // Coreografía de "llegada" de notificación (v1.3.0): la llama main.qml
    // desde enqueueNotice(). Reiniciable: si llegan dos seguidas, se relanza.
    property real emblemPop: 1
    property real pulseScale: 1
    property real emblemBounce: 1
    property real flashOp: 0
    // El pulso de escala solo aplica en la isla compacta (en el overlay
    // podría desbordar el diálogo).
    scale: surface.animateWholeSurface && surface.reveal < 0.5 ? surface.pulseScale : 1
    function kickArrival() { arrivalFx.restart() }
    // Pulso suave de "vida" (v1.4.0 "Isla Viva"): versión ligera de
    // kickArrival para los sentidos (música, volumen, energía...).
    // Destello + pop contenidos, sin la alerta de 7 s.
    property real pulseLevel: 0.5
    function kickPulse(level) { surface.pulseLevel = level || 0.5; pulseFx.restart() }
    // Al volver del bloqueo la isla despierta con un estiramiento lento.
    function wakeStretch() { wakeFx.restart() }
    // Guiño horario: apenas un suspiro de luz.
    function wink() { winkFx.restart() }
    // Escucha interna (v1.3.5): señal directa del root. Con Bound, los ids
    // de compactRepresentation no son visibles desde el root, y el target
    // surface.island.notif podía quedarse en null si el Loader aún no había
    // cargado; la señal no tiene ese problema.
    Connections {
        target: surface.island
        function onArrivalKicked() { surface.kickArrival() }
        function onSensePulsed(kind, level) {
            // Living presentations have their own semantic body language.
            // Do not also reuse the generic sense pulse, otherwise a fast
            // ACTION_START -> ACTION_SUCCESS reads as two notifications.
            if (kind === 'living') return
            if (kind === 'wake') surface.wakeStretch()
            else if (kind === 'hour') surface.wink()
            else surface.kickPulse(level)
        }
    }
    SequentialAnimation {
        id: arrivalFx
        ParallelAnimation {
            SequentialAnimation {
                ScriptAction { script: surface.emblemPop = 0.4 }
                NumberAnimation { target: surface; property: 'emblemPop'; to: 1; duration: 540; easing.type: Easing.OutBack; easing.amplitude: 2.0 }
            }
            SequentialAnimation {
                ScriptAction { script: surface.pulseScale = 1 }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1.06; duration: 170; easing.type: Easing.OutQuad }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1; duration: 480; easing.type: Easing.InOutQuad }
            }
            SequentialAnimation {
                NumberAnimation { target: aura; property: 'glowLevel'; to: 1; duration: 150; easing.type: Easing.OutQuad }
                PauseAnimation { duration: 220 }
                NumberAnimation { target: aura; property: 'glowLevel'; to: 0; duration: 950; easing.type: Easing.InOutQuad }
            }
            SequentialAnimation {
                ScriptAction { script: { aura.sweepX = -0.4; aura.sweepLevel = 1 } }
                NumberAnimation { target: aura; property: 'sweepX'; to: 1.4; duration: 620; easing.type: Easing.OutCubic }
                NumberAnimation { target: aura; property: 'sweepX'; to: -0.4; duration: 620; easing.type: Easing.InOutCubic }
                NumberAnimation { target: aura; property: 'sweepLevel'; to: 0; duration: 240 }
            }
            SequentialAnimation {
                ScriptAction { script: surface.flashOp = 0.85 }
                NumberAnimation { target: surface; property: 'flashOp'; to: 0; duration: 450; easing.type: Easing.OutCubic }
            }
        }
    }
    // Pulso de vida (v1.4.0): destello + pop contenidos, sin alerta.
    SequentialAnimation {
        id: pulseFx
        ParallelAnimation {
            SequentialAnimation {
                ScriptAction { script: surface.flashOp = 0.5 * surface.pulseLevel }
                NumberAnimation { target: surface; property: 'flashOp'; to: 0; duration: 380; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                ScriptAction { script: surface.pulseScale = 1 }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1 + 0.035 * surface.pulseLevel; duration: 160; easing.type: Easing.OutQuad }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1; duration: 420; easing.type: Easing.InOutQuad }
            }
            SequentialAnimation {
                NumberAnimation { target: aura; property: 'glowLevel'; to: 0.6 * surface.pulseLevel; duration: 140; easing.type: Easing.OutQuad }
                NumberAnimation { target: aura; property: 'glowLevel'; to: 0; duration: 700; easing.type: Easing.InOutQuad }
            }
        }
    }
    // Despertar (v1.4.0): estiramiento lento al volver del bloqueo.
    SequentialAnimation {
        id: wakeFx
        ParallelAnimation {
            SequentialAnimation {
                ScriptAction { script: surface.flashOp = 0.35 }
                NumberAnimation { target: surface; property: 'flashOp'; to: 0; duration: 900; easing.type: Easing.OutCubic }
            }
            SequentialAnimation {
                ScriptAction { script: surface.pulseScale = 1 }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1.09; duration: 450; easing.type: Easing.InOutQuad }
                NumberAnimation { target: surface; property: 'pulseScale'; to: 1; duration: 650; easing.type: Easing.InOutQuad }
            }
        }
    }
    // Guiño horario (v1.4.0): apenas un suspiro de luz.
    SequentialAnimation {
        id: winkFx
        SequentialAnimation {
            ScriptAction { script: surface.flashOp = 0.22 }
            NumberAnimation { target: surface; property: 'flashOp'; to: 0; duration: 600; easing.type: Easing.InOutQuad }
        }
    }
    // Rebote suave del icono mientras el aviso está visible (v1.3.3):
    // la isla "respira" atención durante los 7 s de exposición.
    SequentialAnimation {
        id: bounceLoop
        running: surface.island.islandMode === 'notif' && surface.reveal < 0.5
        loops: Animation.Infinite
        NumberAnimation { target: surface; property: 'emblemBounce'; to: 1.18; duration: 420; easing.type: Easing.InOutQuad }
        NumberAnimation { target: surface; property: 'emblemBounce'; to: 1; duration: 420; easing.type: Easing.InOutQuad }
        onRunningChanged: if (!running) surface.emblemBounce = 1
    }
    clip: true
    // Solo traga clics en el panel expandido (reveal > 0). En la isla compacta
    // reveal es 0 y el clic debe pasar al MouseArea de abajo que abre la isla.
    MouseArea { anchors.fill: parent; enabled: surface.reveal > 0; onClicked: {} }
    AuroraCapsule {
        id: aura
        studioManaged:true
        visible: surface.paintBackground
        safeEdgeInset: true
        anchors.fill: parent
        capsuleRadius: surface.closedHeight / 2 + (28 - surface.closedHeight / 2) * surface.reveal
        glassColor: Qt.rgba(0.015, 0.025, 0.045, 0.78 + 0.18 * surface.reveal)
        alert: surface.island.islandMode === 'notif' ? 1 : 0
        // Sentidos (v1.4.0 "Isla Viva"): la aurora baila con la música y el
        // trabajo, se apaga sin red y late en ámbar con batería baja.
        energy: Math.min(1, surface.island.senseEnergy * 0.8 + surface.island.musicEnergy * 0.6)
        // Semantic truth stays in Living; AuroraCapsule only gives the transition
        // a perceptible presentation envelope for very short real actions.
        actingSemantic: surface.island.livingBaseline === 'ACTING'
        dim: surface.island.netDimmed ? 1 : 0
        amberAlert: surface.island.batteryAlert ? 1 : 0
    }
    // Destello de llegada (v1.3.3): un fogonazo aurora sobre la isla.
    // Dura menos de medio segundo pero es imposible no verlo.
    Rectangle {
        anchors.fill: parent; radius: surface.island.radius
        visible: surface.flashOp > 0.01; opacity: surface.flashOp
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: '#40ffa6' }
            GradientStop { position: 0.5; color: '#cdf3ff' }
            GradientStop { position: 1.0; color: '#ff66d9' }
        }
    }
    // Línea de drenaje desactivada en v1.4.3: con el texto del aviso más grande
    // (título 17px + cuerpo 14px) no cabía sin pisarla. El aviso ya desaparece
    // a los 7 s; la línea no aportaba.
    Rectangle {
        visible: false
        x: 16; y: parent.height - 4; height: 2; radius: 1
        width: (parent.width - 32) * Math.max(0, 1 - surface.island.noticeExposure / 7000)
        Behavior on width { NumberAnimation { duration: 240 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: '#40ffa6' }
            GradientStop { position: 0.5; color: '#4dd9ff' }
            GradientStop { position: 1.0; color: '#ff66d9' }
        }
        opacity: 0.9
    }
    Item {
        id: header
        opacity: surface.contentOpacity * (surface.notif ? 1 - Math.min(1, surface.reveal * 2) : 1)
        x: 8 + 12 * surface.reveal
        y: surface.compactMedia ? 4 : surface.compactLegibility && surface.reveal === 0 && !surface.notif ? (surface.height - header.height) / 2 : 5 + 15 * surface.reveal
        width: parent.width - 2 * x
        height: surface.compactMedia ? 36 : (surface.notif ? 48 : (surface.event ? 36 : 28)) + 28 * surface.reveal
        Rectangle {
            id: emblem
            // Fit the visible header without changing the outer surface or motion.
            readonly property real availableHeight: Math.max(0, Math.min(header.height, surface.height - 2 * header.y))
            width: Math.min(48 + 6 * surface.reveal, availableHeight); height: width
            y: (availableHeight - height) / 2
            radius: 9 + 5 * surface.reveal
            color: surface.media ? '#182c3b' : 'transparent'
            visible: surface.shownMode !== 'idle'
            scale: surface.emblemPop * surface.emblemBounce
            transformOrigin: Item.Center
            Image {
                id: cover; anchors.fill: parent; anchors.margins: 2
                source: surface.media && surface.player && surface.island.cfgArt ? surface.player.artUrl : ''
                fillMode: Image.PreserveAspectFit
                visible: status === Image.Ready
            }
            ResolvedIcon {
                anchors.centerIn: parent; width: parent.width * 0.68; height: width
                source: surface.media ? (surface.player && surface.player.applicationIcon || 'audio-x-generic')
                      : surface.timer ? 'chronometer'
                      : surface.event ? (surface.island.livingEvent.icon || 'sparkles')
                      : surface.island.notice.lastIcon || 'notifications'
                applicationSource: surface.media || surface.timer || surface.event ? '' : surface.island.notice.lastAppIcon || ''
                fallback: surface.media ? 'audio-x-generic' : surface.timer ? 'chronometer'
                    : surface.event && ['app','attention'].indexOf(surface.island.livingEvent.kind) >= 0
                    ? 'application-x-executable' : 'notifications'
                visible: cover.status !== Image.Ready
            }
        }
        Column {
            x: emblem.width + 9
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, parent.width - x - (surface.media ? 32 * (1 - surface.reveal) : 0))
            spacing: surface.compactMedia ? 1 : (surface.event ? 0 : 2) + 3 * surface.reveal
            visible: surface.shownMode !== 'idle'
            clip: true
            Text {
                width: parent.width; wrapMode: Text.NoWrap; maximumLineCount: 1
                elide: Text.ElideRight; textFormat: Text.PlainText
                horizontalAlignment: surface.notif ? Text.AlignHCenter : Text.AlignLeft
                visible: !(surface.notif && surface.reveal > 0.5)
                text: surface.media ? (surface.player ? surface.player.track || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Music") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Music"))
                    : surface.shownMode === 'timerDone' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Time's up!")
                    : surface.timer ? surface.island.mmss(surface.island.timerRemaining)
                    : surface.event ? (surface.island.livingEvent.title || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "System"))
                    : surface.island.notice.lastTitle || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notification")
                color: surface.timer || surface.event ? '#8fe8fb' : 'white'
                font.pixelSize: (surface.compactMedia ? 13 : surface.timer ? 19 : surface.notif ? 19 : surface.event ? 14 : 12) + (surface.timer ? 11 : 3) * surface.reveal
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width; wrapMode: Text.NoWrap; maximumLineCount: 1
                elide: Text.ElideRight; textFormat: Text.PlainText
                horizontalAlignment: surface.notif ? Text.AlignHCenter : Text.AlignLeft
                // En la isla compacta el aviso muestra título + cuerpo centrados y grandes.
                // En expandido (reveal>0.5) la tarjeta detallada los muestra; ocultar aquí para no duplicar.
                visible: (surface.media || surface.notif || surface.event || surface.reveal > 0.1) && !(surface.notif && surface.reveal > 0.5)
                opacity: surface.event ? 1 : surface.media ? 0.85 : surface.notif ? 0.9 : surface.reveal * 0.68
                text: surface.media ? (surface.player ? surface.player.artist || surface.player.identity : '')
                    : surface.timer ? (surface.island.timerRunning ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Running") : surface.shownMode === 'timerDone' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Your break is ready") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Paused"))
                    : surface.event ? surface.eventPreview
                    : (surface.notif ? (surface.island.notice.lastBody || surface.island.notice.lastApp || '') : '')
                color: surface.event ? '#edf5fb' : 'white'
                font.pixelSize: surface.event ? 13 : surface.media ? (surface.compactMedia ? 13 : 12) : (surface.notif ? 15 : 10) + 2 * surface.reveal
                font.weight: surface.event ? Font.Medium : Font.Normal
            }
        }
        Row {
            anchors.centerIn: parent; spacing: 4
            visible: surface.shownMode === 'idle'
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    width: 4 + 2 * surface.reveal; height: width; radius: width / 2; color: '#78e1ef'
                    SequentialAnimation on opacity {
                        running: surface.visible && surface.shownMode === 'idle'; loops: Animation.Infinite
                        NumberAnimation { from: 0.35; to: 1; duration: 850 + index * 180 }
                        NumberAnimation { from: 1; to: 0.35; duration: 850 + index * 180 }
                    }
                }
            }
        }
        IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed;
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: surface.compactMedia ? 34 : 28; height: width; opacity: 1 - surface.reveal
            visible: surface.media && surface.reveal < 0.5
            icon: surface.player && surface.player.playing ? 'media-playback-pause' : 'media-playback-start'
            onClicked: if (surface.player) surface.player.playPause()
        }
    }
    // Pequeño latido de estado para los eventos del sistema. Se desplaza una
    // vez por la base de la cápsula y hace legible que el evento es temporal.
    Rectangle {
        visible: surface.event && surface.reveal < 0.5
        x: 15
        y: parent.height - 4
        width: Math.max(0, parent.width - 30)
        height: 2
        radius: 1
        opacity: 0.82
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: '#40ffa6' }
            GradientStop { position: 0.55; color: '#6fdcff' }
            GradientStop { position: 1; color: '#c678ff' }
        }
        SequentialAnimation on width {
            running: surface.event && surface.reveal < 0.5
            loops: Animation.Infinite
            NumberAnimation { from: Math.max(0, surface.width - 30); to: 0; duration: 2900; easing.type: Easing.Linear }
        }
    }
    Column {
        id: details
        x: (parent.width - width) / 2; y: (surface.shownMode === 'notif' ? 14 : 96) + 16 * (1 - surface.detailOpacity); width: surface.expandedWidth - 56; spacing: 14
        opacity: surface.detailOpacity; enabled: surface.detailsFit && surface.reveal > 0.95
        Column {
            width: parent.width; spacing: 12; visible: surface.media
            Rectangle {
                width: parent.width; height: 4; radius: 2; color: '#28ffffff'
                Rectangle { width: parent.width * (surface.player ? surface.player.progress : 0); height: 4; radius: 2; color: '#79dff4' }
                MouseArea { anchors.fill: parent; anchors.topMargin: -8; anchors.bottomMargin: -8; onClicked: mouse => { if (surface.player) surface.player.seek(mouse.x / width) } }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 20
                IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'media-skip-backward'; onClicked: if (surface.player) surface.player.previous() }
                IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: surface.player && surface.player.playing ? 'media-playback-pause' : 'media-playback-start'; accent: true; onClicked: if (surface.player) surface.player.playPause() }
                IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'media-skip-forward'; onClicked: if (surface.player) surface.player.next() }
            }
        }
        Column {
            width: parent.width; spacing: 14
            visible: (surface.timer || surface.shownMode === 'idle') && surface.island.cfgTimer
            Text { text: surface.shownMode === 'idle' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "A moment for you") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Duration"); color: '#bbdce6'; font.pixelSize: 12 }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 7
                Repeater { model: [5, 15, 25, 45]; IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; required property int modelData; label: modelData + ' min'; onClicked: { surface.island.timerStart(modelData); surface.island.selectMode('timer') } } }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
                visible: surface.timer && surface.island.timerRemaining > 0
                IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; label: surface.island.timerRunning ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pause") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Continue"); accent: true; onClicked: surface.island.timerRunning ? surface.island.timerStop() : surface.island.timerResume() }
                IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; label: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Cancel"); onClicked: { surface.island.timerCancel(); surface.island.selectMode('idle') } }
            }
        }
        Column {
            width: parent.width; spacing: 8; visible: surface.shownMode === 'notif'
            Row {
                width: parent.width; spacing: 10
                Rectangle {
                    width: 52; height: 52; radius: 16
                    color: Qt.rgba(1, 1, 1, 0.07)
                    border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.22)
                    Kirigami.Icon {
                        anchors.centerIn: parent; width: 34; height: 34
                        source: surface.island.notice.lastIcon || 'notifications'
                    }
                }
                Column {
                    width: parent.width - 62; spacing: 6
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width; elide: Text.ElideRight; textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        text: (surface.island.notice.lastApp || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notification")) + (surface.island.notice.lastCreated ? ' · ' + surface.island.ago(surface.island.notice.lastCreated) : '')
                        color: '#8fd8ef'; font.pixelSize: 14
                    }
                    Text {
                        width: parent.width; textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        text: surface.island.notice.lastTitle || ''
                        color: 'white'; font.pixelSize: 23; font.weight: Font.DemiBold
                        wrapMode: Text.NoWrap; maximumLineCount: 1; elide: Text.ElideRight
                    }
                }
            }
            Text {
                width: parent.width; textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                text: surface.island.notice.lastBody || ''
                color: '#edf5fb'; font.pixelSize: 19
                wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                visible: text !== ''
            }
            IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; height: 28; label: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Next / close"); onClicked: surface.island.dismissNotif() }
        }
    }
    Row {
        anchors.bottom: parent.bottom; anchors.bottomMargin: 14; anchors.horizontalCenter: parent.horizontalCenter
        spacing: 8; opacity: surface.detailOpacity; visible: opacity > 0 && !surface.notif; enabled: surface.reveal > 0.95
        IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'audio-x-generic'; visible: surface.player && surface.player.hasPlayer; accent: surface.media; onClicked: surface.island.selectMode('media') }
        IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'chronometer'; visible: surface.island.cfgTimer; accent: surface.timer; onClicked: surface.island.selectMode('timer') }
        IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'notifications'; visible: surface.island.notice.lastTitle !== ''; accent: surface.shownMode === 'notif'; onClicked: surface.island.selectMode('notif') }
        IslandButton { interactionSpec: surface.island.interactionSpec; interactionMotionAllowed: surface.island.interactionMotionAllowed; icon: 'arrow-up'; onClicked: surface.island.closeIsland() }
    }

    // Edge Experiment v1 — microcontorno de definición independiente.
    // No reemplaza el borde de Aurora ni altera la geometría.
    Rectangle {
        id: capsuleEdgeRefinement
        Studio.Reader { id: studioEdge; scope:"island" }
        visible: surface.paintBackground
        anchors.fill: parent
        radius: aura.effectiveRadius
        color: "transparent"
        border.width: studioEdge.patch.border===false || studioEdge.patch.width!==undefined ? 0 : (studioEdge.patch.width ?? 1)
        border.color: { let c=Qt.color(studioEdge.patch.edge ?? "#f5fbff"); return studioEdge.patch.edge===undefined ? Qt.rgba(0.96,0.985,1,0.34*(studioEdge.patch.strength??1)) : Qt.rgba(c.r,c.g,c.b,0.34*(studioEdge.patch.strength??1)) }
        opacity: 0.76
        antialiasing: true
        z: 1000
    }
}
