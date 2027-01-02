.pragma library
.import "AuroraDesignTokens.js" as T
// Only the validated read-only native envelope is supplied by Workspace.
function selectNative(live, latest, retained) {
    live=live||{}; latest=latest||{}; retained=retained||{}
    if (live.runningNow===true || live.observing===true) return live
    var id=typeof latest.sessionId==="string"&&/^[0-9a-f]{32}$/.test(latest.sessionId)?latest.sessionId:""
    if (latest.kind!=="native-recheck-v1" || !id || latest.historicalRecovery===true ||
            (live.engaged===true && live.id && live.id!==id) || latest.transaction==="running")
        return live.engaged===true ? live : retained
    const versions=latest.versions||{}
    const svc=latest.services||{}
    const effects=[svc.userdb,svc.nsresource]
    const confirmed=latest.transaction==="verified" && latest.exitCode===0 && latest.receipt==="valid" &&
        versions.state==="verified" && Number.isInteger(versions.expected) && versions.expected>0 &&
        versions.confirmed===versions.expected && Array.isArray(versions.mismatches) && !versions.mismatches.length
    // Empty is a successful inventory consultation, not a verified transaction
    // or proof of service health. It must be attested by this exact case.
    const emptyConfirmed=latest.transaction==="empty" && latest.exitCode===0 &&
        latest.receipt==="valid" && latest.operations===0 &&
        versions.state==="not_applicable" && Array.isArray(versions.mismatches) &&
        !versions.mismatches.length
    const failed=effects.filter(x=>x==="failed").length
    const unconfirmed=effects.filter(x=>!["recovered","not_applicable","failed","pending"].includes(x)).length
    const pending=effects.filter(x=>x==="pending").length
    return {id:id,engaged:true,caseConfirmed:confirmed,clean:confirmed,emptyConfirmed:emptyConfirmed,failedServices:failed,
        unconfirmedServices:unconfirmed,pendingServices:pending,
        phase:confirmed?"done":latest.transaction==="failed"?"error":
             emptyConfirmed?"empty":latest.transaction==="cancelled"?"cancelled":"unknown"}
}
function read(o,translate) {
    // The QML view supplies the installed KI18n context. A deterministic
    // identity translator permits pure tests without loading a QML singleton.
    var tr=translate||function(s,n){return n===undefined?s:s.replace("%1",String(n))}
    function numberCopy(count){return tr("Saved candidates: %1",count)}
    o=o||{}; var p=o.projection||null; var n=o.native||{};
    var c=Number.isInteger(o.count)&&o.count>=0&&o.fresh===true?o.count:-1
    var state="unavailable",reason="inventory",count=-1,route="openUpdater",phase="",source=tr("Vigía inventory"),live=false,operationKey="",verifiedKey=""
    var pKey=p&&typeof p.batch==="string"&&p.batch&&typeof p.manifest==="string"&&p.manifest?"batch:"+p.batch+"/"+p.manifest:""
    var nKey=typeof n.id==="string"&&n.id?"native:"+n.id:""
    const selectedBatch=!!pKey && pKey==="batch:"+String(o.followedBatch||"") && o.fromActivity!==true
    // Preserve updateOwner precedence: an active signed batch owns the view.
    if(p&&["start","download","install","hook","verify"].includes(p.stage)){
        state=p.stage==="verify"?"verifying":"updating";reason="batch";phase=p.stage;source=tr("Update batch");operationKey=pKey;live=!(p.stage==="download"&&p.transfer==="paused")
    } else if(n.engaged===true&&(n.runningNow===true||n.observing===true)) {
        phase=String(n.phase||"run");source=tr("Pacman session");operationKey=nKey
        var decision=["ask","other","auth"].includes(phase)
        state=["check","done"].includes(phase)?"verifying":decision?"pending":"updating"
        reason=decision?"decision":"native";live=!decision
    } else if(p&&p.stage==="plan"&&n.retained===true){
        state="pending";reason="plan";phase="plan";source=tr("Batch plan");if(Number.isInteger(p.total)&&p.total>0)count=p.total
    } else if(n.engaged===true&&!selectedBatch&&n.historicalRecovery!==true&&(n.failedServices>0||["error","partial"].includes(n.phase))){
        state="incident";reason="native";phase=String(n.phase||"");source=tr("Pacman session")
    } else if(n.engaged===true&&!selectedBatch&&n.historicalRecovery!==true&&nKey&&n.emptyConfirmed===true && n.phase==="empty"){
        state="current";reason="empty";phase="empty";source=tr("Pacman session");count=0;route=nKey
    } else if(n.engaged===true&&!selectedBatch&&n.historicalRecovery!==true&&(n.unconfirmedServices>0||n.phase==="unknown"||(n.phase==="done"&&(n.caseConfirmed!==true||n.clean!==true||n.pendingServices!==0)))) {
        state="unavailable";reason="receipt";phase=String(n.phase||"");source=tr("Pacman session")
    } else if(n.engaged===true&&!selectedBatch&&n.historicalRecovery!==true&&n.caseConfirmed===true&&n.clean===true&&n.pendingServices===0&&nKey&&!(n.retained===true&&o.inventoryAfterTerminal===true)){
        state="verified";reason="receipt";phase="verified";source=tr("Pacman session");verifiedKey=nKey
    } else if(p&&p.stage==="result"&&selectedBatch&&["partial","failed"].includes(p.resultStatus)){
        state="incident";reason="receipt";phase=p.resultStatus;source=tr("Batch receipt")
    } else if(p&&p.stage==="result"&&selectedBatch&&p.resultStatus==="verified"&&pKey&&Number.isInteger(p.total)&&p.total>0&&p.confirmed===p.total&&!p.missing){
        state="verified";reason="receipt";phase="verified";source=tr("Batch receipt");verifiedKey=pKey
    } else if(p&&p.stage==="result"&&selectedBatch){
        state="unavailable";reason="receipt";phase=String(p.resultStatus||"");source=tr("Batch receipt")
    } else if(p&&p.stage==="plan"){
        state="pending";reason="plan";phase="plan";source=tr("Batch plan");if(Number.isInteger(p.total)&&p.total>0)count=p.total
    } else if(c>0){state="pending";count=c;route=p && p.stage!=="result"?"openUpdater":"reviewSaved"}
    else if(c===0){state="current";count=0}
    if(o.checking===true&&reason!=="empty"&&!["updating","verifying","incident"].includes(state)){state="unavailable";reason="checking";count=-1;verifiedKey=""}
    if(nKey && source===tr("Pacman session") && ["verified","incident","unavailable"].includes(state))
        route=nKey
    var copy={
      current:[reason==="empty"?tr("No pending updates"):tr("Up to date"),tr("No updates in the last check."),reason==="empty"?tr("View result"):tr("Check updates"),T.emerald,"✓"],
      pending:[count>0?(count===1?tr("Update pending"):tr("Updates pending")):tr("Update pending"),reason==="decision"?tr("Your answer is needed in the updater."):reason==="plan"?tr("The batch is ready for review."):tr("Compatibility not checked yet."),tr("Review"),T.pending,"↓"],
      updating:[tr("Updating"),p&&p.stage==="download"&&p.transfer==="paused"?tr("Download paused"):tr("Follow the current operation."),tr("View progress"),T.active,"↻"],
      verifying:[tr("Verifying"),tr("Checking the outcome."),tr("View verification"),T.lilac,"◇"],
      incident:[tr("Needs attention"),tr("The result needs review."),tr("Review issue"),T.issue,"!"],
      unavailable:[reason==="checking"?tr("Checking…"):tr("Check unavailable"),reason==="receipt"?tr("I can't confirm the result yet."):reason==="checking"?tr("Reading update evidence."):tr("No current reading is available."),reason==="receipt"?tr("View result"):reason==="checking"?tr("View check"):tr("Check updates"),T.muted,"?"],
      verified:[tr("Update verified"),tr("The recorded outcome is verified."),tr("View result"),T.emerald,"✓"]
    }[state]
    var evidence=count>=0?numberCopy(count):tr("No reliable total for this state.")
    // The verified receipt is never a new inventory. If there is a current
    // inventory, show it as a separate fact in details, not as success.
    if(state==="verified" || reason==="empty")evidence=tr("Verification receipt available.")
    if(reason==="empty" && (n.unconfirmedServices>0||n.pendingServices>0))
        evidence+=" · "+tr("Services not checked")
    return {state:state,title:copy[0],subtitle:copy[1],action:copy[2],color:copy[3],glyph:copy[4],count:count,
      route:route,source:source,phase:phase,evidence:evidence,reason:reason,live:live,operationKey:operationKey,verifiedKey:verifiedKey,
      inventory:c>=0?numberCopy(c):"",accessTitle:count>0?numberCopy(count)+". "+copy[0]:copy[0]}
}
