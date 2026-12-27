.pragma library
.import org.kde.ki18n 1.0 as Kde
// Pure copy policy. All predicates originate in existing evidence models.
function greeting(hour, displayName) {
    var raw = String(displayName || "").trim()
    var name = raw.replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069]/g,"").trim().split(/\s+/)[0].slice(0,48)
    var salutation = hour >= 5 && hour < 12 ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Good morning") : hour >= 12 && hour < 19 ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Good afternoon") : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Good evening")
    return salutation + (name ? ", " + name : "") + "."
}
function describe(s) {
    if (s.attention)
        return {headline:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I found something that needs your attention."), summary:s.proposal + Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", ". I'll help you check it before taking action.")}
    if (!s.fresh || !s.observed)
        return {headline:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I don't have a recent reading yet."), summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I can check your device locally without changing anything.")}
    // A closed episode is a historical observation, never a current alert.
    if (!s.enough)
        return {headline:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I haven't found any issues that need your attention in the checks I've made."),
                summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I still have a few checks pending.")}
    if (s.tracked)
        return {headline:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I don't see anything that needs your attention right now."), summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I'm keeping an eye on the changes I've observed.")}
    return {headline:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I've checked your device. You can rest easy."),summary:""}
}
function updates(count, projection) {
    if (projection) {
        if (projection.stage === "plan")
            return {visible:true,heading:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I have an update batch ready for review."),summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can review its plan and checks before deciding."),action:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review signed batch")}
        if (["start","download","install","hook","verify"].indexOf(projection.stage)>=0)
            return {visible:true,heading:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I'm following the update."),summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can return to the same batch and check its progress."),action:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View update in progress")}
        return {visible:true,heading:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I've kept the update receipt."),summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can review the recorded result and what still needs checking."),action:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View update receipt")}
    }
    if (count > 0)
        return {visible:true,heading:count===1?Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I found 1 update in the last check."):Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I found ")+count+Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", " updates in the last check."),summary:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "I've saved the list; I haven't checked whether they can be installed together yet."),action:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review saved updates")}
    return {visible:false,heading:"",summary:"",action:""}
}
