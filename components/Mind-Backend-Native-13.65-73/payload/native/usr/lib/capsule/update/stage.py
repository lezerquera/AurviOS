#!/usr/bin/python -I
"""Administrator stages only the complete upgrade of the configured ALPM profile."""
from contextlib import contextmanager, ExitStack
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import tarfile
from urllib.parse import urlsplit, unquote
from urllib.request import build_opener, HTTPRedirectHandler
from uuid import uuid4

sys.path.insert(0,str(Path(__file__).resolve().parent))
from contracts import (DB, PUBLIC, STATE, D, boot, capsule_signature, command,
                       canonical, digest, index_state, inventory, local_session,
                       now_ns, owner_dir, policy, root_identity, repositories, ordered_review_key, write, allow)
from repository_policy import protected
from gate import trusted_dir
from proyeccion import project

class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

def copy_target(url,path,maximum, checkpoint=lambda: None):
    authority=urlsplit(url)
    allow(not authority.username and not authority.password and not authority.query and not authority.fragment)
    if authority.scheme=='file' and not authority.netloc:
        source=Path(unquote(authority.path))
        allow(source.is_absolute() and '..' not in source.parts)
        stream=source.open('rb')
    else:
        allow(authority.scheme=='https' and bool(authority.hostname))
        stream=build_opener(NoRedirect()).open(url,timeout=20)
    with stream, path.open('xb') as dest:
        total=0
        reader=getattr(stream,'read1',stream.read)
        while block:=reader(1024*1024):
            checkpoint()
            total+=len(block)
            allow(total<=maximum)
            dest.write(block)
        allow(total>0)
        dest.flush()
        os.fsync(dest.fileno())
    path.chmod(0o400)
    return total

@contextmanager
def context_trusted(path):
    fd=os.open(path,D)
    try:
        trusted_dir(fd,0)
        yield
    finally:
        os.close(fd)

def remove_tree(path):
    if path.exists():
        with context_trusted(path):
            shutil.rmtree(path)

def clean_failed(active, op, folder):
    if not active.exists() or json.loads(active.read_text())['op']!=op:
        remove_tree(STATE/'plans'/op)
        remove_tree(folder)

def resolve(preview, before, records, frozen=None):
    with tempfile.TemporaryDirectory(dir=STATE) as directory:
        scratch=Path(directory)
        shutil.copytree(DB/'local',scratch/'local')
        cache=scratch/'cache'
        cache.mkdir(mode=0o700)
        args=('/usr/bin/pacman','--dbpath',str(scratch),'--logfile','/dev/null',
              '--cachedir',str(cache),'--gpgdir',str(preview),'--noconfirm')
        allow(command(*args,'-Q')==before)
        command(*args,'-Sy',timeout=45)
        indexes=index_state(scratch/'sync',complete=True,records=records)
        capsule_signature(scratch/'sync/capsule.db',scratch/'sync/capsule.db.sig')
        output=command(*args,'-Sup','--print-format','%r|%n|%v|%f|%h|%s|%l',timeout=25)
        if frozen is not None:
            frozen.mkdir(mode=0o700)
            for name in indexes:
                target = frozen/name
                shutil.copyfile(scratch/'sync'/name, target)
                target.chmod(0o400)
    return indexes, output



def check_space(folder, downloads, unpacked):
    def free(path):
        fs = os.statvfs(path)
        return fs.f_bavail * fs.f_frsize
    margin = 64 * 1024**2
    same = os.stat(folder).st_dev == os.stat('/').st_dev
    if free(folder) < downloads + margin or free('/') < unpacked + margin + (downloads if same else 0):
        raise ValueError('space')


def installed_bytes(folder, packages, records):
    sizes = {}
    for repo,_,_ in records:
        wanted = {p['filename'] for p in packages if p['repo'] == repo}
        if not wanted:
            continue
        with tarfile.open(folder/f'{repo}.db') as archive:
            for item in archive:
                if item.isfile() and item.name.endswith('/desc'):
                    text = archive.extractfile(item).read(131072).decode()
                    match = re.search(r'(?m)^%FILENAME%\n([^\n]+)', text)
                    if match and match[1] in wanted:
                        size = re.search(r'(?m)^%ISIZE%\n([0-9]+)$', text)
                        allow(size is not None and int(size[1]) > 0)
                        sizes[match[1]] = int(size[1])
    allow(len(sizes) == len(packages))
    return sum(sizes.values())

def prepare(uid, expected):
    allow(os.geteuid()==0 and 'PKEXEC_UID' not in os.environ)
    allow(re.fullmatch(r'[0-9a-f]{64}',expected))
    allow(local_session()[1]==uid)
    owner_dir(STATE,0o755)
    for path,mode in ((PUBLIC,0o755),*((STATE/name,0o700) for name in ('plans','claims','operations'))):
        owner_dir(path,mode)
    with (STATE/'operation.lock').open('a') as mutex, ExitStack() as cleanup:
        fcntl.flock(mutex,fcntl.LOCK_EX|fcntl.LOCK_NB)
        active=STATE/'active.json'
        old = None
        if active.exists():
            previous=json.loads(active.read_text())
            old=previous['op']
            allow(not (STATE/'claims'/old).exists() or (STATE/'operations'/old/'receipt.json').is_file())
        # Keep one unfinished observation and immutable receipts. Drop only package
        # staging data that can no longer be used. A consumed claim without a
        # receipt must be investigated before another preparation.
        for prior in (STATE/'operations').iterdir():
            if not re.fullmatch(r'[0-9a-f]{32}',prior.name) or prior.name==old:
                continue
            with context_trusted(prior):
                if (prior/'receipt.json').is_file():
                    for name in ('files','sync','preview-gpg'):
                        remove_tree(prior/name)
                elif not (STATE/'claims'/prior.name).exists():
                    remove_tree(STATE/'plans'/prior.name)
                    remove_tree(prior)
        allow(not (DB/'db.lck').exists())
        sid,uid=local_session()
        cfg=policy()
        records=repositories()
        active_indexes=index_state(records=records)
        before=inventory()
        versions=dict(line.split() for line in before.decode().splitlines())
        op=uuid4().hex
        folder=STATE/'operations'/op
        folder.mkdir(mode=0o700)
        cleanup.callback(clean_failed,active,op,folder)
        preview=folder/'preview-gpg'
        preview.mkdir(mode=0o700)
        for name in ('pubring.gpg','trustdb.gpg'):
            source=Path('/etc/pacman.d/gnupg')/name
            shutil.copyfile(source,preview/name)
        frozen=folder/'sync'
        indexes, output=resolve(preview,before,records,frozen)
        files=folder/'files'
        files.mkdir(mode=0o700)
        packages=[]
        seen=set()
        servers={repo:urls for repo,urls,_ in records}
        for line in output.decode().splitlines():
            repo,name,after,filename,sha,size,url=line.split('|')
            if protected(name):
                raise ValueError('protected')
            allow(repo in servers and re.fullmatch(r'[a-zA-Z0-9@._+:-]{1,128}',name))
            allow(0 < len(versions) and name in versions and name not in seen)
            allow(int(command('/usr/bin/vercmp',after,versions[name]))>0)
            allow(re.fullmatch(r'[A-Za-z0-9+_.:@~-]+\.pkg\.tar\.zst',filename) and re.fullmatch(r'[0-9a-f]{64}',sha))
            allow(any(url==server.rstrip('/')+'/'+filename for server in servers[repo]))
            allow(len(packages)<500 and 0<int(size)<=2*1024**3)
            seen.add(name)
            packages.append(dict(repo=repo,name=name,before=versions[name],after=after,filename=filename,
                                 sha256=sha,download_bytes=int(size),url=url))
        allow(bool(packages) and sum(row['download_bytes'] for row in packages)<=2*1024**3)
        if ordered_review_key(digest(before),indexes,packages,records)!=expected:
            raise ValueError('La consulta y el plan vigente difieren')
        allow(cfg==policy() and records==repositories() and index_state(records=records)==active_indexes and before==inventory())
        unpacked=installed_bytes(frozen,packages,records)
        check_space(files,sum(p['download_bytes'] for p in packages),unpacked)
        review=dict(repositories=records,indexes=indexes,active_indexes=active_indexes,inventory=digest(before),
                    packages=packages,unpacked_bytes=unpacked)
        plan=STATE/'plans'/op
        plan.mkdir(mode=0o700)
        body=canonical(review)
        write(folder/'review.json',body)
        deadline=now_ns()+900_000_000_000
        signed=canonical(dict(action='system.full_update',target='local-alpm-root',op=op,uid=uid,revision=1,
                    boot_id=boot(),expires_boot_ns=deadline,source_sha256=digest(body)))
        write(plan/'plan.json',signed)
        secret=plan/'key.tmp'
        try:
            command('/usr/bin/openssl','genpkey','-algorithm','Ed25519','-out',str(secret))
            command('/usr/bin/openssl','pkey','-in',str(secret),'-pubout','-out',str(plan/'pub.pem'))
            command('/usr/bin/openssl','pkeyutl','-sign','-inkey',str(secret),'-rawin',
                    '-in',str(plan/'plan.json'),'-out',str(plan/'plan.ed25519'))
        finally:
            secret.unlink(missing_ok=True)
        for item in ('pub.pem','plan.ed25519'):
            write(plan/item,(plan/item).read_bytes())
        job=dict(op=op,digest=digest(signed),uid=uid,session=sid,boot_id=boot(),root=root_identity(),
                 review=digest(body),revision=1,policy=cfg,expires_boot_ns=deadline)
        view=dict(op=op,digest=job['digest'],launches=1,total=len(packages))
        events=project(review,view,[],phase='plan')
        mib=sum(row['download_bytes'] for row in packages)/1048576
        events[0]['scope']+=f' · {mib:.2f} MiB · firmas pendientes de verificar tras autorizar'
        key=ordered_review_key(review['inventory'],indexes,packages,records)
        write(active,canonical(job))
        write(PUBLIC/'state.json',canonical(dict(uid=uid,op=op,boot_id=boot(),deadline=deadline,key=key,tape=events)),0o644)
        cleanup.pop_all()
        print('PLAN_PREPARED',op,view['digest'],key,len(packages),flush=True)
        return True

