"""In-process Capsule Actions contract. No agent, network or background process."""
import sys as _aurvi_sys
from pathlib import Path as _AurviPath
_aurvi_sys.path.insert(0,str(_AurviPath(__file__).resolve().parent.parent))
from aurvios_messages import _ as _aurvi_tr, ui_language as _aurvi_ui_language
from dataclasses import dataclass, field, asdict
from enum import Enum
from pathlib import Path
from contextlib import nullcontext
import time
from contextvars import ContextVar


class ActionStatus(str, Enum):
    SUCCESS = 'SUCCESS'
    FAILED = 'FAILED'
    PERMISSION_REQUIRED = 'PERMISSION_REQUIRED'
    NOT_AVAILABLE = 'NOT_AVAILABLE'


@dataclass(frozen=True)
class ActionRequest:
    action: str
    parameters: dict = field(default_factory=dict)
    request_id: str = ''
    origin: str = 'chat'
    deadline: float | None = None  # monotonic seconds, optional
    schema_version: int = 1


@dataclass
class ActionResult:
    status: ActionStatus
    action: str
    request_id: str
    data: dict = field(default_factory=dict)
    answer: str = ''
    error: dict | None = None
    source: dict = field(default_factory=dict)
    duration_ms: float = 0
    permission_request_id: str | None = None
    schema_version: int = 1
    parameters: dict = field(default_factory=dict)

    def to_dict(self):
        value = asdict(self)
        value['status'] = self.status.value
        return value


_REGISTRY = {}


def register(action, handler, validator):
    """Explicit trusted-code registry; not writable through model requests."""
    if not isinstance(action, str) or not action or action in _REGISTRY:
        raise ValueError('Invalid or duplicate action')
    if not callable(handler) or not callable(validator):
        raise TypeError('Handler and validator must be callable')
    _REGISTRY[action] = (handler, validator)


_dispatch_depth = ContextVar('capsule_actions_depth', default=0)


def dispatch(request: ActionRequest) -> ActionResult:
    token = _dispatch_depth.set(_dispatch_depth.get() + 1)
    observer = None
    episode = None
    try:
        if _dispatch_depth.get() == 1 and request.action in _REGISTRY:
            try:
                import capsule_actions_living as observer
                episode = observer.start(request.action)
            except Exception:
                observer = None
        result = _dispatch_local(request)
        if observer is not None:
            try:
                summary = None
                if result.action == "system.health":
                    res = result.data.get("results", {})
                    mem = res.get("system.memory", {}).get("used_percent")
                    disk_vols = res.get("system.disk", {}).get("volumes", [])
                    max_disk = 0
                    for v in disk_vols:
                        used = v.get("used_percent")
                        if used is not None and used > max_disk:
                            max_disk = used
                    updates = res.get("system.updates", {}).get("count")
                    parts = []
                    if mem is not None:
                        parts.append(f"RAM {mem}%")
                    if max_disk > 0:
                        parts.append(_aurvi_tr('disco {p0}%').format(p0=max_disk))
                    if updates is not None:
                        parts.append(f"{updates} act.")
                    summary = "; ".join(parts) if parts else None

                observer.finish(
                    request.action,
                    episode,
                    result.status == ActionStatus.SUCCESS,
                    summary,
                )
            except Exception:
                pass
    finally:
        _dispatch_depth.reset(token)

    return result

def dispatch_observation(request: ActionRequest) -> ActionResult:
    """Reuse the fixed observation handlers without publishing a Living action."""
    if request.action not in (
        'system.disk', 'system.memory', 'system.processes', 'system.services.failed',
        'system.service.diagnosis','system.resources','system.resources.verify',
    ):
        return ActionResult(ActionStatus.NOT_AVAILABLE, request.action, request.request_id,
                            error={'code': 'OBSERVATION_NOT_ALLOWED', 'retryable': False})
    return _dispatch_local(request)


def _dispatch_local(request: ActionRequest) -> ActionResult:
    started = time.monotonic()
    def fail(code, message, status=ActionStatus.FAILED):
        return ActionResult(status, request.action, request.request_id, answer=message,
                            error=dict(code=code, message=message, retryable=False))
    try:
        if request.schema_version != 1 or not isinstance(request.parameters, dict):
            result = fail('INVALID_REQUEST', _aurvi_tr('Petición Actions inválida.'))
        elif request.deadline is not None and time.monotonic() >= request.deadline:
            result = fail('DEADLINE_EXCEEDED', _aurvi_tr('Se agotó el plazo de la acción.'))
        elif request.action not in _REGISTRY:
            result = fail('UNKNOWN_ACTION', _aurvi_tr('Acción no disponible.'), ActionStatus.NOT_AVAILABLE)
        else:
            handler, validator = _REGISTRY[request.action]
            validator(request.parameters)
            result = handler(request)
            if not isinstance(result, ActionResult) or not isinstance(result.status, ActionStatus):
                raise TypeError('Invalid ActionResult')
            result.action, result.request_id = request.action, request.request_id
    except ValueError:
        result = fail('INVALID_PARAMETERS', _aurvi_tr('Parámetros no válidos para esta acción.'))
    except Exception:
        result = fail('ACTION_ERROR', _aurvi_tr('No pude completar la acción local.'))
    result.parameters = dict(request.parameters) if isinstance(request.parameters, dict) else {}
    result.duration_ms = round((time.monotonic()-started)*1000, 3)
    return result


def _memory_parameters(parameters):
    if set(parameters) - {'include_swap'}:
        raise ValueError('Unknown parameter')
    if 'include_swap' in parameters and type(parameters['include_swap']) is not bool:
        raise ValueError('include_swap must be bool')


def _system_memory(request):
    source = dict(provider='/proc/meminfo', cached=False, stale=False)
    try:
        include_swap = request.parameters.get('include_swap', True)
        required = {'MemTotal', 'MemAvailable'} | ({'SwapTotal', 'SwapFree'} if include_swap else set())
        values = {}
        for line in Path('/proc/meminfo').read_text().splitlines():
            key, _, raw = line.partition(':')
            if key in required:
                parts = raw.split()
                if len(parts) != 2 or parts[1] != 'kB':
                    raise ValueError('Invalid memory unit')
                values[key] = int(parts[0]) * 1024
        total, available = values['MemTotal'], values['MemAvailable']
        if total <= 0 or not 0 <= available <= total:
            raise ValueError('Invalid memory values')
        used = total - available
        data = dict(total_bytes=total, available_bytes=available, used_bytes=used,
                    used_percent=round(used/total*100, 2))
        fmt = lambda value, digits=1: f'{value:.{digits}f}'.replace('.', ',') if _aurvi_ui_language()=='es' else f'{value:.{digits}f}'
        gib = 1024**3
        answer = _aurvi_tr('RAM: {p0} GiB en uso de {p1} GiB ({p2} %); disponible {p3} GiB.').format(p0=fmt(used / gib), p1=fmt(total / gib), p2=fmt(used / total * 100, 0), p3=fmt(available / gib))
        if include_swap:
            st, sf = values['SwapTotal'], values['SwapFree']
            if not 0 <= sf <= st:
                raise ValueError('Invalid swap values')
            data['swap'] = dict(total_bytes=st, free_bytes=sf, used_bytes=st-sf)
            if st:
                answer += _aurvi_tr('\nSwap: {p0} GiB en uso de {p1} GiB.').format(p0=fmt((st - sf) / gib), p1=fmt(st / gib))
        now = time.time()
        source.update(observed_at=now, fetched_at=now)
        return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                            data=data, answer=answer, source=source)
    except (OSError, ValueError, KeyError):
        message = _aurvi_tr('No pude leer datos válidos de /proc/meminfo. La consulta termina localmente; no se ha enviado al agente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id,
                            answer=message, source=source,
                            error=dict(code='MEMINFO_READ_FAILED', message=message, retryable=True))


register('system.memory', _system_memory, _memory_parameters)

# Phase 2: bounded local reads; no shell, agent or resident process.
import os
import re
import shutil
import subprocess
import stat
import unicodedata


class _ReadFailure(Exception):
    pass


def _command(argv):
    try:
        result = subprocess.run(argv, capture_output=True, text=True, timeout=10,
                                env={**os.environ, 'LC_ALL':'C'})
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise _ReadFailure(type(exc).__name__) from exc
    if result.returncode != 0:
        raise _ReadFailure('CommandExitError')
    return result.stdout


def _result(request, provider, data=None, answer='', error=None):
    now = time.time()
    return ActionResult(ActionStatus.FAILED if error else ActionStatus.SUCCESS,
                        request.action, request.request_id, data=data or {}, answer=answer,
                        error={'code':error, 'message':answer, 'retryable':True} if error else None,
                        source=dict(provider=provider, observed_at=now, fetched_at=now,
                                    cached=False, stale=False))


def _disk_parameters(p):
    if set(p)-{'mount','scope'} or p.get('scope','all') not in ('root','all'):
        raise ValueError()
    mount=p.get('mount')
    if mount is not None and (not isinstance(mount,str) or not mount.startswith('/') or '\x00' in mount or '\n' in mount):
        raise ValueError()


def _system_disk(request):
    try:
        p=request.parameters
        argv=['df','-B1','--output=source,size,used,avail,pcent,target']
        mount=p.get('mount') or ('/' if p.get('scope','all')=='root' else None)
        if mount:argv+=['--',mount]
        else:
            for fs in ('tmpfs','devtmpfs','squashfs','efivarfs'):argv+=['-x',fs]
        output=_command(argv)
        volumes=[]
        for line in output.splitlines()[1:]:
            m=re.fullmatch(r'\s*(.*?)\s+(\d+)\s+(\d+)\s+(-?\d+)\s+(\d+)%\s+(.+?)\s*',line)
            if not m:raise _ReadFailure('MalformedDfOutput')
            fs,total,used,available,pct,target=m.groups()
            live = Path('/run/archiso').is_dir()
            if live and target == '/':
                kind = 'sistema Live'
            elif live and target.startswith('/run/archiso/'):
                kind = 'almacenamiento temporal Live' if target == '/run/archiso/cowspace' else 'medio Live'
            elif target == '/':
                kind = 'sistema instalado'
            else:
                kind = 'dispositivo montado' if fs.startswith('/dev/') else 'sistema de archivos'
            volumes.append(dict(kind=kind,filesystem=fs,mount=target,total_bytes=int(total),used_bytes=int(used),
                                available_bytes=int(available),used_percent=int(pct)))
        if not mount and Path('/run/archiso').is_dir() and os.path.ismount('/run/archiso/cowspace'):
            temporary = shutil.disk_usage('/run/archiso/cowspace')
            volumes.append(dict(kind='almacenamiento temporal Live', filesystem='tmpfs', mount='/run/archiso/cowspace',
                                total_bytes=temporary.total, used_bytes=temporary.used, available_bytes=temporary.free,
                                used_percent=round(100 * temporary.used / temporary.total)))
        if not volumes:raise _ReadFailure('EmptyDfOutput')
        def size_text(n):
            return f'{n/1024**3:.1f} GiB' if abs(n)>=1024**3 else f'{n/1024**2:.1f} MiB' if abs(n)>=1024**2 else f'{n/1024:.1f} KiB' if abs(n)>=1024 else f'{n} B'
        answer=_aurvi_tr('Espacio en disco:\n')+'\n'.join(_aurvi_tr('• {p0} ({p1}): {p2} disponibles de {p3} ({p4} % usado).').format(p0=_aurvi_tr(v['kind']), p1=v['mount'], p2=size_text(v['available_bytes']), p3=size_text(v['total_bytes']), p4=v['used_percent']) for v in volumes)
        return _result(request,'df',{'volumes':volumes},answer)
    except _ReadFailure as exc:
        return _result(request,'df',answer=_aurvi_tr('No pude consultar el disco. La consulta termina localmente.'),error=str(exc))


def _process_parameters(p):
    if set(p)-{'scope','sort','limit','sample_ms'} or p.get('scope','user')!='user' or p.get('sort','cpu') not in ('cpu','rss'):
        raise ValueError()
    for name,default,lo,hi in [('limit',5,1,100),('sample_ms',300,100,2000)]:
        value=p.get(name,default)
        if type(value) is not int or not lo<=value<=hi:raise ValueError()


def _process_snapshot():
    skipped = 0
    rows={};uid=os.getuid();page=os.sysconf('SC_PAGE_SIZE')
    try:
        entries=list(Path('/proc').iterdir())
    except OSError as exc:raise _ReadFailure('ProcUnavailable') from exc
    for entry in entries:
        if not entry.name.isdigit():continue
        try:
            if entry.stat().st_uid!=uid:continue
            raw=(entry/'stat').read_text();end=raw.rfind(')');cols=raw[end+2:].split()
            rows[int(entry.name)]=(raw[raw.find('(')+1:end],int(cols[11])+int(cols[12]),cols[19],max(0,int(cols[21]))*page)
        except (OSError,ValueError,IndexError):
            skipped += 1  # Ownership may be unknown. Never expose these PIDs.
    if not rows:raise _ReadFailure('NoReadableProcesses')
    return rows, skipped


def _system_processes(request):
    try:
        p=request.parameters;first, skipped_first = _process_snapshot();start=time.monotonic()
        time.sleep(p.get('sample_ms',300)/1000)
        second, skipped_second = _process_snapshot();elapsed=time.monotonic()-start;hz=os.sysconf('SC_CLK_TCK')
        rows=[]
        for pid,(name,ticks,birth,rss) in second.items():
            old=first.get(pid)
            if old is None or old[2]!=birth:continue
            rows.append(dict(pid=pid,name=name,cpu_percent=round(max(0,ticks-old[1])/hz/elapsed*100,2),rss_bytes=rss))
        if not rows:raise _ReadFailure('NoComparableProcesses')
        sort=p.get('sort','cpu');key='cpu_percent' if sort=='cpu' else 'rss_bytes'
        comparable = len(rows)
        coverage = dict(comparable=comparable, skipped_reads=skipped_first + skipped_second,
                        unmatched_first=len(first) - comparable, unmatched_second=len(second) - comparable)
        rows=sorted(rows,key=lambda row:(-row[key],row['pid']))[:p.get('limit',5)]
        answer=_aurvi_tr('Procesos de tu usuario por {p0} (muestra {p1:.2f} s; 100 % CPU = un núcleo):\n').format(p0='CPU' if sort == 'cpu' else 'RAM/RSS', p1=elapsed)
        answer+='\n'.join(f"• {r['name']} (PID {r['pid']}): {r['cpu_percent']:.1f} % CPU · {r['rss_bytes']/1024**2:.0f} MiB RSS" for r in rows)
        return _result(request,'/proc/*/stat',dict(processes=rows,coverage=coverage,truncated=comparable > len(rows),scope='user',sort=sort,sample_ms=round(elapsed*1000,2),cpu_percent_basis='one_logical_cpu'),answer)
    except _ReadFailure as exc:
        return _result(request,'/proc/*/stat',answer=_aurvi_tr('No pude medir los procesos. La consulta termina localmente.'),error=str(exc))


def _services_parameters(p):
    if set(p)-{'scope'} or p.get('scope','both') not in ('system','user','both'):raise ValueError()


def _system_services_failed(request):
    scopes=['system','user'] if request.parameters.get('scope','both')=='both' else [request.parameters['scope']]
    rows=[]
    try:
        for scope in scopes:
            output=_command(['systemctl']+(['--user'] if scope=='user' else [])+['--failed','--no-pager','--no-legend','--plain'])
            for line in output.splitlines():
                if not line.strip():continue
                cols=line.lstrip('●* ').split()
                if len(cols)<4 or cols[2]!='failed':raise _ReadFailure('MalformedSystemctlOutput')
                rows.append(dict(unit=cols[0],scope=scope,load=cols[1],active=cols[2],sub=cols[3],checked_at=time.time()))
            # One bounded systemctl show call per scope, not per service.
            # If a unit disappeared between reads, retain the observation but
            # do not attach an unrelated invocation.
            selected=[r for r in rows if r['scope']==scope and re.fullmatch(r'[A-Za-z0-9_:.@\\-]{1,185}',r['unit']) and not r['unit'].startswith('-')][:32]
            if selected:
                try:
                    properties=_command(['systemctl']+(['--user'] if scope=='user' else [])+
                        ['show','--no-pager','--property=Id,InvocationID,ActiveState','--']+[r['unit'] for r in selected])
                    for section in properties.strip().split('\n\n'):
                        v=dict(x.split('=',1) for x in section.splitlines() if '=' in x)
                        invocation=v.get('InvocationID','')
                        if v.get('ActiveState')=='failed' and re.fullmatch(r'[a-f0-9]{32}',invocation) and invocation!='0'*32:
                            for r in selected:
                                if r['unit']==v.get('Id'):
                                    r['invocation']=invocation;r['checked_at']=time.time()
                except _ReadFailure:pass
        answer='Servicios fallidos:\n'+'\n'.join(f"• {r['unit']} ({r['scope']})" for r in rows) if rows else _aurvi_tr('No hay servicios fallidos en los ámbitos consultados: ')+', '.join(scopes)+'.'
        return _result(request,'systemctl',dict(services=rows,scopes=scopes),answer)
    except _ReadFailure as exc:
        return _result(request,'systemctl',answer=_aurvi_tr('No pude consultar todos los ámbitos de servicios solicitados. No puedo afirmar que no haya servicios fallidos.'),error=str(exc))


register('system.disk',_system_disk,_disk_parameters)


# A bounded metadata-only breakdown for one explicitly selected mount.
_DISK_BREAKDOWN_MAX_SECONDS = 2.0
_DISK_BREAKDOWN_MAX_ENTRIES = 5000
_DISK_BREAKDOWN_MAX_DEPTH = 3
_DISK_BREAKDOWN_MAX_RESULTS = 10
_DISK_BREAKDOWN_REMOTE_FILESYSTEMS = {
    '9p', 'afs', 'autofs', 'beegfs', 'ceph', 'cifs', 'coda', 'davfs',
    'glusterfs', 'lustre', 'ncpfs', 'nfs', 'nfs4', 'smbfs', 'smb3'
}


def _disk_breakdown_parameters(parameters):
    mount = parameters.get('mount') if isinstance(parameters, dict) else None
    if (set(parameters) != {'mount'} or not isinstance(mount, str) or
            not mount.startswith('/') or '\x00' in mount or '\n' in mount or
            os.path.normpath(mount) != mount):
        raise ValueError('mount must be one normalized absolute mountpoint')


def _mountinfo_entries():
    entries = []
    with open('/proc/self/mountinfo', encoding='utf-8') as stream:
        for line in stream:
            left, sep, right = line.rstrip('\n').partition(' - ')
            if not sep:
                continue
            fields, tail = left.split(), right.split()
            if len(fields) < 5 or len(tail) < 2:
                continue
            mount = re.sub(r'\\([0-7]{3})', lambda m: chr(int(m.group(1), 8)), fields[4])
            entries.append((mount, fields[0], tail[0]))
    return entries


def _fd_mount_id(fd):
    with open(f'/proc/self/fdinfo/{fd}', encoding='ascii') as stream:
        for line in stream:
            if line.startswith('mnt_id:'):
                return int(line.partition(':')[2].strip())
    raise OSError('Mount ID unavailable')


def _open_mount_directory(path):
    """Open an absolute directory without following any path symlink."""
    flags = os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW
    fd = os.open('/', flags)
    try:
        for component in (part for part in path.split('/') if part):
            next_fd = os.open(component, flags, dir_fd=fd)
            os.close(fd)
            fd = next_fd
        return fd
    except BaseException:
        os.close(fd)
        raise


def _system_disk_breakdown(request):
    mount = request.parameters['mount']
    started = time.monotonic()
    try:
        mount_entries = _mountinfo_entries()
    except OSError as exc:
        return _result(request, '/proc/self/mountinfo + stat metadata',
                       answer=_aurvi_tr('No pude verificar los montajes; no se recorrió el sistema.'),
                       error='MOUNTINFO_UNAVAILABLE')
    if mount not in {path for path, _mount_id, _fstype in mount_entries}:
        return _result(request, '/proc/self/mountinfo + stat metadata',
                       answer=_aurvi_tr('La ruta indicada no es un punto de montaje actualmente registrado; no se recorrió.'),
                       error='MOUNT_NOT_FOUND')
    selected_types = {fstype.lower() for path, _mount_id, fstype in mount_entries if path == mount}
    remote_types = selected_types & _DISK_BREAKDOWN_REMOTE_FILESYSTEMS
    if remote_types or any(fstype.startswith('fuse.') for fstype in selected_types):
        remote_label = ', '.join(sorted(remote_types or selected_types))
        return _result(request, '/proc/self/mountinfo + stat metadata',
                       answer=_aurvi_tr('El montaje {p0} puede acceder a almacenamiento remoto o automontado ({p1}); no se recorrió.').format(p0=mount, p1=remote_label),
                       error='REMOTE_MOUNT_UNSUPPORTED')

    nested_mounts = {path for path, _mount_id, _fstype in mount_entries if path != mount and
                     path.startswith(mount.rstrip('/') + '/')}
    reasons = set()
    entry_count = 0
    allocated_seen = set()
    root_entries_bytes = 0
    root_entries_count = 0
    summaries = []
    root_fd = None

    try:
        root_fd = _open_mount_directory(mount)
        root_stat = os.fstat(root_fd)
        root_mount_id = _fd_mount_id(root_fd)
        selected_mount = next(((path, fstype) for path, mount_id, fstype in mount_entries
                               if path == mount and int(mount_id) == root_mount_id), None)
        if selected_mount is None:
            raise OSError('Mount changed during selection')
        deadline = started + _DISK_BREAKDOWN_MAX_SECONDS
        if request.deadline is not None:
            deadline = min(deadline, request.deadline)

        def mark_allocated(st):
            key = (st.st_dev, st.st_ino)
            if key in allocated_seen:
                return 0
            allocated_seen.add(key)
            return int(st.st_blocks) * 512

        def include_child(parent, child):
            for key in ('allocated_bytes', 'files', 'directories', 'other_entries'):
                parent[key] += child[key]

        def walk(fd, relative, depth, summary):
            nonlocal entry_count
            try:
                entries = os.scandir(fd)
            except PermissionError:
                reasons.add('permission_denied')
                return
            except OSError:
                reasons.add('read_error')
                return
            with entries:
                for entry in entries:
                    if time.monotonic() >= deadline:
                        reasons.add('time_limit')
                        return
                    if entry_count >= _DISK_BREAKDOWN_MAX_ENTRIES:
                        reasons.add('entry_limit')
                        return
                    entry_count += 1
                    name = entry.name
                    child_rel = (relative + '/' + name) if relative else name
                    child_path = mount.rstrip('/') + '/' + child_rel if mount != '/' else '/' + child_rel
                    if child_path in nested_mounts:
                        reasons.add('nested_mount_skipped')
                        continue
                    try:
                        st = os.stat(name, dir_fd=fd, follow_symlinks=False)
                    except PermissionError:
                        reasons.add('permission_denied')
                        continue
                    except OSError:
                        reasons.add('read_error')
                        continue
                    if st.st_dev != root_stat.st_dev:
                        reasons.add('filesystem_boundary_skipped')
                        continue
                    size = mark_allocated(st)
                    if stat.S_ISLNK(st.st_mode):
                        summary['allocated_bytes'] += size
                        summary['other_entries'] += 1
                        continue
                    if stat.S_ISDIR(st.st_mode):
                        child_summary = dict(path=child_path, allocated_bytes=size, files=0,
                                             directories=1, other_entries=0)
                        summaries.append(child_summary)
                        if depth >= _DISK_BREAKDOWN_MAX_DEPTH:
                            reasons.add('depth_limit')
                            summary['directories'] += 1
                            summary['allocated_bytes'] += size
                            continue
                        try:
                            child_fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW,
                                               dir_fd=fd)
                        except PermissionError:
                            reasons.add('permission_denied')
                            include_child(summary, child_summary)
                            continue
                        except OSError:
                            reasons.add('read_error')
                            include_child(summary, child_summary)
                            continue
                        try:
                            try:
                                child_mount_id = _fd_mount_id(child_fd)
                            except OSError:
                                reasons.add('mount_boundary_unverified')
                                include_child(summary, child_summary)
                                continue
                            if child_mount_id != root_mount_id:
                                reasons.add('filesystem_boundary_skipped')
                                include_child(summary, child_summary)
                                continue
                            walk(child_fd, child_rel, depth + 1, child_summary)
                            include_child(summary, child_summary)
                        finally:
                            os.close(child_fd)
                    elif stat.S_ISREG(st.st_mode):
                        summary['files'] += 1
                        summary['allocated_bytes'] += size
                    else:
                        summary['other_entries'] += 1
                        summary['allocated_bytes'] += size

        try:
            root_entries = os.scandir(root_fd)
        except PermissionError:
            reasons.add('permission_denied')
            root_entries = None
        except OSError:
            reasons.add('read_error')
            root_entries = None

        with root_entries if root_entries is not None else nullcontext(()) as entries:
            for entry in entries:
                if time.monotonic() >= deadline:
                    reasons.add('time_limit')
                    break
                if entry_count >= _DISK_BREAKDOWN_MAX_ENTRIES:
                    reasons.add('entry_limit')
                    break
                entry_count += 1
                name = entry.name
                top_path = mount.rstrip('/') + '/' + name if mount != '/' else '/' + name
                if top_path in nested_mounts:
                    reasons.add('nested_mount_skipped')
                    continue
                try:
                    st = os.stat(name, dir_fd=root_fd, follow_symlinks=False)
                except PermissionError:
                    reasons.add('permission_denied')
                    continue
                except OSError:
                    reasons.add('read_error')
                    continue
                if st.st_dev != root_stat.st_dev:
                    reasons.add('filesystem_boundary_skipped')
                    continue
                if not stat.S_ISDIR(st.st_mode):
                    allocated = mark_allocated(st)
                    root_entries_bytes += allocated
                    root_entries_count += 1
                    continue
                summary = dict(path=top_path, allocated_bytes=mark_allocated(st), files=0,
                               directories=1, other_entries=0)
                summaries.append(summary)
                try:
                    child_fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW,
                                       dir_fd=root_fd)
                except PermissionError:
                    reasons.add('permission_denied')
                    continue
                except OSError:
                    reasons.add('read_error')
                    continue
                try:
                    try:
                        child_mount_id = _fd_mount_id(child_fd)
                    except OSError:
                        reasons.add('mount_boundary_unverified')
                        continue
                    if child_mount_id != root_mount_id:
                        reasons.add('filesystem_boundary_skipped')
                        continue
                    walk(child_fd, name, 1, summary)
                finally:
                    os.close(child_fd)

        ranked = sorted(summaries, key=lambda item: (-item['allocated_bytes'], item['path']))
        if len(ranked) > _DISK_BREAKDOWN_MAX_RESULTS:
            ranked = ranked[:_DISK_BREAKDOWN_MAX_RESULTS]
            reasons.add('result_limit')
        coverage = 'partial' if reasons else 'complete'
        details = ', '.join(f"{item['path']}: {item['allocated_bytes']} bytes asignados" for item in ranked) or _aurvi_tr('sin directorios legibles')
        answer = (_aurvi_tr('Uso por directorio en {p0} (metadatos; bloques asignados): {p1}. Entradas no directorio directamente en el montaje: {p2} bytes en {p3} entradas. Cobertura {p4}').format(p0=mount, p1=details, p2=root_entries_bytes, p3=root_entries_count, p4=coverage) + (f" ({', '.join(sorted(reasons))})" if reasons else '') +
                  _aurvi_tr('. Las rutas anidadas se solapan y no deben sumarse entre sí. Esto no determina qué es seguro borrar.'))
        now = time.time()
        return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                            data=dict(mount=mount, root_entries_allocated_bytes=root_entries_bytes,
                                      entries_scanned=entry_count,
                                      root_entries_count=root_entries_count, directories=ranked,
                                      coverage=coverage, coverage_reasons=sorted(reasons),
                                      limits=dict(seconds=_DISK_BREAKDOWN_MAX_SECONDS,
                                                  entries=_DISK_BREAKDOWN_MAX_ENTRIES,
                                                  depth=_DISK_BREAKDOWN_MAX_DEPTH,
                                                  results=_DISK_BREAKDOWN_MAX_RESULTS),
                                      measurement='st_blocks * 512; metadata only'),
                            answer=answer,
                            source=dict(provider='/proc/self/mountinfo + /proc/self/fdinfo + stat metadata',
                                        observed_at=now, fetched_at=now, cached=False, stale=False),
                            duration_ms=round((time.monotonic() - started) * 1000, 3),
                            parameters=dict(request.parameters))
    except KeyboardInterrupt:
        reasons.add('interrupted')
        now = time.time()
        return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                            data=dict(mount=mount, root_entries_allocated_bytes=root_entries_bytes,
                                      entries_scanned=entry_count, root_entries_count=root_entries_count,
                                      directories=sorted(summaries,
                                      key=lambda item: (-item['allocated_bytes'], item['path']))[:_DISK_BREAKDOWN_MAX_RESULTS],
                                      coverage='partial', coverage_reasons=sorted(reasons),
                                      limits=dict(seconds=_DISK_BREAKDOWN_MAX_SECONDS,
                                                  entries=_DISK_BREAKDOWN_MAX_ENTRIES,
                                                  depth=_DISK_BREAKDOWN_MAX_DEPTH,
                                                  results=_DISK_BREAKDOWN_MAX_RESULTS),
                                      measurement='st_blocks * 512; metadata only'),
                            answer=_aurvi_tr('Recorrido interrumpido en {p0}; cobertura parcial, no se determina qué es seguro borrar.').format(p0=mount),
                            source=dict(provider='/proc/self/mountinfo + /proc/self/fdinfo + stat metadata', observed_at=now,
                                        fetched_at=now, cached=False, stale=False),
                            duration_ms=round((time.monotonic() - started) * 1000, 3),
                            parameters=dict(request.parameters))
    except (OSError, PermissionError) as exc:
        return _result(request, '/proc/self/mountinfo + stat metadata',
                       answer=_aurvi_tr('No pude abrir el punto de montaje {p0} de forma segura ({p1}); no se recorrió.').format(p0=mount, p1=type(exc).__name__),
                       error='MOUNT_OPEN_FAILED')
    finally:
        if root_fd is not None:
            os.close(root_fd)


register('system.disk.breakdown', _system_disk_breakdown, _disk_breakdown_parameters)
register('system.processes',_system_processes,_process_parameters)
register('system.services.failed',_system_services_failed,_services_parameters)

# Phase 3: deterministic hourly weather via Open-Meteo; no agent, no geocoding per request.
import json
import urllib.error
import urllib.parse
import urllib.request


def _config():
    try:
        return json.loads((Path.home()/'.config/capsule-agent/config.json').read_text())
    except (OSError, ValueError):
        return {}


def _weather_hourly_parameters(p):
    if set(p) - {'location', 'hours', 'units'}:
        raise ValueError('Unknown parameter')
    location = p.get('location', 'default')
    if location != 'default':
        raise ValueError('Solo se admite location="default" en esta fase')
    hours = p.get('hours', 2)
    if type(hours) is not int or not 1 <= hours <= 12:
        raise ValueError('hours debe ser un entero entre 1 y 12')
    units = p.get('units', '')
    if units not in ('', 'celsius', 'fahrenheit'):
        raise ValueError('units debe ser celsius o fahrenheit')


def _weather_hourly(request):
    provider = 'open-meteo'
    cfg = _config()
    lat = cfg.get('default_latitude')
    lon = cfg.get('default_longitude')
    tz = cfg.get('default_timezone') or 'auto'
    if not isinstance(lat, (int, float)) or not isinstance(lon, (int, float)):
        message = (_aurvi_tr('No tengo una ubicación configurada. Configúrala con capsule-router-location <ciudad>. La consulta termina localmente.'))
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id,
                            answer=message, source=dict(provider=provider, cached=False, stale=False),
                            error=dict(code='LOCATION_MISSING', message=message, retryable=False))
    units = request.parameters.get('units') or cfg.get('default_units') or 'celsius'
    if units not in ('celsius', 'fahrenheit'):
        units = 'celsius'
    hours = request.parameters.get('hours', 2)
    params = urllib.parse.urlencode({
        'latitude': lat, 'longitude': lon, 'timezone': tz,
        'current': 'temperature_2m,apparent_temperature,precipitation,weather_code,wind_speed_10m',
        'hourly': 'temperature_2m,precipitation_probability,precipitation,weather_code,wind_speed_10m',
        'forecast_hours': hours, 'temperature_unit': units, 'wind_speed_unit': 'kmh',
    })
    url = 'https://api.open-meteo.com/v1/forecast?' + params
    source = dict(provider=provider, endpoint='api.open-meteo.com/v1/forecast',
                  latitude=lat, longitude=lon, timezone=tz, cached=False, stale=False)
    try:
        req = urllib.request.Request(url, headers={'User-Agent': 'Capsule/1.3.1'})
        with urllib.request.urlopen(req, timeout=12) as r:
            data = json.loads(r.read().decode('utf-8'))
    except (urllib.error.URLError, OSError, ValueError, TimeoutError) as exc:
        message = _aurvi_tr('No pude consultar el servicio meteorológico. La consulta termina localmente; no se ha enviado al agente.')
        source.update(observed_at=time.time())
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id,
                            answer=message, source=source,
                            error=dict(code='PROVIDER_UNREACHABLE', message=message, retryable=True))
    try:
        current = data['current']
        hourly = data['hourly']
        if not isinstance(current, dict) or not isinstance(hourly, dict):
            raise ValueError('Invalid weather payload')
        times = hourly['time']
        temps = hourly['temperature_2m']
        pops = hourly.get('precipitation_probability')
        precs = hourly.get('precipitation')
        codes = hourly.get('weather_code')
        winds = hourly.get('wind_speed_10m')
        if not isinstance(times, list) or not isinstance(temps, list) or len(times) != len(temps):
            raise ValueError('Invalid hourly series')
        rows = []
        for i, tm in enumerate(times):
            if not isinstance(tm, str):
                raise ValueError('Invalid hourly time')
            rows.append(dict(time=tm,
                             temperature=temps[i] if i < len(temps) else None,
                             precipitation_probability=pops[i] if isinstance(pops, list) and i < len(pops) else None,
                             precipitation=precs[i] if isinstance(precs, list) and i < len(precs) else None,
                             weather_code=codes[i] if isinstance(codes, list) and i < len(codes) else None,
                             wind_speed=winds[i] if isinstance(winds, list) and i < len(winds) else None))
    except (KeyError, TypeError, ValueError):
        message = _aurvi_tr('El servicio meteorológico devolvió una respuesta que no pude interpretar. La consulta termina localmente.')
        source.update(observed_at=time.time())
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id,
                            answer=message, source=source,
                            error=dict(code='PROVIDER_INVALID', message=message, retryable=True))
    symbol = '°F' if units == 'fahrenheit' else '°C'
    place = cfg.get('default_location') or f'{lat}, {lon}'
    rounded = lambda v: None if v is None else round(v)
    current_temp = rounded(current.get('temperature_2m'))
    head = _aurvi_tr('Clima en {p0} (próximas {p1} h): ahora {p2}{p3}').format(p0=place, p1=len(rows), p2=current_temp, p3=symbol) if current_temp is not None else _aurvi_tr('Clima en {p0} (próximas {p1} h):').format(p0=place, p1=len(rows))
    parts = []
    for row in rows:
        t = row['time'][11:16]
        temp = rounded(row['temperature'])
        pop = rounded(row['precipitation_probability'])
        fragment = f"{t} {temp}{symbol}" if temp is not None else t
        if pop is not None:
            fragment += f" (lluvia {pop} %)"
        parts.append(fragment)
    answer = head + ('. ' + ' · '.join(parts) if parts else '') + '. Fuente: Open-Meteo.'
    now = time.time()
    source.update(observed_at=now, fetched_at=now, units=units)
    return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                        data=dict(location=dict(input='default', resolved=place, latitude=lat, longitude=lon),
                                  units=units, hours=len(rows), timezone=tz,
                                  current=current, hourly=rows),
                        answer=answer, source=source)


register('weather.hourly', _weather_hourly, _weather_hourly_parameters)

# Phase 4: read-only pending-updates check; no shell, agent or package installation.
def _updates_parameters(p):
    if p:
        raise ValueError('Esta acción no admite parámetros')


def _system_updates(request):
    result = _updates_cache()
    source = dict(provider='capsule.updates',cached=True,observed_at=result.get('checked_at'),
                  stale=result['state']=='stale',state=result['state'])
    if 'packages' not in result:
        from capsule_updates import description
        detail=description(result['state'])
        return ActionResult(ActionStatus.NOT_AVAILABLE,request.action,request.request_id,answer=detail,
                            source=source,error=dict(code='CACHED_UPDATES_UNAVAILABLE',message=detail,retryable=False))
    items=[dict(name=r['package'],installed=r['installed'],available=r['available']) for r in result['packages']]
    return ActionResult(ActionStatus.SUCCESS,request.action,request.request_id,
                        data=dict(count=len(items),packages=items[:24],scope='system'),
                        answer=_aurvi_tr('Actualizaciones pendientes según el último informe de Vigía: {p0}.').format(p0=len(items)),source=source)


register('system.updates', _system_updates, _updates_parameters)

# Phase 5: read-only temperature sensors via /sys/class/hwmon; no packages, no agent.
def _temperature_parameters(p):
    if p:
        raise ValueError('Esta acción no admite parámetros')


def _system_temperature(request):
    source = dict(provider='/sys/class/hwmon', cached=False, stale=False)
    sensors = []
    for hwmon in sorted(Path('/sys/class/hwmon').glob('hwmon*')):
        try:
            name = (hwmon/'name').read_text().strip()
        except OSError:
            continue
        for temp in sorted(hwmon.glob('temp*_input')):
            try:
                raw = temp.read_text().strip()
                millideg = int(raw)
            except (OSError, ValueError):
                continue
            label = ''
            try:
                label = (hwmon/(temp.name.replace('_input', '_label'))).read_text().strip()
            except OSError:
                label = ''
            if millideg <= 0 or millideg >= 150000:
                continue
            sensors.append(dict(chip=name, sensor=temp.name.replace('_input', ''),
                                label=label or None, celsius=round(millideg/1000.0, 1)))
    if not sensors:
        message = _aurvi_tr('No encontré sensores de temperatura utilizables en /sys/class/hwmon. La consulta termina localmente; no se ha enviado al agente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='NO_TEMPERATURE_SENSORS', message=message, retryable=False))
    by_chip = {}
    for sensor in sensors:
        by_chip.setdefault(sensor['chip'], []).append(sensor)
    answer_parts = []
    for chip in ('k10temp', 'coretemp', 'zenpower'):
        if chip in by_chip:
            hottest = max(by_chip[chip], key=lambda s: s['celsius'])
            answer_parts.append(f"CPU ({hottest['label'] or hottest['sensor']}): {hottest['celsius']} °C")
            break
    if 'amdgpu' in by_chip:
        hottest = max(by_chip['amdgpu'], key=lambda s: s['celsius'])
        answer_parts.append(f"GPU ({hottest['label'] or hottest['sensor']}): {hottest['celsius']} °C")
    for chip in ('nvme',):
        if chip in by_chip:
            hottest = max(by_chip[chip], key=lambda s: s['celsius'])
            answer_parts.append(f"NVMe ({hottest['label'] or hottest['sensor']}): {hottest['celsius']} °C")
    if not answer_parts:
        hottest = max(sensors, key=lambda s: s['celsius'])
        answer_parts.append(f"{hottest['chip']} {hottest['label'] or hottest['sensor']}: {hottest['celsius']} °C")
    now = time.time()
    source.update(observed_at=now, fetched_at=now, sensor_count=len(sensors))
    return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                        data=dict(sensors=sensors), answer='Temperaturas: ' + '; '.join(answer_parts) + '.',
                        source=source)


register('system.temperature', _system_temperature, _temperature_parameters)

# Phase 6: read-only network status via NetworkManager (nmcli) + ip route; no changes, no agent.
def _network_parameters(p):
    if p:
        raise ValueError('Esta acción no admite parámetros')


def _nmcli(args, timeout=8):
    result = subprocess.run(['nmcli', '-t'] + args, capture_output=True, text=True,
                            timeout=timeout, env={**os.environ, 'LC_ALL': 'C'})
    if result.returncode != 0:
        raise _ReadFailure('NmcliExitError')
    return result.stdout


def _ipv4_network_value(value):
    from ipaddress import IPv4Address
    try:
        return str(IPv4Address(value)) if isinstance(value, str) and value else None
    except ValueError:
        return None


def _network_ipv4_fields(records):
    address = None
    gateway = None
    dns = False
    carrier = None
    options = {}
    for line in records.splitlines()[:128]:
        key, separator, value = line.partition(':')
        if not separator:
            continue
        if key.startswith('IP4.ADDRESS[') and address is None:
            address = _ipv4_network_value(value.split('/', 1)[0])
        elif key == 'IP4.GATEWAY':
            gateway = _ipv4_network_value(value)
        elif key == 'WIRED-PROPERTIES.CARRIER':
            carrier = {'on':True,'off':False}.get(value)
        elif key.startswith('IP4.DNS['):
            dns = dns or _ipv4_network_value(value) is not None
        elif key.startswith('DHCP4.OPTION['):
            option, equal, content = value.partition('=')
            if equal and option.strip() in ('ip_address','dhcp_server_identifier'):
                parsed = _ipv4_network_value(content.strip())
                if parsed:
                    options.setdefault(option.strip(), set()).add(parsed)
    assigned = options.get('ip_address') == {address} and len(options.get('dhcp_server_identifier', ())) == 1
    return address, gateway, {'dhcp4': True if address and assigned else None, 'dns4_configured': dns, 'carrier':carrier}


def _network_carrier(interface):
    if not isinstance(interface, str) or not re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9_.-]{0,14}', interface):
        return None
    try:
        state = Path('/sys/class/net',interface,'carrier').read_text().strip()
    except OSError:
        return None
    return {'0':False,'1':True}.get(state)


def _system_network(request):
    source = dict(provider='nmcli', cached=False, stale=False)
    try:
        general = _nmcli(['-f', 'STATE', 'general', 'status']).strip()
    except (OSError, subprocess.TimeoutExpired, _ReadFailure):
        message = _aurvi_tr('No pude consultar el estado de red (NetworkManager). La consulta termina localmente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='NETWORK_UNAVAILABLE', message=message, retryable=True))
    literal = general.split(':', 1)[0].strip() if general else 'unknown'
    # nmcli C-locale human output differs from enum names for limited connectivity.
    state = {'connected (site only)':'connected-site','connected (local only)':'connected-local',
             'connected (global)':'connected-global'}.get(literal,literal)
    connected = (True if state in ('connected','connected-site','connected-global','connected-local')
                 else False if state in ('disconnected','disconnecting','connecting','asleep') else None)
    devices = []
    try:
        for line in _nmcli(['-f', 'DEVICE,TYPE,STATE,CONNECTION', 'device', 'status']).splitlines():
            cols = line.split(':')
            if len(cols) >= 4:
                devices.append(dict(device=cols[0], type=cols[1], state=cols[2], connection=cols[3]))
    except (OSError, subprocess.TimeoutExpired, _ReadFailure):
        devices = []
    active = []
    for dev in devices:
        if len(active)>=8 or (request.deadline is not None and time.monotonic() >= request.deadline):
            break
        if dev['state'] != 'connected' or dev['type'] in ('loopback','bridge'):
            continue
        entry = dict(interface=dev['device'], type=dev['type'], ssid=None, ipv4=None, gateway=None,
                     connection=dev['connection'] or None)
        if dev['type'] == 'wifi':
            entry['ssid'] = dev['connection'] or None
        try:
            show = _nmcli(['-f', 'IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,DHCP4.OPTION,WIRED-PROPERTIES.CARRIER',
                           'device', 'show', dev['device']],timeout=1.6)
            entry['ipv4'], entry['gateway'], entry['ipv4_evidence'] = _network_ipv4_fields(show)
        except (OSError, subprocess.TimeoutExpired, _ReadFailure):
            pass
        nm_carrier = (entry.get('ipv4_evidence') or {}).get('carrier')
        entry['link_carrier'] = nm_carrier if type(nm_carrier) is bool else _network_carrier(dev['device'])
        active.append(entry)
    gateway, linked_route = None, None
    try:
        route = subprocess.run(['ip','-4','route','show','default'], capture_output=True,text=True,timeout=1.6,
                               env={**os.environ,'LC_ALL':'C'})
        lines = route.stdout.splitlines() if route.returncode==0 else []
        # Match a kernel route and its next-hop to the very same connected device
        # and NM configuration. Do not combine evidence from different interfaces.
        for raw in lines[:64]:
            m=re.match(r'^default via (\S+) dev (\S+)(?: |$)', raw)
            if not m or not (hop:=_ipv4_network_value(m[1])):
                continue
            if gateway is None:
                gateway = hop
            entry=next((x for x in active if x['interface']==m[2] and x['gateway']==hop and x['ipv4']),None)
            if entry is not None and linked_route is None:
                linked_route=entry
    except (OSError, subprocess.TimeoutExpired):
        pass
    qualified={'linked_route4':linked_route is not None,
               'carrier': linked_route.get('link_carrier') if linked_route else
                          (True if any(x.get('link_carrier') is True for x in active) else None),
               'dhcp4': (linked_route.get('ipv4_evidence') or {}).get('dhcp4') if linked_route else None,
               'dns4_configured':(linked_route.get('ipv4_evidence') or {}).get('dns4_configured') if linked_route else None}
    if connected is None:
        message = _aurvi_tr('No pude determinar el estado de red. La consulta termina localmente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='NETWORK_UNKNOWN', message=message, retryable=True))
    now = time.time()
    source.update(observed_at=now, fetched_at=now)
    if not connected:
        label = {'disconnected': _aurvi_tr('sin conexión'), 'disconnecting': _aurvi_tr('desconectando'),
                 'connecting': _aurvi_tr('conectando'), 'asleep': _aurvi_tr('inactiva')}.get(state, state)
        answer = _aurvi_tr('Red: {p0}. No hay conexión activa.').format(p0=label)
        return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                            data=dict(connected=False, state=state, interfaces=active), answer=answer, source=source)
    if active:
        parts = []
        for entry in active:
            if entry['type'] == 'wifi':
                desc = f"Wi-Fi {entry['ssid']}" if entry['ssid'] else 'Wi-Fi'
            elif entry['type'] == 'ethernet':
                desc = 'Ethernet'
            else:
                desc = entry['type']
            if entry['ipv4']:
                desc += f" ({entry['ipv4']})"
            parts.append(desc)
        answer = _aurvi_tr('Conectado: ') + '; '.join(parts) + '.'
    else:
        answer = _aurvi_tr('Hay conexión de red activa, pero no identifiqué la interfaz principal.')
    if gateway:
        answer += f' Gateway {gateway}.'
    return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                        data=dict(connected=True, state=state, interfaces=active, gateway=gateway,
                                  default_gateway=gateway, link_evidence=qualified), answer=answer, source=source)


register('system.network', _system_network, _network_parameters)

# Phase 7: read-only uptime from /proc/uptime; no external commands, no agent.
def _uptime_parameters(p):
    if p:
        raise ValueError('Esta acción no admite parámetros')


def _system_uptime(request):
    source = dict(provider='/proc/uptime', cached=False, stale=False)
    try:
        raw = Path('/proc/uptime').read_text().split()[0]
        uptime_seconds = float(raw)
    except (OSError, ValueError, IndexError):
        message = _aurvi_tr('No pude leer /proc/uptime. La consulta termina localmente; no se ha enviado al agente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='UPTIME_UNAVAILABLE', message=message, retryable=False))
    if uptime_seconds <= 0:
        message = _aurvi_tr('El valor de uptime no es válido. La consulta termina localmente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='UPTIME_INVALID', message=message, retryable=False))
    total = int(uptime_seconds)
    days, rem = divmod(total, 86400)
    hours, rem = divmod(rem, 3600)
    minutes, seconds = divmod(rem, 60)
    try:
        boot_time = time.time() - uptime_seconds
    except (OSError, OverflowError):
        boot_time = None
    parts = []
    if days:
        parts.append(_aurvi_tr('{days} día' if days == 1 else '{days} días').format(days=days))
    if hours:
        parts.append(f'{hours} h')
    if minutes:
        parts.append(f'{minutes} min')
    if not parts:
        parts.append(f'{seconds} s')
    human = ' '.join(parts)
    answer = _aurvi_tr('El sistema lleva encendido {p0}.').format(p0=human)
    if boot_time:
        boot_local = time.strftime('%Y-%m-%d %H:%M', time.localtime(boot_time))
        answer += _aurvi_tr(' Arrancó el {p0}.').format(p0=boot_local)
    now = time.time()
    source.update(observed_at=now, fetched_at=now)
    data = dict(uptime_seconds=round(uptime_seconds, 2),
                uptime=dict(days=days, hours=hours, minutes=minutes, seconds=seconds, human=human),
                boot_time=boot_time)
    return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                        data=data, answer=answer, source=source)


register('system.uptime', _system_uptime, _uptime_parameters)

# Phase 8: deterministic desktop app launcher; closed alias list, no shell, no arbitrary commands.
_APP_ALIASES = {
    "terminal": "konsole", "consola": "konsole", "konsole": "konsole",
    "dolphin": "dolphin", "explorador": "dolphin", "explorador de archivos": "dolphin",
    "gestor de archivos": "dolphin", "archivos": "dolphin",
    "firefox": "firefox", "chromium": "chromium", "vivaldi": "vivaldi-stable",
    "kate": "kate", "editor": "kate", "editor de texto": "kate", "kwrite": "kwrite",
    "gwenview": "gwenview", "visor de imagenes": "gwenview",
    "ajustes": "systemsettings", "configuracion": "systemsettings",
    "configuracion del sistema": "systemsettings", "ajustes del sistema": "systemsettings",
    "preferencias del sistema": "systemsettings", "systemsettings": "systemsettings",
    "spectacle": "spectacle", "spotify": "spotify", "telegram": "telegram-desktop",
    "vlc": "vlc", "okular": "okular", "lector de pdf": "okular",
    "calculadora": "kcalc", "kcalc": "kcalc",
    "monitor del sistema": "plasma-systemmonitor", "monitor de sistema": "plasma-systemmonitor",
    "monitor": "plasma-systemmonitor",
    "capsule vigia": "capsule-vigia-ui",
    "aurvi vigia": "capsule-vigia-ui",
}
_APP_NAMES = {
    "konsole": "Konsole", "dolphin": "Dolphin", "firefox": "Firefox", "chromium": "Chromium",
    "vivaldi-stable": "Vivaldi", "kate": "Kate", "kwrite": "KWrite", "gwenview": "Gwenview",
    "systemsettings": "Ajustes del sistema", "spectacle": "Spectacle", "spotify": "Spotify",
    "telegram-desktop": "Telegram", "vlc": "VLC", "okular": "Okular", "kcalc": "Calculadora",
    "plasma-systemmonitor": "Monitor del sistema",
    "capsule-vigia-ui": "Aurvi Vigía",
}
_APP_FORBIDDEN = re.compile(r'[;&|<>`$()]|\brm\b|\bsudo\b|\bsh\b|\bbash\b|\b-c\b|\bexec\b|\beval\b|--')


def _app_open_parameters(p):
    if set(p) != {'app'}:
        raise ValueError('app es obligatorio y único parámetro')
    app = p['app']
    if not isinstance(app, str) or not app.strip() or len(app) > 80:
        raise ValueError('app debe ser texto corto')


def _norm_app(text):
    return ' '.join(''.join(c for c in unicodedata.normalize('NFD', text.lower().strip(' ¿?!.¡')) if unicodedata.category(c) != 'Mn').split()).removeprefix('el ').removeprefix('la ').removeprefix('los ').removeprefix('las ')


def _app_open(request):
    raw = request.parameters['app']
    source = dict(provider='desktop-launcher', cached=False, stale=False)
    if _APP_FORBIDDEN.search(raw):
        message = _aurvi_tr('El nombre de la aplicación no es válido. La consulta termina localmente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='APP_INVALID_NAME', message=message, retryable=False))
    name = _norm_app(raw)
    if not re.fullmatch(r'[a-z0-9][a-z0-9 .+_-]*', name):
        message = _aurvi_tr('El nombre de la aplicación no es válido. La consulta termina localmente.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='APP_INVALID_NAME', message=message, retryable=False))
    exe = _APP_ALIASES.get(name)
    if exe is None:
        message = _aurvi_tr('No conozco la aplicación «{p0}». No la he abierto. La consulta termina localmente.').format(p0=raw)
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='APP_UNKNOWN', message=message, retryable=False))
    display = _APP_NAMES.get(exe, exe)
    path = shutil.which(exe)
    if not path:
        message = _aurvi_tr('{p0} no está instalado. La consulta termina localmente.').format(p0=display)
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='APP_NOT_INSTALLED', message=message, retryable=False))
    argv = [path] + (['--separate'] if name in ('konsole', 'terminal', 'consola') else [])
    launch_started=time.monotonic()
    launch = dict(app=exe, display=display, executable=path, launch_status='FAILED',
                  window_verified=False, verification='NOT_ATTEMPTED')
    try:
        # Anonymous startup capture: retain categories only, never raw stderr or paths.
        import tempfile
        with tempfile.TemporaryFile() as errors:
            process = subprocess.Popen(argv, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                       stderr=errors, start_new_session=True)
            launch['pid']=process.pid
            time.sleep(min(0.4,max(0,request.deadline-time.monotonic())) if request.deadline else 0.4)
            rc = process.poll()
            errors.seek(0)
            startup=errors.read(4096).decode('utf-8',errors='replace').casefold()
        launch['exit_code']=rc
        launch['startup_errors']=[code for needle,code in (
            ('could not connect to display','DISPLAY_UNAVAILABLE'),
            ('could not load the qt platform plugin','QT_PLATFORM_PLUGIN_FAILED'),
            ('failed to activate','ACTIVATION_FAILED'),
            ('wayland connection broke','WAYLAND_DISCONNECTED')) if needle in startup]
    except OSError as exc:
        launch['error_type']=type(exc).__name__
        launch['errno']=exc.errno
        launch['launch_duration_ms']=round((time.monotonic()-launch_started)*1000,3)
        message=_aurvi_tr('No pude iniciar {p0}.').format(p0=display)
        return ActionResult(ActionStatus.FAILED,request.action,request.request_id,data=launch,
                            answer=message,source=source,
                            error=dict(code='APP_LAUNCH_FAILED',message=message,retryable=True))
    launch['launch_duration_ms']=round((time.monotonic()-launch_started)*1000,3)
    launch['verification_duration_ms']=0.0
    if rc not in (None,0) or launch['startup_errors']:
        message=_aurvi_tr('El lanzamiento de {p0} falló; no hay ventana verificada.').format(p0=display)
        return ActionResult(ActionStatus.FAILED,request.action,request.request_id,data=launch,
                            answer=message,source=source,
                            error=dict(code='APP_EXITED' if rc not in (None,0) else 'APP_STARTUP_ERROR',message=message,retryable=False))
    launch['launch_status']='REQUESTED'
    if exe in ('dolphin','plasma-systemmonitor','capsule-vigia-ui','konsole'):
        from capsule_app_window import probe
        verify_started=time.monotonic()
        launch.update(probe(deadline=request.deadline, application=exe))
        launch['verification_duration_ms']=round((time.monotonic()-verify_started)*1000,3)
    else:
        launch['verification']='UNAVAILABLE_FOR_APPLICATION'
    if launch['window_verified']:
        launch['launch_status']='WINDOW_VERIFIED'
        answer=_aurvi_tr('Ventana de {p0} activa comprobada por KWin. Puede ser una ventana existente.').format(p0=display)
    else:
        answer=_aurvi_tr('Solicitud de apertura enviada a {p0}. No se pudo verificar una ventana activa.').format(p0=display)
    now=time.time()
    source.update(observed_at=now,fetched_at=now)
    return ActionResult(ActionStatus.SUCCESS,request.action,request.request_id,data=launch,
                        answer=answer,source=source)


register('app.open', _app_open, _app_open_parameters)

# Phase 9: composed health check; reuses existing Actions, never reimplements sensors.
def _health_parameters(p):
    if p:
        raise ValueError('Esta acción no admite parámetros')


def _updates_cache():
    import sys
    sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
    from capsule_updates import cached
    return cached()


def _cache_updates():
    value=_updates_cache()
    source={'provider':'capsule.updates','cached':True,'stale':value['state']=='stale',
            'state':value['state'],'observed_at':value.get('checked_at')}
    return (len(value['packages']) if 'packages' in value else None), source


def _resource_payload():
    import sys
    directory=str(Path(__file__).resolve().parent.parent)
    if directory not in sys.path:sys.path.insert(0,directory)
    from capsule_resource_context import senses_context
    return senses_context()

def _resources(request):
    snapshot=_resource_payload()
    if not snapshot:
        return ActionResult(ActionStatus.NOT_AVAILABLE,request.action,request.request_id,
                            answer=_aurvi_tr('No tengo una ventana reciente de presión de recursos para verificar.'))
    signals=snapshot['signals']
    labels={'io':_aurvi_tr('E/S'),'cpu':'CPU','memory':'RAM'}
    lines=[]
    for key,label in labels.items():
        metric=signals[key]['interval_pct']
        if metric is not None:lines.append(_aurvi_tr('{p0}: {p1:.1f} % de espera medida en el intervalo.').format(p0=label, p1=metric))
    detail=snapshot.get('io_detail') or {}
    if detail.get('devices'):
        lines.append(_aurvi_tr('Dispositivos activos: ')+ ', '.join(_aurvi_tr('{device} (cola media {queue:.2f})').format(device=d['device'],queue=d['mean_queue']) for d in detail['devices'])+'.')
    if detail.get('processes'):
        lines.append(_aurvi_tr('Procesos de tu usuario con E/S contabilizada: ')+', '.join(f"{p['name']} (PID {p['pid']})" for p in detail['processes'])+'.')
    if detail:
        lines.append(_aurvi_tr('Coinciden en el tiempo. No puedo asegurar que cada proceso acceda a ese dispositivo.'))
    return ActionResult(ActionStatus.SUCCESS,request.action,request.request_id,data=snapshot,
                        answer=' '.join(lines) or _aurvi_tr('Sin un intervalo comparable; no puedo determinar la presión.'))

def _copy_pid_start(proc):
    # Recheck the start time (not only the recyclable PID).
    if proc.stat().st_uid != os.getuid():
        return None
    raw=(proc/'stat').read_text()
    return int(raw.rsplit(')',1)[1].split()[19])


def _copy_fd_sample(proc, start):
    import stat
    if _copy_pid_start(proc) != start:
        return None
    exe = (proc/'exe').stat()
    program = None
    for candidate in ('cp','pv'):
        try:
            binary=Path('/usr/bin',candidate).stat()
        except FileNotFoundError:
            continue
        if (binary.st_dev,binary.st_ino)==(exe.st_dev,exe.st_ino):
            program=candidate
            break
    if program is None:
        return None
    reads,writes=[],[]
    with os.scandir(proc/'fd') as entries:
        for i,e in enumerate(entries):
            if i>=24:
                return None
            if not e.name.isascii() or not e.name.isdigit():
                continue
            fd=int(e.name)
            if fd==2 or (program=='cp' and fd<3):
                continue
            first=(proc/'fd'/e.name).stat()
            if not stat.S_ISREG(first.st_mode):
                continue
            info={}
            with (proc/'fdinfo'/e.name).open() as src:
                for line in src.read(2048).splitlines():
                    key,_,value=line.partition(':')
                    if key in ('pos','flags'):
                        info[key]=value.strip()
            mode=int(info['flags'],8)
            pos=int(info['pos'])
            second=(proc/'fd'/e.name).stat()
            fid=(fd,second.st_dev,second.st_ino)
            if (first.st_dev,first.st_ino)!=(second.st_dev,second.st_ino) or not 0<=pos<=2**63-1:
                return None
            if mode & os.O_ACCMODE == os.O_RDONLY:
                reads.append((fid,second.st_size,pos))
            elif mode & os.O_ACCMODE == os.O_WRONLY and not mode & os.O_APPEND:
                writes.append((fid,second.st_size,pos))
            else:
                return None
    if len(reads)!=1 or len(writes)!=1:
        return None
    source,destination=reads[0],writes[0]
    if (source[0][1:]==destination[0][1:] or not 0<source[1]<=2**63-1 or
            source[2]<destination[2] or not 0<=destination[1]==destination[2]<=source[1] or
            _copy_pid_start(proc)!=start):
        return None
    after_exe=(proc/'exe').stat()
    if (after_exe.st_dev,after_exe.st_ino)!=(exe.st_dev,exe.st_ino):
        return None
    return source,destination


def _copy_block_name(dev):
    major,minor=os.major(dev),os.minor(dev)
    if not major:
        return None
    try:
        with Path(f'/sys/dev/block/{major}:{minor}/uevent').open() as f:
            items=f.read(1200).splitlines()
        for item in items:
            if item.startswith('DEVNAME='):
                name=item[8:]
                return name if re.fullmatch(r'[A-Za-z0-9_.-]{1,32}',name) else None
    except OSError:
        pass
    return None


def observe_copy_progress(detail, *, sample_seconds=.36):
    """Opt-in local read: bound one observed copy, with no path or content output."""
    def read(pid,start):
        try:
            return _copy_fd_sample(Path('/proc',str(pid)),start)
        except (OSError,ValueError,KeyError,IndexError):
            return None
    picks=[]
    before=time.monotonic()
    rows=detail.get('processes',())
    if not isinstance(rows,(tuple,list)):
        rows=()
    tried=set()
    def add(pid,start):
        if ((pid,start) in tried or time.monotonic()-before>.08 or
                type(pid) is not int or not 1<pid<=2**31-1 or
                type(start) is not int or not 0<start<=2**63-1):
            return
        tried.add((pid,start))
        value=read(pid,start)
        if value:
            picks.append((pid,start,value))
    for item in rows[:4]:
        if not isinstance(item,dict):
            continue
        pid,start=item.get('pid'),item.get('start')
        if type(pid) is int and type(start) is int:
            add(pid,start)
    # Senses physical byte counters can omit copies on tmpfs or cached work.
    # Reuse its bounded same-UID scanner once, only when explicitly requested.
    if not picks:
        try:
            from capsule_resource_probe import pids
            process_rows,_,_ = pids(Path('/proc'),os.getuid(),time.monotonic()+.025)
            matched=0
            for (pid,start),(name,_,_) in process_rows.items():
                if name in ('cp','pv'):
                    matched+=1
                    if matched>4:
                        return {'status':'ambiguous'}
                    add(pid,start)
        except (ImportError,OSError,ValueError):
            return {}
    if len(picks)!=1:
        return {'status':'ambiguous'} if picks else {}
    pid,start,(source,destination)=picks[0]
    first=time.monotonic()
    time.sleep(sample_seconds)
    next_value=read(pid,start)
    elapsed=time.monotonic()-first
    if not next_value or not .2<=elapsed<=1.0:
        return {'status':'changed'}
    src2,dst2=next_value
    if (src2[:2]!=source[:2] or dst2[0]!=destination[0] or
            src2[2]<source[2] or dst2[2]<destination[2]):
        return {'status':'changed'}
    delta=dst2[2]-destination[2]
    return {'status':'advancing' if delta else 'no_advance',
            'pid':pid,'position_bytes':dst2[2],'source_bytes':source[1],'delta_bytes':delta,
            'seconds':round(elapsed,2),'destination_device':_copy_block_name(dst2[0][1])}


def _resources_parameters(parameters):
    if parameters:raise ValueError('unexpected parameters')

def _verify_parameters(p):
    if (set(p)!={'boot','epoch','observed_boottime'} or any(not isinstance(p[k],str) or
         not re.fullmatch(r'[a-f0-9-]{12,64}',p[k]) for k in ('boot','epoch'))
         or type(p['observed_boottime']) not in (int,float) or not 0<p['observed_boottime']<10**10):
        raise ValueError('invalid verification baseline')

def _resources_verify(request):
    row = _resource_payload()
    from capsule_resource_context import diagnostic_io_window
    prior = request.parameters
    width, _ = diagnostic_io_window(row or {}, {})
    sample = None
    result, reason = 'not_verified', 'no_window'
    if not row or width is None:
        message = _aurvi_tr('Falta una ventana vigente de Senses. La recuperación queda sin comprobar.')
    elif (row['boot'],row['epoch']) != (prior['boot'],prior['epoch']):
        reason = 'identity_changed'
        message = _aurvi_tr('Cambió el arranque o la generación de Senses. Hace falta una referencia nueva.')
    elif row['observed_boottime'] - width < prior['observed_boottime'] - .05:
        reason = 'not_later'
        message = _aurvi_tr('Aún no hay una ventana posterior sin solapamiento. Puedes volver a comprobar tras el próximo muestreo normal.')
    else:
        signal = row['signals']['io']
        state, pct = signal.get('state'), signal.get('interval_pct')
        reason = state if state in ('low','high','intermediate') else 'coverage_unknown'
        result = {'low':'improved', 'high':'persists'}.get(reason,'not_verified')
        message = {
            'low':_aurvi_tr('La espera de E/S fue baja en una ventana posterior comparable. Esto no certifica que el episodio se haya cerrado.'),
            'high':_aurvi_tr('La espera de E/S sigue alta en una ventana posterior comparable.'),
            'intermediate':_aurvi_tr('La ventana posterior sigue en nivel intermedio. No acredita recuperación.'),
            'coverage_unknown':_aurvi_tr('La ventana posterior no acredita el estado de la espera de E/S.'),
        }[reason]
        if type(pct) in (int,float) and 0 <= pct <= 100:
            sample = {'measured': round(pct, 2), 'seconds': width,
                      'basis': 'tasks' if signal.get('basis') == 'io_some_and_device_queue' else 'all'}
            message += f' Espera registrada: {pct:.2f} % en {width:.0f} s.'
    return ActionResult(ActionStatus.SUCCESS,request.action,request.request_id,
                        data={'verification':result,'reason':reason, **({'sample':sample} if sample else {})},answer=message)


register('system.resources',_resources,_resources_parameters)
register('system.resources.verify',_resources_verify,_verify_parameters)

def _system_health(request):
    from capsule_actions import dispatch as _dispatch
    source = dict(provider='capsule-actions-composition', cached=False, stale=False)
    checks = {
        'system.memory': {'include_swap': True},
        'system.resources': {},
        'system.processes': {'scope': 'user', 'sort': 'cpu', 'limit': 5, 'sample_ms': 300},
        'system.disk': {'scope': 'all', 'mount': None},
        'system.temperature': {},
        'system.network': {},
        'system.services.failed': {'scope': 'both'},
        'system.uptime': {},
    }
    results, component_status, sources = {}, {}, {}
    issues, warnings, recommendations = [], [], []
    def recommend(text, basis):
        recommendations.append({'text': text, 'basis': basis, 'execution': 'NOT_AUTHORIZED'})
    critical = False
    for action_name, params in checks.items():
        try:
            result = _dispatch(ActionRequest(action_name, params,
                               request_id=request.request_id, deadline=request.deadline))
        except Exception:
            component_status[action_name] = 'error'
            issues.append(f'No pude comprobar {action_name}.')
            continue
        component_status[action_name] = result.status.value
        sources[action_name] = result.source
        if result.status != ActionStatus.SUCCESS:
            issues.append(f'No pude comprobar {action_name}.')
            continue
        results[action_name] = result.data
        if action_name == 'system.memory':
            used = result.data.get('used_percent')
            if isinstance(used, (int, float)) and used > 95:
                issues.append(_aurvi_tr('Poca RAM disponible ({p0} % en uso); ocupación por sí sola no demuestra presión.').format(p0=used))
        elif action_name == 'system.resources':
            observed=result.data.get('signals',{})
            if observed.get('memory',{}).get('state')=='high':
                warnings.append(_aurvi_tr('Hay presión de memoria sostenida, medida por tiempo de espera.'))
            if observed.get('io',{}).get('state')=='high':
                warnings.append(result.answer)
                recommend(_aurvi_tr('Si la operación sigue avanzando, deja que termine. Al concluir, verifica si bajó la espera; no cierres procesos solo por aparecer en la muestra.'),
                          {'component':action_name,'observed_boottime':result.data['observed_boottime']})
        elif action_name == 'system.disk':
            for vol in result.data.get('volumes', []):
                if vol.get('kind') in ('sistema Live', 'medio Live'):
                    continue
                pct = vol.get('used_percent')
                if isinstance(pct, (int, float)) and pct >= 95:
                    critical = True
                    warnings.append(_aurvi_tr('Disco {p0} al {p1} % (crítico).').format(p0=vol.get('mount'), p1=pct))
                elif isinstance(pct, (int, float)) and pct > 90:
                    warnings.append(_aurvi_tr('Disco {p0} al {p1} %.').format(p0=vol.get('mount'), p1=pct))
                else:
                    continue
                recommend(_aurvi_tr('Revisa el espacio de ese volumen y elige qué archivos puedes mover o eliminar; no he borrado nada.'),
                          {'component': action_name, 'mount': vol.get('mount'), 'used_percent': pct})
        elif action_name == 'system.services.failed':
            units = result.data.get('services', [])
            if units:
                warnings.append(_aurvi_tr('Servicios fallidos: ') + ', '.join(u['unit'] for u in units) + '.')
                recommend(_aurvi_tr('Consulta el estado y los registros de las unidades indicadas antes de decidir una reparación; failed no demuestra su causa.'),
                          {'component': action_name, 'services': units})
        elif action_name == 'system.network':
            if result.data.get('connected') is False:
                warnings.append(_aurvi_tr('Sin conexión de red activa.'))
                recommend(_aurvi_tr('Comprueba el enlace de red y su configuración antes de cambiarla.'),
                          {'component': action_name, 'connected': False})
    # Reuse Vigía's existing cache. A missing/stale cache remains UNKNOWN:
    # do not run the 90-second checkupdates subprocess in this general assessment.
    upd_count, upd_src = _cache_updates()
    if upd_count is not None:
        results['system.updates'] = {'count': upd_count}
        component_status['system.updates'] = 'SUCCESS'
        sources['system.updates'] = upd_src
        if upd_count > 0:
            recommend(_aurvi_tr('Planifica revisar las {p0} actualizaciones pendientes. Su cantidad no demuestra una avería ni urgencia de seguridad.').format(p0=upd_count),
                      {'component': 'system.updates', 'count': upd_count, 'source': upd_src})
    else:
        component_status['system.updates'] = 'unavailable'
        issues.append(_aurvi_tr('Actualizaciones UNKNOWN: falta una comprobación reciente de Vigía; no puedo afirmar que el sistema esté al día.'))
    ok_count = sum(v == 'SUCCESS' for v in component_status.values())
    if not ok_count:
        message = _aurvi_tr('UNKNOWN — no obtuve información suficiente para evaluar el PC. No he ejecutado reparaciones.')
        return ActionResult(ActionStatus.FAILED, request.action, request.request_id, answer=message,
                            source=source, error=dict(code='HEALTH_NO_DATA', message=message, retryable=False))
    # Coverage and observed severity are independent: unknown probes cannot hide a critical disk.
    coverage = 'partial' if issues else 'complete'
    status = 'critical' if critical else 'warning' if warnings else 'partial' if issues else 'healthy'
    parts = []
    if 'system.memory' in results:
        parts.append(f"RAM {results['system.memory'].get('used_percent')} %")
    if 'system.disk' in results:
        parts.append(_aurvi_tr('disco: ') + ', '.join(f"{v.get('mount')} {v.get('used_percent')} %" for v in results['system.disk'].get('volumes', [])))
    if 'system.processes' in results:
        procs = results['system.processes'].get('processes', [])
        parts.append(_aurvi_tr('CPU de procesos de tu usuario (muestra breve; 100 % = un núcleo): ') +
                     ', '.join(f"{p['name']} {p['cpu_percent']} %" for p in procs[:3]))
    if 'system.temperature' in results:
        temps = results['system.temperature'].get('sensors', [])
        if temps:
            parts.append(_aurvi_tr('temperatura máxima leída {p0} °C (sin umbral de diagnóstico)').format(p0=max((t['celsius'] for t in temps))))
    net = results.get('system.network')
    if net is not None:
        parts.append('red conectada (no acredita acceso a Internet)' if net.get('connected') is True else _aurvi_tr('sin red') if net.get('connected') is False else 'red UNKNOWN')
    if 'system.services.failed' in results:
        parts.append(_aurvi_tr('{p0} servicios fallidos en los ámbitos consultados').format(p0=len(results['system.services.failed'].get('services', []))))
    if upd_count is not None:
        parts.append(_aurvi_tr('{p0} actualizaciones pendientes según caché reciente de Vigía').format(p0=upd_count))
    labels = {'healthy': _aurvi_tr('sin alertas detectadas en lo comprobado'), 'partial': _aurvi_tr('evaluación incompleta'),
              'warning': _aurvi_tr('requiere atención'), 'critical': _aurvi_tr('problema crítico observado')}
    answer = _aurvi_tr('Estado observado: ') + labels[status] + '.\n' + '; '.join(parts) + '.'
    if warnings:
        answer += _aurvi_tr('\nAtención: ') + ' '.join(warnings)
    if issues:
        answer += '\nUNKNOWN — ' + ' '.join(issues)
    answer += _aurvi_tr('\nLímites: una muestra de CPU no prueba presión sostenida ni la causa de lentitud; temperaturas sin límites fiables no acreditan salud térmica.')
    answer += '\nRecomendaciones: ' + (' '.join(r['text'] for r in recommendations) if recommendations else
                                       _aurvi_tr('No recomiendo intervenir a partir de estos datos; sin alertas detectadas no significa ausencia de problemas.'))
    answer += '\nNo he ejecutado reparaciones ni autorizado cambios.'
    now = time.time()
    source.update(observed_at=now, fetched_at=now, components=sorted(component_status), component_sources=sources)
    return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id,
                        data=dict(status=status, coverage=coverage, components=component_status,
                                  issues=issues, warnings=warnings, results=results,
                                  recommendations=recommendations,
                                  updates_source='cache' if upd_count is not None else None),
                        answer=answer, source=source)

register('system.health', _system_health, _health_parameters)
