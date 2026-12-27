"""Shared package update observation; only a temporary sync database is modified."""
from aurvios_messages import _ as _aurvi_tr
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

TTL = 300

def classify(error):
    if any(text in error for text in ("Could not resolve host", "Failed to connect", "Network is unreachable", "Connection timed out")):
        return "connection_error"
    return "repository_error"

def observe(force=False):
    cache = Path.home()/".cache/capsule/updates"
    cache.mkdir(parents=True, mode=0o700, exist_ok=True)
    record = cache/"result.json"
    with (cache/"lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return {"ok": False, "state": "running", "stdout": "", "stderr": "", "checked_at": time.time()}
        env = dict(os.environ, LC_ALL="C")
        result = {"ok": False, "state": "error", "stdout": "", "stderr": "", "checked_at": time.time()}
        try:
            active = Path(subprocess.check_output(["pacman-conf", "DBPath"], text=True, env=env, timeout=5).strip())
            if (active/"db.lck").exists():
                return dict(result, state="running")
            try:
                old = json.loads(record.read_text())
                if not force and 0 <= time.time()-old["checked_at"] < TTL:
                    return old
            except (OSError, ValueError, KeyError, TypeError):
                pass
            stamps = [p.stat().st_mtime for p in (active/"sync").glob("*.db")]
            result["active_databases"] = "stale" if not stamps or time.time()-min(stamps)>86400 else "recent"
            with tempfile.TemporaryDirectory(prefix="sync-", dir=cache) as directory:
                db = Path(directory)
                (db/"local").symlink_to(active/"local")
                sync = subprocess.run(["fakeroot", "pacman", "-Sy", "--dbpath", str(db), "--logfile", "/dev/null"], capture_output=True, text=True, env=env, timeout=90)
                if sync.returncode:
                    result.update(state=classify(sync.stderr), stderr=sync.stderr)
                else:
                    query = subprocess.run(["pacman", "-Qu", "--dbpath", str(db)], capture_output=True, text=True, env=env, timeout=15)
                    if query.returncode in (0, 1) and not any(line.lstrip().startswith("error:") for line in query.stderr.splitlines()):
                        result.update(ok=True, state="available" if query.stdout.strip() else "up_to_date", stdout=query.stdout, stderr=query.stderr)
                    else:
                        result.update(state="repository_error", stderr=query.stderr)
        except subprocess.TimeoutExpired:
            result.update(state="timeout", stderr="Update check timed out")
        except OSError as exc:
            result.update(state="error", stderr=str(exc))
        temporary = record.with_suffix(".tmp")
        temporary.write_text(json.dumps(result))
        os.replace(temporary, record)
        return result

# Vigía is the only producer in this route. Readers use its result timestamp.
CACHE_MAX_AGE = 7200
NOTICE_TTL = 7200
DESKTOP = {'plasma-workspace': 'Sesión Plasma en uso',
           'kwin': 'Gestor de ventanas de Plasma en uso',
           'kwin-wayland': 'Gestor de ventanas Wayland de Plasma en uso'}


def cached(path=None, now=None):
    import re

    path = path or Path.home()/'.cache/capsule/updates/result.json'
    now = time.time() if now is None else now
    try:
        with path.open('rb') as stream:
            raw = stream.read(256 * 1024 + 1)
        if len(raw)>256*1024:
            return {'state':'invalid'}
        value = json.loads(raw)
    except FileNotFoundError:
        return {'state':'missing'}
    except (OSError, ValueError):
        return {'state':'invalid'}
    if not isinstance(value,dict):
        return {'state':'invalid'}
    stamp = value.get('checked_at')
    if type(stamp) not in (int,float) or not 0 <= now-stamp <= CACHE_MAX_AGE:
        return {'state':'stale'}
    state = value.get('state')
    if value.get('ok') is not True or state not in ('available','up_to_date'):
        return {'state':'error','checked_at':stamp}
    rows=[]
    stdout=value.get('stdout')
    if not isinstance(stdout,str):
        return {'state':'invalid'}
    names=set()
    for line in stdout.splitlines():
        if not line.strip():
            continue
        row=re.fullmatch(r'([a-zA-Z0-9@._+-]{1,100})\s+([a-zA-Z0-9:~._+\-]{1,160})\s+->\s+([a-zA-Z0-9:~._+\-]{1,160})',line.strip())
        if not row or row[1] in names:
            return {'state':'invalid'}
        names.add(row[1])
        rows.append(dict(package=row[1],installed=row[2],available=row[3]))
    if bool(rows)!=(state=='available'):
        return {'state':'invalid'}
    return {'state':state,'checked_at':stamp,'packages':rows}


def relevant(result, reasons):
    """pacman -Qu supplies installed packages. Match exact package names."""
    import hashlib

    items=sorted((dict(row,reason=reasons[row['package']]) for row in result.get('packages', [])
                  if row['package'] in reasons),key=lambda x:x['package'])
    if not items:
        return None
    raw=json.dumps([[x['package'],x['installed'],x['available']] for x in items],separators=(',',':'))
    stamp=result['checked_at']
    return dict(id=hashlib.sha256(raw.encode()).hexdigest()[:32], packages=items,
                observed_at=stamp, expires_at=stamp+NOTICE_TTL, sequence=int(stamp*1000))


def context():
    reasons={}
    if 'KDE' in os.environ.get('XDG_CURRENT_DESKTOP','').split(':'):
        reasons.update(DESKTOP)
        if os.environ.get('XDG_SESSION_TYPE') != 'wayland':
            reasons.pop('kwin-wayland',None)
    if Path('/run/systemd/system').is_dir():
        reasons['systemd']='Gestor del sistema en ejecución'
    try:
        running=(Path('/usr/lib/modules')/os.uname().release/'pkgbase').read_text().strip()
    except OSError:
        pass
    else:
        if running:
            reasons[running]='Paquete del núcleo en ejecución'
    return reasons


def description(state):
    return {'missing':_aurvi_tr('Vigía todavía no ha guardado una comprobación de actualizaciones.'),
            'stale':_aurvi_tr('La comprobación guardada de actualizaciones ha caducado.'),
            'invalid':_aurvi_tr('La comprobación guardada de actualizaciones es ilegible.'),
            'error':_aurvi_tr('La última comprobación de actualizaciones falló.')}.get(state,'')
