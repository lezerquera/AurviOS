"""PSI and bounded same-window device/PID evidence for the existing Senses heartbeat."""
import math, os, re, time
from pathlib import Path
MAX_PROC=512
SCAN_BUDGET=.025
MIN_INTERVAL=20
MAX_INTERVAL=55

def psi(proc, resource, kind):
    try:
        row,=[x.split()[1:] for x in (proc/'pressure'/resource).read_text().splitlines()
              if x.split()[:1]==[kind]]
        fields=dict(x.split('=',1) for x in row)
        avg,total=float(fields['avg10']),int(fields['total'])
        if not math.isfinite(avg) or not 0<=avg<=100 or total<0: return None
        return avg,total
    except (OSError,ValueError,KeyError):
        return None

def block(proc, sysfs):
    out={}
    try:
        with (proc/'diskstats').open() as f:
            for i,line in enumerate(f):
                if i>=128: break
                v=line.split()
                if len(v)<14 or not re.fullmatch(r'(sd[a-z]+|nvme\d+n\d+|vd[a-z]+|mmcblk\d+|xvd[a-z]+)',v[2]): continue
                # Avoid counting the same I/O again via partitions, dm, or md.
                diskseq=sysfs.joinpath(v[2],'diskseq')
                seq=diskseq.read_text().strip()
                if not seq.isdigit(): continue
                fields=tuple(int(v[x]) for x in (5,9,12,13))
                if min(fields)<0:continue
                out[(v[0],v[1],v[2],seq)]=fields
    except (OSError,ValueError):
        pass
    return out

def pids(proc,uid,deadline):
    out={};denied=0;truncated=False
    def identity(p):
        raw=(p/'stat').read_text()
        name,tail=raw[raw.find('(')+1:].rsplit(')',1)
        start=int(tail.split()[19])
        return start,''.join(c for c in name if c.isprintable())[:48]
    with os.scandir(proc) as entries:
        for i,e in enumerate(entries):
            if i>=MAX_PROC or time.monotonic()>=deadline:
                truncated=True;break
            if not e.name.isascii() or not e.name.isdigit():continue
            try:
                p=Path(e.path)
                if p.stat().st_uid != uid:continue
                before,name=identity(p)
                values=dict(x.split(':',1) for x in (p/'io').read_text().splitlines())
                read,write=int(values['read_bytes']),int(values['write_bytes'])
                after,_=identity(p)
                if before==after and min(read,write)>=0:out[(int(e.name),before)]=(name,read,write)
            except PermissionError:denied+=1
            except (OSError,ValueError,KeyError,IndexError):continue
    return out,denied,truncated

def ranked(old,new,seconds):
    before,after=old['devices'],new['devices']
    devices=[]
    for k in before.keys() & after.keys():
        r,w,ms,q=(b-a for a,b in zip(before[k],after[k]))
        if min(r,w,ms,q)<0 or not (ms or r or w or q):continue
        devices.append(dict(device=k[2],device_identity=':'.join(k),completed_sectors=r+w,read_mib=round(r/2048,2),write_mib=round(w/2048,2),
                            busy_pct=round(min(100,ms/(10*seconds)),1),mean_queue=round(q/(1000*seconds),2)))
    before,after=old['pids'][0],new['pids'][0]
    processes=[]
    for k in before.keys() & after.keys():
        name,r1,w1=before[k];name2,r2,w2=after[k]
        if name!=name2 or min(r2-r1,w2-w1)<0 or not (r2-r1 or w2-w1):continue
        processes.append(dict(name=name,pid=k[0],start=k[1],read_mib=round((r2-r1)/2**20,2),
                              write_mib=round((w2-w1)/2**20,2)))
    return dict(devices=sorted(devices,key=lambda x:x['mean_queue'],reverse=True)[:3],
                processes=sorted(processes,key=lambda x:x['read_mib']+x['write_mib'],reverse=True)[:4],
                process_scope='own_uid_only', denied=old['pids'][1]+new['pids'][1],
                truncated=old['pids'][2] or new['pids'][2],seconds=round(seconds,1))

class ResourceProbe:
    def __init__(self, proc=Path('/proc'), sysfs=Path('/sys/block'), uid=None, clock=None):
        self.proc,self.sysfs=proc,sysfs
        self.uid=os.getuid() if uid is None else uid
        self.clock=clock or (lambda:time.clock_gettime(time.CLOCK_BOOTTIME))
        self.last=None
        self.hot={'io':False,'memory':False}
    def sample(self, force_detail=False):
        now=self.clock()
        measures={r:psi(self.proc,r,k) for r,k in (('io','full'),('memory','some'),('cpu','some'))}
        io_some=measures['io_some']=psi(self.proc,'io','some')
        # Runnable CPU work can hide I/O stalls in PSI full. Collect evidence, not a warning,
        # when PSI some shows that a substantial subset of tasks is waiting.
        need=bool(force_detail or self.hot['io'] or (measures['io'] and measures['io'][0]>=5)
                  or (io_some and io_some[0]>=12))
        snap={'time':now,'measures':measures,'devices':block(self.proc,self.sysfs) if need else {},
              'pids':pids(self.proc,self.uid,time.monotonic()+SCAN_BUDGET) if need else ({},0,False)}
        old=self.last;self.last=snap
        dt=now-old['time'] if old else 0
        valid=MIN_INTERVAL<=dt<=MAX_INTERVAL
        result={'observed_boottime':now,'interval_seconds':round(dt,1) if valid else None,'signals':{},'edges':[]}
        if valid and old['devices'] and snap['devices']:
            result['io_detail']=ranked(old,snap,dt)
        for r,row in measures.items():
            prior=old['measures'].get(r) if valid else None
            pct=(row[1]-prior[1])/(10000*dt) if row and prior else None
            if pct is not None and not 0<=pct<=101:pct=None
            state='unknown'
            if pct is not None:
                hi=5 if r=='io' else 3
                if row[0]>=hi and pct>=hi:state='high'
                elif row[0]<1 and pct<1:state='low'
                else:state='intermediate'
            result['signals'][r]={'state':state,'short_pct':row[0] if row else None,
                                   'interval_pct':round(pct,2) if pct is not None else None}
        full,some=result['signals']['io'],result['signals']['io_some']
        devices=(result.get('io_detail') or {}).get('devices',[])
        # PSI full can be masked by independent CPU work. PSI some plus
        # concurrent queue evidence still proves tasks are waiting for I/O.
        if (full['state']!='high' and some['short_pct'] is not None and some['short_pct']>=20
                and some['interval_pct'] is not None and some['interval_pct']>=20
                and any(x['mean_queue']>=0.5 and x['busy_pct']>=40 for x in devices)):
            full.update(state='high',basis='io_some_and_device_queue',interval_pct=some['interval_pct'])
        elif full['state']=='high':
            full['basis']='io_full'
        elif full['state']=='low' and (some['interval_pct'] is None or some['interval_pct']>=3):
            full['state']='intermediate'
        # Each sample already references its immediately preceding endpoint.
        # Preserve the adjacent high result without additional reads or edges.
        full_high = full.get('basis') == 'io_full' and full['state'] == 'high'
        full['adjacent_high'] = bool(full_high and valid and old.get('full_high'))
        snap['full_high'] = full_high
        # Pressure is detection, not permission to interrupt. A real queue with
        # no completed sectors across two consecutive comparable windows is
        # distinct from a slow but progressing copy. Stable diskseq identity.
        full_severe = bool(full_high and full.get('interval_pct',0)>=40 and full.get('short_pct',0)>=40)
        full['adjacent_severe'] = bool(full_severe and valid and old.get('full_severe'))
        snap['full_severe'] = full_severe
        stalled = {d['device_identity'] for d in devices if d['completed_sectors']==0
                   and d['mean_queue']>=0.5 and d['busy_pct']>=40}
        confirmed = stalled.intersection(old.get('stalled_devices',set())) if valid else set()
        snap['stalled_devices'] = stalled
        result['io_consequence'] = {'coverage': bool(valid and result.get('io_detail') and devices),
                                   'stalled_candidates': len(stalled),
                                   'stalled_confirmed': len(confirmed),
                                   'progress_observed': any(d['completed_sectors']>0 for d in devices)}
        for r in self.hot:
            state=result['signals'][r]['state']
            if state in ('high','low'):
                hot=state=='high'
                if hot!=self.hot[r]:result['edges'].append(r)
                self.hot[r]=hot
        return result
