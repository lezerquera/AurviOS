.pragma library
function remaining(deadline, now) { return Math.max(0, Math.ceil((deadline - now) / 1000)); }
function mode(done, notification, eventActive, timer, playing, grace) {
    return done ? 'timerDone' : notification ? 'notif' : eventActive ? 'event' : timer ? 'timer' : (playing || grace) ? 'media' : 'idle';
}
function widthFor(mode) { return ({media:270, timer:164, notif:320, event:276, timerDone:180, idle:64})[mode] || 64; }
// Nombre bonito para IDs de app: "org.kde.dolphin" -> "Dolphin", "firefox" -> "Firefox".
function prettyAppName(appId) {
    var id = String(appId || '');
    var parts = id.split('.');
    var last = parts[parts.length - 1] || id;
    return last.charAt(0).toUpperCase() + last.slice(1);
}
function format(sec) {
    var s = Math.max(0, Math.round(sec));
    var m = Math.floor(s / 60);
    return (m < 10 ? '0' : '') + m + ':' + ('0' + s % 60).slice(-2);
}
// Tiempo relativo en español para la tarjeta de notificación.
function ago(ts) {
    if (!ts) return ''
    var t = (ts instanceof Date) ? ts.getTime() : new Date(ts).getTime()
    if (isNaN(t)) return ''
    var s = Math.max(0, Math.round((Date.now() - t) / 1000))
    if (s < 45) return 'ahora mismo'
    var m = Math.round(s / 60)
    if (m < 60) return 'hace ' + m + ' min'
    return 'hace ' + Math.round(m / 60) + ' h'
}
