.pragma library
// The anchor is an observation reference, never an authorization or command.
// Adapter dispatch is explicitly allowlisted; more observers may be added
// independently without introducing incident-name conditions in the HUD.
function accepted(v, caseId) {
    return !!v && typeof v.caseId==="string" && v.caseId.length===32 && typeof v.anchorId==="string" && v.anchorId.length===64 && v.kind==="local-diagnostic-anchor-v1" &&
        /^[0-9a-f]{32}$/.test(v.caseId) && (!caseId || v.caseId===caseId) &&
        /^[0-9a-f]{64}$/.test(v.anchorId) && v.adapter==="systemd-unit" &&
        ["system","user"].includes(v.scope) && typeof v.target==="string" &&
        /^[A-Za-z0-9_:.@\\-]{1,185}$/.test(v.target) && !v.target.startsWith("-") && !/\s/.test(v.target) &&
        Number.isSafeInteger(v.observedAt) && v.observedAt>0 && v.observedAt<=Date.now()/1000+60 &&
        ["failed","active","inactive","unknown"].includes(v.state) &&
        ["mind-case","vigia"].includes(v.source) && typeof v.result==="string" &&
        /^[a-zA-Z0-9_-]{0,80}$/.test(v.result)
}
function rows(values, caseId) {
    if (!Array.isArray(values) || !/^[0-9a-f]{32}$/.test(caseId)) return []
    const seen={}
    return values.filter(v=>accepted(v,caseId) && v.state==="failed" && !seen[v.anchorId] && (seen[v.anchorId]=true)).slice(-12)
}
function diagnosisParams(v) {
    if (!accepted(v,v && v.caseId)) return null
    // Only registered read-only adapter arguments; no shell text from evidence.
    return {scope:v.scope,unit:v.target,checked_at:v.observedAt,source:v.source}
}

// Qt's JS engine does not implement Array.flatMap on this target.
function serviceActivityRows(checks) {
    const result=[]
    for (const check of (checks || [])) {
        if (!check || !["services:system","services:user"].includes(check.id)) continue
        const states=check.notice_states || {}
        for (const unit of Object.keys(states)) {
            const state=states[unit]
            if (!state || typeof unit!=="string" || !/^[A-Za-z0-9_:.@\-]{1,185}$/.test(unit) ||
                    unit.startsWith("-") || !Number.isFinite(state.failed_at)) continue
            result.push({scope:check.id==="services:system"?"system":"user",unit:unit,
                source:"activity",checked_at:state.failed_at,invocation:state.invocation,reason:state.reason,
                active:state.decision && state.decision.condition==="alert"})
            if (result.length>=32)return result
        }
        for (const old of (check.notice_history || [])) {
            if (!old || !Number.isFinite(old.checked_at) || typeof old.unit!=="string" ||
                !/^[A-Za-z0-9_:.@\-]{1,185}$/.test(old.unit) || old.unit.startsWith("-") ||
                !/^[a-f0-9]{32}$/.test(old.invocation)) continue
            result.push({scope:check.id==="services:system"?"system":"user",unit:old.unit,
                source:"activity",checked_at:old.checked_at,invocation:old.invocation,reason:old.reason,
                active:false,historical:true})
            if(result.length>=32)return result
        }
    }
    return result
}

// Technical subject identity is independent of whether Living surfaces an alert.
// It is a read reference, not a plan or permission.
function technicalServiceBinding(check,unit,invocation) {
    if (!check || check.id!=="services:system" || check.status!=="alert" ||
        typeof unit!=="string" || !/^[A-Za-z0-9_:.@\-]{1,185}$/.test(unit) || unit.startsWith("-") ||
        !/^[a-f0-9]{32}$/.test(invocation) || !(check.units||[]).includes(unit) ||
        (check.invocations||{})[unit]!==invocation) return null
    const state=(check.notice_states||{})[unit]
    const episode=state && state.decision && state.decision.episode
    if (!state || !state.decision || state.invocation!==invocation || state.decision.condition!=="alert" ||
        !/^[a-f0-9]{64}$/.test(episode)) return null
    return {subjectEpisode:episode,invocation:invocation}
}
function technicalServiceCurrent(finding,check) {
    if (!finding || finding.scope!=="system" || finding.incident!=="services:system") return false
    const actual=technicalServiceBinding(check,finding.unit,finding.invocation)
    return !!actual && actual.subjectEpisode===finding.subjectEpisode
}
