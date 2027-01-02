import org.kde.ki18n
import QtQuick
import Aurvi.Studio 1.0 as Studio
import org.capsuleos.nativepacman 1.0
import QtQuick.Window
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support

// v0.4.3: la cápsula con el ojo vive en el panel (compacta); al pulsar
// se abre la interfaz HUD estilo JARVIS (completa).
PlasmoidItem {
    id: root
    Studio.PopupStyle { id: popupStyle }
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    // v0.7.1: el atajo global vía Plasmoid.globalShortcut no compila en
    // este Plasma 6 ("unsupported type QKeySequence"); se investiga el
    // mecanismo correcto y vuelve en la 0.7.2.
    toolTipMainText: "Aurvi Mind"
    toolTipSubText: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Open interface")
    Loader {
        id:interactionReader
        active:!root.welcomeSetupOnly
        source:"InteractionReader.qml"
    }
    Studio.InteractionResolver { id: iaInteraction; consumer:"mind.ia"; reportLocal:!root.welcomeSetupOnly; reportGeneral:false }
    readonly property var interactionStyle:interactionReader.status===Loader.Ready?interactionReader.item.style:"aurora"
    property bool busy: false
    property string projectedOpenKey: ""
    property bool labDecisionPinned: false
    onUpdateProjectionChanged: if (!updateProjection || updateProjection.stage!=="plan") labDecisionPinned=false
    readonly property var updateProjection: updateSession.item ? updateSession.item.value : null
    Loader {
        id: updateSession
        active: true; source: "UpdateProjection.qml"
        
    }
    Connections {
        target: updateSession.item
        function onOpenBatch(key) { root.requestProjectedUpdateBatch(key) }
    }
    function requestProjectedUpdateBatch(key) {
        if (!updateProjection || (!updateProjection.authorized && updateProjection.stage!=="plan") || !key ||
                key!==updateProjection.batch || welcomeSetupOnly) return false
        root.projectedOpenKey=key
        if (updateProjection.stage==="plan") root.labDecisionPinned=true
        root.expanded=true
        return true
    }
    // Aurora Flow: heartbeat for a real user question only (not pending actions).
    // The bridge expires this signal after 5 seconds if the HUD disappears.
    property bool auroraQuestionActive: false
    function publishAuroraQuestion() {
        const flag = auroraQuestionActive ? "1" : "0"
        auroraPublisher.connectSource('d="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"; f="$d/capsule-aurora-question"; t="$f.tmp.$$"; printf "' + flag + ' %s\n" "$(date +%s)" > "$t" && mv -f "$t" "$f"')
    }
    Plasma5Support.DataSource {
        id: auroraPublisher
        engine: "executable"
        connectedSources: []
        onNewData: function(name, data) { disconnectSource(name) }
    }
    Timer {
        interval: 2000
        running: root.auroraQuestionActive
        repeat: true
        onTriggered: root.publishAuroraQuestion()
    }

    readonly property bool welcomeSetupOnly: Qt.application.arguments.indexOf("capsule-welcome-setup") >= 0
    property string chatCommand: {
        if (welcomeSetupOnly) return '"/usr/bin/capsule-ai-native"'
        const configured = String(Plasmoid.configuration.chatCommand || "capsule-agent")
        if (configured === "capsule-opencode-bridge") return '"/usr/lib/capsule/actions/capsule-opencode-bridge"'
        if (configured === "capsule-agent") return '"/usr/lib/capsule/actions/capsule-agent"'
        return configured
    }
    // Pin: fijado, el popup no se cierra al perder el foco.
    property bool popupPinned: false
    property bool observationActive: false
    property bool attachmentDialogOpen: false
    readonly property bool updateApprovalInFlight: !!updateSession.item && updateSession.item.approvalInFlight
    hideOnWindowDeactivate: !(NativePacman.active && !NativePacman.sessionId) && !updateApprovalInFlight && !labDecisionPinned && !popupPinned && !attachmentDialogOpen && !observationActive

    // v0.7.0: semáforo de severidad — "", "info", "warning" o "critical".
    property bool vigiaAlert: false
    property string vigiaSeverity: ""
    property string vigiaResumen: ""
    property string vigiaCoverage: ""
    property string vigiaTimestamp: ""
    property string vigiaFirma: ""
    // Un solo estado: el acuse no equivale a recuperación.
    readonly property string orbSeverity: vigiaSeverity
    property real orbClock: 0
    Timer {
        interval: 33; repeat: true
        running: root.expanded || !!(root.compactRepresentationItem && root.compactRepresentationItem.visible)
        onTriggered: root.orbClock += 0.033
    }
    Component.onCompleted: {
        if (welcomeSetupOnly) {
            root.preferredRepresentation = root.fullRepresentation
            root.expanded = true
        }
    }
    // v0.7.6: métricas + briefing proactivo.
    property real vigiaDisco: -1
    property int vigiaUpdates: -1
    property int vigiaSnapshots: -1
    property string vigiaBriefing: ""
    // v0.7.9: si hay kernel pendiente, el briefing lo nombra ("5 UPDATES · KERNEL 6.16").
    property string vigiaKernel: ""
    property int vigiaSeq: 0
    property string vigiaBannerResumen: ""
    property string vigiaBannerSev: ""
    property var vigiaUnread: []
    property string vigiaOfferedKey: ""
    VigiaRecognition {
        id: vigiaRecognition
        onCompleted: (episode, revision, confirmed, outcome) => {
            if (!confirmed) root.vigiaOfferedKey = ""
            root.refreshVigia()
        }
    }

    property var vigiaContext: ({})
    property var vigiaBannerContext: ({})
    property int vigiaRefreshComplete: 0
    function buildVigiaContext(report) {
        return {
            checked_at: Number(report.checked_at || 0),
            checks: Array.isArray(report.checks) ? report.checks : [],
            alertMessages: Array.isArray(report.alertas) ? report.alertas : [],
            bluetooth_activity: Array.isArray(report.bluetooth_activity) ? report.bluetooth_activity : [],
            investigations: report.investigations || ({}),
            // El informe distingue "cero en caché" de un valor no disponible.
            updates: Number.isSafeInteger(report.updates) &&
                     report.updates >= 0 ? report.updates : -1
        }
    }
    function refreshVigia() {
        vigiaRecognition.expire()
        if (!vigiaDS.connectedSources.length) {
            const file = ".config/capsule-agent/vigia.json"
            vigiaDS.connectSource('/usr/bin/timeout --kill-after=1s 2s /usr/bin/cat -- "$HOME/' + file +
                '" && printf "\\036" && /usr/bin/timeout --kill-after=1s 6s /usr/bin/capsule-core --living-read')
        }
    }
    function checkVigiaPopup() {
        if (!root.expanded || !root.vigiaAlert) return
        const rows = root.vigiaUnread
        const key = JSON.stringify(rows.map(row => [row.id, row.episode_id, row.episode_revision]))
        if (key === root.vigiaOfferedKey) return
        root.vigiaOfferedKey = key
        root.vigiaBannerContext = {checked_at: root.vigiaContext.checked_at, checks: rows}
        root.vigiaBannerResumen = rows[0].message
        root.vigiaBannerSev = rows[0].severity
        root.vigiaSeq++
    }

    // v0.7.6: briefing proactivo — saluda con contexto real del sistema.
    function composeBriefing() {
        const h = new Date().getHours()
        const saludo = h >= 6 && h < 12 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "GOOD MORNING") : h >= 12 && h < 21 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "GOOD AFTERNOON") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "GOOD EVENING")
        const parts = [saludo]
        if (root.vigiaUnread.length) parts.push("⚠ " + String(root.vigiaUnread[0].message).split(";")[0])
        else if (root.vigiaSeverity !== "") parts.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "VIGÍA · ") + String(root.vigiaResumen).split(";")[0])
        else parts.push(root.vigiaCoverage !== "" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "PARTIAL COVERAGE: ") + root.vigiaCoverage : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "CHECKS SUCCESSFUL"))
        if (root.vigiaDisco >= 0) parts.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "DISK ") + Math.round(root.vigiaDisco) + "%")
        if (root.vigiaUpdates > 0) parts.push(root.vigiaUpdates + " UPDATES")
        if (root.vigiaKernel !== "") parts.push(root.vigiaKernel)
        if (root.vigiaSnapshots > 20) parts.push(root.vigiaSnapshots + " SNAPSHOTS")
        root.vigiaBriefing = parts.join(" · ")
    }

    onExpandedChanged: {
        if (root.expanded) {
            checkVigiaPopup()
            // Mismo lector y exclusión de solicitudes concurrentes; sin otro temporizador.
            root.refreshVigia()
        }
        // El trabajo continúa aunque se cierre la ventana.
    }

    // Refresh the existing report periodically and on explicit inspection.
    Plasma5Support.DataSource {
        id: vigiaDS
        engine: "executable"
        connectedSources: []
        onNewData: (sourceName, data) => {
            const src = sourceName
            if (data["exit code"] === undefined) return
            const out = data["exit code"] === 0 ? String(data["stdout"] || "").trim() : ""
            vigiaDS.disconnectSource(src)
            if (!out) { root.vigiaContext = ({}); root.vigiaUnread = []; root.vigiaAlert = false; root.vigiaSeverity = "info"; root.vigiaResumen = KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía has no data"); root.composeBriefing(); root.vigiaRefreshComplete++; return }
            try {
                const pieces = out.split("\u001e")
                const v = JSON.parse(pieces[0])
                const living = pieces.length > 1 ? JSON.parse(pieces[1]) : ({})
                const episodes = living.episodes || ({})
                root.vigiaContext = root.buildVigiaContext(v)
                const ts = String(v.timestamp || "")
                const age = Date.now() / 1000 - Number(v.checked_at || 0)
                const stale = !Number.isFinite(age) || age < 0 || age > 900
                const n = Array.isArray(v.alertas) ? v.alertas.length : 0
                const firma = String(v.firma || "")
                root.vigiaResumen = String(v.resumen || "")
                root.vigiaCoverage = Array.isArray(v.coverage) ? v.coverage.join("; ") : ""
                root.vigiaTimestamp = ts
                root.vigiaFirma = firma
                root.vigiaDisco = Number(v.disco_pct ?? -1)
                root.vigiaUpdates = parseInt(v.updates ?? -1, 10)
                root.vigiaSnapshots = parseInt(v.snapshots ?? -1, 10)
                // v0.7.9: updates importantes del vigía (kernel, mesa, nvidia...).
                let k = ""
                const imp = v.updates_importantes
                if (Array.isArray(imp)) {
                    for (let i = 0; i < imp.length; i++) {
                        const s = String(imp[i])
                        if (/^linux(-|\s|$)/.test(s)) { k = "KERNEL " + s.split(" -> ").pop().split(" ").pop(); break }
                    }
                }
                root.vigiaKernel = k
                const sm = String(v.severidad_max || "")
                root.vigiaSeverity = n > 0 && (sm === "info" || sm === "warning" || sm === "critical") ? sm : ""
                const presented = ({})
                root.vigiaUnread = stale ? [] : root.vigiaContext.checks.filter(function(row) {
                    if (row.status !== "alert" || (row.attention === false && row.severity !== "critical")) return false
                    const key = row.episode_id + "/" + row.episode_revision
                    if (vigiaRecognition.presented[key]) presented[key] = vigiaRecognition.presented[key]
                    const episode = episodes[row.episode_id]
                    if (!row.episode_revision) return true
                    return episode && episode.event && episode.event.revision === row.episode_revision && !episode.seen
                }).sort((a,b) => Number(b.severity === "critical") - Number(a.severity === "critical"))
                vigiaRecognition.presented = presented
                root.vigiaAlert = root.vigiaUnread.length > 0
                if (!root.vigiaAlert) {
                    root.vigiaOfferedKey = ""
                    root.vigiaBannerResumen = ""
                }
                if (stale) { root.vigiaSeverity = "info"; root.vigiaResumen = KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía out of date; latest report: ") + ts }
                root.composeBriefing()
            } catch (e) { root.vigiaContext = ({}); root.vigiaUnread = []; root.vigiaAlert = false; root.vigiaSeverity = "info"; root.vigiaResumen = KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía report unreadable"); root.composeBriefing() }
            root.checkVigiaPopup()
            root.vigiaRefreshComplete++
        }
    }
    Timer {
        id: vigiaTimer
        interval: 60000; repeat: true; running: true; triggeredOnStart: true
        onTriggered: root.refreshVigia()
    }

    property var pendingVigiaActivation: null
    function openPendingVigia() {
        if (!root.pendingVigiaActivation || !root.fullRepresentationItem) return
        const selection = root.pendingVigiaActivation
        root.pendingVigiaActivation = null
        root.fullRepresentationItem.openVigiaIncident(selection)
    }
    onFullRepresentationItemChanged: openPendingVigia()
    VigiaActivation {
        enabled: !root.welcomeSetupOnly && root.chatCommand.indexOf("/usr/bin/capsule-ai-native") !== -1
        onRequested: selection => {
            root.pendingVigiaActivation = selection
            root.expanded = true
            root.openPendingVigia()
        }
    }

    compactRepresentation: Presence {
        readonly property real screenWidth: Plasmoid.containment.screenGeometry.width
        implicitWidth: screenWidth > 0 ? Math.round(145 + 31 * Math.max(0, Math.min(1, (screenWidth - 1280) / 470))) : 176
        Layout.minimumWidth: implicitWidth
        Layout.preferredWidth: implicitWidth
        Layout.minimumHeight: 40
        Layout.preferredHeight: 40
        active: root.expanded
        busy: root.busy
        orbSeverity: root.orbSeverity
        orbClock: root.orbClock
        hudOrbState: root.fullRepresentationItem
        onActivated: root.expanded = !root.expanded
    }
    NativeSessionView {
        onFocused: key => {
            if (key === NativePacman.sessionId) {
                root.expanded = true
                Qt.callLater(() => NativePacman.requestFocus(key))
            }
        }
    }
    fullRepresentation: HudPanel {
        id: hud
        popupFrameStyle: popupStyle
        interactionStyle:root.interactionStyle
        iaInteractionSpec:iaInteraction.spec
        orbSeverity: root.orbSeverity
        sharedOrbClock: root.orbClock
        updateProjection: root.updateProjection
        updateApprovalInFlight: root.updateApprovalInFlight
        updateApprovalUnconfirmed: !!updateSession.item && updateSession.item.approvalUnconfirmed
        onAuthorizeLabUpdate: {
            if (updateSession.item) updateSession.item.authorizeCurrent()
        }
        function consumeProjectedOpen() {
            if (!root.projectedOpenKey || !active || !showLocalWorkspace) return
            const key=root.projectedOpenKey
            if (openProjectedUpdateBatch(key)) root.projectedOpenKey=""
        }
        Connections {
            target: root
            function onProjectedOpenKeyChanged() { Qt.callLater(hud.consumeProjectedOpen) }
            function onExpandedChanged() { Qt.callLater(hud.consumeProjectedOpen) }
        }
        Connections {
            target: hud
            function onShowLocalWorkspaceChanged() { Qt.callLater(hud.consumeProjectedOpen) }
        }
        Component.onCompleted: Qt.callLater(consumeProjectedOpen)
        Loader {
            id: capsulePaint
            active: !!hud.capsulePopup && hud.capsulePopup.objectName === "popupWindow"
                    && hud.capsulePopup.appletInterface === root
            source: "CapsulePopupEffects.qml"
            onLoaded: Qt.callLater(hud.useCapsulePopupFrame)
        }
        Connections {
            target: hud.capsulePopup
            function onWidthChanged() { if (hud.active) Qt.callLater(hud.useCapsulePopupFrame) }
            function onHeightChanged() { if (hud.active) Qt.callLater(hud.useCapsulePopupFrame) }
            function onVisibleChanged() { if (hud.active) Qt.callLater(hud.useCapsulePopupFrame) }
        }
        readonly property var capsulePopup: hud.Window.window
        onCapsulePopupChanged: Qt.callLater(hud.useCapsulePopupFrame)
        function useCapsulePopupFrame() {
            const popup = hud.capsulePopup;
            if (!popup || popup.objectName !== "popupWindow" || popup.appletInterface !== root || !popup.contentItem)
                return;
            // The native AppletPopup owns placement and margins. Silence only
            // the standard paint layer when its structure is recognized.
            const children = popup.contentItem.children;
            const matches = [];
            for (let i = 0; i < children.length; ++i) {
                const layer = children[i];
                if (!String(layer).startsWith("PlasmaQuick::DialogBackground("))
                    continue;
                for (const svg of layer.children)
                    if (svg.imagePath === "dialogs/background")
                        matches.push(svg);
            }
            if (matches.length === 1 && capsulePaint.item && capsulePaint.item.apply(hud, root))
                matches[0].visible = false;
        }
        readonly property rect capsuleUsableArea: Plasmoid.containment.availableScreenRect
        readonly property real capsulePopupGap: 18
        readonly property real capsuleUsableHeight: capsuleUsableArea.height > 0 ? Math.floor(capsuleUsableArea.height - 2 * capsulePopupGap) : 0
        maxHeight: capsuleUsableHeight > 0 ? Math.max(120, Math.min(920, capsuleUsableHeight)) : Math.max(120, Math.min(920, (Screen.desktopAvailableHeight || Screen.height || 800) - 2 * capsulePopupGap))
        Layout.maximumHeight: maxHeight
        Binding {
            target: hud.capsulePopup
            property: "floating"
            value: false
            when: !!hud.capsulePopup && hud.capsulePopup.objectName === "popupWindow" && hud.capsulePopup.appletInterface === root
        }
        Binding {
            target: hud.capsulePopup
            property: "margin"
            value: hud.capsulePopupGap
            when: !!hud.capsulePopup && hud.capsulePopup.objectName === "popupWindow" && hud.capsulePopup.appletInterface === root
        }
        Layout.minimumWidth: hud.wideView ? 700 : 460
        Layout.preferredWidth: hud.wideView ? 760 : 460
        active: root.expanded
        observationHostReady: true
        chatCommand: root.chatCommand
        welcomeSetupOnly: root.welcomeSetupOnly
        soundEnabled: Plasmoid.configuration.soundEnabled
        pinned: root.popupPinned
        vigiaSeq: root.vigiaSeq
        vigiaBannerContext: root.vigiaBannerContext
        vigiaBannerResumen: root.vigiaBannerResumen
        vigiaBannerSev: root.vigiaBannerSev
        vigiaBriefing: root.vigiaBriefing
        vigiaCurrentContext: root.vigiaContext
        vigiaRefreshComplete: root.vigiaRefreshComplete
        onVigiaRefreshRequested: root.refreshVigia()
        onVigiaDiagnosisPresented: (episode, revision, unit, units) =>
            vigiaRecognition.receive(episode, revision, unit, units, root.vigiaContext.checks)
        onPinnedChanged: root.popupPinned = pinned
        onObservingWindowChanged: root.observationActive = observingWindow
        onAttachmentPickingChanged: root.attachmentDialogOpen = attachmentPicking
        Component.onDestruction: { root.attachmentDialogOpen = false; root.observationActive = false }
        onThinkingChanged: { root.busy = hud.thinking || hud.pendingAction !== ""; root.auroraQuestionActive = hud.thinking; root.publishAuroraQuestion() }
        onPendingActionChanged: root.busy = hud.thinking || hud.pendingAction !== ""
    }
}
