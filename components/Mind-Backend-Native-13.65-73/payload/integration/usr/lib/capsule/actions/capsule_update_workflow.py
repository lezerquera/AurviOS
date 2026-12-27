"""Laboratory candidate: typed full-system update workflow over one bounded backend.

The default installation-facing backend is deliberately observation-only. A trusted,
isolated execution context must supply its own verified authority and transaction backend.
No model parameter may select a root, command, package, privilege, or execution backend.
"""
from aurvios_messages import _ as _aurvi_tr
from dataclasses import dataclass
import hashlib
import json
import re
import subprocess
import threading

_PACKAGE = re.compile(r'[A-Za-z0-9@._+:-]{1,128}\Z')
_VERSION = re.compile(r'[A-Za-z0-9@._+~:-]{1,128}\Z')
_PLAN = re.compile(r'[a-f0-9]{64}\Z')
_REQUEST = re.compile(r'[a-zA-Z0-9-]{1,120}\Z')
_STEPS = ('evaluate', 'prepare', 'execute', 'verify', 'recover')
_ACTION = 'system.updates.workflow'


@dataclass(frozen=True)
class Check:
    phase: str
    changes: tuple = ()
    blockers: tuple = ()
    baseline: tuple = ()
    identity: str = ''
    alternatives: tuple = ()


def _command(argv, *, deadline=15):
    return subprocess.run(argv, stdin=subprocess.DEVNULL, capture_output=True,
                          text=True, encoding='utf-8', errors='replace', timeout=deadline,
                          env={'PATH':'/usr/bin','LANG':'C','LC_ALL':'C'})


def _rows(raw):
    out = {}
    for line in raw.splitlines():
        parts = line.split()
        if len(parts) != 2 or not _PACKAGE.fullmatch(parts[0]) or not _VERSION.fullmatch(parts[1]):
            raise ValueError('unrecognized transaction output')
        name, version = parts
        if name in out:
            raise ValueError('duplicate package')
        out[name] = version
    return out


def _digest(obj):
    return hashlib.sha256(json.dumps(obj, sort_keys=True, separators=(',', ':')).encode()).hexdigest()


_DEPENDENCY_BREAK = re.compile(
    r"installing ([^ ]+) \(([^)]+)\) breaks dependency '([^']+)' required by ([A-Za-z0-9@._+:-]+)")


def _blocked_answer(blockers):
    for blocker in blockers:
        match = _DEPENDENCY_BREAK.fullmatch(blocker)
        if not match:
            continue
        component, version, requirement, consumer = match.groups()
        if not (_PACKAGE.fullmatch(component) and _VERSION.fullmatch(version)):
            continue
        dependent, operator, required_version = re.split(r'(<=|>=|=|<|>)', requirement, maxsplit=1) if re.search('[=<>]',requirement) else (requirement,'','')
        if component == dependent and operator == '=' and _VERSION.fullmatch(required_version):
            return (f'Pacman no puede actualizar {component} a {version}: '
                    f'{consumer} requiere exactamente {required_version}. '
                    'La protección sigue activa y no se ha instalado nada.')
        return (f'Pacman no puede instalar {component} {version} porque rompe '
                f'un requisito de {consumer} ({requirement}). No se ha instalado nada.')
    return _aurvi_tr('Pacman rechazó la actualización integral. No se ha instalado nada.')


def _blockers(raw):
    """Return bounded ALPM dependency/conflict information, not logs or paths."""
    rows = []
    for line in raw.splitlines():
        if len(line) > 350 or not line.startswith(':: '):
            continue
        if not re.fullmatch(r"[A-Za-z0-9@ ._+':=><~()\[\],-]+", line):
            continue
        if any(term in line for term in (' breaks dependency ', ' are in conflict', ' requires ', ' conflicts with ')):
            rows.append(line[3:])
        if len(rows) == 6:
            break
    return tuple(rows)


class PacmanReadOnly:
    """Query only the available local mirror indexes; do not sync or install."""
    execution_ready = False

    @staticmethod
    def alternatives(blockers):
        """Investigate the named blockers in the same local sync databases."""
        out = []
        for blocker in blockers[:2]:
            match = _DEPENDENCY_BREAK.fullmatch(blocker)
            if not match:
                continue
            _, _, dependency, package = match.groups()
            if not _VERSION.fullmatch(dependency.replace('=',':').replace('>','').replace('<','')):
                continue
            candidate = _command(['/usr/bin/pacman','--sync','--info',package],deadline=3)
            if candidate.returncode:
                out.append(f'Los índices disponibles no anuncian una revisión de {package}.')
                continue
            version = re.search(r'^Version *: *([^ \n]+)',candidate.stdout,re.M)
            deps = re.search(r'^Depends On *: *(.*(?:\n[ \t]+[^\n]*)*)',candidate.stdout,re.M)
            if not version or not _VERSION.fullmatch(version.group(1)) or not deps:
                continue
            if dependency in deps.group(1).split():
                out.append(f'El índice ofrece {package} {version.group(1)}, pero esa revisión mantiene {dependency}.')
            else:
                out.append(f'El índice ofrece {package} {version.group(1)} con requisitos distintos; falta acreditar la transacción completa. No se propone instalarlo.')
        return tuple(out)

    def check(self):
        try:
            # No -y, no write operation; no privileged elevation.
            before = _command(['/usr/bin/pacman', '--query'])
            p = _command(['/usr/bin/pacman', '--sync', '--sysupgrade', '--print',
                          '--print-format', '%n %v', '--noconfirm'])
            after = _command(['/usr/bin/pacman', '--query'])
            if before.returncode or after.returncode or before.stdout != after.stdout:
                return Check('unavailable', blockers=(_aurvi_tr('No se obtuvo un estado local estable.'),))
            installed = _rows(before.stdout)
            if p.returncode:
                blockers = _blockers(p.stdout + '\n' + p.stderr)
                return Check('blocked' if blockers else 'unavailable',
                             blockers=blockers or (_aurvi_tr('Pacman no pudo preparar la transacción con los índices disponibles.'),),
                             alternatives=self.alternatives(blockers))
            target = _rows(p.stdout)
            baseline = tuple(sorted(installed.items()))
            changes = tuple((name, installed.get(name), version)
                            for name, version in sorted(target.items()))
            return Check('compatible' if changes else 'no_changes', changes,
                         baseline=baseline, identity='observed-local-pacman-indexes')
        except (OSError, ValueError, subprocess.SubprocessError):
            return Check('unavailable', blockers=(_aurvi_tr('No se pudo comprobar la compatibilidad con Pacman.'),))


class Workflow:
    """One procedure; actions are injected by the existing trusted Agent boundary.

    Authorizer must atomically consume a legitimate, one-use approval tied to the
    digest. It must not be backed by a model-provided flag. 'approve' and 'deny'
    both require a genuine bound receipt. A thread lock serializes a lab instance;
    before deployment an interprocess store must implement equivalent semantics.
    """
    def __init__(self, backend=None, authorizer=None):
        self.backend = backend or PacmanReadOnly()
        self.authorizer = authorizer
        self.records = {}
        self.lock = threading.Lock()

    def _result(self, request_id, phase, answer, *, plan_id=None, changes=(), blockers=(),
                alternatives=(), can_execute=False):
        return {'ok': phase not in ('unavailable','invalid','permission_required','uncertain','failed','stale'),
                'status': 'PERMISSION_REQUIRED' if phase=='permission_required' else
                          'NOT_AVAILABLE' if phase in ('unavailable','invalid','blocked','stale') else
                          'FAILED' if phase=='failed' else 'UNCERTAIN' if phase=='uncertain' else 'SUCCESS',
                'action': _ACTION, 'request_id': request_id, 'answer': answer,
                'data': {'phase': phase, 'plan_id': plan_id, 'changes': [
                    {'name': name, 'from': old, 'to': new} for name, old, new in changes],
                    'blockers': list(blockers), 'alternatives': list(alternatives),
                    'can_execute': can_execute}}

    @staticmethod
    def _plan(check):
        return _digest({'changes':check.changes,'baseline':check.baseline,'identity':check.identity})

    def run(self, payload, request_id, origin):
        def emit(phase, answer, **kwargs):
            return self._result(request_id, phase, answer, **kwargs)

        if (not isinstance(request_id,str) or not _REQUEST.fullmatch(request_id)
                or not isinstance(payload,dict) or not isinstance(payload.get('step'),str)
                or payload['step'] not in _STEPS or origin not in ('local','guide')):
            return emit('invalid',_aurvi_tr('La solicitud no corresponde al procedimiento de actualización.'))
        step = payload['step']
        allowed = {'step'} if step in ('evaluate','prepare') else {'step','plan_id'}
        if step == 'execute':
            allowed |= {'authorization','decision'}
        if set(payload) != allowed:
            return emit('invalid',_aurvi_tr('Los datos del procedimiento no son válidos.'))
        if origin == 'guide' and step not in ('evaluate','prepare'):
            return emit('permission_required',_aurvi_tr('Guía puede comprobar y proponer; solo la persona puede autorizar.'))
        if step in ('evaluate','prepare'):
            with self.lock:
                check = self.backend.check()
                if check.phase not in ('compatible','no_changes'):
                    return emit(check.phase, _blocked_answer(check.blockers) if check.phase == 'blocked' else
                                _aurvi_tr('La actualización integral no está disponible con estos índices.'),
                                blockers=check.blockers, alternatives=check.alternatives+(
                                    _aurvi_tr('Conservar la combinación instalada.'),
                                    _aurvi_tr('Volver a comprobar cuando exista una combinación íntegra y acreditada.'),
                                    _aurvi_tr('No retirar la protección ni actualizar solo una parte del sistema.')))
                if check.phase == 'no_changes':
                    return emit('no_changes',_aurvi_tr('Los índices locales no ofrecen cambios para la actualización integral.'))
                plan = self._plan(check)
                ready = (step=='prepare' and origin=='local' and self.backend.execution_ready and
                         self.authorizer is not None)
                if ready:
                    self.records.setdefault(plan, ['prepared',check])
                return emit('prepared' if step=='prepare' else 'compatible',
                            (_aurvi_tr('El plan es compatible según los índices locales. Aún no se ha aplicado.')
                             if ready else _aurvi_tr('La comprobación es compatible según los índices locales. La ejecución en el equipo no está habilitada.')),
                            plan_id=plan, changes=check.changes,
                            alternatives=(() if ready else (_aurvi_tr('Conservar este resultado como comprobación, no como autorización.'),)),
                            can_execute=ready and self.records[plan][0]=='prepared')
        plan = payload['plan_id']
        if not isinstance(plan,str) or not _PLAN.fullmatch(plan):
            return emit('invalid',_aurvi_tr('Identidad de plan inválida.'))
        with self.lock:
            record = self.records.get(plan)
            if record is None:
                return emit('unavailable',_aurvi_tr('No hay una operación autorizada y comprobable para este plan.'))
            state, original = record
            details = {'plan_id':plan,'changes':original.changes}
            if step == 'execute':
                if state != 'prepared':
                    return emit(state,_aurvi_tr('La solicitud no se repitió. Comprueba el resultado del plan anterior.'),**details)
                token, decision = payload['authorization'],payload['decision']
                if (not isinstance(token,str) or not 1<=len(token)<=160
                        or not isinstance(decision,str) or decision not in ('approve','deny')
                        or self.authorizer is None or not self.backend.execution_ready
                        or not self.authorizer.consume(token,plan,decision)):
                    return emit('permission_required',_aurvi_tr('Se requiere una autorización humana válida y vinculada a este plan.'),**details)
                if decision=='deny':
                    record[0] = 'denied'
                    return emit('denied',_aurvi_tr('Operación denegada. No se ejecutó ningún cambio.'),**details)
                current = self.backend.check()
                if current.phase != 'compatible' or self._plan(current) != plan:
                    record[0] = 'stale'
                    return emit('stale',_aurvi_tr('El plan cambió. No se ejecutó; prepara otro y vuelve a decidir.'),**details)
                record[0] = 'uncertain'  # No automatic retry after crossing the execution boundary.
                try:
                    self.backend.apply(original)
                except (OSError, RuntimeError, subprocess.SubprocessError):
                    return emit('uncertain',_aurvi_tr('La ejecución no quedó acreditada. Comprueba el estado sin repetirla.'),**details)
                record[0] = 'executed'
                return emit('executed',_aurvi_tr('Pacman terminó. Falta cotejar las versiones realmente instaladas.'),**details)
            if step == 'recover':
                # Read-only guidance; a true restore changes the system and is not implicit.
                return emit(state,_aurvi_tr('La recuperación no ejecuta ni revierte por sí sola. Primero comprueba el estado.'),
                            **details, alternatives=(_aurvi_tr('Conservar el recibo y contrastar con la instantánea verificada antes de decidir una restauración.'),))
            if state in ('executed','uncertain','verified'):
                try:
                    verified = self.backend.verify(original)
                except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
                    verified = False
                record[0] = 'verified' if verified else 'uncertain'
                return emit(record[0],(_aurvi_tr('Las versiones instaladas coinciden con el plan.')
                            if verified else _aurvi_tr('El efecto no se pudo comprobar; no se repitió la operación.')),**details)
            return emit(state,_aurvi_tr('Ese plan no ha producido una ejecución que se pueda verificar.'),**details)


_DEFAULT = Workflow()


def handle(payload, request_id, *, origin='local', workflow=None):
    return (workflow if workflow is not None else _DEFAULT).run(payload,request_id,origin)


def handle_cli(verb, data, request_id, *, origin='local', workflow=None):
    """Fixed client facade; deliberately does not inject an execution authority."""
    if verb == 'update-plan' and data == {} and origin == 'local' and workflow is None:
        from capsule_update_online import handle as check_official
        return check_official(request_id)
    aliases={'update-plan':'prepare','update-verify':'verify',
             'update-execute':'execute','update-recover':'recover'}
    if verb=='update-workflow':
        payload=data
    elif verb in aliases and isinstance(data,dict) and 'step' not in data:
        payload={**data,'step':aliases[verb]}
        if verb=='update-execute' and 'authorization' not in payload:
            return _DEFAULT._result(request_id,'permission_required',
                _aurvi_tr('La aceptación en la interfaz no concede por sí sola autorización al sistema.'))
    else:
        payload=None
    return handle(payload,request_id,origin=origin,workflow=workflow)
