"""Typed Local frontend over the fixed native supervisor. No privileged mutation here."""
from aurvios_messages import _ as _aurvi_tr, ui_language
import hmac
import json
import os
from pathlib import Path
import secrets
import sqlite3
import stat
import subprocess
import sys
import time

from capsule_actions import ActionRequest,ActionResult,ActionStatus,_dispatch_local,register
from capsule_update_workflow import _REQUEST,_PLAN

sys.path.insert(0,'/usr/lib/capsule/update')
import service_procedure as core

ACTION='system.local.repair'
FIXED='system.service.catalog-repair'
STATE=Path.home()/'.local/state/capsule-agent'
ROOT_HELPER='/usr/lib/capsule/update/service-recovery'
REASONS={
 'trace_incomplete':_aurvi_tr('Encontré el fallo, pero no tengo la identidad completa y el expediente comprobado de las dos unidades. Puedes comprobar el estado actual sin repetir la actualización.'),
 'trace_no_link':_aurvi_tr('Encontré el fallo. Aún no puedo relacionarlo con una actualización. Puedes revisar qué está afectando ahora.'),
 'trace_ambiguous':_aurvi_tr('Hay más de un expediente posible. No voy a elegir uno por proximidad; vuelve a comprobar el estado actual.'),
 'trace_stale':_aurvi_tr('Cambió la observación o el expediente mientras lo consultaba. Vuelve a comprobar el estado actual.'),
 'trace_conflict':_aurvi_tr('Los registros protegidos no coinciden. Conserva el diagnóstico; no haré ningún cambio.'),
 'trace_unverified':_aurvi_tr('No hay una transacción nativa verificada que acredite este fallo. Puedes revisar sus detalles sin intervención.'),
 'ready':_aurvi_tr('La actualización terminó y este par sigue fallando. Coinciden la última transacción comprobada y el fallo de ejecución del trabajador.'),
 'missing_evidence':_aurvi_tr('No encontré un episodio de actualización comprobado para estas unidades. No voy a reiniciarlas por tanteo.'),
 'evidence_expired':_aurvi_tr('La evidencia de la actualización ya no es vigente. Conserva el diagnóstico; no corresponde una recuperación automática.'),
 'transaction_active':_aurvi_tr('Hay una transacción de paquetes en curso. No interfiero con Pacman; vuelve a comprobar después de que termine.'),
 'prior_health_unconfirmed':_aurvi_tr('No se pudo acreditar el estado sano anterior a la actualización.'),
 'unit_definition_changed':_aurvi_tr('No pude acreditar las definiciones originales de las unidades; no modificaré una personalización desconocida.'),
 'failure_changed':_aurvi_tr('Cambió el estado de las unidades o la evidencia del episodio. Vuelve a comprobar antes de decidir.'),
 'missing_correlation':_aurvi_tr('Falta la coincidencia entre el error concreto y la transacción comprobada.'),
 'policy_unknown_or_changed':_aurvi_tr('La habilitación o configuración de estas unidades no coincide con su estado anterior. No las habilitaré ni modificaré su política.'),
 'package_integrity':_aurvi_tr('Los archivos o las versiones del paquete no coinciden con los esperados. No iniciaré el servicio con integridad incierta.'),
 'conflicting_job':_aurvi_tr('No puedo confirmar que no haya otra operación actuando sobre estas unidades.'),
 'active_passive_only':_aurvi_tr('Las unidades figuran activas. No hice cambios ni abrí el socket; una consulta de la función actual no está comprobada.'),
 'verification_recorded':_aurvi_tr('La intervención quedó registrada con dos observaciones directas y estables. Las unidades siguen activas en la lectura actual.'),
 'failure_recurred':_aurvi_tr('Se había registrado recuperación, pero el estado actual ya no coincide. No repetiré el intento.'),
 'attempt_recorded_no_receipt':_aurvi_tr('Hay un intento registrado sin comprobante final. No repetiré una acción de resultado incierto.'),
 'attempt_recorded_not_verified':_aurvi_tr('El intento previo no comprobó la recuperación. Puedes revisar los detalles; no repetiré la acción.'),
 'attempt_in_progress':_aurvi_tr('El intento ya quedó registrado y puede estar en curso. Vuelve a comprobar sin repetir.'),
 'session_unavailable':_aurvi_tr('No pude acreditar la sesión gráfica local o el usuario actual.'),
 'plan_expired':_aurvi_tr('El plan caducó antes de la intervención. No se ejecutó; vuelve a comprobar.'),
 'plan_stale':_aurvi_tr('El plan ya no coincide con la evidencia actual. No se ejecutó.'),
 'plan_denied':_aurvi_tr('No autorizaste el intento. No se ejecutó.'),
 'permission_denied':_aurvi_tr('No se concedieron los permisos necesarios. No se ejecutó.'),
 'native_uncertain':_aurvi_tr('No puedo confirmar el resultado del ejecutor; no volveré a enviarlo.'),
}
STEPS={'assess':set(),'prepare':set(),'decide':{'plan_id','decision'},'verify':{'plan_id'}}
PHASES={'available','prepared','no_changes','unavailable','stale','expired','denied',
        'permission_required','running','uncertain','verified','persisting'}

def payload_valid(payload):
    if type(payload) is not dict or payload.get('family')!='service':return False
    target=payload.get('target');step=payload.get('step')
    if not isinstance(target,str) or target not in core.PROFILE_MAP:return False
    if not isinstance(step,str) or step not in STEPS or set(payload)-{'observation'}!={'family','step','target'}|STEPS[step]:return False
    obs=payload.get('observation')
    if obs is not None and not (type(obs) is dict and set(obs)=={'scope','unit','invocation'}
            and obs['scope']=='system' and obs['unit'] in core.PROFILE_MAP[target].units()
            and core.ishex(obs['invocation'],32) and obs['invocation']!='0'*32):return False
    if step in ('prepare','decide') and obs is None:return False
    if step in ('decide','verify') and not (isinstance(payload.get('plan_id'),str) and _PLAN.fullmatch(payload['plan_id'])):return False
    if step=='decide' and payload.get('decision') not in ('approve','deny'):return False
    return True

def view(profile,rid,phase,reason,record=None,plan=None):
    label=core.LABELS[profile.key]
    scope=(core.SCOPES[profile.key] if ui_language() == 'es' else
           {'userdb':'Direct local account lookup through the Varlink multiplexer',
            'nsresource':'Negative range registry lookup; no namespaces are allocated'}[profile.key])
    answer=REASONS.get(reason,_aurvi_tr('No pude comprobar todas las condiciones. No hice cambios.'))
    if phase=='prepared':
        answer=_aurvi_tr('Intentar recuperar ')+label+_aurvi_tr(' exclusivamente: restablecer el límite de arranque de este par fallido e iniciar su socket y servicio. Después comprobaré dos veces su consulta directa, con al menos dos segundos entre ambas. No se repetirán actualizaciones.')
    if phase=='verified':
        answer+=' '+scope+'.'
    if phase in ('unavailable','persisting','uncertain') and reason in ('missing_evidence','missing_correlation','prior_health_unconfirmed','package_integrity','policy_unknown_or_changed','attempt_recorded_not_verified','attempt_recorded_no_receipt'):
        answer+=_aurvi_tr(' Puedes volver a comprobar el estado o abrir los detalles de diagnóstico. No modificaré paquetes, políticas ni otras unidades.')
    proof=[]
    if record:
        proof.append(_aurvi_tr('Episodio acotado a la actualización comprobada de systemd ')+record['version']+'.')
        if record.get('correlated'):proof.append(_aurvi_tr('Error de ejecución del trabajador en la ventana de la transacción ALPM.'))
        if record.get('observations'):
            for i,o in enumerate(record['observations'],1):
                if ui_language()=='es':
                    proof.append('Observación '+str(i)+': unidades '+('activas' if o['state'] else 'no confirmadas')+
                                 ', consulta '+('comprobada' if o['query'] else 'no confirmada')+
                                 ', diario '+('sin nuevos errores' if o['journal'] else 'no confirmado')+'.')
                else:
                    proof.append('Observation '+str(i)+': units '+('active' if o['state'] else 'unconfirmed')+
                                 ', query '+('verified' if o['query'] else 'unconfirmed')+
                                 ', journal '+('no new errors' if o['journal'] else 'unconfirmed')+'.')
    if phase in ('available','prepared'):
        proof.extend([_aurvi_tr('Solo las unidades ')+', '.join(profile.units())+'.',
                      _aurvi_tr('La consulta puede activar el servicio; queda dentro de la autorización.')])
    data=dict(family='service',target=profile.key,target_label=label,phase=phase,
              episode=(record or {}).get('episode',''),episode_revision=(record or {}).get('revision',''),
              plan_id=((record or {}).get('attempt') or {}).get('id') or (plan or {}).get('plan_id',''),
              operation_source=((record or {}).get('attempt') or {}).get('source',''),expires_at=(plan or {}).get('expires_at'),
              effect_verified=phase=='verified',can_execute=phase=='prepared',can_prepare=phase=='available',
              can_restore=False,is_restore=False,scope='system-catalog',function_scope=scope,
              changes=[[label,_aurvi_tr('par de unidades fallido'),_aurvi_tr('un único intento acotado y comprobación directa')]] if phase=='prepared' else [],
              reason=reason,evidence=proof,risk=_aurvi_tr('La consulta e inicio pueden activar estas unidades; no se cambian archivos ni políticas.'),
              reversibility=_aurvi_tr('No se ofrece restitución de una avería; una nueva intervención requiere una decisión propia.'))
    status={'unavailable':'NOT_AVAILABLE','permission_required':'PERMISSION_REQUIRED','stale':'NOT_AVAILABLE',
            'expired':'NOT_AVAILABLE','uncertain':'UNCERTAIN','running':'UNCERTAIN','persisting':'UNCERTAIN'}.get(phase,'SUCCESS')
    return dict(ok=status=='SUCCESS',status=status,action=ACTION,request_id=rid,answer=answer,data=data)

class Plans:
    """User-owned decision journal; root never trusts this database."""
    def __init__(self,db,clock=core.now_ns):
        self.db=db
        with db:
            db.execute("""CREATE TABLE IF NOT EXISTS service_plans (
               plan_id TEXT PRIMARY KEY,target TEXT NOT NULL,episode TEXT NOT NULL,
               revision TEXT NOT NULL,phase TEXT NOT NULL,body TEXT NOT NULL,created_ns INTEGER NOT NULL
            )""")
            db.execute("""CREATE UNIQUE INDEX IF NOT EXISTS service_one_prepared
                          ON service_plans(target,episode,revision) WHERE phase IN ('prepared','running','uncertain')""")
        # Bound user-side history; authoritative root attempts survive this
        # cache. Never remove unresolved plans within their evidence lifetime.
        with db:
            db.execute("DELETE FROM service_plans WHERE created_ns<?",(clock()-core.MAX_AGE_NS,))
            db.execute("DELETE FROM service_plans WHERE plan_id IN (SELECT plan_id FROM service_plans WHERE phase NOT IN ('prepared','running','uncertain') ORDER BY created_ns DESC LIMIT -1 OFFSET 32)")
    def row(self,plan_id):
        row=self.db.execute("SELECT phase,body FROM service_plans WHERE plan_id=?",(plan_id,)).fetchone()
        if not row:return None
        try:
            if len(row[1])>8192:return None
            p=json.loads(row[1])
            if not core.validate_plan_shape(p) or not hmac.compare_digest(p['plan_id'],plan_id):return None
            return row[0],p
        except (ValueError,TypeError):return None
    def latest(self,profile,record):
        if not record:return None
        r=self.db.execute("""SELECT plan_id FROM service_plans WHERE target=? AND episode=? AND revision=?
                         ORDER BY created_ns DESC LIMIT 1""",
                         (profile.key,record['episode'],record['revision'])).fetchone()
        return self.row(r[0]) if r else None
    def set(self,plan_id,phase,previous):
        marks=','.join('?' for _ in previous)
        with self.db:
            return self.db.execute(f'UPDATE service_plans SET phase=? WHERE plan_id=? AND phase IN ({marks})',
                                   (phase,plan_id,*previous)).rowcount==1
    def save(self,plan):
        try:
            with self.db:
                self.db.execute("INSERT INTO service_plans VALUES(?,?,?,?,?,?,?)",
                   (plan['plan_id'],plan['target'],plan['episode'],plan['revision'],'prepared',
                    core.canonical(plan).decode(),plan['issued_ns']))
            return self.row(plan['plan_id'])
        except sqlite3.IntegrityError:return None

def launch_root(plan):
    """The native Polkit path is fixed; send only the closed typed plan.

    A lost/late reply never causes a second execution. Detached root helper
    keeps ownership if HUD closes, and durable root ledger is authoritative.
    """
    p=subprocess.Popen(('/usr/bin/pkexec','--disable-internal-agent',ROOT_HELPER,plan['target']),
                       stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,start_new_session=True)
    try:
        out,_=p.communicate(core.canonical(plan),timeout=60)
    except subprocess.TimeoutExpired:
        # Do NOT kill: the authorized operation may already have started.
        for f in (p.stdin,p.stdout):
            try:
                if f:f.close()
            except OSError:pass
        return 'uncertain'
    if p.returncode in (126,127):return 'permission_required'
    if p.returncode!=0 or len(out)>1024:return 'uncertain'
    try:
        result=json.loads(out)
        status=result.get('status') if type(result) is dict and set(result)=={'status'} else None
        return status if status in PHASES else 'uncertain'
    except (ValueError,AttributeError):return 'uncertain'

class ServiceSupervisor:
    """Typed supervisor; same propose/decide/reconcile pattern as Agent updates."""
    def __init__(self,plans,store=core.Store(),ctx=core.context,assessor=core.assess,clock=core.now_ns,launcher=launch_root):
        self.plans=plans;self.store=store;self.ctx=ctx;self.assessor=assessor;self.clock=clock;self.launcher=launcher
    def run(self,payload,rid):
        profile=core.PROFILE_MAP[payload['target']]
        step=payload['step']
        try:ctx=self.ctx()
        except (OSError,ValueError,TypeError,RuntimeError,subprocess.SubprocessError):
            return view(profile,rid,'unavailable','session_unavailable')
        if not core.valid_context(ctx) or ctx['uid']!=os.getuid():
            return view(profile,rid,'unavailable','session_unavailable')
        phase,reason,record,current=self.assessor(profile,self.store,ctx)
        observation=payload.get('observation')
        # The UI's observation only restricts what may be shown or proposed.
        # It cannot create a trace or authorize a plan. A result tied to a
        # different invocation of the same pair is not the selected case.
        if observation is not None and record is not None:
            field='service_inv' if observation['unit']==profile.units()[0] else 'socket_inv'
            if (record.get('trace') or {}).get(field)!=observation['invocation']:
                return view(profile,rid,'stale','trace_stale')
        latest=self.plans.latest(profile,record)
        if latest:
            local_phase,previous=latest
            if local_phase=='prepared' and self.clock()>=previous['expires_ns']:
                self.plans.set(previous['plan_id'],'expired',('prepared',));local_phase='expired'
            # Preserve in-flight or uncertain user decision even when root record
            # has not yet been claimed. No automatic retry.
            if local_phase in ('running','uncertain') and not (record or {}).get('attempt'):
                return view(profile,rid,'uncertain','native_uncertain',record,previous)
        if step=='assess':
            if phase=='available' and latest and local_phase=='prepared':
                if self.same(previous,ctx,record,current):
                    return view(profile,rid,'prepared','ready',record,previous)
                self.plans.set(previous['plan_id'],'stale',('prepared',))
            return view(profile,rid,phase,reason,record,previous if latest else None)
        if step=='prepare':
            if phase!='available':return view(profile,rid,phase,reason,record,previous if latest else None)
            if latest and local_phase=='prepared':
                if self.same(previous,ctx,record,current):return view(profile,rid,'prepared','ready',record,previous)
                self.plans.set(previous['plan_id'],'stale',('prepared',))
            plan=core.plan_for(profile,record,ctx,current,self.clock)
            saved=self.plans.save(plan)
            if saved is None:return view(profile,rid,'uncertain','native_uncertain',record)
            return view(profile,rid,'prepared','ready',record,plan)
        row=self.plans.row(payload['plan_id'])
        if not row:
            if step=='verify' and record and ((record.get('attempt') or {}).get('id')==payload['plan_id']):
                return view(profile,rid,phase,reason,record)
            return view(profile,rid,'stale','plan_stale',record)
        saved,plan=row
        if plan['target']!=profile.key:return view(profile,rid,'stale','plan_stale',record)
        if not record or plan['episode']!=record['episode'] or plan['revision']!=record['revision']:
            return view(profile,rid,'stale','plan_stale',record,plan)
        if step=='verify':
            if (record or {}).get('attempt'):
                return view(profile,rid,phase,reason,record,plan)
            if saved in ('running','uncertain'):return view(profile,rid,'uncertain','native_uncertain',record,plan)
            if saved=='denied':return view(profile,rid,'denied','plan_denied',record,plan)
            if self.clock()>=plan['expires_ns']:return view(profile,rid,'expired','plan_expired',record,plan)
            return view(profile,rid,phase,reason,record,plan)
        if payload['decision']=='deny':
            if self.plans.set(plan['plan_id'],'denied',('prepared',)):
                return view(profile,rid,'denied','plan_denied',record,plan)
            return view(profile,rid,phase,reason,record,plan)
        if saved!='prepared' or phase!='available':
            return view(profile,rid,phase if phase!='available' else 'stale',reason,record,plan)
        if self.clock()>=plan['expires_ns']:
            self.plans.set(plan['plan_id'],'expired',('prepared',))
            return view(profile,rid,'expired','plan_expired',record,plan)
        if not self.same(plan,ctx,record,current):
            self.plans.set(plan['plan_id'],'stale',('prepared',))
            return view(profile,rid,'stale','plan_stale',record,plan)
        # Persistent CAS before requesting Polkit, even if a second HUD races.
        if not self.plans.set(plan['plan_id'],'running',('prepared',)):
            return view(profile,rid,'uncertain','native_uncertain',record,plan)
        try:reply=self.launcher(plan)
        except (OSError,RuntimeError,ValueError,subprocess.SubprocessError):reply='uncertain'
        phase,reason,record,current=self.assessor(profile,self.store,ctx)
        if record and record.get('attempt'):
            self.plans.set(plan['plan_id'],'settled',('running',))
            return view(profile,rid,phase,reason,record,plan)
        if reply in ('stale','expired','permission_required','unavailable') and record:
            end='denied' if reply=='permission_required' else reply
            self.plans.set(plan['plan_id'],end,('running',))
            return view(profile,rid,reply,'permission_denied' if reply=='permission_required' else
                        'plan_expired' if reply=='expired' else 'plan_stale',record,plan)
        self.plans.set(plan['plan_id'],'uncertain',('running',))
        return view(profile,rid,'uncertain','native_uncertain',record,plan)
    @staticmethod
    def same(plan,ctx,record,current):
        return (record and all(plan[k]==ctx[k] for k in ('uid','sid','boot'))
                and plan['episode']==record['episode'] and plan['revision']==record['revision']
                and plan['version']==record['version']
                and plan['evidence']==core.digest(dict(revision=record['revision'],state=current)))

def open_db():
    STATE.mkdir(parents=True,exist_ok=True,mode=0o700)
    st=STATE.stat(follow_symlinks=False)
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o022:
        raise PermissionError('untrusted local state')
    path=STATE/'service-repairs.sqlite3'
    fd=os.open(path,os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600)
    try:
        st=os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:
            raise PermissionError('untrusted local plans')
    finally:os.close(fd)
    return sqlite3.connect(path,timeout=2)

def action_validator(payload):
    if not payload_valid(payload):raise ValueError('invalid service recovery request')

def action_handler(request):
    if request.origin!='local':
        return ActionResult(ActionStatus.PERMISSION_REQUIRED,request.action,request.request_id)
    with open_db() as db:
        result=ServiceSupervisor(Plans(db)).run(request.parameters,request.request_id)
    status={'SUCCESS':ActionStatus.SUCCESS,'NOT_AVAILABLE':ActionStatus.NOT_AVAILABLE,
            'PERMISSION_REQUIRED':ActionStatus.PERMISSION_REQUIRED,'UNCERTAIN':ActionStatus.NOT_AVAILABLE}[result['status']]
    return ActionResult(status,request.action,request.request_id,data=result['data'],answer=result['answer'])

register(FIXED,action_handler,action_validator)

def handle(payload,rid,*,origin):
    if not payload_valid(payload) or origin!='local' or not isinstance(rid,str) or not _REQUEST.fullmatch(rid):
        return dict(ok=False,status='FAILED',action=ACTION,request_id=rid,
                    answer=_aurvi_tr('La petición no corresponde a un objetivo registrado.'),data={'family':'service','phase':'unavailable','can_execute':False})
    try:
        result=_dispatch_local(ActionRequest(FIXED,payload,rid,'local',time.monotonic()+70))
        data=result.data
        phase=data.get('phase')
        status='UNCERTAIN' if phase in ('uncertain','running','persisting') else result.status.value
        return dict(ok=status=='SUCCESS',status=status,action=ACTION,request_id=rid,answer=result.answer,data=data)
    except (OSError,ValueError,sqlite3.Error,RuntimeError):
        return view(core.PROFILE_MAP[payload['target']],rid,'uncertain','native_uncertain')
