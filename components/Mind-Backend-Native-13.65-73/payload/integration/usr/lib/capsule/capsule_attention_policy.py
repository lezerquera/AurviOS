"""Pure AttentionPolicy v1. Eligibility is not delivery. No producer or I/O.
One bounded serializable state per canonical subject. Caller owns persistence.
URGENT is reserved: current providers cannot attest immediate danger.
"""
from dataclasses import dataclass, asdict
import hashlib
import json
import math
from capsule_subjects import CanonicalSubject, relation, Relation
from capsule_evidence_quality import AssessmentQuality, Quality
from capsule_attention_context import ContextSnapshot
from capsule_attention_ledger import Ledger
from capsule_capabilities import lookup

VERSION=1
RANK={"OBSERVE":0,"EXPRESS":1,"WARN":2,"URGENT":3}
SEVERITY={"unknown":0,"ok":0,"warning":1,"critical":2}

@dataclass(frozen=True)
class PolicyInput:
    now: float
    subject: CanonicalSubject
    condition: str
    continuity: str
    patterns: tuple[str,...]
    quality: dict[str,AssessmentQuality]
    context: ContextSnapshot
    ledger: Ledger
    severity: str="unknown"
    # Explicit upstream claim, not inferred from severity or application name.
    # Existing replay has no such validated claim and always leaves this None.
    impact_criterion: str | None=None
    candidate_attention: str="OBSERVE"
    coverage_reason: str | None=None

def subject_key(subject):
    d=asdict(subject);d.pop("origin_refs")
    return hashlib.sha256(json.dumps(d,sort_keys=True,separators=(",",":")).encode()).hexdigest()

def _key(subject,generation,semantic):
    return hashlib.sha256(json.dumps([VERSION,subject,generation,semantic],sort_keys=True,separators=(",",":")).encode()).hexdigest()

def evaluate(value, previous_policy_state=None):
    """Return (decision dict, next-state dict); never mutate input/state/ledger."""
    i=value
    if type(i.now) not in (int,float) or not math.isfinite(i.now) or i.now<0:
        raise ValueError("invalid time")
    if i.condition not in ("ok","alert","unknown") or i.severity not in SEVERITY:
        raise ValueError("invalid condition/severity")
    if i.impact_criterion is not None and (not isinstance(i.impact_criterion,str) or not 0<len(i.impact_criterion)<=128):
        raise ValueError("invalid impact reference")
    sid=subject_key(i.subject)
    s={"version":VERSION,"subject":sid,"generation":1,"closed":False,
       "last_semantic":None,"decision_key":None,"last_delivery":"SUPPRESS",
       "max_attention_communicated":"OBSERVE","problem_presented":False,
       "cooldown_until":None,"deferred_decision":None,"issued_keys":[],"last_time":i.now,
       "max_severity_communicated":0,"max_impact_communicated":False}
    if previous_policy_state is not None:
        if len(json.dumps(previous_policy_state))>16384:
            raise ValueError("state size")
        if set(previous_policy_state)!=set(s) or previous_policy_state.get("version")!=VERSION or previous_policy_state.get("subject")!=sid:
            raise ValueError("incompatible state")
        s=json.loads(json.dumps(previous_policy_state))
        if type(s["generation"]) is not int or s["generation"]<1 or len(s["issued_keys"])>32:
            raise ValueError("invalid generation/history")
        if s["max_attention_communicated"] not in RANK:
            raise ValueError("invalid attention")
        if i.now<s["last_time"]:raise ValueError("clock moved backwards")
    s["last_time"]=i.now
    # A new attention generation requires stable closure, never a restart.
    if s["closed"] and i.condition=="alert":
        s.update(generation=s["generation"]+1,closed=False,issued_keys=[],
                 max_attention_communicated="OBSERVE",problem_presented=False,
                 max_severity_communicated=0,max_impact_communicated=False,cooldown_until=None)
    # Ledger owns receipt semantics. State stores only conclusions from its receipts.
    for issued in s["issued_keys"]:
        if issued["problem"] and i.ledger.communicated(issued["key"])=="YES":
            s["problem_presented"]=True
            if RANK[issued["attention"]]>RANK[s["max_attention_communicated"]]:
                s["max_attention_communicated"]=issued["attention"]
            s["max_severity_communicated"]=max(s["max_severity_communicated"],issued["severity"])
            s["max_impact_communicated"]=s["max_impact_communicated"] or issued["impact"]
    until=i.ledger.cooldown_until(sid,s["generation"],3600)
    if until is not None:s["cooldown_until"]=max(s["cooldown_until"] or 0,until)
    def sufficient(claim):
        q=i.quality.get(claim)
        return isinstance(q,AssessmentQuality) and q.quality==Quality.SUFFICIENT
    attention="OBSERVE";action="NONE";delivery="SUPPRESS";reason="insufficient_evidence";claim="current_state"
    phase="observe";problem=False
    identity_ok=relation(i.subject,i.subject)==Relation.SAME
    if not identity_ok:reason="ambiguous_identity"
    elif i.condition=="unknown":
        # Coverage confidence is not yet a READY claim; never infer resource failure.
        reason="coverage_unknown" if i.coverage_reason else "unknown_condition"
        phase="coverage"
    elif not sufficient("current_state"):
        reason="insufficient_current_state"
    elif i.condition=="ok" and i.continuity=="stable" and sufficient("stable_recovery"):
        claim="stable_recovery";phase="recovery"
        if s["problem_presented"]:
            attention="EXPRESS";delivery="ELIGIBLE";reason="stable_recovery_presented_problem"
        else:reason="recovery_never_presented"
        s["closed"]=True
    elif i.condition=="alert" and i.continuity=="sustained" and sufficient("persistence"):
        attention="WARN" if i.impact_criterion else "EXPRESS"
        delivery="ELIGIBLE";phase="persistent";problem=True;claim="persistence"
        reason="persistent_validated_impact" if i.impact_criterion else "persistent_unknown_impact"
    elif (("recurrent" in i.patterns and sufficient("recurrence")) or
          ("flapping" in i.patterns and sufficient("flapping"))):
        attention="EXPRESS";delivery="ELIGIBLE";phase="pattern";problem=True
        claim="recurrence" if "recurrent" in i.patterns and sufficient("recurrence") else "flapping"
        reason="grouped_pattern"
    elif i.condition=="ok":
        reason="healthy_stable" if i.continuity=="stable" else "unconfirmed_recovery"
    else:reason="brief_or_unconfirmed_anomaly"
    capability=lookup(i.subject.kind)
    if problem and capability.availability in ("GUIDANCE","ACTION_AVAILABLE"):
        action="SUGGEST"
    # Coalesce recurrence/flapping: changing the pattern list is not another alert.
    semantic={"phase":phase,"attention":attention,
              "severity":i.severity if problem else "ok",
              "impact":bool(i.impact_criterion) if problem else False}
    key=_key(sid,s["generation"],semantic)
    prior=s["deferred_decision"]
    escalation=problem and (SEVERITY[i.severity]>s["max_severity_communicated"] or
                            bool(i.impact_criterion) and not s["max_impact_communicated"])
    if delivery=="ELIGIBLE":
        if any(x["key"]==key for x in s["issued_keys"]):
            delivery="SUPPRESS";reason="identical_repeat"
        elif len(s["issued_keys"])>=32:
            delivery="SUPPRESS";reason="generation_capacity"
        elif s["cooldown_until"] is not None and i.now<s["cooldown_until"] and not escalation and phase!="recovery":
            delivery="DEFER";reason="cooldown"
        else:
            quiet=i.context.quiet_hours
            if i.context.captured_at!=i.now or quiet.quality!="RELIABLE" or quiet.value is None:
                delivery="DEFER";reason="quiet_context_unknown"
            elif quiet.value:
                delivery="DEFER";reason="quiet_hours"
    pending=None
    if delivery=="DEFER":
        pending={"decision_key":key,"attention":attention,"reason":reason,
                 "quiet_value":i.context.quiet_hours.value,"quiet_quality":i.context.quiet_hours.quality}
        if prior==pending:
            delivery="SUPPRESS";reason="identical_deferred"
    if delivery=="ELIGIBLE":
        s["issued_keys"].append({"key":key,"attention":attention,"severity":SEVERITY[i.severity],
                                "impact":bool(i.impact_criterion),"problem":problem})
    # No PRESENTED is recorded here. Deferred eligibility is re-evaluated from facts.
    s["deferred_decision"]=pending
    s.update(last_semantic=semantic,decision_key=key,last_delivery=delivery)
    decision={"version":VERSION,"subject":sid,"attention_generation":s["generation"],
              "decision_key":key,"attention":attention,"action":action,"delivery":delivery,
              "reason_codes":[reason],"claim":claim,"quality":asdict(i.quality[claim]) if claim in i.quality else None,
              "capability":asdict(capability) if action=="SUGGEST" else None,
              "cooldown_until":s["cooldown_until"],"cancelled_deferred":bool(prior and prior["decision_key"]!=key),
              "urgent_supported":False}
    return decision,s

# Active notice lifecycle contract. One reducer per observed subject. The
# producer supplies actual identity and evidence, not a severity inferred
# from the existence of a failed unit. No action here can mutate a service.
def notice_step(previous, observation, now, command=None):
    """Separate technical observation, interruption and presentation.
    Commands are scoped to the exact episode and signature last observed.
    A postponed notice is reconsidered only on fresh evidence after expiry.
    """
    s=dict(previous or {})
    v=observation
    if (type(now) not in (int,float) or not math.isfinite(now) or
        type(v) is not dict or not isinstance(v.get('episode'),str) or
        not 0<len(v['episode'])<=128 or v.get('condition') not in ('alert','ok','unknown') or
        type(v.get('at')) not in (int,float) or not math.isfinite(v['at']) or not 0<v['at']<=now+1):
        raise ValueError('invalid observation')
    if s and v['at']<s['at']:
        return s,dict(interrupt=False,visible=s['visible'],reason='stale_observation')
    if not s or s['episode']!=v['episode']:
        if s and v['at']==s['at']:
            return s,dict(interrupt=False,visible=s['visible'],reason='ambiguous_order')
        s=dict(episode=v['episode'],at=v['at'],condition='unknown',visible=False,signature=None,
               notified=[],dismissed=[],defer_until=None,defer_signature=None,last_reason='new_episode')
    fresh=0<=now-v['at']<=450
    technical=v['condition'] if fresh else 'unknown'
    # These explicit claims are produced by an evidence adapter, never by
    # repeated technical failures alone. An urgent claim needs a concrete ID.
    impact=v.get('impact')=='verified' and v.get('persistent') is True
    urgent=v.get('risk')=='grave' and isinstance(v.get('risk_id'),str) and 0<len(v['risk_id'])<=128
    decision=v.get('decision')=='necessary'
    signature=('grave:'+v['risk_id'] if urgent else 'impact' if impact else 'decision' if decision else None)
    if technical!='alert':signature=None
    s['at']=v['at'];s['condition']=technical
    s['signature']=signature
    if command:
        if (command.get('episode')!=s['episode'] or command.get('signature')!=signature or not signature):
            return s,dict(interrupt=False,visible=s['visible'],reason='stale_command')
        action=command.get('action')
        if action in ('normal','discard'):
            s['dismissed']=list(dict.fromkeys(s['dismissed']+[signature]))[-16:]
            s['defer_until']=None;s['defer_signature']=None;s['visible']=False
            s['last_reason']='withdrawn_by_user'
            return s,dict(interrupt=False,visible=False,reason=s['last_reason'])
        if action=='postpone':
            delay=command.get('seconds')
            if type(delay) is not int or not 60<=delay<=86400:raise ValueError('invalid postponement')
            s['defer_until']=now+delay;s['defer_signature']=signature;s['visible']=False
            s['last_reason']='postponed'
            return s,dict(interrupt=False,visible=False,reason=s['last_reason'])
        raise ValueError('invalid action')
    if not signature:
        s['visible']=False
        reason='coverage_unknown' if technical=='unknown' else 'observed_normal' if technical=='ok' else 'awaiting_persistence' if v.get('impact')=='verified' else 'unproven_impact'
        if technical=='ok':
            s['defer_until']=None;s['defer_signature']=None
        s['last_reason']=reason
        return s,dict(interrupt=False,visible=False,reason=reason)
    if signature in s['dismissed']:
        s['visible']=False;reason='dismissed_episode'
        s['last_reason']=reason
        return s,dict(interrupt=False,visible=False,reason=reason)
    resumed=False
    if s['defer_signature']==signature and s['defer_until'] is not None:
        if now<s['defer_until'] or v.get('evidence_at',v['at'])<s['defer_until']:
            s['visible']=False;s['last_reason']='awaiting_fresh_revalidation'
            return s,dict(interrupt=False,visible=False,reason=s['last_reason'])
        s['defer_until']=None;s['defer_signature']=None;resumed=True
    was=signature in s['notified']
    interrupted=not was or resumed
    if interrupted:
        s['notified']=list(dict.fromkeys(s['notified']+[signature]))[-16:]
    s['visible']=True
    s['last_reason']='grave_verified' if urgent else 'decision_needed' if decision and not impact else 'persistent_verified_impact'
    return s,dict(interrupt=interrupted,visible=True,reason=s['last_reason'])


def service_notice_projection(check, previous, now, boot, uid):
    """Map passive function-capability evidence to notice policy.
    No endpoint-only absence, failed unit name, or repeated error proves impact.
    Scope/UID/boot/invocation distinguish independently observed executions.
    """
    prior=previous.get('notice_states',{}) if isinstance(previous,dict) else {}
    states={}
    attention=[]
    interruptions=[]
    invocations=check.get('invocations',{})
    functional=check.get('functional_services',{})
    records=functional.get('units',{}) if functional.get('boot')==boot else {}
    for unit in list(dict.fromkeys([*check.get('units',[])[:32],*list(prior)[:32]]))[:32]:
        old=prior.get(unit,{})
        prev=old.get('decision')
        invocation=invocations.get(unit)
        identity=hashlib.sha256(json.dumps([boot,uid,check['id'],unit,invocation],separators=(',',':')).encode()).hexdigest()
        active=check.get('status')=='alert' and unit in check.get('units',[])
        # Missing invocation is uncertain, never use historical identity as
        # evidence of the current failure. Preserve the last state for history.
        if not invocation and prev:
            identity=prev['episode']
        fact=records.get(unit,{})
        stamp=fact.get('observed_at')
        proof=bool(active and invocation and fact.get('state')=='unavailable' and fact.get('layer')=='function' and
                   type(stamp) in (int,float) and 0<=now-stamp<=450)
        same=bool(prev and identity==prev['episode'])
        if proof and prev and not same and stamp==old.get('proof_at'):proof=False
        first=old.get('first_at') if same and old.get('proof') and proof else stamp if proof else None
        persistent=bool(proof and type(first) in (int,float) and stamp-first>=30)
        condition='unknown' if check.get('status')=='unknown' or active and not invocation else 'alert' if active else 'ok'
        obs=dict(episode=identity,at=now,condition=condition,impact='verified' if proof else 'unknown',persistent=persistent,evidence_at=stamp if proof else now)
        state,decision=notice_step(prev,obs,now)
        states[unit]=dict(decision=state,observation=obs,first_at=first,proof=proof,proof_at=stamp if proof else None,reason=decision['reason'],
                          invocation=invocation or old.get('invocation'),failed_at=(old.get('failed_at') or now) if active and same else now if active else old.get('failed_at'))
        if decision['visible']:attention.append(unit)
        if decision['interrupt']:interruptions.append(unit)
    return states,attention,interruptions
