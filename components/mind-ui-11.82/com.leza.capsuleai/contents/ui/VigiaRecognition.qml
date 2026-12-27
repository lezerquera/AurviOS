import QtQuick
import org.kde.plasma.plasma5support as Plasma5Support

Item {
    id: root
    visible: false
    property var presented: ({})
    property var pending: ({})

    signal completed(string episode, string revision, bool confirmed, string outcome)

    function receive(episode, revision, unit, selectedUnits, checks) {
        if (!/^vigia:[a-z_:]+:[0-9]{1,12}$/.test(episode) ||
                !/^vigia-transition:[0-9]+$/.test(revision)) {
            console.warn("[capsule.vigia.seen] recepción con identidad inválida")
            return
        }
        console.info("[capsule.vigia.seen] recibido", episode, revision)
        const check = (checks || []).find(row =>
            row.status === "alert" && row.episode_id === episode && row.episode_revision === revision)
        const units = check ? (check.units || []) : selectedUnits
        if (units.length) {
            if (!units.includes(unit)) {
                complete(episode, revision, false, "selection_mismatch")
                return
            }
            const key = episode + "/" + revision
            const inspected = root.presented[key] || []
            if (!inspected.includes(unit)) inspected.push(unit)
            root.presented[key] = inspected
            if (!units.every(name => inspected.includes(name))) {
                console.info("[capsule.vigia.seen] diagnóstico parcial", episode, revision)
                return
            }
        }
        const source = "/usr/bin/timeout --kill-after=1s 3s /usr/bin/capsule-core --vigia-seen " + episode + " " + revision
        if (root.pending[source]) return
        root.pending[source] = {episode:episode, revision:revision, deadline:Date.now()+5000}
        console.info("[capsule.vigia.seen] lanzado capsule-core --vigia-seen", episode, revision)
        transport.connectSource(source)
    }

    function complete(episode, revision, confirmed, outcome) {
        console.info("[capsule.vigia.seen] resultado", episode, revision, outcome)
        root.completed(episode, revision, confirmed, outcome)
    }

    function expire() {
        const now = Date.now()
        for (const source of Object.keys(root.pending)) {
            const request = root.pending[source]
            if (request && now >= request.deadline) {
                delete root.pending[source]
                transport.disconnectSource(source)
                root.complete(request.episode, request.revision, false, "no_response")
            }
        }
    }

    Plasma5Support.DataSource {
        id: transport
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            const request = root.pending[source]
            if (!request || data["exit code"] === undefined) return
            delete root.pending[source]
            disconnectSource(source)

            const code = Number(data["exit code"])
            const output = String(data.stdout || "").trim()
            let result = null
            if (output) {
                try { result = JSON.parse(output) } catch (error) {}
            }
            const matches = !!result && result.episode_id === request.episode &&
                            result.revision === request.revision
            const accepted = !!result && result.accepted === true
            const persisted = !!result && result.persisted === true
            const confirmed = code === 0 && matches && accepted && persisted
            console.info("[capsule.vigia.seen] respuesta", request.episode, request.revision,
                         "exit", code, "identidad", matches, "accepted", accepted, "persisted", persisted)
            let outcome = "confirmed"
            if (!confirmed) {
                if (code === 124 || code === 137 || !output || (result && result.ready === false))
                    outcome = "no_response"
                else if (!result || typeof result !== "object")
                    outcome = "invalid_json"
                else if (!matches)
                    outcome = "identity_mismatch"
                else
                    outcome = result.error === "obsolete_revision" ? "obsolete_revision" : "not_persisted"
            }
            root.complete(request.episode, request.revision, confirmed, outcome)
        }
    }
}
