"""Two-route laboratory procedure. No physical audio executor or daemon.

Read only until the human selects a stream and an output, a typed plan is
prepared, and one local decision is consumed by the existing Supervisor.
All samples are transient from the strictly virtual QA monitor stream.
"""
from aurvios_messages import _ as _aurvi_tr
import hashlib,hmac,json,os,re,secrets,socket,sqlite3,stat,struct,subprocess,time
from pathlib import Path
from capsule_actions import ActionRequest,ActionResult,ActionStatus,_dispatch_local,register
from capsule_update_workflow import Check,_PLAN,_REQUEST
from capsule_procedure_supervisor import _check
from capsule_route_case import RouteSupervisor as Supervisor, Cases, provider_state, summary, preview, review, send, receive
import capsule_session_repair as private
from capsule_audio_lifecycle import Episode
from dataclasses import asdict

FAMILY='audio-route'
ACTION='system.local.repair'
FIXED='session.lab.audio-route'
NAMES={'capsule_lab_route_a':'Salida A (virtual)','capsule_lab_route_b':'Salida B (virtual)'}
STEPS={'assess':set(),'prepare':{'stream','destination'},'decide':{'plan_id','decision','deadline_ms'},
       'history':set(),'history-select':{'plan_id'},'verify':{'plan_id'},'restore':{'plan_id'},'feedback':{'plan_id','answer'},
       'close':{'plan_id'},'ia-preview':{'plan_id'},'ia-edit':{'plan_id','preview_id','content'},'ia-send':{'plan_id','preview_id','content'},'ia-cancel':{'plan_id','preview_id'},'ia-receive':{'plan_id','preview_id'}}
HEX=re.compile(r'[a-f0-9]{64}\Z')
def digest(value):
    return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':'),ensure_ascii=True,allow_nan=False).encode()).hexdigest()
def index(value):
    if type(value) is not int or not 0<=value<=2**31:raise ValueError('invalid node')
    return value
def serial(row):
    s=str(row.get('properties',{}).get('object.serial',''))
    if not s.isdecimal() or len(s)>20:raise ValueError('missing serial')
    return s
def volume(row):
    m=row.get('volume')
    if type(m) is not dict or not 1<=len(m)<=16:raise ValueError('volume unknown')
    values={k:v.get('value') for k,v in m.items()}
    if any(type(n) is not int or n<0 or n>2**31 for n in values.values()):raise ValueError('volume unknown')
    return values
def boolean(row,key):
    v=row.get(key)
    if type(v) is not bool:raise ValueError('unknown '+key)
    return v
def bounded_name(row):
    v=row.get('properties',{}).get('application.name')
    if not isinstance(v,str) or not v.strip():return 'Aplicación sin nombre'
    return ''.join(c if c.isprintable() else ' ' for c in v).strip()[:80]
def env():
    return dict(PATH='/usr/bin',LC_ALL='C',HOME=str(private._RUNTIME),XDG_RUNTIME_DIR=str(private._RUNTIME),PULSE_SERVER='unix:'+str(private._SOCKET))
def pulse(deadline,*args):
    private._audio_endpoint()
    left=deadline-time.monotonic()
    if left<=0:raise TimeoutError('audio read budget')
    p=subprocess.run(['/usr/bin/pactl',*args],stdin=subprocess.DEVNULL,capture_output=True,text=True,env=env(),timeout=min(2,left),check=True)
    if len(p.stdout)>262144:raise ValueError('unbounded audio list')
    return p.stdout.strip()
def session_token():
    private._namespace_guard()
    f=private._RUNTIME/'route-session-id'
    try:
        fd=os.open(f,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
        with os.fdopen(fd,'w') as stream:stream.write(secrets.token_hex(32))
    except FileExistsError:pass
    st=f.stat(follow_symlinks=False)
    if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:raise RuntimeError('invalid session identity')
    token=f.read_text()
    if not HEX.fullmatch(token):raise RuntimeError('missing session identity')
    return token
def endpoint_identity():
    raw=private._audio_endpoint()
    # A fresh private runtime gives a new, unguessable session even if inode or serial is reused.
    with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as peer:
        peer.settimeout(.5)
        peer.connect(str(private._SOCKET))
        pid,uid,gid=struct.unpack('3i',peer.getsockopt(socket.SOL_SOCKET,socket.SO_PEERCRED,12))
    if pid<=0 or uid!=os.getuid():raise RuntimeError('unexpected server peer')
    start=Path('/proc',str(pid),'stat').read_text().rsplit(')',1)[1].split()[19]
    if private._audio_endpoint()!=raw:raise RuntimeError('server changed')
    return (Path('/proc/sys/kernel/random/boot_id').read_text().strip(),session_token(),raw,pid,start)
def _read(deadline,endpoint):
    sinks=json.loads(pulse(deadline,'-f','json','list','sinks'))
    if type(sinks) is not list or len(sinks)!=2 or {s.get('name') for s in sinks}!=set(NAMES):raise RuntimeError('two virtual outputs required')
    outputs={}
    for s in sinks:
        props=s.get('properties',{})
        if props.get('factory.name')!='support.null-audio-sink' or s.get('driver')!='PipeWire' or s.get('ports')!=[] or s.get('active_port') not in (None,''):
            raise RuntimeError('non-virtual route')
        key=index(s['index']);outputs[key]=dict(index=key,serial=serial(s),name=s['name'],mute=boolean(s,'mute'),volume=volume(s),
                                               sample=s.get('sample_specification'),channel_map=s.get('channel_map'))
    if len(outputs)!=2:raise RuntimeError('ambiguous sink')
    default=pulse(deadline,'get-default-sink')
    if default not in NAMES:raise ValueError('unknown global default')
    rows=json.loads(pulse(deadline,'-f','json','list','sink-inputs'))
    if type(rows) is not list or len(rows)>16:raise ValueError('unbounded stream list')
    streams=[]
    for r in rows:
        sink=index(r['sink'])
        if sink not in outputs:raise RuntimeError('stream outside virtual outputs')
        i=index(r['index']);s=serial(r)
        streams.append(dict(index=i,serial=s,label=bounded_name(r),sink=outputs[sink]['name'],
                            mute=boolean(r,'mute'),volume=volume(r),corked=boolean(r,'corked'),
                            sample=r.get('sample_specification'),channel_map=r.get('channel_map')))
    if len({(r['index'],r['serial']) for r in streams})!=len(streams):raise RuntimeError('ambiguous stream')
    if endpoint_identity()!=endpoint:raise RuntimeError('endpoint changed')
    return dict(endpoint=endpoint,default=default,outputs=sorted(outputs.values(),key=lambda x:x['name']),streams=sorted(streams,key=lambda x:x['index']))
def snapshot():
    endpoint=endpoint_identity()
    deadline=time.monotonic()+2.5
    first=_read(deadline,endpoint);second=_read(deadline,endpoint)
    if first!=second:raise RuntimeError('audio route changed')
    # same boot, private user/net namespace and socket identity; no global session modification
    return json.loads(json.dumps(first,sort_keys=True))
def key(snap,kind,row):return digest([snap['endpoint'],kind,row['index'],row['serial']])
def choices(snap):
    return dict(streams=[dict(token=key(snap,'stream',r),label=r['label']+' · '+NAMES[r['sink']],route=NAMES[r['sink']],playing=not r['corked']) for r in snap['streams']],
                outputs=[dict(token=key(snap,'output',r),label=NAMES[r['name']]+(' · predeterminada' if r['name']==snap['default'] else '')) for r in snap['outputs']])
def selected(snap,stream,destination):
    streams=[r for r in snap['streams'] if key(snap,'stream',r)==stream]
    outputs=[r for r in snap['outputs'] if key(snap,'output',r)==destination]
    if len(streams)!=1 or len(outputs)!=1:raise RuntimeError('selection changed')
    return streams[0],outputs[0]
class Backend:
    execution_ready=True
    def __init__(self,stream,dest,deadline=None,expected=None):
        self.stream=stream;self.dest=dest;self.pcm=None;self.deadline=deadline;self.expected=expected;self.no_mutation_proven=False;self.cases=None;self.operation=None
    def live(self):
        return self.deadline is None or time.monotonic()<self.deadline
    def check(self):
        try:
            snap=snapshot();stream,dest=selected(snap,self.stream,self.dest)
            if not self.live() or self.expected is not None and snap!=self.expected:return Check("unavailable")
            if stream['corked'] or stream['mute'] or dest['mute']:return Check('unavailable')
            ident=json.dumps(dict(snapshot=snap,stream=self.stream,destination=self.dest),sort_keys=True,separators=(',',':'))
            if stream['sink']==dest['name']:return Check('no_changes',identity=ident)
            return Check('compatible',((stream['label'],NAMES[stream['sink']],NAMES[dest['name']]),),
                         baseline=(('predeterminada',NAMES[snap['default']]),),identity=ident)
        except (OSError,ValueError,RuntimeError,subprocess.SubprocessError):return Check('unavailable')
    def apply(self,exact):
        if self.check()!=exact:
            self.no_mutation_proven=True
            raise RuntimeError('target changed')
        def mutate(request):
            if self.check()!=exact:
                self.no_mutation_proven=True
                return ActionResult(ActionStatus.PERMISSION_REQUIRED,request.action,request.request_id)
            data=json.loads(exact.identity);stream,dest=selected(data['snapshot'],self.stream,self.dest)
            # No names or indices from the client: only the revalidated private rows.
            if not self.live():
                self.no_mutation_proven=True
                raise RuntimeError('decision expired before mutation')
            if self.cases is None or self.operation is None:raise RuntimeError('missing case')
            self.cases.issue(self.operation,data)
            pulse(time.monotonic()+2,'move-sink-input',str(stream['index']),str(dest['index']))
            self.cases.acknowledge(self.operation)
            return ActionResult(ActionStatus.SUCCESS,request.action,request.request_id)
        register(FIXED,mutate,lambda args:None if args=={} else (_ for _ in ()).throw(ValueError('not fixed')))
        result=_dispatch_local(ActionRequest(FIXED,{},'fixed-private-route','local'))
        if result.status!=ActionStatus.SUCCESS:raise RuntimeError('route action unconfirmed')
        self.cases.finish(self.operation)
    def verify(self,exact):
        data=json.loads(exact.identity);before=data['snapshot'];stream,dest=selected(before,self.stream,self.dest)
        expected=json.loads(json.dumps(before))
        next(r for r in expected['streams'] if key(expected,'stream',r)==self.stream)['sink']=dest['name']
        current=snapshot()
        if self.cases and self.operation:
            found=next((x['sink'] for x in current['streams'] if key(current,'stream',x)==self.stream),None)
            self.cases.observe(self.operation,current,found)
        if current!=expected:return False
        # Only explicitly synthetic sandbox clients; no physical/private user content.
        if not stream['label'].startswith('QA-App-'):return False
        raw=subprocess.run(['/usr/bin/timeout','--signal=INT','--kill-after=0.2','0.65','/usr/bin/parec','--raw','--device='+dest['name']+'.monitor',
                    '--monitor-stream='+str(stream['index']),'--format=s16le','--rate=48000','--channels=2','--latency-msec=30'],
                   stdin=subprocess.DEVNULL,capture_output=True,timeout=1.5,env=env())
        pcm=raw.stdout
        if raw.returncode not in (0,124) or len(pcm)%4 or not 12000<=len(pcm)<=192000:return False
        peak=max(abs(v[0]) for v in struct.iter_unpack('<h',pcm))
        self.pcm={'samples':len(pcm)//4,'peak':peak}
        return peak>100 and snapshot()==expected

def database_dir():
    private._namespace_guard()
    # HOME in the existing isolated executor is /home/lab. A QA-only persistent mount
    # may preserve the directory; no path comes from a GUI request.
    home=Path('/home/lab')
    for part in (home,home/'.local',home/'.local/state',home/'.local/state/aurvi-route'):
        if part!=home:part.mkdir(mode=0o700,exist_ok=True)
        st=part.stat(follow_symlinks=False)
        if not stat.S_ISDIR(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o022:raise RuntimeError('invalid history directory')
    return part
def database_path():
    return database_dir()/(session_token()+'.sqlite')
def history_rows():
    current=database_path()
    all_rows=[]
    for path in sorted(current.parent.glob('*.sqlite'),key=lambda p:p.stat().st_mtime,reverse=True)[:32]:
        st=path.stat(follow_symlinks=False)
        if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:continue
        try:
            with sqlite3.connect(path.as_uri()+'?mode=ro',uri=True,timeout=0.5) as history:
                rows=history.execute("SELECT operation_id,digest,proposal,phase,updated FROM typed_update_requests WHERE claimed IS NOT NULL ORDER BY updated DESC LIMIT 64").fetchall()
                for op,stored,proposal,phase,updated in rows:
                    try:closed=history.execute("SELECT closed_wall,effect_at_close FROM route_case_close WHERE operation=?",(op,)).fetchone()
                    except sqlite3.OperationalError:closed=None
                    feedback=history.execute("SELECT answer FROM route_feedback WHERE operation=?",(op,)).fetchone()
                    prior=_check(proposal)
                    details=[dict(name=n,**{'from':a,'to':b}) for n,a,b in prior.changes]
                    label={'verified':_aurvi_tr('Señal medida anteriormente; no es el estado actual.'), 'denied':_aurvi_tr('Cambio rechazado; no ejecutado.'), 'stale':_aurvi_tr('Cambió la situación; no se ejecutó.')}.get(phase,_aurvi_tr('Intervención guardada; efecto pendiente de comprobación.'))
                    if feedback and feedback[0]=='unresolved':label=_aurvi_tr('La persona indicó que sigue sin oír; reparación no confirmada.')
                    if closed:label=_aurvi_tr('Cerrado · resultado sin confirmar') if closed[1] in ('running','executed','uncertain','closed_uncertain') or feedback and feedback[0]=='unresolved' else _aurvi_tr('Cerrado · consulta archivada')
                    all_rows.append(dict(plan_id=private._public_plan(op,stored),changes=details,answer=label,updated=closed[0] if closed else updated,closed=bool(closed),previous_session=path!=current,can_recheck=not closed and path==current and phase in ('running','executed','uncertain','verified')))
        except sqlite3.Error:continue
    return sorted(all_rows,key=lambda r:r['updated'],reverse=True)[:64]
def prior_conflict(snap):
    now=database_path()
    for old in now.parent.glob('*.sqlite'):
        if old==now:continue
        st=old.stat(follow_symlinks=False)
        if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:return True
        try:
            with sqlite3.connect(old.as_uri()+'?mode=ro',uri=True,timeout=.5) as prior:
                for raw, in prior.execute("SELECT proposal FROM typed_update_requests WHERE phase IN ('running','executed','uncertain')"):
                    endpoint=json.loads(_check(raw).identity)['snapshot']['endpoint']
                    current=snap['endpoint']
                    # Socket peer identity/namespace for two isolated virtual servers.
                    if len(endpoint)!=5 or len(current)!=5:return True
                    if endpoint[2]==current[2] and endpoint[3:]==current[3:] and endpoint[0]==current[0]:return True
        except (OSError,ValueError,KeyError,sqlite3.Error):return True
    return False
def response(rid,phase,answer,**values):
    return dict(request_id=rid,action=ACTION,ok=phase not in ('unavailable','stale','uncertain','invalid'),status='SUCCESS' if phase not in ('unavailable','stale','uncertain','invalid') else 'NOT_AVAILABLE',
                answer=answer,data=dict(family=FAMILY,scope='disposable-session',phase=phase,can_prepare=False,can_execute=False,can_restore=False,effect_verified=False,**values))
def handle(payload,rid,origin):
    if origin!='local' or type(payload) is not dict or not isinstance(rid,str) or not _REQUEST.fullmatch(rid):return response('', 'invalid',_aurvi_tr('Petición no válida.'))
    step=payload.get('step')
    # Intent-bearing ordinary observation has no execution authority.
    if step=='assess' and 'situation' in payload:
        from audio_assist import inspect,SITUATIONS
        if (payload.get('family')!=FAMILY or not {'family','step','situation'}<=set(payload)
                or set(payload)-{'family','step','situation','selected','desired'}
                or payload['situation'] not in SITUATIONS
                or any(not isinstance(payload[k],str) or not HEX.fullmatch(payload[k]) for k in ('selected','desired') if k in payload)):
            return response(rid,'invalid',_aurvi_tr('Petición no válida.'))
        view=inspect(payload['situation'],payload.get('selected',''),payload.get('desired',''))
        value=response(rid,'observe',view['conclusion'],audio_view=view)
        value['data']['scope']='ordinary-session'
        return value
    if not isinstance(step,str) or step not in STEPS or set(payload)!={'family','step'}|STEPS[step] or payload['family']!=FAMILY:return response(rid,'invalid',_aurvi_tr('Petición no válida.'))
    if any(not isinstance(payload[k],str) or not HEX.fullmatch(payload[k]) for k in ('stream','destination','plan_id') if k in payload):return response(rid,'invalid',_aurvi_tr('Identidad no válida.'))
    try:private._namespace_guard()
    except (OSError,RuntimeError):
        # Ordinary session may offer read-only help, never a plan, consent or mutation.
        if step=='assess':
            from capsule_audio_observe import inspect
            observed=inspect()
            return response(rid,observed['phase'],observed['answer'])
        return response(rid,'unavailable',_aurvi_tr('La intervención de ruta todavía está limitada a salidas virtuales de laboratorio. No hice cambios.'))
    try:
        if step=='assess':
            s=snapshot()
            episode=Episode();episode.update(time.monotonic(),'audio_request')
            if not s['streams']:
                episode.update(time.monotonic(),'no_stream');return response(rid,'guide_playback',_aurvi_tr('No hay reproducción identificada. Reproduce un sonido en la aplicación y vuelve a comprobar.'),case_state=episode.state)
            return response(rid,'choose',_aurvi_tr('Encontré las rutas efectivas. Elige la aplicación que no oyes y la salida que quieres usar; la predeterminada no prueba dónde reproduce.'),**choices(s))
        if step in ('history','history-select'):
            rows=history_rows()
            if step=='history':return response(rid,'historical' if rows else 'no_history',_aurvi_tr('Historial de comprobaciones; no acredita el estado actual.'),episodes=rows)
            row=next((r for r in rows if r['plan_id']==payload['plan_id']),None)
            if row is None:return response(rid,'stale',_aurvi_tr('No encontré ese episodio.'))
            return response(rid,'archived' if row.get('closed') else 'historical',row['answer'],plan_id=row['plan_id'],changes=row['changes'],can_recheck=row['can_recheck'],previous_session=row['previous_session'])
        auth=private._LocalDecision()
        previous_umask=os.umask(0o077)
        try: db=sqlite3.connect(database_path(),timeout=2)
        finally: os.umask(previous_umask)
        with db:
            db.execute('CREATE TABLE IF NOT EXISTS route_feedback(operation TEXT PRIMARY KEY,answer TEXT)')
            db.execute('CREATE TABLE IF NOT EXISTS route_lifecycle(operation TEXT PRIMARY KEY,body TEXT NOT NULL)')
            cases=Cases(db)
            def advance(op,event):
                row=db.execute('SELECT body FROM route_lifecycle WHERE operation=?',(op,)).fetchone()
                episode=Episode(**json.loads(row[0])) if row else Episode()
                episode.update(time.monotonic(),event)
                with db:db.execute('INSERT OR REPLACE INTO route_lifecycle VALUES (?,?)',(op,json.dumps(asdict(episode))))
                return episode
            if step=='prepare':
                s=snapshot();stream,dest=selected(s,payload['stream'],payload['destination'])
                if prior_conflict(s):return response(rid,'safe_wait',_aurvi_tr('No puedo probar independencia del ejecutor anterior. Puedes seguir consultando.'))
                backend=Backend(payload['stream'],payload['destination'])
                if stream['sink']==dest['name']:return response(rid,'no_changes',_aurvi_tr('La aplicación ya reproduce por la salida elegida; no cambiaré nada.'))
                sup=Supervisor(db,backend,auth)
                result=sup.propose(rid)
                if result['data'].get('phase') in ('uncertain','running','executed'):
                    return response(rid,'safe_wait',_aurvi_tr('Hay una intervención cuyo fin no está acreditado. Puedes seguir consultando; no haré un cambio que pueda interferir.'))
                if result['data'].get('phase')=='pending':
                    op=result['data']['operation_id']
                    if not db.execute('SELECT body FROM route_lifecycle WHERE operation=?',(op,)).fetchone():
                        advance(op,'audio_request');advance(op,'route_mismatch')
            else:
                op=payload['plan_id'][:32]
                # Previous-session plans are history only: never recreate a claim.
                Supervisor(db,Backend('',''),auth)
                row=db.execute('SELECT digest,proposal,phase FROM typed_update_requests WHERE operation_id=?',(op,)).fetchone()
                if not row or not hmac.compare_digest(payload['plan_id'],private._public_plan(op,row[0])):
                    older=next((r for r in history_rows() if r['plan_id']==payload['plan_id'] and r.get('closed')),None)
                    if older:return response(rid,'archived',older['answer'],plan_id=payload['plan_id'])
                    return response(rid,'stale',_aurvi_tr('La propuesta anterior ya no coincide.'))
                previous=_check(row[1]);ident=json.loads(previous.identity)
                if step=='close':
                    cases.close(op,row[2]); advance(op,'dismiss'); cases.reconcile()
                    return response(rid,'archived',_aurvi_tr('Caso cerrado. Puedes seguir usando el equipo.'),plan_id=payload['plan_id'],changes=[dict(name=n,**{'from':a,'to':b}) for n,a,b in previous.changes])
                if cases.closed(op):
                    return response(rid,'archived',_aurvi_tr('Cerrado · resultado sin confirmar. Consulta el historial; no repetiré el intento.'),plan_id=payload['plan_id'])
                if step.startswith('ia-'):
                    if step=='ia-receive':
                        reply=receive(cases,op,payload['preview_id'])
                        if reply:return response(rid,'ia-consult',_aurvi_tr('Respuesta simulada, solo sugerencia; no autoriza acciones: ')+reply,plan_id=payload['plan_id'],simulated_reply=reply)
                        return response(rid,'ia-review',_aurvi_tr('No hay respuesta de esa consulta. No se ejecutó nada.'),plan_id=payload['plan_id'])
                    prov=provider_state(private._RUNTIME)
                    rev=digest([cases.revision(op,row[2],row[1]),prov])
                    original=summary(cases,op,row[2],row[1])
                    if step=='ia-cancel':
                        with db: db.execute("UPDATE route_ia_preview SET state='cancelled' WHERE token=? AND operation=? AND state='pending'",(payload['preview_id'],op))
                        return response(rid,'uncertain',_aurvi_tr('No se envió nada. Puedes seguir en Local.'),plan_id=payload['plan_id'],can_recheck=True)
                    if not prov or not prov[2]:
                        if step=='ia-send':send(cases,op,rev,prov,payload['preview_id'],payload['content'])
                        return response(rid,'uncertain',_aurvi_tr('No hay proveedor simulado disponible. No se guardó ningún envío pendiente.'),plan_id=payload['plan_id'],can_recheck=True)
                    if step=='ia-preview':prepared=preview(cases,op,rev,prov,original)
                    elif step=='ia-edit':prepared=review(cases,op,rev,prov,payload['preview_id'],payload['content'],original)
                    else:
                        status=send(cases,op,rev,prov,payload['preview_id'],payload['content'])
                        if status=='sent':
                            reply=receive(cases,op,payload['preview_id'])
                            return response(rid,'ia-consult',_aurvi_tr('Consulta recibida en el buzón simulado. Respuesta solo como sugerencia, no autoriza acciones: ')+(reply or _aurvi_tr('sin respuesta.')),plan_id=payload['plan_id'],simulated_reply=reply or '')
                        return response(rid,'ia-review',_aurvi_tr('Cambió la revisión, proveedor o contenido. Revisa una vista nueva; no se envió nada.'),plan_id=payload['plan_id'])
                    if not prepared:return response(rid,'ia-review',_aurvi_tr('Revisa una nueva vista segura. Los hechos no se pueden modificar y la pregunta debe estar depurada.'),plan_id=payload['plan_id'])
                    return response(rid,'ia-preview',_aurvi_tr('Vista previa local: no se ha enviado nada.'),plan_id=payload['plan_id'],**prepared)
                deadline=None
                if step=='decide':
                    if type(payload['deadline_ms']) is not int:return response(rid,'invalid',_aurvi_tr('Plazo de decisión inválido.'))
                    remaining=(payload['deadline_ms']-time.time()*1000)/1000
                    deadline=time.monotonic()+max(0,min(8,remaining))
                backend=Backend(ident['stream'],ident['destination'],deadline)
                backend.cases=cases;backend.operation=op
                supervisor=Supervisor(db,backend,auth)
                if step=='decide':
                    if payload['decision'] not in ('approve','deny'):return response(rid,'invalid',_aurvi_tr('Decisión no válida.'))
                    prior=supervisor.status(op)['data']
                    if prior['phase']!='pending':
                        if prior['phase'] in ('running','executed','uncertain','verified'):
                            return response(rid,'historical',_aurvi_tr('Esta intervención ya tiene una decisión guardada. No volveré a ejecutarla; comprueba el estado actual.'),plan_id=payload['plan_id'],changes=prior.get('changes',[]),can_recheck=True)
                        return response(rid,prior['phase'],_aurvi_tr('La propuesta ya no está pendiente. No hice cambios.'),plan_id=payload['plan_id'],changes=prior.get('changes',[]))
                    result=supervisor.decide(op,row[0],payload['decision'],auth.bind(op,row[0],payload['decision']))
                    phase=result['data'].get('phase')
                    # Only a negative fact from the actual executor boundary permits
                    # release of the claim. If the move command may have started,
                    # preserve the uncertain claim; never infer from output routing.
                    if phase=='uncertain' and backend.no_mutation_proven:
                        result=supervisor._transition(op,'stale',('uncertain',))
                        phase=result['data'].get('phase')
                    if phase=='denied' :advance(op,'deny')
                    elif phase=='stale':advance(op,'target_changed')
                    elif phase=='executed':
                        advance(op,'approved_revalidated')
                        result=supervisor.verify(op)
                        if result['data'].get('phase')=='verified' and backend.pcm:advance(op,'signal_on_target')
                        elif result['data'].get('phase')=='uncertain':advance(op,'stale')
                elif step=='verify':
                    if supervisor.status(op)['data']['phase']=='running':
                        return response(rid,'uncertain',_aurvi_tr('Aún no pude confirmar el resultado. La decisión sigue en comprobación; no se repetirá.'),plan_id=payload['plan_id'],can_recheck=True)
                    result=supervisor.verify(op)
                    # Historical verified record alone cannot assert present route or signal.
                    if result['data']['phase']=='verified' and backend.pcm is None and not backend.verify(previous):
                        return response(rid,'uncertain',_aurvi_tr('El resultado histórico no acredita el estado actual. No repetiré el cambio.'),plan_id=payload['plan_id'])
                elif step=='feedback':
                    if payload['answer']!='cannot_hear' or supervisor.status(op)['data']['phase']!='verified':return response(rid,'stale',_aurvi_tr('No hay una medición vigente para esa respuesta.'))
                    with db:db.execute('INSERT OR REPLACE INTO route_feedback VALUES (?,?)',(op,'unresolved'))
                    advance(op,'cannot_hear')
                    return response(rid,'unresolved',_aurvi_tr('La señal está comprobada en la salida virtual, pero no confirma audición. Si sigues sin oír, el problema queda pendiente. Puedes elegir otra salida sin repetir este intento.'),plan_id=payload['plan_id'])
                elif step=='restore':
                    if supervisor.status(op)['data']['phase']!='verified' or not backend.verify(previous):return response(rid,'stale',_aurvi_tr('La ruta actual no coincide con la última intervención.'))
                    before=ident['snapshot'];old,dest=selected(before,ident['stream'],ident['destination'])
                    old_sink=next(r for r in before['outputs'] if r['name']==old['sink'])
                    token=key(before,'output',old_sink)
                    expected=json.loads(json.dumps(before))
                    next(r for r in expected['streams'] if key(expected,'stream',r)==ident['stream'])['sink']=dest['name']
                    current=snapshot()
                    if current!=expected:return response(rid,'stale',_aurvi_tr('La situación cambió; no prepararé una restitución.'))
                    selected(current,ident['stream'],token)
                    if prior_conflict(current):return response(rid,'safe_wait',_aurvi_tr('No puedo probar independencia del ejecutor anterior.'))
                    backend=Backend(ident['stream'],token,expected=expected)
                    result=Supervisor(db,backend,auth).propose(rid)
                    if result['data'].get('phase')=='pending':
                        new=result['data']['operation_id'];advance(new,'audio_request');advance(new,'route_mismatch')
            if step=='decide' and cases.closed(op):
                cases.reconcile()
                return response(rid,'archived',_aurvi_tr('Caso cerrado; respuesta tardía guardada en Actividad.'),plan_id=payload['plan_id'])
            d=result.get('data',{});phase={'pending':'prepared'}.get(d.get('phase'),d.get('phase','unavailable'))
            msg={'prepared':_aurvi_tr('¿Mover únicamente la aplicación y salida indicadas? No cambiaré el volumen, el silencio, la predeterminada ni otras aplicaciones.'),
                 'executed':_aurvi_tr('Moví el flujo elegido. Falta comprobar la señal exacta; no repitas el cambio.'),
                 'verified':_aurvi_tr('Señal verificada en la salida virtual elegida. La audición física no se ha probado.'),
                 'denied':_aurvi_tr('No autorizaste el cambio. No hice nada.'),
                 'stale':_aurvi_tr('Cambió la observación o el destino; no se ejecutó el plan.'),
                 'uncertain':(_aurvi_tr('No pude confirmar que el sonido se quedara en la salida elegida. Puedes seguir usando el equipo.') if step in ('decide','verify') and cases.record(op) else _aurvi_tr('No se ha acreditado un cambio. Puedes volver a comprobar sin repetir la intervención.')),
                 'no_changes':_aurvi_tr('No hay cambio de ruta que ejecutar.'),
                 'expired':_aurvi_tr('La propuesta venció. Vuelve a comprobar.'),
                 'running':_aurvi_tr('La operación puede estar en curso. Comprueba sin repetir.')}.get(phase,_aurvi_tr('No hay evidencia suficiente para mover el flujo.'))
            view=response(rid,phase,msg,plan_id=private._public_plan(d.get('operation_id'),d.get('plan_id')),changes=d.get('changes',[]))
            view['data'].update(can_execute=phase=='prepared',effect_verified=phase=='verified',can_restore=phase=='verified',evidence=[f"Monitor virtual del flujo seleccionado: {backend.pcm['samples']} muestras, pico {backend.pcm['peak']}/32768."] if backend.pcm else [])
            return view
    except (OSError,RuntimeError,ValueError,KeyError,StopIteration,sqlite3.Error,subprocess.SubprocessError):
        return response(rid,'uncertain' if step in ('verify','decide') else 'stale',_aurvi_tr('No puedo confirmar la ruta actual. Vuelve a comprobar sin repetir la intervención.'))
