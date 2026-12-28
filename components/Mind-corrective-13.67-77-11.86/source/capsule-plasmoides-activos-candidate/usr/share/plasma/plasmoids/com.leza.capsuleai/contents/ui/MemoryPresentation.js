.pragma library
// Presentation only. Separate complete sentences emitted by the existing catalog.
// Unknown wording falls back to verbatim answer; never infer from a number or absent field.
function split(answer) {
    const raw = String(answer || "").trim()
    const starts = ["La espera fue baja.", "Wait was low.",
        "Hay tareas que esperan memoria.", "Some tasks are waiting for memory.",
        "Sin una ventana vigente de espera no puedo distinguir uso normal de presión.",
        "Without a current wait window, I cannot distinguish normal use from pressure.",
        "La espera tiene nivel intermedio;", "Wait is at an intermediate level;"]
    let index = -1, matched = ""
    for (const phrase of starts) {
        const idx = raw.lastIndexOf(phrase)
        if (idx > index) { index = idx; matched = phrase }
    }
    if (index >= 0) return {conclusion:matched, advice:raw.slice(index+matched.length).trim(), scope:raw.slice(0,index).trim()}
    return {conclusion:"", advice:raw, scope:""}
}
