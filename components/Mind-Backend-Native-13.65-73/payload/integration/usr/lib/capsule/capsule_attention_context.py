"""Caller-supplied context only. No sensors, QML, DBus or implicit clocks."""
from dataclasses import dataclass, asdict
import math

@dataclass(frozen=True)
class Signal:
    value: bool | str | None = None
    source: str = "unknown"
    observed_at: float | None = None
    freshness: float | None = None
    quality: str = "UNKNOWN"

@dataclass(frozen=True)
class ContextSnapshot:
    captured_at: float | None  # None: no validated current context; existing policy defers.
    quiet_hours: Signal
    media: Signal = Signal()
    session_locked: Signal = Signal()
    dnd: Signal = Signal()
    user_present: Signal = Signal()
    fullscreen: Signal = Signal()
    input_idle: Signal = Signal()
    input_resumed: Signal = Signal()
    system_sleeping: Signal = Signal()
    system_resumed: Signal = Signal()

def snapshot(now, *, quiet_active=None, quiet_observed_at=None, quiet_source="explicit", max_age=60):
    if type(now) not in (float,int) or not math.isfinite(now):
        raise ValueError("invalid time")
    if quiet_active is not None and type(quiet_active) is not bool:
        raise ValueError("invalid quiet hours value")
    if type(max_age) not in (float,int) or not math.isfinite(max_age) or max_age<0:
        raise ValueError("invalid freshness limit")
    q=Signal()
    if quiet_active is not None and quiet_observed_at is not None:
        if type(quiet_observed_at) not in (float,int) or not math.isfinite(quiet_observed_at):
            raise ValueError("invalid observation time")
        age=now-quiet_observed_at
        q=Signal(quiet_active if 0<=age<=max_age else None, quiet_source,quiet_observed_at,age,
                 "RELIABLE" if 0<=age<=max_age else "UNKNOWN")
    return ContextSnapshot(now,q)

def to_dict(context):
    return asdict(context)
