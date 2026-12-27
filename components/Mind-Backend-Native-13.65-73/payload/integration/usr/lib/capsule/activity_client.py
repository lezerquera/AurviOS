"""Bounded request/reply Activity transport. Never starts Core or throws to work.

A timeout after send means outcome UNKNOWN, not rejection. Retry the identical
command (including sequence) to obtain an idempotent persisted confirmation.
No result implies presentation. Renew explicitly every ~10 s while work is live;
this client creates no background worker or resident process.
"""
import json
import os
from pathlib import Path
import socket
import uuid
from activity_registry import validate

RENEW_INTERVAL = 10


def request(command=None, *, socket_path=None, timeout=0.5):
    result = dict(sent=False,accepted=None,persisted=None)
    try:
        payload = validate(command) if command is not None else None
        path = socket_path or str(Path(os.environ.get('XDG_RUNTIME_DIR',f'/run/user/{os.getuid()}'))/'capsule-core/control.sock')
        request_id = uuid.uuid4().hex
        envelope = dict(kind='activity' if payload is not None else 'activity_read',request_id=request_id)
        if payload is not None:
            envelope['data'] = payload
        with socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM) as client:
            client.settimeout(timeout)
            # Abstract address leaves no filesystem litter; connected socket
            # accepts responses only from the selected Core socket.
            client.bind('\0capsule-activity-' + uuid.uuid4().hex)
            client.connect(path)
            client.send(json.dumps(envelope,ensure_ascii=False).encode('utf-8'))
            result['sent'] = True
            response = json.loads(client.recv(262144))
            if not isinstance(response,dict) or response.get('request_id') != request_id:
                raise ValueError('invalid_response')
            result.update(response)
    except Exception as exc:
        result['error'] = type(exc).__name__
    return result


class ActivityClient:
    def __init__(self, source, producer_instance=None, **transport):
        self.source = source
        self.producer_instance = producer_instance or uuid.uuid4().hex
        self.transport = transport

    def send(self, operation, activity_id, sequence, state, text=''):
        return request(dict(version=1,operation=operation,activity_id=activity_id,
                            source=self.source,producer_instance=self.producer_instance,
                            sequence=sequence,state=state,text=text),**self.transport)

    def start(self, activity_id, sequence, state, text=''):
        return self.send('start',activity_id,sequence,state,text)

    def update(self, activity_id, sequence, state, text=''):
        return self.send('update',activity_id,sequence,state,text)

    def renew(self, activity_id, sequence, state, text=''):
        return self.send('renew',activity_id,sequence,state,text)

    def cancel(self, activity_id, sequence, text=''):
        return self.send('cancel',activity_id,sequence,'cancelled',text)

    def finish(self, activity_id, sequence, text=''):
        return self.send('finish',activity_id,sequence,'completed',text)

    def fail(self, activity_id, sequence, text=''):
        return self.send('fail',activity_id,sequence,'failed',text)

    def read(self):
        return request(**self.transport)
