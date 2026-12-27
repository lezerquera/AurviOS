"""Experimental local diagnostics. No alert delivery or pulse persistence."""
from collections import deque
import os
from pathlib import Path
import socket
import struct
import time
import uuid

from capsule_senses import DEFAULT_DIR, Store

SECOND = 1_000_000_000
THRESHOLD = 8 * SECOND
MAX_SAMPLE_AGE = 2 * SECOND
MAX_OBSERVER_GAP = 2 * SECOND
CREDENTIALS = struct.Struct('3i')


def plasma_identity(pid, uid):
    if uid != os.getuid() or pid <= 0:
        return None
    try:
        proc = Path('/proc') / str(pid)
        # Kernel credentials supply the PID, independent of the frame body.
        if os.readlink(proc / 'exe') != '/usr/bin/plasmashell':
            return None
        stat = (proc / 'stat').read_text().rsplit(')', 1)[1].split()
        if stat[0] in ('Z', 'X'):
            return None
        return pid, int(stat[19])
    except (OSError, ValueError, IndexError):
        return None


def session_awake(store, boot):
    observation = store.read(boot=boot)['observations']['system.sleeping']
    if observation['quality'] == 'KNOWN' and type(observation['value']) is bool:
        return not observation['value']
    return None


def periodic_snapshot(probe, read_awake, budget=.5):
    """One Senses read only when Core reports a pending observation."""
    start = time.monotonic()
    response = probe(budget)
    pending = response.get('pending')
    if response.get('enabled') is not True or not isinstance(pending, dict):
        return response
    try:
        awake = read_awake(response['boot_id'])
        if awake is None:
            return response
        evidence = {'awake':awake, 'observed_ns':time.monotonic_ns(),
                    'boot_id':response['boot_id'], 'generation':response['generation'],
                    'producer':response['producer'], 'sequence':pending['sequence'],
                    'last_monotonic_ns':response['last_monotonic_ns']}
    except (OSError, ValueError, TypeError, KeyError, AttributeError):
        return response
    remaining = budget-(time.monotonic()-start)
    return probe(remaining, {'pending_revalidation':evidence}) if remaining > 0 else response


class PulseState:
    def __init__(self):
        self.identity = None
        self.last = None
        self.consecutive = 0
        self.interrupted = False
        self.gaps = [0, 0, 0, 0]
        self.max_gap_ms = 0
        self.transitions = deque(maxlen=32)
        self.sequence = 0
        self.coverage = False
        self.pending = None

    def record(self, now, state):
        self.sequence += 1
        self.transitions.append(dict(sequence=self.sequence, monotonic_ns=now, wall=time.time(),
                                     state=state, identity=self.identity))

    def reset(self, now, reason):
        if self.last is not None:
            self.record(now, reason)
        self.coverage = False
        self.pending = None
        self.identity = self.last = None
        self.consecutive = 0
        self.interrupted = False

    def accept(self, identity, sent, now):
        if not 0 <= now - sent <= MAX_SAMPLE_AGE:
            return
        if self.identity != identity:
            self.reset(now, 'producer_changed')
            self.identity = identity
        if self.last is not None:
            gap = sent - self.last
            if gap <= 0:
                return
            milliseconds = gap // 1_000_000
            self.max_gap_ms = max(self.max_gap_ms, milliseconds)
            bucket = sum(gap > bound * SECOND for bound in (2.25, 4, 8))
            self.gaps[bucket] = min(self.gaps[bucket] + 1, 2**32 - 1)
            self.consecutive = min(self.consecutive + 1, 2) if gap <= 4 * SECOND else 1
        else:
            self.consecutive = 1
        self.last = sent
        self.coverage = self.interrupted or self.consecutive == 2
        if self.pending is not None and self.consecutive == 2:
            self.pending = None
        if self.interrupted and self.consecutive == 2:
            self.record(now, 'responsive_again')
            self.interrupted = False

    def check(self, now, awake):
        if self.last is None or now - self.last < THRESHOLD:
            return
        if awake is False:
            self.reset(now, 'suspended')
        elif awake is None and self.consecutive == 2 and not self.interrupted:
            self.record(now, 'session_continuity_unavailable')
            self.pending = {'sequence':self.sequence, 'last_monotonic_ns':self.last,
                            'producer':self.identity}
            self.coverage = False
            self.consecutive = 0
        elif awake is None:
            self.reset(now, 'session_continuity_unavailable')
        elif self.consecutive == 2 and not self.interrupted:
            self.record(now, 'response_gap')
            self.interrupted = True
            self.consecutive = 0


class FunctionalHealth:
    def __init__(self, runtime, boot):
        self.path = runtime / 'functional-health.sock'
        self.boot = boot
        self.generation = uuid.uuid4().hex
        self.socket = None
        self.next_tick = 0
        self.previous = None
        self.pulses = PulseState()
        self.senses = Store(DEFAULT_DIR)

    def open(self):
        listener = None
        try:
            listener = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM | socket.SOCK_NONBLOCK)
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_PASSCRED, 1)
            self.path.unlink(missing_ok=True)
            listener.bind(str(self.path))
            os.chmod(self.path, 0o600)
            self.socket = listener
        except OSError:
            if listener is not None:
                listener.close()

    def close(self):
        if self.socket is not None:
            self.socket.close()
            self.socket = None
            try:
                self.path.unlink(missing_ok=True)
            except OSError:
                pass

    def snapshot(self):
        p = self.pulses
        return dict(version=2, boot_id=self.boot, generation=self.generation,
                    captured_monotonic_ns=time.monotonic_ns(), captured_wall=time.time(), sequence=p.sequence,
                    coverage=p.coverage, enabled=self.socket is not None,
                    pending=p.pending,
                    last_monotonic_ns=p.last, producer=p.identity,
                    response_gap=p.interrupted, gap_buckets_ms=[2250, 4000, 8000],
                    gap_counts=p.gaps, max_gap_ms=p.max_gap_ms,
                    transitions=list(p.transitions))

    def session_awake(self):
        return session_awake(self.senses, self.boot)

    def revalidate(self, evidence):
        # The periodic CLI validates the Senses file; Core only checks identity and time.
        p = self.pulses
        now = time.monotonic_ns()
        if (not isinstance(evidence, dict) or p.pending is None or self.previous is None
                or self.socket is None or evidence.get('boot_id') != self.boot
                or evidence.get('generation') != self.generation
                or type(evidence.get('sequence')) is not int
                or evidence['sequence'] != p.pending['sequence']
                or evidence.get('producer') != list(p.identity)
                or evidence.get('last_monotonic_ns') != p.last
                or type(evidence.get('observed_ns')) is not int
                or not 0 <= now-evidence['observed_ns'] <= MAX_SAMPLE_AGE
                or not 0 <= now-self.previous[0] <= MAX_OBSERVER_GAP
                or abs(time.clock_gettime_ns(time.CLOCK_BOOTTIME)-self.previous[1]
                       -(now-self.previous[0])) > SECOND//4):
            return
        awake = evidence.get('awake')
        if awake is False:
            p.reset(now, 'suspended')
        elif awake is True and now-p.last >= THRESHOLD:
            p.pending = None
            p.record(now, 'response_gap')
            p.interrupted = p.coverage = True
            p.consecutive = 0

    def continuity_reason(self):
        senses = self.senses.read(boot=self.boot)['observations']
        observation = senses['system.sleeping']
        if observation['quality'] == 'KNOWN' and observation['value'] is True:
            return 'suspended'
        resumed = senses['system.resumed']
        if resumed['quality'] == 'KNOWN' and resumed['value'] is True:
            return 'suspended'
        return 'observer_continuity_lost'

    def receive(self, now):
        for _ in range(8):
            try:
                data, ancillary, flags, _ = self.socket.recvmsg(24, socket.CMSG_SPACE(CREDENTIALS.size))
            except BlockingIOError:
                break
            if flags & (socket.MSG_TRUNC | socket.MSG_CTRUNC):
                continue
            peer = next((CREDENTIALS.unpack(value) for level, kind, value in ancillary
                         if level == socket.SOL_SOCKET and kind == socket.SCM_CREDENTIALS
                         and len(value) == CREDENTIALS.size), None)
            if peer is None or not data.isdigit() or len(data) > 19:
                continue
            sent = int(data)
            if not 0 <= now - sent <= MAX_SAMPLE_AGE:
                continue
            identity = plasma_identity(*peer[:2])
            if identity is None:
                continue
            if self.pulses.interrupted and not self.session_awake():
                self.pulses.reset(now, 'session_continuity_unavailable')
            self.pulses.accept(identity, sent, now)

    def tick(self, boottime):
        if self.socket is None or boottime < self.next_tick:
            return
        self.next_tick = boottime + 0.5
        now = time.monotonic_ns()
        boot_ns = round(boottime * SECOND)
        previous = self.previous
        self.previous = now, boot_ns
        if previous is not None:
            mono_delta = now - previous[0]
            suspend_delta = boot_ns - previous[1] - mono_delta
            if not 0 <= mono_delta <= MAX_OBSERVER_GAP or abs(suspend_delta) > SECOND // 4:
                reason = 'observer_continuity_lost'
                if suspend_delta > SECOND // 4:
                    try:
                        reason = self.continuity_reason()
                    except (OSError, ValueError, KeyError, TypeError):
                        pass
                self.pulses.reset(now, reason)
        try:
            p = self.pulses
            if p.last is not None and now - p.last >= THRESHOLD:
                # Check before draining. A fresh arrival must not erase an observed gap.
                if plasma_identity(p.identity[0], os.getuid()) != p.identity:
                    p.reset(now, 'producer_exited')
                elif not p.interrupted and p.pending is None:
                    p.check(now, self.session_awake())
            self.receive(now)
        except (OSError, ValueError, KeyError, TypeError):
            self.pulses.reset(now, 'observation_unavailable')
