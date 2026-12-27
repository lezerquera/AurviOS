"""Pure, shadow-only memory association. No I/O or causal inference."""
from math import isfinite


def number(x):
    return type(x) in (int, float) and isfinite(x)


def correlate(now, boot, history, candidates, coverage, total_mib):
    def output(code, reason, **evidence):
        return dict(schema='capsule.event-correlation.v1', classification=code,
                    reason=reason, evidence=evidence, causal_claim=False,
                    execution_allowed=False, delivery='shadow_only')
    unknown=lambda reason: output('INSUFFICIENT_EVIDENCE', reason)
    if not number(now) or not number(total_mib) or total_mib<=0 or not boot:
        return unknown('invalid_context')
    if coverage is not True or not 5<=len(history)<=32:
        return unknown('incomplete_history')
    if any(not number(t) or not number(v) or not 0<=v<=100 for t,v in history):
        return unknown('invalid_history')
    if not 0<=now-history[-1][0]<=540 or any(not 240<=b[0]-a[0]<=540 for a,b in zip(history,history[1:])):
        return unknown('stale_or_discontinuous_history')
    # Compare exact overlapping windows, not unrelated historical trends.
    valid=[]; seen=set()
    for c in candidates:
        try:
            key=(c['boot'],c['pid'],c['start_ticks'])
            start,end=c['start'],c['end']; status=c['status']; growth=c['growth_mib']
            if key in seen or key[0]!=boot or not all(number(x) for x in (start,end,growth)) or not 0<=now-end<=540 or not 960<=end-start<=3240 or status not in ('sustained_growth','no_sustained_growth'):
                return unknown('invalid_process_evidence')
            seen.add(key)
            window=[(t,v) for t,v in history if start-30<=t<=end+30]
            if len(window)<5 or abs(window[0][0]-start)>30 or abs(window[-1][0]-end)>30:
                return unknown('unmatched_process_window')
            vals=[v for _,v in window]; delta=vals[-1]-vals[0]
            rising=delta>=2 and sum(b>a for a,b in zip(vals,vals[1:]))>=len(vals)-2
            valid.append(dict(pid=key[1],status=status,growth_mib=growth,system_delta_pct=round(delta,3),rising=rising))
        except (KeyError,TypeError,ValueError): return unknown('invalid_process_evidence')
    vals=[v for _,v in history[-5:]]
    critical=vals[-1]>95
    rising=vals[-1]-vals[0]>=2 and sum(b>a for a,b in zip(vals,vals[1:]))>=3
    growing=[v for v in valid if v['status']=='sustained_growth']
    ev=dict(memory_pct=vals[-1],recent_delta_pct=round(vals[-1]-vals[0],3),critical_occupancy=critical,system_rising=rising,processes=valid,scope='sampled_processes_only')
    if len(growing)>1 and (critical or any(v['rising'] for v in growing)):
        return output('MULTIPLE_CANDIDATES','multiple_growth_observations',**ev)
    if any(v['rising'] for v in growing):
        return output('ASSOCIATED_GROWTH','overlapping_growth_not_causation',**ev)
    if critical or rising:
        return output('SYSTEM_DEGRADATION','occupancy_signal_origin_unknown',**ev)
    if growing:
        return output('ISOLATED_GROWTH','no_matching_system_growth_observed',**ev)
    if not valid:
        return unknown('no_qualified_process_samples')
    return output('STABLE','no_sustained_growth_in_sampled_scope',**ev)
