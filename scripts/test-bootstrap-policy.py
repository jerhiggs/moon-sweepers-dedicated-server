#!/usr/bin/env python3
"""Compile test-only Win32 API seams around the production bootstrap."""
from pathlib import Path
import shutil
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
out = root / '.private/windows-exe'
out.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='bootstrap-policy-', dir=root / '.private') as tmp:
    stage = Path(tmp)
    shutil.copyfile(root / 'installer/bootstrap.c', stage / 'bootstrap.c')
    shutil.copyfile(root / 'tests/bootstrap_policy_test.c', stage / 'test.c')
    (stage / 'payload_table.h').write_text('static const Payload payloads[] = {{101,L"fixture.txt",1,{0}}};\n#define PAYLOAD_COUNT 1\n')
    subprocess.run(['x86_64-w64-mingw32-gcc-13-win32', '-std=c11', '-Os', '-Wall', '-Wextra',
                    '-municode', '-static-libgcc', '-Wl,--no-insert-timestamp',
                    'test.c', '-o', str(out / 'bootstrap-policy-test.exe'),
                    '-lbcrypt', '-ladvapi32', '-lshell32', '-luser32'], cwd=stage, check=True)
print(out / 'bootstrap-policy-test.exe')
