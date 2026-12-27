"""Resolve the image actually mounted by Archiso before partitioning."""
from pathlib import Path
import os
import re
import subprocess


def output(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.PIPE, timeout=15).strip()


def run():
    mount = "/run/archiso/airootfs"
    directory = Path("/run/capsule-installer")
    try:
        device = output("findmnt", "-rn", "-M", mount, "-t", "squashfs", "-o", "SOURCE")
        if not re.fullmatch(r"/dev/loop[0-9]+", device):
            raise ValueError("Archiso no tiene una imagen SquashFS montada en " + mount)
        # The mounted, read-only loop remains usable even if the boot medium was detached.
        if output("blockdev", "--getro", device) != "1":
            raise ValueError("El dispositivo de la imagen permite escritura.")
        output("unsquashfs", "-s", device)
        directory.mkdir(mode=0o700, exist_ok=True)
        temporary = directory / "image.next"
        temporary.unlink(missing_ok=True)
        temporary.symlink_to(device)
        os.replace(temporary, directory / "airootfs.sfs")
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        return ("No se puede verificar la imagen de instalación.", str(exc))
    return None
