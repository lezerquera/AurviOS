#!/usr/bin/env python3
"""Resolve an installed player's icon. Read-only, no network or execution.

The MPRIS PID identifies sandboxed applications via their own .flatpak-info;
otherwise only the declared DesktopEntry is used. No title/brand guessing.
"""
import configparser
import json
import os
from pathlib import Path
import re
import sys

IDENTIFIER = re.compile(r'[A-Za-z0-9][A-Za-z0-9_.-]{0,127}\Z')


def small_config(path):
    with path.open('r', encoding='utf-8') as stream:
        text = stream.read(65537)
    if len(text) > 65536:
        raise ValueError('oversized metadata')
    config = configparser.ConfigParser(interpolation=None, strict=False)
    config.read_string(text)
    return config


def resolve(pid, desktop, *, proc=Path('/proc'), roots=None, uid=None):
    if roots is None:
        roots = [Path(os.environ.get('XDG_DATA_HOME', str(Path.home()/'.local/share')))]
        roots += [Path(x) for x in os.environ.get('XDG_DATA_DIRS','/usr/local/share:/usr/share').split(':') if x.startswith('/')]
        roots += [Path.home()/'.local/share/flatpak/exports/share', Path('/var/lib/flatpak/exports/share')]
    identity = desktop.removesuffix('.desktop')
    provenance = 'desktop_entry'
    if pid > 0:
        process = proc/str(pid)
        try:
            if process.stat().st_uid == (os.getuid() if uid is None else uid):
                candidate = small_config(process/'root/.flatpak-info').get('Application','name',fallback='')
                if IDENTIFIER.fullmatch(candidate):
                    identity, provenance = candidate, 'flatpak_process'
        except (OSError, ValueError, configparser.Error):
            pass
    if not IDENTIFIER.fullmatch(identity):
        return {'icon': ''}
    for root in dict.fromkeys(roots):
        try:
            entry = small_config(root/'applications'/(identity+'.desktop'))
            if entry.getboolean('Desktop Entry','Hidden',fallback=False):
                return {'icon': ''}
            icon = entry.get('Desktop Entry','Icon',fallback='')
            if icon.startswith('/'):
                if not Path(icon).is_file():
                    return {'icon': ''}
            elif not IDENTIFIER.fullmatch(icon):
                return {'icon': ''}
            # Prefer the exported Flatpak resource itself: no icon-theme alias
            # or guess about the browser's name is necessary.
            if provenance == 'flatpak_process' and not icon.startswith('/'):
                for size in ('scalable','256x256','128x128','64x64','48x48','32x32'):
                    for extension in ('svg','png','svgz','xpm'):
                        image = root/'icons/hicolor'/size/'apps'/(icon+'.'+extension)
                        if image.is_file():
                            return {'icon':str(image),'application_id':identity,'verified_by':provenance}
            return {'icon':icon,'application_id':identity,'verified_by':provenance}
        except (OSError, ValueError, configparser.Error):
            continue
    return {'icon': ''}


if __name__ == '__main__':
    try:
        pid = int(sys.argv[1]);desktop = sys.argv[2]
        result = resolve(pid,desktop) if 0 <= pid < 2**31 else {'icon':''}
    except Exception:
        result = {'icon':''}
    print(json.dumps(result,ensure_ascii=False))
