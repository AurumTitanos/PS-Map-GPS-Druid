#!/usr/bin/env python3
"""Verify and build the share archive. Never reads account or installed game data."""
from pathlib import Path
import hashlib
import json
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ROOT / 'package' if (ROOT / 'package').is_dir() else ROOT
VERSION = '0.1.10-share.1'
NAME = 'PS-Map-GPS-Druid-' + VERSION
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
manifest = json.loads((PACKAGE / 'compatibility/manifest.json').read_text())
actual = {p.relative_to(PACKAGE).as_posix() for p in (PACKAGE/'AddOns/Polestar_Planner').rglob('*') if p.is_file()}
expected = {name for name in manifest['files'] if name.startswith('AddOns/')}
if actual != expected:
    raise SystemExit('Addon payload inventory differs from manifest.')
for name, digest in manifest['files'].items():
    p = PACKAGE / name
    if p.is_symlink() or not p.is_file() or sha(p) != digest:
        raise SystemExit('Payload hash mismatch: ' + name)

files = {}
for base in ['AddOns', 'compatibility']:
    for p in (PACKAGE/base).rglob('*'):
        if p.is_file(): files[p.relative_to(PACKAGE).as_posix()] = p
for name in ['Install.cmd','Install.ps1','install.py']:
    files[name] = PACKAGE / name
for name in ['README.md','AI_GUIDE.md','AGENTS.md','VALIDATION.md','CHANGELOG.md','LICENSE']:
    files[name] = ROOT / name
for base in ['tests','tools']:
    for p in (ROOT/base).rglob('*'):
        if p.is_file() and '__pycache__' not in p.parts and 'vendor' not in p.relative_to(ROOT/base).parts and p.suffix != '.pyc':
            files[p.relative_to(ROOT).as_posix()] = p

out = ROOT / 'dist'; out.mkdir(exist_ok=True)
archive = out / (NAME + '.zip')
with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=9) as z:
    for relative,p in sorted(files.items()):
        if p.is_symlink(): raise SystemExit('Refusing link: '+relative)
        if relative == 'README.md':
            z.writestr(NAME + '/' + relative, p.read_text().replace('(package/AddOns/', '(AddOns/'))
        else:
            z.write(p, NAME + '/' + relative)
with zipfile.ZipFile(archive) as z:
    bad = z.testzip()
    if bad: raise SystemExit('Archive CRC failure: ' + bad)
checksum = sha(archive)
(archive.with_suffix('.zip.sha256')).write_text(checksum+'  '+archive.name+'\n')
print(f'{archive.name}: {len(files)} files, {archive.stat().st_size:,} bytes')
print('SHA-256: ' + checksum)
