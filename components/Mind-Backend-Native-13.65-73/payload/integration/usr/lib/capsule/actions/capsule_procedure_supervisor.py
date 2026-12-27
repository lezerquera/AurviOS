"""Short-lived typed Agent supervisor; no default mutation or shell dispatch."""
from dataclasses import asdict
import hmac
import json
import secrets
import sqlite3
import subprocess
import time
from capsule_update_workflow import Check, PacmanReadOnly, Workflow, _PLAN, _REQUEST

_TIMEOUT=900
_ACTION='system.updates.workflow'
_TERMINAL={'denied','stale','verified'}
_ACTIVE={'running','executed','uncertain'}


def _check(value):
    d=json.loads(value)
    return Check(d['phase'], tuple(tuple(x) for x in d['changes']), tuple(d['blockers']),
                 tuple(tuple(x) for x in d['baseline']), d['identity'], tuple(d['alternatives']))


class Supervisor:
    """Uses the caller's existing Agent DB connection; opens no new daemon/socket.

    The packaged default only reads ALPM. A trusted operator and a separately
    privileged typed backend must both exist for a mutating decision. The GUI
    or model cannot provide these objects, scope, command, path or privilege.
    """
    def __init__(self, db, backend=None, operator=None):
        self.db=db
        self.backend=backend if backend is not None else PacmanReadOnly()
        self.operator=operator
        self.workflow=Workflow(self.backend)
        with db:
            db.execute("""CREATE TABLE IF NOT EXISTS typed_update_requests (
                operation_id TEXT PRIMARY KEY, request_id TEXT NOT NULL UNIQUE,
                digest TEXT NOT NULL, proposal TEXT NOT NULL, created REAL NOT NULL,
                phase TEXT NOT NULL, claimed REAL, updated REAL NOT NULL
            )""")
            db.execute('CREATE INDEX IF NOT EXISTS typed_update_digest ON typed_update_requests(digest,phase)')
            db.execute("""CREATE UNIQUE INDEX IF NOT EXISTS typed_single_execution
                         ON typed_update_requests((1)) WHERE phase IN ('running','executed','uncertain')""")

    def _row(self, ident):
        if not isinstance(ident,str) or len(ident)!=32 or any(c not in '0123456789abcdef' for c in ident):
            return None
        return self.db.execute("""SELECT operation_id,request_id,digest,proposal,phase,created,claimed
                                   FROM typed_update_requests WHERE operation_id=?""",(ident,)).fetchone()

    def _view(self,row=None,override=None):
        if row is None:
            return self.workflow._result('','unavailable','No encontré una operación tipada con ese identificador.')
        op, request, digest, raw, stored_phase, created, claimed=row
        phase=override or ('expired' if stored_phase=='pending' and time.time()>created+_TIMEOUT else stored_phase)
        check=_check(raw)
        messages={
            'pending':'Plan preparado; todavía no se ha autorizado ni ejecutado.',
            'expired':'La propuesta venció; prepara otro plan antes de decidir.',
            'permission_required':'La sesión no acredita autorización humana y privilegio para ejecutar este plan.',
            'denied':'Operación rechazada por el usuario. No se ejecutó.',
            'stale':'Cambió el plan o el material acreditado. No se ejecutó.',
            'running':'La ejecución fue reclamada. El efecto aún no está comprobado; no repetir.',
            'executed':'La ejecución terminó; falta verificar el efecto.',
            'uncertain':'No se pudo verificar el efecto. Comprobar sin repetir.',
            'verified':'Versiones y comprobaciones independientes coinciden con el plan.',
        }
        result=self.workflow._result(request,phase,messages[phase],plan_id=digest,changes=check.changes,
             can_execute=phase=='pending' and self.backend.execution_ready and self.operator is not None)
        if phase=='expired':
            result.update(ok=False,status='NOT_AVAILABLE')
        if phase=='running':
            result.update(ok=False,status='UNCERTAIN')
        result['data'].update(operation_id=op,executed=phase in ('executed','verified'),
                              effect_verified=phase=='verified',decision_required=phase=='pending',
                              expires_at=created+_TIMEOUT if phase=='pending' else None)
        return result

    def propose(self,request_id,expected_digest=None):
        if (not isinstance(request_id,str) or not _REQUEST.fullmatch(request_id)
                or (expected_digest is not None and (not isinstance(expected_digest,str) or not _PLAN.fullmatch(expected_digest)))):
            return self.workflow._result('', 'invalid','La petición no corresponde a un procedimiento válido.')
        existing=self.db.execute('SELECT operation_id FROM typed_update_requests WHERE request_id=?',(request_id,)).fetchone()
        if existing:
            row=self._row(existing[0])
            if expected_digest and row[2]!=expected_digest:
                return self.workflow._result(request_id,'stale','La identidad de la solicitud ya pertenece a otro plan.')
            return self._view(row)
        checked=self.backend.check()
        if checked.phase!='compatible':
            # Use the same interpretation as regular Local; no approval request.
            class ProbeOnce:
                execution_ready=False
                def check(self):
                    return checked
            return Workflow(ProbeOnce()).run({'step':'prepare'},request_id,'local')
        digest=self.workflow._plan(checked)
        if expected_digest and not hmac.compare_digest(digest,expected_digest):
            return self.workflow._result(request_id,'stale','El plan que se mostró cambió. Vuelve a comprobarlo.')
        when=time.time()
        with self.db:
            self.db.execute("UPDATE typed_update_requests SET phase='expired', updated=? WHERE phase='pending' AND created<?",
                            (when,when-_TIMEOUT))
            pending=self.db.execute("""SELECT operation_id,digest,phase FROM typed_update_requests
                    WHERE phase IN ('running','executed','uncertain') OR (digest=? AND phase='pending')
                    ORDER BY CASE WHEN phase='pending' THEN 1 ELSE 0 END,created LIMIT 1""",(digest,)).fetchone()
            if pending:
                if pending[1]==digest:
                    return self._view(self._row(pending[0]))
                return self.workflow._result(request_id,'uncertain',
                    'Otra actualización ya cruzó el paso de ejecución. Comprueba su resultado antes de preparar otra.')
            self.db.execute("UPDATE typed_update_requests SET phase='stale',updated=? WHERE phase='pending' AND digest<>?",
                            (when,digest))
            operation=secrets.token_hex(16)
            self.db.execute("""INSERT OR IGNORE INTO typed_update_requests
                           VALUES(?,?,?,?,?,'pending',NULL,?)""",
                            (operation,request_id,digest,json.dumps(asdict(checked),sort_keys=True),when,when))
            existing=self.db.execute('SELECT operation_id FROM typed_update_requests WHERE request_id=?',(request_id,)).fetchone()
        return self._view(self._row(existing[0]))

    def pending(self, operation_id):
        row=self._row(operation_id)
        if row is None or row[4]!='pending' or time.time()>row[5]+_TIMEOUT:
            return self._view()
        return self._view(row)

    def latest_pending(self):
        row=self.db.execute("""SELECT operation_id FROM typed_update_requests
                               WHERE phase='pending' AND created>=?
                               ORDER BY created DESC, operation_id DESC LIMIT 1""",
                            (time.time()-_TIMEOUT,)).fetchone()
        return self.pending(row[0]) if row else self._view()

    def status(self, operation_id):
        return self._view(self._row(operation_id))

    def decide(self,operation_id,digest,decision,proof):
        row=self._row(operation_id)
        if not row:
            return self._view()
        if row[4]!='pending' or time.time()>row[5]+_TIMEOUT:
            return self._view(row)
        if (self.operator is None or not isinstance(digest,str) or not hmac.compare_digest(digest,row[2])
                or decision not in ('approve','deny')
                or (decision=='approve' and not self.backend.execution_ready)
                or not self.operator.consume(operation_id,digest,decision,proof)):
            return self._view(row,'permission_required')
        now=time.time()
        try:
            with self.db:
                claimed=self.db.execute("""UPDATE typed_update_requests SET phase=?,claimed=?,updated=?
                           WHERE operation_id=? AND digest=? AND phase='pending' AND created>=?""",
                          ('running' if decision=='approve' else 'denied',now,now,operation_id,digest,now-_TIMEOUT)).rowcount
        except sqlite3.IntegrityError:
            return self.workflow._result(row[1],'uncertain',
                'Ya existe una actualización ejecutándose o pendiente de verificación. No se lanzó otra.')
        if not claimed or decision=='deny':
            return self.status(operation_id)
        original=_check(row[3])
        try:
            checked=self.backend.check()
            if checked.phase!='compatible' or self.workflow._plan(checked)!=digest:
                return self._transition(operation_id,'stale',('running',))
            self.backend.apply(original)
        except (OSError, RuntimeError, ValueError, subprocess.SubprocessError):
            return self._transition(operation_id,'uncertain',('running',))
        return self._transition(operation_id,'executed',('running',))

    def _transition(self,operation_id,phase,previous):
        marks=','.join('?' for _ in previous)
        with self.db:
            self.db.execute(f'UPDATE typed_update_requests SET phase=?,updated=? WHERE operation_id=? AND phase IN ({marks})',
                            (phase,time.time(),operation_id,*previous))
        return self.status(operation_id)

    def verify(self,operation_id):
        row=self._row(operation_id)
        if not row or row[4] not in _ACTIVE or not self.backend.execution_ready:
            return self._view(row)
        try:
            outcome=self.backend.verify(_check(row[3]))
        except (OSError,RuntimeError,ValueError,subprocess.SubprocessError):
            outcome=False
        if outcome:
            return self._transition(operation_id,'verified',('running','executed','uncertain'))
        if row[4] in ('executed','uncertain'):
            return self._transition(operation_id,'uncertain',('executed','uncertain'))
        return self.status(operation_id)

