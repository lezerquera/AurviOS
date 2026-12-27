"""Claim-level evidence assessment, never an interruption authorization."""
from dataclasses import dataclass
from enum import Enum
import math

class Quality(str, Enum):
    INSUFFICIENT="INSUFFICIENT"
    LIMITED="LIMITED"
    SUFFICIENT="SUFFICIENT"

CLAIMS=("current_state","persistence","recurrence","flapping","stable_recovery","trend")

@dataclass(frozen=True)
class Evidence:
    now: float
    observed_at: float | None
    condition: str
    continuity: str
    samples: int = 0
    duration: float = 0
    max_gap: float = 0
    fresh_limit: float = 720
    truncated: bool = False
    invalid: bool = False
    identity_ambiguous: bool = False
    cached: bool = False
    acquisition_at: float | None = None
    independent_samples: int | None = None
    occurrences: int = 0
    change_points: int = 0
    prior_alert: bool = False
    trend_hours: int = 0
    trend_supported: bool = False

@dataclass(frozen=True)
class AssessmentQuality:
    quality: Quality
    reasons: tuple[str,...]

def evaluate(claim, e):
    if claim not in CLAIMS:
        raise ValueError("unknown claim")
    def result(q,*reasons): return AssessmentQuality(q,tuple(reasons))
    numeric=(e.now,e.duration,e.max_gap,e.fresh_limit,e.samples,e.occurrences,e.change_points,e.trend_hours)
    if e.invalid or not all(type(v) in (int,float) and math.isfinite(v) and v>=0 for v in numeric):
        return result(Quality.INSUFFICIENT,"invalid_data")
    if e.observed_at is None:
        return result(Quality.INSUFFICIENT,"missing_observation_time")
    if type(e.observed_at) not in (int,float) or not math.isfinite(e.observed_at) or e.observed_at>e.now:
        return result(Quality.INSUFFICIENT,"clock_inconsistency")
    if e.acquisition_at is not None and (type(e.acquisition_at) not in (int,float) or not math.isfinite(e.acquisition_at) or e.acquisition_at>e.observed_at):
        return result(Quality.INSUFFICIENT,"clock_inconsistency")
    if e.identity_ambiguous:
        return result(Quality.INSUFFICIENT,"ambiguous_identity")
    age_from=e.acquisition_at if e.cached and e.acquisition_at is not None else e.observed_at
    if e.now-age_from>e.fresh_limit:
        return result(Quality.INSUFFICIENT,"stale_evidence")
    if e.condition not in ("ok","alert"):
        return result(Quality.INSUFFICIENT,"unknown_current_condition")
    # Valid current measurement can stand independently of incomplete history.
    if claim != "current_state" and e.truncated:
        return result(Quality.INSUFFICIENT,"history_truncated")
    if e.cached and e.acquisition_at is None:
        return result(Quality.LIMITED,"missing_acquisition_time","independence_unproven")
    if claim=="current_state":
        return result(Quality.SUFFICIENT,"fresh_current_measurement")
    if e.max_gap>720:
        return result(Quality.LIMITED,"history_gap")
    if claim=="stable_recovery" and not e.prior_alert:
        return result(Quality.INSUFFICIENT,"no_prior_alert")
    n=e.independent_samples
    if n is None:
        return result(Quality.LIMITED,"independence_unproven")
    if type(n) is not int or n<0:
        return result(Quality.INSUFFICIENT,"invalid_independence_count")
    if n<3:
        return result(Quality.LIMITED,"too_few_independent_samples")
    supported={
        "persistence": e.condition=="alert" and e.continuity=="sustained" and e.duration>=600,
        "stable_recovery": e.prior_alert and e.condition=="ok" and e.continuity=="stable" and e.duration>=600,
        "recurrence": e.occurrences>=3,
        "flapping": e.change_points>=4,
        "trend": e.trend_supported and e.trend_hours>=18,
    }[claim]
    if claim=="stable_recovery" and not e.prior_alert:
        return result(Quality.INSUFFICIENT,"no_prior_alert")
    return result(Quality.SUFFICIENT if supported else Quality.LIMITED,
                  "claim_supported" if supported else "claim_not_established")
