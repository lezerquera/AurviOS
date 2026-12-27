import org.kde.ki18n
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Templates as T

// An isolated view; the producer and existing transport retain process ownership.
T.Button {
    id: root
    implicitWidth: 116; implicitHeight: 39
    hoverEnabled: true
    property var snapshot: null
    property bool producerAvailable: false
    property bool notificationAllowed: false
    readonly property var current: normalize(snapshot)
    signal focusNativeSession(string sessionId)
    function normalize(p) {
        if (!p || p.kind !== "native-pacman-v1" ||
            typeof p.sessionId !== "string" || !/^[a-f0-9]{32}$/.test(p.sessionId) ||
            !Number.isSafeInteger(p.seq) || p.seq < 1)
            return null
        let label = ""
        let compact = ""
        switch (p.state) {
        case "authorization": label = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Waiting for authorization"); compact = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Permission"); break
        case "starting": label = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Opening Pacman"); compact = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Starting"); break;
        case "running":
            const labels = {download:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Downloading"), keys:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Signatures"), integrity:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Integrity"),
                            install:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Installing"), hooks:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Final tasks"), check:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking")}
            label = (p.detail && Object.prototype.hasOwnProperty.call(labels,p.detail.phase)) ? labels[p.detail.phase] : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Pacman running")
            compact = ({download:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Fetch"), install:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Install"), hooks:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Tasks"), integrity:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Validate"), keys:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Signatures"), check:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Check")})[p.detail && p.detail.phase] || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "In progress")
            break
        case "waiting": label = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Action required"); compact = KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Act"); break
        default: return null
        }
        return {sessionId: p.sessionId, label: label, compact: compact}
    }
    property string activeId: ""
    property int lastSeq: 0
    property string noticeText: ""
    onSnapshotChanged: {
        const p = snapshot
        const live = normalize(p)
        if (live) {
            flash.stop()
            activeId = live.sessionId
            lastSeq = p.seq
        } else if (activeId) {
            const same = p && p.kind==="native-pacman-v1" && p.sessionId===activeId &&
                Number.isSafeInteger(p.seq) && p.seq>lastSeq
            activeId = ""
            if (!same || !Number.isInteger(p.exitCode) || p.exitCode<0 || p.exitCode>255 || !notificationAllowed || !producerAvailable || p.state!=="finished" || !p.detail) return
            const d=p.detail
            noticeText = d.phase==="done" && p.exitCode===0 && Number.isInteger(d.count) && d.count>0 && d.count<=99999 ? ([d.userdb,d.nsresource].some(x => ["pending","failed","unverified"].includes(x)) ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Review services") :
                   d.userdb==="recovered" && d.nsresource==="recovered" ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Services recovered") :
                   [d.userdb,d.nsresource].includes("recovered") ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Service recovered") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Done")) :
                d.phase==="empty" && p.exitCode===0 ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "No changes") :
                d.phase==="cancel" ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Canceled") : ["error","partial"].includes(d.phase) ? "Error" : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Unconfirmed")
            flash.restart()
        }
    }
    Timer { id: flash; interval: 3200 }
    onNotificationAllowedChanged: if (!notificationAllowed) flash.stop()
    onProducerAvailableChanged: if (!producerAvailable) { flash.stop(); activeId="" }
    readonly property bool showingNotice: flash.running && !current
    readonly property real requestedWidth: visible ? Math.min(224,Math.max(116,Math.ceil(fullLabel.advanceWidth)+26)) : 0
    font.pixelSize: 15
    topPadding: 0; bottomPadding: 0
    contentItem: Text {
        text: root.text
        color: "#e5fcff"
        font: root.font
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 11
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
    }
    background: Rectangle {
        radius: height/2
        color: "#e9101c2b"
        border.color: root.visualFocus ? "#a8bdff" : "#517988"
    }
    leftPadding: 3; rightPadding: 3
    palette.buttonText: "#dffbff"
    visible: notificationAllowed && producerAvailable && (current !== null || showingNotice)
    enabled: visible && !!current
    TextMetrics {
        id: fullLabel
        font: root.font
        text: root.current ? root.current.label : root.showingNotice ? root.noticeText : ""
    }
    text: current ? (Math.ceil(fullLabel.advanceWidth) <= availableWidth ? current.label : current.compact) : showingNotice ? (fullLabel.advanceWidth<=availableWidth ? noticeText : ({[KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Done")]:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Ready"),[KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "No changes")]:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "No change"),[KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Canceled")]:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Cancel."),[KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Unconfirmed")]:KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Uncertain")})[noticeText] || noticeText) : ""
    Controls.ToolTip.visible: hovered && visible
    Controls.ToolTip.text: current ? current.label + "\nID " + current.sessionId : ""
    Accessible.name: current ? current.label : text
    onClicked: {
        if (notificationAllowed && producerAvailable && current !== null)
            focusNativeSession(current.sessionId)
    }
}
