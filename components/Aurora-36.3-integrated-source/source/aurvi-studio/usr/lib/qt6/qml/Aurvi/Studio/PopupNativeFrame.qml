// SPDX-License-Identifier: GPL-3.0-or-later
// AurviOS reversible paint adapter: changes only the owned FrameSvg image source.
// window geometry, focus, margins, global theme or third-party popups.
import QtQuick
import QtQuick.Window
Item {
    id: adapter
    required property Item surface
    property var owner: null
    property var style: null
    readonly property string assetPath: String(Qt.resolvedUrl("PopupBackground.svg")).replace(/^file:\/\//,"")
    readonly property var popup: surface.Window.window
    property var nativePaint: null
    readonly property bool ownsPopup: !!popup && !!owner && popup.objectName === "popupWindow"
            && popup.appletInterface === owner
    readonly property bool matched: !!nativePaint && ownsPopup && popup.visible
    readonly property bool ready: matched && nativePaint.imagePath === assetPath
    visible: false
    width: 0; height: 0
    function discover() {
        if (!ownsPopup || !popup.contentItem || !popup.visible) {
            nativePaint = null
            return
        }
        const matches = []
        for (const layer of popup.contentItem.children) {
            if (!String(layer).startsWith("PlasmaQuick::DialogBackground(")) continue
            for (const svg of layer.children) {
                if (svg.imagePath === "dialogs/background" || svg.imagePath === assetPath)
                    matches.push(svg)
            }
        }
        nativePaint = matches.length === 1 ? matches[0] : null
    }
    onPopupChanged: Qt.callLater(discover)
    onOwnsPopupChanged: Qt.callLater(discover)
    Component.onCompleted: Qt.callLater(discover)
    Connections {
        target: adapter.popup
        ignoreUnknownSignals: true
        function onVisibleChanged() { Qt.callLater(adapter.discover) }
        function onWidthChanged() { if (!adapter.nativePaint) Qt.callLater(adapter.discover) }
        function onHeightChanged() { if (!adapter.nativePaint) Qt.callLater(adapter.discover) }
    }
    Connections {
        target: adapter.popup ? adapter.popup.contentItem : null
        function onChildrenChanged() { Qt.callLater(adapter.discover) }
    }
    PopupFrame {
        parent: adapter.nativePaint || adapter
        anchors.fill: parent
        fillSurface: false
        style: adapter.style
        visible: adapter.ready
    }
    Binding {
        target: adapter.nativePaint
        property: "imagePath"
        value: adapter.assetPath
        when: adapter.matched
        restoreMode: Binding.RestoreBindingOrValue
    }
}
