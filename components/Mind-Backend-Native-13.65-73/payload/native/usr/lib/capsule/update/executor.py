#!/usr/bin/python -I
"""Authorize one sealed plan, then transfer control to the fixed system worker."""
from contextlib import contextmanager
import fcntl
from http.client import IncompleteRead
import json
import os
from pathlib import Path
import select
import subprocess
import sys
import time
from urllib.error import URLError

sys.path.insert(0,str(Path(__file__).resolve().parent))
from contracts import (D, HOME, PUBLIC, ROOT_ENV, STATE, boot, canonical, command, digest,
                       hash_file, index_state, inventory, local_session, native_input, now_ns, repositories,
                       policy, root_identity, write, capsule_signature)
from gate import allow, authorize, trusted_dir, trusted_read
from proyeccion import project
from stage import check_space, copy_target, resolve
from receipt_projection import finish_projection

UNIT = 'capsule-local-update-work.service'


class Cancelled(ValueError):
    pass


@contextmanager
def directory(path):
    fd = os.open(path, D)
    try:
        trusted_dir(fd, 0)
        yield fd
    finally:
        os.close(fd)


@contextmanager
def locked(name, *, blocking=False):
    fd = os.open(STATE/name, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, 'r+b') as stream:
        fcntl.flock(fd, fcntl.LOCK_EX | (0 if blocking else fcntl.LOCK_NB))
        yield


def read(path, limit=8192):
    with directory(path.parent) as fd:
        return json.loads(trusted_read(fd, path.name, 0, limit))


def load_job():
    job = read(STATE/'active.json')
    op = job['op']
    allow(len(op) == 32 and all(c in '0123456789abcdef' for c in op))
    folder = STATE/'operations'/op
    with directory(folder) as fd:
        raw = trusted_read(fd, 'review.json', 0, 262144)
    allow(digest(raw) == job['review'])
    return job, folder, json.loads(raw)


def get_claim(job):
    claim = read(STATE/'claims'/job['op'])
    allow(claim == dict(digest=job['digest'], uid=job['uid'], phase='claimed'))


def identity(job):
    allow((boot(), root_identity(), local_session()) ==
          (job['boot_id'], job['root'], (job['session'], job['uid'])))
    if now_ns() >= job['expires_boot_ns']:
        raise ValueError('expired')


def unchanged(job, folder, review):
    identity(job)
    before = inventory()
    records=repositories()
    if ('repositories' not in review or canonical(records)!=canonical(review['repositories'])
            or policy() != job['policy'] or digest(before) != review['inventory']
            or index_state(records=records) != review['active_indexes']
            or index_state(folder/'sync', complete=True, records=records) != review['indexes']):
        raise ValueError('changed')
    return before


def report(job, folder, review, phase, *, done=0, observed=()):
    view = dict(op=job['op'], digest=job['digest'], launches=1, total=len(review['packages']))
    public = read(PUBLIC/'state.json', 262144)
    allow((public['op'], public['uid'], public['boot_id']) ==
          (job['op'], job['uid'], job['boot_id']))
    rows = project(review, view, observed, phase='running')
    if phase != 'committing':
        total = sum(p['download_bytes'] for p in review['packages'])
        rows.append(dict(batch=job['op'], seq=len(rows)+1, kind='transfer_state',
                         phase=phase, done=done, total=total))
    public['tape'] = rows
    public['actor'] = [os.getpid(), Path('/proc/self/stat').read_text().rsplit(') ', 1)[1].split()[19]]
    write(PUBLIC/'state.json', canonical(public), 0o644)
    write(folder/'work.json', canonical(dict(phase=phase, done=done)))


def finish(job, folder, review, *, status, confirmed=0, alpm_status=None, reason='', observed=()):
    receipt = dict(op=job['op'], digest=job['digest'], launches=1, total=len(review['packages']),
                   status=status, confirmed=confirmed, alpm_status=alpm_status,
                   hooks_effect='not_independently_verified', preparation_result=reason)
    if observed:
        write(folder/'alpm.log', ('\n'.join(observed)+'\n').encode())
    write(folder/'receipt.json', canonical(receipt))
    with directory(STATE) as fd:
        finish_projection(fd)


def start_worker():
    command('/usr/bin/systemctl', 'start', '--no-block', UNIT)


def approve(op, proof, uid):
    with locked('operation.lock'):
        job, folder, review = load_job()
        allow((op, proof, uid) == (job['op'], job['digest'], job['uid']))
        unchanged(job, folder, review)
        with directory(STATE/'plans') as plans, directory(STATE/'claims') as ledger:
            with directory(STATE/'plans'/op) as entry:
                key = trusted_read(entry, 'pub.pem', 0, 512)
            authorize(plans=plans, ledger=ledger, key=key, op=op, digest=proof,
                      principal=uid, present_revision=job['revision'], boot=boot(),
                      now_boot=now_ns(), trusted_uid=0,
                      recheck=lambda obj: obj['source_sha256'] == job['review']
                      and bool(unchanged(job, folder, review)))
        report(job, folder, review, 'queued')
        # Claim fsynced before the job is handed off. No mutation in this process.
        try:
            start_worker()
        except (OSError, subprocess.SubprocessError):
            report(job, folder, review, 'paused')
            raise


def controls(op, proof, uid, action):
    with locked('control.lock'):
        job, folder, review = load_job()
        allow((op, proof, uid) == (job['op'], job['digest'], job['uid']))
        get_claim(job)
        identity(job)
        allow(not (folder/'receipt.json').exists() and not (folder/'installing.json').exists())
        state = read(folder/'work.json')
        if action == 'cancel':
            write(folder/'cancel', b'cancelled\n')
        else:
            allow(action == 'resume' and state['phase'] == 'paused' and not (folder/'cancel').exists())
        if state['phase'] == 'paused':
            # Do not report a restart if the previous worker is still exiting.
            unit = command('/usr/bin/systemctl', 'show', '-p', 'ActiveState', '--value', UNIT).strip()
            allow(unit in (b'inactive', b'failed'))
            start_worker()
        return True


def ready(stream):
    end = time.monotonic()+120
    buffer = b''
    while time.monotonic() < end:
        allow(select.select([stream], [], [], max(0, end-time.monotonic()))[0])
        part = os.read(stream.fileno(), 4096)
        allow(part)
        buffer += part
        allow(len(buffer) < 8192)
        if buffer.endswith(b'READY_EXACT_LOCK_HELD\n'):
            return buffer
    raise ValueError('validation')


def retained(path, item):
    return path.is_file() and path.stat().st_size == item['download_bytes'] and hash_file(path) == item['sha256']


def fetch(item, files, checkpoint):
    path = files/item['filename']
    sig = files/(item['filename']+'.sig')
    if not retained(path, item):
        path.unlink(missing_ok=True)
        sig.unlink(missing_ok=True)
        partial = files/(path.name+'.part')
        partial.unlink(missing_ok=True)
        if (copy_target(item['url'], partial, item['download_bytes'], checkpoint) != item['download_bytes']
                or hash_file(partial) != item['sha256']):
            raise ValueError('validation')
        os.replace(partial, path)
    if not sig.is_file():
        partial_sig = files/(sig.name+'.part')
        partial_sig.unlink(missing_ok=True)
        copy_target(item['url']+'.sig', partial_sig, 65536, checkpoint)
        os.replace(partial_sig, sig)
    if item['repo'] == 'capsule':
        capsule_signature(path, sig)
    return dict(item, signature_sha256=hash_file(sig))


def commit(job, folder, review, before):
    wanted = dict(line.split() for line in before.decode().splitlines())
    wanted.update({p['name']: p['after'] for p in review['packages']})
    observed = []
    with subprocess.Popen([str(HOME/'alpm'), job['op']], env=ROOT_ENV,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, bufsize=0) as child:
        try:
            child.stdin.write(native_input(review).encode())
            native = ready(child.stdout)
            with locked('control.lock', blocking=True):
                if (folder/'cancel').exists():
                    raise Cancelled()
                allow(unchanged(job, folder, review) == before)
                check_space(folder, 0, review['unpacked_bytes'])
                write(folder/'native-lock.log', native)
                write(folder/'installing.json', canonical(dict(op=job['op'], digest=job['digest'])))
                report(job, folder, review, 'committing')
                child.stdin.write(('COMMIT_ONE_CONSUMED_CLAIM '+str(job['expires_boot_ns'])+'\n').encode())
        finally:
            child.stdin.close()
        for raw in iter(child.stdout.readline, b''):
            line = raw.decode('utf-8', 'replace').rstrip()
            if len(observed) < 1024:
                observed.append(line[:512])
                if line.startswith(('INSTALL_START ', 'INSTALLED ', 'HOOK_START ', 'HOOK_DONE ')):
                    try:
                        report(job, folder, review, 'committing', observed=observed)
                    except (OSError, ValueError):
                        pass
        status = child.wait()
    actual = installed()
    confirmed = sum(actual.get(p['name']) == p['after'] for p in review['packages'])
    result = 'packages_verified' if status == 0 and actual == wanted else 'partial_or_unconfirmed'
    finish(job, folder, review, status=result, confirmed=confirmed, alpm_status=status, observed=observed)


def installed():
    try:
        lock = Path('/var/lib/pacman/db.lck')
        if lock.exists():
            return {}
        result = dict(line.split() for line in inventory().decode().splitlines())
        return {} if lock.exists() else result
    except (OSError, ValueError, subprocess.SubprocessError):
        return {}


def same_resolved_transaction(output, packages):
    # Full ALPM resolution from the freshly verified configured sources.
    # The signed review, frozen databases, policy and inventory checks stay in force.
    expected = sorted(
        (p['repo'], p['name'], p['after'], p['filename'], p['sha256'],
         str(p['download_bytes']), p['url']) for p in packages
    )
    try:
        found = sorted(tuple(row.split('|')) for row in output.decode('utf-8').splitlines())
    except UnicodeDecodeError:
        return False
    return bool(expected) and found == expected


def work(job, folder, review):
    get_claim(job)
    allow('unpacked_bytes' in review and not (folder/'installing.json').exists() and not (folder/'receipt.json').exists())
    files = folder/'files'
    packages = review['packages']
    done = 0

    def checkpoint():
        if (folder/'cancel').exists():
            raise Cancelled()
        if now_ns() >= job['expires_boot_ns']:
            raise ValueError('expired')

    try:
        checkpoint()
        before = unchanged(job, folder, review)
        for partial in files.glob('*.part'):
            partial.unlink()
        prior = sum(p['download_bytes'] for p in packages if retained(files/p['filename'], p))
        check_space(folder, sum(p['download_bytes'] for p in packages)-prior, review['unpacked_bytes'])
        report(job, folder, review, 'downloading', done=prior)
        done = prior
        verified = []
        for item in packages:
            checkpoint()
            present = retained(files/item['filename'], item)
            check_space(folder, 0 if present else item['download_bytes'], review['unpacked_bytes'])
            verified.append(fetch(item, files, checkpoint))
            if not present:
                done += item['download_bytes']
                report(job, folder, review, 'downloading', done=done)
        checkpoint()
        report(job, folder, review, 'validating', done=done)
        try:
            current_indexes, current_plan = resolve(folder/'preview-gpg', before, review['repositories'])
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
            raise URLError('Revalidación de fuentes interrumpida') from exc
        if current_indexes != review['indexes'] or not same_resolved_transaction(current_plan, packages):
            raise ValueError('changed')
        commit(job, folder, dict(review, packages=verified), before)
    except Cancelled:
        finish(job, folder, review, status='not_started', reason='cancelled')
    except (TimeoutError, ConnectionError, IncompleteRead, URLError) as exc:
        if (folder/'cancel').exists():
            finish(job, folder, review, status='not_started', reason='cancelled')
        elif getattr(exc, 'code', None) in (403, 404, 410):
            finish(job, folder, review, status='not_started', reason='changed')
        else:
            report(job, folder, review, 'paused', done=done)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as exc:
        if (folder/'installing.json').exists():
            recover(job, folder, review)
        else:
            reason = 'space' if isinstance(exc, OSError) and exc.errno == 28 else str(exc)
            finish(job, folder, review, status='not_started',
                   reason=reason if reason in ('changed', 'space', 'expired') else 'validation')


def recover(job, folder, review):
    if (folder/'receipt.json').exists():
        with directory(STATE) as fd:
            return finish_projection(fd)
    if not (STATE/'claims'/job['op']).exists():
        return False
    get_claim(job)
    if (folder/'installing.json').exists() or 'unpacked_bytes' not in review:
        actual = installed()
        confirmed = sum(actual.get(p['name']) == p['after'] for p in review['packages'])
        finish(job, folder, review, status='interrupted', confirmed=confirmed, reason='interrupted')
    elif (folder/'cancel').exists() or job['boot_id'] != boot() or now_ns() >= job['expires_boot_ns']:
        reason = 'cancelled' if (folder/'cancel').exists() else 'expired'
        finish(job, folder, review, status='not_started', reason=reason)
    else:
        state = read(folder/'work.json') if (folder/'work.json').exists() else {'done': 0}
        report(job, folder, review, 'paused', done=state['done'])
    return True


if __name__ == '__main__':
    try:
        allow(os.geteuid() == 0)
        principal = os.getenv('PKEXEC_UID')
        if principal is None and sys.argv[1:] in (['--worker'], ['--recover']):
            with locked('operation.lock', blocking=True):
                callbacks = {'--worker': work, '--recover': recover}
                callbacks[sys.argv[1]](*load_job())
        else:
            allow(principal is not None and principal.isascii() and principal.isdecimal() and len(sys.argv) == 3)
            approve(sys.argv[1], sys.argv[2], int(principal))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as exc:
        print('LOCAL_UPDATE_STOP', type(exc).__name__, file=sys.stderr)
        sys.exit(64)
