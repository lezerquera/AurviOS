#!/usr/bin/env python3
"""Capsule Welcome — backend de solo lectura (Fase 2).

Devuelve información del sistema como JSON por stdout. No escribe nada,
no usa sudo, no actualiza paquetes, no crea snapshots, no guarda llaves.
La llave de Capsule AI NUNCA se imprime ni se recibe por argumentos:
solo se comprueba si existe el campo en el config local (sí/no).

Uso:
    python3 capsule-welcome-backend.py --json          # salud del sistema
    python3 capsule-welcome-backend.py --luna-status  # estado del config de Luna
"""
from aurvios_i18n import _ as _aurvi_tr
import argparse
import json
import os
import re
import shutil
import subprocess
import sys


def run(cmd, timeout=10):
    """Ejecuta un comando de solo lectura. Devuelve su stdout o ''."""
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout, check=False)
        return proc.stdout or ""
    except (OSError, subprocess.TimeoutExpired, ValueError):
        return ""


def cpu_model():
    try:
        with open("/proc/cpuinfo", encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                if line.startswith("model name"):
                    return line.split(":", 1)[1].strip()
    except OSError:
        pass
    return _aurvi_tr('not detected')


def memory():
    total_kb = 0
    avail_kb = 0
    try:
        with open("/proc/meminfo", encoding="utf-8", errors="ignore") as fh:
            for line in fh:
                if line.startswith("MemTotal:"):
                    total_kb = int(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    avail_kb = int(line.split()[1])
    except (OSError, ValueError):
        pass
    if total_kb <= 0:
        return {"total_gb": 0, "usado_pct": 0}
    usado = total_kb - avail_kb
    return {"total_gb": round(total_kb / 1024 / 1024, 1),
            "usado_pct": round(usado * 100 / total_kb)}


def disk():
    out = run(["df", "-h", "--output=target,size,used,avail,pcent", "/"])
    lines = [l.split() for l in out.strip().splitlines() if l.strip()]
    if len(lines) >= 2:
        row = lines[1]
        return {"tipo": _aurvi_tr('Live system (/)') if os.path.isdir("/run/archiso") else _aurvi_tr('Installed system (/)'), "total": row[1] if len(row) > 1 else "?",
                "usado": row[2] if len(row) > 2 else "?",
                "libre": row[3] if len(row) > 3 else "?",
                "usado_pct": row[4] if len(row) > 4 else "?"}
    return {"total": "?", "usado": "?", "libre": "?", "usado_pct": "?"}


def gpu():
    if shutil.which("lspci"):
        out = run(["lspci"], timeout=10)
        for line in out.splitlines():
            if "VGA" in line or "3D controller" in line:
                return line.split(":", 2)[-1].strip()
    return _aurvi_tr('not detected (lspci unavailable)')


def updates_count():
    from pathlib import Path
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    from capsule_updates import observe
    value = observe()
    return {"disponible": value["ok"],
            "pendientes": len(value["stdout"].splitlines()) if value["ok"] else -1,
            "estado": value["state"], "bases_activas": value.get("active_databases"),
            "nota": "" if value["ok"] else value["state"]}


def snapshots():
    """Report Snapper subvolumes only when the observation actually succeeds."""
    if os.path.ismount("/run/archiso/cowspace"):
        return {"disponible": False, "lista": [], "nota": _aurvi_tr('Persistent recovery is configured on the installed system.')}
    if not shutil.which("btrfs"):
        return {"disponible": False, "lista": [], "nota": _aurvi_tr('btrfs unavailable')}
    try:
        result = subprocess.run(["btrfs", "subvolume", "list", "/"],
                                capture_output=True, text=True, timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return {"disponible": False, "lista": [], "nota": _aurvi_tr('Could not check snapshots.')}
    if result.returncode:
        return {"disponible": False, "lista": [], "nota": _aurvi_tr('Check unavailable: verify the filesystem and administrator permissions.')}
    names = []
    for line in result.stdout.splitlines():
        match = re.search(r"path\s+(.+)$", line)
        if match and re.search(r"(?:^|/)\.snapshots/\d+/snapshot$", match.group(1)):
            names.append(match.group(1))
    return {"disponible": True, "lista": names[:20],
            "nota": "" if names else _aurvi_tr('No visible Snapper snapshots on the root filesystem.')}


def network():
    if shutil.which("nmcli"):
        out = run(["nmcli", "-t", "-f", "STATE", "general"], timeout=10)
        if out.strip():
            return out.strip().splitlines()[0].strip()
    # Respaldo: ¿hay alguna interfaz con estado up?
    try:
        base = "/sys/class/net"
        for name in sorted(os.listdir(base)):
            if name == "lo":
                continue
            with open(os.path.join(base, name, "operstate"),
                      encoding="utf-8", errors="ignore") as fh:
                if fh.read().strip() == "up":
                    return _aurvi_tr('connected (') + name + ")"
    except OSError:
        pass
    return _aurvi_tr('no connection detected')


def system_json(include_updates=True):
    return {
        "cpu": cpu_model(),
        "memoria": memory(),
        "disco": disk(),
        "gpu": gpu(),
        **({"actualizaciones": updates_count()} if include_updates else {}),
        "snapshots": snapshots(),
        "red": network(),
    }


def luna_status():
    """Estado del config de Luna. Solo devuelve sí/no, NUNCA la llave."""
    path = os.path.expanduser("~/.config/capsule-agent/config.json")
    exists = os.path.isfile(path)
    key_present = False
    route = ""
    if exists:
        try:
            with open(path, encoding="utf-8", errors="ignore") as fh:
                data = json.load(fh)
            if isinstance(data, dict):
                for key in ("api_key", "apiKey", "key", "openai_api_key"):
                    val = data.get(key)
                    if isinstance(val, str) and val.strip():
                        key_present = True
                route = str(data.get("route", "") or "")
        except (OSError, ValueError, TypeError):
            pass
    return {"config_exists": exists, "key_present": key_present,
            "route": route, "config_path": path}


def main(argv=None):
    parser = argparse.ArgumentParser(description=_aurvi_tr('AurviOS Welcome (read only)'))
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--luna-status", action="store_true")
    args = parser.parse_args(argv)
    if args.luna_status:
        print(json.dumps(luna_status(), ensure_ascii=False))
    else:
        print(json.dumps(system_json(), ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
