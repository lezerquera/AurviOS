"""Bounded native projection and read-only transaction evidence."""
import json
import os
from pathlib import Path
import re
import secrets
import stat
import tempfile
from datetime import datetime

ROOT_STATE = Path('/var/lib/capsule/local-update/public')
LEAF = 'native-pacman.json'
ID = re.compile(r'[0-9a-f]{32}\Z')

def private_dir(path, owner=0):
    fd = os.open(path, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
    info = os.fstat(fd)
    if info.st_uid != owner or info.st_mode & 0o022:
        os.close(fd)
        raise PermissionError("untrusted native projection directory")
    return fd

def actor_tick(pid):
    return Path(f'/proc/{pid}/stat').read_text().rsplit(') ',1)[1].split()[19]

def read(path, uid, boot, owner=0):
    try:
        dirfd = private_dir(path, owner)
        try:
            fd = os.open(LEAF, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dirfd)
            with os.fdopen(fd, 'rb') as f:
                info = os.fstat(f.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_uid != owner or info.st_mode & 0o022:
                    return None
                raw = f.read(513)
        finally:
            os.close(dirfd)
        if len(raw) > 512:
            return None
        v = json.loads(raw)
        state = v['state']
        fields = {'kind','sessionId','seq','state','uid','boot','actor'} | ({'exitCode'} if state=='finished' else set())
        if 'detail' in v:
            if not valid_detail(v['detail']): return None
            fields.add('detail')
        if (set(v) != fields or v['kind'] != 'native-pacman-v1' or not ID.fullmatch(v['sessionId'])
            or type(v['seq']) is not int or not 1 <= v['seq'] <= 2147483647
            or type(v['uid']) is not int or v['uid'] != uid or v['boot'] != boot
            or state not in ('starting','running','waiting','finished','unconfirmed')
            or (state=='finished' and (type(v['exitCode']) is not int or not 0 <= v['exitCode'] <= 255))):
            return None
        out={k: x for k, x in v.items() if k not in ('uid','boot','actor')}
        if state in ('starting','running','waiting'):
            actor=v['actor']
            try:
                live=isinstance(actor,list) and len(actor)==2 and type(actor[0]) is int and actor[0]>0 and actor_tick(actor[0])==actor[1]
            except (OSError,IndexError,ValueError):
                live=False
            if not live:
                out['state']='unconfirmed'; out.pop('detail',None)
        return out
    except (OSError, ValueError, KeyError, TypeError):
        return None

class Writer:
    def __init__(self, uid, boot, path=ROOT_STATE, owner=0):
        self.owner=owner
        self.path, self.dirfd = Path(path), private_dir(path, owner)
        self.value = dict(kind='native-pacman-v1',sessionId=secrets.token_hex(16),seq=0,uid=uid,boot=boot,actor=[os.getpid(),actor_tick(os.getpid())])
    def update(self, state, code=None, detail=None):
        if self.value.get("state") in ("finished","unconfirmed"): return
        if self.value.get('state') == state and self.value.get('detail')==detail:
            return
        v = dict(self.value,state=state,seq=self.value['seq']+1)
        v.pop('detail',None)
        if detail and valid_detail(detail): v['detail']=detail
        if state == 'finished':
            v['exitCode'] = code
        name='.native-pacman-'+secrets.token_hex(12)
        fd=os.open(name,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=self.dirfd)
        try:
            with os.fdopen(fd,'wb') as f:
                f.write(json.dumps(v,separators=(',',':')).encode())
                f.flush()
                os.fchmod(f.fileno(),0o644)
            os.replace(name,LEAF,src_dir_fd=self.dirfd,dst_dir_fd=self.dirfd)
            self.value=v
            if state in ('finished','unconfirmed'):
                try: save_receipt(self,owner=self.owner)
                except OSError: pass  # Never retry the transaction for a storage failure.
        finally:
            try: os.unlink(name,dir_fd=self.dirfd)
            except FileNotFoundError: pass
    def close(self):
        os.close(self.dirfd)

# Only bounded presentation fields cross the public boundary.
NAME=r'[a-z0-9@_+][a-z0-9@_.+-]{0,95}'
PHASES=('run','download','keys','integrity','install','hooks','check','done',
        'empty','cancel','error','partial','unknown')
def valid_detail(d):
    return (isinstance(d,dict) and set(d)<=set('phase item index total percent kernel count amount rate userdb nsresource'.split())
            and d.get('phase') in PHASES and isinstance(d.get('phase'),str)
            and ('item' not in d or re.fullmatch(NAME,d['item']))
            and ('percent' not in d or type(d['percent']) is int and 0<=d['percent']<=100)
            and (('index' not in d and 'total' not in d) or
                 type(d.get('index')) is type(d.get('total')) is int and 1<=d['index']<=d['total']<=99999)
            and ('amount' not in d and 'rate' not in d or d['phase']=='download'
                 and re.fullmatch(SIZE,d.get('amount','')) and re.fullmatch(SIZE+'/s',d.get('rate','')))
            and ('count' not in d or d['phase']=='done' and type(d['count']) is int and 1<=d['count']<=99999)
            and ('kernel' not in d or d['kernel'] is True and d['phase']=='done')
            and all(k not in d or d['phase']=='done' and d[k] in ('recovered','pending','failed','unverified') for k in ('userdb','nsresource')))

BAR=r'\s+\[[#\-. =oOC]*\]\s+(\d{1,3})%'
STEP=re.compile(r'\(\s*(\d{1,5})/\s*(\d{1,5})\)\s+(checking keys in keyring|checking package integrity|(?:upgrading|installing|downgrading|removing|reinstalling) ('+NAME+r'))(?:'+BAR+r')?',re.ASCII)
SIZE=r'[0-9]{1,8}(?:\.[0-9]{1,3})? ?(?:[KMGTP]i)?B'
# %3s pads the one-character byte unit. Only correlate a complete redraw.
WIRE_SIZE=SIZE.replace(' ?',' {1,3}')
FILE=re.compile(r'('+NAME+r')\s+('+WIRE_SIZE+r')\s+('+WIRE_SIZE+r'/s)\s+(?:[0-9]{2,8}:[0-5][0-9]|--:--)'+BAR,re.ASCII)
class Observer:
    def __init__(self):
        self.tail=''
        self.detail={'phase':'run'}
        self.packages=set()
        self.empty=self.cancel=self.hooks=False
        self.pre_hooks=False

    def feed(self,text):
        for part in re.split(r'([\r\n])',text):
            if part in ('\r','\n'):
                if self.tail and len(self.tail)<=1024:
                    self.line(self.tail.strip())
                elif len(self.tail)>1024 and not self.hooks:
                    self.detail={'phase':'run'}
                self.tail=''
            elif len(self.tail)<=1024:
                self.tail+=part

    def line(self,s):
        if not s or self.hooks: return
        if s==':: Running pre-transaction hooks...':
            self.pre_hooks=True
            self.detail={'phase':'run'}
            return
        if self.pre_hooks:
            if s==':: Processing package changes...': self.pre_hooks=False
            return
        if s=='there is nothing to do': self.empty=True
        if s==':: Running post-transaction hooks...':
            self.hooks=True
            self.detail={'phase':'hooks'}
            return
        if s==':: Retrieving packages...':
            self.detail={'phase':'download'}
            return
        d={'phase':'run'}
        m=STEP.fullmatch(s)
        plain=re.fullmatch(r'(?:upgrading|installing|downgrading|removing|reinstalling) ('+NAME+r')\.\.\.',s)
        if plain:
            self.packages.add(plain[1])
            d=dict(phase='install',item=plain[1])
        elif s in ('checking keys in keyring...','checking package integrity...'):
            d=dict(phase='keys' if 'keys' in s else 'integrity')
        elif m:
            i,n,action,item,pct=m.groups()
            d=dict(phase='install' if item else 'keys' if 'keys' in action else 'integrity',
                   index=int(i),total=int(n))
            if item: d['item']=item
            if pct: d['percent']=int(pct)
            if valid_detail(d) and item: self.packages.add(item)
        elif self.detail['phase']=='download':
            d={'phase':'download'}
            m=FILE.fullmatch(s)
            if (m and int(m[4])<=100 and m[1]!='total'
                    and not m[1].endswith(('...','.db','.sig','.files','.part'))):
                d.update(item=m[1],amount=' '.join(m[2].split()),rate=' '.join(m[3].split()),percent=int(m[4]))
        self.detail=d if valid_detail(d) else {'phase':'run'}

class Evidence:
    def __init__(self,log=Path('/var/log/pacman.log'),db=Path('/var/lib/pacman/local')):
        self.log,self.db=log,db
        self.systemd_upgrade=None
        self.systemd_window=None
        try: self.kernel=(Path('/usr/lib/modules')/os.uname().release/'pkgbase').read_text().strip()
        except (OSError,ValueError): self.kernel=None
        try:
            self.before={p.name for p in db.iterdir() if p.is_dir()}
            self.start=log.stat()
        except OSError: self.start=None

    def installed(self):
        result={}
        for folder in self.db.iterdir():
            if not folder.is_dir(): continue
            raw=(folder/'desc').read_bytes()
            def field(k): return raw.split(b'%'+k+b'%\n',1)[1].split(b'\n',1)[0].decode()
            name=field(b'NAME')
            if name in result: raise ValueError
            result[name]=field(b'VERSION')
        return result

    def finish(self,obs,rc):
        self.systemd_upgrade=None
        self.systemd_window=None
        fallback=dict(phase='error' if rc else 'unknown')
        try:
            if not self.start or (self.db.parent/'db.lck').exists(): return fallback
            with self.log.open('rb') as f:
                st=os.fstat(f.fileno())
                if not os.path.samestat(st,self.start): return fallback
                f.seek(self.start.st_size)
                data=f.read(4194305)
                if len(data)>4194304 or not data.endswith(b'\n'): return fallback
                raw_rows=data.decode().splitlines()
                rows=[re.sub(r'^\[[^]]+\] ','',x) for x in raw_rows]
                if rows[0]!="[PACMAN] Running '/usr/bin/pacman -Syu'" or any(
                    x.startswith('[PACMAN] Running ') for x in rows[1:]): return fallback
                tx=[x for x in rows if x.startswith('[ALPM] transaction ')]
                changed={}
                inside=False
                for x in rows:
                    if x=='[ALPM] transaction started': inside=True
                    if x=='[ALPM] transaction completed': inside=False
                    if not x.startswith('[ALPM] ') or x.startswith(('[ALPM] running ','[ALPM] transaction ')): continue
                    m=re.fullmatch(r'\[ALPM\] (installed|upgraded|downgraded|removed|reinstalled) ('+NAME+r') \(([^()]+)\)',x)
                    if not m or not inside or m[2] in changed: return fallback
                    versions=m[3].split(' -> ')
                    if m[1] in ('upgraded','downgraded') and len(versions)!=2: return fallback
                    if m[1]!='installed' and m[2]+'-'+versions[0] not in self.before: return fallback
                    changed[m[2]]=None if m[1]=='removed' else m[3].split(' -> ')[-1]
                if not tx and not changed and not obs.packages:
                    if obs.cancel: return dict(phase='cancel')
                    if not rc and obs.empty: return dict(phase='empty')
                if rc: return dict(phase='partial' if changed else 'error')
                if tx!=['[ALPM] transaction started','[ALPM] transaction completed'] or not changed or set(changed)!=obs.packages:
                    return fallback
                installed=self.installed()
                if any(installed.get(k)!=v for k,v in changed.items()): return fallback
                end=self.log.stat()
                if (self.db.parent/"db.lck").exists() or not os.path.samestat(st,end) or end.st_size!=f.tell(): return fallback
                result=dict(phase='done',count=len(changed))
                if changed.get('systemd'):
                    moments={}
                    for raw,row in zip(raw_rows,rows):
                        m=re.fullmatch(r'\[ALPM\] upgraded (systemd(?:-libs)?) \(([^()]+)\)',row)
                        if m:
                            moments[m[1]]=raw[1:raw.find(']')]
                    if 'systemd' in moments:
                        self.systemd_upgrade=changed['systemd']
                        try:
                            stop=int(datetime.fromisoformat(moments['systemd']).timestamp())
                            start=int(datetime.fromisoformat(moments.get('systemd-libs',moments['systemd'])).timestamp())
                            self.systemd_window=(start,stop)
                        except (ValueError,OverflowError):
                            pass
                if self.kernel in ('linux','linux-lts','linux-zen','linux-hardened') and changed.get(self.kernel):
                    result['kernel']=True
                return result
        except (OSError,ValueError,IndexError): return fallback

# One root-owned history per uid. No terminal data, package inventory or control fields.
import struct
import time

def receipt_acl(uid):
    # Linux POSIX ACL v2: owner and named uid read only, group/other none.
    return struct.pack('<I',2)+b''.join(struct.pack('<HHI',tag,bits,who) for tag,bits,who in (
        (1,4,0xffffffff),(2,4,uid),(4,0,0xffffffff),(16,4,0xffffffff),(32,0,0xffffffff)))

def receipts(directory,uid,owner=0):
    try:
        fd=os.open(f'native-{uid}.json',os.O_RDONLY|os.O_NONBLOCK|os.O_NOFOLLOW,dir_fd=directory)
        with os.fdopen(fd,'rb') as f:
            st=os.fstat(fd)
            if (not stat.S_ISREG(st.st_mode) or st.st_uid!=owner or st.st_nlink!=1 or
                stat.S_IMODE(st.st_mode)!=0o440 or os.getxattr(fd,'system.posix_acl_access')!=receipt_acl(uid)):
                return []
            raw=f.read(4097)
        if len(raw)>4096: return []
        rows=json.loads(raw)
        if type(rows)!=list or len(rows)>8: return []
        seen=set()
        for r in rows:
            if (type(r)!=dict or set(r)-{'userdb','nsresource'}!={'uid','id','phase','count','time'} or
                any(k in r and (r['phase']!='done' or r[k] not in ('recovered','pending','failed','unverified')) for k in ('userdb','nsresource')) or
                type(r['uid'])!=int or r['uid']!=uid or not ID.fullmatch(r['id']) or r['id'] in seen or
                r['phase'] not in ('done','empty','error','cancel','partial','unknown') or
                type(r['time'])!=int or not 0<r['time']<=253402300799 or type(r['count'])!=int or
                not (1<=r['count']<=99999 if r['phase']=='done' else r['count']==0)): return []
            seen.add(r['id'])
        return rows
    except (OSError,ValueError,TypeError,RecursionError):
        return []

def save_receipt(writer,owner=0):
    v=writer.value
    if v['state'] not in ('finished','unconfirmed'): return
    uid=v['uid']
    directory=writer.dirfd
    rows=receipts(directory,uid,owner)
    if any(r['id']==v['sessionId'] for r in rows): return
    detail=v.get('detail',{})
    phase=detail.get('phase')
    code=v.get('exitCode')
    if (v['state']!='finished' or phase not in ('done','empty','error','cancel','partial') or
        phase=='done' and not detail.get('count') or phase in ('done','empty') and code!=0 or
        phase in ('error','partial') and not code):
        phase='unknown'
    row=dict(uid=uid,id=v['sessionId'],phase=phase,time=int(time.time()),
             count=detail['count'] if phase=='done' else 0)
    for key in ('userdb','nsresource'):
        if phase=='done' and detail.get(key) in ('recovered','pending','failed','unverified'):
            row[key]=detail[key]
    name='.receipt-'+secrets.token_hex(16)
    fd=os.open(name,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=directory)
    try:
        with os.fdopen(fd,'wb') as f:
            f.write(json.dumps([row]+rows[:7],separators=(',',':')).encode())
            f.flush()
            os.setxattr(fd,'system.posix_acl_access',receipt_acl(uid))
            os.fsync(fd)
        os.replace(name,f'native-{uid}.json',src_dir_fd=directory,dst_dir_fd=directory)
        os.fsync(directory)
    finally:
        try: os.unlink(name,dir_fd=directory)
        except FileNotFoundError: pass
