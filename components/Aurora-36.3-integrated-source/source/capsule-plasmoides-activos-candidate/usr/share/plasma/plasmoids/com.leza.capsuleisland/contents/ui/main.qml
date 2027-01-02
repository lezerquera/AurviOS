import org.kde.ki18n
pragma ComponentBehavior: Bound
import org.capsuleos.nativepacman 1.0
import Aurvi.Studio 1.0 as Studio
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.notification as Notifications
import org.kde.kirigami as Kirigami
import "IslandLogic.js" as Logic
import "HijaContent.js" as HijaContentProjection

PlasmoidItem {
    id: root
    Studio.InteractionResolver { id: interaction; consumer: "island"; reportLocal: true; reportGeneral: false }
    readonly property var interactionSpec: interaction.spec
    readonly property bool interactionMotionAllowed: Kirigami.Units.longDuration > 1
    Studio.Reader { scope: "island"; report: true; baseline: ({border:true,width:"Mixto",strength:1,edge:"Original",tint:"Mixto",fill:"Mixto",radiusPct:"Mixto",speed:1,pause:false,auroraIntensity:1,p1:"#40ffa6",p2:"#4dd9ff",p3:"#ff66d9"}); limits:({radiusPct:{min:0,max:100},speed:{min:0.25,max:2},auroraIntensity:{min:0,max:1}}) }
    readonly property var updateProjection: updateSession.item ? updateSession.item.value : null
    property string postedUpdateResult: ""
    readonly property bool updateShortcutActive:
        !!updateProjection && (updateProjection.stage === "plan" ||
        (updateProjection.authorized &&
         ["start", "download", "install", "hook", "verify"].includes(updateProjection.stage)))
    Loader { id: updateSession; active: true; source: "UpdateProjection.qml";  }
    function offerUpdateResult() {
        const p=updateProjection
        if (!p || p.stage!=="result" || !p.notice || !notificationPrivacy.allowed ||
                root.notifAuto || root.livingEventActive || root.timerDoneShowing || overlay.visible) return
        // Re-verificar el mismo resultado no debe adelantar otra notificación.
        const key=JSON.stringify([p.batch,p.notice,p.label])
        if (postedUpdateResult===key) return
        if (root.requestPresentation({kind:"system",title:p.label,
             body:p.missing || p.detail,icon:"system-software-update",duration:4500})) {
            postedUpdateResult=key
            console.warn("CAPSULE_UPDATE_NOTICE",p.batch,p.seq,p.notice)
        }
    }
    onUpdateProjectionChanged: Qt.callLater(offerUpdateResult)
    Connections {
        target: root
        function onLivingEventActiveChanged() { if (!root.livingEventActive) Qt.callLater(root.offerUpdateResult) }
        function onNotifAutoChanged() { if (!root.notifAuto) Qt.callLater(root.offerUpdateResult) }
    }
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: compactRepresentation
    readonly property bool cfgMedia: Plasmoid.configuration.enableMedia !== false
    readonly property bool cfgTimer: Plasmoid.configuration.enableTimer !== false
    readonly property bool cfgNotif: Plasmoid.configuration.enableNotifications !== false
    readonly property bool cfgArt: Plasmoid.configuration.showArt !== false
    readonly property bool cfgWheel: Plasmoid.configuration.wheelVolume !== false
    readonly property int cfgDefaultMinutes: Plasmoid.configuration.timerDefaultMinutes || 25
    Loader {
        id: mediaLoader; active: root.cfgMedia; source: 'MprisBridge.qml'
        onStatusChanged: if (status === Loader.Error) console.warn('CapsuleIsland: MprisBridge no cargó (¿falta org.kde.plasma.private.mpris?)')
    }
    Loader {
        id: notifLoader; active: root.cfgNotif; source: 'NotifBridge.qml'
        onStatusChanged: if (status === Loader.Error) console.warn('CapsuleIsland: NotifBridge no cargó')
        onLoaded: item.notified.connect(root.enqueueNotice)
    }
    Loader {
        id: windowLoader
        active: true
        source: 'WindowBridge.qml'
        onStatusChanged: if (status === Loader.Error) console.warn('CapsuleIsland: WindowBridge no cargó')
        onLoaded: {
            item.applicationOpened.connect(root.onApplicationOpened)
            item.attentionRequested.connect(root.onApplicationAttention)
        }
    }
    TransferBridge {
        id: transfers
        onPresentationChanged: root.refreshTransfer()
        presented: root.transferVisible
    }
    property bool transferGranted: false
    readonly property bool transferVisible: transferGranted && transfers.presentation.visible
        && !overlay.visible && !root.livingEventActive && !root.notifAuto
        && !root.timerDoneShowing && !root.aiSatelliteActive && root.elasticAppName === ''
    function refreshTransfer() {
        transferGranted = transfers.presentation.visible && requestPresentation({kind: 'transfer'});
    }
    onElasticAppNameChanged: refreshTransfer()
    onLivingEventActiveChanged: refreshTransfer()
    onNotifAutoChanged: refreshTransfer()
    onTimerDoneShowingChanged: refreshTransfer()
    Connections {
        target: root
        function onIslandModeChanged() { root.refreshTransfer(); }
        function onNotificationSurfaceHandleChanged() { root.refreshTransfer(); }
        function onAiSatelliteActiveChanged() { root.refreshTransfer(); }
    }
    onActivePresentationKindChanged: refreshTransfer()
    Connections { target: overlay; function onVisibleChanged() { root.refreshTransfer(); } }

    readonly property var mpris: mediaLoader.item
    readonly property var notif: notifLoader.item
    property int timerTotal: 0
    property int timerRemaining: 0
    property real timerDeadline: 0
    property bool timerRunning: false
    property bool timerDoneShowing: false
    function saveTimer() {
        Plasmoid.configuration.timerDeadline = timerRunning ? timerDeadline : 0
        Plasmoid.configuration.timerSavedRemaining = timerRemaining
        Plasmoid.configuration.timerSavedTotal = timerTotal
    }
    function timerStart(minutes) {
        timerTotal = Math.max(1, Math.min(180, minutes || cfgDefaultMinutes)) * 60
        timerRemaining = timerTotal
        timerResume()
    }
    function timerResume() {
        if (timerRemaining <= 0) return
        timerDoneShowing = false
        timerDeadline = Date.now() + timerRemaining * 1000
        timerRunning = true
        saveTimer()
    }
    function updateTimer() {
        if (!timerRunning) return
        timerRemaining = Logic.remaining(timerDeadline, Date.now())
        if (timerRemaining === 0) {
            timerRunning = false
            timerDoneShowing = true
            saveTimer()
            doneTimer.restart()
            timerNotify.sendEvent()
        }
    }
    function timerStop() { updateTimer(); timerRunning = false; saveTimer() }
    function timerCancel() { timerRunning = false; timerRemaining = 0; timerTotal = 0; timerDoneShowing = false; saveTimer() }
    function timerReset() { timerStop(); timerRemaining = timerTotal; timerDoneShowing = false; saveTimer() }
    function mmss(sec) { return Logic.format(sec) }
    function ago(ts) { return Logic.ago(ts) }
    Timer { interval: 200; repeat: true; running: root.timerRunning; onTriggered: root.updateTimer() }
    Timer { id: doneTimer; interval: 8000; onTriggered: root.timerDoneShowing = false }
    Notifications.Notification { id: timerNotify; eventId: 'capsule-island-timer'; iconName: 'chronometer'; title: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Island · timer"); text: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Time's up.") }
    Component.onCompleted: {
        timerTotal = Plasmoid.configuration.timerSavedTotal || 0
        timerRemaining = Plasmoid.configuration.timerSavedRemaining || 0
        timerDeadline = Plasmoid.configuration.timerDeadline || 0
        if (timerDeadline > 0 && cfgTimer) { timerRunning = true; updateTimer() }
    }

    property var notices: []
    property var lastNotice: ({lastTitle:'',lastBody:'',lastApp:'',lastIcon:'notifications'})
    readonly property var notice: notices.length ? notices[0] : lastNotice
    property int noticeExposure: 0
    // Señal de llegada (v1.3.5): las superficies y la capa fx la escuchan
    // con un Connections interno. No se puede llamar a sus funciones desde
    // aquí (Bound: los ids de las representaciones no son visibles).
    signal arrivalKicked()
    // Sentidos (v1.4.0 "Isla Viva"): IslandSenses emite pulsos de vida que
    // las superficies y la capa fx escuchan (onSensePulsed).
    signal sensePulsed(string kind, real level)
    readonly property real senseEnergy: senses ? Math.max(senses.cpuEnergy, senses.aiBusy ? 0.65 : 0) : 0
    readonly property real musicEnergy: senses ? senses.musicEnergy : 0
    readonly property bool netDimmed: senses ? senses.netDown : false
    readonly property bool batteryAlert: senses ? senses.battLow : false
    IslandSenses { id: senses; island: root }
    // Satellite Island v2.1 — identidad heredada: superficie REAL independiente (PlasmaCore.Dialog).
    // Main Island no crece: la actividad AI vive en una ventana hermana.
    // Isolated pilot. Missing/invalid configuration never enables it.
    readonly property bool satelliteObservationPilotEnabled: Plasmoid.configuration.satelliteSurfacePilot === true
    property int satelliteObservationHandle: 0
    property int satelliteObservationReturningHandle: 0
    property int satelliteObservationSequence: -1
    onSatelliteObservationPilotEnabledChanged: {
        if (!satelliteObservationPilotEnabled) releaseSatelliteObservation(satelliteObservationHandle, true)
    }
    onSatelliteActivityHandleChanged: {
        if ((satelliteObservationHandle && satelliteObservationHandle !== satelliteActivityHandle)
            || (satelliteObservationReturningHandle && satelliteObservationReturningHandle !== satelliteActivityHandle)) {
            satelliteObservationHandle = 0
            satelliteObservationReturningHandle = 0
            aiSatelliteDone.stop()
            if (aiSatelliteReturn.running) {
                aiSatelliteReturn.stop()
                aiSatelliteBirthAnim.restart()
            }
        }
    }
    onAiSatelliteActiveChanged: {
        if (!aiSatelliteActive && satelliteObservationHandle) satelliteObservationHandle = 0
    }
    Connections {
        target: root
        function onNotifAutoChanged() { root.reconsiderSatelliteObservation() }
        function onIslandModeChanged() { root.reconsiderSatelliteObservation() }
        function onLivingEventActiveChanged() { root.reconsiderSatelliteObservation() }
        function onTimerDoneShowingChanged() { root.reconsiderSatelliteObservation() }
        function onCurrentLivingChanged() { root.reconsiderSatelliteObservation() }
    }
    Connections {
        target: aiSatelliteDialog
        function onVisibleChanged() {
            if (!aiSatelliteDialog.visible) root.satelliteObservationReturningHandle = 0
        }
    }
    function satelliteObservationOwnsSurface() {
        return satelliteObservationHandle > 0 && satelliteObservationHandle === satelliteActivityHandle
    }
    function releaseSatelliteObservation(handle, returning) {
        if (!handle || handle !== satelliteObservationHandle || handle !== satelliteActivityHandle) return false
        satelliteObservationHandle = 0
        aiSatelliteDone.stop()
        aiSatelliteActive = false
        if (returning) {
            satelliteObservationReturningHandle = handle
            aiSatelliteBirthAnim.stop()
            aiSatelliteReturn.restart()
        }
        return true
    }
    function yieldSatelliteObservation() {
        return releaseSatelliteObservation(satelliteObservationHandle, false)
    }
    function reconsiderSatelliteObservation() {
        if (!satelliteObservationOwnsSurface()) return
        if (notifAuto || islandMode === 'notif' || timerDoneShowing
            || (currentLiving && currentLiving.presence > 1)
            || (livingEventActive && (presentationIsProtectedKind(livingEvent.kind)
                || presentationRank(livingEvent.kind) > presentationRank('system'))))
            releaseSatelliteObservation(satelliteObservationHandle, true)
    }
    property bool aiSatelliteActive: false
    property string aiSatelliteState: 'idle'
    property string aiSatelliteTitle: 'Aurvi Mind'
    property string aiSatelliteDetail: ''
    property real aiSatelliteBirth: 0.0
    // Prototipo Aurora: progresos independientes para permitir solapamiento real.
    property real auroraLineProgress: 0.0
    property real auroraDaughterProgress: 0.0
    // Línea: tensión durante la anticipación y el dibujo de la línea; se libera al expandir.
    readonly property real aiMotherTension: {
        var b = aiSatelliteBirth
        if (b <= 0 || b >= 0.55) return 0
        return Math.sin(Math.PI * Math.min(1, b / 0.55))
    }
    // Placement is an optional same-process helper. It cannot move the HUD.
    Loader {
        id: noticePlacement
        source: "IslandPopupPlacement.qml"
    }
    Connections {
        target: noticePlacement.item
        function onGeometryChanged() {
            if (root.criticalMotherId && !root.criticalMotherVisible()) root.cancelUnpresentedMother()
            if (!root.anchorItem || !root.notificationSurfaceOwnsSurface() || !noticeSurface.notice.vigiaEventId) return
            const next = root.planVigiaSatellite(false)
            if (!next.fit) root.interruptNotification()
            else if (root.noticePosition.x !== next.x || root.noticePosition.y !== next.y) {
                root.noticePosition = next
                root.positionAiSatellite()
            }
        }
    }
    property var noticePosition: null
    function planVigiaSatellite(observedOnly) {
        const point = root.anchorItem.mapToGlobal(root.anchorItem.width / 2, root.anchorItem.height)
        const x = Math.round(point.x - 126), y = Math.round(point.y)
        if (!noticePlacement.item) return {fit:true, x:x, y:y, shifted:false}
        if (observedOnly)
            return noticePlacement.item.plan(root.anchorItem, aiSatelliteDialog.x, aiSatelliteDialog.y,
                                            aiSatelliteDialog.width, aiSatelliteDialog.height, true)
        return noticePlacement.item.plan(root.anchorItem, x, y, 252, 120 + Math.ceil(noticeSurface.maximumHeight - noticeSurface.naturalHeight), false)
    }
    function positionAiSatellite() {
        if (!root.anchorItem) return
        // Prototipo: centro del ancla, nacimiento debajo de la isla.
        // En Wayland el compositor puede ajustar la posición final del diálogo.
        var p = root.anchorItem.mapToGlobal(root.anchorItem.width / 2, root.anchorItem.height)
        const position = root.satelliteActivitySource === KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notifications") && root.noticePosition
                ? root.noticePosition : {x:Math.round(p.x - 126), y:Math.round(p.y)}
        aiSatelliteDialog.x = position.x
        aiSatelliteDialog.y = position.y
    }
    // One controller and surface. Handles reject late updates from an older activity.
    property int satelliteActivitySerial: 0
    property int satelliteActivityHandle: 0
    property string satelliteActivitySource: ''
    function satelliteActivityStart(source, state, text) {
        if (typeof source !== 'string' || !source || source.length > 64) return 0
        // User-facing AI may take ownership; stale Action handles then fail.
        if (aiSatelliteActive && satelliteActivitySource !== source && source !== 'Capsule AI') return 0
        if (!satelliteActivityStateValid(state)) return 0
        satelliteActivitySource = source
        satelliteActivityHandle = ++satelliteActivitySerial
        presentSatelliteActivity(state, text)
        return satelliteActivityHandle
    }
    function satelliteActivityStateValid(state) {
        return ['thinking','working','retrying','executing','streaming',
                'consulting','observing','waiting','completed','failed',
                'incomplete','waiting_approval'].indexOf(state) >= 0
    }
    function satelliteActivityUpdate(handle, state, text) {
        if (!handle || handle !== satelliteActivityHandle || !aiSatelliteActive
                || !satelliteActivityStateValid(state)) return false
        presentSatelliteActivity(state, text)
        return true
    }
    function satelliteActivityFinish(handle, result) {
        return satelliteActivityUpdate(handle, 'completed', result)
    }
    function satelliteActivityFail(handle, error) {
        return satelliteActivityUpdate(handle, 'failed', error)
    }
    // Existing Core/AI consumer keeps its entry point and terminal timing.
    function updateAiSatellite(state, detail) {
        if (!satelliteActivityStateValid(state)) {
            if (!aiSatelliteActive || satelliteActivitySource === 'Capsule AI') {
                satelliteActivitySource = 'Capsule AI'
                presentSatelliteActivity(state, detail)
            }
            return
        }
        if (aiSatelliteActive && satelliteActivitySource === 'Capsule AI')
            satelliteActivityUpdate(satelliteActivityHandle, state, detail)
        else satelliteActivityStart('Capsule AI', state, detail)
    }
    function presentSatelliteActivity(state, detail) {
        aiSatelliteState = state || 'idle'
        aiSatelliteTitle = satelliteActivitySource === 'Capsule AI'
                ? (state === 'completed' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Response ready") : 'Aurvi Mind')
                : satelliteActivitySource
        aiSatelliteDetail = detail || (satelliteActivitySource === 'Capsule AI'
                ? (state === 'executing' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Running action…") : state === 'streaming' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Preparing response…") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Consulting the model…"))
                : ({consulting: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking…"), observing: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Observing…"), waiting: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Waiting…"),
                    executing: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Running…"), completed: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Finished"), failed: 'Error'})[state] || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Working…"))
        var busy = ['thinking','working','retrying','executing','streaming','consulting','observing','waiting'].indexOf(state) >= 0
        if (busy) {
            var returning = aiSatelliteReturn.running
            aiSatelliteDone.stop(); aiSatelliteReturn.stop(); positionAiSatellite()
            if (returning && aiSatelliteDialog.visible) aiSatelliteBirthAnim.restart()
            if (!aiSatelliteDialog.visible) {
                aiSatelliteBirth = 0; auroraLineProgress = 0; auroraDaughterProgress = 0
                aiSatelliteDialog.visible = true
                aiSatelliteBirthAnim.restart()
            }
            aiSatelliteActive = true
        } else if (state === 'completed' || state === 'failed' || state === 'incomplete' || state === 'waiting_approval') {
            positionAiSatellite()
            if (!aiSatelliteDialog.visible) { aiSatelliteBirth = 0; auroraLineProgress = 0; auroraDaughterProgress = 0; aiSatelliteDialog.visible = true; aiSatelliteBirthAnim.restart() }
            aiSatelliteActive = true; aiSatelliteDone.restart()
        }
    }
    ParallelAnimation {
        id: aiSatelliteBirthAnim
        NumberAnimation { target: root; property: 'auroraLineProgress'; from: 0; to: 1; duration: 450; easing.type: Easing.Bezier; easing.bezierCurve: [0.6, 0, 0.3, 1, 1, 1] }
        SequentialAnimation {
            PauseAnimation { duration: 350 }
            NumberAnimation { target: root; property: 'auroraDaughterProgress'; from: 0; to: 1; duration: 550; easing.type: Easing.Bezier; easing.bezierCurve: [0.6, 0, 0.25, 1, 1, 1] }
        }
        NumberAnimation { target: root; property: 'aiSatelliteBirth'; from: 0; to: 1; duration: 900; easing.type: Easing.Linear }
    }
    Timer { id: aiSatelliteDone; interval: 2400; repeat: false; onTriggered: aiSatelliteReturn.restart() }
    ParallelAnimation {
        id: aiSatelliteReturn
        NumberAnimation { target: root; property: 'auroraDaughterProgress'; to: 0; duration: 550; easing.type: Easing.InOutCubic }
        SequentialAnimation {
            PauseAnimation { duration: 450 }
            NumberAnimation { target: root; property: 'auroraLineProgress'; to: 0; duration: 450; easing.type: Easing.InOutCubic }
        }
        NumberAnimation { target: root; property: 'aiSatelliteBirth'; to: 0; duration: 900; easing.type: Easing.Linear }
        onFinished: { root.aiSatelliteActive = false; aiSatelliteDialog.visible = false }
    }
    // Alias estable para que las superficies alcancen el transporte de ack.
    property alias senses: senses

    // Eventos efímeros: la isla se estira, cuenta qué percibió y vuelve a su
    // estado anterior. Una notificación real siempre tiene prioridad.
    // Authoritative snapshot; transient livingEvent never overwrites this truth.
    property var currentLiving: ({state: 'IDLE', presence: 0, event: null})
    readonly property string livingBaseline: currentLiving.event && currentLiving.event.result
        ? String(currentLiving.event.result) : String(currentLiving.state || 'IDLE')
    property var livingEvent: ({kind:'', title:'', body:'', icon:'sparkles'})
    property bool livingEventActive: false
    property int livingEventSerial: 0
    // Grant explícito del arbiter: qué presentación transitoria tiene la superficie.
    // La ocupación de la cola (notices.length) NO implica modo notif por sí sola.
    property string activePresentationKind: ''
    // Las superficies que presentan un evento vigía lo señalan aquí; main.qml
    // lo reenvía al transporte de ACK de IslandSenses.
    readonly property string vigiaOutputName: root.anchorItem ? (root.anchorItem.Screen.name || "") : ""
    signal vigiaPresented(string eid)
    onVigiaPresented: function(eid) {
        if (!notificationPrivacy.allowed) return;
        if (String(eid) === root.criticalMotherId && !root.criticalMotherVisible()) {
            Qt.callLater(root.cancelUnpresentedMother);
            return;
        }
        root.senses.ackVigia(String(eid))
    }

    // ---------------------------------------------------------------- ARBITER (Phase 2D.2)
    // ONE PRESENTATION AUTHORITY: única capa que activa/cambia eventHold y la
    // presentación transitoria, incluida la notificación real. No es dueña de
    // la verdad semántica (currentLiving/vigia_pending quedan intactos).
    //
    // Registro explícito de política de presentación (una sola tabla).
    //   rank: mayor = mayor prioridad relativa.
    //   protectedKind: una presentación activa de este kind no cede ante
    //                  entrantes ordinarios (rank <=).
    //   canPreemptProtected: autoridad EXPLÍCITA para desplazar una presentación
    //                  protegida activa. Prioridad alta NO implica autoridad
    //                  de interrupción: son conceptos separados.
    readonly property var presentationPolicy: ({
        notification: {rank: 100, protectedKind: true,  canPreemptProtected: false, givesSurface: true },
        vigia:        {rank: 90,  protectedKind: true,  canPreemptProtected: true,  givesSurface: true },
        attention:    {rank: 70,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        living:       {rank: 60,  protectedKind: true,  canPreemptProtected: false, givesSurface: true },
        ai:           {rank: 30,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        app:          {rank: 25,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        transfer:     {rank: 24,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        net:          {rank: 20,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        power:        {rank: 20,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        wake:         {rank: 20,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        volume:       {rank: 10,  protectedKind: false, canPreemptProtected: false, givesSurface: true },
        system:       {rank: 5,   protectedKind: false, canPreemptProtected: false, givesSurface: true }
    })
    function presentationRank(kind) {
        var p = presentationPolicy[kind]
        return p ? p.rank : 0
    }
    function presentationIsProtectedKind(kind) {
        var p = presentationPolicy[kind]
        return !!(p && p.protectedKind)
    }
    function presentationCanPreempt(kind) {
        var p = presentationPolicy[kind]
        return !!(p && p.canPreemptProtected)
    }

    // Única función con permiso para activar/cambiar la presentación transitoria.
    // request = {kind,title,body,icon,level,duration,eid?,priority?}
    // Devuelve true SOLO si la presentación fue realmente admitida y activada.
    function requestPresentation(request) {
        var kind = request && request.kind ? request.kind : 'system'
        // Volume has one presentation route: never fall back to mother or Hija.
        if (kind === 'volume' && (!request || request.surface !== 'volume-sphere')) return false
        var duration = request && request.duration ? request.duration : 2800
        var policy = presentationPolicy[kind] || presentationPolicy.system
        var rank = request && request.priority !== undefined ? request.priority : policy.rank

        // Una notificación real activa siempre bloquea la presentación efímera.
        if (root.notifAuto || root.islandMode === 'notif') return false
        // Vigía no se admite si ya hay algo activo o el temporizador está done.
        if (kind === 'vigia' && (root.timerDoneShowing || (root.livingEventActive && !request.criticalNoLane))) return false
        // Interrupción de una presentación protegida activa: solo la autoriza
        // canPreemptProtected === true Y rank estrictamente mayor. Una
        // notificación ordinaria (canPreemptProtected:false) NO la desplaza;
        // el entrante durable permanece encolado y reintenta tras liberarse.
        if (root.livingEventActive) {
            var activeRank = presentationRank(root.livingEvent.kind)
            var activeProtected = presentationIsProtectedKind(root.livingEvent.kind)
            if (activeProtected) {
                if (!(presentationCanPreempt(kind) && rank > activeRank)) return false
            } else if (rank <= activeRank) {
                return false
            }
        }

        if (request && request.surface === 'satellite-notification') {
            if (kind !== 'notification' || !notificationPrivacy.allowed
                || root.timerDoneShowing || root.aiSatelliteActive || aiSatelliteDialog.visible
                || (senses && senses.aiBusy)) return false
            var noticeHandle = satelliteActivityStart(KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notifications"), 'observing', '')
            if (!noticeHandle) return false
            notificationSurfaceHandle = noticeHandle
            return true
        }
        if (notificationSurfaceOwnsSurface()) return false

        // Surface concession in the SAME arbiter, with the SAME policy table.
        // Existing mother requests retain their original interface and behavior.
        if (request && request.surface === 'satellite') {
            if (!satelliteObservationPilotEnabled || kind !== 'system'
                || (request.priority !== undefined && request.priority !== policy.rank)
                || root.timerDoneShowing || !root.currentLiving
                || typeof root.currentLiving.presence !== 'number' || !isFinite(root.currentLiving.presence)
                || root.currentLiving.presence < 0 || root.currentLiving.presence > 1
                || (senses && senses.aiBusy) || root.aiSatelliteActive || aiSatelliteDialog.visible
                || (root.livingEventActive && presentationIsProtectedKind(root.livingEvent.kind))) return false
            var handle = satelliteActivityStart(KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Living observation"), 'observing', request.body)
            if (!handle) return false
            satelliteObservationHandle = handle
            // Existing dwell timer + existing return animation; no fake terminal event.
            aiSatelliteDone.restart()
            return true
        }
        if (satelliteObservationOwnsSurface() && rank > presentationRank('system'))
            releaseSatelliteObservation(satelliteObservationHandle, true)

        // Jobs borrow the SAME horizontal segment; durable job state stays in the KDE model.
        if (kind === 'transfer') {
            return !root.timerDoneShowing && !root.aiSatelliteActive && !root.livingEventActive && !overlay.visible
                && root.elasticAppName === '';
        }

        // Same admission checks and policy; only the admitted app's presentation differs.
        if (kind === 'app' && islandMode === 'media' && !overlay.visible) {
            elasticAppName = String(request.title || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Application")).slice(0, 48)
            elasticAppIcon = request.icon || 'application-x-executable'
            elasticAppHold.restart()
            return true
        }

        if (request && request.surface === 'volume-sphere') {
            if (kind !== 'volume' || !isFinite(request.value) || request.value < 0
                || root.liveWidth > 464 || overlay.visible || root.livingEventActive
                || root.aiSatelliteActive || root.timerDoneShowing) return false
            sphereVolume = request.value
            sphereMuted = Boolean(request.muted)
            sphereVolumeActive = true
            sphereVolumeHold.restart()
            return true
        }

        livingEvent = {
            kind: kind,
            title: (request && request.title) || 'Island',
            body: (request && request.body) || '',
            icon: (request && request.icon) || 'sparkles',
            vigiaId: kind === 'vigia' ? String((request && request.eid) || '') : ''
        }
        livingEventActive = true
        activePresentationKind = kind
        livingEventSerial += 1
        sensePulsed(kind, (request && request.level) || 0.55)
        // Ciclo de vida por kind: la notificación NO participa de eventHold.
        // Su duración la posee en exclusiva el timer de exposición dedicado,
        // que termina en dismissNotif(). Así no hay dos timers compitiendo.
        if (kind === 'notification') {
            eventHold.stop()
        } else if (kind === 'vigia') {
            // Vigía conserva duraciones propias sin el clamp global.
            eventHold.interval = Math.max(1700, duration || 8000)
            eventHold.restart()
        } else {
            eventHold.interval = Math.max(1700, Math.min(6000, duration || 2800))
            eventHold.restart()
        }
        return true
    }

    // Shim de compatibilidad: los productores existentes siguen llamando aquí.
    function showLivingEvent(kind, title, body, icon, level, duration, eid) {
        return requestPresentation({kind: kind, title: title, body: body, icon: icon,
                                    level: level, duration: duration, eid: eid})
    }
    function clearLivingEvent() { if (activePresentationKind === 'vigia') root.senses.releaseUnpresentedVigia(String(livingEvent.vigiaId || '')); criticalMotherId = ''; livingEventActive = false; activePresentationKind = '' }
    property real sphereVolume: 0
    property bool sphereMuted: false
    property bool sphereVolumeActive: false
    Timer { id: sphereVolumeHold; interval: 2300; repeat: false; onTriggered: root.sphereVolumeActive = false }
    function showVolumeSphere(value, muted) {
        return requestPresentation({kind:'volume', surface:'volume-sphere', value:value, muted:muted})
    }
    // V2 pilot: the existing media surface remains visible while an app opens.
    property string elasticAppName: ''
    property var elasticAppIcon: ''
    readonly property bool elasticAppVisible: elasticAppName !== '' && islandMode === 'media' && !overlay.visible
    Timer { id: elasticAppHold; interval: 3200; repeat: false; onTriggered: root.elasticAppName = '' }
    function onApplicationOpened(name, icon) {
        showLivingEvent('app', name, KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Application opened"), icon, 0.72, 3200)
    }
    function onApplicationAttention(name, icon) {
        showLivingEvent('attention', name, KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Needs your attention"), icon, 0.92, 4200)
    }
    Timer { id: eventHold; interval: 2800; onTriggered: root.clearLivingEvent() }

    // ---- Notificaciones: el contenido vive en notices[]; la superficie la
    // ---- concede el arbiter. No hay escritura directa de livingEvent/eventHold.
    property bool finishingNotification: false
    property int notificationSurfaceHandle: 0
    NotificationPrivacy {
        id: notificationPrivacy
        onConfirmedUnlock: senses.confirmedScreenUnlock()
        onAllowedChanged: {
            if (!allowed) {
                root.interruptNotification()
                if (root.criticalMotherId) root.cancelUnpresentedMother()
                else if (root.activePresentationKind === "vigia") root.clearLivingEvent()
            } else Qt.callLater(root.presentNotice)
        }
    }
    function notificationSurfaceOwnsSurface() {
        return notificationSurfaceHandle > 0 && notificationSurfaceHandle === satelliteActivityHandle
    }
    function enqueueNotice() {
        if (!notif || !notif.lastTitle) return
        var n = {lastTitle:notif.lastTitle,lastBody:notif.lastBody,lastApp:notif.lastApp,lastIcon:notif.lastIcon,lastAppIcon:notif.lastAppIcon,lastCreated:notif.lastCreated,lastDesktopEntry:notif.lastDesktopEntry,lastOrigin:notif.lastOrigin}
        // Duplicate delegate deliveries do not duplicate a queued notification.
        for (var i=0; i<notices.length; ++i) {
            var old=notices[i]
            if (old.lastTitle===n.lastTitle && old.lastBody===n.lastBody && old.lastApp===n.lastApp
                && String(old.lastCreated)===String(n.lastCreated)) return
        }
        lastNotice = n
        // Keep the interrupted/active head; preserve the existing bounded tail.
        notices = notices.length ? [notices[0]].concat(notices.slice(1).concat([n]).slice(-7)) : [n]
        presentNotice()
    }
    function presentNotice() {
        return notices.length > 0 && presentNotification(notices[0])
    }
    function presentNotification(notice) {
        if (finishingNotification || noticeSurface.busy || !notificationPrivacy.allowed
            || !cfgNotif || collapseAnim.running || overlay.visible || !anchorItem) return false
        if (notice.vigiaEventId) {
            const position = planVigiaSatellite(false)
            if (!position.fit) return false // Core keeps the incident pending.
            root.noticePosition = position
        } else root.noticePosition = null
        if (!requestPresentation({surface:'satellite-notification',kind:'notification'})) {
            root.noticePosition = null
            return false
        }
        aiSatelliteTitle = notice.lastApp || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notification")
        aiSatelliteDetail = notice.lastTitle
        noticeSurface.begin(notice, notificationSurfaceHandle)
        return true
    }
    function yieldUpdateNotice() {
        if (noticeSurface.notice.updateOffer && notificationSurfaceOwnsSurface())
            interruptNotification()
    }
    function showUpdateNotice(offer) {
        if (notices.length || !notificationPrivacy.allowed || !cfgNotif) return false
        const item = {lastApp:"Aurvi Vigía", lastTitle:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Updates to review"),
                      lastBody:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "New component versions are in use."),
                      lastIcon:"system-software-update", vigiaEventId:offer.id,
                      updateOffer:offer, diagnosis:{units:[""]}}
        if (!presentNotification(item)) return false
        notices = [item]
        return true
    }
    property string criticalMotherId: ""
    readonly property bool vigiaPrivacyAllowed: notificationPrivacy.allowed
    function criticalMotherVisible() {
        if (!notificationPrivacy.allowed || !root.anchorItem || !root.anchorItem.visible
                || overlay.visible || !noticePlacement.item) return false;
        const point = root.anchorItem.mapToGlobal((root.anchorItem.width-root.liveWidth)/2,
                                                  (root.anchorItem.height-root.liveHeight)/2);
        return noticePlacement.item.plan(root.anchorItem, Math.floor(point.x), Math.floor(point.y),
                                        Math.ceil(root.liveWidth), Math.ceil(root.liveHeight), true).fit === true;
    }
    function showVigiaCriticalNoLane(notice, duration) {
        // Only structured Core metadata makes a notice eligible; no text or app exceptions.
        if (!notice || notice.severity !== 'critical' || notice.transition !== 'alert'
                || !/^[a-f0-9]{32}$/.test(String(notice.event_id || ''))
                || !criticalMotherVisible() || planVigiaSatellite(false).fit) return false;
        criticalMotherId = String(notice.event_id);
        const accepted = requestPresentation({kind:"vigia", criticalNoLane:true,
            title:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Aurvi Vigía · priority attention"),
            body:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Critical notice. Review Aurvi Mind's diagnosis."),
            icon:"dialog-warning", level:0.9, duration:duration, eid:criticalMotherId});
        if (!accepted) criticalMotherId = "";
        return accepted;
    }
    function cancelUnpresentedMother() {
        if (!criticalMotherId) return;
        const eid = criticalMotherId;
        criticalMotherId = "";
        root.senses.releaseUnpresentedVigia(eid);
        root.clearLivingEvent();
    }
    function showVigiaNotification(notice, diagnosis) {
        // Let already-queued notifications retain their order. Core retries this
        // delivery until an Island surface can actually present and acknowledge it.
        if (notices.length) return false
        const titles = {"processes:memory": KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Process memory growth"),
                        "audio:virtual": KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Virtual output muted"),
                        "health:pulse": KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Plasma responsiveness interrupted"),
                        "pressure:io": KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "I/O pressure"),
                        "memory": KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "System memory usage")}
        const item = {lastApp:'Aurvi Vigía', lastTitle:titles[notice.incident] || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Services needing review"),
                      lastBody:String(notice.message || ''), lastIcon:'dialog-warning',
                      vigiaEventId:String(notice.event_id), diagnosis: diagnosis}
        if (!presentNotification(item)) return false
        notices = [item]
        return true
    }
    function refreshVigiaNotification(eventId, diagnosis, body) {
        if (!notificationSurfaceOwnsSurface() || noticeSurface.notice.vigiaEventId!==eventId) return false
        const updated=Object.assign({},noticeSurface.notice,{diagnosis:diagnosis,lastBody:body})
        noticeSurface.notice=updated
        if (notices.length && notices[0].vigiaEventId===eventId) notices=[updated].concat(notices.slice(1))
        return true
    }
    function finishVigiaDiagnosis(eventId, success) {
        if (!notificationSurfaceOwnsSurface() || noticeSurface.notice.vigiaEventId !== eventId) return
        if (success) noticeSurface.close()
        else noticeSurface.diagnosisFeedback = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Could not open the diagnosis for this notice.")
    }
    function interruptNotification() {
        if (!notificationSurfaceHandle) return
        var handle=notificationSurfaceHandle
        var wasDropping=noticeSurface.phase === 'drop'
        notificationSurfaceHandle=0
        const eid = noticeSurface.notice.updateOffer ? "" : String(noticeSurface.notice.vigiaEventId || "");
        root.senses.releaseUnpresentedVigia(eid);
        noticeSurface.abort() // do not touch an incoming activity
        if (eid && root.notices.length && root.notices[0].vigiaEventId === eid)
            root.notices = root.notices.slice(1) // Core, not the local queue, owns durable retries.
        if (handle===satelliteActivityHandle) {
            aiSatelliteDone.stop(); aiSatelliteBirthAnim.stop(); aiSatelliteReturn.stop()
            aiSatelliteActive=false; aiSatelliteDialog.visible=false; aiSatelliteBirth=0; auroraLineProgress=0; auroraDaughterProgress=0
        } else if (wasDropping) {
            // Only stop the outgoing notification's return, never an incoming timer.
            aiSatelliteReturn.stop(); aiSatelliteBirthAnim.restart()
        }
    }
    function finishActiveNotification(closeRequested) {
        if (notificationSurfaceOwnsSurface()) noticeSurface.close()
    }
    function dismissNotif() { finishActiveNotification(false) }
    Connections {
        target: root
        function onSatelliteActivityHandleChanged() {
            if (root.notificationSurfaceHandle && !root.notificationSurfaceOwnsSurface()) root.interruptNotification()
        }
        function onTimerDoneShowingChanged() { if (root.timerDoneShowing) root.interruptNotification() }
        function onCfgNotifChanged() { if (!root.cfgNotif) root.interruptNotification() }
        function onLivingEventActiveChanged() { if (!root.livingEventActive) Qt.callLater(root.presentNotice) }
    }
    Connections {
        target: aiSatelliteDialog
        function onVisibleChanged() {
            if (aiSatelliteDialog.visible || !root.notificationSurfaceHandle) return
            if (noticeSurface.phase !== 'drop') { root.interruptNotification(); return }
            root.notificationSurfaceHandle=0
            root.notices=root.notices.slice(1)
            noticeSurface.abort()
            Qt.callLater(root.presentNotice)
        }
    }
    // Only admission retry, using the existing queue; no additional notification producer.
    Timer { interval: 250; running: root.notices.length > 0 && !noticeSurface.busy; repeat: true; onTriggered: root.presentNotice() }
    property bool mediaGrace: false
    Connections {
        target: root.mpris
        function onPlayingChanged() { if (root.mpris && !root.mpris.playing) { root.mediaGrace = true; pausedGrace.restart() } }
    }
    Timer { id: pausedGrace; interval: 6000; onTriggered: root.mediaGrace = false }
    readonly property string stableMode: cfgTimer && timerRemaining > 0 ? 'timer' : mpris && mpris.hasPlayer && (mpris.playing || mediaGrace) ? 'media' : 'idle'
    // El modo notif depende del GRANT del arbiter, no de la ocupación de la cola.
    readonly property string islandMode: Logic.mode(timerDoneShowing, activePresentationKind === 'notification', livingEventActive, cfgTimer && timerRemaining > 0, mpris && mpris.hasPlayer && mpris.playing, mpris && mpris.hasPlayer && mediaGrace)
    readonly property string secondaryMode: islandMode === 'event' ? '' : islandMode !== 'timer' && timerRunning && timerRemaining > 0 && timerDeadline > Date.now() ? 'timer' : islandMode !== 'media' && mpris && mpris.hasPlayer && mpris.playing ? 'media' : ''
    // Measure event text at its existing font sizes; grow the capsule, not shrink text.
    TextMetrics {
        id: eventTitleMetrics
        text: root.livingEvent.title || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "System")
        font.pixelSize: 14
        font.weight: Font.DemiBold
    }
    TextMetrics {
        id: eventBodyMetrics
        text: root.livingEvent.body || ''
        font.pixelSize: 13
        font.weight: Font.Medium
    }
    readonly property real eventWidth: Math.max(Logic.widthFor('event'),
        Math.ceil(Math.max(eventTitleMetrics.advanceWidth, eventBodyMetrics.advanceWidth)) + 61)
    property real liveHeight: 44 // Candidate: 46px reserve inside a 54px panel.
    Behavior on liveHeight { SpringAnimation { spring: 2.6; damping: 0.26; mass: 1; epsilon: 0.01 } }
    readonly property real elasticBaseWidth: overlay.visible ? openingWidth : islandMode === 'event' ? eventWidth : islandMode === 'idle' ? 82 : Logic.widthFor(islandMode)
    property real nativeWidth: 0
    property real animatedWidth: Math.min(500, Math.max(elasticBaseWidth, nativeWidth) + ((elasticAppVisible || transferVisible) ? 174 : 0))
    readonly property real liveWidth: Math.max(82, Math.min(500, animatedWidth))
    Behavior on animatedWidth { SpringAnimation { spring: 2.6; damping: 0.26; mass: 1; epsilon: 0.01 } }
    property real radius: 14
    property var anchorItem: null
    property string selectedMode: 'idle'
    property real reveal: 0
    property bool opening: false
    property bool notifAuto: false
    property real expandedHeight: overlaySurface.naturalExpandedHeight
    Behavior on expandedHeight { SpringAnimation { spring: 2.6; damping: 0.26; epsilon: 0.01 } }
    property real openingWidth: 64
    property string openingMode: 'idle'
    function selectMode(mode) { selectedMode = mode }
    function openIsland(mode, fromWidth) {
        if (!anchorItem) return
        if (overlay.visible) { closeIsland(); return }
        openingWidth = fromWidth || liveWidth
        var requested = mode || islandMode
        selectedMode = requested === 'event' ? stableMode : requested
        openingMode = islandMode
        var p = anchorItem.mapToGlobal(root.anchorItem.width / 2, (anchorItem.height - root.liveHeight) / 2)
        // Establish the panel as transient parent, then use explicit geometry:
        // normal visualParent positioning would put a separate popup below it.
        overlay.visualParent = anchorItem
        overlay.visualParent = null
        overlay.x = Math.round(p.x - 250)
        overlay.y = Math.round(p.y)
        reveal = 0
        opening = true
        overlay.visible = true
        if (!notifAuto) overlay.requestActivate()
        expandAnim.restart()
    }
    function closeIsland() {
        if (activePresentationKind === 'notification' && !finishingNotification) {
            finishActiveNotification(true)
            return
        }
        if (!overlay.visible || !opening) return
        opening = false
        if (notifAuto) {
            notifAuto = false
            noticeExposure = 0
        }
        collapseAnim.restart()
    }
    function handleWheel(delta) {
        if (islandMode !== 'media' || !mpris || !delta) return
        if (cfgWheel && mpris.adjustVolume(delta > 0 ? 0.05 : -0.05)) return
        delta > 0 ? mpris.next() : mpris.previous()
    }
    SpringAnimation {
        id: expandAnim
        target: root
        property: 'reveal'
        to: 1
        spring: 2.6; damping: 0.22; mass: 1; epsilon: 0.002
    }
    SequentialAnimation {
        id: collapseAnim
        ScriptAction { script: expandAnim.stop() }
        SpringAnimation { target: root; property: 'reveal'; to: 0; spring: 2.6; damping: 0.26; mass: 1; epsilon: 0.002 }
        ScriptAction { script: { overlay.visible = false; Qt.callLater(root.presentNotice) } }
    }
    toolTipMainText: 'Island'
    toolTipSubText: islandMode === 'event' ? livingEvent.title + ' · ' + livingEvent.body : islandMode === 'timer' ? mmss(timerRemaining) + (timerRunning ? ' · En marcha' : ' · En pausa') : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Click to expand")
    onExpandedChanged: if (expanded) { expanded = false; openIsland() }
    compactRepresentation: Item {
        id: compact
        // Concepto A: el borde visual real incluye el botón satélite (42px con media/timer).
        readonly property real visualRightEdge: centeredMother.x + root.liveWidth + satellite.width
        readonly property real logicalWidth: Plasmoid.containment.screenGeometry.width
        // On cramped outputs, reserve space for the drawn capsule and side
        // controls instead of carrying the 560 px desktop margin into the grid.
        Layout.minimumWidth: logicalWidth > 0 && logicalWidth < 1540
            ? Math.max(230, root.liveWidth + 128)
            : Math.max(560, root.liveWidth + 240)
        // Elastic V1: reserva fija para cápsula central y esfera simultáneas.
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: root.liveHeight + 2
        Layout.preferredHeight: Layout.minimumHeight
        Component.onCompleted: root.anchorItem = compact
        Component.onDestruction: if (root.anchorItem === compact) root.anchorItem = null
        activeFocusOnTab: true
        Keys.onReturnPressed: root.openIsland()
        Keys.onSpacePressed: root.openIsland()
        Item {
            id: centeredMother
            StatusIndicators { anchors.right: parent.left; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter }
            x: (compact.width - root.liveWidth) / 2
            width: root.liveWidth + satellite.width
            height: parent.height
            MouseArea {
                width: root.liveWidth; height: parent.height
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                onClicked: mouse => mouse.button === Qt.MiddleButton ? root.dismissNotif() : root.openIsland()
                onWheel: wheel => root.handleWheel(wheel.angleDelta.y)
            }
            AuroraCapsule {
                anchors.verticalCenter: parent.verticalCenter
                width: root.liveWidth
                height: root.liveHeight
                visible: !overlay.visible
                capsuleRadius: root.liveHeight / 2
                safeEdgeInset: true
                edgeOnly: true
                edgeWidth: 1.5
                studioManaged: true
                glassColor: '#ed101b29'
                energy: Math.min(1, root.senseEnergy * 0.8 + root.musicEnergy * 0.6)
            }
            NativeSessionView { id: nativeSessionView }
            Binding { target: root; property: "nativeWidth"; value: nativeShortcut.requestedWidth }
            NativePacmanIslandShortcut {
                id: nativeShortcut
                y: (parent.height-height)/2
                width: root.liveWidth
                height: Math.min(39,parent.height)
                z: 5
                snapshot: nativeSessionView.snapshot
                producerAvailable: nativeSessionView.available
                notificationAllowed: !root.transferVisible && !root.elasticAppVisible && !root.updateShortcutActive && notificationPrivacy.allowed &&
                    !root.notifAuto && !root.livingEventActive && !root.timerDoneShowing &&
                    !root.aiSatelliteActive && !overlay.visible && width>=68
                onFocusNativeSession: key => nativeSessionView.requestNativeFocus(key)
            }
            IslandUpdateProgress {
                id: updateShortcut
                y: (parent.height-height)/2
                width: root.liveWidth
                height: Math.min(39,parent.height)
                frameless: true
                tight: width < 146
                evidence: root.updateProjection || ({stage:"idle"})
                visible: root.updateShortcutActive &&
                         notificationPrivacy.allowed && !root.notifAuto && !root.livingEventActive &&
                         !root.timerDoneShowing && !root.aiSatelliteActive && !overlay.visible && width>=68
                z: 5
                onOpenBatch: (key) => { if (updateSession.item) updateSession.item.requestOpen(key) }
                onVisibleChanged: {
                    if (root.updateProjection)
                        console.warn("CAPSULE_UPDATE_ISLAND",visible,root.updateProjection.batch,
                                     root.updateProjection.seq,root.livingEventActive,root.notifAuto,root.aiSatelliteActive)
                }
            }
            IslandSurface {
                id: compactSurface
                width: Math.min(root.elasticBaseWidth, root.liveWidth); height: root.liveHeight
                anchors.verticalCenter: parent.verticalCenter
                island: root; visible: !overlay.visible && !updateShortcut.visible && !nativeShortcut.visible
                compactLegibility: true
                paintBackground: false
                animateWholeSurface: false
            }
            // V2: app-opening segment shares the existing inner capsule's horizontal space.
            // No second Dialog, no changes to Hija or to the media controls.
            Item {
                id: elasticAppSegment
                readonly property bool active: root.elasticAppVisible || root.transferVisible
                readonly property bool reducedMotion: Kirigami.Units.longDuration <= 1
                readonly property bool indeterminate: root.transferVisible && !transfers.presentation.terminal && transfers.presentation.progress < 0
                property real enterOffset: active ? 0 : -8
                property real stateShift: 0
                property real contentAlpha: 1
                property real iconScale: 1
                property real smoothProgress: transfers.presentation.progress >= 0 ? transfers.presentation.progress / 100 : 0
                property string lastPresentationKey: ''
                property string lastShownText: ''
                property var lastShownIcon: ''
                readonly property string liveText: root.transferVisible ? transfers.presentation.text
                    : (root.elasticAppName !== '' ? root.elasticAppName + ' abierto' : lastShownText)
                readonly property var liveIcon: root.transferVisible ? transfers.presentation.icon
                    : (root.elasticAppName !== '' ? root.elasticAppIcon : lastShownIcon)
                onLiveTextChanged: if (active && liveText !== '') lastShownText = liveText
                onLiveIconChanged: if (active && liveIcon !== '') lastShownIcon = liveIcon
                Accessible.name: root.transferVisible ? transfers.presentation.text + " · " + transfers.presentation.detail : root.elasticAppName
                x: root.elasticBaseWidth
                visible: !overlay.visible
                anchors.verticalCenter: parent.verticalCenter
                height: root.liveHeight - 2
                width: Math.max(0, root.liveWidth - root.elasticBaseWidth)
                clip: true
                opacity: active ? 1 : 0
                Behavior on opacity {
                    enabled: !elasticAppSegment.reducedMotion
                    NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
                }
                Behavior on enterOffset {
                    enabled: !elasticAppSegment.reducedMotion
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }
                Behavior on smoothProgress {
                    enabled: !elasticAppSegment.reducedMotion && root.transferVisible && !transfers.presentation.terminal && transfers.presentation.progress >= 0
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }
                onActiveChanged: {
                    if (!active) {
                        stateChangeAnim.stop()
                        stateShift = 0
                        contentAlpha = 1
                        iconScale = 1
                        lastPresentationKey = ''
                    }
                }
                Connections {
                    target: root
                    function onTransferVisibleChanged() {
                        elasticAppSegment.lastPresentationKey = root.transferVisible
                            ? String(transfers.presentation.key || '') : ''
                    }
                }
                Connections {
                    target: transfers
                    function onPresentationChanged() {
                        var key = String(transfers.presentation.key || '')
                        if (!root.transferVisible || !key) {
                            elasticAppSegment.lastPresentationKey = ''
                            return
                        }
                        if (elasticAppSegment.lastPresentationKey !== '' && elasticAppSegment.lastPresentationKey !== key && !elasticAppSegment.reducedMotion) {
                            stateChangeAnim.restart()
                        }
                        elasticAppSegment.lastPresentationKey = key
                    }
                }
                ParallelAnimation {
                    id: stateChangeAnim
                    NumberAnimation { target: elasticAppSegment; property: 'contentAlpha'; from: 0.35; to: 1; duration: 180; easing.type: Easing.OutCubic }
                    NumberAnimation { target: elasticAppSegment; property: 'stateShift'; from: -4; to: 0; duration: 180; easing.type: Easing.OutCubic }
                    SequentialAnimation {
                        NumberAnimation { target: elasticAppSegment; property: 'iconScale'; from: 0.86; to: transfers.presentation.terminal ? 1.12 : 1.0; duration: 105; easing.type: Easing.OutQuad }
                        NumberAnimation { target: elasticAppSegment; property: 'iconScale'; to: 1.0; duration: 145; easing.type: Easing.OutCubic }
                    }
                }
                Rectangle {
                    x: 0; anchors.verticalCenter: parent.verticalCenter
                    width: 1; height: 19; color: '#8fe8fb'; opacity: 0.75
                }
                Row {
                    x: 12 + elasticAppSegment.enterOffset + elasticAppSegment.stateShift
                    opacity: elasticAppSegment.contentAlpha
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 7
                    ResolvedIcon {
                        width: 19; height: 19
                        scale: elasticAppSegment.iconScale
                        source: elasticAppSegment.liveIcon
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.transferVisible && !transfers.presentation.terminal ? 92 : 126
                        Behavior on width {
                            enabled: !elasticAppSegment.reducedMotion
                            NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
                        }
                        textFormat: Text.PlainText
                        text: elasticAppSegment.liveText
                        elide: Text.ElideRight
                        color: '#f0faff'; font.pixelSize: 12
                    }
                    Text {
                        visible: root.transferVisible && !transfers.presentation.terminal
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30; horizontalAlignment: Text.AlignRight
                        text: transfers.presentation.progress >= 0 ? transfers.presentation.progress + '%' : '…'
                        color: '#f0faff'; font.pixelSize: 11
                    }
                }
                Rectangle {
                    visible: root.transferVisible && !transfers.presentation.terminal
                    x: 12; y: parent.height - 6
                    width: Math.max(0, parent.width - 24); height: 2; radius: 1
                    clip: true
                    color: '#304dd8ff'
                    Rectangle {
                        visible: transfers.presentation.progress >= 0
                        width: transfers.presentation.progress >= 0
                            ? parent.width * Math.max(0, Math.min(1, elasticAppSegment.smoothProgress)) : 0
                        height: parent.height; radius: 1; color: '#8fe8fb'
                    }
                    Rectangle {
                        visible: elasticAppSegment.indeterminate
                        property real phase: 0.5
                        width: Math.min(parent.width, Math.max(16, parent.width * 0.34))
                        x: Math.max(0, parent.width - width) * (elasticAppSegment.reducedMotion ? 0.5 : phase)
                        height: parent.height; radius: 1; color: '#8fe8fb'
                        opacity: transfers.presentation.paused ? 0.55 : 0.92
                        SequentialAnimation on phase {
                            running: elasticAppSegment.indeterminate && !elasticAppSegment.reducedMotion
                                && !transfers.presentation.paused && elasticAppSegment.visible
                            loops: Animation.Infinite
                            NumberAnimation { from: 0; to: 1; duration: 920; easing.type: Easing.InOutSine }
                            NumberAnimation { from: 1; to: 0; duration: 920; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
            // Línea: sin yema de gota — la hija nace de la línea, no de un punto.
            Rectangle {
                id: aiMotherBud
                visible: false
                width: 8 + 8 * root.aiMotherTension
                height: width
                radius: width / 2
                x: root.liveWidth - width * 0.52
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(0.22, 0.72, 0.92, 0.52 + 0.28 * root.aiMotherTension)
                border.width: 1.4
                border.color: Qt.rgba(0.96, 0.99, 1.0, 0.72)
                opacity: Math.min(1, root.aiSatelliteBirth / 0.10) * Math.min(1, (0.58-root.aiSatelliteBirth)/0.10)
                scale: 0.82 + 0.24 * root.aiMotherTension
            }
            // Capa de efectos de llegada: halo lateral + onda de choque + chispas.
            // No intercepta clics; el panel la recorta a sus 40px (todo es lateral).
            IslandFx {
                id: fxLayer
                x: -80; width: root.liveWidth + 160; height: root.liveHeight + 2
                anchors.verticalCenter: parent.verticalCenter
                island: root
            }
            // Insignia con el conteo cuando hay avisos apilados.
            Rectangle {
                visible: root.notices.length > 1 && !overlay.visible
                x: root.liveWidth - 22; y: 1; width: 19; height: 19; radius: 9.5
                color: '#b45cff'
                border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.55)
                Text {
                    anchors.centerIn: parent; text: root.notices.length
                    color: 'white'; font.pixelSize: 10; font.weight: Font.Bold
                }
            }
            Item {
                id: satellite
                x: root.liveWidth
                width: 42; height: parent.height; clip: false
                opacity: 1
                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                ActivitySphere {
                    objectName: 'volumeSphere'
                    x: 4; anchors.verticalCenter: parent.verticalCenter
                    active: root.sphereVolumeActive && root.liveWidth <= 464 && !overlay.visible
                        && !root.livingEventActive && !root.aiSatelliteActive && !root.notifAuto && !root.timerDoneShowing
                    value: root.sphereVolume; muted: root.sphereMuted
                    caption: root.sphereMuted ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Audio muted") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Volume ") + Math.round(root.sphereVolume * 100) + '%'
                }
                AuroraCapsule {
                    visible: !root.sphereVolumeActive && !!root.secondaryMode
                    x: 6; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36
                    scale: root.secondaryMode ? 1 : 0.45
                    Behavior on scale { SpringAnimation { spring: 3.0; damping: 0.28; epsilon: 0.01 } }
                    capsuleRadius: 18; glassColor: '#f208101b'; energy: 0.08
                }
                IslandButton {
                    interactionSpec: root.interactionSpec
                    interactionMotionAllowed: root.interactionMotionAllowed
                    visible: !root.sphereVolumeActive && !!root.secondaryMode
                    x: 6; anchors.verticalCenter: parent.verticalCenter; width: 36; height: 36
                    icon: root.secondaryMode === 'timer' ? 'chronometer' : (root.mpris && root.mpris.applicationIcon || 'audio-x-generic')
                    color: 'transparent'; border.width: 0
                    Accessible.name: root.secondaryMode === 'timer' ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Timer running") : (root.mpris && root.mpris.identity || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Media playing"))
                    onClicked: { if (overlay.visible) root.selectMode(root.secondaryMode); else root.openIsland(root.secondaryMode) }
                }
            }
        }
    }
    fullRepresentation: Item { implicitWidth: 1; implicitHeight: 1 }
    // Satellite Island v2.3 WAO — desprendimiento elástico coordinado madre/gota/hija.
    // Ventana hermana: puede existir fuera de los límites del plasmoide.
    // La animación comienza como una gota y sólo después gana anchura de isla.
    PlasmaCore.Dialog {
        id: aiSatelliteDialog
        visible: false
        location: PlasmaCore.Types.Floating
        type: PlasmaCore.Dialog.Notification
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint | Qt.WindowDoesNotAcceptFocus
        backgroundHints: PlasmaCore.Types.NoBackground
        hideOnWindowDeactivate: false
        mainItem: Item {
            id: notificationWindowFrame
            property real allocatedExtension: 0
            width: 252; height: 120 + allocatedExtension
            Connections {
                target: noticeSurface
                function onPhaseChanged() {
                    if (noticeSurface.phase === 'expanding')
                        notificationWindowFrame.allocatedExtension = Math.ceil(noticeSurface.desiredExtension)
                    else if (noticeSurface.phase === 'idle' || noticeSurface.phase === 'drop')
                        notificationWindowFrame.allocatedExtension = 0
                }
            }
            Timer {
                id: noticeReturnBarrier
                property int ownerHandle: 0
                interval: 16; repeat: true
                onTriggered: {
                    if (ownerHandle !== root.notificationSurfaceHandle || ownerHandle !== root.satelliteActivityHandle
                        || noticeSurface.phase !== 'drop') { stop(); return }
                    if (noticeSurface.extension !== 0 || aiSatelliteDialog.width !== 252 || aiSatelliteDialog.height < 120) return
                    stop(); aiSatelliteReturn.restart()
                }
            }
            Item {
            id: satelliteNaturalFrame
            width: 252; height: 120
            // Línea: tension (isla) -> lineDraw (la línea se dibuja) -> expand (la hija se expande).
            readonly property real tension: Math.min(1, root.aiSatelliteBirth / 0.30)
            readonly property real lineDraw: root.auroraLineProgress
            readonly property real expand: root.auroraDaughterProgress
            // La línea aurora: se dibuja de arriba a abajo, permanece hasta que Hija se cierre.
            Rectangle {
                id: birthLine
                x: 124.5; y: 0
                width: 3; height: 40
                radius: 1.5
                visible: false // Candidate: line hidden; progress and lifecycle retained.
                opacity: Math.min(1, parent.lineDraw / 0.25)
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: "#40FFA6" }
                    GradientStop { position: 0.35; color: "#4DD8FF" }
                    GradientStop { position: 0.7; color: "#A666FF" }
                    GradientStop { position: 1.0; color: "#FF66D9" }
                }
                transform: Scale {
                    origin.y: 0
                    yScale: satelliteNaturalFrame.lineDraw
                }
                // Pulso visual discreto descendente, sin atribuirle actividad de IA.
                Rectangle {
                    id: auroraFlowPulse
                    width: 3; height: 9; radius: 1.5
                    x: 0; y: -9
                    color: "#D9FFFF"
                    opacity: visible ? 0.72 : 0
                    visible: birthLine.visible && satelliteNaturalFrame.expand >= 0.999
                    SequentialAnimation on y {
                        running: auroraFlowPulse.visible
                        loops: Animation.Infinite
                        NumberAnimation { from: -9; to: 40; duration: 1600; easing.type: Easing.InOutSine }
                        PauseAnimation { duration: 700 }
                    }
                }
            }
            Item {
                id: satelliteBody
                // Línea: nace de la línea (3px) y se expande a ventana (252px).
                // Sin vuelo, sin morph: una sola expansión horizontal.
                x: 0; y: 48 - 8 * (1 - Math.max(0, Math.min(1, parent.expand)))
                width: 252
                height: 72 + noticeSurface.extension
                opacity: Math.min(1, parent.expand)
                clip: true
                // Línea: vidrio simple que aparece con la expansión.
                Item {
                    id: satelliteGlass
                    width: parent.width
                    height: parent.height
                    Rectangle { anchors.fill: parent; radius: 16; color: Qt.rgba(0.01,0.018,0.032,0.94); border.width: 1.5; border.color: Qt.rgba(0.94,0.98,1.0,0.88); antialiasing: true }
                    // Aurora REAL de las barras: shader GLSL con 3 bandas fluyendo.
                    // Responde al mouse: las bandas se curvan hacia el cursor.
                    // (Sin OpacityMask: el clip del cuerpo recorta; esquinas las da el vidrio.)
                    Item {
                        id: auroraInterior
                        anchors.fill: parent
                        visible: satelliteNaturalFrame.expand > 0.5
                        opacity: 0.50 * Math.min(1, (satelliteNaturalFrame.expand - 0.5) / 0.5)
                        HoverHandler {
                            id: auroraHover
                            blocking: false
                        }
                        ShaderEffect {
                            anchors.fill: parent
                            property real pointerX: auroraHover.point.position.x / Math.max(1, auroraInterior.width)
                            property real pointerY: auroraHover.point.position.y / Math.max(1, auroraInterior.height)
                            property vector2d pointer: Qt.vector2d(pointerX, pointerY)
                            property real influence: auroraHover.hovered ? 1 : 0
                            property real aspect: width / Math.max(1, height)
                            Behavior on influence { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                            Behavior on pointerX { NumberAnimation { duration: 100 } }
                            Behavior on pointerY { NumberAnimation { duration: 100 } }
                            property real phase: 0
                            property real seed: 42.0
                            fragmentShader: Qt.resolvedUrl("aurora.frag.qsb")
                            NumberAnimation on phase {
                                from: 0; to: 6283.1853; duration: 2094395
                                loops: Animation.Infinite
                            }
                        }
                    }
                    // Single cold outline; the existing Aurora shader and accent remain.
                    // Línea: hairline aurora — nace con la expansión.
                    Rectangle {
                        x: 22; y: 1; width: Math.max(0, parent.width - 44); height: 2; radius: 1
                        opacity: 0.85 * Math.min(1, satelliteNaturalFrame.expand / 0.4)
                        visible: opacity > 0.01
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#40FFA6" }
                            GradientStop { position: 0.35; color: "#4DD8FF" }
                            GradientStop { position: 0.7; color: "#A666FF" }
                            GradientStop { position: 1.0; color: "#FF66D9" }
                        }
                    }
                }
                Item {
                    id: satelliteHeader
                    readonly property bool notificationHeader: root.notificationSurfaceOwnsSurface() && noticeSurface.busy
                    readonly property real notificationIconSize: 34
                    anchors.left: parent.left; anchors.right: parent.right
                    anchors.leftMargin: 17; anchors.rightMargin: 17
                    y: notificationHeader ? 8 : 10; height: notificationHeader ? 56 : 52
                    visible: satelliteBody.parent.expand > 0.25
                    opacity: Math.max(0,Math.min(1,(satelliteBody.parent.expand-0.25)/0.35))
                    Rectangle {
                        visible: satelliteHeader.notificationHeader
                        x: 0; y: (parent.height-40)/2; width: 40; height: 40; radius: 12
                        color: '#182c3b'; border.width: 1; border.color: Qt.rgba(0.94,0.98,1.0,0.34)
                    }
                    ResolvedIcon {
                        visible: satelliteHeader.notificationHeader
                        x: 3; y: (parent.height-satelliteHeader.notificationIconSize)/2; width: satelliteHeader.notificationIconSize; height: satelliteHeader.notificationIconSize
                        source: noticeSurface.notice.lastIcon
                        applicationSource: noticeSurface.notice.lastAppIcon
                        fallback: 'notifications'; color: 'white'
                    }
                    HijaContent {
                        id: satelliteHeaderContent
                        x: 44; width: Math.max(0,parent.width-44); height: parent.height
                        visible: satelliteHeader.notificationHeader
                        compact: true; headerOnly: true; messageFirstHeader: true
                        value: HijaContentProjection.notice(noticeSurface.notice)
                    }
                    Flickable {
                        id: activityContentViewport
                        objectName: 'activityContentViewport'
                        visible: !satelliteHeader.notificationHeader
                        anchors.left: parent.left; anchors.right: parent.right; y: 0; height: 36; clip: true
                        contentWidth: width; contentHeight: activityContent.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight>height
                        onVisibleChanged: if (!visible) contentY=0
                        HijaContent {
                            id: activityContent
                            width: activityContentViewport.width
                            compact: true; showSource: false
                            value: HijaContentProjection.activity(root.satelliteActivitySource, root.aiSatelliteState,
                                root.aiSatelliteDetail, root.aiSatelliteTitle)
                            onValueChanged: activityContentViewport.contentY=0
                        }
                        Rectangle {
                            // Genuine overflow indicator; never a system action or progress percentage.
                            visible: activityContentViewport.contentHeight>activityContentViewport.height
                            x: parent.width-2; y: activityContentViewport.contentY
                            width: 2; height: parent.height; radius: 1; color: '#536977'
                        }
                    }
                    Text {
                        visible: !satelliteHeader.notificationHeader
                        x: 0; y: 39; width: parent.width; height: 13
                        text: activityContent.model.source + (activityContent.model.label ? " · " + activityContent.model.label : "")
                        textFormat: Text.PlainText; elide: Text.ElideRight
                        font.pixelSize: 11; color: '#ADBDCA'
                    }
                }
                SatelliteNotification {
                    id: noticeSurface
                    interactionSpec: root.interactionSpec
                    interactionMotionAllowed: root.interactionMotionAllowed
                    z: 1 // text only; the natural body owns the single background
                    x: 0; y: 0
                    width: 252; height: parent.height
                    naturalHeight: 72
                    // Línea: el contenido aparece con la expansión, revelado por el clip.
                    opacity: Math.max(0, Math.min(1, (satelliteNaturalFrame.expand - 0.35) / 0.4))
                    visible: opacity > 0.01
                    showFullTitle: satelliteHeaderContent.titleTruncated
                    permitted: notificationPrivacy.allowed
                    landed: root.aiSatelliteBirth >= 0.999 && !aiSatelliteBirthAnim.running
                    maximumHeight: Math.max(38, Math.min(320,
                        Screen.virtualY + Screen.desktopAvailableHeight - aiSatelliteDialog.y - 34))
                    onPresented: function(eventId) {
                        if (!root.notificationSurfaceOwnsSurface() || !aiSatelliteDialog.visible) return
                        if (!root.planVigiaSatellite(true).fit) {
                            Qt.callLater(root.interruptNotification)
                            return // No visible presentation; no ACK.
                        }
                        const offer = noticeSurface.notice.updateOffer
                        if (offer) senses.updatePresented(offer)
                        else root.vigiaPresented(eventId)
                    }
                    onDiagnoseRequested: function(unit) {
                        if (!root.notificationSurfaceOwnsSurface()) return
                        const item = noticeSurface.notice
                        if (item.updateOffer) {
                            if (senses.openUpdateReview(item.updateOffer))
                                noticeSurface.diagnosisFeedback = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Opening local review…")
                            else noticeSurface.diagnosisFeedback = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "The review is no longer available.")
                            return
                        }
                        if (senses.openVigiaDiagnosis(item.vigiaEventId, item.diagnosis, unit))
                            noticeSurface.diagnosisFeedback = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Opening local diagnostics…")
                    }
                    onReadyToReturn: function(handle) {
                        if (handle === root.notificationSurfaceHandle && handle === root.satelliteActivityHandle
                            && extension === 0) { noticeReturnBarrier.ownerHandle=handle; noticeReturnBarrier.restart() }
                    }
                }
            }
            }
        }
    }
    PlasmaCore.Dialog {
        id: overlay
        visible: false
        location: PlasmaCore.Types.Floating
        type: PlasmaCore.Dialog.AppletPopup
        flags: Qt.Tool | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        backgroundHints: PlasmaCore.Types.NoBackground
        hideOnWindowDeactivate: false
        onActiveChanged: if (!active && visible && !root.notifAuto && root.reveal > 0.5) root.closeIsland()
        mainItem: Item {
            readonly property bool showUpdateReceipt: overlay.visible && !root.notifAuto &&
                notificationPrivacy.allowed && !!root.updateProjection &&
                (root.updateProjection.stage === "result" || root.updateShortcutActive)
            width: 500
            height: root.expandedHeight + 24 + (showUpdateReceipt ? 42 : 0)
            focus: true
            Keys.onEscapePressed: root.closeIsland()
            MouseArea { anchors.fill: parent; onClicked: root.closeIsland() }
            IslandSurface {
                id: overlaySurface
                closedHeight: root.liveHeight
                x: (parent.width - width) / 2
                y: 0
                opacity: 0.72 + 0.28 * Math.min(1, root.reveal)
                width: root.openingWidth + ((root.selectedMode === 'notif' ? 480 : 380) - root.openingWidth) * Math.max(0, Math.min(1.035, root.reveal))
                height: Math.max(root.liveHeight, root.liveHeight + (root.expandedHeight - root.liveHeight) * Math.max(0, Math.min(1.035, root.reveal)))
                
                island: root; reveal: Math.max(0, Math.min(1, root.reveal))
                HoverHandler { id: noticeHover }
                mode: root.reveal < 0.15 ? root.openingMode : root.selectedMode
                
            }
            Controls.Button {
                anchors.top: overlaySurface.bottom
                anchors.topMargin: 6
                anchors.horizontalCenter: overlaySurface.horizontalCenter
                z: 2
                visible: parent.showUpdateReceipt && root.reveal > 0.85
                text: root.updateProjection && root.updateProjection.stage === "result" ?
                    KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "View update receipt") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "View update")
                onClicked: {
                    const projection = root.updateProjection
                    if (projection && updateSession.item) {
                        updateSession.item.requestOpen(projection.batch)
                        root.closeIsland()
                    }
                }
            }
            IslandFx {
                id: overlayFx
                anchors.centerIn: overlaySurface
                width: overlaySurface.width + 160; height: overlaySurface.height + 80
                island: root
            }
        }
    }
}
