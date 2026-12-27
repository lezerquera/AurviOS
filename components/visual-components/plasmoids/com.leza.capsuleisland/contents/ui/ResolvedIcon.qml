import QtQuick
import org.kde.kirigami as Kirigami

// Preserve native Qt values. Exactly one Icon draws all three fallback tiers.
Item {
    id: resolved
    property var source: ""
    property var applicationSource: ""
    property string fallback: "application-x-executable"
    property color color: Kirigami.Theme.textColor
    property int tier: 0
    readonly property bool valid: icon.valid
    readonly property int status: icon.status
    readonly property bool primaryAccepted: tier === 0 && icon.valid && icon.status !== Kirigami.Icon.Error
    readonly property var effectiveSource: icon.source

    function safeSource(value) {
        if (value === undefined || value === null) return ""
        if (typeof value !== "string") {
            // QUrl obeys the local-only policy; QIcon/QImage remain native.
            var text = String(value)
            if (/^[A-Za-z][A-Za-z0-9+.-]*:/.test(text)) return safeSource(text)
            return value
        }
        if (/^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(value)) return value
        if (/^(?:file:\/\/)?\/[^\r\n]+\.(?:png|svg|svgz|xpm|jpg|jpeg|webp)$/i.test(value)) return value
        return ""
    }
    function localImage(value) {
        return typeof value === "string" && /^(?:file:\/\/)?\//.test(value)
    }
    function nextTier() {
        // Called after source assignment settles, so stale errors cannot skip a tier.
        if (tier < 2 && (!icon.valid || icon.status === Kirigami.Icon.Error || (localImage(icon.source) && fileCheck.status === Image.Error))) tier++
    }
    onTierChanged: Qt.callLater(nextTier)
    onSourceChanged: { tier = 0; Qt.callLater(nextTier) }
    onApplicationSourceChanged: { tier = 0; Qt.callLater(nextTier) }
    onFallbackChanged: tier = 0
    Component.onCompleted: Qt.callLater(nextTier)
    // A non-visible native loader checks local files; it never draws a second icon.
    Image {
        id: fileCheck
        visible: false
        source: resolved.localImage(icon.source) ? icon.source : ""
        sourceSize: Qt.size(18, 18)
        onStatusChanged: Qt.callLater(resolved.nextTier)
    }
    Kirigami.Icon {
        id: icon
        anchors.fill: parent
        source: resolved.tier === 0 ? resolved.safeSource(resolved.source)
              : resolved.tier === 1 ? resolved.safeSource(resolved.applicationSource)
              : resolved.fallback
        fallback: resolved.tier === 2 ? resolved.fallback : ""
        placeholder: ""
        color: resolved.color
        onSourceChanged: Qt.callLater(resolved.nextTier)
        onValidChanged: Qt.callLater(resolved.nextTier)
        onStatusChanged: Qt.callLater(resolved.nextTier)
    }
}
