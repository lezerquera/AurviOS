"""Optional top-level Actions observer; Core alone owns Living State.

No retries or polling. A durable sequence is reserved before each publication;
flock serializes publishers across processes without holding a lock over Actions.
"""
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile

PRODUCER = 'capsule.actions.v1'
BASE = Path(os.environ.get('XDG_STATE_HOME', str(Path.home()/'.local/state'))) / 'capsule'
CORE = '/usr/bin/capsule-core'


def _transport(event):
    subprocess.run([CORE, '--living-event', json.dumps(event)],
                   capture_output=True, timeout=2, check=True)


def _publish(name, action, episode=None, summary=None):
    BASE.mkdir(parents=True, exist_ok=True)
    with (BASE/'actions-producer.lock').open('a') as lock:
        # Contention cannot stall execution of the actual Action.
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        path = BASE/'actions-producer.json'
        state = json.loads(path.read_text()) if path.exists() else {'sequence': 0}
        sequence = state['sequence']
        if type(sequence) is not int or sequence < 0:
            raise ValueError('Invalid Actions producer sequence')
        sequence += 1
        fd, tmp = tempfile.mkstemp(prefix='.actions-producer-', dir=BASE)
        try:
            with os.fdopen(fd, 'w') as out:
                json.dump({'sequence': sequence}, out)
                out.flush()
                os.fsync(out.fileno())
            os.replace(tmp, path)
            directory = os.open(BASE, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
        finally:
            if os.path.exists(tmp): os.unlink(tmp)
        episode = episode or 'actions:' + str(sequence)
        event = dict(event=name, event_id='actions-event:' + str(sequence),
                     producer=PRODUCER, sequence=sequence, episode_id=episode,
                     action=action, source='actions')
        if summary is not None:
            event["summary"] = summary
        if name == 'ACTION_FAILED':
            event['error'] = 'La acción local no se completó correctamente.'
        try:
            _transport(event)
        except Exception:
            pass  # Living must never change the Action outcome.
        return episode


def start(action):
    return _publish('ACTION_START', action)


def finish(action, episode, success, summary=None):
    if episode is not None:
        _publish('ACTION_SUCCESS' if success else 'ACTION_FAILED', action, episode, summary)
