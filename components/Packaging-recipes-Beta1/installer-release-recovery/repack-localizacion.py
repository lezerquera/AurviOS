from pathlib import Path
import subprocess as s,tarfile,io,hashlib as h,re,gzip,json
D=Path(__file__).parent
EPOCH=int(__import__("time").time())
def dig(b):return h.sha256(b).hexdigest()
def decode(raw):
 t=tarfile.open(fileobj=io.BytesIO(raw),mode='r:')
 rows=t.getmembers();assert len({m.name for m in rows})==len(rows)
 return rows,{m.name:t.extractfile(m).read() for m in rows if m.isreg()}
def meta(m):
 return (m.name,m.mode,m.uid,m.gid,m.uname,m.gname,m.type,m.linkname,m.mtime,m.devmajor,m.devminor,m.pax_headers)
def field(b,k,old,new):
 a=(k+' = '+old+'\n').encode(); assert b.count(a)==1,(k,old)
 return b.replace(a,(k+' = '+new+'\n').encode())
def build(src,sha,newver,oldver,edits_paths,additions,metadata_patches,old_epoch):
 dst=D/src.name.replace(oldver,newver)
 blob=src.read_bytes();assert dig(blob)==sha
 raw=s.check_output(['zstd','-qdc','--',str(src)])
 rows,data=decode(raw); names=[m.name for m in rows]
 edits={}
 for name in edits_paths:
  assert data[name]==(D/'original'/name).read_bytes(),name
  edits[name]=(D/'overlay'/name).read_bytes()
 newbytes={name:(D/'overlay'/name).read_bytes() for name in additions}
 assert not(set(newbytes)&set(names))
 info=field(data['.PKGINFO'],'pkgver',oldver,newver)
 for key,a,b in metadata_patches:info=field(info,key,a,b) if a is not None else info.rstrip(b'\n')+('\n'+key+' = '+b+'\n').encode()
 size=int(re.search(rb'(?m)^size = (\d+)$',info).group(1))
 delta=sum(len(edits[p])-len(data[p]) for p in edits)+sum(map(len,newbytes.values()))
 info=field(info,'size',str(size),str(size+delta))
 info=field(info,'builddate',str(old_epoch),str(EPOCH))
 edits['.PKGINFO']=info
 b=field(data['.BUILDINFO'],'pkgver',oldver,newver)
 epochs=re.findall(rb'(?m)^builddate = (\d+)$',b)
 if epochs: 
  assert len(epochs)==1
  b=field(b,'builddate',epochs[0].decode(),str(EPOCH))
 else: b=b.rstrip(b'\n')+b'\nbuilddate = '+str(EPOCH).encode()+b'\n'
 prior_recipe=re.search(rb'(?m)^pkgbuild_sha256sum = ([0-9a-f]{64})$',b).group(1).decode()
 edits['.BUILDINFO']=field(b,'pkgbuild_sha256sum',prior_recipe,dig(Path(__file__).read_bytes()))
 tree=gzip.decompress(data['.MTREE']).splitlines(keepends=True)
 for p,v in edits.items():
  idx=[i for i,l in enumerate(tree) if l.startswith(b'./'+p.encode()+b' ')]
  assert len(idx)==1,p
  i=idx[0]; a=data[p]
  changes=[(f'size={len(a)}',f'size={len(v)}'),(dig(a),dig(v))]
  if b' md5digest=' in tree[i]: changes.append((h.md5(a).hexdigest(),h.md5(v).hexdigest()))
  for x,y in changes:
   assert tree[i].count(x.encode())==1,(p,x)
   tree[i]=tree[i].replace(x.encode(),y.encode())
 # Preserve old mtree records byte-for-byte outside exact edits; insert new lines before known file.
 for name,(mode,before) in additions.items():
  v=newbytes[name];idx=next(i for i,line in enumerate(tree) if line.startswith(('./'+before+' ').encode()))
  tree.insert(idx,f'./{name} time={EPOCH}.0 mode={mode:o} uid=0 gid=0 type=file size={len(v)} md5digest={h.md5(v).hexdigest()} sha256digest={dig(v)}\n'.encode())
 edits['.MTREE']=gzip.compress(b''.join(tree),mtime=0)
 headers={};by_before={}
 for name,(mode,before) in additions.items():
  h1=tarfile.TarInfo(name);h1.mode=mode;h1.uid=h1.gid=0;h1.uname=h1.gname='root'
  v=newbytes[name];h1.size=len(v);h1.mtime=EPOCH
  headers[name]=h1
  by_before.setdefault(before,[]).append(h1.tobuf(format=tarfile.USTAR_FORMAT)+v+b'\0'*((-len(v))%512))
 end=0;chunks=[]
 for m in rows:
  if m.name in by_before:
   chunks.append(raw[end:m.offset]);chunks.extend(by_before[m.name]);end=m.offset
  if m.name not in edits:continue
  assert m.isreg() and 'size' not in m.pax_headers and not m.issparse()
  off=m.offset_data;body=edits[m.name]
  chunks.append(raw[end:off-512]);block=bytearray(raw[off-512:off]);assert len(block)==512
  block[124:136]=f'{len(body):011o}\0'.encode();block[148:156]=b' '*8
  block[148:156]=f'{sum(block):06o}\0 '.encode()
  chunks.extend((bytes(block),body,b'\0'*((-len(body))%512)))
  end=off+((m.size+511)//512)*512
 chunks.append(raw[end:]);final=b''.join(chunks)
 rr,payload=decode(final)
 assert list(map(meta,[m for m in rr if m.name not in newbytes]))==list(map(meta,rows))
 assert set(payload)-set(data)==set(newbytes)
 assert {p for p in data if data[p]!=payload[p]}==set(edits)
 assert all(payload[p]==v for p,v in (edits|newbytes).items())
 for name,header in headers.items():assert meta(next(m for m in rr if m.name==name))==meta(header)
 payload_blob=s.check_output(['zstd','-q','-T1','-12','-c'],input=final)
 with dst.open('xb') as f:f.write(payload_blob)
 assert s.check_output(['zstd','-qdc','--',str(dst)])==final
 return dict(file=dst.name,base_sha256=sha,sha256=dig(payload_blob),changed_members=list(edits),
             added_members={k:dict(mode=f'{v[0]:04o}',uid=0,gid=0) for k,v in additions.items()},
             unchanged_members=len(rows)-len(edits),original_member_count=len(rows),final_member_count=len(rr))

















import sys,collections
P=Path(sys.argv[1])/'repo-prepublicacion'
R=Path(sys.argv[2])/'raiz'
versions={
'capsule-plasmoides-activos-candidate':('0.1.0-11.78','0.1.0-11.79'),
'capsule-ai-integration-v2-candidate':('0.1.0-13.62','0.1.0-13.63'),
'capsule-local-update-native':('0.1.0-69','0.1.0-70'),
'capsule-terminal-kvantum-candidate':('0.1.0-3','0.1.0-4'),
'capsule-vigia-ui':('0.16.13-15','0.16.13-16'),
'capsule-lockscreen':('0.1.0-4','0.1.0-5'),
'capsule-installer':('0.1.0-12','0.1.0-13')}
owners={};packages={};members={}
for name,(old,new) in versions.items():
 src,=P.glob(f'{name}-{old}-*.pkg.tar.zst');packages[name]=src
 rows=s.check_output(['bsdtar','-tf',str(src)],text=True).splitlines()
 for k in rows:
  k=k.removeprefix('./')
  if not k.endswith('/') and not k.startswith('.'):
   assert k not in owners,(k,name,owners.get(k))
   owners[k]=name
 members[name]=set(rows)
groups=collections.defaultdict(list); additions=collections.defaultdict(list)
for q in (D/'overlay').rglob('*'):
 if not q.is_file():continue
 k=str(q.relative_to(D/'overlay'))
 if k in owners:groups[owners[k]].append(k);continue
 if k.startswith('usr/lib/capsule/') or k.startswith('usr/share/aurvios/') and '/vigia/' not in k:name='capsule-ai-integration-v2-candidate'
 elif k.startswith('usr/share/plasma/plasmoids/'):name='capsule-plasmoides-activos-candidate'
 elif k.startswith('usr/share/calamares/'):name='capsule-installer'
 elif '/vigia/' in k:name='capsule-vigia-ui'
 elif 'aurvios-terminal.mo' in k:name='capsule-terminal-kvantum-candidate'
 elif 'aurvios-splash.mo' in k or k.startswith('usr/share/plasma/look-and-feel/'):name='capsule-lockscreen'
 else:raise ValueError(k)
 additions[name].append(k)
manifest=[]
for name,(old,new) in versions.items():
 src=packages[name]
 data=s.check_output(['zstd','-qdc',str(src)])
 rows,payload=decode(data);existing=set(payload)
 for k in groups[name]:
  assert (R/k).read_bytes()==payload[k], ('base file differs: review',k)
  q=D/'original'/k;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(payload[k])
 anchor=next(k for k in sorted(groups[name]) if k in existing)
 adds={k:(0o644,anchor) for k in additions[name]}
 info=payload['.PKGINFO'];epoch=int(re.search(rb'(?m)^builddate = (\d+)$',info).group(1))
 patches=[]
 if name=='capsule-local-update-native':
  for dep in ['capsule-ai-integration-v2-candidate','capsule-plasmoides-activos-candidate']:
   a,b=versions[dep];patches.append(('depend',dep+'='+a,dep+'='+b))
 packager=re.search(rb'(?m)^packager = (.*)$',info).group(1).decode()
 if packager!='AurviOS laboratorio privado':patches.append(('packager',packager,'AurviOS laboratorio privado'))
 result=build(src,dig(src.read_bytes()),new,old,groups[name],adds,patches,epoch)
 manifest.append(result);print(name,result['unchanged_members'],len(groups[name]),len(adds),flush=True)
(D/'MANIFIESTO-LOCALIZACION.json').write_text(json.dumps(manifest,indent=2)+'\n')
