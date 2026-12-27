"""Living State v1: pure deterministic semantics; caller supplies time and storage."""
import copy
import math

STATES=set('DORMANT AWAKENING IDLE ENGAGED THINKING ACTING ATTENTION CRITICAL RECOVERING CELEBRATING SLEEPING'.split())
TONES=set('neutral working positive warning critical recovery'.split())
FOCUS=set('island capsule_ai desktop application system'.split())
PRESENTERS=set('island capsule_ai system'.split())
DEFAULTS={}
def defaults(names,state,presence,tone):
 for name in names.split(): DEFAULTS[name]=(state,presence,tone)
defaults('SYSTEM_BOOT SYSTEM_WAKE SESSION_RETURN','AWAKENING',1,'neutral')
defaults('SYSTEM_READY','IDLE',1,'positive')
defaults('SESSION_LEAVE SYSTEM_SLEEP','SLEEPING',0,'neutral')
defaults('SHUTDOWN','DORMANT',0,'neutral')
defaults('ACTION_START UPDATE_START','ACTING',2,'working')
defaults('ACTION_SUCCESS UPDATE_COMPLETE TASK_COMPLETE','IDLE',1,'positive')
defaults('ACTION_FAILED UPDATE_FAILED NETWORK_LOST VIGIA_WARNING','ATTENTION',3,'warning')
defaults('VIGIA_CRITICAL','CRITICAL',4,'critical')
defaults('NETWORK_RECOVERED VIGIA_RECOVERED','RECOVERING',1,'recovery')
defaults('AGENT_THINKING','THINKING',2,'working')
defaults('AGENT_RESPONSE','ENGAGED',1,'positive')
defaults('UPDATE_AVAILABLE USER_RETURNED','IDLE',1,'neutral')
defaults('MEDIA_CHANGE ATTENTION_SEEN VIGIA_WITHDRAWN','IDLE',0,'neutral')
START={'NETWORK_LOST':'network','VIGIA_WARNING':'vigia','VIGIA_CRITICAL':'vigia','ACTION_START':'action','UPDATE_START':'update','AGENT_THINKING':'agent'}
END={'NETWORK_RECOVERED':'network','VIGIA_RECOVERED':'vigia','VIGIA_WITHDRAWN':'vigia','ACTION_SUCCESS':'action','ACTION_FAILED':'action','UPDATE_COMPLETE':'update','UPDATE_FAILED':'update','AGENT_RESPONSE':'agent'}
BASE={'SYSTEM_BOOT','SYSTEM_WAKE','SYSTEM_READY','SESSION_RETURN','SESSION_LEAVE','SYSTEM_SLEEP','SHUTDOWN'}

def number(value,name):
 if type(value) not in (int,float) or not math.isfinite(value):raise ValueError(name+' must be finite')
 return value

def identifier(value,name):
 if not isinstance(value,str) or not value or len(value)>128:raise ValueError('invalid '+name)
 return value

def rank(e):return (e['presence'],e['priority'])

class LivingStateEngine:
 def __init__(self):
  self.data={'version':1,'base':'IDLE','episodes':{},'closed':[],'history':[], 'seen_ids':[], 'watermarks':{},'active':None,'deferred':[]}
 def to_dict(self):return copy.deepcopy(self.data)
 @classmethod
 def from_dict(cls,data,new_session=False):
  x=cls()
  if not isinstance(data,dict) or data.get('version')!=1:raise ValueError('unsupported Living version')
  if set(data)!=set(x.data):raise ValueError('invalid Living structure')
  x.data=copy.deepcopy(data)
  x.validate()
  if new_session:
   x.data['active']=None;x.data['deferred']=[];x.data['base']='IDLE'
   x.data['episodes']={
    k:{**v,'seen':v['seen'] if v['family']=='vigia' and v['event'].get('revision') else True,
     'confirmed':False}
    for k,v in x.data['episodes'].items() if v['family'] in ('network','vigia')
   }
  return x
 def validate(self):
  d=self.data
  if d['base'] not in STATES:raise ValueError('invalid base')
  for k,limit in [('history',64),('seen_ids',256),('closed',256),('deferred',16)]:
   if not isinstance(d[k],list) or len(d[k])>limit:raise ValueError('invalid '+k)
  for k in ['episodes','watermarks']:
   if not isinstance(d[k],dict) or len(d[k])>64:raise ValueError('invalid '+k)
  for key in ['seen_ids','closed']:
   for value in d[key]:identifier(value,key)
  for item in d['history']:
   self._validate_record(item)
   if item.get('decision') not in ('show_now','defer','group','record_silently'):raise ValueError('invalid history')
  for k,v in d['watermarks'].items():
   identifier(k,'producer')
   if type(v)!=int or v<0:raise ValueError('invalid watermark')
  if d['active'] is not None and not isinstance(d['active'],dict):raise ValueError('invalid active')
  for k,v in d['episodes'].items():
   if not isinstance(v,dict) or set(v)!={'family','event','seen','confirmed'}:raise ValueError('invalid episode')
   identifier(k,'episode');self._validate_record(v['event'])
   if v['family'] not in set(START.values()) or type(v['seen'])!=bool or type(v['confirmed'])!=bool:raise ValueError('invalid episode')
  for e in d['deferred']+([d['active']] if d['active'] else []):self._validate_record(e)
 def _validate_action_context(self,e):
  for key in ('action','source','error'):
   if key not in e:continue
   if e.get('event') not in ('ACTION_START','ACTION_SUCCESS','ACTION_FAILED'):raise ValueError('action context on non-action event')
   if key=='error' and e['event']!='ACTION_FAILED':raise ValueError('error only allowed on ACTION_FAILED')
   if not isinstance(e[key],str):raise ValueError('invalid '+key)
  if 'summary' in e:
   if e.get('event') not in ('ACTION_SUCCESS','ACTION_FAILED'):raise ValueError('summary only allowed on terminal action events')
   if not isinstance(e['summary'],str):raise ValueError('invalid summary')
   if len(e['summary'])>160:raise ValueError('summary too long')
 def _validate_record(self,e):
  if not isinstance(e,dict) or e.get('event') not in DEFAULTS or e.get('state') not in STATES:raise ValueError('invalid event')
  self._validate_action_context(e)
  identifier(e.get('event_id'),'event_id')
  identifier(e.get('producer'),'producer')
  if type(e.get('sequence'))!=int or e['sequence']<0:raise ValueError('invalid sequence')
  number(e.get('observed_at'),'observed_at')
  for k,hi in [('presence',4),('energy',3),('priority',100)]:
   if type(e.get(k))!=int or not 0<=e[k]<=hi:raise ValueError('invalid '+k)
  if e.get('tone') not in TONES or e.get('focus') not in FOCUS or e.get('presenter') not in PRESENTERS:raise ValueError('invalid meaning')
  number(e.get('expires_at'),'expires_at')
 def _event(self,raw,now):
  if not isinstance(raw,dict):raise ValueError('event must be object')
  allowed=set('event event_id producer sequence episode_id revision state presence tone focus presenter energy priority duration expires_at result moment pulse_id pulse_origin pulse_strength action source error summary'.split())
  if set(raw)-allowed:raise ValueError('unknown fields')
  name=raw.get('event')
  if name not in DEFAULTS:raise ValueError('unknown event')
  state,presence,tone=DEFAULTS[name]
  e={'state':state,'presence':presence,'tone':tone,'focus':'island','presenter':'island','energy':1,'priority':0,'moment':False,**copy.deepcopy(raw)}
  for k in ['event_id','producer']:identifier(e.get(k),k)
  if type(e.get('sequence'))!=int or e['sequence']<0:raise ValueError('invalid sequence')
  if e['state']!=state:raise ValueError('state contradicts event')
  if type(e['moment'])!=bool:raise ValueError('invalid moment')
  if name in START or name in END or name=='ATTENTION_SEEN':identifier(e.get('episode_id'),'episode_id')
  if 'episode_id' in e:identifier(e['episode_id'],'episode_id')
  if 'revision' in e:
   if name not in ('VIGIA_WARNING','VIGIA_CRITICAL','ATTENTION_SEEN'):raise ValueError('unexpected revision')
   identifier(e['revision'],'revision')
  if 'duration' in e and 'expires_at' in e:raise ValueError('choose duration or expires_at')
  duration=number(e.get('duration',8),'duration')
  if duration<0:raise ValueError('negative duration')
  e['expires_at']=number(e['expires_at'],'expires_at') if 'expires_at' in e else now+duration
  e.pop('duration',None)
  result='SUCCESS' if name in ('ACTION_SUCCESS','UPDATE_COMPLETE','TASK_COMPLETE') else 'FAILED' if name in ('ACTION_FAILED','UPDATE_FAILED') else None
  if 'result' in e and e['result'] not in ('SUCCESS','FAILED',None):raise ValueError('invalid result')
  if result and e.get('result',result)!=result:raise ValueError('contradictory result')
  e['result']=result if result else e.get('result')
  for k in ['pulse_id','pulse_origin']:
   if k in e:identifier(e[k],k)
  if 'pulse_strength' in e and not 0<=number(e['pulse_strength'],'pulse_strength')<=1:raise ValueError('invalid pulse strength')
  e['observed_at']=now;self._validate_record(e);return e
 def _persistent(self):
  facts=[{**v['event'],'presence':min(v['event']['presence'],1) if v['seen'] else v['event']['presence']} for v in self.data['episodes'].values()]
  if not facts:return {'state':self.data['base'],'presence':0,'priority':0,'tone':'neutral','energy':0,'focus':'system','presenter':'system'}
  return max(facts,key=rank)
 def expire(self,now):
  number(now,'now');d=self.data;before=self.to_dict()
  if d['active'] and d['active']['expires_at']<=now:d['active']=None
  d['deferred']=[e for e in d['deferred'] if e['expires_at']>now]
  floor=rank(self._persistent())
  eligible=[e for e in d['deferred'] if rank(e)>=floor and (not d['active'] or rank(e)>rank(d['active']))]
  if eligible:
   best=max(eligible,key=lambda e:(rank(e),e['observed_at']))
   d['deferred'].remove(best);d['active']=best
  return d!=before
 def snapshot(self,now):
  x=LivingStateEngine.from_dict(self.data);x.expire(now);d=x.data;p=x._persistent();a=d['active']
  e=a if a and rank(a)>=rank(p) else p
  return {'version':1,'state':e['state'],'presence':e['presence'],'energy':e['energy'],'tone':e['tone'],'focus':e['focus'],'presenter':e['presenter'],'event':copy.deepcopy(a) if e is a else None,'episodes':copy.deepcopy(d['episodes']),'deferred_count':len(d['deferred'])}
 def apply(self,raw,now):
  number(now,'now');e=self._event(raw,now);d=self.data
  if e['sequence']<=d['watermarks'].get(e['producer'],-1) or e['event_id'] in d['seen_ids']:return {'accepted':False,'decision':'duplicate'}
  # Transactional validation: invalid input never mutates facts or replay cursors.
  x=LivingStateEngine.from_dict(d);out=x._apply(e,now);x.validate();self.data=x.data;return out
 def _apply(self,e,now):
  self.expire(now);d=self.data;name=e['event'];ep=e.get('episode_id');group=False
  if e['producer'] not in d['watermarks'] and len(d['watermarks'])>=64:raise ValueError('producer capacity')
  if name in START:
   old=d['episodes'].get(ep)
   if ep in d['closed']:raise ValueError('closed episode cannot reopen')
   if old and old['family']!=START[name]:raise ValueError('episode family mismatch')
   if (old and old['event']['event']==name
       and old['event'].get('revision')==e.get('revision')):
    group=True
    old['confirmed']=True
   else:
    if not old and len(d['episodes'])>=64:raise ValueError('episode capacity')
    if d['active'] and d['active'].get('episode_id')==ep:d['active']=None
    d['deferred']=[v for v in d['deferred'] if v.get('episode_id')!=ep]
    same_revision=bool(old and e.get('revision') and old['event'].get('revision')==e['revision'])
    group=same_revision
    d['episodes'][ep]={'family':START[name],'event':e,'seen':same_revision and old['seen'],'confirmed':True}
  elif name in END:
   old=d['episodes'].get(ep)
   if not old or old['family']!=END[name]:raise ValueError('unmatched recovery/completion')
   del d['episodes'][ep];d['closed']=(d['closed']+[ep])[-256:]
  elif name=='ATTENTION_SEEN':
   if ep not in d['episodes']:raise ValueError('unknown episode')
   if d['episodes'][ep]['event'].get('revision')!=e.get('revision'):raise ValueError('obsolete revision')
   d['episodes'][ep]['seen']=True
  if name in END or name=='ATTENTION_SEEN':
   if d['active'] and d['active'].get('episode_id')==ep:d['active']=None
   d['deferred']=[v for v in d['deferred'] if v.get('episode_id')!=ep]
  if name in BASE:d['base']=e['state']
  decision='record_silently'
  if group:decision='group'
  elif e['presence']>0 and e['expires_at']>now:
   floor=max(rank(self._persistent()),rank(d['active']) if d['active'] else (0,0))
   if rank(e)>=floor:
    d['active']=e;decision='show_now'
   elif len(d['deferred'])<16:
    d['deferred'].append(e);decision='defer'
  d['watermarks'][e['producer']]=e['sequence']
  # Retain the last admitted update batch across unrelated event churn.
  update = next((key for key in reversed(d['seen_ids']) if key.startswith('updates:')),None)
  d['seen_ids']=(d['seen_ids']+[e['event_id']])[-256:]
  if update and e['producer']!='capsule.updates.v1' and update not in d['seen_ids']:
   d['seen_ids']=[update]+d['seen_ids'][-255:]
  d['history']=(d['history']+[{**e,'decision':decision}])[-64:]
  return {'accepted':True,'decision':decision,'event_id':e['event_id'],'episode_id':ep}
