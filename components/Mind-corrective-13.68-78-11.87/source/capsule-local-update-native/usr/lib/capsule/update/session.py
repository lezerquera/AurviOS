#!/usr/bin/python -I
"""Read-only per-user projection. Only the packaged Polkit action can commit."""
import json
import re
import tempfile
import os
from pathlib import Path
import stat
import subprocess
import sys
import threading
import time
sys.path.insert(0, '/usr/lib/capsule/update')
from native_root_state import private_dir, receipts, LEAF as NATIVE_LEAF, read as read_native
from native_case import CaseStore,result as case_result,compose_receipt,localize_case_presentation
from diagnostic_anchor import merge_history,with_history,HistoryStore

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import Gio, GLib

PUBLIC=Path('/var/lib/capsule/local-update/public')
NAME='org.capsuleos.LocalUpdate'
OBJECT='/org/capsuleos/LocalUpdate'
PREPARATION="org.capsuleos.LocalUpdatePreparation"
BOOT=Path('/proc/sys/kernel/random/boot_id').read_text().strip()

def read_state():
    try:
        fd=os.open(PUBLIC/'state.json',os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        with os.fdopen(fd,'rb') as f:
            mode=os.fstat(f.fileno())
            if not stat.S_ISREG(mode.st_mode) or mode.st_uid!=0 or mode.st_mode&0o022:
                return None
            raw=f.read(262145)
        if len(raw)>262144:
            return None
        state=json.loads(raw)
        return state if state['uid']==os.getuid() else None
    except (OSError,KeyError,ValueError):
        return None

def unchanged_actor(actor):
    if not isinstance(actor,list) or len(actor)!=2 or type(actor[0]) is not int:
        return False
    try:
        tick=Path(f'/proc/{actor[0]}/stat').read_text().rsplit(') ',1)[1].split()[19]
        return tick==actor[1]
    except PermissionError:
        # Coverage denied does not prove that the operation stopped.
        return True
    except (FileNotFoundError,IndexError):
        return False

DBusGMainLoop(set_as_default=True)

class Session(dbus.service.Object):
    def __init__(self,bus):
        super().__init__(bus,OBJECT)
        self.monitor=Gio.File.new_for_path(str(PUBLIC)).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES,None)
        self.monitor.connect('changed',self.changed)
        self.shown=''
        self.extra=None
        self.checking=False
        self.preparing=False
        self.nativeCaseCache={}
        self.diagnosticHistory=HistoryStore(BOOT)
        self.nativeCaseBusy=False

    @dbus.service.signal(NAME,signature='s')
    def NativeChanged(self,snapshot):
        pass

    @dbus.service.signal(NAME,signature='s')
    def NativeFocus(self,key):
        pass

    @dbus.service.method(NAME,out_signature='s')
    def NativeSnapshot(self):
        return json.dumps(read_native(PUBLIC,os.getuid(),BOOT) or {})

    @dbus.service.method(NAME,out_signature='s')
    def NativeHistory(self):
        try:
            fd=private_dir(PUBLIC)
            try:
                rows=[dict(sessionId=r['id'],**{k:r[k] for k in ('phase','count','time','userdb','nsresource') if k in r}) for r in receipts(fd,os.getuid())]
            finally: os.close(fd)
        except OSError:rows=[]
        by_id={r['sessionId']:r for r in rows}
        for c in CaseStore().recent(os.getuid(),BOOT):
            if c['stage'] not in ('exited','settled','not_started'):continue
            e=self.latest_case_value(c)
            verified=e.get('transaction')=='verified' and e.get('exitCode')==0 and e.get('versions',{}).get('state')=='verified'
            n=e.get('versions',{}).get('confirmed')
            phase='done' if verified and type(n) is int and 0<n<=99999 else {'failed':'error','cancelled':'cancel','empty':'empty'}.get(e.get('transaction'),'unknown')
            r=by_id.get(c['sessionId'],{})
            # Preserve the operation even when receipt storage is absent.
            by_id[c['sessionId']]={**r,'sessionId':c['sessionId'],'phase':phase,'count':n if phase=='done' else 0,
                'time':r.get('time',c.get('times',{}).get('settled',c['created'])),'startedAt':c['created'],
                'finishedAt':c.get('times',{}).get('settled',r.get('time')),'receipt':e.get('receipt','unknown'),'notStarted':e.get('notStarted') is True and e.get('transaction')=='failed' and e.get('exitCode') is None and e.get('operations')==0 and e.get('versions',{}).get('state')=='not_applicable',
                **{k:v for k,v in e.get('services',{}).items() if v in ('recovered','pending','failed','unverified')}}
        # A standalone recovery may be newer than the terse transaction receipt.
        # Display a prior-boot recovery only as historical, linked to the exact
        # retained root case. Never promote it to a live plan or current health.
        try:
            import service_procedure as svc
            p=svc.PROFILE_MAP['userdb']
            for record in svc.Store(PUBLIC).rows(p):
                if (record['uid']!=os.getuid() or record['boot']==BOOT or record['status']!='recovered'
                        or not svc.verification_passed(record['observations'])):continue
                key=record['update_id'];row=by_id.get(key)
                if row is None:continue
                c=CaseStore().read(os.getuid(),record['boot'],key)
                link=(c or {}).get('recoveryLinks',{}).get('userdb',{})
                if (c and c['stage']=='settled' and c.get('exitCode')==0 and record.get('trace')
                        and link=={'episode':record['episode'],'revision':record['revision']}):
                    row['userdb']='recovered';row['historicalUserdbRecovery']=True
        except (OSError,ValueError,TypeError,KeyError,AttributeError):pass
        return json.dumps(sorted(by_id.values(),key=lambda r:r['time'],reverse=True)[:12])

    def native_case(self,key=None):
        if key is not None and not re.fullmatch(r'[a-f0-9]{32}',str(key)):return None
        return CaseStore().read(os.getuid(),BOOT,str(key) if key is not None else None)

    def latest_case_value(self,c):
        if not c:return {}
        ident=c['sessionId']
        root_result=c.get('result')
        cached=self.nativeCaseCache.get(ident)
        # A later valid root result always wins over an older user-side read.
        if (isinstance(root_result,dict) and root_result.get('sessionId')==ident and
            root_result.get('kind')=='native-recheck-v1'
            and (not cached or cached.get('checkedAt',0)<root_result.get('checkedAt',0))):
            value=dict(root_result)
        elif cached:value=dict(cached)
        else:
            why='running' if c['stage'] in ('starting','running') else c.get('reason') or 'unknown'
            value=case_result(c,transaction='running' if why=='running' else 'unknown',reason=why)
        # Keep trusted receipt separate from the transaction and inventory verdict.
        value=localize_case_presentation(c,compose_receipt(c,value))
        original=(root_result or {}).get('diagnosticAnchors') if isinstance(root_result,dict) else []
        history=merge_history(ident,self.diagnosticHistory.read(ident),original)
        history=merge_history(ident,history,(cached or {}).get('diagnosticHistory'))
        return with_history(value,merge_history(ident,history,value.get('diagnosticAnchors')))

    def historical_userdb_case(self,key):
        # Closed recovered userdb evidence from a prior boot, read only.
        # Current-boot selection and every Actions authorization remain unchanged.
        if not re.fullmatch(r'[a-f0-9]{32}',str(key)):return {}
        try:
            import service_procedure as svc
            from aurvios_messages import ui_language
            profile=svc.PROFILE_MAP['userdb']
            for r in svc.Store(PUBLIC).rows(profile):
                if (r['uid']!=os.getuid() or r['boot']==BOOT or r['status']!='recovered'
                        or r['update_id']!=key or not svc.verification_passed(r['observations'])):continue
                c=CaseStore().read(os.getuid(),r['boot'],key)
                original=(c or {}).get('result') or {}
                link=(c or {}).get('recoveryLinks',{}).get('userdb',{})
                if not (c and c['stage']=='settled' and c.get('exitCode')==0 and r.get('trace')
                        and link=={'episode':r['episode'],'revision':r['revision']}
                        and original.get('transaction')=='verified'
                        and original.get('versions',{}).get('state')=='verified'):continue
                v=dict(original);v['services']={**original['services'],'userdb':'recovered'}
                v=localize_case_presentation(c,compose_receipt(c,v))
                es=ui_language()=='es'
                v['next']=('Recuperación comprobada en un arranque anterior. Este expediente no verifica el estado actual.'
                           if es else 'Recovery verified in an earlier boot. This record does not verify the current state.')
                parts=v['summary'].split('\n')
                if len(parts)>=3:parts[2]=v['next'];v['summary']='\n'.join(parts)
                v['summary']+=('\nDos consultas funcionales comprobadas y sin errores nuevos en ese arranque.'
                               if es else '\nTwo functional queries were verified with no new errors during that boot.')
                v['historicalRecovery']=True
                v['diagnosticAnchors']=[];v['diagnosticHistory']=[]
                return v
        except (OSError,ValueError,TypeError,KeyError,AttributeError):pass
        return {}

    @dbus.service.method(NAME,out_signature='s')
    def NativeLatestCase(self):
        return json.dumps(self.latest_case_value(self.native_case()),ensure_ascii=False)

    @dbus.service.method(NAME,in_signature='s',out_signature='s')
    def NativeCase(self,key):
        live=self.native_case(key)
        return json.dumps(self.latest_case_value(live) if live else self.historical_userdb_case(key),ensure_ascii=False)

    @dbus.service.method(NAME,in_signature='s',out_signature='s',async_callbacks=('reply_handler','error_handler'))
    def NativeRecheck(self,key,reply_handler,error_handler):
        # No root call, no installation. One bounded child at a time.
        c=self.native_case(key)
        if not c:
            reply_handler(json.dumps(self.historical_userdb_case(key),ensure_ascii=False));return
        if self.nativeCaseBusy:
            # Do not spawn a second read or erase the previous evidence.
            fallback=self.latest_case_value(c)
            from aurvios_messages import ui_language
            fallback['next']=('Hay una comprobación en curso. Espera su resultado.' if ui_language()=='es'
                              else 'A check is already in progress. Wait for its result.')
            reply_handler(json.dumps(fallback,ensure_ascii=False));return
        self.nativeCaseBusy=True
        ident=c['sessionId']
        def complete(value):
            self.nativeCaseBusy=False
            if self.native_case(ident) and value.get('sessionId')==ident:
                previous=self.nativeCaseCache.pop(ident,{})
                root_value=c.get('result') or {}
                prior=merge_history(ident,root_value.get('diagnosticAnchors'),previous.get('diagnosticHistory'))
                history=self.diagnosticHistory.remember(ident,merge_history(ident,prior,value.get('diagnosticAnchors')))
                value=with_history(value,history)
                self.nativeCaseCache[ident]=value
                while len(self.nativeCaseCache)>4:del self.nativeCaseCache[next(iter(self.nativeCaseCache))]
                reply_handler(json.dumps(value,ensure_ascii=False))
                # The bounded read refreshed this exact case; refresh Activity.
                self.NativeHistoryChanged()
            else:reply_handler('{}')
            return False
        def read_again():
            try:
                q=subprocess.run(('/usr/bin/python','-E','-s','/usr/lib/capsule/update/native_case.py',ident),
                    stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=12,check=False)
                if q.returncode or len(q.stdout)>32768:raise ValueError('invalid read')
                v=json.loads(q.stdout)
                if not isinstance(v,dict) or v.get('kind')!='native-recheck-v1' or v.get('sessionId')!=ident:raise ValueError('wrong case')
            except subprocess.TimeoutExpired:
                v=case_result(c,reason='timeout',version_state='timeout')
            except (OSError,ValueError,TypeError):
                v=case_result(c,reason='unavailable',version_state='unavailable')
            GLib.idle_add(complete,v)
        threading.Thread(target=read_again,daemon=True).start()

    @dbus.service.method(NAME,in_signature='s',out_signature='s')
    def NativeSaveSummary(self,key):
        c=self.native_case(key)
        if not c:return '{}'
        value=self.latest_case_value(c)
        summary=value.get('summary')
        if not isinstance(summary,str) or not summary or len(summary)>16000:
            return json.dumps(dict(sessionId=str(key),error='Resumen no disponible'))
        try:
            try:
                q=subprocess.run(('/usr/bin/xdg-user-dir','DOWNLOAD'),stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,timeout=2,check=True)
                destination=Path(q.stdout.decode().strip())
                if not destination.is_absolute() or not destination.is_dir():destination=Path.home()
            except (OSError,ValueError,subprocess.SubprocessError):destination=Path.home()
            fd,name=tempfile.mkstemp(prefix='Aurvi-Mind-'+str(key)[:8]+'-',suffix='.txt',dir=destination)
            with os.fdopen(fd,'w',encoding='utf-8') as f:
                f.write(summary+'\n');f.flush();os.fsync(f.fileno())
            return json.dumps(dict(sessionId=str(key),path=name),ensure_ascii=False)
        except (OSError,ValueError):
            return json.dumps(dict(sessionId=str(key),error='No pude guardar el resumen local'),ensure_ascii=False)

    @dbus.service.method(NAME,in_signature='s',out_signature='b')
    def RequestNativeFocus(self,key):
        # Convenience routing only; this signal cannot approve, start or answer.
        value=read_native(PUBLIC,os.getuid(),BOOT)
        if not value or value['state'] not in ('starting','running','waiting') or key!=value['sessionId']:
            return False
        self.NativeFocus(key)
        return True

    @dbus.service.signal(NAME,signature="")
    def NativeHistoryChanged(self):
        pass

    def changed(self,monitor,first,second,event):
        if f"native-{os.getuid()}.json" in [item.get_basename() for item in (first,second) if item]:
            self.NativeHistoryChanged()
        if 'state.json' in [item.get_basename() for item in (first,second) if item]:
            self.Tape(self.Snapshot())
        if NATIVE_LEAF in [item.get_basename() for item in (first,second) if item]:
            self.NativeChanged(self.NativeSnapshot())

    def rows(self):
        state=read_state()
        if not state or not state['tape']:
            return []
        rows=state['tape']
        last=rows[-1]
        phase=last['kind']
        if phase=='plan':
            eligible=state['boot_id']==BOOT and time.clock_gettime_ns(time.CLOCK_BOOTTIME)<state['deadline']
            if not eligible or self.shown!=state['op']:
                return []
        elif phase not in ('result','transfer_state') and (state['boot_id']!=BOOT or not unchanged_actor(state.get('actor'))):
            def row(kind,**kw):
                rows.append(dict(batch=state['op'],seq=len(rows)+1,kind=kind,**kw))
            if phase!='verify':
                row('verify',label='No hay una comprobación completa del lote anterior')
            row('result',status='uncertain',total=rows[0]['packages'],confirmed=0,checks=0,
                missing='La ejecución terminó o perdió continuidad antes de guardar un resultado verificable.',
                next_step='Vuelve a comprobar el inventario antes de decidir.')
        if self.extra and self.extra['batch']==state['op'] and self.extra['seq']==rows[-1]['seq']+1:
            rows=rows+[self.extra]
        return rows

    @dbus.service.signal(NAME,signature='s')
    def Tape(self,tape):
        pass

    @dbus.service.signal(NAME,signature='s')
    def OpenBatch(self,batch):
        pass

    @dbus.service.method(NAME,out_signature='s')
    def Snapshot(self):
        return json.dumps(self.rows(),ensure_ascii=False)

    @dbus.service.signal(NAME,signature='s')
    def PreparationStatus(self,status):
        pass

    def show_plan(self,key):
        state=read_state()
        if not state or state['key']!=key or state['boot_id']!=BOOT:
            return False
        if state['tape'][-1]['kind']!='plan' or time.clock_gettime_ns(time.CLOCK_BOOTTIME)>=state['deadline']:
            return False
        self.shown=state['op']
        print('REVIEW_MATCH',key,state['op'],flush=True)
        self.Tape(self.Snapshot())
        return True

    @dbus.service.method(NAME,in_signature='s',out_signature='b')
    def QueryPlan(self,key):
        if self.preparing:
            return True
        if self.show_plan(key):
            self.PreparationStatus('ready')
            return True
        self.preparing=True
        self.PreparationStatus('preparing')

        def finished(status):
            self.preparing=False
            if status=='ready' and not self.show_plan(key):
                status='changed'
            self.PreparationStatus(status)

        try:
            proxy=dbus.SystemBus().get_object(PREPARATION,'/'+PREPARATION.replace('.','/'),
                                               introspect=False)
            proxy.get_dbus_method('Prepare',PREPARATION)(
                    key,reply_handler=finished,error_handler=lambda _: finished('unavailable'),timeout=155)
        except dbus.DBusException:
            finished('unavailable')
        return True

    @dbus.service.method(NAME,in_signature='s',out_signature='b')
    def RequestOpen(self,batch):
        rows=self.rows()
        if not rows or rows[0]['batch']!=batch:
            return False
        print('ISLAND_REOPEN',batch,rows[-1]['seq'],rows[-1]['kind'],flush=True)
        self.OpenBatch(batch)
        return True

    @dbus.service.method(NAME,in_signature='ss',out_signature='b')
    def Authorize(self,batch,proof):
        """Compatibility readback. No authorization or command runs on this method."""
        rows=self.rows()
        if not rows or (rows[0]['batch'],rows[0]['manifest'])!=(batch,proof):
            return False
        self.Tape(self.Snapshot())
        return True

    @dbus.service.method(NAME,in_signature='sss',out_signature='b')
    def Control(self,batch,proof,action):
        rows=self.rows()
        if not rows or (rows[0]['batch'],rows[0]['manifest'])!=(batch,proof):
            return False
        if rows[-1]['kind']!='transfer_state' or action not in ('cancel','resume'):
            return False
        try:
            proxy=dbus.SystemBus().get_object(PREPARATION,'/'+PREPARATION.replace('.','/'),introspect=False)
            def finished(success):
                if not success:
                    self.PreparationStatus('control_failed')
            proxy.get_dbus_method('Control',PREPARATION)(
                batch,proof,action,reply_handler=finished,error_handler=lambda _: finished(False),timeout=8)
            return True
        except dbus.DBusException:
            return False

    @dbus.service.method(NAME,in_signature='ss',out_signature='b')
    def Reverify(self,batch,proof):
        rows=self.rows()
        if self.checking or not rows or (rows[0]['batch'],rows[0]['manifest'])!=(batch,proof):
            return False
        last=rows[-1]
        if last['kind'] not in ('result','reverified'):
            return False
        expected={r['name']:r['after'] for r in rows[0]['plan']}
        self.checking=True

        def readback():
            try:
                if Path('/var/lib/pacman/db.lck').exists():
                    raise ValueError('inventario ocupado')
                text=subprocess.check_output(['/usr/bin/pacman','-Q'],text=True,timeout=5)
                if Path('/var/lib/pacman/db.lck').exists():
                    raise ValueError('inventario cambiante')
                versions=dict(line.split() for line in text.splitlines())
                confirmed=sum(versions.get(name)==v for name,v in expected.items())
            except (OSError,ValueError,subprocess.SubprocessError):
                confirmed=None
            GLib.idle_add(finished,confirmed)

        def finished(confirmed):
            self.checking=False
            if not self.rows() or self.rows()[-1]!=last:
                return False
            # Reverification is a session projection. The durable receipt never changes.
            seq=last['seq'] if last['kind']=='reverified' else last['seq']+1
            self.extra=dict(last,kind='reverified',seq=seq,confirmed=confirmed or 0,checks=last.get('checks',1)+1)
            self.extra['status']='uncertain' if confirmed is None else 'partial'
            self.extra['missing']=('No se pudo cotejar el inventario.' if confirmed is None
                                  else 'El efecto de las tareas del sistema sigue sin comprobarse.')
            self.extra['assertions']=[
                dict(label='Versiones instaladas',state='Sin lectura' if confirmed is None else f'{confirmed}/{len(expected)} cotejadas'),
                dict(label='Tareas del sistema',state='Efecto no comprobado')]
            print('READBACK_ONLY',batch,seq,confirmed,flush=True)
            self.Tape(self.Snapshot())
            return False
        threading.Thread(target=readback,daemon=True).start()
        return True

if __name__=='__main__':
    bus=dbus.SessionBus()
    name=dbus.service.BusName(NAME,bus=bus,do_not_queue=True)
    session=Session(bus)
    print('SESSION_READY',BOOT,flush=True)
    GLib.MainLoop().run()
