import org.kde.ki18n
import org.capsuleos.localupdate 1.0
import QtQuick
import "FichaEvidence.js" as Simple
import "DiagnosticAnchor.js" as DiagnosticAnchor
import "BluetoothActivity.js" as BTActivity
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.kirigami as Kirigami
import org.kde.coreaddons as CoreAddons
import "HomeVoice.js" as HomeVoice
import "MemoryPresentation.js" as MemoryPresentation

import "AuroraUpdateState.js" as HomeUpdateState

import "AuroraDesignTokens.js" as AuroraMotion

Item {
    id: page
    property var interactionStyle:"aurora"
    readonly property bool readingWide: page.width >= 640
    readonly property bool readingStoredUpdates: page.selected === "update-review"
    required property var context
    required property bool fresh
    required property bool busy
    required property string result
    property var failedServices: []
    signal openObservedService(var row)
    property string busyStep: ""
    // The shared orb keeps describing the current report, even after it is read.
    // Only a matching active finding can explain its color.
    property string orbAlertSeverity: ""
    property bool orbAlertRefreshPending: false
    signal refreshOrbAlert()
    readonly property bool orbIsAlert: ["warning","critical"].includes(page.orbAlertSeverity)
    // The shared color is an aggregate, not an identification of a cause.
    readonly property var orbCandidates: {
        if (!page.orbIsAlert || !page.fresh || !page.context || !Array.isArray(page.context.alertMessages)) return []
        return page.liveChecks.filter(row => row && row.status === "alert" &&
            row.severity === page.orbAlertSeverity &&
            (row.attention !== false || row.severity === "critical") &&
            typeof row.message === "string" && page.context.alertMessages.includes(row.message))
    }
    readonly property var orbFindings: page.orbCandidates.filter((row,index,list) => {
        const episode=String(row.episode_id||"")
        return typeof row.id==="string" && row.id.length>0 &&
            /^vigia:[a-z_:]+:[0-9]{1,12}$/.test(episode) && episode.startsWith("vigia:"+row.id+":") &&
            /^vigia-transition:[0-9]+$/.test(String(row.episode_revision||"")) &&
            list.findIndex(r=>r.id===row.id && r.episode_id===row.episode_id && r.episode_revision===row.episode_revision)===index
    })
    readonly property var orbFinding: page.orbCandidates.length===1 && page.orbFindings.length===1 ? page.orbFindings[0] : null
    readonly property var minorFinding: page.orbCandidates.find(r=>r.id==="load" && r.minor_notice &&
       r.minor_notice.visible===true && /^[a-f0-9]{32}$/.test(String(r.minor_notice.episode))) || null
    signal controlMinorNotice(var ref,string action)
    readonly property bool orbCanOpenExact: !!page.orbFinding
    readonly property bool orbNeedsChoice: page.orbCandidates.length>1 && page.orbFindings.length>0
    function openOrbFinding(row) {
        if (!page.fresh || page.orbAlertRefreshPending || !row) return false
        const exact=page.orbFindings.find(r=>r.id===row.id && r.episode_id===row.episode_id &&
            r.episode_revision===row.episode_revision)
        if (!exact) return false
        page.openFinding(exact)
        return true
    }
    function findingTitle(row) {
        if (!row) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unidentified issue")
        if (row.bluetooth) return row.bluetooth.label || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Bluetooth connection")
        return ({"pressure:io":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage wait"),disk:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Root partition space"),
                 memory:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory pressure"),"processes:memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Process memory"),
                 "health:pulse":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Desktop responsiveness"),load:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System load"),
                 "services:user":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Session services"),"services:system":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System services"),
                 battery:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Power"),updates:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates"),snapshots:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snapshots"),
                 "audio:virtual":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Audio output")})[row.id] || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía finding")
    }
    readonly property string orbAlertDetail: !page.fresh
        ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía has no recent report to explain this notice.")
        : page.orbNeedsChoice
        ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report contains several findings at this level of attention. Choose one to investigate; no common cause has been established.") +
            (page.orbFindings.length<page.orbCandidates.length ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", " Only those with a current identity are shown.") : "")
        : !page.orbFinding
        ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not identify which finding caused the color. The cause is not confirmed.")
        : typeof page.orbFinding.message === "string" && page.orbFinding.message.trim()
        ? page.orbFinding.message.trim()
        : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía marked this finding as active but published no further details.")
    signal runRepair(string family, string step, string plan, string decision)
    property var repairResults: ({})
    property var linkedAudio: null
    signal useGenericAudio()
    readonly property var repairResult: page.repairResults[page.repairFamily] || ({})
    property var repairPlanMemory: ({})
    property string repairFamily: ""
    property string routeStream: ""
    property string audioChoice: ""
    property string audioDesired: ""
    property string audioFollow: ""
    readonly property var audioView: page.repairData.audio_view || null
    readonly property var productionAudioCase: page.repairData.audio_case || null
    readonly property bool useProductionAudioCase: page.repairFamily==="audio-route" && !!page.productionAudioCase
    property var productionAudioHistory: []
    property bool audioCaseMore:false
    property bool productionHistoryRequested:false
    function discoverProductionHistory(){
        if(page.section!=="activity" || page.recoveryView || page.busy || page.productionHistoryRequested || page.repairFamily)return
        page.productionHistoryRequested=true;page.runRepair("audio-route","audio-case-history","","")
    }
    function resumeProductionCase(op,situation){
        if(page.busy || !/^[a-f0-9]{32}$/.test(op))return
        page.activeSituation=situation;page.specialExplore="";page.repairReturnControl="productionAudioHistory-"+op;page.audioCaseMore=false;page.repairFamily="audio-route";page.runRepair("audio-route","audio-case-status",op,"")
    }
    readonly property bool useAudioGuide: page.repairFamily==="audio-route" && !!page.audioView && page.audioView.situation===page.activeSituation
    function resetAudioGuide() {page.audioChoice="";page.audioDesired="";page.audioFollow=""}
    function audioChoose(token) {
        if (!page.useAudioGuide || page.busy || !page.audioView.streams.some(row=>row.token===token)) return
        page.audioChoice=token;page.audioFollow="";page.runRepair("audio-route","assess","","")
    }
    function audioDesiredChoose(token) {
        if(!page.useAudioGuide || page.busy || !page.audioView.outputs.some(row=>row.token===token)) return
        page.audioDesired=token;page.audioFollow="";page.runRepair("audio-route","assess","","")
    }
    property string routeDestination: ""
    property string routeIaContent: ""
    readonly property bool routeExitAvailable: page.repairFamily==="audio-route" && !!page.repairPlan &&
        ["uncertain","running","executed","unresolved","ia-review","ia-preview","ia-consult"].includes(page.repairData.phase)
    function closeRouteCase() {
        if (!page.busy && page.routeExitAvailable) page.runRepair("audio-route","close",page.repairPlan,"")
    }
    property string repairReturnControl: ""
    property bool repairReviewing: false
    readonly property var repairDecision: page.repairPlanMemory[page.repairFamily] || ({})
    readonly property string repairSentPlan: page.repairDecision.id || ""
    readonly property bool repairApproved: page.repairDecision.approved === true
    property bool repairEvidence: false
    // One read-only capability discovery on entering Explore. The native
    // catalog refuses every repair outside its private session.
    property bool audioDiscoveryRequested: false
    function discoverAudio() {
        if (!page.atProcedures || page.busy || page.audioDiscoveryRequested) return
        page.audioDiscoveryRequested = true
        page.runRepair("audio","assess","","")
    }
    onAtProceduresChanged: Qt.callLater(page.discoverAudio)
    property bool routeHistoryRequested: false
    property var routeHistoryRows: []
    onRepairResultsChanged: {
        const entry=page.repairResults["audio-route"]
        if(entry && entry.data && Array.isArray(entry.data.audio_history))page.productionAudioHistory=entry.data.audio_history
        if (entry && entry.data && Array.isArray(entry.data.episodes))
            page.routeHistoryRows=entry.data.episodes
        if (entry && entry.data && entry.step==="close" && entry.data.phase==="archived" && page.repairFamily==="audio-route") {
            page.routeStream=""; page.routeDestination="";page.routeIaContent=""
            const next=Object.assign({},page.repairPlanMemory);delete next["audio-route"];page.repairPlanMemory=next
            page.repairFamily="";page.repairReviewing=false;page.section="state"
            Qt.callLater(page.focusStart)
        }
        if (entry && entry.data && entry.data.phase==="ia-preview") page.routeIaContent=entry.data.content || ""
        if(entry && entry.step==="audio-case-feedback" && entry.data && entry.data.audio_case && entry.data.audio_case.closed) {
            page.repairFamily="";page.specialExplore="";page.activeSituation="";page.section="state";Qt.callLater(page.focusStart)
        }
    }
    function discoverRouteHistory() {
        if (page.section !== "activity" || page.recoveryView || page.busy || page.routeHistoryRequested || page.repairFamily) return
        page.routeHistoryRequested = true
        page.runRepair("audio-route","history","","")
    }
    onSectionChanged: {
        if (page.section === "activity") { page.routeHistoryRequested=false;page.productionHistoryRequested=false; Qt.callLater(page.discoverRouteHistory);Qt.callLater(page.discoverProductionHistory) }
    }
    onBusyChanged: if (!page.busy) { Qt.callLater(page.discoverAudio); Qt.callLater(page.discoverRouteHistory);Qt.callLater(page.discoverProductionHistory) }
    readonly property bool audioRepairAvailable: {
        const entry=page.repairResults.audio
        return !!entry && !!entry.data && entry.data.scope==="disposable-session" &&
               ["available","prepared","denied","executed","running","verified","uncertain","stale","no_changes"].includes(entry.data.phase)
    }

    readonly property var repairData: page.repairResult.family === page.repairFamily ? (page.repairResult.data || ({})) : ({})
    readonly property string repairPlan: typeof page.repairData.plan_id === "string" &&
        /^[0-9a-f]{64}$/.test(page.repairData.plan_id) ? page.repairData.plan_id : ""
    readonly property bool repairCanReview: page.repairData.phase === "prepared" &&
        page.repairData.can_execute === true && !!page.repairPlan && page.repairPlan !== page.repairSentPlan &&
        (page.repairResult.step === "prepare" || page.repairResult.step === "restore")
    readonly property bool repairCanVerify: page.repairApproved && !!page.repairSentPlan &&
        (["executed","uncertain","running"].includes(page.repairData.phase) ||
          page.repairData.phase === "verified" && page.repairResult.step === "decide") &&
        (page.repairResult.step === "decide" || page.repairResult.step === "verify")
    readonly property bool repairCanRestore: page.repairData.phase === "verified" &&
        page.repairData.effect_verified === true && page.repairResult.step === "verify" &&
        page.repairData.can_restore === true && !!page.repairPlan
    readonly property string repairStage: page.repairReviewing ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Your decision") :
        page.busyStep === "local-repair-decide" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Waiting for the result") :
        page.busyStep === "local-repair-verify" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking the effect") :
        page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigation") :
        page.repairData.phase === "verified" && page.repairData.effect_verified === true ?
            (page.repairFamily==="audio-route" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Signal verified · virtual test") : page.repairResult.step === "verify" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result verified") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result previously verified")) :
        page.repairData.phase === "executed" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Applied; verification pending") :
        page.repairData.phase === "uncertain" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result not confirmed") :
        page.repairData.phase === "archived" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Case closed") :
        page.repairData.phase === "safe_wait" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check available") :
        page.repairData.phase === "denied" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not authorized") :
        page.repairData.phase === "stale" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The situation has changed") :
        page.repairData.phase === "prepared" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Proposal") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigation")

    function repairTitle(family) {
        return family === "audio" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound") : family === "audio-route" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound diagnosis") : family === "connectivity" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connectivity") : ""
    }

    function openRepair(family, fromControl) {
        if (page.busy || !page.repairTitle(family)) return
        page.updateOpen = false
        page.repairFamily = family
        page.repairReturnControl = fromControl
        page.repairReviewing = false
        page.repairEvidence = false
        const previous = page.repairResults[family]
        const previousPhase = previous && previous.data && previous.data.phase
        if (family==="audio-route" && ["no-sound","wrong-output","app-sound"].includes(page.activeSituation) || !["available","prepared","executed","uncertain","running","verified"].includes(previousPhase))
            page.runRepair(family,"assess","","")
        Qt.callLater(() => {
            viewport.contentItem.contentY = 0
            repairBack.forceActiveFocus()
        })
    }

    function leaveRepair() {
        const from = page.repairReturnControl
        page.repairFamily = ""
        page.repairReviewing = false
        Qt.callLater(() => {
            const previous = page.childNamed(page,from)
            if (previous) previous.forceActiveFocus()
            else page.focusStart()
        })
    }

    function decideRepair(choice) {
        if (!page.repairReviewing || !page.repairCanReview || page.busy) return
        const id = page.repairPlan
        const next = Object.assign({}, page.repairPlanMemory)
        next[page.repairFamily] = {id:id, approved:choice === "approve"}
        page.repairPlanMemory = next
        page.repairReviewing = false
        page.runRepair(page.repairFamily,"decide",id,choice)
    }

    function recheckRepair() {
        if (page.busy) return
        if (page.repairFamily==="audio-route") {page.routeStream="";page.routeDestination=""}
        if (page.repairData.phase === "denied") {
            const next = Object.assign({},page.repairPlanMemory)
            delete next[page.repairFamily]
            page.repairPlanMemory = next
        }
        page.runRepair(page.repairFamily,"assess","","")
    }

    function repairDetail(data) {
        const parts = []
        if (data.scope === "disposable-session") parts.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This test session only. It does not affect your device."))
        else if (typeof data.scope === "string") parts.push(data.scope)
        if (Array.isArray(data.changes)) {
            for (const change of data.changes.slice(0,4)) {
                const oldValue = Array.isArray(change) ? change[1] : change && change.from
                const newValue = Array.isArray(change) ? change[2] : change && change.to
                const friendly = {silenciado:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Muted"), sin_silencio:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unmuted"),
                                  inactivo:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Inactive"), activo:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Active")}
                if (friendly[oldValue] && friendly[newValue])
                    parts.push(friendly[oldValue] + " → " + friendly[newValue])
                else if (page.repairFamily==="audio-route" && typeof oldValue==="string" && typeof newValue==="string")
                    parts.push(String(Array.isArray(change)?change[0]:change.name)+": "+oldValue+" → "+newValue)
            }
        }
        if (typeof data.limit === "string") parts.push(data.limit)
        if (typeof data.target_label === "string") parts.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Destination: ") + data.target_label)
        if (typeof data.effect_label === "string") parts.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Proposed change: ") + data.effect_label)
        if (typeof data.effect_note === "string") parts.push(data.effect_note)
        if (typeof data.recovery === "string") parts.push(data.recovery)
        if (Array.isArray(data.evidence))
            for (const item of data.evidence.slice(0,8))
                if (typeof item === "string") parts.push(item)
        return parts.join("\n")
    }

    property var guideRequestResult: ({})
    signal readGuideRequest()
    property bool guideOpen: false
    property real guideReturnY: 0
    property string domain: ""
    readonly property var domains: [
        {key:"performance", icon:"speedometer", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Performance"), ids:["load","health:pulse"],
         ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No load or responsiveness notices in the report"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Load and responsiveness not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Load and desktop responsiveness. A single reading does not measure smoothness."), topics:["cpu","resource-pressure","gpu"]},
        {key:"memory", icon:"memory", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory"), ids:["memory","processes:memory"],
         ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No pressure observed in the memory check"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Available memory not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Available memory, pressure and changes over time. Used memory does not mean RAM is running out."), topics:["memory","memory-processes","resource-pressure"]},
        {key:"storage", icon:"drive-harddisk", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Files and disk"), ids:["disk","pressure:io"],
         ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No space or wait alerts in the checks performed"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Space and I/O wait not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Space and read/write wait. A correlation does not identify a responsible process."), topics:["disk","disk-breakdown","resource-pressure"]},
        {key:"reliability", icon:"services", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Stability"), ids:["services:user","services:system","battery"],
         ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No alerts for the services checked"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Services not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Service and power status. An active service does not guarantee the entire application works."), topics:["services-failed","energy"]},
        {key:"connectivity", icon:"network-wired", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connectivity"), ids:["network"],
         ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No alerts in the available reading"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connection not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the local connection. No external services are contacted to infer Internet access."), topics:["network"]},
        {key:"security", icon:"security-high", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Security"), ids:[], ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not audited"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No integrity audit"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía does not perform an integrity audit. This distinction remains even if there are no alerts."), topics:["integrity","update-review"]},
        {key:"maintenance", icon:"system-software-update", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates"), ids:["updates"], ok:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No alerts in the report"), noData:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Inventory not checked"),
         sources:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The saved inventory establishes neither compatibility nor completed installations."), topics:["update-review","temperature"]}
    ]
    readonly property var homeKnowledge: page.chooseKnowledge(page.liveChecks, page.cachedCount).filter(info => info.key !== "maintenance")
    readonly property var activityRows: page.recentEpisodeRows(page.fresh ? page.liveChecks : [])
    function chooseKnowledge(rows, count) {
        // Fixed domain order avoids moving controls on each evidence refresh.
        const available = page.domains.filter(info => (info.key === "maintenance" && count >= 0) ||
            rows.some(row => info.ids.includes(row.id) && row.coverage_only !== true &&
                             (row.status === "ok" || row.status === "alert")))
        const needed = rows.filter(page.needsAttention).sort((a,b) =>
            Number(b.severity === "critical") - Number(a.severity === "critical"))[0]
        const relevant = needed ? available.find(info => info.ids.includes(needed.id)) : null
        if (relevant) {
            available.splice(available.indexOf(relevant), 1)
            available.unshift(relevant)
        }
        const limit = page.height > 500 ? 4 : page.height > 429 ? 3 : 2
        if (count > 0 && limit >= 2 && !relevant) {
            const facts = available.filter(x => x.key !== "maintenance")
            const maintenance = available.find(x => x.key === "maintenance")
            return facts.slice(0, limit - 1).concat(maintenance ? [maintenance] : [])
        }
        return available.slice(0, limit)
    }
    function countUpdates(number) {
        return number === 1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 saved update") : number + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " saved updates")
    }
    property var recoveryView: null
    function isClosedEpisode(row) {
        return !!row && row.status==="ok" && row.episode_stage==="closed"
    }
    function recoveryReferenceValid(row, checkedAt) {
        return page.isClosedEpisode(row) && typeof row.id==="string" &&
            /^[a-z_:]+$/.test(row.id) && typeof row.episode_id==="string" &&
            row.episode_id.startsWith("vigia:"+row.id+":") &&
            /^vigia:[a-z_:]+:[0-9]{1,12}$/.test(row.episode_id) &&
            /^vigia-transition:[0-9]+$/.test(String(row.episode_revision||"")) &&
            Number.isFinite(checkedAt) && checkedAt>0 && checkedAt<=Date.now()/1000
    }
    function openRecovery(row, checkedAt) {
        if(page.busy || page.confirmingUpdate || page.repairReviewing || !page.recoveryReferenceValid(row,checkedAt)) return false
        page.switchSection("activity")
        recoveryEvidence.checked=false
        page.recoveryView={id:row.id,episode:row.episode_id,revision:row.episode_revision,
            time:checkedAt,title:page.findingTitle(row),message:String(row.message||"").slice(0,1500)}
        Qt.callLater(()=>{viewport.contentItem.contentY=0;recoveryBack.forceActiveFocus()})
        return true
    }
    function episodeSummary(row) {
        if (row.status === "ok" && row.episode_stage === "closed")
            return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía confirmed that the signal subsided")
        if (row.status === "unknown") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A comparable reading is missing")
        return page.needsAttention(row) ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "In progress · review recommended") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Monitoring · impact unconfirmed")
    }
    function episodeNote(row) {
        if (!row) return ""
        const record = (page.context.investigations || ({}))[row.id]
        const sameEpisode = record && !!row.episode_id && !!row.episode_revision &&
            record.episode === row.episode_id && record.revision === row.episode_revision
        const samples = sameEpisode && Array.isArray(record.samples) ? record.samples.length : 0
        if (samples) return samples === 1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 sample saved in the report") : samples + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " samples saved in the report")
        return row.episode_stage === "closed" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No previous measurement series available") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No measurement series available")
    }
    readonly property string activityTimestamp: page.fresh && page.context && Number.isFinite(page.context.checked_at)
        ? new Date(page.context.checked_at * 1000).toLocaleTimeString(Qt.locale(), "hh:mm") : ""
    function recentEpisodeRows(rows) {
        // This is a view over the current publication, not a generated history.
        return rows.filter(row => !row.bluetooth && typeof row.episode_id === "string" && row.episode_id &&
                           (row.episode_stage === "closed" || row.status === "alert" ||
                            row.status === "unknown")).slice(0, 8)
    }
    readonly property bool hasObservedState: page.liveChecks.some(row => row.coverage_only !== true &&
                    (row.status === "ok" || row.status === "alert"))
    readonly property bool hasTrackedChange: page.quiet.some(row => row.bluetooth ? false : row.status === "alert" || (row.early_trend || {}).rising)
    readonly property var homeGroups: [
        {label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "performance"),ids:["load"]},{label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "memory"),ids:["memory","processes:memory"]},
        {label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "storage"),ids:["disk","pressure:io"]},{label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "services"),ids:["services:system","services:user"]},
        {label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "desktop responsiveness"),ids:["health:pulse"]}
    ]
    function hasCurrentReading(id) {return page.liveChecks.some(r=>r.id===id && r.coverage_only!==true && ["ok","alert"].includes(r.status))}
    readonly property var homeChecked:page.homeGroups.filter(g=>g.ids.every(page.hasCurrentReading)).map(g=>g.label)
    readonly property var homePartial:page.homeGroups.filter(g=>g.ids.some(page.hasCurrentReading) && !g.ids.every(page.hasCurrentReading)).map(g=>g.label)
    readonly property bool homeCoverageEnough: page.fresh && page.homeChecked.length===5
    // Identity comes from KDE's existing local user API; never from telemetry.
    CoreAddons.KUser { id: homeUser }
    property int homeVisitHour: new Date().getHours()
    readonly property string homeGreeting: HomeVoice.greeting(homeVisitHour, homeUser.fullName)
    readonly property var homeVoice: HomeVoice.describe({
        fresh: page.fresh, observed: page.hasObservedState, enough: page.homeCoverageEnough,
        attention: page.attention.length > 0 || page.orbIsAlert,
        proposal: page.proposal.heading,
        tracked: page.hasTrackedChange, checked: page.spanishList(page.homeChecked),
        partial: page.spanishList(page.homePartial)
    })
    readonly property string homeHeadline: page.homeVoice.headline
    readonly property string homeSummary: page.homeVoice.summary
    // Aurora card consumes existing read-only evidence. Only a terminal
    // native snapshot seen during this visit is retained for Home after the
    // updater dismisses its own presentation. No new queries or persistence.
    property var homeNativeTerminal: null
    readonly property var homeNativeLive: ({
        engaged:nativePane.engaged,runningNow:nativePane.runningNow,observing:nativePane.observing,
        phase:nativePane.phase,failedServices:nativePane.failedServices,unconfirmedServices:nativePane.unconfirmedServices,
        pendingServices:nativePane.pendingServices,historicalRecovery:nativePane.historicalRecovery,
        caseConfirmed:nativePane.caseConfirmed,clean:nativePane.cleanResult,
        id:nativePane.observing?nativePane.remote.sessionId:nativePane.terminalId
    })
    onHomeNativeLiveChanged: {
        const n=homeNativeLive
        if (!n.runningNow && !n.observing && n.engaged) Qt.callLater(page.readHomeNativeCase)
        if(n.engaged && !n.historicalRecovery && n.id) {
            if(n.runningNow || n.observing) homeNativeTerminal=null
            else if(["done","partial","error","unknown"].includes(n.phase))homeNativeTerminal=Object.assign({},n,{retained:true,inventoryAt:page.context&&Number.isFinite(page.context.checked_at)?page.context.checked_at:-1})
            else if(homeNativeTerminal && homeNativeTerminal.id!==n.id)homeNativeTerminal=null
        }
    }
    NativeRecheckClient {
        id: homeCaseReader
    }
    function readHomeNativeCase() {
        if (!page.visitActive || !page.visible || page.updateOpen || homeCaseReader.busy) return
        if (page.homeNativeLive.runningNow || page.homeNativeLive.observing) return
        // Clear the earlier response first: unavailable/empty must never recycle a result.
        homeCaseReader.clear()
        homeCaseReader.invoke("NativeLatestCase","")
    }
    readonly property var homeUpdateReading: ({
        fresh:page.fresh,count:page.cachedCount,projection:page.updateProjection,
        checking:homeCaseReader.busy || page.preparingUpdate || page.busyStep==="update-plan"&&page.busy,
        followedBatch:page.followedBatch,fromActivity:page.fromActivity,
        native:HomeUpdateState.selectNative(page.homeNativeLive,homeCaseReader.result,page.homeNativeTerminal),
        inventoryAfterTerminal:false
    })
    readonly property var domainInfo: page.domainFor(page.domain)
    function domainFor(key) { return page.domains.find(item => item.key === key) || null }
    readonly property var liveChecks: page.fresh && page.context && Array.isArray(page.context.checks) ? page.context.checks : []
    readonly property int cachedCount: page.fresh && page.context && Number.isInteger(page.context.updates) &&
                                 page.context.updates >= 0 ? page.context.updates : -1
    property bool updateDetail: false
    signal runExpert(string procedure, string step, string option)
    property var expertResult: ({})
    property string expert: ""
    property bool expertDetails: false
    readonly property var experts: [
        {id:"performance", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Performance")},
        {id:"storage", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage")},
        {id:"security", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Security")},
        {id:"stability", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Stability")},
        {id:"connectivity", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connectivity")}
    ]
    function expertName(id) {
        const value = page.experts.find(item => item.id === id)
        return value ? value.label : ""
    }
    readonly property var expertData: page.expertResult.procedure === page.expert ? (page.expertResult.data || ({})) : ({})
    readonly property bool simpleStorage: page.expert === "performance" &&
        (["storage","storage-impact"].includes(page.expertData.focus) ||
         (page.domainInfo && page.domainInfo.key === "storage"))
    readonly property var simpleStorageSheet: Simple.storage(page.expertResult,page.expertOptions,page.busy,!!page.expertPulseTarget,false)
    readonly property var expertOptions: Array.isArray(page.expertData.options) ? page.expertData.options : []
    readonly property var expertFindings: Array.isArray(page.expertData.findings) ? page.expertData.findings : []
    readonly property var expertPulseTarget: {
        const target=page.expertData.vigia_target || ({})
        return page.expertData.focus === "storage-impact" && target.subject === "health:pulse" &&
               /^vigia:health:pulse:[0-9]{1,12}$/.test(String(target.episode || "")) &&
               /^vigia-transition:[0-9]{1,16}$/.test(String(target.revision || "")) &&
               Number.isFinite(target.checked_at) && target.checked_at > 0 ? target : null
    }
    signal openExactPulse(var target)
    readonly property var expertVigiaFinding: {
        if (page.expert === "connectivity") return undefined
        if (page.expertData.focus === "storage-impact") {
            const target=page.expertData.vigia_target || ({})
            return target.subject === "health:pulse" ? page.findings.find(row =>
                row.id === "health:pulse" && row.status === "alert" &&
                row.episode_id === target.episode && row.episode_revision === target.revision) : undefined
        }
        const ids = page.expertData.focus === "storage" ? ["pressure:io"]
                  : page.expertData.focus === "memory" ? ["processes:memory","memory"]
                  : ["memory","processes:memory","pressure:io","health:pulse"]
        for (const id of ids) {
            const match = page.findings.find(row => row.id === id && row.status === "alert" &&
                       typeof row.episode_id === "string" && typeof row.episode_revision === "string")
            if (match) return match
        }
        return undefined
    }
    function expertEvidenceValue(item) {
        const units = {percent:" %", count:"", gib:" GiB"}
        const state = {unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no data"), unavailable:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no coverage"), partial:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "partial coverage"),
                       warning:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "needs investigation"), observed:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "observed"), connected:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "active"),
                       disconnected:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no link"), persisting:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "persisting"), recovered:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "wait decreased")}
        const value = typeof item.value === "string" && item.value ? item.value :
             typeof item.measured === "number" && Number.isFinite(item.measured) && units[item.unit] !== undefined ?
             String(item.measured) + units[item.unit] : state[item.state] || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no conclusion")
        return value
    }
    function expertEvidenceDetails(item) {
        const detail = []
        const rows = item.detail
        if (rows && typeof rows !== "string" && Number.isInteger(rows.length)) {
            for (let i=0; i<Math.min(8,rows.length); i++)
                if (typeof rows[i] === "string") detail.push(rows[i])
        }
        return detail.join("\n")
    }
    function expertEvidence(item) {
        const detail = page.expertEvidenceDetails(item)
        return String(item.title || "") + ": " + page.expertEvidenceValue(item) + (detail ? "\n" + detail : "")
    }
    readonly property bool memoryAurora: page.expert === "performance" && page.expertData.focus === "memory" && !page.simpleStorage
    readonly property var memoryCopy: MemoryPresentation.split(page.memoryAurora ? String(page.expertResult.answer || "") : "")
    function expertOpen(id, initialOption) {
        if (page.busy || !page.expertName(id)) return
        page.expert = id
        page.expertDetails = false
        page.runExpert(id,initialOption ? "investigate" : "assess",initialOption || "")
        Qt.callLater(() => {
            viewport.contentItem.contentY = 0
            expertBack.forceActiveFocus()
        })
    }
    property bool showDomainEvidence: false
    readonly property var coverageSummary: page.readCoverage(page.fresh, page.liveChecks, page.cachedCount)
    function readCoverage(isFresh, checks, cached) {
        const groups = [
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "memory"), ids:["memory","processes:memory"]},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "storage"), ids:["disk","pressure:io"]},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "services"), ids:["services:system","services:user"]},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "graphics responsiveness"), ids:["health:pulse"]}
        ]
        const seen=[], partial=[], missing=[], detail=[]
        if (!isFresh)
            return {summary:"", detail:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The current report is unavailable; its data is not used to assess the system.")}
        for (const group of groups) {
            const known = group.ids.filter(id => checks.some(row => row.id === id &&
                row.coverage_only !== true && ["ok","alert"].includes(row.status)))
            if (known.length === group.ids.length) seen.push(group.name)
            else if (known.length > 0) partial.push(group.name)
            else missing.push(group.name)
        }
        if (seen.length) detail.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "With readings: ") + page.spanishList(seen) + ".")
        if (partial.length) detail.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Partial reading: ") + page.spanishList(partial) + ".")
        if (missing.length) detail.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No data: ") + page.spanishList(missing) + ".")
        if (cached >= 0)
            detail.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates: ") + (cached === 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no cached candidates") :
                        cached === 1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 cached candidate") : cached + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " cached candidates")) + ".")
        detail.push(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This report does not audit security or integrity."))
        const present = seen.concat(partial)
        const summary = present.length === 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not contain enough evidence to assess these areas.") :
              (partial.length || missing.length ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is partial evidence for ") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is data for ")) +
              page.spanishList(present) + "."
        return {summary:summary,detail:detail.join("\n")}
    }
    function spanishList(values) {
        return values.length < 2 ? values.join("") :
               values.slice(0,-1).join(", ") + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " and ") + values[values.length-1]
    }
    readonly property bool atHome: page.section === "state" && !page.current && !page.allOpen &&
                                  !page.updateOpen && !page.domainInfo && !page.guideOpen && !page.expert && !page.repairFamily
    readonly property bool atProcedures: page.section === "procedures" && !page.current &&
                                  !page.updateOpen && !page.domainInfo && !page.guideOpen && !page.expert && !page.repairFamily && !page.specialExplore
    readonly property var proposal: page.chooseProposal(page.fresh, page.attention, page.quiet, page.cachedCount, page.liveChecks)
    function proposalHeading(row, otherwise) {
        return ({"pressure:io":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate storage wait"),
                 "memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review memory pressure"),
                 "processes:memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review memory trends"),
                 "load":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review system load"),
                 "disk":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check available space"),
                 "health:pulse":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review desktop responsiveness"),
                 "services:system":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate the affected service"),
                 "services:user":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate the affected service"),
                 "battery":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check power")})[row.id] || otherwise
    }

    function chooseProposal(freshNow, priority, quietNow, count, checks) {
        function has(id) {
            return checks.some(row => row.id === id && row.coverage_only !== true &&
                ["ok","alert"].includes(row.status))
        }
        if (priority.length)
            return page.nextInvestigation(priority[0], true)
        const evolving = quietNow.find(row => row.status === "alert" || (row.early_trend || {}).rising)
        if (evolving)
            return page.nextInvestigation(evolving, false)
        if (count > 0)
            return {heading:page.countUpdates(count), button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the batch"), type:"update",
                    why:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check saved versions. Compatibility is verified separately.")}
        const recovered = quietNow.find(row => row.status === "ok" && row.episode_stage === "closed")
        if (recovered)
            return {heading:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the recorded recovery"), button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View recovery"), type:"finding", row:recovered,
                    why:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía recorded the closure of an episode. Review that check without running an action again.")}
        // Fill one material gap only. A missing measurement is not a finding.
        if (freshNow && checks.some(row => row.coverage_only !== true && row.status === "ok")) {
            if (!has("disk"))
                return {heading:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Complete the storage review"), button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check space"), type:"check", query:"disk",
                        basis:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not indicate how much free space remains on the system partition."),
                        why:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This reading does not change files or measure disk speed.")}
            if (!has("memory"))
                return {heading:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Complete the memory review"), button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check available RAM"), type:"memory",
                        basis:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not provide an available-memory reading."),
                        why:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Used memory alone does not demonstrate pressure or justify closing applications.")}
            if (!has("services:system") || !has("services:user"))
                return {heading:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Complete the service review"), button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check services"), type:"check", query:"services-failed",
                        basis:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not cover every session and system service."),
                        why:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking failed units does not start or restart services. A listed failure does not prove a current impact.")}
        }
        return {heading:freshNow ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check memory, space and services") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Get a useful reading"),
                button:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check local status"), type:"check",
                why:freshNow ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No notices require changes. The on-demand check reviews memory, space, services and uptime.")
                             : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía's report does not allow an assessment of current status. A local check can provide partial evidence without changing the system.")}
    }

    function nextInvestigation(row, priority) {
        const labels = {"pressure:io":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review wait times"), memory:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check memory"),
                         "processes:memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check memory"), load:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review load and wait"),
                         disk:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check disk space"), "health:pulse":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review responsiveness"),
                         "services:system":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review services"), "services:user":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review services")}
        const purpose = {
            "pressure:io":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check whether the wait is still occurring before looking for a cause."),
            memory:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish used memory from real pressure on the device."),
            "processes:memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish used memory from real pressure on the device."),
            load:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish legitimate work from waits that may affect the device."),
            disk:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check how much space is left without deleting files."),
            "health:pulse":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Compare the last disruption with current readings."),
            "services:system":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish an earlier failure from an ongoing problem."),
            "services:user":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish an earlier failure from an ongoing problem.")
        }
        const identity = typeof row.episode_id === "string" && row.episode_id &&
                         typeof row.episode_revision === "string" && row.episode_revision
        const next = page.nextFor(row)
        const standaloneIo = row.id === "pressure:io" && !identity
        const memory = ["memory", "processes:memory"].includes(row.id)
        return {heading:page.proposalHeading(row, priority ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the priority notice") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Understand the change")),
                button:labels[row.id] || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check evidence"),
                type:memory ? "memory" : standaloneIo ? "storage-window" : (identity || !next ? "finding" : "check"),
                query:next ? next.query : "status", row:row,
                why:purpose[row.id] || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review what was checked and what remains unknown before acting.")}
    }

    function openMemoryAssessment() {
        if (page.busy) return
        page.switchSection("procedures")
        page.openDomain("memory")
        page.expertOpen("performance", "memory-headroom")
    }

    function followProposal(p) {
        if (page.busy || !p) return
        if (p.type === "memory") page.openMemoryAssessment()
        else if (p.type === "finding") page.openFinding(p.row)
        else if (p.type === "storage-window") {
            page.expert = "performance"
            page.expertDetails = false
            page.runExpert("performance","investigate","storage-window")
            Qt.callLater(() => { viewport.contentItem.contentY = 0; expertBack.forceActiveFocus() })
        } else if (p.type === "update") {
            page.begin("update-review")
        }
        else page.begin(p.query || "status")
    }

    function evidenceText(info) {
        if (!info) return ""
        if (!page.fresh) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is no current report for this assessment.")
        if (info.key === "security") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report contains no integrity verification. It cannot establish whether the system is secure or insecure.")
        const rows = page.domainEvidence(info)
        const text = rows.map(row => {
            const detail = typeof row.message === "string" ? row.message : ""
            const name = ({"memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory"),"processes:memory":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Processes and memory"),"load":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Load"),
                           "pressure:io":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage wait"),"health:pulse":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Graphics responsiveness"),"disk":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Space"),
                           "services:user":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "User services"),"services:system":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System services"),
                           "battery":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Power"),"updates":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates")})[row.id] || ""
            if (!name) return ""
            return name + ": " + (detail || (row.status === "ok" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no alert in the report") :
                                   row.status === "alert" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "signal recorded; cause not confirmed") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "insufficient data")))
        }).filter(Boolean)
        if (info.key === "maintenance" && page.cachedCount >= 0)
            text.push(page.cachedCount + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " candidates in the saved inventory; compatibility not checked."))
        return text.length ? text.join("\n") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report provides no evidence for this area.")
    }
    readonly property string workflowLabel: page.confirmingUpdate ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Decision") :
        page.busyStep === "update-execute" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Authorization and execution") :
        page.busyStep === "update-plan" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking compatibility…") :
        page.busyStep === "update-verify" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Effect verification") :
        page.updateData.phase === "verified" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result verified") :
        page.updateData.phase === "executed" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result pending verification") :
        page.updateData.phase === "compatible" && page.updateData.execution_route === "native_pacman" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Full update available") :
        page.updateData.phase === "blocked" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Blocked") :
        page.updateData.phase === "no_changes" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No changes using local indexes") :
        page.updateData.phase === "prepared" && !page.updateData.can_execute ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check completed") :
        page.updateData.phase === "unavailable" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check unavailable") :
        ["denied","not_started"].includes(page.updateData.phase) ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not executed") :
        ["uncertain","unknown","failed"].includes(page.updateData.phase) ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result not confirmed") :
        page.updateData.phase === "prepared" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Plan ready for review") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigation")

    function domainEvidence(info) {
        if (!info || !Array.isArray(info.ids)) return []
        return page.liveChecks.filter(row => row && typeof row.id === "string" && info.ids.indexOf(row.id) >= 0)
    }

    function domainAlerts(info) {
        return page.domainEvidence(info).filter(row => row.coverage_only !== true && page.needsAttention(row))
    }

    function openExploreDomain(info) {
        if (page.busy) return
        const active = page.domainAlerts(info)
        // The reliability view offers a new bounded direct read even when
        // the cached Vigía report contains exactly one older finding.
        if (info.key === "reliability") {page.openDomain(info.key);return}
        if (active.length === 1) {
            const row = active[0]
            const id = String(row.episode_id || "")
            if (/^vigia:[a-z_:]+:[0-9]{1,12}$/.test(id) && id.startsWith("vigia:" + row.id + ":") &&
                    /^vigia-transition:[0-9]+$/.test(String(row.episode_revision || ""))) {
                page.openFinding(row)
                return
            }
        }
        // Without a unique identity, let the person see the category and its evidence.
        page.openDomain(info.key)
    }

    function domainAssessment(info) {
        const rows = page.domainEvidence(info)
        if (info.key === "storage") {
            const relevant = rows.filter(page.needsAttention)
            if (relevant.length > 1) return relevant.length + KI18n.i18nd("plasma_applet_com.leza.capsuleai", " storage findings")
            if (relevant.length === 1) return page.findingTitle(relevant[0])
        }
        if (rows.some(page.needsAttention))
            return ({memory:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory change to review"),
                     performance:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía detected a load or responsiveness signal"),
                     reliability:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía detected an affected service")})[info.key] || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is a signal to investigate")
        if (rows.some(row => row.status === "alert" || (row.early_trend || {}).rising)) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Monitoring")
        if (info.key === "maintenance" && page.cachedCount >= 0)
            return page.cachedCount === 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No updates in the last check") : page.countUpdates(page.cachedCount)
        if (rows.some(row => row.status === "ok" && row.episode_stage === "closed")) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Recovery recorded")
        if (rows.some(row => row.status === "unknown" || row.coverage_only === true)) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Partial check")
        return rows.some(row => row.status === "ok") ? info.ok : info.noData
    }
    signal requestAdvancedMode()
    signal inspect(string query)
    signal openFinding(var row)
    signal controlBluetoothNotice(var ref, string action)
    readonly property var exploreCategories: [
        {key:"performance", icon:"speedometer", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Performance and stability"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Slowness, freezes and applications"), domains:["performance","memory","reliability"], situations:[
            {id:"slow", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "My device is slow"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review load, memory and wait times"), mode:"expert", target:"performance"},
            {id:"stability", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I want to check stability"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check service failures and the limitations of this reading"), mode:"expert", target:"stability"},
            {id:"memory", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check memory"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Distinguish normal usage from real pressure"), mode:"expert", target:"performance", option:"memory-headroom"}
        ]},
        {key:"storage", icon:"drive-harddisk", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Available space and disk status"), domains:["storage"], situations:[
            {id:"space", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I'm running out of space"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Find the volume and review usage"), mode:"expert", target:"storage"},
            {id:"disk-slow", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Copying files is very slow"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check for read or write waits"), mode:"expert", target:"performance", option:"storage-window"}
        ]},
        {key:"sound", icon:"audio-volume-high", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Speakers, headphones and playback"), domains:[], situations:[
            {id:"no-sound", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I can't hear anything"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check output, playback and mute"), mode:"repair", target:"audio-route"},
            {id:"wrong-output", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound is coming from another device"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Identify the playback route"), mode:"repair", target:"audio-route"},
            {id:"app-sound", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "An application has no sound"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review active application routes"), mode:"repair", target:"audio-route"}
        ]},
        {key:"connectivity", icon:"network-wired", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Internet and networks"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Wi-Fi, connection and Internet access"), domains:["connectivity"], situations:[
            {id:"no-internet", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I have no Internet connection"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review connection data available to Mind"), mode:"expert", target:"connectivity"}
        ]},
        {key:"bluetooth", icon:"preferences-system-bluetooth", title:"Bluetooth", description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Devices and disconnections"), domains:[], situations:[
            {id:"bluetooth-check", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "My headphones keep disconnecting"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check available link and sound evidence"), mode:"bluetooth", target:""}
        ]},
        {key:"security", icon:"security-high", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Security"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System protection and integrity"), domains:["security"], situations:[
            {id:"security-check", title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I want to check security"), description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review available checks and their limitations"), mode:"expert", target:"security"}
        ]}
    ]
    property string specialExplore: ""
    property string activeSituation: ""
    property bool advancedExplore: false
    property bool homeKnowledgeExpanded: false
    readonly property var specialCategory: page.exploreCategories.find(item=>item.key===page.specialExplore) || null
    function categoryAlerts(item) {
        const keys = item && item.domains
        // Repeater exposes QVariantList values as indexed Qt sequences, not JS Arrays.
        if (!keys || typeof keys !== "object" || !Number.isInteger(keys.length) ||
                keys.length < 0 || keys.length > page.exploreCategories.length + page.domains.length)
            return []
        const incidents = []
        for (let i = 0; i < keys.length; ++i) {
            const key = keys[i]
            if (typeof key !== "string") continue
            const info = page.domainFor(key)
            if (!info) continue
            for (const row of page.domainAlerts(info))
                if (!incidents.some(x=>x.id===row.id && x.episode_id===row.episode_id))
                    incidents.push(row)
        }
        return incidents
    }
    function openSpecialExplore(key) {
        if (page.busy || !page.exploreCategories.some(item=>item.key===key)) return
        page.specialExplore=key; page.activeSituation="";page.advancedExplore=false;page.bluetoothInspect=false
        Qt.callLater(()=>{viewport.contentItem.contentY=0;specialBack.forceActiveFocus()})
    }
    function openSituation(id) {
        if (page.busy || !page.specialCategory) return
        const item=page.specialCategory.situations.find(x=>x.id===id)
        if(!item) return
        page.activeSituation=id
        if(item.mode==="expert") page.expertOpen(item.target,item.option||"")
        else if(item.mode==="repair") {page.routeStream="";page.routeDestination="";page.resetAudioGuide();page.openRepair(item.target,"localSituation-"+id)}
        else if(item.mode==="bluetooth") {page.bluetoothInspect=true;page.refreshBluetoothEvidence()}
    }
    function closeSpecialExplore() {
        const key=page.specialExplore
        page.specialExplore="";page.activeSituation="";page.bluetoothInspect=false;page.advancedExplore=false
        Qt.callLater(()=>{const card=page.childNamed(page,"localDomain-"+key);if(card)card.forceActiveFocus()})
    }
    property bool bluetoothInspect: false
    property bool bluetoothInspectBusy: false
    property string bluetoothInspectFeedback: ""
    signal refreshBluetoothEvidence()
    property var bluetoothSelectedHistory: null
    readonly property var bluetoothHistory: BTActivity.historyRows(page.context)
    property bool bluetoothControlBusy: false
    property string bluetoothFeedback: ""
    readonly property var btRows: [] // No production producer or authority in this cut.

    signal updateAction(string key, var selection)
    property var updateResult: ({})
    property var updateProjection: null
    property bool updateApprovalInFlight: false
    property bool updateApprovalUnconfirmed: false
    signal authorizeLabUpdate()
    property bool showUpdateEvidence: false
    property bool confirmingUpdate: false
    property string sentPlan: ""
    property bool detailFromUpdate: false
    property bool userApprovedPlan: false
    onVisibleChanged: {
        if (visible) { followProjection(); Qt.callLater(page.readHomeNativeCase); return }
        clearReceipt()
        dismissNativeResult()
        page.confirmingUpdate = false
        page.repairReviewing = false
    }
    readonly property var updateData: page.updateResult.data || ({})
    readonly property string plannedId: typeof page.updateData.plan_id === "string" &&
        /^[0-9a-f]{64}$/.test(page.updateData.plan_id) ? page.updateData.plan_id : ""
    readonly property var plannedPackages: Array.isArray(page.updateData.changes) ? page.updateData.changes : []
    readonly property string packageDetails: page.plannedPackages.map(pkg => page.packageLine(pkg)).join("\n")
    readonly property bool planIsComplete: !!page.plannedId && page.plannedPackages.length > 0 &&
        page.plannedPackages.every(pkg => !!page.packageLine(pkg)) &&
        (!Number.isFinite(Number(page.updateData.package_count)) ||
         Number(page.updateData.package_count) === page.plannedPackages.length) &&
        page.updateData.truncated !== true
    readonly property bool planReady: page.updateData.phase === "prepared" && page.updateData.can_execute === true && page.planIsComplete &&
        page.plannedId !== page.sentPlan && page.updateResult.key === "update-plan"
    readonly property bool verifyAvailable: page.userApprovedPlan && !!page.sentPlan && (page.updateResult.key === "update-execute" ||
         page.updateResult.key === "update-verify" || page.updateResult.key === "update-recover") && !["denied","rejected","expired","blocked","stale","invalidated"].includes(page.updateData.phase)

    function packageLine(pkg) {
        if (!pkg || typeof pkg.name !== "string" || !pkg.name) return ""
        const installed = pkg.from === null ? "no instalado" : pkg.from
        const target = pkg.to === null ? "retirar" : pkg.to
        if (typeof installed !== "string" || !installed || typeof target !== "string" || !target) return ""
        return pkg.name + " · " + installed + " → " + target
    }

    function lines(items) {
        if (!Array.isArray(items)) return ""
        return items.map(item => typeof item === "string" ? item :
                        item && typeof item.message === "string" ? item.message :
                        item && typeof item.description === "string" ? item.description : "").filter(Boolean).join("\n")
    }

    UpdateSession { id: labQuery }
    readonly property bool preparingUpdate: labQuery.preparation === "preparing"
    readonly property string updatePreparationMessage: ({
        preparing: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking the exact plan. Packages are downloaded after authorization."),
        changed: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The check and current plan differ. Check again before authorizing."),
        busy: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Preparation is busy. Check again in a few seconds."),
        blocked: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman could not prepare a compatible plan."),
        protected: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The batch affects a protected base and requires review."),
        space: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is not enough space for the full batch."),
        control_failed: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The requested control could not be applied to this batch. Check its status."),
        unavailable: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Plan preparation is unavailable."),
        unauthorized: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Preparation requires the active local session.")
    })[labQuery.preparation] || ""
    onUpdateResultChanged: {
        const data = page.updateResult.data
        if (page.updateOpen && data && data.phase === "compatible" && data.execution_route !== "native_pacman" && typeof data.review_key === "string")
            labQuery.queryPlan(data.review_key)
    }
    function checkUpdate() {
        if (page.busy) return
        page.confirmingUpdate = false
        page.showUpdateEvidence = false
        page.updateDetail = false
        page.updateAction("update-plan", null)
    }

    function commitUpdate(decision) {
        if (!page.confirmingUpdate || !page.planReady || page.busy) return
        const plan = page.plannedId
        page.sentPlan = plan
        page.userApprovedPlan = decision === "approve"
        page.confirmingUpdate = false
        page.updateAction("update-execute", {plan_id:plan, decision:decision})
    }
    property bool allOpen: false
    property string section: "state"
    property string detailReturn: "state"
    signal clearNativePreview()
    readonly property bool nativeVerified: nativePane.verified || nativePane.caseConfirmed
    readonly property var nativePhaseRail: nativePane.phaseRail
    readonly property bool nativePulsoShown: updateOpen && ["native","preview"].includes(updateOwner)
    readonly property bool nativePulsoClean: nativePane.cleanResult
    readonly property string nativePulsoPhase: nativePane.phase
    property bool nativeReducedMotion: false
    property real nativeMotionClock: 0
    signal reviewNativeIncidence(var caseReference)

    readonly property var nativeDetail: nativePane.d
    readonly property bool nativeRunning: nativePane.observing || nativePane.engaged && !["done","unknown","partial","error","empty","cancel"].includes(nativePane.phase)
    readonly property bool nativeShown: updateOpen && updateOwner === "native"
    property bool updateOpen: false
    // Only a batch followed during this visit, or explicitly selected in Activity.
    property bool visitActive: true
    onVisitActiveChanged: {
        if (visitActive) { homeVisitHour = new Date().getHours(); followProjection(); Qt.callLater(page.readHomeNativeCase) }
        else clearReceipt()
    }
    property string followedBatch: ""
    property bool fromActivity: false
    readonly property bool hasReceipt: !!updateProjection && updateProjection.stage === "result"
    readonly property string projectionKey: currentKey()
    function currentKey() {
        return updateProjection && updateProjection.batch && updateProjection.manifest ? updateProjection.batch + "/" + updateProjection.manifest : ""
    }
    readonly property string updateOwner: {
        if (updateProjection && !hasReceipt && updateProjection.stage !== "plan") return "batch"
        if (nativePane.runningNow || nativePane.observing) return "native"
        if (hasReceipt && followedBatch && followedBatch === projectionKey) return "receipt"
        if (nativePane.engaged) return "native"
        return updateProjection && !hasReceipt ? "batch" : "preview"
    }
    function followProjection() {
        if (!updateOpen || !visible || !visitActive) return
        if (!updateProjection || updateProjection.stage === "result") {
            if (followedBatch !== currentKey()) clearReceipt()
            return
        }
        followedBatch = currentKey()
        fromActivity = false
    }
    onUpdateProjectionChanged: followProjection()
    function clearReceipt() {
        followedBatch = ""
        fromActivity = false
    }
    function dismissNativeResult() {
        if (!nativePane) return
        if (!nativePane.observing && !nativePane.runningNow) nativePane.dismissed=true
        nativePane.detailsExpanded=false
    }
    onUpdateOpenChanged: {
        if (updateOpen) followProjection()
        else { clearReceipt(); dismissNativeResult(); Qt.callLater(page.readHomeNativeCase) }
    }

    function openDomain(key) {
        page.domain = key
        page.showDomainEvidence = false
        Qt.callLater(() => {
            viewport.contentItem.contentY = 0
            domainBack.forceActiveFocus()
        })
    }

    function switchSection(destination) {
        if (page.busy || page.confirmingUpdate || page.repairReviewing) return
        page.recoveryView = null
        page.section = destination
        page.specialExplore = ""; page.activeSituation="";page.advancedExplore=false;page.bluetoothInspect = false
        page.allOpen = false
        page.selected = ""
        page.updateOpen = false
        page.domain = ""
        page.expert = ""
        page.repairFamily = ""
        page.guideOpen = false
        Qt.callLater(() => viewport.contentItem.contentY = 0)
    }

    function enterUpdate(nativeCaseId, refreshRecovery) {
        page.detailReturn = page.section
        page.allOpen = false
        page.guideOpen = false
        page.repairFamily = ""
        page.repairReviewing = false
        page.updateDetail = false
        page.updateOpen = true
        nativePane.openLastNativeCase(nativeCaseId, refreshRecovery===true)
        Qt.callLater(() => {
            viewport.contentItem.contentY = 0
            updateBack.forceActiveFocus()
        })
    }

    function checkUpdatesFromOverview() {
        if (page.busy || page.confirmingUpdate) return
        page.selected = ""
        page.enterUpdate()
        // A retained plan, result or receipt stays available on return.
        // An explicit recheck remains available inside the workspace.
        if (!page.updateProjection && !page.updateResult.answer &&
                !Object.keys(page.updateData).length && !page.preparingUpdate)
            page.checkUpdate()
    }

    function leaveUpdate() {
        page.updateOpen = false
        page.confirmingUpdate = false
        Qt.callLater(() => {
            if (page.atHome) {
                homeUpdateShortcut.focusPrimary()
                return
            }
            const link = page.childNamed(page, page.atProcedures ? "localExploreUpdate" : "localUpdateProcedure")
            if (link) link.forceActiveFocus()
            else page.focusStart()
        })
    }
    property string selected: ""
    readonly property var topics: [
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Performance"), entries:[
            {name:"CPU", query:"cpu", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "CPU load and wait"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "If the slowness coincides with a task you recognize, check that task's status and measure again later."), next:"resource-pressure", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check resource pressure")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory"), query:"memory", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Available RAM in this reading"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Usage may correspond to normal work. Check for waiting or recorded growth before intervening."), next:"memory-processes", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View resident RAM by process")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage"), query:"disk", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Root partition capacity"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "If capacity is low, identify the areas using the most space before deciding what to keep. If the symptom is slowness, check I/O wait."),
             next:"disk-breakdown", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Locate space usage"), other:"resource-pressure", otherLink:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check I/O wait")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Graphics responsiveness and GPU"), query:"gpu", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Devices and renderer information reported by KWin"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check a responsiveness finding if one exists. These readings do not measure smoothness or confirm freezes.")}]},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connectivity and services"), entries:[
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connectivity"), query:"network", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local connection according to NetworkManager"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "If the connection is active but an application fails, check which specific service has the problem. This reading does not prove Internet access.")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Services"), query:"services-failed", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Failed units visible in systemd"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Open a finding to distinguish a historical failure from current availability. An active unit does not by itself establish the state of the entire application.")}]},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Maintenance"), entries:[
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates"), query:"update-review", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Latest result saved by Vigía"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can review the saved batch. This check neither searches for nor installs updates.")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Temperature and power"), query:"temperature", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Thermal sensors available now"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A single temperature reading does not prove thermal degradation. Check power separately if battery life is limited."),
             next:"energy", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check power status")},
            {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Security and integrity"), query:"integrity", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Full verification outside local coverage"),
             guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "To see whether updates are pending, review the saved batch. For a specific installation, verify its provenance through its distribution mechanism."),
             next:"update-review", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review saved updates")}]}
    ]
    readonly property var alternatives: [
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System status"), query:"status", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "On-demand checks; no changes made"),
         guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Explore the available readings. A missing check does not mean the device is healthy or that a failure exists."),
         next:"resource-pressure", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Explore resource pressure")},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Space usage"), query:"disk-breakdown", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Readable metadata on the root partition"),
         guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The scan is bounded. Nested paths may overlap. Review areas you recognize before changing or deleting files.")},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Power"), query:"energy", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Power source and main battery status according to Senses"),
         guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "If it indicates battery and you need more runtime, connect a power source and check again. If coverage is missing, check your device's power indicator.")},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I/O wait"), query:"resource-pressure", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Current Senses window"),
         guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A process and device correlation does not establish the cause. Episode diagnosis offers a follow-up check when a comparable reference exists.")},
        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Processes by resident RAM"), query:"memory-processes", scope:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Visible processes in this session"),
         guide:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "RSS includes shared pages. These figures do not add up as private memory or prove a leak."), next:"resource-pressure", link:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check resource pressure")}
    ]
    readonly property var current: page.entryFor(page.selected)

    function entryFor(query) {
        if (!query) return null
        for (const group of page.topics)
            for (const entry of group.entries)
                if (entry.query === query) return entry
        for (const entry of page.alternatives)
            if (entry.query === query) return entry
        return null
    }
    readonly property var findings: summarize(context, fresh)
    readonly property var attention: findings.filter(needsAttention)
    readonly property var quiet: findings.filter(row => !needsAttention(row))
    readonly property var relatedFinding: attention.find(row => {
        const step = nextFor(row)
        return step && step.topic === selected
    })

    function needsAttention(row) {
        return row.status === "alert" && (row.severity === "critical" || row.attention !== false)
    }

    function nextFor(row) {
        if (!row || (row.status === "ok" && row.episode_stage === "closed")) return null
        return ({
            "pressure:io": {query:"resource-pressure", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check wait and progress"), topic:"disk"},
            "processes:memory": {query:"memory", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Measure available memory and pressure"), topic:"memory"},
            memory: {query:"memory", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Measure available memory and pressure"), topic:"memory"},
            load: {query:"cpu", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Compare load and wait"), topic:"cpu"},
            disk: {query:"disk-breakdown", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Locate space usage"), topic:"disk"},
            "health:pulse": {query:"gpu", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check GPU and renderer"), topic:"gpu"},
            battery: {query:"energy", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check power source"), topic:"temperature"},
            "services:system": {query:"services-failed", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check failed units"), topic:"services-failed"},
            "services:user": {query:"services-failed", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check failed units"), topic:"services-failed"},
            updates: {query:"update-review", label:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the saved batch"), topic:"update-review"}
        })[row.id] || null
    }

    function highlighted(query) {
        return attention.some(row => {
            const step = nextFor(row)
            return step && step.topic === query
        })
    }

    function begin(query) {
        if (page.busy) return
        if (!page.current) {
            page.detailReturn = page.section
            page.detailFromUpdate = page.updateOpen
        }
        allOpen = false
        updateOpen = false
        selected = query
        detailsExpanded.checked = false
        if (query !== "integrity") inspect(query)
        Qt.callLater(() => {
            viewport.contentItem.contentY = 0
            previously.forceActiveFocus()
        })
    }

    function summarize(report, isFresh) {
        if (!isFresh || !Array.isArray(report.checks)) return []
        // Ordering uses producer decisions and the existing episode stages.
        // No measurements, thresholds or attention state are produced here.
        function rank(row) {
            if (row.status === "alert" && row.severity === "critical") return 0
            if (row.status === "alert" && row.attention !== false) return 1
            if (row.status === "alert" || (row.early_trend || {}).rising) return 2
            if (row.id === "pressure:io" && row.status !== "alert") {
                const series = ((report.investigations || ({}))[row.id] || ({})).samples || []
                if (series.some(point => point.state === "alert")) return row.status === "unknown" ? 3 : 4
            }
            if (row.status === "unknown" && row.episode_id && row.episode_stage !== "closed") return 3
            if (row.status === "ok" && row.episode_stage === "closed" && row.episode_id) return 4
            return 5
        }
        return report.checks.filter(row => rank(row)<5).slice().sort((a,b) => rank(a)-rank(b))
    }

    function label(row) {
        if (row.status === "unknown") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Incomplete coverage")
        if (row.status === "ok" && row.episode_stage === "closed") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Recovery recorded")
        if (row.severity === "critical") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Critical")
        if ((row.early_trend || {}).rising) return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Observed trend")
        return row.attention === false ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Follow-up") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Needs review")
    }

    function focusStart() {
        if (current) previously.forceActiveFocus()
        else if (updateOpen) updateBack.forceActiveFocus()
        else if (page.repairFamily) repairBack.forceActiveFocus()
        else if (page.expert) expertBack.forceActiveFocus()
        else if (page.domainInfo) domainBack.forceActiveFocus()
        else if (page.guideOpen) guideBack.forceActiveFocus()
        else if (page.specialExplore) specialBack.forceActiveFocus()
        else if (page.section === "state") {
            if (overviewAction.visible && overviewAction.enabled) overviewAction.forceActiveFocus()
            else if(page.orbIsAlert) { const action = page.childNamed(page,"localOrbAlertAction"); if(action && action.enabled) action.forceActiveFocus(); else stateTab.forceActiveFocus() }
            else stateTab.forceActiveFocus()
        } else page.tabFor(page.section).forceActiveFocus()
    }

    function tabFor(key) {
        return key === "procedures" ? exploreButton : key === "activity" ? activityTab : stateTab
    }
    readonly property bool compactNativeUpdateHeader: page.updateOpen &&
        page.updateOwner === "native" && nativePane.engaged && nativePane.runningNow
    ScrollView {
        id: viewport
        objectName: "localBodyViewport"
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: navigation.top
        anchors.bottomMargin: 5
        rightPadding: 12
        bottomPadding: 5
        contentWidth: availableWidth
        contentHeight: workspaceBody.implicitHeight
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical: ScrollBar {
            parent: viewport
            anchors.right: viewport.right
            anchors.top: viewport.top
            anchors.bottom: viewport.bottom
            policy: workspaceBody.implicitHeight > viewport.availableHeight ?
                    ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
            implicitWidth: 8
            minimumSize: 0.13
            background: Rectangle { color:"#203a46"; radius:3; opacity:0.65 }
            contentItem: Rectangle {
                implicitWidth: 6; radius: 3; color: "#6a9baa"
                opacity: parent.pressed ? 1 : 0.83
            }
        }
        clip: true
        ColumnLayout {
            id: workspaceBody
            width: viewport.availableWidth
            spacing: 12
            ColumnLayout {
                objectName: "localOrbAlert"
                Layout.fillWidth: true
                visible: page.atHome && page.orbIsAlert
                spacing: 3
                Text {
                    objectName:"localOrbGreeting";Layout.fillWidth:true;wrapMode:Text.Wrap
                    textFormat:Text.PlainText;text:page.homeGreeting;color:"#c5dce4";font.pixelSize:13
                }
                Text {
                    objectName: "localOrbAlertTitle"
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    color: page.orbAlertSeverity === "critical" ? "#ff939f" : "#e0ad64"
                    font.pixelSize: 14; font.weight: Font.DemiBold
                    text: (page.orbAlertSeverity === "critical" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I need your attention · ") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I've detected something that needs attention · ")) +
                          (page.orbNeedsChoice ? page.orbCandidates.length + " hallazgos activos" : page.findingTitle(page.orbFinding))
                    Accessible.role: Accessible.Heading
                }
                Text {
                    objectName: "localOrbAlertDetail"
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    color: "#d9edf7"; font.pixelSize: 13
                    text: page.orbAlertDetail + (page.fresh && page.activityTimestamp ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Report at ") + page.activityTimestamp : "")
                }
                Repeater {
                    model: page.orbNeedsChoice ? page.orbFindings : []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth:true
                        spacing:2
                        ChatButton {
                            objectName:"localOrbAlertFinding-"+parent.modelData.id
                            orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                            Layout.fillWidth:true
                            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate · ")+page.findingTitle(parent.modelData)
                            enabled:!page.orbAlertRefreshPending
                            onClicked:page.openOrbFinding(parent.modelData)
                        }
                        Text {
                            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
                            color:"#b9d3e3"; font.pixelSize:12
                            text:String(parent.modelData.message||"").slice(0,500)
                        }
                    }
                }
                RowLayout {
                    visible: !!page.minorFinding; spacing:5; Layout.fillWidth:true
                    ChatButton {
                        property var captured: null
                        objectName:"minorNoticeDismiss"
                        orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismiss load notice"); enabled:!page.bluetoothControlBusy
                        onPressed: captured=page.minorFinding ? {incident:page.minorFinding.id,episode:page.minorFinding.minor_notice.episode} : null
                        onClicked: if(captured) page.controlMinorNotice(captured,"discard")
                    }
                    ChatButton {
                        property var captured: null
                        objectName:"minorNoticeSnooze"
                        orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snooze for 15 min"); enabled:!page.bluetoothControlBusy
                        onPressed: captured=page.minorFinding ? {incident:page.minorFinding.id,episode:page.minorFinding.minor_notice.episode} : null
                        onClicked: if(captured) page.controlMinorNotice(captured,"postpone")
                    }
                }
                ChatButton {
                    objectName: "localOrbAlertAction"
                    orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                    text: page.orbAlertRefreshPending ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking with Vigía…") :
                          page.orbCanOpenExact ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "See what's happening") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Refresh evidence")
                    enabled: !page.orbAlertRefreshPending
                    onClicked: {
                        if (page.orbCanOpenExact) page.openOrbFinding(page.orbFinding)
                        else page.refreshOrbAlert()
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: page.atHome
                spacing: 12
                Rectangle {
                    id:homeGreetingFrame
                    Layout.fillWidth:true;visible:!page.orbIsAlert;radius:18
                    implicitHeight:homeHero.implicitHeight+40
                    color:"#171923"
                    border.width:1;border.color:page.attention.length ? "#c6a575" : "transparent"
                    ReferenceVigiaGlass {anchors.fill:parent;anchors.margins:page.attention.length?1:0;corner:parent.radius;tint:"#4dd8ff"}
                    HoverHandler {id:greetingHover}
                    OrbeRim {
                        interactionStyle:page.interactionStyle
                        anchors.fill:parent;corner:parent.radius
                        active:greetingHover.hovered
                        suppressed:page.attention.length>0 || (overviewAction.visible && overviewAction.orbeRimEngaged)
                        motionAllowed:page.auroraMotionEnabled
                    }
                    ColumnLayout {
                        id:homeHero;anchors.fill:parent;anchors.margins:20;spacing:12
                        Label {text:"AURVI MIND";color:"#acdce2";font.pixelSize:10;font.letterSpacing:1.2;Accessible.role:Accessible.Heading}
                        Text {objectName:"localHomeGreeting";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:page.homeGreeting;color:"#e7f6fa";font.pixelSize:26;font.weight:Font.DemiBold}
                        Text {
                            objectName:"localPersonalMessage";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                            text:page.fresh && page.hasObservedState ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "While you work, I'll keep an eye on your device. I'll let you know when something needs your attention.") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "While you work, I'm here to help. I still need a recent reading of your device.")
                            color:"#c5dce4";font.pixelSize:15
                        }
                        Text {
                            objectName:"localAssessment";Layout.fillWidth:true;wrapMode:Text.Wrap
                            text:page.homeHeadline;color:"#ecf8fa";font.pixelSize:24;font.weight:Font.DemiBold
                            Accessible.role:Accessible.Heading
                        }
                        Text {objectName:"localCoverageBrief";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:page.homeSummary;color:"#c5dce4";font.pixelSize:15;visible:!!text}
                        ChatButton {
                            id:overviewAction;objectName:"localOverviewNext";Layout.fillWidth:true;enabled:!page.busy
                            orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                            visible:page.attention.length>0 || !page.fresh || !page.hasObservedState || !page.homeCoverageEnough
                            text:page.attention.length ? page.proposal.button : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Refresh reading")
                            onClicked: {
                                if(page.attention.length) page.followProposal(page.proposal)
                                else page.begin("status")
                            }
                        }
                    }
                }
                Repeater {
                    model: page.btRows
                    delegate: Rectangle {
                        required property var modelData
                        readonly property var cardRef: modelData.bluetooth.reference
                        Layout.fillWidth: true
                        implicitHeight: btBody.implicitHeight + 18
                        radius: 12
                        color: "#132b37"; border.width: 1; border.color: "#527783"
                        ColumnLayout {
                            id: btBody
                            anchors.fill: parent; anchors.margins: 9; spacing: 4
                            Text {
                                text: parent.parent.modelData.bluetooth.label
                                font.pixelSize: 15; font.weight: Font.DemiBold; color: "#e3f4fa"
                            }
                            Text {
                                Layout.fillWidth: true; wrapMode: Text.Wrap
                                color:"#c8dbe3"; font.pixelSize:12
                                text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound has been interrupted several times. I haven't changed the output.")
                            }
                            RowLayout {
                                ChatButton {
                                    property var capturedRef: null
                                    orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismiss notice"); enabled:!page.bluetoothControlBusy
                                    onPressed: capturedRef=Object.assign({},btBody.parent.cardRef)
                                    onClicked: if(capturedRef) page.controlBluetoothNotice(capturedRef,"discard")
                                }
                                ChatButton {
                                    property var capturedRef: null
                                    orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snooze for 15 min"); enabled:!page.bluetoothControlBusy
                                    onPressed: capturedRef=Object.assign({},btBody.parent.cardRef)
                                    onClicked: if(capturedRef) page.controlBluetoothNotice(capturedRef,"postpone")
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: !!page.bluetoothFeedback
                    text:page.bluetoothFeedback; Layout.fillWidth:true; color:"#dceef0"; wrapMode:Text.Wrap
                }
                AuroraHomeUpdateCard {
                    id:homeUpdateShortcut;objectName:"localHomeUpdateCard"
                    Layout.fillWidth:true
                    reading:page.homeUpdateReading;busy:page.busy;interactionStyle:page.interactionStyle
                    translate:function(s,n){return n===undefined?KI18n.i18nd("plasma_applet_com.leza.capsuleai",s):KI18n.i18nd("plasma_applet_com.leza.capsuleai",s,n)}
                    reducedMotion:page.nativeReducedMotion;visitActive:page.visitActive
                    onRequested: route => {
                        if(route==="reviewSaved")page.begin("update-review")
                        else if(route.startsWith("native:"))page.enterUpdate(route.slice(7))
                        else if(route==="openUpdater")page.checkUpdatesFromOverview()
                    }
                }
                Rectangle { Layout.fillWidth:true; implicitHeight:1; color:"#2f5261" }
                KnowledgeLink {
                    id:guideRequests; objectName:"localGuideRequests"
                    homeRimOnly:true
                    glyph:"go-next";title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Guide");caption:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review proposals or continue pending work")
                    enabled:!page.busy
                    onClicked:{
                        page.guideReturnY=viewport.contentItem.contentY
                        page.guideOpen=true;page.readGuideRequest()
                        Qt.callLater(()=>{viewport.contentItem.contentY=0;guideBack.forceActiveFocus()})
                    }
                }
                ChatButton {
                    objectName:"localHomeDetails"
                    orbeRimOnly:true;orbeMotionAllowed:page.auroraMotionEnabled;interactionStyle:page.interactionStyle
                    text:page.homeKnowledgeExpanded ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide device details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View device details")
                    onClicked:page.homeKnowledgeExpanded=!page.homeKnowledgeExpanded
                }
                ColumnLayout {
                    visible:page.homeKnowledgeExpanded
                    Layout.fillWidth:true; spacing:2
                    Text {
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Device details"); color:"#dfedf1"; font.pixelSize:14; font.weight:Font.DemiBold
                        Accessible.role: Accessible.Heading
                    }
                    Text {
                        visible:page.homeKnowledge.length === 0
                        Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#bad1da"; font.pixelSize:12
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There aren't enough readings to highlight an area. You can check it in Explore.")
                    }
                    Repeater {
                        model: 4
                        delegate: KnowledgeLink {
                            required property int index
                            readonly property var info: page.homeKnowledge[index] || null
                            visible: !!info; enabled: !!info && !page.busy
                            objectName: info ? "localHome-" + info.key : ""
                            homeRimOnly:true
                            glyph: info ? info.icon : ""
                            title: info ? info.title : ""
                            caption: info ? (info.key === "maintenance" && page.cachedCount > 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Compatibility not checked") : page.domainAssessment(info)) : ""
                            note: page.readingWide && info ? info.sources : ""
                            onClicked: {
                                page.switchSection("procedures")
                                page.openDomain(info.key)
                            }
                        }
                    }
                }

            }
            ColumnLayout {
                Layout.fillWidth:true
                visible:page.section === "activity" && !page.recoveryView && !page.current && !page.updateOpen && !page.expert && !page.repairFamily && !page.domainInfo && !page.guideOpen
                spacing:8
                Text {
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Activity"); color:"#ecf8fa"; font.pixelSize:20; font.weight:Font.DemiBold
                    Accessible.role:Accessible.Heading
                }
                Repeater {
                    model:page.productionAudioHistory
                    delegate:KnowledgeLink {
                        required property var modelData
                        objectName:"productionAudioHistory-"+modelData.operation
                        glyph:"audio-volume-high";title:modelData.target
                        caption:modelData.feedback==="yes" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Confirmed by the user") : modelData.closed ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismissed · result preserved") :
                                modelData.feedback==="no" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Still can't hear") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound case · result to review")
                        enabled:!page.busy
                        onClicked:page.resumeProductionCase(modelData.operation,modelData.situation)
                    }
                }
                Repeater {
                    model:page.routeHistoryRows
                    delegate:KnowledgeLink {
                        required property var modelData
                        objectName:"activityAudioRoute-"+modelData.plan_id
                        glyph:"audio-volume-high"
                        title:modelData.changes.length ? String(modelData.changes[0].name) : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound check")
                        caption: (modelData.previous_session ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Previous session · ") : "") +
                            Qt.formatDateTime(new Date(modelData.updated*1000),"dd/MM hh:mm") + " · " +
                            (modelData.changes.length ? modelData.changes[0].from+" → "+modelData.changes[0].to+" · " : "") + modelData.answer
                        enabled:!page.busy
                        onClicked:{
                            page.activeSituation="";page.resetAudioGuide();page.repairFamily="audio-route";page.repairReturnControl=objectName
                            page.repairReviewing=false;page.repairEvidence=false
                            page.runRepair("audio-route","history-select",modelData.plan_id,"")
                            Qt.callLater(() => { viewport.contentItem.contentY=0; repairBack.forceActiveFocus() })
                        }
                    }
                }

                Loader {
                    Layout.fillWidth: true
                    active: parent.visible
                    sourceComponent: NativeActivity { onCaseSelected: key => page.enterUpdate(key) }
                }
                ChatButton {
                    objectName: "completedUpdateReceipt"
                    visible: !!page.updateProjection && page.updateProjection.stage === "result"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View update receipt")
                    enabled: !page.busy
                    onClicked: {
                        page.enterUpdate()
                        page.followedBatch = page.projectionKey
                        page.fromActivity = true
                    }
                }
                Text {
                    Layout.fillWidth:true; wrapMode:Text.Wrap
                    text:page.fresh ? (page.activityTimestamp ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Report at ") + page.activityTimestamp + ". " : "") +
                                      KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Only episodes visible in this report, not a complete history.")
                                    : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No current diagnostic report.")
                    color:"#b8d0d8"; font.pixelSize:13
                }
                Text {
                    visible: page.bluetoothHistory.length>0
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Bluetooth history"); color:"#dfedf1"; font.pixelSize:14; font.weight:Font.DemiBold
                }
                Text {
                    readonly property var minorRecord: page.liveChecks.find(r=>r.id==="load" && r.minor_notice &&
                        ["discard","postpone"].includes(r.minor_notice.decision))
                    visible: !!minorRecord; Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#adcbd5"; font.pixelSize:12
                    text: minorRecord ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System load · ")+(minorRecord.minor_notice.decision==="discard"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Notice dismissed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snoozed"))+
                        " · "+(minorRecord.status==="ok"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Subsequent reading normal"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismissing the notice does not resolve the technical state")) : ""
                }
                Repeater {
                    model: page.bluetoothHistory
                    delegate: KnowledgeLink {
                        required property var modelData
                        Layout.fillWidth:true
                        glyph:"view-history"
                        title: modelData.alias+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · episode ")+String(modelData.episode+1)
                        caption: BTActivity.decisionLabel(modelData)+" · "+new Date(modelData.opened_at*1000).toLocaleTimeString(Qt.locale(),"hh:mm")
                        note: modelData.scope
                        onClicked: page.bluetoothSelectedHistory=Object.assign({},modelData)
                    }
                }
                Rectangle {
                    visible: !!page.bluetoothSelectedHistory
                    Layout.fillWidth:true; implicitHeight: btHistoryBody.implicitHeight+20
                    radius:10;color:"#132b37";border.width:1;border.color:"#527783"
                    ColumnLayout {
                        id:btHistoryBody
                        anchors.fill:parent; anchors.margins:10
                        Text {
                            Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#ecf8fa";font.pixelSize:14
                            text:page.bluetoothSelectedHistory ? page.bluetoothSelectedHistory.alias+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · episode ")+String(page.bluetoothSelectedHistory.episode+1) : ""
                        }
                        Text {
                            Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#b9d3e3";font.pixelSize:12
                            text: {
                                const r=page.bluetoothSelectedHistory
                                if(!r)return ""
                                return BTActivity.decisionLabel(r)+" · "+BTActivity.statusLabel(r)+String.fromCharCode(10)+
                                    KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Last observation: ")+new Date(r.observed_at*1000).toLocaleString(Qt.locale(),"dd/MM hh:mm")+String.fromCharCode(10)+
                                    r.scope+" · "+r.freshness+KI18n.i18nd("plasma_applet_com.leza.capsuleai", ". Historical record; no actions.")
                            }
                        }
                        ChatButton {text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Close record");onClicked:page.bluetoothSelectedHistory=null}
                    }
                }
                Repeater {
                    model:DiagnosticAnchor.serviceActivityRows(page.liveChecks)
                    delegate:ChatButton {
                        required property var modelData
                        Layout.fillWidth:true
                        text:modelData.unit+" · "+(modelData.active?(["withdrawn_by_user","dismissed_episode"].includes(modelData.reason)?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Notice dismissed"):(["postponed","awaiting_fresh_revalidation"].includes(modelData.reason)?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snoozed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Monitoring"))):(modelData.reason==="dismissed_episode"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Previous episode · Notice dismissed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Previous episode")))
                        onClicked:page.openObservedService(modelData)
                    }
                }
                Text {
                    visible:page.activityRows.length === 0
                    Layout.fillWidth:true; wrapMode:Text.Wrap
                    text:page.fresh ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report has no episodes with a verifiable identity.") : ""
                    color:"#a6c5d0"; font.pixelSize:12
                }
                Repeater {
                    model:8
                    delegate:KnowledgeLink {
                        required property int index
                        readonly property var row:page.activityRows[index] || null
                        visible:!!row; enabled:!!row && !page.busy && (!page.isClosedEpisode(row) || page.recoveryReferenceValid(row,page.context.checked_at))
                        objectName:"localActivity-"+index
                        glyph:row && row.episode_stage === "closed" ? "dialog-ok-apply" : "view-history"
                        title:row ? (page.isClosedEpisode(row) ? page.findingTitle(row) : (row.id === "pressure:io" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Storage wait") : page.proposalHeading(row, KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía episode")))) : ""
                        caption:row ? (page.isClosedEpisode(row) && !page.recoveryReferenceValid(row,page.context.checked_at) ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The record has insufficient reference to open the episode.") : page.episodeSummary(row)) : ""
                        note:row ? page.episodeNote(row) : ""
                        onClicked: {
                            if(page.isClosedEpisode(row)) page.openRecovery(row,page.context.checked_at)
                            else page.openFinding(row)
                        }
                    }
                }
            }
            ColumnLayout {
                objectName:"localRecoveryDetails";Layout.fillWidth:true;spacing:10
                visible:page.section==="activity" && !!page.recoveryView
                ChatButton {
                    id:recoveryBack;objectName:"localRecoveryBack";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Activity")
                    onClicked:{page.recoveryView=null;Qt.callLater(()=>{activityTab.forceActiveFocus()})}
                }
                Label {text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "RECOVERY RECORDED");color:"#9adbcf";font.pixelSize:11;font.letterSpacing:1.2}
                Text {objectName:"localRecoveryTitle";Layout.fillWidth:true;wrapMode:Text.Wrap; textFormat:Text.PlainText
                    text:page.recoveryView ? page.recoveryView.title : "";color:"#ecf8fa";font.pixelSize:20;font.weight:Font.DemiBold}
                Text {
                    objectName:"localRecoveryConclusion";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:page.recoveryView ? (page.recoveryView.id==="pressure:io" ?
                        KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía recorded a storage wait and verified it returned to a low level.") :
                        KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía recorded a signal and verified it returned to normal.")) : ""
                    color:"#d9edf7";font.pixelSize:15
                }
                Text {
                    Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "In that reading, the episode was closed and did not need attention. I have no evidence of its cause or of a repair being applied.")
                    color:"#c4dce3";font.pixelSize:13
                }
                Text {
                    Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:page.recoveryView ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Vigía report · ")+Qt.formatDateTime(new Date(page.recoveryView.time*1000),"dd/MM/yyyy hh:mm") : ""
                    color:"#a9c8d3";font.pixelSize:12
                }
                ChatButton {id:recoveryEvidence;objectName:"localRecoveryEvidence";checkable:true
                    text:checked?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View check evidence")}
                Text {
                    objectName:"localRecoveryEvidenceText";visible:recoveryEvidence.checked;Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                    text:page.recoveryView ? (page.recoveryView.message || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report contains no further description of this check."))+KI18n.i18nd("plasma_applet_com.leza.capsuleai", "\nEpisode: ")+page.recoveryView.episode+" · "+page.recoveryView.revision : ""
                    color:"#b9dce5";font.pixelSize:12
                }
            }
            ColumnLayout {
                visible: !!page.domainInfo && !page.expert && !page.current && !page.updateOpen
                Layout.fillWidth: true; spacing: 7
                ChatButton {
                    id: domainBack; objectName: "localDomainBack"
                    text: page.specialCategory ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ")+page.specialCategory.title : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Explore")
                    onClicked: {
                        const key = page.domain
                        page.domain = ""
                        Qt.callLater(() => {
                            const control = page.childNamed(page, page.specialCategory ? "localAdvanced-"+key : "localDomain-" + key)
                            if (control) control.forceActiveFocus()
                        })
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.domainInfo ? page.domainInfo.title + " · " + page.domainAssessment(page.domainInfo) : ""
                    color: "#e1f6f8"; font.pixelSize: 17; font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.domainInfo ? page.domainInfo.sources : ""
                    color: "#c3dce5"; font.pixelSize: 13
                }
                ChatButton {
                    objectName: "localDomainExpert"
                    visible: !!page.domainInfo && ["performance","memory","storage","reliability","security","connectivity"].includes(page.domainInfo.key)
                    text: page.domainInfo && page.domainInfo.key === "memory" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check available memory and pressure") :
                          page.domainInfo && page.domainInfo.key === "connectivity" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check connection") :
                          page.domainInfo && page.domainInfo.key === "storage" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check whether the disk is slow") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check this area")
                    enabled: !page.busy
                    onClicked: {
                        const key = page.domainInfo.key
                        if (key === "memory") page.expertOpen("performance", "memory-headroom")
                        else if (key === "storage") page.expertOpen("performance","storage-window")
                        else page.expertOpen(key === "reliability" ? "stability" : key)
                    }
                }
                ChatButton {
                    objectName: "localDomainEvidence"
                    text: page.showDomainEvidence ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View report evidence")
                    onClicked: page.showDomainEvidence = !page.showDomainEvidence
                }
                Text {
                    objectName: "localDomainEvidenceText"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: page.showDomainEvidence
                    text: page.showDomainEvidence ? page.evidenceText(page.domainInfo) : ""
                    color: "#b5ccd5"; font.pixelSize: 12
                }
                Repeater {
                    model: page.domainInfo ? page.findings.filter(row => page.domainInfo.ids.includes(row.id)).slice(0,2) : []
                    delegate: FindingCard {
                        required property var modelData
                        required property int index
                        entry: modelData; position: index
                        priority: page.needsAttention(modelData)
                    }
                }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 5
                    Repeater {
                        model: !page.domainInfo ? [] :
                               ["memory","connectivity"].includes(page.domainInfo.key) ? [] :
                               page.domainInfo.topics
                        delegate: ChatButton {
                            required property var modelData
                            readonly property var entry: page.entryFor(modelData)
                            objectName: "localDomainTopic-" + modelData
                            text: entry ? entry.name : ""
                            visible: !!entry
                            enabled: !page.busy
                            onClicked: page.begin(modelData)
                        }
                    }
                }
                ChatButton {
                    objectName:"localUpdateProcedure"
                    visible: !!page.domainInfo && page.domainInfo.key === "maintenance"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check for updates")
                    enabled: !page.busy
                    onClicked: page.checkUpdatesFromOverview()
                }
            }
            ColumnLayout {
                visible: page.guideOpen && !page.expert && !page.updateOpen && !page.current
                Layout.fillWidth: true; spacing: 7
                ChatButton {
                    id: guideBack; objectName: "localGuideBack"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Home")
                    onClicked: {
                        page.guideOpen = false
                        Qt.callLater(() => {
                            guideRequests.forceActiveFocus()
                            viewport.contentItem.contentY = page.guideReturnY
                        })
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    text: page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Looking for a local request…") :
                          page.guideRequestResult.answer || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No request is available.")
                    color: "#e1f6f8"; font.pixelSize: 14
                }
                ChatButton {
                    objectName: "localGuideReview"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate update")
                    visible: !!page.guideRequestResult.data && page.guideRequestResult.data.pending === true &&
                             page.guideRequestResult.data.procedure === "system-update"
                    enabled: !page.busy
                    onClicked: page.enterUpdate()
                }
            }
            ColumnLayout {
                visible:page.atProcedures
                Layout.fillWidth:true; spacing:12
                Text {
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Explore your device"); color:"#ecf8fa"; font.pixelSize:26; font.weight:Font.DemiBold
                    Accessible.role:Accessible.Heading
                }
                Text {
                    Layout.fillWidth:true; wrapMode:Text.Wrap
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Choose what you want to check. Mind checks your device and shows the available steps.")
                    color:"#bad1da"; font.pixelSize:15
                }
                GridLayout {
                    Layout.fillWidth:true; columns:width >= 420 ? 2 : 1
                    columnSpacing:12; rowSpacing:12
                    Repeater {
                        model:page.exploreCategories
                        delegate:ExploreCard {
                            required property var modelData
                            readonly property var incidents:page.categoryAlerts(modelData)
                            objectName:"localDomain-"+modelData.key
                            title:modelData.title;glyph:modelData.icon;caption:modelData.description
                            emphasis:incidents.some(row=>row.severity==="critical") ? "critical" : incidents.length ? "review" : ""
                            enabled:!page.busy
                            onClicked:page.openSpecialExplore(modelData.key)
                        }
                    }
                }
                ExploreCard {
                    objectName:"localExploreUpdate";glyph:"system-software-update";title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates")
                    caption:page.cachedCount > 0 ? page.countUpdates(page.cachedCount) :
                            page.cachedCount === 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No updates in the last check") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review system updates")
                    enabled:!page.busy
                    onClicked:page.checkUpdatesFromOverview()
                }
            }
            ColumnLayout {
                visible:page.section==="procedures" && !!page.specialCategory &&
                        !page.current && !page.repairFamily && !page.expert && !page.domainInfo && !page.updateOpen
                Layout.fillWidth:true;spacing:14
                ChatButton {
                    id:specialBack;objectName:"localSpecialExploreBack"
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Explore");enabled:!page.busy
                    onClicked:page.closeSpecialExplore()
                }
                Text {
                    text:page.specialCategory ? page.specialCategory.title : ""
                    Layout.fillWidth:true;color:"#ecf8fa";font.pixelSize:26;font.weight:Font.DemiBold
                    Accessible.role:Accessible.Heading
                }
                Text {
                    Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#bad1da";font.pixelSize:13
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "What's happening?")
                }
                Repeater {
                    model:page.specialCategory ? page.specialCategory.situations : []
                    delegate:KnowledgeLink {
                        required property var modelData
                        objectName:"localSituation-"+modelData.id
                        glyph:page.specialCategory ? page.specialCategory.icon : ""
                        auroraConsultation:page.specialExplore === "performance"
                        title:modelData.title;caption:modelData.description
                        enabled:!page.busy && !(modelData.mode==="bluetooth" && page.bluetoothInspectBusy)
                        onClicked:page.openSituation(modelData.id)
                    }
                }
                KnowledgeLink {
                    objectName:"localRepair-audio"
                    glyph:"audio-volume-high";title:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review test mute")
                    caption:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Only available in the lab session")
                    visible:page.specialExplore==="sound" && page.audioRepairAvailable
                    enabled:!page.busy
                    onClicked:{page.useGenericAudio();page.openRepair("audio",objectName)}
                }
                Text {
                    visible:page.specialExplore==="sound" && page.fresh && page.liveChecks.some(r=>r && r.bluetooth)
                    Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#b5ccd5";font.pixelSize:12
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There are recent Bluetooth observations. They may provide context, but they don't prove that Bluetooth caused the sound problem.")
                }
                Text {
                    visible:page.specialExplore==="bluetooth" && page.bluetoothInspect
                    Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#c8dbe3";font.pixelSize:13;textFormat:Text.PlainText
                    text:{
                        const rows=page.liveChecks.filter(r=>r && r.bluetooth)
                        if(page.bluetoothInspectBusy)return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking Bluetooth evidence…")
                        if(page.bluetoothInspectFeedback)return page.bluetoothInspectFeedback
                        if(!rows.length)return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The relationship between Bluetooth connection and sound route is unconfirmed. I haven't changed anything. You can check again.")
                        return rows.map(BTActivity.resumenBT).join(String.fromCharCode(10,10))
                    }
                }
                ChatButton {
                    visible:!!page.specialCategory && page.specialCategory.domains.length>0
                    text:page.advancedExplore ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View advanced checks")
                    onClicked:page.advancedExplore=!page.advancedExplore
                }
                Repeater {
                    model:page.specialCategory && page.advancedExplore ? page.specialCategory.domains : []
                    delegate:KnowledgeLink {
                        required property string modelData
                        readonly property var info:page.domainFor(modelData)
                        objectName:"localAdvanced-"+modelData
                        glyph:info ? info.icon : ""
                        title:info ? info.title : "";caption:info ? info.sources : ""
                        enabled:!!info && !page.busy
                        onClicked:page.openDomain(modelData)
                    }
                }
            }
            ColumnLayout {
                visible: !!page.expert && !page.updateOpen
                Layout.fillWidth: true; spacing: 7
                ChatButton {
                    id: expertBack; objectName: "localExpertBack"
                    text: page.domainInfo ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ") + page.domainInfo.title.toLowerCase() : page.specialCategory ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ")+page.specialCategory.title : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Explore")
                    onClicked: {
                        const from = page.expert
                        page.expert = ""
                        Qt.callLater(() => {
                            const prior = page.childNamed(page,page.specialCategory ? "localSituation-"+page.activeSituation : page.domainInfo ? "localDomainExpert" : "localExpert-"+from)
                            if (prior) prior.forceActiveFocus()
                            else page.focusStart()
                        })
                    }
                }
                FichaResolucion {
                    visible: page.simpleStorage
                    Layout.fillWidth: true
                    sheet: page.simpleStorageSheet
                    busy: page.busy
                    onRequested: (id, ref) => {
                        if (page.busy) return
                        if (id === "open-vigia" && page.expertPulseTarget)
                            page.openExactPulse(page.expertPulseTarget)
                        else if (id === "verify-io" || id === "storage-window")
                            page.runExpert("performance","investigate",id)
                    }
                }
                Text {
                    visible: !page.simpleStorage
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.expertData.focus === "memory" || (page.domainInfo && page.domainInfo.key === "memory") ?
                        KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Memory") : page.expertName(page.expert)
                    color: "#e1f6f8"; font.pixelSize: 19; font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Rectangle {
                    visible:page.memoryAurora && !page.busy
                    Layout.fillWidth:true
                    implicitHeight:memoryReading.implicitHeight+36
                    radius:15; color:"#152737"; border.width:1; border.color:"#537685"
                    ColumnLayout {
                        id:memoryReading; anchors.fill:parent; anchors.margins:18; spacing:12
                        Text {
                            objectName:"localMemoryConclusion";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                            text:page.memoryCopy.conclusion;color:"#eaf9fc";font.pixelSize:25;font.weight:Font.DemiBold
                            Accessible.role:Accessible.Heading;visible:!!text
                        }
                        Text {
                            objectName:"localMemoryAdvice";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                            text:page.memoryCopy.advice;color:"#d3e8f0";font.pixelSize:16;visible:!!text
                        }
                        Rectangle {Layout.fillWidth:true;implicitHeight:1;color:"#345260"}
                        Text {
                            objectName:"localMemoryScope";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                            text:page.memoryCopy.scope;color:"#b8d4df";font.pixelSize:15;visible:!!text
                        }
                        Text {
                            objectName:"localMemoryCoverage";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                            text:page.expertData.coverage === "partial" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "partial coverage") :
                                 page.expertData.coverage === "unknown" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no coverage") : ""
                            color:"#b7dbe7";font.pixelSize:15;font.weight:Font.DemiBold;visible:!!text
                        }
                        ChatButton {
                            objectName:"localMemoryEvidence";Layout.fillWidth:true
                            visible:page.expertFindings.length>0
                            text:page.expertDetails ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View evidence")
                            onClicked:page.expertDetails=!page.expertDetails
                        }
                        Repeater {
                            model:page.expertDetails ? page.expertFindings : []
                            delegate:ColumnLayout {
                                required property var modelData
                                Layout.fillWidth:true;spacing:5
                                Rectangle {Layout.fillWidth:true;implicitHeight:1;color:"#304956"}
                                RowLayout {
                                    Layout.fillWidth:true;spacing:12
                                    Text { Layout.preferredWidth:Math.round(memoryReading.width*0.43);Layout.minimumWidth:0;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:String(modelData.title||"");color:"#b8d4df";font.pixelSize:14 }
                                    Text { Layout.fillWidth:true;Layout.minimumWidth:0;wrapMode:Text.Wrap;horizontalAlignment:Text.AlignRight;textFormat:Text.PlainText;text:page.expertEvidenceValue(modelData);color:"#e1f6f8";font.pixelSize:15;font.weight:Font.DemiBold }
                                }
                                Text {Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;text:page.expertEvidenceDetails(modelData);visible:!!text;color:"#b8d4df";font.pixelSize:13}
                            }
                        }
                    }
                }
                Text {
                    objectName: "localExpertStage"
                    visible: !page.simpleStorage && (!page.memoryAurora || page.busy)
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigation in progress") :
                          (page.expertResult.step === "investigate" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check outcome") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Assessment")) +
                          (page.expertData.coverage === "partial" ? " · " + KI18n.i18nd("plasma_applet_com.leza.capsuleai", "partial coverage") :
                           page.expertData.coverage === "unknown" ? " · " + KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no coverage") : "")
                    color: "#9cd6e1"; font.pixelSize: 12
                }
                Text {
                    objectName: "localExpertAnswer"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    text: page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking local evidence…") :
                          page.expertResult.procedure === page.expert ? String(page.expertResult.answer || "") : ""
                    visible: text !== "" && !page.simpleStorage && (!page.memoryAurora || page.busy)
                    color: "#e1f6f8"; font.pixelSize: 14
                }
                Text {
                    visible: page.expert==="stability" && !page.busy
                    Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#c8dbe3"; font.pixelSize:12
                    text: {
                        const h=page.liveChecks.find(r=>r.id==="health:pulse")
                        const msg=h && typeof h.message==="string" ? h.message : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Desktop responsiveness not checked.")
                        return msg+KI18n.i18nd("plasma_applet_com.leza.capsuleai", "\nThere is no independent measurement of graphics progress or application responsiveness in this session. A restart alone does not establish a freeze. I haven't closed applications or changed the desktop.")
                    }
                }
                Repeater {
                    model: page.expert==="stability" && !page.busy && Array.isArray(page.expertData.observed_services) ? page.expertData.observed_services : []
                    delegate: ChatButton {
                        required property var modelData
                        Layout.fillWidth:true
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Diagnose ")+modelData.unit+" · "+(modelData.scope==="system"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "system"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "session"))
                        onClicked:page.openObservedService(modelData)
                    }
                }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 5
                    Repeater {
                        model: page.simpleStorage ? [] : page.expertOptions.filter(item => item.available === true && item.kind === "investigate")
                        delegate: ChatButton {
                            required property var modelData
                            objectName: "localExpertOption-" + modelData.id
                            text: String(modelData.label || "")
                            enabled: !page.busy
                            onClicked: page.runExpert(page.expert,"investigate",modelData.id)
                        }
                    }
                    ChatButton {
                        objectName: "localExpertUpdate"
                        visible: !page.simpleStorage && page.expertOptions.some(item => item.available === true && item.kind === "existing_route" && item.id === "system-update")
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the full update")
                        enabled: !page.busy
                        onClicked: page.enterUpdate()
                    }
                    ChatButton {
                        objectName: "localExpertVigia"
                        visible: !page.simpleStorage && (!!page.expertPulseTarget || !!page.expertVigiaFinding) &&
                                 page.expertOptions.some(item => item.available === true && item.kind === "existing_route" && item.id === "open-vigia")
                        text: page.expertPulseTarget ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View desktop responsiveness finding") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate Vigía finding")
                        enabled: !page.busy
                        onClicked: {
                            if (page.expertPulseTarget) page.openExactPulse(page.expertPulseTarget)
                            else page.openFinding(page.expertVigiaFinding)
                        }
                    }
                    ChatButton {
                        objectName: "localExpertAgain"
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again")
                        visible: !page.simpleStorage && page.expert !== "connectivity" && page.expertData.focus !== "memory"
                        enabled: !page.busy
                        onClicked: page.runExpert(page.expert,"assess","")
                    }
                    ChatButton {
                        objectName: "localExpertEvidence"
                        visible: !page.simpleStorage && !page.memoryAurora && page.expertFindings.length > 0
                        text: page.expertDetails ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View evidence")
                        onClicked: page.expertDetails = !page.expertDetails
                    }
                }
                Repeater {
                    model: !page.simpleStorage && !page.memoryAurora && page.expertDetails ? page.expertFindings : []
                    delegate: Text {
                        required property var modelData
                        Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                        text: page.expertEvidence(modelData)
                        color: "#c3dce5"; font.pixelSize: 13
                    }
                }
            }
            ColumnLayout {
                visible: !!page.repairFamily
                Layout.fillWidth: true; spacing: 8
                ChatButton {
                    id: repairBack; objectName: "localRepairBack"
                    text: page.section==="activity" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Activity") : page.specialCategory ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ")+page.specialCategory.title : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Explore")
                    enabled: !page.busy
                    onClicked: page.leaveRepair()
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.repairTitle(page.repairFamily)
                    font.pixelSize: 19; font.weight: Font.DemiBold; color: "#e1f6f8"
                    Accessible.role: Accessible.Heading
                }
                Text {
                    Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
                    visible:page.repairFamily==="audio" && !!page.linkedAudio
                    text:page.linkedAudio ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Island notice · ") + page.linkedAudio.episode : ""
                    color:"#9bdae6"; font.pixelSize:12
                }
                StageLine {
                    objectName:"localRepairStage"
                    text:page.useProductionAudioCase && !page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Intervention result") : page.useAudioGuide && !page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check result") : page.repairStage; decision:page.repairReviewing
                }
                Text {
                    objectName: "localRepairAssessment"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: text !== "" && ((!page.useAudioGuide && !page.useProductionAudioCase) || page.busy)
                    text: page.busy ?
                       (page.busyStep === "local-repair-decide" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No change has been confirmed yet.") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking local evidence…")) :
                       page.repairResult.family === page.repairFamily ? String(page.repairResult.answer || "") : ""
                    color: "#e1f6f8"; font.pixelSize: 14
                }
                ColumnLayout {
                    visible:page.useAudioGuide && !page.busy;Layout.fillWidth:true;spacing:10
                    Rectangle {
                        Layout.fillWidth:true;radius:15;color:"#142b3a";border.color:"#527b8b"
                        implicitHeight:audioFacts.implicitHeight+24
                        ColumnLayout {
                            id:audioFacts;anchors.fill:parent;anchors.margins:12;spacing:7
                            Text {
                                objectName:"audioConclusion";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                                text:page.useAudioGuide ? page.audioView.conclusion : "";color:"#edf8fa";font.pixelSize:19;font.weight:Font.DemiBold
                            }
                            Repeater {
                                model:page.useAudioGuide ? page.audioView.facts : []
                                delegate:RowLayout {
                                    required property var modelData;Layout.fillWidth:true;spacing:8
                                    Text {Layout.preferredWidth:Math.min(160,page.width*0.36);Layout.minimumWidth:80;wrapMode:Text.Wrap;text:modelData.label;color:"#a6d3dd";font.pixelSize:12}
                                    Text {Layout.fillWidth:true;wrapMode:Text.Wrap;text:modelData.value;textFormat:Text.PlainText;color:"#e0eff5";font.pixelSize:14}
                                }
                            }
                        }
                    }
                    Text {
                        objectName:"audioQuestion";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:"#eaf6fa";font.pixelSize:15;font.weight:Font.DemiBold
                        text:page.useAudioGuide ? (page.audioFollow || (page.audioView.can_activate ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I can unmute just this application.") : page.audioView.question)) : ""
                    }
                    Repeater {
                        model:page.useAudioGuide && !page.audioView.selected ? page.audioView.streams : []
                        delegate:KnowledgeLink {
                            required property var modelData;required property int index
                            glyph:"audio-volume-high";title:modelData.label;caption:modelData.caption
                            objectName:"audioPick-"+index
                            enabled:!page.busy;onClicked:page.audioChoose(modelData.token)
                        }
                    }
                    Repeater {
                        model:page.useAudioGuide && page.audioView.offer_outputs ? page.audioView.outputs : []
                        delegate:KnowledgeLink {
                            required property var modelData;required property int index
                            glyph:"audio-volume-high";title:modelData.label;caption:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Identify this device")
                            objectName:"audioOutput-"+index;enabled:!page.busy
                            onClicked:page.audioDesiredChoose(modelData.token)
                        }
                    }
                    ChatButton {
                        objectName:"audioActivate";visible:page.useAudioGuide && page.audioView.can_activate
                        Layout.fillWidth:true;text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unmute");enabled:!page.busy
                        onClicked:{page.audioCaseMore=false;page.runRepair("audio-route","audio-case-activate",page.audioView.selected,"")}
                    }
                    ChatButton {
                        objectName:"audioExpectedYes";visible:page.useAudioGuide && !page.audioView.can_activate && page.audioView.ask_expected && !page.audioFollow
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Yes, but I can't hear anything");onClicked:page.audioFollow=page.audioView.manual
                    }
                    ChatButton {
                        objectName:"audioExpectedOther";visible:page.useAudioGuide && (page.audioView.ask_expected || page.audioView.can_activate) && !page.audioFollow
                        text:page.audioView && page.audioView.can_activate ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Use another device") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I want to use another device")
                        onClicked:{page.audioFollow="";page.activeSituation="wrong-output";page.runRepair("audio-route","assess","","")}
                    }
                    Text {
                        visible:page.useAudioGuide && page.audioView.manual && !page.audioView.ask_expected && !page.audioView.can_activate
                        Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:"#c4dce5";font.pixelSize:13
                        text:page.useAudioGuide ? page.audioView.manual : ""
                    }
                    ChatButton {
                        objectName:"audioGuideEvidence";text:page.repairEvidence ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide technical details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View technical details")
                        onClicked:page.repairEvidence=!page.repairEvidence
                    }
                    Text {
                        visible:page.useAudioGuide && page.repairEvidence;Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText
                        color:"#b5ccd5";font.pixelSize:12;text:page.useAudioGuide ? page.audioView.detail : ""
                    }
                    ChatButton {
                        objectName:"audioGuideRecheck";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again");enabled:!page.busy
                        onClicked:{page.audioFollow="";page.recheckRepair()}
                    }
                    ChatButton {
                        objectName:"audioGuideClose";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Close check");enabled:!page.busy;onClicked:page.leaveRepair()
                    }
                }
                ColumnLayout {
                    visible:page.useProductionAudioCase && !page.busy;Layout.fillWidth:true;spacing:9
                    Rectangle {
                        Layout.fillWidth:true;radius:15;color:"#142b3a";border.color:"#527b8b";implicitHeight:caseBody.implicitHeight+24
                        ColumnLayout {
                            id:caseBody;anchors.fill:parent;anchors.margins:12;spacing:8
                            Text {objectName:"audioCaseConclusion";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:"#ecf8fa";font.pixelSize:19;font.weight:Font.DemiBold;text:page.useProductionAudioCase ? page.productionAudioCase.answer : ""}
                            Text {Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:"#c2dce3";font.pixelSize:13
                                  visible:page.audioCaseMore; text:!page.useProductionAudioCase ? "" : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Change: ")+(page.productionAudioCase.phase==="verified" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checked") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed"))+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Signal: unconfirmed · Hearing: ")+(page.productionAudioCase.feedback==="yes" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "confirmed by you") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "unconfirmed"))}
                        }
                    }
                    Text {visible:page.useProductionAudioCase && page.productionAudioCase.phase==="verified" && page.productionAudioCase.feedback==="pending" && !page.productionAudioCase.parent
                          text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Can you hear it now?");color:"#ecf8fa";font.pixelSize:16;font.weight:Font.DemiBold;Layout.fillWidth:true;wrapMode:Text.Wrap}
                    GridLayout {
                        Layout.fillWidth:true; columns:page.width>=420 ? 2 : 1; columnSpacing:8;rowSpacing:5
                        visible:page.useProductionAudioCase && page.productionAudioCase.phase==="verified" && page.productionAudioCase.feedback==="pending" && !page.productionAudioCase.parent
                        ChatButton {
                            objectName:"audioCaseHearYes";Layout.fillWidth:true
                            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Yes, it works now");enabled:!page.busy
                            onClicked:page.runRepair("audio-route","audio-case-feedback",page.productionAudioCase.operation,"yes")
                        }
                        ChatButton {
                            objectName:"audioCaseHearNo";Layout.fillWidth:true
                            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I still can't hear anything");enabled:!page.busy
                            onClicked:page.runRepair("audio-route","audio-case-feedback",page.productionAudioCase.operation,"no")
                        }
                    }
                    Text {visible:page.useProductionAudioCase && page.productionAudioCase.feedback==="no";objectName:"audioCaseNext";Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:"#c5dce4";text:page.useProductionAudioCase ? page.productionAudioCase.next_step || "" : ""}
                    ChatButton {
                        objectName:"audioCaseAlternate";visible:page.useProductionAudioCase && page.productionAudioCase.feedback==="no"
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check another device");enabled:!page.busy
                        onClicked:{
                            page.activeSituation="wrong-output";page.audioChoice=page.productionAudioCase.selection||"";page.audioDesired="";page.audioFollow=""
                            page.runRepair("audio-route","assess","","")
                        }
                    }
                    ChatButton {
                        objectName:"audioCaseMore";visible:page.useProductionAudioCase
                        text:page.audioCaseMore ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide more options") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "More options");onClicked:page.audioCaseMore=!page.audioCaseMore
                    }
                    ChatButton {
                        objectName:"audioCaseCheck";visible:page.audioCaseMore && page.useProductionAudioCase && /^[a-f0-9]{32}$/.test(page.productionAudioCase.operation||"");text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again");enabled:!page.busy
                        onClicked:page.runRepair("audio-route","audio-case-status",page.productionAudioCase.operation,"")
                    }
                    ChatButton {
                        objectName:"audioCaseUndo";visible:page.useProductionAudioCase && page.productionAudioCase.can_restore
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Undo the change");enabled:!page.busy
                        onClicked:page.runRepair("audio-route","audio-case-restore",page.productionAudioCase.operation,"")
                    }
                    ChatButton {
                        objectName:"audioCaseClose";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Close and keep the case");enabled:!page.busy
                        visible:page.useProductionAudioCase && /^[a-f0-9]{32}$/.test(page.productionAudioCase.operation||"")
                        onClicked:page.runRepair("audio-route","audio-case-feedback",page.productionAudioCase.operation,"closed")
                    }
                }
                ColumnLayout {
                    Layout.fillWidth:true
                    visible:page.repairFamily==="audio-route" && page.repairData.phase==="choose"
                    Text {text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Application");color:"#b5ccd5"}
                    ComboBox {
                        id: routeStreamChoice
                        objectName:"audioRouteStream"
                        Layout.fillWidth:true; model:page.repairData.streams||[]
                        textRole:"label";currentIndex:-1;displayText:page.routeStream ? currentText : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Choose an application")
                        onActivated: page.routeStream=model[index].token
                    }
                    Text {text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Where do you want to hear it?");color:"#b5ccd5"}
                    ComboBox {
                        id: routeOutputChoice
                        objectName:"audioRouteDestination"
                        Layout.fillWidth:true;model:page.repairData.outputs||[]
                        textRole:"label";currentIndex:-1;displayText:page.routeDestination ? currentText : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Choose an output")
                        onActivated: page.routeDestination=model[index].token
                    }
                    ChatButton {
                        objectName:"audioRoutePrepare"
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check this route")
                        enabled:!page.busy && !!page.routeStream && !!page.routeDestination
                        onClicked:page.runRepair("audio-route","prepare","","")
                    }
                }
                ChatButton {
                    objectName: "localRepairPrepare"
                    visible: page.repairData.phase === "available" && page.repairData.can_prepare === true && !page.repairReviewing
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Prepare safe change")
                    enabled: !page.busy
                    onClicked: page.runRepair(page.repairFamily,"prepare","","")
                }
                ChatButton {
                    objectName: "localRepairReview"
                    visible: page.repairCanReview && !page.repairReviewing
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review proposal")
                    enabled: !page.busy
                    onClicked: {
                        page.repairReviewing = true
                        Qt.callLater(() => {
                            repairDeny.forceActiveFocus()
                            page.reveal(repairDeny)
                        })
                    }
                }
                Text {
                    objectName: "localRepairScope"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: text !== "" && (page.repairEvidence || page.repairReviewing)
                    text: (page.repairEvidence || page.repairReviewing) ? page.repairDetail(page.repairData) : ""
                    color: "#b5ccd5"; font.pixelSize: 12
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    visible: page.repairReviewing && page.repairCanReview
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Do you authorize only the described change?")
                    color: "#f3d6a4"; font.pixelSize: 13
                }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 6
                    visible: page.repairReviewing && page.repairCanReview
                    ChatButton {
                        id: repairDeny; objectName: "localRepairDeny"
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Do not authorize"); enabled: !page.busy
                        onClicked: page.decideRepair("deny")
                    }
                    ChatButton {
                        objectName: "localRepairApprove"
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Authorize this change"); enabled: !page.busy
                        onClicked: page.decideRepair("approve")
                    }
                }
                ChatButton {
                    objectName: "localRepairVerify"
                    visible: page.repairCanVerify
                    text: page.repairData.phase==="uncertain" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check what changed")
                    enabled: !page.busy
                    onClicked: page.runRepair(page.repairFamily,"verify",page.repairSentPlan,"")
                }
                ChatButton {
                    objectName:"audioRouteHistoryVerify"
                    visible:page.repairFamily==="audio-route" && ["historical","uncertain"].includes(page.repairData.phase) && !!page.repairPlan &&
                            (page.repairData.can_recheck===true || page.repairResult.step==="verify") && !page.repairCanVerify
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again");enabled:!page.busy
                    onClicked:page.runRepair("audio-route","verify",page.repairPlan,"")
                }
                ChatButton {
                    objectName:"audioRouteCannotHear"
                    visible:page.repairFamily==="audio-route" && page.repairData.phase==="verified" && !!page.repairPlan
                    text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I still can't hear it");enabled:!page.busy
                    onClicked:page.runRepair("audio-route","feedback",page.repairPlan,"")
                }
                ChatButton {
                    objectName: "localRepairRestore"
                    visible: page.repairCanRestore
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Prepare restoration")
                    enabled: !page.busy
                    onClicked: page.runRepair(page.repairFamily,"restore",page.repairPlan,"")
                }
                ChatButton {
                    objectName: "localRepairRecheck"
                    visible: !page.useAudioGuide && ["unavailable","no_changes","denied","stale","not_available","guide_playback","unresolved","expired","safe_wait","archived"].includes(page.repairData.phase)
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again")
                    enabled: !page.busy
                    onClicked: page.recheckRepair()
                }
                ChatButton {
                    objectName:"audioRouteConsultaIA"
                    visible:page.routeExitAvailable && page.repairData.phase!=="ia-preview" && page.repairData.phase!=="ia-consult"
                    enabled:!page.busy; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Consult AI")
                    onClicked:page.runRepair("audio-route","ia-preview",page.repairPlan,"")
                }
                ColumnLayout {
                    visible:page.repairFamily==="audio-route" && page.repairData.phase==="ia-preview"
                    Layout.fillWidth:true
                    Text {Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#b5ccd5";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local preview · provider ")+String(page.repairData.provider||"")+" · destino "+String(page.repairData.destination||"")}
                    TextArea {
                        objectName:"audioRouteIaPreview"
                        Layout.fillWidth:true;Layout.preferredHeight:172;wrapMode:TextEdit.Wrap; textFormat:TextEdit.PlainText
                        text:page.routeIaContent;color:"#dfeafa";selectByMouse:true
                        onTextChanged:if (visible && text!==page.routeIaContent) page.routeIaContent=text
                    }
                    Text {Layout.fillWidth:true;wrapMode:Text.Wrap;color:"#b5ccd5";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can edit the question. Review any edits again. No permissions or data are sent to a real provider.")}
                    Flow {
                        spacing:6;Layout.fillWidth:true;Layout.preferredHeight:implicitHeight
                        ChatButton {objectName:"routeIaReview";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review edit");enabled:!page.busy && page.routeIaContent!==page.repairData.content;onClicked:page.runRepair("audio-route","ia-edit",page.repairPlan,"")}
                        ChatButton {objectName:"routeIaSend";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Send");enabled:!page.busy && page.routeIaContent===page.repairData.content;onClicked:page.runRepair("audio-route","ia-send",page.repairPlan,"")}
                        ChatButton {objectName:"routeIaCancel";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Cancel");enabled:!page.busy;onClicked:page.runRepair("audio-route","ia-cancel",page.repairPlan,"")}
                    }
                }
                ChatButton {
                    objectName:"audioRouteClose"
                    visible:page.routeExitAvailable && page.repairData.phase!=="ia-preview"
                    enabled:!page.busy; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Close and return to the desktop")
                    onClicked:page.closeRouteCase()
                }
                ChatButton {
                    objectName: "localRepairEvidence"
                    visible: !page.useAudioGuide && !page.repairReviewing && page.repairDetail(page.repairData) !== ""
                    flat: true
                    text: page.repairEvidence ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View evidence and limitations")
                    onClicked: page.repairEvidence = !page.repairEvidence
                }
            }
            ColumnLayout {
                visible: page.updateOpen
                Layout.fillWidth: true; spacing: 8
                ChatButton {
                    id: updateBack; objectName: "localUpdateBack"
                    text: page.expert ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ") + page.expertName(page.expert).toLowerCase() :
                          page.domainInfo ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ") + page.domainInfo.title.toLowerCase() :
                          page.section === "activity" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to Activity") :
                          page.section === "state" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to status") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to procedures")
                    visible: !nativePane.engaged || !page.nativePulsoShown
                    onClicked: page.leaveUpdate()
                }
                ChatButton {
                    objectName: "localUpdateAudioEpisode"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to the Island sound episode")
                    flat: true
                    visible: !!page.updateProjection && !!page.linkedAudio &&
                             !!page.repairResults.audio && !!page.repairResults.audio.data &&
                             ["verified","uncertain"].includes(page.repairResults.audio.data.phase)
                    enabled: !page.busy
                    onClicked: page.openRepair("audio",objectName)
                }
                ChatButton {
                    objectName: "localUpdateFreshPlan"
                    Layout.fillWidth: true
                    visible: page.updateOwner === "preview" && page.hasReceipt &&
                             (["No se inició la instalación","Installation did not start"].includes(page.updateProjection.label) ||
                              page.updateProjection.resultStatus === "verified")
                    text: page.busyStep === "update-plan" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Looking for a new plan…") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check for updates again")
                    enabled: !page.busy && !page.preparingUpdate
                    Accessible.description: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check sources and keep the previous receipt; no packages are installed.")
                    onClicked: page.checkUpdate()
                }
                PacmanSessionPane {
                    id: nativePane
                    workspaceViewport: viewport
                    previewPackages: page.plannedPackages
                    reducedMotion: page.nativeReducedMotion
                    motionClock: page.nativeMotionClock
                    visitActive: page.visitActive
                    backLabel: updateBack.text.replace(/^‹ /,"")
                    onLeaveUpdateRequested: page.leaveUpdate()
                    onReviewIncidenceRequested: caseReference => page.reviewNativeIncidence(caseReference)
                    onRevealActivityRow: Qt.callLater(function () {
                        const row=nativePane.activityViewport
                        const flick=viewport.contentItem
                        const bottom=row.mapToItem(flick.contentItem,0,row.height).y
                        if (bottom > flick.contentY+viewport.availableHeight)
                            flick.contentY=Math.min(Math.max(0,flick.contentHeight-viewport.availableHeight),
                                bottom-viewport.availableHeight)
                    })
                    preview: page.planIsComplete && page.updateData.phase==="prepared" ? page.plannedPackages.length : -1
                    consulting: page.busyStep==="update-plan" && page.busy
                    blocked: page.busy || page.preparingUpdate || page.confirmingUpdate
                    visible: page.updateOwner === "native" || page.updateOwner === "preview"
                    Layout.fillWidth: true
                    onStartingNative: { page.clearReceipt(); page.clearNativePreview() }
                    onRevealNativeSession: page.enterUpdate()
                }
                UpdateProgressDetail {
                    Layout.fillWidth: true
                    visible: page.updateOwner === "batch" || page.updateOwner === "receipt"
                    allowRecheck: page.fromActivity && page.updateOwner === "receipt"
                    evidence: page.updateProjection || ({stage:"idle"})
                    approvalInFlight: page.updateApprovalInFlight
                    approvalUnconfirmed: page.updateApprovalUnconfirmed
                    onAuthorizeLabUpdate: page.authorizeLabUpdate()
                }
                ColumnLayout {
                    visible: page.updateOwner === "preview" && !page.updateProjection
                    Layout.fillWidth: true; spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates")
                    color: "#e1f6f8"; font.pixelSize: 19; font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Text {
                    objectName: "localUpdateCheckScope"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind checks configured repositories with temporary indexes. The check does not install packages.")
                    color: "#b5ccd5"; font.pixelSize: 12
                }
                StageLine {
                    objectName:"localWorkflowStage"
                    text:page.workflowLabel; decision:page.confirmingUpdate
                }
                Text {
                    Layout.fillWidth: true
                    text: page.updatePreparationMessage
                    visible: !!text && page.updateData.phase === "compatible" && page.updateData.execution_route !== "native_pacman"
                    wrapMode: Text.Wrap
                    color: "#b5ccd5"; font.pixelSize: 13
                    textFormat: Text.PlainText
                    Accessible.role: Accessible.StaticText
                }
                ChatButton {
                    objectName: "localUpdateEvaluate"
                    Layout.fillWidth: true
                    visible: !page.confirmingUpdate && !page.verifyAvailable && !page.planReady &&
                             page.updateData.phase !== "verified"
                    text: page.busyStep === "update-plan" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking…") :
                          page.updateResult.answer ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check for updates")
                    enabled: !page.busy && !page.confirmingUpdate && !page.preparingUpdate
                    onClicked: page.checkUpdate()
                }
                ChatButton {
                    objectName: "localUpdateCached"
                    Layout.fillWidth: true
                    visible: !page.confirmingUpdate && !page.verifyAvailable && !page.planReady
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View saved Vigía report")
                    enabled: !page.busy && !page.confirmingUpdate
                    onClicked: page.begin("update-review")
                }
                Text {
                    objectName: "localUpdateAssessment"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: text !== ""
                    text: page.busy ? (page.busyStep === "update-execute" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The system manages authorization and the plan. The effect is not yet verified.") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Reviewing evidence…")) :
                          page.updateData.phase === "blocked" ? String(page.updateResult.answer || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This combination cannot be applied. Nothing was installed.")).slice(0, 350) :
                          String(page.updateResult.answer || "")
                    color: "#e1f6f8"; font.pixelSize: 14
                }
                Repeater {
                    model: Object.keys(page.updateData.repositories || ({}))
                    delegate: Text {
                        required property string modelData
                        readonly property var source: page.updateData.repositories[modelData]
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: "#b5ccd5"
                        readonly property string originLabel: ({
                            "remoto configurado":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Configured remote"),
                            "local":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local"),
                            "local y remoto configurado":KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local and configured remote")
                        })[String(source.source || "")] || String(source.source || "")
                        text: (modelData === "capsule" ? "AurviOS" : modelData) + " · " + originLabel + " · " +
                            (source.state === "checked" ? (source.count + " " + (Number(source.count) === 1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "new version") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "new versions"))) :
                             KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unverified source: ") + String(source.reason || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no verified response")))
                    }
                }
                Repeater {
                    model: (page.updateData.resolution || []).slice(0, 40)
                    delegate: Text {
                        required property var modelData
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        color: "#d4e9f5"
                        text: modelData.name + " · " + (modelData.before || "nuevo") + " → " + modelData.after +
                            " · " + (modelData.download_bytes / 1048576).toFixed(2) + " MiB"
                    }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    color: "#b5ccd5"
                    visible: (page.updateData.local_newer || []).length > 0
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Newer local versions are retained: ") +
                          (page.updateData.local_newer || []).map(row => row.name).join(", ")
                }
                Text {
                    objectName: "localUpdateBlockers"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: text !== ""
                    text: !page.confirmingUpdate && page.updateDetail ? page.lines(page.updateData.blockers) : ""
                    color: "#f3d6a4"; font.pixelSize: 13
                }
                Text {
                    objectName: "localUpdateAlternatives"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: text !== ""
                    text: !page.confirmingUpdate && page.updateDetail ? page.lines(page.updateData.alternatives) : ""
                    color: "#c3dce5"; font.pixelSize: 13
                }
                ChatButton {
                    id: blockerDetails; objectName: "localUpdateWhy"
                    visible: !page.confirmingUpdate && (page.lines(page.updateData.blockers) !== "" || page.lines(page.updateData.alternatives) !== "")
                    text: page.updateDetail ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide detail") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Understand the result")
                    checkable: false
                    Accessible.description: page.updateDetail ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Detail visible") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Show evidence and alternatives")
                    onClicked: {
                        page.updateDetail = !page.updateDetail
                        Qt.callLater(() => page.reveal(blockerDetails))
                    }
                }
                ChatButton {
                    objectName: "localUpdateDetail"
                    visible: page.packageDetails !== "" && !page.confirmingUpdate
                    text: page.showUpdateEvidence ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide changes") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View plan changes")
                    onClicked: page.showUpdateEvidence = !page.showUpdateEvidence
                }
                Text {
                    objectName: "localUpdatePackages"
                    Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
                    visible: (page.showUpdateEvidence || page.confirmingUpdate) && text !== ""
                    text: page.packageDetails
                    color: "#c3dce5"; font.pixelSize: 13
                }
                ChatButton {
                    objectName: "localUpdateReview"
                    visible: page.planReady && !page.confirmingUpdate
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review and authorize")
                    enabled: !page.busy
                    onClicked: {
                        page.confirmingUpdate = true
                        Qt.callLater(() => {
                            denyUpdate.forceActiveFocus()
                            page.reveal(denyUpdate)
                        })
                    }
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    visible: page.confirmingUpdate && page.planReady
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Do you authorize exactly the changes in this plan? If the plan becomes invalid, Aurvi Mind must stop.")
                    color: "#f3d6a4"; font.pixelSize: 13
                }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 7
                    visible: page.confirmingUpdate && page.planReady
                    ChatButton {
                        id: denyUpdate; objectName: "localUpdateDeny"
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Do not authorize"); enabled: !page.busy
                        onActiveFocusChanged: if (activeFocus) page.reveal(denyUpdate)
                        onClicked: page.commitUpdate("deny")
                    }
                    ChatButton {
                        id: approveUpdate; objectName: "localUpdateApprove"
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Install updates"); enabled: !page.busy
                        Accessible.name: text
                        onActiveFocusChanged: if (activeFocus) page.reveal(approveUpdate)
                        onClicked: page.commitUpdate("approve")
                    }
                }
                ChatButton {
                    objectName: "localUpdateVerify"
                    visible: page.verifyAvailable && page.updateData.phase !== "verified"
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check what was applied")
                    enabled: !page.busy
                    onClicked: page.updateAction("update-verify", {plan_id:page.sentPlan})
                }
                ChatButton {
                    objectName: "localUpdateRecovery"
                    visible: page.verifyAvailable && ["uncertain","unknown","failed"].includes(page.updateData.phase)
                    text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View recovery options")
                    enabled: !page.busy
                    onClicked: page.updateAction("update-recover", {plan_id:page.sentPlan})
                }
                }
            }
            ColumnLayout {
                visible: !!page.current
                Layout.fillWidth: true; spacing: 8
                ChatButton {
                    id: previously; objectName: "localBack"
                    text: page.detailFromUpdate ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to full update") :
                          page.domainInfo ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to ") + page.domainInfo.title.toLowerCase() : page.detailReturn === "state" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to status") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back to procedures")
                    onClicked: {
                        const query = page.selected
                        page.selected = ""
                        page.section = page.detailReturn
                        if (page.detailFromUpdate) {
                            page.detailFromUpdate = false
                            page.enterUpdate()
                            return
                        }
                        Qt.callLater(() => {
                            const item = page.childForQuery(query)
                            if (query==="update-review" && page.atHome && homeUpdateShortcut.visible) homeUpdateShortcut.focusPrimary()
                            else if (item) item.forceActiveFocus()
                            else page.focusStart()
                        })
                    }
                }
                Text {
                    text: page.current ? page.current.name : ""
                    color: "#e1f6f8"; font.pixelSize: 18; font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.current ? page.current.scope : ""
                    visible: !page.readingStoredUpdates
                    color: "#b5ccd5"; font.pixelSize: 13
                }
                Text {
                    objectName:"localUpdateScope"
                    Layout.fillWidth:true; wrapMode:Text.Wrap
                    visible:page.readingStoredUpdates
                    text: page.cachedCount > 0 ? page.countUpdates(page.cachedCount) :
                         page.cachedCount === 0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No updates in the report") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The report does not confirm the batch size")
                    color:"#e1f6f8"; font.pixelSize:16; font.weight:Font.DemiBold
                    Accessible.role:Accessible.Heading
                }
                Text {
                    objectName: "localReading"
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    text: !page.current || page.selected === "integrity" ? "" :
                          page.busy ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Reviewing local evidence…") :
                          String(page.result || "").split("\n")[0]
                    visible: text !== ""
                    color: "#d9edf7"; font.pixelSize: 14
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    text: page.current ? (page.readingStoredUpdates ?
                          KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This is a saved inventory, not a new search. It does not confirm whether these versions can be installed together.") :
                          page.current.guide) : ""
                    color: "#c3dce5"; font.pixelSize: 13
                }
                Repeater {
                    model:page.selected==="services-failed" && !page.busy ? page.failedServices : []
                    delegate:ChatButton {
                        required property var modelData
                        Layout.fillWidth:true
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Diagnose ")+modelData.unit+" · "+(modelData.scope==="system"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "system"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "session"))
                        onClicked:page.openObservedService(modelData)
                    }
                }
                ChatButton {
                    id: detailsExpanded; objectName: "localShowEvidence"
                    visible: page.selected !== "integrity" && !page.busy && page.result.includes("\n")
                    checkable: true
                    text: page.readingStoredUpdates ? (checked ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide versions") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View packages and versions")) :
                          (checked ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide evidence details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View evidence"))
                }
                Text {
                    Layout.fillWidth: true; wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                    visible: detailsExpanded.visible && detailsExpanded.checked
                    text: String(page.result || "").split("\n").slice(1).join("\n")
                    color: "#d9edf7"; font.pixelSize: 13
                }
                ColumnLayout {
                    Layout.fillWidth:true
                    visible:page.readingStoredUpdates && !page.detailFromUpdate
                    spacing:5
                    StageLine { text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Next check") }
                    Text {
                        Layout.fillWidth:true; wrapMode:Text.Wrap
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Reviewing dependencies helps determine whether to apply the batch or leave it pending.")
                        color:"#c3dce5"; font.pixelSize:13
                    }
                    ChatButton {
                        objectName:"localStoredUpdateCompatibility"
                        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check for updates"); enabled:!page.busy
                        onClicked: page.checkUpdatesFromOverview()
                    }
                }
                Flow {
                    Layout.fillWidth: true; Layout.preferredHeight: implicitHeight; spacing: 6
                    ChatButton {
                        visible: !!page.relatedFinding
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate related finding")
                        enabled: !page.busy
                        onClicked: if (page.relatedFinding) page.openFinding(page.relatedFinding)
                    }
                    ChatButton {
                        objectName: "localAlternative"
                        visible: page.current && !!page.current.next
                        text: visible ? page.current.link : ""
                        enabled: !page.busy
                        onClicked: page.begin(page.current.next)
                    }
                    ChatButton {
                        visible: page.current && !!page.current.other
                        text: visible ? page.current.otherLink : ""
                        enabled: !page.busy
                        onClicked: page.begin(page.current.other)
                    }
                    ChatButton {
                        objectName: "localRepeat"
                        visible: page.selected !== "integrity" && !page.readingStoredUpdates
                        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check once more"); enabled: !page.busy
                        onClicked: page.inspect(page.selected)
                    }
                }
            }
        }
    }

    ColumnLayout {
        id:navigation
        anchors.bottom:parent.bottom; anchors.left:parent.left; anchors.right:parent.right
        spacing:1
        Button {
            id:advancedModeLink;objectName:"localAdvancedModeLink"
            visible:page.atHome;Layout.fillWidth:true;Layout.minimumWidth:0
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "For advanced features, use LLM mode.")
            implicitHeight:contentItem.implicitHeight+10
            enabled:!page.busy && !page.confirmingUpdate && !page.repairReviewing
            activeFocusOnTab:true;Accessible.description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Open the AI mode selector or settings. This does not start a request.")
            background:Rectangle {radius:4;color:advancedModeLink.hovered || advancedModeLink.visualFocus ? "#202432" : "transparent"}
            contentItem:Text {
                text:advancedModeLink.text;textFormat:Text.PlainText;wrapMode:Text.Wrap
                horizontalAlignment:Text.AlignHCenter;color:"#a6cdd8";font.pixelSize:12
                font.underline:advancedModeLink.hovered || advancedModeLink.visualFocus
            }
            onClicked:page.requestAdvancedMode()
        }
        Rectangle { Layout.fillWidth:true; implicitHeight:1; color:"#393942" }
        RowLayout {
            Layout.fillWidth:true; spacing:0
            NavLink {
                id:stateTab; objectName:"localStateTab"
                text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Home"); glyph:"go-home"; selected:page.section === "state"
                onClicked:page.switchSection("state")
            }
            NavLink {
                id:exploreButton; objectName:"localProceduresTab"
                text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Explore"); glyph:"compass"; selected:page.section === "procedures"
                onClicked:page.switchSection("procedures")
            }
            NavLink {
                id:activityTab; objectName:"localActivityTab"
                text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Activity"); glyph:"view-history"; selected:page.section === "activity"
                onClicked:page.switchSection("activity")
            }
        }
    }

    readonly property bool auroraMotionEnabled: page.visible && page.visitActive && !page.nativeReducedMotion
    component NavLink: Button {
        id:nav
        property string glyph
        property bool selected:false
        Layout.fillWidth:true; Layout.minimumWidth:0
        implicitHeight:39
        activeFocusOnTab:true
        enabled:!page.busy && !page.confirmingUpdate && !page.repairReviewing
        Accessible.description:selected ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Current section") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Change section")
        background:Rectangle {
            color:!nav.enabled?"transparent":nav.down?"#29414c":nav.hovered || nav.visualFocus ? "#202432" : "transparent"
            scale:nav.down && page.auroraMotionEnabled?0.985:1
            Behavior on color { enabled:page.auroraMotionEnabled && nav.visible; ColorAnimation {duration:nav.down?AuroraMotion.pressMs:AuroraMotion.hoverMs} }
            Behavior on scale { enabled:page.auroraMotionEnabled && nav.visible; NumberAnimation {duration:AuroraMotion.pressMs;easing.type:Easing.OutCubic} }
            Rectangle {
                anchors.horizontalCenter:parent.horizontalCenter; anchors.bottom:parent.bottom
                width:Math.min(33,parent.width/2); height:2; radius:1
                color:"#91dbe4"
                opacity:nav.selected || nav.visualFocus ? 1 : 0
                Behavior on opacity { enabled:page.auroraMotionEnabled && nav.visible; NumberAnimation {duration:AuroraMotion.stateMs;easing.type:Easing.OutCubic} }
            }
        }
        contentItem:RowLayout {
            spacing:5
            Item { Layout.fillWidth:true }
            Kirigami.Icon { source:nav.glyph; color:nav.selected ? "#b6f2f7" : "#a6c5d0"; Layout.preferredWidth:15; Layout.preferredHeight:15 }
            Text { text:nav.text; color:nav.selected ? "#eefbfc" : "#b5ced7"; font.pixelSize:12; font.bold:nav.selected }
            Item { Layout.fillWidth:true }
        }
    }

    component ExploreCard: Button {
        id: tile
        property string glyph
        property string title
        property string caption
        property string emphasis:""
        // HUD glass (HudPanel) and severity colors already used by PulseCore.
        property color tint:"#4dd9ff"
        readonly property color accent: emphasis === "critical" ? "#ff5a5a" :
                                        emphasis === "review" ? "#ffb02e" : tint
        readonly property color readingAccent: emphasis === "critical" ? "#ff939f" :
                                               emphasis === "review" ? "#ffcf6e" : tint
        function glaze(base, amount) {
            return Qt.tint(base, Qt.rgba(accent.r, accent.g, accent.b, amount))
        }
        readonly property string marker: emphasis === "critical" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Attention") :
                                         emphasis === "review" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "To review") : ""
        text:title
        Accessible.name:title
        Accessible.description:marker ? marker + ". " + caption : caption
        activeFocusOnTab:true
        onActiveFocusChanged: if (activeFocus) page.reveal(tile)
        Layout.fillWidth:true
        Layout.fillHeight:true
        Layout.minimumWidth:0
        Layout.preferredWidth:1
        implicitHeight:Math.max(88, contentItem.implicitHeight+24)
        leftPadding:15; rightPadding:15; topPadding:12; bottomPadding:12
        background:Rectangle {
            id:tileFrame
            radius:17
            scale:tile.down && page.auroraMotionEnabled?0.985:1
            Behavior on scale {enabled:page.auroraMotionEnabled && tile.visible; NumberAnimation {duration:AuroraMotion.pressMs;easing.type:Easing.OutCubic} }
            // Preserve the exact glass interior even while hovering or pressing.
            color:"#171923"
            readonly property bool semanticRim: tile.visualFocus || !!tile.marker
            readonly property bool spectralRim: hoverRim.visible
            readonly property bool glassRim: !semanticRim
            ReferenceVigiaGlass {
                anchors.fill:parent
                corner:parent.radius
                tint:tile.accent
                visible:tileFrame.glassRim
            }
            OrbeRim {
                        interactionStyle:page.interactionStyle
                id:hoverRim
                anchors.fill:parent;corner:parent.radius
                active:tile.enabled&&(tile.hovered||tile.down)
                suppressed:tileFrame.semanticRim
                motionAllowed:page.auroraMotionEnabled
                pressed:tile.down
            }
            border.width:semanticRim ? 2 : 0
            border.color:tile.visualFocus ? "#bff6ff" : tile.marker ? tile.accent : "transparent"
        }
        contentItem:ColumnLayout {
            spacing:4
            RowLayout {
                Layout.fillWidth:true
                Shape {
                    Layout.preferredWidth:20; Layout.preferredHeight:20
                    ShapePath {
                        strokeColor:tile.accent; fillColor:"transparent"; strokeWidth:1.55
                        capStyle:ShapePath.RoundCap; joinStyle:ShapePath.RoundJoin
                        PathSvg {
                            path: ({
                                "speedometer":"M 2 15 A 8 8 0 0 1 18 15 M 10 14 L 14 10",
                                "memory":"M 2 5 H 18 V 14 H 2 Z M 5 8 V 11 M 10 8 V 11 M 15 8 V 11 M 5 14 V 17 M 10 14 V 17 M 15 14 V 17",
                                "drive-harddisk":"M 3 6 C 3 2 17 2 17 6 C 17 10 3 10 3 6 V 14 C 3 18 17 18 17 14 V 6 M 3 10 C 3 14 17 14 17 10",
                                "services":"M 4 17 V 3 H 16 L 12 7 L 16 11 H 4",
                                "audio-volume-high":"M 2 7 H 5 L 10 3 V 17 L 5 13 H 2 Z M 13 6 Q 17 10 13 14 M 16 3 Q 22 10 16 17",
                                "preferences-system-bluetooth":"M 10 2 V 18 L 16 13 L 4 5 M 10 2 L 16 7 L 4 15",
                                "network-wired":"M 2 7 Q 10 0 18 7 M 5 10 Q 10 5 15 10 M 8 13 Q 10 11 12 13 M 10 16 H 10.1",
                                "security-high":"M 10 2 L 17 5 V 10 Q 17 15 10 18 Q 3 15 3 10 V 5 Z",
                                "system-software-update":"M 17 10 A 7 7 0 1 1 15 5 L 17 7 M 17 3 V 7 H 13",
                                "go-next":"M 3 10 H 16 M 11 5 L 16 10 L 11 15"
                            })[tile.glyph] || ""
                        }
                    }
                }
                Text {
                    Layout.fillWidth:true;Layout.minimumWidth:0
                    text:tile.title;color:"#e3f7fa";textFormat:Text.PlainText
                    wrapMode:Text.Wrap;font.pixelSize:16;font.weight:Font.DemiBold
                }
                Text { text:tile.marker || "›"; color:tile.readingAccent; font.pixelSize:12; font.weight:Font.DemiBold }
            }
            Text {
                Layout.fillWidth:true
                text:tile.caption; color:tile.marker ? tile.readingAccent : "#b5ccd5"
                textFormat:Text.PlainText; wrapMode:Text.Wrap; font.pixelSize:14
            }
            Item { Layout.fillHeight:true }
        }
    }

    component KnowledgeLink: Button {
        id:line
        property string glyph
        property string title
        property string caption
        property string note:""
        property bool compactLine:false
        property bool auroraConsultation:false
        property bool homeRimOnly:false
        text:title
        Accessible.name:title
        Accessible.description:caption + (note ? ". " + note : "")
        activeFocusOnTab:true
        Layout.fillWidth:true; Layout.minimumWidth:0
        implicitHeight:body.implicitHeight+(line.auroraConsultation?22:7)
        leftPadding:line.auroraConsultation?12:6; rightPadding:line.auroraConsultation?12:6; topPadding:line.auroraConsultation?11:3; bottomPadding:line.auroraConsultation?11:3
        onActiveFocusChanged: if (activeFocus) page.reveal(line)
        background:Rectangle {
            radius:8; color:line.homeRimOnly?"transparent":line.down?"#29414c":line.hovered || line.visualFocus ? "#202432" : "transparent"
            scale:line.down && page.auroraMotionEnabled?0.99:1
            Behavior on color { enabled:page.auroraMotionEnabled && line.visible; ColorAnimation {duration:line.down?AuroraMotion.pressMs:AuroraMotion.hoverMs} }
            Behavior on scale { enabled:page.auroraMotionEnabled && line.visible; NumberAnimation {duration:AuroraMotion.pressMs;easing.type:Easing.OutCubic} }
            border.width:line.homeRimOnly?(line.visualFocus?1:0):(line.auroraConsultation && (line.hovered || line.visualFocus)?1:0)
            border.color:"#85d8e2"
            Rectangle { anchors.bottom:parent.bottom; width:parent.width; height:1; color:"#30343d" }
            OrbeRim {
                        interactionStyle:page.interactionStyle
                anchors.fill:parent;corner:parent.radius
                active:line.homeRimOnly&&line.enabled&&(line.hovered||line.down)
                suppressed:line.visualFocus
                motionAllowed:page.auroraMotionEnabled;pressed:line.down
            }
        }
        contentItem:RowLayout {
            id:body; spacing:8
            Kirigami.Icon { source:line.glyph; color:"#9fdbe2"; Layout.preferredWidth:17; Layout.preferredHeight:17; Layout.rightMargin:2 }
            ColumnLayout {
                Layout.fillWidth:true; spacing:1
                Text { Layout.fillWidth:true; text:line.title; textFormat:Text.PlainText; wrapMode:Text.Wrap
                       color:"#e0f1f4"; font.pixelSize:line.auroraConsultation?16:13; font.weight:Font.DemiBold }
                Text { Layout.fillWidth:true; text:line.caption; textFormat:Text.PlainText
                       wrapMode:line.compactLine ? Text.NoWrap : Text.Wrap
                       elide:line.compactLine ? Text.ElideRight : Text.ElideNone
                       color:"#aac7d0"; font.pixelSize:line.auroraConsultation?14:12 }
                Text {
                    visible:!page.readingWide && line.note !== ""
                    Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
                    text:line.note; color:"#99b9c4"; font.pixelSize:11
                }
            }
            Text {
                visible:page.readingWide && line.note !== ""
                Layout.preferredWidth:Math.min(280,page.width*0.36)
                Layout.minimumWidth:80
                wrapMode:Text.Wrap; textFormat:Text.PlainText
                text:line.note; color:"#aac7d0"; font.pixelSize:12
            }
            Text { text:"›"; color:"#abcbd5"; font.pixelSize:15 }
        }
    }
    component StageLine: Text {
        property bool decision:false
        Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
        color:decision ? "#f4d399" : "#abdce3"; font.pixelSize:12; font.weight:Font.DemiBold
        Accessible.role:Accessible.Heading
    }

    component SectionButton: ChatButton {
        property bool chosen: false
        Accessible.description: chosen ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Current section") : ""
        font.bold: chosen
        background: Rectangle {
            radius: 7
            color: parent.chosen ? "#213d51" : parent.hovered ? "#1c364a" : "#152836"
            border.color: parent.visualFocus ? "#67d9ec" : parent.chosen ? "#508ba1" : "#35576b"
        }
    }

    component FindingCard: Rectangle {
        id: card
        required property var entry
        required property int position
        property bool priority: false
        Layout.fillWidth: true
        Layout.preferredHeight: contents.implicitHeight + 16
        color: priority ? (entry.severity === "critical" ? "#291b24" : "#23221e") : "#171923"
        border.color: priority ? (entry.severity === "critical" ? "#aa6776" : "#80653e") : "#424959"
        radius: 8
        RowLayout {
            id: contents
            anchors.fill: parent; anchors.margins: 8
            spacing: 8
            ColumnLayout {
                Layout.fillWidth: true; spacing: 3
                Text {
                    Layout.fillWidth: true; text: page.label(card.entry)
                    color: card.priority ? "#f3d6a4" : "#b5ccd5"; font.pixelSize: 12
                }
                Text {
                    Layout.fillWidth: true
                    text: String(card.entry.message || card.entry.id)
                    wrapMode: Text.Wrap; textFormat: Text.PlainText
                    color: "#e2edf7"; font.pixelSize: 13
                }
            }
            ChatButton {
                objectName: "localFinding" + card.position
                text: card.entry.status === "ok" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View recovery") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Investigate")
                Accessible.name: text + " · " + String(card.entry.message || card.entry.id)
                enabled: !page.busy
                onClicked: page.openFinding(card.entry)
            }
        }
    }

    function reveal(item) {
        const flick = viewport.contentItem
        if (!flick || !item.visible) return
        const y = item.mapToItem(workspaceBody,0,0).y
        if (y < flick.contentY) flick.contentY = y
        else if (y + item.height > flick.contentY + flick.height)
            flick.contentY = Math.min(Math.max(0, workspaceBody.implicitHeight - flick.height),
                                      y + item.height - flick.height + 6)
    }

    function childForQuery(query) {
        return childNamed(page,"localTopic-" + query)
    }

    function childNamed(item, name) {
        if (item.objectName === name && item.visible) return item
        for (const child of item.children || []) {
            const result = childNamed(child,name)
            if (result) return result
        }
        return null
    }
}
