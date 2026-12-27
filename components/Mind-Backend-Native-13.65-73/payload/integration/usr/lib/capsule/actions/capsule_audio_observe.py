"""Voluntary read-only route observation in ordinary local Pulse/PipeWire session.
No mutation, history or provider; private executor guard stays unchanged.
"""
from aurvios_messages import _ as _aurvi_tr
import json,os,socket,stat,struct,subprocess,time
from pathlib import Path
def label(value,fallback):
    if not isinstance(value,str):return fallback
    s=''.join(c if c.isalnum() or c in ' ._-()/+' else ' ' for c in value.strip())[:64].strip()
    return s or fallback
def endpoint(path,uid):
    for p in (path.parent.parent,path.parent):
        st=p.stat(follow_symlinks=False)
        if not stat.S_ISDIR(st.st_mode) or st.st_uid!=uid:raise ValueError('untrusted runtime')
    st=path.stat(follow_symlinks=False)
    if not stat.S_ISSOCK(st.st_mode) or st.st_uid!=uid:raise ValueError('untrusted socket')
    with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as peer:
        peer.settimeout(.3);peer.connect(str(path))
        pid,owner,_=struct.unpack('3i',peer.getsockopt(socket.SOL_SOCKET,socket.SO_PEERCRED,12))
    if pid<=0 or owner!=uid:raise ValueError('untrusted peer')
    start=Path('/proc',str(pid),'stat').read_text().rsplit(')',1)[1].split()[19]
    return (st.st_dev,st.st_ino,pid,start)
def project(sinks,streams,default):
    if not isinstance(sinks,list) or not 1<=len(sinks)<=32 or not isinstance(streams,list) or len(streams)>32:raise ValueError('unbounded list')
    out={}
    for r in sinks:
        i=r.get('index');name=r.get('name')
        if type(i) is not int or i in out or not isinstance(name,str) or len(name)>256 or type(r.get('mute')) is not bool:raise ValueError('ambiguous output')
        out[i]=(name,label(r.get('description'),label(name,_aurvi_tr('Salida sin nombre'))),r.get('mute'))
    defaults=[r for r in out.values() if r[0]==default]
    if len(defaults)!=1:raise ValueError('default unknown')
    rows=[];seen=set()
    for r in streams:
        i=r.get('index');sink=r.get('sink')
        if type(i) is not int or i in seen or sink not in out:raise ValueError('unstable route')
        seen.add(i)
        if type(r.get('corked')) is not bool or type(r.get('mute')) is not bool:raise ValueError('unknown audio state')
        if r.get('corked') is not False:continue
        props=r.get('properties',{})
        if not isinstance(props,dict):raise ValueError('invalid metadata')
        o=out[sink]
        rows.append((i,label(props.get('application.name'),_aurvi_tr('Aplicación sin nombre')),o[1],o[0]==default,r.get('mute') is True or o[2] is True,sink))
    return (defaults[0][1],tuple(sorted(rows)))
def summarize_routes(default,rows):
    # Presentation only: distinct sink IDs and mute states remain separate.
    groups={}
    for _,app,out,is_default,muted,sink in rows:
        key=(app,out,is_default,muted,sink)
        groups[key]=groups.get(key,0)+1
    lines=[_aurvi_tr('Salida principal: ')+default+'.','', _aurvi_tr('Aplicaciones con reproducción activa:')]
    for (app,out,is_default,muted,_),count in list(groups.items())[:8]:
        suffix=' · '+str(count)+_aurvi_tr(' flujos') if count>1 else ''
        lines.append('• '+app+': '+out+(_aurvi_tr(' · principal') if is_default else _aurvi_tr(' · otra salida'))+suffix+(_aurvi_tr(' · silenciado') if muted else ''))
    if len(groups)>8:lines.append(_aurvi_tr('Hay más rutas activas; la lista está acotada.'))
    lines.extend(['',_aurvi_tr('Qué puedes comprobar ahora:')])
    if any(key[3] for key in groups):
        lines.append(_aurvi_tr('Hay una ruta silenciada. Abre el control de sonido y comprueba el silencio de esa aplicación o salida.'))
    if any(not key[2] for key in groups):
        lines.append(_aurvi_tr('Hay reproducción en una salida distinta de la principal. Comprueba que sea el altavoz o auricular que quieres usar.'))
    if not any(key[3] or not key[2] for key in groups):
        lines.append(_aurvi_tr('La reproducción está dirigida a la salida principal. Comprueba el volumen de la aplicación y que el altavoz o los auriculares estén conectados.'))
    lines.extend(['',_aurvi_tr('Pude identificar las rutas, pero no confirmar que se oigan. No he cambiado nada. La reparación automática de esta sesión aún no está disponible.')])
    return '\n'.join(lines)
def inspect():
    uid=os.getuid();runtime=Path('/run/user')/str(uid);path=runtime/'pulse/native'
    fallback={'phase':'unavailable','answer':_aurvi_tr('No pude comprobar las rutas de sonido de tu sesión. Reproduce un sonido y vuelve a consultar. No hice cambios.')}
    if uid==0 or os.environ.get('XDG_RUNTIME_DIR')!=str(runtime):return fallback
    try:
        identity=endpoint(path,uid);deadline=time.monotonic()+5.0
        env={'PATH':'/usr/bin','LC_ALL':'C','HOME':str(runtime),'XDG_RUNTIME_DIR':str(runtime),'PULSE_SERVER':'unix:'+str(path)}
        def read(*args):
            remaining=deadline-time.monotonic()
            if remaining<=0:raise TimeoutError('read deadline')
            p=subprocess.run(['/usr/bin/pactl',*args],stdin=subprocess.DEVNULL,capture_output=True,text=True,env=env,timeout=min(1.2,remaining),check=True)
            if len(p.stdout)>262144:raise ValueError('unbounded output')
            return p.stdout.strip()
        def snap():return project(json.loads(read('-f','json','list','sinks')),json.loads(read('-f','json','list','sink-inputs')),read('get-default-sink'))
        first=snap();second=snap()
        if first!=second or endpoint(path,uid)!=identity:raise ValueError('changed route')
        default,rows=second
        if not rows:return {'phase':'guide_playback','answer':_aurvi_tr('La salida predeterminada es ')+default+_aurvi_tr('. No hay una reproducción activa comprobada. Reproduce un sonido en la aplicación y vuelve a consultar. No hice cambios.')}
        return {'phase':'unavailable','answer':summarize_routes(default,rows)}
    except (OSError,RuntimeError,ValueError,TypeError,KeyError,TimeoutError,subprocess.SubprocessError):return fallback
