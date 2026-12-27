import QtQuick
import org.kde.plasma.private.volume as Audio

// Existing KDE audio model: observation only, no writes to sink or server.
Item {
    id: source
    visible: false
    signal volumeObserved(real fraction, bool muted)
    Audio.SinkModel { id: sinks }
    readonly property var sink: Audio.Server.defaultSink
    // PulseAudioQt::normalVolume() == PA_VOLUME_NORM == 0x10000.
    readonly property real fraction: sink ? Number(sink.volume) / 65536 : NaN
    readonly property bool muted: sink ? Boolean(sink.muted) : false
    property var baselineSink: null
    property real lastFraction: NaN
    property bool lastMuted: false
    property bool ready: false
    function observe() {
        if (!sink || !isFinite(fraction) || fraction < 0) {
            ready = false; baselineSink = null; return
        }
        if (!ready || baselineSink !== sink) {
            baselineSink = sink; lastFraction = fraction; lastMuted = muted; ready = true; return
        }
        if (Math.abs(lastFraction - fraction) > 0.00001 || lastMuted !== muted) {
            lastFraction = fraction; lastMuted = muted
            volumeObserved(fraction, muted)
        }
    }
    onSinkChanged: Qt.callLater(observe)
    onFractionChanged: Qt.callLater(observe)
    onMutedChanged: Qt.callLater(observe)
    Component.onCompleted: Qt.callLater(observe)
}
