"""Laboratory library only: no endpoint, trust bootstrap, or package executor."""
import hashlib
import json
import os
import re
import stat
import subprocess

def allow(condition):
    if not condition:
        raise ValueError('authorization precondition failed')

def trusted_dir(fd, uid):
    s = os.fstat(fd)
    allow(stat.S_ISDIR(s.st_mode) and s.st_uid == uid and not (s.st_mode & 0o022))

def trusted_read(fd, name, uid, maximum):
    with os.fdopen(os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd), 'rb') as fh:
        s = os.fstat(fh.fileno())
        allow(stat.S_ISREG(s.st_mode) and s.st_uid == uid and s.st_nlink == 1 and not(s.st_mode & 0o022))
        body = fh.read(maximum + 1)
        allow(0 < len(body) <= maximum)
        return body

def named(fd, name, uid):
    # Reopen only simple names inside a verified descriptor.
    allow(re.fullmatch(r'[a-f0-9]{32}', name))
    child = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=fd)
    try:
        trusted_dir(child, uid)
        return child
    except BaseException:
        os.close(child)
        raise

def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(',', ':'), ensure_ascii=True, allow_nan=False).encode('ascii')

def verify_ed25519(data, signature, key):
    # Kernel-private anonymous inputs. No pathname returned by an unprivileged client.
    descriptors = []
    try:
        for chunk in (data, signature, key):
            fd = os.memfd_create('capsule-verify', os.MFD_CLOEXEC)
            descriptors.append(fd)
            with os.fdopen(os.dup(fd), 'wb') as stream:
                stream.write(chunk)
            os.lseek(fd, 0, os.SEEK_SET)
        body, sig, pub = (f'/proc/self/fd/{fd}' for fd in descriptors)
        try:
            return subprocess.run(['/usr/bin/openssl', 'pkeyutl', '-verify', '-pubin', '-rawin',
                                   '-inkey', pub, '-in', body, '-sigfile', sig],
                                  shell=False, pass_fds=descriptors, cwd='/', env={'LC_ALL':'C'},
                                  stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                  stderr=subprocess.DEVNULL, timeout=3).returncode == 0
        except (OSError, subprocess.TimeoutExpired):
            return False
    finally:
        for fd in descriptors:
            os.close(fd)

def authorize(*, plans, ledger, key, op, digest, principal, present_revision, boot, now_boot, trusted_uid, recheck):
    """Execute NO operation. Return rich data only after consuming a durable claim.
    Parent directory descriptors, key, principal, boot/revision and recheck MUST
    come from the trusted adapter, never user input. op and digest are locators.
    """
    allow(re.fullmatch(r'[a-f0-9]{32}', op) and re.fullmatch(r'[a-f0-9]{64}', digest))
    allow(type(principal) is int and principal > 0 and not principal == 65534)
    trusted_dir(plans, trusted_uid)
    trusted_dir(ledger, trusted_uid)
    fd = named(plans, op, trusted_uid)
    try:
        body = trusted_read(fd, 'plan.json', trusted_uid, 8192)
        signature = trusted_read(fd, 'plan.ed25519', trusted_uid, 64)
    finally:
        os.close(fd)
    allow(hashlib.sha256(body).hexdigest() == digest and len(signature) == 64 and verify_ed25519(body, signature, key))
    obj = json.loads(body)
    allow(canonical(obj) == body)
    allow(set(obj) == {'action','op','uid','revision','boot_id','expires_boot_ns','source_sha256','target'})
    allow(obj['action'] == 'system.full_update' and obj['target'] == 'local-alpm-root')
    allow(type(obj['uid']) is int and obj['uid'] == principal and obj['op'] == op and obj['revision'] == present_revision)
    allow(obj['boot_id'] == boot and type(obj['expires_boot_ns']) is int and 0 < obj['expires_boot_ns'] - now_boot <= 900_000_000_000)
    allow(re.fullmatch(r'[a-f0-9]{64}', obj['source_sha256']))
    # In the executor this verifier and mutation must share the same operation
    # lock and pin the exact signed package files, ALPM inputs and destination.
    allow(recheck(obj) is True)
    # Exclusive create alone is the consumed marker, even with empty contents.
    # A crash before fsync may erase this marker, but no operation was permitted
    # by this function before BOTH fsyncs returned.
    fd = os.open(op, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=ledger)
    with os.fdopen(fd, 'wb') as fh:
        fh.write(canonical({'digest':digest,'uid':principal,'phase':'claimed'}))
        fh.flush()
        os.fsync(fh.fileno())
    os.fsync(ledger)
    return obj
