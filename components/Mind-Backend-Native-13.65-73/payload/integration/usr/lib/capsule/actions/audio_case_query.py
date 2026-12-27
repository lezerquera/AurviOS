import os,sys,json,re,pwd
from pathlib import Path
from audio_case_session import SessionCases,connect_store
from audio_production_preflight import snapshot
def main(args):
 if os.getuid()==0 or os.environ.get('CAPSULE_ATTACHMENT_TOKEN') or os.environ.get('CAPSULE_OBSERVATION_CONTEXT'):return {'phase':'invalid'}
 if not args:return {'phase':'invalid'}
 home=Path(pwd.getpwuid(os.getuid()).pw_dir)
 root=home/'.local/state/capsule-agent/audio-production'
 if not root.exists():return {'phase':'no_history','history':[]} if args==['history'] else {'phase':'not_found'}
 with connect_store(root) as db:
  cases=SessionCases(db,snapshot,None)
  if args==['history']:return {'phase':'history','history':cases.history()}
  if len(args) not in (2,3) or not re.fullmatch('[a-f0-9]{32}',args[1]):return {'phase':'invalid'}
  if args[0]=='status' and len(args)==2:return cases.status(args[1])
  if args[0]=='feedback' and len(args)==3 and args[2] in ('yes','no','closed','resume'):return cases.feedback(args[1],args[2])
 return {'phase':'invalid'}
if __name__=='__main__':
 try: print(json.dumps(main(sys.argv[1:]),ensure_ascii=False,allow_nan=False))
 except (ValueError,OSError,RuntimeError): print('{"phase":"unavailable"}')
