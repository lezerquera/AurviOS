.pragma library
.import org.kde.ki18n 1.0 as Kde

// Read-only projection of native KDE jobs. No IO, timers, commands or notifications.
function empty() { return {active: {}, seen: {}, finished: []}; }
function clone(s) { return {active: Object.assign({}, s.active), seen: Object.assign({}, s.seen), finished: s.finished.slice()}; }
function dolphin(r) {
    var desktop = String(r.desktop || '').replace(/\.desktop$/, '').toLowerCase();
    return desktop === 'org.kde.dolphin' || desktop === 'dolphin'
        || (!desktop && String(r.application || '').toLowerCase() === 'dolphin');
}
function bytes(r) {
    return Number.isSafeInteger(r.total) && r.total > 0
        && Number.isSafeInteger(r.processed) && r.processed >= 0 && r.processed <= r.total;
}
function percent(r) {
    return Number.isFinite(r.percent) && r.percent >= 0 && r.percent <= 100
        && (r.percent > 0 || r.total > 0) ? Math.floor(r.percent) : -1;
}
function outcome(r) {
    return r.error === 0 ? 'completed' : r.error === 1 ? 'canceled' : 'failed'; // KJob::KilledJobError=1
}
function update(state, r) {
    if (!r || !r.id || !dolphin(r) || !Number.isFinite(r.state)) return state;
    var s = clone(state), id = String(r.id);
    if (r.state === 1 || r.state === 2) { // installed Notifications: Running / Suspended
        s.seen[id] = true;
        s.active[id] = Object.assign({}, r);
        s.finished = s.finished.filter(function(f) { return f.id !== id; });
    } else if (r.state === 0 && s.seen[id]) {
        delete s.active[id];
        var result = Object.assign({}, r, {result: outcome(r)});
        var index = s.finished.findIndex(function(f) { return f.id === id; });
        if (index >= 0) s.finished[index] = result;
        else if (s.seen[id] !== 'ack') s.finished.push(result);
    }
    return s;
}
function remove(state, id) {
    var s = clone(state); id = String(id);
    if (s.active[id]) {
        // Disappearance/reset is NOT evidence of success or cancellation.
        s.finished.push(Object.assign({}, s.active[id], {result: 'unknown'}));
        delete s.active[id];
    }
    return s;
}
function ack(state, ids) {
    var s = clone(state);
    s.finished = s.finished.filter(function(f) { return ids.indexOf(f.id) < 0; });
    ids.forEach(function(id) { delete s.seen[id]; });
    return s;
}
function noun(r) {
    var t = String(r.summary || '').toLowerCase();
    return /copi|copy/.test(t) ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Copy") : /movi|moving|move/.test(t) ? Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Movement") : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Operation");
}
function project(s) {
    var active = Object.keys(s.active).map(function(k) { return s.active[k]; });
    if (s.finished.length) {
        var fs = s.finished, ids = fs.map(function(f) { return f.id; });
        var failed = fs.filter(function(f) { return f.result === 'failed'; }).length;
        var canceled = fs.filter(function(f) { return f.result === 'canceled'; }).length;
        var unknown = fs.filter(function(f) { return f.result === 'unknown'; }).length;
        var result = failed ? 'failed' : canceled ? 'canceled' : unknown ? 'unknown' : 'completed';
        var text = fs.length === 1 ? (noun(fs[0]) + (result === 'completed' ? ' completada' : result === 'failed' ? ' fallida' : result === 'canceled' ? ' cancelada' : Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", ": status unavailable")))
            : fs.length + ' operaciones: ' + (failed ? failed + ' fallidas' : canceled ? canceled + ' canceladas' : unknown ? unknown + Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", " without result") : 'completadas');
        // Masculine grammatical agreement for Movimiento.
        if (fs.length === 1 && noun(fs[0]) === Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Movement")) text = text.replace(/completada|fallida|cancelada/, function(v) { return v.slice(0,-1)+'o'; });
        return {visible: true, terminal: true, ids: ids, key: 'done:'+ids.join(','), text: text,
            detail: fs.map(function(f) { return f.summary + ': ' + f.result + (f.body ? ' · '+f.body : ''); }).join('\n'),
            progress: -1, icon: failed ? 'dialog-error' : canceled ? 'dialog-cancel' : unknown ? 'dialog-question' : 'dialog-ok', activeCount: active.length};
    }
    if (!active.length) return {visible: false, terminal: false, ids: [], key: '', text: '', detail: '', progress: -1, icon: '', activeCount: 0};
    var progress = -1;
    if (active.length === 1) progress = percent(active[0]);
    else if (active.every(bytes)) {
        var total = active.reduce(function(a,r) { return a+r.total; },0);
        var done = active.reduce(function(a,r) { return a+r.processed; },0);
        if (Number.isSafeInteger(total) && Number.isSafeInteger(done)) progress = Math.floor(100*done/total);
    }
    var paused = active.every(function(r) { return r.state === 2; });
    return {visible: true, terminal: false, ids: [], key: 'running', text: active.length > 1 ? active.length+' operaciones Dolphin' : String(active[0].summary || Kde.KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Dolphin transfer")),
        detail: active.map(function(r) { return r.summary; }).join('\n'), progress: progress,
        icon: paused ? 'media-playback-pause' : 'edit-copy', activeCount: active.length, paused: paused};
}
