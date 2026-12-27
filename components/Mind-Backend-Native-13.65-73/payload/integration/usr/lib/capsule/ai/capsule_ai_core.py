"""Best-effort existing Core kind=ai transport. No daemon, retries or auth.
Equivalent wire payload to capsule-core --ai; send is not a commit receipt.
"""
import json,os,socket
from pathlib import Path
STATES={'thinking','working','retrying','executing','streaming','consulting','observing','waiting','waiting_approval','completed','failed','incomplete','cancelled','idle'}
def publish_status(request_id,state,detail,*,success_eligible=False,socket_path=None):
    if not isinstance(request_id,str) or not request_id or len(request_id)>200 or state not in STATES:return False
    state='incomplete' if state=='cancelled' or (state=='completed' and not success_eligible) else state
    message={'kind':'ai','state':state,'detail':str(detail or '')[:500],'task':request_id}
    path=socket_path if socket_path is not None else Path(os.environ.get('XDG_RUNTIME_DIR',f'/run/user/{os.getuid()}'))/'capsule-core/control.sock'
    try:
        with socket.socket(socket.AF_UNIX,socket.SOCK_DGRAM) as client:
            client.settimeout(0.3);client.sendto(json.dumps(message,ensure_ascii=False,separators=(',',':')).encode(),str(path))
        return True
    except (OSError,ValueError,TypeError):return False
