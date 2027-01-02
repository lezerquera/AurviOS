#!/usr/bin/env python3
"""AurviOS R2 resolutive three-package incremental rebuild. No install/network/signing.
Usage: python -B rebuild.py PUBLIC_BASE_DIRECTORY NEW_OUTPUT_DIRECTORY
Inputs: exact packages from the signed corrective-01 cut, plan.json, textual diffs + PO.
Produces archives and a hash/payload/dependency manifest; no package is signed here.
"""
from pathlib import Path,PurePosixPath
import copy,hashlib,json,re,subprocess,sys,tarfile,io,gzip
D=Path(__file__).resolve().parent; B=Path(sys.argv[1]); O=Path(sys.argv[2]); O.mkdir(parents=True,exist_ok=False)
plan=json.loads((D/'PLAN.json').read_text()); sha=lambda data:hashlib.sha256(data).hexdigest()
EPOCH=1798822800; META={'.PKGINFO','.MTREE','.BUILDINFO','.INSTALL','.CHANGELOG'}
LINKS={'usr/lib/systemd/system/multi-user.target.wants/capsule-local-update-receipt.service':'../capsule-local-update-receipt.service','usr/lib/systemd/user/graphical-session.target.wants/capsule-local-update-session.service':'../capsule-local-update-session.service'}
LINKS.update({'usr/lib/systemd/user/graphical-session.target.wants/'+x:'../'+x for x in ('capsule-core.service','capsule-senses.service','capsule-vigia.timer')})
def apply(text,delta):
 a=text.decode().splitlines(keepends=True);p=delta.decode().splitlines(keepends=True);assert p[0].startswith('--- ') and p[1].startswith('+++ ')
 out=[];pos=0;i=2
 while i<len(p):
  m=re.match(r'^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@',p[i]);assert m,p[i];c=int(m[2] or 1);n=int(m[4] or 1);start=int(m[1]) if c==0 else int(m[1])-1;i+=1;assert start>=pos;out+=a[pos:start];pos=start;used=made=0
  while i<len(p) and not p[i].startswith('@@ '):
   x=p[i];t=x[0];assert t in ' +-'
   if t in ' -':assert a[pos]==x[1:];pos+=1;used+=1
   if t in ' +':out.append(x[1:]);made+=1
   i+=1
  assert used==c and made==n
 out+=a[pos:];return ''.join(out).encode()
def read(f):
 e={}
 with subprocess.Popen(['zstd','-qdc',str(f)],stdout=subprocess.PIPE) as p:
  with tarfile.open(fileobj=p.stdout,mode='r|') as t:
   for m in t:
    k=m.name.rstrip('/');assert k and not k.startswith('/') and not any(v in ('','.','..') for v in k.split('/')) and '\\' not in k and k not in e
    assert m.uid==0 and m.gid==0 and (m.isfile() or m.isdir() or (m.issym() and LINKS.get(k)==m.linkname)),k
    assert not k.startswith('.') or k in META,k
    e[k]=(copy.copy(m),t.extractfile(m).read() if m.isfile() else None)
  assert p.wait()==0
 for k in e:
  for ancestor in PurePosixPath(k).parents:
   if str(ancestor) in e: assert e[str(ancestor)][0].isdir(),k
 assert '.PKGINFO' in e;return e
def set_file(e,k,data):
 m=copy.copy(e[k][0]) if k in e else tarfile.TarInfo(k);m.size=len(data);m.mtime=EPOCH;m.pax_headers={};e[k]=(m,data)
def mtree_escape(s):return ''.join(chr(n) if 33<=n<=126 and n not in (35,92) else '\\%03o'%n for n in s.encode())
def mtree(e):
 lines=['#mtree']
 for k,(m,d) in sorted(e.items()):
  if k=='.MTREE':continue
  s=f'./{mtree_escape(k)} type={"link" if m.issym() else "dir" if d is None else "file"} uid=0 gid=0 mode={m.mode:o} time={int(m.mtime)}.0'
  if m.issym():s+=f' link={mtree_escape(m.linkname)}'
  if d is not None:s+=f' size={len(d)} sha256digest={sha(d)}'
  lines.append(s)
 return gzip.compress(('\n'.join(lines)+'\n').encode(),mtime=0)
def write(e,f):
 set_file(e,'.MTREE',mtree(e));assert not f.exists()
 with subprocess.Popen(['zstd','-q','-19','-T1','-o',str(f)],stdin=subprocess.PIPE) as p:
  with tarfile.open(fileobj=p.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
   for k,(m,d) in sorted(e.items(),key=lambda x:(not x[0].startswith('.'),x[0])):
    c=copy.copy(m);c.name=k;c.uid=c.gid=0;c.uname=c.gname='root';c.pax_headers={};c.size=len(d) if d is not None else 0;t.addfile(c,io.BytesIO(d) if d is not None else None)
  p.stdin.close();assert p.wait()==0

def inventory(e):return {k:{'sha256':sha(d) if d is not None else None,'mode':m.mode,'link':m.linkname if m.issym() else None,'kind':'link' if m.issym() else 'dir' if m.isdir() else 'file'} for k,(m,d) in e.items() if k not in META}
def info(e):return e['.PKGINFO'][1].decode()
records={}
for name,pkg in plan['packages'].items():
 f=B/pkg['base_name'];assert sha(f.read_bytes())==pkg['base_sha256'];assert sha(Path(str(f)+'.sig').read_bytes())==pkg['base_signature_sha256'];e=read(f);before=inventory(e);orig=info(e);ver=plan['proposed_versions'][name]
 assert f'pkgname = {name}\n' in orig and f'pkgver = {pkg["base_version"]}\n' in orig
 dep=lambda x:[s.removeprefix('depend = ') for s in x.splitlines() if s.startswith('depend = ')];assert dep(orig)==pkg['base_dependencies']
 for r in pkg['changes']:
  k=r['payload_path'];old=e[k][1];assert sha(old)==r['public_sha256']
  if 'diff' in r:
   diff=(D/r['diff']).read_bytes();assert sha(diff)==r['diff_sha256'];new=apply(old,diff)
   if k.endswith('.py'):compile(new,k,'exec')
  else:
   a,b=r['catalog_sources'];pa=(D/a['path']).read_bytes();pb=(D/b['path']).read_bytes();assert sha(pa)==a['sha256'] and sha(pb)==b['sha256'];diff=(D/r['po_diff']).read_bytes();assert sha(diff)==r['po_diff_sha256'] and apply(pa,diff)==pb
   assert sha(subprocess.check_output(['msgfmt','-o','-',str(D/a['path'])]))==sha(old);new=subprocess.check_output(['msgfmt','-o','-',str(D/b['path'])])
  assert sha(new)==r['rebase_sha256'];assert b'history_lab31' not in new and b'aurvi-studio-runtime-qa' not in new
  set_file(e,k,new)
 after=inventory(e);assert before.keys()==after.keys();assert {k for k in before if before[k]!=after[k]}=={r['payload_path'] for r in pkg['changes']}
 size=sum(len(d) for k,(m,d) in e.items() if d is not None and k not in META)
 deps=dict(zip(pkg['base_dependencies'],pkg['proposed_dependencies']));lines=[]
 for l in orig.splitlines():
  if l.startswith('pkgver = '):l='pkgver = '+ver
  elif l.startswith('size = '):l='size = '+str(size)
  elif l.startswith('packager = '):l='packager = AurviOS'
  elif l.startswith('builddate = '):l='builddate = '+str(EPOCH)
  elif l.startswith('depend = '):l='depend = '+deps[l.removeprefix('depend = ')]
  lines.append(l)
 newinfo='\n'.join(lines)+'\n';assert dep(newinfo)==pkg['proposed_dependencies'];assert 'aurvi-studio-' not in newinfo
 # Preserve all inherited license/third-party metadata and notices; source supplement is per-file.
 set_file(e,'.PKGINFO',newinfo.encode()); arch=next(x.removeprefix('arch = ') for x in lines if x.startswith('arch = '));assert arch=='x86_64'
 buildinfo=f'format = 2\npkgname = {name}\npkgbase = {name}\npkgver = {ver}\npkgarch = {arch}\npkgbuild_sha256sum = {sha(Path(__file__).read_bytes())}\nbuildtool = aurvios-r2-resolutive-repack\nbuildtoolver = 1\npackager = AurviOS\nbuilddate = {EPOCH}\n# source-plan-sha256 = {sha((D/"PLAN.json").read_bytes())}\n# original-archive-sha256 = {pkg["base_sha256"]}\n';set_file(e,'.BUILDINFO',buildinfo.encode())
 out=O/f'{name}-{ver}-{arch}.pkg.tar.zst';write(e,out);rr=read(out);assert inventory(rr)==after and info(rr)==newinfo;assert {k:rr[k][1] for k in META if k in rr and k in ('.INSTALL','.CHANGELOG')}=={k:e[k][1] for k in META if k in e and k in ('.INSTALL','.CHANGELOG')}
 records[name]={'version':ver,'archive':out.name,'archive_sha256':sha(out.read_bytes()),'base_name':f.name,'base_sha256':pkg['base_sha256'],'base_version':pkg['base_version'],'base_files':before,'files':after,'dependencies':dep(newinfo),'changes':pkg['changes']}
 print(name,out.name,records[name]['archive_sha256'],len(pkg['changes']),'exact delta paths')
(O/'MANIFEST.json').write_text(json.dumps(records,indent=2,sort_keys=True)+'\n')
