import org.kde.ki18n
import QtQuick
import "DiagnosticAnchor.js" as DiagnosticAnchor
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import org.capsuleos.nativepacman 1.0

ColumnLayout {
    id: pane
    signal revealNativeSession()
    signal startingNative()
    signal leaveUpdateRequested()
    signal reviewIncidenceRequested(var caseReference)
    property var previewPackages: []
    property bool reducedMotion: false
    property bool visitActive: visible
    property real motionClock: 0
    property string backLabel: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to status")
    property string downloadAmount: ""
    property string downloadSize: ""
    property string downloadSpeed: ""
    property bool observedTransfer: false
    readonly property int pendingServices: [serviceEvidence.userdb,serviceEvidence.nsresource].filter(x=>["pending","failed","unverified"].includes(x) || (hasCase && x==="unknown")).length
    readonly property int failedServices: [serviceEvidence.userdb,serviceEvidence.nsresource].filter(x=>["pending","failed"].includes(x)).length
    readonly property int unconfirmedServices: [serviceEvidence.userdb,serviceEvidence.nsresource].filter(x=>x==="unverified" || (hasCase && x==="unknown")).length
    readonly property string serviceCountText: (failedServices?failedServices+" "+(failedServices===1?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "pending"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "pending services")):"")+
        (failedServices&&unconfirmedServices?" · ":"")+(unconfirmedServices?unconfirmedServices+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " unverified"):"")

    readonly property bool cleanResult: !historicalRecovery && (verified || caseConfirmed) && (!hasCase || caseEvidence.versions.state==="verified")
    readonly property bool checkedPackages: verified || (hasCase && caseEvidence.versions.state==="verified")
    readonly property bool hasInstallEvidence: installTotal>0 && knownInstallProgress && (!requestedCase || sampledSession===requestedCase)
    readonly property real phasePercent: phase==="download" ? downloadTotal :
        phase==="install" && hasInstallEvidence ? Math.floor(100*installDone/installTotal) : -1
    readonly property var phaseRail: {
        // La consulta previa es otra vista, no la operación anterior. El
        // recibo y muestras se conservan; solo se oculta su proyección.
        if (!engaged)
            return {phase:phase,parts:[{state:"idle",value:-1},{state:"idle",value:-1},{state:"idle",value:-1}],verified:false,clean:false,pending:0}
        const checkStage=["hooks","check"].includes(phase)
        const afterInstall=checkStage || ["done","empty","partial","error","unknown","cancel"].includes(phase)
        const transferComplete=downloadTotal===100
        let a={state:"idle",value:-1},b={state:"idle",value:-1},c={state:"idle",value:-1}
        if(transferComplete) a={state:"done",value:1}
        else if(phase==="download") a={state:"active",value:downloadTotal<0?-1:downloadTotal/100}
        else if(!observedTransfer && downloadSize!=="" && Number(downloadSize.split(" ")[0])===0)
            a={state:"skipped",value:-1}
        else if(phase==="install" || checkStage || verified)
            a={state:"unmeasured",value:downloadTotal>=0?downloadTotal/100:-1}
        else if(downloadTotal>=0) a={state:"idle",value:downloadTotal/100}
        if(phase==="install") b={state:"active",value:hasInstallEvidence?installDone/installTotal:-1}
        else if(verified || (hasInstallEvidence && installDone===installTotal)) b={state:"done",value:1}
        else if(afterInstall && hasInstallEvidence) b={state:"idle",value:installDone/installTotal}
        if(checkStage || (phase==="done" && !verified && !caseConfirmed))
            c={state:"active",value:-1}
        else if(verified || caseConfirmed) c={state:"done",value:1}
        else if(["partial","error","unknown"].includes(phase)) c={state:"attention",value:-1}
        return {phase:phase,parts:[a,b,c],verified:verified||caseConfirmed,clean:!historicalRecovery&&cleanResult,pending:historicalRecovery?0:pendingServices}
    }
    readonly property string progressSubtitle: phase==="install" ?
        (hasInstallEvidence ? installDone+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+installTotal+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " operations completed") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Reliable total unavailable")) :
        phase==="download" ? (downloadAmount ? downloadAmount+(downloadSize?KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+downloadSize:"") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Batch bytes unavailable"))
          +(downloadSpeed ? "  ·  "+downloadSpeed : "") : ""
    readonly property string activeDescription: {
        const pkg=previewPackages.find(x=>x && x.name===currentName)
        return pkg && typeof pkg.description==="string" && pkg.description ? pkg.description :
            phase==="download" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Download in progress") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Operation in progress")
    }
    readonly property var recentCompleted: {
        const rev=rowsRevision
        let out=[]
        for(let i=rowModel.count-1;i>=0 && out.length<2;i--) {
            const item=rowModel.get(i)
            if(item.complete && item.name!==currentName)out.push({name:item.name,index:i,action:item.action})
        }
        return out
    }
    readonly property bool successfulOperation: verified
    readonly property bool confirmedPrelaunchFailure: hasCase && caseEvidence.notStarted === true && caseEvidence.transaction === "failed" && caseEvidence.exitCode === null && caseEvidence.operations === 0 && caseEvidence.versions.state === "not_applicable"
    readonly property string resultHeading: confirmedPrelaunchFailure ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The update did not start") : (verified || caseConfirmed) ?
        KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update completed") :
        phase==="done" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking changes") : titles[phase]||titles.run

    readonly property bool verified: !observing && !NativePacman.active && !dismissed && d.phase==="done" && (!hasCase || caseConfirmed) && Number.isInteger(d.count) && d.count>0 && d.count<=99999
    readonly property bool simple: NativePacman.waiting && NativePacman.question.trim()===":: Proceed with installation? [Y/n]"
    readonly property string batch: {
        if (!simple) return ""
        const lines=NativePacman.transcript.split(/[\r\n]/).map(s=>s.trim()).filter(s=>/^Packages \(/.test(s))
        if (lines.length!==1) return ""
        const match=/^Packages \(([1-9][0-9]{0,4})\)(?:\s+(.*))?$/.exec(lines[0])
        if (!match) return ""
        const summary=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "%1 packages in the complete update", match[1])
        return summary+(downloadSize ? " · "+downloadSize : "")
    }
    property bool detailsExpanded: false
    property string detailsSnapshot: ""
    property string sampledSession: ""
    property string sampledText: ""
    property string activityPhase: ""
    property var rowKeys: ({})
    property int downloadTotal: -1
    property int installTotal: 0
    property int installDone: 0
    property int installPrefix: 0
    property string currentName: ""
    property int currentPercent: -1
    readonly property bool knownInstallProgress: installTotal>0 && installPrefix<=installDone+1
    readonly property bool showsProgress: ["download","install"].includes(phase)
    function record(model, key, name, complete, action) {
        const indexKey=(model===downloadRows?"download:":"install:")+key
        if (Object.prototype.hasOwnProperty.call(rowKeys,indexKey)) {
            const i=rowKeys[indexKey]
            if (i>=0 && i<model.count && complete && !model.get(i).complete) model.setProperty(i,"complete",true)
            return
        }
        rowKeys[indexKey]=model.count
        model.append({key:key, name:name, complete:complete, action:action})
    }
    // Visible budget of the parent ScrollView, not this card's implicit height.
    property var workspaceViewport: null
    signal revealActivityRow()
    function workspaceRowCapacity() {
        if (!workspaceViewport) return 5
        // Map to content coordinates: user scrolling must not resize the list.
        const top=packageRows.mapToItem(workspaceViewport.contentItem.contentItem,0,0).y
        return Math.max(1,Math.min(5,Math.floor((workspaceViewport.availableHeight-top-2)/28)))
    }
    property bool followCurrent: true
    property real historyOffset: 0
    readonly property var rowModel: phase==="download" ? downloadRows : installRows
    property int rowsRevision: 0
    readonly property var recentRows: {
        const changed=rowsRevision
        const model=rowModel
        const result=[]
        for (let i=Math.max(0,model.count-workspaceRowCapacity());i<model.count;++i) {
            const r=model.get(i)
            result.push({name:r.name,complete:r.complete,index:i})
        }
        return result
    }
    function goCurrent() { followCurrent=true }
    readonly property Item activityViewport: packageRows
    ListModel { id: downloadRows }
    ListModel { id: installRows }
    function sampleProgress() {
        if (observing || !NativePacman.sessionId) return
        if (sampledSession!==NativePacman.sessionId) {
            sampledSession=NativePacman.sessionId
            sampledText=""
            activityPhase=""
            downloadTotal=-1
            downloadAmount=""
            downloadSize=""
            downloadSpeed=""
            observedTransfer=false
            installTotal=0
            installDone=0
            installPrefix=0
            currentName=""
            currentPercent=-1
            followCurrent=true
            historyOffset=0
            downloadRows.clear()
            installRows.clear()
            rowKeys=({})
        }
        const raw=NativePacman.transcript
        if (raw===sampledText) return
        const extendsOld=raw.startsWith(sampledText)
        const lines=(extendsOld?raw.slice(sampledText.length):raw).split(/[\r\n]/)
        const partial=lines.pop()
        sampledText=raw.slice(0,raw.length-partial.length)
        if (activityPhase==="" && ["download","install"].includes(d.phase)) activityPhase=d.phase
        if (!extendsOld) lines.shift() // The capped buffer can start mid-line.
        for (const v of lines) {
            const line=v.trim()
            const plannedSize=/^Total Download Size:\s+(\d{1,9}(?:\.\d+)?)\s+((?:[KMGTP]i)?B)$/.exec(line)
            if(plannedSize)downloadSize=plannedSize[1]+" "+plannedSize[2]
            if (line===":: Retrieving packages...") { activityPhase="download"; observedTransfer=true; continue }
            if (line===":: Processing package changes...") { if (activityPhase!=="install") { currentName=""; currentPercent=-1 }; activityPhase="install"; continue }
            if (/^:: Running (?:pre|post)-transaction hooks/.test(line)) { activityPhase=""; continue }
            const m=/^\(\s*(\d{1,5})\/\s*(\d{1,5})\)\s+(upgrading|installing|downgrading|removing|reinstalling) ([a-zA-Z0-9@_+.:-]+)\s+\[[#\-. =oOC]*\]\s+(\d{1,3})%$/.exec(line)
            if (activityPhase==="install" && m && +m[1]>0 && +m[1]<=+m[2] && +m[5]<=100) {
                if (!installTotal) installTotal=+m[2]
                if (+m[2]!==installTotal) continue
                if (+m[1]>=installPrefix) {
                    installPrefix=+m[1]
                    currentName=m[4]
                    currentPercent=+m[5]
                }
                record(installRows,m[1]+":"+m[4],m[4],+m[5]===100,m[3]=== "removing"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismissed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installation"))
                continue
            }
            if (activityPhase!=="download") continue
            const aggregate=/^Total \(\s*\d{1,5}\/\s*\d{1,5}\)\s+(\d{1,8}(?:\.\d+)?)\s+((?:[KMGTP]i)?B)\s+(\d{1,8}(?:\.\d+)?)\s+((?:[KMGTP]i)?B)\/s\s+(?:\d{2,8}:\d{2}|--:--)\s+\[[#\-. =oOC]*\]\s+(\d{1,3})%$/.exec(line)
            if (aggregate && +aggregate[5]<=100 && +aggregate[5]>=downloadTotal) {
                downloadTotal=+aggregate[5]
                downloadAmount=aggregate[1]+" "+aggregate[2]
                downloadSpeed=aggregate[3]+" "+aggregate[4]+"/s"
                observedTransfer=true
                continue
            }
            const file=/^([a-zA-Z0-9@_+.:-]+)\s+\d{1,8}(?:\.\d+)?\s+(?:[KMGTP]i)?B\s+\d{1,8}(?:\.\d+)?\s+(?:[KMGTP]i)?B\/s\s+(?:\d{2,8}:\d{2}|--:--)\s+\[[#\-. =oOC]*\]\s+(\d{1,3})%$/.exec(line)
            if (file && file[1].includes("-") && !/\.(?:db|sig|files|part)$/.test(file[1]) && +file[2]<=100) {
                currentName=file[1]; currentPercent=+file[2]
                record(downloadRows,file[1],file[1],+file[2]===100,KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Download"))
            }
        }
        rowsRevision++
        let done=0
        for (let i=0;i<installRows.count;++i) done+=installRows.get(i).complete?1:0
        installDone=Math.min(installTotal,done)
    }
    Timer {
        interval: 300
        running: !pane.observing && pane.engaged && NativePacman.active
        repeat: true
        onTriggered: pane.sampleProgress()
    }
    function refreshDetails() {
        detailsSnapshot=NativePacman.transcript
    }
    onDetailsExpandedChanged: {
        if (detailsExpanded) refreshDetails()
        else detailsSnapshot=""
    }
    property int preview: -1
    property bool consulting: false
    property bool blocked: false
    property bool dismissed: false
    Component.onCompleted: if (!NativePacman.active && !!NativePacman.detail.phase) dismissed=true
    readonly property bool runningNow: NativePacman.active
    property bool later: false
    NativeSessionView { id: session }
    readonly property var remote: session.snapshot
    readonly property bool observing: !NativePacman.active && !!remote.sessionId &&
        remote.sessionId !== NativePacman.sessionId && ["starting","running","waiting"].includes(remote.state)
    readonly property var d: observing ? (remote.detail || {}) : requestedCase && requestedCase!==NativePacman.sessionId ? ({}) : NativePacman.detail
    readonly property bool engaged: observing || NativePacman.active || (!dismissed && (!!d.phase || hasCase || !!requestedCase))
    NativeRecheckClient {
        id: recheckClient
        objectName:"nativeRecheckClient"
        onReceived: evidence => {
            if (NativePacman.active || pane.observing) return
            if (pane.requestedCase && evidence.sessionId!==pane.requestedCase) return
            if (!pane.requestedCase && NativePacman.sessionId && evidence.sessionId!==NativePacman.sessionId) return
            if (!pane.requestedCase && !NativePacman.sessionId && ["verified","empty","cancelled"].includes(evidence.transaction) && evidence.receipt==="valid" && ![evidence.services.userdb,evidence.services.nsresource].some(x=>["pending","failed","unverified"].includes(x))) return
            pane.requestedCase=evidence.sessionId
            pane.dismissed=false
            if (pane.pendingDiagnosisId===evidence.sessionId) {
                pane.pendingDiagnosisId=""
                const anchors=DiagnosticAnchor.rows(evidence.diagnosticAnchors,evidence.sessionId)
                if (anchors.length) pane.reviewIncidenceRequested({caseId:evidence.sessionId,anchors:anchors})
            }
        }
    }
    property string requestedCase: ""
    property string pendingDiagnosisId: ""
    function reviewEvidence(historical) {
        if (!hasCase) { reviewIncidenceRequested(null); return }
        const anchors=DiagnosticAnchor.rows(historical?caseEvidence.diagnosticHistory:caseEvidence.diagnosticAnchors,terminalId)
        if (anchors.length) { reviewIncidenceRequested({caseId:terminalId,anchors:anchors}); return }
        if (!historical && !recheckClient.busy) {
            pendingDiagnosisId=terminalId
            checkSameCase()
        }
    }
    readonly property string terminalId: requestedCase || NativePacman.sessionId || remote.sessionId || ""
    readonly property bool hasCase: !dismissed && !NativePacman.active && !observing && recheckClient.result.sessionId===terminalId &&
        recheckClient.usable(terminalId)
    readonly property var caseEvidence: hasCase ? recheckClient.result : ({})
    // Independently checked evidence is for presentation only; it never grants a repair or restart.
    readonly property var serviceEvidence: hasCase ? caseEvidence.services : d
    readonly property bool historicalRecovery: hasCase && caseEvidence.historicalRecovery===true
    readonly property bool caseConfirmed: hasCase && caseEvidence.transaction==="verified" &&
        caseEvidence.exitCode===0 && caseEvidence.versions.state==="verified"
    readonly property string casePhase: !hasCase?(requestedCase&&requestedCase!==NativePacman.sessionId?"unknown":""):caseConfirmed?"done":
        ({failed:"error",cancelled:"cancel",empty:"empty",running:"run"})[caseEvidence.transaction]||"unknown"
    function openLastNativeCase(id, refreshRecovery) {
        if (NativePacman.active || observing || recheckClient.busy) return
        if (id && !recheckClient.usable(id)) return
        id=id||requestedCase
        requestedCase=id||""
        detailsExpanded=false
        if (id) {
            if(recheckClient.result.sessionId!==id) recheckClient.clear()
            dismissed=false
            // The same case is read again after a verified repair, never reinstalled.
            if (refreshRecovery===true) pendingDiagnosisId=""
            recheckClient.invoke(refreshRecovery===true?"NativeRecheck":"NativeCase",id)
        }
        else {
            const key=NativePacman.sessionId || remote.sessionId || ""
            if (recheckClient.usable(key) && ["unknown","partial","error"].includes(d.phase)) {
                requestedCase=key; dismissed=false; recheckClient.invoke("NativeCase",key)
            } else recheckClient.invoke("NativeLatestCase","")
        }
    }
    function checkSameCase() {
        if (NativePacman.active || observing || !recheckClient.usable(terminalId)) return
        requestedCase=terminalId
        recheckClient.invoke("NativeRecheck",terminalId)
    }
    onRunningNowChanged: {
        if (runningNow) { requestedCase=""; pendingDiagnosisId=""; recheckClient.clear() }
    }
    function versionValue() {
        if (!hasCase) return verified?d.count+(d.count===1?KI18n.i18nd("plasma_applet_com.leza.capsuleai", " verified"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", " verified")):["check","hooks","done"].includes(phase)?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Awaiting verification"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed")
        const v=caseEvidence.versions
        const counts=Number.isSafeInteger(v.confirmed)&&Number.isSafeInteger(v.expected)?v.confirmed+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+v.expected:""
        return v.state==="verified"?(counts?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "%1 of %2 verified",v.confirmed,v.expected):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verified")):
            v.state==="mismatch"?(counts?counts+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " match"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Differences found")):
            ({blocked:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Blocked"),timeout:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Timed out"),unavailable:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unavailable"),invalid:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Invalid evidence"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed"),not_applicable:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not applicable")})[v.state]||KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed")
    }
    function serviceValue(s) {
        return ({recovered:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Recovered and verified"),pending:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Diagnosis pending"),failed:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Recovery unconfirmed"),
            unverified:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not verified"),not_applicable:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not applicable"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unchecked")})[s]||KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed")
    }
    property int presentationRank: 0
    property string presentationPhase: "run"
    property string presentationSession: ""
    function acceptPhase() {
        const key=observing ? remote.sessionId : NativePacman.sessionId
        if (presentationSession!==key) {
            presentationSession=key
            presentationRank=0
            presentationPhase="run"
        }
        const next=d.phase || "run"
        const ranks={download:1,keys:2,integrity:3,install:4,hooks:5,check:6,
                     done:7,cancel:7,error:7,empty:7,unknown:7,partial:7}
        if (ranks[next] && ranks[next]>=presentationRank) {
            presentationRank=ranks[next]; presentationPhase=next
        }
    }
    onDChanged: acceptPhase()
    readonly property string phase: observing && remote.state==="waiting" ? "other" : NativePacman.waiting ? "ask" :
        NativePacman.active && !NativePacman.sessionId ? "auth" :
        engaged && casePhase && !NativePacman.active && !observing ? casePhase : engaged ? (presentationSession===(observing ? remote.sessionId : NativePacman.sessionId) ? presentationPhase : d.phase || "run") : consulting ? "query" : "preview"
    readonly property var titles: ({other:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is a question in the original session"),ask:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman needs your answer"), auth:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Authorize the update"),
        query:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking for updates"),preview:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System update"),run:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update in progress"),
        download:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Downloading packages"),keys:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking signatures"),integrity:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verifying integrity"),
        install:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updating AurviOS"),hooks:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Final tasks"),check:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking the result"),
        done:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update completed"),cancel:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update canceled"),empty:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No pending updates"),
        partial:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Error after applying changes"),error:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman exited with an error"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result unconfirmed")})
    readonly property color ink: "#e1f6f8"
    readonly property color muted: "#b5ccd5"
    readonly property color accent: ["error","partial"].includes(phase) ? "#ffadbd" :
        phase==="install" ? "#bca7ff" : phase==="done" ? "#a4f7ca" : "#83e6ec"
    onObservingChanged: detailsExpanded=false
    onEngagedChanged: if (!engaged) { detailsExpanded=false; followCurrent=true }
    onPhaseChanged: {
        Qt.callLater(pane.sampleProgress)
        if (nativeAnswer) nativeAnswer.clear()
        if (["hooks","check","done","partial","error","unknown","cancel","empty"].includes(phase))
            detailsExpanded=false // Summary first; the same log can be reopened.
        if (["done","empty","unknown","partial","cancel","error"].includes(phase) && !NativePacman.active && !pane.hasCase && recheckClient.usable(pane.terminalId))
            recheckClient.invoke("NativeCase",pane.terminalId)
        if (["done","empty","unknown","partial","cancel","error"].includes(phase) && !visible)
            dismissed=true
    }
    Connections {
        target: NativePacman
        function onFocusRequested(key) {
            pane.dismissed=false
            pane.revealNativeSession()
            const w=pane.Window.window
            if (w) { w.show(); w.raise(); w.requestActivate() }
            Qt.callLater(() => (NativePacman.waiting && !pane.simple ? nativeAnswer : pane).forceActiveFocus())
        }
    }
    spacing: 7
    readonly property bool narrow: width<520
    component ActivityLine: Rectangle {
        property string packageName: ""
        property bool complete: false
        property int rowIndex: 0
        property string action: ""
        objectName: packageName
        height: 29; radius: 4
        color: "transparent"
        RowLayout {
            anchors.fill: parent; anchors.leftMargin: 24; anchors.rightMargin: 16
            spacing: 18
            Rectangle {
                Layout.preferredWidth: 17; Layout.preferredHeight: 17; radius: 8.5
                color: complete?"#123229":"#192638"; border.color: complete?"#47937e":"#718a9d"
                Text { anchors.centerIn: parent; text: complete?"✓":"·"; color: complete?"#57f5c0":"#afc5db"; font.bold:true; font.pixelSize:12 }
            }
            Label { Layout.fillWidth: true; text: packageName; color: "#d4e1ee"; font.pixelSize:14; elide: Text.ElideRight; textFormat: Text.PlainText; ToolTip.text:packageName; ToolTip.visible: hoverRow.hovered
                HoverHandler { id:hoverRow }
            }
            Label {
                text: complete ? (action==="Descarga"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Downloaded"):action==="Retirada"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Dismissed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installed")) : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "In progress")
                color: "#a7c1d1"; font.pixelSize:12
            }
        }
    }
    component AuroraButton: Button {
        id: button
        property bool primary: false
        leftPadding: 12; rightPadding: 12; topPadding: 7; bottomPadding: 7
        font.pixelSize:13; font.weight:button.primary?Font.DemiBold:Font.Normal
        contentItem: Text {
            text: button.text
            color: !button.enabled ? pane.muted : button.primary ? "#071b2a" : "#d8eaff"
            font: button.font
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            textFormat: Text.PlainText
        }
        background: Rectangle {
            radius: 10
            color: button.down ? "#345368" : button.hovered ? "#2d455a" : button.flat ? "transparent" : "#1b2d42"
            border.color: button.visualFocus ? "#86e5df" : button.flat ? "transparent" : "#40546b"
            border.width: button.visualFocus?2:1
            Rectangle {
                anchors.fill: parent; radius:parent.radius; visible:button.primary
                gradient: Gradient { orientation:Gradient.Horizontal
                    GradientStop { position:0;color:button.down?"#6fc9b6":"#90ffe0" }
                    GradientStop { position:1;color:button.down?"#64b8c8":"#78dfff" }
                }
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: pane.showsProgress ? 69 : -1
        spacing: 8
        ColumnLayout {
            Layout.fillWidth: true; spacing: 4
            Label {
                objectName: "nativeUpdateHeading"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
                color: "#f4f8ff"
                font.pixelSize: pane.narrow?23:30
                font.weight: Font.Bold
                Accessible.role: Accessible.Heading
                text: pane.phase==="preview" && pane.preview>0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates available") :
                    pane.phase==="check" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking changes") : pane.resultHeading
            }
            Label {
                Layout.fillWidth: true
                objectName: "phaseProgressText"
                visible: pane.showsProgress
                color: "#bad0e2"; font.pixelSize:pane.narrow?13:16
                wrapMode: Text.Wrap
                text: pane.progressSubtitle
                Accessible.name: text
            }
            Label {
                objectName: "nativeUpdateSummary"
                Layout.fillWidth: true
                visible: !!text && !pane.showsProgress
                wrapMode: Text.Wrap
                color: "#bad0e2"; font.pixelSize:14
                textFormat: Text.PlainText
                text: ({preview: pane.preview>=0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman will confirm the final batch and its scope.") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman will confirm which packages to update."),
                    query:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "This check does not install packages."),auth:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Confirm in the system dialog."),
                    hooks:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pacman is completing final tasks. The result is not verified yet."),
                    check:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking installed versions. There is no final result yet."),
                    done:pane.caseConfirmed && pane.caseEvidence.versions ? (String((pane.caseEvidence.versions||{}).confirmed ?? "")+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " versions verified. ")+({missing:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Receipt unavailable."),mismatch:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Receipt mismatch; review details."),valid:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Valid receipt."),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed receipt.")})[pane.caseEvidence.receipt]) : pane.verified ? (pane.d.count===1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 package changed and verified.") : pane.d.count+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages changed and verified."))+
                        (pane.pendingServices ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", " Some services need review or verification.") : "")+
                        (pane.d.kernel ? " " + KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Restart recommended.") : "") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Waiting for final verification."),
                    unknown:pane.hasCase && pane.checkedPackages?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Versions match; Pacman's original result remains unconfirmed."):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the system before trying again."),
                    cancel:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installation rejected or canceled. Review the log."),
                    error:pane.confirmedPrelaunchFailure ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No packages were changed. Check again without reinstalling.") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the batch result before starting another."),
                    partial:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Changes occurred. Review the details before continuing.")})[pane.phase] || ""
            }
        }
        RowLayout {
            visible: pane.showsProgress && pane.phasePercent>=0
            spacing: 1; Layout.alignment: Qt.AlignVCenter
            Text {
                objectName:"phasePercentLarge"
                text: pane.phasePercent>=0?String(pane.phasePercent):""
                font.pixelSize:pane.narrow?43:56; font.weight:Font.Bold
                color:"#9cd8ff"
            }
            Text { text:"%";color:"#c1acff";font.pixelSize:pane.narrow?23:28 }
        }
        Text {
            visible: pane.phase==="preview" && pane.preview>=0
            text: String(pane.preview);color:"#88f1df";font.pixelSize:42;font.bold:true
            Accessible.name: text+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages from the prior check")
        }
        Text {
            visible: pane.phase==="done" && pane.verified
            text: "✓"
            color:"#62f3c7";font.pixelSize:37
            Accessible.name: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verified packages")
        }
    }
    Rectangle {
        id: activeCard
        objectName:"pulsoActivePackage"
        Layout.fillWidth: true
        Layout.preferredHeight: pane.narrow?67:70
        visible: pane.showsProgress
        radius: 14
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {position:0;color:"#3bafc4"}
            GradientStop {position:.5;color:"#526b9e"}
            GradientStop {position:1;color:"#8b66b2"}
        }
        Rectangle {
            anchors.fill:parent;anchors.margins:1;radius:13
            gradient:Gradient {orientation:Gradient.Horizontal
                GradientStop {position:0;color:"#153c51"}
                GradientStop {position:.5;color:"#192b42"}
                GradientStop {position:1;color:"#292443"}
            }
        }
        RowLayout {
            anchors.fill: parent; anchors.margins: 8; spacing: pane.narrow?5:14
            PulsoAuroraPrism {
                Layout.preferredWidth: 58;Layout.preferredHeight: 52
                clock:pane.motionClock;active:pane.visitActive && activeCard.visible && pane.currentPercent!==100
                reducedMotion:pane.reducedMotion
            }
            ColumnLayout {
                Layout.fillWidth: true;spacing:3
                Label {
                    objectName:"currentPackage"
                    Layout.fillWidth:true;elide:Text.ElideRight
                    color:"#f4f8ff";font.pixelSize: pane.narrow?16:18.4;font.weight:Font.Bold
                    textFormat:Text.PlainText
                    text:pane.currentName||KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unidentified package")
                    ToolTip.text:text;ToolTip.visible:packageHover.hovered
                    HoverHandler {id:packageHover}
                }
                Label {
                    Layout.fillWidth:true;elide:Text.ElideRight
                    color:"#acc7d9";font.pixelSize:13
                    text:pane.currentName ? (pane.currentPercent===100?(pane.phase==="download"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Last download completed"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Last operation completed")):pane.activeDescription) : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Waiting for Pacman data")
                    textFormat:Text.PlainText
                }
            }
            Text {
                visible:pane.currentPercent===100; text:"✓";font.pixelSize:25;color:"#63f6c7"
                Layout.alignment:Qt.AlignVCenter
            }
            Row {
                visible:pane.currentPercent!==100
                Layout.preferredWidth:pane.narrow?45:86;Layout.preferredHeight:32
                Layout.alignment:Qt.AlignVCenter
                spacing:2
                Repeater {
                    model:pane.narrow?11:19
                    Rectangle {
                        required property int index
                        readonly property real signalClock:pane.reducedMotion||!pane.visitActive?0:pane.motionClock
                        anchors.verticalCenter:parent.verticalCenter
                        width:2.7;height:3+Math.sin(Math.PI*(index+1)/(pane.narrow?12:20))*19*
                            Math.abs(Math.sin(signalClock*3.2+index*.63)*Math.cos(signalClock+index*.24))
                        radius:1.3;color:index<(pane.narrow?6:10)?"#5ce8ff":"#bd9af8"
                    }
                }
            }
        }
    }
    Item {
        id: packageRows
        objectName: "phasePackageRows"
        Layout.fillWidth:true
        Layout.preferredHeight: pane.followCurrent? Math.min(2,pane.recentCompleted.length)*34 : Math.min(5,pane.rowModel.count)*29
        visible:pane.engaged && pane.rowModel.count>0 && (pane.showsProgress || !pane.followCurrent)
        clip:true
        Column {
            anchors.fill:parent;spacing:5
            visible:pane.followCurrent
            Repeater {
                model:pane.recentCompleted
                ActivityLine {
                    required property var modelData
                    width:packageRows.width;packageName:modelData.name;complete:true;rowIndex:modelData.index;action:modelData.action
                }
            }
        }
        ListView {
            id:historyView
            objectName:"activityHistoryRows"
            anchors.fill:parent;clip:true;visible:!pane.followCurrent
            model:pane.followCurrent?null:pane.rowModel
            ScrollBar.vertical: ScrollBar {}
            onMovementEnded: if(!pane.followCurrent) pane.historyOffset=contentY
            onVisibleChanged: if(visible) Qt.callLater(function(){ if(historyView.visible)historyView.contentY=Math.max(0,Math.min(historyView.contentHeight-historyView.height,pane.historyOffset)) })
            delegate:Item {
                required property string name
                required property bool complete
                required property string action
                required property int index
                width:historyView.width;height:29
                ActivityLine {anchors.fill:parent;packageName:parent.name;complete:parent.complete;rowIndex:parent.index;action:parent.action}
            }
        }
    }
    Rectangle {
        Layout.fillWidth:true
        Layout.preferredHeight: checksColumn.implicitHeight+14
        visible:["hooks","check","done","partial","error","unknown","empty","cancel"].includes(pane.phase)
        radius:14;border.color:"#466e82"
        gradient:Gradient { orientation:Gradient.Horizontal
            GradientStop {position:0;color:"#112d39"}
            GradientStop {position:1;color:"#202440"}
        }
        Column {
            id:checksColumn
            anchors.fill:parent;anchors.margins:7
            spacing:2
            Repeater {
                model:[
                    {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Batch operations"),value:pane.hasCase&&Number.isSafeInteger(pane.caseEvidence.operations)?pane.caseEvidence.operations+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " observed"):pane.verified?pane.d.count+(pane.d.count===1?KI18n.i18nd("plasma_applet_com.leza.capsuleai", " checked"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", " checked")):pane.hasInstallEvidence?pane.installDone+KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+pane.installTotal:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed"),good:pane.verified||(pane.hasInstallEvidence&&pane.installDone===pane.installTotal),pending:false},
                    {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installed versions"),value:pane.versionValue(),good:pane.checkedPackages,pending:false},
                    {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "System services"),value:recheckClient.busy?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking…"):pane.pendingServices?pane.serviceCountText:[pane.serviceEvidence.userdb,pane.serviceEvidence.nsresource].includes("recovered")?([pane.serviceEvidence.userdb,pane.serviceEvidence.nsresource].filter(x=>x==="recovered").length===1?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 recovered and verified"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "2 recovered and verified")):pane.hasCase?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the services below"):pane.verified?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No established issues in the batch"):pane.phase==="hooks"||pane.phase==="check"||pane.phase==="done"?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Pending check"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed"),good:pane.verified&&[pane.serviceEvidence.userdb,pane.serviceEvidence.nsresource].includes("recovered")&&!pane.pendingServices,pending:false},
                    ...(pane.hasCase?[
                        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Session receipt"),value:({valid:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Valid"),missing:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unavailable"),mismatch:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Mismatch"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed")})[pane.caseEvidence.receipt],good:pane.caseEvidence.receipt==="valid",pending:false},
                        {name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Original Pacman result"),value:pane.confirmedPrelaunchFailure ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not started") : ({verified:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checked"),failed:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Confirmed error"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed"),running:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "In progress"),cancelled:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Canceled"),empty:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No changes")})[pane.caseEvidence.transaction],good:pane.caseEvidence.transaction==="verified" && pane.caseEvidence.exitCode===0,pending:false},
                        {name:"User Database Manager",value:recheckClient.busy?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking…"):pane.serviceValue(pane.serviceEvidence.userdb),good:!recheckClient.busy&&pane.serviceEvidence.userdb==="recovered",pending:["pending","failed","unverified"].includes(pane.serviceEvidence.userdb)},
                        {name:"Namespace Resource Manager",value:recheckClient.busy?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking…"):pane.serviceValue(pane.serviceEvidence.nsresource),good:!recheckClient.busy&&pane.serviceEvidence.nsresource==="recovered",pending:["pending","failed","unverified"].includes(pane.serviceEvidence.nsresource)}
                    ]:[])
                ]
                delegate:RowLayout {
                    required property var modelData
                    width:checksColumn.width;height:Math.max(30,implicitHeight);spacing:9
                    Text {text:modelData.pending?"!":modelData.good?"✓":"◈";color:modelData.pending?"#ffb1da":modelData.good?"#62f3c7":"#83c9ef";font.pixelSize:20}
                    Label {Layout.fillWidth:true;text:modelData.name;color:"#e0eefb";font.pixelSize:13;elide:Text.ElideRight}
                    Label {Layout.maximumWidth:checksColumn.width*.53;text:modelData.value;color:modelData.pending?"#ffbbdf":modelData.good?"#7be9ca":"#adbfda";wrapMode:Text.Wrap;font.pixelSize:12}
                }
            }
        }
    }
    NativeRecheckSummary {
        id: caseSummary
        Layout.fillWidth:true
        visible:pane.engaged&&!NativePacman.active&&!pane.observing && ["done","partial","error","unknown","empty","cancel"].includes(pane.phase)
        evidence:pane.caseEvidence
        problem:recheckClient.problem
        savedPath:recheckClient.savedPath
        busy:recheckClient.busy
        canRecheck:recheckClient.usable(pane.terminalId) && !pane.historicalRecovery
        onRecheck:pane.checkSameCase()
        onSave:if(pane.hasCase) recheckClient.invoke("NativeSaveSummary",pane.terminalId)
        onVisibleChanged:if(!visible) expanded=false
    }
    Label {
        objectName:"nativeUpdateQuestion"
        Layout.fillWidth:true
        visible:NativePacman.waiting
        color:pane.accent;text:pane.simple ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Install the complete update?") : NativePacman.question;textFormat:Text.PlainText;wrapMode:Text.Wrap
    }
    Label {
        Layout.fillWidth:true;visible:!!pane.batch
        text:pane.batch;textFormat:Text.PlainText;wrapMode:Text.WrapAnywhere;color:pane.ink;font.pixelSize:14
    }
    Label {
        Layout.fillWidth:true;visible:pane.simple;wrapMode:Text.Wrap;color:pane.muted
        text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Save your work. Kernel or desktop updates may require a restart.")
    }
    RowLayout {
        Layout.fillWidth:true;visible:pane.simple
        AuroraButton {objectName:"cancelNative";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Cancel");onClicked:if(pane.simple)NativePacman.reply("n")}
        Item {Layout.fillWidth:true}
        AuroraButton {objectName:"installNative";primary:true;text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Install");onClicked:if(pane.simple)NativePacman.reply("y")}
    }
    RowLayout {
        Layout.fillWidth:true;visible:NativePacman.waiting&&!pane.simple
        TextField {
            id:nativeAnswer;objectName:"nativeUpdateAnswer";Layout.fillWidth:true
            placeholderText:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Answer to Pacman");Accessible.name:placeholderText;color:pane.ink
            placeholderTextColor:pane.muted;selectionColor:"#396679";selectedTextColor:"#ffffff"
            background:Rectangle {radius:7;color:"#111e31";border.color:nativeAnswer.activeFocus?"#86e5df":"#426a80";border.width:nativeAnswer.activeFocus?2:1}
            maximumLength:80;onAccepted:submit.clicked()
        }
        AuroraButton {id:submit;primary:true;text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Send");onClicked:if(NativePacman.reply(nativeAnswer.text))nativeAnswer.clear()}
    }
    Flow {
        Layout.fillWidth:true;spacing:8
        visible:!pane.engaged || (!NativePacman.active && !pane.observing &&
            (pane.verified && (!!pane.d.kernel&&!pane.later || pane.pendingServices>0) || pane.hasCase&&(pane.pendingServices>0 || DiagnosticAnchor.rows(pane.caseEvidence.diagnosticHistory,pane.terminalId).length>0)))
        AuroraButton {
            objectName:"capsuleNativeUpdateButton";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update the system");primary:true
            visible:!pane.engaged;enabled:!pane.blocked&&!NativePacman.active
            onClicked: {pane.detailsExpanded=false;pane.dismissed=false;pane.later=false;pane.requestedCase="";recheckClient.clear();pane.startingNative();NativePacman.open()}
        }
        AuroraButton {
            visible:pane.verified&&!!pane.d.kernel&&!pane.later
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Restart later");onClicked:pane.later=true
        }
        AuroraButton {
            primary:true
            visible:pane.verified&&!!pane.d.kernel&&!pane.later&&!pane.pendingServices
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Restart now");onClicked:NativePacman.promptRestart()
        }
        AuroraButton {
            objectName:"reviewNativeIncident";visible:(pane.verified||pane.hasCase)&&pane.failedServices>0
            primary:true;text:pane.pendingDiagnosisId?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking evidence…"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review issue");enabled:!recheckClient.busy;onClicked:pane.reviewEvidence(false)
        }
        AuroraButton {
            objectName:"reviewHistoricalDiagnostic"
            visible:pane.hasCase&&!pane.failedServices&&DiagnosticAnchor.rows(pane.caseEvidence.diagnosticHistory,pane.terminalId).length>0
            text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review previous evidence");enabled:!recheckClient.busy;onClicked:pane.reviewEvidence(true)
        }
    }
    RowLayout {
        id: nativeFooter
        objectName: "nativeFooter"
        Layout.fillWidth:true
        spacing:pane.narrow?3:8
        AuroraButton {objectName:"pulsoBack";flat:true;text:pane.narrow?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "‹ Back"):"‹ "+pane.backLabel;visible:pane.engaged;leftPadding:pane.narrow?6:12;rightPadding:pane.narrow?6:12;onClicked:pane.leaveUpdateRequested()}
        AuroraButton {
            objectName:"backToUpdates"
            visible:pane.engaged&&!pane.observing&&!NativePacman.active&&(!pane.pendingServices||pane.hasCase)
            text:pane.narrow?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to updates")
            Accessible.name:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to updates")
            leftPadding:pane.narrow?6:12;rightPadding:pane.narrow?6:12
            onClicked:{pane.detailsExpanded=false;pane.dismissed=true;pane.requestedCase="";pane.pendingDiagnosisId="";recheckClient.clear()}
        }
        Item {Layout.fillWidth:true}
        AuroraButton {
            objectName: "nativeUpdateDetails"
        visible: !pane.observing && pane.engaged && (!pane.requestedCase || pane.requestedCase===NativePacman.sessionId) && (!!NativePacman.transcript || !!NativePacman.sessionId)
        flat: true
        text: pane.narrow ? (pane.detailsExpanded?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Details")) : (pane.detailsExpanded ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide details") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View details"))
        leftPadding:pane.narrow?6:12;rightPadding:pane.narrow?6:12
        Accessible.description: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Shows original Pacman output and the session identifier.")
        onClicked: pane.detailsExpanded = !pane.detailsExpanded
    }
        AuroraButton {
            objectName:"goToCurrent";visible:pane.engaged && pane.rowModel.count>0
            text:pane.narrow?(pane.followCurrent?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Activity"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Present")):(pane.followCurrent?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View activity"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to present"))
            Accessible.name:pane.followCurrent?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View activity"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Return to present")
            leftPadding:pane.narrow?6:12;rightPadding:pane.narrow?6:12
            onClicked:{if(pane.followCurrent)pane.followCurrent=false;else{pane.historyOffset=historyView.contentY;pane.goCurrent();if(pane.showsProgress)pane.revealActivityRow()}}
        }
    }

    Label {
        Layout.fillWidth: true
        visible: pane.detailsExpanded && !!NativePacman.sessionId
        color: pane.muted
        text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Session ID: %1",NativePacman.sessionId)
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
    }
    RowLayout {
        Layout.fillWidth: true
        visible: pane.detailsExpanded
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Log snapshot. It does not scroll automatically.")
            color: pane.muted
        }
        AuroraButton {
            objectName: "nativeUpdateRefreshDetails"
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Refresh log")
            onClicked: pane.refreshDetails()
        }
    }
    ScrollView {
        objectName: "nativeUpdateTranscript"
        Layout.fillWidth: true
        Layout.preferredHeight: 160
        visible: pane.detailsExpanded && !!pane.detailsSnapshot
        TextArea {
            objectName: "nativeUpdateTranscriptText"
            readOnly: true
            textFormat: TextEdit.PlainText
            text: pane.detailsSnapshot
            wrapMode: TextEdit.Wrap
            selectByMouse: true
            color: pane.ink
            background: Rectangle {
                radius: 7
                color: "#111e31"
                border.color: "#39586d"
            }
            Accessible.name: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Original Pacman output")
        }
    }
}
