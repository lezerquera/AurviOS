pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

// Capsule OS — configuration UI. The existing Aurora renderer is unchanged.
KCM.SimpleKCM {
    id: root
    property bool cfg_isEnabled
    readonly property color ink: "#EAF3FF"
    readonly property color muted: "#A4B5C8"
    readonly property color base: "#141C2A"
    readonly property color outline: "#667D93"

    ColumnLayout {
        width: root.availableWidth
        spacing: 14

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 166
            radius: 19
            color: root.base
            border.width: 1
            border.color: "#7892A9"
            clip: true
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 4
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#40FFA6" }
                    GradientStop { position: 0.35; color: "#4DD8FF" }
                    GradientStop { position: 0.68; color: "#A666FF" }
                    GradientStop { position: 1; color: "#FF66D9" }
                }
            }
            ColumnLayout {
                anchors { fill: parent; margins: 19; topMargin: 24 }
                spacing: 5
                Label { text: "AURVIOS / AURORA"; font.pixelSize: 11; font.letterSpacing: 2; color: "#79E9DF" }
                Label { text: "Motor visual Aurora"; font.pixelSize: 29; font.bold: true; color: root.ink }
                Label {
                    Layout.fillWidth: true
                    text: i18n("Aurora, contornos y geometría. Un escritorio con identidad propia.")
                    wrapMode: Text.WordWrap; color: root.muted
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    spacing: 8
                    Rectangle { width: 7; height: 7; radius: 4; color: root.cfg_isEnabled ? "#40FFA6" : "#ECA6A6" }
                    Label { text: root.cfg_isEnabled ? i18n("Motor activo") : i18n("Motor desactivado"); color: root.ink; font.pixelSize: 12 }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 106
            radius: 15; color: root.base
            border.width: 1; border.color: root.outline
            RowLayout {
                anchors.fill: parent; anchors.margins: 18
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    Label { text: i18n("Apariencia de AurviOS"); color: root.ink; font.bold: true; font.pixelSize: 16 }
                    Label { Layout.fillWidth: true; text: i18n("Activar los efectos visuales de las barras."); color: root.muted; wrapMode: Text.WordWrap }
                }
                Switch {
                    id: engineSwitch
                    checked: root.cfg_isEnabled
                    onToggled: root.cfg_isEnabled = checked
                    Accessible.name: i18n("Activar el motor visual Aurora")
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 122
            radius: 15; color: root.base
            border.width: 1; border.color: root.outline
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 17; spacing: 7
                RowLayout {
                    Label { text: i18n("Contornos por widget"); color: root.ink; font.bold: true; font.pixelSize: 16 }
                    Item { Layout.fillWidth: true }
                    Label { text: i18n("CONFIGURABLE"); color: "#40FFA6"; font.pixelSize: 10 }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: root.muted
                    text: i18n("En la sección Contornos puedes elegir cada widget y separar la superficie del borde.")
                }
                Label { text: i18n("Island y Orbe mantienen sus propios efectos."); color: "#79E9DF"; font.pixelSize: 12 }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 134
            radius: 15; color: root.base
            border.width: 1; border.color: root.outline
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 17; spacing: 7
                RowLayout {
                    Label { text: i18n("Alineación inteligente"); color: root.ink; font.bold: true; font.pixelSize: 16 }
                    Item { Layout.fillWidth: true }
                    Label { text: i18n("EN DESARROLLO"); color: "#FFCD86"; font.pixelSize: 10 }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    color: root.muted
                    text: i18n("El anclaje de Island y Orbe requiere una disposición estable del panel. No está activado: evitamos simular un centrado inexistente.")
                }
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.disabledTextColor
            font.pixelSize: 11
            text: i18n("Incluye tecnología derivada de Panel Colorizer, de Luis Bocanegra (GPL-3.0).")
        }
        Item { Layout.fillHeight: true }
    }
}
