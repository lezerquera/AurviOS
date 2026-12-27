"""Fixed Local repairs in disposable namespaces; no execution on an installed desktop."""
import errno
import hashlib
import hmac
import json
import os
from pathlib import Path
import secrets
import socket
import sqlite3
import time
import re
import stat
import struct
import subprocess

from capsule_actions import ActionRequest, ActionResult, ActionStatus, _dispatch_local, register
from capsule_procedure_supervisor import Supervisor, _check
from capsule_update_workflow import Check, _PLAN, _REQUEST

_RUNTIME = Path('/tmp/capsule-repair-private-run')
_SOCKET = _RUNTIME / 'pulse/native'
_SINK = 'capsule_lab_audio'
_ACTIVE_SINK = 'capsule_lab_active_audio'
_ACTION = 'system.local.repair'
_FIXED = 'session.lab.repair'
_MESSAGES = {
    'invalid': 'La solicitud no coincide con un procedimiento disponible.',
    'unavailable': 'No hay un dispositivo de prueba aislado y verificable. No se ejecutó ninguna operación.',
    'available': 'Encontré una operación acotada. Todavía no se ha preparado ni autorizado.',
    'no_changes': 'El objetivo local ya está en el estado esperado. No hice cambios.',
    'prepared': 'Revisa el cambio exacto y decide si deseas aplicarlo. Todavía no se ha ejecutado.',
    'permission_required': 'El plan no tiene una autorización válida. No hice cambios.',
    'denied': 'No autorizaste el cambio. No hice cambios.',
    'stale': 'Cambió el objetivo o su estado. El plan no se ejecutó.',
    'expired': 'El plan venció. No se ejecutó.',
    'running': 'La operación puede estar en curso. Comprueba su efecto; no la repitas.',
    'executed': 'La operación terminó. Falta comprobar el efecto en el objetivo exacto.',
    'uncertain': 'No pude acreditar el efecto en el objetivo exacto. No repetir automáticamente.',
    'verified': 'Una comprobación independiente confirmó el estado esperado del objetivo exacto.',
}
_REQUESTS = {
    'assess': {'family', 'step'}, 'prepare': {'family', 'step'},
    'decide': {'family', 'step', 'plan_id', 'decision'},
    'verify': {'family', 'step', 'plan_id'}, 'restore': {'family', 'step', 'plan_id'},
}


def _command(binary, *args, env=None):
    return subprocess.run(['/usr/bin/' + binary, *args], stdin=subprocess.DEVNULL,
                          capture_output=True, text=True,
                          env=env if env is not None else {'PATH': '/usr/bin', 'LC_ALL': 'C'},
                          timeout=3, check=True).stdout.strip()


def _namespace_guard():
    namespaces = tuple(os.readlink('/proc/self/ns/' + name) for name in ('user', 'net'))
    inherited = tuple(os.environ.get('CAPSULE_PARENT_' + name) for name in ('USERNS', 'NETNS'))
    if not all(inherited) or any(a == b for a, b in zip(namespaces, inherited)) or Path('/dev/snd').exists():
        raise RuntimeError('requires a private disposable runtime')
    try:
        mapping = Path('/proc/self/uid_map').read_text().split()
        if len(mapping) != 3 or mapping[2] != '1':
            raise RuntimeError('not a single-user sandbox')
    except OSError as exc:
        raise RuntimeError('cannot read isolation identity') from exc
    mode = _RUNTIME.stat(follow_symlinks=False)
    if not stat.S_ISDIR(mode.st_mode) or mode.st_uid != os.getuid() or mode.st_mode & 0o077:
        raise RuntimeError('private runtime absent')
    return namespaces


def _audio_endpoint():
    namespace = _namespace_guard()
    folder = _SOCKET.parent.stat(follow_symlinks=False)
    endpoint = _SOCKET.stat(follow_symlinks=False)
    if (not stat.S_ISDIR(folder.st_mode) or folder.st_uid != os.getuid()
            or not stat.S_ISSOCK(endpoint.st_mode) or endpoint.st_uid != os.getuid()):
        raise RuntimeError('not the isolated audio socket')
    return namespace, endpoint.st_dev, endpoint.st_ino


def _pulse(*args):
    _audio_endpoint()
    return _command('pactl', *args, env={'PATH': '/usr/bin', 'LC_ALL': 'C',
                    'HOME': str(_RUNTIME), 'XDG_RUNTIME_DIR': str(_RUNTIME),
                    'PULSE_SERVER': 'unix:' + str(_SOCKET)})


def _sound():
    endpoint = _audio_endpoint()
    rows = json.loads(_pulse('-f', 'json', 'list', 'sinks'))
    default = _pulse('get-default-sink')
    accepts = (_SINK, _ACTIVE_SINK)
    if len(rows) != 1 or default not in accepts or rows[0].get('name') != default:
        raise RuntimeError('expected only the synthetic default output')
    row = rows[0]
    index, mute = row.get('index'), row.get('mute')
    properties = row.get('properties', {})
    serial = str(properties.get('object.serial'))
    if (type(index) is not int or not 0 <= index <= 2**31 or not serial.isdecimal()
            or len(serial) > 20 or type(mute) is not bool
            or properties.get('factory.name') != 'support.null-audio-sink'
            or row.get('driver') != 'PipeWire' or row.get('ports') != []
            or _audio_endpoint() != endpoint):
        raise RuntimeError('output binding changed or is not a synthetic output')
    # Bind the current profile/route/capabilities, not only a possibly reused index.
    profile = None
    card_id = properties.get('card.profile.device')
    if card_id is not None:
        device_id = properties.get('device.id')
        cards = json.loads(_pulse('-f', 'json', 'list', 'cards'))
        matched = [c for c in cards if str(c.get('properties', {}).get('object.id')) == str(device_id)]
        if len(matched) != 1 or not matched[0].get('active_profile'):
            raise RuntimeError('cannot corroborate active card profile')
        profile = matched[0]['active_profile']
    route = (default, row.get('sample_specification'), row.get('channel_map'),
             row.get('active_port'), profile)
    consumer = ()
    if default == _ACTIVE_SINK:
        streams = json.loads(_pulse('-f', 'json', 'list', 'sink-inputs'))
        live = [item for item in streams if str(item.get('sink')) == str(index)
                and item.get('corked') is False]
        if len(live) != 1 or live[0].get('mute') is not False:
            raise RuntimeError('no unambiguous running playback on the selected output')
        stream = live[0]
        stream_serial = str(stream.get('properties', {}).get('object.serial'))
        if (not stream_serial.isdecimal() or len(stream_serial) > 20
                or type(stream.get('index')) is not int):
            raise RuntimeError('active playback identity is not corroborated')
        consumer = stream['index'], stream_serial, stream.get('sample_specification')
    volume = _pulse('get-sink-volume', str(index))  # operations never set volume
    if _audio_endpoint() != endpoint or _pulse('get-default-sink') != default:
        raise RuntimeError('selected audio output changed')
    return ('audio', *endpoint, str(index), serial, volume, route, consumer), not mute


def _capture_monitor():
    # Reuse the existing laboratory PCM criterion on the exact virtual sink.
    # No speaker, microphone, provider, arbitrary source, or external socket.
    _audio_endpoint()
    result = subprocess.run(
        ['/usr/bin/timeout', '--signal=INT', '--kill-after=0.25', '0.8',
         '/usr/bin/parec', '--raw', '--device='+_ACTIVE_SINK+'.monitor',
         '--format=s16le', '--channels=2', '--rate=48000', '--latency-msec=50'],
        stdin=subprocess.DEVNULL, capture_output=True, timeout=1.5,
        env={'PATH':'/usr/bin','LC_ALL':'C','HOME':str(_RUNTIME),
             'XDG_RUNTIME_DIR':str(_RUNTIME),'PULSE_SERVER':'unix:'+str(_SOCKET)})
    raw = result.stdout
    if result.returncode not in (0,124) or len(raw)%2 or not 20000 <= len(raw) <= 192000:
        return None
    peak=max(abs(v[0]) for v in struct.iter_unpack('<h',raw))
    return len(raw)//2, peak


def _network():
    namespace = _namespace_guard()
    if os.geteuid() != 0:
        raise RuntimeError('requires isolated namespace privilege')
    rows = json.loads(_command('ip', '-j', 'link', 'show'))
    if len(rows) != 1 or rows[0].get('ifname') != 'lo' or rows[0].get('link_type') != 'loopback':
        raise RuntimeError('network is not isolated loopback-only')
    return ('connectivity', namespace, rows[0]['ifindex']), 'UP' in rows[0]['flags']


def _tcp():
    """Bounded TCP evidence derived from a correctly created localhost listener."""

    try:
        with socket.socket() as listener:
            listener.settimeout(.5)
            listener.bind(('127.0.0.1', 0))
            listener.listen(1)
            nonce = secrets.token_bytes(16)
            try:
                caller = socket.create_connection(listener.getsockname(), timeout=.5)
            except TimeoutError:
                return 'connect_timeout'
            except OSError as exc:
                if exc.errno in (errno.ENETUNREACH, errno.EHOSTUNREACH):
                    return 'route_unavailable'
                return 'unknown'
            with caller as requester:
                with listener.accept()[0] as peer:
                    peer.settimeout(.5)
                    requester.sendall(nonce)
                    answer = bytearray()
                    while len(answer) < len(nonce):
                        part = peer.recv(len(nonce) - len(answer))
                        if not part:
                            return 'unknown'
                        answer.extend(part)
                    return 'nonce_exchanged' if bytes(answer) == nonce else 'unknown'
    except OSError:
        return 'unknown'


class _Backend:
    execution_ready = True

    def __init__(self, family, desired=True):
        self.family = family
        self.desired = desired
        self.reader = _sound if family == 'audio' else _network
        self.original = None
        self.pcm = None

    def _value(self, active):
        return ('sin_silencio' if active else 'silenciado') if self.family == 'audio' else ('activo' if active else 'inactivo')

    def check(self):
        try:
            ident, active = self.reader()
        except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
            return Check('unavailable')
        name = 'salida_de_audio_de_prueba' if self.family == 'audio' else 'bucle_local_de_prueba'
        changes = ((name, self._value(active), self._value(self.desired)),) if active != self.desired else ()
        return Check('compatible' if changes else 'no_changes', changes,
                     baseline=((name, self._value(active)),), identity=json.dumps(ident, separators=(',', ':')))

    def apply(self, exact):
        if self.check() != exact:
            raise RuntimeError('target changed')
        def validator(args):
            if args != {}:
                raise ValueError('no caller-controlled parameters')
        def mutate(request):
            if self.original != exact or self.check() != exact:
                return ActionResult(ActionStatus.PERMISSION_REQUIRED, request.action, request.request_id)
            if self.family == 'audio':
                binding = json.loads(exact.identity)
                _pulse('set-sink-mute', binding[4], '0' if self.desired else '1')
            else:
                _command('ip', 'link', 'set', 'dev', 'lo', 'up' if self.desired else 'down')
            self.original = None
            return ActionResult(ActionStatus.SUCCESS, request.action, request.request_id)
        # A CLI invocation performs at most one action. Handler stays closed after this call.
        register(_FIXED, mutate, validator)
        self.original = exact
        try:
            result = _dispatch_local(ActionRequest(_FIXED, {}, 'fixed-private-session-repair', 'local'))
            if result.status != ActionStatus.SUCCESS:
                raise RuntimeError('fixed local Actions did not complete')
        finally:
            self.original = None

    def verify(self, exact):
        ident, active = self.reader()
        if json.loads(json.dumps(ident)) != json.loads(exact.identity) or active != self.desired:
            return False
        if self.family == 'audio':
            if _pulse('get-sink-mute', ident[4]) != ('Mute: no' if self.desired else 'Mute: yes'):
                return False
            if ident[7][0] != _ACTIVE_SINK:
                # Existing virtual control-only route makes no signal claim.
                return True
            if self.pcm is None:
                self.pcm = _capture_monitor()
            if self.pcm is None or self.reader() != (ident, active):
                self.pcm = None
                return False
            return self.pcm[1] > 500 if self.desired else self.pcm[1] <= 32
        evidence = _tcp()
        criterion = evidence == 'nonce_exchanged' if self.desired else evidence in ('route_unavailable','connect_timeout')
        # A timeout alone cannot imply a down interface; require same exact
        # Netlink identity and state before and after the bounded TCP challenge.
        return criterion and self.reader() == (ident, active)


class _LocalDecision:
    """One invocation, exact local authorization for the private lab CLI only."""
    def __init__(self):
        self.active = None

    def bind(self, operation, digest, decision):
        token = secrets.token_hex(32)
        self.active = operation, digest, decision, token
        return token

    def consume(self, operation, digest, decision, proof):
        current, self.active = self.active, None
        return current is not None and current[:3] == (operation, digest, decision) and hmac.compare_digest(current[3], proof)


def _public_plan(op, digest):
    if not op or not digest:
        return ''
    return op + hashlib.sha256(f'{op}:{digest}'.encode()).hexdigest()[:32]


def _view(family, request, phase, *, result=None, check=None, restore=False, pcm=None):
    data = (result or {}).get('data', {})
    render = _MESSAGES[phase]
    if phase == 'available':
        render = ('La salida de prueba está silenciada. Si hay una reproducción activa, no se oye por esa salida. Puedes revisar cómo quitar el silencio sin subir el volumen.'
                  if family == 'audio' else 'El bucle local de prueba está inactivo. Puedes revisar su reactivación; no es una reparación de Internet.')
    if phase == 'prepared':
        what = ('Volver a silenciar la salida de prueba' if restore else 'Quitar el silencio de la salida de prueba, sin cambiar el volumen') if family == 'audio' else (
            'Desactivar de nuevo el bucle local de prueba' if restore else 'Activar solo el bucle local de prueba; no se tocará Wi-Fi ni Internet')
        render = what + '. ' + render
    if phase == 'uncertain' and family == 'audio' and pcm is not None:
        render = ('Se activó el silencio, pero la medición no acreditó el retorno al silencio.'
                  if restore else 'Se quitó el silencio, pero el monitor virtual no detectó una señal suficiente.')
        render += ' Puedes volver a comprobar sin repetir el cambio.'
    if phase == 'verified':
        if family == 'audio':
            render = ('La salida de prueba volvió a quedar silenciada' if restore else
                      'La salida de prueba ya no está silenciada')
            render += '. Comprobé que el volumen no cambió.'
            if pcm:
                render += (' El monitor virtual confirmó que volvió el silencio.' if restore else
                           ' Una nueva medición en el monitor virtual confirmó que volvió la señal.')
            render += ' No se probó el audio físico.'
        else:
            render = ('El bucle local de prueba volvió a quedar inactivo y la prueba TCP local no conectó' if restore else
                      'El bucle local de prueba está activo y pude enviar y recibir datos por TCP')
            render += '. Esta prueba no comprueba Wi-Fi ni acceso a Internet.'
    return {'request_id': request, 'action': _ACTION, 'ok': phase in ('available','no_changes','prepared','denied','executed','verified'),
            'status': {'unavailable': 'NOT_AVAILABLE', 'uncertain': 'UNCERTAIN', 'running': 'UNCERTAIN',
                       'permission_required': 'PERMISSION_REQUIRED', 'invalid': 'FAILED'}.get(phase, 'SUCCESS'),
            'answer': render,
            'data': {'family': family, 'phase': phase, 'plan_id': _public_plan(data.get('operation_id'), data.get('plan_id')),
                     'effect_verified': phase == 'verified', 'can_execute': phase == 'prepared',
                     'can_prepare': phase == 'available', 'can_restore': phase == 'verified' and not restore,
                     'is_restore': restore,
                     'changes': data.get('changes', [list(row) for row in check.changes] if check else []),
                     'scope': 'disposable-session',
                     **({'evidence':[f'Monitor virtual: {pcm[0]} muestras PCM; pico {pcm[1]}/32768.']}
                        if pcm and phase in ('verified','uncertain') else {})}}


def _episode_current(episode, revision):
    if not episode:
        return True
    report = json.loads((Path.home()/'.config/capsule-agent/vigia.json').read_text())
    if not 0 <= time.time()-float(report['checked_at']) <= 900:
        return False
    ident, unmuted = _sound()
    target = hashlib.sha256(json.dumps(ident,separators=(',',':')).encode()).hexdigest()
    return not unmuted and any(r.get('id')=='audio:virtual' and r.get('episode_id')==episode
               and r.get('episode_revision')==revision and r.get('status')=='alert'
               and hmac.compare_digest(str(r.get('audio_target_sha','')),target)
               for r in report.get('checks', []))


def handle(payload, request_id, *, origin):
    if type(payload) is dict and payload.get('family')=='audio-route':
        from capsule_audio_route import handle as handle_route
        return handle_route(payload,request_id,origin)
    if type(payload) is dict and payload.get('family')=='service':
        from capsule_service_repair import handle as handle_catalog
        return handle_catalog(payload,request_id,origin=origin)
    family = payload.get('family') if type(payload) is dict else None
    step = payload.get('step') if type(payload) is dict else None
    family = family if family in ('audio','connectivity') else ''
    context_keys = {'episode','revision'} if family=='audio' and type(payload) is dict and ('episode' in payload or 'revision' in payload) else set()
    episode = payload.get('episode','') if type(payload) is dict else ''
    revision = payload.get('revision','') if type(payload) is dict else ''
    if context_keys and not (isinstance(episode,str) and isinstance(revision,str)
          and re.fullmatch(r'vigia:audio:virtual:[0-9]{1,12}',episode)
          and re.fullmatch(r'vigia-transition:[0-9]{1,16}',revision)):
        return _view(family, request_id, 'invalid')
    if (origin != 'local' or not family or not isinstance(step, str) or step not in _REQUESTS
            or set(payload) != _REQUESTS[step] | context_keys or not isinstance(request_id, str)
            or not _REQUEST.fullmatch(request_id)
            or ('plan_id' in payload and (not isinstance(payload['plan_id'], str) or not _PLAN.fullmatch(payload['plan_id'])))
            or (step == 'decide' and payload.get('decision') not in ('approve','deny'))):
        return _view(family, '', 'invalid')
    try:
        _namespace_guard()
        if context_keys and step in ('assess','prepare') and not _episode_current(episode,revision):
            return _view(family,request_id,'stale')
        auth = _LocalDecision()
        backend = _Backend(family)
        if step == 'assess':
            check = backend.check()
            phase = 'available' if check.phase == 'compatible' else check.phase
            return _view(family, request_id, phase, check=check)
        # These state records are never on the host: each family uses disposable state
        # in a private runtime, shared by the GUI's short-lived command invocations.
        with sqlite3.connect(_RUNTIME / (family + '.sqlite'), timeout=3) as db:
            db.execute('CREATE TABLE IF NOT EXISTS audio_episode_link (operation TEXT PRIMARY KEY, episode TEXT, revision TEXT)')
            supervisor = Supervisor(db, backend, auth)
            restore = False
            if step == 'prepare':
                result = supervisor.propose(request_id)
            else:
                op = payload['plan_id'][:32]
                link = db.execute('SELECT episode,revision FROM audio_episode_link WHERE operation=?',(op,)).fetchone()
                if (tuple(link) if link else ('','')) != (episode,revision):
                    return _view(family,request_id,'stale')
                record = db.execute("SELECT digest,proposal FROM typed_update_requests WHERE operation_id=?",
                                    (op,)).fetchone()
                if not record or not hmac.compare_digest(payload['plan_id'], _public_plan(op, record[0])):
                    return _view(family, request_id, 'unavailable')
                digest, raw = record
                previous = _check(raw)
                if not previous.changes or json.loads(previous.identity)[0] != family:
                    return _view(family, request_id, 'invalid')
                backend.desired = previous.changes[0][2] in ('sin_silencio','activo')
                restore = not backend.desired
                if step == 'restore':
                    if restore or supervisor.status(op)['data']['phase'] != 'verified' or not backend.verify(previous):
                        return _view(family, request_id, 'stale')
                    restore, backend.desired = True, False
                    result = supervisor.propose(request_id)
                elif step == 'verify':
                    result = supervisor.verify(op)
                    if result['data']['phase'] == 'verified' and not backend.verify(previous):
                        return _view(family, request_id, 'uncertain', result=result, restore=restore)
                else:
                    decision = payload['decision']
                    if episode and decision=='approve' and not restore and not _episode_current(episode,revision):
                        return _view(family,request_id,'stale')
                    result = supervisor.decide(op, digest, decision, auth.bind(op, digest, decision))
            if episode and step in ('prepare','restore'):
                operation = result.get('data',{}).get('operation_id')
                if operation:
                    db.execute('INSERT OR IGNORE INTO audio_episode_link VALUES (?,?,?)',(operation,episode,revision))
                    link=db.execute('SELECT episode,revision FROM audio_episode_link WHERE operation=?',(operation,)).fetchone()
                    if link!=(episode,revision):
                        return _view(family,request_id,'stale')
            phase = result.get('data', {}).get('phase')
            phase = 'prepared' if phase == 'pending' else phase if phase in _MESSAGES else 'unavailable'
            response=_view(family, request_id, phase, result=result, restore=restore, pcm=backend.pcm)
            if episode:
                response['data']['episode']=episode
                response['data']['episode_revision']=revision
            return response
    except (OSError, RuntimeError, ValueError, sqlite3.Error, subprocess.SubprocessError):
        return _view(family, request_id, 'uncertain' if step in ('decide','verify') else 'unavailable')
