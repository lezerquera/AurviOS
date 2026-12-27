import org.kde.ki18n
import QtQuick
import QtQuick.Controls
AbstractButton {
    id: entry
    property var evidence: ({stage:"idle",authorized:false,value:0})
    property color orbTone: "#75e5ff"
    property bool reducedMotion: false
    property bool frameless: false
    property bool tight: false
    signal openBatch(string batch)
    visible: !!evidence.authorized
    Accessible.name: (evidence.label || "") + KI18n.i18nd("plasma_applet_com.leza.capsuleisland", ". Return to the update batch")
    onClicked: if(evidence.batch) openBatch(evidence.batch)
    contentItem: Item {
        implicitWidth: 142; implicitHeight: 39
        Text {
            x: 11; y: 5; width: parent.width-22; elide: Text.ElideRight
            color: entry.evidence.notice===KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Needs attention") ? "#ffce88" : "#e1f4fa"
            font.pixelSize: 11; font.weight: Font.DemiBold; text: entry.tight ? (({"plan":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Review batch"),"start":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Authorized"),"download":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Download"),"install":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installation"),"hook":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Task"),"verify":KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Verification"),"result":entry.evidence.notice===KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Result")?KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Verified"):KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Review")})[entry.evidence.stage] || "") : (entry.evidence.label || "")
        }
        UpdateProgressTrack {
            x: 11; y: 20; width: parent.width-22; height: 12
            compact: true; reducedMotion: entry.reducedMotion; orbTone: entry.orbTone; evidence: entry.evidence
        }
    }
    background: Rectangle {
        radius: height/2; color: entry.frameless ? "transparent" : "#0d1522"; border.width: entry.activeFocus ? 2 : entry.frameless ? 0 : 1
        border.color: entry.hovered || entry.activeFocus ? entry.orbTone : "#50687d"
    }
}

