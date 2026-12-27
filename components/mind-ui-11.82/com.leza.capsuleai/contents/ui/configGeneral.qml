import org.kde.ki18n
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Item {
    property alias cfg_chatCommand: cmdField.text
    property alias cfg_soundEnabled: soundCheck.checked

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 16
        spacing: 8

        Label { text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Chat command"); font.weight: Font.DemiBold }

        TextField {
            id: cmdField
            Layout.fillWidth: true
            placeholderText: "capsule-agent"
        }

        Label {
            Layout.fillWidth: true
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Agent command. The prompt is passed as a quoted argument and the response is read from standard output. Defaults to capsule-agent (local agent with Spark 1.3).")
            wrapMode: Text.WordWrap
            opacity: 0.65
        }

        CheckBox {
            id: soundCheck
            text: KI18n.i18nd("plasma_applet_com.leza.capsuleai", "Sound when opening the panel")
            checked: true
        }

        Item { Layout.fillHeight: true }
    }
}
