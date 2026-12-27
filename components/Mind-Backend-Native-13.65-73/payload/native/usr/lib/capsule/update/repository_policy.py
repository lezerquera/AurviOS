"""Lab: normalize the system Pacman profile, not input from a client."""
import re
from urllib.parse import urlsplit, unquote
from pathlib import PurePosixPath

BASE = ('core', 'extra', 'capsule')
REPO_NAME = re.compile(r'[A-Za-z0-9][A-Za-z0-9_+-]{0,63}', re.ASCII)
PACKAGE_POLICY = ('PackageRequired', 'PackageTrustedOnly')
ARCH_POLICY = (*PACKAGE_POLICY, 'DatabaseOptional', 'DatabaseTrustedOnly')
SIGNED_POLICY = (*PACKAGE_POLICY, 'DatabaseRequired', 'DatabaseTrustedOnly')


def valid_url(url, allow_local):
    if not url or any(c.isspace() or ord(c)<32 or c in '\\#?' for c in url):
        return False
    try:
        parsed = urlsplit(url)
        if parsed.scheme == 'https':
            return bool(parsed.hostname) and parsed.username is None and parsed.password is None and (parsed.port is None or 0 < parsed.port < 65536)
        if allow_local and parsed.scheme == 'file' and not parsed.netloc:
            decoded = unquote(parsed.path)
            path = PurePosixPath(decoded)
            return path.is_absolute() and decoded not in ('/', '//') and '..' not in path.parts and not any(ord(c) < 32 for c in decoded)
    except ValueError:
        return False
    return False


def profile(values):
    """Use a trusted local pacman-conf reader. Return canonical ordered records."""
    names = tuple(values('--repo-list'))
    if (not 3 <= len(names) <= 16 or len(set(names)) != len(names)
            or any(not REPO_NAME.fullmatch(name) for name in names)
            or tuple(n for n in names if n in BASE) != BASE):
        raise ValueError('unsupported repository list')
    if tuple(sorted(values('SigLevel'))) != tuple(sorted(ARCH_POLICY)):
        raise ValueError('unsupported inherited signature policy')
    if values('XferCommand'):
        raise ValueError('unsupported transport')
    records=[]
    for name in names:
        def get(key): return tuple(values('--repo', name, key))
        expected=ARCH_POLICY if name in BASE[:2] else SIGNED_POLICY
        signatures=get('SigLevel')
        if not signatures and name in BASE[:2]:
            signatures=ARCH_POLICY
        if tuple(sorted(signatures)) != tuple(sorted(expected)):
            raise ValueError(f'unsupported signature policy: {name}')
        servers=get('Server')
        if (not servers or not all(valid_url(x,name in BASE) for x in servers)
                or get('Usage') != ('All',) or get('CacheServer')):
            raise ValueError(f'unsupported repository settings: {name}')
        records.append((name, servers, expected))
    return tuple(records)


def index_names(records):
    """Required and optional index paths, for the exact ordered plan."""
    required, optional = [], []
    for name, _, signatures in records:
        required.append(name+'.db')
        (required if 'DatabaseRequired' in signatures else optional).append(name+'.db.sig')
    return tuple(required), tuple(optional)


def ordered_review_key(inventory, indexes, packages, records):
    """Trust no client-provided profile: callers derive records again locally."""
    from hashlib import sha256
    import json
    fields=('repo','name','before','after','filename','sha256')
    lot=sorted(tuple(p[k] for k in fields) for p in packages)
    body=['capsule-review-v3',inventory,records,sorted(indexes.items()),lot]
    return sha256(json.dumps(body,sort_keys=True,separators=(',',':')).encode()).hexdigest()


def protected(name):
    return name.startswith(('plasma-', 'kwin-', 'linux-')) or name in {
        'pacman', 'glibc', 'linux', 'kwin', 'capsule-plasmoides-activos-candidate',
        'capsule-local-update-native', 'capsule-ai-integration-v2-candidate',
    }




