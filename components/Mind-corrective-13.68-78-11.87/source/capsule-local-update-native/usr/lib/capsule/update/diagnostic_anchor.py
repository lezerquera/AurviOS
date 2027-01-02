"""Evidence references for read-only local diagnosis, never authorizations."""
import hashlib,json,re,time,os,stat,tempfile
from pathlib import Path
ID=re.compile(r'[a-f0-9]{32}\Z')
UNIT=re.compile(r'[A-Za-z0-9_:.@\\-]{1,185}\Z',re.ASCII)
# Explicit subject adapters. A new domain supplies a bounded observer and reader,
# not a new control path or a free-form command.
ADAPTERS={'systemd-unit':{'scopes':{'system','user'},'states':{'failed','active','inactive','unknown'}}}
def anchor(case_id,adapter,scope,target,observed_at,state,source,result=''):
    if (not isinstance(case_id,str) or not ID.fullmatch(case_id) or adapter not in ADAPTERS
        or scope not in ADAPTERS[adapter]['scopes'] or state not in ADAPTERS[adapter]['states']
        or not isinstance(target,str) or not UNIT.fullmatch(target) or target.startswith('-')
        or type(observed_at) is not int or not 0<observed_at<=int(time.time())+60
        or source not in ('mind-case','vigia')
        or not isinstance(result,str) or len(result)>80 or not re.fullmatch(r'[a-zA-Z0-9_-]*',result)):
        raise ValueError('invalid diagnostic anchor')
    data=dict(kind='local-diagnostic-anchor-v1',caseId=case_id,adapter=adapter,scope=scope,
         target=target,observedAt=observed_at,state=state,source=source,result=result)
    data['anchorId']=hashlib.sha256(json.dumps(data,sort_keys=True,separators=(',',':')).encode()).hexdigest()
    return data
def valid(value,case_id=None):
    try:
        if type(value) is not dict or case_id is not None and value.get('caseId')!=case_id:return False
        return value==anchor(value['caseId'],value['adapter'],value['scope'],value['target'],value['observedAt'],value['state'],value['source'],value['result'])
    except (KeyError,TypeError,ValueError):return False
def merge_history(case_id,previous,current,maximum=12):
    # Bounded, immutable observations. A later observation cannot overwrite
    # an earlier one; repeated exact IDs are deduplicated. No authority arises.
    rows={}
    for v in [*(previous or []),*(current or [])]:
        if valid(v,case_id):rows[v['anchorId']]=v
    return sorted(rows.values(),key=lambda x:(x['observedAt'],x['anchorId']))[-maximum:]

def with_history(value, rows):
    """Attach only safe, bounded observational references to a case result."""
    value=dict(value)
    clean=merge_history(value.get('sessionId'),[],rows)
    value['diagnosticHistory']=clean
    from aurvios_messages import ui_language
    es=ui_language()=='es'
    text=value.get('summary','').split('\nObservaciones conservadas:',1)[0].split('\nRetained observations:',1)[0]
    if clean:
        text+=('\nObservaciones conservadas: ' if es else '\nRetained observations: ')+ '; '.join(
            f"{a['target']} · "+('fallo observado ' if es else 'observed failure ')+time.strftime('%Y-%m-%d %H:%M:%S',time.localtime(a['observedAt']))
            for a in clean)
    value['summary']=text
    return value

class HistoryStore:
    """User-owned, current-boot evidence only. No plan or repair authorization."""
    def __init__(self,boot,uid=None,path=None):
        self.boot=boot;self.uid=os.getuid() if uid is None else uid
        self.path=Path(path) if path is not None else Path.home()/'.local/state/capsule-agent/diagnostic-case-history-v1.json'
    def _load(self):
        try:
            fd=os.open(self.path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
            with os.fdopen(fd,'rb') as f:
                st=os.fstat(f.fileno())
                if not stat.S_ISREG(st.st_mode) or st.st_uid!=self.uid or st.st_nlink!=1 or stat.S_IMODE(st.st_mode)!=0o600:return {}
                raw=f.read(65537)
            if len(raw)>65536:return {}
            v=json.loads(raw)
            if v.get('boot')!=self.boot or v.get('uid')!=self.uid or type(v.get('cases')) is not dict:return {}
            return {k:merge_history(k,[],a) for k,a in list(v['cases'].items())[-4:] if ID.fullmatch(k) and isinstance(a,list)}
        except (OSError,ValueError,TypeError,AttributeError,RecursionError):return {}
    def read(self,case_id):
        return self._load().get(case_id,[])
    def remember(self,case_id,rows):
        if not isinstance(case_id,str) or not ID.fullmatch(case_id):return []
        cases=self._load()
        values=merge_history(case_id,cases.pop(case_id,[]),rows)
        if not values:return []
        cases[case_id]=values
        while len(cases)>4:del cases[next(iter(cases))]
        try:
            p=self.path.parent;p.mkdir(mode=0o700,parents=True,exist_ok=True)
            st=p.lstat()
            if not stat.S_ISDIR(st.st_mode) or st.st_uid!=self.uid or st.st_mode&0o022:return values
            data=json.dumps(dict(boot=self.boot,uid=self.uid,cases=cases),separators=(',',':')).encode()
            if len(data)>65536:return values
            fd,tmp=tempfile.mkstemp(prefix='.diagnostic-case-',dir=p)
            try:
                with os.fdopen(fd,'wb') as f:f.write(data);f.flush();os.fsync(f.fileno())
                os.replace(tmp,self.path)
            finally:
                try:os.unlink(tmp)
                except FileNotFoundError:pass
        except OSError:pass
        return values
