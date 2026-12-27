import QtQuick
import org.kde.plasma.workspace.dbus as DBus

DBus.DBusServiceWatcher {
    id: root
    watchedService: "org.capsuleos.VigiaActivation"
    busType: DBus.BusType.Session
    property bool enabled: true
    signal requested(var selection)
    onRegisteredChanged: if (registered && enabled) take()
    Component.onCompleted: if (registered && enabled) take()

    function take() {
        const reply = DBus.SessionBus.asyncCall({
            service: root.watchedService,
            path: "/org/capsuleos/VigiaActivation",
            iface: root.watchedService, member: "Take", arguments: []
        })
        reply.finished.connect(function() {
            try {
                const selection = JSON.parse(String(reply.value))
                const check = selection.check
                if (check && typeof check.id === "string" && typeof check.episode_id === "string" &&
                        typeof selection.unit === "string" && Number.isFinite(selection.checked_at) &&
                        (!selection.unit || (check.units || []).includes(selection.unit) ||
                         (check.historical || []).some(row => row.unit === selection.unit)))
                    root.requested(selection)
            } catch (error) {
                // A vanished sender or mismatched payload never opens the chat.
            } finally {
                reply.destroy()
            }
        })
    }
}
