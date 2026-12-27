"""Project trusted ALPM events to the existing HUD/Island event vocabulary.
This module has no authority to approve or execute a transaction.
"""
import re

HEX32 = re.compile(r"[a-f0-9]{32}")
HEX64 = re.compile(r"[a-f0-9]{64}")

def project(plan, receipt, lines, *, phase="result"):
    op, digest = receipt["op"], receipt["digest"]
    if not HEX32.fullmatch(op) or not HEX64.fullmatch(digest) or receipt["launches"] != 1:
        raise ValueError("Recibo inválido")
    items = [{"name": p["name"], "before": p["before"], "after": p["after"]} for p in plan["packages"]]
    expected = {p["name"]: p["after"] for p in items}
    total = len(items)
    if not 0 < total <= 500 or len(expected) != total or receipt["total"] != total:
        raise ValueError("Lote incoherente")
    rows = []
    def emit(kind, **data):
        rows.append(dict(batch=op, seq=len(rows)+1, kind=kind, **data))
    emit("plan", manifest=digest, packages=total, plan=items, scope=f"{total} actualizaciones del plan exacto.")
    if phase == "plan":
        return rows
    emit("authorized", manifest=digest, approvals=1)
    done = set()
    active = None
    tasks = []
    pending_task = None
    for line in lines:
        kind, _, detail = line.partition(" ")
        if kind in ("INSTALL_START", "INSTALLED"):
            name, version = detail.split()
            if expected.get(name) != version or name in done or (active and name != active):
                raise ValueError("Evento fuera del lote")
            if kind == "INSTALL_START":
                if active:
                    raise ValueError("Inicio duplicado")
                active = name
                emit("install", done=len(done), total=total, package=name, completed=sorted(done))
            else:
                active = None
                done.add(name)
                emit("alpm_package_done", done=len(done), total=total, package=name)
        elif kind == "HOOK_START":
            if pending_task is not None or not re.fullmatch(r"[A-Za-z0-9_@.+-]+\.hook", detail):
                raise ValueError("Tarea incoherente")
            pending_task = detail
            task_phase = "posterior" if len(done) == total else "previa" if not done else "durante"
            tasks.append(dict(name=detail, phase=task_phase, state="En curso"))
            emit("alpm_task", task=detail, phase=task_phase, finished=False)
        elif kind == "HOOK_DONE":
            if pending_task != detail:
                raise ValueError("Fin de tarea sin inicio")
            tasks[-1]["state"] = "Terminó · efecto no comprobado"
            emit("alpm_task", task=detail, phase=tasks[-1]["phase"], finished=True)
            pending_task = None
    if phase == "running":
        return rows
    emit("verify", label="Cotejando el inventario instalado por separado")
    confirmed = receipt["confirmed"]
    if type(confirmed) is not int or not 0 <= confirmed <= total:
        raise ValueError("Recuento de verificación inválido")
    rc = receipt["alpm_status"]
    matched = rc == 0 and confirmed == total and receipt["status"] == "packages_verified"
    effects = receipt.get("hooks_effect") == "independently_verified" and not pending_task
    reasons = {
        "cancelled": "La preparación se canceló antes de instalar.",
        "space": "No hay espacio suficiente para descargar y aplicar el lote completo.",
        "changed": "Las fuentes o el inventario cambiaron. Comprueba y autoriza un plan nuevo.",
        "expired": "La autorización caducó o el equipo se reinició antes de instalar.",
        "validation": "No se pudo verificar el lote completo con la política de firmas vigente.",
        "interrupted": "La instalación perdió continuidad. Es posible que hayan quedado cambios parciales.",
    }
    if receipt["status"] == "not_started":
        reason = receipt.get("preparation_result")
        steps = {
            "space": "Abre Explorar → Archivos y disco, libera espacio en la unidad que lo necesita y vuelve a buscar actualizaciones.",
            "validation": "No desactives las firmas. Vuelve a consultar las fuentes; si el aviso se repite, guarda los detalles y pide ayuda.",
            "changed": "Busca actualizaciones de nuevo y revisa el lote antes de autorizarlo.",
            "expired": "Busca actualizaciones de nuevo para revisar y autorizar un plan vigente.",
            "cancelled": "Puedes seguir usando el equipo. Busca actualizaciones cuando quieras intentarlo de nuevo.",
        }
        emit("result", status="failed", label="No se inició la instalación", confirmed=0, total=total, checks=0,
             missing=reasons.get(reason, "Impedimento de preparación."),
             next_step=steps.get(reason, "Revisa los detalles antes de volver a intentarlo."))
        return rows
    if receipt["status"] == "interrupted":
        emit("result", status="uncertain", label="La instalación se interrumpió", confirmed=confirmed, total=total, checks=1,
             missing=reasons["interrupted"],
             assertions=[dict(label="Versiones instaladas", state=f"{confirmed}/{total} cotejadas"),
                         dict(label="Tareas del sistema", state="Efecto no comprobado")],
             next_step="No inicies otra actualización ni borres el bloqueo de Pacman. Si necesitas revisar la base de paquetes, abre Konsole y ejecuta pacman -Dk. Solo comprueba; no instala ni repara.")
        return rows
    status = "verified" if matched and effects else "partial"
    missing = "" if status == "verified" else ("Efecto de las tareas del sistema sin comprobar." if matched else "La transacción o el inventario no coinciden con el plan.")
    emit("result", status=status, confirmed=confirmed, total=total, missing=missing, checks=1,
         assertions=[dict(label="Versiones instaladas", state=f"{confirmed}/{total} cotejadas"),
                     dict(label="Tareas del sistema", state="Comprobadas" if effects else "Efecto no comprobado")],
         next_step="" if status=="verified" else "Volver a verificar el mismo lote, sin instalar otra vez.")
    return rows
