"""Minimal Bluetooth Activity projection into the existing incident_events DB.
No raw address, flow title, device path, audio or QA journal stored here.
No reader can authorize, reopen an operation, or publish an alert.
"""
import hashlib,json,math,re
TAG='bluetooth_activity'
ID=re.compile(r'^bluetooth:[a-z]{32}$')
TOKEN=re.compile(r'^[a-f0-9]{32}$')
STATES={'alert','ok','unknown'}
CHOICES={'none','discard','postpone'}
def opaque(value):
    return hashlib.sha256(str(value).encode()).hexdigest()[:32]
def _alias(value):
    # Only product-generated numbered alias, never display name or address.
    return value if isinstance(value,str) and re.fullmatch(r'Auriculares · conexión [1-9][0-9]{0,2}',value) else 'Dispositivo Bluetooth'
def ident(row):
    b=row.get('bluetooth')
    if not isinstance(b,dict) or not isinstance(row.get('id'),str) or not ID.fullmatch(row['id']):return None
    n=b.get('episode')
    if type(n) is not int or not 0<=n<=2**31-1:return None
    return row['id']+':'+str(n)
def _load(db,key):
    res=db.execute('SELECT detail FROM incident_events WHERE incident=? AND state=? ORDER BY rowid DESC LIMIT 1',(key,TAG)).fetchone()
    if not res:return None
    try:
        d=json.loads(res[0])
        return d if isinstance(d,dict) and d.get('key')==key else None
    except (ValueError,TypeError):return None
def _save(db,record,now,old):
    if old:
        # A timestamp alone is never a new durable event.
        fields=('decision','technical','valid_until','revision','retired','boot','session')
        equal=all(record.get(k)==old.get(k) for k in fields if k!='valid_until')
        # Extend observed validity in the same durable event only on meaningful
        # change; no unbounded one-row-per-poll growth.
        if equal and abs(record['valid_until']-old['valid_until'])<30:return
    db.execute('INSERT INTO incident_events(time,incident,state,detail) VALUES(?,?,?,?)',
               (now,record['key'],TAG,json.dumps(record,ensure_ascii=False,separators=(',',':'))))
def remember(db,rows,wall,mono,boot,session):
    """Caller holds Vigía watch lock and DB transaction. Write only previously
    announced or currently visible episodes, never quiet telemetry alone."""
    bt=opaque(boot); st=opaque(session)
    for r in rows:
        if not isinstance(r,dict):continue
        k=ident(r)
        if not k:continue
        b=r['bluetooth'];revision=b.get('revision')
        if type(revision) is not int or not 0<=revision<=2**31-1:continue
        current=_load(db,k)
        # Reducer may advance episode on independently observed recovery.
        closed=b.get('closed_episode')
        if type(closed) is int and 0<=closed<b['episode']:
            oldkey=r['id']+':'+str(closed);old=_load(db,oldkey)
            if old and old.get('boot')==bt and old.get('session')==st:
                result=dict(old,technical='ok' if r.get('status')=='ok' else 'unknown',
                            retired=True,observed_at=wall,valid_until=wall)
                _save(db,result,wall,old)
        if not current and r.get('attention') is not True:continue
        if current and (current.get('boot')!=bt or current.get('session')!=st):continue
        if current and revision<current.get('revision',0):continue
        until=b.get('valid_until_boottime')
        remaining=max(0,min(450,float(until)-mono)) if type(until) in (int,float) and math.isfinite(until) else 0
        tech=r.get('status') if r.get('status') in STATES and remaining>0 else 'unknown'
        choice=b.get('decision')
        if choice not in CHOICES:choice='none'
        # A completed user decision stays recorded even after later recovery.
        if choice=='none' and current:choice=current.get('decision','none')
        record=dict(key=k,alias=current['alias'] if current else _alias(b.get('label')),
                    opened_at=current['opened_at'] if current else wall,
                    observed_at=wall,episode=b['episode'],revision=revision,
                    boot=bt,session=st,decision=choice,technical=tech,
                    valid_until=wall+remaining,retired=r.get('attention') is not True)
        _save(db,record,wall,current)
def read(db,wall,boot,session,limit=32):
    """History is always read-only, even for an episode contemporaneous with
    another active case. No action or current selection can be derived here."""
    out=[];seen=set();bt=opaque(boot);st=opaque(session)
    for (raw,) in db.execute('SELECT detail FROM incident_events WHERE state=? ORDER BY rowid DESC LIMIT 512',(TAG,)):
        try:d=json.loads(raw)
        except (ValueError,TypeError):continue
        if not isinstance(d,dict):continue
        k=d.get('key')
        if not isinstance(k,str) or k in seen:continue
        seen.add(k)
        if not re.fullmatch(r'bluetooth:[a-z]{32}:[0-9]{1,10}',k):continue
        if not TOKEN.fullmatch(str(d.get('boot',''))) or not TOKEN.fullmatch(str(d.get('session',''))):continue
        if not all(type(d.get(x)) in (float,int) and math.isfinite(d[x]) for x in ('opened_at','observed_at','valid_until')):continue
        if type(d.get('episode')) is not int or type(d.get('revision')) is not int:continue
        same=d['boot']==bt and d['session']==st
        valid=same and not d.get("retired",True) and d['observed_at']<=wall<=d['valid_until']
        out.append(dict(key=k,alias=_alias(d.get('alias')),opened_at=d['opened_at'],observed_at=d['observed_at'],
                        episode=d['episode'],revision=d['revision'],decision=d.get('decision') if d.get('decision') in CHOICES else 'none',
                        technical=d.get('technical') if d.get('technical') in STATES else 'unknown',
                        freshness='vigente' if valid else 'histórico; sin evidencia actual',
                        scope='sesión actual' if same else 'sesión o arranque anterior',
                        actions=False,active=False))
        if len(out)>=limit:break
    return out
