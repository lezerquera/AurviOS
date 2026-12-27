.pragma library
.import org.kde.ki18n 1.0 as Kde
function resumenBT(r) {
    const b = r && r.bluetooth
    const texto = (x, alt) => typeof x === "string" && x.trim() ? x.trim() : alt
    const n = x => Number.isSafeInteger(x) && x >= 0 ? String(x) : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "no data available")
    if (!b || typeof b !== "object") return Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "A Bluetooth reading is missing")
    const estado = b.connected === true ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Connection observed") :
        b.connected === false ? "Desconectado" : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Status unconfirmed")
    return [texto(b.label,"Dispositivo Bluetooth") + " · " + estado,
        Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Link interruptions: ") + n(b.technical_cuts) + " · vinculados al audio: " + n(b.linked_cuts),
        texto(r.message,"")].filter(Boolean).join("\n")
}
function historyRows(report) {
    if (!report || !Array.isArray(report.bluetooth_activity)) return []
    return report.bluetooth_activity.filter(r => r && typeof r.key==="string" &&
            /^bluetooth:[a-z]{32}:[0-9]{1,10}$/.test(r.key) &&
            typeof r.alias==="string" && r.alias.length>0 &&
            Number.isFinite(r.opened_at) && Number.isFinite(r.observed_at) &&
            Number.isSafeInteger(r.episode) && r.episode>=0 &&
            Number.isSafeInteger(r.revision) && r.revision>=0 &&
            r.actions===false && r.active===false).slice(0,32)
}
function decisionLabel(r) {
    return r.decision==="discard" ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Notice dismissed") : r.decision==="postpone" ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Snoozed") : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Observation recorded")
}
function statusLabel(r) {
    return r.technical==="ok" ? "Ruta observada recuperada" : r.technical==="alert" ? "Impacto observado; resultado no confirmado" : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Technical status unconfirmed")
}
