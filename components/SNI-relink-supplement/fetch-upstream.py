# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Luis Ernesto Zerquera Arcis (AurviOS)
"""Fetch exact public KDE source into a new destination; never execute it.

This is a verification aid and does not declare licensing for files that lack
specific evidence, nor does it establish full corresponding-source compliance.
"""
import hashlib
import json
import pathlib
import sys
import urllib.request

if len(sys.argv) != 2:
    raise SystemExit("Usage: python fetch-upstream.py NEW_DIRECTORY")
base = pathlib.Path(__file__).parent
dest = pathlib.Path(sys.argv[1])
if dest.exists() or dest.is_symlink():
    raise SystemExit("Destination must not exist")
info = json.loads((base / "INDEX-UPSTREAM.json").read_text(encoding="utf-8"))
dest.mkdir(mode=0o700)
for entry in info["files"]:
    rel = pathlib.PurePosixPath(entry["path"])
    if rel.is_absolute() or ".." in rel.parts:
        raise SystemExit("Invalid path")
    url = entry["upstream_url"]
    if not url.startswith("https://invent.kde.org/plasma/plasma-workspace/-/raw/1337b3ed2bf01acf45ff6eef96393302dec77736/libdbusmenuqt/"):
        raise SystemExit("Unexpected source")
    with urllib.request.urlopen(url, timeout=30) as response:
        data = response.read(4 * 1024 * 1024 + 1)
    if len(data) > 4 * 1024 * 1024 or hashlib.sha256(data).hexdigest() != entry["upstream_sha256"]:
        raise SystemExit("Upstream SHA mismatch: " + entry["path"])
    if entry["path"] == "CMakeLists.txt":
        old = b"add_subdirectory(test)\n"
        if data.count(old) != 1:
            raise SystemExit("Unexpected CMake source")
        data = data.replace(old, b"\n", 1)
    if hashlib.sha256(data).hexdigest() != entry["distributed_source_sha256"]:
        raise SystemExit("Historical source SHA mismatch: " + entry["path"])
    p = dest.joinpath(*rel.parts)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)
    print(entry["path"], entry["distributed_source_sha256"], "OK")
