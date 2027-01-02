pragma Singleton
import QtQuick
import "InteractionTokens.js" as Tokens
QtObject {
    // Pure grammar: no Reader, state, timer, event source or animation.
    readonly property real pressedScale: 0.97
    function baseDuration(role) {
        switch(role) {
        case "hover": return 250
        case "press": return 120
        case "release": return 160
        case "enter": return 220
        case "exit": return 160
        case "change": return 180
        default: return 0
        }
    }
    function duration(spec, role, motionAllowed, baseMs) {
        const base = baseDuration(role)
        if (motionAllowed !== true || base === 0) return 0
        // Optional historical finite decorative timing only; no semantic
        // progress, alert or activity timings may pass through this API.
        const historical = typeof baseMs === "number" && Number.isInteger(baseMs) && baseMs >= 80 && baseMs <= 350
        return Tokens.duration(historical ? baseMs : base, Tokens.rimSpec(spec).speed)
    }
    function easing(role) {
        switch(role) {
        case "exit": return Easing.InCubic
        case "change": return Easing.InOutCubic
        case "hover": case "press": case "release": case "enter": return Easing.OutCubic
        default: return Easing.Linear
        }
    }
}
