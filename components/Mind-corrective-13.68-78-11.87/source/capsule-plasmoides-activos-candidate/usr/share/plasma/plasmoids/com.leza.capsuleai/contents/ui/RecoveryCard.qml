import org.kde.ki18n
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// Generic UI projection: the packaged local catalog alone decides what can be
// prepared or executed. No unit name is translated to a command here.
ColumnLayout {
    id: card
    property var finding: null
    property bool opened: false
    property bool proposalCurrent: true
    property int readBudgetMs: 20000
    property int decisionBudgetMs: 70000
    readonly property string findingKey: keyFor(finding)
    property string shownKey: ""
    property var assessment: null
    property string answer: ""
    property string uiPhase: "idle"
    property var pending: null
    property var decided: ({})
    property int serial: 0
    property bool detailsOpen: false
    property bool previewOpen: false
    property bool guideOpen: false
    readonly property bool busy: !!pending
    readonly property bool catalogued: !!finding && validTarget(finding.target)
    readonly property bool current: !!findingKey && shownKey === findingKey
    readonly property var model: current ? assessment : null
    readonly property string phase: current ? uiPhase : "idle"
    readonly property bool planKnown: !!model && /^[a-f0-9]{64}$/.test(String(model.plan_id || ""))
    readonly property bool planBound: planKnown && model.scope === "system-catalog" &&
            /^[a-f0-9]{64}$/.test(String(model.episode || "")) && /^[a-f0-9]{64}$/.test(String(model.episode_revision || ""))
    readonly property bool canPrepare: opened && proposalCurrent && !(finding || {}).historicalOnly && current && !busy && phase === "available" && !!model && model.can_prepare === true
    readonly property bool canDecide: opened && proposalCurrent && !(finding || {}).historicalOnly && current && !busy && phase === "prepared" && planBound &&
                                      model.can_execute === true && !decided[model.plan_id]
    readonly property bool canRecheck: opened && !!findingKey && !busy
    visible: opened && !!findingKey
    Layout.fillWidth: true
    spacing: 8
    signal requested(string requestId, var payload)
    signal discardRead(string requestId)
    signal recheckDiagnosis()
    function validTarget(value) { return typeof value === "string" && /^[a-z][a-z0-9_-]{0,63}$/.test(value) }
    function keyFor(value) {
        if (!value || typeof value.incident !== "string" || !value.incident || value.incident.length>80) return ""
        if (value.directObservation===true && value.incident==="services:system" && value.scope==="system" &&
                /^[a-f0-9]{32}$/.test(value.invocation||"") && Number.isFinite(value.checked_at) &&
                typeof value.unit==="string" && /^[A-Za-z0-9_:.@\-]{1,185}$/.test(value.unit) && !value.unit.startsWith("-"))
            return JSON.stringify([value.caseId ? "mind-case" : "stability", String(value.caseId||""),
                String(value.anchorId||""),value.unit,value.invocation,value.checked_at,String(value.target||"")])
        const technical=value.incident==="services:system" && value.scope==="system" &&
            /^[a-f0-9]{64}$/.test(value.subjectEpisode||"") && /^[a-f0-9]{32}$/.test(value.invocation||"") &&
            typeof value.unit==="string" && /^[A-Za-z0-9_:.@\-]{1,185}$/.test(value.unit) && !value.unit.startsWith("-")
        if (technical) return JSON.stringify([value.incident,value.subjectEpisode,value.invocation,value.unit,String(value.target||""),value.historicalOnly===true])
        const bound=typeof value.episode==="string" && /^vigia:[a-z_:]+:[0-9]{1,12}$/.test(value.episode) &&
                    typeof value.revision==="string" && /^vigia-transition:[0-9]+$/.test(value.revision)
        if (!bound) {
            // Without episode identity, only the non-authorizing guide may exist.
            return !validTarget(value.target) && Number.isFinite(value.checked_at) ?
                JSON.stringify([value.incident,value.checked_at,String(value.unit||"")]) : ""
        }
        return JSON.stringify([value.incident, value.episode, value.revision, String(value.unit || ""), String(value.target || ""),value.historicalOnly===true])
    }
    function clearView(key) {
        shownKey=key; assessment=null; answer=""; uiPhase="idle"
        detailsOpen=false; previewOpen=false; guideOpen=false
    }
    function sync() {
        if (!opened || !findingKey) return
        if (pending) {
            if (pending.key === findingKey || pending.step === "decide") return
            const old=pending
            deadline.stop(); pending=null; discardRead(old.id)
        }
        if (shownKey !== findingKey) clearView(findingKey)
        if (!validTarget(finding.target)) { uiPhase="uncatalogued"; return }
        begin("assess")
    }
    onOpenedChanged: if (opened) sync()
    onFindingKeyChanged: if (opened) sync()
    function begin(step, decision) {
        if (!opened || !findingKey || !finding || !validTarget(finding.target) || pending) return false
        if (shownKey !== findingKey) clearView(findingKey)
        if (step === "prepare" && !canPrepare) return false
        if (step === "verify" && !planKnown) return false
        if (step === "decide") {
            if (!canDecide || !["approve","deny"].includes(decision)) return false
            if (!Number.isFinite(model.expires_at) || model.expires_at <= Date.now()/1000) {
                uiPhase="expired"; answer=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The proposal expired. You can check again without changing anything."); return false
            }
            // Lock before dispatch, including transport failure. Only the
            // backend can reconcile a lost receipt; never resend this decision.
            const seen=Object.assign({},decided)
            seen[model.plan_id]=true
            const ids=Object.keys(seen); if (ids.length>32) delete seen[ids[0]]
            decided=seen
        }
        if (!["assess","prepare","verify","decide"].includes(step)) return false
        const payload={family:"service",step:step,target:finding.target}
        if (finding.scope==="system" && /^[a-f0-9]{32}$/.test(finding.invocation||""))
            payload.observation={scope:"system",unit:finding.unit,invocation:finding.invocation}
        if (step === "verify" || step === "decide") payload.plan_id=model.plan_id
        if (step === "decide") payload.decision=decision
        serial++
        const id="recovery-"+Date.now().toString(36)+"-"+serial+"-"+Math.random().toString(36).slice(2,10)
        pending={id:id,key:findingKey,target:finding.target,step:step}
        answer=""; previewOpen=false
        deadline.interval=step === "decide" ? decisionBudgetMs : readBudgetMs
        deadline.restart()
        requested(id,payload)
        return true
    }
    function recheck() {
        if (!canRecheck) return
        if (!catalogued || (finding && finding.directObservation===true && !planKnown)) { recheckDiagnosis(); return }
        const verify=planKnown && ["running","uncertain","verified","persisting"].includes(phase)
        begin(verify ? "verify" : "assess")
    }
    function textBound(value,n) { return typeof value === "string" ? value.slice(0,n) : "" }
    function reasonLabel(value) {
        const reason=textBound(value,1800)
        if (reason==="ready") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Preliminary checks passed.")
        // Most reasons are machine codes. Their localized explanation
        // already appears in the answer; do not expose the bare token.
        if (/^[a-z0-9_]+$/.test(reason)) return ""
        return reason
    }
    function planChanges() {
        if (!model || !Array.isArray(model.changes)) return ""
        return model.changes.slice(0,12).filter(row=>row && row.length===3)
            .map(row=>textBound(row[0],180)+": "+textBound(row[1],240)+" → "+textBound(row[2],240)).join("\n")
    }
    function complete(id, result) {
        if (!pending || pending.id !== id) return false
        const op=pending
        deadline.stop(); pending=null
        // Compare request AND selected revision. Never project a late result
        // onto another episode or accidentally offer its authorization.
        if (op.key !== findingKey) {
            if (opened) sync()
            return false
        }
        const data=result && result.data
        if (!result || result.request_id !== id || result.action !== "system.local.repair" || !data ||
                data.family !== "service" || data.target !== op.target ||
                !["available","prepared","no_changes","unavailable","stale","expired","denied","permission_required","running","uncertain","verified","persisting"].includes(data.phase)) {
            uiPhase=op.step === "decide" ? "uncertain" : "unavailable"
            answer=op.step === "decide" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The result of the decision could not be confirmed. Checking again will not repeat the attempt.") :
                                      KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is no valid diagnostic response. You can check again without changing the system.")
            return false
        }
        // The executor alone attributes a verified effect. A phase label or
        // successful CLI return is insufficient when evidence is missing.
        assessment=data
        uiPhase=data.phase === "verified" && (data.effect_verified !== true || !textBound(data.function_scope,600) ||
            !/^[a-f0-9]{64}$/.test(String(data.plan_id||"")) || !/^[a-f0-9]{64}$/.test(String(data.episode||"")) ||
            !/^[a-f0-9]{64}$/.test(String(data.episode_revision||""))) ? "uncertain" : data.phase
        answer=textBound(result.answer,2400)
        if (finding.historicalOnly === true && data.phase !== "verified") {
            // The old invocation may correspond to a different event. Report
            // only the passive fact that no verified recovery was established.
            uiPhase="unavailable"
            answer=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A latest verified recovery for this unit is not established. You can check again; intervention requires current technical evidence.")
        }
        if (uiPhase === "uncertain" && data.phase === "verified")
            answer=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The response does not establish the effect of the intervention. It will not be repeated automatically.")
        return true
    }
    function expirePending() {
        if (!pending) return
        const op=pending
        deadline.stop(); pending=null
        // Disconnect only a read. A decision may already have been consumed;
        // its helper is allowed to settle, without a second dispatch.
        if (op.step !== "decide") discardRead(op.id)
        if (op.key !== findingKey) { if(opened) sync(); return }
        uiPhase=op.step === "decide" ? "uncertain" : "unavailable"
        answer=op.step === "decide" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The response timed out. The operation may have started. It will not be repeated; check again.") :
                                      KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The check timed out. There is insufficient evidence to conclude; no intervention was requested.")
    }
    Timer { id: deadline; repeat: false; interval: card.readBudgetMs; onTriggered: card.expirePending() }
    function heading() {
        if (busy) return pending.key !== findingKey ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Another check is finishing") :
                         pending.step === "decide" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Decision in progress") :
                         pending.step === "prepare" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Preparing a local proposal") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking status and evidence")
        if (phase === "verified") return finding && finding.historicalOnly === true ?
            KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Latest recorded recovery of this unit") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Recovery result verified")
        if (phase === "no_changes") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No intervention proposed")
        if (phase === "prepared") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local intervention proposal")
        if (phase === "available") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A local check is available")
        if (phase === "uncertain" || phase === "running") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result not confirmed")
        if (phase === "persisting") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The issue persists or has recurred")
        if (phase === "denied") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The intervention was not authorized")
        if (phase === "stale" || phase === "expired") return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The proposal is no longer current")
        return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Limit of local recovery")
    }
    // The export preview deliberately omits journal excerpts, paths, account
    // names, unit instance names and raw evidence. Nothing is sent.
    function safePreview() {
        const state=busy?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "check in progress"):phase==="verified"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "effect verified"):phase==="no_changes"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no intervention proposed"):
              phase==="persisting"?"incidencia persistente":phase==="uncertain"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "result unconfirmed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no attributed recovery")
        return KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind Local · Case summary\nArea: ") +
               (finding && finding.scope === "system" ? "servicios del sistema" :
                finding && finding.scope === "user" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "session services") : "incidencia local") +
               "\nEstado: " + state + KI18n.i18nd("plasma_applet_com.leza.capsuleai", "\nNext step: check again without changes and review the observed impact.") +
               KI18n.i18nd("plasma_applet_com.leza.capsuleai", "\nThis summary does not include account identifiers, private logs or executable commands.")
    }
    Label {
        Layout.fillWidth: true; color:"#a9d9de"; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "LOCAL ASSESSMENT")
        font.pixelSize:12; font.letterSpacing:1
        Accessible.role: Accessible.Heading
    }
    Label {
        objectName:"localRecoveryHeading"; Layout.fillWidth:true; wrapMode:Text.Wrap
        color:"#e3eefa"; font.pixelSize:16; font.weight:Font.DemiBold; textFormat:Text.PlainText
        text: card.heading()
    }
    Label {
        objectName:"localRecoveryAnswer"; Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
        color:"#dfeafa"; font.pixelSize:13
        text: card.busy ? (card.pending.step === "decide" ?
              KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Wait for system authorization if requested. You can close this view without repeating the operation.") :
              KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Reading local evidence. The wait has a time limit.")) :
              card.phase === "uncatalogued" ?
              KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No intervention is recorded for this target. You can check the evidence again or prepare a sanitized summary.") :
              card.answer || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is insufficient evidence to determine the next step. No changes have been confirmed.")
    }
    Label {
        visible:card.catalogued && !card.proposalCurrent && !!card.findingKey && !card.busy; Layout.fillWidth:true
        wrapMode:Text.Wrap; textFormat:Text.PlainText; color:"#b9d3e3"; font.pixelSize:13
        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The selected observation is no longer current. Open the current notice before preparing another action.")
    }
    BusyIndicator { visible:card.busy; running:visible; Layout.alignment:Qt.AlignHCenter; implicitWidth:24; implicitHeight:24 }
    Label {
        visible:!!card.model && !!card.reasonLabel(card.model.reason); Layout.fillWidth:true; wrapMode:Text.Wrap
        objectName:"localRecoveryReason"
        textFormat:Text.PlainText; color:"#b9d3e3"; font.pixelSize:13
        text:visible?card.reasonLabel(card.model.reason):""
    }
    ColumnLayout {
        visible:card.phase==="prepared" && !!card.model; Layout.fillWidth:true
        Label {
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText; font.pixelSize:13; color:"#e3eefa"
            text:card.model?card.textBound(card.model.target_label,180):""
        }
        Label {
            objectName:"localRecoveryPlanChanges"
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText; color:"#dfeafa"; font.pixelSize:13
            visible:!!text; text:card.planChanges()
        }
        Label {
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText; color:"#c3dce5"; font.pixelSize:13
            text:card.model ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Risk: ")+(card.textBound(card.model.risk,500)||KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Undetermined"))+
                 KI18n.i18nd("plasma_applet_com.leza.capsuleai", "\nRestoration: ")+(card.textBound(card.model.reversibility,500)||KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unavailable")) : ""
        }
    }
    Label {
        objectName:"localRecoveryScope"; visible:!!card.model && !!card.textBound(card.model.function_scope,600)
        Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText; color:"#c3dce5"; font.pixelSize:13
        text:visible?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Test scope: ")+card.textBound(card.model.function_scope,600):""
    }
    Flow {
        Layout.fillWidth:true; Layout.preferredHeight:implicitHeight; spacing:6
        ChatButton { objectName:"localRecoveryPrepare"; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Prepare recovery"); visible:card.canPrepare; onClicked:card.begin("prepare") }
        ChatButton { objectName:"localRecoveryApprove"; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Attempt recovery"); visible:card.canDecide; onClicked:card.begin("decide","approve") }
        ChatButton { objectName:"localRecoveryDecline"; text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not now"); visible:card.canDecide; onClicked:card.begin("decide","deny") }
        ChatButton { objectName:"localRecoveryRecheck"; text:(card.finding||{}).directObservation===true && !card.planKnown ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check current status") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again"); visible:!!card.findingKey; enabled:card.canRecheck; onClicked:card.recheck() }
        ChatButton { objectName:"localRecoveryDetails"; text:card.detailsOpen?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide recovery details"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View recovery details")
            visible:!!card.model && Array.isArray(card.model.evidence) && card.model.evidence.length>0; onClicked:card.detailsOpen=!card.detailsOpen }
        ChatButton {
            objectName:"localRecoveryGuide"; text:card.guideOpen?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Close local guide"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review local guide")
            visible:!card.busy && ["uncatalogued","unavailable","uncertain","persisting","stale","expired"].includes(card.phase)
            onClicked:card.guideOpen=!card.guideOpen
        }
        ChatButton { objectName:"localRecoveryPreview"; text:card.previewOpen?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide summary"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Summary preview")
            visible:!card.busy; onClicked:card.previewOpen=!card.previewOpen }
    }
    Label {
        visible:card.detailsOpen && !!card.model; Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
        color:"#b9d3e3"; font.pixelSize:12
        text:visible && Array.isArray(card.model.evidence)?card.model.evidence.slice(0,16).map(v=>card.textBound(v,600)).filter(v=>!!v).join("\n"):""
    }
    ColumnLayout {
        visible:card.guideOpen; Layout.fillWidth:true
        Label { text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local guide · safe next step"); Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#a9d9de"; textFormat:Text.PlainText }
        Label {
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText; color:"#dfeafa"; font.pixelSize:13
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1. Check current status without starting another attempt.\n2. Check whether the function you were using responds and keep that information.\n3. If the failure persists, open the finding details or copy a sanitized summary to ask for help. You do not need to open a terminal.")
        }
    }
    ColumnLayout {
        visible:card.previewOpen; Layout.fillWidth:true
        Label { text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local preview · nothing was sent"); Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#a9d9de" }
        TextArea {
            objectName:"localRecoverySummaryPreview"; Layout.fillWidth:true; text:card.safePreview(); readOnly:true; selectByMouse:true
            textFormat:TextEdit.PlainText; wrapMode:TextEdit.Wrap; color:"#dfeafa"; background:null; font.pixelSize:12
        }
        Label {
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can select and copy the summary if you decide to ask for help. It is not shared automatically.")
            Layout.fillWidth:true; wrapMode:Text.Wrap; color:"#b9d3e3"; font.pixelSize:12
        }
    }
}
