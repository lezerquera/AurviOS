"""Independent, bounded, shadow-only comparison sink. No delivery capabilities."""
from collections import Counter
from copy import deepcopy
from dataclasses import asdict
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import tempfile
import time
from capsule_attention_context_policy import evaluate, TimingContext, VERSION as POLICY_VERSION

VERSION=1
MAX_BYTES=4*1024*1024
MAX_ROWS=4000
MAX_SUBJECTS=64
RETENTION=14*86400
SIGNALS=('locked','idle','sleep_state','system_resumed','input_resumed','media')

def encoded(x):return json.dumps(x,ensure_ascii=False,sort_keys=True,separators=(',',':'),allow_nan=False)
def digest(x):return hashlib.sha256(encoded(x).encode()).hexdigest()
def initial(now,enabled=False):
 return dict(version=VERSION,policy_version=POLICY_VERSION,enabled=enabled,activated_at=now,
             last_run=None,states={},signatures={},last_context=None,journal=[],
             totals=dict(rounds=0,evaluations=0,differences=0,errors=0),
             differences_by_reason={},transition_counts={},event_counts={},dropped_rows=0)
def read(path):
 with path.open('rb') as f:raw=f.read(MAX_BYTES+1)
 if len(raw)>MAX_BYTES:raise ValueError('capacity')
 s=json.loads(raw)
 if not isinstance(s,dict) or set(s)!=set(initial(0)):raise ValueError('schema')
 if any(type(s[k]) not in (int,float) or not math.isfinite(s[k]) or s[k]<0 for k in ('activated_at',)):raise ValueError('time')
 if s['last_run'] is not None and (type(s['last_run']) not in (int,float) or not math.isfinite(s['last_run']) or s['last_run']<0):raise ValueError('time')
 for key in ('totals','differences_by_reason','transition_counts','event_counts'):
  if not isinstance(s[key],dict) or len(s[key])>128 or any(type(v) is not int or v<0 for v in s[key].values()):raise ValueError('counter')
 if set(s['totals'])!={'rounds','evaluations','differences','errors'}:raise ValueError('totals')
 if (s['version']!=VERSION or s['policy_version']!=POLICY_VERSION or type(s['enabled']) is not bool
     or not isinstance(s['states'],dict) or len(s['states'])>MAX_SUBJECTS
     or not isinstance(s['journal'],list) or len(s['journal'])>MAX_ROWS
     or not isinstance(s['signatures'],dict) or len(s['signatures'])>MAX_SUBJECTS):raise ValueError('schema')
 return s

def write(path,s,now):
 old=len(s['journal']);s['journal']=[r for r in s['journal'] if now-RETENTION<=r['timestamp']<=now][-MAX_ROWS:]
 s['dropped_rows']+=old-len(s['journal'])
 while len(encoded(s).encode())>MAX_BYTES and s['journal']:
  s['journal'].pop(0);s['dropped_rows']+=1
 data=encoded(s).encode()
 if len(data)>MAX_BYTES:raise ValueError('state_capacity')
 fd,name=tempfile.mkstemp(prefix='.state-',dir=path.parent)
 try:
  with os.fdopen(fd,'wb') as f:f.write(data);f.flush();os.fsync(f.fileno())
  os.replace(name,path)
  d=os.open(path.parent,os.O_RDONLY|os.O_DIRECTORY)
  try:os.fsync(d)
  finally:os.close(d)
 finally:
  if os.path.exists(name):os.unlink(name)

def view(d):return {k:d[k] for k in ('attention','action','delivery','reason_codes','decision_key','attention_generation')}
def compact_context(meta,context):
 return {'epoch':meta.get('context_epoch'),'valid':meta.get('context_valid',False),
         **{k:{f:meta.get(k,{}).get(f) for f in ('value','quality','freshness','generation','unknown_reason')} for k in SIGNALS},
         'quiet_hours':{'value':context.quiet_hours.value,'quality':context.quiet_hours.quality}}
def increment(counts,keys):
 for key in keys:counts[key]=counts.get(key,0)+1

def run_batch(batch,directory,now):
 """Receives the exact PolicyInput instances used by active evaluation.
 Copies protect caller-owned objects even if candidate code becomes defective.
 Does not import the active shadow or any action/producer module.
 """
 begin=time.monotonic();fd=None;path=Path(directory)/'state.json'
 if not path.exists():return {'status':'disabled'}
 try:
  fd=os.open(path.parent,os.O_RDONLY|os.O_DIRECTORY);fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
  try:s=read(path)
  except Exception:
   s=initial(now);s['journal']=[dict(kind='error',timestamp=now,code='corrupt_or_incompatible_state_disabled')]
   write(path,s,now);return {'status':'disabled','reason':'corrupt_state'}
  if not s['enabled']:return {'status':'disabled'}
  if s['last_run'] is not None and now<=s['last_run']:
   return {'status':'skipped','reason':'duplicate_or_backward_round'}
  counts=dict(evaluations=0,differences=0,errors=0,changed=0)
  transitions=[]
  if batch:
   meta=batch[0][2];context=batch[0][0].context
   current=compact_context(meta,context);previous=s['last_context']
   if previous is not None:
    for key in ('epoch','valid',*SIGNALS,'quiet_hours'):
     if previous.get(key)!=current.get(key):transitions.append(key)
   if transitions:
    s['journal'].append(dict(kind='context_transition',timestamp=now,changed=transitions,before=previous,after=current))
   increment(s['transition_counts'],transitions);s['last_context']=current
  for original,active,meta,seed in batch:
   try:
    inp=deepcopy(original);sid=active['subject']
    if sid not in s['states'] and len(s['states'])>=MAX_SUBJECTS:raise ValueError('subject_capacity')
    previous=s['states'].get(sid)
    if previous is None:previous={'version':POLICY_VERSION,'policy':deepcopy(seed),'timing':None}
    evidence={k:asdict(v) for k,v in inp.quality.items()}
    serialized=asdict(original)
    # Ledger is a class, not a dataclass: serialize its actual read-only evidence.
    serialized['ledger']=deepcopy(original.ledger.entries)
    input_hash=digest(serialized)
    decision,next_state=evaluate(inp,TimingContext(inp.context,meta.get('context_epoch'),meta.get('context_valid',False)),previous)
    different=any(active[k]!=decision[k] for k in ('attention','action','delivery','reason_codes'))
    events=[];timing=decision['timing'];old_pending=(previous.get('timing') or {}).get('pending_key')
    if old_pending is None and next_state['timing']['pending_key'] is not None:events.append('deferred_started')
    if timing['cancelled_pending']:events.append('pending_superseded' if next_state['timing']['pending_key'] else 'pending_cancelled')
    ranks={'unknown':0,'ok':0,'warning':1,'critical':2}
    prior_severity=(previous.get('timing') or {}).get('severity')
    if old_pending and prior_severity is not None and ranks.get(inp.severity,0)>ranks.get(prior_severity,0):events.append('worsening_during_defer')
    if old_pending is not None and decision['delivery']=='ELIGIBLE':events.append('reconsidered_eligible')
    if timing['review_required']:events.append('review_required')
    if timing['reason']=='idle_wait_budget_elapsed':events.append('defer_budget_expired')
    row=dict(kind='comparison',timestamp=now,subject=asdict(inp.subject),input_hash=input_hash,
      same_evaluation=True,evidence=dict(condition=inp.condition,continuity=inp.continuity,severity=inp.severity,
      patterns=inp.patterns,impact_criterion=inp.impact_criterion,qualities=evidence),
      context=asdict(inp.context),senses=deepcopy(meta),active=view(active),candidate=view(decision),
      differs=different,timing=timing,candidate_temporal_state=next_state['timing'],events=events,
      policy_version=POLICY_VERSION,delivery_evidence='UNKNOWN',presentation_authorized=False)
    stable={'active':view(active),'candidate':view(decision),'context':compact_context(meta,inp.context),
      'evidence':row['evidence'],'pending':next_state['timing']['pending_key'],
      'reason':timing['reason'],'review_required':timing['review_required'],'events':events}
    sig=digest(stable);changed=s['signatures'].get(sid)!=sig
    if changed:s['journal'].append(row);counts['changed']+=1
    s['states'][sid]=next_state;s['signatures'][sid]=sig
    counts['evaluations']+=1;counts['differences']+=int(different)
    if different:increment(s['differences_by_reason'],[timing['reason'] or 'branch_state_diverged'])
    increment(s['event_counts'],events)
   except Exception as exc:
    counts['errors']+=1;s['journal'].append(dict(kind='error',timestamp=now,code=type(exc).__name__))
  increment(s['totals'],['rounds'])
  for k in ('evaluations','differences','errors'):s['totals'][k]+=counts[k]
  s['last_run']=now
  s['journal'].append(dict(kind='round',timestamp=now,**counts,context_changes=transitions,duration_ms=round((time.monotonic()-begin)*1000,3)))
  write(path,s,now)
  return {'status':'ok',**counts}
 except Exception as exc:return {'status':'error','code':type(exc).__name__}
 finally:
  if fd is not None:os.close(fd)

def report(directory,examples=5):
 """Read-only, bounded. Missing/corrupt state never creates or repairs files."""
 try:s=read(Path(directory)/'state.json')
 except Exception as exc:return {'status':'unavailable','code':type(exc).__name__}
 return {'status':'ok','enabled':s['enabled'],'activated_at':s['activated_at'],'last_run':s['last_run'],
  'totals':s['totals'],'differences_by_reason':s['differences_by_reason'],
  'context_transitions':s['transition_counts'],'events':s['event_counts'],
  'recent_context_transitions':[r for r in s['journal'] if r['kind']=='context_transition'][-20:],
  'pending':[{ 'subject':k,'timing':v['timing']} for k,v in s['states'].items() if v['timing']['pending_key']],
  'dropped_rows':s['dropped_rows'],'retained_rows':len(s['journal']),
  'examples':[r for r in s['journal'] if r['kind']=='comparison'][-min(examples,20):] if examples>0 else []}
