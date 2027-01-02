// SPDX-License-Identifier: GPL-3.0-or-later
// AurviOS original: one existing structural Reader, no new state store.
import QtQuick
import Aurvi.Studio 1.0 as Studio
Item {
    id: style
    visible: false
    width: 0; height: 0
    property bool report: true
    Studio.Reader {
        id: preference
        scope: "popovers"
        report: style.report
        baseline: ({border:true, width:1.5, strength:1, edge:"#dceef7"})
    }
    readonly property var patch: preference.patch
    function bounded(key, fallback, min, max) {
        const v = patch[key]
        return typeof v === "number" && Number.isFinite(v) && v >= min && v <= max ? v : fallback
    }
    readonly property bool borderEnabled: typeof patch.border === "boolean" ? patch.border : true
    readonly property real edgeWidth: borderEnabled ? bounded("width",1.5,0,2) : 0
    readonly property real edgeStrength: bounded("strength",1,0,1)
    readonly property color edgeColor: typeof patch.edge === "string" && /^#[0-9a-fA-F]{6}$/.test(patch.edge) ? patch.edge : "#dceef7"
    readonly property real corner: 16
}
