"""Rebuild the QML and transport changes over verified 11.26 bytes."""
from pathlib import Path
import copy, gzip, hashlib, io, re, subprocess, sys, tarfile

base, source, module, target = map(Path, sys.argv[1:5])
def read(path):
    def value(member):
        return archive.extractfile(member).read() if member.isfile() else None
    with tarfile.open(fileobj=io.BytesIO(subprocess.check_output(["zstd", "-qdc", path]))) as archive:
        members = archive.getmembers()
        result = {member.name: (member, value(member)) for member in members}
        assert len(result) == len(members)
        return result

def tar(entries):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w", format=tarfile.GNU_FORMAT) as archive:
        for member, content in entries.values():
            archive.addfile(member, io.BytesIO(content) if content is not None else None)
    return data.getvalue()

original = read(base)
entries = dict(original)
def put(path, data):
    member = copy.copy(original[path][0])
    member.size = len(data)
    entries[path] = member, data

changed = {
    "usr/share/plasma/plasmoids/com.leza.capsuleai/contents/ui/LocalWorkspace.qml": source,
    "usr/lib/qt6/qml/org/capsuleos/localupdate/libcapsulelocalupdate.so": module,
}
for name, content in changed.items():
    put(name, content.read_bytes())
for name in (".PKGINFO", ".BUILDINFO"):
    metadata = original[name][1]
    assert metadata.count(b"pkgver = 0.1.0-11.26\n") == 1
    metadata = metadata.replace(b"pkgver = 0.1.0-11.26\n", b"pkgver = 0.1.0-11.27\n")
    if name == ".PKGINFO":
        size = int(re.search(rb"(?m)^size = (\d+)$", metadata)[1])
        size += sum(len(entries[name][1])-len(original[name][1]) for name in changed)
        metadata = re.sub(rb"(?m)^size = \d+$", f"size = {size}".encode(), metadata)
    if name == ".BUILDINFO":
        recipe = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
        metadata = re.sub(rb"(?m)^pkgbuild_sha256sum = [^\n]+$", f"pkgbuild_sha256sum = {recipe}".encode(), metadata)
    put(name, metadata)
mtree = gzip.decompress(original[".MTREE"][1]).decode()
for name in (".PKGINFO", ".BUILDINFO", *changed):
    data = entries[name][1]
    pattern = r"(?m)^" + re.escape("./" + name) + r" .+$"
    def amend(match):
        line = match[0]
        for field, value in (("size", str(len(data))), ("md5digest", hashlib.md5(data).hexdigest()),
                             ("sha256digest", hashlib.sha256(data).hexdigest())):
            line, count = re.subn(r"(?<= )" + field + r"=[^ ]+", f"{field}={value}", line)
            assert count == 1, (name, field)
        return line
    mtree, count = re.subn(pattern, amend, mtree)
    assert count == 1, name
put(".MTREE", gzip.compress(mtree.encode(), mtime=0))
subprocess.run(["zstd", "-q", "-T1", "-19", "-o", target], input=tar(entries), check=True)
final = read(target)
assert set(final) == set(original)
assert {p for p in final if final[p][1] != original[p][1]} == {".MTREE", ".PKGINFO", ".BUILDINFO", *changed}
assert all((a.mode,a.uid,a.gid,a.type)==(b.mode,b.uid,b.gid,b.type) for p in final for a,b in [(final[p][0],original[p][0])])
