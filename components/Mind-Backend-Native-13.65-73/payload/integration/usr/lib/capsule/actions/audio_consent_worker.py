"""Private worker of the trusted native consent dialog; no approve CLI."""
import os,sys,stat,json,secrets,select,time
from pathlib import Path
from audio_case_session import SessionCases,SessionDecision,connect_store
from audio_mute_actuator import NativeActuator
from audio_production_preflight import read_runtime
def check_parent(exe,parent):
    if os.getppid()!=parent or parent<=1:raise ValueError('presenter exited')
    expected=Path(exe).stat();actual=Path('/proc',str(parent),'exe').stat()
    if (expected.st_dev,expected.st_ino)!=(actual.st_dev,actual.st_ino):raise ValueError('untrusted presenter')
    if not stat.S_ISFIFO(os.fstat(0).st_mode) or not stat.S_ISFIFO(os.fstat(1).st_mode):raise ValueError('private pipes required')
def send(v):
 print(json.dumps(v,ensure_ascii=False,allow_nan=False),flush=True)
def run(runtime,store,native,presenter,argv,production):
    if len(argv)!=3 or os.getuid()==0:return
    situation,selection,parent_case=argv
    runtime=Path(runtime);presenter=Path(presenter)
    if production and (runtime!=Path('/run/user')/str(os.getuid()) or presenter.stat().st_uid!=0 or presenter.stat().st_mode&0o022 or Path(native).stat().st_uid!=0):raise ValueError('unsafe installation')
    parent=os.getppid();check_parent(presenter,parent)
    reader=lambda:read_runtime(runtime);act=NativeActuator(reader,runtime,native);operator=SessionDecision()
    with connect_store(store) as db:
        cases=SessionCases(db,reader,act,operator)
        plan=cases.prepare(situation,selection,'audio-'+secrets.token_hex(12),parent_case or None)
        send(plan)
        if plan.get('phase')!='pending':return
        if not select.select([sys.stdin],[],[],90)[0]:return
        line=sys.stdin.readline(1025)
        if not line or len(line)>1024:return
        check_parent(presenter,parent)
        # No permission can be supplied in argv. This pipe belongs to the running
        # native consent presenter and only accepts the displayed plan once.
        r=json.loads(line)
        if type(r) is not dict or set(r)!={'operation','digest','decision'} or r['operation']!=plan['operation'] or r['digest']!=plan['digest'] or r['decision'] not in ('approve','deny'):raise ValueError('decision mismatch')
        proof=operator.bind(r['operation'],r['digest'],r['decision'])
        send(cases.decide(r['operation'],r['digest'],r['decision'],proof))
if __name__=='__main__':
    # Fixed packaged entry point. QA uses a separate launcher, never a flag here.
    root=Path('/usr/lib/capsule/actions')
    run(Path('/run/user')/str(os.getuid()),Path.home()/'.local/state/capsule-agent/audio-production',
        root/'audio_mute_native',root/'audio_consent',sys.argv[1:],True)
