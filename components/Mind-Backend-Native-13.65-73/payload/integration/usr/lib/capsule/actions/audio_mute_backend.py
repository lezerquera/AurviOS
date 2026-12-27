"""Typed application mute adapter. Authorization is supplied by the existing Supervisor.
No CLI endpoint, no implicit/default approval; only explicit trusted reader/actuator.
"""
import json
from capsule_update_workflow import Check
from audio_production_preflight import canon,token
def selected(s,selection):
 rows=[r for r in s['streams'] if token(s,'stream',r)==selection]
 if len(rows)!=1:raise ValueError('stream not unique')
 a=rows[0]
 if a['corked'] or len([x for x in s['streams'] if x['label']==a['label']])!=1:
  raise ValueError('not unique active application')
 # PipeWire 1.6.12 pulse manager uses untruncated object.serial as index.
 # Do not accept a different or wrapped index.
 if a['serial']!=str(a['index']) or not 0<=a['index']<2**32-1:raise ValueError('unproved pulse index')
 return a
def plan(s,selection,restore=False,prior=None):
 a=selected(s,selection);out=next(o for o in s['outputs'] if o['serial']==a['sink_serial'] and o['index']==a['sink_index'])
 if out['mute']:return Check('unavailable')
 if restore:
  # Reverse only on exact observed post-change state. Never override a later user change.
  if prior is None or s!=prior:return Check('unavailable')
 desired=bool(restore)
 if a['mute']==desired:return Check('no_changes')
 ident=canon({'before':s,'selection':selection,'desired':desired})
 return Check('compatible',((a['label'],'silenciada' if a['mute'] else 'sin silencio','silenciada' if desired else 'sin silencio'),),
              baseline=(('alcance','una aplicación; sin cambio de volumen, salida o estado global'),),identity=ident)
def expected(check):
 obj=json.loads(check.identity);s=json.loads(canon(obj['before']));selected(s,obj['selection'])['mute']=obj['desired'];return s
class MuteBackend:
 execution_ready=True
 def __init__(self,reader,actuator,selection,restore=False,prior=None):
  self.reader=reader;self.actuator=actuator;self.selection=selection;self.restore=restore;self.prior=prior
  self.cases=None;self.operation=None;self.issued=0
 def check(self):
  try:return plan(self.reader(),self.selection,self.restore,self.prior)
  except (ValueError,KeyError,TypeError,StopIteration,OSError,RuntimeError):return Check('unavailable')
 def apply(self,exact):
  if self.check()!=exact or self.cases is None or self.operation is None:raise RuntimeError('changed or missing receipt')
  d=json.loads(exact.identity);a=selected(d['before'],d['selection'])
  self.cases.issue(self.operation,d);self.issued+=1
  self.actuator(d['before'],a['index'],d['desired'])
  self.cases.acknowledge(self.operation);self.cases.finish(self.operation)
 def verify(self,exact):
  d=json.loads(exact.identity)
  if not self.cases or not self.operation or not self.cases.finished(self.operation,d):return False
  now=self.reader();self.cases.observe(self.operation,now,'mute-state')
  return now==expected(exact)
