"""Closed diagnostic catalog. Does not import or execute Actions."""
from dataclasses import dataclass, field
from typing import Literal
from types import MappingProxyType

@dataclass(frozen=True)
class Capability:
    availability: Literal["NONE","GUIDANCE","ACTION_AVAILABLE"]="NONE"
    purpose: str="none"
    action_name: str | None=None
    validated_parameters: tuple[tuple[str,object],...]=()
    requires_confirmation: bool=True
    reversible: str="not_applicable"
    safe_for_auto: bool=field(default=False,init=False)
    authorization_reference: str | None=field(default=None,init=False)

    def __post_init__(self):
        if self.availability not in ("NONE","GUIDANCE","ACTION_AVAILABLE"):
            raise ValueError("invalid availability")
        if self.purpose not in ("none","diagnose","orient"):
            raise ValueError("no repair capabilities in this phase")
        if self.availability=="ACTION_AVAILABLE" and not self.action_name:
            raise ValueError("missing action name")
        if self.availability!="ACTION_AVAILABLE" and self.action_name is not None:
            raise ValueError("action without capability")
        if type(self.requires_confirmation) is not bool or self.reversible not in ("true","false","unknown","not_applicable"):
            raise ValueError("invalid safety properties")
        if not isinstance(self.validated_parameters,tuple):
            raise ValueError("parameters must be immutable")

# Values are validated static parameters, not commands or model-supplied input.
_REGISTRY=MappingProxyType({
    "memory": Capability("ACTION_AVAILABLE","diagnose","system.memory",(("include_swap",True),)),
    "filesystem": Capability("ACTION_AVAILABLE","diagnose","system.disk",(("scope","root"),("mount",None))),
    "load": Capability("ACTION_AVAILABLE","diagnose","system.processes",(("sort","cpu"),("limit",5),("sample_ms",300))),
    "service_set": Capability("ACTION_AVAILABLE","diagnose","system.services.failed",(("scope","both"),)),
    "service": Capability("ACTION_AVAILABLE","diagnose","system.services.failed",(("scope","both"),)),
    "package_updates": Capability("ACTION_AVAILABLE","diagnose","system.updates"),
    "snapshot_coverage": Capability("GUIDANCE","orient"),
})
def lookup(kind):
    return _REGISTRY.get(kind,Capability())
