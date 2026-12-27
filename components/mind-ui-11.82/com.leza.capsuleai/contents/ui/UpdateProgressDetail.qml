import org.kde.ki18n
import QtQuick
import QtQuick.Layouts
import org.capsuleos.localupdate 1.0
import "FichaEvidence.js" as Simple
Item {
    id: pane
    property var evidence: ({stage:"idle"})
    property bool decisionOpen: false
    property string reviewedManifest: ""
    readonly property bool completePlan: evidence.stage === "plan" &&
        /^[0-9a-f]{64}$/.test(evidence.manifest || "") &&
        Array.isArray(evidence.plan) && evidence.plan.length > 0 &&
        evidence.plan.length === evidence.total &&
        evidence.plan.every(row => row && typeof row.name === "string" && !!row.name &&
            typeof row.before === "string" && !!row.before && typeof row.after === "string" && !!row.after)
    property bool allowRecheck: false
    readonly property var simpleResult: Simple.update(evidence, allowRecheck)
    property bool approvalInFlight: false
    property bool approvalUnconfirmed: false
    signal authorizeLabUpdate()
    UpdateSession { id: recheck }
    onEvidenceChanged: {
        if(evidence.stage!=="plan" || (decisionOpen && evidence.manifest!==reviewedManifest)) {
            decisionOpen=false
            detailList.detailsOpen=false
        }
    }
    readonly property bool needsAttention: !!evidence.notice && ["Requiere atención","Needs attention"].includes(evidence.notice)
    implicitHeight: body.implicitHeight+10
    readonly property string decision: evidence.stage==="result" ?
        (evidence.verificationPending ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "You can check the current state of the same batch.") :
         needsAttention ? (evidence.nextStep || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review the receipt. Rechecking only reads the batch.")) :
            KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No further decision is required. The batch was verified.")) :
        (evidence.authorized ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Authorization recorded · no further decision needed") :
         approvalInFlight ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Waiting for system authorization. The batch remains open here.") :
         approvalUnconfirmed ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The request was not confirmed. If you canceled it, another was not sent.") : "")
    ColumnLayout {
        id: body
        anchors.left: parent.left; anchors.right: parent.right
        spacing: 9
        FichaResolucion {
            Layout.fillWidth: true
            visible: !!pane.simpleResult
            sheet: pane.simpleResult || ({})
            onRequested: (id, ref) => {
                if (pane.visible && pane.allowRecheck && id === "reverify" && ref.batch === pane.evidence.batch && ref.manifest === pane.evidence.manifest)
                    recheck.reverify(ref.batch,ref.manifest)
            }
        }
        Text { visible: !pane.simpleResult; Layout.fillWidth: true; text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Full update"); color: "#e3f5fc"; font.pixelSize: 23; font.weight: Font.DemiBold }
        Text { visible: !pane.simpleResult; Layout.fillWidth: true; text: pane.evidence.label || ""; color: pane.needsAttention ? "#ffd394" : "#9bdae6"; font.pixelSize: 22; font.weight: Font.DemiBold }
        Text { visible: !pane.simpleResult; Layout.fillWidth: true; wrapMode: Text.Wrap; color: "#dbeef6"; font.pixelSize: 17; text: pane.evidence.detail || "" }
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: "#9cb7c7"; font.pixelSize: 14
            visible: !!text && !pane.simpleResult
            text: pane.evidence.stage==="hook" ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "No percentage. The latest verified progress is retained.") :
                  pane.evidence.stage==="result" ? (pane.evidence.missing || KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Versions and file checksums verified.")) : ""
        }
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
            color: pane.needsAttention ? "#ffd394" : "#9cb7c7"; font.pixelSize: 14
            visible: !pane.simpleResult && !!text
            text: pane.decision
        }
        ChatButton {
            visible: pane.completePlan && !pane.decisionOpen
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Review updates")
            onClicked: {
                pane.reviewedManifest = pane.evidence.manifest
                detailList.detailsOpen = false
                pane.decisionOpen = true
            }
        }
        Text {
            visible: pane.completePlan && pane.decisionOpen
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
            text: "Huella del plan exacto · " + (pane.evidence.manifest || "")
            color:"#ffd394"
        }
        RowLayout {
            visible: pane.completePlan && pane.decisionOpen
            ChatButton {
                text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Install updates")
                Accessible.name: text
                enabled: !pane.approvalInFlight && pane.reviewedManifest===pane.evidence.manifest
                onClicked: pane.authorizeLabUpdate()
            }
            ChatButton { text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Cancel"); enabled: !pane.approvalInFlight; onClicked:pane.decisionOpen=false }
        }
        Text {
            Layout.fillWidth:true; wrapMode:Text.Wrap; textFormat:Text.PlainText
            visible: pane.completePlan && pane.decisionOpen && detailList.detailsOpen
            text: (pane.evidence.plan || []).map(x=>x.name+" · "+x.before+" → "+x.after).join("\n")
            color:"#b5ccd5"
        }
        ChatButton {
            id: detailList
            visible: pane.completePlan && pane.decisionOpen
            property bool detailsOpen: false
            text: (detailsOpen ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide the ") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View the ")) + pane.evidence.total + " cambios"
            onClicked: detailsOpen=!detailsOpen
        }
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; color: "#ffd394"
            visible: recheck.preparation==="control_failed" && !!pane.evidence.transfer
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "The control was not applied. Check status before trying again.")
        }
        Text {
            Layout.fillWidth: true; wrapMode: Text.Wrap; textFormat: Text.PlainText
            visible: pane.evidence.transfer === "paused"
            color: "#dbeef6"
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Nothing was installed. When the connection returns, you can resume with the files already downloaded.")
        }
        RowLayout {
            visible: ["queued","downloading","paused","validating"].includes(pane.evidence.transfer || "")
            ChatButton {
                visible: pane.evidence.transfer==="paused"
                text: "Reanudar descarga"
                onClicked: recheck.control(pane.evidence.batch,pane.evidence.manifest,"resume")
            }
            ChatButton {
                text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Cancel update")
                onClicked: recheck.control(pane.evidence.batch,pane.evidence.manifest,"cancel")
            }
        }
        ChatButton {
            visible: pane.evidence.stage==="result" && !pane.simpleResult
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verify again")
            onClicked: recheck.reverify(pane.evidence.batch, pane.evidence.manifest)
        }
        Text {
            visible: false
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Verification readings: ") + (pane.evidence.checks || 0)
            color:"#9cb7c7"
        }
        UpdateActivity {
            Layout.fillWidth: true
            evidence: pane.evidence
        }
    }
}

