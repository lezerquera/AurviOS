#!/usr/bin/env python3
"""Read-only bridge: process tracks -> candidate evidence, not Attention decisions."""
from aurvios_messages import _ as _aurvi_tr
import argparse,json,math,os,time
from pathlib import Path
from process_lab import assess, MAX_GAP

MAX_BYTES=1024*1024

def report(state, boot, now, uid, identity_check):
    if state.get('version')!=1 or state.get('boot')!=boot:
        return {'status':'unknown','reason':'state_or_boot_mismatch','candidates':[]}
    tracks=state.get('tracks',{})
    if not isinstance(tracks,dict) or len(tracks)>16: raise ValueError('track limit')
    out=[]; skipped=0; identity_unavailable=0
    for key,track in tracks.items():
        try:
            rows=track['rows']
            if not isinstance(rows,list) or not 5<=len(rows)<=7: skipped+=1; continue
            pid=rows[-1]['pid']; start=rows[-1]['start_ticks']; stamp=rows[-1]['t']
            if type(pid)!=int or pid<=0 or type(start)!=int or start<0 or key!=f'{pid}:{start}': raise ValueError('identity')
            if any(r['boot_id']!=boot or r['pid']!=pid or r['start_ticks']!=start or any(type(r[k]) not in (int,float) or not math.isfinite(r[k]) or r[k]<0 for k in ('t','pss','private')) for r in rows): raise ValueError('samples')
            if not 0<=now-stamp<=MAX_GAP: skipped+=1; continue
            if not identity_check(pid,start,uid):
                identity_unavailable+=1; skipped+=1; continue
            result=assess(rows)
            if result['status']=='insufficient': skipped+=1; continue
            out.append({'schema':'capsule.process-evidence.v1','subject':{'kind':'process','scope':'user','uid':uid,'boot_id':boot,'pid':pid,'start_ticks':start},'observed_boottime':stamp,'age_seconds':round(now-stamp,2),'samples':len(rows),'max_gap_seconds':round(max(b['t']-a['t'] for a,b in zip(rows,rows[1:])),2),'assessment':result,'proposal':'investigate_memory_growth' if result['status']=='sustained_growth' else None,'delivery':'shadow_only','execution_allowed':False})
        except (KeyError,TypeError,ValueError,IndexError,OverflowError): skipped+=1
    return {'status':'ok','mode':'shadow_only','evaluated':len(out),'skipped':skipped,'identity_unavailable':identity_unavailable,'candidates':out}

def live_identity(pid,start,uid):
    try:
        p=Path('/proc')/str(pid)
        if p.stat().st_uid!=uid:return False
        s=(p/'stat').read_text(); fields=s[s.rindex(')')+2:].split()
        return fields[0] not in ('Z','X') and int(fields[19])==start
    except (OSError,ValueError,IndexError):return False

def main():
    p=argparse.ArgumentParser(); p.add_argument('--state',type=Path,required=True); a=p.parse_args()
    try:
        with a.state.open('rb') as f: raw=f.read(MAX_BYTES+1)
        if len(raw)>MAX_BYTES: raise ValueError('state limit')
        result=report(json.loads(raw),Path('/proc/sys/kernel/random/boot_id').read_text().strip(),time.clock_gettime(time.CLOCK_BOOTTIME),os.getuid(),live_identity)
        print(json.dumps(result,ensure_ascii=False,allow_nan=False)); return 0
    except (OSError,ValueError,TypeError,AttributeError) as e:
        print(json.dumps({'status':'unknown','reason':type(e).__name__,'candidates':[]}));return 1



# Operational adapter. Only the existing Vigía check owns incident state.
CHECK_ID = 'processes:memory'


def availability(pid, start, uid, boot):
    """A disappearance or PID reuse is distinct from denied inspection."""
    try:
        if Path('/proc/sys/kernel/random/boot_id').read_text().strip() != boot:
            return 'ended'
        proc = Path('/proc') / str(pid)
        if proc.stat().st_uid != uid:
            return 'unknown'
        stat = (proc / 'stat').read_text()
        fields = stat[stat.rindex(')') + 2:].split()
        return 'present' if fields[0] not in ('Z', 'X') and int(fields[19]) == start else 'ended'
    except (FileNotFoundError, ProcessLookupError):
        return 'ended'
    except (OSError, ValueError, IndexError):
        return 'unknown'


def observe(previous, result, evidence, tracks, identify, wall):
    from process_lab import memory_detail

    members = dict(previous.get('processes', {}))
    rows = {(r['pid'], r.get('start_ticks')): r for r in result.get('results', [])}
    renewed = False
    aggravated_members = []
    closed = {}
    for candidate in evidence['candidates']:
        subject = candidate['subject']
        pid, start = subject['pid'], subject['start_ticks']
        row = rows.get((pid, start))
        if not row or row['status'] != candidate['assessment']['status']:
            continue  # An older window from an unselected track cannot change the episode.
        key = f"{subject['boot_id']}:{pid}:{start}"
        old = members.get(key)
        track = tracks[f'{pid}:{start}']['rows']
        stamp = track[-1]['t']
        if old and stamp <= old['last_measurement']:
            continue
        metrics = candidate['assessment']['evidence']
        if row['status'] == 'sustained_growth':
            if old is None and len(members) >= 16:
                continue
            delta = {k: metrics[k]['growth_mib'] for k in ('pss', 'private')}
            baseline = old['revision_growth'] if old else delta
            # Significant escalation requires another 64 MiB AND 50% in both
            # window deltas compared with the last attention-producing evidence.
            aggravated = old is not None and all(
                delta[k] - baseline[k] >= max(64, baseline[k] * .5) for k in delta)
            renewed |= old is None or aggravated
            if aggravated:
                aggravated_members.append(key)
            members[key] = dict(subject=subject, name=row['name'][:80],
                                start_at=wall - (track[-1]['t'] - track[0]['t']),
                                end_at=wall, samples=len(track), metrics=metrics,
                                last_measurement=stamp, stable=0, coverage='measured',
                                memory_detail=memory_detail(track[-1]),
                                desktop_id=track[-1].get('desktop_id'),
                                revision_growth=delta if aggravated else baseline)
        elif old:
            flat = all(m['growth_mib'] <= 0 and m['rate_mib_min'] <= 0 for m in metrics.values())
            continuous = 240 <= stamp - old['last_measurement'] <= MAX_GAP
            stable = (old['stable'] if continuous else 0) + 1 if flat else 0
            if stable >= 2:
                closed[key] = 'recovered'
                members.pop(key)
            else:
                members[key] = {**old, 'last_measurement': stamp, 'stable': stable,
                                'coverage': 'monitoring', 'memory_detail': memory_detail(track[-1]),
                                'desktop_id': track[-1].get('desktop_id')}

    for key, member in list(members.items()):
        subject = member['subject']
        presence = identify(subject)
        if presence == 'ended':
            closed[key] = 'ended'
            members.pop(key)
        elif presence != 'present' or (subject['pid'], subject['start_ticks']) not in rows or (
                rows[(subject['pid'], subject['start_ticks'])]['status'] not in
                ('sustained_growth', 'no_sustained_growth')):
            members[key] = {**member, 'coverage': 'unknown', 'stable': 0}

    if members:
        status, message = 'alert', _aurvi_tr('Crecimiento sostenido de memoria observado en procesos de la sesión')
    elif closed:
        status = 'ok'
        message = (_aurvi_tr('El seguimiento terminó: al menos una ejecución salió')
                   if 'ended' in closed.values() else 'El crecimiento de memoria dejó de sostenerse')
    else:
        status, message = 'unknown', _aurvi_tr('Sin incidencias de memoria confirmadas en la muestra')
        if evidence['status'] == 'ok' and evidence['evaluated']:
            status = 'ok'
    return dict(id=CHECK_ID, status=status, severity='warning' if members else status,
                message=message, processes=members, process_renewed=renewed,
                process_closed=closed, process_aggravated=aggravated_members, coverage_only=True)


def observe_cycle(directory, previous, wall, correlation=None):
    import fcntl

    try:
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd = os.open(directory / 'cycle.lock', os.O_CREAT | os.O_WRONLY, 0o600)
        with os.fdopen(fd, 'w') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return _observe_cycle(directory, previous, wall, correlation)
    except OSError as exc:
        print('Vigía process checkpoint unavailable: ' + type(exc).__name__)
        return {**previous, 'process_renewed': False, 'process_closed': {}, 'process_aggravated': [],
                'processes': {key: {**member, 'coverage': 'unknown', 'stable': 0}
                              for key, member in previous.get('processes', {}).items()}} if previous else {
            'id': CHECK_ID, 'status': 'unknown', 'severity': 'unknown', 'coverage_only': True,
            'message': 'Cobertura de procesos desconocida'}


def _observe_cycle(directory, previous, wall, correlation=None):
    import subprocess
    import sys
    import tempfile

    def read(path):
        with path.open('rb') as stream:
            raw = stream.read(MAX_BYTES + 1)
        if len(raw) > MAX_BYTES:
            raise ValueError('state limit')
        return json.loads(raw)

    def identify(subject):
        return availability(subject['pid'], subject['start_ticks'], subject['uid'], subject['boot_id'])

    empty = {'status': 'unknown', 'evaluated': 0, 'candidates': []}
    try:
        scan = directory / 'scan.json'
        if scan.exists():
            checkpoint = read(scan)
            if (checkpoint.get('version') != 1 or not isinstance(checkpoint.get('tracks'), dict)
                    or len(checkpoint['tracks']) > 16):
                raise ValueError('checkpoint format')
        script = Path(__file__).with_name('process_scan.py')
        child = subprocess.run([sys.executable, '-B', str(script), '--state', str(scan)],
                               capture_output=True, text=True, timeout=4, check=True)
        result = json.loads(child.stdout)
        if result['status'] == 'too_soon':
            return {**previous, 'process_renewed': False, 'process_closed': {}, 'process_aggravated': []} if previous else observe({}, {}, empty, {}, identify, wall)
        if result['status'] == 'ok':
            checkpoint = read(scan)
            boot = Path('/proc/sys/kernel/random/boot_id').read_text().strip()
            stamp = time.time()
            mono = time.clock_gettime(time.CLOCK_BOOTTIME)
            evidence = report(checkpoint, boot, mono, os.getuid(), live_identity)
            # Event Correlation reads only the latest coverage and clock anchor.
            # Preserve its schema without running the old policy or writing decisions.
            anchor = {'version': 1, 'boot': boot, 'journal': [
                {'timestamp': stamp, 'coverage': result['coverage']}]}
            fd, name = tempfile.mkstemp(dir=directory, prefix='.process-anchor-')
            try:
                with os.fdopen(fd, 'w') as stream:
                    json.dump(anchor, stream, allow_nan=False)
                os.replace(name, directory / 'shadow.json')
            finally:
                Path(name).unlink(missing_ok=True)
            observation = observe(previous, result, evidence, checkpoint['tracks'], identify, stamp)
            if correlation is not None and evidence['status'] == 'ok':
                try:
                    correlation.update(correlation_input(checkpoint, result, evidence, boot))
                except Exception as exc:
                    print('Vigía correlation preparation unavailable: ' + type(exc).__name__, file=sys.stderr)
            print(json.dumps({'process_memory_cycle': {k: result[k] for k in
                              ('reads', 'tracked', 'duration_ms', 'budget_exhausted')}}))
            return observation
    except (OSError, ValueError, TypeError, AttributeError, KeyError, subprocess.SubprocessError) as exc:
        print('Vigía process coverage unavailable: ' + type(exc).__name__, file=sys.stderr)
    return observe(previous, {}, empty, {}, identify, wall)


def correlation_input(checkpoint, result, evidence, boot):
    from clock_identity import anchor as clock_anchor
    tick = {**clock_anchor(boot), 'scan': checkpoint['last']}
    return dict(tick=tick, coverage=result['coverage'],
                       budget_exhausted=result['budget_exhausted'],
                       omitted_identity=evidence['identity_unavailable'], candidates=[
        dict(subject=c['subject'], status=c['assessment']['status'],
             metrics=c['assessment']['evidence'],
             times=[r['t'] for r in checkpoint['tracks'][
                 f"{c['subject']['pid']}:{c['subject']['start_ticks']}"]['rows']])
        for c in evidence['candidates']])


if __name__ == '__main__':
    raise SystemExit(main())
