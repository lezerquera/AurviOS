import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import org.kde.notificationmanager as NotificationManager

// Read-only privacy gate. Never writes Plasma settings or registers producers.
Item {
    id: privacy
    readonly property string lockService: "org.freedesktop.ScreenSaver"
    readonly property string lockPath: "/ScreenSaver"
    property bool lockKnown: false
    property bool locked: true
    property double checkedAt: 0
    property double now: Date.now()
    property double lastProbeAt: 0
    property bool queryRunning: false
    property bool refreshAfterQuery: false
    property bool ownerMissing: false
    property int generation: 0
    property double lastConfirmedLockAt: -1
    signal confirmedUnlock()
    readonly property bool allowed: lockKnown && !locked && Math.abs(now - checkedAt) < 2000
        && NotificationManager.Server.inhibited === false
        && !rules.notificationsInhibitedByApplication
        && !(rules.notificationsInhibitedUntil > new Date(now))
        && !rules.screensMirrored && !rules.fullscreenFocused
    NotificationManager.Settings { id: rules }

    function unbox(value) {
        return value !== null && typeof value === "object" ? value.value : value;
    }

    function invalidate(keepConfirmedLock) {
        if (keepConfirmedLock !== true)
            lastConfirmedLockAt = -1;
        generation++;
        lockKnown = false;
        locked = true;
    }

    function query() {
        if (ownerMissing)
            return;
        if (queryRunning) {
            refreshAfterQuery = true;
            return;
        }
        queryRunning = true;
        lastProbeAt = Date.now();
        const observed = generation;
        DBus.SessionBus.asyncCall({
            service: privacy.lockService, path: privacy.lockPath,
            iface: privacy.lockService, member: "GetActive"
        }, reply => privacy.finish(observed, reply), reply => privacy.finish(observed, reply));
    }

    function finish(observed, reply) {
        queryRunning = false;
        if (generation === observed && !ownerMissing) {
            const value = reply && reply.isValid ? unbox(reply.value) : undefined;
            if (typeof value !== "boolean" || Math.abs(Date.now() - lastProbeAt) >= 2000) {
                if (reply && reply.isError && (reply.error.name === "org.freedesktop.DBus.Error.ServiceUnknown"
                        || reply.error.name === "org.freedesktop.DBus.Error.NameHasNoOwner"))
                    ownerMissing = true;
                invalidate();
            } else {
                const confirmedAt = Date.now();
                const lockAge = confirmedAt - lastConfirmedLockAt;
                const woke = !value && lastConfirmedLockAt >= 0 && lockAge >= 0 && lockAge < 2000;
                lastConfirmedLockAt = value ? confirmedAt : -1;
                checkedAt = confirmedAt;
                now = checkedAt;
                locked = value;
                lockKnown = true;
                if (woke)
                    privacy.confirmedUnlock();
            }
        }
        const again = refreshAfterQuery;
        refreshAfterQuery = false;
        if (again)
            query();
    }

    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: privacy.lockService
        path: privacy.lockPath
        iface: privacy.lockService
        function dbusActiveChanged(active) {
            const state = privacy.unbox(active);
            // A locker event temporarily invalidates disclosure. Retain a
            // confirmed recent lock only across a typed, same-owner event.
            privacy.invalidate(typeof state === "boolean");
            if (state === false)
                privacy.query(); // An unlock signal is never sufficient.
        }
    }
    DBus.SignalWatcher {
        busType: DBus.BusType.Session
        service: "org.freedesktop.DBus"
        path: "/org/freedesktop/DBus"
        iface: "org.freedesktop.DBus"
        function dbusNameOwnerChanged(name, oldOwner, newOwner) {
            if (privacy.unbox(name) !== privacy.lockService)
                return;
            privacy.invalidate();
            privacy.ownerMissing = !privacy.unbox(newOwner);
            privacy.refreshAfterQuery = false;
            if (!privacy.ownerMissing)
                privacy.query();
        }
    }
    Component.onCompleted: privacy.query()
    Timer {
        // Native liveness bound: a stuck service may own its name and emit no event.
        interval: 500
        running: true
        repeat: true
        onTriggered: {
            privacy.now = Date.now();
            if (privacy.lockKnown && Math.abs(privacy.now - privacy.checkedAt) >= 2000)
                privacy.invalidate(); // Fence a still-pending probe from the expired epoch.
            const delta = privacy.now - privacy.lastProbeAt;
            if (!privacy.queryRunning && (delta >= 1000 || delta < 0))
                privacy.query();
        }
    }
}
