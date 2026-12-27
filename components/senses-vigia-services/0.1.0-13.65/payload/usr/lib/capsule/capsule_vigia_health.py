"""Periodic consumer of Core's bounded Functional Health snapshot."""
from aurvios_messages import _ as _aurvi_tr
import json
import math
from pathlib import Path
import re
import subprocess
import time

CHECK = 'health:pulse'
LIMIT = 16 * 1024
STATES = {'producer_changed', 'producer_exited', 'observer_continuity_lost',
          'session_continuity_unavailable', 'observation_unavailable', 'suspended',
          'response_gap', 'responsive_again'}
NS = 1_000_000_000


def producer(value):
    return type(value) is list and len(value) == 2 and all(type(n) is int and n > 0 for n in value)


def validate(raw, boot, now):
    if len(raw.encode()) > LIMIT:
        raise ValueError('snapshot limit')
    r = json.loads(raw)
    stamp = r['captured_monotonic_ns']
    latest = r['last_monotonic_ns']
    seq = r['sequence']
    rows = r['transitions']
    if (r['version'] != 2 or r['boot_id'] != boot or r['enabled'] is not True
            or not re.fullmatch('[a-f0-9]{32}', r['generation'])
            or type(r['captured_wall']) not in (int,float) or not math.isfinite(r['captured_wall'])
            or type(stamp) is not int or not 0 <= now-stamp <= 2*NS
            or type(seq) is not int or not 0 <= seq <= 2**53-1
            or type(rows) is not list or len(rows) > 32 or len(rows) != min(seq,32)
            or type(r['response_gap']) is not bool or type(r['coverage']) is not bool
            or (r['producer'] is not None and not producer(r['producer']))
            or ((latest is None) != (r['producer'] is None))
            or (latest is not None and (type(latest) is not int or not 0 <= latest <= stamp))
            or (r['response_gap'] and latest is None)):
        raise ValueError('snapshot structure')
    prev = 0
    for n,row in enumerate(rows,seq-len(rows)+1):
        t = row['monotonic_ns']
        if (type(row['sequence']) is not int or row['sequence'] != n
                or type(t) is not int or not prev <= t <= stamp
                or row['state'] not in STATES or not producer(row['identity'])
                or type(row['wall']) not in (int,float) or not math.isfinite(row['wall'])):
            raise ValueError('transition')
        prev = t
    pending = r.get('pending')
    if pending is not None and (
            type(pending) is not dict or not producer(pending['producer'])
            or pending['producer'] != r['producer']
            or type(pending['last_monotonic_ns']) is not int
            or latest is None or not 0 <= pending['last_monotonic_ns'] <= latest
            or type(pending['sequence']) is not int or not 1 <= pending['sequence'] <= seq
            or r['coverage'] or r['response_gap']):
        raise ValueError('pending pulse')
    counts = r['gap_counts']
    if (type(counts) is not list or len(counts) != 4
            or any(type(n) is not int or not 0 <= n < 2**32 for n in counts)
            or type(r['max_gap_ms']) is not int or not 0 <= r['max_gap_ms'] <= stamp//1_000_000):
        raise ValueError('gap counters')
    return r


def failed(previous, reason):
    detail = previous.get('functional_health', {})
    return dict(id=CHECK,status='unknown',severity='unknown',coverage_only=True,
                message=_aurvi_tr('Cobertura del pulso de Plasma desconocida'),
                functional_health={**detail,'coverage_reason':reason})


def consume(r, previous):
    prior = previous.get('functional_health', {})
    cursor = prior.get('cursor',{})
    identity = (r['boot_id'],r['generation'])
    same = (cursor.get('boot'),cursor.get('generation')) == identity
    seq = cursor.get('sequence',0) if same else 0
    if same and seq > r['sequence']:
        raise ValueError('sequence reversed')
    lost = bool(cursor and not same) or r['sequence']-seq > len(r['transitions'])
    pending = [row for row in r['transitions'] if row['sequence'] > seq]
    active = prior.get('active')
    last = prior.get('last_transition')
    status, reason = 'unknown', 'sequence_or_observer_lost' if lost else 'awaiting_confirmed_pulse'
    recovered = False
    if lost and active:
        active = {**active, 'continuous':False}
    recovered_episode = prior.get('recovered_episode')
    for row in pending:
        last = row
        if row['state']=='response_gap':
            active = {'marker':f"{r['generation']}:{row['sequence']}", 'producer':row['identity'],
                      'monotonic_ns':row['monotonic_ns'],'wall':row['wall'],'boot':identity[0],'continuous':True}
        elif row['state']=='responsive_again':
            if (active and active['continuous'] and active['marker'].startswith(r['generation']+':')
                    and row['identity']==active['producer']):
                recovered_episode = {**active,'end_wall':row['wall'],'end_monotonic_ns':row['monotonic_ns']}
                active = None
                recovered = True
        elif active:
            active = {**active, 'continuous':False}
    if (not lost and r['response_gap'] and active and active['continuous'] and r['producer']==active['producer']
            and active['marker'].startswith(r['generation']+':')):
        status, reason = 'alert','response_gap'
    elif not lost and not active and r['coverage'] and not r['response_gap'] and r['last_monotonic_ns'] is not None             and r['captured_monotonic_ns']-r['last_monotonic_ns'] <= 4*NS:
        status, reason = 'ok','responsive_again' if recovered else 'pulse_confirmed'
    elif not lost and last and last['state'] not in ('response_gap','responsive_again'):
        reason = last['state']
    detail = dict(pending=r.get('pending'),cursor=dict(boot=identity[0],generation=identity[1],sequence=r['sequence']),active=active,
                  last_transition=last,recovered_episode=recovered_episode,coverage_reason=reason,
                  observed_wall=r['captured_wall'],observed_ns=r['captured_monotonic_ns'],
                  producer=r['producer'],gap_counts=r['gap_counts'],max_gap_ms=r['max_gap_ms'])
    evidence = [{**row,'boot':identity[0],'generation':identity[1]} for row in pending]
    return (dict(id=CHECK,status=status,severity='warning' if status=='alert' else status,
                 message={'ok':_aurvi_tr('Pulso de Plasma observado'),'alert':_aurvi_tr('Interrupción del pulso de Plasma observada'),
                          'unknown':_aurvi_tr('Cobertura del pulso de Plasma desconocida')}[status],
                 coverage_only=True, functional_health=detail,
                 health_marker=active['marker'] if status=='alert' else None), evidence)


def read_cycle(core, previous):
    try:
        result = subprocess.run([core,'--functional-health-read','--periodic'],capture_output=True,text=True,
                                timeout=.5,check=True)
        boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip()
        return consume(validate(result.stdout,boot,time.monotonic_ns()),previous)
    except Exception as exc:
        return failed(previous,type(exc).__name__), []


def latest(db):
    row = db.execute("SELECT detail FROM incident_events WHERE incident=? AND state='cursor' LIMIT 1",
                     (CHECK,)).fetchone()
    return json.loads(row[0]) if row else {}


def persist(db, now, check, transitions):
    db.execute("DELETE FROM incident_events WHERE incident=? AND state='cursor'", (CHECK,))
    db.execute('INSERT INTO incident_events VALUES(?,?,?,?)',(now,CHECK,'cursor',json.dumps(check)))
    db.executemany('INSERT INTO incident_events VALUES(?,?,?,?)',
                   ((now,CHECK,'observed',json.dumps(row)) for row in transitions))
    if transitions:
        db.execute("DELETE FROM incident_events WHERE rowid IN (SELECT rowid FROM incident_events "
                   "WHERE incident=? AND state='observed' ORDER BY rowid DESC LIMIT -1 OFFSET 256)",(CHECK,))


def relate(checks, health):
    detail = health['functional_health']
    if health['status'] == 'unknown':
        return
    span = detail['active'] or detail['recovered_episode']
    if not span or span['boot'] != detail['cursor']['boot'] or detail['observed_ns']-span['monotonic_ns'] > 540*NS:
        return
    if abs(detail['observed_wall']-span['wall']-(detail['observed_ns']-span['monotonic_ns'])/NS) > 1:
        return
    end = span.get('end_wall',detail['observed_wall'])
    for check in checks:
        if check['status'] != 'alert' or check['id'] not in ('memory','processes:memory'):
            continue
        correlation = check.get('correlation', {})
        valid = correlation.get('last_valid')
        if (not valid or correlation['current']['timestamp'] != valid['timestamp']
                or valid.get('boot_id') != detail['cursor']['boot']):
            continue
        window = valid['evidence']['system_window']
        if span['wall'] <= window[1] and end >= window[0]:
            check['pulse_overlap'] = {'start':span['wall'],'end':end,
                                      'observed':detail['observed_wall']}
