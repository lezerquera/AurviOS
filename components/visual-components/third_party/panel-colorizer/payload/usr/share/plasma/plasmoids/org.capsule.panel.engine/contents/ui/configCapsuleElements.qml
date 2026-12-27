pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import org.kde.kcmutils as KCM
import org.kde.kirigami as Kirigami

KCM.SimpleKCM {
    id: root
    property string cfg_panelWidgets
    property string cfg_capsuleVisualExclusions
    property string cfg_capsuleBorderExclusions
    property bool cfg_capsuleProtectSpacers
    property var widgets: []
    property bool initializing: true
    readonly property color ink: "#EAF3FF"
    readonly property color muted: "#A4B5C8"
    readonly property color base: "#141C2A"

    function parseWidgets(jsonText) {
        try { const o = JSON.parse(jsonText); return Array.isArray(o.widgets) ? o.widgets : []; }
        catch(e) { return []; }
    }
    function excluded(data, widget) {
        return data.some(item => item.id === widget.id && item.name === widget.name && item.excluded === true);
    }
    function setExclusion(key, widget, value) {
        let items = parseWidgets(key === "surface" ? cfg_capsuleVisualExclusions : cfg_capsuleBorderExclusions);
        items = items.filter(item => !(item.id === widget.id && item.name === widget.name));
        if (value) items.push({id: widget.id, name: widget.name, excluded: true});
        const result = JSON.stringify({widgets: items});
        if (key === "surface") cfg_capsuleVisualExclusions = result;
        else cfg_capsuleBorderExclusions = result;
    }
    function isProtected(widget) {
        return ["com.leza.capsuleorbecreciente", "com.leza.capsuleisland",
                "org.kde.plasma.panelspacer", "luisbocanegra.panelspacer.extended"]
            .includes(widget.name);
    }

    Component.onCompleted: {
        try { widgets = JSON.parse(cfg_panelWidgets).filter(w => !w.inTray); }
        catch(e) { widgets = []; }
        initializing = false;
    }
    ColumnLayout {
        width: root.availableWidth
        spacing: 12
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 94; radius: 16; color: root.base
            border.width: 1; border.color: "#7296A8"
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 5
                Label { text: i18n("Contornos Capsule"); font.bold: true; font.pixelSize: 21; color: root.ink }
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: i18n("Selecciona qué widgets conservan su superficie y cuáles reciben un contorno.") }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 65; radius: 12; color: root.base
            border.width: 1; border.color: "#4C6477"
            RowLayout {
                anchors.fill: parent; anchors.margins: 13
                ColumnLayout { Layout.fillWidth: true
                    Label { text: i18n("Espaciadores protegidos"); color: root.ink; font.bold: true }
                    Label { text: i18n("Regla fija: los espaciadores no se decoran."); color: root.muted; font.pixelSize: 11 }
                }
                Switch { checked: true; enabled: false }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Label { text: i18n("Widget"); color: root.muted; Layout.fillWidth: true }
            Label { text: i18n("Fondo"); color: root.muted; Layout.preferredWidth: 70; horizontalAlignment: Text.AlignHCenter }
            Label { text: i18n("Contorno"); color: root.muted; Layout.preferredWidth: 84; horizontalAlignment: Text.AlignHCenter }
        }
        Repeater {
            model: root.widgets
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 55; radius: 11
                color: root.base; border.width: 1; border.color: "#344A60"
                RowLayout {
                    anchors.fill: parent; anchors.margins: 10
                    Label {
                        text: modelData.title || modelData.name
                        color: root.ink; Layout.fillWidth: true
                        elide: Text.ElideRight
                    }
                    CheckBox {
                        Layout.preferredWidth: 70
                        enabled: !root.isProtected(modelData)
                        checked: root.isProtected(modelData) ? false : !root.excluded(root.parseWidgets(root.cfg_capsuleVisualExclusions), modelData)
                        onToggled: if (!root.initializing) root.setExclusion("surface", modelData, !checked)
                        Accessible.name: i18n("Fondo para %1", modelData.title || modelData.name)
                    }
                    CheckBox {
                        Layout.preferredWidth: 84
                        enabled: !root.isProtected(modelData)
                        checked: root.isProtected(modelData) ? false : !root.excluded(root.parseWidgets(root.cfg_capsuleBorderExclusions), modelData)
                        onToggled: if (!root.initializing) root.setExclusion("border", modelData, !checked)
                        Accessible.name: i18n("Contorno para %1", modelData.title || modelData.name)
                    }
                }
            }
        }
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            color: root.muted
            text: i18n("Island, Orbe y los espaciadores están protegidos automáticamente. Sus casillas están bloqueadas. El color y grosor personalizados del contorno todavía requieren integración con el renderizador.")
        }
    }
}
