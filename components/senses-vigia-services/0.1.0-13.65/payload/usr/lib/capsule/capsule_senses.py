#!/usr/bin/env python3
"""Capsule Senses v1: standalone facts, no presentation or policy consumers.

Canonical reader: --read (validates lease/boot/TTL). --daemon receives signals.
Tier 1 remains event-driven. Tier 2 adds conservative 20s thermal sampling.
"""
from __future__ import annotations
import argparse
import fcntl
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
import uuid
from typing import Literal, TypedDict

VERSION = 1
IDLE_MS = 300_000
LEASE_SECONDS = 90
EVENT_TTL = 15
MAX_BYTES = 131_072
TIER1_SENSES = ('session.locked', 'input.idle_threshold', 'input.resumed',
          'system.sleeping', 'system.resumed')
SOURCES = {'session': 'org.freedesktop.ScreenSaver',
           'input': 'ext_idle_notifier_v1.v2.get_input_idle_notification',
           'system': 'org.freedesktop.login1.PrepareForSleep'}
DEFAULT_DIR = Path.home() / '.local/state/capsule/senses'
_BUNDLED_SENSES = Path(__file__).resolve().parent / 'senses'
_LEGACY_SENSES = Path.home() / '.local/lib/capsule/senses'
SENSES_LIB = Path(os.environ.get('CAPSULE_SENSES_LIB', str(_BUNDLED_SENSES if _BUNDLED_SENSES.is_dir() else _LEGACY_SENSES)))
HELPER = SENSES_LIB / 'idle-watch'
sys.path.insert(0, str(SENSES_LIB))
from tier2 import SPECS, Tier2
sys.path.insert(0, str(Path(__file__).resolve().parent))
from capsule_resource_probe import ResourceProbe
SENSES = TIER1_SENSES + tuple(SPECS)

def sense_spec(name):
    if name in SPECS:
        return SPECS[name]
    provider = name.split('.')[0]
    return provider, SOURCES[provider], ('seat' if provider == 'input' else 'session' if provider == 'session' else 'system')



class SenseObservation(TypedDict):
    version: int
    sense: str
    value: bool | dict | None
    source: str
    observed_at: float
    observed_boottime: float
    boot_id: str
    epoch: str
    generation: int
    quality: Literal['KNOWN', 'PARTIAL', 'UNKNOWN']
    scope: Literal['seat', 'session', 'system']
    resource: str | None
    freshness: Literal['FRESH', 'STALE', 'UNKNOWN']
    unknown_reason: str | None
    kind: Literal['state', 'event']
    valid_until_boottime: float | None
    threshold_ms: int | None

def clock():
    return time.time(), time.clock_gettime(time.CLOCK_BOOTTIME)

def boot_id():
    return Path('/proc/sys/kernel/random/boot_id').read_text().strip()

def unknown(o, reason, freshness='UNKNOWN'):
    return dict(o, value=None, quality='UNKNOWN', freshness=freshness, unknown_reason=reason)

class State:
    """Pure sensor state machine. Restart never reuses old facts as current evidence."""
    def __init__(self, now=clock, boot=None):
        self.now = now
        self.boot = boot or boot_id()
        self.epoch = uuid.uuid4().hex
        self.generations = {sense_spec(name)[0]: 0 for name in SENSES}
        self.observations: dict[str, SenseObservation] = {}
        for name in SENSES:
            self.set(name, None, 'STARTUP')

    def set(self, name, value, reason=None, resource=None, event=False, quality=None):
        if (name not in SENSES or (value is not None and
            (type(value) is not bool if name in TIER1_SENSES else not isinstance(value, dict)))):
            raise ValueError('invalid sense/value')
        if quality not in (None, 'KNOWN', 'PARTIAL', 'UNKNOWN'):
            raise ValueError('invalid quality')
        wall, mono = self.now()
        provider, source, scope = sense_spec(name)
        self.observations[name] = dict(
            version=VERSION, sense=name, value=value, source=source,
            observed_at=wall, observed_boottime=mono, boot_id=self.boot,
            epoch=self.epoch, generation=self.generations[provider],
            quality=(quality or 'KNOWN') if value is not None else 'UNKNOWN',
            scope=scope,
            resource=resource, freshness='FRESH' if value is not None else 'UNKNOWN',
            unknown_reason=reason, kind='event' if name.endswith('.resumed') else 'state',
            valid_until_boottime=mono + EVENT_TTL if event else None,
            threshold_ms=IDLE_MS if provider == 'input' else None)

    def invalidate(self, provider, reason):
        self.generations[provider] += 1
        for name in SENSES:
            if sense_spec(name)[0] == provider:
                self.set(name, None, reason)
                self.observations[name]['freshness'] = 'STALE'

    def idle_ready(self, seat):
        self.invalidate('input', 'AWAITING_INPUT_EVIDENCE')
        for name in ('input.idle_threshold', 'input.resumed'):
            self.observations[name]['resource'] = 'wl_seat:' + str(seat)

    def idle(self, resumed=False):
        resource = self.observations['input.idle_threshold']['resource']
        self.set('input.idle_threshold', not resumed, resource=resource)
        if resumed:
            self.set('input.resumed', True, resource=resource, event=True)

    def sleep(self, sleeping, transition=True):
        self.set('system.sleeping', sleeping)
        if sleeping or transition:
            self.invalidate('session', 'SUSPEND' if sleeping else 'RESUME_RESNAPSHOT')
            self.invalidate('input', 'SUSPEND' if sleeping else 'RESUME_RESUBSCRIBE')
        if not sleeping and transition:
            self.generations['system'] += 1
            self.set('system.sleeping', False)
            self.set('system.resumed', True, event=True)

    def snapshot(self):
        wall, mono = self.now()
        observations = {}
        for key, value in self.observations.items():
            expiry = value['valid_until_boottime']
            observations[key] = (unknown(value, 'EVENT_EXPIRED' if value['kind']=='event' else 'EVIDENCE_EXPIRED', 'STALE')
                                 if expiry is not None and mono >= expiry else dict(value))
        return dict(version=VERSION, epoch=self.epoch, boot_id=self.boot,
                    writer_pid=os.getpid(), written_at=wall, written_boottime=mono,
                    lease_until_boottime=mono + LEASE_SECONDS, observations=observations)

class Store:
    def __init__(self, directory):
        self.directory = Path(directory)
        self.path = self.directory / 'snapshot.json'
        self.lock = None

    def acquire(self):
        self.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.lock = open(self.directory / 'writer.lock', 'a')
        fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        # One fixed temp filename under exclusive ownership: no orphan accumulation.
        (self.directory / 'snapshot.tmp').unlink(missing_ok=True)

    def write(self, snapshot):
        data = json.dumps(snapshot, ensure_ascii=True, separators=(',', ':')).encode()
        if len(data) > MAX_BYTES:
            raise ValueError('snapshot size limit')
        temporary = self.directory / 'snapshot.tmp'
        fd = os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, 'wb') as out:
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
        os.replace(temporary, self.path)
        directory_fd = os.open(self.directory, os.O_DIRECTORY)
        try:
            os.fsync(directory_fd)
        finally:
            os.close(directory_fd)

    def read(self, now=clock, boot=None):
        current = State(now, boot)
        try:
            with self.path.open('rb') as source:
                data = source.read(MAX_BYTES + 1)
            if len(data) > MAX_BYTES:
                raise ValueError('size')
            result = json.loads(data)
            if (result['version'] != VERSION or not set(TIER1_SENSES) <= set(result['observations'])
                or not set(result['observations']) <= set(SENSES)):
                raise ValueError('schema')
            for name, o in result['observations'].items():
                if o['sense'] != name or o['version'] != VERSION or o['quality'] not in ('KNOWN', 'PARTIAL', 'UNKNOWN'):
                    raise ValueError('observation')
                if o['value'] is not None and (type(o['value']) is not bool if name in TIER1_SENSES else not isinstance(o['value'], dict)):
                    raise ValueError('value')
            mono = now()[1]
            reason = None
            # Read-only ownership test: opening never creates the lock file.
            with (self.directory / 'writer.lock').open('r') as lock:
                try:
                    fcntl.flock(lock, fcntl.LOCK_SH | fcntl.LOCK_NB)
                    reason = 'WRITER_NOT_RUNNING'
                except BlockingIOError:
                    pass
            if result['boot_id'] != current.boot:
                reason = 'BOOT_CHANGED'
            elif mono >= result['lease_until_boottime'] or mono < result['written_boottime']:
                reason = 'LEASE_EXPIRED'
            for name, o in result['observations'].items():
                expiry = o['valid_until_boottime']
                if reason or (expiry is not None and mono >= expiry):
                    result['observations'][name] = unknown(o, reason or ('EVENT_EXPIRED' if o['kind']=='event' else 'EVIDENCE_EXPIRED'), 'STALE')
            for name in SPECS:
                if name not in result['observations']:
                    result['observations'][name] = unknown(current.observations[name], 'NOT_IN_SNAPSHOT')
            resources = result.get('resources')
            stamp = resources.get('observed_boottime') if isinstance(resources,dict) else None
            if reason or type(stamp) not in (int,float) or not 0 <= mono-stamp <= 65:
                result['resources'] = None
            result['recent_history'] = ([] if reason else [e for e in result.get('recent_history', [])
                                         if e['valid_until_boottime'] > mono])
            return result
        except (OSError, ValueError, TypeError, KeyError, OverflowError):
            for provider in current.generations:
                current.invalidate(provider, 'SNAPSHOT_UNAVAILABLE_OR_CORRUPT')
            unavailable = current.snapshot()
            unavailable['writer_pid'] = None
            unavailable['lease_until_boottime'] = None
            return unavailable

class Daemon:
    def __init__(self, directory):
        import dbus
        from dbus.mainloop.glib import DBusGMainLoop
        from gi.repository import GLib, GLibUnix
        DBusGMainLoop(set_as_default=True)
        self.dbus, self.glib, self.glib_unix = dbus, GLib, GLibUnix
        self.state, self.store = State(), Store(directory)
        self.store.acquire()
        self.loop = GLib.MainLoop()
        self.stopping = False
        self.buses = {}
        self.tokens = dict(session=0, system=0)
        self.owners = dict(session=None, system=None)
        self.retry_delay = dict(session=1, system=1, input=1)
        self.retries = {}
        self.child = None
        self.wayland_watch = None
        self.buffer = b''
        self.write_failed = False
        self.checkpoints = 0
        self.tier2 = Tier2(self)
        self.resource_probe = ResourceProbe()
        self.resources = None
        self.resource_job = None

    def save(self):
        try:
            snapshot = self.state.snapshot()
            snapshot['recent_history'] = self.tier2.recent()
            snapshot['resources'] = self.resources
            snapshot['diagnostics'] = {'checkpoint_sequence':self.checkpoints + 1,
                                       'thermal':dict(self.tier2.thermal_stats)}
            self.store.write(snapshot)
            self.checkpoints += 1
            self.write_failed = False
        except (OSError, ValueError):
            # Do not leave previously KNOWN evidence leased indefinitely.
            if not self.write_failed:
                print('CapsuleSenses: checkpoint write failed', flush=True)
            self.write_failed = True
        else:
            self.tier2.checkpoint_written()
        return not self.stopping

    def checkpoint_tick(self):
        try:
            self.resources = self.resource_probe.sample()
        except (OSError, ValueError):
            self.resources = None
        alive = self.save()
        if (alive and not self.write_failed and self.resources and self.resources['edges']
                and (self.resource_job is None or self.resource_job.poll() is not None)):
            try:
                self.resource_job = subprocess.Popen(
                    ['/usr/bin/python3','-I','-B',str(Path(__file__).with_name('capsule_runtime.py')),
                     '--resource-edge'],
                    stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            except OSError:
                pass  # Existing periodic service remains the fallback.
        return alive

    def retry(self, provider, callback):
        if self.stopping or provider in self.retries:
            return
        delay = self.retry_delay[provider]
        self.retry_delay[provider] = min(60, delay * 2)
        def run():
            self.retries.pop(provider, None)
            if not self.stopping:
                if provider in ('session', 'system') and provider not in self.buses:
                    self.connect_bus(provider)
                else:
                    callback()
            return False
        self.retries[provider] = self.glib.timeout_add_seconds(delay, run)

    def connect_bus(self, provider):
        if self.stopping:
            return
        try:
            bus_type = self.dbus.bus.BUS_SESSION if provider == 'session' else self.dbus.bus.BUS_SYSTEM
            bus = self.dbus.bus.BusConnection(bus_type)
            self.buses[provider] = bus
            self.tier2.attach(provider, bus)
            bus.call_on_disconnection(lambda _: self.bus_lost(provider, bus))
            target = 'org.freedesktop.ScreenSaver' if provider == 'session' else 'org.freedesktop.login1'
            bus.add_signal_receiver(lambda name, old, new: self.owner_changed(provider, str(new))
                    if self.buses.get(provider) is bus else None,
                signal_name='NameOwnerChanged', dbus_interface='org.freedesktop.DBus',
                bus_name='org.freedesktop.DBus', path='/org/freedesktop/DBus', arg0=target)
            bus.add_signal_receiver(lambda value, sender=None: self.bus_event(provider, value, sender),
                signal_name='ActiveChanged' if provider == 'session' else 'PrepareForSleep',
                dbus_interface='org.freedesktop.ScreenSaver' if provider == 'session' else 'org.freedesktop.login1.Manager',
                path='/ScreenSaver' if provider == 'session' else '/org/freedesktop/login1',
                sender_keyword='sender')
            self.owner_changed(provider, str(bus.get_name_owner(target)))
            self.retry_delay[provider] = 1
        except self.dbus.DBusException:
            self.state.invalidate(provider, 'DBUS_UNAVAILABLE')
            self.save()
            old = self.buses.pop(provider, None)
            self.tier2.detach(provider)
            if old:
                old.close()
            self.retry(provider, lambda: self.connect_bus(provider))

    def bus_lost(self, provider, bus):
        if self.buses.get(provider) is not bus:
            return
        self.buses.pop(provider, None)
        if hasattr(self, 'tier2'):
            self.tier2.detach(provider)
        self.owners[provider] = None
        self.tokens[provider] += 1
        self.state.invalidate(provider, 'DBUS_DISCONNECTED')
        if provider == 'system':
            self.invalidate_sleep_gap()
        self.save()
        self.retry(provider, lambda: self.connect_bus(provider))

    def invalidate_sleep_gap(self):
        # A gap in logind coverage could have hidden sleep/resume. Do not invent resume.
        self.tokens['session'] += 1
        self.state.invalidate('session', 'SLEEP_COVERAGE_GAP')
        self.state.invalidate('input', 'SLEEP_COVERAGE_GAP')
        if hasattr(self, 'tier2'):
            self.tier2.revalidate(True)
        self.stop_wayland()

    def owner_changed(self, provider, owner):
        self.owners[provider] = owner or None
        self.tokens[provider] += 1
        self.state.invalidate(provider, 'DBUS_OWNER_CHANGED' if owner else 'DBUS_OWNER_MISSING')
        if provider == 'system':
            self.invalidate_sleep_gap()
        self.save()
        if owner:
            self.query(provider)

    def query(self, provider):
        bus, owner = self.buses.get(provider), self.owners[provider]
        if bus is None or owner is None or self.stopping:
            return
        token = self.tokens[provider]
        def valid():
            return self.tokens[provider] == token and self.buses.get(provider) is bus and not self.stopping
        def ok(value):
            if valid():
                if provider == 'session' and self.state.observations['system.sleeping']['value'] is True:
                    return
                if provider == 'session':
                    self.state.set('session.locked', bool(value), resource='dbus-owner:' + str(self.owners['session']))
                else:
                    self.state.sleep(bool(value), transition=False)
                    if hasattr(self, 'tier2'):
                        self.tier2.revalidate(bool(value))
                    self.state.observations['system.sleeping']['source'] = 'org.freedesktop.login1.Manager.PreparingForSleep'
                    if value:
                        self.stop_wayland()
                    else:
                        self.query('session')
                        self.start_wayland()
                self.save()
        def failed(error):
            if valid():
                self.state.invalidate(provider, 'DBUS_QUERY_FAILED')
                self.save()
                self.retry(provider, lambda: self.query(provider))
        if provider == 'session':
            args = ('/ScreenSaver', 'org.freedesktop.ScreenSaver', 'GetActive', '', ())
        else:
            args = ('/org/freedesktop/login1', 'org.freedesktop.DBus.Properties', 'Get', 'ss',
                    ('org.freedesktop.login1.Manager', 'PreparingForSleep'))
        try:
            bus.call_async(owner, *args, reply_handler=ok, error_handler=failed, timeout=3)
        except self.dbus.DBusException as error:
            failed(error)

    def bus_event(self, provider, value, sender):
        if self.stopping or sender != self.owners[provider] or sender is None:
            return
        self.tokens[provider] += 1  # Late initial snapshot must not overwrite a newer signal.
        if provider == 'session':
            if self.state.observations['system.sleeping']['value'] is True:
                return
            self.state.set('session.locked', bool(value), resource='dbus-owner:' + str(self.owners['session']))
        else:
            self.state.sleep(bool(value))
            if hasattr(self, 'tier2'):
                self.tier2.revalidate(bool(value))
            self.tokens['session'] += 1
            self.stop_wayland()
            if not value:
                self.query('session')
                self.start_wayland()
        self.save()

    def start_wayland(self):
        if self.stopping or self.child or self.state.observations['system.sleeping']['value'] is True:
            return
        try:
            self.child = subprocess.Popen([str(HELPER), str(IDLE_MS)], stdout=subprocess.PIPE,
                                          stderr=subprocess.DEVNULL, close_fds=True)
            os.set_blocking(self.child.stdout.fileno(), False)
            self.buffer = b''
            self.wayland_watch = self.glib.io_add_watch(self.child.stdout.fileno(),
                self.glib.IO_IN | self.glib.IO_HUP | self.glib.IO_ERR, self.wayland_io)
        except OSError:
            self.state.invalidate('input', 'WAYLAND_HELPER_UNAVAILABLE')
            self.save()
            self.retry('input', self.start_wayland)

    def stop_wayland(self):
        if self.wayland_watch:
            self.glib.source_remove(self.wayland_watch)
            self.wayland_watch = None
        if self.child:
            child, self.child = self.child, None
            child.terminate()
            try:
                child.wait(timeout=1)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait(timeout=1)
            child.stdout.close()

    def wayland_io(self, fd, condition):
        try:
            data = os.read(fd, 4096)
        except BlockingIOError:
            return True
        if not data or condition & (self.glib.IO_HUP | self.glib.IO_ERR):
            self.wayland_watch = None
            self.stop_wayland()
            self.state.invalidate('input', 'WAYLAND_DISCONNECTED')
            self.save()
            self.retry('input', self.start_wayland)
            return False
        self.buffer += data
        if len(self.buffer) > 4096:
            self.buffer = b''
            self.state.invalidate('input', 'WAYLAND_PROTOCOL_ERROR')
        while b'\n' in self.buffer:
            line, self.buffer = self.buffer.split(b'\n', 1)
            if line.startswith(b'READY ') and line[6:].isdigit():
                self.state.idle_ready(line[6:].decode('ascii'))
                self.retry_delay['input'] = 1
            elif line == b'IDLE':
                self.state.idle()
            elif line == b'RESUMED':
                self.state.idle(resumed=True)
            else:
                self.state.invalidate('input', 'WAYLAND_PROTOCOL_ERROR')
        self.save()
        return True

    def shutdown(self):
        self.stopping = True
        self.tier2.stop()
        self.stop_wayland()
        for provider in self.state.generations:
            self.state.invalidate(provider, 'PROCESS_STOPPED')
        self.save()
        self.loop.quit()
        return False

    def run(self):
        self.save()
        self.connect_bus('session')
        self.connect_bus('system')
        self.start_wayland()
        self.tier2.start()
        self.checkpoint_tick()
        self.glib.timeout_add_seconds(30, self.checkpoint_tick)
        for sig in (signal.SIGTERM, signal.SIGINT):
            self.glib_unix.signal_add(self.glib.PRIORITY_DEFAULT, sig, self.shutdown)
        self.loop.run()

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    command = parser.add_mutually_exclusive_group(required=True)
    command.add_argument('--read', action='store_true')
    command.add_argument('--daemon', action='store_true')
    args = parser.parse_args()
    if args.read:
        print(json.dumps(Store(DEFAULT_DIR).read(), ensure_ascii=False))
    else:
        Daemon(DEFAULT_DIR).run()
