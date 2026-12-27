"""Conservative temporal anchors and application identity, no writes."""
import math, os, time
from pathlib import Path


def anchor(boot=None):
    a=time.clock_gettime(time.CLOCK_BOOTTIME); wall=time.time(); b=time.clock_gettime(time.CLOCK_BOOTTIME)
    return {'boot':boot or Path('/proc/sys/kernel/random/boot_id').read_text().strip(), 'mono':(a+b)/2, 'wall':wall, 'uncertainty':(b-a)/2}


def alignment(anchors, boot, now):
    """Only observed continuity; transient clock changes between anchors cannot be excluded."""
    if not 5<=len(anchors)<=7: return False
    try:
        for a in anchors:
            if a['boot']!=boot or not all(type(a[k]) in (int,float) and math.isfinite(a[k]) for k in ('mono','wall','uncertainty')) or not 0<=a['uncertainty']<=0.05: return False
        if not 0<=now-anchors[-1]['mono']<=540:return False
        return all(240<=b['mono']-a['mono']<=540 and abs((b['wall']-a['wall'])-(b['mono']-a['mono']))<=1 for a,b in zip(anchors,anchors[1:]))
    except (KeyError,TypeError,ValueError):return False


def map_sample(t, anchors):
    # No extrapolation across the unobserved history before the first anchor.
    for a in anchors:
        if abs(t-a['mono'])<=15:return a['wall']+(t-a['mono'])
    return None


def identity(pid,start,uid,proc=Path('/proc')):
    """Executable cohort, not guaranteed application instance. No cmdline/env."""
    try:
        p=proc/str(pid)
        def check():
            s=(p/'stat').read_text(); f=s[s.rindex(')')+2:].split()
            return p.stat().st_uid==uid and int(f[19])==start and f[0] not in ('Z','X')
        if not check():return None
        exe=os.readlink(p/'exe'); cg=(p/'cgroup').read_text().splitlines()
        scopes=[x.split(':',2)[2] for x in cg if x.startswith('0::')]
        scope=scopes[0] if len(scopes)==1 and scopes[0].split('/')[-1].startswith('app-') and scopes[0].endswith('.scope') else None
        if not check():return None
        return {'executable':exe,'application_scope':scope,'kind':'application_scope' if scope else 'executable_cohort','key':scope or exe}
    except (OSError,ValueError,IndexError):return None
