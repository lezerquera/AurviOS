import org.kde.ki18n
pragma ComponentBehavior: Bound
import QtQuick
import org.kde.plasma.workspace.dbus as DBus
import org.kde.plasma.plasma5support as Plasma5Support

// IslandSenses — los sentidos de la isla (v1.4.0 "Isla Viva").
// Escucha eventos del sistema y los traduce en pulsos de vida mediante
// island.sensePulsed(kind, level). Cada fuente degrada en silencio si no
// existe (sin batería o sin servicios disponibles...): la isla simplemente no
// reacciona a lo que no puede percibir.
Item {
    id: senses
    required property var island
    visible: false
    property bool netDown: false
    // Receipts of accepted vigía events that still await visual presentation/ack.
    property var pendingVigiaAck: ({})
    property bool aiBusy: false
    property string aiStamp: ''
    property string aiTaskId: ''
    property int coreSeq: -1
    property string lastCoreNet: ''
    property bool vigiaAttention: false
    property var displayedVigia: ({})
    property var currentVigiaNotice: null
    Plasma5Support.DataSource {
        id: vigiaAck
        engine: 'executable'
        onNewData: function(sourceName, data) {
            if (data["exit code"] === undefined) return
            disconnectSource(sourceName)
            if (Number(data["exit code"]) === 0) return
            var outcome = "submitted_unconfirmed"
            try {
                const receipt = JSON.parse(data.stdout || '{}')
                if (receipt.transport === "not_sent") outcome = "not_sent"
                if (receipt.transport === "core_response" && receipt.accepted === false)
                    outcome = "rejected"
            } catch (_) {}
            // Keep presentation deduplicated. No automatic replays.
            console.warn("[capsule.vigia.ack] " + outcome)
        }
    }
    Plasma5Support.DataSource {
        id: vigiaDiagnosis
        engine: 'executable'
        property string requestSource: ''
        property string requestEvent: ''
        property string requestUnit: ''
        onNewData: function(sourceName, data) {
            if (sourceName !== requestSource || data['exit code'] === undefined) return
            const event = requestEvent, unit=requestUnit
            disconnectSource(sourceName)
            requestSource = ''
            requestEvent = ''
            requestUnit = ''
            const current=senses.currentVigiaNotice
            if (current && current.event_id===event && current.diagnosis && !current.diagnosis.units.includes(unit)) return
            island.finishVigiaDiagnosis(event, Number(data['exit code']) === 0)
        }
    }
    function diagnosisTarget(notice) {
        const target = notice.diagnosis
        if (!target || target.incident_id !== notice.incident ||
                (!/^services:(system|user)$/.test(target.incident_id) &&
                 !["processes:memory", "health:pulse", "memory", "pressure:io", "audio:virtual"].includes(target.incident_id)) ||
                !new RegExp('^vigia:' + target.incident_id + ':[0-9]{1,12}$').test(target.episode_id) ||
                !/^vigia-transition:[0-9]{1,16}$/.test(target.revision) ||
                !Array.isArray(target.units)) return null
        if (["processes:memory", "health:pulse", "memory", "pressure:io", "audio:virtual"].includes(target.incident_id))
            return {incident_id:target.incident_id, episode_id:target.episode_id, revision:target.revision, units:[""]}
        const units = target.units.filter(function(unit) {
            return typeof unit === 'string' && /^[A-Za-z0-9](?:[A-Za-z0-9_.:@-]|\\x[0-9A-Fa-f]{2}){0,175}\.service$/.test(unit)
                && unit.length <= 185
        })
        return units.length ? {incident_id:target.incident_id, episode_id:target.episode_id, revision:target.revision, units:units} : null
    }
    function openVigiaDiagnosis(eventId, target, unit) {
        if (vigiaDiagnosis.requestSource || !/^[a-f0-9]{32}$/.test(eventId) || !target) return false
        const known = diagnosisTarget({incident:target.incident_id, diagnosis:target})
        if (!known || known.units.indexOf(unit) === -1) return false
        const current=currentVigiaNotice
        if (/^services:/.test(known.incident_id) && (!current || current.event_id!==eventId ||
                !current.diagnosis || !current.diagnosis.units.includes(unit))) return false
        // Every argument is a validated fixed-format value from the Core notice.
        vigiaDiagnosis.requestEvent = eventId
        vigiaDiagnosis.requestUnit = unit
        vigiaDiagnosis.requestSource = "/usr/bin/capsule-ai-native --open-vigia '" +
            known.incident_id + "' '" + known.episode_id + "' '" + unit + "' '" + known.revision + "'"
        vigiaDiagnosis.connectSource(vigiaDiagnosis.requestSource)
        return true
    }
    property string lastPresentedUpdate: ""
    Plasma5Support.DataSource {
        id: updateReceipt
        engine: "executable"
        onNewData: (source, data) => {
            if (data["exit code"] !== undefined) disconnectSource(source)
        }
    }
    function validUpdate(offer) {
        const now = Date.now()/1000
        return offer && /^[a-f0-9]{32}$/.test(offer.id) && Number.isSafeInteger(offer.sequence) &&
            offer.sequence >= 0 && Number.isFinite(offer.observed_at) && Number.isFinite(offer.expires_at) &&
            offer.observed_at <= now && offer.expires_at > now
    }
    function consumeUpdates(snapshot) {
        const offer = snapshot.update_offer
        if (!validUpdate(offer) || offer.id === lastPresentedUpdate || aiBusy || actionHandle ||
                (snapshot.vigia_pending || []).length || !snapshot.living ||
                snapshot.living.available === false) return
        const snapshotAge = Date.now()/1000 - Number((snapshot.vigia || {}).last_check || 0)
        if (snapshotAge < 0 || snapshotAge > 900) return
        const quiet = offer.quiet_hours || [23,7]
        const hour = new Date().getHours()
        if (quiet[0] <= quiet[1] ? hour >= quiet[0] && hour < quiet[1] : hour >= quiet[0] || hour < quiet[1]) return
        if ((snapshot.vigia || {}).state === "critical") return
        const episodes = snapshot.living.episodes || {}
        const attention = (snapshot.vigia || {}).attention || {}
        if (Object.keys(attention).some(id => !episodes[id] || !episodes[id].event ||
                episodes[id].event.revision !== attention[id] || episodes[id].seen !== true)) return
        island.showUpdateNotice(offer)
    }
    function updatePresented(offer) {
        if (!validUpdate(offer) || lastPresentedUpdate === offer.id) return
        lastPresentedUpdate = offer.id
        const body = {event:"UPDATE_AVAILABLE", producer:"capsule.updates.v1", event_id:"updates:"+offer.id,
                      sequence:offer.sequence, presence:0, expires_at:offer.expires_at}
        updateReceipt.connectSource("/usr/bin/capsule-core --living-event '" + JSON.stringify(body) + "'")
    }
    function openUpdateReview(offer) {
        if (!validUpdate(offer) || vigiaDiagnosis.requestSource) return false
        vigiaDiagnosis.requestEvent = offer.id
        vigiaDiagnosis.requestSource = "/usr/bin/capsule-ai-native --open-vigia updates '" + offer.id + "' ''"
        vigiaDiagnosis.connectSource(vigiaDiagnosis.requestSource)
        return true
    }
    // Query only with a pending Vigía notice; scene visibility alone does not
    // mean that a Wayland output has power. Do not wake the physical display.
    readonly property string vigiaDpmsCommand: "/usr/bin/timeout 1.5 /usr/bin/kscreen-doctor --dpms show"
    property bool vigiaDpmsBusy: false
    property real vigiaDpmsCheckedAt: 0
    property var vigiaDpmsOutputs: ({})
    Plasma5Support.DataSource {
        id: vigiaDpms
        engine: "executable"
        onNewData: function(source, data) {
            if (data["exit code"] === undefined) return
            disconnectSource(source)
            const outputs = ({})
            if (Number(data["exit code"]) === 0) {
                for (const row of String(data.stdout || "").split(/\r?\n/)) {
                    const item = /^dpms mode for screen (.{1,120}): (on|off|standby|suspend)\s*$/i.exec(row)
                    if (item) outputs[item[1]] = item[2].toLowerCase()
                }
            }
            senses.vigiaDpmsOutputs = outputs
            senses.vigiaDpmsCheckedAt = Date.now()
            senses.vigiaDpmsBusy = false
        }
    }
    function vigiaOutputState() {
        const name = island.vigiaOutputName
        const outputs = vigiaDpmsOutputs
        const keys = Object.keys(outputs)
        // A single off output, or all sampled outputs off, is enough to defer.
        if (name && Object.prototype.hasOwnProperty.call(outputs, name)) return outputs[name]
        if (keys.length && keys.every(key => outputs[key] !== "on")) return "off"
        if (keys.length === 1 && !name) return outputs[keys[0]]
        return "unknown"
    }
    function vigiaCanPresent() {
        const age = Date.now() - vigiaDpmsCheckedAt
        if (age >= 0 && age < 2600)
            return ["on", "unknown"].includes(vigiaOutputState())
        if (!vigiaDpmsBusy) {
            vigiaDpmsBusy = true
            vigiaDpms.connectSource(vigiaDpmsCommand)
        }
        return false
    }
    function consumeVigia(snapshot) {
        const checked = Number((snapshot.vigia || {}).last_check || 0)
        const age = Date.now()/1000 - checked
        if (age < 0 || age > 900 || !Number.isFinite(age)) return
        const presented = currentVigiaNotice
        const observation = snapshot.vigia || {}
        const confirmed = observation.confirmed_ok_ids || []
        const attention=observation.attention || {}
        if (presented && presented.transition !== 'recovered' &&
                (confirmed.indexOf(presented.incident) !== -1 ||
                 (presented.episode_id && presented.revision && attention[presented.episode_id]!==presented.revision))) {
            if (island.activePresentationKind === 'vigia' && island.livingEvent.vigiaId === presented.event_id)
                island.clearLivingEvent()
            // Actionable notices may instead occupy the notification satellite.
            // This handler closes only the exact visible Vigía event.
            island.finishVigiaDiagnosis(presented.event_id, true)
            currentVigiaNotice = null
        }
        if (currentVigiaNotice && /^services:/.test(currentVigiaNotice.incident) && currentVigiaNotice.diagnosis && observation.service_targets) {
            const cur=currentVigiaNotice
            const target=observation.service_targets[cur.episode_id]
            if (target && target.revision===cur.revision && Array.isArray(target.units)) {
                const updated=diagnosisTarget({incident:cur.incident,diagnosis:{incident_id:cur.incident,episode_id:cur.episode_id,revision:cur.revision,units:target.units}})
                if (updated && (JSON.stringify(updated.units)!==JSON.stringify(cur.diagnosis.units) || target.message!==cur.message)) {
                    currentVigiaNotice=Object.assign({},cur,{diagnosis:updated,message:target.message})
                    island.refreshVigiaNotification(cur.event_id,updated,String(target.message||''))
                }
                else if (!updated) { island.finishVigiaDiagnosis(cur.event_id,true);currentVigiaNotice=null }
            } else { island.finishVigiaDiagnosis(cur.event_id,true);currentVigiaNotice=null }
        }
        const items = (snapshot.vigia_pending || []).slice().sort(function(a, b) {
            return Number(b.severity === 'critical') - Number(a.severity === 'critical')
        })
        for (var i = 0; i < items.length; ++i) {
            var notice = items[i]
            var eid = String(notice.event_id || '')
            if (!/^[a-f0-9]{32}$/.test(eid)) continue
            if (notice.transition === "alert" && (confirmed.indexOf(notice.incident) !== -1 ||
                    (notice.episode_id && notice.revision && attention[notice.episode_id]!==notice.revision))) continue
            if (displayedVigia[eid]) continue
            if (pendingVigiaAck[eid]) return // Existing admitted surface; do not replay it.
            const episode = ((snapshot.living || {}).episodes || {})[notice.episode_id]
            if (notice.transition === "alert" && episode && episode.confirmed === true &&
                    episode.seen === true && episode.event.revision === notice.revision) continue
            var quiet = notice.quiet_hours || [23, 7]
            var hour = new Date().getHours()
            var silent = quiet[0] <= quiet[1] ? hour >= quiet[0] && hour < quiet[1] : hour >= quiet[0] || hour < quiet[1]
            var critical = notice.severity === 'critical'
            if (silent && !critical) continue
            if (!island.vigiaPrivacyAllowed || !vigiaCanPresent()) return
            island.yieldUpdateNotice()
            var recovered = notice.transition === 'recovered'
            const body = String(notice.message || notice.incident || KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Review the system"))
            const minimum = recovered ? 6000 : critical ? 10000 : 8000
            const duration = Math.min(16000, Math.max(minimum,
                1500 + body.trim().split(/\s+/).length * 300))
            // Prepare the receipt before presentation can synchronously signal ACK.
            pendingVigiaAck[eid] = { retries: 0, attempted: false }
            const diagnosis = !recovered && diagnosisTarget(notice)
            var accepted = false;
            if (diagnosis && island.cfgNotif)
                accepted = island.showVigiaNotification(notice, diagnosis)
                    || (critical && island.showVigiaCriticalNoLane(notice, duration));
            else accepted = island.showLivingEvent('vigia',
                recovered ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "System recovered") : critical ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Aurvi Vigía · attention") : 'Aurvi Vigía',
                body,
                recovered ? 'dialog-ok' : critical ? 'dialog-warning' : 'dialog-information',
                recovered ? 0.6 : critical ? 0.9 : 0.7,
                duration, eid);
            if (!accepted) {
                delete pendingVigiaAck[eid]
                return
            }
            currentVigiaNotice = notice
            return
        }
        // Keep only receipts still awaiting acknowledgement.
        var remaining = ({})
        for (var j = 0; j < items.length; ++j)
            if (displayedVigia[items[j].event_id]) remaining[items[j].event_id] = true
        displayedVigia = remaining
    }
    // Ack cuando una superficie VISIBLE presenta realmente el evento vigía.
    // Surface no visible no hace ack. Un mismo eid solo hace ack una vez.
    function releaseUnpresentedVigia(eid) {
        if (pendingVigiaAck[eid] && !pendingVigiaAck[eid].attempted)
            delete pendingVigiaAck[eid];
    }
    function ackVigia(eid) {
        if (!pendingVigiaAck[eid] || pendingVigiaAck[eid].attempted) return
        // If a fresh query already learned the output is asleep, keep Core's
        // pending event and let the next visible attempt reuse its identity.
        if (["off", "standby", "suspend"].includes(vigiaOutputState())) {
            delete displayedVigia[eid]
            delete pendingVigiaAck[eid]
            return
        }
        if (!island.vigiaPrivacyAllowed) {
            releaseUnpresentedVigia(eid);
            return;
        }
        pendingVigiaAck[eid].attempted = true
        displayedVigia[eid] = true
        vigiaAck.connectSource('"/usr/bin/capsule-core" --vigia-ack ' + eid)
        delete pendingVigiaAck[eid];
    }

    // Consume existing, verified Actions records. No new producer or transport.
    property string livingCursor: ''
    property string livingContinuity: 'initialization'
    property bool coreReadBusy: false
    property string actionEpisode: ''
    property int actionHandle: 0
    property real actionDeadline: 0
    readonly property var actionLabels: ({
        'system.memory': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking memory"), 'system.disk': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking storage"),
        'system.processes': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking processes"), 'system.services.failed': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking services"),
        'system.updates': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking for updates"), 'system.temperature': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking temperatures"),
        'system.network': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking network"), 'system.uptime': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking uptime"),
        'system.health': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking the system"), 'weather.hourly': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Checking weather"),
        'app.open': KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Opening application")
    })
    Component.onCompleted: { console.info('CapsuleIsland: Satellite Actions consumer v1 loaded'); checkOwner() }
    function clearActionTracking() {
        actionEpisode = ''
        actionHandle = 0
        actionDeadline = 0
    }
    function expireAction() {
        if (!actionHandle) return
        if (actionHandle !== island.satelliteActivityHandle || !island.aiSatelliteActive) {
            clearActionTracking()
        } else if (Date.now() / 1000 >= actionDeadline) {
            island.satelliteActivityUpdate(actionHandle, 'incomplete', KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Completion unconfirmed"))
            clearActionTracking()
        }
    }
    function consumeLiving(delivery) {
        if (!delivery || delivery.available === false || !delivery.snapshot
            || !Array.isArray(delivery.records) || typeof delivery.cursor !== 'string'
            || ['normal', 'initialization', 'discontinuity'].indexOf(delivery.continuity) < 0) return
        island.currentLiving = delivery.snapshot
        livingContinuity = delivery.continuity
        if (delivery.continuity !== 'normal') {
            island.releaseSatelliteObservation(island.satelliteObservationHandle, true)
            if (actionHandle)
                island.satelliteActivityUpdate(actionHandle, 'incomplete', KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Continuity unconfirmed"))
            clearActionTracking()
            livingCursor = delivery.cursor
            return
        }
        if (delivery.cursor === livingCursor) return
        livingCursor = delivery.cursor
        var now = Date.now() / 1000
        for (var i = 0; i < delivery.records.length; ++i) {
            var record = delivery.records[i]
            if (record.producer !== 'capsule.actions.v1' || record.source !== 'actions'
                || !record.episode_id || !actionLabels[record.action]) continue
            // A terminal record closes an admitted task even if Living deferred
            // its cosmetic presentation. It never creates an orphan appearance.
            if (record.event === 'ACTION_SUCCESS' || record.event === 'ACTION_FAILED') {
                if (actionHandle && record.episode_id === actionEpisode) {
                    var text = record.summary
                        ? record.summary
                        : (record.event === 'ACTION_SUCCESS'
                            ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Action completed")
                            : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "The action did not complete"))
            
                    if (record.event === 'ACTION_SUCCESS') {
                        island.satelliteActivityFinish(actionHandle, text)
                    } else {
                        island.satelliteActivityFail(actionHandle, text)
                    }
                }
                continue
            }
            if (record.event !== 'ACTION_START' || record.decision !== 'show_now'
                || record.presenter !== 'island' || !isFinite(record.expires_at)
                || Number(record.expires_at) <= now || Number(record.observed_at) > now
                || aiBusy || (island.aiSatelliteActive && !island.satelliteObservationOwnsSurface() && !island.notificationSurfaceOwnsSurface()) || actionHandle
                || island.notifAuto || island.islandMode === 'notif' || island.timerDoneShowing) continue
            island.interruptNotification()
            island.yieldSatelliteObservation()
            var handle = island.satelliteActivityStart('Capsule Actions', 'executing', actionLabels[record.action])
            if (handle) {
                actionHandle = handle
                actionEpisode = record.episode_id
                actionDeadline = Number(record.expires_at)
            }
        }
    }

    // Only the native bus hint and checkpoint pull cross the healthy path.
    // First bind the daemon-reported name owner to a Core Unix-socket receipt.
    readonly property string coreBusName: "org.capsuleos.CoreState"
    readonly property string coreBusPath: "/org/capsuleos/CoreState"
    property string dbusOwner: ""
    property string feedOwner: ""
    property string feedGeneration: ""
    property real feedSequence: -1
    property real wantedSequence: -1
    property int feedEpoch: 0
    property bool feedHealthy: false
    property var nativePending: null
    property bool authBusy: false
    property bool ownerLookup: false
    property var lastSnapshot: null

    DBus.SignalWatcher {
        service: "org.freedesktop.DBus"
        path: "/org/freedesktop/DBus"
        iface: "org.freedesktop.DBus"
        function dbusNameOwnerChanged(name, departed, arrived) {
            if (String(name) === senses.coreBusName) senses.replaceOwner(String(arrived))
        }
        function dbusNameAcquired(name) {}
        function dbusNameLost(name) {}
    }

    DBus.SignalWatcher {
        enabled: senses.feedOwner !== ""
        service: senses.feedOwner
        path: senses.coreBusPath
        iface: senses.coreBusName
        function dbusChanged(generation, sequence) {
            if (senses.feedOwner === "" || String(generation) !== senses.feedGeneration) return
            const n = Number(sequence)
            if (!Number.isSafeInteger(n) || n < 0 || n <= senses.feedSequence) return
            senses.wantedSequence = Math.max(senses.wantedSequence, n)
            senses.readNative()
        }
    }

    function busCall(service, path, iface, member, args, callback) {
        const reply = DBus.SessionBus.asyncCall({service: service, path: path, iface: iface,
                                                 member: member, arguments: args})
        let pending = true
        const deadline = nativeDeadline.createObject(senses)
        function finished() {
            if (!pending) return
            pending = false
            deadline.destroy()
            try { callback(reply.isError ? null : reply.values) }
            finally { reply.destroy() }
        }
        function expired() {
            if (!pending) return
            pending = false
            deadline.destroy()
            reply.destroy()
            callback(null)
        }
        deadline.triggered.connect(expired)
        reply.finished.connect(finished)
        deadline.start()
        if (reply.isFinished) Qt.callLater(finished)
    }

    Component { id: nativeDeadline; Timer { interval: 1500 } }

    function checkOwner() {
        if (ownerLookup) return
        ownerLookup = true
        const epoch = feedEpoch
        busCall("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                "GetNameOwner", [coreBusName], function(values) {
            ownerLookup = false
            if (feedEpoch === epoch) replaceOwner(values && values.length === 1 ? String(values[0]) : "")
        })
    }

    function replaceOwner(owner) {
        owner = /^:[0-9]+\.[0-9]+$/.test(owner) ? owner : ""
        if (owner !== dbusOwner) {
            ++feedEpoch
            dbusOwner = owner
            feedOwner = ""
            feedGeneration = ""
            feedSequence = -1
            wantedSequence = -1
            feedHealthy = false
            nativePending = null
        }
        if (owner && !feedOwner) authenticateOwner()
        if (!owner) readFallback()
    }

    function authenticateOwner() {
        if (authBusy || !dbusOwner) return
        authBusy = true
        coreIdentity.requestEpoch = feedEpoch
        coreIdentity.connectSource("/usr/bin/capsule-core --health")
    }

    Plasma5Support.DataSource {
        id: coreIdentity
        engine: "executable"
        property int requestEpoch: -1
        onNewData: function(sourceName, data) {
            if (data["exit code"] === undefined) return
            disconnectSource(sourceName)
            senses.authBusy = false
            if (requestEpoch !== senses.feedEpoch) {
                senses.authenticateOwner()
                return
            }
            try {
                const health = JSON.parse(data.stdout || '{}')
                const feed = health.island_feed
                if (Number(data["exit code"]) !== 0 || health.ready !== true ||
                        health.transport !== 'core_response' || !feed ||
                        feed.owner !== senses.dbusOwner || !/^[0-9a-f]{32}$/.test(feed.generation))
                    throw new Error("Core feed identity unavailable")
                senses.feedGeneration = feed.generation
                senses.feedOwner = feed.owner
                senses.readNative()
            } catch (_) {
                senses.feedHealthy = false
                senses.readFallback()
            }
        }
    }

    function feedFailed() {
        ++feedEpoch
        feedHealthy = false
        feedOwner = ""
        feedGeneration = ""
        nativePending = null
        readFallback()
    }

    function readNative() {
        if (!feedOwner || nativePending !== null) return
        const prior = feedSequence
        const owner = feedOwner
        const epoch = feedEpoch
        nativePending = 'read'
        busCall(owner, coreBusPath, coreBusName, 'Read', [livingCursor], function(values) {
            if (senses.feedEpoch !== epoch || senses.feedOwner !== owner) return
            senses.nativePending = null
            try {
                if (!values || values.length !== 1) throw new Error('Missing checkpoint')
                const envelope = JSON.parse(String(values[0]))
                const snapshot = envelope.snapshot
                const sequence = Number(snapshot.seq)
                if (envelope.generation !== senses.feedGeneration || snapshot.version !== 1 ||
                        !Number.isSafeInteger(sequence) || sequence < prior || sequence < 0 ||
                        !snapshot.living_delivery) throw new Error('Stale checkpoint')
                senses.feedSequence = sequence
                senses.feedHealthy = true
                senses.applySnapshot(snapshot, true)
                // A signal may have arrived while Read was pending. An opaque
                // Living cursor, not the D-Bus revision, defines record continuity.
                if (senses.wantedSequence > sequence) {
                    if (sequence === prior) senses.feedFailed()
                    else senses.readNative()
                }
            } catch (_) { senses.feedFailed() }
        })
    }

    function reconcileFeed() {
        if (!feedHealthy || !feedOwner || nativePending !== null) return
        const owner = feedOwner
        const epoch = feedEpoch
        nativePending = 'revision'
        busCall(owner, coreBusPath, coreBusName, 'Revision', [], function(values) {
            if (senses.feedEpoch !== epoch || senses.feedOwner !== owner) return
            senses.nativePending = null
            const seq = values && values.length === 2 ? Number(values[1]) : -1
            if (!values || String(values[0]) !== senses.feedGeneration ||
                    !Number.isSafeInteger(seq) || seq < senses.feedSequence) {
                senses.feedFailed()
                return
            }
            senses.wantedSequence = Math.max(senses.wantedSequence, seq)
            if (senses.wantedSequence > senses.feedSequence) senses.readNative()
        })
    }

    Timer { interval: 15000; running: senses.feedHealthy; repeat: true; onTriggered: senses.reconcileFeed() }
    Timer {
        interval: 2000; running: !senses.feedHealthy; repeat: true
        onTriggered: {
            if (!senses.dbusOwner) senses.checkOwner()
            else if (!senses.feedOwner) senses.authenticateOwner()
            senses.readFallback()
        }
    }

    function readFallback() {
        if (coreReadBusy || feedHealthy) return
        const quoted = "'" + livingCursor.replace(/'/g, "'\"'\"'") + "'"
        coreReadBusy = true
        coreReader.requestEpoch = feedEpoch
        coreReader.connectSource('"/usr/bin/capsule-core" --read --living-after ' + quoted + ' 2>/dev/null')
    }

    Plasma5Support.DataSource {
        id: coreReader
        engine: 'executable'
        property int requestEpoch: -1
        onNewData: function(sourceName, data) {
            if (data["exit code"] === undefined) return
            disconnectSource(sourceName)
            senses.coreReadBusy = false
            if (senses.feedHealthy || requestEpoch !== senses.feedEpoch || Number(data["exit code"]) !== 0) return
            try { senses.applySnapshot(JSON.parse(String(data.stdout)), true) }
            catch (_) { senses.aiBusy = false }
        }
    }

    // Local eligibility and expiry are independent of transport. Wait only
    // while an existing notice/action/offer or live state has a deadline.
    Timer {
        id: localDeadline
        onTriggered: if (senses.lastSnapshot) senses.applySnapshot(senses.lastSnapshot, false)
    }

    function scheduleLocal(snapshot) {
        const now = Date.now()
        let due = Infinity
        function deadline(seconds) {
            const t = Number(seconds) * 1000
            if (Number.isFinite(t) && t > now) due = Math.min(due, t - now + 25)
        }
        const vigia = snapshot.vigia || {}
        const vigiaAge = now / 1000 - Number(vigia.last_check || 0)
        if (vigiaAge >= 0 && vigiaAge <= 900) {
            deadline(Number(vigia.last_check) + 900)
            if ((snapshot.vigia_pending || []).some(event => !displayedVigia[event.event_id]))
                due = Math.min(due, 1000)
        }
        const offer = snapshot.update_offer
        if (validUpdate(offer) && offer.id !== lastPresentedUpdate) due = Math.min(due, 1000)
        if (snapshot.ai) deadline(Number(snapshot.ai.updated) + 45)
        if (actionHandle) deadline(actionDeadline)
        if (Number.isFinite(due)) {
            localDeadline.interval = Math.ceil(due)
            localDeadline.restart()
        } else localDeadline.stop()
    }

    function applySnapshot(snapshot, transportRead) {
        lastSnapshot = snapshot
        expireAction()
        try {
            var seq = Number(snapshot.seq || 0)
            var ai = snapshot.ai || {}
            var net = snapshot.network || {}

            // Estado persistente de AI: alimenta senseEnergy aunque no haya evento nuevo.
            var aiState = String(ai.state || 'idle')
            var busy = ['thinking', 'working', 'retrying', 'executing', 'streaming'].indexOf(aiState) >= 0
            var age = Date.now()/1000 - Number(ai.updated || 0)
            var freshAi = Number(ai.updated || 0)>0 && age>=0 && age<=45
            senses.aiBusy = busy && freshAi
            if (senses.aiBusy) senses.island.yieldUpdateNotice()
            if (!freshAi && senses.island.aiSatelliteActive
                && senses.island.satelliteActivitySource==='Capsule AI'
                && senses.island.aiSatelliteState!=='incomplete')
                senses.island.satelliteActivityUpdate(senses.island.satelliteActivityHandle,'incomplete',KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Recent status unconfirmed"))

            // Estado persistente de red: la aurora puede atenuarse sin ejecutar nmcli.
            var netState = String(net.state || 'unknown')
            if (netState !== 'unknown')
                senses.netDown = !Boolean(net.connected)

            const vigiaAge = Date.now()/1000 - Number((snapshot.vigia || {}).last_check || 0)
            senses.vigiaAttention = vigiaAge >= 0 && vigiaAge <= 900 &&
                ['warning', 'critical'].indexOf(String((snapshot.vigia || {}).state)) >= 0
            // AI usa Satellite v2: estado persistente en superficie independiente.
            var stamp = String(ai.updated || 0) + ':' + aiState
            if (stamp !== senses.aiStamp) {
                senses.aiStamp = stamp
                if (freshAi) {
                    if (senses.island.satelliteActivityStateValid(aiState)) senses.island.yieldSatelliteObservation()
                    var taskId=String(ai.task || '')
                    if(taskId && taskId!==senses.aiTaskId && senses.island.satelliteActivityStateValid(aiState)) {
                        senses.aiTaskId=taskId
                        senses.island.satelliteActivityStart('Capsule AI',aiState,String(ai.detail || ''))
                    } else senses.island.updateAiSatellite(aiState, String(ai.detail || ''))
                }
            }

            // Retry pending delivery even if seq did not change while busy.
            if (transportRead) senses.consumeLiving(snapshot.living_delivery)
            senses.consumeVigia(snapshot)
            senses.consumeUpdates(snapshot)

            // Si el snapshot no cambió, no generamos trabajo visual adicional.
            if (seq === senses.coreSeq) return
            senses.coreSeq = seq
            // Evento de red únicamente en una transición real, no al cargar Island.
            if (netState !== 'unknown') {
                if (senses.lastCoreNet && netState !== senses.lastCoreNet) {
                    var connected = Boolean(net.connected)
                    senses.island.showLivingEvent('net', connected ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Connection restored") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Offline"),
                        connected ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Island is back online") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Waiting for a network"),
                        connected ? 'network-wireless-connected-100' : 'network-wireless-offline', connected ? 0.62 : 0.86, 3800)
                }
                senses.lastCoreNet = netState
            }
        } catch (error) {
            console.warn('CapsuleIsland: Core snapshot exception: ' + String(error))
            senses.aiBusy = false
        } finally { scheduleLocal(snapshot) }
    }

    // --- Música: cambio de tema (MPRIS ya lo expone el puente) ---
    property string curTrack: senses.island.mpris ? senses.island.mpris.track : ""
    onCurTrackChanged: {
        if (senses.curTrack && senses.island.mpris && senses.island.mpris.playing)
            senses.island.sensePulsed('music', 0.7)
    }
    // --- Música: energía mientras suena (la aurora baila) ---
    property real musicEnergy: (senses.island.mpris && senses.island.mpris.playing) ? 1 : 0
    Behavior on musicEnergy { NumberAnimation { duration: 1500; easing.type: Easing.InOutQuad } }

    // Volume events reuse the installed KDE/PipeWire-compatible model; no polling.
    Loader {
        source: 'VolumeSphereSource.qml'
        onLoaded: item.volumeObserved.connect(senses.island.showVolumeSphere)
        onStatusChanged: if (status === Loader.Error) console.warn('CapsuleIsland: volume sphere source unavailable')
    }

    // --- Batería: /sys (10 s). Enchufar/desenchufar respira; <20% alerta ámbar. ---
    property string lastPowerState: ""
    property bool battLow: false
    Plasma5Support.DataSource {
        engine: "executable"
        connectedSources: ["for f in /sys/class/power_supply/BAT*/capacity; do printf '%s ' \"$(cat $f)\"; done; printf '| '; for f in /sys/class/power_supply/BAT*/status; do printf '%s ' \"$(cat $f)\"; done; echo"]
        interval: 10000
        onNewData: function(sourceName, data) {
            var out = String(data["stdout"] || "").trim()
            if (!out || out.indexOf("|") < 0) { senses.battLow = false; return }
            var halves = out.split("|")
            var cap = parseInt(halves[0].trim().split(/\s+/)[0]) || 100
            var st = (halves[1].trim().split(/\s+/)[0]) || ""
            if (!st) { senses.battLow = false; return }
            if (senses.lastPowerState && st !== senses.lastPowerState) {
                var charging = st === 'Charging' || st === 'Full'
                senses.island.showLivingEvent('power', charging ? KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Power connected") : KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "On battery"),
                    cap + '% disponible', charging ? 'battery-charging' : 'battery-060', 0.68, 3200)
            }
            senses.lastPowerState = st
            senses.battLow = (cap < 20 && st === "Discharging")
        }
    }



    // --- CPU: carga media (3 s). La aurora se agita con el trabajo. ---
    property real cpuEnergy: 0
    Plasma5Support.DataSource {
        engine: "executable"
        connectedSources: ["read -r load rest < /proc/loadavg && printf '%s %s\\n' \"$(nproc)\" \"$load\""]
        interval: 3000
        onNewData: function(sourceName, data) {
            var p = String(data["stdout"] || "").trim().split(/\s+/)
            if (p.length < 2) return
            var cores = parseInt(p[0]) || 1
            var load = parseFloat(p[1]) || 0
            var e = Math.max(0, Math.min(1, (load / cores - 0.3) / 0.9))
            senses.cpuEnergy = senses.cpuEnergy * 0.65 + e * 0.35
        }
    }

    // --- Desbloqueo confirmado por el observador nativo compartido. ---
    function confirmedScreenUnlock() {
        senses.island.showLivingEvent('wake', KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Welcome back"), KI18n.i18nd("plasma_applet_com.leza.capsuleisland", "Island is awake"), 'system-suspend-resume', 0.86, 3400)
    }

    // --- Hora en punto: guiño sutil. ---
    property int lastHour: -1
    Timer {
        interval: 20000; repeat: true; running: true
        onTriggered: {
            var d = new Date()
            if (d.getMinutes() === 0 && senses.lastHour !== d.getHours()) {
                senses.lastHour = d.getHours()
                senses.island.sensePulsed('hour', 0.3)
            }
        }
    }

}
