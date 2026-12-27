#!/usr/bin/python3
"""Privileged entry points invoked explicitly through native pkexec/terminal."""
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import uuid

def main():
    if os.geteuid() != 0 or len(sys.argv) != 2:
        return 2
    operation = sys.argv[1]
    if operation == "upgrade":
        if Path("/run/archiso/cowspace").is_mount():
            print("La actualización persistente está disponible en AurviOS instalado.")
            return 1
        return subprocess.call(["pacman", "-Syu"])
    if operation != "mirrors":
        return 2
    with open("/run/capsule-maintenance.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        current = Path("/etc/pacman.d/mirrorlist")
        fd, name = tempfile.mkstemp(prefix=".capsule-mirrors-", dir=current.parent)
        os.close(fd)
        temporary = Path(name)
        try:
            subprocess.run(["reflector", "--protocol", "https", "--completion-percent", "100",
                            "--age", "12", "--latest", "20", "--number", "8",
                            "--sort", "rate", "--save", str(temporary)], check=True, timeout=180)
            servers = [line for line in temporary.read_text().splitlines() if line.startswith("Server = https://")]
            if len(servers) < 3:
                raise RuntimeError("No se obtuvieron tres mirrors HTTPS válidos.")
            backup = Path("/var/lib/capsule/mirror-backups")
            backup.mkdir(parents=True, exist_ok=True, mode=0o700)
            if current.exists():
                shutil.copy2(current, backup/(str(time.time_ns())+"-"+uuid.uuid4().hex+".mirrorlist"))
            temporary.chmod(0o644)
            os.replace(temporary, current)
            print("Mirrors optimizados. Copia anterior conservada en /var/lib/capsule/mirror-backups.")
            if Path("/run/archiso/cowspace").is_mount():
                print("El cambio pertenece a esta sesión Live.")
            return 0
        finally:
            temporary.unlink(missing_ok=True)

if __name__ == "__main__":
    sys.exit(main())
