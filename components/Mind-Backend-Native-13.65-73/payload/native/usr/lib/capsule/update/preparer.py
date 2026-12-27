#!/usr/bin/python -I
"""D-Bus activation for preparation only. UID comes from the system bus."""
import os
import re
import subprocess
import sys
import tarfile
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

sys.path.insert(0,'/usr/lib/capsule/update')
from contracts import boot, local_session, STATE, write
from stage import prepare
from executor import controls

NAME = 'org.capsuleos.LocalUpdatePreparation'
PATH = '/org/capsuleos/LocalUpdatePreparation'
REQUEST = STATE/'last-preparation'
DBusGMainLoop(set_as_default=True)

class Preparation(dbus.service.Object):
    def __init__(self, name, bus):
        super().__init__(name, PATH)
        self.bus = bus

    @dbus.service.method(NAME, in_signature='s', out_signature='s', sender_keyword='sender')
    def Prepare(self, key, sender=None):
        if not sender or not re.fullmatch(r'[0-9a-f]{64}', key):
            return 'unavailable'
        try:
            uid = self.bus.get_unix_user(sender)
            if uid != local_session()[1]:
                return 'unauthorized'
            current = time.clock_gettime_ns(time.CLOCK_BOOTTIME)
            if REQUEST.exists():
                prior_boot, prior_ns = REQUEST.read_text().split()
                if prior_boot == boot() and 0 <= current - int(prior_ns) < 12_000_000_000:
                    return 'busy'
            write(REQUEST, f'{boot()} {current}\n'.encode())
            prepare(uid, str(key))
            return 'ready'
        except (OSError,ValueError,KeyError,RuntimeError,subprocess.SubprocessError,tarfile.TarError) as exc:
            print('PLAN_REJECTED', type(exc).__name__, flush=True)
            if str(exc)=='La consulta y el plan vigente difieren':
                return 'changed'
            if str(exc) in ('protected', 'space'):
                return str(exc)
            return 'blocked'

    @dbus.service.method(NAME, in_signature='sss', out_signature='b', sender_keyword='sender')
    def Control(self, op, proof, action, sender=None):
        try:
            uid = self.bus.get_unix_user(sender)
            if uid != local_session()[1] or action not in ('cancel', 'resume'):
                return False
            return controls(str(op), str(proof), uid, str(action))
        except (OSError, KeyError, ValueError, RuntimeError, subprocess.SubprocessError, dbus.DBusException):
            return False

if __name__=='__main__':
    assert os.geteuid()==0
    bus = dbus.SystemBus()
    bus_name = dbus.service.BusName(NAME,bus=bus,do_not_queue=True)
    service = Preparation(bus_name,bus)
    loop = GLib.MainLoop()
    GLib.timeout_add_seconds(30, lambda: (loop.quit(), False)[1])
    loop.run()
