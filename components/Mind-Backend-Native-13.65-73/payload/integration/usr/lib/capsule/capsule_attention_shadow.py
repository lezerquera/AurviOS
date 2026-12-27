"""Attention observation only. No delivery, Actions, runtime imports or producers.
Only state.json under the caller's shadow directory is written. Missing state
disables execution. A corrupt state is rebuilt disabled, never auto-authorized.
"""
from dataclasses import asdict
import fcntl
import json
import math
import os
from pathlib import Path
import tempfile
import time

from capsule_vigia_temporal import Policy, analyze, read_history
from capsule_subjects import from_temporal, relation, Relation
from capsule_evidence_quality import Evidence, CLAIMS, evaluate as quality
from capsule_attention_context import snapshot
from capsule_attention_senses import read_context, unavailable, signature_context, VERSION as CONTEXT_VERSION
from capsule_attention_ledger import Ledger
from capsule_attention_policy import PolicyInput, evaluate, subject_key, VERSION as POLICY_VERSION

DIRECTORY=Path.home()/".local/state/capsule/attention-shadow"
MAX_BYTES=2*1024*1024
MAX_RECORDS=2000
MAX_SUBJECTS=64
RETENTION=7*86400
MAX_RECORD_BYTES=32768

def initial_state(host_scope, enabled=False, source_database=None):
    if not isinstance(host_scope,str) or not host_scope or len(host_scope)>128:
        raise ValueError("invalid host scope")
    return {"version":1,"enabled":enabled,"host_scope":host_scope,"policy_states":{},
            "signatures":{},"journal":[],"last_run":None,"delivery_evidence":"UNKNOWN",
            "source_database":str(Path(source_database).resolve()) if source_database is not None else None}

def _json(value):
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(",",":"),allow_nan=False)

def _valid_time(t):
    return type(t) in (int,float) and math.isfinite(t) and t>=0

def load_state(path):
    with path.open("rb") as f:raw=f.read(MAX_BYTES+1)
    if len(raw)>MAX_BYTES:raise ValueError("state limit")
    s=json.loads(raw)
    if s.get("version")!=1 or type(s.get("enabled")) is not bool:
        raise ValueError("state version/enable")
    initial_state(s.get("host_scope"))
    if s.get("delivery_evidence")!="UNKNOWN":raise ValueError("unproven delivery")
    if not isinstance(s.get("policy_states"),dict) or len(s["policy_states"])>MAX_SUBJECTS:
        raise ValueError("subject limit")
    if not isinstance(s.get("signatures"),dict) or len(s["signatures"])>MAX_SUBJECTS:
        raise ValueError("signature limit")
    if not isinstance(s.get("journal"),list) or len(s["journal"])>MAX_RECORDS:
        raise ValueError("journal limit")
    if s.get("last_run") is not None and not _valid_time(s["last_run"]):
        raise ValueError("invalid state timestamp")
    for row in s["journal"]:
        if not isinstance(row,dict) or not _valid_time(row.get("timestamp")):raise ValueError("invalid journal")
    for value in s["policy_states"].values():
        if not isinstance(value,dict) or len(_json(value).encode())>16384:
            raise ValueError("invalid policy state")
        # This observer has no presentation-receipt provider.
        if value.get("problem_presented") or value.get("max_attention_communicated")!="OBSERVE":
            raise ValueError("unproven receipt in state")
    return s

def save_state(path, s, now):
    """Commit policy state and its observation journal in one atomic checkpoint."""
    rows=[r for r in s["journal"] if now-RETENTION<=r["timestamp"]<=now][-MAX_RECORDS:]
    rows=[r for r in rows if len(_json(r).encode())<=MAX_RECORD_BYTES]
    base={**s,"journal":[]}
    overhead=len(_json(base).encode())
    if overhead>MAX_BYTES:raise ValueError("policy state capacity")
    kept=[];size=overhead
    for r in reversed(rows):
        n=len(_json(r).encode())+1
        if size+n>MAX_BYTES:break
        kept.append(r);size+=n
    s={**s,"journal":list(reversed(kept))}
    text=_json(s)
    if len(text.encode())>MAX_BYTES:raise ValueError("state capacity")
    fd,name=tempfile.mkstemp(prefix=".state-",dir=path.parent)
    try:
        with os.fdopen(fd,"w",encoding="utf-8") as f:
            f.write(text);f.flush();os.fsync(f.fileno())
        os.replace(name,path)
        dfd=os.open(path.parent,os.O_RDONLY|os.O_DIRECTORY)
        try:os.fsync(dfd)
        finally:os.close(dfd)
    finally:
        if os.path.exists(name):os.unlink(name)

def context_for(now, config_path):
    try:
        with Path(config_path).open("rb") as f:raw=f.read(1024*1024+1)
        if len(raw)>1024*1024:raise ValueError("config limit")
        config=json.loads(raw)
        # Exactly the existing legacy default/validation. No provider data copied.
        hours=config.get("vigia_quiet_hours",[23,7])
        if not isinstance(hours,list) or len(hours)!=2 or not all(type(h) is int and 0<=h<24 for h in hours):
            hours=[23,7]
        hour=time.localtime(now).tm_hour
        active=hours[0]<=hour<hours[1] if hours[0]<=hours[1] else hour>=hours[0] or hour<hours[1]
        return snapshot(now,quiet_active=active,quiet_observed_at=now,quiet_source="vigia_config")
    except (OSError,ValueError,TypeError,AttributeError):
        return snapshot(now)

def make_input(a, history, now, host_scope, principal, context):
    subject=from_temporal(a.subject,host_scope,principal)
    if subject is None:raise ValueError("unmapped subject")
    key,sep,unit=a.subject.partition("/")
    samples=[]
    for row in history.observations:
        if row.time<now-86400:continue
        c=next((c for c in row.checks if c.get("id")==key),None)
        if c is None:continue
        c=dict(c)
        if sep and key in ("services:user","services:system") and c["status"]!="unknown":
            c["status"]="alert" if unit in c.get("units",[]) else "ok"
        samples.append((row.time,c))
    observed,last=samples[-1] if samples else (None,{})
    cached=key in ("updates","snapshots") or last.get("cached") is True
    acquisition=last.get("acquired_at")
    independent=len({int(t//300) for t,c in samples})
    if cached:
        values=[c.get("acquired_at") for t,c in samples]
        independent=len(set(values)) if all(_valid_time(v) for v in values) else None
    ev=a.evidence
    e=Evidence(now,observed,a.condition,a.continuity,
        samples=ev.get("valid_samples",0),duration=ev.get("duration_seconds",0),
        max_gap=ev.get("largest_gap_seconds",0),
        truncated=not history.complete,
        invalid=any(x in a.reason_codes for x in ("invalid_sample","invalid_time_order","duplicate_subject")),
        identity_ambiguous=relation(subject,subject)!=Relation.SAME,
        cached=cached,acquisition_at=acquisition,independent_samples=independent,
        occurrences=ev.get("occurrences",0),change_points=ev.get("change_points",0),
        prior_alert=any(t<now and c["status"]=="alert" for t,c in samples),
        trend_hours=ev.get("valid_hours",0),trend_supported="change_points_pct" in ev)
    return PolicyInput(now,subject,a.condition,a.continuity,tuple(a.patterns),
        {claim:quality(claim,e) for claim in CLAIMS},context,Ledger(),
        severity=last.get("severity","unknown"),candidate_attention=a.candidate_attention,
        coverage_reason=next((r for r in a.reason_codes if r in ("coverage_brief","coverage_sustained","coverage_prolonged")),None))

def run_attention_shadow(db_path, config_path, directory=DIRECTORY, *, now=None, principal=None):
    """Outermost fail-open boundary; returns diagnostics to tests, prints nothing."""
    begin=time.monotonic();fd=None
    try:
        stamp=time.time() if now is None else now
        if not _valid_time(stamp):return {"status":"error","code":"invalid_time"}
        directory=Path(directory);path=directory/"state.json"
        if not path.exists():return {"status":"disabled"}
        fd=os.open(directory,os.O_RDONLY|os.O_DIRECTORY)
        fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        try:s=load_state(path)
        except Exception:
            s=initial_state("unknown-corrupt-state",False)
            s["journal"]=[{"timestamp":stamp,"kind":"error","code":"corrupt_state_disabled"}]
            save_state(path,s,stamp)
            return {"status":"disabled","code":"corrupt_state_disabled"}
        if not s["enabled"]:return {"status":"disabled"}
        if s.get("source_database") is not None and s["source_database"]!=str(Path(db_path).resolve()):
            return {"status":"error","code":"source_database_mismatch"}
        summary={k:0 for k in ("evaluated","observe","express","warn","urgent","suppress","defer","eligible","suggest","changed","errors")}
        summary.update(timestamp=stamp,kind="round",policy_version=POLICY_VERSION,temporal_version=Policy().version)
        events=[]
        comparisons=[]
        try:
            context=context_for(stamp,config_path)
            context_metadata={"context_source":"legacy_config","context_version":"pre_senses_context_v1",
                              "context_phase":"PRE_SENSES_CONTEXT","context_epoch":None}
            integration=s.get("context_integration")
            if integration is not None:
                if isinstance(integration,dict) and integration.get("version")==CONTEXT_VERSION:
                    try:context,context_metadata=read_context(context)
                    except Exception:context,context_metadata=unavailable(context,"ADAPTER_FAILURE")
                else:context,context_metadata=unavailable(context,"INTEGRATION_VERSION_INVALID")
            summary.update(context_metadata)
            history=read_history(db_path,stamp)
            assessments=analyze(stamp,history)
            summary["history_complete"]=history.complete
            summary["history_issues"]=list(history.issues)
            for a in assessments:
                try:
                    inp=make_input(a,history,stamp,s["host_scope"],str(os.getuid()) if principal is None else principal,context)
                    sid=subject_key(inp.subject)
                    if sid not in s["policy_states"] and len(s["policy_states"])>=MAX_SUBJECTS:
                        raise ValueError("subject capacity")
                    prior_active=s["policy_states"].get(sid)
                    decision,next_state=evaluate(inp,prior_active)
                    # Only evaluations are recorded. No DECIDED/QUEUED is
                    # misrepresented as a presentation receipt in a real ledger.
                    row={"timestamp":stamp,"kind":"decision","canonical_subject":asdict(inp.subject),
                         "generation":decision["attention_generation"],"qualities":{k:asdict(v) for k,v in inp.quality.items()},
                         **{k:decision[k] for k in ("attention","action","delivery","reason_codes","decision_key","capability")},
                         "context":asdict(context),**context_metadata,"policy_version":POLICY_VERSION,
                         "temporal_version":Policy().version,"delivery_evidence":"UNKNOWN"}
                    # Exclude observation times; changes in actual context values
                    # and quality remain meaningful.
                    signature=_json({**{k:row[k] for k in ("generation","qualities","attention","action","delivery","reason_codes","decision_key","capability")},
                        "context":{k:{"value":v["value"],"quality":v["quality"]} for k,v in row["context"].items() if k!="captured_at"}})
                    if integration is not None:
                        signature=_json({"decision":signature,"senses":signature_context(context_metadata)})
                    changed=signature!=s["signatures"].get(sid)
                    row["changed"]=changed
                    if len(_json(row).encode())>MAX_RECORD_BYTES:raise ValueError("record capacity")
                    s["policy_states"][sid]=next_state;s["signatures"][sid]=signature
                    summary["evaluated"]+=1
                    summary[decision["attention"].lower()]+=1;summary[decision["delivery"].lower()]+=1
                    summary["suggest"]+=int(decision["action"]=="SUGGEST")
                    if changed:events.append(row);summary["changed"]+=1
                    comparisons.append((inp,decision,context_metadata,prior_active))
                except Exception as exc:
                    summary["errors"]+=1
                    if len(events)<MAX_SUBJECTS:
                        events.append({"timestamp":stamp,"kind":"error","code":type(exc).__name__})
            s["last_run"]=stamp
        except Exception as exc:
            summary["errors"]+=1
            events.append({"timestamp":stamp,"kind":"error","code":type(exc).__name__})
        summary["duration_ms"]=round((time.monotonic()-begin)*1000,3)
        s["journal"].extend(events+[summary])
        save_state(path,s,stamp)
        # Independent observation after active commit; same inputs, no new reads.
        try:
            from capsule_attention_comparison import run_batch
            run_batch(comparisons, directory.parent/"attention-context-shadow", stamp)
        except Exception:
            pass  # Sink/import failure cannot change the active result or exit code.
        return {"status":"ok","summary":summary,"total_duration_ms":round((time.monotonic()-begin)*1000,3)}
    except Exception as exc:
        # Sink failure itself must not escape or change the caller's exit code.
        return {"status":"error","code":type(exc).__name__}
    finally:
        if fd is not None:
            try:os.close(fd)
            except OSError:pass
