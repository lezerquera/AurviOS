#!/usr/bin/env python3
"""Bounded, user-owned process discovery and shadow evidence. No actions."""
import argparse, fcntl, json, os, tempfile, time
from pathlib import Path
from process_lab import sample, assess, MIB, MAX_GAP

MAX_SCAN=2048
MAX_TRACK=16
MAX_READ=8
MIN_RSS=32*MIB
GROWTH=8*MIB
MAX_GROUP=3
BUDGET_SECONDS=2.0

def discover(proc=Path('/proc'), uid=None, deadline=None):
    uid=os.getuid() if uid is None else uid
    found={}; scanned=0; unavailable=0; truncated=False
    with os.scandir(proc) as entries:
        for e in entries:
            if not e.name.isdecimal(): continue
            if scanned>=MAX_SCAN or (deadline is not None and time.monotonic()>=deadline): truncated=True; break
            scanned+=1
            try:
                if e.stat().st_uid!=uid: continue
                p=Path(e.path); s=(p/'stat').read_text(); end=s.rindex(')'); fields=s[end+2:].split()
                if fields[0] in ('Z','X'): continue
                rss=max(0,int(fields[21]))*os.sysconf('SC_PAGE_SIZE')
                try: group=os.readlink(p/'exe')
                except OSError: group='comm:'+s[s.index('(')+1:end]
                pid=int(e.name); start=int(fields[19]); found[f'{pid}:{start}']={'pid':pid,'start_ticks':start,'rss':rss,'group':group,'name':s[s.index('(')+1:end][:80]}
            except (OSError,ValueError,IndexError): unavailable+=1
    return found, {'scanned':scanned,'unavailable':unavailable,'truncated':truncated}

def choose(found, previous, tracks, last_seen=None):
    last_seen=last_seen or {}
    eligible=[k for k,v in found.items() if v['rss']>=MIN_RSS or k in tracks]
    def growth(k): return found[k]['rss']-previous.get(k,found[k]['rss'])
    def group(k): return found[k].get('group',k)
    selected=[]; counts={}
    def add(keys, limit=MAX_READ):
        added=0
        for k in keys:
            g=group(k)
            if len(selected)>=MAX_READ or added>=limit: break
            if k in selected or counts.get(g,0)>=MAX_GROUP: continue
            selected.append(k); counts[g]=counts.get(g,0)+1; added+=1
    # Hold an incomplete cohort until it has evidence. Keep confirmed growth under observation.
    active=[k for k in eligible if k in tracks and tracks[k].get('rows')]
    urgent=[k for k in active if assess(tracks[k]['rows'])['status']=='sustained_growth']
    unfinished=[k for k in active if len(tracks[k]['rows'])<5]
    add(sorted(urgent,key=lambda k:growth(k),reverse=True))
    add(sorted(unfinished,key=lambda k:(len(tracks[k]['rows']),growth(k)),reverse=True))
    fresh=[k for k in eligible if k not in tracks]
    add(sorted(fresh,key=lambda k:(growth(k)>=GROWTH,-last_seen.get(k,0),growth(k),found[k]['rss'],k),reverse=True),2)
    add(sorted(active,key=lambda k:(growth(k),found[k]['rss'],k),reverse=True))
    add(sorted(eligible,key=lambda k:(growth(k),found[k]['rss'],k),reverse=True))
    return selected

def cycle(state, found, meta, boot, now, reader=sample, deadline=None):
    if state.get('boot')!=boot: state={}
    old=state.get('tracks',{}); previous=state.get('rss',{})
    if state.get('last') is not None and now-state['last']<240:
        return state, {'status':'too_soon','seconds_since_last':round(now-state['last'],1)}
    if state.get('last') is not None and now-state['last']>MAX_GAP: old={}; previous={}
    tracks={k:v for k,v in old.items() if k in found and 0<=now-v['last_sample']<=MAX_GAP}
    last_seen={k:v for k,v in state.get('last_seen',{}).items() if k in found}
    if meta.get('truncated'):
        return state, {'status':'partial','coverage':meta,'reason':'incomplete_inventory','reads':0,'results':[]}
    selected=choose(found,previous,tracks,last_seen); results=[]; reads=0
    for k in selected:
        if deadline is not None and time.monotonic()>=deadline: break
        v=found[k]; reads+=1; r=reader(v['pid'])
        if r is None or r['start_ticks']!=v['start_ticks'] or r['boot_id']!=boot:
            tracks.pop(k,None); results.append({'pid':v['pid'],'name':v['name'],'status':'unknown'}); continue
        rows=tracks.get(k,{}).get('rows',[])
        if rows and not 240<=r['t']-rows[-1]['t']<=MAX_GAP: rows=[]
        rows=(rows+[r])[-7:]; last_seen[k]=now; tracks[k]={'rows':rows,'last_sample':r['t']}
        results.append({'pid':v['pid'],'start_ticks':v['start_ticks'],'name':v['name'],'group':os.path.basename(v.get('group',v['name'])),'samples':len(rows),**assess(rows)})
    tracks=dict(sorted(tracks.items(),key=lambda kv:kv[1]['last_sample'],reverse=True)[:MAX_TRACK])
    state={'version':1,'boot':boot,'last':now,'rss':{k:v['rss'] for k,v in found.items()},'tracks':tracks,'last_seen':last_seen}
    return state,{'status':'ok','coverage':meta,'owned_visible':len(found),'reads':reads,'tracked':len(tracks),'results':results,'budget_exhausted':reads<len(selected) or bool(meta.get('truncated'))}

def main():
    p=argparse.ArgumentParser(); p.add_argument('--state',type=Path,required=True); a=p.parse_args()
    os.umask(0o077); a.state.parent.mkdir(parents=True,exist_ok=True)
    with a.state.with_suffix('.lock').open('a') as lock:
        try: fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError: print('{"status":"busy"}'); return 1
        begin=time.monotonic()
        try:
            state={}
            if a.state.exists():
                with a.state.open('rb') as f: raw=f.read(1024*1024+1)
                if len(raw)>1024*1024: raise ValueError('state limit')
                state=json.loads(raw)
                if not isinstance(state,dict) or state.get('version')!=1: raise ValueError('invalid state')
            boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip(); now=time.clock_gettime(time.CLOCK_BOOTTIME)
            if state.get('boot') == boot and 0 <= now - state['last'] < 240:
                print('{"status":"too_soon"}')
                return 0
            deadline=begin+BUDGET_SECONDS
            found,meta=discover(deadline=deadline); state,out=cycle(state,found,meta,boot,now,deadline=deadline)
            if out['status']=='ok':
                fd,name=tempfile.mkstemp(dir=a.state.parent,prefix='.scan-')
                try:
                    with os.fdopen(fd,'w') as f:
                        raw = json.dumps(state, allow_nan=False)
                        if len(raw.encode()) > 1024 * 1024:
                            raise ValueError('state limit')
                        f.write(raw)
                    os.replace(name,a.state)
                finally:
                    if os.path.exists(name): os.unlink(name)
            out['duration_ms']=round((time.monotonic()-begin)*1000,2); print(json.dumps(out,ensure_ascii=False)); return 0
        except (OSError,ValueError,TypeError,KeyError,AttributeError,IndexError) as e:
            print(json.dumps({'status':'error','reason':type(e).__name__})); return 1
if __name__=='__main__': raise SystemExit(main())
