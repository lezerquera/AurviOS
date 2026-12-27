.pragma library
.import org.kde.ki18n 1.0 as Kde
function text(value) { return typeof value === 'string' ? value.trim() : '' }
function number(value) { return typeof value === 'number' && isFinite(value) }
function project(value) {
    var v = value && typeof value === 'object' ? value : {}
    var state = text(v.state)
    var working = ['thinking','working','retrying','executing','streaming','consulting','observing','waiting','waiting_approval'].indexOf(state) >= 0
    var label = working ? ({waiting:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Waiting"),waiting_approval:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Needs approval"),retrying:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Retrying"),streaming:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Preparing response")})[state] || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "In progress")
        : ({completed:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Completed"),failed:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Not completed"),incomplete:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Unconfirmed"),cancelled:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Interrupted"),warning:Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Warning")})[state] || ''
    var metric = v.metric && number(v.metric.value) && text(v.metric.unit)
        ? {value:v.metric.value,unit:text(v.metric.unit),context:text(v.metric.context)} : null
    var fraction = v.progress && number(v.progress.fraction) && v.progress.fraction >= 0 && v.progress.fraction <= 1
        ? v.progress.fraction : null
    return {source:text(v.source),origin:text(v.origin),title:text(v.title),summary:text(v.summary),state:state,
        label:label,working:working,metric:metric,fraction:fraction,progress:{fraction:fraction},
        kind:working ? 'progress' : metric ? 'metric' : 'status',
        mark:working ? '•' : ({completed:'✓',failed:'!',incomplete:'?',cancelled:'–',warning:'!'})[state] || '',
        color:state==='failed' ? '#EAA6AC' : state==='warning' || state==='incomplete' ? '#E5C38A' : '#A1DDCF'}
}
function notice(value) {
    var v = value || {}
    return project({source:text(v.lastApp) || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Notification"),origin:v.lastOrigin,title:text(v.lastTitle) || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Untitled"),summary:v.lastBody})
}
function activity(source,state,summary,title) {
    var name=text(source) || 'Capsule'
    return project({source:name,state:state,summary:text(summary) || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "No additional details"),title:text(title)===name ? '' : title})
}
