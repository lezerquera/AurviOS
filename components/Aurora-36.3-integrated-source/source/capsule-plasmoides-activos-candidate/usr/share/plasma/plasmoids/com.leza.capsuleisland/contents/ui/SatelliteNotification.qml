import org.kde.ki18n
import QtQuick
import "HijaContent.js" as HijaContentProjection

// Text and lifecycle only. The existing body paints one continuous shell.
Item {
    id: surface
    property var interactionSpec
    property bool interactionMotionAllowed: false
    property var notice: ({})
    property int ownerHandle: 0
    property string phase: 'idle'
    property bool landed: false
    property bool permitted: false
    property real naturalHeight: 38
    property bool showFullTitle: false
    property real extension: 0
    property real contentOpacity: 0
    property real maximumHeight: 320
    property int exposure: 0
    property double sampledAt: 0
    readonly property bool busy: phase !== 'idle'
    property string diagnosisFeedback: ''
    readonly property var diagnosisUnits: notice.diagnosis ? notice.diagnosis.units : []
    readonly property real desiredExtension: content.hasContent || diagnosisUnits.length
        ? Math.max(0, Math.min(maximumHeight-naturalHeight, notificationBody.implicitHeight+22)) : 0
    readonly property int readingDuration: Math.min(10000, Math.max(notice.updateOffer ? 7000 : 3000,
        1000 + (String(notice.lastTitle || '')+' '+String(notice.lastBody || '')).trim().split(/\s+/).length * 250))
    signal readyToReturn(int handle)
    signal presented(string eventId)
    signal diagnoseRequested(string unit)
    onPhaseChanged: {
        if (phase === 'reading' && permitted && notice.vigiaEventId)
            presented(notice.vigiaEventId)
    }

    function begin(value, handle) {
        abort(); diagnosisFeedback=''; notice=value; ownerHandle=handle; phase='birth'
        if (landed) Qt.callLater(surface.reveal)
    }
    function reveal() {
        if (phase !== 'birth' || !permitted) return
        notificationBody.forceLayout()
        exposure=0; sampledAt=Date.now(); phase='expanding'
        fade.to=1; fade.restart()
        if (desiredExtension<=0) { phase='reading'; sampledAt=Date.now() }
        else { resize.to=desiredExtension; resize.restart() }
    }
    function close() {
        if (phase !== 'reading' && phase !== 'expanding') return
        phase='contracting'; fade.to=0; fade.restart()
        if (extension<=0) { phase='drop'; readyToReturn(ownerHandle) }
        else { resize.to=0; resize.restart() }
    }
    function abort() {
        resize.stop(); fade.stop(); phase='idle'; extension=0
        contentOpacity=0; ownerHandle=0; exposure=0; sampledAt=0; notice=({})
        viewport.contentY=0
    }
    onLandedChanged: if (landed) Qt.callLater(surface.reveal)
    NumberAnimation {
        id: resize; target: surface; property: 'extension'; duration: 320; easing.type: Easing.InOutCubic
        onFinished: {
            if (surface.phase === 'expanding') { surface.phase='reading'; surface.sampledAt=Date.now() }
            else if (surface.phase === 'contracting') {
                surface.phase='drop'; surface.readyToReturn(surface.ownerHandle)
            }
        }
    }
    NumberAnimation { id: fade; target: surface; property: 'contentOpacity'; duration: 160; easing.type: Easing.InOutQuad }
    Timer {
        interval: 100; repeat: true
        running: surface.phase === 'reading' && surface.permitted
        onTriggered: {
            var now=Date.now(), elapsed=Math.max(0,now-surface.sampledAt)
            surface.sampledAt=now
            if (!hover.hovered) surface.exposure+=elapsed
            if (surface.exposure>=surface.readingDuration) surface.close()
        }
    }
    Flickable {
        id: viewport
        objectName: "notificationContentViewport"
        x: 17; y: surface.naturalHeight+4
        width: Math.max(0,parent.width-34); height: Math.max(0,surface.extension-10)
        clip: true; contentWidth: width; contentHeight: notificationBody.implicitHeight
        opacity: surface.permitted ? surface.contentOpacity : 0
        boundsBehavior: Flickable.StopAtBounds
        interactive: surface.phase === 'reading' && contentHeight>height
        Column {
            id: notificationBody
            width: viewport.width
            spacing: 5
            Repeater {
                model: surface.diagnosisUnits
                delegate: Column {
                    id: unitAction
                    required property string modelData
                    width: notificationBody.width
                    spacing: 2
                    Text {
                        width: parent.width
                        visible: surface.diagnosisUnits.length > 1
                        textFormat: Text.PlainText; elide: Text.ElideRight
                        text: unitAction.modelData; color: '#ADBDCA'; font.pixelSize: 11
                    }
                    IslandButton {
                        interactionSpec: surface.interactionSpec
                        interactionMotionAllowed: surface.interactionMotionAllowed
                        objectName: 'vigiaDiagnosisButton'
                        width: parent.width
                        label: surface.notice.updateOffer ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Review locally") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Diagnose locally")
                        Accessible.description: unitAction.modelData
                        enabled: surface.phase === 'reading' && surface.permitted
                        onClicked: surface.diagnoseRequested(unitAction.modelData)
                    }
                }
            }
            HijaContent {
                id: content
                objectName: 'notificationContent'
                width: parent.width
                value: HijaContentProjection.notice(surface.notice)
                showSource: false
                showTitle: surface.showFullTitle
            }
            Text {
                width: parent.width
                visible: text !== ''
                text: surface.diagnosisFeedback
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                font.pixelSize: 11
                color: '#ADBDCA'
            }
        }
    }
    HoverHandler { id: hover }
}
