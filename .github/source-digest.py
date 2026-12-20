"""Canonical SHA-256 manifest for the local GitPulse builder (Updates.swift)."""
import hashlib
import pathlib
import re

root = pathlib.Path(".")
files = ["VERSION", "Icon.png", "Fonts/OFL.txt", "Fonts/Poppins-Bold.ttf", "assemble.sh"]
for path in root.glob("*.swift"):
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*\.swift", path.name):
        raise ValueError(path)
    files.append(path.name)
if len(files) > 80 or len(set(f.lower() for f in files)) != len(files):
    raise ValueError("Invalid source list")
manifest = hashlib.sha256()
for name in sorted(files):
    path = root / name
    if path.is_symlink() or not 0 < path.stat().st_size < 1_000_000:
        raise ValueError(path)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    manifest.update(f"{digest}  {name}\n".encode())
print(manifest.hexdigest())
