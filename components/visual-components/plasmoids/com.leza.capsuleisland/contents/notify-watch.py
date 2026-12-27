"""Observe only desktop Notify calls; keep a short private, volatile queue."""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

runtime = Path(os.environ['XDG_RUNTIME_DIR']) / 'capsule-island-notify'
runtime.mkdir(mode=0o700, exist_ok=True)
state = runtime / 'events.json'
heartbeat = runtime / 'heartbeat'

if '--watch' not in sys.argv:
    heartbeat.touch(mode=0o600)
    lock = open(runtime / 'lock', 'a')
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        pass
    else:
        subprocess.Popen([sys.executable, __file__, '--watch'],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    lock.close()
    try:
        print(state.read_text())
    except (FileNotFoundError, OSError):
        print('[]')
    sys.exit(0)

lock = open(runtime / 'lock', 'a')
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    sys.exit(0)

import dbus
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
DBusGMainLoop(set_as_default=True)
bus = dbus.SessionBus(private=True)
events = []
loop = GLib.MainLoop()

def receive(connection, message):
    if message.get_interface() != 'org.freedesktop.Notifications' or message.get_member() != 'Notify':
        return
    args = message.get_args_list()
    if len(args) < 5:
        return
    now = time.time()
    events.append(dict(id=time.time_ns(), created=now * 1000,
                       app=str(args[0]), icon=str(args[2]),
                       title=str(args[3]), body=str(args[4]),
                       desktopEntry=str(args[6].get('desktop-entry', '')) if len(args) > 6 else '',
                       notifyRcName=str(args[6].get('x-kde-appname', '')) if len(args) > 6 else ''))
    events[:] = [event for event in events[-16:] if event['created'] > (now - 30) * 1000]
    temporary = runtime / 'events.tmp'
    temporary.write_text(json.dumps(events))
    temporary.chmod(0o600)
    temporary.replace(state)

bus.add_message_filter(receive)
bus.call_blocking('org.freedesktop.DBus', '/org/freedesktop/DBus',
                 'org.freedesktop.DBus.Monitoring', 'BecomeMonitor', 'asu',
                 (["type='method_call',interface='org.freedesktop.Notifications',member='Notify'"], 0))

def check_alive():
    if events and time.time() * 1000 - events[-1]['created'] > 30000:
        events.clear()
        state.unlink(missing_ok=True)
    if time.time() - heartbeat.stat().st_mtime > 90:
        state.unlink(missing_ok=True)
        loop.quit()
        return False
    return True

GLib.timeout_add_seconds(15, check_alive)
loop.run()
