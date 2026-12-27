import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.plasma.private.mpris as Mpris

// Puente MPRIS aislado: se carga con Loader desde main.qml. Si este
// import privado no existe en el Plasma en uso, el Loader falla en
// silencio y el módulo multimedia simplemente se oculta.
Item {
    id: bridge

    property string track: ""
    property string artist: ""
    property string album: ""
    property string artUrl: ""
    property string identity: ""
    property int playbackStatus: Mpris.PlaybackStatus.Stopped
    property real position: 0
    property real length: 0
    property var container: null
    property string resolvedApplicationIcon: ""
    readonly property string applicationIcon: resolvedApplicationIcon || (container ? container.iconName || "" : "")
    readonly property int iconPid: container ? container.instancePid || container.kdePid || 0 : 0
    readonly property string iconDesktop: container ? container.desktopEntry || "" : ""
    readonly property string iconIdentityKey: container ? iconPid + ":" + iconDesktop : ""
    property string iconCommand: ""
    function shellQuote(value) { return "'" + String(value).replace(/'/g, "'\\''") + "'" }
    function resolveApplicationIcon() {
        if (iconCommand) iconLookup.disconnectSource(iconCommand)
        iconCommand = ""
        resolvedApplicationIcon = ""
        if (!container || !/^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(iconDesktop)) return
        var helper = Qt.resolvedUrl('../media-icon.py').toString().replace(/^file:\/\//, '')
        iconCommand = 'python3 ' + shellQuote(helper) + ' ' + iconPid + ' ' + shellQuote(iconDesktop)
        iconLookup.connectSource(iconCommand)
    }
    onIconIdentityKeyChanged: Qt.callLater(resolveApplicationIcon)
    Plasma5Support.DataSource {
        id: iconLookup
        engine: 'executable'
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
            if (sourceName !== bridge.iconCommand) return
            bridge.iconCommand = ""
            try {
                var result = JSON.parse(String(data['stdout'] || '{}'))
                bridge.resolvedApplicationIcon = typeof result.icon === 'string' ? result.icon : ""
            } catch (error) { bridge.resolvedApplicationIcon = "" }
        }
    }

    readonly property bool hasPlayer: container !== null
    readonly property bool playing: playbackStatus === Mpris.PlaybackStatus.Playing
    readonly property real progress: length > 0 ? Math.max(0, Math.min(1, position / length)) : 0

    function playPause() { if (container) container.PlayPause() }
    function next() { if (container) container.Next() }
    function previous() { if (container) container.Previous() }
    function seek(fraction) {
        if (container && length > 0) {
            var f = Math.max(0, Math.min(1, fraction))
            container.position = Math.round(f * length)
        }
    }
    // Devuelve true si el reproductor expone volumen.
    function adjustVolume(delta) {
        if (container && typeof container.volume === "number") {
            container.volume = Math.max(0, Math.min(1, container.volume + delta))
            return true
        }
        return false
    }

    function syncFrom(model) {
        track = model.track || ""
        artist = model.artist || model.identity || ""
        album = model.album || ""
        artUrl = model.artUrl || ""
        identity = model.identity || ""
        playbackStatus = model.playbackStatus
        position = model.position || 0
        length = model.length || 0
        container = model.container
    }

    Timer {
        interval: 1000
        running: bridge.playing
        repeat: true
        onTriggered: if (bridge.container) bridge.container.updatePosition()
    }

    Repeater {
        onCountChanged: if (count === 0) {
            bridge.container = null
            bridge.track = ''; bridge.artist = ''; bridge.artUrl = ''
            bridge.position = 0; bridge.length = 0
            bridge.playbackStatus = Mpris.PlaybackStatus.Stopped
        }
        model: Mpris.MultiplexerModel {}
        Item {
            visible: false
            readonly property string t: model.track || ""
            readonly property string a: model.artist || ""
            readonly property string u: model.artUrl || ""
            readonly property int s: model.playbackStatus
            readonly property real p: model.position || 0
            readonly property real l: model.length || 0
            readonly property var c: model.container
            onCChanged: sync()
            readonly property int selectedIndex: index
            onSelectedIndexChanged: sync()
            function sync() { if (index === 0) bridge.syncFrom(model) }
            Component.onCompleted: sync()
            onTChanged: sync()
            onAChanged: sync()
            onUChanged: sync()
            onSChanged: sync()
            onPChanged: sync()
            onLChanged: sync()
        }
    }
}
