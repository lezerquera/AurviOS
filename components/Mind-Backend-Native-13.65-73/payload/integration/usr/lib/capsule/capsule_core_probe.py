"""Core IPC and health supervision. The client does not start Core."""
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import uuid

UNIT = 'capsule-core.service'


def process_identity(pid, proc=Path('/proc')):
    root = proc / str(pid)
    stat = (root / 'stat').read_text()
    fields = stat[stat.rfind(')') + 2:].split()
    cgroups = [line.split(':', 2) for line in (root / 'cgroup').read_text().splitlines()]
    unified = next((path for hierarchy, controllers, path in cgroups
                    if hierarchy == '0' and controllers == ''), None)
    return {'pid': int(pid), 'start_ticks': int(fields[19]),
            'cgroup': unified, 'uid': root.stat().st_uid,
            'argv': [x.decode(errors='replace') for x in (root / 'cmdline').read_bytes().split(b'\0') if x]}


def service_context():
    identity = process_identity(os.getpid())
    return bool(os.environ.get('INVOCATION_ID') and identity['cgroup'] and
                identity['cgroup'].split('/')[-1] == UNIT)


def health_probe(socket_path, timeout=0.5, *, kind="health", payload=None):
    token = uuid.uuid4().hex
    sent = False
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as client:
            client.settimeout(timeout)
            client.setsockopt(socket.SOL_SOCKET, socket.SO_PASSCRED, 1)
            client.bind('\0capsule-core-health-' + token)
            client.connect(str(socket_path))
            client.send(json.dumps({**(payload or {}), 'kind': kind, 'request_id': token}).encode())
            sent = True
            data, ancillary, flags, _ = client.recvmsg(8192, socket.CMSG_SPACE(struct.calcsize('3i')))
            if flags & (socket.MSG_TRUNC | socket.MSG_CTRUNC):
                raise ValueError('truncated response')
            peer = next((struct.unpack('3i', value[:12]) for level, kind, value in ancillary
                         if level == socket.SOL_SOCKET and kind == socket.SCM_CREDENTIALS), None)
            result = json.loads(data)
            if (not isinstance(result, dict) or result.get('request_id') != token or
                    result.get('protocol') != 2 or peer is None or peer[1] != os.getuid() or
                    result.get('pid') != peer[0]):
                raise ValueError('invalid response identity')
            result.update(peer_pid=peer[0], sent=True, transport='core_response')
            return result
    except (OSError, ValueError, TypeError) as exc:
        return {'ready': False, 'error': type(exc).__name__, 'sent': sent,
                'transport': 'submitted_unconfirmed' if sent else 'not_sent'}


def service_properties():
    result = subprocess.run(['systemctl', '--user', 'show', UNIT,
                             '-p', 'ActiveState', '-p', 'SubState', '-p', 'MainPID',
                             '-p', 'ControlGroup', '-p', 'InvocationID'],
                            capture_output=True, text=True, timeout=2, check=True)
    return dict(line.split('=', 1) for line in result.stdout.splitlines() if '=' in line)


def daemon_inventory(core_bin):
    found = []
    for root in Path('/proc').iterdir():
        if not root.name.isdigit():
            continue
        try:
            if root.stat().st_uid != os.getuid():
                continue
            item = process_identity(int(root.name))
            argv = item['argv']
            # Recognize the script as an argument, never a substring in a shell
            # command. Include duplicate paths named capsule-core as conflicts.
            script = next((i for i, arg in enumerate(argv[:-1])
                           if (arg == str(core_bin) or Path(arg).name == 'capsule-core')
                           and argv[i + 1:] == ['--daemon']), None)
            if script is not None:
                found.append(item)
        except (FileNotFoundError, ProcessLookupError):
            continue
        # Permission/parse failures must not silently certify exclusivity.
    return sorted(found, key=lambda item: item['pid'])


def validate_living(path):
    from living_state import LivingStateEngine
    raw = json.loads(Path(path).read_text())
    if not isinstance(raw, dict) or raw.get('version') != 1 or not isinstance(raw.get('boot_id'), str):
        raise ValueError('invalid checkpoint envelope')
    LivingStateEngine.from_dict(raw['engine'])
    return True


def diagnose_core(core_bin, runtime, living_file):
    evidence = {'bin': str(core_bin), 'responding': False, 'supervised': False}
    try:
        props = service_properties()
        evidence['service'] = props
        pid = int(props.get('MainPID', '0'))
        inventory = daemon_inventory(core_bin)
        evidence['daemon_pids'] = [item['pid'] for item in inventory]
        if props.get('ActiveState') != 'active' or props.get('SubState') != 'running' or pid <= 0:
            raise ValueError('service_not_running')
        before = process_identity(pid)
        expected_group = props.get('ControlGroup')
        if (not expected_group or before['cgroup'] != expected_group or
                expected_group.split('/')[-1] != UNIT or before['uid'] != os.getuid() or
                [item['pid'] for item in inventory] != [pid]):
            raise ValueError('owner_or_cgroup_mismatch')
        # Require the expected executable script, not merely its basename.
        argv = before['argv']
        if not any(arg == str(core_bin) and argv[i + 1:] == ['--daemon'] for i, arg in enumerate(argv)):
            raise ValueError('mainpid_command_mismatch')
        probe = health_probe(Path(runtime) / 'control.sock')
        evidence['health'] = probe
        # Identity, readiness and capability mode are independent observations.
        # Activity Transport is opt-in; both documented modes are valid here.
        if (probe.get('peer_pid') != pid or
                probe.get('start_ticks') != before['start_ticks'] or
                probe.get('boot_id') != Path('/proc/sys/kernel/random/boot_id').read_text().strip()):
            raise ValueError('health_identity_mismatch')
        if probe.get('ready') is not True or probe.get('living_available') is not True:
            raise ValueError('core_not_ready')
        if probe.get('activity_transport') not in ('enabled', 'disabled'):
            raise ValueError('invalid_activity_transport_state')
        validate_living(living_file)
        after = process_identity(pid)
        if after != before or service_properties() != props or daemon_inventory(core_bin) != inventory:
            raise ValueError('instance_changed_during_probe')
        evidence.update(responding=True, supervised=True, checkpoint_valid=True,
                        identity_verified=True,
                        availability={'ready': True, 'living_available': True},
                        activity_transport=probe['activity_transport'],
                        verification_scope='identity_supervision_readiness_checkpoint',
                        functional_health='not_checked')
        return {'group': 'Core Platform', 'name': 'capsule-core', 'status': 'PASS',
                'criticality': 'CORE', 'evidence': evidence}
    except Exception as exc:
        evidence['error'] = str(exc) if isinstance(exc, ValueError) else type(exc).__name__
        return {'group': 'Core Platform', 'name': 'capsule-core', 'status': 'FAIL',
                'criticality': 'CORE', 'evidence': evidence}
