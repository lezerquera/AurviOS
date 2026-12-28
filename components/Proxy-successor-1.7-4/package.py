#!/usr/bin/env python3
"""Create the 1.7-4 release packaging from reviewed independent sources.
No keys, old package, external or private directories are used.
"""
from pathlib import Path
import hashlib,tarfile,io,gzip,subprocess as sp,sys
S=Path(__file__).resolve().parent
EPOCH=1798411800
def sha(b):return hashlib.sha256(b).hexdigest()
refs={
 'capsuleproxy.cpp':'3be54ca964fc573e08e20be9d6c9565384ec31b7cadc50f1632335af43a6abb4',
 'style.json':'69458e7dde3db7f092757cde84b35e3f6e6056831b0232e4b7048f351ef95e0e',
 '60-capsule-estilo.conf':'6eb99514ed692acf21f3ed659f4e2f2697084a1194b7cbbacc662752b11e9f41',
 'build.sh':'4d69e7ced257c122f579f18bbd7c2b0efd0d4cbf8509c7f46807b40046dbcea4',
 'CMakeLists.txt':'6fa2c6870215e71a52bee87413c3a5d86d5a3e24b200eacc27f413c2844e271c',
 'COPYING':'f741101a09eaf70823b49c6e353f81967953c842289530e18f3eb6934655c2a7',
 'NOTICE':'2efafc5513373b6c860e8fdc8172474a1c9616a426b41bf7811720d3a349a1b4'}
assert len(sys.argv)==3,'usage: package.py libcapsuleproxy.so new-output'
for name,digest in refs.items():assert sha((S/name).read_bytes())==digest,name
elf=Path(sys.argv[1]).read_bytes()
assert sha(elf)=='84fc166147d973eea6dc51a7f1d6cfbb93c9217a06507db1056df15cb788cd7e'
name='capsuleproxy-activo-private';ver='1.7-4'
payload={
 'etc/skel/.config/environment.d/60-capsule-estilo.conf':((S/'60-capsule-estilo.conf').read_bytes(),0o644),
 'usr/lib/qt6/plugins/styles/libcapsuleproxy.so':(elf,0o755),
 f'usr/share/licenses/{name}/COPYING':((S/'COPYING').read_bytes(),0o644),
 f'usr/share/licenses/{name}/NOTICE':((S/'NOTICE').read_bytes(),0o644)}
info=f'''pkgname = {name}
pkgbase = {name}
xdata = pkgtype=pkg
pkgver = {ver}
pkgdesc = AurviOS Proxy independent Qt style successor
url = https://aurvios.org
builddate = {EPOCH}
packager = AurviOS
size = {sum(len(b) for b,m in payload.values())}
arch = x86_64
license = GPL-3.0-or-later
depend = kvantum
depend = qt6-base>=6.12
'''.encode()
build=f'''format = 2
pkgname = {name}
pkgbase = {name}
pkgver = {ver}
pkgarch = x86_64
pkgbuild_sha256sum = {sha(Path(__file__).read_bytes())}
packager = AurviOS direct packaging
builddate = {EPOCH}
builddir = /build/aurvios-proxy
startdir = /build
buildtool = aurvi-direct-moc-g++
buildtoolver = 16.2.1
installed = gcc-16.2.1+r23+gd564253eb6c8-1-x86_64
installed = binutils-2.47-4-x86_64
installed = glibc-2.44+r95+ga19add984c22-1-x86_64
installed = qt6-base-6.12.1-1-x86_64
installed = kvantum-1.1.9-1-x86_64
'''.encode()
files={'.BUILDINFO':(build,0o644),'.PKGINFO':(info,0o644),**payload}
dirs=sorted({str(a) for p in payload for a in Path(p).parents if str(a)!='.'})
lines=['#mtree','/set type=file uid=0 gid=0 mode=644']
for n,(b,m) in sorted(files.items()):lines.append(f'./{n} time={EPOCH}.0 mode={m:o} size={len(b)} sha256digest={sha(b)}')
for n in dirs:lines.append(f'./{n} time={EPOCH}.0 mode=755 type=dir')
files['.MTREE']=(gzip.compress(('\n'.join(lines)+'\n').encode(),mtime=0),0o644)
raw=io.BytesIO()
with tarfile.open(fileobj=raw,mode='w',format=tarfile.USTAR_FORMAT) as t:
 for n in ['.BUILDINFO','.MTREE','.PKGINFO']+dirs+list(payload):
  m=tarfile.TarInfo(n);m.uid=m.gid=0;m.uname=m.gname='root';m.mtime=EPOCH
  if n in dirs:m.type=tarfile.DIRTYPE;m.mode=0o755;t.addfile(m)
  else:b,mode=files[n];m.mode=mode;m.size=len(b);t.addfile(m,io.BytesIO(b))
b=sp.check_output(['zstd','-q','-T1','-12','-c'],input=raw.getvalue())
out=Path(sys.argv[2]);out.mkdir(mode=0o700)
dst=out/f'{name}-{ver}-x86_64.pkg.tar.zst';dst.write_bytes(b)
with tarfile.open(fileobj=io.BytesIO(sp.check_output(['zstd','-qdc',str(dst)]))) as t:
 assert {m.name for m in t.getmembers() if m.isfile()}==set(files)
 for n,(v,mode) in files.items():assert t.extractfile(n).read()==v and t.getmember(n).mode==mode
(out/'SHA256SUMS').write_text(sha(b)+'  '+dst.name+'\n')
print(dst.name,sha(b),len(b))
