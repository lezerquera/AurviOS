import org.kde.ki18n
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: card
    required property var sheet
    property bool busy: false
    signal requested(string id, var target)
    spacing: 10
    Label {
        Layout.fillWidth: true; text: card.sheet.area || ""; font.pixelSize: 13; font.letterSpacing: 1
        color: "#9acee5"; textFormat: Text.PlainText
        Accessible.role: Accessible.Heading
    }
    Label {
        Layout.fillWidth: true; text: card.sheet.title || ""; wrapMode: Text.Wrap
        textFormat: Text.PlainText; font.pixelSize: 24; font.weight: Font.DemiBold; color: "#f0f8ff"
        Accessible.role: Accessible.Heading
    }
    Label {
        Layout.fillWidth: true; text: card.sheet.meaning || ""; wrapMode: Text.Wrap
        textFormat: Text.PlainText; font.pixelSize: 17; color: "#d5e8f2"
    }
    Label {
        Layout.fillWidth: true; text: card.sheet.guidance || ""; wrapMode: Text.Wrap
        textFormat: Text.PlainText; font.pixelSize: 16; color: "#b8d2e1"
    }
    Button {
        id: primary
        visible: !!card.sheet.action; enabled: !card.busy; text: visible ? card.sheet.action.label : ""
        implicitHeight: 44; implicitWidth: buttonLabel.implicitWidth+30
        focusPolicy: Qt.StrongFocus
        onClicked: if(card.sheet.action) card.requested(card.sheet.action.id,card.sheet.action.target)
        contentItem: Label { id:buttonLabel; text:primary.text; color:"#eef8ff"; font.pixelSize:15; horizontalAlignment:Text.AlignHCenter; verticalAlignment:Text.AlignVCenter }
        background: Rectangle { color:primary.down?"#2a4a60":"#1b3b50"; border.width:primary.visualFocus?2:1; border.color:primary.visualFocus?"#a0f3f0":"#58859f"; radius:8 }
    }
    ToolButton {
        id: technical
        visible: !!card.sheet.technical
        property bool open: false
        text: open ? KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Hide measurements") : KI18n.i18nd("plasma_applet_com.leza.capsuleai", "How we know")
        onClicked: open=!open
        Accessible.description: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Show technical information without making changes")
        implicitHeight: 40
        implicitWidth: techLabel.implicitWidth + 12
        focusPolicy: Qt.StrongFocus
        contentItem: Label {
            id: techLabel; text: technical.text; color: "#adccdd"; font.pixelSize: 14
            font.underline: technical.hovered || technical.visualFocus
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            color: technical.down ? "#203b4e" : "transparent"
            border.width: technical.visualFocus ? 1 : 0; border.color: "#a0f3f0"; radius: 5
        }
    }
    Label {
        Layout.fillWidth: true; visible: technical.open; text: card.sheet.technical || ""; wrapMode: Text.Wrap
        textFormat: Text.PlainText; font.pixelSize: 14; color: "#b8d2e1"
    }
}
