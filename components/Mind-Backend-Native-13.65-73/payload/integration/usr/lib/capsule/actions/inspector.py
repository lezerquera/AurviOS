"""Deterministic read-only architecture inspector. No repair/event/LLM APIs.

Registry declarations never certify runtime. Snapshot evidence is timestamped;
only the existing Core health protocol can attest live readiness here.
"""
import sys
sys.dont_write_bytecode = True
import argparse
import datetime
import hashlib
import importlib.util
import json
import os
import math
import re
import sqlite3
from contextlib import closing
from pathlib import Path
import shutil
import subprocess
import time

ROOT=Path(__file__).resolve().parent
HOME=Path.home()
LIB=Path('/usr/lib/capsule')
BIN=Path('/usr/bin')
STATE=HOME/'.local/state/capsule'
UNITS=('capsule-core.service','capsule-senses.service','capsule-vigia.timer',
       'capsule-vigia.service','plasma-plasmashell.service')
QUESTION='Capsule, ¿cómo está funcionando tu cuerpo ahora mismo?'


def load_json(path,limit=2097152):
    with Path(path).open('rb') as f:data=f.read(limit+1)
    if len(data)>limit:raise ValueError('bounded_read_limit')
    return json.loads(data)


def command(which):
    # No executable/arguments supplied by registry or question.
    commands={'services':['systemctl','--user','show',*UNITS,'-p','Id','-p','LoadState',
                         '-p','ActiveState','-p','SubState','-p','MainPID','-p','ControlGroup','-p','Result'],
              'senses':['/usr/bin/python3','-B',str(BIN/'capsule_senses.py'),'--read']}
    r=subprocess.run(commands[which],capture_output=True,text=True,timeout=3,
                     env={**os.environ,'PYTHONDONTWRITEBYTECODE':'1'})
    if r.returncode:raise ValueError('reader_or_systemd_unavailable')
    if len(r.stdout.encode())>2097152:raise ValueError('response_limit')
    return r.stdout


def parse_services(raw):
    result={}
    for block in raw.strip().split('\n\n'):
        p=dict(x.split('=',1) for x in block.splitlines() if '=' in x)
        if p.get('Id') in UNITS:result[p['Id']]=p
    return result


def safe(fn):
    try:return {'ok':True,'value':fn()}
    except Exception as e:return {'ok':False,'error':type(e).__name__}


def core_probe():
    # Source audited: health replies before any mutation/heartbeat handlers.
    # No --ensure, Actions, Doctor, producer or synthetic test event is called.
    sys.path[:0]=[str(LIB)]
    spec=importlib.util.spec_from_file_location('capsule_readonly_probe',LIB/'capsule_core_probe.py')
    m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
    r=m.diagnose_core(BIN/'capsule-core',Path('/run/user')/str(os.getuid())/'capsule-core',STATE/'living.json')
    e=r['evidence'];h=e.get('health',{})
    return {'status':r['status'],'pid':e.get('service',{}).get('MainPID'),
            'supervised':e.get('supervised',False),'responding':e.get('responding',False),
            'checkpoint_valid':e.get('checkpoint_valid',False),'ready':h.get('ready'),
            'living_available':h.get('living_available'),'activity_transport':h.get('activity_transport'),
            'daemon_pids':e.get('daemon_pids'),'error':e.get('error')}


def collect():
    now=time.time()
    data={'observed_at':now,'services':safe(lambda:parse_services(command('services'))),
          'core':safe(core_probe)}
    def senses():
        s=json.loads(command('senses'))
        pid=s.get('writer_pid')
        if type(pid) is not int or pid<=0:raise ValueError('invalid_writer_pid')
        groups=(Path('/proc')/str(pid)/'cgroup').read_text().splitlines()
        group=next((x.split(':',2)[2] for x in groups if x.startswith('0::')),None)
        return {'version':s.get('version'),'epoch':s.get('epoch'),'writer_pid':pid,'writer_cgroup':group,
                'observations':{k:{'quality':v.get('quality'),'freshness':v.get('freshness'),
                                    'unknown_reason':v.get('unknown_reason')} for k,v in s['observations'].items()}}
    data['senses']=safe(senses)
    def living():
        s=load_json(STATE/'living.json');e=s['engine']
        events=e.get('history',[])
        # History counts and timestamps only; no summaries/contents/task IDs.
        return {'version':s.get('version'),'boot_matches':s.get('boot_id')==Path('/proc/sys/kernel/random/boot_id').read_text().strip(),
                'events':{p:{'count':sum(x.get('producer')==p for x in events),
                         'last_observed_at':max((x.get('observed_at',0) for x in events if x.get('producer')==p),default=None)}
                        for p in ('capsule.actions.v1','vigia.incidents.v1')}}
    data['living']=safe(living)
    data['shadows']={}
    for name,folder in [('attention','attention-shadow'),('context','attention-context-shadow'),('temporal','vigia-temporal')]:
        def shadow(folder=folder):
            path=STATE/folder/('context.json' if folder=='vigia-temporal' else 'state.json')
            s=load_json(path,limit=4194304 if folder=='attention-context-shadow' else 2097152)
            return {'enabled':s.get('enabled'),'last_run':s.get('last_run'),
                    'presentation_authorized':False,'last_context_valid':(s.get('last_context') or {}).get('valid')}
        data['shadows'][name]=safe(shadow)
    def widget():
        text=(HOME/'.config/plasma-org.kde.plasma.desktop-appletsrc').read_text()
        target='[Containments][199][Applets][270]'
        blocks=text.split('\n[')
        found=next((b for b in blocks if ('['+b if not b.startswith('[') else b).splitlines()[0]==target),None)
        if found is None:return {'identity_matches':False}
        props=dict(x.split('=',1) for x in found.splitlines()[1:] if '=' in x)
        return {'identity_matches':props.get('plugin')=='com.leza.capsuleisland',
                'qml_live_loaded':'UNKNOWN','visual_presentation':'UNKNOWN'}
    data['widget']=safe(widget)
    data['dependencies']={'python3':shutil.which('python3') is not None,
                          'systemctl':shutil.which('systemctl') is not None,
                          'dbus-python':importlib.util.find_spec('dbus') is not None,
                          'PyGObject':importlib.util.find_spec('gi') is not None,
                          'Wayland idle helper':(LIB/'senses/idle-watch').is_file() and os.access(LIB/'senses/idle-watch',os.X_OK)}
    data['relationship_records']=safe(lambda:collect_relationship_evidence(now))
    return data


def assess(registry,data,*,exists=lambda p:Path(p).is_file(),digest=None):
    digest=digest or (lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest())
    components=[]
    services=data.get('services',{}).get('value',{})
    core=data.get('core',{}).get('value',{})
    for c in registry['components']:
        present=all(exists(p) for p in c['files'])
        row={'id':c['id'],'name':c['name'],'declaration':{'class':'DECLARED','mode':c['mode'],'role':c['responsibility']},
             'installation':{'class':'OBSERVED','all_files_present':present},
             'declared_dependencies':c.get('required_dependencies',[]),
             'runtime':{'class':'UNKNOWN','health':'UNKNOWN','reason':'No runtime probe for this component'}}
        if not present:row['runtime']={'class':'OBSERVED','health':'DEGRADED','reason':'Declared files missing; does not prove absence of a loaded process'}
        if c['id']=='core' and core:
            row['runtime']={'class':'OBSERVED','health':'HEALTHY' if core.get('status')=='PASS' else 'DEGRADED',
                            'reason':'Existing identity/supervision/readiness probe','evidence':core}
        elif c['id']=='senses':
            s=data.get('senses',{}).get('value',{});u=services.get(c['unit'],{})
            obs=s.get('observations',{})
            valid=any(v.get('freshness')=='FRESH' and v.get('quality') in ('KNOWN','PARTIAL') for v in obs.values())
            if s and u:
                matched=(str(s.get('writer_pid'))==u.get('MainPID') and s.get('writer_cgroup')==u.get('ControlGroup') and bool(u.get('ControlGroup')))
                live=u.get('ActiveState')=='active' and u.get('SubState')=='running' and valid and matched
                row['runtime']={'class':'OBSERVED','health':'HEALTHY' if live else 'DEGRADED',
                                'reason':'Service state plus canonical reader coverage',
                                'writer_matches_service':matched,
                                'known_senses':sum(v.get('quality')=='KNOWN' and v.get('freshness')=='FRESH' for v in obs.values()),
                                'unknown_senses':sum(v.get('quality')=='UNKNOWN' for v in obs.values())}
        elif c['id']=='vigia':
            t=services.get('capsule-vigia.timer',{});s=services.get('capsule-vigia.service',{})
            if t and s:
                failed=s.get('ActiveState')=='failed' or s.get('Result') not in ('success',None)
                scheduled=t.get('ActiveState')=='active'
                row['runtime']={'class':'OBSERVED','health':'DEGRADED' if failed or not scheduled else 'SCHEDULED',
                                'reason':'Timer active and last result; inactive oneshot is normal',
                                'timer_state':t.get('SubState'),'last_result':s.get('Result'),
                                'last_checks_fresh':'UNKNOWN'}
        elif c['id']=='foundation' and core.get('checkpoint_valid') is True and core.get('living_available') is True:
            row['runtime']={'class':'OBSERVED','health':'HEALTHY','reason':'Living available in live Core and checkpoint validated; not all event routes tested'}
        elif c['id'] in ('attention','context','temporal'):
            s=data.get('shadows',{}).get(c['id'],{}).get('value',{})
            if s:
                last=s.get('last_run');age=data['observed_at']-last if type(last) in (int,float) else None
                recent=s.get('enabled') is True and age is not None and 0<=age<=600
                row['runtime']={'class':'OBSERVED','health':'DISABLED' if s.get('enabled') is False else 'RECENT_CHECKPOINT' if recent else 'UNKNOWN',
                                'reason':'Persisted shadow checkpoint, not proof of current execution',
                                'enabled_checkpoint':s.get('enabled'),'last_run_age_seconds':age,
                                'execution_now':'UNKNOWN','presentation_authority':False}
        elif c['id'] in ('island','satellite'):
            w=data.get('widget',{}).get('value',{})
            row['runtime']={'class':'UNKNOWN','health':'UNKNOWN','reason':'Files/widget/process do not prove live QML or visible surface',
                            'widget_identity_matches':w.get('identity_matches'),
                            'plasmashell_active':services.get('plasma-plasmashell.service',{}).get('ActiveState')=='active'}
        elif c['id']=='activity' and core.get('activity_transport')=='disabled':
            row['runtime']={'class':'OBSERVED','health':'DISABLED','reason':'Live Core reports activity_transport=disabled'}
        components.append(row)
    links=[]
    for e in registry['links']:
        source=e['source'];valid=False
        try:valid=exists(source['path']) and digest(source['path'])==source['sha256']
        except (OSError,ValueError):pass
        row={'from':e['from'],'to':e['to'],'declaration':'DECLARED',
             'source_evidence':source,'source_matches_registry':valid,'runtime':'UNKNOWN',
             'reason':'Structural source evidence is not runtime delivery'}
        if valid and e['from']=='core' and e['to']=='foundation' and core.get('living_available') is True:
            row.update(runtime='OBSERVED',reason='Live Core health confirms Living availability; no event emitted')
        elif valid and e['to']=='core' and e['from'] in ('actions','vigia'):
            producer='capsule.actions.v1' if e['from']=='actions' else 'vigia.incidents.v1'
            history=data.get('living',{}).get('value',{}).get('events',{}).get(producer,{})
            if history.get('count',0)>0:
                row.update(runtime='INFERRED',reason='Historical producer events in Living checkpoint; current route not exercised',historical_evidence=history)
        links.append(row)
    report={'version':'capsule.inspection.v1','observed_at':data['observed_at'],'components':components,
            'links':links,'dependencies':[{'name':k,'class':'OBSERVED','available':v,'runtime_compatibility':'UNKNOWN'} for k,v in data.get('dependencies',{}).items()],
            'capabilities':[{'id':'activity_transport','class':'OBSERVED' if core.get('activity_transport') else 'UNKNOWN','state':core.get('activity_transport','UNKNOWN')},
                            {'id':'contextual_v2','class':'DECLARED','state':'ISOLATED_BLOCKED','reason':'No natural evidence/ownership/relevance verifier registered in production'},
                            {'id':'architect','class':'DECLARED','state':'NOT_IMPLEMENTED','reason':'Outside current scope'}],
            'prior_decisions':registry['prior_decisions'],'no_repairs':True,'no_actions':True,'no_llm':True,
            'action_catalog':registry.get('action_catalog',{}),
            'freshness':'Point-in-time observation; concurrent changes remain possible'}
    return enrich_relationships(report,data,registry)


def answer(report):
    rows={c['id']:c for c in report['components']}
    core=rows['core']['runtime'];senses=rows['senses']['runtime'];vigia=rows['vigia']['runtime']
    at=datetime.datetime.fromtimestamp(report['observed_at'],datetime.timezone.utc).isoformat()
    return ('Evaluación de lectura a '+at+': Core '+core['health']+', Living '+rows['foundation']['runtime']['health']+
            ', Senses '+senses['health']+' y Vigía '+vigia['health']+'.\n'+
            'Activity Transport: '+report['capabilities'][0]['state']+'. Contextual v2: candidato aislado, bloqueado para producción.\n'+
            'Actions, Direct Brain y la presentación visual de Island/Satellite no tienen disponibilidad actual confirmada en esta inspección. '+
            'Los archivos instalados y los eventos históricos no prueban un enlace operativo ahora.\n'+
            'No ejecuté reparaciones, Actions ni razonamiento con un LLM.')


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--question',default=QUESTION)
    p.add_argument('--json',action='store_true')
    args=p.parse_args()
    if args.question!=QUESTION:p.error('Only the explicit body-status question is supported')
    report=assess(load_json(ROOT/'architecture-registry.json'),collect())
    print(json.dumps(report,ensure_ascii=False,indent=2) if args.json else answer(report))


# Evidence is projected from existing sources. No event, transport, mutable memory,
# query history, notification content or command execution is introduced here.
HISTORY_TTL=86400
LIVE_TTL=30

def number(value):
    return type(value) in (int,float) and math.isfinite(value)

def identity(value):
    return hashlib.sha256(str(value).encode()).hexdigest() if isinstance(value,str) and value else None

def projection_checkpoint(path,boot):
    raw=load_json(path);engine=raw.get('engine',{})
    if raw.get('version')!=1 or not isinstance(engine,dict):raise ValueError('checkpoint_schema')
    projected=[]
    for e in engine.get('history',[])[-64:]:
        if not isinstance(e,dict) or not identity(e.get('event_id')):continue
        if e.get('decision') not in ('show_now','defer','group','record_silently'):continue
        if not number(e.get('observed_at')):continue
        projected.append({'event_identity':identity(e['event_id']),'episode_identity':identity(e.get('episode_id')),
            'producer':e.get('producer') if e.get('producer') in ('capsule.actions.v1','vigia.incidents.v1') else 'other',
            'event':e.get('event') if isinstance(e.get('event'),str) and re.fullmatch(r'[A-Z_]{1,64}',e['event']) else 'UNKNOWN',
            'observed_at':e['observed_at'],'expires_at':e.get('expires_at') if number(e.get('expires_at')) else None,
            'decision':e['decision'],'source':str(path),'same_boot':raw.get('boot_id')==boot,
            'scope':'event persisted in Living; decision is not delivery or presentation'})
    return projected

def projection_database(path):
    # mode=ro never invokes Runtime/Store or migrations. Avoid creating a WAL
    # shared-memory sidecar: if WAL has no existing shm, report UNKNOWN.
    if path.stat().st_size>67108864:raise ValueError('database_size_limit')
    if Path(str(path)+'-wal').exists() and not Path(str(path)+'-shm').exists():raise ValueError('readonly_wal_unavailable')
    result=[]
    with closing(sqlite3.connect(path.resolve().as_uri()+'?mode=ro',uri=True,timeout=.2)) as db:
        db.execute('PRAGMA query_only=ON')
        deadline=time.monotonic()+.5
        db.set_progress_handler(lambda:int(time.monotonic()>deadline),1000)
        # No prompt, answer, args, conversation or arbitrary task result is read.
        rows=db.execute("SELECT id,time,substr(result,1,4096) FROM evidence WHERE tool='direct_brain' ORDER BY id DESC LIMIT 64").fetchall()
        for eid,at,raw in rows:
            try:
                receipt=json.loads(raw);debug=receipt.get('debug','')
                m=re.fullmatch(r'\[direct\] tools=(\[.*\]) · modelo=([^\n]+) · [0-9.]+s',debug)
                if receipt.get('ok') is not True or receipt.get('returncode')!=0 or not m:continue
                tools=json.loads(m[1])
                if tools!=[{'tool':'self_inspect','status':'SUCCESS'}] or m[2]!='none':continue
                result.append({'observed_at':at,'source':str(path),'record_id':eid,
                    'scope':'Runtime → Direct Brain → self.inspect completed; no other capability or visual confirmation',
                    'from':'runtime','to':'ai','kind':'runtime_self_inspect_receipt'})
            except (ValueError,TypeError,AttributeError):continue
    return result

def projection_trace(path):
    # Existing trace rotates around 1 MiB. Reject oversized sources rather than
    # scan an unbounded history. Keep only technical success metadata.
    if path.stat().st_size>2097152:raise ValueError('trace_size_limit')
    rows=[]
    with path.open('rb') as f:
        for raw in f:
            if len(raw)>16384:continue
            try:
                r=json.loads(raw)
                if r.get('type')!='tool' or r.get('status')!='SUCCESS':continue
                action=r.get('action')
                if not isinstance(action,str) or not re.fullmatch(r'[a-z]+\.[a-z.]+',action):continue
                rows.append({'observed_at':r.get('end_wall'),'source':str(path),
                    'record_identity':identity(r.get('action_request_id')),'scope':'one typed tool returned SUCCESS: '+action,
                    'from':'ai','to':'actions','kind':'tool_success','action':action})
            except (ValueError,TypeError,AttributeError):continue
    return rows[-64:]

def projection_shadow(path):
    raw=load_json(path,4194304);records=[]
    for row in raw.get('journal',[])[-64:]:
        if not isinstance(row,dict):continue
        meta=row.get('senses',{}) if row.get('kind')=='comparison' else row
        if not isinstance(meta,dict):continue
        if meta.get('context_source')=='senses_v1' and meta.get('context_valid') is True and meta.get('context_epoch'):
            records.append({'observed_at':row.get('timestamp'),'source':str(path),
                'from':'senses','to':'context','kind':'context_senses_checkpoint',
                'scope':'Shadow consumed valid Senses context; no Living offer, execution or presentation',
                'epoch_identity':identity(meta['context_epoch'])})
    return records


def collect_relationship_evidence(now):
    boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip()
    sources={'living':safe(lambda:projection_checkpoint(STATE/'living.json',boot)),
        'runtime':safe(lambda:projection_database(HOME/'.config/capsule-agent/assistant.sqlite3')),
        'trace':safe(lambda:projection_trace(STATE/'ai_trace.jsonl')),
        'shadow':safe(lambda:projection_shadow(STATE/'attention-shadow/state.json'))}
    return sources

def historical(e,now):
    at=e.get('observed_at')
    if not number(at) or at<0 or at>now:return None
    return {**e,'class':'OBSERVED','observed_at':at,'verified_at':None,
        'valid_until':at+HISTORY_TTL,'expired':now>at+HISTORY_TTL,
        'freshness':'historical_only','presentation':'UNCONFIRMED'}

def enrich_relationships(report,data,registry):
    now=data['observed_at'];sources=data.get('relationship_records',{}).get('value',{})
    living=[r for e in sources.get('living',{}).get('value',[]) if (r:=historical(e,now))]
    records=[r for name in ('runtime','trace','shadow') for e in sources.get(name,{}).get('value',[]) if (r:=historical(e,now))]
    current=data.get('inspection_execution',{})
    for link in report['links']:
        pair=(link['from'],link['to']);evidence=[]
        if pair in (('actions','core'),('vigia','core')):
            producer='capsule.actions.v1' if pair[0]=='actions' else 'vigia.incidents.v1'
            evidence=[r for r in living if r['producer']==producer]
        elif pair==('core','foundation'):evidence=living[-1:]
        else:evidence=[r for r in records if (r['from'],r['to'])==pair]
        live=None
        probe=data.get('core',{}).get('value',{})
        if pair==('core','foundation') and probe.get('status')=='PASS' and probe.get('living_available') is True:
            live={'source':'existing Core health identity/supervision probe','observed_at':now,
                'scope':'Living available inside authenticated Core; not event processing end-to-end'}
        if pair==('ai','inspector') and current.get('caller')=='direct_brain.run_tool' and current.get('origin')=='in_process_call' and current.get('execution_file')==link['source_evidence']['path']:
            at=current.get('observed_at')
            if number(at) and abs(at-now)<=LIVE_TTL:
                live={'source':'in-process Direct Brain run_tool → Inspector return path','observed_at':at,
                    'scope':current['scope']}
        if live and link['source_matches_registry']:
            link['relationship_status']='CURRENTLY_VERIFIED';link['evidence_class']='OBSERVED'
            link['current_evidence']={**live,'verified_at':now,'valid_until':now+LIVE_TTL,
                'presentation':'UNCONFIRMED','freshness':'point_in_time'}
        elif evidence and link['source_matches_registry']:
            link['relationship_status']='HISTORICALLY_OBSERVED';link['evidence_class']='OBSERVED'
        else:
            link['relationship_status']='INSUFFICIENT_EVIDENCE';link['evidence_class']='UNKNOWN'
        link['historical_evidence_records']=evidence[-8:]
        link['historical_evidence_expired']=bool(evidence) and all(e['expired'] for e in evidence)
        link['declared']=True
    # The last retained event is not necessarily the globally last event: ring
    # buffer truncation, reboot and independent-source races remain explicit.
    last=living[-1] if living else None
    report['last_living_event']={'record':last,'last_verified_stage':'PERSISTED_IN_LIVING' if last else 'UNKNOWN',
        'living_decision':last['decision'] if last else 'UNKNOWN','arbitration_admission':'UNKNOWN','consumer_delivery':'UNKNOWN','presentation':'UNCONFIRMED',
        'continuity':'same_boot_checkpoint' if last and last['same_boot'] else 'UNKNOWN',
        'limits':'Last retained valid checkpoint event; no consumer-correlated receipt; show_now/defer/group/SEEN/ACK are not PRESENTED'}
    report['relationship_sources']={k:{'ok':v.get('ok',False),'error':v.get('error'),
        'retained_projected_records':len(v.get('value',[]))} for k,v in sources.items()}
    report['evidence_policy']={'historical_ttl_seconds':HISTORY_TTL,'current_ttl_seconds':LIVE_TTL,
        'historical_records_never_certify_current_route':True,'reboot_does_not_revalidate_records':True,
        'writes':False,'visual_receipts_supported':False}
    for component in report['components']:
        component['existence']='EXISTS' if component['installation']['all_files_present'] else 'FILES_MISSING'
        component['operability']=component['runtime']['health']
        component['operability_scope']=component['runtime']['reason']
        if component['id'] in ('ai','inspector'):
            e=next((e for e in report['links'] if (e['from'],e['to'])==('ai','inspector')),None)
            component['verified_capabilities']=[{'capability':'self.inspect','evidence':e['current_evidence']}] if e and e['relationship_status']=='CURRENTLY_VERIFIED' else []
            if component['id']=='inspector' and component['verified_capabilities']:
                component['runtime']={'class':'OBSERVED','health':'VERIFIED_FOR_SELF_INSPECT','reason':'Current bounded Inspector call; not all registered dependencies or routes'}
                component['operability']='VERIFIED_FOR_SELF_INSPECT'
                component['operability_scope']=component['runtime']['reason']
    report['execution_context']={'inspector_file':str(Path(__file__).resolve()),
        'scope':'ISOLATED_CANDIDATE_READING_PRODUCTION' if ROOT!=BIN else 'INSTALLED_INSPECTOR',
        'candidate_execution_is_not_productive_integration':ROOT!=BIN}
    report['version']='capsule.inspection.v2'
    return report

def relationship_answer(report,view):
    if view=='last_living':
        e=report['last_living_event'];r=e['record']
        if not r:return 'UNKNOWN — no hay un evento Living verificable en el checkpoint leído.'
        at=datetime.datetime.fromtimestamp(r['observed_at'],datetime.timezone.utc).isoformat()
        return ('OBSERVED — último evento retenido '+r['event']+' ('+r['producer']+'), '+at+
            '; identidad SHA256 '+r['event_identity'][:16]+'.\nHasta PERSISTED_IN_LIVING; decisión '+r['decision']+
            '. Entrega al consumidor: UNKNOWN. PRESENTED: sin confirmar.\nContinuidad: '+e['continuity']+
            '; evidencia histórica '+('caducada' if r['expired'] else 'vigente')+'. No demuestra recepción visual.')
    if view=='unverified':
        components=[c['name'] for c in report['components'] if c['runtime']['health']=='UNKNOWN']
        links=[e['from']+' → '+e['to'] for e in report['links'] if e['relationship_status']!='CURRENTLY_VERIFIED']
        return ('UNKNOWN — operación completa no verificada: '+', '.join(components)+'.\nEnlaces sin verificación actual: '+
            ', '.join(links)+'.\nUn registro histórico no demuestra disponibilidad actual; Island carece de recibo correlacionado de presentación.')
    lines=[]
    for e in report['links']:
        detail=e.get('current_evidence') or (e['historical_evidence_records'][-1] if e['historical_evidence_records'] else None)
        suffix='; sin evidencia operativa suficiente'
        if detail:
            at=datetime.datetime.fromtimestamp(detail['observed_at'],datetime.timezone.utc).isoformat()
            suffix='; '+at+'; '+detail['scope']
            if detail.get('expired'):suffix+='; evidencia caducada'
        lines.append(e['evidence_class']+' — '+e['from']+' → '+e['to']+': '+e['relationship_status']+suffix)
    return '\n'.join(lines)+'\nPRESENTED no confirmado. self.inspect solo acredita su propia ruta.'


if __name__=='__main__':main()
