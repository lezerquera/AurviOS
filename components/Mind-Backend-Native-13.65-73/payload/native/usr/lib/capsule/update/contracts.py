"""Root-side profile and read-only identity for Capsule Local."""
from hashlib import file_digest, sha256
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import time

from gate import allow, canonical
from repository_policy import profile, index_names, ordered_review_key
import re

HOME = Path('/usr/lib/capsule/update')
STATE = Path('/var/lib/capsule/local-update')
PUBLIC = STATE / 'public'
DB = Path('/var/lib/pacman')
CAPSULE_KEY = '664CFF27D5778AF45F2C8E460331694038960766'
ROOT_ENV = {'LC_ALL':'C', 'PATH':'/usr/bin', 'HOME':'/root', 'LANG':'C'}
D = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW

def command(*args, timeout=15):
    return subprocess.check_output(args, stdin=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                   timeout=timeout, env=ROOT_ENV)

def digest(raw):
    return sha256(raw).hexdigest()

def hash_file(p):
    with p.open('rb') as f:
        return file_digest(f, 'sha256').hexdigest()

def owner_dir(p, mode):
    p.mkdir(mode=mode, exist_ok=True)
    st = p.lstat()
    allow(stat.S_ISDIR(st.st_mode) and st.st_uid == 0 and not st.st_mode & 0o022)

def write(p, body, mode=0o600):
    fd, name = tempfile.mkstemp(dir=p.parent)
    temp = Path(name)
    try:
        with os.fdopen(fd, 'wb') as f:
            os.fchmod(f.fileno(), mode)
            f.write(body)
            f.flush()
            os.fsync(f.fileno())
        os.replace(temp, p)
        d = os.open(p.parent, D)
        try:
            os.fsync(d)
        finally:
            os.close(d)
    finally:
        temp.unlink(missing_ok=True)

def boot():
    return Path('/proc/sys/kernel/random/boot_id').read_text().strip()

def root_identity():
    s = Path('/').stat()
    return [s.st_dev,s.st_ino,Path('/etc/machine-id').read_text().strip()]

def now_ns():
    return time.clock_gettime_ns(time.CLOCK_BOOTTIME)

def local_session_evidence():
    """Bounded reason for the existing permission condition; no personal data.
    An unknown property is not an unlocked session.
    """
    try:
        lines=command('/usr/bin/loginctl','list-sessions','--no-legend','--no-pager').decode().splitlines()
        if len(lines)>32:return None,'session_listing_unbounded'
        seats=[];rejected=[]
        for line in lines:
            fields=line.split()
            if len(fields)<2 or not fields[1].isdigit():return None,'session_listing_invalid'
            sid,uid=fields[0],int(fields[1])
            if not 1000<=uid<2**31 or uid==65534:continue
            if not re.fullmatch(r'[A-Za-z0-9_-]{1,64}',sid):return None,'session_listing_invalid'
            entries=[v.partition('=') for v in command('/usr/bin/loginctl','show-session',sid,
                        '-p','Type','-p','Active','-p','Remote','-p','LockedHint','-p','Seat').decode().splitlines()]
            row={k:v for k,sep,v in entries if sep}
            if len(entries)!=len(row) or set(row)!={'Type','Active','Remote','LockedHint','Seat'}:
                return None,'session_property_unknown'
            if any(row[k] not in ('yes','no') for k in ('Active','Remote','LockedHint')):
                return None,'session_property_unknown'
            if row['Type']!='wayland' or row['Seat']!='seat0':rejected.append('session_not_local_wayland');continue
            if row['Remote']!='no':rejected.append('session_remote');continue
            if row['Active']!='yes':rejected.append('session_inactive');continue
            if row['LockedHint']!='no':rejected.append('session_locked');continue
            seats.append((sid,uid))
        if len(seats)==1:return seats[0],'session_valid'
        if len(seats)>1:return None,'session_ambiguous'
        return None,rejected[0] if len(set(rejected))==1 and rejected else 'session_no_unique_active'
    except (OSError,UnicodeError,ValueError,subprocess.SubprocessError):return None,'session_query_unavailable'

def local_session():
    result,reason=local_session_evidence()
    if result is None:raise ValueError(reason)
    return result

def values(*params):
    return command('/usr/bin/pacman-conf',*params).decode().splitlines()

def repositories():
    return profile(values)

def policy():
    """Match the options this fixed ALPM adapter implements. Unknown input stops the review."""
    config=values()
    first_repo=next(i for i,line in enumerate(config) if i and line.startswith('['))
    lines=config[:first_repo]
    supported={'RootDir','DBPath','CacheDir','HookDir','GPGDir','LogFile','HoldPkg','Architecture',
               'SigLevel','LocalFileSigLevel','CleanMethod','ParallelDownloads','Color','VerbosePkgLists'}
    allow(set(line.split(' = ',1)[0] for line in lines[1:])<=supported)
    records=repositories()
    allow(values('RootDir')==['/'] and values('DBPath')==['/var/lib/pacman/'])
    allow(values('HookDir')==['/etc/pacman.d/hooks/'] and values('GPGDir')==['/etc/pacman.d/gnupg/'])
    allow(values('LogFile')==['/var/log/pacman.log'] and values('Architecture')==['x86_64'])
    allow(set(values('HoldPkg'))=={'pacman','glibc'})
    weak={'PackageTrustAll','PackageNever','DatabaseNever','DatabaseTrustAll'}
    allow(not weak.intersection(values('LocalFileSigLevel')))
    hooks={}
    for folder in ('/usr/share/libalpm/hooks','/etc/pacman.d/hooks'):
        for path in sorted(Path(folder).glob('*.hook')):
            hooks[str(path)]='disabled' if path.is_symlink() and path.readlink()==Path('/dev/null') else hash_file(path)
    return digest(canonical([config,hooks,records]))

def inventory():
    return command('/usr/bin/pacman','-Q')

def capsule_signature(path, sig):
    status=command('/usr/bin/gpgv','--status-fd','1','--keyring','/usr/share/pacman/keyrings/capsule.gpg',
                   str(sig),str(path)).decode()
    allow(any(line.startswith('[GNUPG:] VALIDSIG '+CAPSULE_KEY+' ') for line in status.splitlines()))

def index_state(folder=DB/'sync', *, complete=False, records=None):
    records=repositories() if records is None else records
    required, optional=index_names(records)
    observed={name:hash_file(folder/name) for name in (*required,*optional) if (folder/name).is_file()}
    if complete:
        allow(set(required)<=observed.keys())
    return observed

def native_input(review):
    records=review['repositories']
    required, optional=index_names(records)
    indexes=review['indexes']
    allow(set(required)<=indexes.keys()<=set((*required,*optional)))
    allow(all(re.fullmatch(r'[0-9a-f]{64}',v) for v in indexes.values()))
    allow(3<=len(records)<=16 and 1<=len(review['packages'])<=500)
    rows=['CAPSULE-ALPM-V3', str(len(records))]
    for name,_,signatures in records:
        db_policy='required' if 'DatabaseRequired' in signatures else 'optional'
        rows.append('|'.join((name,db_policy,indexes[name+'.db'],indexes.get(name+'.db.sig','-'))))
    rows.append(str(len(review['packages'])))
    rows.extend('|'.join(row[k] for k in ('repo','name','before','after','filename','sha256','signature_sha256'))
                for row in review['packages'])
    return '\n'.join(rows)+'\n'
