#!/usr/bin/env python3
"""Create payload-equivalent unsigned local packages from signed public baselines + exact overlay.

Default verifies only; --write emits local tar.zst files in a new directory.
Does not install, sign, publish, or copy private laboratory metadata.
"""
import argparse,copy,gzip,hashlib,io,json,pathlib,subprocess,tarfile
D=pathlib.Path(__file__).resolve().parent
PLAN=json.loads((D/'PLAN-PUBLIC-SOURCE.json').read_text())['packages']
MEMBERS=json.loads((D/'PACKAGE-MEMBERS-PUBLIC.json').read_text())
FPR='2A5F8A0F8707572492AB7F12E0F821DF4A5AA33E'
EPOCH=1798861542
def sha(b):return hashlib.sha256(b).hexdigest()
def req(ok,msg):
    if not ok:raise ValueError(msg)
def rel(n):
    p=pathlib.PurePosixPath(n)
    req(n and not p.is_absolute() and '..' not in p.parts and '\\' not in n,'Unsafe relative path')
    return p
def read_package(p):
    result={}
    with subprocess.Popen(['zstd','-qdc',str(p)],stdout=subprocess.PIPE) as z:
        with tarfile.open(fileobj=z.stdout,mode='r|') as f:
            for m in f:
                n=m.name.rstrip('/')
                req(n not in result and m.uid==m.gid==0,'Unexpected archive metadata')
                rel(n)
                req(m.isfile() or m.isdir() or m.issym(),'Unsafe member type')
                b=f.extractfile(m).read() if m.isfile() else None
                result[n]=(m,b)
        req(z.wait()==0,'Decompression failed')
    return result
def entry(n,d,b=None):
    m=tarfile.TarInfo(n); m.mode=d['mode'];m.uid=m.gid=0;m.uname=m.gname='root';m.mtime=d['mtime'];m.size=len(b) if b is not None else 0
    m.type=tarfile.REGTYPE if d['type']=='file' else tarfile.DIRTYPE if d['type']=='dir' else tarfile.SYMTYPE
    if m.issym():m.linkname=d['target']
    return m,b
def meta_entry(n,b,epoch=EPOCH):return entry(n,{'type':'file','mode':0o644,'mtime':epoch},b)
def escape(s):return ''.join(chr(n) if 33<=n<=126 and n not in (35,92) else '\\%03o'%n for n in s.encode())
def mtree(e):
    lines=['#mtree']
    for k,(m,b) in sorted(e.items()):
        s='./'+escape(k)+' type='+('link' if m.issym() else 'dir' if m.isdir() else 'file')+f' uid=0 gid=0 mode={m.mode:o} time={int(m.mtime)}.0'
        if m.issym():s+=' link='+escape(m.linkname)
        if b is not None:s+=f' size={len(b)} sha256digest={sha(b)}'
        lines.append(s)
    return gzip.compress(('\n'.join(lines)+'\n').encode(),mtime=0)
def write(e,out,epoch):
    e['.MTREE']=meta_entry('.MTREE',mtree(e),epoch)
    with subprocess.Popen(['zstd','-q','-19','-T1','-o',str(out)],stdin=subprocess.PIPE) as z:
        with tarfile.open(fileobj=z.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
            for k,(m,b) in sorted(e.items(),key=lambda kv:(not kv[0].startswith('.'),kv[0])):
                t.addfile(m,io.BytesIO(b) if b is not None else None)
        z.stdin.close()
        req(z.wait()==0,'Compression failed')
def main():
    a=argparse.ArgumentParser(description=__doc__)
    a.add_argument('base_dir',type=pathlib.Path);a.add_argument('public_keyring',type=pathlib.Path)
    a.add_argument('overlay',type=pathlib.Path,help='complete prepare-source-overlay.py output with all generated outputs supplied')
    a.add_argument('output',type=pathlib.Path);a.add_argument('--write',action='store_true')
    x=a.parse_args();req(not x.output.exists(),'Output must not exist')
    if x.write:x.output.mkdir()
    for pkg,info in sorted(PLAN.items()):
        orig={}
        if info['base_file']:
            p=x.base_dir/rel(info['base_file'])
            req(sha(p.read_bytes())==info['base_sha'],'Base hash mismatch '+pkg)
            r=subprocess.run(['gpgv','--status-fd','1','--keyring',str(x.public_keyring.resolve()),str(p)+'.sig',str(p)],capture_output=True,text=True,check=True)
            req('[GNUPG:] VALIDSIG '+FPR+' ' in r.stdout,'Base signature mismatch '+pkg)
            orig=read_package(p)
        plan=MEMBERS[pkg];new={};owned=x.overlay/rel(pkg)
        actual={str(p.relative_to(owned)) for p in owned.rglob('*') if p.is_file()} if owned.exists() else set()
        expected={n for n in plan['members'] if n in info['changed_payload_sha256']}
        if not info['base_file']:expected={n for n,d in plan['members'].items() if d['type']=='file'}
        req(actual==expected,'Overlay paths mismatch '+pkg)
        for n,d in plan['members'].items():
            rel(n);b=None
            if d['type']=='file':
                if n in expected:b=(owned/rel(n)).read_bytes()
                else:
                    req(n in orig and orig[n][0].isfile(),'No public baseline source '+pkg+'/'+n)
                    b=orig[n][1]
                req(sha(b)==d['sha256'],'Payload hash mismatch '+pkg+'/'+n)
            elif d['type']=='link':
                req(n in orig and orig[n][0].issym() and orig[n][0].linkname==d['target'],'Link not present in public baseline '+pkg+'/'+n)
            new[n]=entry(n,d,b)
        if x.write:
            # Metadata is deliberately clean/public, not inherited laboratory packager/build identifiers.
            size=sum(len(b) for n,(m,b) in new.items() if b is not None and not n.startswith('.'))
            epoch=plan['build_epoch']
            fields=plan['metadata_fields']+[['builddate',str(epoch)],['packager','AurviOS source rebuild (local unsigned)'],['size',str(size)]]
            pi=('\n'.join(k+' = '+v for k,v in fields)+'\n').encode()
            bi=('format = 2\npkgname = '+pkg+'\npkgbase = '+pkg+'\npkgver = '+info['version']+'\npkgarch = '+dict(plan['metadata_fields'])['arch']+'\npkgbuild_sha256sum = '+sha(pathlib.Path(__file__).read_bytes())+'\nbuildtool = aurvios-public-source-rebuild\nbuildtoolver = 1\npackager = AurviOS source rebuild (local unsigned)\nbuilddate = '+str(epoch)+'\n').encode()
            new['.PKGINFO']=meta_entry('.PKGINFO',pi,epoch);new['.BUILDINFO']=meta_entry('.BUILDINFO',bi,epoch)
            write(new,x.output/rel(plan['package']),epoch)
        print('PAYLOAD/MODES/LINKS VERIFIED',pkg,len(new))
    print('8/8 plans verified. Archive SHA equivalence not asserted; no signing/install.')
if __name__=='__main__':main()
