"""Post-ALPM recovery for a fixed registry of vendor pairs, never a generic executor.

Run only from the already authorized native update session, after verified success.
Preserve package status and report runtime health separately. No package mutation.
"""
from datetime import datetime
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import socket
import struct
from typing import NamedTuple
import subprocess
import time

class Profile(NamedTuple):
    key: str
    daemon: str
    worker: str
    endpoint: str
    api: str
    def units(self):
        return self.daemon+'.service',self.daemon+'.socket'

# Closed static registry; no caller-supplied unit, method, path or arguments.
PROFILES=(
    Profile('userdb','systemd-userdbd','systemd-userwork',
            '/run/systemd/userdb/io.systemd.NameServiceSwitch','io.systemd.NameServiceSwitch'),
    Profile('nsresource','systemd-nsresourced','systemd-nsresourcework',
            '/run/systemd/io.systemd.NamespaceResource','io.systemd.NamespaceResource'),
)
SYSCTL=('/usr/bin/systemctl','--system','--no-ask-password','--no-pager')
FIELDS=('Id','LoadState','ActiveState','SubState','Result','FragmentPath',
        'DropInPaths','NeedDaemonReload','StateChangeTimestampMonotonic')
ENV={'LC_ALL':'C','LANG':'C','PATH':'/usr/bin','HOME':'/root','SYSTEMD_PAGER':'cat'}

def command(argv, timeout=5):
    try:
        p=subprocess.run(argv,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL,env=ENV,timeout=timeout,check=False)
        return p.stdout.decode('utf-8',errors='strict') if p.returncode==0 and len(p.stdout)<=131072 else None
    except (OSError,subprocess.TimeoutExpired,UnicodeError):
        return None

def states(profile,run=command):
    result={}
    for unit in profile.units():
        out=run(SYSCTL+('show','--property='+','.join(FIELDS),'--',unit))
        if out is None: return None
        pairs=[row.partition('=') for row in out.splitlines()]
        if any(not sep for _,sep,_ in pairs): return None
        v={key:value for key,_,value in pairs}
        if len(pairs)!=len(v) or set(v)!=set(FIELDS) or v['Id']!=unit: return None
        result[unit]=v
    return result

def stock(s):
    return s and all(v['LoadState']=='loaded' and v['FragmentPath']=='/usr/lib/systemd/system/'+u
                     and not v['DropInPaths'] and v['NeedDaemonReload']=='no' for u,v in s.items())

def active(s):
    return s and all(v['ActiveState']=='active' and v['Result']=='success' for v in s.values())

def before(run=command):
    # The update may take time; record monotonic start and original health.
    return time.monotonic_ns()//1000, {p.key:states(p,run) for p in PROFILES}

def fresh_failure(s, started, profile):
    service,listener=profile.units()
    return (s and all(v['ActiveState']=='failed' for v in s.values())
            and s[service]['Result']=='start-limit-hit'
            and s[listener]['Result']=='service-start-limit-hit'
            and all(v['StateChangeTimestampMonotonic'].isdigit() and
                    int(v['StateChangeTimestampMonotonic'])>=started for v in s.values()))

def worker_exec_failure_message(message):
    # systemd's own parent reports this exact second form even when the
    # child could not emit its ENOENT line during executable/library replacement.
    return isinstance(message,str) and (
        message=='Failed to start worker process: No such file or directory' or
        bool(re.fullmatch(r'Worker [1-9][0-9]{0,9} failed to execute worker binary, exiting\.',message)))

def correlated_worker_failure(window, profile, run=command):
    """Require scoped worker-exec failure evidence around the verified ALPM times."""
    if not window: return False
    a,b=window
    if not (0<a<=b and b-a<600): return False
    service,_=profile.units()
    out=run(('/usr/bin/journalctl','--boot=0','--unit='+service,'--since=@'+str(a-2),
             '--until=@'+str(b+10),'--output=json','--no-pager','--lines=100',
             '--output-fields=MESSAGE,_SYSTEMD_UNIT,__REALTIME_TIMESTAMP'))
    if out is None: return False
    try:
        for row in out.splitlines():
            data=json.loads(row)
            stamp=int(data.get('__REALTIME_TIMESTAMP','0'))
            if (data.get('_SYSTEMD_UNIT')==service and (a-2)*1000000<=stamp<=(b+10)*1000000
                and worker_exec_failure_message(data.get('MESSAGE'))):
                return True
    except (ValueError,TypeError,AttributeError):
        return False
    return False

def mtree_records(dbdir, owner):
    p=dbdir/'mtree'
    info=p.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid!=owner or info.st_mode&0o022:
        raise ValueError('untrusted mtree')
    with gzip.open(p,'rt',encoding='utf-8') as fh:
        raw=fh.read(4*1024*1024+1)
    if len(raw)>4*1024*1024: raise ValueError('oversize mtree')
    res={}; defaults={}
    for line in raw.splitlines():
        pieces=line.split()
        if not pieces: continue
        attrs=dict(p.split('=',1) for p in pieces[1:] if '=' in p)
        if pieces[0]=='/set':
            defaults.update(attrs); continue
        if pieces[0]=='/unset':
            for key in pieces[1:]: defaults.pop(key,None)
            continue
        if not pieces[0].startswith('./'): continue
        name=pieces[0][2:]
        if name in res: raise ValueError('duplicate mtree')
        res[name]={**defaults,**attrs}
    return res

def check_regular(root,name,records,owner):
    p=root/name
    record=records.get(name,{})
    info=p.lstat()
    if (not stat.S_ISREG(info.st_mode) or info.st_uid!=owner or info.st_mode&0o022
        or not re.fullmatch('[0-7]{3,4}',record.get('mode',''))
        or stat.S_IMODE(info.st_mode)!=int(record['mode'],8)
        or not re.fullmatch('[a-f0-9]{64}',record.get('sha256digest',''))
        or not record.get('size','').isdigit() or info.st_size!=int(record['size'])
        or info.st_size>64*1024*1024):
        return False
    with p.open('rb') as fh:
        return hashlib.file_digest(fh,'sha256').hexdigest()==record['sha256digest']

def package_ok(version,profile,root=Path('/'),owner=0):
    # Root-owned ALPM mtree comes from the transaction verified by Evidence.
    # Check exact executable and vendor-unit bytes plus shared library dependency.
    if not isinstance(version,str) or not re.fullmatch(r'[0-9][A-Za-z0-9._+-]{0,47}',version): return False
    try:
        base=root/'var/lib/pacman/local'
        def trusted_dir(p):
            st=p.lstat()
            return stat.S_ISDIR(st.st_mode) and st.st_uid==owner and not st.st_mode&0o022
        if not all(trusted_dir(p) for p in (base,base/('systemd-'+version),base/('systemd-libs-'+version))):
            return False
        system=mtree_records(base/('systemd-'+version),owner)
        libs=mtree_records(base/('systemd-libs-'+version),owner)
        service, listener = profile.units()
        wanted=['usr/lib/systemd/'+profile.daemon,'usr/lib/systemd/'+profile.worker,
                'usr/lib/systemd/system/'+service,'usr/lib/systemd/system/'+listener,
                'usr/bin/varlinkctl']
        wanted.extend('usr/lib/systemd/libsystemd-'+kind+'-'+version+'.so'
                      for kind in ('shared','core'))
        if not all(check_regular(root,n,system,owner) for n in wanted): return False
        link='usr/lib/libsystemd.so.0'
        target=libs.get(link,{}).get('link','')
        p=root/link
        if (not re.fullmatch(r'libsystemd\.so\.0\.[0-9.]+',target)
            or not p.is_symlink() or p.lstat().st_uid!=owner or os.readlink(p)!=target):
            return False
        return check_regular(root,'usr/lib/'+target,libs,owner)
    except (OSError,ValueError,UnicodeError):
        return False

def lookup_namespace(profile, connector=socket.socket):
    # Real negative UserDatabase lookup (UID 0 is not a managed namespace UID).
    # Verify an exact worker reply, not transport liveness, and never allocate
    # a namespace, map a range or modify resources.
    try:
        with connector(socket.AF_UNIX,socket.SOCK_STREAM) as sock:
            stop=time.monotonic()+4
            sock.settimeout(4)
            sock.connect(profile.endpoint)
            peer=sock.getsockopt(socket.SOL_SOCKET,socket.SO_PEERCRED,struct.calcsize('3i'))
            if struct.unpack('3i',peer)[1]!=0: return False
            payload=dict(method='io.systemd.UserDatabase.GetUserRecord',
                         parameters=dict(uid=0,service=profile.api))
            sock.sendall(json.dumps(payload,separators=(',',':')).encode()+bytes((0,)))
            reply=bytearray()
            while len(reply)<16384:
                left=stop-time.monotonic()
                if left<=0:return False
                sock.settimeout(left)
                chunk=sock.recv(min(4096,16384-len(reply)))
                if not chunk:return False
                reply.extend(chunk)
                if 0 in chunk:
                    body,sep,rest=reply.partition(bytes((0,)))
                    if rest:return False
                    v=json.loads(body)
                    return (isinstance(v,dict) and set(v)<={'error','parameters'}
                            and v.get('error')=='io.systemd.UserDatabase.NoRecordFound'
                            and v.get('parameters',{})=={})
            return False
    except (OSError,ValueError,TypeError,struct.error):
        return False

def verified_query(profile,run=command,namespace_lookup=lookup_namespace):
    if profile.key=='nsresource':return namespace_lookup(profile)
    # Bypass libc/NSS fallback; exact vendor varlink endpoint, no personal account data.
    out=run(('/usr/bin/varlinkctl','--timeout=4','--json=short','call',
             profile.endpoint,'io.systemd.UserDatabase.GetUserRecord',
             json.dumps(dict(uid=0,service=profile.api),separators=(',',':'))),timeout=6)
    if out is None: return False
    try:
        obj=json.loads(out)
        record=obj.get('record',{})
        return record.get('uid')==0 and record.get('userName')=='root'
    except (ValueError,AttributeError,TypeError):
        return False

def recover_one(profile, original, version, window, permitted, run=command,
                integrity=package_ok, busy=lambda:Path('/var/lib/pacman/db.lck').exists(),
                namespace_lookup=lookup_namespace):
    """Status only. No mutation unless every invariant and auth is met."""
    try:
        current=states(profile,run)
        if not current: return 'unverified'
        service,listener=profile.units()
        if active(current) or (current[listener]['ActiveState']=='active' and
            current[listener]['Result']=='success' and current[service]['ActiveState']=='inactive'
            and current[service]['Result']=='success'):
            return None
        started,baseline=original
        old=baseline.get(profile.key)
        if not (stock(old) and active(old) and stock(current)
                and fresh_failure(current,started,profile) and correlated_worker_failure(window,profile,run)
                and not busy() and integrity(version,profile) and not busy() and permitted()):
            return 'pending'
        # Re-read just before action. No healthy service will be restarted.
        if states(profile,run)!=current or busy(): return 'pending'
        # Already authorized fixed pair. Complete the two-command action once;
        # no daemon-reexec, no other service restart, no loop.
        if run(SYSCTL+('reset-failed','--',service,listener)) is None: return 'failed'
        if run(SYSCTL+('start','--',listener,service),timeout=12) is None: return 'failed'
        after=states(profile,run)
        if not (active(after) and stock(after) and verified_query(profile,run,namespace_lookup) and active(states(profile,run))):
            return 'failed'
        return 'recovered'
    except (OSError,ValueError,TypeError,KeyError):
        return 'unverified'


def recover_all(original,version,window,permitted,run=command,integrity=package_ok,
                busy=lambda:Path('/var/lib/pacman/db.lck').exists(),namespace_lookup=lookup_namespace):
    result={}
    for profile in PROFILES:
        status=recover_one(profile,original,version,window,permitted,run,integrity,busy,namespace_lookup)
        if status is not None:result[profile.key]=status
    return result
