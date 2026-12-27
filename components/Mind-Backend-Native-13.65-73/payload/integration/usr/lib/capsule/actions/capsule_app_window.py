"""Bounded, read-only KWin check for an active Dolphin window; no permanent script.
No titles, URLs, documents, PID inventory or window identifiers are collected.
Imported without desktop I/O; probe() is called only by an authorized app.open.
"""
import json
import tempfile
import time
import uuid
from pathlib import Path

SCRIPT = r'''(function(){
"use strict";
const target=__RECEIVER__;
const identifiers=__IDENTIFIERS__;
function inspect(){
 try {
  const w=workspace.activeWindow;
  const desktop=w ? w.desktopFileName : undefined;
  const klass=w && !desktop ? w.resourceClass : undefined;
  const identity=identifiers.includes(desktop || klass);
  const verified=!!w && identity && w.active===true && w.normalWindow===true &&
       w.minimized===false && w.hidden===false && w.deleted===false &&
       w.width>0 && w.height>0;
  if(verified) callDBus(target,"/CapsuleAppWindow","org.capsule.AppWindow","Observed",true);
 } catch (_) {}
}
workspace.windowActivated.connect(inspect);
inspect();
})();'''


def probe(*, deadline=None, application="dolphin"):
    """Return UNKNOWN unless authenticated observation AND unload are confirmed.
    Existing active windows may satisfy this check; it does not prove creation.
    """
    identifiers={'dolphin':['org.kde.dolphin','dolphin'],
                 'konsole':['org.kde.konsole','konsole'],
                 'plasma-systemmonitor':['org.kde.plasma-systemmonitor','plasma-systemmonitor'],
                 'capsule-vigia-ui':['org.capsuleos.Vigia','capsule-vigia-ui']}
    if application not in identifiers:
        return {'window_verified':False,'verification':'APP_NOT_ALLOWLISTED'}
    out={'window_verified':False,'verification':'UNAVAILABLE','method':'kwin-active-window-v1' if application!='dolphin' else 'kwin-active-dolphin-v1',
         'scope':'ACTIVE_NORMAL_NONMINIMIZED_WINDOW_NOT_NEW_WINDOW_OR_HUMAN_PERCEPTION'}
    if deadline is not None and deadline-time.monotonic()<1:
        return dict(out,verification='DEADLINE_INSUFFICIENT')
    bus=receiver=None;attempted=False;scripting=None;timer=None;observed=False
    plugin='capsule-app-window-'+uuid.uuid4().hex
    try:
        import dbus,dbus.service
        from dbus.mainloop.glib import DBusGMainLoop
        from gi.repository import GLib
        DBusGMainLoop(set_as_default=True)
        bus=dbus.SessionBus(private=True)
        owner=str(bus.get_name_owner('org.kde.KWin'))
        loop=GLib.MainLoop()
        class Receiver(dbus.service.Object):
            @dbus.service.method('org.capsule.AppWindow',in_signature='b',out_signature='',sender_keyword='sender')
            def Observed(self,valid,sender=None):
                nonlocal observed
                if str(sender)==owner and bool(valid):
                    observed=True;loop.quit()
        receiver=Receiver(bus,'/CapsuleAppWindow')
        scripting=dbus.Interface(bus.get_object(owner,'/Scripting'),'org.kde.kwin.Scripting')
        limit=5.0 if application=='plasma-systemmonitor' else 2.0
        duration=min(limit,max(0.1,deadline-time.monotonic()-0.6)) if deadline else limit
        with tempfile.TemporaryDirectory(prefix='capsule-app-window-') as directory:
            path=Path(directory)/'check.js'
            path.write_text(SCRIPT.replace('__RECEIVER__',json.dumps(bus.get_unique_name())).replace('__IDENTIFIERS__',json.dumps(identifiers[application])))
            attempted=True
            sid=int(scripting.loadScript(str(path),plugin,signature='ss',timeout=0.5))
            if sid<0:raise RuntimeError('load rejected')
            script=dbus.Interface(bus.get_object(owner,'/Scripting/Script'+str(sid)),'org.kde.kwin.Script')
            def expired():
                nonlocal timer
                timer=None;loop.quit();return False
            timer=GLib.timeout_add(max(1,int(duration*1000)),expired)
            script.run(timeout=0.5)
            if not observed:loop.run()
            # Recheck ownership: a compositor restart invalidates the observation.
            out['verification']='OBSERVED' if observed and str(bus.get_name_owner('org.kde.KWin'))==owner else 'NOT_OBSERVED'
    except Exception:
        out['verification']='UNAVAILABLE'  # Never expose D-Bus exception strings or paths.
    finally:
        if timer is not None:
            try:GLib.source_remove(timer)
            except Exception:pass
        cleaned=not attempted
        if attempted and scripting is not None:
            try:
                scripting.unloadScript(plugin,timeout=0.5)
                cleaned=not bool(scripting.isScriptLoaded(plugin,timeout=0.5))
            except Exception:cleaned=False
        out['cleanup']='UNLOADED' if attempted and cleaned else 'NOT_LOADED' if not attempted else 'UNVERIFIED'
        if not cleaned:
            out['verification']='CLEANUP_UNVERIFIED'
            out['cleanup_plugin']=plugin
        out['window_verified']=out['verification']=='OBSERVED' and cleaned
        if receiver is not None:
            try:receiver.remove_from_connection()
            except Exception:pass
        if bus is not None:
            try:bus.close()
            except Exception:pass
    return out
