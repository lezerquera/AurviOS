.import org.kde.ki18n 1.0 as Kde
// Solo presentación de hechos tipados. No ejecuta ni autoriza.
function sheet(area,title,meaning,guidance,technical,id,label,binding) {
    return {area:area,title:title,meaning:meaning,guidance:guidance,technical:technical||"",
        action:id?{id:id,label:label,target:binding||{}}:null}
}
function storage(result,opts,busy,exactPulse,closed) {
    const r=result||{}, data=r.data||{}, rows=Array.isArray(data.findings)?data.findings:[]
    const area=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Files and disk")
    const summary=String(r.answer||"")
    if (busy) return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind is checking the disk"),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "It is reading device data."),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "It will not change or delete files."),"")
    const has=id=>(opts||[]).some(o=>o.id===id&&o.available===true)
    const recovery=rows.find(o=>o.id==="recovery")
    const window=rows.find(o=>o.id==="io_window")
    const tech=[summary,...rows.filter(o=>["io_window","io_coverage","io_impact","io_operation"].includes(o.id) && o.value).map(o=>o.value)].filter(Boolean).join("\n")
    if (closed && recovery && recovery.state==="improved")
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The disk is responding normally again"),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A recent measurement showed less waiting and Vigía closed this same notice."),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "For now, you do not need to do anything."),tech)
    if (recovery && recovery.state==="improved")
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Wait decreased"),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The new measurement was better. Vigía has not yet confirmed that the notice ended."),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can keep using your device. Check again if you notice slowness."),tech,
            has("verify-io")?"verify-io":null,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again"))
    if (exactPulse && has("open-vigia"))
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The device had a responsiveness interruption"),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "It coincided with disk wait, but that does not identify the cause."),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can review the notice recorded by Vigía. No application will be closed."),tech,"open-vigia",Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "See what stopped responding"))
    if ((recovery && recovery.state==="persisting") || (window && window.state==="warning"))
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Opening files may take longer than usual"),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The disk is making some tasks wait. We do not yet know what caused it."),
            Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "If slowness continues, check whether the wait persists. You do not need to close programs or delete files."),tech,
            has("verify-io")?"verify-io":null,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check if it is still slow"))
    return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "We cannot confirm that the wait is over"),
        Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A reading comparable to the earlier notice is missing."),Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can check again without changing the device."),tech,
        "storage-window",Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the disk"))
}
function update(p,allowRecheck) {
    if (!p || p.stage!=="result") return null
    const area=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Updates")
    const technical=[p.detail,p.missing].filter(Boolean).join("\n")
    if (["No se inició la instalación","Installation did not start"].includes(p.label))
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Nothing was installed"),
            p.missing || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind could not prepare the full batch."),
            p.nextStep || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the cause before checking for updates again."),
            technical)
    const bound=p.authorized===true && /^[a-f0-9]{32}$/.test(p.batch || "") &&
        /^[a-f0-9]{64}$/.test(p.manifest || "")
    const ref={batch:p.batch, manifest:p.manifest}
    const action=allowRecheck && bound ? "reverify" : ""
    const hint=action ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The comparison only reads inventory.") : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can check this batch again in Activity.")
    if (["La instalación se interrumpió","Installation was interrupted"].includes(p.label))
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installation was interrupted"),
            p.missing || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "It is not possible to confirm which changes were applied."),
            p.nextStep || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Do not start another installation. Review this receipt before deciding how to recover."),
            technical,action,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the same batch"),ref)
    const n=p.total
    const completed=p.completedPackages || []
    const matched=bound && p.packagesMatched===true && Number.isSafeInteger(n) && n>0 && n<=500 &&
        p.done===n && p.confirmed===n && Array.isArray(p.plan) && p.plan.length===n &&
        Array.isArray(completed) && completed.length===n && new Set(completed).size===n &&
        p.plan.every(row=>row && typeof row.name==="string" && !!row.name && completed.includes(row.name)) &&
        new Set(p.plan.map(row=>row.name)).size===n
    if (matched && p.resultStatus==="verified" && !p.missing)
        return sheet(area,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Your update was verified"),n===1?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind verified the installed package."):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Aurvi Mind verified the ")+n+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " installed updates."),
            Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You do not have to repeat the operation. The receipt remains in Activity."),technical)
    if (matched && p.resultStatus==="partial")
        return sheet(area,n===1?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "1 package updated"):n+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages updated"),
            p.missing || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The effect of system tasks still needs checking."),hint,technical,action,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again"),ref)
    return sheet(area,p.verificationPending?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Receipt saved"):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The result is not fully verified yet"),
        p.missing || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The resulting system state still needs comparison."),bound ? hint : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the receipt details."),
        technical,action,Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again"),ref)
}
