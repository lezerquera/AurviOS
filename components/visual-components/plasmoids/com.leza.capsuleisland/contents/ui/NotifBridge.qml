import QtQuick
import QtQml.Models
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.notificationmanager as NotificationManager

// Puente de notificaciones aislado: se carga con Loader desde main.qml.
// Expone la última notificación recibida y emite notified() con cada una.
//
// Vías que NO funcionan desde QML (verificado contra el fuente de KDE):
// - Server.notificationAdded: el objeto Notification es una clase de valores
//   C++ sin Q_PROPERTYs; n.summary, n.body, etc. siempre son undefined.
// - model.index() / model.data(): no son Q_INVOKABLE en QAbstractItemModel,
//   así que QML no puede llamarlos (TypeError silencioso en el log).
// La vía soportada es un Instantiator: su delegado lee los roles por nombre
// (model.summary, model.body, model.applicationName, model.applicationIconName,
// model.created), generados desde el enum Roles (FooRole -> foo).
Item {
    id: bridge

    NotificationManager.Settings { id: popupRules }
    property string lastTitle: ""
    property string lastBody: ""
    property string lastApp: ""
    property var lastIcon: ""
    property var lastAppIcon: ""
    property string lastDesktopEntry: ""
    property string lastOrigin: ""
    property var lastCreated: null
    property int unread: 0

    // Solo nos interesan las notificaciones que lleguen después de cargar
    // el puente; las históricas que ya existían se ignoran.
    readonly property double bornTime: Date.now()

    signal notified()
    property double lastExternalId: 0
    readonly property string watcherPath: Qt.resolvedUrl('../notify-watch.py').toString().replace(/^file:\/\//, '')
    Plasma5Support.DataSource {
        engine: 'executable'
        connectedSources: NotificationManager.Server.valid ? [] : ['python3 ' + "'" + bridge.watcherPath.replace(/'/g, "'\\''") + "'"]
        interval: 700
        onNewData: function(sourceName, data) {
            try {
                var events = JSON.parse(String(data['stdout'] || '[]'))
                for (var i = 0; i < events.length; ++i) {
                    var event = events[i]
                    if (event.created < bridge.bornTime || event.id <= bridge.lastExternalId) continue
                    bridge.lastExternalId = event.id
                    // Apply the same identity-based exclusions as the native model.
                    if (!bridge.fallbackAllowed(event)) continue
                    bridge.capture(event.title, event.body, event.app, event.icon, new Date(event.created), event.desktopEntry, "")
                }
            } catch (error) { console.warn('CapsuleIsland: notification bridge:', error) }
        }
    }

    function fallbackAllowed(event) {
        var desktop = String(event.desktopEntry || '').replace(/\.desktop$/, '')
        var service = String(event.notifyRcName || '')
        var apps = popupRules.popupBlacklistedApplications
        for (var i=0; i<apps.length; ++i)
            if (desktop && String(apps[i]).replace(/\.desktop$/, '') === desktop) return false
        return !service || popupRules.popupBlacklistedServices.indexOf(service) < 0
    }

    function stripMarkup(s) {
        if (!s) return ""
        return String(s)
            .replace(/<\?xml[^?]*\?>/g, '')
            .replace(/<[^>]*>/g, '')
            .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&amp;/g, '&').replace(/&quot;/g, '"')
            .replace(/\s+/g, ' ').trim()
    }

    // Keep the sender's identity. A web origin is additional metadata, not a brand guess.
    function sourceIdentity(app, desktopEntry, originName) {
        var application = String(app || '')
        var origin = String(originName || '').trim().toLowerCase()
        // Only a bare hostname or scheme + hostname is retained: no accounts,
        // paths, query strings or fragments. No site-specific mapping.
        var match = /^(?:https?:\/\/)?((?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62})\/?$/.exec(origin)
        return {name: application, origin: match && match[1].length <= 253 ? match[1] : ''}
    }

    function capture(summary, body, app, icon, created, desktopEntry, originName, applicationIcon) {
        if (created instanceof Date && created.getTime() < bridge.bornTime) return
        summary = stripMarkup(summary)
        if (!summary) return
        // Vigía publica su propia notificación; aceptar también el nombre anterior.
        // por la ruta genérica de notificaciones. El ACK vive en vigia_pending.
        if (summary === 'Aurvi Vigía' || summary === 'Capsule Vigía') return
        bridge.lastTitle = summary
        bridge.lastBody = stripMarkup(body)
        var identity = sourceIdentity(app, desktopEntry, originName)
        bridge.lastApp = identity.name
        bridge.lastIcon = icon || ""
        bridge.lastAppIcon = applicationIcon || ""
        bridge.lastDesktopEntry = String(desktopEntry || '')
        // Do not retain arbitrary origin strings, which may contain personal identifiers.
        bridge.lastOrigin = identity.origin
        bridge.lastCreated = (created instanceof Date) ? created : null
        bridge.notified()
    }

    NotificationManager.Notifications {
        id: live
        showNotifications: true
        showAddedDuringInhibition: false
        blacklistedDesktopEntries: popupRules.popupBlacklistedApplications
        blacklistedNotifyRcNames: popupRules.popupBlacklistedServices
        showJobs: false
        onUnreadNotificationsCountChanged: bridge.unread = unreadNotificationsCount
        Component.onCompleted: bridge.unread = unreadNotificationsCount
    }

    // Un delegado por fila: cuando llega una notificación nueva se crea su
    // delegado y Component.onCompleted captura los datos por nombre de rol.
    Instantiator {
        model: live
        delegate: QtObject {
            Component.onCompleted: bridge.capture(model.summary, model.body,
                model.applicationName, model.iconName || model.image, model.created,
                model.desktopEntry, model.originName, model.applicationIconName)
        }
    }
}
