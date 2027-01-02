import org.kde.ki18n
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls
import org.kde.plasma.plasma5support as Plasma5Support
import org.capsuleos.nativepacman 1.0

ColumnLayout {
    id: activity
    signal caseSelected(string key)
    NativeSessionView {
        id: source
        onChanged: if (snapshot.state!=="running") activity.refresh()
        onHistoryAvailable: activity.refresh()
    }
    property var rows: []
    property string historySource: ""
    function refresh() {
        if (!source.available || historySource) return
        historySource="/usr/bin/timeout 12 /usr/bin/qdbus6 org.capsuleos.LocalUpdate /org/capsuleos/LocalUpdate org.capsuleos.LocalUpdate.NativeHistory"
        historyReader.connectSource(historySource)
    }
    Plasma5Support.DataSource {
        id:historyReader
        engine:"executable"
        connectedSources:[]
        onNewData:(name,data)=>{
            if(name!==activity.historySource || data["exit code"]===undefined)return
            disconnectSource(name);activity.historySource=""
            if(Number(data["exit code"])!==0)return
            try {
                const value=JSON.parse(String(data.stdout||"[]"))
                if(Array.isArray(value)&&value.length<=12)activity.rows=value.filter(r=>r && /^[a-f0-9]{32}$/.test(r.sessionId))
            }catch(e){}
        }
    }
    Component.onCompleted: refresh()
    Repeater {
        model: activity.rows
        ColumnLayout {
            required property var modelData
            Layout.fillWidth:true
            Text {
            objectName: "nativeReceipt"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            font.pixelSize: 15
            color: "#def7fa"
            text: {
                const r=parent.modelData
                const labels={done:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Changes compared"),empty:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No changes"),error:"Error",partial:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Error with changes"),cancel:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Installation rejected"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Unconfirmed")}
                if (!r || !Object.prototype.hasOwnProperty.call(labels,r.phase) || !Number.isSafeInteger(r.time) || r.time<=0 ||
                    !Number.isInteger(r.count) || !(r.phase==="done" ? r.count>0 && r.count<=99999 : r.count===0)) return ""
                const validTime=t=>Number.isSafeInteger(t)&&t>0
                const fmt=t=>Qt.formatDateTime(new Date(t*1000),"dd/MM/yyyy hh:mm:ss")
                const when=validTime(r.startedAt)?(KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Start: ")+fmt(r.startedAt)+(validTime(r.finishedAt)&&r.finishedAt>=r.startedAt?KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · End: ")+fmt(r.finishedAt):KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · End unconfirmed"))):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Log: ")+fmt(r.time)
                return when+" · Pacman · "+(r.notStarted===true && r.phase==="error" && r.count===0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Not started") : labels[r.phase])+
                    (r.count ? " · "+r.count+(r.count===1 ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", " package") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", " packages")) : "")+
                    (({missing:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Receipt unavailable"),mismatch:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Receipt mismatch"),unknown:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Receipt unconfirmed")})[r.receipt]||"")+
                    (({recovered:r.historicalUserdbRecovery===true?KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · User Database Manager recovery verified in an earlier boot"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · User Database Manager recovered and verified"),
                       pending:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · User Database Manager diagnosis pending"),
                       failed:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · User Database Manager recovery unconfirmed"),
                       unverified:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · User Database Manager status unverified")})[r.userdb] || "")+
                    (({recovered:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Namespace Resource Manager recovered; registry query verified"),
                       pending:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Namespace Resource Manager diagnosis pending"),
                       failed:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Namespace Resource Manager recovery unconfirmed"),
                       unverified:KI18n.i18nd("plasma_applet_com.leza.capsuleai", " · Namespace Resource Manager status unverified")})[r.nsresource] || "")
            }
            }
            Button {
                visible:typeof parent.modelData.sessionId==="string" && /^[0-9a-f]{32}$/.test(parent.modelData.sessionId)
                text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check this operation")
                onClicked:activity.caseSelected(parent.modelData.sessionId)
            }
        }
    }
}
