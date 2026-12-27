"""One on-demand read-only check; no client can select repositories or commands."""
import sys as _aurvi_sys
from pathlib import Path as _AurviPath
_aurvi_sys.path.insert(0,str(_AurviPath(__file__).resolve().parent.parent))
from aurvios_messages import _ as _aurvi_tr
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from hashlib import file_digest, sha256
import re
import json
import shutil
import subprocess
import tempfile
import time
from urllib.parse import unquote
from urllib.parse import urlsplit
from repository_policy import protected, ordered_review_key, profile, index_names

from capsule_update_workflow import (
    Workflow, _command, _rows, _REQUEST, _PACKAGE, _VERSION, _blockers, _blocked_answer,
)

LIVE = Path("/var/lib/pacman")

def configure():
    def values(*args):
        result = _command(["/usr/bin/pacman-conf", *args], deadline=2)
        if result.returncode:
            raise ValueError("No se pudo leer la configuración de Pacman")
        return result.stdout.splitlines()
    if values("DBPath") != [str(LIVE)+"/"]:
        raise ValueError("Ruta de Pacman no reconocida")
    records = profile(values)
    options = ["[options]", "Architecture = auto", "SigLevel = Required DatabaseOptional"]
    if values("XferCommand"):
        raise ValueError("El transporte configurado requiere revisión")
    for name in ("IgnorePkg","IgnoreGroup","HoldPkg"):
        entries = values(name)
        if any(not re.fullmatch(r"[A-Za-z0-9@._+*?\[\]-]+", item) for item in entries):
            raise ValueError("Exclusión local no reconocida")
        if entries:
            options.append(name+" = "+" ".join(entries))
    return options, records

def transport(urls):
    kinds={urlsplit(url).scheme for url in urls}
    return "local" if kinds=={"file"} else "remoto configurado" if kinds=={"https"} else "local y remoto configurado"

def sha(path):
    with path.open("rb") as stream:
        return file_digest(stream,"sha256").hexdigest()


def query(root, name, records, options, *, fetch=True):
    place = root/name
    db = place/"db"
    db.mkdir(parents=True)
    shutil.copytree(root/"local",db/"local")
    conf = place/"pacman.conf"
    lines = [*options,"GPGDir = "+str(root/"gpg")]
    for repo, urls, signatures in records:
        lines += ["["+repo+"]", "SigLevel = Required " +
                  ("DatabaseRequired" if "DatabaseRequired" in signatures else "DatabaseOptional")]
        lines += ["Server = "+url for url in urls]
    conf.write_text("\n".join(lines)+"\n")
    args = ["/usr/bin/pacman","--config",str(conf),"--dbpath",str(db),"--logfile","/dev/null"]
    if not fetch:
        return db,args
    try:
        sync = _command(["/usr/bin/fakeroot",*args,"-Sy"],deadline=35)
        if sync.returncode or any(not (db/"sync"/n).is_file() for n in index_names(records)[0]):
            error = sync.stderr.lower()
            reason = (_aurvi_tr('acceso denegado (HTTP 403)') if "returned error: 403" in error else
                      _aurvi_tr('no se pudo validar la firma') if "signature" in error or "firma" in error else
                      _aurvi_tr('no se pudo obtener el índice'))
            return {"state":"unavailable","reason":reason},[],db
        out = _command([*args,"-Qu"],deadline=8)
        if out.returncode not in (0,1) or "error:" in out.stderr.lower():
            raise ValueError("Consulta de versiones no válida")
        rows=[]
        for line in out.stdout.splitlines():
            pkg,old,arrow,new=line.split()
            if arrow!="->" or not _PACKAGE.fullmatch(pkg) or not _VERSION.fullmatch(old) or not _VERSION.fullmatch(new):
                raise ValueError("Salida de Pacman no válida")
            rows.append((pkg,old,new))
        if len(rows)!=len({r[0] for r in rows}):
            raise ValueError("Paquete duplicado")
        return {"state":"checked","count":len(rows)},rows,db
    except subprocess.TimeoutExpired:
        return {"state":"unavailable","reason":_aurvi_tr('se agotó el tiempo de espera')},[],db
    except (OSError,ValueError,subprocess.SubprocessError):
        return {"state":"unavailable","reason":_aurvi_tr('no se pudo cotejar el índice')},[],db

def handle(request_id):
    if not isinstance(request_id,str) or not _REQUEST.fullmatch(request_id):
        return Workflow()._result("", "invalid", _aurvi_tr('Solicitud no válida.'))
    def emit(phase,message,changes=(),blockers=()):
        result=Workflow()._result(request_id,phase,message,changes=changes,blockers=blockers)
        result["data"].update(repositories=reports, source="pacman-configurado", checked_at=int(time.time()),
                              can_execute=False, plan_id=None)
        return result
    reports={}
    try:
        if (LIVE/"db.lck").exists():
            return emit("unavailable",_aurvi_tr('Pacman está ocupado. No se consultaron los repositorios.'))
        before=_command(["/usr/bin/pacman","-Q"],deadline=4)
        if before.returncode:
            raise ValueError("No se pudo leer el inventario")
        installed=_rows(before.stdout)
        options,records=configure()
        by_name={record[0]:record for record in records}
        repos=tuple(by_name)
        servers={name:urls for name,urls,_ in records}
        with tempfile.TemporaryDirectory(prefix="capsule-repo-check-") as area:
            root=Path(area)
            shutil.copytree(LIVE/"local",root/"local")
            gpg=root/"gpg"
            gpg.mkdir(mode=0o700)
            trustroot=Path("/etc/pacman.d/gnupg")
            for name in ("pubring.gpg","trustdb.gpg"):
                shutil.copyfile(trustroot/name,gpg/name)
            with ThreadPoolExecutor(max_workers=3) as pool:
                pending={repo:pool.submit(query,root,repo,(by_name[repo],),options) for repo in repos}
                found={repo:future.result() for repo,future in pending.items()}
            reports={repo:{**v[0],"source":transport(servers[repo])} for repo,v in found.items()}
            counts={}
            for repo,(_,items,_) in found.items():
                for row in items:
                    counts.setdefault(row[0],row)
            candidates=tuple(sorted(counts.values()))
            combined=None
            if all(x["state"]=="checked" for x in reports.values()):
                db,args=query(root,"integral",records,options,fetch=False)
                (db/"sync").mkdir()
                for repo in repos:
                    source=found[repo][2]
                    for ext in (".db",".db.sig"):
                        f=source/"sync"/(repo+ext)
                        if f.is_file():
                            shutil.copyfile(f,db/"sync"/f.name)
                copied=_command([*args,"-Q"],deadline=8)
                if copied.returncode or copied.stdout!=before.stdout:
                    return emit("unavailable",_aurvi_tr('La copia del inventario no coincidió.'))
                combined=_command([*args,"-Sup","--print-format","%r|%n|%v|%f|%h|%s"],deadline=12)
            after=_command(["/usr/bin/pacman","-Q"],deadline=4)
            if after.returncode or before.stdout!=after.stdout or (LIVE/"db.lck").exists():
                return emit("unavailable",_aurvi_tr('El inventario cambió durante la consulta. Vuelve a comprobar.'))
            if combined is None:
                labels=[_aurvi_tr('{p0}: {p1} versiones nuevas').format(p0=name, p1=row['count']) if row["state"]=="checked"
                        else f"{name}: {row['reason']}" for name,row in reports.items()]
                phase="partial" if any(row["state"]=="checked" for row in reports.values()) else "unavailable"
                return emit(phase,". ".join(labels)+_aurvi_tr('. No se pudo comprobar la actualización integral.'),candidates)
            if combined.returncode:
                reasons=_blockers(combined.stdout+"\n"+combined.stderr)
                return emit("blocked" if reasons else "unavailable",
                            _blocked_answer(reasons) if reasons else _aurvi_tr('Pacman no pudo resolver un lote integral.'),
                            candidates,reasons)
            packages=[]
            seen=set()
            for line in combined.stdout.splitlines():
                repo,name,version,filename,identity,size=line.split("|")
                if (repo not in by_name or not _PACKAGE.fullmatch(name) or not _VERSION.fullmatch(version)
                    or not re.fullmatch(r"[a-f0-9]{64}",identity) or not size.isdecimal()
                    or not re.fullmatch(r"[A-Za-z0-9+_.:@~-]+\.pkg\.tar\.zst",filename)
                    or name in seen or len(packages)>=500):
                    raise ValueError("Salida de Pacman no reconocida")
                seen.add(name)
                prior=installed.get(name)
                if prior is not None and int(_command(["/usr/bin/vercmp",version,prior],deadline=2).stdout)<=0:
                    return emit("blocked","La resolución contiene una versión que no es superior a la instalada.")
                packages.append(dict(repo=repo,name=name,before=prior,after=version,filename=filename,
                                     sha256=identity,download_bytes=int(size)))
            newer=[]
            listed=_command([*args,"-Sl","capsule"],deadline=5)
            if listed.returncode:
                raise ValueError("No se pudo cotejar el catálogo de Capsule")
            for line in listed.stdout.splitlines():
                repo,name,available,*_=line.split()
                prior=installed.get(name)
                if (repo=="capsule" and prior and len(newer)<64 and _PACKAGE.fullmatch(name)
                    and _VERSION.fullmatch(prior) and _VERSION.fullmatch(available)
                    and int(_command(["/usr/bin/vercmp",prior,available],deadline=2).stdout)>0):
                    newer.append({"name":name,"installed":prior,"repo":repo,"available":available})
            changes=tuple((p["name"],p["before"],p["after"]) for p in packages)
            answer=(_aurvi_tr('Pacman resolvió {p0} paquetes desde las fuentes configuradas. La consulta no autoriza su ejecución.').format(p0=len(changes))
                    if changes else _aurvi_tr('Se comprobaron las fuentes configuradas y no ofrecen un lote nuevo.'))
            result=emit("compatible" if changes else "no_changes",answer,changes)
            result["data"].update(resolution=packages,local_newer=newer,
                inventory_sha256=sha256(before.stdout.encode()).hexdigest(),
                indexes={file.name:sha(file) for file in sorted((db/"sync").iterdir())})
            result["data"]["review_key"]=ordered_review_key(result["data"]["inventory_sha256"],result["data"]["indexes"],packages,records)
            if changes:
                result["data"]["execution_route"]="native_pacman"
                critical=tuple(sorted(p["name"] for p in packages if protected(p["name"])))
                if critical:
                    label=", ".join("KWin" if n=="kwin" else n for n in critical[:4])
                    if len(critical)>4:
                        label+=_aurvi_tr(' y {p0} más').format(p0=len(critical)-4)
                    result["data"]["critical_components"]=list(critical)
                    result["answer"] += " " + _aurvi_tr('El lote incluye componentes importantes ({p0}). Guarda tu trabajo; puede ser necesario reiniciar al terminar. Pacman comprobará el lote integral.').format(p0=label)
            return result
    except (OSError,ValueError,subprocess.SubprocessError):
        return emit("unavailable",_aurvi_tr('No pude comprobar los repositorios oficiales. No se ha instalado nada.'))
