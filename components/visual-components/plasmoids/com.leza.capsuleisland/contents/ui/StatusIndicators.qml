import org.kde.ki18n
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.systemtray as Native
import org.capsule.island.sni

// KDE owns discovery, service lifetime and watcher reconnection.
Item {
    id: root
    Component.onCompleted: FunctionalHealth.start()
    implicitWidth: 108
    implicitHeight: 36
    Actions { id: actions }
    Native.StatusNotifierModel { id: indicators }
    Component {
        id: button
        ToolButton {
            id: control
            property var model: ({})
            width: 32; height: 32
            Accessible.name: model?.ToolTipTitle || model?.Title || model?.Id || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Background activity")
            ToolTip.visible: hovered
            ToolTip.text: Accessible.name
            background: Rectangle {
                radius: 16
                color: control.hovered ? "#294252" : "#ed101b29"
                border.color: "#608fe8fb"
            }
            contentItem: Kirigami.Icon {
                source: (control.model?.Status === "NeedsAttention" ? control.model?.AttentionIcon || control.model?.AttentionIconName : null) || control.model?.Icon || control.model?.IconName || "application-x-executable"
            }
            function dispatch(method) {
                if (!model?.DataEngineSource) return
                const position = mapToGlobal(width / 2, height)
                actions.invoke(model.DataEngineSource, method, position.x, position.y)
            }
            onClicked: dispatch(model?.ItemIsMenu ? "ContextMenu" : "Activate")
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: control.dispatch("ContextMenu")
            }
            TapHandler {
                acceptedButtons: Qt.MiddleButton
                onTapped: control.dispatch("SecondaryActivate")
            }
            Keys.onMenuPressed: dispatch("ContextMenu")
        }
    }
    Row {
        spacing: 4
        Repeater {
            id: activeItems
            model: indicators
            delegate: Loader {
                id: entry
                required property var model
                required property int index
                visible: index < 2 && model?.Status !== "Passive"
                width: visible ? 32 : 0
                height: 32
                sourceComponent: button
                onLoaded: item.model = Qt.binding(() => entry.model)
            }
        }
        ToolButton {
            width: 32; height: 32
            text: "⋯"
            visible: activeItems.count > 0
            Accessible.name: KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Background activities")
            onClicked: additional.open()
        }
    }
    Popup {
        id: additional
        popupType: Popup.Window
        y: root.height + 8
        padding: 8
        background: Rectangle { color: "#ed101b29"; radius: 18; border.color: "#608fe8fb" }
        contentItem: Flickable {
            implicitWidth: 216
            implicitHeight: Math.min(288, items.implicitHeight)
            contentHeight: items.implicitHeight
            clip: true
            Flow {
                id: items
                width: 216; spacing: 4
                Repeater {
                    model: indicators
                    delegate: Loader {
                        id: extra
                        required property var model
                        width: 32; height: 32
                        sourceComponent: button
                        onLoaded: item.model = Qt.binding(() => extra.model)
                    }
                }
            }
        }
    }
}
