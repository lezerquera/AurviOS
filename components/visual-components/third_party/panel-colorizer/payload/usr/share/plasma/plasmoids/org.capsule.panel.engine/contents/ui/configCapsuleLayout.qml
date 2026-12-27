pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

// Only an honest informational surface: no fake enabled flag or layout changes.
KCM.SimpleKCM {
    id: root
    ColumnLayout {
        width: root.availableWidth
        spacing: 14
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 130; radius: 17
            color: "#141C2A"; border.width: 1; border.color: "#6D92A5"
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18
                Label { text: i18n("Disposición de barras"); color: "#EAF3FF"; font.pixelSize: 22; font.bold: true }
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#A4B5C8"
                    text: i18n("El centro de Island y Orbe debe ser independiente del número de iconos y de la escala del monitor.") }
                Label { text: i18n("Estado: anclaje estructural pendiente de implementación"); color: "#FFCD86" }
            }
        }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap
            text: i18n("Motor visual Aurora todavía no administra la geometría del panel. Por seguridad, esta página no cambia espaciadores, contenedores ni monitores.") }
        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap
            text: i18n("La función se habilitará únicamente tras verificar un anclaje estable en Plasma con adición de iconos, cambios de escala y desbordamiento.") }
        Item { Layout.fillHeight: true }
    }
}
