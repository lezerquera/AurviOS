"""Bounded adapter for same-cycle process and RAM observations."""
import json
import os
import re
from pathlib import Path
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))

from clock_identity import alignment, map_sample
from event_correlation import correlate, number

LIMIT = 512 * 1024
RELEVANT = {'ASSOCIATED_GROWTH', 'MULTIPLE_CANDIDATES', 'SYSTEM_DEGRADATION', 'ISOLATED_GROWTH'}


def unknown(reason, **coverage):
    return {'classification': 'INSUFFICIENT_EVIDENCE', 'reason': reason, 'coverage': coverage}


def evaluate(state, observation):
    tick = observation['tick']
    boot, mono, wall = (tick[key] for key in ('boot', 'mono', 'wall'))
    if state.get('version') != 1 or state.get('boot') != boot:
        state.clear()
        state.update(version=1, boot=boot, anchors=[], journal=[])
    anchors = state['anchors'][-7:]
    if anchors and tick['scan'] <= anchors[-1]['scan']:
        return unknown('duplicate_or_reversed_cycle')
    if anchors and not 240 <= mono - anchors[-1]['mono'] <= 540:
        anchors = []
    ram = observation['ram']
    if not ram or not 0 <= wall - ram['time'] <= 30:
        return unknown('missing_nearby_ram_sample')
    anchors = (anchors + [{**tick, 'ram': ram}])[-7:]
    state['anchors'] = anchors
    scan_coverage = observation['coverage']
    counts = dict(anchors=len(anchors), candidates=len(observation['candidates']),
                  unavailable=scan_coverage.get('unavailable', 0),
                  truncated=scan_coverage.get('truncated', True),
                  budget_exhausted=observation['budget_exhausted'],
                  omitted_identity=observation.get('omitted_identity', 0), omitted_clock=0)
    if not alignment(anchors, boot, mono):
        return unknown('clock_warmup_or_discontinuity', **counts)
    rows = [(a['ram']['time'], a['ram']['value']) for a in anchors]
    candidates, metadata = [], {}
    for candidate in observation['candidates']:
        mapped = [map_sample(t, anchors) for t in candidate['times']]
        if any(t is None for t in mapped):
            counts['omitted_clock'] += 1
            continue
        identity = candidate['subject']
        pid = identity['pid']
        candidates.append(dict(boot=identity['boot_id'], pid=pid, start_ticks=identity['start_ticks'],
                               start=mapped[0], end=mapped[-1], status=candidate['status'],
                               growth_mib=candidate['metrics']['pss']['growth_mib']))
        metadata[pid] = dict(subject=identity, start=mapped[0], end=mapped[-1],
                             samples=len(mapped), metrics=candidate['metrics'])
    complete = not any(counts[key] for key in
                       ('truncated', 'unavailable', 'omitted_clock', 'omitted_identity', 'budget_exhausted'))
    out = correlate(wall, boot, rows, candidates, complete, ram['total_mib'])
    evidence = out.get('evidence', {})
    for entry in evidence.get('processes', []):
        entry.update(metadata[entry['pid']])
    if evidence:
        evidence['system_window'] = [rows[-5][0], rows[-1][0]]
    return dict(classification=out['classification'], reason=out['reason'],
                coverage=counts, evidence=evidence)


def run(path, observation):
    state = {}
    if path.exists():
        with path.open('rb') as stream:
            data = stream.read(LIMIT + 1)
        if len(data) > LIMIT:
            return unknown('checkpoint_limit')
        state = json.loads(data)
    result = {**evaluate(state, observation), 'timestamp': observation['tick']['wall']}
    if result['reason'] != 'duplicate_or_reversed_cycle':
        journal = (state['journal'] + [result])[-32:]
        state['journal'] = journal
        raw = json.dumps(state, allow_nan=False, separators=(',', ':')).encode()
        while len(raw) > LIMIT and len(journal) > 1:
            journal.pop(0)
            raw = json.dumps(state, allow_nan=False, separators=(',', ':')).encode()
        if len(raw) > LIMIT:
            return unknown('checkpoint_limit')
        fd, name = tempfile.mkstemp(dir=path.parent, prefix='.correlation-')
        try:
            with os.fdopen(fd, 'wb') as stream:
                stream.write(raw)
            os.replace(name, path)
        finally:
            Path(name).unlink(missing_ok=True)
    return result


def enrich(check, previous, result):
    """Attach measurements without making them part of attention identity."""
    if check['status'] not in ('alert', 'unknown', 'ok'):
        return
    last = previous.get('correlation', {}).get('last_valid') if previous.get('status') in ('alert', 'unknown') else None
    if check['status'] != 'alert' and not last:
        return
    evidence = result.get('evidence', {})
    entries = evidence.get('processes', [])
    if check['id'] == 'processes:memory':
        subjects = {tuple(x['subject'][k] for k in ('boot_id', 'pid', 'start_ticks'))
                    for x in check.get('processes', {}).values()}
        entries = [x for x in entries if tuple(x['subject'][k] for k in ('boot_id', 'pid', 'start_ticks')) in subjects]
        unrelated = result['classification'] in RELEVANT and not any(
            x['status'] == 'sustained_growth' for x in entries)
        if unrelated or (result['classification'] == 'STABLE' and not entries):
            result = {**unknown('no_matching_incident_window', **result.get('coverage', {})),
                      'timestamp': result.get('timestamp')}
    if result['classification'] in RELEVANT and check['status'] == 'alert':
        last = {**result, 'evidence': {**evidence, 'processes': entries}}
    check['correlation'] = {
        'current': {key: result[key] for key in ('classification', 'reason', 'coverage', 'timestamp') if key in result},
        'last_valid': last}


def validate_reply(stdout, observation):
    """Accept only bounded evidence for the exact cycle sent to the worker."""
    if len(stdout.encode()) > LIMIT:
        raise ValueError('reply limit')
    reply = json.loads(stdout)
    tick = observation['tick']
    if (type(reply) is not dict or reply['boot'] != tick['boot']
            or not number(reply['scan']) or reply['scan'] != tick['scan']):
        raise ValueError('cycle identity')
    result = reply['result']
    code = result['classification']
    timestamp = result['timestamp']
    if (code not in RELEVANT | {'STABLE', 'INSUFFICIENT_EVIDENCE'}
            or not number(timestamp) or timestamp != tick['wall']
            or not re.fullmatch(r'[a-z][a-z0-9_]{0,79}', result['reason'])
            or not number(result['duration_ms']) or not 0 <= result['duration_ms'] <= 500):
        raise ValueError('result metadata')
    coverage = result['coverage']
    if type(coverage) is not dict:
        raise ValueError('coverage')
    bounds = {'anchors':7, 'candidates':16, 'omitted_clock':16, 'omitted_identity':16, 'unavailable':2048}
    if coverage or code != 'INSUFFICIENT_EVIDENCE':
        if (set(coverage) != {*bounds, 'truncated', 'budget_exhausted'}
                or any(type(coverage[k]) is not int or not 0 <= coverage[k] <= limit
                       for k, limit in bounds.items())
                or any(type(coverage[k]) is not bool for k in ('truncated', 'budget_exhausted'))
                or coverage['candidates'] != len(observation['candidates'])
                or coverage['omitted_clock'] > coverage['candidates']
                or coverage['omitted_identity'] != observation['omitted_identity']
                or any(coverage[k] for k in ('omitted_clock', 'omitted_identity', 'unavailable',
                                            'truncated', 'budget_exhausted'))
                and code != 'INSUFFICIENT_EVIDENCE'):
            raise ValueError('coverage bounds')
    evidence = result.get('evidence', {})
    if type(evidence) is not dict:
        raise ValueError('evidence type')
    if code == 'INSUFFICIENT_EVIDENCE':
        if evidence:
            raise ValueError('unexpected evidence')
        return result
    window = evidence['system_window']
    if (type(window) is not list or len(window) != 2 or not all(number(t) for t in window)
            or not 0 <= timestamp - window[1] <= 30 or not 960 <= window[1] - window[0] <= 2160
            or not number(evidence['memory_pct']) or not 0 <= evidence['memory_pct'] <= 100
            or not number(evidence['recent_delta_pct']) or abs(evidence['recent_delta_pct']) > 100
            or type(evidence['critical_occupancy']) is not bool
            or type(evidence['system_rising']) is not bool
            or evidence['scope'] != 'sampled_processes_only'):
        raise ValueError('system window')
    candidates = {entry['subject']['pid']:entry for entry in observation['candidates']}
    rows = evidence['processes']
    if type(rows) is not list or len(rows) > len(candidates):
        raise ValueError('process count')
    for row in rows:
        candidate = candidates.pop(row['pid'])
        times = candidate['times']
        if (type(row['pid']) is not int or row['subject'] != candidate['subject']
                or row['status'] != candidate['status'] or row['metrics'] != candidate['metrics']
                or row['growth_mib'] != candidate['metrics']['pss']['growth_mib']
                or type(row['samples']) is not int or row['samples'] != len(times)
                or type(row['rising']) is not bool
                or not number(row['system_delta_pct']) or abs(row['system_delta_pct']) > 100
                or any(not number(row[key]) or abs(row[key] - (timestamp + expected - tick['mono'])) > 8
                       for key, expected in (('start', times[0]), ('end', times[-1])))):
            raise ValueError('process identity or evidence')
    if candidates:
        raise ValueError('process results missing')
    return result


def main():
    raw = sys.stdin.buffer.read(LIMIT + 1)
    if len(raw) > LIMIT:
        raise ValueError('input limit')
    observation = json.loads(raw)
    tick = observation['tick']
    begin = time.monotonic()
    try:
        out = run(Path(sys.argv[1]), observation)
    except (OSError, ValueError, TypeError, KeyError, IndexError, AttributeError) as exc:
        out = unknown('adapter_' + type(exc).__name__.lower())
    out.update(timestamp=tick['wall'], duration_ms=round((time.monotonic() - begin) * 1000, 2))
    print(json.dumps({'boot':tick['boot'], 'scan':tick['scan'], 'result':out}, allow_nan=False))


if __name__ == '__main__':
    main()
