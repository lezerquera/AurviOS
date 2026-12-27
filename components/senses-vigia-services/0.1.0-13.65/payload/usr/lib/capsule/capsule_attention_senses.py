"""Read-only Senses v1 -> existing Attention Context. No providers or delivery.

Signal.freshness remains numeric seconds (CLOCK_BOOTTIME age for Senses).
An unchanged event-driven state may be old but current under a valid writer
lease. Do not apply the quiet-hours max_age to continuously subscribed facts.
"""
from dataclasses import replace
import math
import re
import time
from capsule_attention_context import Signal

VERSION = 'senses_context_v1'
PHASE = 'POST_SENSES_CONTEXT'
NAMES = {
    'locked': ('session.locked', 'session_locked'),
    'idle': ('input.idle_threshold', 'input_idle'),
    'input_resumed': ('input.resumed', 'input_resumed'),
    'sleep_state': ('system.sleeping', 'system_sleeping'),
    'system_resumed': ('system.resumed', 'system_resumed'),
    'media': ('media.playback', 'media'),
}

def finite(value):
    return type(value) in (int,float) and math.isfinite(value) and value >= 0

def reason_code(reason, default='UNKNOWN'):
    return reason if isinstance(reason,str) and re.fullmatch(r'[A-Z0-9_]{1,80}',reason) else default

def unavailable(base, reason='SENSES_UNAVAILABLE'):
    reason=reason_code(reason)
    context=replace(base,captured_at=None,**{field:Signal() for _,field in NAMES.values()})
    metadata={'context_source':'senses_v1','context_version':VERSION,'context_phase':PHASE,
              'context_epoch':None,'context_valid':False,'context_unknown_reason':reason}
    for key in NAMES:
        metadata[key]={'value':None,'quality':'UNKNOWN','source_quality':'UNKNOWN','freshness':'UNKNOWN',
                       'age_seconds':None,'observed_at':None,'source':'unknown',
                       'epoch':None,'generation':None,'unknown_reason':reason}
    return context,metadata

def adapt_snapshot(base, data, *, boottime, boot):
    """Pure transformation; caller must use the canonical Senses reader for liveness."""
    context,metadata=unavailable(base)
    try:
        if not isinstance(data,dict) or data.get('version')!=1:
            return unavailable(base,'SNAPSHOT_SCHEMA')
        epoch=data.get('epoch')
        if not isinstance(epoch,str) or not 1<=len(epoch)<=64:
            return unavailable(base,'EPOCH_INVALID')
        if data.get('boot_id')!=boot: return unavailable(base,'BOOT_MISMATCH')
        written=data.get('written_boottime'); lease=data.get('lease_until_boottime')
        if not finite(boottime) or not finite(written) or not finite(lease) or not written<=boottime<lease:
            return unavailable(base,'LEASE_INVALID')
        if type(data.get('writer_pid')) is not int or data['writer_pid']<=0:
            return unavailable(base,'WRITER_UNAVAILABLE')
        observations=data.get('observations')
        if not isinstance(observations,dict): return unavailable(base,'SNAPSHOT_SCHEMA')
        metadata['context_epoch']=epoch
        signals={}; times={}
        for key,(sense,field) in NAMES.items():
            o=observations.get(sense,{})
            if not isinstance(o,dict): o={}
            source=o.get('source')
            if not isinstance(source,str) or len(source)>160: source='unknown'
            observed=o.get('observed_at'); mono=o.get('observed_boottime'); generation=o.get('generation')
            quality=o.get('quality'); freshness=o.get('freshness')
            reason=None; value=o.get('value')
            if o.get('version')!=1 or o.get('sense')!=sense: reason='OBSERVATION_SCHEMA'
            elif o.get('epoch')!=epoch or o.get('boot_id')!=boot: reason='EPOCH_MISMATCH'
            elif type(generation) is not int or generation<0: reason='GENERATION_INVALID'
            elif not finite(observed) or not finite(mono) or not mono<=written<=boottime: reason='TIMESTAMP_INVALID'
            elif quality!='KNOWN' or freshness!='FRESH': reason=reason_code(o.get('unknown_reason'),'STALE_OR_UNKNOWN')
            elif o.get('valid_until_boottime') is not None and (
                not finite(o['valid_until_boottime']) or boottime>=o['valid_until_boottime']): reason='EVIDENCE_EXPIRED'
            elif key=='media':
                value=value.get('state') if isinstance(value,dict) else None
                if value not in ('PLAYING','PAUSED','STOPPED'): reason='MEDIA_UNKNOWN'
            elif type(value) is not bool or (key.endswith('resumed') and value is not True): reason='VALUE_INVALID'
            age=boottime-mono if finite(mono) and mono<=boottime else None
            signals[field]=Signal(value if reason is None else None,source,
                                  observed if finite(observed) else None,age,'RELIABLE' if reason is None else 'UNKNOWN')
            metadata[key]={'value':value if reason is None else None,'quality':signals[field].quality,
                           'source_quality':quality if quality in ('KNOWN','PARTIAL','UNKNOWN') else 'UNKNOWN',
                           'freshness':freshness if freshness in ('FRESH','STALE','UNKNOWN') else 'UNKNOWN',
                           'age_seconds':age,'observed_at':observed if finite(observed) else None,
                           'source':source,'epoch':o.get('epoch') if o.get('epoch')==epoch else None,
                           'generation':generation if type(generation) is int and generation>=0 else None,
                           'unknown_reason':reason}
            times[key]=mono if finite(mono) else None
        def invalidate(key, reason):
            field=NAMES[key][1]
            signals[field]=replace(signals[field],value=None,quality='UNKNOWN')
            metadata[key].update(value=None,quality='UNKNOWN',freshness='STALE',unknown_reason=reason)
        sleep=signals['system_sleeping']
        valid=sleep.quality=='RELIABLE' and sleep.value is False
        if not valid:
            cause='SYSTEM_SLEEPING' if sleep.value is True else 'SLEEP_CONTEXT_UNKNOWN'
            for key in ('locked','idle','input_resumed','media','system_resumed'): invalidate(key,cause)
        else:
            # The latest verified false sleep state survives the brief resume pulse.
            # All other used state must have been observed after that resume/requery.
            barrier=times['sleep_state']
            if signals['system_resumed'].quality=='RELIABLE':
                if metadata['system_resumed']['generation']!=metadata['sleep_state']['generation']:
                    valid=False; cause='RESUME_GENERATION_MISMATCH'
                else: barrier=max(barrier,times['system_resumed'])
            for key in ('locked','idle','input_resumed','media'):
                if metadata[key]['quality']=='RELIABLE' and times[key]<barrier:
                    invalidate(key,'PRE_RESUME_EVIDENCE')
            if signals['input_resumed'].quality=='RELIABLE' and signals['input_idle'].quality=='RELIABLE':
                if metadata['idle']['generation']!=metadata['input_resumed']['generation']:
                    invalidate('idle','GENERATION_MISMATCH')
                elif times['idle']<times['input_resumed'] and signals['input_idle'].value is not False:
                    invalidate('idle','PRE_INPUT_RESUME_EVIDENCE')
        metadata.update(context_valid=valid,context_unknown_reason=None if valid else cause)
        return replace(base,captured_at=base.captured_at if valid else None,**signals),metadata
    except (TypeError,ValueError,KeyError,AttributeError,OverflowError):
        return unavailable(base,'SNAPSHOT_INVALID')

def read_context(base, directory=None):
    """No subprocess, D-Bus, service start or writes. Canonical reader validates lock/lease."""
    try:
        from capsule_senses import Store, DEFAULT_DIR, boot_id
        data=Store(DEFAULT_DIR if directory is None else directory).read()
        return adapt_snapshot(base,data,boottime=time.clock_gettime(time.CLOCK_BOOTTIME),boot=boot_id())
    except Exception:
        return unavailable(base,'SENSES_READ_FAILED')

def signature_context(metadata):
    """Exclude ages/timestamps; retain changes in quality, epoch and generation."""
    return {**{k:metadata[k] for k in ('context_source','context_version','context_phase','context_epoch','context_valid','context_unknown_reason')},
            'signals':{k:{f:metadata[k][f] for f in ('value','quality','source_quality','freshness','epoch','generation','unknown_reason')} for k in NAMES}}
