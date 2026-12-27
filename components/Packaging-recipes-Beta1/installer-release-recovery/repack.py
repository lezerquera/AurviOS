from pathlib import Path
import sys, subprocess as s, tarfile, io, hashlib as h, re, gzip, json, copy
def dig(b):return h.sha256(b).hexdigest()
def decode(raw):
 t=tarfile.open(fileobj=io.BytesIO(raw),mode='r:')
 rows=t.getmembers()
 assert len({m.name for m in rows})==len(rows)
 return rows,{m.name:t.extractfile(m).read() for m in rows if m.isreg()}
def metadata(m):
 return (m.name,m.mode,m.uid,m.gid,m.uname,m.gname,m.type,m.linkname,m.mtime,m.devmajor,m.devminor,m.pax_headers)
def edit_tar(raw, rows, replacements):
 end=0; chunks=[]
 for m in rows:
  if m.name not in replacements: continue
  assert m.isreg() and "size" not in m.pax_headers and not m.issparse()
  off=m.offset_data; body=replacements[m.name]
  chunks.append(raw[end:off-512])
  block=bytearray(raw[off-512:off]); assert len(block)==512
  block[124:136]=f'{len(body):011o}\0'.encode()
  block[148:156]=b' '*8
  block[148:156]=f'{sum(block):06o}\0 '.encode()
  chunks.extend((bytes(block),body,b'\x00'*((-len(body))%512)))
  end=off+((m.size+511)//512)*512
 chunks.append(raw[end:])
 return b''.join(chunks)
def field(b,k,old,new):
 a=(k+' = '+old+'\n').encode(); assert b.count(a)==1,(k,old)
 return b.replace(a,(k+' = '+new+'\n').encode())
# Repacks exact frozen tar baselines with scoped overlays; no installation or signature.
import argparse
parser=argparse.ArgumentParser()
parser.add_argument('source',type=Path); parser.add_argument('new_version'); parser.add_argument('destination',type=Path)
parser.add_argument('--replace',action='append',default=[],nargs=3,metavar=('MEMBER','PATH','EXPECTED_BASE_SHA256'))
parser.add_argument('--field',action='append',default=[],nargs=3,metavar=('KEY','OLD','NEW'))
a=parser.parse_args(); assert a.source.is_file() and not a.destination.exists()
source_sha=dig(a.source.read_bytes()); raw=s.check_output(['zstd','-qdc','--',str(a.source)]); rows,data=decode(raw); edits={}
for member,path,expected in a.replace:
 assert member in data and dig(data[member])==expected,(member,dig(data.get(member,b'')),expected)
 edits[member]=Path(path).read_bytes(); assert edits[member]!=data[member],member
old=re.search(rb'(?m)^pkgver = (.+)$',data['.PKGINFO']).group(1).decode(); name=re.search(rb'(?m)^pkgname = (.+)$',data['.PKGINFO']).group(1).decode()
delta=sum(len(edits[p])-len(data[p]) for p in edits)
size=int(re.search(rb'(?m)^size = (\d+)$',data['.PKGINFO']).group(1))
info=field(data['.PKGINFO'],'pkgver',old,a.new_version); info=field(info,'size',str(size),str(size+delta))
for k,x,y in a.field: info=field(info,k,x,y)
edits['.PKGINFO']=info
b=field(data['.BUILDINFO'],'pkgver',old,a.new_version); recipe=re.search(rb'(?m)^pkgbuild_sha256sum = ([a-f0-9]{64})$',b).group(1).decode()
edits['.BUILDINFO']=field(b,'pkgbuild_sha256sum',recipe,dig(Path(__file__).read_bytes()))
tree=gzip.decompress(data['.MTREE']).splitlines(keepends=True)
for p,v in edits.items():
 idx=[i for i,l in enumerate(tree) if l.startswith(b'./'+p.encode()+b' ')]; assert len(idx)==1,p
 i=idx[0]; orig=data[p]
 changes=[(f'size={len(orig)}',f'size={len(v)}'),(dig(orig),dig(v))]
 if b' md5digest=' in tree[i]: changes.append((h.md5(orig).hexdigest(),h.md5(v).hexdigest()))
 for x,y in changes:
  assert tree[i].count(x.encode())==1,(p,x)
  tree[i]=tree[i].replace(x.encode(),y.encode())
edits['.MTREE']=gzip.compress(b''.join(tree),mtime=0)
final=edit_tar(raw,rows,edits); rr,payload=decode(final)
assert list(map(metadata,rr))==list(map(metadata,rows)); assert {p for p in data if data[p]!=payload[p]}==set(edits); assert all(payload[p]==v for p,v in edits.items())
blob=s.check_output(['zstd','-q','-T1','-12','-c'],input=final)
with a.destination.open('xb') as f:f.write(blob)
assert s.check_output(['zstd','-qdc','--',str(a.destination)])==final
report={'name':name,'old_version':old,'new_version':a.new_version,'source':str(a.source),'base_sha256':source_sha,'sha256':dig(blob),'changed_members':{p:{'before':dig(data[p]),'after':dig(v)} for p,v in edits.items()},'unchanged_members':len(rows)-len(edits)}
a.destination.with_suffix(a.destination.suffix+'.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
