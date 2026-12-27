"""Satellite Activity v1. Pure contract and registry; persistence lives in activity_store.

No presentation, Living, AI, Actions or producer execution. Sequence is per
activity; identifiers must be unique per execution and must never be reused.
"""
from __future__ import annotations
import copy
import json
import math
import re
import uuid

VERSION = 1
LEASE_SECONDS = 30
MAX_ACTIVE = 16
MAX_CLOSED = 64
MAX_BYTES = 256 * 1024
STATES = frozenset(('observing', 'consulting', 'working', 'executing', 'waiting',
                    'resolving', 'completed', 'failed', 'cancelled'))
OPERATIONS = frozenset(('start', 'update', 'finish', 'fail', 'cancel', 'renew'))
FIELDS = frozenset(('version', 'operation', 'activity_id', 'source',
                    'producer_instance', 'sequence', 'state', 'text'))


class ActivityError(ValueError):
    pass


def validate(message):
    if not isinstance(message, dict) or set(message) != FIELDS:
        raise ActivityError('invalid_fields')
    if type(message['version']) is not int or message['version'] != VERSION:
        raise ActivityError('invalid_version')
    if (not isinstance(message['operation'], str) or not isinstance(message['state'], str) or
        message['operation'] not in OPERATIONS or message['state'] not in STATES):
        raise ActivityError('invalid_operation_or_state')
    for key, limit in (('activity_id', 128), ('source', 64), ('producer_instance', 96)):
        value = message[key]
        if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_.:-]{1,%d}' % limit, value):
            raise ActivityError('invalid_' + key)
    if type(message['sequence']) is not int or not 0 <= message['sequence'] < 2**63:
        raise ActivityError('invalid_sequence')
    text = message['text']
    if not isinstance(text, str) or len(text) > 160 or any(ord(c) < 32 or ord(c) == 127 for c in text):
        raise ActivityError('invalid_text')
    if '<' in text or '>' in text:
        raise ActivityError('html_not_allowed')
    try:
        text.encode('utf-8')
    except UnicodeError:
        raise ActivityError('invalid_unicode') from None
    operation, state = message['operation'], message['state']
    if ((operation == 'finish' and state != 'completed') or
        (operation == 'fail' and state != 'failed') or
        (operation == 'cancel' and state != 'cancelled') or
        (operation not in ('finish', 'fail', 'cancel') and state in ('completed', 'failed', 'cancelled'))):
        raise ActivityError('invalid_terminal_state')
    return copy.deepcopy(message)


def encode(value):
    data = json.dumps(value, ensure_ascii=False, separators=(',', ':'), allow_nan=False).encode('utf-8')
    if len(data) > MAX_BYTES:
        raise ActivityError('checkpoint_too_large')
    return data


class Registry:
    def __init__(self, boot_identity, checkpoint_identity):
        self.data = dict(version=VERSION, boot_id=boot_identity,
                         checkpoint_id=checkpoint_identity, revision=0, active={}, closed=[])

    @classmethod
    def restore(cls, raw, boot_identity, wall, monotonic):
        try:
            encode(raw)
            if set(raw) != {'version','boot_id','checkpoint_id','revision','active','closed'}:
                raise ValueError()
            if type(raw['version']) is not int or raw['version'] != VERSION or type(raw['revision']) is not int or raw['revision'] < 0:
                raise ValueError()
            if not isinstance(raw['boot_id'],str) or not raw['boot_id'] or not re.fullmatch('[a-f0-9]{32}',raw['checkpoint_id']):
                raise ValueError()
            if not isinstance(raw['active'],dict) or not isinstance(raw['closed'],list):
                raise ValueError()
            if len(raw['active']) > MAX_ACTIVE or len(raw['closed']) > MAX_CLOSED:
                raise ValueError()
            ids = set()
            for record, terminal in [(r,False) for r in raw['active'].values()] + [(r,True) for r in raw['closed']]:
                cmd = validate(record['last_command'])
                if set(record) != set(FIELDS) | {'last_command','started_at','updated_at','lease_expires','revision','terminal','close_reason'}:
                    raise ValueError()
                if any(record[k] != cmd[k] for k in FIELDS) or record['activity_id'] in ids:
                    raise ValueError()
                ids.add(record['activity_id'])
                if record['terminal'] is not terminal or type(record['revision']) is not int or not 0 < record['revision'] <= raw['revision']:
                    raise ValueError()
                if any(type(record[k]) not in (int,float) or not math.isfinite(record[k]) or record[k] < 0 for k in ('started_at','updated_at','lease_expires')):
                    raise ValueError()
                if record['close_reason'] not in (('completed','failed','cancelled','expired','reboot') if terminal else (None,)):
                    raise ValueError()
                if not terminal and record['state'] in ('completed','failed','cancelled'):
                    raise ValueError()
            if any(k != v['activity_id'] for k,v in raw['active'].items()):
                raise ValueError()
            obj = cls(boot_identity, raw['checkpoint_id'])
            obj.data = copy.deepcopy(raw)
            if raw['boot_id'] != boot_identity:
                for key in list(obj.data['active']):
                    obj._close(key, 'reboot', wall)
                obj.data['boot_id'] = boot_identity
                obj.data['checkpoint_id'] = uuid.uuid5(uuid.NAMESPACE_OID, raw['checkpoint_id'] + ':' + boot_identity).hex
            obj.expire(wall, monotonic)
            return obj
        except (KeyError, TypeError, ValueError, OverflowError):
            raise ActivityError('invalid_checkpoint') from None

    def _close(self, key, reason, wall):
        record = self.data['active'].pop(key)
        self.data['revision'] += 1
        record.update(terminal=True, close_reason=reason, updated_at=wall, revision=self.data['revision'])
        self.data['closed'].append(record)
        self.data['closed'] = self.data['closed'][-MAX_CLOSED:]

    def expire(self, wall, monotonic):
        for key, record in list(self.data['active'].items()):
            if monotonic >= record['lease_expires']:
                self._close(key, 'expired', wall)

    def apply(self, message, wall, monotonic):
        cmd = validate(message)
        self.expire(wall, monotonic)
        key = cmd['activity_id']
        old = self.data['active'].get(key) or next((r for r in self.data['closed'] if r['activity_id'] == key), None)
        if old:
            if (cmd['producer_instance'],cmd['source']) != (old['producer_instance'],old['source']):
                raise ActivityError('ownership_mismatch')
            if cmd == old['last_command'] and (not old['terminal'] or old['close_reason'] in ('completed','failed','cancelled')):
                return 'idempotent'
            if old['terminal']:
                raise ActivityError('activity_closed')
            if cmd['sequence'] <= old['sequence']:
                raise ActivityError('stale_or_conflicting_sequence')
            if cmd['operation'] == 'start':
                raise ActivityError('already_started')
            if cmd['operation'] == 'renew' and (cmd['state'],cmd['text']) != (old['state'],old['text']):
                raise ActivityError('renew_must_preserve_content')
        elif cmd['operation'] != 'start':
            raise ActivityError('unknown_activity')
        elif len(self.data['active']) >= MAX_ACTIVE:
            raise ActivityError('active_limit')
        self.data['revision'] += 1
        record = dict(cmd, last_command=cmd.copy(), started_at=old['started_at'] if old else wall,
                      updated_at=wall, lease_expires=monotonic + LEASE_SECONDS,
                      revision=self.data['revision'], terminal=False, close_reason=None)
        self.data['active'][key] = record
        if cmd['operation'] in ('finish','fail','cancel'):
            self._close(key, cmd['state'], wall)
        encode(self.data)
        return 'accepted'
