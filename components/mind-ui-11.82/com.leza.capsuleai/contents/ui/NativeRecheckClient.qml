import org.kde.ki18n
import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

Item {
    id: client
    visible: false
    property var result: ({})
    property string expected: ""
    property string request: ""
    property string source: ""
    property string problem: ""
    property string savedPath: ""
    readonly property bool busy: !!source
    signal received(var evidence)
    readonly property string dbus: "/usr/bin/timeout 12 /usr/bin/qdbus6 org.capsuleos.LocalUpdate /org/capsuleos/LocalUpdate org.capsuleos.LocalUpdate."
    function usable(id) { return typeof id==="string" && /^[0-9a-f]{32}$/.test(id) }
    function clear() { result=({}); problem=""; savedPath="" }
    function invoke(method,id) {
        if (busy || !["NativeLatestCase","NativeCase","NativeRecheck","NativeSaveSummary"].includes(method)) return false
        if (method!=="NativeLatestCase" && !usable(id)) return false
        expected=id||""; request=method; problem=""; savedPath=""
        source=dbus+method+(method==="NativeLatestCase"?"":" "+id)
        ds.connectSource(source); return true
    }
    function accept(value, method, id) {
        if (method==="NativeSaveSummary") {
            if (value && value.sessionId===id && typeof value.path==="string" && value.path.length<4096) { savedPath=value.path; return true }
            problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Could not save the local copy."); return false
        }
        if (!value || !Object.keys(value).length) {
            if (method==="NativeRecheck" || method==="NativeCase") problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "There is no recoverable evidence for this session in this boot.")
            return false
        }
        if (value.kind!=="native-recheck-v1" || !usable(value.sessionId) ||
                (id && value.sessionId!==id) ||
                !["verified","failed","unknown","running","cancelled","empty"].includes(value.transaction) ||
                !value.versions || !["verified","mismatch","blocked","timeout","unavailable","invalid","unknown","not_applicable"].includes(value.versions.state) ||
                !value.services || !["recovered","pending","failed","unverified","not_applicable","unknown"].includes(value.services.userdb) ||
                !["recovered","pending","failed","unverified","not_applicable","unknown"].includes(value.services.nsresource) ||
                !["valid","missing","mismatch","unknown"].includes(value.receipt) ||
                !Number.isFinite(value.checkedAt) || value.checkedAt<=0) {
            problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The received evidence is invalid for this session."); return false
        }
        if (result.sessionId===value.sessionId && value.checkedAt<result.checkedAt) return false
        result=value; received(value); return true
    }
    Plasma5Support.DataSource {
        id: ds; engine: "executable"; connectedSources: []
        onNewData: (name,data) => {
            disconnectSource(name)
            if (name!==client.source) return
            const method=client.request, id=client.expected
            client.source=""; client.request=""; client.expected=""
            if (data["exit code"]!==undefined && Number(data["exit code"])!==0) {
                client.problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The local check did not respond."); return
            }
            const raw=String(data.stdout||"")
            if (raw.length>65536) { client.problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The local response exceeds the evidence limit."); return }
            try { client.accept(JSON.parse(raw),method,id) }
            catch(e) { client.problem=KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Could not read local evidence for this session.") }
        }
    }
}
