#!/usr/bin/env python3
"""Verify signed public baselines and prepare exact changed-source overlay; no installation."""
import argparse,csv,hashlib,json,pathlib,shutil,subprocess
D=pathlib.Path(__file__).resolve().parent
P=json.loads((D/'PLAN-PUBLIC-SOURCE.json').read_text())
FPR='2A5F8A0F8707572492AB7F12E0F821DF4A5AA33E'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def rel(x):
 p=pathlib.PurePosixPath(x)
 if p.is_absolute() or '..' in p.parts or not p.parts:raise ValueError('Unsafe relative path')
 return p
def require(ok,err):
 if not ok:raise ValueError(err)
a=argparse.ArgumentParser(description=__doc__)
a.add_argument('base_dir',type=pathlib.Path,help='directory containing exact signed public base packages')
a.add_argument('public_keyring',type=pathlib.Path,help='official public AurviOS release keyring, no secret key')
a.add_argument('output',type=pathlib.Path,help='new output directory')
a.add_argument('--generated-dir',type=pathlib.Path,help='optional directory with rebuilt files under package/path')
x=a.parse_args()
require(not x.output.exists(),'Output must be new')
for name,d in P['packages'].items():
 if not d['base_file']:continue
 p=x.base_dir/rel(d['base_file'])
 require(sha(p)==d['base_sha'],'Wrong public base '+name)
 r=subprocess.run(['gpgv','--status-fd','1','--keyring',str(x.public_keyring.resolve()),str(p)+'.sig',str(p)],capture_output=True,text=True,check=True)
 require('[GNUPG:] VALIDSIG '+FPR+' ' in r.stdout,'Wrong official signature '+name)
 print('BASE VERIFIED',name)
rows=list(csv.DictReader((D/'SOURCE-MAP.tsv').open(),delimiter='\t'))
for r in rows:
 require(sha(D/rel(r['source_path']))==r['source_sha256'],'Source mismatch '+r['source_path'])
x.output.mkdir()
pending=[]
for r in rows:
 d=x.output/rel(r['package'])/rel(r['payload_path'])
 src=D/rel(r['source_path'])
 if r['source_sha256']!=r['payload_sha256']:
  if not x.generated_dir:
   pending.append((r['package'],r['payload_path'],r['payload_sha256'],r['source_path']))
   continue
  src=x.generated_dir/rel(r['package'])/rel(r['payload_path'])
  if not src.exists():
   pending.append((r['package'],r['payload_path'],r['payload_sha256'],r['source_path']))
   continue
  require(sha(src)==r['payload_sha256'],'Generated output hash mismatch '+r['payload_path'])
 d.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,d)
 d.chmod(int(r['mode'],8))
 require(sha(d)==r['payload_sha256'],'Written payload mismatch '+r['payload_path'])
with (x.output/'GENERATION-PENDING.tsv').open('w') as f:
 w=csv.writer(f,delimiter='\t',lineterminator='\n');w.writerow(['package','payload_path','expected_sha256','editable_source']);w.writerows(pending)
print('OVERLAY SOURCE MAP VERIFIED',len(rows),'paths;',len(pending),'generated files pending. Not a package build.')
