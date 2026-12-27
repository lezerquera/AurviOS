"""Independent Activity checkpoint. Only Core's IPC owner calls this store."""
import copy
import json
import os
from pathlib import Path
import tempfile
import uuid
from activity_registry import Registry, ActivityError, MAX_BYTES, encode


class Checkpoint:
    """Called exclusively by Core's serialized IPC owner, never by clients.

    Corrupt checkpoints fail closed and remain intact for diagnosis. Persistence
    errors never replace the in-memory committed registry with tentative state.
    """
    def __init__(self, path, boot_identity, wall, monotonic):
        self.path = Path(path)
        self.boot_identity = boot_identity
        self.wall, self.monotonic = wall, monotonic
        self.registry = None

    def _save(self, registry):
        data = encode(registry.data)
        self.path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        fd, name = tempfile.mkstemp(prefix='.activity-', dir=self.path.parent)
        try:
            with os.fdopen(fd,'wb') as stream:
                stream.write(data)
                stream.flush()
                os.fsync(stream.fileno())
            os.replace(name,self.path)
            directory = os.open(self.path.parent,os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
        finally:
            if os.path.exists(name):
                os.unlink(name)

    def current(self):
        if self.registry is None:
            try:
                with self.path.open('rb') as stream:
                    data = stream.read(MAX_BYTES + 1)
                if len(data) > MAX_BYTES:
                    raise ActivityError('checkpoint_too_large')
                raw = json.loads(data)
                candidate = Registry.restore(raw,self.boot_identity,self.wall(),self.monotonic())
                # Re-establish durability after restart or an ambiguous prior
                # I/O error (replace may have succeeded before directory fsync).
                self._save(candidate)
            except FileNotFoundError:
                candidate = Registry(self.boot_identity, uuid.uuid4().hex)
                self._save(candidate)
            self.registry = candidate
        candidate = copy.deepcopy(self.registry)
        candidate.expire(self.wall(),self.monotonic())
        if candidate.data != self.registry.data:
            self._save(candidate)
            self.registry = candidate
        return copy.deepcopy(self.registry.data)

    def command(self, message):
        self.current()
        candidate = copy.deepcopy(self.registry)
        result = candidate.apply(message,self.wall(),self.monotonic())
        if result != 'idempotent':
            self._save(candidate)
            self.registry = candidate
        return dict(accepted=True,persisted=True,result=result,
                    revision=self.registry.data['revision'],checkpoint_id=self.registry.data['checkpoint_id'])
