import QtQuick
import QtQml.Models
import org.kde.notificationmanager as NotificationManager
import "TransferLogic.js" as Transfers

// Same in-process KDE jobs model as Plasma; no new DBus server or daemon.
Item {
    id: bridge
    visible: false
    property var jobState: Transfers.empty()
    property var presentation: Transfers.project(Transfers.empty())
    property var pendingRemovals: ({})
    property bool scheduled: false
    property bool presented: false
    function update(record) {
        if (!record || !record.id) return;
        delete pendingRemovals[record.id];
        jobState = Transfers.update(jobState, record);
        schedule();
    }
    function remove(id) { if (id) { pendingRemovals[id] = true; schedule(); } }
    function schedule() {
        if (!scheduled) { scheduled = true; Qt.callLater(publish); }
    }
    function publish() {
        scheduled = false;
        Object.keys(pendingRemovals).forEach(function(id) { bridge.jobState = Transfers.remove(bridge.jobState, id); });
        pendingRemovals = ({});
        presentation = Transfers.project(jobState);
    }
    function acknowledge(ids) { jobState = Transfers.ack(jobState, ids); schedule(); }
    // Dwell counts only while the existing arbiter grants the visible segment.
    Timer {
        id: dwell
        interval: 3200; repeat: false
        running: bridge.presented && bridge.presentation.terminal
        onTriggered: bridge.acknowledge(bridge.presentation.ids)
    }
    property string dwellKey: ''
    onPresentationChanged: {
        if (presentation.key !== dwellKey) {
            dwellKey = presentation.key;
            if (presented && presentation.terminal) dwell.restart();
        }
    }
    NotificationManager.Notifications {
        id: jobs
        showNotifications: false
        showJobs: true
        showExpired: true
        showDismissed: true
        groupMode: NotificationManager.Notifications.GroupDisabled
    }
    Instantiator {
        model: jobs
        delegate: QtObject {
            id: observer
            property bool ready: false
            property string stableId: ''
            readonly property var record: {
                var j = model.jobDetails;
                return j ? {id: String(model.notificationId), desktop: String(j.desktopEntry || ''),
                    application: String(j.applicationName || ''), summary: String(j.summary || ''),
                    body: String(j.text || ''), state: Number(j.state), error: Number(j.error),
                    percent: Number(j.percentage), total: Number(j.totalBytes), processed: Number(j.processedBytes)} : null;
            }
            function deliver() {
                if (!ready || !record) return;
                if (stableId && stableId !== record.id) bridge.remove(stableId);
                stableId = record.id;
                bridge.update(record);
            }
            onRecordChanged: deliver()
            Component.onCompleted: { ready = true; deliver(); }
            Component.onDestruction: bridge.remove(stableId)
        }
    }
}
