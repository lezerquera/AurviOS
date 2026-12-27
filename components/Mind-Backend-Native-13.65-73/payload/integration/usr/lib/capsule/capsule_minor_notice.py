"""Presentation-only policy for verified minor indicator episodes GATED by family.
Do not apply this to critical, storage, memory, unknown services or device risk.
"""
import re,uuid
# Load is a signal of demand, not evidence of loss of function or risk by itself.
ELIGIBLE=frozenset(('load',))
TOKEN=re.compile(r'^[a-f0-9]{32}$')
def eligible(row):
    return row.get('id') in ELIGIBLE and row.get('status')=='alert' and row.get('severity')=='warning'
def project(row,previous,boot,now,periodic):
    if row.get('id') not in ELIGIBLE:return
    old=previous.get('minor_notice')
    old=old if isinstance(old,dict) and old.get('boot')==boot and TOKEN.fullmatch(str(old.get('episode',''))) else None
    if not boot:return
    if row.get('status')=='ok':
        if old:
            row['minor_notice']={**old,'closed':True,'visible':False,'reason':'technically_normal'}
        return
    if row.get('severity')=='critical':
        # Higher-risk observation never inherits a prior suppression.
        return
    if row.get('status')!='alert':
        if old:row['minor_notice']={**old,'visible':False,'reason':'coverage_unknown'}
        return
    if not eligible(row):return
    attention=row.get('attention',True) is True
    if old and old.get('closed') is not True:
        decision=old.get('decision','none');deadline=old.get('until',0)
        if decision=='postpone' and type(deadline) in (int,float) and periodic and now>=deadline and attention:
            decision='none';deadline=0
            # Same technical episode, new presentation token rejects old buttons.
            old={**old,'episode':uuid.uuid4().hex}
        values={**old,'decision':decision,'until':deadline,'visible':attention and decision=='none',
                'reason':'withdrawn_by_user' if decision=='discard' else 'postponed' if decision=='postpone' else 'visible' if attention else 'quiet'}
    elif attention:
        values=dict(boot=boot,episode=uuid.uuid4().hex,decision='none',until=0,closed=False,visible=True,reason='visible',opened_at=now)
    else:return
    row['minor_notice']=values
    if values['decision'] in ('discard','postpone'):row['attention']=False
def control(row,command,boot,now):
    if not isinstance(command,dict) or set(command)!={'incident','episode','action'} or command.get('incident')!=row.get('id') or not eligible(row):
        return False
    d=row.get('minor_notice')
    if not isinstance(d,dict) or d.get('boot')!=boot or d.get('visible') is not True or row.get('attention',True) is not True:return False
    token=command.get('episode')
    if not isinstance(token,str) or not TOKEN.fullmatch(token) or token!=d.get('episode'):return False
    action=command.get('action')
    if action not in ('discard','postpone'):return False
    # Attention recomputed from fresh reading; technical status not edited.
    row['minor_notice']={**d,'decision':action,'until':now+900 if action=='postpone' else 0,'visible':False,
                         'reason':'postponed' if action=='postpone' else 'withdrawn_by_user','decided_at':now}
    return True
