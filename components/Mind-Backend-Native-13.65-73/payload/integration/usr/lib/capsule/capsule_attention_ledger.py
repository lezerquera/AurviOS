"""Simulation-only durable JSON model. No filesystem/network/producer access."""
import json
import math

FACTS=frozenset(("DECIDED","QUEUED","PRESENTED","ACKNOWLEDGED","SEEN","EXPIRED","SUPPRESSED"))
SCENARIOS=frozenset(("immediate_presentation","consumer_absent","presented_but_never_seen"))

class Ledger:
    def __init__(self, *, max_entries=2000, max_facts=32, retention=7*86400):
        if type(max_entries) is not int or not 1<=max_entries<=10000 or type(max_facts) is not int or not 7<=max_facts<=64 or type(retention) not in (int,float) or not math.isfinite(retention) or not 0<retention<=365*86400:
            raise ValueError("invalid bounds")
        self.max_entries=max_entries;self.max_facts=max_facts;self.retention=retention
        self.entries={}

    @staticmethod
    def _time(t):
        if type(t) not in (int,float) or not math.isfinite(t) or t<0:
            raise ValueError("invalid timestamp")

    def begin(self, decision_id, subject, attention_generation, now, *, expires_at):
        self._time(now);self._time(expires_at)
        if not all(isinstance(x,str) and 0<len(x)<=512 for x in (decision_id,subject)):
            raise ValueError("invalid identity")
        if type(attention_generation) is not int or attention_generation<1 or expires_at<now:
            raise ValueError("invalid generation/expiry")
        if decision_id in self.entries:
            e=self.entries[decision_id]
            if (e["subject"],e["attention_generation"],e["expires_at"])!=(subject,attention_generation,expires_at):
                raise ValueError("identity collision")
            return False
        self.prune(now)
        if len(self.entries)>=self.max_entries:
            raise ValueError("ledger capacity; do not evict active evidence")
        self.entries[decision_id]={"subject":subject,"attention_generation":attention_generation,
            "created_at":now,"expires_at":expires_at,"facts":[],
            "first_presented_at":None,"last_presented_at":None,"explicit_seen_at":None}
        return True

    def record(self, decision_id, kind, at, *, confirmed=False, consumer="simulated"):
        self._time(at)
        if kind not in FACTS or type(confirmed) is not bool or consumer!="simulated":
            raise ValueError("simulation facts only")
        e=self.entries[decision_id]
        if at<e["created_at"]:
            raise ValueError("clock inconsistency")
        if kind=="PRESENTED" and confirmed and at>e["expires_at"]:
            raise ValueError("expired presentation")
        # A receipt fact is independent of other receipt facts.
        key=(kind,consumer,confirmed)
        if any((f["kind"],f["consumer"],f["confirmed"])==key for f in e["facts"]):
            return False
        if len(e["facts"])>=self.max_facts:
            raise ValueError("fact capacity")
        e["facts"].append({"kind":kind,"at":at,"confirmed":confirmed,"consumer":consumer})
        if kind=="PRESENTED" and confirmed:
            e["first_presented_at"]=at;e["last_presented_at"]=at
        if kind=="SEEN" and confirmed:e["explicit_seen_at"]=at
        return True

    def communicated(self, decision_id):
        e=self.entries.get(decision_id)
        if not e:return "UNKNOWN"
        if e["first_presented_at"] is not None:return "YES"
        kinds={f["kind"] for f in e["facts"]}
        if kinds & {"ACKNOWLEDGED","SEEN","PRESENTED","EXPIRED"}:return "UNKNOWN"
        if kinds & {"DECIDED","QUEUED","SUPPRESSED"}:return "NO"
        return "UNKNOWN"

    def cooldown_until(self, subject, generation, seconds):
        if type(seconds) not in (int,float) or not math.isfinite(seconds) or seconds<0:
            raise ValueError("invalid cooldown")
        times=[e["last_presented_at"] for e in self.entries.values()
               if e["subject"]==subject and e["attention_generation"]==generation and e["last_presented_at"] is not None]
        return max(times)+seconds if times else None

    def expire(self, now):
        self._time(now)
        for key,e in self.entries.items():
            if now>=e["expires_at"]:self.record(key,"EXPIRED",now)

    def prune(self, now):
        self._time(now)
        # Retained summaries survive until expiry + retention; unknown after pruning.
        self.entries={k:e for k,e in self.entries.items() if now<=e["expires_at"]+self.retention}

    def dumps(self):
        return json.dumps({"version":1,"mode":"simulation","max_entries":self.max_entries,
                           "max_facts":self.max_facts,"retention":self.retention,"entries":self.entries},
                          sort_keys=True,allow_nan=False)

    @classmethod
    def loads(cls,text):
        if len(text)>8*1024*1024:raise ValueError("ledger size")
        d=json.loads(text)
        if d.get("version")!=1 or d.get("mode")!="simulation":raise ValueError("invalid ledger")
        x=cls(max_entries=d["max_entries"],max_facts=d["max_facts"],retention=d["retention"])
        if not isinstance(d["entries"],dict) or len(d["entries"])>x.max_entries:raise ValueError("entry limit")
        # Rebuild from facts, never trust derived communicated/seen state.
        for key,e in d["entries"].items():
            entry=cls(max_entries=x.max_entries,max_facts=x.max_facts,retention=x.retention)
            entry.begin(key,e["subject"],e["attention_generation"],e["created_at"],expires_at=e["expires_at"])
            if len(e["facts"])>x.max_facts:raise ValueError("fact limit")
            for f in e["facts"]:
                if not entry.record(key,f["kind"],f["at"],confirmed=f["confirmed"],consumer=f["consumer"]):
                    raise ValueError("duplicate stored fact")
            x.entries[key]=entry.entries[key]
        return x

def simulate(scenario, decision_id="fixture", subject="fixture", generation=1, now=0):
    """Hypothetical delivery fixture, NOT an AttentionPolicy decision."""
    if scenario not in SCENARIOS:raise ValueError("unknown scenario")
    x=Ledger()
    x.begin(decision_id,subject,generation,now,expires_at=now+60)
    x.record(decision_id,"DECIDED",now);x.record(decision_id,"QUEUED",now)
    if scenario!="consumer_absent":
        x.record(decision_id,"PRESENTED",now,confirmed=True)
        x.record(decision_id,"ACKNOWLEDGED",now,confirmed=True)
    return {"scenario":scenario,"synthetic":True,"seen_assumption":"never" if scenario=="presented_but_never_seen" else "unknown","communicated":x.communicated(decision_id),"ledger":json.loads(x.dumps())}
