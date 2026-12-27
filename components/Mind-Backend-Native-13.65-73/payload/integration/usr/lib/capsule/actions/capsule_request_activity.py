"""Optional observer of one Agent.chat execution. No decisions or user content."""
import functools
import os
import re
from pathlib import Path
import sys
import threading
import time
import uuid
LIB = Path(__file__).resolve().parent.parent/'lib/capsule'
if str(LIB) not in sys.path:
    sys.path.insert(0,str(LIB))
from activity_client import ActivityClient

class RequestActivity:
    def __init__(self, request_id, deadline, client=None, interval=10, clock=time.monotonic):
        self.client=client or ActivityClient('capsule-ai',timeout=0.25)
        # New execution nonce even when a UI request is retried; no reused IDs.
        label=request_id if isinstance(request_id,str) and re.fullmatch(r'[A-Za-z0-9_.:-]{1,64}',request_id) else 'local'
        self.key='request.'+label+'.'+uuid.uuid4().hex
        self.deadline=deadline;self.clock=clock;self.interval=interval
        self.sequence=0;self.state='consulting';self.lock=threading.Lock()
        self.stop_event=threading.Event();self.thread=None;self.closed=False
        self.pending=None;self.started=False;self.unavailable=False
    def send(self, operation):
        # Called only under lock: renew can never follow the terminal.
        try:
            if self.pending is not None:
                reply=self.client.send(*self.pending)
                if reply.get('accepted') is not True or reply.get('persisted') is not True:
                    if reply.get('accepted') is False:self.unavailable=True
                    return
                if self.pending[0]=='start':self.started=True
                self.pending=None
            if self.unavailable:return
            self.sequence+=1
            self.pending=(operation,self.key,self.sequence,self.state,'')
            reply=self.client.send(*self.pending)
            if reply.get('accepted') is True and reply.get('persisted') is True:
                if operation=='start':self.started=True
                self.pending=None
            elif reply.get('accepted') is False:self.unavailable=True
        except Exception:
            pass # Observation never changes work outcome.
    def begin(self):
        with self.lock:self.send('start')
        self.thread=threading.Thread(target=self.loop,name='capsule-request-lease',daemon=True)
        self.thread.start()
    def tick(self):
        with self.lock:
            if self.closed or self.clock()>=self.deadline:return False
            self.send('renew')
            return not self.unavailable
    def loop(self):
        while not self.stop_event.wait(self.interval):
            if not self.tick():return
    def update(self, state):
        mapped={'thinking':'consulting','working':'working','executing':'executing',
                'streaming':'resolving','retrying':'waiting'}.get(state)
        if mapped is None:return # Only finally owns terminal publication.
        with self.lock:
            if self.closed or self.clock()>=self.deadline or self.state==mapped:return
            self.state=mapped;self.send('update')
    def end(self, outcome):
        self.stop_event.set()
        with self.lock:
            if self.closed:return
            self.closed=True
            self.state={'completed':'completed','cancelled':'cancelled'}.get(outcome,'failed')
            self.send({'completed':'finish','cancelled':'cancel'}.get(outcome,'fail'))
        if self.thread is not None:self.thread.join(timeout=1)


def observe_chat(fn):
    @functools.wraps(fn)
    def wrapped(agent,*args,**kwargs):
        if os.environ.get('CAPSULE_ACTIVITY_TRANSPORT')!='1':return fn(agent,*args,**kwargs)
        observer=None;outcome='failed'
        try:
            try:
                observer=RequestActivity(agent.request_id,agent.deadline)
                agent._request_activity=observer;observer.begin()
            except Exception:
                pass
            result=fn(agent,*args,**kwargs)
            outcome=getattr(agent,'outcome',None) or ('completed' if result[1]==0 else 'failed')
            return result
        except BaseException as exc:
            if type(exc).__name__ in ('ResponseCancelled','KeyboardInterrupt'):outcome='cancelled'
            raise
        finally:
            if observer is not None:
                try:observer.end(outcome)
                except Exception:pass
            agent._request_activity=None
    return wrapped
