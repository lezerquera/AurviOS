"""Bounded evidence projection. No attention decisions, sampling or independent storage."""
import hashlib
import json
import math
import os
import re
import stat
from pathlib import Path

from capsule_resource_context import diagnostic_io_window

FAMILIES = ('pressure:io', 'disk', 'load', 'memory', 'processes:memory', 'health:pulse',
            'services:system', 'services:user', 'battery')
STATES = ('alert', 'ok', 'unknown')
PATTERNS = ('recurrent', 'flapping', 'rising')
CONTINUITY = ('recent', 'sustained', 'stable', 'recovering', 'insufficient')
LIMIT = 4
MAX_BYTES = 14000
MAX_AGE = 86400
FRESH = 900


def number(value):
    return type(value) in (int, float) and math.isfinite(value)


def _age(now, value, maximum=MAX_AGE):
    return number(value) and 0 <= now-value <= maximum


def _identity(row):
    key = row.get('id')
    episode, revision = row.get('episode_id'), row.get('episode_revision')
    if (key in FAMILIES and isinstance(episode,str) and isinstance(revision,str)
            and re.fullmatch(r'vigia:' + re.escape(key) + r':[0-9]{1,12}',episode)
            and re.fullmatch(r'vigia-transition:[0-9]{1,16}',revision)):
        return episode, revision
    return None, None


def temporal_projection(assessments, report, boot, now):
    """Reuse this periodic analysis. Copy closed-domain facts, never its attention policy."""
    by_subject = {entry.subject:entry for entry in assessments if entry.subject in FAMILIES}
    result = {}
    if not _age(now, report.get('checked_at'), FRESH):
        return result
    for row in report.get('checks', ()):
        key = row.get('id')
        observed = by_subject.get(key)
        episode, revision = _identity(row)
        if not observed or not episode or not _age(now, observed.evidence.get('last_observed'), FRESH):
            continue
        if observed.condition != row.get('status') or observed.continuity not in CONTINUITY:
            continue
        result[key] = dict(boot=boot, episode=episode, revision=revision, at=observed.evidence['last_observed'],
                           condition=observed.condition, continuity=observed.continuity,
                           patterns=[value for value in PATTERNS if value in observed.patterns])
    return result


def read_temporal(path):
    # Existing atomic shadow file, never journal/SQLite, no wait on the fast path.
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd,'rb') as source:
            info = os.fstat(source.fileno())
            if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_size > 524288:
                return {}
            raw = source.read(524289)
        if len(raw)>524288:
            return {}
        state = json.loads(raw)
        value = state.get('diagnostic_projection')
        return value if state.get('enabled') is True and isinstance(value,dict) else {}
    except (OSError, ValueError, AttributeError):
        return {}


def _metric(row, *, fast=False):
    key, condition = row['id'], row['status']
    if condition=='unknown':
        return {'family':'unknown'}
    if key=='pressure:io':
        sensed = row.get('senses_resources') or {}
        width, detail = diagnostic_io_window(sensed, row.get('io_detail') or {})
        signal = sensed.get('signals',{}).get('io',{})
        ratio = signal.get('interval_pct')
        if width is None or not number(ratio) or not 0<=ratio<=100:
            return {'family':'unknown'}
        # Keep aggregate evidence only. Never persist process/device names.
        marker = f'{sensed["boot"]}:{sensed["epoch"]}:{sensed["observed_boottime"]}'
        sample = hashlib.sha256(marker.encode()).hexdigest()[:16]
        return {'family':'io', 'pct':round(ratio,2), 'seconds':round(width,1),
                'detail':bool(detail), 'sample':sample,
                'basis':'some' if signal.get('basis')=='io_some_and_device_queue' else 'full'}
    if key=='health:pulse':
        health = row.get('functional_health') or {}
        active = health.get('active') or {}
        if not health.get('coverage_reason'):
            return {'family':'unknown'}
        state = health['coverage_reason']
        known = ('response_gap','responsive_again','suspended','producer_changed','sequence_or_observer_lost','ok')
        return {'family':'pulse','coverage':state if state in known else 'partial',
                'continuous':active.get('continuous') is True}
    if key in ('memory','processes:memory'):
        correlation = row.get('correlation') or {}
        current = correlation.get('current') or {}
        valid = correlation.get('last_valid') or {}
        categories = ('ASSOCIATED_GROWTH','ISOLATED_GROWTH','MULTIPLE_CANDIDATES','STABLE',
                      'SYSTEM_DEGRADATION','INSUFFICIENT_EVIDENCE')
        code = current.get('classification')
        trend = (row.get('early_trend') or {}).get('rising') is True or bool(row.get('process_aggravated'))
        record = {'family':'memory','trend':trend}
        if not fast and code in categories and number(current.get('timestamp')):
            record.update(correlation=code, correlation_at=current['timestamp'],
                          aligned=(current.get('timestamp')==valid.get('timestamp') and
                                   code==valid.get('classification')))
        return record
    raw = row.get('value')
    return {'family':'value', 'value':round(raw,2)} if number(raw) and 0 <= raw <= 1000000 else {'family':'status'}


def _retained_point(item, now):
    if not isinstance(item,dict) or not _age(now,item.get('at')) or item.get('state') not in STATES:
        return None
    families = ('unknown','io','pulse','memory','value','status')
    if item.get('family') not in families:
        return None
    copy = {field:item[field] for field in ('at','state','family')}
    revision = item.get('revision')
    copy['revision'] = revision if isinstance(revision,str) and re.fullmatch(r'vigia-transition:[0-9]{1,16}',revision) else None
    for field in ('pct','seconds','correlation_at','value'):
        if number(item.get(field)):
            copy[field] = item[field]
    for field in ('detail','trend','continuous','aligned'):
        if type(item.get(field)) is bool:
            copy[field] = item[field]
    sample = item.get('sample')
    if isinstance(sample,str) and re.fullmatch(r'[0-9a-f]{16}',sample):
        copy['sample'] = sample
    vocab = {
        'basis':('some','full'),
        'coverage':('response_gap','responsive_again','suspended','producer_changed','sequence_or_observer_lost','ok','partial'),
        'correlation':('ASSOCIATED_GROWTH','ISOLATED_GROWTH','MULTIPLE_CANDIDATES','STABLE',
                       'SYSTEM_DEGRADATION','INSUFFICIENT_EVIDENCE'),
    }
    for field, values in vocab.items():
        if item.get(field) in values:
            copy[field] = item[field]
    producer = item.get('producer')
    if isinstance(producer, str) and re.fullmatch(r'[0-9a-f]{16}', producer):
        copy['producer'] = producer
    episode = item.get('episode')
    if isinstance(episode, str) and re.fullmatch(r'vigia:pressure:io:[0-9]{1,12}', episode):
        copy['episode'] = episode
    if item.get('reason') in ('confirmed_low', 'device_queue_risk', 'comparable_high',
                             'covered_attention', 'single_high', 'unknown', 'device_stall', 'severe_pressure', 'covered_meaningful_attention', 'working_progress', 'pressure_without_impact', 'pending_consequence'):
        copy['reason'] = item['reason']
    if item.get('recurrent') is True:
        copy['recurrent'] = True
    return copy


def diagnosis_projection(report, row, boot, now):
    """Same bounded data for the local HUD and the provider-facing read tool."""
    if not _age(now, report.get('checked_at'), FRESH):
        return None
    subject = row.get('id')
    if subject not in FAMILIES:
        return None
    episode, revision = _identity(row)
    if not episode and (row.get('episode_id') is not None or row.get('episode_revision') is not None):
        return None
    investigations = report.get('investigations')
    record = investigations.get(subject) if isinstance(investigations, dict) else None
    if (not isinstance(record, dict) or record.get('boot') != boot
            or (record.get('episode'), record.get('revision')) != (episode, revision)):
        return None
    raw = record.get('samples')
    series = []
    comparable_low = False
    last_high = None
    for item in raw[-LIMIT:] if isinstance(raw, list) else []:
        point = _retained_point(item, now)
        if not point or point['at'] > report['checked_at']:
            continue
        if point['family'] == 'io' and (not number(point.get('pct')) or not 0 <= point['pct'] <= 100
                                       or not number(point.get('seconds')) or not 20 <= point['seconds'] <= 55):
            continue
        if point['state'] == 'alert' and point['family'] == 'io':
            last_high = point.get('producer')
            comparable_low = False
        elif point['state'] == 'ok' and point['family'] == 'io':
            comparable_low = bool(last_high and point.get('producer') == last_high)
        point.pop('producer', None)
        point.pop('sample', None)
        point['origin'] = {'io':'senses_psi', 'pulse':'functional_health'}.get(point['family'], 'vigia')
        series.append(point)
    latest = series[-1] if series else {}
    state = row.get('status') if row.get('status') in STATES else 'unknown'
    recovered = state == 'ok' and row.get('episode_stage') == 'closed'
    if subject == 'pressure:io':
        recovered = state == 'ok' and latest.get('reason') == 'confirmed_low' and (
            recovered or comparable_low)
    temporal = record.get('temporal')
    qualified = (isinstance(temporal, dict) and episode and temporal.get('boot') == boot and
                 (temporal.get('episode'),temporal.get('revision')) == (episode,revision) and
                 temporal.get('condition') == state and _age(now, temporal.get('at'), FRESH) and
                 temporal.get('continuity') in CONTINUITY)
    pattern = ({'observed_at': temporal['at'], 'continuity': temporal['continuity'],
                'patterns': [p for p in PATTERNS if p in temporal.get('patterns', [])]}
               if qualified else None)
    return dict(subject=subject, boot_matches=True, episode=episode, revision=revision, state=state,
                observed_at=report['checked_at'], samples=series,
                coverage=('unknown' if state == 'unknown' or latest.get('family') in (None, 'unknown')
                          else 'observed_window'),
                recovery='confirmed' if recovered else 'unconfirmed',
                impact='task_wait_observed' if subject == 'pressure:io' and state == 'alert'
                       and latest.get('family') == 'io' and latest.get('state') == 'alert' else 'unknown',
                functional_impact='unknown', causal_attribution='undetermined',
                recurrent=state == 'alert' and (latest.get('recurrent') is True or
                    bool(pattern and 'recurrent' in pattern['patterns'])),
                temporal=pattern)


def build(checks, previous, now, boot, temporal, *, fast=False):
    """Keep only fixed subjects and newest samples inside Vigía's existing report."""
    if not isinstance(boot,str) or not re.fullmatch(r'[0-9a-f-]{36}',boot):
        return {}
    latest = {}
    for row in checks:
        key = row.get('id')
        if key not in FAMILIES or row.get('status') not in STATES:
            continue
        old = previous.get(key) if isinstance(previous,dict) else None
        old = old if isinstance(old,dict) and old.get('boot')==boot else {}
        episode, revision = _identity(row)
        prior_episodes = [{'id':item['id'],'at':item['at']} for item in old.get('episodes',[])[-LIMIT:]
                          if isinstance(item,dict) and isinstance(item.get('id'),str) and
                          re.fullmatch(r'vigia:' + re.escape(key) + r':[0-9]{1,12}',item['id']) and
                          _age(now,item.get('at'))]
        samples = [point for raw in old.get('samples',[])[-LIMIT:]
                   if (point := _retained_point(raw,now)) is not None]
        if not (episode or prior_episodes or (key == 'pressure:io' and any(
                item['state'] == 'alert' for item in samples)) or row['status']=='alert' or
                (row.get('early_trend') or {}).get('rising') is True or row.get('processes')):
            continue
        # A new episode never imports samples from its predecessor.
        if old.get('episode')!=episode and key != 'pressure:io':
            samples=[]
        if not fast or key in ('pressure:io','memory'):
            if episode and row['status']=='alert' and all(item['id']!=episode for item in prior_episodes):
                prior_episodes.append({'id':episode,'at':now})
            point = {'at':now,'state':row['status'],'revision':revision, **_metric(row,fast=fast)}
            if key == 'pressure:io':
                sensed = row.get('senses_resources') or {}
                epoch = sensed.get('epoch')
                if sensed.get('boot') == boot and isinstance(epoch, str) and epoch:
                    point['producer'] = hashlib.sha256(epoch.encode()).hexdigest()[:16]
                point['episode'] = episode if row.get('episode_stage') != 'closed' else old.get('episode')
                point['reason'] = row.get('attention_reason')
                if row['status'] == 'alert' and point['family'] == 'io':
                    # Only group a recurrence when a comparable low separates two high windows.
                    previous_high = False
                    for past in samples:
                        if not _age(now, past.get('at'), FRESH):
                            continue
                        if (not point.get('producer') or past.get('producer') != point['producer']
                                or past.get('basis') != point.get('basis')):
                            continue
                        if past['state'] == 'ok' and previous_high:
                            point['recurrent'] = True
                        elif past['state'] == 'alert':
                            previous_high = True
                            point.pop('recurrent', None)
            if (not samples or not point.get('sample') or point.get('sample')!=samples[-1].get('sample')):
                samples.append(point)
        analysis = old.get('temporal') if fast else temporal.get(key)
        valid = (isinstance(analysis,dict) and episode and analysis.get('boot')==boot and
                 (analysis.get('episode'),analysis.get('revision'))==(episode,revision) and
                 _age(now,analysis.get('at'),FRESH) and analysis.get('condition')==row['status'] and
                 analysis.get('continuity') in CONTINUITY)
        latest[key] = dict(boot=boot, episode=episode, revision=revision,
                           samples=samples[-LIMIT:], episodes=prior_episodes[-LIMIT:])
        if valid:
            latest[key]['temporal']={k:analysis[k] for k in ('boot','episode','revision','at','condition','continuity')}
            latest[key]['temporal']['patterns']=[p for p in PATTERNS if p in analysis.get('patterns',[])]
    return latest if len(json.dumps(latest,ensure_ascii=False).encode())<=MAX_BYTES else {}


def boot_identity():
    return Path('/proc/sys/kernel/random/boot_id').read_text().strip()
