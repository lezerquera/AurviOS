"""Versioned resource identity. No machine discovery or string-prefix equivalence."""
from dataclasses import dataclass, replace
from enum import Enum

class Relation(str, Enum):
    SAME = "SAME"
    CONTAINS = "CONTAINS"
    MEMBER_OF = "MEMBER_OF"
    RELATED = "RELATED"
    UNKNOWN = "UNKNOWN"

@dataclass(frozen=True)
class OriginRef:
    schema: str
    identity: str

@dataclass(frozen=True)
class LogicalResource:
    name: str

@dataclass(frozen=True)
class FilesystemResource:
    mount_path: str
    physical_id: str | None = None

@dataclass(frozen=True)
class ServiceResource:
    unit: str

@dataclass(frozen=True)
class ServiceSetResource:
    manager: str

@dataclass(frozen=True)
class BatteryResource:
    device_id: str | None = None

@dataclass(frozen=True)
class CanonicalSubject:
    host_scope: str
    kind: str
    scope: str
    resource: LogicalResource | FilesystemResource | ServiceResource | ServiceSetResource | BatteryResource
    principal: str | None = None
    origin_refs: tuple[OriginRef, ...] = ()
    version: int = 1

    def __post_init__(self):
        types = {"memory": LogicalResource, "load": LogicalResource,
                 "filesystem": FilesystemResource, "service": ServiceResource,
                 "service_set": ServiceSetResource, "package_updates": LogicalResource,
                 "snapshot_coverage": LogicalResource, "battery": BatteryResource,
                 "process_memory": LogicalResource, "desktop_health": LogicalResource,
                 "io_pressure": LogicalResource, "coverage": LogicalResource}
        if self.version != 1 or self.kind not in types or type(self.resource) is not types[self.kind]:
            raise ValueError("invalid subject schema")
        if not isinstance(self.host_scope, str) or self.scope not in ("system", "user"):
            raise ValueError("invalid scope")
        r=self.resource
        strings = ([r.name] if isinstance(r,LogicalResource) else
                   [r.mount_path] if isinstance(r,FilesystemResource) else
                   [r.unit] if isinstance(r,ServiceResource) else
                   [r.manager] if isinstance(r,ServiceSetResource) else [])
        if not all(isinstance(v,str) for v in strings):
            raise ValueError("invalid resource fields")
        for value in ([r.physical_id] if isinstance(r,FilesystemResource) else
                      [r.device_id] if isinstance(r,BatteryResource) else []):
            if value is not None and (not isinstance(value,str) or not value):
                raise ValueError("invalid device identity")
        if self.principal is not None and (not isinstance(self.principal,str) or not self.principal):
            raise ValueError("invalid principal")
        if not isinstance(self.origin_refs,tuple) or not all(isinstance(r,OriginRef) for r in self.origin_refs):
            raise ValueError("invalid origin refs")

def relation(a, b, *, physical=False):
    """SAME normally means the same logical resource, not the same hardware."""
    if not a.host_scope or a.host_scope != b.host_scope or a.scope != b.scope:
        return Relation.UNKNOWN
    if a.scope == "user" and (not a.principal or a.principal != b.principal):
        return Relation.UNKNOWN
    for subject in (a,b):
        r=subject.resource
        if isinstance(r,LogicalResource) and not r.name:return Relation.UNKNOWN
        if isinstance(r,ServiceResource) and not r.unit:return Relation.UNKNOWN
        if isinstance(r,FilesystemResource) and not r.mount_path:return Relation.UNKNOWN
        if isinstance(r,ServiceSetResource) and r.manager!=subject.scope:return Relation.UNKNOWN
    if a.kind == b.kind:
        if a.kind == "battery":
            return Relation.SAME if a.resource.device_id and a.resource.device_id == b.resource.device_id else Relation.UNKNOWN
        if a.kind == "filesystem":
            if physical:
                return Relation.SAME if a.resource.physical_id and a.resource.physical_id == b.resource.physical_id else Relation.UNKNOWN
            if a.resource.mount_path != b.resource.mount_path:
                return Relation.RELATED if a.resource.physical_id and a.resource.physical_id == b.resource.physical_id else Relation.UNKNOWN
            if a.resource.physical_id and b.resource.physical_id and a.resource.physical_id != b.resource.physical_id:
                return Relation.RELATED
        return Relation.SAME if a.resource == b.resource else Relation.UNKNOWN
    if a.kind == "service" and b.kind == "service_set" and b.resource.manager == a.scope:
        return Relation.MEMBER_OF
    if a.kind == "service_set" and b.kind == "service" and a.resource.manager == b.scope:
        return Relation.CONTAINS
    return Relation.UNKNOWN

def from_legacy(identity, host_scope, principal=None):
    """Exact registered schema mapping; unknown IDs return None."""
    simple = {"memory": ("memory",LogicalResource("ram")),
              "load": ("load",LogicalResource("load5")),
              "disk": ("filesystem",FilesystemResource("/")),
              "pressure:io": ("io_pressure",LogicalResource("system-psi-io")),
              "coverage": ("coverage",LogicalResource("temporal-history")),
              "updates": ("package_updates",LogicalResource("system-packages")),
              "snapshots": ("snapshot_coverage",LogicalResource("snapper-root")),
              "battery": ("battery",BatteryResource())}
    if identity in simple:
        kind, resource = simple[identity]
        return CanonicalSubject(host_scope,kind,"system",resource,origin_refs=(OriginRef("vigia.check.v1",identity),))
    if identity in ("processes:memory", "health:pulse"):
        kind = {"processes:memory":"process_memory", "health:pulse":"desktop_health"}[identity]
        return CanonicalSubject(host_scope,kind,"user",LogicalResource(identity),principal,
                                (OriginRef("vigia.check.v1",identity),))
    if identity in ("services:user", "services:system"):
        scope = {"services:user":"user", "services:system":"system"}[identity]
        return CanonicalSubject(host_scope,"service_set",scope,ServiceSetResource(scope),
                                principal if scope=="user" else None,(OriginRef("vigia.check.v1",identity),))
    return None

def from_temporal(identity, host_scope, principal=None):
    # Parsing the documented producer syntax is not an equivalence test.
    key, sep, unit = identity.partition("/")
    if sep:
        if key not in ("services:user","services:system") or not unit or "/" in unit:
            return None
        parent=from_legacy(key,host_scope,principal)
        return CanonicalSubject(host_scope,"service",parent.scope,ServiceResource(unit),
                                parent.principal,(OriginRef("vigia.temporal.v1",identity),))
    subject=from_legacy(identity,host_scope,principal)
    return replace(subject,origin_refs=(OriginRef("vigia.temporal.v1",identity),)) if subject else None
