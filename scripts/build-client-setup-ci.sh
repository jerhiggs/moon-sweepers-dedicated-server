#!/usr/bin/env bash
# Hosted Windows runs this in its disposable WSL1 distro; allowlisted artifacts only.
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
  -static-libgcc -lshell32 -luser32 -lgdi32 -Wl,--no-insert-timestamp,--image-base,0x23cc90000 -o ../../native/out/version.dll)
# Pin the observed 1.1.1 candidate PE image base so output paths cannot change DLL bytes.
printf '%s  %s\n' 8d6c66a43b376061d556fd66309e27c4a9e1d53cb486c2244b06c32ad7c19c59 native/out/version.dll | sha256sum -c -
python3 -m unittest discover -s tests -p 'test_client*.py' -v
python3 scripts/build-client-setup.py
python3 scripts/test-bootstrap-policy.py
mkdir -p "$1/.private/windows-exe"
cp dist/MoonSweepers-Client-Setup.exe dist/SHA256SUMS .private/client-setup/payload-manifest.json "$1/.private/windows-exe/"
cp native/out/version.dll "$1/native/out/version.dll"
cp .private/windows-exe/bootstrap-policy-test.exe "$1/.private/windows-exe/"
