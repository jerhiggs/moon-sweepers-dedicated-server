#!/usr/bin/env python3
"""Package only adapter sources, our client DLL, and installation tools."""
from pathlib import Path
import hashlib
import zipfile
import subprocess
import json

root = Path(__file__).resolve().parent.parent
files = [
    'README.md', 'SERVER.md', 'THIRD_PARTY_NOTICES.md', 'LICENSES/MinHook-LICENSE.txt',
    'Dockerfile.server', '.dockerignore', '.gitattributes', '.gitignore',
    'compose.server.yaml', '.server.env.example', 'PELICAN.md', 'pelican/egg-moon-sweepers.json',
    'scripts/server_setup.py', 'scripts/install-client.ps1', 'scripts/launch-client.ps1', 'scripts/client-transaction.ps1', 'scripts/package.py', 'CANDIDATE-1.0.7.md',
    'native/README.md', 'native/Dockerfile.build', 'native/out/version.dll',
    'native/out/MinHook-LICENSE.txt',
]
files += [str(p.relative_to(root)).replace('\\', '/') for p in sorted((root/'native').iterdir())
          if p.is_file() and p.suffix in ('.c', '.h', '.S', '.def')]
files += ['container/server/'+name for name in (
    'entrypoint', 'server-import', 'steam-redist', 'health.py', 'runtime_checks.py', 'redist-lock.json', 'steam-probe.c')]
files += ['container/pelican/entrypoint']
files = sorted(set(files))
for name in files:
    if not (root/name).is_file():
        raise SystemExit('Missing release file: '+name)
destination = root/'dist/moon-sweepers-dedicated-server.zip'
destination.parent.mkdir(exist_ok=True)
manifest = ''.join(hashlib.sha256((root/name).read_bytes()).hexdigest()+'  '+name+'\n' for name in files)
with zipfile.ZipFile(destination, 'w', zipfile.ZIP_DEFLATED) as archive:
    for name in files:
        archive.write(root/name, 'moon-sweepers-server/'+name)
    archive.writestr('moon-sweepers-server/SHA256SUMS', manifest)
    archive.writestr('moon-sweepers-server/CANDIDATE.json', json.dumps({
        'commit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip(),
        'adapter_sha256': hashlib.sha256((root/'native/out/version.dll').read_bytes()).hexdigest(),
        'status': 'private candidate; multiplayer acceptance pending; not a public binary release',
    }, indent=2))
print(str(destination))
print('Files:', len(files)+2, 'Bytes:', destination.stat().st_size)
print('SHA256:', hashlib.sha256(destination.read_bytes()).hexdigest())
