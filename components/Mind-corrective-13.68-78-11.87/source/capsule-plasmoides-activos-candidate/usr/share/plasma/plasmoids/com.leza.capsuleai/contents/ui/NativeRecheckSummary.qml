import org.kde.ki18n
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: card
    property var evidence: ({})
    property string problem: ""
    property string savedPath: ""
    property bool busy: false
    property bool canRecheck: false
    property bool expanded: false
    signal recheck()
    signal save()
    readonly property var services: evidence.services || ({})
    readonly property string safeSummary: typeof evidence.summary==="string"?evidence.summary.slice(0,12000):""
    readonly property string obstacle: typeof evidence.next==="string"?evidence.next.slice(0,600):""
    readonly property bool verifiedTransaction: evidence.transaction==="verified" && evidence.exitCode===0
    spacing: 6
    RowLayout {
        Layout.fillWidth: true
        Button {
            objectName:"recheckNativeCase"
            text:card.busy?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checking…"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check again")
            enabled:card.canRecheck&&!card.busy
            Accessible.description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Check the same session, without reinstalling or requesting privileges.")
            onClicked:card.recheck()
        }
        Button {
            objectName:"previewNativeSummary"
            text:card.expanded?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide summary"):KI18n.i18nd("plasma_applet_com.leza.capsuleai", "View local summary")
            enabled:!!card.safeSummary
            onClicked:card.expanded=!card.expanded
        }
        Item { Layout.fillWidth:true }
    }
    Label {
        objectName:"nativeRecheckObstacle"
        Layout.fillWidth:true; visible:!!text
        text:card.problem || card.obstacle
        wrapMode:Text.Wrap; textFormat:Text.PlainText
        color:"#b8d5e1";font.pixelSize:13
    }
    Label {
        objectName:"nativeRecheckFreshness"
        visible:!!card.evidence.checkedAt
        Layout.fillWidth:true; wrapMode:Text.Wrap
        text:visible?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Checked: ")+Qt.formatDateTime(new Date(card.evidence.checkedAt*1000),"dd/MM/yyyy hh:mm:ss"):""
        color:"#9cb6c9";font.pixelSize:11
    }
    ColumnLayout {
        visible:card.expanded && !!card.safeSummary
        Layout.fillWidth:true
        ScrollView {
            Layout.fillWidth:true; Layout.preferredHeight:150;clip:true
            TextArea {
                objectName:"nativeSummaryPreview"
                text:card.safeSummary; textFormat:TextEdit.PlainText; readOnly:true
                selectByMouse:true;wrapMode:TextEdit.Wrap;color:"#daeaf2";font.pixelSize:12
                background:Rectangle {color:"#102332";radius:8;border.color:"#415c6e"}
            }
        }
        Button {
            objectName:"saveNativeSummary";text:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Save local copy")
            enabled:!card.busy && !!card.safeSummary && card.canRecheck
            Accessible.description:KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Save only the previewed summary in Downloads or the home folder. It is not sent.")
            onClicked:card.save()
        }
        Label {
            objectName:"nativeSummarySavedPath"
            Layout.fillWidth:true;visible:!!card.savedPath
            text:visible?KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Local copy: ")+card.savedPath:""
            textFormat:Text.PlainText;wrapMode:Text.WrapAnywhere;color:"#7be9ca"
        }
    }
}
