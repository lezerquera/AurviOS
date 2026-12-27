"""OFFLINE CANDIDATE ONLY. Pure timing overlay; no production imports with effects.
No presentation/receipts, I/O, actions, model, timers or implicit clocks.
"""
from copy import deepcopy
from dataclasses import dataclass
import math
import capsule_attention_policy as eligibility

VERSION = 'attention-context-candidate-v1'
RESUME_GRACE = 30
IDLE_MAX_DEFER = 900

@dataclass(frozen=True)
class TimingContext:
    # ContextSnapshot after the conservative Senses adapter, never raw sensor JSON.
    snapshot: object
    epoch: str | None
    valid: bool


def known(signal, now):
    return (signal.quality == 'RELIABLE' and signal.observed_at is not None
            and type(signal.observed_at) in (int, float)
            and math.isfinite(signal.observed_at) and 0 <= signal.observed_at <= now
            and type(signal.freshness) in (int, float)
            and math.isfinite(signal.freshness) and signal.freshness >= 0)


def timing(i, base, context, previous=None):
    """Preserve eligibility/severity. Return timing disposition plus bounded state.
    Soft idle waits can expire; lock/sleep/invalid context cannot be overridden.
    Durations are evaluated at observations, never by an autonomous scheduler.
    """
    now = i.now
    if type(now) not in (int,float) or not math.isfinite(now) or now < 0:
        raise ValueError('invalid time')
    s = {'version':VERSION, 'subject':base['subject'], 'last_time':now,
         'epoch':context.epoch, 'epoch_changed_at':None, 'pending_key':None,
         'deferred_since':None, 'severity':None, 'last_reason':None}
    if previous is not None:
        if (set(previous) != set(s) or previous['version'] != VERSION
                or previous['subject'] != base['subject']):
            raise ValueError('incompatible timing state')
        s = deepcopy(previous)
        for field in ('last_time','epoch_changed_at','deferred_since'):
            value = s[field]
            if value is not None and (type(value) not in (int,float)
                    or not math.isfinite(value) or value < 0 or value > now):
                raise ValueError('invalid timing timestamp')
        if s['pending_key'] is not None and (not isinstance(s['pending_key'],str) or len(s['pending_key'])>128):
            raise ValueError('invalid pending key')
        if s['severity'] is not None and s['severity'] not in eligibility.SEVERITY:
            raise ValueError('invalid prior severity')
        if now < s['last_time']: raise ValueError('clock moved backwards')
        if s['epoch'] != context.epoch:
            s['epoch_changed_at'] = now
    s.update(last_time=now, epoch=context.epoch)
    out = {'version':VERSION, 'delivery':base['delivery'], 'reason':None,
           'review_required':False, 'reevaluate_at':None, 'cancelled_pending':False,
           'media_context':None, 'presentation_authorized':False}
    c = context.snapshot
    if known(c.media,now) and c.media.value in ('PLAYING','PAUSED','STOPPED'):
        out['media_context'] = c.media.value
    # Never promote insufficient, resolved, cooldown, quiet-hours or repeated input.
    if base['delivery'] != 'ELIGIBLE':
        if i.condition != 'alert':
            out['cancelled_pending'] = s['pending_key'] is not None
            s.update(pending_key=None,deferred_since=None,severity=None,last_reason=None)
        elif (base['attention'] in ('EXPRESS','WARN') and
              (base['delivery']=='DEFER' or 'identical_deferred' in base['reason_codes'])):
            if s['deferred_since'] is None: s['deferred_since']=now
            out['review_required'] = (now-s['deferred_since']>=IDLE_MAX_DEFER or
                (s['severity'] is not None and eligibility.SEVERITY[i.severity]>eligibility.SEVERITY[s['severity']]))
            s.update(pending_key=base['decision_key'],severity=i.severity,last_reason=base['reason_codes'][0])
        return out,s
    old_key = s['pending_key']
    if old_key is not None and old_key != base['decision_key']:
        out['cancelled_pending'] = True  # superseded, not another queued notification
    escalating = (i.condition == 'alert' and s['severity'] is not None
                  and eligibility.SEVERITY[i.severity] > eligibility.SEVERITY[s['severity']])
    if old_key is None: s['deferred_since'] = now
    # A severity transition does not reset the age of the waiting incident.
    age = now - (s['deferred_since'] if s['deferred_since'] is not None else now)
    deadline = (s['deferred_since'] if s['deferred_since'] is not None else now) + IDLE_MAX_DEFER
    reason = None
    valid = (context.valid is True and isinstance(context.epoch,str) and bool(context.epoch)
             and c.captured_at == now)
    if not valid: reason = 'context_unverified'
    elif not known(c.system_sleeping,now) or type(c.system_sleeping.value) is not bool:
        reason = 'sleep_unknown'
    elif c.system_sleeping.value: reason = 'system_sleeping'
    elif not known(c.session_locked,now) or type(c.session_locked.value) is not bool:
        reason = 'lock_unknown'
    elif c.session_locked.value: reason = 'session_locked'
    else:
        grace_until = None
        if known(c.system_resumed,now) and c.system_resumed.value is True:
            grace_until = now + max(0, RESUME_GRACE-c.system_resumed.freshness)
        # Sleep=false observed after resume also carries a barrier after the
        # short resumed pulse expires. Startup/reconnect may get the same grace.
        if known(c.system_sleeping,now) and c.system_sleeping.freshness < RESUME_GRACE:
            grace_until = max(grace_until or 0, now+RESUME_GRACE-c.system_sleeping.freshness)
        if s['epoch_changed_at'] is not None:
            grace_until = max(grace_until or 0,s['epoch_changed_at']+RESUME_GRACE)
        important_escalation = (escalating and i.severity == 'critical'
                                and bool(i.impact_criterion))
        if grace_until is not None and now < grace_until and not important_escalation:
            reason = 'resume_or_reconnect_grace';out['reevaluate_at'] = grace_until
        elif not known(c.input_idle,now) or type(c.input_idle.value) is not bool:
            reason = 'idle_unknown'
        elif c.input_idle.value and age < IDLE_MAX_DEFER and not important_escalation:
            reason = 'input_idle';out['reevaluate_at'] = deadline
        elif c.input_idle.value:
            out['reason'] = 'escalation_bypasses_idle' if important_escalation else 'idle_wait_budget_elapsed'
        elif old_key is not None:
            out['reason'] = 'context_allows_reassessment'
    if reason:
        out.update(delivery='DEFER',reason=reason,
                   review_required=escalating or age >= IDLE_MAX_DEFER)
        s.update(pending_key=base['decision_key'],severity=i.severity,last_reason=reason)
    else:
        s.update(pending_key=None,deferred_since=None,severity=None,last_reason=None)
    return out,s


def evaluate(i, context, previous=None):
    """Offline composition of unchanged eligibility and candidate timing.

    Existing policy internally appends issued_keys on ELIGIBLE. A timing-deferred
    candidate must not consume that key. Remove only the newly issued key in the
    isolated candidate branch; production policy/state are never mutated.
    Explicit compatibility assertion makes an upstream contract change fail closed.
    """
    prior = previous or {'version':VERSION,'policy':None,'timing':None}
    if set(prior) != {'version','policy','timing'} or prior['version'] != VERSION:
        raise ValueError('incompatible candidate state')
    base, policy_state = eligibility.evaluate(i,prior['policy'])
    result, timing_state = timing(i,base,context,prior['timing'])
    if base['delivery'] == 'ELIGIBLE' and result['delivery'] == 'DEFER':
        issued = policy_state['issued_keys']
        if not issued or issued[-1]['key'] != base['decision_key']:
            raise ValueError('eligibility issuance contract changed')
        policy_state['issued_keys'] = issued[:-1]
    decision = {**base,'delivery':result['delivery'], 'timing':result,
                'reason_codes':base['reason_codes']+([result['reason']] if result['reason'] else [])}
    return decision,{'version':VERSION,'policy':policy_state,'timing':timing_state}
