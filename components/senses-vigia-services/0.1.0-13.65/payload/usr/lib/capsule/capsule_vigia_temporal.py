"""Explicit development-only temporal analysis. No production integration.

analyze() is pure. read_history() only reads an explicitly supplied SQLite path.
Incomplete input yields no temporal conclusions. Times are caller-supplied Unix
seconds; elapsed durations mean observed continuity, never inferred uptime.
"""
from dataclasses import dataclass
from typing import Literal
import json
import math
from pathlib import Path
import sqlite3
import statistics
import time


@dataclass(frozen=True)
class Policy:
    version: str = 'vigia-temporal-1'
    bucket: int = 300
    max_gap: int = 720
    stable_samples: int = 3
    stable_seconds: int = 600
    recurrence_window: int = 86400
    recurrence_count: int = 3
    flap_window: int = 3600
    flap_changes: int = 4
    coverage_seconds: int = 1800
    coverage_samples: int = 4
    prolonged_seconds: int = 21600
    disk_window: int = 86400
    hour: int = 3600
    disk_hours: int = 18
    disk_hour_samples: int = 6
    disk_edge_hours: int = 6
    disk_min_edge_hours: int = 3
    observation_retention: int = 7 * 86400
    transition_window: int = 2 * 86400
    disk_increase: float = 2.0
    growth_fraction: float = 0.6
    max_observations: int = 4096
    max_transitions: int = 1024
    max_incidents: int = 1024
    max_json_bytes: int = 65536
    max_total_bytes: int = 8 * 1024 * 1024
    read_timeout: float = 0.1
    query_budget: float = 0.25


@dataclass(frozen=True)
class Observation:
    time: float
    checks: tuple[dict, ...]


@dataclass(frozen=True)
class History:
    observations: tuple[Observation, ...] = ()
    transitions: tuple[dict, ...] = ()
    incidents: tuple[dict, ...] = ()
    complete: bool = True
    issues: tuple[str, ...] = ()


@dataclass(frozen=True)
class Assessment:
    subject: str
    condition: Literal['ok', 'alert', 'unknown']
    continuity: str
    patterns: tuple[str, ...]
    evidence: dict
    candidate_attention: str
    reason_codes: tuple[str, ...]


def finite(x):
    return type(x) in (int, float) and math.isfinite(x)


def valid_check(c):
    if not isinstance(c, dict) or not isinstance(c.get('id'), str) or not c['id']:
        return False
    if c.get('status') not in ('ok', 'alert', 'unknown'): return False
    if 'value' in c and not finite(c['value']): return False
    if c['id'].startswith('services:'):
        if not isinstance(c.get('units'), list) or not all(isinstance(u, str) and u for u in c['units']): return False
    return True


def analyze(now: float, history: History, policy: Policy = Policy()) -> tuple[Assessment, ...]:
    """No clocks, I/O, mutation, messages, actions or Living identities.

    Transitions/incident rows are returned by the reader for review, but openings
    are derived from observations so a severity/list change cannot count as a
    new occurrence. No prior context is needed for the bounded initial rules.
    """
    if not finite(now): raise ValueError('Invalid now')
    rows = history.observations
    issues = list(history.issues)
    if not history.complete: issues.append('incomplete_history')
    prior = None
    subjects = set()
    for row in rows:
        if not isinstance(row, Observation) or not finite(row.time):
            issues.append('invalid_sample'); continue
        if row.time > now or (prior is not None and row.time < prior): issues.append('invalid_time_order')
        prior = row.time
        ids = set()
        for c in row.checks:
            if not valid_check(c): issues.append('invalid_sample'); continue
            if c['id'] in ids: issues.append('duplicate_subject')
            ids.add(c['id'])
            if c['id'].startswith('services:'):
                subjects.update(c['id'] + '/' + u for u in c['units'])
            else: subjects.add(c['id'])
    if issues:
        return tuple(Assessment(s, 'unknown', 'insufficient', (), {}, 'OBSERVE',
                                tuple(sorted(set(issues + ['insufficient_evidence'])))) for s in sorted(subjects or {'coverage'}))
    # Multiple interactive checks in one bucket are one sample. Conflicting
    # states become unknown, not a hidden recovery or a hidden alert.
    results = []
    for subject in sorted(subjects):
        buckets = {}
        for row in rows:
            if row.time < now - policy.recurrence_window: continue
            key, _, unit = subject.partition('/')
            c = next((c for c in row.checks if c['id'] == key), None)
            if c is None and key == 'pressure:io': continue  # Interactive records do not sample incident continuity.
            if c is None: status, severity, value = 'unknown', 'unknown', None
            else:
                status, severity, value = c['status'], c.get('severity', c['status']), c.get('value')
                if unit and status != 'unknown': status = 'alert' if unit in c['units'] else 'ok'
            buckets.setdefault(int(row.time // policy.bucket), []).append((row.time, status, severity, value))
        samples = []
        for group in buckets.values():
            last = group[-1]
            status = last[1] if len({x[1] for x in group}) == 1 else 'unknown'
            samples.append((last[0], status, last[2], last[3]))
        if not samples: continue
        condition = samples[-1][1]
        fresh = now - samples[-1][0] <= policy.max_gap
        tail = [samples[-1]]
        for sample in reversed(samples[:-1]):
            if sample[1] != condition or tail[0][0] - sample[0] > policy.max_gap: break
            tail.insert(0, sample)
        duration = tail[-1][0] - tail[0][0]
        gaps = [b[0]-a[0] for a,b in zip(samples,samples[1:])]
        evidence = dict(first_observed=tail[0][0], last_observed=tail[-1][0],
                        valid_samples=len(tail), duration_seconds=duration,
                        largest_gap_seconds=max(gaps, default=0),
                        coverage_ratio=min(1.0, len(tail)/(1+duration/policy.bucket)))
        continuity, attention, reasons, patterns = 'recent', 'OBSERVE', [], []
        enough = len(tail) >= policy.stable_samples and duration >= policy.stable_seconds
        if not fresh:
            condition, continuity = 'unknown', 'insufficient'; reasons.append('stale_evidence')
        elif condition == 'unknown':
            continuity = 'insufficient'
            if len(tail) >= policy.coverage_samples and duration >= policy.coverage_seconds:
                reasons.append('coverage_prolonged' if duration >= policy.prolonged_seconds else 'coverage_sustained')
                attention = 'EXPRESS'
            else: reasons.append('coverage_brief')
        elif enough:
            continuity = 'sustained' if condition == 'alert' else 'stable'
            reasons.append('alert_sustained' if condition == 'alert' else 'healthy_stable')
            if condition == 'alert': attention = 'EXPRESS'
        else:
            continuity = 'recovering' if condition == 'ok' and any(x[1]=='alert' for x in samples[:-len(tail)]) else 'recent'
            reasons.append('insufficient_evidence')
        if fresh and condition == 'alert' and samples[-1][2] == 'critical': attention = 'URGENT'
        # Only count openings after stable healthy observations, or an initial
        # confirmed sustained alert. Unknown/gaps reset the inference segment.
        occurrences = 0; healthy = []; abnormal = []; armed = False; opened = False; prev = None
        changes = []; last_status = None
        for sample in samples:
            ts, st, _, _ = sample
            if prev is not None and ts-prev > policy.max_gap or st == 'unknown':
                healthy=[]; abnormal=[]; armed=False; opened=False; changes=[]; last_status=None; occurrences=0
            if st == 'unknown': prev=ts;continue
            if last_status is not None and st != last_status: changes.append(ts)
            if st == 'ok':
                healthy.append(ts);abnormal=[]
                if len(healthy)>=policy.stable_samples and ts-healthy[0]>=policy.stable_seconds:armed=True;opened=False
            else:
                abnormal.append(ts);healthy=[]
                if not opened and (armed or len(abnormal)>=policy.stable_samples and ts-abnormal[0]>=policy.stable_seconds):
                    occurrences+=1;opened=True;armed=False
            prev=ts;last_status=st
        evidence['occurrences']=occurrences
        evidence['change_points']=sum(t>=now-policy.flap_window for t in changes)
        if fresh and occurrences>=policy.recurrence_count: patterns.append('recurrent');reasons.append('recurrent_openings')
        if fresh and evidence['change_points']>=policy.flap_changes:patterns.append('flapping');reasons.append('repeated_alternation')
        if patterns and attention != 'URGENT':attention='WARN'
        if subject == 'disk' and fresh:
            hours={}
            for ts,st,_,value in samples:
                if st!='unknown' and finite(value):hours.setdefault(int((ts-(now-policy.disk_window))//policy.hour),[]).append(value)
            med={h:statistics.median(v) for h,v in hours.items() if 0<=h<policy.disk_window/policy.hour and len(v)>=policy.disk_hour_samples}
            first=[v for h,v in med.items() if h<policy.disk_edge_hours]
            last=[v for h,v in med.items() if h>=policy.disk_window/policy.hour-policy.disk_edge_hours]
            pairs=[(med[h],med[h+1]) for h in med if h+1 in med]
            if len(med)>=policy.disk_hours and len(first)>=policy.disk_min_edge_hours and len(last)>=policy.disk_min_edge_hours and pairs:
                delta=statistics.median(last)-statistics.median(first)
                evidence['change_points_pct']=delta;evidence['valid_hours']=len(med)
                if delta>=policy.disk_increase and sum(b>a for a,b in pairs)/len(pairs)>=policy.growth_fraction:
                    patterns.append('rising');reasons.append('disk_rising')
            else:reasons.append('disk_trend_insufficient_evidence')
        results.append(Assessment(subject,condition,continuity,tuple(patterns),evidence,attention,tuple(reasons)))
    return tuple(results)


def read_history(path: str | Path, now: float, policy: Policy = Policy()) -> History:
    """Explicit read-only, bounded snapshot. Never calls Store or defaults to prod.

    SQLite mode=ro + query_only prohibit DB writes. Existing WAL shared-memory
    coordination remains SQLite's normal read-only behavior; do not use immutable
    on a live WAL database because that can silently miss committed data.
    """
    if not finite(now):raise ValueError('Invalid now')
    rows=[];transitions=[];incidents=[];issues=[];total=0;connection=None
    deadline=time.monotonic()+policy.query_budget
    try:
        connection=sqlite3.connect(Path(path).resolve().as_uri()+'?mode=ro',uri=True,timeout=policy.read_timeout)
        connection.execute('PRAGMA query_only=ON')
        connection.set_progress_handler(lambda: int(time.monotonic()>deadline),1000)
        connection.execute('BEGIN')
        for table,columns,limit,since in [
            ('observations','time,data',policy.max_observations,now-policy.observation_retention),
            ('incident_events','time,incident,state,detail',policy.max_transitions,now-policy.transition_window),
            ('incidents','id,opened,updated,state,detail',policy.max_incidents,None)]:
            col='data' if table=='observations' else 'detail'
            timecol='updated' if table=='incidents' else 'time'
            # CASE avoids transferring oversized JSON cells into Python.
            select=columns.replace(col,f'CASE WHEN length(CAST({col} AS BLOB)) <= ? THEN {col} ELSE NULL END')
            sql=f'SELECT {select} FROM {table}'
            params=[policy.max_json_bytes]
            if since is not None:sql+=f' WHERE {timecol}>=?';params.append(since)
            sql+=f' ORDER BY {timecol} DESC, rowid DESC LIMIT ?';params.append(limit+1)
            fetched=[]
            for index, raw in enumerate(connection.execute(sql,params)):
                if time.monotonic()>deadline:raise sqlite3.OperationalError('budget')
                if index>=limit:issues.append(table+'_truncated');break
                blob=raw[-1]
                if not isinstance(blob,str):issues.append('oversized_or_invalid_json');continue
                total+=len(blob.encode())
                if total>policy.max_total_bytes:issues.append('byte_limit');break
                fetched.append(raw)
            for raw in reversed(fetched):
                blob=raw[-1]
                try:
                    obj=json.loads(blob)
                    if table=='observations':
                        if not finite(raw[0]) or not isinstance(obj,list) or not all(valid_check(c) for c in obj):raise ValueError()
                        rows.append(Observation(raw[0],tuple(obj)))
                    else:
                        if not isinstance(obj,dict):raise ValueError()
                        if table=='incident_events':transitions.append(dict(time=raw[0],subject=raw[1],condition=raw[2],detail=obj))
                        else:incidents.append(dict(subject=raw[0],opened=raw[1],updated=raw[2],condition=raw[3],detail=obj))
                except (ValueError,TypeError):issues.append('invalid_json_or_sample')
            if total>policy.max_total_bytes:break
    except (sqlite3.Error,OSError,ValueError):issues.append('read_unavailable')
    finally:
        if connection is not None:connection.close()
    return History(tuple(rows),tuple(transitions),tuple(incidents),not issues,tuple(sorted(set(issues))))
