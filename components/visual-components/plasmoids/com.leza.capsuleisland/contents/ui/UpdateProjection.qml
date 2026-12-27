import QtQuick
import org.capsuleos.localupdate 1.0
import "UpdateEvidence.js" as Model
import "UpdateActivity.js" as Activity
Item {
    id: root
    width: 0; height: 0; visible: false
    readonly property var value: decode(session.tape)
    readonly property bool approvalInFlight: session.approvalInFlight
    readonly property bool approvalUnconfirmed: session.approvalUnconfirmed
    signal openBatch(string batch)
    function authorizeCurrent() {
        if (value && value.stage==="plan" && value.manifest)
            session.authorize(value.batch,value.manifest)
    }
    function requestOpen(batch) { if(Model.route(value,batch)) session.open(batch) }
    function decode(tape) {
        if(!tape) return null
        try {
            const rows=JSON.parse(tape)
            if(!Array.isArray(rows) || !rows.length || rows.length>4096) return null
            let state=Model.initial()
            for(const e of rows) {
                const next=Model.feed(state,e)
                if(next===state)return null
                state=next
            }
            return Object.assign({},state,{activity:Activity.describe(rows)})
        } catch (_) { return null }
    }
    UpdateSession {
        id: session
        onOpenBatch: (key) => { if (Model.route(root.value,key)) root.openBatch(key) }
    }
}

