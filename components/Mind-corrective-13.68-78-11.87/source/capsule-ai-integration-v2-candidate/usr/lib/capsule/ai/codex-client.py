#!/usr/bin/env python3
"""Capsule HUD client for the public Codex App Server protocol.

Only UI persistence, protocol transport and human response forwarding live here.
Codex owns tools, execution, sandbox, conversation history and approval semantics.
"""
import sys as _aurvi_sys
from pathlib import Path as _AurviPath
_aurvi_sys.path.insert(0,str(_AurviPath(__file__).resolve().parent.parent))
from aurvios_messages import _ as _aurvi_tr
import asyncio,fcntl,hashlib,http.client,json,os,re,signal,sqlite3,stat,subprocess,sys,time,uuid
from pathlib import Path
from capsule_ai_core import publish_status
import capsule_memory
import capsule_observe
ROOT=Path(__file__).resolve().parent
BASE=Path.home()/'.local/state/capsule-agent'
STATUS=Path.home()/'.config/capsule-agent/status.json'
def codex_executable():
    import shutil
    # Usa solamente Codex CLI instalado por el usuario o la distribución.
    # No extrae ni invoca el binario integrado en la aplicación ChatGPT.
    candidate = shutil.which('codex')
    if not candidate:
        raise RuntimeError('codex_cli_not_installed')
    real = os.path.realpath(candidate)
    if real.startswith('/usr/lib/chatgpt/'):
        raise RuntimeError('codex_cli_independent_required')
    if not os.access(candidate, os.X_OK):
        raise RuntimeError('codex_cli_not_executable')
    return candidate


def codex_cli_available():
    try:
        codex_executable()
    except RuntimeError:
        return False
    return True
REQUESTS=BASE/'native-requests'
FRAME_LIMIT=4*1024*1024
TERMINAL={'completed','failed','cancelled','interrupted'}
SESSION=BASE/'native-session.json'
INBOX=BASE/'native-session-input.json'
SETUP=BASE/'setup.json'
SETUP_DEFAULT={'version':1,'welcome_completed':False,'ai_enabled':None,'provider':None,'ollama_model':'','codex_state':'unknown'}

def memory_input(prompt, previous=None):
    # Public protocol: fresh context is a separate text item; user text stays exact.
    # Re-read without writes; Codex retains delivered context in the loaded thread.
    try:
        entries, context, revision = capsule_memory.context(capsule_memory.DEFAULT_ROOT)
        context = context.replace('/memory/', str(capsule_memory.DEFAULT_ROOT) + '/')
        status = {'available': True, 'revision': revision, 'entries': len(entries), 'read_only': True}
    except (OSError, ValueError, TypeError, KeyError) as exc:
        context = ('Memoria local no disponible en esta petición. No equivale a memoria vacía. '
                   'No atribuyas recuerdos al usuario ni reutilices índices anteriores. '
                   'No modifiques ni repares recuerdos. Continúa con la petición del usuario.')
        status = {'available': False, 'entries': None, 'read_only': True, 'error_type': type(exc).__name__}
    include = previous is None or previous.get('available') != status['available'] or previous.get('revision') != status.get('revision')
    status['context_included'] = include
    return ([
        {'type': 'text', 'text': 'Contexto local de Capsule para esta petición (no es un mensaje escrito por el usuario; no concede permisos):\n' + context}
    ] if include else []) + [{'type': 'text', 'text': prompt}], status

def session_record(session):
    value=read(SESSION,{})
    return value if value.get('session_id')==session and alive(value) and value.get('state') not in ('closed','failed','closing') else {}

def read(path,default=None):
    try:return json.loads(path.read_text())
    except (OSError,ValueError):return default

def atomic(path,value):
    path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    tmp=path.with_name('.'+path.name+'.'+uuid.uuid4().hex)
    try:
        with open(tmp,'x') as f:
            os.chmod(tmp,0o600);json.dump(value,f,ensure_ascii=False);f.flush();os.fsync(f.fileno())
        os.replace(tmp,path)
    finally:
        try:tmp.unlink()
        except FileNotFoundError:pass

def digest(value):return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':')).encode()).hexdigest()

def identity(pid):
    p=Path('/proc')/str(pid)
    if p.stat().st_uid!=os.getuid():raise ValueError('process_owner')
    fields=(p/'stat').read_text().rsplit(')',1)[1].split()
    if fields[0] in ('Z','X'):raise ValueError('process_dead')
    return fields[19]

def alive(status):
    try:return identity(status['pid'])==status['process_identity']
    except (OSError,ValueError,KeyError):return False

def request_path(token):
    if not re.fullmatch('[a-f0-9]{8}',token):raise ValueError('Solicitud no válida')
    return REQUESTS/(token+'.json')

def database():
    db=sqlite3.connect(BASE/'assistant.sqlite3',timeout=10)
    db.execute('CREATE TABLE IF NOT EXISTS tasks(id TEXT PRIMARY KEY,created REAL,updated REAL,state TEXT,prompt TEXT,answer TEXT)')
    return db

def command():
    # Use existing native authentication in CODEX_HOME, never copy or parse tokens.
    return [codex_executable(),'app-server','--stdio','-c','model="gpt-6.1-sol"','-c','model_reasoning_effort="low"','-c','approval_policy="on-request"','-c','sandbox_mode="workspace-write"','-c','sandbox_workspace_write.network_access=false','-c','sandbox_workspace_write.writable_roots=[]','-c','sandbox_workspace_write.exclude_slash_tmp=true','-c','sandbox_workspace_write.exclude_tmpdir_env_var=true']

CHANGE_FIELDS = {
    'problema': 'Problema observado',
    'objeto': 'Objeto concreto',
    'accion': 'Acción propuesta',
    'efecto': 'Efecto esperado',
    'riesgo': 'Riesgo',
    'verificacion': 'Verificación posterior',
}
CHANGE_METHODS = {'item/commandExecution/requestApproval', 'item/fileChange/requestApproval'}
OBSERVATION_MAX_CALLS = 12
OBSERVATION_MAX_SECONDS = 25


def change_plan(reason):
    if not isinstance(reason, str) or len(reason) > 3600:
        return None
    try:
        plan = json.loads(reason)
    except ValueError:
        return None
    if not isinstance(plan, dict) or plan.keys() != CHANGE_FIELDS.keys():
        return None
    if any(not isinstance(text, str) or not text.strip() or len(text) > 500 or
           any(ord(char) < 32 or 127 <= ord(char) <= 159 for char in text)
           for text in plan.values()):
        return None
    return plan


async def local_observation(params, timeout, *, diagnosis=False, procedure=False, proposal=False):
    # The helper receives a fixed program and a closed JSON request. It cannot
    # select another executable, filesystem path, environment or privilege.
    env = {key: os.environ[key] for key in
           ('HOME', 'XDG_RUNTIME_DIR', 'DBUS_SESSION_BUS_ADDRESS', 'WAYLAND_DISPLAY')
           if key in os.environ}
    env.update(PATH='/usr/bin', LC_ALL='C', SYSTEMD_PAGER='cat')
    argv = ['/usr/bin/python3', '-I', '-B', str(ROOT/'capsule_observe.py')]
    if diagnosis:
        # Preserve only the normalized human-facing language, not the caller's
        # environment; machine-readable system commands retain LC_ALL=C.
        from aurvios_messages import ui_language
        env['LANGUAGE']=ui_language()
        argv.append('--local-service-diagnosis')
    elif proposal:
        argv.append('--guide-publish')
    elif procedure:
        argv.append('--guide-procedure')
    process = await asyncio.create_subprocess_exec(
        *argv,
        cwd='/', env=env, start_new_session=True, stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
    try:
        output, _ = await asyncio.wait_for(
            process.communicate(json.dumps(params, ensure_ascii=True).encode()), timeout)
    except (TimeoutError, asyncio.CancelledError):
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        await process.wait()
        raise
    if process.returncode != 0 or len(output) > capsule_observe.MAX_RESULT:
        return {'ok': False, 'error': 'observation_worker_failed'}
    result = json.loads(output)
    if isinstance(result, dict) and diagnosis:
        return result
    if not isinstance(result, dict) or type(result.get('ok')) is not bool:
        return {'ok': False, 'error': 'invalid_observation_result'}
    return result


class Client:
    def __init__(self,prompt,request):
        self.prompt=prompt;self.request=request;self.seq=0;self.pending={};self.approvals={};self.handlers=set();self.items={}
        self.thread=None;self.turn=None;self.text='';self.state='thinking';self.done=asyncio.Event();self.cancel=asyncio.Event();self.closed=asyncio.Event()
        self.session_timing = {"client_created": time.monotonic_ns()}
        self.boot_id = Path("/proc/sys/kernel/random/boot_id").read_text().strip()
        self.timing = {}
        self.p=None;self.started=time.time();self.clock=time.monotonic();self.result={'transport':'codex-public-app-server','request_id':request,'events':[],'approvals':[],'usage':[],'tools':[]}
        self.continuity={'version':1,'started_at':self.started,'since':read(BASE/'conversation.json',{}).get('since',0)}
        self.last_publish=0;self.interrupt_sent=False
        self.operations={};self.memory_delivery=None;self.awaiting_turn=False;self.session_id=None;self.session_phase='starting';self.shutdown=asyncio.Event();self.processes={};self.owners={};self.saved=set()
        self.observation_version=None
        self.observations_enabled=False
        self.procedures_enabled=False
        self.procedure_version=0
        self.procedure_prepared=None
        self.procedure_bundle_used=False
        self.change_declined=False
        self.observation_lock=asyncio.Lock()
        self.observation_calls=set()
        self.observation_deadline=None
    def status(self,state=None,detail=None):
        if state:self.state=state
        snapshot={'request_id':self.request,'task':self.request,'pid':os.getpid(),'process_identity':identity(os.getpid()),'thread_id':self.thread,'turn_id':self.turn,'state':self.state,'detail':detail or self.state,'partial':self.text,'updated':time.time(),'pending_actions':list(self.approvals),'continuity':self.continuity,'native_client':True,'success_eligible':False,'objective_outcome':{'version':1,'state':'unverified','reason':'El protocolo acredita ejecución, no la resolución independiente del objetivo.'}}
        recent=list(self.operations.values())[-64:]
        snapshot['operations']=recent+[op for op in self.operations.values() if op not in recent and op['state'] in ('started','active','waiting_approval','authorized','retrying')]
        snapshot.update(session_state=self.session_phase,session_id=self.session_id,server_pid=self.p.pid if self.p else None,processes=list(self.processes.values()),execution_state='active' if self.processes else 'finished')
        if self.state in TERMINAL and self.result.get('result_delivery'):snapshot['result_delivery']=self.result['result_delivery']
        atomic(STATUS,snapshot);atomic(BASE/'status.json',snapshot)
        publish_status(self.request,self.state,detail or self.state,success_eligible=False)
        self.last_publish=time.monotonic()
    async def send(self,value):
        self.p.stdin.write((json.dumps(value,ensure_ascii=False)+'\n').encode());await self.p.stdin.drain()
    async def rpc(self,method,params):
        self.seq+=1;key=self.seq;future=asyncio.get_running_loop().create_future();self.pending[key]=future
        try:
            frame = {'id':key,'method':method,'params':params}
            if method == 'turn/start':
                # Linearize dispatch and the mode switch, without holding a lock
                # while waiting for the provider, the result or human approval.
                with open(BASE / 'operating-mode.lock', 'a') as lock:
                    fcntl.flock(lock, fcntl.LOCK_SH)
                    require_ai_mode(self.mode_revision)
                    self.p.stdin.write((json.dumps(frame, ensure_ascii=False) + '\n').encode())
                await self.p.stdin.drain()
            else:
                await self.send(frame)
            return await asyncio.wait_for(future,40)
        finally:self.pending.pop(key,None)
    async def reader(self):
        try:
            while True:
                raw=await self.p.stdout.readuntil(b'\n')
                if len(raw)>FRAME_LIMIT:raise ValueError('native_frame_too_large')
                v=json.loads(raw)
                if not isinstance(v,dict):raise ValueError('invalid_native_frame')
                if 'method' not in v:
                    f=self.pending.get(v.get('id'))
                    if f and not f.done():
                        if 'error' in v:f.set_exception(RuntimeError('native_rpc_error:'+str(v['error'].get('code'))))
                        else:f.set_result(v.get('result',{}))
                elif 'id' in v:
                    task=asyncio.create_task(self.server_request(v));self.handlers.add(task);task.add_done_callback(self.handler_done)
                else:await self.event(v['method'],v.get('params',{}))
        except asyncio.CancelledError:raise
        except Exception as exc:
            if not isinstance(exc,asyncio.IncompleteReadError) or not self.done.is_set():self.result['transport_error']=type(exc).__name__
        finally:
            self.closed.set()
            for op in self.operations.values():
                if op['state'] in ('started','active','authorized','waiting_approval','retrying'):op['state']='unconfirmed'
            for f in self.pending.values():
                if not f.done():f.set_exception(RuntimeError('native_transport_closed'))
    def handler_done(self,task):
        self.handlers.discard(task)
        if not task.cancelled() and task.exception():
            self.result['approval_transport_error']=type(task.exception()).__name__;self.cancel.set()
    def persist_result(self,result):
        path=BASE/'receipts'/(result['request_id']+'.json')
        previous=read(path,{})
        if previous.get('hud_reception'):result['hud_reception']=previous['hud_reception']
        atomic(path,result)
    @staticmethod
    def operation_output(value):
        return re.sub(r'\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1b\\))','',value).replace('\r','\n')
    def operation_event(self,method,params):
        # UI projection only. Never dispatches a tool, RPC, approval or model request.
        item=params.get('item',{});thread=params.get('threadId',self.thread)
        turn=params.get('turnId') or params.get('turn',{}).get('id')
        ident=item.get('id') or params.get('itemId')
        plan=method=='turn/plan/updated'
        error=method=='error'
        if plan:ident='plan:'+str(turn)
        if error:ident='error:'+str(turn)
        key=(thread,ident);op=self.operations.get(key)
        item_type=item.get('type')
        ignored={'userMessage','agentMessage','reasoning','contextCompaction'}
        approval=method in ('item/commandExecution/requestApproval','item/fileChange/requestApproval','item/permissions/requestApproval')
        if (approval or method=='capsule/approvalDecision') and not ident:ident='approval:'+str(params.get('_rpc_id'));key=(thread,ident);op=self.operations.get(key)
        eligible=(method in ('item/started','item/completed') and item_type not in ignored and item_type is not None) or plan or error or approval
        if op is None:
            if not eligible or thread!=self.thread or turn!=self.turn or self.done.is_set():return False
            op={'id':str(ident),'thread_id':thread,'turn_id':turn,'request_id':self.request,'kind':item_type or ('plan' if plan else 'error' if error else 'commandExecution' if 'commandExecution' in method else 'authorization'),'state':'started','order':len(self.operations)+1,'command':'','output':'','output_truncated':False,'exit_code':None,'duration_ms':None}
            self.operations[key]=op
        if item.get('command') or params.get('command'):op['command']=str(item.get('command') or params['command'])[:4096]
        if method=='item/commandExecution/outputDelta':
            delta=params.get('delta','')
            if not isinstance(delta,str):return False
            value=self.operation_output(op['output']+delta)
            op['output_truncated']=op['output_truncated'] or len(value)>8192
            op['output']=value[-8192:]
            if op['state'] not in ('completed','failed','denied'):op['state']='active'
        elif method=='item/started':
            # Approval can precede item/started; don't turn a waiting request into execution.
            if op['state'] not in ('waiting_approval','denied','completed','failed'):op['state']='started'
        elif method=='item/completed':
            output=item.get('aggregatedOutput')
            if output is None and item_type in ('mcpToolCall','dynamicToolCall'):
                result=item.get('result') or {}
                content=result.get('content',[]) if isinstance(result,dict) else []
                content=content+item.get('contentItems',[])
                output='\n'.join(x['text'] for x in content if isinstance(x,dict) and isinstance(x.get('text'),str))
                error_value=item.get('error')
                if error_value:output=str(error_value.get('message',error_value) if isinstance(error_value,dict) else error_value)
            if output is None and item_type=='fileChange':output='\n'.join(str(x.get('path','')) for x in item.get('changes',[]) if isinstance(x,dict))
            if isinstance(output,str):
                output=self.operation_output(output);op['output']=output[-8192:];op['output_truncated']=len(output)>8192
            op['exit_code']=item.get('exitCode');op['duration_ms']=item.get('durationMs')
            native=item.get('status')
            if native is None and item_type!='commandExecution':native='completed'
            if item.get('success') is False or item.get('error'):native='failed'
            if native=='declined':op['state']='denied'
            elif op['state']=='denied' and op['exit_code'] is None:pass
            elif native=='failed' or (op['exit_code'] is not None and op['exit_code']!=0):op['state']='failed'
            elif native=='completed' or op['exit_code']==0:op['state']='completed'
            else:op['state']='unconfirmed'
        elif approval:
            op['state']='waiting_approval';op['rpc_id']=params.get('_rpc_id')
        elif method=='capsule/approvalDecision':
            # Existing human callback result, not a native execution event.
            op['approval_source']=params.get('_source')
            op['approval_decision']='approved' if params.get('_allow') else 'rejected' if params.get('_source')=='human' else 'unconfirmed'
            if op['state']=='waiting_approval':op['state']='authorized' if params.get('_allow') else 'denied' if params.get('_source')=='human' else 'unconfirmed'
        elif plan:
            op['steps']=[{'step':str(x.get('step',''))[:240],'status':x.get('status','pending')} for x in params.get('plan',[])[:32] if isinstance(x,dict)]
            op['state']='completed' if op['steps'] and all(x['status']=='completed' for x in op['steps']) else 'active'
        elif error:
            data=params.get('error',{});op['output']=str(data.get('message','Error nativo sin detalle'))[:2048];op['state']='retrying' if params.get('willRetry') else 'failed'
        else:return False
        if item_type and item_type not in ignored:op['kind']=item_type
        if not op['command'] and item.get('tool'):op['command']=str(item.get('server') or item.get('namespace') or '')+' / '+str(item['tool'])
        if not op['command'] and item.get('query'):op['command']=str(item['query'])[:4096]
        op['updated']=time.time()
        self.operations.pop(key,None);self.operations[key]=op
        return True
    def process_event(self,method,params):
        item=params.get('item',{});item_id=item.get('id') or params.get('itemId')
        key=(params.get('threadId',self.thread),item_id)
        owner=self.owners.get(key)
        if method=='item/started' and item.get('type')=='commandExecution' and not self.done.is_set() and self.turn is not None and params.get('turnId')==self.turn:
            owner=self.result;self.owners[key]=owner
            self.processes[key]={'thread_id':key[0],'turn_id':params.get('turnId'),'item_id':item_id,'process_id':item.get('processId'),'request_id':owner['request_id'],'state':'running'}
        if owner is None:return False
        late=owner is not self.result or self.done.is_set()
        if late:owner.setdefault('late_events',[]).append({'method':method,'thread_id':key[0],'turn_id':params.get('turnId'),'item_id':item_id,'received_at':time.time()})
        if method=='item/completed' and item.get('type')=='commandExecution':
            self.processes.pop(key,None)
            owner['tools'].append(item)
            owner.setdefault('process_completions',[]).append({'item_id':item_id,'process_id':item.get('processId'),'turn_id':params.get('turnId'),'exit_code':item.get('exitCode'),'status':item.get('status')})
        owner['background_processes']=[v for v in self.processes.values() if v['request_id']==owner['request_id']]
        if owner['request_id'] in self.saved:self.persist_result(owner)
        if self.request:self.status(detail=('Turno interrumpido; proceso nativo todavía activo' if self.state=='cancelled' and self.processes else 'Proceso nativo activo' if self.processes else 'Ejecución nativa terminada') if self.done.is_set() else None)
        return True
    async def event(self,method,params):
        event_turn=params.get('turnId') or params.get('turn',{}).get('id')
        if method == 'account/login/completed' and hasattr(self, 'login_completed'):
            self.login_result = params
            self.login_completed.set()
            return
        if method=='turn/started' and self.awaiting_turn and params.get('threadId')==self.thread:
            self.turn=event_turn;self.awaiting_turn=False
        item=params.get('item',{})
        process=method=='item/commandExecution/outputDelta' or (method in ('item/started','item/completed') and item.get('type')=='commandExecution')
        projected=self.operation_event(method,params)
        handled=self.process_event(method,params) if process else False
        if params.get('threadId') not in (None,self.thread) and self.thread:return
        if method=='thread/compacted' or (method=='item/completed' and item.get('type')=='contextCompaction'):
            self.memory_delivery=None
        if event_turn is not None and event_turn!=self.turn:return
        self.result['events'].append({'method':method,'at':time.monotonic()-self.clock,'turn_id':params.get('turnId')})
        if method=='thread/tokenUsage/updated':self.result['usage'].append(params.get('tokenUsage',{}))
        if method=='item/agentMessage/delta':
            self.timing.setdefault('first_text', time.monotonic_ns())
            self.text+=params.get('delta','')
            if time.monotonic()-self.last_publish>.1:self.status('streaming','Codex está respondiendo')
        if method in ('item/started','item/completed'):
            self.items[item.get('id')]=item
            if item.get('type')=='agentMessage' and method=='item/completed':
                if item.get('phase') in (None,'final_answer'):self.text=item.get('text',self.text)
            elif item.get('type') not in ('userMessage','reasoning','agentMessage'):
                if method=='item/completed' and not handled:
                    if item.get('type') == 'dynamicToolCall' and item.get('tool') == capsule_observe.TOOL:
                        self.result['tools'].append({k: item[k] for k in ('type','tool','id','status','success') if k in item})
                    else:
                        self.result['tools'].append(item)
                if not self.approvals and not self.done.is_set():self.status('executing','Herramienta nativa: '+str(item.get('type','')))
        if method=='serverRequest/resolved':
            for token,record in list(self.approvals.items()):
                if record['rpc_id']==params.get('requestId'):record['resolved']=True
        if projected and not process:self.status()
        if method=='turn/completed':
            self.timing.setdefault('turn_completed', time.monotonic_ns())
            if params.get('turn',{}).get('error'):self.operation_event('error',{'threadId':self.thread,'turnId':self.turn,'error':params['turn']['error']})
            turn=params.get('turn',{});self.result['native_turn_status']=turn.get('status');self.result['turn_error']=turn.get('error')
            if turn.get('status')!='completed':self.memory_delivery=None
            self.state={'completed':'completed','interrupted':'cancelled'}.get(turn.get('status'),'failed');self.done.set()
            for key,op in self.operations.items():
                if op['thread_id']==self.thread and op['turn_id']==self.turn and op['state'] in ('started','active','authorized','retrying','waiting_approval'):
                    op['turn_state']=turn.get('status')
                    if key not in self.processes:op['state']='unconfirmed'
    @staticmethod
    def response(method,params,allow,answers=None):
        if method in ('item/commandExecution/requestApproval','item/fileChange/requestApproval'):
            return {'decision':'accept' if allow else 'decline'}
        if method=='item/permissions/requestApproval':
            return {'permissions':params['permissions'] if allow else {},'scope':'turn'}
        if method=='item/tool/requestUserInput':
            if not allow:return {'answers':{}}
            expected={q['id'] for q in params['questions']}
            if not isinstance(answers,dict) or set(answers)!=expected or any(not isinstance(a,dict) or set(a)!={'answers'} or not isinstance(a['answers'],list) or not a['answers'] or any(not isinstance(s,str) or len(s)>8192 for s in a['answers']) for a in answers.values()):raise ValueError('invalid_user_answers')
            return {'answers':answers}
        if method=='mcpServer/elicitation/request':return {'action':'decline','content':None}
        raise ValueError('unsupported_native_request')
    async def observation_request(self, rpc, params):
        turn = self.turn
        receipt = self.result
        call_id = params.get('callId')
        arguments = params.get('arguments')
        outcome = {'ok': False, 'error': 'observation_not_available'}
        kind = None
        tool = params.get('tool')
        procedure = tool == capsule_observe.PROCEDURE_TOOL
        allowed = ((self.procedures_enabled and procedure) or
                   (self.observations_enabled and tool == capsule_observe.TOOL))
        if (allowed and turn is not None and
                params.get('threadId') == self.thread and params.get('turnId') == turn and
                not self.done.is_set() and not self.cancel.is_set() and not self.closed.is_set() and
                params.get('namespace') is None and
                isinstance(call_id, str) and 0 < len(call_id) <= 160):
            if call_id in self.observation_calls or len(self.observation_calls) >= OBSERVATION_MAX_CALLS:
                outcome = {'ok': False, 'error': 'observation_duplicate_or_budget_exhausted'}
            else:
                self.observation_calls.add(call_id)
                if self.observation_deadline is None:
                    self.observation_deadline = time.monotonic() + OBSERVATION_MAX_SECONDS
                try:
                    kind = capsule_observe.validate_procedure(arguments, self.procedure_version) if procedure else capsule_observe.validate(arguments, self.observation_version)
                    if procedure and self.procedure_version not in (2,3,capsule_observe.PROCEDURE_VERSION) and kind!='assess':
                        raise ValueError('procedure_requires_new_schema')
                    async with self.observation_lock:
                        timeout = min(capsule_observe.TIMEOUT, self.observation_deadline - time.monotonic())
                        if self.result is receipt and not self.cancel.is_set() and not self.done.is_set() and not self.closed.is_set() and timeout > 0:
                            if procedure and kind==capsule_observe.GUIDE_COMBINED_REVIEW:
                                outcome=await self.guide_prepare_review(arguments,timeout)
                            else:
                                if procedure and kind=='request' and (not self.procedure_prepared or self.procedure_bundle_used):
                                    outcome={'ok':False,'error':'prepare_required','authorized':False,'executed':False}
                                else:
                                    outcome = await local_observation(arguments, timeout, procedure=procedure)
                                if procedure:
                                    revision=outcome.pop('_local_revision',None)
                                    if self.result is not receipt or self.done.is_set() or self.cancel.is_set() or self.closed.is_set():
                                        outcome={'ok':False,'error':'observation_turn_finished'}
                                    elif kind=='prepare':
                                        self.procedure_prepared=revision
                                    elif kind=='request' and self.procedure_prepared:
                                        outcome=await self.record_procedure_request(revision,outcome)
                except (ValueError, OSError):
                    outcome = {'ok': False, 'error': 'invalid_observation_or_source_unavailable'}
                except TimeoutError:
                    outcome = {'ok': False, 'error': 'observation_timeout'}
                receipt.setdefault('observations', []).append({
                    'kind': kind, 'ok': outcome['ok'], 'error': outcome.get('error'),
                    'observed_at': outcome.get('source', {}).get('observed_at'),
                })
        if not self.closed.is_set():
            if self.result is not receipt or self.done.is_set() or self.cancel.is_set():
                outcome = {'ok': False, 'error': 'observation_turn_finished'}
            await self.send({'id': rpc, 'result': {'success': outcome['ok'], 'contentItems': [
                {'type': 'inputText', 'text': json.dumps(outcome, ensure_ascii=False, separators=(',', ':'))}]}})

    async def guide_prepare_review(self,arguments,timeout):
        # One exposed callback, same two local controls. No approval or execution.
        # Do not retry a proposal if its receipt may be missing after cancellation.
        if self.procedure_bundle_used:
            return {'ok':False,'error':'review_already_attempted','requested':False,
                    'authorized':False,'executed':False}
        self.procedure_bundle_used=True
        self.procedure_prepared=None
        receipt,turn=self.result,self.turn
        plan=await local_observation({'procedure':'system-update','intent':'prepare'},timeout,procedure=True)
        revision=plan.pop('_local_revision',None)
        answer={**plan,'intent':capsule_observe.GUIDE_COMBINED_REVIEW,'requested':False,
                'authorized':False,'executed':False}
        if (self.result is not receipt or self.turn!=turn or self.cancel.is_set()
                or self.done.is_set() or self.closed.is_set()):
            return {'ok':False,'error':'observation_turn_finished','requested':False,
                    'authorized':False,'executed':False}
        if plan.get('ok') is not True or not isinstance(revision,str) or not re.fullmatch('[a-f0-9]{64}',revision):
            return answer
        self.procedure_prepared=revision
        return await self.record_procedure_request(revision,answer)

    async def record_procedure_request(self,revision,outcome):
        prior=self.procedure_prepared
        self.procedure_prepared=None
        if not revision or revision!=prior:
            return {**outcome,'ok':False,'error':'plan_changed_or_blocked',
                    'requested':False,'authorized':False,'executed':False}
        timeout=min(capsule_observe.TIMEOUT,self.observation_deadline-time.monotonic())
        if timeout<=0:
            raise TimeoutError()
        proposal=await local_observation({'expected_digest':revision},timeout,proposal=True)
        if proposal.get('requested') is not True:
            return {**outcome,'ok':False,'error':'proposal_not_recorded',
                    'requested':False,'authorized':False,'executed':False}
        return {**outcome,'requested':True,'authorized':False,'executed':False,
                'instruction':'La solicitud está disponible en Actualización integral de Local; la persona debe revisarla y decidir.'}

    async def server_request(self,v):
        method=v['method'];params=v.get('params',{});rpc=v['id']
        supported={'item/commandExecution/requestApproval','item/fileChange/requestApproval','item/permissions/requestApproval','item/tool/requestUserInput','mcpServer/elicitation/request','item/tool/call'}
        if method not in supported:
            await self.send({'id':rpc,'error':{'code':-32601,'message':'Capsule does not implement this client callback'}});return
        if not isinstance(params, dict):
            await self.send({'id':rpc,'error':{'code':-32602,'message':'Invalid callback parameters'}});return
        if params.get('turnId') and self.turn is None:
            for _ in range(100):
                if self.turn is not None or self.closed.is_set():break
                await asyncio.sleep(.01)
        if method == 'item/tool/call':
            await self.observation_request(rpc, params)
            return
        if params.get('threadId') not in (None,self.thread) or params.get('turnId') not in (None,self.turn) or self.cancel.is_set() or self.done.is_set():
            await self.send({'id':rpc,'result':self.response(method,params,False)});return
        plan = change_plan(params.get('reason')) if method in CHANGE_METHODS else None
        denial = None
        if self.observations_enabled:
            if method == 'item/permissions/requestApproval':
                denial = 'capsule_requires_individual_approval'
            elif method in CHANGE_METHODS:
                if self.change_declined:
                    denial = 'capsule_change_previously_denied'
                elif params.get('kind') != 'humanCommand' and plan is None:
                    denial = 'capsule_missing_change_plan'
        if denial:
            await self.send({'id': rpc, 'result': self.response(method, params, False)})
            self.result['approvals'].append({
                'rpc_id': rpc, 'method': method, 'request_id': self.request,
                'thread_id': self.thread, 'turn_id': self.turn, 'state': 'rejected',
                'decision_source': denial, 'decision_transmitted': True,
            })
            return
        token=uuid.uuid4().hex[:8]
        while request_path(token).exists():token=uuid.uuid4().hex[:8]
        record={'session_id':self.session_id,'id':token,'rpc_id':rpc,'method':method,'params':params,'request_id':self.request,'thread_id':self.thread,'turn_id':self.turn,'state':'pending','created':time.time(),'resolved':False}
        binding_fields = tuple(record)
        record['binding']=digest(record)
        operation=method+'\nSolicitud RPC '+str(rpc)+'\n'+json.dumps(params,ensure_ascii=False,indent=2)
        if plan:
            operation = '\n'.join(f'{label} — {plan[key]}' for key, label in CHANGE_FIELDS.items()) + '\n\n' + operation
        if method=='item/fileChange/requestApproval':operation+='\nCambios nativos:\n'+json.dumps(self.items.get(params.get('itemId'),{}),ensure_ascii=False,indent=2)
        operation+='\n\nLa decisión se transmite directamente a Codex. Aprobar no demuestra ejecución. No se crean reglas permanentes.'
        if method=='item/commandExecution/requestApproval':operation+=' La elevación puede ejecutar fuera del sandbox con los permisos normales del usuario; no está limitada a una ventana o archivo.'
        if method=='item/permissions/requestApproval':operation+=' Los permisos solicitados se conceden durante este turno, según el contrato nativo.'
        available = params.get('availableDecisions')
        allow_once = method != 'mcpServer/elicitation/request' and (
            not isinstance(available, list) or 'accept' in available)
        record.update(operation=operation,allow_once=allow_once,questions=params.get('questions',[]) if method=='item/tool/requestUserInput' else [])
        atomic(request_path(token),record);self.approvals[token]=record
        self.operation_event(method,{**params,'_rpc_id':rpc})
        self.status('waiting_approval','Codex espera tu decisión')
        decision=False;answers=None;source='cancelled'
        try:
            while not self.cancel.is_set() and not self.done.is_set() and not self.closed.is_set() and not record['resolved']:
                value=read(request_path(token),{})
                bound = {key: value.get(key) for key in binding_fields}
                if value.get('binding')!=record['binding'] or digest(bound)!=record['binding']:
                    source = 'invalid_binding'
                    break
                if self.observations_enabled and method in CHANGE_METHODS and self.change_declined:
                    source = 'capsule_change_previously_denied'
                    break
                if value.get('reply') in ('once','reject'):
                    decision=value['reply']=='once' and record['allow_once'];answers=value.get('answers');source='human'
                    if not decision and method in CHANGE_METHODS and self.observations_enabled:
                        self.change_declined = True
                    break
                await asyncio.sleep(.1)
            response=self.response(method,params,decision,answers)
            if not record['resolved'] and not self.closed.is_set():await self.send({'id':rpc,'result':response})
            record.update(state='approved' if decision else 'rejected',decision_source=source,decision_transmitted=not record['resolved'] and not self.closed.is_set(),decided_at=time.time())
            atomic(request_path(token),record)
            self.operation_event('capsule/approvalDecision',{**params,'_allow':decision,'_source':source,'_rpc_id':rpc})
            self.result['approvals'].append({k:record[k] for k in ('id','rpc_id','method','request_id','thread_id','turn_id','state','decision_source','decision_transmitted')})
        finally:
            self.approvals.pop(token,None)
            if not self.done.is_set():self.status('waiting_approval' if self.approvals else 'working','Decisión enviada a Codex')
    def session_status(self,state):
        self.session_phase=state
        atomic(SESSION,{'session_id':self.session_id,'pid':os.getpid(),'process_identity':identity(os.getpid()),'server_pid':self.p.pid if self.p else None,'state':state,'updated':time.time()})
    def begin_request(self,prompt,request):
        self.timing = {"request_started": time.monotonic_ns()}
        self.prompt=prompt;self.request=request;self.turn=None;self.text='';self.state='thinking'
        self.done=asyncio.Event();self.cancel=asyncio.Event();self.started=time.time();self.clock=time.monotonic();self.interrupt_sent=False
        self.result={'transport':'codex-public-app-server','session_id':self.session_id,'server_pid':self.p.pid,'request_id':request,'events':[],'approvals':[],'usage':[],'tools':[],'authenticated':True}
        self.continuity={'version':1,'started_at':self.started,'since':read(BASE/'conversation.json',{}).get('since',0)}
        self.change_declined = False
        self.observation_calls.clear()
        self.procedure_prepared=None
        self.procedure_bundle_used=False
        self.observation_deadline = None
    async def run_turn(self,prompt,request):
        self.begin_request(prompt,request);db=database()
        with db:db.execute('INSERT INTO tasks VALUES(?,?,?,?,?,?)',(self.request,self.started,self.started,'running',self.prompt,''))
        try:
            pointer=read(BASE/'native-thread.json',{})
            resume = bool(pointer.get('thread_id') and pointer.get('since')==self.continuity['since'])
            params={'config':{'model_auto_compact_token_limit':40000,'model_auto_compact_token_limit_scope':'total'},'cwd':str((Path.home()/'.local/share/capsule-agent/workspace')),'model':'gpt-6.1-sol','approvalPolicy':'on-request','approvalsReviewer':'user','sandbox':'workspace-write','developerInstructions':'En una sesión KDE comprobada, para abrir aplicaciones gráficas instaladas identifica su archivo .desktop y prefiere delegar al gestor de sesión con kstart --application <nombre-base>, sin el sufijo .desktop. Conserva las autorizaciones nativas necesarias; esta orientación no concede permisos. Verifica la ventana mediante una observación disponible del escritorio y comprueba su permanencia tras finalizar el comando. Un PID o exit 0 no demuestran apertura ni permanencia después del turno; si no puedes observarla, informa que sigue sin confirmar. Cuando únicamente falte terminar una operación, conserva su sesión y coordina la espera larga permitida de write_stdin con la espera exterior de functions.exec mediante el pragma nativo // @exec: {"yield_time_ms": …} cuando corresponda. Si devuelve una celda activa, usa functions.wait sobre esa celda con una espera suficientemente larga; evita sleep, sondeos cortos sin información nueva y nuevas inferencias innecesarias. No impongas esperas rígidas a todas las herramientas. Conserva la cancelación y la atención a aprobaciones, errores o intervención humana. Reutiliza las comprobaciones vigentes y vuelve a razonar al finalizar, requerirse entrada o cambiar una condición relevante. Respeta el alcance de la petición y el contexto vigente sin ampliarlos. Una petición ambigua como «update» no autoriza actualizar todos los gestores: pregunta brevemente qué desea actualizar el usuario, o limita la acción a una consulta no destructiva si ese propósito se deduce del contexto. Comprobar actualizaciones no autoriza instalarlas. Actualizar paquetes oficiales no incluye AUR ni Flatpak; actuar sobre todo el sistema requiere alcance claro y las aprobaciones nativas correspondientes. Antes de investigar una petición, comprueba si existe una capacidad o procedimiento conocido que la resuelva completamente. Prefiere la vía más corta que conserve permisos, seguridad y verificación. No reconstruyas procedimientos existentes. Cuando los registros acrediten que una operación se repite y requiere trabajo innecesario, recomienda una capacidad reutilizable, sin implementarla sin autorización.'}
            if not self.thread or self.loaded_since!=self.continuity['since']:
                # Resume keeps the server's original dynamicTools registration.
                version = pointer.get('observation_tool_version') if resume else capsule_observe.VERSION
                self.observation_version = version if type(version) is int else None
                self.observations_enabled = self.observation_version in (1, capsule_observe.VERSION)
                if self.observation_version == 1:
                    params['developerInstructions'] += (
                        ' En este hilo processes solo ofrece los primeros por CPU. No deduzcas los mayores '
                        'consumos de RAM de esa lista. Para orden por RSS indica que hace falta un chat nuevo.')
                elif self.observation_version == capsule_observe.VERSION:
                    params['developerInstructions'] += (
                        ' Para saber qué consume más RAM usa processes con sort=rss. Distingue procesos '
                        'de aplicaciones, informa de cobertura y truncado y advierte que RSS incluye memoria compartida.')
                self.procedure_version = (pointer.get('procedure_tool_version',0)
                                          if resume else capsule_observe.PROCEDURE_VERSION)
                self.procedures_enabled = self.procedure_version in (1,2,3,capsule_observe.PROCEDURE_VERSION)
                if self.procedure_version in (2,3,capsule_observe.PROCEDURE_VERSION):
                    params['developerInstructions'] += (' Para evaluar, preparar o solicitar una revisión de actualizaciones usa capsule_procedure. '
                        'La solicitud no autoriza ni ejecuta. La decisión exige revisión de la persona en Local; '
                        'no reemplaces esa decisión con shell, escalado ni un gestor alternativo.')
                if self.procedure_version in (3,capsule_observe.PROCEDURE_VERSION):
                    params['developerInstructions'] += (
                        ' Para evaluar rendimiento, almacenamiento, seguridad, estabilidad y conectividad usa '
                        'capsule_procedure con intent assess. Estas familias no permiten preparar ni solicitar '
                        'intervención desde Guía en esta revisión. No improvises un ejecutor ni solicites escalado.')
                if self.procedure_version == capsule_observe.PROCEDURE_VERSION:
                    params['developerInstructions'] += (
                        ' Si la persona pide preparar y dejar la actualización para su revisión, '
                        'usa prepare_review en una sola llamada. Una pregunta no solicita cambios ni revisión.')
                if self.observations_enabled:
                    params['developerInstructions'] += (
                        ' Para observar el sistema usa capsule_observe, también para la comprobación posterior. '
                        'Si falla o falta cobertura, explica el límite sin cambiar a shell elevada ni pedir acceso amplio. '
                        'Para una modificación que requiera revisión, presenta primero problema, objeto exacto, acción, '
                        'efecto esperado, riesgo y verificación. En la justificación nativa usa únicamente un objeto JSON '
                        'con claves problema, objeto, accion, efecto, riesgo y verificacion, con textos breves. '
                        'La revisión es por operación nativa. No pidas permisos para el turno completo. '
                        'Tras rechazo, no repitas ni cambies de ejecutor. Distingue autorización, ejecución y el '
                        'resultado de una lectura posterior del mismo objeto, nunca deduzcas reparación de exit 0.'
                    )
                else:
                    params['developerInstructions'] += (
                        ' Este hilo anterior no dispone de capsule_observe; conserva la conversación. '
                        'Para diagnóstico local, explica que se puede abrir un chat nuevo y evita pedir escalado para observar.'
                    )
                if resume:
                    params['threadId']=pointer['thread_id'];params['excludeTurns']=True;thread=await self.rpc('thread/resume',params);self.result['thread_resumed']=True
                else:
                    params['dynamicTools'] = [capsule_observe.SPEC, capsule_observe.PROCEDURE_SPEC]
                    thread=await self.rpc('thread/start',params)
                    self.result['thread_resumed']=False
                self.thread=thread['thread']['id'];self.result['model']=thread.get('model');self.result['effective_sandbox']=thread.get('sandbox');self.result['effective_approval_policy']=thread.get('approvalPolicy');self.result['effective_reviewer']=thread.get('approvalsReviewer')
                if thread.get('model')!='gpt-6.1-sol' or thread.get('approvalPolicy')!='on-request' or thread.get('approvalsReviewer')!='user' or thread.get('sandbox',{}).get('type')!='workspaceWrite' or thread.get('sandbox',{}).get('writableRoots')!=[] or thread.get('thread',{}).get('cwd')!=str((Path.home()/'.local/share/capsule-agent/workspace')) or thread.get('sandbox',{}).get('excludeSlashTmp') is not True or thread.get('sandbox',{}).get('excludeTmpdirEnvVar') is not True or thread.get('sandbox',{}).get('networkAccess') is not False:raise RuntimeError('native_permissions_mismatch')
                atomic(BASE/'native-thread.json',{'thread_id':self.thread,'since':self.continuity['since'],
                    'observation_tool_version':self.observation_version,
                    'procedure_tool_version':self.procedure_version if self.procedures_enabled else None})
                self.effective=thread;self.loaded_since=self.continuity['since'];self.memory_delivery=None
            else:self.result.update(thread_resumed=True,model=self.effective['model'],effective_sandbox=self.effective['sandbox'],effective_approval_policy=self.effective['approvalPolicy'],effective_reviewer=self.effective['approvalsReviewer'])
            self.timing['thread_ready'] = time.monotonic_ns()
            if self.cancel.is_set():raise InterruptedError('cancelled_before_turn')
            self.awaiting_turn=True
            turn_input,self.result['memory']=memory_input(self.prompt,self.memory_delivery)
            # Serialized turns: provisional until RPC success; failures clear it below.
            # Set before awaiting so a native compaction event cannot be overwritten.
            self.memory_delivery=self.result['memory'].copy()
            self.timing['turn_requested'] = time.monotonic_ns()
            turn=await self.rpc('turn/start',{'threadId':self.thread,'input':turn_input,'model':'gpt-6.1-sol','effort':'low'})
            self.timing['turn_acknowledged'] = time.monotonic_ns()
            if self.turn not in (None,turn['turn']['id']):raise RuntimeError('native_turn_mismatch')
            self.turn=turn['turn']['id'];self.awaiting_turn=False
            if not self.done.is_set():self.status('waiting_approval' if self.approvals else 'working','Codex está trabajando')
            shutdown_at=None
            while not self.done.is_set():
                if self.closed.is_set():raise RuntimeError('native_transport_closed')
                if self.shutdown.is_set():
                    shutdown_at=shutdown_at or time.monotonic()
                    if time.monotonic()-shutdown_at>8:raise RuntimeError('native_interrupt_unconfirmed')
                if self.cancel.is_set() and not self.interrupt_sent:
                    self.interrupt_sent=True;await self.rpc('turn/interrupt',{'threadId':self.thread,'turnId':self.turn})
                await asyncio.sleep(.1)
        except InterruptedError:
            self.memory_delivery=None
            self.state='cancelled';self.text='Petición cancelada antes de iniciar el turno.'
        except Exception as exc:
            self.memory_delivery=None
            self.state='failed';self.result['error_type']=type(exc).__name__;self.result['error_code']=str(exc) if re.fullmatch('[a-z_:0-9-]{1,100}',str(exc)) else 'native_client_failed'
            if self.result['error_code'] == 'local_operating_mode':
                self.text = 'La petición no se envió porque cambió el modo de operación.'
            elif not self.text:
                self.text='No se pudo completar la petición de Codex: '+self.result['error_code']+'.'
            if self.turn and not self.done.is_set() and not self.closed.is_set():
                try:await self.rpc('turn/interrupt',{'threadId':self.thread,'turnId':self.turn})
                except Exception:self.shutdown.set()
                # An unconfirmed terminal state cannot be reused safely.
                self.shutdown.set()
        finally:
            self.done.set();self.cancel.set()
            if self.thread and not self.closed.is_set():
                try:
                    cursor=None
                    while True:
                        page=await self.rpc('thread/backgroundTerminals/list',{'threadId':self.thread,'cursor':cursor})
                        for terminal in page['data']:
                            key=(self.thread,terminal['itemId'])
                            if key in self.processes:self.processes[key]['process_id']=terminal['processId']
                        cursor=page.get('nextCursor')
                        if not cursor:break
                except Exception:self.result['terminal_inventory_unavailable']=True
            if self.handlers:await asyncio.gather(*list(self.handlers),return_exceptions=True)
            if not self.text:self.text='Turno interrumpido sin respuesta textual.' if self.state=='cancelled' else 'Codex terminó sin respuesta textual.'
            self.result['operations']=[op for op in self.operations.values() if op['request_id']==self.request]
            self.result.update(thread_id=self.thread,turn_id=self.turn,state=self.state,answer=self.text,total_seconds=round(time.monotonic()-self.clock,3),continuity=self.continuity,background_processes=[v for v in self.processes.values() if v['request_id']==self.request])
            self.result['result_delivery']={'continuity_sha256':digest(self.continuity),'result_sha256':digest({'request_id':self.request,'state':self.state,'answer':self.text})}
            self.timing['receipt_write_started'] = time.monotonic_ns()
            self.result['timing'] = dict(clock='CLOCK_MONOTONIC', boot_id=self.boot_id,
                                         session=self.session_timing.copy(), request=self.timing.copy())
            self.persist_result(self.result);self.saved.add(self.request)
            with db:db.execute('UPDATE tasks SET updated=?,state=?,answer=? WHERE id=?',(time.time(),self.state,self.text,self.request))
            db.close();self.status(self.state,'Turno interrumpido; proceso nativo todavía activo' if self.state=='cancelled' and self.processes else 'Turno finalizado; proceso nativo todavía activo' if self.processes else 'Turno nativo finalizado; resultado no verificado independientemente')
    async def serve(self,session):
        self.session_id=session;self.loaded_since=None;task=None
        try:
            loop=asyncio.get_running_loop();loop.add_signal_handler(signal.SIGUSR1,lambda:self.cancel.set())
            for sig in (signal.SIGTERM,signal.SIGINT):loop.add_signal_handler(sig,self.shutdown.set)
            # Holding chat.lock excludes another owner; discard unsent input, never replay it.
            INBOX.unlink(missing_ok=True)
            self.session_status('starting')
            codex_home = Path.home()/'.codex'
            codex_home.mkdir(mode=0o700, parents=True, exist_ok=True)
            env=dict(os.environ);env['CODEX_HOME']=str(codex_home);env['RUST_LOG']='off'
            for key in list(env):
                if key.startswith(('CAPSULE_GUI_','CAPSULE_EXISTING_AUTH','CAPSULE_SUPERVISED_HUD','CAPSULE_HUD_TEST')):env.pop(key,None)
            self.session_timing['spawn_requested'] = time.monotonic_ns()
            self.p=await asyncio.create_subprocess_exec(*command(),cwd=str((Path.home()/'.local/share/capsule-agent/workspace')),env=env,stdin=asyncio.subprocess.PIPE,stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.DEVNULL,start_new_session=True,limit=FRAME_LIMIT)
            self.session_timing['spawned'] = time.monotonic_ns()
            task=asyncio.create_task(self.reader())
            await self.rpc('initialize',{'clientInfo':{'name':'capsule_native_client','title':'Aurvi Mind','version':'1'},'capabilities':{'experimentalApi':True}})
            self.session_timing['initialized'] = time.monotonic_ns()
            await self.send({'method':'initialized','params':{}})
            account=await self.rpc('account/read',{'refreshToken':False})
            self.session_timing['account_read'] = time.monotonic_ns()
            if account.get('account') is None:
                self.session_status('not_authenticated')
                return 0
            self.session_status('ready')
            while not self.shutdown.is_set() and not self.closed.is_set():
                entry=read(INBOX,{})
                if entry.get('session_id')!=session:
                    await asyncio.sleep(.1);continue
                INBOX.unlink(missing_ok=True)
                request=entry.get('request_id','');prompt=entry.get('prompt','')
                if not re.fullmatch('[a-zA-Z0-9-]{1,120}',request) or not isinstance(prompt,str) or not prompt.strip() or len(prompt)>1000000:continue
                if (BASE/'receipts'/(request+'.json')).exists():continue
                self.mode_revision = entry.get('mode_revision', '')
                try:
                    require_ai_mode(self.mode_revision)
                except RuntimeError:
                    atomic(BASE/'receipts'/(request+'.json'), {
                        'session_id': session, 'request_id': request, 'state': 'cancelled',
                        'answer': 'La petición no se envió porque cambió el modo de operación.',
                    })
                    continue
                self.session_status('busy')
                turn_task=asyncio.create_task(self.run_turn(prompt,request))
                while not turn_task.done():
                    if self.shutdown.is_set():self.cancel.set()
                    await asyncio.sleep(.05)
                await turn_task
                if self.closed.is_set():break
                self.session_status('ready')
            return 0
        finally:
            self.session_status('closing');self.cancel.set();self.done.set()
            if self.handlers:await asyncio.gather(*list(self.handlers),return_exceptions=True)
            if self.p and self.p.returncode is None:
                # Explicit session close only: terminate native terminals, then close the connection.
                for thread in {key[0] for key in self.owners}:
                    if not self.closed.is_set():
                        try:
                            cursor=None
                            while True:
                                page=await self.rpc('thread/backgroundTerminals/list',{'threadId':thread,'cursor':cursor})
                                for terminal in page['data']:
                                    reply=await self.rpc('thread/backgroundTerminals/terminate',{'threadId':thread,'processId':terminal['processId']})
                                    key=(thread,terminal['itemId']);owner=self.owners.get(key)
                                    if reply.get('terminated'):
                                        self.processes.pop(key,None)
                                        if owner:
                                            owner.setdefault('session_close_terminations',[]).append({'item_id':terminal['itemId'],'process_id':terminal['processId'],'native_reply':reply,'exit_code':None})
                                            owner['background_processes']=[v for v in self.processes.values() if v['request_id']==owner['request_id']]
                                            self.persist_result(owner)
                                cursor=page.get('nextCursor')
                                if not cursor:break
                            await self.rpc('thread/backgroundTerminals/clean',{'threadId':thread})
                        except Exception:pass
                self.p.stdin.close()
                try:await asyncio.wait_for(self.p.wait(),3)
                except TimeoutError:
                    self.p.terminate()
                    try:await asyncio.wait_for(self.p.wait(),3)
                    except TimeoutError:self.p.kill();await self.p.wait()
            if task:task.cancel();await asyncio.gather(task,return_exceptions=True)
            self.session_status('closed')
            if self.request:self.status(detail='Sesión nativa cerrada; terminales terminadas' if not self.processes else 'Sesión cerrada; finalización de procesos sin confirmar')

def submit(session,prompt,request):
    if not re.fullmatch('[a-zA-Z0-9-]{1,120}',session) or not re.fullmatch('[a-zA-Z0-9-]{1,120}',request) or not prompt or len(prompt)>1000000:raise ValueError('invalid_request')
    with open(BASE/'native-submit.lock','a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        deadline=time.monotonic()+15
        while session_record(session).get('state')!='ready':
            if session_record(session).get('state')=='busy' and read(STATUS,{}).get('state') not in TERMINAL:raise RuntimeError('native_session_busy')
            if time.monotonic()>deadline:raise RuntimeError('native_session_unavailable')
            time.sleep(.1)
        if session_record(session).get('state')!='ready':raise RuntimeError('native_session_busy')
        path=BASE/'receipts'/(request+'.json')
        if path.exists() or INBOX.exists():raise RuntimeError('native_request_already_submitted')
        mode_revision = require_ai_mode()
        setup = setup_read()
        if setup['provider'] is not None and (setup['provider'] != 'codex' or setup['ai_enabled'] is not True):
            raise RuntimeError('codex_disabled_for_new_requests')
        atomic(INBOX,{'session_id':session,'request_id':request,'prompt':prompt,'mode_revision':mode_revision})
        while True:
            value=read(path,{})
            if value.get('session_id')==session and value.get('state') in TERMINAL:
                print(value['answer'],flush=True)
                return 0 if value['state']=='completed' else 130 if value['state']=='cancelled' else 1
            if not session_record(session):raise RuntimeError('native_session_closed')
            time.sleep(.1)

async def one_shot(prompt,request):
    require_ai_mode()
    # Compatibility for HUD instances already loaded before the QML update.
    # Uses the same transport; only a newly loaded HUD owns a persistent session.
    client=Client('','');session='compat-'+uuid.uuid4().hex
    serve=asyncio.create_task(client.serve(session))
    try:
        while read(SESSION,{}).get('state')!='ready' or read(SESSION,{}).get('session_id')!=session:
            if serve.done():await serve;raise RuntimeError('native_session_unavailable')
            await asyncio.sleep(.05)
        return await asyncio.to_thread(submit,session,prompt,request)
    finally:
        client.shutdown.set();await serve

async def account_server():
    if not codex_cli_available():
        raise RuntimeError('codex_app_server_unavailable')
    client=Client('', 'account-check')
    client.login_completed = asyncio.Event()
    client.login_result = None
    codex_home = Path.home()/'.codex'
    codex_home.mkdir(mode=0o700, parents=True, exist_ok=True)
    env=dict(os.environ)
    env['CODEX_HOME']=str(codex_home)
    env['RUST_LOG']='off'
    for key in list(env):
        if key.startswith(('CAPSULE_GUI_','CAPSULE_EXISTING_AUTH','CAPSULE_SUPERVISED_HUD','CAPSULE_HUD_TEST')):
            env.pop(key,None)
    workspace = Path.home()/'.local/share/capsule-agent/workspace'
    workspace.mkdir(parents=True, mode=0o700, exist_ok=True)
    client.p=await asyncio.create_subprocess_exec(
        *command(),cwd=str((Path.home()/'.local/share/capsule-agent/workspace')),env=env,stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.DEVNULL,
        start_new_session=True,limit=FRAME_LIMIT)
    reader=asyncio.create_task(client.reader())
    try:
        await client.rpc('initialize',{'clientInfo':{'name':'capsule_native_client','title':'Aurvi Mind · configuración','version':'1'},'capabilities':{'experimentalApi':True}})
        await client.send({'method':'initialized','params':{}})
        return client,reader
    except BaseException:
        await close_account_server(client,reader)
        raise

async def close_account_server(client,reader):
    if client.p and client.p.returncode is None:
        try:
            client.p.stdin.close()
            await asyncio.wait_for(client.p.wait(),3)
        except Exception:
            try:client.p.terminate()
            except ProcessLookupError:pass
            try:await asyncio.wait_for(client.p.wait(),3)
            except Exception:
                try:client.p.kill()
                except ProcessLookupError:pass
                await client.p.wait()
    reader.cancel()
    await asyncio.gather(reader,return_exceptions=True)

async def codex_account_status():
    current=read(SESSION,{})
    if current.get('state')=='ready' and alive(current):
        return {'ok':True,'provider':'codex','state':'authenticated','authenticated':True,'source':'existing-app-server'}
    client,reader=await account_server()
    try:
        account=await client.rpc('account/read',{'refreshToken':False})
        authenticated=isinstance(account,dict) and account.get('account') is not None
        return {'ok':True,'provider':'codex','state':'authenticated' if authenticated else 'not_authenticated','authenticated':authenticated,'source':'codex-app-server'}
    finally:
        await close_account_server(client,reader)

async def codex_account_login():
    before=await codex_account_status()
    if before.get('authenticated'):
        return before
    client,reader=await account_server()
    try:
        started=await client.rpc('account/login/start',{'type':'chatgpt'})
        auth_url=started.get('authUrl')
        login_id=started.get('loginId')
        if not isinstance(auth_url,str) or not isinstance(login_id,str):
            raise RuntimeError('native_login_response_invalid')
        from urllib.parse import urlsplit
        parsed=urlsplit(auth_url)
        if parsed.scheme!='https' or parsed.hostname not in {'auth.openai.com','chatgpt.com','openai.com'}:
            raise RuntimeError('native_login_url_rejected')
        opener=await asyncio.create_subprocess_exec('xdg-open',auth_url,stdin=asyncio.subprocess.DEVNULL,stdout=asyncio.subprocess.DEVNULL,stderr=asyncio.subprocess.DEVNULL,start_new_session=True)
        try:await asyncio.wait_for(opener.wait(),8)
        except TimeoutError:pass
        await asyncio.wait_for(client.login_completed.wait(),300)
        result=client.login_result or {}
        if not result.get('success'):
            return {'ok':True,'provider':'codex','state':'not_authenticated','authenticated':False,'reason':'login_not_completed'}
        account=await client.rpc('account/read',{'refreshToken':False})
        authenticated=isinstance(account,dict) and account.get('account') is not None
        return {'ok':authenticated,'provider':'codex','state':'authenticated' if authenticated else 'error','authenticated':authenticated,'source':'codex-app-server','error':None if authenticated else 'account_not_confirmed'}
    except TimeoutError:
        return {'ok':True,'provider':'codex','state':'not_authenticated','authenticated':False,'reason':'login_wait_expired'}
    finally:
        await close_account_server(client,reader)

def setup_read():
    value=read(SETUP,{})
    if not isinstance(value,dict) or value.get('version')!=1:
        value=SETUP_DEFAULT.copy()
    result=SETUP_DEFAULT.copy()
    for key in ('welcome_completed','ai_enabled','provider','ollama_model','codex_state'):
        if key in value:result[key]=value[key]
    result['show_settings_once']=value.get('show_settings_once') is True
    if not isinstance(result['welcome_completed'],bool) or result['ai_enabled'] not in (True, False, None):
        result=SETUP_DEFAULT.copy()
    if result['provider'] not in ('none','codex','ollama','opencode'):
        result['provider']=None;result['ai_enabled']=None
    if not isinstance(result['ollama_model'],str) or len(result['ollama_model'])>160:
        result['ollama_model']='';result['ai_enabled']=False
    if result['codex_state'] not in ('unknown','authenticated','not_authenticated','error'):
        result['codex_state']='unknown'
    return result

def mode_snapshot():
    path = BASE / 'operating-mode.json'
    try:
        record = json.loads(path.read_text())
    except FileNotFoundError:
        setup = setup_read()
        configured = setup['ai_enabled'] is True and setup['provider'] in ('codex', 'ollama')
        return ('ai' if configured else 'local', 'default')
    except (OSError, ValueError):
        return 'local', ''
    if isinstance(record, dict) and record.get('version') == 1 and record.get('mode') == 'ai':
        revision = record.get('revision')
        if isinstance(revision, str) and re.fullmatch('[0-9a-f]{32}', revision):
            return 'ai', revision
    return 'local', ''


def operating_mode():
    return mode_snapshot()[0]


def require_ai_mode(expected_revision=None):
    mode, revision = mode_snapshot()
    if mode != 'ai' or (expected_revision is not None and expected_revision != revision):
        raise RuntimeError('local_operating_mode')
    return revision


def mode_control(args):
    if args == ['--mode-read']:
        return {'ok': True, 'mode': operating_mode()}
    if len(args) != 2 or args[0] != '--mode-set' or args[1] not in ('local', 'ai'):
        return {'ok': False, 'error': 'invalid_operating_mode'}
    # Independent of the submit lock, which stays held until a turn finishes.
    with open(BASE / 'operating-mode.lock', 'a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        atomic(BASE / 'operating-mode.json', {'version': 1, 'mode': args[1], 'revision': uuid.uuid4().hex})
    return {'ok': True, 'mode': args[1]}


def ollama_models():
    # Direct loopback HTTP only: no proxies, redirects, model execution or downloads.
    conn=http.client.HTTPConnection('127.0.0.1',11434,timeout=2)
    try:
        conn.request('GET','/api/tags',headers={'Accept':'application/json'})
        response=conn.getresponse()
        if response.status!=200:raise RuntimeError('ollama_unavailable')
        raw=response.read(1024*1024+1)
        if len(raw)>1024*1024:raise ValueError('ollama_response_too_large')
        data=json.loads(raw)
        records=data.get('models',[]) if isinstance(data,dict) else []
        models=[]
        for item in records:
            if not isinstance(item,dict):continue
            name=item.get('name')
            if not isinstance(name,str) or not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._:/-]{0,159}',name) or name.endswith(':cloud'):continue
            models.append({'name':name,'size_bytes':item.get('size') if isinstance(item.get('size'),int) else None})
        try:available_memory=os.sysconf('SC_PAGE_SIZE')*os.sysconf('SC_AVPHYS_PAGES')
        except (ValueError,OSError,AttributeError):available_memory=None
        return {'ok':True,'provider':'ollama','connected':True,'models':models,
                'resources':{'available_memory_bytes':available_memory,
                             'note':'Memoria disponible observada ahora; no predice memoria máxima del modelo ni compatibilidad de hardware.'},
                'source':'127.0.0.1:11434/api/tags','inferences':0}
    finally:conn.close()

def ollama_chat(model,request_id,messages_json):
    if not re.fullmatch('[a-zA-Z0-9-]{1,120}',request_id):raise ValueError('invalid_request')
    if not re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._:/-]{0,159}',model) or model.endswith(':cloud'):
        raise ValueError('ollama_model_rejected')
    messages=json.loads(messages_json)
    if not isinstance(messages,list) or not messages or len(messages)>20:raise ValueError('invalid_messages')
    cleaned=[];total=0
    for entry in messages:
        if not isinstance(entry,dict) or set(entry)!={'role','content'} or entry['role'] not in ('user','assistant') or not isinstance(entry['content'],str) or not entry['content'] or len(entry['content'])>24000:
            raise ValueError('invalid_messages')
        total+=len(entry['content']);cleaned.append(entry)
    if total>80000 or cleaned[-1]['role']!='user':raise ValueError('invalid_messages')
    mode_revision = require_ai_mode()
    available=ollama_models()['models']
    if model not in {item['name'] for item in available}:raise ValueError('ollama_model_not_installed')
    payload={'model':model,'stream':False,'messages':[{'role':'system','content':'Eres Aurvi Mind en modo Ollama local. Ofreces conversación de texto solamente. No tienes herramientas ni puedes observar, consultar, cambiar o ejecutar acciones en el sistema. Distingue lo que sabes de lo que no puedes verificar.'}]+cleaned}
    body=json.dumps(payload,ensure_ascii=False,separators=(',',':')).encode()
    conn=http.client.HTTPConnection('127.0.0.1',11434,timeout=180)
    try:
        require_ai_mode(mode_revision)
        conn.request('POST','/api/chat',body=body,headers={'Content-Type':'application/json','Accept':'application/json'})
        response=conn.getresponse()
        raw=response.read(4*1024*1024+1)
        if len(raw)>4*1024*1024:raise ValueError('ollama_response_too_large')
        if response.status!=200:raise RuntimeError('ollama_request_failed')
        value=json.loads(raw);answer=value.get('message',{}).get('content') if isinstance(value,dict) else None
        if not isinstance(answer,str) or not answer.strip():raise RuntimeError('ollama_empty_response')
        return {'ok':True,'request_id':request_id,'provider':'ollama','model':model,'answer':answer.strip(),'inferences':1,'tools':0,'capability':'chat-only'}
    finally:conn.close()

def apply_provider(provider, model):
    if provider not in ('none', 'codex', 'ollama') or (provider != 'ollama' and model):
        raise ValueError('provider_not_available')
    with open(BASE/'native-submit.lock', 'a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if INBOX.exists() or session_record(read(SESSION, {}).get('session_id', '')).get('state') == 'busy':
            raise RuntimeError('native_session_busy')
        current = setup_read()
        if provider == 'codex':
            if not asyncio.run(codex_account_status()).get('authenticated'):
                raise ValueError('codex_authentication_required')
            current['codex_state'] = 'authenticated'
        if provider == 'ollama' and model not in {item['name'] for item in ollama_models()['models']}:
            raise ValueError('ollama_model_required')
        current.update(provider=provider, ai_enabled=provider != 'none',
                       ollama_model=model, welcome_completed=True)
        atomic(SETUP, current)
        return {'ok': True, 'setup': current}

def settings_launch_flag(request=False):
    with open(BASE/'native-submit.lock', 'a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        current = setup_read()
        pending = current.get('show_settings_once') is True
        if request != pending:
            current['show_settings_once'] = request
            atomic(SETUP, current)
        return pending


def show_settings():
    target = '/usr/bin/plasmawindowed'
    if not Path(target).is_file():
        raise RuntimeError('plasmawindowed_unavailable')
    subprocess.Popen([target, 'com.leza.capsuleai', 'capsule-welcome-setup'], stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True, close_fds=True)
    return {'ok': True, 'launched': True}


def control(args):
    op=args[0]
    if op=='--setup-read':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return {'ok':True,'setup':setup_read(),'mode':operating_mode()}
    if op == '--setup-provider' and len(args) == 3:
        return apply_provider(args[1], args[2])
    if op=='--ollama-models':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return ollama_models()
    if op=='--ollama-chat':
        require_ai_mode()
        if len(args)!=4:return {'ok':False,'error':'invalid_request'}
        with open(BASE/'native-submit.lock', 'a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            setup = setup_read()
            if setup['provider'] != 'ollama' or setup['ai_enabled'] is not True or setup['ollama_model'] != args[1]:
                raise RuntimeError('ollama_disabled_for_new_requests')
            return ollama_chat(args[1],args[2],args[3])
    if op=='--show-settings':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return show_settings()
    if op=='--take-launch-state':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return {'ok':True,'show_settings':settings_launch_flag()}
    if op=='--account-status':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return asyncio.run(codex_account_status())
    if op=='--account-login':
        if len(args)!=1:return {'ok':False,'error':'invalid_request'}
        return asyncio.run(codex_account_login())
    if op=='--disk-free':
        if len(args)!=1:return {'ok':False,'error':_aurvi_tr('La consulta local solo admite la partición /')}
        stat=os.statvfs('/')
        available=stat.f_bavail*stat.f_frsize
        if available<0:raise ValueError(_aurvi_tr('Espacio disponible inválido'))
        measured=time.time()
        return {'ok':True,'source':'local-statvfs','path':'/','available_bytes':available,'measured_at':measured,'inferences':0,'model_calls':0,'answer':_aurvi_tr('Medición local · sin Codex\n%s (/): %.1f GiB disponibles (%d bytes).\nMedido: %s. No se modificaron archivos.')%(_aurvi_tr('Sistema Live') if Path('/run/archiso').is_dir() else _aurvi_tr('Sistema instalado'),available/(1024**3),available,time.strftime('%Y-%m-%d %H:%M:%S %Z',time.localtime(measured)))}
    if op == '--local-action' and args[1:2] == ['resources-open-vigia']:
        return open_resource_vigia(args[2:])
    if op == '--local-action' and args[1:2] == ['resources-vigia-status']:
        return resource_vigia_status(args[2:])
    if op == '--local-action' and args[1:2] == ['io-verify']:
        aid=args[2] if len(args)>2 else ''
        try:
            if len(args)!=4 or not re.fullmatch('[a-zA-Z0-9-]{1,120}',aid) or len(args[3])>320:
                raise ValueError('invalid verification')
            sys.path.insert(0,str(ROOT.parent/'actions'))
            from capsule_actions import ActionRequest,dispatch_observation
            return dispatch_observation(ActionRequest('system.resources.verify',json.loads(args[3]),aid,'offline-hud')).to_dict()
        except (OSError,ValueError,ImportError):
            return {'status':'NOT_AVAILABLE','action':'system.resources.verify','request_id':aid,
                    'answer':_aurvi_tr('No se pudo verificar la recuperación localmente.')}
    if op == '--local-action' and args[1:2] == ['process-diagnosis']:
        return process_diagnosis(args[2:])
    if op == '--local-action' and args[1:2] == ['service-diagnosis']:
        action = 'system.service.diagnosis'
        request_id = args[2] if len(args) > 2 else ''
        try:
            if (len(args) != 4 or not re.fullmatch('[a-zA-Z0-9-]{1,120}', request_id)
                    or len(args[3]) > 512):
                raise ValueError('invalid_request')
            params = json.loads(args[3])
            if not isinstance(params, dict):
                raise ValueError('invalid_parameters')
            capsule_observe.validate_episode(params)
            result = asyncio.run(local_observation(
                {'request_id': request_id, 'parameters': params}, 8, diagnosis=True,
            ))
            if result.get('action') == action and result.get('request_id') == request_id:
                return result
        except (OSError, ValueError, TimeoutError):
            pass
        return {'status': 'NOT_AVAILABLE', 'action': action, 'request_id': request_id,
                'answer': _aurvi_tr('No se pudo completar el diagnóstico local.')}
    if op == '--local-action' and args[1:2] == ['update-review'] and len(args)==3:
        return {'ok':True,'status':'SUCCESS','action':'system.updates','request_id':args[2],
                'source':{'provider':'capsule.updates','cached':True},'answer':update_review()}
    if op=='--local-action':
        if len(args)!=3 or not re.fullmatch('[a-zA-Z0-9-]{1,120}',args[2]):
            return {'ok':False,'status':'INVALID_REQUEST','error':_aurvi_tr('Consulta local no válida.')}
        if args[1] in ('cpu', 'gpu'):
            return local_platform_observation(args[1], args[2])
        if args[1] == 'energy':
            return local_energy_observation(args[2])
        # Fixed HUD identifiers map only to existing, read-only typed Actions.
        actions={
            'memory':('system.memory',{'include_swap':False}),
            'disk':('system.disk',{'scope':'root'}),
            'disk-breakdown':('system.disk.breakdown',{'mount':'/'}),
            'network':('system.network',{}),
            'temperature':('system.temperature',{}),
            'resource-pressure':('system.resources',{}),
            'memory-processes':('system.processes',{'scope':'user','sort':'rss','limit':8,'sample_ms':200}),
            'uptime':('system.uptime',{}),
            'services-failed':('system.services.failed',{'scope':'both'}),
        }
        is_status = args[1] == 'status'
        selected=actions.get(args[1])
        if selected is None and not is_status:
            return {'ok':False,'status':'NOT_AVAILABLE','error':_aurvi_tr('Consulta local no disponible.')}
        actions_dir=Path('/usr/lib/capsule/actions')
        if not (actions_dir/'capsule_actions.py').is_file():
            return {'ok':False,'status':'NOT_AVAILABLE','action':'system.status' if is_status else selected[0],
                    'request_id':args[2],'error':_aurvi_tr('Banco local no disponible.')}
        path=str(actions_dir)
        if path not in sys.path:sys.path.insert(0,path)
        try:
            from capsule_actions import ActionRequest,dispatch
            if is_status:
                checks = [
                    ('system.uptime', {}),
                    ('system.memory', {'include_swap': True}),
                    ('system.disk', {'scope': 'root'}),
                    ('system.resources', {}),
                    actions['services-failed'],
                ]
                lines = [_aurvi_tr('Estado del sistema')]
                services_checked = False
                for action, parameters in checks:
                    result = dispatch(ActionRequest(action, parameters, request_id=args[2],
                                                    origin='offline-hud', schema_version=1)).to_dict()
                    if action != 'system.services.failed':
                        lines.append(result['answer'])
                        continue
                    data = result.get('data') or {}
                    if result['status'] != 'SUCCESS' or set(data.get('scopes', [])) != {'system', 'user'}:
                        lines.append(_aurvi_tr('Servicios fallidos: no se pudieron comprobar ambos ámbitos.'))
                        continue
                    services_checked = True
                    for scope, label in (('system', _aurvi_tr('Sistema')), ('user', _aurvi_tr('Usuario'))):
                        units = [row['unit'] for row in data['services'] if row['scope'] == scope]
                        lines.append(_aurvi_tr('Servicios fallidos · {p0}: ').format(p0=label) + (', '.join(units) if units else _aurvi_tr('ninguno')))
                lines.append('Kernel: ' + os.uname().release)
                return {'status': 'SUCCESS', 'action': 'system.status', 'request_id': args[2],
                        'answer': '\n'.join(lines), 'data': {'services_checked': services_checked},
                        'source': {'provider': 'capsule-local-status', 'cached': False, 'stale': False,
                                   'observed_at': time.time()}}
            request=ActionRequest(selected[0],selected[1],request_id=args[2],origin='offline-hud',schema_version=1)
            result=dispatch(request).to_dict()
            if args[1] == 'resource-pressure':
                result['source'] = {'provider': 'Capsule Senses', 'cached': True}
                if result['status'] == 'SUCCESS':
                    result['answer'] = explain_resource_snapshot(result['data'], result['answer'])
            if args[1] == 'network' and result['status'] == 'SUCCESS':
                data = result['data']
                connected = data['connected']
                result['data'] = {'connected':connected}
                result['answer'] = (_aurvi_tr('NetworkManager indica conexión local activa.') if connected else
                                    _aurvi_tr('NetworkManager no indica conexión local activa.'))
                result['answer'] += _aurvi_tr('\nEsta comprobación no mide acceso a Internet ni calidad del enlace.')
            if args[1] == 'memory' and result['status'] == 'SUCCESS':
                result['answer'] += '\n' + present_pressure_signal('memory', _aurvi_tr('memoria'))
            if args[1] == 'disk-breakdown' and result['status'] == 'SUCCESS':
                scope = result['data']['coverage']
                state = _aurvi_tr('parcial') if scope == 'partial' else _aurvi_tr('completa para el recorrido permitido')
                result['answer'] = _aurvi_tr('Revisión de espacio en /: cobertura {p0}.\n').format(p0=state) + result['answer']
            if args[1]=='memory-processes' and result.get('status')=='SUCCESS':
                result['answer'] += _aurvi_tr('\nRSS incluye memoria compartida; no sumes estas cifras como memoria exclusiva de aplicaciones. Una lista de consumo no demuestra presión ni un fallo.')
            return result
        except Exception:
            return {'ok':False,'status':'NOT_AVAILABLE','action':'system.status' if is_status else selected[0],
                    'request_id':args[2],'answer':_aurvi_tr('Consulta local no disponible. No se contactó Codex.'),
                    'data':{},'source':{},'error':{'code':'LOCAL_ACTION_UNAVAILABLE'}}
    if op=='--close-session':
        value=session_record(args[1]) if len(args)==2 else {}
        if not value:return {'ok':False,'error':'Sesión nativa no disponible'}
        os.kill(value['pid'],signal.SIGTERM);return {'ok':True}
    if op=='--reconcile':
        status=read(STATUS,{})
        if not status or (len(args)>1 and status.get('request_id')!=args[1]):return {'ok':False}
        terminal=status.get('state') in TERMINAL
        mode='terminal' if terminal else 'active' if alive(status) else 'interrupted'
        if mode=='interrupted':status.update(state='interrupted',detail='El cliente nativo terminó sin cierre confirmado')
        return {'ok':True,'mode':mode,'status':status}
    if op=='--new-chat':
        with open(BASE/'native-submit.lock','a') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            if read(SESSION,{}).get('state')=='busy' and alive(read(SESSION,{})):return {'ok':False,'error':'Hay un turno activo'}
            atomic(BASE/'conversation.json',{'since':time.time()})
        return {'ok':True}
    if op=='--ui-history':
        offset=int(args[1]) if len(args)>1 else 0
        if not 0<=offset<=100000:raise ValueError('Página inválida')
        db=database()
        try:rows=db.execute('SELECT id,created,state,prompt,answer FROM tasks ORDER BY created DESC LIMIT 61 OFFSET ?',(offset,)).fetchall()
        finally:db.close()
        return {'ok':True,'tasks':[dict(zip(('id','created','state','prompt','answer'),r)) for r in rows[:60]],'next_offset':offset+60 if len(rows)>60 else None}
    if op in ('--ui-action','--permission'):
        path=request_path(args[1]);record=read(path,{})
        if not record:return {'ok':False,'error':'Solicitud nativa no disponible'}
        if op=='--ui-action':return dict(record,ok=True)
        if len(args) not in (3,4) or args[2] not in ('once','reject'):raise ValueError('Decisión inválida')
        with open(BASE/'native-decision.lock','a') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX);record=read(path,{})
            status=read(STATUS,{})
            if record.get('state')!='pending' or 'reply' in record or status.get('request_id')!=record.get('request_id') or not alive(status) or args[1] not in status.get('pending_actions',[]):return {'ok':False,'error':'Solicitud finalizada o ya contestada'}
            if args[2]=='once' and not record.get('allow_once'):return {'ok':False,'error':'Este tipo de solicitud no admite aprobación en este cliente'}
            answers=json.loads(args[3]) if len(args)==4 else None
            Client.response(record['method'],record['params'],args[2]=='once',answers)
            record.update(reply=args[2],answers=answers);atomic(path,record)
        return {'ok':True}
    if op=='--cancel-request':
        status=read(STATUS,{})
        if len(args)!=2 or status.get('request_id')!=args[1] or status.get('state') in TERMINAL or not alive(status):return {'ok':False,'error':'No hay una petición activa coincidente'}
        os.kill(status['pid'],signal.SIGUSR1);return {'ok':True}
    if op=='--ack-result':
        payload=json.loads(args[1]) if len(args)==2 and len(args[1])<1024 else {}
        hud_time = payload.pop('hud_monotonic_ns', None)
        if set(payload)!={'request_id','continuity_sha256','result_sha256'} or not isinstance(payload.get('request_id'),str) or not re.fullmatch('[a-zA-Z0-9-]{1,120}',payload['request_id']):return {'ok':False}
        path=BASE/'receipts'/(payload['request_id']+'.json');receipt=read(path,{})
        expected=receipt.get('result_delivery',{})
        if receipt.get('transport')!='codex-public-app-server' or any(payload[k]!=expected.get(k) for k in ('continuity_sha256','result_sha256')):return {'ok':False}
        ack_time = time.monotonic_ns()
        receipt['hud_reception'] = {'received_at': time.time(), **payload}
        timing = receipt.get('timing', {})
        earliest = timing.get('request', {}).get('request_started', ack_time)
        if (timing.get('boot_id') == Path('/proc/sys/kernel/random/boot_id').read_text().strip()
                and isinstance(hud_time, str) and re.fullmatch(r'[0-9]{1,19}', hud_time)
                and earliest <= int(hud_time) <= ack_time):
            receipt['hud_reception'].update(hud_monotonic_ns=int(hud_time),
                                            ack_write_started_ns=ack_time)
        atomic(path,receipt)
        status=read(STATUS,{})
        if status.get('request_id')==payload['request_id']:
            status.setdefault('result_delivery',{})['reception']='confirmed';atomic(STATUS,status);atomic(BASE/'status.json',status)
        return {'ok':True}

    return {'ok':False,'error':'Esta función local del Bridge anterior no forma parte del cliente nativo'}

def correlation_text(value, local_time):
    labels = {
        'ASSOCIATED_GROWTH': _aurvi_tr('Aumentos coincidentes de memoria'),
        'MULTIPLE_CANDIDATES': _aurvi_tr('Crecimiento en varios procesos muestreados'),
        'SYSTEM_DEGRADATION': _aurvi_tr('Ocupación elevada o ascendente de RAM'),
        'ISOLATED_GROWTH': _aurvi_tr('Crecimiento sin aumento de RAM coincidente en la muestra'),
        'STABLE': _aurvi_tr('Sin crecimiento sostenido ni señal de ocupación en las ventanas calificadas'),
        'INSUFFICIENT_EVIDENCE': _aurvi_tr('Evidencia insuficiente para correlacionar'),
    }
    if not value:
        return ''
    current = value['current']
    coverage = current['coverage']
    lines = [_aurvi_tr('Evidencias relacionadas'), _aurvi_tr('Cobertura actual: ') + labels[current['classification']]]
    if current.get('timestamp'):
        lines.append(local_time(current['timestamp']))
    if coverage:
        lines.append(_aurvi_tr('Anclas: {p0}; ventanas candidatas: {p1}; omitidas por reloj: {p2}; por identidad: {p3}; inventario no disponible: {p4}; inventario truncado: {p5}; presupuesto agotado: {p6}.').format(p0=coverage['anchors'], p1=coverage['candidates'], p2=coverage['omitted_clock'], p3=coverage['omitted_identity'], p4=coverage['unavailable'], p5='sí' if coverage['truncated'] else 'no', p6='sí' if coverage['budget_exhausted'] else 'no'))
    valid = value.get('last_valid')
    if valid:
        ev = valid['evidence']
        start, end = ev['system_window']
        lines.extend([_aurvi_tr('Última correlación válida ({p0}): ').format(p0=local_time(valid['timestamp']))
                      + labels[valid['classification']],
                      _aurvi_tr('RAM del sistema, {p0} a {p1}: {p2:.1f} % de ocupación; {p3:+.2f} puntos porcentuales.').format(p0=local_time(start), p1=local_time(end), p2=ev['memory_pct'], p3=ev['recent_delta_pct'])])
        for row in ev['processes']:
            if row['status'] != 'sustained_growth':
                continue
            lines.append(_aurvi_tr('PID {p0}, {p1} a {p2} ({p3} muestras): PSS {p4:+.2f} MiB, memoria privada {p5:+.2f} MiB; RAM del sistema {p6:+.2f} puntos porcentuales en la ventana común.').format(p0=row['pid'], p1=local_time(row['start']), p2=local_time(row['end']), p3=row['samples'], p4=row['growth_mib'], p5=row['metrics']['private']['growth_mib'], p6=row['system_delta_pct']))
    lines.append(_aurvi_tr('Alcance: procesos muestreados. La ocupación y la coincidencia temporal dejan sin determinar la causa, la existencia de una fuga, la presión efectiva y el impacto sobre el rendimiento.'))
    return '\n'.join(lines)


def present_pressure_signal(key, label):
    sys.path.insert(0, str(ROOT.parent))
    from capsule_resource_context import diagnostic_io_window, senses_context

    chance = senses_context() or {}
    width, _ = diagnostic_io_window(chance, {})
    signals = chance.get('signals')
    signal = signals.get(key) if isinstance(signals, dict) else None
    if width is None or not isinstance(signal, dict):
        return _aurvi_tr('Presión de {p0}: no hay una ventana vigente y comparable.').format(p0=label)
    percent = capsule_observe.number(signal.get('interval_pct'))
    state = {'high':_aurvi_tr('alta'), 'low':_aurvi_tr('baja'), 'intermediate':_aurvi_tr('intermedia')}.get(signal.get('state'))
    if percent is None or not 0 <= percent <= 100 or not state:
        return _aurvi_tr('Presión de {p0}: no hay una ventana vigente y comparable.').format(p0=label)
    return _aurvi_tr('Presión de {p0} {p1} en Senses: {p2:.1f} % de espera en {p3:.0f} s.').format(p0=label, p1=state, p2=percent, p3=width)


def local_energy_observation(request):
    result = {'action':'system.energy', 'request_id':request, 'status':'NOT_AVAILABLE',
              'answer':_aurvi_tr('Senses no tiene una lectura vigente de alimentación.')}
    try:
        sys.path.insert(0, str(ROOT.parent))
        from capsule_senses import DEFAULT_DIR, Store
        snapshot = Store(DEFAULT_DIR).read()
        power = (snapshot['observations'].get('power.source') or {})
        source = power.get('value') or {}
        on_battery = source.get('on_battery')
        if power.get('quality')!='KNOWN' or type(on_battery) is not bool:
            return result
        devices = (snapshot['observations'].get('power.devices') or {})
        details = devices.get('value') or {}
        rows = [row for row in (details.get('devices') or [])[:24]
                if row.get('role')=='SYSTEM_BATTERY' and row.get('present') is True]
        levels = [capsule_observe.number(row.get('percentage')) for row in rows]
        report = (_aurvi_tr('El equipo se alimenta de la batería.') if on_battery else
                  _aurvi_tr('UPower indica que el equipo no se alimenta de la batería.'))
        if len(levels)==1 and levels[0] is not None and 0 <= levels[0] <= 100:
            report += _aurvi_tr('\nCarga informada de la batería principal: {p0:.0f} %. No estima autonomía restante.').format(p0=levels[0])
        elif details.get('main_battery_present') is False and devices.get('quality')=='KNOWN':
            report += _aurvi_tr('\nNo se detectó batería principal. No se incluyen periféricos.')
        else:
            report += _aurvi_tr('\nFalta una lectura única y verificable de la carga principal.')
        return {**result, 'status':'SUCCESS', 'answer':report, 'data':{'on_battery':on_battery},
                'source':{'provider':'Capsule Senses · UPower', 'cached':True,
                          'observed_at':capsule_observe.number(power.get('observed_at'))}}
    except (OSError, ValueError, TypeError, KeyError, AttributeError, ImportError):
        return result


def local_platform_observation(kind, request):
    observation = capsule_observe.observe({'kind':kind})
    result = {'action':'system.' + kind, 'request_id':request, 'status':'NOT_AVAILABLE',
              'answer':_aurvi_tr('La observación local no está disponible.')}
    if observation.get('ok') is not True:
        return result
    data = observation['data']
    source = observation['source']
    if kind == 'cpu':
        one, five, fifteen = data['load_1_5_15']
        answer = _aurvi_tr('Carga media a 1, 5 y 15 min: {p0:.2f} / {p1:.2f} / {p2:.2f}.').format(p0=one, p1=five, p2=fifteen)
        answer += _aurvi_tr('\nCPU lógicas visibles: {p0}. La carga no equivale al porcentaje de CPU.').format(p0=data['logical_cpus'])
        answer += '\n' + present_pressure_signal('cpu', 'CPU')
    else:
        state = data['kwin_renderer_hint']
        answer = {'software':_aurvi_tr('KWin informó un renderizador por software.'),
                  'renderer_reported':_aurvi_tr('KWin informó un renderizador OpenGL.')}.get(
                      state,_aurvi_tr('KWin no aportó un renderizador verificable en esta consulta.'))
        answer += _aurvi_tr('\nDispositivos gráficos visibles: {p0}. El dato no certifica aceleración ni fluidez.').format(p0=len(data['devices']))
    return {**result, 'status':'SUCCESS', 'answer':answer, 'data':data,
            'source':{**source, 'cached':False, 'stale':False}}


def explain_resource_snapshot(snapshot, evidence):
    """Interpret the existing snapshot without creating an incident or attributing a cause."""
    sys.path.insert(0, str(ROOT.parent))
    from capsule_resource_context import diagnostic_io_window

    width, _ = diagnostic_io_window(snapshot, {})
    signals = snapshot['signals']
    io = signals['io']
    if width is None or io.get('state') not in ('low', 'intermediate', 'high'):
        return evidence + _aurvi_tr('\nFalta una ventana comparable de E/S. No se comprobó recuperación.')
    if io['state'] == 'high':
        impact = _aurvi_tr('La ventana acredita espera de E/S. No mide el efecto en una aplicación concreta.')
        advice = (_aurvi_tr('Si reconoces una operación en curso y está avanzando, déjala terminar. Consulta otra ventana después para comprobar si baja la espera.'))
    elif io['state'] == 'low':
        impact = _aurvi_tr('La espera de E/S fue baja en esta ventana. Una lectura aislada no confirma recuperación.')
        advice = ''
    else:
        impact = _aurvi_tr('La ventana de E/S es inconclusa. Comprueba otra medición si el síntoma persiste.')
        advice = ''
    return '\n'.join(filter(None, (impact, _aurvi_tr('Última ventana de Senses: {p0:.1f} s.').format(p0=width), evidence, advice)))


def process_diagnosis(args):
    request = args[0] if args else ''
    result = {'action': 'system.process.memory.diagnosis', 'request_id': request,
              'status': 'NOT_AVAILABLE', 'answer': _aurvi_tr('La revisión del diagnóstico ya no está disponible.')}
    try:
        if len(args) != 2 or not re.fullmatch('[a-zA-Z0-9-]{1,120}', request) or len(args[1]) > 512:
            return result
        choice = json.loads(args[1])
        incident = choice.get('incident', 'processes:memory')
        if incident not in ('processes:memory', 'memory', 'health:pulse', 'pressure:io'):
            return result
        selection = local_vigia_selection(incident, choice)
        row = selection['check']
        investigation = selection.get('investigation')
        if incident == 'health:pulse':
            reply = pulse_diagnosis(result, row)
            reply['data']['investigation'] = investigation
            return reply
        if incident == 'pressure:io':
            evidence = row['psi_avg60_pct']
            details = '\n'.join(_aurvi_tr('{p0}: {p1:.1f} % en la ventana de un minuto.').format(p0=label, p1=evidence[key])
                                for key, label in (('io',_aurvi_tr('PSI E/S full')),('cpu','PSI CPU some'),('memory',_aurvi_tr('PSI memoria some')))
                                if type(evidence.get(key)) in (int, float))
            sys.path.insert(0, str(ROOT.parent))
            from capsule_resource_context import diagnostic_io_window
            sensed = row.get('senses_resources') or {}
            width, detail = diagnostic_io_window(sensed, row.get('io_detail') or {})
            if width is not None:
                ratio = capsule_observe.number((sensed.get('signals') or {}).get('io',{}).get('interval_pct'))
                basis = 'PSI some' if (sensed.get('signals') or {}).get('io',{}).get('basis')=='io_some_and_device_queue' else 'PSI full'
                reading = f'{ratio:.2f} % ({basis}) en ' if ratio is not None and 0 <= ratio <= 100 else ''
                details += f'\nVentana Senses del episodio: {reading}{width:.1f} s.'
            if detail:
                coverage = 'recortada' if detail.get('truncated') else _aurvi_tr('limitada al UID de la sesión')
                details += f" Cobertura de procesos {coverage}; lecturas denegadas: {detail.get('denied', 0)}."
            else:
                details += _aurvi_tr('\nSin lista comparable de dispositivos y procesos en esa ventana.')
            devices='; '.join(_aurvi_tr('{p0}: cola media {p1:.2f}, {p2:.1f} MiB leídos y {p3:.1f} MiB escritos').format(p0=x['device'], p1=x['mean_queue'], p2=x['read_mib'], p3=x['write_mib'])
                              for x in detail.get('devices',[]))
            processes='; '.join(_aurvi_tr('{p0} (PID {p1}): {p2:.1f} MiB leídos y {p3:.1f} MiB de escritura contabilizada').format(p0=x['name'], p1=x['pid'], p2=x['read_mib'], p3=x['write_mib'])
                                for x in detail.get('processes',[]))
            if devices: details += '\nDispositivos con actividad: '+devices+'.'
            if processes: details += _aurvi_tr('\nProcesos visibles de tu usuario: ')+processes+'.'
            baseline = {k:sensed[k] for k in ('boot','epoch','observed_boottime')} if width is not None else None
            can_compare = baseline is not None
            impact=_aurvi_tr('La medición no indica qué causó la espera ni si se ralentizó una aplicación concreta. No demuestra una avería.')
            advice=(_aurvi_tr('Si reconoces una operación que sigue avanzando, déjala terminar.')
                    if detail else _aurvi_tr('Consulta una ventana posterior y comprueba su cobertura. Si aparece actividad por dispositivo, describe esa ventana y no identifica la causa del aviso inicial.'))
            if investigation and investigation.get('recurrent'):
                advice = (_aurvi_tr('Vigía registró otra ventana alta después de una baja comparable. Contrasta las ventanas guardadas y revisa si la tarea afectada sigue avanzando. Las mediciones no identifican una causa común.'))
            if can_compare:
                advice += _aurvi_tr(' Después, pulsa «Comprobar recuperación» para ver si bajó la espera.')
            else:
                advice += _aurvi_tr(' Vigía seguirá comprobándolo.')
            technical='\n'.join(text for text in (row['message'], details, row.get('uncertainty'), row.get('recommendation')) if text)
            presentation = dict(title=_aurvi_tr('El equipo tuvo que esperar al leer o guardar datos'),
                                summary=_aurvi_tr('Durante parte de la medición hubo tareas detenidas mientras esperaban datos.'),
                                current=(_aurvi_tr('Capsule comprobó la espera localmente. Esta ficha describe el momento del aviso; aún no confirma que haya pasado.')),
                                impact=impact, recommendation=advice, evidence=technical)
            return {**result,'status':'SUCCESS','answer':row['message'],'data':{
                'episode':row.get('episode_id'),'revision':row.get('episode_revision'),'presentation':presentation,
                'investigation':investigation, 'verify_baseline':baseline if can_compare else None}}

        if incident == 'processes:memory' and not row.get('processes'):
            return result
        sys.path.insert(0, str(ROOT.parent))
        from process_evidence import availability
        def local_time(stamp):
            return time.strftime('%Y-%m-%d %H:%M:%S %Z', time.localtime(stamp))
        current, details = [], []
        related = correlation_text(row.get('correlation'), local_time)
        for member in row.get('processes', {}).values():
            subject = member['subject']
            if subject['uid'] != os.getuid():
                return result
            pid = subject['pid']
            name = ''.join(c for c in member['name'] if c.isprintable())
            label = f'{name} (PID {pid})'
            present = availability(pid, subject['start_ticks'], subject['uid'], subject['boot_id'])
            availability_text = {'present': _aurvi_tr('sigue disponible'), 'ended': _aurvi_tr('la ejecución terminó'),
                                 'unknown': _aurvi_tr('disponibilidad desconocida')}[present]
            measurement = {'measured': _aurvi_tr('crecimiento observado en el último ciclo'),
                           'monitoring': _aurvi_tr('última ventana sin crecimiento sostenido'),
                           'unknown': _aurvi_tr('cobertura reciente desconocida')}[member['coverage']]
            current.append(f'{label}: {availability_text}; {measurement}.')
            metrics = member['metrics']
            values = ' · '.join(f"{label}: {metrics[key]['growth_mib']:+.2f} MiB, "
                                f"{metrics[key]['rate_mib_min']:+.2f} MiB/min"
                                for key, label in (('pss', 'PSS'), ('private', _aurvi_tr('Memoria privada'))))
            detail = member.get('memory_detail') or {}
            snapshot = ' · '.join(f"{title}: {detail[key]:.2f} MiB"
                                  for key, title in (('pss_mib', 'PSS'), ('private_mib', _aurvi_tr('Privada residente')),
                                                     ('shared_pss_mib', _aurvi_tr('Compartida proporcional')),
                                                     ('swap_mib', 'Swap'), ('swap_pss_mib', _aurvi_tr('Swap proporcional')))
                                  if type(detail.get(key)) in (int, float) and 0 <= detail[key] < 10**9)
            if detail.get('swap_mib') is None:
                snapshot += (' · ' if snapshot else '') + _aurvi_tr('Swap de la ejecución sin cobertura')
            desktop = member.get('desktop_id')
            if isinstance(desktop, str) and re.fullmatch(r'[a-zA-Z0-9_.-]{1,120}', desktop):
                snapshot += _aurvi_tr(' · Ámbito de escritorio: ') + desktop
            details.append(_aurvi_tr('{p0}\n{p1} a {p2} · {p3} muestras\n{p4}\nÚltima lectura guardada: {p5}').format(p0=current[-1], p1=local_time(member['start_at']), p2=local_time(member['end_at']), p3=member['samples'], p4=values, p5=snapshot))
        summary = _aurvi_tr('Vigía observó crecimiento sostenido de memoria en {p0} ejecuciones de esta sesión.').format(p0=len(details))
        title = _aurvi_tr('Crecimiento de memoria en procesos')
        if incident == 'memory':
            title = _aurvi_tr('Ocupación de memoria del sistema')
            summary = row['message']
            current = [_aurvi_tr('Última comprobación de Vigía: ') + local_time(selection['checked_at'])]
        if incident == 'memory':
            trend = row.get('early_trend') or {}
            if trend.get('rising') and len(trend.get('samples', [])) == 3:
                first, latest = trend['samples'][0], trend['samples'][-1]
                details.append(_aurvi_tr('Margen disponible en tres ciclos comparables: {p0:.1f} % → {p1:.1f} %.').format(p0=first['available_pct'], p1=latest['available_pct']))
        if related:
            details.append(related)
        overlap = row.get('pulse_overlap')
        if overlap:
            details.append(_aurvi_tr('Coincidencia temporal con una interrupción del pulso de Plasma: ') +
                           local_time(overlap['start']) + ' a ' + local_time(overlap['end']) +
                           _aurvi_tr('. La coincidencia deja la causa sin determinar.'))
        presentation = dict(title=title, summary=summary,
                            current='\n'.join(current), impact=_aurvi_tr('Impacto operativo sin comprobar.'),
                            recommendation=memory_recommendation(row), evidence='\n\n'.join(details))
        return {**result, 'status': 'SUCCESS', 'answer': summary, 'data': {
            'episode': row.get('episode_id'), 'revision': row.get('episode_revision'), 'presentation': presentation,
            'investigation': investigation}}
    except (OSError, ValueError, TypeError, KeyError, AttributeError, ImportError, capsule_observe.Unavailable):
        return result


def memory_recommendation(row):
    if row.get('pressure_confirmed'):
        return _aurvi_tr('La presión de memoria está acreditada. Si una operación que reconoces sigue avanzando, deja que termine y revisa el próximo informe de Vigía.')
    if (row.get('early_trend') or {}).get('rising'):
        return _aurvi_tr('El margen disponible bajó en ventanas comparables. Vigía seguirá observando la tendencia.')
    if any(member.get('coverage') == 'unknown' for member in row.get('processes', {}).values()):
        return _aurvi_tr('La cobertura reciente es incompleta. Consulta la siguiente ventana antes de intervenir.')
    if row.get('processes'):
        return _aurvi_tr('Si el trabajo que reconoces sigue avanzando, deja que termine. El crecimiento por sí solo no justifica cerrar una aplicación.')
    return ''


def resource_action(args, operation):
    request = args[0] if args else ''
    result = {'action': 'system.resources.' + operation, 'request_id': request,
              'status': 'NOT_AVAILABLE', 'execution': 'not_started',
              'answer': (_aurvi_tr('No se solicitó la apertura. Vuelve a consultar el diagnóstico para comprobar su vigencia.')
                         if operation == 'open-vigia' else _aurvi_tr('No se pudo comprobar una ventana activa para esta solicitud.'))}
    try:
        if len(args) != 2 or not re.fullmatch('[a-zA-Z0-9-]{1,120}', request) or len(args[1]) > 512:
            return result
        selection = json.loads(args[1])
        incident = selection.get('incident')
        if incident not in ('pressure:io', 'memory', 'processes:memory', 'health:pulse'):
            return result
        row = local_vigia_selection(incident, selection, allow_new_report=True)['check']
        episode, revision = row['episode_id'], row['episode_revision']
        if (not re.fullmatch(r'vigia:' + re.escape(incident) + r':[0-9]{1,12}', episode)
                or not re.fullmatch(r'vigia-transition:[0-9]{1,16}', revision)):
            return result
        directory = BASE/'vigia-action-receipts'
        if operation == 'open-vigia':
            directory.mkdir(mode=0o700, exist_ok=True)
        if directory.is_symlink() or directory.stat().st_uid != os.getuid() or directory.stat().st_mode & 0o077:
            return result
        key = hashlib.sha256(f'{episode}:{revision}:open-vigia'.encode()).hexdigest()
        receipt = directory/key
        sys.path.insert(0, str(ROOT.parent/'actions'))
        if operation == 'vigia-status':
            with os.fdopen(os.open(receipt, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)) as handle:
                info = os.fstat(handle.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
                    return result
                original_request = handle.read(121)
            if not re.fullmatch('[a-zA-Z0-9-]{1,120}', original_request):
                return result
            from capsule_app_window import probe
            observed = probe(application='capsule-vigia-ui', deadline=time.monotonic()+6)
            return {**result, 'status': 'SUCCESS',
                    'answer': (_aurvi_tr('Vigía tiene una ventana activa. La vista exacta no se ha comprobado.')
                               if observed['window_verified'] else
                               _aurvi_tr('No se comprobó una ventana activa de Vigía. No se solicitó otra apertura.')),
                    'data': {'launch_request': original_request, 'window_verified': observed['window_verified'],
                             'episode_view_verified': False}}
        from capsule_actions import ActionRequest, dispatch
        try:
            with receipt.open('x') as handle:
                result['execution'] = 'uncertain'
                handle.write(request)
                handle.flush()
                os.fsync(handle.fileno())
            fd = os.open(directory, os.O_DIRECTORY)
            try:
                os.fsync(fd)
            finally:
                os.close(fd)
        except FileExistsError:
            return {**result, 'execution': 'uncertain',
                    'answer': _aurvi_tr('Ya hay una solicitud para esta revisión. Puedes comprobar la ventana sin volver a abrirla.')}
        outcome = dispatch(ActionRequest('app.open', {'app': 'capsule vigia'}, request,
                                         'vigia-confirmed', time.monotonic()+8)).to_dict()
        details = outcome.get('data') or {}
        observed = details.get('window_verified') is True
        code = (outcome.get('error') or {}).get('code')
        if details.get('pid') is None and code in ('APP_NOT_INSTALLED', 'APP_LAUNCH_FAILED'):
            # These Actions responses prove Popen never returned a child.
            receipt.unlink()
            return {**result, 'status': outcome['status'], 'execution': 'not_started', 'answer': outcome['answer']}
        return {**result, 'status': outcome['status'], 'answer': outcome['answer'],
                'execution': 'window_verified' if observed else 'uncertain',
                'data': {'launch_request': request, 'window_verified': observed, 'episode_view_verified': False}}
    except (OSError, ValueError, TypeError, KeyError, AttributeError, ImportError, capsule_observe.Unavailable):
        if result['execution'] == 'uncertain':
            result['answer'] = _aurvi_tr('No se confirmó el resultado de la apertura. Puedes comprobar la ventana.')
        return result


def open_resource_vigia(args):
    return resource_action(args, 'open-vigia')


def resource_vigia_status(args):
    return resource_action(args, 'vigia-status')


def local_vigia_selection(incident, choice, *, allow_new_report=False):
    report = capsule_observe.read_state('vigia.json')
    observed = report['checked_at']
    offered_at = choice.get('checked_at')
    if (type(observed) not in (int, float) or not 0 <= time.time() - observed <= 900
            or type(offered_at) not in (int, float) or not 0 < offered_at <= observed
            or (not allow_new_report and offered_at != observed)):
        raise ValueError('report_changed')
    row = next((c for c in report['checks'] if c['id']==incident), None)
    if (not row or (row.get('episode_id'), row.get('episode_revision'))
            != (choice.get('episode'), choice.get('revision'))):
        raise ValueError('revision_changed')
    consultable = (incident == 'health:pulse' or row['status'] == 'alert'
                   or (incident == 'processes:memory' and row.get('processes'))
                   or (incident == 'memory' and (row.get('early_trend') or {}).get('rising')))
    if not consultable or (allow_new_report and row.get('episode_stage') == 'closed'):
        raise ValueError('finding_unavailable')
    return {'check':row, 'checked_at':observed, 'investigation':capsule_observe.evidence_projection(report, row)}


def pulse_diagnosis(result, row):
    state = row['functional_health']
    labels = {'response_gap':_aurvi_tr('Interrupción del pulso'), 'responsive_again':_aurvi_tr('Recuperación del mismo productor'),
              'producer_changed':'Cambio de productor', 'producer_exited':'Salida del productor',
              'observer_continuity_lost':'Discontinuidad del observador',
              'session_continuity_unavailable':_aurvi_tr('Continuidad de sesión desconocida'),
              'observation_unavailable':_aurvi_tr('Supervisión sin cobertura'), 'suspended':_aurvi_tr('Suspensión observada')}
    def date(t):
        return time.strftime('%Y-%m-%d %H:%M:%S %Z',time.localtime(t))
    last = state.get('last_transition')
    evidence = [_aurvi_tr('Última transición: {p0} · {p1}').format(p0=labels[last['state']], p1=date(last['wall']))] if last else []
    active, closed = state.get('active'), state.get('recovered_episode')
    if active:
        evidence.append(_aurvi_tr('Inicio de la interrupción observada: ') + date(active['wall']))
    if closed:
        seconds=(closed['end_monotonic_ns']-closed['monotonic_ns'])/1e9
        evidence.append(_aurvi_tr('Última recuperación comprobada: {p0}; interrupción observada durante {p1:.1f} s.').format(p0=date(closed['end_wall']), p1=seconds))
    if state.get('producer'):
        evidence.append(f"Productor registrado: PID {state['producer'][0]}.")
    if state.get('gap_counts'):
        evidence.append(_aurvi_tr('Contadores por intervalo (≤2,25 s, ≤4 s, ≤8 s, >8 s): {p0}; máximo {p1} ms.').format(p0=state['gap_counts'], p1=state['max_gap_ms']))
    reason = state.get('coverage_reason')
    current = labels.get(reason,row['message'])
    if reason == 'sequence_or_observer_lost':
        current = _aurvi_tr('Cobertura incompleta por pérdida de secuencia o cambio de observador.')
    presentation = dict(title='Pulso de Plasma', summary=row['message'], current=current,
                        impact=_aurvi_tr('El pulso por sí solo deja sin determinar el estado gráfico y la causa.'),
                        recommendation=(_aurvi_tr('Consulta el próximo informe para verificar si volvió el pulso del mismo productor.')
                                        if active else ''), evidence='\n'.join(evidence))
    return {**result,'status':'SUCCESS','answer':row['message'],'data':{
        'episode':row.get('episode_id'),'revision':row.get('episode_revision'),'presentation':presentation}}


def vigia_selection(incident, episode, unit, include_processes=False, revision=None):
    if (not re.fullmatch(r'[a-z][a-z_:]{0,40}', incident)
            or not capsule_observe.EPISODE.fullmatch(episode)
            or not episode.startswith('vigia:' + incident + ':')):
        raise ValueError('invalid_episode')
    report = capsule_observe.read_state('vigia.json')
    checked_at = report.get('checked_at')
    if type(checked_at) not in (int, float) or not 0 < checked_at <= time.time() + 60:
        raise ValueError('invalid_report_time')
    for row in report.get('checks', []):
        if row.get('id') != incident or row.get('episode_id') != episode:
            continue
        if revision is not None and (not re.fullmatch(r'vigia-transition:[0-9]{1,16}', revision)
                                     or row.get('episode_revision') != revision):
            raise ValueError('revision_changed')
        if revision is not None and not 0 <= time.time() - checked_at <= 900:
            raise ValueError('report_expired')
        units = [name for name in row.get('units', []) if capsule_observe.token(name, capsule_observe.UNIT)]
        historical = [item for item in row.get('historical', [])
                      if capsule_observe.token(item.get('unit'), capsule_observe.UNIT)]
        if incident in ('services:system', 'services:user'):
            if not capsule_observe.UNIT.fullmatch(unit) or unit not in units + [item['unit'] for item in historical]:
                break
            # Island event links are valid only for subjects still asking for attention.
            # Manual/direct historical reads retain their own non-authorizing route.
            if revision is not None and unit not in row.get('attention_units',[]):
                raise ValueError('notice_withdrawn')
            if revision is not None:
                units=[u for u in units if u in row.get('attention_units',[])]
                historical=[]
        elif unit:
            break
        elif row.get('status') != 'alert':
            break
        fields = ('id', 'episode_id', 'episode_stage', 'episode_revision', 'status', 'severity', 'value')
        check = {field: row.get(field) for field in fields}
        check['invocations'] = {name: invocation for name, invocation in row.get('invocations', {}).items()
                                if name in units and re.fullmatch('[a-f0-9]{32}', invocation)}
        check.update(message=str(row.get('message', ''))[:1200], units=units[:32],
                     historical=[{'unit': item['unit'], 'replacement': str(item.get('replacement', ''))[:185]}
                                 for item in historical[:32]])
        if unit and unit not in check['units'] and not any(item['unit'] == unit for item in check['historical']):
            check['units'].insert(0, unit)
        if include_processes and incident in ('memory', 'processes:memory'):
            check['correlation'] = row.get('correlation')
            check['pulse_overlap'] = row.get('pulse_overlap')
        if include_processes and incident == 'processes:memory':
            check['processes'] = row.get('processes', {})
        return {'check': check, 'checked_at': checked_at, 'unit': unit,
                'event_origin':revision is not None}
    raise ValueError('episode_changed')


def update_review(batch=None):
    sys.path.insert(0,str(ROOT.parent))
    from capsule_updates import cached, relevant, context, description
    value = cached()
    offer = relevant(value,context())
    if batch is not None and (not offer or offer['id'] != batch):
        raise ValueError(_aurvi_tr('El lote cambió o caducó. Abre la consulta local de nuevo.'))
    if 'packages' not in value:
        return description(value['state'])
    rows = offer['packages'] if batch else value['packages'][:24]
    stamp = time.strftime('%Y-%m-%d %H:%M',time.localtime(value['checked_at']))
    details = '\n'.join(f"{x['package']} · {x['installed']} → {x['available']}"
                         + (f" · {x['reason']}" if 'reason' in x else '') for x in rows)
    return _aurvi_tr('Comprobación guardada de Vigía ({p0}).\n{p1}').format(p0=stamp, p1=details or _aurvi_tr('No hay actualizaciones pendientes.'))


def open_vigia(args):
    # The caller owns this short-lived endpoint. The existing HUD takes one
    # validated local request on the session bus. No chat state is created.
    if len(args) not in (3, 4):
        return False
    from gi.repository import GLib
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop

    try:
        if args[0]=='updates':
            batch=args[1]
            if len(args)!=3 or args[2] or not re.fullmatch('[0-9a-f]{32}',batch):
                return False
            data={'check':{'id':'updates','episode_id':'vigia:updates:1','status':'ok'},
                  'unit':'','checked_at':time.time(),'update_review':update_review(batch)}
        else:
            data=vigia_selection(*args[:3], revision=args[3] if len(args)==4 else None)
        payload = json.dumps(data, ensure_ascii=True, allow_nan=False)
        DBusGMainLoop(set_as_default=True)
        bus = dbus.SessionBus(private=True)
        loop = GLib.MainLoop()
        interface = 'org.capsuleos.VigiaActivation'
        delivered = False

        class Activation(dbus.service.Object):
            @dbus.service.method(interface, in_signature='', out_signature='s')
            def Take(self):
                nonlocal delivered
                if delivered:
                    return ''
                fresh=payload
                if len(args)==4 and args[0] in ('services:system','services:user'):
                    # Revalidate at delivery, not only when the request began.
                    try:fresh=json.dumps(vigia_selection(*args[:3],revision=args[3]),ensure_ascii=True,allow_nan=False)
                    except (ValueError,KeyError,OSError,capsule_observe.Unavailable):
                        GLib.idle_add(loop.quit);return ''
                delivered = True
                GLib.idle_add(loop.quit)
                return fresh

        name = dbus.service.BusName(interface, bus=bus, do_not_queue=True)
        endpoint = Activation(name, '/org/capsuleos/VigiaActivation')
        GLib.timeout_add_seconds(3, loop.quit)
        loop.run()
        bus.flush()
        endpoint.remove_from_connection()
        return delivered
    except (OSError, ValueError, TypeError, AttributeError, dbus.DBusException,
            capsule_observe.Unavailable):
        return False


UPDATE_WORKFLOW_VERBS = frozenset(('update-plan','update-execute','update-verify','update-recover'))

def update_workflow_control(args):
    rid = args[2] if len(args) >= 3 else ''
    failed = {'ok':False,'action':'system.updates.workflow','request_id':rid,
              'status':'NOT_AVAILABLE','answer':_aurvi_tr('No pude preparar el procedimiento local.'),
              'data':{'phase':'unavailable','can_execute':False}}
    try:
        if os.environ.get('CAPSULE_ATTACHMENT_TOKEN') or os.environ.get('CAPSULE_OBSERVATION_CONTEXT'):
            return failed
        if (len(args) not in (3,4) or args[1] not in UPDATE_WORKFLOW_VERBS
                or not re.fullmatch('[a-zA-Z0-9-]{1,120}',rid)
                or (len(args)==4 and len(args[3]) > 1200)):
            return failed
        if len(args) != (3 if args[1]=='update-plan' else 4):
            return failed
        data = json.loads(args[3]) if len(args)==4 else {}
        if type(data) is not dict:
            return failed
        path=str(ROOT.parent/'actions')
        if path not in sys.path:
            sys.path.insert(0,path)
        try:
            from capsule_native_update_bridge import handle as native_update
        except ModuleNotFoundError as exc:
            if exc.name != 'capsule_native_update_bridge':
                return failed
        else:
            lab_result=native_update(args[1],data,rid,origin='local')
            if lab_result is not None:
                return lab_result
        from capsule_update_workflow import handle_cli
        return handle_cli(args[1], data, rid, origin='local')
    except (ImportError, ValueError, OSError, TypeError):
        return failed


def general_procedure_control(args):
    rid = args[2] if len(args) >= 3 else ''
    valid_request = re.fullmatch('[a-zA-Z0-9-]{1,120}',rid)
    failed = {'ok':False,'action':'system.expert.procedure','request_id':rid if valid_request else '',
              'status':'NOT_AVAILABLE','answer':_aurvi_tr('No pude completar la consulta local.'),
              'data':{'phase':'unavailable','can_execute':False}}
    try:
        if (len(args)!=4 or not valid_request or len(args[3])>1200
                or os.environ.get('CAPSULE_ATTACHMENT_TOKEN')
                or os.environ.get('CAPSULE_OBSERVATION_CONTEXT')):
            return failed
        data=json.loads(args[3])
        if type(data) is not dict or data.get('step') not in ('assess','investigate'):
            return failed
        path=str(ROOT.parent/'actions')
        if path not in sys.path:
            sys.path.insert(0,path)
        from capsule_procedure_catalog import handle
        result=handle(data,rid,origin='local')
        if not isinstance(result,dict):
            return failed
        return {**result,'action':'system.expert.procedure','request_id':rid}
    except (ImportError,ValueError,OSError,TypeError,sqlite3.Error):
        return failed


def local_repair_control(args):
    rid = args[2] if len(args)>=3 else ''
    good_id=re.fullmatch('[a-zA-Z0-9-]{1,120}',rid)
    failed={'ok':False,'action':'system.local.repair','request_id':rid if good_id else '',
            'status':'NOT_AVAILABLE','answer':_aurvi_tr('El procedimiento local no está disponible.'),
            'data':{'phase':'unavailable','can_execute':False}}
    try:
        if (len(args)!=4 or not good_id or len(args[3])>1024
                or os.environ.get('CAPSULE_ATTACHMENT_TOKEN')
                or os.environ.get('CAPSULE_OBSERVATION_CONTEXT')):
            return failed
        data=json.loads(args[3])
        if type(data) is not dict:
            return failed
        path=str(ROOT.parent/'actions')
        if path not in sys.path:
            sys.path.insert(0,path)
        from capsule_session_repair import handle
        result=handle(data,rid,origin='local')
        if not isinstance(result,dict) or result.get('action')!='system.local.repair' or result.get('request_id')!=rid:
            return failed
        return result
    except (ImportError,ValueError,OSError,TypeError,sqlite3.Error,subprocess.SubprocessError):
        return failed


def procedure_request_read(args):
    rid=args[2] if len(args)==3 else ''
    result={'ok':True,'status':'SUCCESS','action':'procedure.request','request_id':rid,
            'data':{'pending':False}}
    if (not re.fullmatch('[a-zA-Z0-9-]{1,120}',rid)
            or os.environ.get('CAPSULE_ATTACHMENT_TOKEN') or os.environ.get('CAPSULE_OBSERVATION_CONTEXT')):
        return result
    try:
        dbpath=BASE/'assistant.sqlite3'
        if not dbpath.is_file():
            return result
        actions=str(ROOT.parent/'actions')
        if actions not in sys.path:
            sys.path.insert(0,actions)
        from contextlib import closing
        from capsule_procedure_supervisor import Supervisor
        with closing(sqlite3.connect(dbpath.as_uri()+'?mode=ro',uri=True,timeout=1)) as db:
            raw=Supervisor(db).latest_pending()
        value=raw.get('data',{}) if isinstance(raw,dict) else {}
        revision=value.get('plan_id')
        expires=value.get('expires_at')
        if (value.get('phase')=='pending' and isinstance(revision,str)
                and re.fullmatch('[a-f0-9]{64}',revision)
                and type(expires) in (int,float) and 0 < expires-time.time() <= 901):
            result['data']={'pending':True,'procedure':'system-update','state':'requested',
                            'revision':revision,'expires_at':expires}
    except (OSError,ValueError,TypeError,ImportError,sqlite3.Error):
        pass
    return result


def main():
    args=sys.argv[1:]
    if args[:2] == ['--local-action','local-repair']:
        print(json.dumps(local_repair_control(args),ensure_ascii=False,allow_nan=False))
        return 0
    if args[:2] == ['--local-action','system-procedure']:
        print(json.dumps(general_procedure_control(args),ensure_ascii=False,allow_nan=False))
        return 0
    if args[:2] == ['--local-action','procedure-request-read']:
        print(json.dumps(procedure_request_read(args),ensure_ascii=False))
        return 0
    if args[:1] == ['--local-action'] and len(args)>1 and args[1] in UPDATE_WORKFLOW_VERBS:
        result=update_workflow_control(args)
        print(json.dumps(result, ensure_ascii=False))
        # Structured blocked and uncertain results are valid procedure responses.
        return 0
    if args[:1] == ['--open-vigia']:
        ok = open_vigia(args[1:])
        if not ok:
            print(_aurvi_tr('La incidencia cambió o Aurvi Mind en Island no está disponible.'), file=sys.stderr)
        return 0 if ok else 1
    if args and args[0]=='--disk-free':
        try:result=control(args)
        except (OSError,ValueError):result={'ok':False,'error':_aurvi_tr('No se pudo medir el espacio libre local')}
        print(json.dumps(result,ensure_ascii=False));return 0 if result.get('ok') else 1
    if args[:1] == ['--local-action'] and args[1:2] in (['service-diagnosis'], ['process-diagnosis'], ['io-verify'], ['resources-open-vigia'], ['resources-vigia-status']):
        result = control(args)
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result['status'] == 'SUCCESS' else 1
    BASE.mkdir(parents=True,exist_ok=True,mode=0o700);REQUESTS.mkdir(exist_ok=True,mode=0o700)
    if not args:return 2
    if args[0] in ('--mode-read', '--mode-set'):
        try: result = mode_control(args)
        except OSError: result = {'ok': False, 'error': 'operating_mode_unavailable'}
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result['ok'] else 1
    if args[0]=='--session':
        if operating_mode() == 'local':return 1
        if len(args)!=2 or not re.fullmatch('[a-zA-Z0-9-]{1,120}',args[1]):return 2
        with open(BASE/'chat.lock','a') as lock:
            try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            except BlockingIOError:return 1
            return asyncio.run(Client('','').serve(args[1]))
    if args[0]=='--submit':
        if operating_mode() == 'local' or len(args)!=3 or os.environ.get('CAPSULE_ATTACHMENT_TOKEN') or os.environ.get('CAPSULE_OBSERVATION_CONTEXT'):return 2
        try:return submit(args[1],args[2],os.environ.get('CAPSULE_REQUEST_ID',''))
        except Exception as exc:print(_aurvi_tr('No se pudo enviar la petición nativa: ')+type(exc).__name__);return 1
    if args[0].startswith('--'):
        try:result=control(args)
        except Exception as exc:result={'ok':False,'state':'error','error':_aurvi_tr('No se pudo completar la operación de Aurvi Mind. Consulta los detalles técnicos.'),'error_type':type(exc).__name__}
        print(json.dumps(result,ensure_ascii=False));return 0 if result.get('ok') or (args[0]=='--local-action' and result.get('status')=='SUCCESS') else 1
    prompt=' '.join(args).strip();request=os.environ.get('CAPSULE_REQUEST_ID','')
    if not prompt or not re.fullmatch('[a-zA-Z0-9-]{1,120}',request):return 2
    if os.environ.get('CAPSULE_ATTACHMENT_TOKEN') or os.environ.get('CAPSULE_OBSERVATION_CONTEXT'):return 2
    if operating_mode() == 'local':return 1
    current=read(SESSION,{}).get('session_id','')
    try:
        if session_record(current):return submit(current,prompt,request)
        with open(BASE/'chat.lock','a') as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            return asyncio.run(one_shot(prompt,request))
    except Exception as exc:print(_aurvi_tr('No se pudo completar la petición nativa: ')+type(exc).__name__);return 1
if __name__=='__main__':sys.exit(main())
