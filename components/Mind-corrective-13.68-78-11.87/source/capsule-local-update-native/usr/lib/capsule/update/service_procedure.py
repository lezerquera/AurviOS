"""Closed Local service-recovery catalog and root-owned evidence/attempt ledger.

No daemon, caller-supplied commands or arbitrary service names. Read-only
assessment; privileged executor revalidates the plan and persists one attempt
before any mutation. Root-store paths are fixed in production; tests inject
isolated state, command/clock doubles, and never act on the installed host.
"""
from dataclasses import dataclass
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import secrets
import stat
import time
import subprocess
import fcntl

import post_userdb as post
import incident_link as trace
from native_root_state import private_dir, actor_tick

PROFILE_MAP={profile.key:profile for profile in post.PROFILES}
VERSION=1
MAX_RECORD=32768
TTL_NS=120_000_000_000
MAX_AGE_NS=24*3600*1_000_000_000
STABILITY_SECONDS=2.0
PUBLIC=Path('/var/lib/capsule/local-update/public')
LOCK=Path('/run/capsule-native-update.lock')
HEX=re.compile('[a-f0-9]{64}\\Z')
SHORT=re.compile('[a-f0-9]{32}\\Z')
VERSION_RE=re.compile(r'[0-9][A-Za-z0-9._+-]{0,47}\Z')
BOOT_RE=re.compile('[a-f0-9-]{36}\\Z')
SID_RE=re.compile(r'[A-Za-z0-9_-]{1,64}\Z')
RESULTS=('pending','attempting','recovered','failed','unverified')
LABELS={'userdb':'User Database Manager','nsresource':'Namespace Resource Manager'}
SCOPES={'userdb':'Consulta directa de cuenta local por el multiplexor Varlink',
        'nsresource':'Consulta negativa al registro de rangos; no se asignan espacios de nombres'}

def now_ns():
    return time.clock_gettime_ns(time.CLOCK_BOOTTIME)

def canonical(x):
    return json.dumps(x,sort_keys=True,separators=(',',':'),ensure_ascii=True,allow_nan=False).encode()

def digest(x):
    return sha256(canonical(x)).hexdigest()

def ishex(x,n=64):
    return isinstance(x,str) and bool((HEX if n==64 else SHORT).fullmatch(x))

def budgeted(seconds):
    deadline=time.monotonic()+seconds
    def run(argv,timeout=5):
        remaining=deadline-time.monotonic()
        return post.command(argv,timeout=min(timeout,remaining)) if remaining>0 else None
    return run

def context():
    # Same active local Wayland seat criteria as contracts.local_session,
    # with a fixed aggregate deadline and bounded session count.
    run=budgeted(5)
    listing=run(('/usr/bin/loginctl','list-sessions','--no-legend','--no-pager'),timeout=3)
    if listing is None:raise ValueError('session unavailable')
    rows=listing.splitlines()
    if len(rows)>32:raise ValueError('too many sessions')
    seats=[]
    for row in rows:
        fields=row.split()
        if len(fields)<2 or not fields[1].isdigit():raise ValueError('invalid session row')
        sid,uid=fields[0],int(fields[1])
        if not SID_RE.fullmatch(sid):raise ValueError('invalid session identifier')
        if not 1000<=uid<2**31 or uid==65534:continue
        raw=run(('/usr/bin/loginctl','show-session',sid,'-p','Type','-p','Active','-p','Remote',
                 '-p','LockedHint','-p','Seat'),timeout=2)
        if raw is None:raise ValueError('session unavailable')
        values=dict(line.split('=',1) for line in raw.splitlines() if '=' in line)
        if values==dict(Type='wayland',Active='yes',Remote='no',LockedHint='no',Seat='seat0'):
            seats.append((sid,uid))
    if len(seats)!=1:raise ValueError('no unique active local Wayland session')
    sid,uid=seats[0]
    return dict(uid=uid,sid=sid,boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip())

def valid_context(ctx):
    return (type(ctx) is dict and set(ctx)=={'uid','sid','boot'}
            and type(ctx['uid']) is int and 1000<=ctx['uid']<2**31
            and ctx['uid']!=65534 and isinstance(ctx['sid'],str) and SID_RE.fullmatch(ctx['sid'])
            and isinstance(ctx['boot'],str) and BOOT_RE.fullmatch(ctx['boot']))

def unit_policy(profile,run=post.command):
    out={}
    for unit in profile.units():
        raw=run(post.SYSCTL+('show','--property=Id,UnitFileState,UnitFilePreset','--',unit))
        if raw is None: return None
        rows=[line.partition('=') for line in raw.splitlines()]
        vals={k:v for k,s,v in rows if s}
        if len(rows)!=len(vals) or set(vals)!={'Id','UnitFileState','UnitFilePreset'} or vals['Id']!=unit:
            return None
        out[unit]={k:vals[k] for k in ('UnitFileState','UnitFilePreset')}
    return out

def permitted_policy(profile,policy):
    if not isinstance(policy,dict) or set(policy)!=set(profile.units()):return False
    service,listener=profile.units()
    # Exact vendor policy observed for both stock pairs in the real Rev4 guest.
    # No attempts on disabled, masked, linked or unexpected policies.
    return (policy[service].get('UnitFileState')=='indirect' and
            policy[listener].get('UnitFileState') in ('enabled','enabled-runtime'))

def jobs_clear(profile,run=post.command):
    txt=run(post.SYSCTL+('list-jobs','--no-legend','--plain'))
    if txt is None:return False
    for line in txt.splitlines():
        if not line.strip() or line.strip()=='No jobs running.':continue
        fields=line.split()
        if len(fields)<4 or not fields[0].isdigit():return False
        if fields[1] in profile.units():return False
    return True

def busy():
    # Existing Pacman database lock is never removed or modified. The native
    # front-end lock is also taken by the privileged standalone executor.
    return Path('/var/lib/pacman/db.lck').exists()

def fixed_state(profile,state):
    return (isinstance(state,dict) and set(state)==set(profile.units()) and
            all(isinstance(v,dict) and set(v)==set(post.FIELDS) and
                all(isinstance(x,str) and len(x)<=4096 for x in v.values()) and v['Id']==u
                for u,v in state.items()))

def immutable(record):
    v={k:record[k] for k in ('schema','episode','target','boot','uid','update_id','version','window',
                                  'started','created_ns','pre','post','policy_pre','policy_post','correlated')}
    if 'trace' in record:v['trace']=record['trace']
    return v

def valid_record(record,profile):
    try:
        immutable_keys=set(immutable(record))
        if not (type(record) is dict and set(record)==immutable_keys|{'revision','status','attempt','observations'}
                and record['schema']==VERSION and record['target']==profile.key
                and ('trace' not in record or trace.valid_binding(record['trace']))
                and ishex(record['episode']) and ishex(record['revision'])
                and record['revision']==digest(immutable(record)) and ishex(record['update_id'],32)
                and isinstance(record['boot'],str) and BOOT_RE.fullmatch(record['boot'])
                and type(record['uid']) is int and 1000<=record['uid']<2**31
                and type(record['created_ns']) is int and record['created_ns']>0
                and type(record['started']) is int and record['started']>0
                and isinstance(record['version'],str) and VERSION_RE.fullmatch(record['version'])
                and type(record['window']) is list and len(record['window'])==2
                and all(type(x) is int and x>0 for x in record['window'])
                and 0<=record['window'][1]-record['window'][0]<600
                and fixed_state(profile,record['pre']) and fixed_state(profile,record['post'])
                and type(record['correlated']) is bool and record['status'] in RESULTS):return False
        for k in ('policy_pre','policy_post'):
            v=record[k]
            if v is not None and (type(v) is not dict or set(v)!=set(profile.units())
                or any(type(x) is not dict or set(x)!={'UnitFileState','UnitFilePreset'}
                       or any(not isinstance(y,str) or len(y)>64 for y in x.values()) for x in v.values())):return False
        a=record['attempt']
        if a is not None and not (type(a) is dict and set(a)=={'id','source','claimed_ns','actor'}
              and ishex(a['id']) and a['source'] in ('update','standalone')
              and type(a['claimed_ns']) is int and a['claimed_ns']>0 and
              type(a['actor']) is list and len(a['actor'])==2 and type(a['actor'][0]) is int
              and isinstance(a['actor'][1],str) and a['actor'][1].isdigit()):return False
        obs=record['observations']
        if not (type(obs) is list and len(obs)<=2 and all(type(o) is dict and
                set(o) in ({'state','query','journal','when_ns'},{'state','query','journal','when_ns','state_token'}) and
                ('state_token' not in o or o['state_token'] is None or ishex(o['state_token'])) and type(o['state']) is bool
                and type(o['query']) is bool and type(o['journal']) is bool
                and type(o['when_ns']) is int for o in obs)):return False
        if record['status']=='pending' and a is not None:return False
        if record['status']!='pending' and a is None:return False
        if record['status']=='recovered' and not verification_passed(obs):return False
        return True
    except (KeyError,ValueError,TypeError,OverflowError):
        return False

class Store:
    """Root-owned atomic bounded history per fixed target. User can only read."""
    def __init__(self,path=PUBLIC,owner=0):
        self.path=Path(path);self.owner=owner
    def _name(self,profile):return 'service-recovery-'+PROFILE_MAP[profile.key].key+'.json'
    def rows(self,profile):
        fd=private_dir(self.path,self.owner)
        try:
            try: rfd=os.open(self._name(profile),os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK,dir_fd=fd)
            except FileNotFoundError:return []
            with os.fdopen(rfd,'rb') as f:
                st=os.fstat(f.fileno())
                if not stat.S_ISREG(st.st_mode) or st.st_uid!=self.owner or st.st_mode&0o022:
                    raise ValueError('untrusted recovery record')
                data=f.read(MAX_RECORD+1)
            if len(data)>MAX_RECORD:raise ValueError('unbounded recovery record')
            rows=json.loads(data)
            if not (type(rows) is list and len(rows)<=4 and all(valid_record(r,profile) for r in rows)
                    and len({r['episode'] for r in rows})==len(rows)):
                raise ValueError('invalid recovery record')
            return rows
        finally:os.close(fd)
    def latest(self,profile):
        rows=self.rows(profile)
        return rows[0] if rows else None
    def write(self,profile,rows):
        data=canonical(rows)
        if len(data)>MAX_RECORD or not all(valid_record(r,profile) for r in rows):raise ValueError('invalid recovery write')
        fd=private_dir(self.path,self.owner)
        temp='.service-recovery-'+secrets.token_hex(12)
        try:
            out=os.open(temp,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=fd)
            with os.fdopen(out,'wb') as f:
                f.write(data);f.flush();os.fchmod(f.fileno(),0o644);os.fsync(f.fileno())
            os.replace(temp,self._name(profile),src_dir_fd=fd,dst_dir_fd=fd);os.fsync(fd)
        finally:
            try:os.unlink(temp,dir_fd=fd)
            except FileNotFoundError:pass
            os.close(fd)
    def remember(self,profile,record):
        rows=self.rows(profile)
        if any(r['episode']==record['episode'] for r in rows):return False
        self.write(profile,([record]+rows)[:4]);return True
    def claim(self,profile,episode,revision,operation,source,when=now_ns):
        rows=self.rows(profile)
        if not rows:return False
        r=rows[0]
        if r['episode']!=episode or r['revision']!=revision or r['status']!='pending' or r['attempt'] is not None:return False
        r['status']='attempting';r['attempt']=dict(id=operation,source=source,claimed_ns=when(),
                                                 actor=[os.getpid(),actor_tick(os.getpid())])
        self.write(profile,rows);return True
    def finish(self,profile,operation,status,observations):
        rows=self.rows(profile)
        if not rows:return False
        r=rows[0]
        if r['status']!='attempting' or (r.get('attempt') or {}).get('id')!=operation:return False
        if status not in ('recovered','failed','unverified'):return False
        r['status']=status;r['observations']=observations
        self.write(profile,rows);return True

def record_for_update(profile,baseline,version,window,uid,boot,update_id,run=post.command,clock=now_ns,binding=None):
    if not window:return None
    started, before, policies=baseline
    pre=before.get(profile.key);current=post.states(profile,run)
    if not (fixed_state(profile,pre) and fixed_state(profile,current) and
            post.stock(pre) and post.active(pre) and post.stock(current) and
            post.fresh_failure(current,started,profile)):return None
    policy_pre=policies.get(profile.key);policy_post=unit_policy(profile,run)
    episode=digest(dict(boot=boot,update_id=update_id,target=profile.key))
    record=dict(schema=VERSION,episode=episode,target=profile.key,boot=boot,uid=uid,update_id=update_id,
                version=version,window=list(window),started=started,created_ns=clock(),pre=pre,post=current,
                policy_pre=policy_pre,policy_post=policy_post,correlated=post.correlated_worker_failure(window,profile,run))
    if binding is not None:
        identity,same=trace.snapshot(profile,run,boot,binding['root'])
        identity2,same2=trace.snapshot(profile,run,boot,binding['root'])
        if identity and identity==identity2 and same==same2==current and identity['state']=='failed':
            record['trace']={**binding, 'service_inv':identity['service_inv'], 'socket_inv':identity['socket_inv']}
    record['revision']=digest(record)
    return {**record,'status':'pending','attempt':None,'observations':[]}

def evidence_guard(profile,record,current,*,run=post.command,integrity=post.package_ok,
                   conflict=busy,clock=now_ns,check_journal=False):
    if not record or not valid_record(record,profile):return 'missing_evidence'
    age=clock()-record['created_ns']
    if not 0<=age<=MAX_AGE_NS:return 'evidence_expired'
    if conflict():return 'transaction_active'
    if not post.stock(record['pre']) or not post.active(record['pre']):return 'prior_health_unconfirmed'
    if not fixed_state(profile,current) or not post.stock(current):return 'unit_definition_changed'
    if not post.fresh_failure(current,record['started'],profile) or current!=record['post']:
        return 'failure_changed'
    if not record['correlated']:return 'missing_correlation'
    p=unit_policy(profile,run)
    if not (permitted_policy(profile,p) and p==record['policy_pre']==record['policy_post']):
        return 'policy_unknown_or_changed'
    if not integrity(record['version'],profile):return 'package_integrity'
    if not jobs_clear(profile,run):return 'conflicting_job'
    if conflict():return 'transaction_active'
    if check_journal and not post.correlated_worker_failure(tuple(record['window']),profile,run):
        return 'missing_correlation'
    return None

def multiplexer_lookup(uid,run=post.command):
    # Fixed direct endpoint, authorized ordinary local account UID, no getent
    # fallback; response is consumed privately and only Boolean is retained.
    if type(uid) is not int or not 1000<=uid<2**31 or uid==65534:return False
    out=run(('/usr/bin/varlinkctl','--timeout=4','--json=short','call',
             '/run/systemd/userdb/io.systemd.Multiplexer','io.systemd.UserDatabase.GetUserRecord',
             json.dumps(dict(uid=uid,service='io.systemd.Multiplexer'),separators=(',',':'))),timeout=6)
    if out is None:return False
    try:
        r=json.loads(out).get('record',{})
        return type(r.get('uid')) is int and r.get('uid')==uid and bool(r.get('userName'))
    except (ValueError,TypeError,AttributeError):return False

def verification_passed(obs):
    return (len(obs)==2 and all(o['state'] and o['query'] and o['journal'] for o in obs)
            and obs[1]['when_ns']-obs[0]['when_ns']>=int(STABILITY_SECONDS*1_000_000_000))

def stable_verification(profile,uid,run=post.command,query=None,sleep=time.sleep,clock=now_ns,wall=time.time):
    """Two direct observations, >=2 seconds apart; no writes/allocations by probes."""
    since_us=int(wall()*1_000_000)
    since=f'{since_us//1_000_000}.{since_us%1_000_000:06d}'
    obs=[];first=None
    if query is None:
        query=(lambda:multiplexer_lookup(uid,run)) if profile.key=='userdb' else (lambda:post.verified_query(profile,run))
    for idx in range(2):
        if idx:sleep(STABILITY_SECONDS)
        state=post.states(profile,run)
        good=bool(post.stock(state) and post.active(state))
        if good and first is not None and state!=first:good=False
        if idx==0:first=state
        checked=bool(query()) if good else False
        again=post.states(profile,run) if good else None
        good=bool(good and again==state)
        service,listener=profile.units()
        journal=run(('/usr/bin/journalctl','--boot=0','--unit='+service,'--unit='+listener,
                     '--since=@'+since,'--priority=err','--output=json','--no-pager','--lines=30',
                     '--output-fields=MESSAGE,_SYSTEMD_UNIT,__REALTIME_TIMESTAMP'))
        # Compare full realtime microsecond against the verification start,
        # not a rounded-second historical failure.
        journal_ok=journal is not None
        if journal_ok:
            try:
                journal_ok=not any(int(json.loads(row).get('__REALTIME_TIMESTAMP','0'))>=since_us
                                   for row in journal.splitlines() if row.strip())
            except (ValueError,TypeError,AttributeError):journal_ok=False
        obs.append(dict(state=good,query=checked,journal=journal_ok,when_ns=clock(),state_token=digest(state) if good else None))
        if not (good and checked and journal_ok):break
    return ('recovered' if verification_passed(obs) else 'failed' if obs and not obs[-1]['state'] else 'unverified'),obs

def perform_claimed(profile,uid,run=post.command,verify=stable_verification):
    service,listener=profile.units()
    if run(post.SYSCTL+('reset-failed','--',service,listener)) is None:return 'failed',[]
    if run(post.SYSCTL+('start','--',listener,service),timeout=12) is None:return 'failed',[]
    return verify(profile,uid,run)

def capture_for_update(store,baseline,version,window,uid,boot,update_id,run=post.command,binding=None):
    records={}
    for profile in post.PROFILES:
        record=record_for_update(profile,baseline,version,window,uid,boot,update_id,run,binding=binding)
        if record and store.remember(profile,record):records[profile.key]=record
    return records

def auto_recover(store,records,version,window,uid,permitted,run=post.command,
                 integrity=post.package_ok,conflict=busy,decisions=None,on_decision=None):
    if run is post.command:run=budgeted(60)
    result={}
    # Root case receives only bounded reason codes, never command output.
    def note(key,code):
        if decisions is not None: decisions[key]=code
        if on_decision is not None:on_decision(key,code)
    for profile in post.PROFILES:
        current=post.states(profile,run)
        record=records.get(profile.key)
        if fixed_state(profile,current) and post.stock(current):
            service,listener=profile.units()
            successful=all(v['Result']=='success' for v in current.values())
            if successful and post.active(current):continue
            if successful and current[service]['ActiveState']=='inactive' and current[listener]['ActiveState']=='active':
                continue
            # A vendor pair idle with an explicitly disabled socket is not a
            # failed objective. Do not activate it or claim recovery. If any
            # episode was captured, retain the existing evidence path instead.
            if record is None and successful and all(v['ActiveState']=='inactive' and
                    v['SubState']=='dead' for v in current.values()):
                policy=unit_policy(profile,run)
                if (policy and policy[service]['UnitFileState']=='indirect' and
                        policy[listener]['UnitFileState']=='disabled' and jobs_clear(profile,run)):
                    continue
        if record is None:
            failure=fixed_state(profile,current) and any(v['ActiveState']=='failed' or
                v['Result'] not in ('','success') for v in current.values())
            result[profile.key]='pending' if failure else 'unverified'
            note(profile.key,'missing_episode' if failure else 'state_unverified');continue
        reason=evidence_guard(profile,record,current,run=run,integrity=integrity,conflict=conflict,check_journal=True)
        if reason:
            note(profile.key,reason);result[profile.key]='pending';continue
        # An update authorization is not a separate authorization to repair
        # userdbd. Preserve the genuine root episode for the explicit local plan.
        if profile.key=='userdb':
            note(profile.key,'awaiting_user_confirmation');result[profile.key]='pending';continue
        if not permitted():
            note(profile.key,'authorization_context_changed');result[profile.key]='pending';continue
        if post.states(profile,run)!=current:
            note(profile.key,'failure_changed_before_claim');result[profile.key]='pending';continue
        if conflict():
            note(profile.key,'transaction_active_before_claim');result[profile.key]='pending';continue
        op=digest(dict(update=record['update_id'],target=profile.key,episode=record['episode']))
        # Claim and durable fsync before resetting anything.
        if on_decision is not None:on_decision(profile.key,'claim_pending')
        if not store.claim(profile,record['episode'],record['revision'],op,'update'):
            note(profile.key,'claim_not_acquired');result[profile.key]='pending';continue
        note(profile.key,'attempt_claimed')
        try:
            status,observations=perform_claimed(profile,uid,run)
            if not store.finish(profile,op,status,observations):status='unverified'
        except (OSError,ValueError,TypeError,RuntimeError,subprocess.SubprocessError):
            status='unverified'
        result[profile.key]='recovered' if status=='recovered' else 'failed' if status=='failed' else 'unverified'
        note(profile.key,'attempt_'+result[profile.key])
    return result

def plan_for(profile,record,ctx,current,clock=now_ns,wall=time.time):
    if not valid_context(ctx):raise ValueError('invalid context')
    start=clock()
    plan=dict(schema=VERSION,target=profile.key,episode=record['episode'],revision=record['revision'],
              uid=ctx['uid'],sid=ctx['sid'],boot=ctx['boot'],version=record['version'],
              evidence=digest(dict(revision=record['revision'],state=current)),
              issued_ns=start,expires_ns=start+TTL_NS,expires_at=int(wall())+120,
              nonce=secrets.token_hex(16))
    return {**plan,'plan_id':digest(plan)}

def validate_plan_shape(plan):
    try:
        body={k:v for k,v in plan.items() if k!='plan_id'}
        return (type(plan) is dict and set(plan)=={'schema','target','episode','revision','uid','sid','boot','version',
                    'evidence','issued_ns','expires_ns','expires_at','nonce','plan_id'} and
                plan['schema']==VERSION and plan['target'] in PROFILE_MAP
                and all(ishex(plan[k]) for k in ('episode','revision','evidence','plan_id'))
                and ishex(plan['nonce'],32) and valid_context({k:plan[k] for k in ('uid','sid','boot')})
                and isinstance(plan['version'],str) and VERSION_RE.fullmatch(plan['version'])
                and all(type(plan[k]) is int and plan[k]>0 for k in ('issued_ns','expires_ns','expires_at'))
                and plan['expires_ns']-plan['issued_ns']==TTL_NS and digest(body)==plan['plan_id'])
    except (KeyError,ValueError,TypeError,OverflowError,AttributeError):return False

def assess(profile,store,ctx,run=post.command,integrity=post.package_ok,conflict=busy,clock=now_ns):
    if run is post.command:run=budgeted(10)
    current=post.states(profile,run)
    if not valid_context(ctx):return 'unavailable','session_unavailable',None,current
    if conflict():return 'unavailable','transaction_active',None,current
    try:
        if post.active(current):
            record=store.latest(profile)
            if record and (record['boot']!=ctx['boot'] or record['uid']!=ctx['uid'] or
                    record['status']!='recovered' or not record['observations'] or
                    record['observations'][-1].get('state_token')!=digest(current)):record=None
        else:
            from native_case import CaseStore
            link,record,seen=trace.read_current(profile,store,CaseStore(store.path,store.owner),ctx,run)
            if seen is not None and seen!=current:return 'unavailable','trace_stale',None,current
            if not isinstance(link,dict) and link!='RECONCILE':
                return 'unavailable','trace_'+link.lower(),None,current
    except (OSError,ValueError,AttributeError):return 'unavailable','trace_incomplete',None,current
    if record and record['attempt']:
        status=record['status']
        if status=='recovered':
            if post.stock(current) and post.active(current):
                # A durable prior repair is historical. Only the same measured
                # state transition can inherit that receipt. Legacy observations
                # have no state token, so an active state alone is not proof.
                last=record['observations'][-1]
                if last.get('state_token')==digest(current):
                    return 'verified','verification_recorded',record,current
                return 'no_changes','active_passive_only',record,current
            return 'persisting','failure_recurred',record,current
        if status=='attempting':
            attempt=record['attempt']
            try:
                if clock()-attempt['claimed_ns']<60_000_000_000 and actor_tick(attempt['actor'][0])==attempt['actor'][1]:
                    return 'running','attempt_in_progress',record,current
            except (OSError,ValueError,IndexError):pass
            return 'uncertain','attempt_recorded_no_receipt',record,current
        return ('persisting' if current and any(v['ActiveState']=='failed' for v in current.values()) else 'uncertain',
                'attempt_recorded_not_verified',record,current)
    if current and post.active(current):return 'no_changes','active_passive_only',record,current
    reason=evidence_guard(profile,record,current,run=run,integrity=integrity,conflict=conflict,clock=clock)
    if reason:return 'unavailable',reason,record,current
    return 'available','ready',record,current

def commit(plan,store,ctx,run=post.command,integrity=post.package_ok,conflict=busy,
           clock=now_ns,verify=stable_verification,context_reader=context):
    """Privileged fixed action; caller must hold native updater lock and pkexec auth."""
    if run is post.command:run=budgeted(45)
    if not validate_plan_shape(plan) or not valid_context(ctx):return 'stale'
    t=clock()
    if not plan['issued_ns']<=t<plan['expires_ns']:return 'expired'
    if any(plan[k]!=ctx[k] for k in ('uid','sid','boot')):return 'stale'
    profile=PROFILE_MAP[plan['target']]
    phase,reason,record,current=assess(profile,store,ctx,run,integrity,conflict,clock)
    if phase!='available':return phase
    if any(plan[k]!=record[k] for k in ('episode','version')) or plan['revision']!=record['revision']:
        return 'stale'
    if plan['evidence']!=digest(dict(revision=record['revision'],state=current)):return 'stale'
    if evidence_guard(profile,record,current,run=run,integrity=integrity,conflict=conflict,
                      clock=clock,check_journal=True):return 'stale'
    if post.states(profile,run)!=current or conflict() or clock()>=plan['expires_ns']:return 'stale'
    from native_case import CaseStore
    expected_ref=trace.ledger_row(record,profile)
    if not expected_ref:return 'stale'
    pin={k:expected_ref[k] for k in trace.POINTER}
    link,matched,seen=trace.read_current(profile,store,CaseStore(store.path,store.owner),ctx,run,pin=pin)
    if not isinstance(link,dict) or matched!=record or seen!=current:return 'stale'
    try:
        if context_reader()!=ctx:return 'stale'
    except (OSError,ValueError,RuntimeError,subprocess.SubprocessError):return 'stale'
    if not store.claim(profile,record['episode'],record['revision'],plan['plan_id'],'standalone',clock):return 'uncertain'
    # The prior durable claim excludes re-execution after interrupted stdout,
    # session loss, missing receipt, or another click.
    try:
        status,obs=perform_claimed(profile,ctx['uid'],run,verify)
        if not store.finish(profile,plan['plan_id'],status,obs):return 'uncertain'
        return 'verified' if status=='recovered' else 'persisting' if status=='failed' else 'uncertain'
    except (OSError,RuntimeError,ValueError,TypeError,subprocess.SubprocessError):
        return 'uncertain'

def locked():
    fd=os.open(LOCK,os.O_CREAT|os.O_RDWR|os.O_NOFOLLOW,0o600)
    st=os.fstat(fd)
    if not stat.S_ISREG(st.st_mode) or st.st_uid!=0 or st.st_mode&0o077:
        os.close(fd);raise PermissionError('untrusted native lock')
    try:fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
    except OSError:
        os.close(fd);raise
    return fd
