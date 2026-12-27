from pathlib import Path
import hashlib, tarfile, io, gzip, subprocess, re, sys, json, shlex, stat, os
base=Path(sys.argv[1]); module_file=Path(sys.argv[2]); d=Path(sys.argv[3])
def sha(b): return hashlib.sha256(b).hexdigest()
assert sha(base.read_bytes())=="aa457e729d1308aece6099f7618139d079b0fe7d9cafa19fca83055f8d4c3d37"
assert base.name=="kinfocenter-6.8.4-1-x86_64.pkg.tar.zst"
raw=subprocess.check_output(["zstd","-qdc","--",str(base)])
with tarfile.open(fileobj=io.BytesIO(raw),mode="r:") as t:
    xs=t.getmembers()
    assert len(xs)==len({m.name for m in xs})
    idx={m.name:m for m in xs}
    data={m.name:t.extractfile(m).read() for m in xs if m.isreg()}
rel="usr/lib/qt6/plugins/plasma/kcms/kcm_about-distro.so"
prior=data[rel]
module=module_file.read_bytes()
assert module[:4]==b"\x7fELF"
assert b'libKF6KCMUtilsQuick' in module
now=str(int(module_file.stat().st_mtime))
def metainfo(name,updates):
    b=data[name]
    for k,v in updates.items():
        pat=rb"(?m)^"+k.encode()+rb" = [^\r\n]+$"
        b,n=re.subn(pat,(k+" = "+str(v)).encode(),b)
        assert n==1,(name,k,n)
    return b
oldsize=int(re.search(rb"(?m)^size = (\d+)$",data[".PKGINFO"])[1])
mtree=gzip.decompress(data[".MTREE"])
pathkey=b"./"+rel.encode()+b" "
mtree0=mtree.splitlines(keepends=True)
oldline=[l for l in mtree0 if l.startswith(pathkey)]
assert len(oldline)==1
oldline=oldline[0]
assert f"size={len(prior)}".encode() in oldline and f"sha256digest={sha(prior)}".encode() in oldline
newline=oldline.replace(f"size={len(prior)}".encode(),f"size={len(module)}".encode())
newline=newline.replace(sha(prior).encode(),sha(module).encode())
newmtree=mtree.replace(oldline,newline)
packager="AurviOS laboratorio (copia local)"
replacements={
  ".BUILDINFO":metainfo(".BUILDINFO",{"pkgver":"6.8.4-1.5","pkgbuild_sha256sum":sha(Path(__file__).read_bytes()), "packager":packager, "builddate":now,"buildtool":"aurvios-verified-overlay","buildtoolver":"1"}),
  ".PKGINFO":metainfo(".PKGINFO",{"pkgver":"6.8.4-1.5","size":oldsize+len(module)-len(prior),"packager":packager,"builddate":now}),
  ".MTREE":gzip.compress(newmtree,mtime=0),
  rel:module,
}
chunks=[]; offset=0
for m in xs:
    if m.name not in replacements: continue
    assert m.isreg() and "size" not in m.pax_headers
    hd=m.offset_data-512
    assert m.offset>=offset and hd>=m.offset
    prefix=raw[offset:hd]
    block=bytearray(raw[hd:m.offset_data]); assert len(block)==512
    body=replacements[m.name]
    block[124:136]=(f"{len(body):011o}\0").encode()
    block[148:156]=b" "*8
    block[148:156]=(f"{sum(block):06o}\0 ").encode()
    chunks.extend((prefix,bytes(block),body,b"\0"*((-len(body))%512)))
    offset=m.offset_data+(m.size+511)//512*512
chunks.append(raw[offset:])
candidate=b"".join(chunks)
dest=d/"kinfocenter-6.8.4-1.5-x86_64.pkg.tar.zst"
subprocess.run(["zstd","-q","-T2","-19","-o",str(dest)],input=candidate,check=True)
back=subprocess.check_output(["zstd","-qdc","--",str(dest)]); assert back==candidate
def meta(m):
    return (m.name,m.mode,m.uid,m.gid,m.uname,m.gname,m.type,m.linkname,m.mtime,m.devmajor,m.devminor,m.pax_headers)
rows=[]
with tarfile.open(fileobj=io.BytesIO(back),mode="r:") as t:
    ys=t.getmembers()
    assert len(xs)==len(ys)
    for old,new in zip(xs,ys,strict=True):
        assert meta(old)==meta(new),(old.name,meta(old),meta(new))
        if old.name not in replacements:
            assert old.size==new.size,old.name
            if old.isreg(): assert data[old.name]==t.extractfile(new).read(),old.name
            status="IDENTICO"
        else:
            assert t.extractfile(new).read()==replacements[old.name],old.name
            status="REEMPLAZADO (metadata intacto)"
        rows.append((new.name,oct(new.mode),str(new.uid),str(new.gid),repr(new.type),new.linkname,status))
    tested=gzip.decompress(t.extractfile(".MTREE").read())
    assert list(dif for dif in zip(mtree0,tested.splitlines(keepends=True),strict=True) if dif[0]!=dif[1])==[(oldline,newline)]
    for m in ys:
        if not m.name.startswith("usr"): continue
        matches=[line for line in tested.splitlines() if line.startswith(b"./"+m.name.encode()+b" ")]
        assert len(matches)==1,m.name
        if m.isreg():
            assert f"size={m.size}".encode() in matches[0] and f"sha256digest={sha(t.extractfile(m).read())}".encode() in matches[0],m.name
(d/"tar-manifiesto.tsv").write_text("ruta\tmodo\tuid\tgid\ttipo\tenlace\testado\n"+"\n".join("\t".join(row) for row in rows)+"\n")
details={ "base_sha256":sha(base.read_bytes()),"reconstruido_sha256":sha(dest.read_bytes()),"plugin_sha256":sha(module),"miembros_verificados":len(rows),"cambiados":list(replacements),"mtree_linea_anterior":oldline.decode().strip(),"mtree_linea_nueva":newline.decode().strip()}
(d/"informe.json").write_text(json.dumps(details,indent=2)+"\n")
print(json.dumps(details,indent=2))

