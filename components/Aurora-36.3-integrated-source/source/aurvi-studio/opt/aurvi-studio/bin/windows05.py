#!/usr/bin/env python3
"""Studio native Klassy preview, per user. No privileged access or global effects."""
import base64, configparser, fcntl, hashlib, json, os, pathlib, re, select, subprocess, sys, tempfile, time
from contextlib import contextmanager
H=pathlib.Path(os.environ.get('XDG_CONFIG_HOME',pathlib.Path.home()/'.config'))
S=H/'aurvi-studio'; F=H/'klassy/klassyrc'; J=S/'window-origins.json'; A=S/'appearance.json'
G='WindowOutlineStyle'; W='Windeco'; T='TitleBarOpacity'
SCHEMA=pathlib.Path('/usr/share/config.kcfg/klassy-decoration.kcfg')
def atom(path,data):
    path.parent.mkdir(parents=True,exist_ok=True)
    fd,name=tempfile.mkstemp(dir=path.parent,prefix='.studio-')
    try:
        with os.fdopen(fd,'wb') as f:
            f.write(data); f.flush(); os.fsync(f.fileno())
            if path.exists(): os.fchmod(f.fileno(),path.stat().st_mode&0o777)
        os.replace(name,path)
        fd=os.open(path.parent,os.O_DIRECTORY)
        try: os.fsync(fd)
        finally: os.close(fd)
    finally:
        if os.path.exists(name): os.unlink(name)
def read(p):
    if p.is_symlink():raise RuntimeError('No se sigue un enlace simbólico de configuración: '+p.name)
    return p.read_bytes() if p.exists() else None
def enc(b): return base64.b64encode(b).decode() if b is not None else None
def dec(s): return base64.b64decode(s) if s is not None else None
def cfg(b):
    p=configparser.ConfigParser(interpolation=None,strict=True, delimiters=('=',))
    p.optionxform=str
    p.read_string((b or b'').decode('utf-8')); return p
def value(p,g,k,default): return p.get(g,k,fallback=str(default))
def rgb(s):
    a=[int(x.strip()) for x in s.split(',')[:3]]
    if len(a)!=3 or any(not 0<=x<=255 for x in a): raise ValueError('color no válido')
    return '#%02x%02x%02x'%tuple(a)
def boolean(s): return str(s).lower() in ('true','1','yes')
def baseline(b):
    p=cfg(b); m={'outlineWidth':float(value(p,G,'WindowOutlineThickness',1)), 'corner':float(value(p,W,'WindowCornerRadius',4)),
      'gradient':boolean(value(p,W,'DrawBackgroundGradient','false')), 'separator':boolean(value(p,W,'DrawTitleBarSeparator','true')), 'bold':boolean(value(p,W,'BoldTitle','true'))}
    for state in ('Active','Inactive'):
        m['edge'+state]=rgb(value(p,G,'WindowOutlineCustomColor'+state,'0,0,0'))
        m['outline'+state]=value(p,G,'WindowOutlineStyle'+state,'WindowOutlineContrast')!='WindowOutlineNone'
        m['alpha'+state]=int(value(p,G,'WindowOutlineCustomColorOpacity'+state,60 if state=='Active' else 25))
        m['title'+state]=int(value(p,T,'TitleBarOpacity'+state,100))
    return m
def separator_preview_available(b):
    """Detect known suppression by Klassy 6.7.3 without changing the palette.
    Decoration::titleBarSeparatorHeight returns zero when toolsAreaWillBeDrawn.
    The latter is set when the global scheme has Colors:Header or Klassy matches
    its title to the application color. A true result is conditional (exceptions,
    disabled decoration, shade, and inactive windows can still suppress it)."""
    if boolean(value(cfg(b),W,'MatchTitleBarToApplicationColor','false')):
        return False
    try:
        if cfg(read(H/'kdeglobals')).has_section('Colors:Header'):
            return False
    except (OSError,RuntimeError,ValueError,configparser.Error):
        pass
    return True
def checked(d):
    allowed={'outlineWidth':(.5,10),'corner':(0,24),'alphaActive':(0,100),'alphaInactive':(0,100),'titleActive':(65,100),'titleInactive':(65,100)}
    out={}
    for k,v in d.items():
        if k in allowed:
            if type(v) not in (int,float) or not allowed[k][0]<=v<=allowed[k][1]: raise ValueError('rango no válido: '+k)
            if k.startswith(('alpha','title')) and int(v)!=v: raise ValueError('entero requerido')
        elif k in ('edgeActive','edgeInactive'):
            if not isinstance(v,str) or not re.fullmatch(r'#[0-9a-fA-F]{6}',v):raise ValueError('color no válido')
        elif k in ('outlineActive','outlineInactive','gradient','separator','bold'):
            if type(v) is not bool:raise ValueError('booleano requerido')
        else: raise ValueError('control no soportado: '+k)
        out[k]=v
    return out
def modified(base,d):
    if not d:return base
    d=checked(d); managed_lines(base); b=baseline(base); m={}
    def add(g,k,v): m.setdefault(g,{})[k]=('true' if v else 'false') if type(v) is bool else str(v)
    for k,g,key in [('outlineWidth',G,'WindowOutlineThickness'),('corner',W,'WindowCornerRadius'),('gradient',W,'DrawBackgroundGradient'),('separator',W,'DrawTitleBarSeparator'),('bold',W,'BoldTitle')]:
        if k in d:add(g,key,d[k])
    for s in ('Active','Inactive'):
        if any(k+s in d for k in ('outline','alpha','edge')):
            on=d.get('outline'+s,b['outline'+s])
            add(G,'LockWindowOutlineStyleActiveInactive',False);add(G,'LockWindowOutlineCustomColorActiveInactive',False)
            add(G,'WindowOutlineStyle'+s,'WindowOutlineCustomColor' if on else 'WindowOutlineNone')
            c=d.get('edge'+s,b['edge'+s]);add(G,'WindowOutlineCustomColor'+s,','.join(str(int(c[i:i+2],16)) for i in (1,3,5)))
            add(G,'WindowOutlineCustomColorOpacity'+s,d.get('alpha'+s,b['alpha'+s]))
        if 'title'+s in d:
            # Title opacity is native Klassy. Its header policy is independent:
            # preserve the user's original setting (also if inherited/defaulted).
            # Legacy journals still include ApplyOpacityToHeader in managed keys
            # so that an old Studio-forced value can be safely restored.
            add(T,'OverrideTitleBarOpacity'+s,True);add(T,'TitleBarOpacity'+s,d['title'+s])
    # Preserve every unrelated line and original ordering. Refuse exotic duplicate/decorated keys.
    lines=(base or b'').decode().splitlines(keepends=True); out=[]; group=None; pending={g:dict(k) for g,k in m.items()}
    def finish():
        if group in pending:
            rows=pending.pop(group)
            if rows and out and not out[-1].endswith(('\n','\r')):out.append('\n')
            for k,v in rows.items():out.append(k+'='+v+'\n')
    for line in lines:
        head=re.fullmatch(r'\[([^\]]+)\]\s*',line.rstrip('\r\n'))
        if head:
            finish();group=head[1]
        if group in pending and '=' in line and not line.lstrip().startswith(('#',';')):
            k=line.split('=',1)[0].strip()
            if k in pending[group]:
                line=k+'='+pending[group].pop(k)+'\n'
            elif any(k.startswith(x+'[') for x in pending[group]):raise ValueError('clave KConfig protegida')
        out.append(line)
    finish()
    for g,kv in pending.items():
        out.append('\n['+g+']\n');out.extend(k+'='+v+'\n' for k,v in kv.items())
    data=''.join(out).encode();cfg(data);return data
def backend():
    if not SCHEMA.exists() or not F.parent.is_dir() or F.is_symlink():raise RuntimeError('Klassy no disponible')
    p=cfg(read(H/'kwinrc'))
    if value(p,'org.kde.kdecoration2','library','')!='org.kde.klassy':raise RuntimeError('Klassy no es la decoración seleccionada')
def reload():
    # Klassy v6.7.3 libbreezecommon/dbusmessages.h and WindowOutlineStyle::save:
    # reloadConfig alone leaves cached colors intact.
    for path,signal in (('/KlassyDecoration','org.kde.Klassy.Style.updateDecorationColorCache'),('/KWin','org.kde.KWin.reloadConfig')):
        subprocess.run(['dbus-send','--session','--type=signal',path,signal],check=True,timeout=2.5,stdout=subprocess.DEVNULL)
    subprocess.run(['qdbus6','org.kde.KWin','/KWin','org.kde.KWin.reconfigure'],check=True,timeout=2.5,stdout=subprocess.DEVNULL)
def fingerprint(data):
    # Distinguish absence from an empty file, and compare actual bytes.
    return 'missing' if data is None else hashlib.sha256(data).hexdigest()
def data_json(data,default=None):
    return default if data is None else json.loads(data)
def json_bytes(value):return json.dumps(value,ensure_ascii=False,separators=(',',':'),sort_keys=True).encode()
def unlink_sync(path):
    if not path.exists():return
    path.unlink()
    fd=os.open(path.parent,os.O_DIRECTORY)
    try:os.fsync(fd)
    finally:os.close(fd)
def journal():
    return data_json(read(J))
def save_j(j):atom(J,json_bytes(j))
def appearance():
    a=data_json(read(A),{})
    if not isinstance(a,dict) or a.get('version',1)!=1 or not isinstance(a.get('styles',{}),dict) or not isinstance(a.get('profiles',{}),dict):
        raise ValueError('appearance.json no es un objeto de Studio válido')
    return a
def commit_map():return appearance().get('styles',{}).get('windows',{})
@contextmanager
def lock():
    S.mkdir(parents=True,exist_ok=True)
    with open(S/'window-preview.lock','a') as f:
        deadline=time.monotonic()+3
        while True:
            try:fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB);break
            except BlockingIOError:
                if time.monotonic()>=deadline:raise RuntimeError('Transacción de Ventanas ocupada. Vuelve a intentarlo.')
                time.sleep(.05)
        yield

# Lexical three-way merge. A record must be unambiguous and exactly equal to the
# last line authored by Studio; missing records are never reinserted on conflict.
# Preserve comments, line endings, unknown settings, order and groups verbatim.
KEYS={G:{'WindowOutlineThickness','LockWindowOutlineStyleActiveInactive','LockWindowOutlineCustomColorActiveInactive'}|
          {prefix+s for s in ('Active','Inactive') for prefix in ('WindowOutlineStyle','WindowOutlineCustomColor','WindowOutlineCustomColorOpacity')},
      W:{'WindowCornerRadius','DrawBackgroundGradient','DrawTitleBarSeparator','BoldTitle'},
      T:{'ApplyOpacityToHeader'}|{prefix+s for s in ('Active','Inactive') for prefix in ('OverrideTitleBarOpacity','TitleBarOpacity')}}
def managed_lines(data):
    cfg(data) # Conservative: duplicate groups/keys, malformed file -> no merge.
    lines=(data or b'').decode('utf-8').splitlines(keepends=True); group=None; out={}
    for i,line in enumerate(lines):
        # Refuse decorated sections involving a managed group.
        head=re.fullmatch(r'\[([^\]]+)\]\s*',line.rstrip('\r\n'))
        if head:
            group=head[1];continue
        if line.lstrip().startswith('['):
            if any(line.lstrip().startswith('['+g+']') for g in KEYS):
                raise ValueError('grupo KConfig decorado')
            group=None;continue
        if group not in KEYS or '=' not in line or line.lstrip().startswith(('#',';')):continue
        k=line.split('=',1)[0].strip()
        if line[:1].isspace():raise ValueError('renglón KConfig indentado o ambiguo')
        if k not in KEYS[group]:
            if any(k.startswith(x+'[') for x in KEYS[group]):raise ValueError('clave KConfig decorada')
            continue
        if (group,k) in out:raise ValueError('clave duplicada')
        out[group,k]=(i,line)
    return lines,out
def safe_merge(current,j,d):
    if j.get('resolution') or j['last']!=j['pending']:
        raise ValueError('Vista previa interrumpida: no hay una única autoría verificable')
    committed=modified(dec(j['original']),d)
    _,base=managed_lines(committed);_,last=managed_lines(dec(j['last']))
    lines,now=managed_lines(current);replace={}; preserved=0
    # Style/custom-color/opacity/locks are a dependency cluster: restoring a
    # style flag while keeping an externally edited custom color can disable
    # that color semantically. Title opacity's header override is also shared.
    # Leave every preview change in a cluster with an external change intact.
    def cluster(key):
        g,k=key
        return (g,'outline-dependent') if g==G and k!='WindowOutlineThickness' else (g,'title-dependent') if g==T else key
    def raw(d,key):return d[key][1] if key in d else None
    external_clusters={cluster(k) for k in last.keys()|now.keys() if raw(last,k)!=raw(now,k)}
    for key in last.keys()|base.keys():
        old=base.get(key); ours=last.get(key); actual=now.get(key)
        if (old and old[1])==(ours and ours[1]):continue
        # If the live line is still identically Studio's, revert only that line.
        # If a user deleted or rewrote it (even same value with new formatting),
        # keep the user's line/deletion; if missing, do not guess who deleted it.
        if cluster(key) not in external_clusters and ours is not None and actual is not None and ours[1]==actual[1]:
            replacement=old[1] if old is not None else ''
            if replacement and actual[0]<len(lines)-1 and not replacement.endswith(('\n','\r')):replacement+='\n'
            replace[actual[0]]=replacement
        else:preserved+=1
    new=''.join(replace.get(i,x) for i,x in enumerate(lines)).encode() if current is not None else None
    cfg(new)
    return new,len(replace),preserved

class Conflict(RuntimeError):
    def __init__(self,msg,info):super().__init__(msg);self.info=info
def token_for(current,j,ab):
    return hashlib.sha256(json_bytes([enc(current),j,enc(ab)])).hexdigest()
def conflict_info(current,j,ab):
    info={'token':token_for(current,j,ab),'safePossible':False,'safeCount':0,'preservedCount':0,'recoveryPending':bool(j.get('resolution'))}
    try:
        _,n,p=safe_merge(current,j,data_json(ab,{}).get('styles',{}).get('windows',{}))
        info.update(safePossible=True,safeCount=n,preservedCount=p)
    except Exception as e:info['reason']=str(e)
    if j.get('resolution'):info['reason']='Resolución anterior interrumpida; revisar y adoptar explícitamente si cambió otro archivo.'
    return info
def conflict(current,j,msg='Klassy cambió fuera de Studio. No se sobrescribió ningún archivo.'):
    raise Conflict(msg,conflict_info(current,j,read(A)))
def ensure_current(current,j):
    if j and (j.get('resolution') or enc(current) not in (j['last'],j['pending'])):conflict(current,j)
def replace_f(expected,new):
    if read(F)!=expected or F.is_symlink():raise RuntimeError('Edición externa concurrente; operación detenida')
    if new is None:unlink_sync(F)
    else:atom(F,new)
def replace_a(expected,new):
    if read(A)!=expected or A.is_symlink():raise RuntimeError('El aspecto guardado cambió fuera de Studio; cierra y vuelve a abrir.')
    atom(A,new)
def finish_resolution(j):
    # A recovery is authorized only for the exact snapshots reviewed by user.
    # A changed file stops the transaction; no automatic merge of a second edit.
    r=j['resolution']; before=dec(r['before']); target=dec(r['target'])
    ab=dec(r['beforeA']); at=dec(r['targetA'])
    current=read(F); currentA=read(A)
    if current not in (before,target) or currentA not in (ab,at) or (ab!=at and currentA==at and current!=target):
        conflict(current,j,'Otra edición ocurrió durante la resolución. Se conservaron los archivos actuales.')
    if r.get('strategy')=='safe' and before!=target:
        backend()
        if current!=target:replace_f(current,target)
        # Also retry reload after an interrupted process that already wrote target.
        try:reload()
        except Exception:
            if read(F)==target and read(A)==ab:
                replace_f(target,before)
                try:reload()
                except Exception:pass
            raise
    if read(F)!=target or read(A) not in (ab,at):
        conflict(read(F),j,'Otra edición ocurrió durante la resolución. Se conservaron los archivos actuales.')
    if read(A)!=at:replace_a(ab,at)
    if read(F)!=target or read(A)!=at:
        conflict(read(F),j,'Otra edición ocurrió al confirmar la resolución. Revisión necesaria.')
    unlink_sync(J)
def resolve(payload):
    j=journal();current=read(F);ab=read(A)
    if not j:raise RuntimeError('Ya no existe un conflicto; revisa el estado.')
    if payload.get('token')!=token_for(current,j,ab):
        conflict(current,j,'El archivo volvió a cambiar. Revisa antes de confirmar.')
    if fingerprint(ab)!=payload.get('expectedAppearance'):
        raise RuntimeError('El aspecto guardado cambió fuera de Studio. Cierra y vuelve a abrir.')
    mode=payload.get('strategy')
    if mode not in ('adopt','safe'):raise ValueError('estrategia no válida')
    if not j.get('resolution') and enc(current) in (j['last'],j['pending']):raise RuntimeError('No hay un conflicto externo pendiente.')
    if mode=='adopt':target=current
    else:target,_,_=safe_merge(current,j,commit_map())
    a=appearance();a.setdefault('version',1);a.setdefault('profiles',{});a.setdefault('styles',{}).pop('windows',None)
    j['resolution']={'strategy':mode,'before':enc(current),'target':enc(target),'beforeA':enc(ab),'targetA':enc(json_bytes(a))}
    save_j(j);finish_resolution(j)
    return {'appearanceFingerprint':fingerprint(read(A))}
def apply(d, recovery=False):
    d=checked(d);current=read(F);j=journal()
    if j and j.get('resolution'):
        if recovery:finish_resolution(j);return
        conflict(current,j,'Hay una resolución interrumpida pendiente.')
    ensure_current(current,j)
    if j is None and not d:return
    backend()
    if j is None:j={'version':1,'original':enc(current),'last':enc(current),'pending':enc(current)}
    new=modified(dec(j['original']),d)
    if new!=current:
        j['last']=enc(current);j['pending']=enc(new);save_j(j)
        replace_f(current,new)
        try:reload()
        except Exception:
            if read(F)==new:
                replace_f(new,current)
                j['pending']=j['last'];save_j(j)
                try:reload()
                except Exception:pass
            raise
        if read(F)!=new:conflict(read(F),j)
    if d:
        j['last']=enc(new);j['pending']=enc(new);save_j(j)
    else:
        if not recovery and commit_map():
            j['last']=enc(new);j['pending']=enc(new);save_j(j)
        else:unlink_sync(J)
def verify(d):
    d=checked(d);j=journal();current=read(F)
    ensure_current(current,j)
    if j or d:
        backend()
        if not j and d:raise RuntimeError('Falta origen de la vista previa')
        if current!=modified(dec(j['original']),d):raise RuntimeError('La configuración efectiva no coincide')
def commit(payload):
    # Check Studio appearance bytes and window preview in the SAME cooperative
    # lock, immediately before atomically saving. Others not honoring this lock
    # can still race the final check/rename; detect on next status/recover.
    ab=read(A)
    if fingerprint(ab)!=payload.get('expectedAppearance'):
        raise RuntimeError('El aspecto guardado cambió fuera de Studio. Cierra y vuelve a abrir.')
    a=payload.get('appearance')
    if not isinstance(a,dict) or not isinstance(a.get('styles'),dict) or not isinstance(a.get('profiles'),dict):
        raise ValueError('aspecto no válido')
    a={**appearance(),**a}
    d=a['styles'].get('windows',{})
    verify(d)
    before=read(F);j=journal()
    if j:
        ensure_current(before,j)
        if before!=modified(dec(j['original']),d):raise RuntimeError('La configuración efectiva cambió antes de guardar')
    if read(F)!=before:raise RuntimeError('Klassy cambió antes de guardar; operación detenida')
    replace_a(ab,json_bytes(a))
    if j and read(F)!=before:conflict(read(F),j,'El aspecto se guardó, pero Klassy volvió a cambiar. Revisión necesaria.')
    return {'appearanceFingerprint':fingerprint(read(A))}
def adopt_height(payload):
    # No height is written here. The engine stopped on an observed conflict;
    # detach the selected active height only, then forget its obsolete origin.
    scope=payload.get('scope');key=payload.get('key');observed=payload.get('height')
    if scope not in ('top.panel','bottom.panel') or not isinstance(key,str) or not re.fullmatch(scope.split('.')[0]+r':\d+',key) or type(observed) is not int or observed<=0:
        raise ValueError('altura externa no válida')
    ab=read(A)
    if fingerprint(ab)!=payload.get('expectedAppearance'):raise RuntimeError('El aspecto guardado cambió fuera de Studio. Cierra y vuelve a abrir.')
    npath=S/'native-height-origins.json'
    with open(S/'native-height.lock','a') as f:
        try:fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError:raise RuntimeError('La altura está siendo ajustada; vuelve a revisar.')
        nb=read(npath);n=data_json(nb,{})
        if not isinstance(n,dict) or key not in n:raise RuntimeError('La altura ya no tiene un conflicto registrado; revisa.')
        a=appearance();a.setdefault('version',1);a.setdefault('profiles',{});row=n[key]
        if type(row) is int:
            accepted=(row,a.get('styles',{}).get(scope,{}).get('height',row))
        elif isinstance(row,dict) and all(type(row.get(k)) is int and row[k]>0 for k in ('origin','last','pending')):
            accepted=(row['last'],row['pending'])
        else:raise RuntimeError('Origen de altura inválido; no se sobrescribe.')
        if observed in accepted:raise RuntimeError('La altura ya coincide con el registro; revisa.')
        # Preserve active preferences of other surfaces and all named profiles.
        styles=a.setdefault('styles',{});active=styles.get(scope,{})
        active.pop('height',None)
        if not active:styles.pop(scope,None)
        if read(npath)!=nb:raise RuntimeError('El registro de altura cambió; revisa.')
        # Save first: if interrupted here, engine detects outstanding conflict
        # and never writes a height. A later explicit adoption can finish.
        replace_a(ab,json_bytes(a))
        if read(npath)!=nb:raise RuntimeError('El aspecto se guardó, pero el registro de altura cambió; revisa.')
        n.pop(key);atom(npath,json_bytes(n))
        return {'appearanceFingerprint':fingerprint(read(A))}

def run():
    mode=sys.argv[1]
    if mode=='guard':
        pid=int(sys.argv[2]); start=sys.argv[3]
        def alive():
            try:return pathlib.Path('/proc/'+str(pid)+'/stat').read_text().split(') ',1)[1].split()[19]==start
            except (OSError,IndexError):return False
        if alive():
            try:
                fd=os.pidfd_open(pid); poll=select.poll();poll.register(fd,select.POLLIN)
                if alive():poll.poll()
                os.close(fd)
            except (OSError,AttributeError):
                while alive():time.sleep(1)
        with lock():
            owner=subprocess.run(['qdbus6','org.freedesktop.DBus','/org/freedesktop/DBus','org.freedesktop.DBus.NameHasOwner','org.aurvios.Studio.Editor'],capture_output=True,text=True,timeout=4)
            if owner.returncode!=0:raise RuntimeError('No se pudo verificar si existe otro editor. Recuperación aplazada.')
            if owner.stdout.strip()=='true':return {}
            if J.exists():apply(commit_map(),True)
        return {}
    with lock():
        if mode=='status':
            j=journal();current=read(F);ensure_current(current,j);backend()
            return {**baseline(dec(j['original']) if j else current),'separatorPreviewAvailable':separator_preview_available(current)}
        if mode=='preview':apply(json.loads(sys.argv[2]));return {}
        if mode=='recover':
            if J.exists():apply(commit_map(),True)
            return {}
        if mode=='verify':verify(json.loads(sys.argv[2]));return {}
        if mode=='commit':return commit(json.loads(sys.argv[2]))
        if mode=='resolve':return resolve(json.loads(sys.argv[2]))
        if mode=='adopt_height':return adopt_height(json.loads(sys.argv[2]))
        raise ValueError('modo no válido')
if __name__=='__main__':
    try:print(json.dumps({'ok':True,'values':run()},ensure_ascii=False))
    except Conflict as e:print(json.dumps({'ok':False,'error':str(e),'conflict':e.info},ensure_ascii=False));sys.exit(1)
    except Exception as e:print(json.dumps({'ok':False,'error':str(e)},ensure_ascii=False));sys.exit(1)
