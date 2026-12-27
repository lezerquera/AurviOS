.import org.kde.ki18n 1.0 as Kde
function describe(rows) {
    let a={packages:[],task:null,tasks:[],checks:[],log:[],downloading:false}
    for(const e of rows) {
        let summary=""
        switch(e.kind) {
        case "plan":
            if(Array.isArray(e.plan)) a.packages=e.plan.map(p=>({name:p.name,fromVersion:p.fromVersion||p.before,toVersion:p.toVersion||p.after,state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pending")}))
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Plan captured · ")+e.packages+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " packages");break
        case "authorized":
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Authorization recorded once");break
        case "transfer_state":
            summary={queued:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Download queued"),downloading:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Download"),paused:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Download paused"),validating:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pre-verification")}[e.phase]+" · "+e.done+" / "+e.total+" bytes";break
        case "download":
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Download · ")+e.done+(e.total?" / "+e.total:"")+" bytes";break
        case "install":
            a.packages=a.packages.map((p,i)=>Object.assign({},p,{state:(Array.isArray(e.completed)?e.completed.includes(p.name):i<e.done)?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed"):p.name===e.package?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "In progress"):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pending")}))
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installation · ")+e.package+" · "+e.done+"/"+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " completed");break
        case "alpm_package_done":
            a.packages=a.packages.map(p=>p.name===e.package?Object.assign({},p,{state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed")}):p)
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed ")+e.package+" · "+e.done+"/"+e.total;break
        case "alpm_task":
            if(!e.finished) {
                a.task={name:e.task,phase:e.phase,state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "In progress · no percentage")}
                a.tasks.push(a.task)
            } else if(a.task && a.task.name===e.task) a.task.state=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Finished · effect unverified")
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Task ")+e.phase+" · "+e.task+(e.finished?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " · finished"):"");break
        case "installed":
            a.packages=a.packages.map((p,i)=>Object.assign({},p,{state:i<e.done?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed"):p.state}))
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "ALPM confirmed ")+e.done+"/"+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " installations");break
        case "hook":
            a.task={name:e.task,state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Stage announced · no percentage")}
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Post-install task announced · ")+e.task;break
        case "verify":
            if(a.task && !a.tasks.length)a.task.state=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pending verification")
            a.checks=[{label:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed versions"),state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Check in progress")},{label:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installed file checksums"),state:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Check in progress")}]
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Verification · ")+e.label;break
        case "reverified":
        case "result":
            if(a.task && !a.tasks.length)a.task.state=e.status==="verified"?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checked"):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Not verified")
            a.checks=Array.isArray(e.assertions)?e.assertions:Array.isArray(e.checks)?e.checks:[]
            summary=Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Result · ")+e.confirmed+"/"+e.total+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " packages checked")+(e.missing?" · "+e.missing:"");break
        }
        a.log.push("#"+e.seq+"  "+summary+(e.source?"  ["+e.source+"]":""))
        if(e.technical)a.log.push("      "+e.technical)
    }
    return a
}
