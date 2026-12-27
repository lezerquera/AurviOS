"""Tier 2 providers for the existing Senses process. Facts only, no consumers.

Pure projections below deliberately omit titles, MAC addresses, serial numbers,
SSIDs and activity inference. Provider object identities are locally hashed.
"""
from __future__ import annotations
import hashlib
import math
from pathlib import Path
import re
import time

P = 'org.freedesktop.DBus.Properties'
OM = 'org.freedesktop.DBus.ObjectManager'
NM = 'org.freedesktop.NetworkManager'
UP = 'org.freedesktop.UPower'
MP = 'org.mpris.MediaPlayer2'
UD = 'org.freedesktop.UDisks2'
KW = 'org.kde.KWin.InputDeviceManager'
BZ = 'org.bluez'
THERMAL_SECONDS = 20
THERMAL_TTL = 65
MAX_ITEMS = 32
MAX_PLAYERS = 8
HISTORY_LIMIT = 16
HISTORY_TTL = 300
SPECS = {
    'network.state': ('network', NM, 'system'),
    'network.connectivity': ('network', NM + '.Connectivity', 'system'),
    'media.playback': ('media', MP + '.Player.PlaybackStatus', 'session'),
    'power.source': ('power', UP + '.OnBattery', 'system'),
    'power.devices': ('power', UP + '.Device', 'system'),
    'temperature': ('temperature', 'sysfs.hwmon', 'system'),
    'device.storage': ('storage', UD, 'system'),
    'device.input': ('devices_input', KW, 'session'),
    'device.bluetooth': ('bluetooth', BZ + '.Device1.Connected', 'system'),
}
PROVIDERS = {
    'network': ('system', NM), 'power': ('system', UP),
    'media': ('session', None), 'storage': ('system', UD),
    'devices_input': ('session', 'org.kde.KWin'), 'bluetooth': ('system', BZ),
}

def identity(subsystem, path):
    return subsystem + ':' + hashlib.sha256(str(path).encode()).hexdigest()[:24]

def boolean(value):
    # dbus.Boolean is an int subclass; avoid treating missing properties as False.
    return None if value is None else bool(value)

def number(value):
    try:
        result = float(value)
        return result if math.isfinite(result) else None
    except (TypeError, ValueError):
        return None

def projection(value, quality='KNOWN', reason=None):
    return value, quality, reason

def network(properties):
    states = {0:'UNKNOWN', 10:'ASLEEP', 20:'DISCONNECTED', 30:'DISCONNECTING',
              40:'CONNECTING', 50:'CONNECTED_LOCAL', 60:'CONNECTED_SITE', 70:'CONNECTED_GLOBAL'}
    connectivity = {0:'UNKNOWN', 1:'NONE', 2:'PORTAL', 3:'LIMITED', 4:'FULL'}
    code = properties.get('State')
    conn = properties.get('Connectivity')
    return {
        'network.state': projection(None, 'UNKNOWN', 'STATE_UNAVAILABLE') if code not in states or code == 0 else
            projection({'code':int(code), 'state':states[code],
                        'networking_enabled':boolean(properties.get('NetworkingEnabled'))}),
        'network.connectivity': projection(None, 'UNKNOWN', 'CONNECTIVITY_UNAVAILABLE') if conn not in connectivity or conn == 0 else
            projection({'code':int(conn), 'result':connectivity[conn], 'scope':'NETWORKMANAGER_PROBE',
                        'check_enabled':boolean(properties.get('ConnectivityCheckEnabled')),
                        'check_available':boolean(properties.get('ConnectivityCheckAvailable'))},
                       'PARTIAL', 'ENDPOINT_SPECIFIC_NOT_UNIVERSAL_INTERNET')}

def media(players, complete=True):
    rows = []
    for name, properties in sorted(players.items())[:MAX_PLAYERS]:
        status = str(properties.get('PlaybackStatus', 'UNKNOWN')).upper()
        if status not in ('PLAYING', 'PAUSED', 'STOPPED'): status = 'UNKNOWN'
        rows.append({'resource': identity('mpris', name), 'bus_name':name[:160],
                     'identity':str(properties['Identity'])[:80] if properties.get('Identity') else None,
                     'desktop_entry':str(properties['DesktopEntry'])[:80] if properties.get('DesktopEntry') else None,
                     'playback':status})
    complete = complete and len(players) <= MAX_PLAYERS
    statuses = {r['playback'] for r in rows}
    aggregate = next(iter(statuses)) if complete and len(statuses) == 1 else 'UNKNOWN'
    reason = ('ENUMERATION_INCOMPLETE' if not complete else 'NO_PLAYERS' if not rows else
              'MIXED_OR_UNKNOWN_PLAYER_STATES' if aggregate == 'UNKNOWN' else None)
    return {'media.playback':projection({'state':aggregate,'players':rows,'enumeration_complete':complete},
                                        'KNOWN' if aggregate != 'UNKNOWN' else 'PARTIAL', reason)}

def power(root, devices, complete=True):
    rows=[]
    type_names={1:'LINE_POWER',2:'BATTERY',3:'UPS',4:'MONITOR',5:'MOUSE',6:'KEYBOARD',
                7:'PDA',8:'PHONE',9:'MEDIA_PLAYER',10:'TABLET',11:'COMPUTER',12:'GAMING_INPUT',
                13:'PEN',14:'TOUCHPAD',15:'MODEM',16:'NETWORK',17:'HEADSET',18:'SPEAKERS',
                19:'HEADPHONES',20:'VIDEO',21:'OTHER_AUDIO',22:'REMOTE_CONTROL',23:'PRINTER',
                24:'SCANNER',25:'CAMERA',26:'WEARABLE',27:'TOY',28:'BLUETOOTH_GENERIC'}
    for path, props in sorted(devices.items())[:MAX_ITEMS]:
        kind=props.get('Type'); supply=boolean(props.get('PowerSupply')); present=boolean(props.get('IsPresent'))
        role=('SYSTEM_BATTERY' if kind == 2 and supply is True else
              'PERIPHERAL' if supply is False else 'SYSTEM_OTHER' if supply is True else 'UNKNOWN')
        rows.append({'resource':identity('upower',path),'type_code':int(kind) if kind is not None else None,
                     'type':type_names.get(kind,'OTHER_OR_UNKNOWN'),'role':role,
                     'power_supply':supply,'present':present,'percentage':number(props.get('Percentage')),
                     'state_code':int(props['State']) if props.get('State') is not None else None})
    complete=complete and len(devices)<=MAX_ITEMS
    typed=all(r['type_code'] is not None and r['power_supply'] is not None and r['present'] is not None for r in rows)
    main=any(r['role']=='SYSTEM_BATTERY' and r['present'] is True for r in rows)
    main_present=True if main else False if complete and typed else None
    on_battery=boolean(root.get('OnBattery'))
    return {
        'power.source':projection(None,'UNKNOWN','ON_BATTERY_UNAVAILABLE') if on_battery is None else
            projection({'on_battery':on_battery,'reported_source':'BATTERY' if on_battery else 'NOT_ON_BATTERY'}),
        'power.devices':projection({'devices':rows,'main_battery_present':main_present,'enumeration_complete':complete},
                                   'KNOWN' if complete and typed else 'PARTIAL',None if complete and typed else 'DEVICE_EVIDENCE_INCOMPLETE')}

def storage(objects):
    rows=[]
    for path, interfaces in sorted(objects.items()):
        block=interfaces.get(UD+'.Block')
        if block is None: continue
        drive=str(block.get('Drive','/'))
        rows.append({'resource':identity('udisks-block',path),'registered':True,
                     'group':identity('udisks-drive',drive) if drive!='/' else None,
                     'group_evidence':'UDISKS_BLOCK_DRIVE' if drive!='/' else None,
                     'size_bytes':int(block['Size']) if block.get('Size') is not None else None})
    complete=len(rows)<=MAX_ITEMS
    return {'device.storage':projection({'devices':rows[:MAX_ITEMS],'enumeration_complete':complete},
                                        'KNOWN' if complete else 'PARTIAL',None if complete else 'CAPACITY_LIMIT')}

def input_devices(names, sysroot=Path('/sys/class/input')):
    rows=[]
    for name in sorted(set(str(x) for x in names))[:MAX_ITEMS]:
        group=None
        if re.fullmatch(r'event[0-9]+',name):
            try:
                path=(Path(sysroot)/name/'device').resolve(strict=True)
                for parent in (path,*path.parents):
                    if (parent/'idVendor').is_file() and (parent/'idProduct').is_file():
                        group=identity('usb-sysfs',parent); break
            except OSError: pass
        rows.append({'resource':'kwin-input:'+name[:80],'registered':True,'group':group,
                     'group_evidence':'SHARED_USB_SYSFS_ANCESTOR' if group else None})
    complete=len(names)<=MAX_ITEMS
    return {'device.input':projection({'devices':rows,'enumeration_complete':complete},
                                      'KNOWN' if complete else 'PARTIAL',None if complete else 'CAPACITY_LIMIT')}

def bluetooth(objects):
    rows=[]
    for path, interfaces in sorted(objects.items()):
        props=interfaces.get(BZ+'.Device1')
        if props is not None:
            rows.append({'resource':identity('bluez-device',path),'known_to_bluez':True,
                         'connected':boolean(props.get('Connected'))})
    complete=len(rows)<=MAX_ITEMS
    known=all(r['connected'] is not None for r in rows)
    return {'device.bluetooth':projection({'devices':rows[:MAX_ITEMS],'enumeration_complete':complete},
                                          'KNOWN' if complete and known else 'PARTIAL',
                                          None if complete and known else 'DEVICE_EVIDENCE_INCOMPLETE')}

def temperatures(root=Path('/sys/class/hwmon')):
    root=Path(root)
    if not root.is_dir(): return {'temperature':projection(None,'UNKNOWN','HWMON_UNAVAILABLE')}
    rows=[]
    try:
        chips=sorted(root.glob('hwmon*'))
        for chip in chips:
            inputs=sorted(chip.glob('temp*_input'))
            try: name=(chip/'name').read_text().strip()[:64]
            except OSError: name='unknown'
            try: device=(chip/'device').resolve(strict=True)
            except OSError: device=Path(re.sub(r'/hwmon/hwmon[0-9]+$','',str(chip.resolve())))
            category=('CPU' if name in ('k10temp','coretemp') else 'GPU' if name in ('amdgpu','nouveau') else
                      'NVME' if name=='nvme' else 'WIFI' if name.startswith('iwlwifi') else 'BOARD_OR_OTHER')
            for source in inputs:
                channel=source.name.removesuffix('_input')
                try: label=(chip/(channel+'_label')).read_text().strip()[:64]
                except OSError: label=None
                try:
                    value=int(source.read_text().strip())/1000
                    fault=chip/(channel+'_fault')
                    if fault.exists() and int(fault.read_text().strip())!=0: value=None
                except (OSError, ValueError): value=None
                rows.append({'resource':identity('hwmon',str(device)+'|'+name+'|'+channel),
                             'chip':name,'channel':channel,'label':label,'category':category,
                             'celsius':value,'quality':'KNOWN' if value is not None else 'UNKNOWN'})
    except OSError: return {'temperature':projection(None,'UNKNOWN','HWMON_ENUMERATION_FAILED')}
    rows.sort(key=lambda r:r['resource'])
    complete=len(rows)<=MAX_ITEMS
    known=all(r['celsius'] is not None for r in rows)
    return {'temperature':projection({'sensors':rows[:MAX_ITEMS],'enumeration_complete':complete},
                                      'KNOWN' if complete and known else 'PARTIAL',
                                      None if complete and known else 'SENSOR_EVIDENCE_INCOMPLETE')}

def thermal_significant(previous, current):
    if previous is None: return True
    old, new = previous['temperature'],current['temperature']
    if old[1:] != new[1:] or old[0] is None or new[0] is None: return old != new
    if old[0]['enumeration_complete'] != new[0]['enumeration_complete']: return True
    a={r['resource']:r for r in old[0]['sensors']}; b={r['resource']:r for r in new[0]['sensors']}
    if a.keys()!=b.keys(): return True
    for key, row in a.items():
        other=b[key]
        if {k:v for k,v in row.items() if k!='celsius'} != {k:v for k,v in other.items() if k!='celsius'}: return True
        x,y=row['celsius'],other['celsius']
        if (x is None)!=(y is None) or (x is not None and abs(x-y)>=1.0): return True
    return False

class Source:
    """One bounded async refresh at a time; generation/revision reject stale replies."""
    def __init__(self, tier, key, bus):
        self.tier,self.key,self.bus=tier,key,bus
        self.owner=None; self.players={}; self.dead=False; self.revision=0
        self.scheduled=None; self.busy=False; self.backoff=2

    def invalidate(self, reason):
        self.revision+=1
        self.tier.host.state.invalidate(self.key,reason)
        self.tier.clear_devices(self.key)
        self.tier.changed()

    def dispose(self, reason):
        self.dead=True; self.invalidate(reason)
        if self.scheduled: self.tier.glib.source_remove(self.scheduled); self.scheduled=None

    def owner_change(self, owner):
        if self.dead: return
        self.owner=str(owner) or None
        self.invalidate('DBUS_OWNER_CHANGED' if owner else 'DBUS_OWNER_MISSING')
        self.request()

    def discover(self):
        if self.key=='media': self.owner='multi-player'; self.request(); return
        stamp=self.revision
        name=PROVIDERS[self.key][1]
        def found(owner):
            if not self.dead and stamp==self.revision: self.owner_change(owner)
        def missing(_):
            if not self.dead and stamp==self.revision: self.owner_change('')
        self.call('org.freedesktop.DBus','/org/freedesktop/DBus','org.freedesktop.DBus',
                  'GetNameOwner','s',(name,),found,missing)

    def request(self):
        if self.dead: return
        self.revision+=1
        if self.scheduled or self.busy: return
        self.scheduled=self.tier.glib.timeout_add(300,self.refresh)

    def call(self, owner, path, iface, method, signature, args, ok, fail):
        def safe_ok(*values):
            if self.dead: return
            try: ok(*values)
            except Exception as exc: fail(exc)
        try:
            self.bus.call_async(owner,path,iface,method,signature,args,
                                reply_handler=safe_ok,error_handler=fail,timeout=3)
        except Exception as exc: fail(exc)

    def refresh(self):
        self.scheduled=None
        if self.dead or self.busy or not self.owner: return False
        self.busy=True; stamp=self.revision
        def done(result=None):
            if self.dead: return
            self.busy=False
            if stamp!=self.revision: self.request(); return
            if result is None:
                self.invalidate('DBUS_QUERY_FAILED')
                self.scheduled=self.tier.glib.timeout_add_seconds(self.backoff,self.refresh)
                self.backoff=min(60,self.backoff*2)
            else:
                self.backoff=2
                self.tier.publish(self.key,result)
        self.fetch(done)
        return False

    def fetch(self, done):
        fail=lambda _:done()
        def getall(path, iface, ok, error=fail):
            self.call(self.owner,path,P,'GetAll','s',(iface,),ok,error)
        if self.key=='network':
            getall('/org/freedesktop/NetworkManager',NM,lambda p:done(network(p)))
        elif self.key=='devices_input':
            self.call(self.owner,'/org/kde/KWin/InputDevice',P,'Get','ss',(KW,'devicesSysNames'),
                      lambda names:done(input_devices(names)),fail)
        elif self.key in ('storage','bluetooth'):
            self.call(self.owner,'/org/freedesktop/UDisks2' if self.key=='storage' else '/',OM,
                      'GetManagedObjects','',(),lambda objects:done((storage if self.key=='storage' else bluetooth)(objects)),fail)
        elif self.key=='power':
            def root_ready(root):
                def enumerated(paths):
                    paths=list(paths)
                    if len(paths)>MAX_ITEMS: done(); return
                    results={}; remaining=set(str(x) for x in paths)
                    if not remaining: done(power(root,{})); return
                    finished=False
                    def received(path, props):
                        nonlocal finished
                        if finished: return
                        if props is None: finished=True; done(); return
                        results[path]=props; remaining.discard(path)
                        if not remaining: finished=True; done(power(root,results))
                    for path in list(remaining):
                        getall(path,UP+'.Device',lambda props,p=path:received(p,props),lambda _,p=path:received(p,None))
                self.call(self.owner,'/org/freedesktop/UPower',UP,'EnumerateDevices','',(),enumerated,fail)
            getall('/org/freedesktop/UPower',UP,root_ready)
        elif self.key=='media':
            def names_ready(names):
                names=sorted(str(n) for n in names if str(n).startswith(MP+'.'))
                complete=len(names)<=MAX_PLAYERS
                names=names[:MAX_PLAYERS]; results={}; remaining=set(names)
                self.players={}
                if not names: done(media({})); return
                def player_done(name, props):
                    if name not in remaining: return
                    remaining.remove(name); results[name]=props
                    if not remaining: done(media(results,complete))
                for name in names:
                    def owned(owner, name=name):
                        if self.dead: return
                        self.players[name]=str(owner)
                        props={}; pending={'PlaybackStatus','Identity','DesktopEntry'}
                        def got(key, value):
                            props[key]=value; pending.discard(key)
                            if not pending: player_done(name,props)
                        for key in tuple(pending):
                            iface=MP+'.Player' if key=='PlaybackStatus' else MP
                            self.call(str(owner),'/org/mpris/MediaPlayer2',P,'Get','ss',(iface,key),
                                      lambda value,k=key:got(k,value),lambda _,k=key:got(k,None))
                    self.call('org.freedesktop.DBus','/org/freedesktop/DBus','org.freedesktop.DBus',
                              'GetNameOwner','s',(name,),owned,lambda _,n=name:player_done(n,{}))
            self.call('org.freedesktop.DBus','/org/freedesktop/DBus','org.freedesktop.DBus',
                      'ListNames','',(),names_ready,fail)

class Tier2:
    def __init__(self, host):
        self.host=host; self.glib=host.glib; self.sources={}; self.matches={}
        self.flush_timer=None; self.thermal_timer=None; self.sleeping=False
        self.last_thermal=None; self.last_devices={}; self.history=[]
        self.thermal_stats={'samples':0,'total_ms':0.0,'max_ms':0.0}

    def changed(self):
        if not self.host.stopping and self.flush_timer is None:
            self.flush_timer=self.glib.timeout_add(500,self.flush)

    def flush(self):
        self.flush_timer=None
        if not self.host.stopping: self.host.save()
        return False

    def checkpoint_written(self):
        # An immediate Tier 1 or periodic checkpoint publishes the same
        # complete state as a pending Tier 2 flush. Cancel only after the
        # snapshot and its directory have both been synchronized.
        if self.flush_timer is not None:
            self.glib.source_remove(self.flush_timer)
            self.flush_timer = None

    def publish(self, provider, result, durable=True):
        changed=False
        for name,(value,quality,reason) in result.items():
            old=self.host.state.observations[name]
            changed |= (old['value'],old['quality'],old['unknown_reason'])!=(value,quality,reason)
            self.host.state.set(name,value,reason,quality=quality)
            if name=='temperature':
                self.host.state.observations[name]['valid_until_boottime']=self.host.state.now()[1]+THERMAL_TTL
            if name in ('power.devices','device.storage','device.input','device.bluetooth'):
                self.record_hotplug(name,value,quality)
        if changed and durable: self.changed()

    def record_hotplug(self, name, value, quality):
        if not value or quality!='KNOWN' or not value.get('enumeration_complete'):
            self.last_devices.pop(name,None)
            return
        current={r['resource']:r for r in value['devices']}
        old=self.last_devices.get(name)
        self.last_devices[name]=current
        if old is None: return  # Initial inventory/reconnect is not a hotplug transition.
        events=[]
        for resource in current.keys()-old.keys():
            events.append((resource,'DISCOVERED' if name=='device.bluetooth' else 'REGISTERED'))
        for resource in old.keys()-current.keys(): events.append((resource,'REMOVED_FROM_PROVIDER'))
        if name=='device.bluetooth':
            for resource in current.keys()&old.keys():
                before,after=old[resource]['connected'],current[resource]['connected']
                if before is not None and after is not None and before!=after:
                    events.append((resource,'CONNECTED' if after else 'DISCONNECTED'))
        if name=='power.devices':
            for resource in current.keys()&old.keys():
                before,after=old[resource]['present'],current[resource]['present']
                if before is not None and after is not None and before!=after:
                    events.append((resource,'PRESENT' if after else 'NOT_PRESENT'))
        grouped={}
        for resource,change in events:
            row=current.get(resource,old.get(resource))
            group=row.get('group') if row.get('group_evidence') else None
            grouped.setdefault((group or resource,change),[]).append(resource)
        for (resource,change),members in sorted(grouped.items()):
            template=dict(self.host.state.observations[name])
            template.update(sense='device.hotplug',kind='event',resource=resource,
                            value={'subsystem':name,'change':change,'members':sorted(members)},valid_until_boottime=self.host.state.now()[1]+HISTORY_TTL)
            self.history.append(template)
        self.history=self.history[-HISTORY_LIMIT:]

    def recent(self):
        now=self.host.state.now()[1]
        self.history=[event for event in self.history if event['valid_until_boottime']>now]
        return list(self.history)

    def attach(self, side, bus):
        self.detach(side)
        matches=[]; self.matches[side]=matches
        def owner_changed(name, old, new):
            name=str(name)
            for key, source in list(self.sources.items()):
                if source.bus is not bus: continue
                if key=='media' and name.startswith(MP+'.'): source.request()
                elif name==PROVIDERS[key][1]:
                    self.clear_devices(key); source.owner_change(new)
        matches.append(bus.add_signal_receiver(owner_changed, signal_name='NameOwnerChanged',
            dbus_interface='org.freedesktop.DBus',bus_name='org.freedesktop.DBus',path='/org/freedesktop/DBus'))
        def props(iface, changed, invalidated, sender=None, path=None):
            iface=str(iface); fields=set(changed)|set(invalidated)
            for key, source in list(self.sources.items()):
                if source.bus is not bus or source.dead: continue
                if key=='media':
                    if sender in source.players.values() and ((iface==MP+'.Player' and 'PlaybackStatus' in fields) or
                                                              (iface==MP and fields&{'Identity','DesktopEntry'})):
                        source.request()
                elif sender==source.owner:
                    relevant=(key=='network' and iface==NM and fields&{'State','Connectivity','NetworkingEnabled','ConnectivityCheckEnabled','ConnectivityCheckAvailable'} or
                        key=='power' and (iface==UP and 'OnBattery' in fields or iface==UP+'.Device' and fields&{'Type','PowerSupply','IsPresent','Percentage','State'}) or
                        key=='bluetooth' and iface==BZ+'.Device1' and 'Connected' in fields or
                        key=='devices_input' and iface==KW and 'devicesSysNames' in fields or
                        key=='storage' and iface==UD+'.Block' and fields&{'Drive','Size'})
                    if relevant: source.request()
        matches.append(bus.add_signal_receiver(props, signal_name='PropertiesChanged',dbus_interface=P,
                                               sender_keyword='sender',path_keyword='path'))
        def event(*args, sender=None, **kwargs):
            for source in list(self.sources.values()):
                if source.bus is bus and sender==source.owner: source.request()
        for signal_name, iface in [('InterfacesAdded',OM),('InterfacesRemoved',OM),
                                    ('DeviceAdded',UP),('DeviceRemoved',UP),('deviceAdded',KW),('deviceRemoved',KW)]:
            matches.append(bus.add_signal_receiver(event,signal_name=signal_name,dbus_interface=iface,sender_keyword='sender'))
        for key,(which,_) in PROVIDERS.items():
            if which==side:
                source=Source(self,key,bus); self.sources[key]=source; source.discover()

    def clear_devices(self, key):
        for name,(provider,_,_) in SPECS.items():
            if provider==key: self.last_devices.pop(name,None)

    def detach(self, side):
        for match in self.matches.pop(side,[]): match.remove()
        for key in list(self.sources):
            if PROVIDERS[key][0]==side:
                self.sources.pop(key).dispose('DBUS_DISCONNECTED')
                self.clear_devices(key)

    def revalidate(self, sleeping):
        self.sleeping=sleeping
        for side in ('session','system'): self.detach(side)
        self.host.state.invalidate('temperature','SUSPEND' if sleeping else 'RESUME_REENUMERATION')
        self.last_thermal=None
        if not sleeping:
            for side,bus in self.host.buses.items(): self.attach(side,bus)
            self.poll_temperature()
        self.changed()

    def poll_temperature(self):
        if self.host.stopping: return False
        if self.sleeping: return True
        start=time.perf_counter()
        result=temperatures()
        significant=thermal_significant(self.last_thermal,result)
        self.publish('temperature',result,durable=significant)
        if significant: self.last_thermal=result
        ms=(time.perf_counter()-start)*1000
        self.thermal_stats['samples']+=1
        self.thermal_stats['total_ms']+=ms
        self.thermal_stats['max_ms']=max(ms,self.thermal_stats['max_ms'])
        return True

    def start(self):
        self.poll_temperature()
        self.thermal_timer=self.glib.timeout_add_seconds(THERMAL_SECONDS,self.poll_temperature)

    def stop(self):
        for side in ('session','system'): self.detach(side)
        for timer in (self.flush_timer,self.thermal_timer):
            if timer: self.glib.source_remove(timer)
        self.flush_timer=self.thermal_timer=None
