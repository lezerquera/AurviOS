"""Durable session case controller over existing RouteSupervisor/Cases.
This API accepts an operator object from a trusted presenter; it does not accept
a caller-supplied approval flag or token over the command line.
"""
from aurvios_messages import _ as _aurvi_tr
import json,sqlite3,subprocess,time,os,hmac,secrets
from pathlib import Path
from capsule_route_case import RouteSupervisor
from capsule_procedure_supervisor import _check
from audio_mute_backend import MuteBackend,expected,selected
from audio_production_preflight import token
class SessionDecision:
    """Private in-process receipt; only the trusted dialog handler can call bind."""
    def __init__(self):self._bound=None
    def bind(self,op,digest,decision):
        proof=secrets.token_hex(32);self._bound=(op,digest,decision,proof);return proof
    def consume(self,op,digest,decision,proof):
        b,self._bound=self._bound,None
        return bool(b and b[:3]==(op,digest,decision) and isinstance(proof,str) and hmac.compare_digest(b[3],proof))
def connect_store(root):
    root=Path(root)
    root.mkdir(mode=0o700,parents=True,exist_ok=True)
    st=root.stat(follow_symlinks=False)
    if not root.is_dir() or st.st_uid!=os.getuid() or st.st_mode&0o077 or root.is_symlink():raise ValueError('unsafe audio store')
    p=root/'audio-cases.sqlite'
    fd=os.open(p,os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600);st=os.fstat(fd)
    if st.st_uid!=os.getuid() or st.st_mode&0o077:os.close(fd);raise ValueError('unsafe audio db')
    os.close(fd);db=sqlite3.connect(p,timeout=2)
    with db:
        db.execute("CREATE TABLE IF NOT EXISTS audio_intent(operation TEXT PRIMARY KEY,situation TEXT NOT NULL,selection TEXT NOT NULL,created REAL NOT NULL,feedback TEXT NOT NULL DEFAULT 'pending',parent TEXT)")
        if 'presentation_closed' not in [r[1] for r in db.execute('PRAGMA table_info(audio_intent)')]:db.execute('ALTER TABLE audio_intent ADD COLUMN presentation_closed INTEGER NOT NULL DEFAULT 0')
    return db
class SessionCases:
    def __init__(self,db,reader,actuator,operator=None):
        self.db=db;self.reader=reader;self.actuator=actuator;self.operator=operator
    def _record(self,op):
        return self.db.execute("SELECT t.digest,t.proposal,t.phase,i.situation,i.selection,i.feedback,i.parent FROM typed_update_requests t JOIN audio_intent i ON i.operation=t.operation_id WHERE t.operation_id=?",(op,)).fetchone()
    def _make(self,sel,restore=False,prior=None,op=None):
        b=MuteBackend(self.reader,self.actuator,sel,restore,prior);s=RouteSupervisor(self.db,b,self.operator)
        b.cases=s.cases;b.operation=op;return s,b
    def prepare(self,situation,selection,request_id,parent=None):
        if situation not in ('no-sound','wrong-output','app-sound') or not isinstance(selection,str) or len(selection)!=64:raise ValueError('invalid intent')
        # Explicitly do not silently redirect wrong-output to unmute.
        if situation=='wrong-output' and parent is None:return {'phase':'unavailable','answer':_aurvi_tr('Primero selecciona el dispositivo que quieres usar.')}
        prior=None
        if parent:
            row=self._record(parent)
            if not row or row[2]!='verified' or row[4]!=selection:return {'phase':'unavailable','answer':_aurvi_tr('No hay un cambio anterior comprobado que se pueda deshacer.')}
            prior=expected(_check(row[1]))
        sup,b=self._make(selection,bool(parent),prior)
        result=sup.propose(request_id);data=result['data']
        if data['phase']!='pending':return {**data,'answer':result['answer']}
        op=data['operation_id']
        existing=self.db.execute("SELECT situation,selection,parent FROM audio_intent WHERE operation=?",(op,)).fetchone()
        if existing and existing!=(situation,selection,parent):raise ValueError('different intent')
        with self.db:self.db.execute("INSERT OR IGNORE INTO audio_intent(operation,situation,selection,created,parent) VALUES(?,?,?,?,?)",(op,situation,selection,time.time(),parent))
        row=self._record(op)
        if not row:raise ValueError('missing intent')
        c=_check(row[1]);target=selected(json.loads(c.identity)['before'],selection)
        return dict(phase='pending',operation=op,digest=row[0],situation=situation,target=target['label'],
           change=_aurvi_tr('Restituir silencio') if parent else _aurvi_tr('Activar sonido'),scope=_aurvi_tr('Solo esta aplicación; no cambia la salida, el volumen ni las demás aplicaciones.'),can_execute=self.operator is not None)
    def decide(self,op,digest,decision,proof):
        row=self._record(op)
        if not row:return {'phase':'stale'}
        sup,b=self._make(row[4],bool(row[6]),expected(_check(self._record(row[6])[1])) if row[6] else None,op)
        r=sup.decide(op,digest,decision,proof)
        if r['data']['phase']=='executed':r=sup.verify(op)
        return self.status(op)
    def status(self,op):
        row=self._record(op)
        if not row:return {'phase':'not_found'}
        check=_check(row[1]);d=json.loads(check.identity)
        state='unknown';next_step=_aurvi_tr('Reproduce sonido en esa aplicación y vuelve a comprobar su salida y volumen.')
        target=_aurvi_tr('Aplicación');closed=bool(self.db.execute("SELECT presentation_closed FROM audio_intent WHERE operation=?",(op,)).fetchone()[0])
        try:
            target=selected(d['before'],row[4])['label']
            now=self.reader();state='expected' if now==expected(check) else 'before' if now==d['before'] else 'changed'
            if now['server']!=d['before']['server']:next_step=_aurvi_tr('Cambió el servidor de sonido. Inicia una nueva consulta; no reutilizaré el permiso.')
            else:
                a=next((x for x in now['streams'] if token(now,'stream',x)==row[4]),None)
                if a is None or a['corked']:next_step=_aurvi_tr('La aplicación dejó de reproducir o desapareció. Reproduce sonido y vuelve a comprobar.')
                else:
                    out=next((o for o in now['outputs'] if o['serial']==a['sink_serial']),None)
                    if out is None:next_step=_aurvi_tr('El dispositivo de salida ya no está disponible. Comprueba la conexión o elige otra salida.')
                    elif a['sink_serial']!=selected(d['before'],row[4])['sink_serial']:next_step=_aurvi_tr('Cambió la salida. Comprueba si ahora quieres escuchar por ')+out['label']+'.'
                    elif out['mute']:next_step=_aurvi_tr('La salida está silenciada. Abre el control de sonido y revisa su silencio; no he cambiado el volumen global.')
                    elif a['mute']:next_step=_aurvi_tr('La aplicación volvió a estar silenciada. No repetiré la orden anterior; puedes abrir una consulta nueva.')
                    else:next_step=_aurvi_tr('La aplicación ya no está silenciada. Comprueba que ')+out['label']+_aurvi_tr(' sea el dispositivo esperado y que su volumen físico esté activo.')
        except (ValueError,RuntimeError,OSError,subprocess.SubprocessError):pass
        answer={'denied':_aurvi_tr('Cancelaste la propuesta. No hice cambios.'),'stale':_aurvi_tr('El objetivo cambió antes de actuar. No hice cambios.'),'expired':_aurvi_tr('La propuesta venció. Vuelve a consultar.')}.get(row[2],
                  _aurvi_tr('Confirmaste que ya lo escuchas.') if row[5]=='yes' else
                  _aurvi_tr('Me indicaste que sigues sin escuchar.') if row[5]=='no' else
                  _aurvi_tr('La aplicación ')+target+_aurvi_tr(' vuelve a estar silenciada.') if row[2]=='verified' and row[6] else
                  _aurvi_tr('He activado el sonido de ')+target+'.' if row[2]=='verified' else
                  _aurvi_tr('El estado coincide, pero no hay recibo que acredite quién lo cambió. No repetiré la orden.') if row[2] in ('running','uncertain') and state=='expected' else
                  _aurvi_tr('El caso conserva su estado; puedes comprobarlo sin repetir la acción.'))
        return dict(phase=row[2],operation=op,situation=row[3],selection=row[4],feedback=row[5],parent=row[6],closed=closed,target=target,
                    observed=state,signal='unknown',audibility='confirmed_by_person' if row[5]=='yes' else 'not_confirmed',
                    can_restore=row[2]=='verified' and state=='expected' and row[6] is None,
                    answer=answer,next_step=next_step)
    def feedback(self,op,value):
        if value not in ('yes','no','closed','resume'):raise ValueError('invalid feedback')
        row=self._record(op)
        if not row:return {'phase':'not_found'}
        if value=='yes' and (row[2]!='verified' or self.status(op)['observed']!='expected'):return self.status(op)
        with self.db:
            if value in ('closed','resume'):
                self.db.execute("UPDATE audio_intent SET presentation_closed=? WHERE operation=?",(int(value=='closed'),op))
            elif row[2]=='verified':
                self.db.execute("UPDATE audio_intent SET feedback=?,presentation_closed=? WHERE operation=? AND feedback IN ('pending','no')",(value,int(value=='yes'),op))
        return self.status(op)
    def history(self):
        try: rows=self.db.execute("SELECT i.operation,i.situation,i.feedback,i.presentation_closed,t.phase,t.proposal,i.parent FROM audio_intent i JOIN typed_update_requests t ON t.operation_id=i.operation ORDER BY i.created DESC LIMIT 32").fetchall()
        except sqlite3.OperationalError:return []
        result=[]
        for op,situation,feedback,closed,phase,proposal,parent in rows:
            try:target=selected(json.loads(_check(proposal).identity)['before'],json.loads(_check(proposal).identity)['selection'])['label']
            except Exception:target=_aurvi_tr('Aplicación')
            result.append(dict(operation=op,situation=situation,feedback=feedback,closed=bool(closed),phase=phase,target=target,parent=parent))
        return result
