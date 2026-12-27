from copy import deepcopy


_ACTIVE_HEALTH = ("HEALTHY", "SCHEDULED", "VERIFIED_FOR_SELF_INSPECT")
_REVIEW_RECOMMENDATION = (
    "Revisar la evidencia y su alcance antes de ampliar capacidades."
)


def _classify(component_id, runtime_class, health, core_is_healthy):
    if component_id == "foundation" and not core_is_healthy:
        return "UNKNOWN"
    if runtime_class != "OBSERVED":
        return "UNKNOWN"
    if health in _ACTIVE_HEALTH:
        return "ACTIVE"
    if health in ("DISABLED", "DEGRADED"):
        return health
    return "UNKNOWN"


def _weakness(component_id, record, runtime_class):
    status = record["status"]
    impact = deepcopy(record["scope"])
    confidence = "high" if runtime_class == "OBSERVED" else "low"
    recommendation = _REVIEW_RECOMMENDATION

    if status == "DISABLED":
        title = "Deshabilitado explícitamente; no es un fallo"
        severity = "info"
        confidence = "high"
        impact = (
            "Esta capacidad está deshabilitada según la fuente indicada; "
            "no implica bloqueo visual."
        )
        recommendation = "Conservar la configuración hasta una decisión autorizada."
    elif status == "DEGRADED":
        title = "Operación limitada"
        severity = "warning"
    else:
        title = "Operación sin verificar"
        severity = "info"

    return {
        "component": component_id,
        "title": title,
        "severity": severity,
        "confidence": confidence,
        "evidence": deepcopy(record),
        "impact": impact,
        "recommendation": recommendation,
    }


def inspect(report):
    """Project a Capsule report into component records and a summary."""
    observed_at = report["observed_at"]
    rows = report["components"]
    relations = deepcopy(report["links"])

    core_is_healthy = any(
        row["id"] == "core" and row["runtime"]["health"] == "HEALTHY"
        for row in rows
    )

    components = {}
    weaknesses = []
    counts = {"ACTIVE": 0, "DISABLED": 0, "DEGRADED": 0, "UNKNOWN": 0}

    for row in rows:
        component_id = row["id"]
        runtime = row["runtime"]
        runtime_class = runtime["class"]
        health = runtime["health"]
        status = _classify(component_id, runtime_class, health, core_is_healthy)
        record = {
            "name": deepcopy(row["name"]),
            "status": status,
            "scope": deepcopy(runtime["reason"]),
            "evidence": deepcopy(runtime),
            "observed_at": observed_at,
            "freshness": "point_in_time" if status == "ACTIVE" else "see_evidence",
        }
        components[component_id] = record
        counts[status] += 1
        if status != "ACTIVE":
            weaknesses.append(_weakness(component_id, record, runtime_class))

    return {
        "version": 1,
        "inspector": "capsule-self-inspector-v1",
        "inspected_at": observed_at,
        "components": components,
        "relations": relations,
        "weaknesses": weaknesses,
        "summary": {
            "components_total": len(components),
            "components_active": counts["ACTIVE"],
            "components_disabled": counts["DISABLED"],
            "components_degraded": counts["DEGRADED"],
            "components_unknown": counts["UNKNOWN"],
            "weaknesses_total": len(weaknesses),
        },
        "limits": (
            "Evidence projection only; ACTIVE retains scope. "
            "No repairs, Actions, LLM or visual confirmation."
        ),
    }
