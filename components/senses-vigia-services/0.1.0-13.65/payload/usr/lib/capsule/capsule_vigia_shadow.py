"""Isolated optional shadow sink. Never imports production execution components."""
from dataclasses import asdict
import json
import os
from pathlib import Path
import tempfile
import time
from capsule_vigia_temporal import Policy, analyze, read_history

DIRECTORY = Path.home()/'.local/state/capsule/vigia-temporal'
MAX_BYTES = 2 * 1024 * 1024
MAX_ENTRIES = 2000
MAX_AGE = 7 * 86400
SUMMARY_INTERVAL = 6 * 3600
CONTEXT_BYTES = 512 * 1024


def atomic_write(path, text):
    fd, tmp = tempfile.mkstemp(prefix='.'+path.name+'-', dir=path.parent)
    try:
        with os.fdopen(fd, 'w') as f:
            f.write(text);f.flush();os.fsync(f.fileno())
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)


def load_context(path):
    with path.open('r') as f:
        text=f.read(CONTEXT_BYTES+1)
    if len(text.encode())>CONTEXT_BYTES:raise ValueError('context_limit')
    c=json.loads(text)
    if not isinstance(c,dict) or type(c.get('enabled')) is not bool:raise ValueError('context_schema')
    if not isinstance(c.get('assessments',{}),dict):raise ValueError('context_schema')
    if type(c.get('last_summary',0)) not in (int,float):raise ValueError('context_schema')
    return c


def journal_entries(path, now):
    result=[];damaged=False
    if not path.exists():return result,damaged
    with path.open('rb') as f:
        # If oversized, recover the bounded tail; first partial line is discarded.
        size=os.fstat(f.fileno()).st_size
        if size>MAX_BYTES:
            f.seek(size-MAX_BYTES);f.readline();damaged=True
        for line in f:
            try:
                item=json.loads(line)
                if not isinstance(item,dict) or type(item.get('timestamp')) not in (float,int):raise ValueError()
                if now-MAX_AGE<=item['timestamp']<=now:result.append(item)
            except (ValueError,TypeError):damaged=True
    return result[-MAX_ENTRIES:],damaged


def persist_journal(path, entries, now):
    encoded=[];size=0
    for item in reversed(entries):
        if not now-MAX_AGE<=item['timestamp']<=now:continue
        line=json.dumps(item,ensure_ascii=False,separators=(',',':'))+'\n'
        length=len(line.encode())
        if length>MAX_BYTES:continue
        if len(encoded)>=MAX_ENTRIES or size+length>MAX_BYTES:break
        encoded.append(line);size+=length
    atomic_write(path,''.join(reversed(encoded)))


def comparable(legacy, subject):
    key,_,unit=subject.partition('/')
    check=next((c for c in legacy.get('checks',[]) if c.get('id')==key),None)
    if check is None:return None
    status=check.get('status','unknown');severity=check.get('severity','unknown')
    if unit and status!='unknown':
        status='alert' if unit in check.get('units',[]) else 'ok'
        if status=='ok':severity='ok'
    return {'status':status,'severity':severity}


def run_shadow(db_path, legacy, directory=DIRECTORY, now=None, *, publish_diagnostics=False):
    """Fail-open boundary. No default production DB, no stdout or notifications.

    Missing context disables the hook without I/O writes. Corrupt context is
    reconstructed disabled: an unreadable switch is never assumed authorization.
    Concurrent calls are excluded with flock on the existing directory inode.
    """
    directory=Path(directory);context_path=directory/'context.json';journal=directory/'journal.jsonl'
    if not context_path.exists():return
    stamp=time.time() if now is None else now
    fd=None
    try:
        import fcntl
        fd=os.open(directory,os.O_RDONLY|os.O_DIRECTORY)
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        try:c=load_context(context_path)
        except (ValueError,OSError):
            entries,_=journal_entries(journal,stamp)
            entries.append({'timestamp':stamp,'kind':'shadow_error','code':'invalid_context_disabled'})
            persist_journal(journal,entries,stamp)
            atomic_write(context_path,json.dumps({'enabled':False,'assessments':{},'last_summary':0}))
            return
        if not c['enabled']:return
        entries,damaged=journal_entries(journal,stamp)
        policy=Policy();begin=time.monotonic()
        try:
            history=read_history(db_path,stamp,policy)
            assessments=analyze(stamp,history,policy)
            duration=round((time.monotonic()-begin)*1000,3)
            signatures={};changes=[]
            for assessment in assessments:
                row=asdict(assessment)
                signature=json.dumps({k:row[k] for k in ('condition','continuity','patterns','candidate_attention','reason_codes')},sort_keys=True)
                signatures[row['subject']]=signature
                if signature!=c.get('assessments',{}).get(row['subject']) or c.get('policy_version')!=policy.version:
                    changes.append(dict(timestamp=stamp,kind='assessment',policy_version=policy.version,
                        **row,legacy=comparable(legacy,row['subject']),analysis_duration_ms=duration,
                        history_truncated=any('truncated' in x or x=='byte_limit' for x in history.issues),
                        insufficient_evidence=row['continuity']=='insufficient' or 'insufficient_evidence' in row['reason_codes']))
            for subject in c.get('assessments',{}).keys()-signatures.keys():
                changes.append(dict(timestamp=stamp,kind='subject_unobserved',subject=subject,policy_version=policy.version))
            if stamp-c.get('last_summary',0)>=SUMMARY_INTERVAL or stamp<c.get('last_summary',0):
                changes.append(dict(timestamp=stamp,kind='summary',policy_version=policy.version,
                    analysis_duration_ms=duration,assessments=len(assessments),history_complete=history.complete,
                    history_issues=list(history.issues),history_truncated=any('truncated' in x or x=='byte_limit' for x in history.issues)))
                c['last_summary']=stamp
            if damaged:changes.append(dict(timestamp=stamp,kind='shadow_error',code='journal_recovered'))
            entries.extend(changes)
            c.update(assessments=signatures,policy_version=policy.version,last_run=stamp,analysis_duration_ms=duration)
            if publish_diagnostics:
                from capsule_vigia_context import boot_identity, temporal_projection
                c['diagnostic_projection'] = temporal_projection(assessments, legacy, boot_identity(), stamp)
            c.pop('last_error',None)
        except Exception as exc:
            if publish_diagnostics:
                c.pop('diagnostic_projection',None)
            code=type(exc).__name__  # Do not copy paths, raw data or exception text.
            if c.get('last_error')!=code:
                entries.append(dict(timestamp=stamp,kind='shadow_error',code=code))
            c['last_error']=code
        persist_journal(journal,entries,stamp)
        text=json.dumps(c,ensure_ascii=False,separators=(',',':'))
        if len(text.encode())>CONTEXT_BYTES:raise ValueError('context_limit')
        atomic_write(context_path,text)
    except Exception:
        pass  # Even failure of the shadow error sink cannot escape to legacy.
    finally:
        if fd is not None:os.close(fd)
