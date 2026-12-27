"""Prepare only the mounted target created by Calamares."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import libcalamares


LIVE_REPO = b"Include = /usr/share/capsule/repository-live.conf"
DEST_REPO = b"Include = /usr/share/capsule/repository.conf"

def configure_target_repository(root):
    """Switch only the expected cloned Live manifest, without network access."""
    config = root / "etc/pacman.conf"
    if config.is_symlink() or not config.is_file():
        raise ValueError("pacman.conf del destino no es un archivo regular")
    dest = (root / "usr/share/capsule/repository.conf").read_bytes().splitlines()
    mirror = (root / "etc/pacman.d/capsule-mirrorlist").read_bytes().splitlines()
    https = (root / "etc/pacman.d/capsule-mirrorlist.https").read_bytes().splitlines()
    if (b"SigLevel = Required DatabaseRequired" not in dest
        or b"Include = /etc/pacman.d/capsule-mirrorlist" not in dest
        or b"Include = /etc/pacman.d/capsule-mirrorlist.https" not in mirror
        or https != [b"Server = https://repo.aurvios.org/beta1/$arch"]):
        raise ValueError("perfil HTTPS o requisitos de firma inesperados")
    raw = config.read_bytes()
    lines = raw.splitlines(keepends=True)
    normalized = [line.strip() for line in lines]
    count_live, count_dest = normalized.count(LIVE_REPO), normalized.count(DEST_REPO)
    if (count_live, count_dest) == (0, 1):
        return
    if (count_live, count_dest) != (1, 0):
        raise ValueError("no se reconoce una única inclusión del repositorio Live")
    idx = normalized.index(LIVE_REPO)
    lines[idx] = lines[idx].replace(LIVE_REPO, DEST_REPO, 1)
    with tempfile.NamedTemporaryFile(dir=config.parent, prefix=".capsule-pacman-", delete=False) as temp:
        staged = Path(temp.name)
        try:
            temp.write(b"".join(lines))
            temp.flush()
            st = config.stat()
            os.fchown(temp.fileno(), st.st_uid, st.st_gid)
            os.fchmod(temp.fileno(), st.st_mode & 0o777)
            os.fsync(temp.fileno())
            os.replace(staged, config)
        finally:
            staged.unlink(missing_ok=True)


def run():
    value = libcalamares.globalstorage.value("rootMountPoint")
    if not value:
        return ("Destino de instalación ausente", "")
    root = Path(value).resolve()
    if root == Path("/") or not os.path.ismount(root) or not (root/"etc/os-release").is_file():
        return ("Destino de instalación no válido", str(root))
    if any(line.split(":", 1)[0] == "capsule-live" for line in (root/"etc/passwd").read_text().splitlines()):
        subprocess.run(["chroot", str(root), "userdel", "--force", "capsule-live"], check=True)
    paths = [
        "home/capsule-live", "root/.codex", "root/.local/state/capsule-agent",
        "etc/systemd/system/etc-pacman.d-gnupg.mount",
        "etc/pacman.d/gnupg", "etc/skel/.codex", "etc/skel/.config/capsule/welcome", "etc/skel/.config/capsule-agent",
        "etc/skel/.local/state/capsule-agent", "etc/skel/.local/share/capsule-agent",
        "etc/ssh/sshd_config.d/10-archiso.conf",
        "etc/systemd/system/choose-mirror.service",
        "etc/systemd/system/multi-user.target.wants/choose-mirror.service",
        "etc/systemd/system/pacman-init.service",
        "etc/systemd/system/multi-user.target.wants/pacman-init.service",
        "etc/systemd/system/livecd-talk.service",
        "etc/systemd/system/multi-user.target.wants/livecd-talk.service",
        "etc/systemd/system/livecd-alsa-unmuter.service",
        "etc/systemd/system/sound.target.wants/livecd-alsa-unmuter.service",
        "usr/local/bin/choose-mirror", "usr/local/bin/Installation_guide",
        "etc/skel/.local/state/capsule", "etc/skel/.cache",
        "etc/sudoers.d/80-capsule-live", "etc/sddm.conf.d/91-capsule-autologin.conf",
        "etc/systemd/system/capsule-live-user.service",
        "etc/systemd/system/graphical.target.wants/capsule-live-user.service",
        "etc/systemd/system/sddm.service.d/10-capsule-live-user.conf",
        "usr/local/lib/capsule-live", "etc/mkinitcpio.conf.d/archiso.conf",
        "etc/NetworkManager/system-connections", "etc/netplan",
        "var/log/calamares.log",
    ]
    for relative in paths:
        target = root/relative
        if target.is_symlink() or target.is_file():
            target.unlink(missing_ok=True)
        elif target.is_dir():
            shutil.rmtree(target)
    (root/"etc/NetworkManager/system-connections").mkdir(parents=True, mode=0o700, exist_ok=True)
    (root/"etc/motd").write_text("AurviOS Beta 1\n")
    repository = root/"var/lib/capsule/repository"
    if not repository.is_dir():
        return ("Repositorio AurviOS ausente", "Faltan los paquetes firmados para el sistema instalado.")
    kernels = list((root/"usr/lib/modules").glob("*/vmlinuz"))
    if len(kernels) != 1:
        return ("Núcleo de instalación ambiguo", "Se esperaba un único núcleo Linux.")
    shutil.copy2(kernels[0], root/"boot/vmlinuz-linux")
    try:
        configure_target_repository(root)
    except (OSError, ValueError) as exc:
        return ("No se pudo configurar el repositorio de AurviOS en el destino", str(exc))
    return None
