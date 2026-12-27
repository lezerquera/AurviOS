.import org.kde.ki18n 1.0 as Kde
function initial() { return {batch:"",seq:0,stage:"idle",value:0,authorized:false,done:0,total:0,label:"",detail:"",notice:"",indeterminate:false} }
function integer(n) { return typeof n==="number" && Number.isSafeInteger(n) && n>=0 }
function feed(old,e) {
    if (!e || typeof e.batch!=="string" || !e.batch || !integer(e.seq) || e.seq!==old.seq+1 ||
            (old.batch && old.batch!==e.batch) || (old.stage==="result" && e.kind!=="reverified")) return old
    let s=Object.assign({},old,{batch:e.batch,seq:e.seq,indeterminate:false})
    if (e.kind==="plan" && old.stage==="idle" && integer(e.packages) && e.packages>0) {
        s.stage="plan"; s.total=e.packages; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Batch prepared"); s.detail=e.scope; s.manifest=e.manifest || ""; s.plan=Array.isArray(e.plan)?e.plan:[]
    } else if(e.kind==="authorized" && old.stage==="plan" && e.approvals===1 && old.manifest===e.manifest && e.manifest) {
        s.stage="start"; s.authorized=true; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update authorized"); s.detail=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "One authorization for the batch")
    } else if (old.authorized && e.kind==="download" && ["start","download"].includes(old.stage) &&
               integer(e.done) && e.done >= (old.received||0) &&
               (e.total==null || (integer(e.total) && e.total>0 && e.done<=e.total)) &&
               (!old.downloadTotal || !e.total || old.downloadTotal===e.total)) {
        s.stage="download"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Downloading"); s.received=e.done; s.downloadTotal=e.total || old.downloadTotal || 0
        s.value=s.downloadTotal ? 0.34*s.received/s.downloadTotal : old.value
        s.detail=s.downloadTotal ? e.done+" / "+s.downloadTotal+" bytes" : e.done+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " bytes · total unavailable")
        s.indeterminate=!s.downloadTotal
    } else if (old.authorized && e.kind==="transfer_state" && old.stage==="start" &&
               ["queued","downloading","paused","validating"].includes(e.phase) &&
               integer(e.done) && integer(e.total) && e.total>0 && e.done<=e.total) {
        s.stage="download"; s.transfer=e.phase
        s.label={queued:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Preparing download"),downloading:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Downloading"),paused:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Download paused"),validating:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verifying batch")}[e.phase]
        s.detail=(e.done/1048576).toFixed(1)+" / "+(e.total/1048576).toFixed(1)+" MiB"
        s.value=0.34*e.done/e.total
        s.indeterminate=e.phase==="validating" || e.phase==="queued"
    } else if (old.authorized && e.kind==="install" &&
               ["start","download","install"].includes(old.stage) && e.total===old.total &&
               integer(e.done) && e.done>=old.done && e.done<e.total && typeof e.package==="string" && e.package) {
        s.stage="install"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installing"); s.done=e.done
        s.value=Math.max(old.value,e.done===0 ? old.value : 0.34+0.52*e.done/e.total)
        s.detail=e.package+" · "+e.done+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " completed")
    } else if(old.authorized && e.kind==="alpm_package_done" &&
               ["start","install","hook"].includes(old.stage) && e.total===old.total &&
               e.done===old.done+1 && e.done<=old.total && old.plan.some(p=>p.name===e.package)) {
        s.stage="install"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installing"); s.done=e.done
        s.completedPackages=(old.completedPackages || []).concat([e.package])
        s.detail=e.done+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages completed")
        s.value=Math.max(old.value,0.34+0.52*e.done/e.total)
    } else if(old.authorized && e.kind==="alpm_task" && ["start","install","hook"].includes(old.stage) &&
               ["previa","durante","posterior"].includes(e.phase) && typeof e.task==="string" && e.task &&
               typeof e.finished==="boolean") {
        s.stage=e.finished?"install":"hook"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Task ")+e.phase
        s.detail=e.task; s.indeterminate=!e.finished
    } else if(e.kind==="installed" && old.stage==="install" && e.done===old.total && e.total===old.total) {
        s.stage="install"; s.done=e.done; s.value=0.86; s.detail=e.done+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages completed")
    } else if(e.kind==="hook" && ["install","hook"].includes(old.stage) && typeof e.task==="string" && e.task) {
        s.stage="hook"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Post-install task"); s.detail=e.task; s.indeterminate=true
    } else if(e.kind==="verify" && ["start","install","hook"].includes(old.stage) && e.label) {
        s.stage="verify"; s.label=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verifying"); s.detail=e.label; s.indeterminate=true
    } else if(((e.kind==="result" && old.stage==="verify") || (e.kind==="reverified" && old.stage==="result")) && e.total===old.total && integer(e.confirmed) &&
              e.confirmed<=e.total && ["partial","verified","failed","uncertain","stored"].includes(e.status) &&
              (e.status!=="verified" || (e.confirmed===e.total && !e.missing))) {
        s.stage="result"; s.label={partial:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Partial verification"),verified:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Update verified"),failed:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The update needs review"),uncertain:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result unverified"),stored:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Receipt saved")}[e.status]
        s.detail=e.confirmed+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " of ")+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " verified packages")
        s.resultStatus=e.status
        s.confirmed=e.confirmed
        // A later inventory read cannot establish how the transaction ended.
        if (e.kind==="result")
            s.packagesMatched=(e.status==="verified" || (e.status==="partial" &&
                ["Efecto de las tareas del sistema sin comprobar.","Effect of system tasks unverified."].includes(e.missing))) && e.confirmed===e.total
        s.missing=e.missing||""; s.notice=e.status==="stored"?"":e.status==="verified"?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Result"):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Needs attention")
        s.verificationPending=e.status==="stored"
        if (typeof e.label==="string") s.label=e.label
        if (typeof e.detail==="string") s.detail=e.detail
        if (typeof e.next_step==="string") s.nextStep=e.next_step
        if (integer(e.checks)) s.checks=e.checks
        if(e.status==="verified")s.value=1
    } else return old
    return s
}
function route(state,key) { return state.batch && state.batch===key && (state.authorized || state.stage==="plan") ? "update-batch" : "" }

