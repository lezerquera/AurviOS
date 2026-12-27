"""Read-only linkage of a technical observation to protected transaction evidence.

All input adapters live on the native side. A match is never a permission.
No subprocesses in the selector, no lookup of activating sockets.
"""
import hashlib,json,os,re
from pathlib import Path

SUBJECT=("root","boot","scope","owner","pair")
MEMBERS=("service_inv","socket_inv")
POINTER=("op","digest","episode","revision")
MAX_ROWS=32
HEX32=re.compile(r"[a-f0-9]{32}\Z")
HEX64=re.compile(r"[a-f0-9]{64}\Z")

def fingerprint(value):
    return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(",",":"),ensure_ascii=True,allow_nan=False).encode()).hexdigest()

def identity(fields,row):
    if type(row) is not dict:return None
    value=tuple(row.get(k) for k in fields)
    if any(type(v) is not str or not v or v.strip()!=v for v in value):return None
    return value

def resolve_evidence(batch):
    if type(batch) is not dict:return "INCOMPLETE"
    current=batch.get("current")
    subject=identity(SUBJECT,current);execution=identity(MEMBERS,current)
    if subject is None or execution is None:return "INCOMPLETE"
    state=current.get("state")
    if state=="active":return "REEVALUATE"
    if state!="failed" or batch.get("consistent") is not True:return "INCOMPLETE"
    cases,ops=batch.get("cases"),batch.get("operations")
    if any(type(rows) is not list or len(rows)>MAX_ROWS for rows in (cases,ops)):return "INCOMPLETE"
    matching=[]
    for row in cases:
        row_subject=identity(SUBJECT,row)
        if row_subject is None:return "INCOMPLETE"
        if row_subject!=subject:continue
        row_exec=identity(MEMBERS,row)
        if row_exec is None:return "INCOMPLETE"
        if row_exec==execution:matching.append(row)
    if len(matching)!=1:return "AMBIGUOUS" if matching else "NO_LINK"
    candidate=matching[0]
    ref=identity(POINTER,candidate)
    if ref is None:return "INCOMPLETE"
    if candidate.get("source")!="native":return "UNVERIFIED"
    if "pin" in batch and identity(POINTER,batch["pin"])!=ref:return "STALE"
    if "attempt" not in candidate:return "INCOMPLETE"
    if candidate["attempt"] is not None:return "RECONCILE"
    if candidate.get("correlated") is not True:return "UNVERIFIED"
    if any(identity(("op",),op) is None for op in ops):return "INCOMPLETE"
    origin=[op for op in ops if op["op"]==candidate["op"]]
    if len(origin)!=1:return "AMBIGUOUS" if origin else "NO_LINK"
    op=origin[0]
    fields=("root","boot","op","digest")
    if identity(fields,op) is None:return "INCOMPLETE"
    if identity(fields,op)!=identity(fields,candidate):return "CONFLICT"
    if op.get("source")!="native" or op.get("terminal")!="verified":return "UNVERIFIED"
    return dict(zip(POINTER,ref),result="READ_CASE")

def root_key():
    # Same boot / installation only. Raw machine-id never crosses the UI.
    st=Path("/").stat()
    identifier=Path("/etc/machine-id").read_text().strip()
    if not HEX32.fullmatch(identifier):raise ValueError("installation identity unavailable")
    return fingerprint([st.st_dev,st.st_ino,identifier])

def transaction_digest(c):
    """Hash exactly the immutable native transaction evidence, not the UI receipt."""
    try:
        r=c["result"]; v=r["versions"]
        if not (c["stage"] in ("exited","settled") and c["exitCode"]==0
                and r["transaction"]=="verified" and v["state"]=="verified"
                and type(v["expected"]) is int and v["expected"]>0
                and v["confirmed"]==v["expected"] and v["foreignChanged"]==0
                and not v["mismatches"] and c["end"] is not None
                and c["observed"] is not None and c["base"] is not None
                and HEX64.fullmatch(c["traceRoot"])):return None
        body={k:c[k] for k in ("traceRoot","sessionId","uid","boot","actor","created","base","log","end","exitCode","observed")}
        body["versions"]=v
        return fingerprint(body)
    except (KeyError,ValueError,TypeError,OverflowError):return None

def capture_binding(case,root=None):
    """Producer only, before any attempt, after the native verifier."""
    actual=root if root is not None else root_key()
    if case.get("traceRoot")!=actual:return None
    d=transaction_digest(case)
    if not d:return None
    case["traceDigest"]=d
    return {"root":case["traceRoot"],"digest":d}

def operation_row(c,record):
    # A protected record exists but can still be incomplete or disagree with
    # the transaction. Preserve that distinction rather than silently dropping it.
    d=transaction_digest(c)
    pointer=(c.get("recoveryLinks") or {}).get(record["target"])
    matches=pointer=={"episode":record["episode"],"revision":record["revision"]}
    verified=bool(d and c.get("traceDigest")==d and matches)
    return dict(root=c.get("traceRoot"),boot=c.get("boot"),op=c.get("sessionId"),digest=c.get("traceDigest"),
                source="native",terminal="verified" if verified else "unknown")

def valid_binding(v):
    return (type(v) is dict and set(v)=={"root","digest","service_inv","socket_inv"}
        and all(type(v[k]) is str and HEX64.fullmatch(v[k]) for k in ("root","digest"))
        and all(type(v[k]) is str and HEX32.fullmatch(v[k]) and v[k]!="0"*32 for k in MEMBERS))

def snapshot(profile,run,boot,root):
    """Two passive systemctl show reads, same fields as guard plus both invocation IDs."""
    import post_userdb as post
    rows={};inv={}
    fields=post.FIELDS+("InvocationID",)
    for unit in profile.units():
        raw=run(post.SYSCTL+("show","--property="+",".join(fields),"--",unit))
        if raw is None:return None,None
        pairs=[x.partition("=") for x in raw.splitlines()]
        values={k:v for k,s,v in pairs if s}
        if len(pairs)!=len(values) or set(values)!=set(fields) or values["Id"]!=unit:return None,None
        inv[unit]=values.pop("InvocationID")
        if not HEX32.fullmatch(inv[unit]) or inv[unit]=="0"*32:return None,None
        rows[unit]=values
    service,listener=profile.units()
    technical="active" if post.active(rows) else "failed" if any(x["ActiveState"]=="failed" for x in rows.values()) else "unknown"
    return dict(root=root,boot=boot,scope="system",owner="system",pair=profile.key,
                service_inv=inv[service],socket_inv=inv[listener],state=technical),rows

def ledger_row(record,profile):
    binding=record.get("trace")
    if not valid_binding(binding):return None
    return dict(root=binding["root"],boot=record["boot"],scope="system",owner="system",pair=profile.key,
                service_inv=binding["service_inv"],socket_inv=binding["socket_inv"],op=record["update_id"],
                digest=binding["digest"],episode=record["episode"],revision=record["revision"],
                attempt=record["attempt"],correlated=record["correlated"],source="native")

def read_current(profile,store,case_store,ctx,run,*,root_reader=root_key,pin=None):
    """The only lookup is by a validated pair on this boot, never by client operation ID."""
    try:
        root=root_reader()
        for _ in range(2):
            current,state=snapshot(profile,run,ctx["boot"],root)
            if not current:return "INCOMPLETE",None,state
            if current["state"]=="active":return "REEVALUATE",None,state
            if current["state"]!="failed":return "INCOMPLETE",None,state
            records=[r for r in store.rows(profile) if r["boot"]==ctx["boot"] and r["uid"]==ctx["uid"]]
            rows=[];ops=[]
            for r in records:
                row=ledger_row(r,profile)
                if row is None:
                    # Older schemas cannot assert a positive identity. Only
                    # exclude a legacy pair demonstrably from a distinct
                    # failed transition; otherwise report the missing binding.
                    if r["post"]==state:return "INCOMPLETE",None,state
                    continue
                rows.append(row)
                c=case_store.read(ctx["uid"],ctx["boot"],r["update_id"])
                if c:
                    op=operation_row(c,r)
                    if op:ops.append(op)
            # Avoid duplicate lookups when two ledger rows reference the exact
            # same operation. Disagreeing records are still ambiguous.
            ops=list({json.dumps(op,sort_keys=True):op for op in ops}.values())
            data=dict(current=current,cases=rows,operations=ops,consistent=True)
            if pin is not None:data["pin"]=pin
            selected=resolve_evidence(data)
            current2,state2=snapshot(profile,run,ctx["boot"],root)
            records2=[r for r in store.rows(profile) if r["boot"]==ctx["boot"] and r["uid"]==ctx["uid"]]
            if current!=current2 or state!=state2 or records!=records2:continue
            # Revalidate the protected operation on the successful boundary.
            if isinstance(selected,dict):
                chosen=next(r for r in records if r["episode"]==selected["episode"] and r["revision"]==selected["revision"])
                c=case_store.read(ctx["uid"],ctx["boot"],selected["op"])
                if not c or operation_row(c,chosen) not in ops:continue
                return selected,chosen,state
            if selected=="RECONCILE":
                exact=[r for r in records if (row:=ledger_row(r,profile)) and
                       identity(SUBJECT+MEMBERS,row)==identity(SUBJECT+MEMBERS,current)]
                return selected,exact[0] if len(exact)==1 else None,state
            return selected,None,state
        return "STALE",None,None
    except (OSError,ValueError,TypeError,KeyError,AttributeError):return "INCOMPLETE",None,None
