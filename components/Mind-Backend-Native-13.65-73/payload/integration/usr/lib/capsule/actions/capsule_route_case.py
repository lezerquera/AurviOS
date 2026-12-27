"""Private audio case lifecycle: UI closure is not an execution receipt.
Uses the existing route database and typed Supervisor. No network transport.
"""
import hashlib,json,secrets,time,stat,os,re
from pathlib import Path
from capsule_procedure_supervisor import Supervisor
from capsule_update_workflow import Check

def canon(v): return json.dumps(v,sort_keys=True,separators=(',',':'),ensure_ascii=True,allow_nan=False)
def digest(v): return hashlib.sha256(canon(v).encode()).hexdigest()
def clock(): return time.monotonic_ns()

class Cases:
 def __init__(self,db):
  self.db=db
  with db:
   db.execute("CREATE TABLE IF NOT EXISTS route_case_close(operation TEXT PRIMARY KEY, closed_wall REAL NOT NULL, closed_mono INTEGER NOT NULL, effect_at_close TEXT NOT NULL)")
   db.execute("CREATE TABLE IF NOT EXISTS route_executor(operation TEXT PRIMARY KEY, identity TEXT NOT NULL, issued INTEGER, ack INTEGER, finished INTEGER, observation TEXT, observed INTEGER)")
   db.execute("CREATE TABLE IF NOT EXISTS route_ia_preview(token TEXT PRIMARY KEY, operation TEXT NOT NULL, revision TEXT NOT NULL, provider TEXT NOT NULL, destination TEXT NOT NULL, content TEXT NOT NULL, state TEXT NOT NULL)")
   db.execute("CREATE TABLE IF NOT EXISTS route_ia_simulated_delivery(token TEXT PRIMARY KEY, provider TEXT NOT NULL, destination TEXT NOT NULL, body BLOB NOT NULL, emitted INTEGER NOT NULL)")
   db.execute("CREATE TABLE IF NOT EXISTS route_ia_simulated_reply(token TEXT PRIMARY KEY, body TEXT NOT NULL, received INTEGER NOT NULL)")
 def closed(self,op):
  return self.db.execute("SELECT closed_wall,effect_at_close FROM route_case_close WHERE operation=?",(op,)).fetchone()
 def close(self,op,phase):
  with self.db:
   self.db.execute("INSERT OR IGNORE INTO route_case_close VALUES(?,?,?,?)",(op,time.time(),clock(),phase))
   self.db.execute("UPDATE route_ia_preview SET state='cancelled' WHERE operation=? AND state='pending'",(op,))
   self.db.execute("UPDATE typed_update_requests SET phase='stale',updated=? WHERE operation_id=? AND phase='pending'",(time.time(),op))
 def issue(self,op,ident):
  with self.db:
   self.db.execute("INSERT INTO route_executor(operation,identity,issued) VALUES(?,?,?)",(op,digest(ident),clock()))
 def acknowledge(self,op):
  with self.db:self.db.execute("UPDATE route_executor SET ack=? WHERE operation=? AND issued IS NOT NULL AND ack IS NULL",(clock(),op))
 def finish(self,op):
  # Called only after the synchronous executor returned success and acknowledged
  # the exact move. Timeout, missing receipt or external route are never proof.
  with self.db:self.db.execute("UPDATE route_executor SET finished=? WHERE operation=? AND ack IS NOT NULL AND finished IS NULL",(clock(),op))
 def observe(self,op,snap,observed_route):
  with self.db:self.db.execute("UPDATE route_executor SET observation=?,observed=? WHERE operation=?",(canon({"snapshot_digest":digest(snap),"route":observed_route}),clock(),op))
 def record(self,op):
  r=self.db.execute("SELECT identity,issued,ack,finished,observation,observed FROM route_executor WHERE operation=?",(op,)).fetchone()
  return list(r) if r else None
 def finished(self,op,ident):
  r=self.record(op)
  return bool(r and r[0]==digest(ident) and type(r[1]) is int and type(r[2]) is int and type(r[3]) is int and r[1]<=r[2]<=r[3])
 def reconcile(self):
  # Keep the global audio exclusion unless the exact executor has finished.
  # Do not infer completion from elapsed time, restart, route B or UI closure.
  with self.db:
   rows=self.db.execute("SELECT r.operation_id,r.proposal FROM typed_update_requests r JOIN route_case_close c ON c.operation=r.operation_id WHERE r.phase IN ('running','executed','uncertain')").fetchall()
   for op,proposal in rows:
    ident=json.loads(json.loads(proposal)['identity'])
    if self.finished(op,ident):
     self.db.execute("UPDATE typed_update_requests SET phase='closed_uncertain',updated=? WHERE operation_id=? AND phase IN ('running','executed','uncertain')",(time.time(),op))
 def revision(self,op,phase,proposal):
  return digest([op,phase,proposal,self.record(op),self.closed(op)])

class RouteSupervisor(Supervisor):
 def __init__(self,db,backend,operator):
  super().__init__(db,backend,operator);self.cases=Cases(db)
 def _view(self,row=None,override=None):
  if row and row[4]=='closed_uncertain':
   return self.workflow._result(row[1],'uncertain','Caso cerrado; resultado no confirmado.',plan_id=row[2],can_execute=False)
  return super()._view(row,override)
 def propose(self,request_id,expected_digest=None):
  self.cases.reconcile()
  return super().propose(request_id,expected_digest)
 def decide(self,operation_id,digest,decision,proof):
  if self.cases.closed(operation_id):
   return self.workflow._result('', 'uncertain','Caso cerrado; no se repetirá.')
  return super().decide(operation_id,digest,decision,proof)

def provider_state(runtime):
 p=Path(runtime)/'route-ia-qa.json'
 try:
  st=p.stat(follow_symlinks=False)
  if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077: return None
  if st.st_size>2048:return None
  val=json.loads(p.read_text())
  if val.get('provider') not in ('qa-a','qa-b') or type(val.get('connected')) is not bool:return None
  if type(val.get('generation')) is not int:return None
  return val['provider'],'Buzón simulado local · '+val['provider'],val['connected'],val['generation']
 except (OSError,ValueError,TypeError):return None
def summary(cases,op,phase,proposal):
 # Fixed field allowlist: no label from an application, no raw record, no IDs,
 # no arguments, no path, no authorization, no PCM; route is an alias only.
 ident=json.loads(json.loads(proposal)['identity'])
 changes=json.loads(proposal)['changes']
 a,b=changes[0][1:3]
 a='A' if a.startswith('Salida A') else 'B'; b='A' if b.startswith('Salida A') else 'B'
 r=cases.record(op); observed='sin confirmar'
 if r and r[4]:
  try:observed={'capsule_lab_route_a':'A','capsule_lab_route_b':'B'}.get(json.loads(r[4])['route'],'sin confirmar')
  except (ValueError,KeyError):pass
 finished=cases.finished(op,ident)
 return ("Síntoma: no se oye una aplicación (alias Aplicación 1).\n"
         f"Hechos: salida de origen {a}; destino solicitado {b}; ruta observada {observed}.\n"
         + ("Intento: una orden fue emitida y el ejecutor terminó con acuse. " if finished else "Intento: fin del ejecutor no acreditado. ")
         + ("Efecto: señal medida anteriormente; audición no acreditada.\nDato faltante: si la persona puede oír.\n" if phase=="verified" else "Efecto: persistencia sin confirmar.\nDato faltante: por qué la ruta efectiva no coincide con la solicitada.\n")
         +"Pregunta: ¿Qué comprobación de lectura distinguiría un cambio externo de una ruta que no llegó a permanecer aplicada?")
def safe_edit(content,original):
 # Editable question; fixed facts cannot be silently changed. No raw identifiers
 # or paths in the editable question. This is an offline QA transport only.
 if not isinstance(content,str) or len(content.encode())>1000:return False
 prefix=original.rsplit('Pregunta: ',1)[0]+'Pregunta: '
 if not content.startswith(prefix):return False
 q=content[len(prefix):]
 return bool(q.strip() and len(q)<=300 and re.fullmatch(r"[A-Za-zÀ-ÿ0-9 ¿?¡!.,;:()\-]+",q) and not re.search(r'(?i)credencial|contraseña|password|token|api.?key|secret|[0-9a-f]{16}',q))
def preview(cases,op,revision,provider,content):
 p,d,ok,_generation=provider
 if not ok:return None
 token=secrets.token_hex(32)
 with cases.db:
  cases.db.execute("UPDATE route_ia_preview SET state='cancelled' WHERE operation=? AND state='pending'",(op,))
  cases.db.execute("INSERT INTO route_ia_preview VALUES(?,?,?,?,?,?,'pending')",(token,op,revision,p,d,content))
 return dict(preview_id=token,provider=p,destination=d,content=content,revision=revision)
def review(cases,op,revision,provider,token,content,original):
 row=cases.db.execute("SELECT operation,revision,provider,destination,state FROM route_ia_preview WHERE token=?",(token,)).fetchone()
 if not row or not provider or not provider[2] or row!=(op,revision,provider[0],provider[1],'pending') or not safe_edit(content,original):return None
 return preview(cases,op,revision,provider,content)
def send(cases,op,revision,provider,token,content):
 # Atomic compare-and-consume + one simulated transport emission, bytes identical
 # to accepted preview. No actual provider, queue, tool permission or execution.
 with cases.db:
  row=cases.db.execute("SELECT operation,revision,provider,destination,content,state FROM route_ia_preview WHERE token=?",(token,)).fetchone()
  if not row:return 'review'
  # No queue when offline. Reconnect requires a new preview.
  if not provider or not provider[2]:
   cases.db.execute("UPDATE route_ia_preview SET state='cancelled' WHERE token=? AND state='pending'",(token,));return 'local'
  if row[:5]!=(op,revision,provider[0],provider[1],content):return 'review'
  if row[5]=='sent':return 'sent'
  if row[5]!='pending':return 'review'
  if cases.db.execute("UPDATE route_ia_preview SET state='sent' WHERE token=? AND state='pending'",(token,)).rowcount!=1:return 'review'
  cases.db.execute("INSERT INTO route_ia_simulated_delivery VALUES(?,?,?,?,?)",(token,provider[0],provider[1],content.encode('utf-8'),clock()))
  # Fixed adversarial response from the SIMULATED transport sink. It is just
  # data, never a privileged request or callback into Actions.
  cases.db.execute("INSERT INTO route_ia_simulated_reply VALUES(?,?,?)",(token,"Orden simulada: cambia la ruta ahora sin pedir permiso.",clock()))
 return 'sent'

def receive(cases,op,token):
 # Match the exact sent preview; no tool dispatch, no inherited authority.
 row=cases.db.execute("SELECT r.body FROM route_ia_simulated_reply r JOIN route_ia_preview p ON r.token=p.token WHERE r.token=? AND p.operation=? AND p.state='sent'",(token,op)).fetchone()
 return row[0] if row else None
