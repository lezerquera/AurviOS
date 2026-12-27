.pragma library

function mode(thinking, state, responseEnergy, pending, actionState, errorVisible) {
    if (pending || actionState === "pending") return "approval";
    if ((thinking && (state === "working" || state === "executing")) || actionState === "running" || actionState === "executing") return "working";
    if (thinking) {
        if (state === "streaming" && responseEnergy > 0.05) return "receiving";
        return "waiting";
    }
    if (errorVisible === undefined ? state === "failed" : errorVisible) return "error";
    return "idle";
}

function responseLevel(previous, next) {
    if (!next || next === previous) return 0;
    return Math.min(1, 0.32 + Math.max(1, next.length - previous.length) / 100);
}

function speed(mode) {
    return ({idle: 0.55, waiting: 0.72, receiving: 1.35, working: 0.95, approval: 0.42, error: 0.42})[mode] || 0.55;
}
