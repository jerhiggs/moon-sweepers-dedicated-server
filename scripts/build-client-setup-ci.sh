#!/usr/bin/env bash
# Hosted Windows runs this in its disposable WSL1 distro; no payload upload.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y --no-install-recommends ca-certificates curl python3 git \
  gcc-mingw-w64-x86-64-win32=13.2.0-6ubuntu1+26.1 \
  binutils-mingw-w64-x86-64=2.41.90.20240122-1ubuntu1+11.4
mkdir -p /work/client-setup
cp -a "$1/." /work/client-setup/
cd /work/client-setup
mkdir -p .private/native-build native/out
curl -fsSL --retry 3 https://github.com/TsudaKageyu/minhook/archive/c3fcafdc10146beb5919319d0683e44e3c30d537.tar.gz -o .private/minhook.tar.gz
printf '%s  %s\n' 31757833475be039c16359d4e276e718db6ba2ba61a6b870053a112106015822 .private/minhook.tar.gz | sha256sum -c -
tar -xzf .private/minhook.tar.gz --strip-components=1 -C .private/native-build
mkdir -p .private/native-build/host
cp native/*.c native/*.h native/*.S native/*.def .private/native-build/host/
(cd .private/native-build && x86_64-w64-mingw32-gcc-13-win32 -shared -O2 -Wall -Wextra -Werror \
  -Iinclude -Isrc -Ihost host/*.c host/version_proxy.S host/version.def \
  src/buffer.c src/hook.c src/trampoline.c src/hde/hde64.c \
  -static-libgcc -lshell32 -luser32 -lgdi32 -Wl,--no-insert-timestamp,--image-base,0x1ee420000 -o ../../native/out/version.dll)
printf '%s  %s\n' faf712666c95ba33695a41e2bd94d6f02e47473866bf8073f5b68794f7ff563b native/out/version.dll | sha256sum -c -
python3 -m unittest discover -s tests -p 'test_*.py' -v
python3 scripts/build-client-setup.py
python3 scripts/test-bootstrap-policy.py
mkdir -p "$1/.private/windows-exe"
cp dist/MoonSweepers-FixedServer-Setup.exe dist/SHA256SUMS .private/client-setup/payload-manifest.json "$1/.private/windows-exe/"
cp native/out/version.dll "$1/native/out/version.dll"
cp .private/windows-exe/bootstrap-policy-test.exe "$1/.private/windows-exe/"
