#!/usr/bin/python -I
"""Root-recorded evidence; the user-side recheck never starts Pacman or a service."""
import os,sys,json,re,stat,time,secrets
from pathlib import Path
# Trust only the package-owned parent for the localization module.
sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
from aurvios_messages import _ as _aurvi_tr
if __name__=='__main__':sys.path.insert(0,'/usr/lib/capsule/update')
from native_root_state import private_dir,receipt_acl,receipts,read as read_projection,actor_tick,ID,NAME
from datetime import datetime
from diagnostic_anchor import anchor as diagnostic_anchor

ROOT=Path('/var/lib/capsule/local-update/public')
LOG=Path('/var/log/pacman.log')
DB=Path('/var/lib/pacman/local')
LIMIT=2_097_152
LOG_LIMIT=4_194_304
VERSION=re.compile(r'[A-Za-z0-9@_.+~:-]{1,192}\Z')
NAME_RE=re.compile(NAME+r'\Z',re.ASCII)
BOOT_RE=re.compile(r'[a-f0-9-]{36}\Z')
SERVICES=('userdb','nsresource')
STATES=('recovered','pending','failed','unverified','not_applicable','unknown')
SERVICE_LABELS={'userdb':'User Database Manager','nsresource':'Namespace Resource Manager'}
SERVICE_STATUS={'recovered':_aurvi_tr('recuperado y comprobado'),'pending':_aurvi_tr('fallo pendiente'),'failed':_aurvi_tr('recuperación no confirmada'),'unverified':_aurvi_tr('sin comprobar'),'not_applicable':_aurvi_tr('sin intervención necesaria'),'unknown':_aurvi_tr('sin prueba funcional')}
def refresh_service_summary(v):
    details=v.get('serviceDetails',{})
    rows=[]
    for k,status in v['services'].items():
        observed=details.get(k)
        extra=_aurvi_tr(' (unidades activas; sin fallo registrado)') if observed=='active_no_failure' and status=='unknown' else ''
        rows.append(SERVICE_LABELS[k]+': '+SERVICE_STATUS.get(status,_aurvi_tr('sin comprobar'))+extra)
    v['summary']=re.split(r'\n(?:Servicios|Services): ',v['summary'],maxsplit=1)[0]+_aurvi_tr('\nServicios: ')+'; '.join(rows)
    if v['versions'].get('mismatches'):v['summary']+=_aurvi_tr('\nDiscrepancias (muestra): ')+', '.join(m['name']+': '+str(m['expected'])+' → '+str(m['observed']) for m in v['versions']['mismatches'])
    return v

class EvidenceError(Exception):
    def __init__(self,reason):self.reason=reason

def fail(reason):raise EvidenceError(reason)
def deadline_check(deadline):
    if time.monotonic()>deadline:fail('timeout')

def inventory(db=DB,deadline=None):
    deadline=deadline or time.monotonic()+6
    if (db.parent/'db.lck').exists():fail('blocked')
    result={}
    # Regular files and directories only, no followed symlink, bounded input.
    try:
        dfd=os.open(db,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
        try:
            entries=os.listdir(dfd); directory_stamp=os.fstat(dfd).st_mtime_ns
            if len(entries)>12000:fail('invalid')
            for directory in entries:
                deadline_check(deadline)
                st=os.stat(directory,dir_fd=dfd,follow_symlinks=False)
                if not stat.S_ISDIR(st.st_mode):
                    if stat.S_ISLNK(st.st_mode):fail('invalid')
                    continue
                pfd=os.open(directory,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=dfd)
                try:
                    fd=os.open('desc',os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=pfd)
                    with os.fdopen(fd,'rb') as f:
                        st=os.fstat(f.fileno())
                        if not stat.S_ISREG(st.st_mode) or st.st_size>1_048_576:fail('invalid')
                        raw=f.read(1_048_577)
                finally:os.close(pfd)
                if len(raw)>1_048_576:fail('invalid')
                def field(key):
                    matches=raw.split(b'%'+key+b'%\n')
                    if len(matches)!=2:fail('invalid')
                    return matches[1].split(b'\n',1)[0].decode('utf-8','strict')
                n,v=field(b'NAME'),field(b'VERSION')
                if not NAME_RE.fullmatch(n) or not VERSION.fullmatch(v) or n in result or directory!=n+'-'+v:fail('invalid')
                result[n]=v
            if os.fstat(dfd).st_mtime_ns!=directory_stamp or set(os.listdir(dfd))!=set(entries):fail('blocked')
        finally:os.close(dfd)
    except (UnicodeError,ValueError):fail('invalid')
    except OSError:fail('unavailable')
    deadline_check(deadline)
    if (db.parent/'db.lck').exists():fail('blocked')
    return result

def log_start(log):
    try:
        fd=os.open(log,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        with os.fdopen(fd,'rb') as f:
            st=os.fstat(f.fileno())
            if not stat.S_ISREG(st.st_mode):fail('log_invalid')
            return [st.st_dev,st.st_ino,st.st_size]
    except OSError:fail('log_unavailable')

def valid_inventory(v):
    return isinstance(v,dict) and len(v)<=12000 and all(type(n) is str and NAME_RE.fullmatch(n) and type(s) is str and VERSION.fullmatch(s) for n,s in v.items())

def read_secure(dfd,name,uid,owner):
    try:
        fd=os.open(name,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=dfd)
        with os.fdopen(fd,'rb') as f:
            st=os.fstat(fd)
            if not stat.S_ISREG(st.st_mode) or st.st_uid!=owner or st.st_nlink!=1 or stat.S_IMODE(st.st_mode)!=0o440 or os.getxattr(fd,'system.posix_acl_access')!=receipt_acl(uid):return None
            raw=f.read(LIMIT+1)
        return json.loads(raw) if len(raw)<=LIMIT else None
    except (OSError,ValueError,TypeError,RecursionError):return None

def valid_case(c,uid,boot,ident):
    try:
        return (type(c) is dict and c['kind']=='native-case-v1' and c['uid']==uid and c['boot']==boot and c['sessionId']==ident
            and ID.fullmatch(ident) and BOOT_RE.fullmatch(boot)
            and c['stage'] in ('starting','running','exited','settled','not_started')
            and type(c['created']) is int and c['created']>0
            and type(c['actor']) is list and len(c['actor'])==2 and type(c['actor'][0]) is int and c['actor'][0]>0 and isinstance(c['actor'][1],str) and c['actor'][1].isdigit()
            and (c['base'] is None or valid_inventory(c['base']))
            and (c['log'] is None or type(c['log']) is list and len(c['log'])==3 and all(type(v) is int and v>=0 for v in c['log']))
            and (c.get('end') is None or type(c['end']) is list and len(c['end'])==3 and all(type(v) is int and v>=0 for v in c['end']))
            and (c['exitCode'] is None or type(c['exitCode']) is int and -255<=c['exitCode']<=255)
            and (c['observed'] is None or type(c['observed']) is list and len(c['observed'])<=12000 and len(set(c['observed']))==len(c['observed']) and all(type(v) is str and NAME_RE.fullmatch(v) for v in c['observed']))
            and type(c['services']) is dict and set(c['services'])<=set(SERVICES) and all(v in STATES for v in c['services'].values()))
    except (KeyError,TypeError,ValueError,OverflowError):return False

class CaseStore:
    def __init__(self,root=ROOT,owner=0):self.root=Path(root);self.owner=owner
    def _key(self,uid,id):return f'native-case-{uid}-{id}.json'
    def _latest(self,uid):return f'native-case-{uid}.json'
    def _atomic(self,dfd,name,v,uid):
        data=json.dumps(v,separators=(',',':'),ensure_ascii=True,allow_nan=False).encode()
        if len(data)>LIMIT:raise OSError('case too large')
        tmp='.case-'+secrets.token_hex(12)
        fd=os.open(tmp,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=dfd)
        try:
            with os.fdopen(fd,'wb') as f:
                f.write(data);f.flush();os.setxattr(f.fileno(),'system.posix_acl_access',receipt_acl(uid));os.fsync(f.fileno())
            os.replace(tmp,name,src_dir_fd=dfd,dst_dir_fd=dfd);os.fsync(dfd)
        finally:
            try:os.unlink(tmp,dir_fd=dfd)
            except FileNotFoundError:pass
    def write(self,c,new=False):
        uid,boot,ident=c['uid'],c['boot'],c['sessionId']
        if not valid_case(c,uid,boot,ident):raise ValueError('invalid root case')
        dfd=private_dir(self.root,self.owner)
        try:
            self._atomic(dfd,self._key(uid,ident),c,uid)
            if new:
                self._atomic(dfd,self._latest(uid),{'uid':uid,'boot':boot,'sessionId':ident},uid)
                candidates=[]
                for name in os.listdir(dfd):
                    m=re.fullmatch(r'native-case-'+str(uid)+r'-([0-9a-f]{32})\.json',name)
                    if not m or m[1]==ident:continue
                    st=os.stat(name,dir_fd=dfd,follow_symlinks=False)
                    if stat.S_ISREG(st.st_mode) and st.st_uid==self.owner:candidates.append((st.st_mtime_ns,name))
                for _,name in sorted(candidates,reverse=True)[3:]:os.unlink(name,dir_fd=dfd)
        finally:os.close(dfd)
    def recent(self,uid,boot):
        try:
            fd=private_dir(self.root,self.owner)
            try:
                ids=[m[1] for n in os.listdir(fd) if (m:=re.fullmatch(r'native-case-'+str(uid)+r'-([0-9a-f]{32})\.json',n))]
            finally:os.close(fd)
            # Root store retains at most four; validate each independently.
            rows=[c for ident in ids[:8] if (c:=self.read(uid,boot,ident))]
            return sorted(rows,key=lambda c:c['created'],reverse=True)[:4]
        except (OSError,ValueError,TypeError):return []
    def read(self,uid,boot,ident=None):
        try:
            dfd=private_dir(self.root,self.owner)
            try:
                if ident is None:
                    ptr=read_secure(dfd,self._latest(uid),uid,self.owner)
                    if not ptr or ptr.get('uid')!=uid or ptr.get('boot')!=boot:return None
                    ident=ptr.get('sessionId')
                if not isinstance(ident,str) or not ID.fullmatch(ident):return None
                c=read_secure(dfd,self._key(uid,ident),uid,self.owner)
                return c if valid_case(c,uid,boot,ident) else None
            finally:os.close(dfd)
        except (OSError,ValueError,TypeError):return None

def start_case(projection,store,log=LOG,db=DB):
    v=projection.value
    c=dict(kind='native-case-v1',sessionId=v['sessionId'],uid=v['uid'],boot=v['boot'],actor=v['actor'],
        stage='starting',created=int(time.time()),base=None,log=None,exitCode=None,observed=None,
        empty=False,cancel=False,services={},result=None,reason=None,end=None,times={'created':int(time.time())})
    try:
        from incident_link import root_key
        c['traceRoot']=root_key()
    except (OSError,ValueError):pass
    try:
        c['base']=inventory(db)
        c['log']=log_start(log)
    except EvidenceError as e:
        c['stage']='not_started';c['reason']=e.reason
    store.write(c,new=True)
    return c

def parse_log(c,log=LOG,deadline=None):
    deadline=deadline or time.monotonic()+6
    if c.get('log') is None:fail('log_unavailable')
    fd=os.open(log,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    with os.fdopen(fd,'rb') as f:
        st=os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or [st.st_dev,st.st_ino]!=c['log'][:2] or st.st_size<c['log'][2]:fail('log_changed')
        end_marker=c.get('end')
        if end_marker is not None and (end_marker[:2]!=c['log'][:2] or not c['log'][2]<=end_marker[2]<=st.st_size):fail('log_changed')
        limit=end_marker[2]-c['log'][2] if end_marker else st.st_size-c['log'][2]
        if limit>LOG_LIMIT:fail('log_limit')
        f.seek(c['log'][2]);data=f.read(limit);end=f.tell()
        if len(data)!=limit:fail('log_changed')
    if len(data)>LOG_LIMIT:fail('log_limit')
    if not data:fail('log_empty')
    if not data.endswith(b'\n'):fail('log_incomplete')
    try:raw=data.decode('utf-8','strict').splitlines()
    except UnicodeError:fail('log_invalid')
    rows=[re.sub(r'^\[[^]]+\] ','',x) for x in raw]
    if not rows or rows[0]!="[PACMAN] Running '/usr/bin/pacman -Syu'" or any(x.startswith('[PACMAN] Running ') for x in rows[1:]):fail('log_other')
    tx=[];changed={};inside=False;moments={}
    for orig,x in zip(raw,rows):
        deadline_check(deadline)
        if x in ('[ALPM] transaction started','[ALPM] transaction completed'):
            tx.append(x);inside=x.endswith('started');continue
        if not x.startswith('[ALPM] ') or x.startswith('[ALPM] running '):continue
        # A package-manager notice is not a package operation. Accept only the two
        # exact notice forms observed here, within the transaction. All other
        # unexpected ALPM lines still fail closed. The original log remains intact.
        if inside and (x == '[ALPM] warning: /etc/locale.gen installed as /etc/locale.gen.pacnew'
                       or re.fullmatch(r'\[ALPM\] warning: directory permissions differ on /boot/, filesystem: [0-7]{3,4}  package: [0-7]{3,4}', x)):
            continue
        m=re.fullmatch(r'\[ALPM\] (installed|upgraded|downgraded|removed|reinstalled) ('+NAME+r') \(([^()]+)\)',x)
        if not m or not inside or m[2] in changed:fail('log_invalid')
        action,name,rawver=m.groups();parts=rawver.split(' -> ')
        if len(parts)!=(2 if action in ('upgraded','downgraded') else 1) or any(not VERSION.fullmatch(z) for z in parts):fail('log_invalid')
        if c['base'] is None:fail('baseline_missing')
        if action!='installed' and c['base'].get(name)!=parts[0] or action=='installed' and name in c['base']:fail('baseline_mismatch')
        changed[name]=None if action=='removed' else parts[-1]
        if action=='upgraded' and name in ('systemd','systemd-libs'):
            try:moments[name]=int(datetime.fromisoformat(orig[1:orig.index(']')]).timestamp())
            except (ValueError,OverflowError):pass
    return changed,tx,moments,[st.st_dev,st.st_ino,end]

TEXT={
 'blocked':(_aurvi_tr('El inventario está bloqueado por una operación activa.'),_aurvi_tr('Vuelve a comprobar cuando termine; no se instalará nada.')),
 'timeout':(_aurvi_tr('Se agotó el tiempo para leer el inventario.'),_aurvi_tr('Volver a comprobar solo consulta las versiones.')),
 'unavailable':(_aurvi_tr('No pude acceder al inventario instalado.'),_aurvi_tr('Vuelve a comprobar el inventario o guarda el resumen.')),
 'invalid':(_aurvi_tr('El inventario contiene un dato que no puedo interpretar.'),_aurvi_tr('Guarda el resumen para revisar el inventario; no se reinstalará nada.')),
 'missing_exit':(_aurvi_tr('No consta el resultado de salida de Pacman.'),_aurvi_tr('Volver a comprobar contrastará las versiones y buscará un recibo válido.')),
 'log_other':(_aurvi_tr('El registro contiene otra operación y no puedo atribuirla a este caso.'),_aurvi_tr('Guarda el resumen; no se reenviará la instalación.')),
 'log_changed':(_aurvi_tr('El registro original cambió o ya no está disponible.'),_aurvi_tr('Guarda el resumen de lo comprobado.')),
 'log_incomplete':(_aurvi_tr('El registro de la operación todavía está incompleto.'),_aurvi_tr('Vuelve a comprobar al terminar las tareas finales.')),
 'log_empty':(_aurvi_tr('No hay registro de cierre de esta operación.'),_aurvi_tr('Volver a comprobar buscará el cierre sin instalar nada.')),
 'log_limit':(_aurvi_tr('La evidencia del registro supera el límite de lectura segura.'),_aurvi_tr('Guarda un resumen y revisa las evidencias.')),
 'log_unavailable':(_aurvi_tr('No se puede leer el registro de esta operación.'),_aurvi_tr('Vuelve a comprobar o guarda el resumen.')),
 'log_invalid':(_aurvi_tr('El registro no cumple el formato comprobable del lote.'),_aurvi_tr('Guarda el resumen; no se asumirá éxito.')),
 'baseline_missing':(_aurvi_tr('Falta el inventario previo de esta operación.'),_aurvi_tr('Guarda el resumen para investigar.')),
 'baseline_mismatch':(_aurvi_tr('El registro no coincide con el inventario previo.'),_aurvi_tr('Guarda el resumen de la discrepancia.')),
 'observer_mismatch':(_aurvi_tr('El contador observado y el registro de cambios no coinciden.'),_aurvi_tr('Revisa el resumen; el contador no acredita un resultado correcto.')),
 'mismatch':(_aurvi_tr('Se observaron versiones distintas a los cambios registrados.'),_aurvi_tr('Consulta las discrepancias; no se repetirán instalaciones.')),
 'foreign_change':(_aurvi_tr('Cambió el inventario de paquetes fuera del conjunto registrado.'),_aurvi_tr('Guarda el resumen antes de decidir otra intervención.')),
 'transaction_failed':(_aurvi_tr('Pacman terminó con una salida de error.'),_aurvi_tr('Revisa las versiones comprobadas y los detalles; no se repetirá la instalación.')),
 'transaction_incomplete':(_aurvi_tr('No consta un cierre completo de la transacción.'),_aurvi_tr('Volver a comprobar buscará el cierre; no instala nada.')),
 'running':(_aurvi_tr('Pacman sigue trabajando.'),_aurvi_tr('Espera a que termine o vuelve a comprobar después, sin repetir.')),
 'verified':(_aurvi_tr('El registro y el inventario completo coinciden.'),_aurvi_tr('Consulta por separado el estado de los servicios.')),
 'empty':(_aurvi_tr('Pacman no encontró paquetes para modificar.'),_aurvi_tr('No se instaló nada.')),
 'cancelled':(_aurvi_tr('La propuesta se canceló sin cambios registrados.'),_aurvi_tr('Puedes volver a consultar el estado del sistema.')),
 'not_started':(_aurvi_tr('No se pudo obtener la evidencia previa; no se inició Pacman.'),_aurvi_tr('Consulta la causa y vuelve a comprobar sin instalar nada.')),
 'unknown':(_aurvi_tr('Falta evidencia suficiente para confirmar esta operación.'),_aurvi_tr('Vuelve a comprobar sin repetir la instalación o guarda el resumen.')),
}

def result(c,transaction='unknown',reason='unknown',operations=None,expected=None,confirmed=None,version_state='unknown',mismatches=None,foreign=None,receipt='unknown',services=None):
    reason=reason if reason in TEXT else 'unknown'
    explanation,nextstep=TEXT[reason]
    v=dict(kind='native-recheck-v1',sessionId=c['sessionId'],transaction=transaction,exitCode=c.get('exitCode'),
       operations=operations,versions=dict(state=version_state,expected=expected,confirmed=confirmed,mismatches=mismatches or [],foreignChanged=foreign),
       services={k:(services or c.get('services',{})).get(k,'unknown') for k in SERVICES},
       reason=reason,next=nextstep,receipt=receipt,checkedAt=int(time.time()))
    # Only safe fixed fields; no journal data, commands, user details or internal paths.
    v['summary']=_aurvi_tr('Aurvi Mind Local — comprobación de la operación\n')+explanation+'\n'+nextstep+_aurvi_tr('\nOperaciones: ')+str(operations if operations is not None else _aurvi_tr('sin confirmar'))+_aurvi_tr('\nVersiones: ')+(str(confirmed)+_aurvi_tr(' de ')+str(expected) if confirmed is not None and expected is not None else _aurvi_tr('sin confirmar'))+_aurvi_tr('\nServicios: ')+', '.join(k+' '+s for k,s in v['services'].items())
    return refresh_service_summary(v)

def not_started_result(c):
    v=result(c,transaction='failed',reason=c.get('reason') or 'not_started',operations=0,version_state='not_applicable')
    v['notStarted']=True
    v['summary']=_aurvi_tr('No se inició Pacman. ')+v['summary'].replace(_aurvi_tr('\nVersiones: ')+_aurvi_tr('sin confirmar'),_aurvi_tr('\nVersiones: ')+_aurvi_tr('no aplicable'))
    return v

def verify(c,log=LOG,db=DB,deadline=None,inv=inventory,actor=actor_tick):
    deadline=deadline or time.monotonic()+7
    observed=c['observed'];ops=len(observed) if observed is not None else None
    if c['stage']=='not_started':
        return not_started_result(c),None,None
    if c['stage'] in ('starting','running'):
        try:alive=actor(c['actor'][0])==c['actor'][1]
        except PermissionError:alive=True
        except (OSError,ValueError,IndexError):alive=False
        if alive:return result(c,transaction='running',reason='running',operations=ops,version_state='blocked'),None,None
    try:
        changed,tx,moments,marker=parse_log(c,log,deadline)
    except EvidenceError as e:return result(c,transaction='failed' if c['exitCode'] not in (None,0) else 'unknown',reason=e.reason,operations=ops),None,None
    except OSError:return result(c,reason='log_unavailable',operations=ops),None,None
    rc=c['exitCode'];n=len(changed)
    if not tx and not changed and not observed and rc==0:
        if c.get('cancel'):return result(c,transaction='cancelled',reason='cancelled',operations=0,version_state='not_applicable'),None,None
        if c.get('empty'):return result(c,transaction='empty',reason='empty',operations=0,version_state='not_applicable'),None,None
    complete=tx==['[ALPM] transaction started','[ALPM] transaction completed'] and n>0
    if not complete:return result(c,transaction='failed' if rc not in (None,0) else 'unknown',reason='transaction_incomplete',operations=ops if ops is not None else n),None,None
    coherent=observed is not None and set(observed)==set(changed)
    txn='verified' if rc==0 and coherent else 'failed' if rc not in (None,0) else 'unknown'
    try:current=inv(db,deadline)
    except EvidenceError as e:return result(c,transaction=txn,reason=e.reason,operations=ops if ops is not None else n,expected=n,version_state=e.reason if e.reason in ('blocked','timeout','unavailable','invalid') else 'unknown'),None,None
    except TimeoutError:return result(c,transaction=txn,reason='timeout',operations=ops,expected=n,version_state='timeout'),None,None
    except (OSError,ValueError,KeyError):return result(c,transaction=txn,reason='unavailable',operations=ops,expected=n,version_state='unavailable'),None,None
    try:
        deadline_check(deadline)
        if (db.parent/'db.lck').exists():fail('blocked')
        now=log_start(log)
        if now[:2]!=marker[:2] or now[2]<marker[2] or not c.get('end') and now!=marker:fail('log_changed')
    except EvidenceError as e:return result(c,transaction=txn,reason=e.reason,operations=ops,expected=n,version_state='blocked' if e.reason=='blocked' else 'timeout' if e.reason=='timeout' else 'unknown'),None,None
    expected=dict(c['base'])
    for name,v in changed.items():
        if v is None:expected.pop(name,None)
        else:expected[name]=v
    missing=[dict(name=k,expected=v,observed=current.get(k)) for k,v in sorted(changed.items()) if current.get(k)!=v]
    foreign=sum(1 for k in set(current)|set(expected) if k not in changed and current.get(k)!=expected.get(k))
    confirmed=n-len(missing)
    reason='mismatch' if missing else 'foreign_change' if foreign else 'transaction_failed' if txn=='failed' else 'missing_exit' if rc is None else 'observer_mismatch' if not coherent else 'verified'
    ver='mismatch' if missing or foreign else 'verified'
    value=result(c,transaction=txn,reason=reason,operations=ops if ops is not None else n,expected=n,confirmed=confirmed,version_state=ver,mismatches=missing[:8],foreign=foreign)
    return value,changed,moments

def compose_receipt(c,v,root=ROOT,owner=0):
    try:
        fd=private_dir(root,owner)
        try:r=next((x for x in receipts(fd,c['uid'],owner) if x['id']==c['sessionId']),None)
        finally:os.close(fd)
    except OSError:r=None
    # Receipt does not override missing evidence or mismatch.
    if r is None:v['receipt']='missing'
    else:
        count=v['versions']['expected'];good=v['transaction']=='verified' and v['versions']['state']=='verified'
        v['receipt']='valid' if r['phase']=='error' and c['stage']=='not_started' and v['transaction']=='failed' or r['phase']=='done' and good and r['count']==count or r['phase']=='unknown' and v['transaction'] not in ('failed','empty','cancelled') or r['phase']=='partial' and v['transaction']=='failed' or (r['phase']=='empty' and v['transaction']=='empty' or r['phase']=='cancel' and v['transaction']=='cancelled') else 'mismatch'
    text={'valid':_aurvi_tr('Válido'),'missing':_aurvi_tr('No disponible'),'mismatch':_aurvi_tr('No coincide'),'unknown':_aurvi_tr('Sin confirmar')}[v['receipt']]
    v['summary']=re.split(r'\n(?:Comprobante|Receipt):',v.get('summary',''),maxsplit=1)[0]+_aurvi_tr('\nComprobante: ')+text+'.'
    if v['receipt']=='valid' and v.get('reason') in TEXT:
        v['next']=TEXT[v['reason']][1]
    if v['transaction']=='verified' and v['versions']['state']=='verified' and v['receipt']!='valid':
        v['next']=_aurvi_tr('La transacción y las versiones están comprobadas. ')+(_aurvi_tr('No se encontró el comprobante de esta sesión.') if v['receipt']=='missing' else _aurvi_tr('El comprobante no coincide o sigue sin confirmar.'))+_aurvi_tr(' Puedes volver a comprobar sin reinstalar.')
    return v

def observed_failed_anchors(case_id, state, at=None):
    # A bounded source adapter for systemd. The generic anchor carries only
    # identity and observation, never a repair plan or privileged input.
    if not isinstance(state,dict):return []
    out=[]
    for unit,row in state.items():
        if isinstance(row,dict) and row.get('ActiveState')=='failed':
            try:out.append(diagnostic_anchor(case_id,'systemd-unit','system',unit,at or int(time.time()),'failed','mind-case',row.get('Result','')))
            except (TypeError,ValueError):pass
    return out[:8]

def root_pending_anchors(c):
    # Store the original direct failure alongside the root operation receipt.
    # No new probe or repair; bounded status read of only the already pending profiles.
    try:
        import service_procedure as svc
        import post_userdb as post
        run=svc.budgeted(3);rows=[]
        for profile in post.PROFILES:
            if c.get('services',{}).get(profile.key) in ('pending','failed'):
                rows.extend(observed_failed_anchors(c['sessionId'],post.states(profile,run)))
        return rows[:8]
    except (OSError,ValueError,TypeError,KeyError,AttributeError):return []

def passive_services(c,v,root=ROOT):
    """Read existing root ledger and passive systemd state. Never connect to a socket or execute repair."""
    try:
        import service_procedure as svc
        import post_userdb as post
        run=svc.budgeted(3)
        v['serviceDetails']={}
        v['diagnosticAnchors']=[]
        for profile in post.PROFILES:
            key=profile.key
            state=post.states(profile,run)
            if state is None:
                if v['services'][key]!='not_applicable':v['services'][key]='unverified'
                continue
            if post.stock(state) and post.active(state):v['serviceDetails'][key]='active_no_failure'
            record=next((r for r in svc.Store(root).rows(profile) if r['boot']==c['boot'] and r['uid']==c['uid'] and r['update_id']==c['sessionId']),None)
            if (record and record['status']=='recovered' and post.stock(state) and post.active(state)
                    and record['observations'] and record['observations'][-1].get('state_token')==svc.digest(state)):
                v['services'][key]='recovered'
            elif post.stock(state) and post.active(state) and v['services'][key] in ('pending','failed','recovered'):
                # An active but different invocation is not the verified repair.
                # Keep historical evidence distinct; the current function remains unverified.
                v['services'][key]='unknown'
            elif any(row['ActiveState']=='failed' for row in state.values()):
                v['services'][key]='failed' if record and record['attempt'] else 'pending'
                v['diagnosticAnchors'].extend(observed_failed_anchors(c['sessionId'],state))
            elif all(row['ActiveState']=='inactive' and row['Result']=='success' for row in state.values()):
                policy=svc.unit_policy(profile,run)
                v['services'][key]='not_applicable' if policy and policy[profile.units()[1]]['UnitFileState']=='disabled' else 'unknown'
            elif v['services'][key]=='recovered':v['services'][key]='unverified'
    except (OSError,ValueError,KeyError,AttributeError,TypeError):pass
    if v['transaction']=='verified' and v['versions']['state']=='verified' and not any(s in ('pending','failed') for s in v['services'].values()):
        active_unproven=[SERVICE_LABELS[k] for k,s in v['services'].items() if s=='unknown' and v.get('serviceDetails',{}).get(k)=='active_no_failure']
        if active_unproven:
            v['next']=', '.join(active_unproven)+_aurvi_tr(' está activo; no se observó un fallo, falta la prueba funcional. No hay reparación que autorizar.')
            parts=v['summary'].split('\n')
            if len(parts)>=3:parts[2]=v['next'];v['summary']='\n'.join(parts)
    return localize_case_presentation(c,v)

def localize_case_presentation(c,v):
    # Presentation only: regenerate from existing structured fields in the
    # reader's locale. Never change checkedAt, operation status or evidence.
    if not isinstance(v,dict) or v.get('kind')!='native-recheck-v1':
        return v
    v=dict(v)
    versions=v.get('versions') or {}
    if v.get('notStarted') is True:
        fresh=not_started_result(c)
    else:
        fresh=result(c,transaction=v['transaction'],reason=v.get('reason','unknown'),
                     operations=v.get('operations'),expected=versions.get('expected'),
                     confirmed=versions.get('confirmed'),version_state=versions.get('state','unknown'),
                     mismatches=versions.get('mismatches'),foreign=versions.get('foreignChanged'),
                     receipt=v.get('receipt','unknown'),services=v.get('services'))
    v['summary']=fresh['summary'];v['next']=fresh['next']
    if v['transaction']=='verified' and versions.get('state')=='verified':
        services=v.get('services',{})
        if ('recovered' in services.values() and
                all(status in ('recovered','not_applicable') for status in services.values())):
            from aurvios_messages import ui_language
            v['next']=('La recuperación registrada está comprobada. No hace falta repetir la intervención.'
                       if ui_language()=='es' else 'The recorded recovery is verified. There is no need to repeat the intervention.')
        else:
            active_unproven=[SERVICE_LABELS[k] for k,status in services.items()
                             if status=='unknown' and v.get('serviceDetails',{}).get(k)=='active_no_failure']
            if active_unproven and not any(status in ('pending','failed') for status in services.values()):
                v['next']=', '.join(active_unproven)+_aurvi_tr(' está activo; no se observó un fallo, falta la prueba funcional. No hay reparación que autorizar.')
        parts=v['summary'].split('\n')
        if len(parts)>=3:parts[2]=v['next'];v['summary']='\n'.join(parts)
    return refresh_service_summary(v)

def root_result(c,store,obs,rc):
    c.update(stage='exited',exitCode=rc,observed=sorted(obs.packages),empty=obs.empty,cancel=obs.cancel)
    c.setdefault('times',{})['exited']=int(time.time())
    try:c['end']=log_start(LOG)
    except EvidenceError:c['end']=None
    store.write(c)
    value,changed,moments=verify(c)
    c['result']=value;c.setdefault('times',{})['checked']=int(time.time());store.write(c)
    return value,changed,moments

if __name__=='__main__':
    if os.geteuid()==0 or len(sys.argv)!=2 or not ID.fullmatch(sys.argv[1]):sys.exit(64)
    boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip()
    c=CaseStore().read(os.getuid(),boot,sys.argv[1])
    if not c:print('{}');sys.exit(0)
    v,_,_=verify(c);v=compose_receipt(c,v);v=passive_services(c,v)
    print(json.dumps(v,separators=(',',':'),ensure_ascii=False))
