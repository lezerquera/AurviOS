"""Production audio route preflight over existing typed Check, observation only.

This module deliberately cannot execute. A trusted production decision operator
and executor must be integrated separately; no lab identity or authority is reused.
"""
import hashlib,json,os,re,subprocess,time
from pathlib import Path
from capsule_audio_observe import endpoint,label
from capsule_update_workflow import Check

def canon(x):return json.dumps(x,sort_keys=True,ensure_ascii=True,separators=(',',':'),allow_nan=False)
def digest(x):return hashlib.sha256(canon(x).encode()).hexdigest()
def integer(x):
    if type(x) is not int or not 0<=x<2**32:raise ValueError('invalid index')
    return x
def serial(row):
    prop=row.get('properties')
    if not isinstance(prop,dict):raise ValueError('missing properties')
    val=prop.get('object.serial')
    if not isinstance(val,str) or not re.fullmatch(r'[0-9]{1,20}',val):raise ValueError('missing serial')
    return val
def state(row,k):
    if type(row.get(k)) is not bool:raise ValueError('unknown '+k)
    return row[k]
def volume(row):
    vals=row.get('volume')
    if not isinstance(vals,dict) or not 1<=len(vals)<=16:raise ValueError('unknown volume')
    if any(not isinstance(v,dict) for v in vals.values()):raise ValueError('unknown volume')
    vals={k:v.get('value') for k,v in vals.items()}
    if not vals or any(type(v) is not int or not 0<=v<2**32 for v in vals.values()):raise ValueError('unknown volume')
    return vals
def project(server,sinks,inputs,default):
    if not isinstance(sinks,list) or not 1<=len(sinks)<=32 or not isinstance(inputs,list) or len(inputs)>64:
        raise ValueError('unbounded list')
    outputs={}
    names=set()
    for r in sinks:
        i=integer(r.get('index'));name=r.get('name')
        if r.get('driver')!='PipeWire' or r.get('properties',{}).get('media.class')!='Audio/Sink':
            raise ValueError('unsupported output')
        if i in outputs or not isinstance(name,str) or not 1<=len(name)<=256 or name in names:
            raise ValueError('ambiguous output')
        names.add(name)
        outputs[i]={'index':i,'serial':serial(r),'name':name,'label':label(r.get('description'),'Salida sin nombre'),
                    'mute':state(r,'mute'),'volume':volume(r)}
    if default not in names:raise ValueError('unknown default')
    rows=[]; ids=set()
    for r in inputs:
        i=integer(r.get('index'));target=integer(r.get('sink'))
        if i in ids or target not in outputs or r.get('driver')!='PipeWire':raise ValueError('ambiguous stream')
        ids.add(i)
        rows.append({'index':i,'serial':serial(r),'label':label(r.get('properties',{}).get('application.name'),'Aplicación sin nombre'),
                     'sink_serial':outputs[target]['serial'],'sink_index':target,
                     'mute':state(r,'mute'),'corked':state(r,'corked'),'volume':volume(r)})
    if len({r['serial'] for r in outputs.values()})!=len(outputs) or len({r['serial'] for r in rows})!=len(rows):
        raise ValueError('duplicate serial')
    return {'server':list(server),'default':default,'outputs':sorted(outputs.values(),key=lambda r:r['index']),
            'streams':sorted(rows,key=lambda r:r['index'])}
def snapshot():
    uid=os.getuid();runtime=Path('/run/user')/str(uid)
    if uid==0 or os.environ.get('XDG_RUNTIME_DIR')!=str(runtime):raise ValueError('ordinary user session required')
    return read_runtime(runtime)

def read_runtime(runtime):
    uid=os.getuid();runtime=Path(runtime);path=runtime/'pulse/native'
    if uid==0 or not runtime.is_absolute():raise ValueError('ordinary user session required')
    boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip()
    peer=endpoint(path,uid);server=(boot,uid,*peer);deadline=time.monotonic()+5
    env={'PATH':'/usr/bin','LC_ALL':'C','HOME':str(runtime),'XDG_RUNTIME_DIR':str(runtime),'PULSE_SERVER':'unix:'+str(path)}
    def read(*args):
        left=deadline-time.monotonic()
        if left<=0:raise TimeoutError('read deadline')
        p=subprocess.run(['/usr/bin/pactl',*args],stdin=subprocess.DEVNULL,capture_output=True,text=True,
                         env=env,timeout=min(1.2,left),check=True)
        if len(p.stdout)>262144:raise ValueError('unbounded output')
        return p.stdout.strip()
    def read_all():
        return project(server,json.loads(read('-f','json','list','sinks')),
            json.loads(read('-f','json','list','sink-inputs')),read('get-default-sink'))
    a=read_all();b=read_all()
    if a!=b or endpoint(path,uid)!=peer:raise ValueError('route changed')
    return b
def token(snap,kind,r):return digest([snap['server'],kind,r['index'],r['serial']])
def resolve(snap,source,destination):
    a=[x for x in snap['streams'] if token(snap,'stream',x)==source]
    b=[x for x in snap['outputs'] if token(snap,'output',x)==destination]
    if len(a)!=1 or len(b)!=1:raise ValueError('selection changed')
    return a[0],b[0]
def choices(snap):
    out={r['serial']:r for r in snap['outputs']}
    return {'streams':[{'token':token(snap,'stream',r),'label':r['label']+' · '+out[r['sink_serial']]['label']}
                       for r in snap['streams'] if not r['corked']],
            'outputs':[{'token':token(snap,'output',r),'label':r['label']+(' · principal' if r['name']==snap['default'] else '')}
                       for r in snap['outputs']]}
def assess(snap,stream,dest):
    a,b=resolve(snap,stream,dest)
    src=next(r for r in snap['outputs'] if r['index']==a['sink_index'] and r['serial']==a['sink_serial'])
    # This is a plan candidate for one route only, not a permission.
    if a['corked'] or a['mute'] or b['mute']:return Check('unavailable')
    ident=canon({'snapshot':snap,'stream':stream,'destination':dest})
    if src['serial']==b['serial']:return Check('no_changes',identity=ident)
    return Check('compatible',((a['label'],src['label'],b['label']),),baseline=(('predeterminada',snap['default']),),identity=ident)
def classify_after(check,current):
    """Pure comparison; never claims audibility and never initiates an action."""
    if check.phase!='compatible': return 'unknown'
    data=json.loads(check.identity);before=data['snapshot']
    if current.get('server')!=before['server']:return 'unknown'
    expected=json.loads(canon(before));a,b=resolve(expected,data['stream'],data['destination'])
    a['sink_index']=b['index'];a['sink_serial']=b['serial']
    if current!=expected:return 'unknown'
    return 'route_confirmed_not_audibility'
class ReadOnlyBackend:
    execution_ready=False
    def __init__(self,stream,dest,reader=snapshot):
        self.stream=stream;self.dest=dest;self.reader=reader
    def check(self):
        try:return assess(self.reader(),self.stream,self.dest)
        except (OSError,RuntimeError,ValueError,KeyError,TypeError,StopIteration,subprocess.SubprocessError):return Check('unavailable')
