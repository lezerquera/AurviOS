#!/usr/bin/env python3
"""Standalone read-only process trend prototype; no integration or notifications."""
import argparse, json, os, re, time
from pathlib import Path
from statistics import median

MIB=1024*1024
MAX_GAP=540

def desktop_hint(cgroup, applications):
    # Accept only an exact installed desktop ID from the user's app unit.
    # The result describes membership, not ownership of a window.
    for line in cgroup.splitlines():
        if not line.startswith('0::'):
            continue
        for component in reversed(line[3:].split('/')):
            match = re.fullmatch(r'app-([a-zA-Z0-9_.-]{1,120}?)(?:-[0-9a-f]{6,}|@[0-9a-zA-Z_]+)\.(?:scope|service)', component)
            if match and (applications/(match[1]+'.desktop')).is_file():
                return match[1]
    return None


def memory_detail(row):
    def mib(key):
        value = row.get(key)
        return round(value / MIB, 2) if type(value) is int and value >= 0 else None
    private, pss = mib('private'), mib('pss')
    return dict(private_mib=private, pss_mib=pss,
                shared_pss_mib=(round(pss-private, 2) if private is not None and pss is not None
                                and pss >= private else None),
                swap_mib=mib('swap'), swap_pss_mib=mib('swap_pss'))


def sample(pid, proc=Path('/proc'), applications=Path('/usr/share/applications')):
    p=proc/str(pid)
    def group_snapshot():
        try:
            with (p/'cgroup').open() as file:
                data = file.read(8193)
            return data if len(data) <= 8192 else ''
        except OSError:
            return ''

    try:
        def stat():
            s=(p/'stat').read_text(); return s[s.rindex(')')+2:].split()
        before=stat(); d={}
        group=group_snapshot()
        for line in (p/'smaps_rollup').read_text().splitlines():
            k,_,v=line.partition(':')
            if k in ('Pss','Private_Dirty','Private_Clean','Swap','SwapPss'):
                fields=v.split()
                if len(fields)==2 and fields[1]=='kB' and fields[0].isdigit():
                    d[k]=int(fields[0])*1024
        same_group=bool(group and group==group_snapshot())
        after=stat()
        if before[19]!=after[19] or not {'Pss','Private_Dirty','Private_Clean'}<=d.keys(): return None
        return {'pid':pid,'start_ticks':int(before[19]),'boot_id':(proc/'sys/kernel/random/boot_id').read_text().strip(),'t':time.clock_gettime(time.CLOCK_BOOTTIME),'pss':d['Pss'],'private':d['Private_Dirty']+d['Private_Clean'],
                'swap':d.get('Swap'),'swap_pss':d.get('SwapPss'),
                'desktop_id':desktop_hint(group,applications) if same_group else None}
    except (OSError,ValueError,IndexError): return None

def assess(rows):
    if len(rows)<5: return {'status':'insufficient','reason':'need_five_samples'}
    rows=rows[-7:]; ids={(r['boot_id'],r['pid'],r['start_ticks']) for r in rows}
    gaps=[b['t']-a['t'] for a,b in zip(rows,rows[1:])]
    if len(ids)!=1 or any(not 240<=g<=MAX_GAP for g in gaps): return {'status':'insufficient','reason':'identity_or_cadence'}
    minutes=(rows[-1]['t']-rows[0]['t'])/60
    out={}
    for key in ('pss','private'):
        vals=[r[key]/MIB for r in rows]; diffs=[b-a for a,b in zip(vals,vals[1:])]
        net=vals[-1]-vals[0]; slope=median([(vals[j]-vals[i])/((rows[j]['t']-rows[i]['t'])/60) for j in range(1,len(rows)) for i in range(j)])
        out[key]={'growth_mib':round(net,2),'rate_mib_min':round(slope,2),'positive_intervals':sum(d>2 for d in diffs),'baseline_mib':round(vals[0],2)}
    def growing(k):
        v=out[k]; return v['growth_mib']>=max(64,v['baseline_mib']*.20) and v['rate_mib_min']>=2 and v['positive_intervals']>=len(rows)-2
    return {'status':'sustained_growth' if growing('pss') and growing('private') else 'no_sustained_growth','minutes':round(minutes,2),'evidence':out,'interpretation':'Growth is not proof of a leak; investigate workload.'}

def main():
    p=argparse.ArgumentParser(); p.add_argument('--pid',type=int,required=True);p.add_argument('--history',type=Path,required=True);a=p.parse_args()
    if a.pid<=0: p.error('positive PID required')
    r=sample(a.pid)
    if r is None: print(json.dumps({'status':'unknown','reason':'process_or_measurement_unavailable'}));return 1
    try: rows=json.loads(a.history.read_text()) if a.history.exists() else []
    except (OSError,ValueError): print('Invalid history; not overwritten');return 1
    if not isinstance(rows,list): return 1
    identity=lambda x:(x['boot_id'],x['pid'],x['start_ticks'])
    if rows and (identity(rows[-1])!=identity(r) or r['t']-rows[-1]['t']>MAX_GAP): rows=[]
    if rows and r['t']-rows[-1]['t']<240: print(json.dumps({'status':'too_soon'}));return 0
    rows=(rows+[r])[-7:]; a.history.parent.mkdir(parents=True,exist_ok=True)
    import tempfile
    fd,name=tempfile.mkstemp(dir=a.history.parent,prefix='.process-lab-')
    try:
        with os.fdopen(fd,'w') as f: json.dump(rows,f)
        os.replace(name,a.history)
    finally:
        if os.path.exists(name): os.unlink(name)
    print(json.dumps(assess(rows),ensure_ascii=False));return 0
if __name__=='__main__': raise SystemExit(main())
