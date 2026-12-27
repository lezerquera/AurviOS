"""Pure synthetic fixtures, never query the host or start services."""
import ast
import hashlib
from pathlib import Path
import sys
directory = Path(sys.argv[1]).resolve()
expected = {
    'capsule_vigia_context.py': '4f609be23610d2f0eb95bee3170a5933b6fa909ff65ae60b6799d86e89a2d2a0',
    'capsule_resource_context.py': '3d20bae4952d4d82c24c7b20453246a4ca87bd8bffb5d383a77be86184533fb8',
    'aurvios_messages.py': '69fe8f3b0c065c3ce284e793f5923e1dc4b5cb66da21de98332e6ca72fdfe34b',
}
for name, digest in expected.items():
    content = (directory / name).read_bytes()
    assert hashlib.sha256(content).hexdigest() == digest
    ast.parse(content)
sys.path.insert(0, str(directory))
import capsule_vigia_context as ctx
from types import SimpleNamespace
boot = '00000000-0000-0000-0000-000000000001'
row = {'id':'memory','status':'alert','episode_id':'vigia:memory:1','episode_revision':'vigia-transition:1', 'early_trend': {'rising':True}}
assert ctx.build([row],{},100,'bad-boot',{}) == {}
print('PASS invalid boot rejected')
result = {}
for now in range(100,108):
    result = ctx.build([row],result,now,boot,{})
assert len(result['memory']['samples']) == 4
print('PASS four-sample bound')
report = {'checked_at':107,'investigations':result}
output = ctx.diagnosis_projection(report,row,boot,107)
assert output['recovery']=='unconfirmed' and output['causal_attribution']=='undetermined' and output['functional_impact']=='unknown'
assert ctx.diagnosis_projection(report,row,boot,1100) is None
assert ctx.diagnosis_projection(report,row,'other',107) is None
print('PASS bounded diagnosis; stale and wrong boot rejected')
other = dict(row,episode_id='vigia:memory:2',episode_revision='vigia-transition:2')
assert ctx.diagnosis_projection(report,other,boot,107) is None
assert len(ctx.build([other],result,108,boot,{})['memory']['samples'])==1
print('PASS episode isolation')
obs = SimpleNamespace(subject='memory',evidence={'last_observed':106},condition='alert',continuity='sustained',patterns=('recurrent','arbitrary-unrecognized'))
t = ctx.temporal_projection([obs],{'checked_at':107,'checks':[row]},boot,107)
assert t['memory']['patterns']==['recurrent']
assert ctx.temporal_projection([obs],{'checked_at':107,'checks':[row]},boot,1100)=={}
print('PASS temporal whitelist and freshness')
io = {'id':'pressure:io','status':'alert','episode_id':'vigia:pressure:io:1','episode_revision':'vigia-transition:2','senses_resources':{'boot':boot,'epoch':'test-epoch','observed_boottime':100,'interval_seconds':30,'signals':{'io':{'interval_pct':12,'basis':'io_full'}}},'io_detail':{'seconds':30,'process_scope':'own_uid_only','process_name':'NOTREAL_sensitive_example','device_name':'NOTREAL_device'}}
ir = ctx.build([io],{},100,boot,{})
p = ctx.diagnosis_projection({'checked_at':100,'investigations':ir},io,boot,100)
assert p['samples'][0]['family']=='io' and p['samples'][0]['pct']==12 and p['samples'][0]['seconds']==30
assert 'NOTREAL' not in repr(p) and 'producer' not in p['samples'][0] and 'sample' not in p['samples'][0]
assert p['causal_attribution']=='undetermined' and p['functional_impact']=='unknown' and p['recovery']=='unconfirmed'
print('PASS aggregate evidence and no causal/functional/recovery assertion')
print('6 groups PASS with exact three inputs; synthetic fixture only')
