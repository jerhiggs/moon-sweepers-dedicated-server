#!/usr/bin/env bash
set -euo pipefail
minhook="$(realpath "$1")"
out="$(realpath -m "$2")"
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$out"
cc=x86_64-w64-mingw32-gcc
flags=(-O2 -Wall -Wextra -Werror -static-libgcc -I"$minhook/include" -I"$minhook/src" -I"$root/native")
hooks=("$minhook/src/buffer.c" "$minhook/src/hook.c" "$minhook/src/trampoline.c" "$minhook/src/hde/hde64.c")
libs=(-lshell32 -luser32 -lgdi32 -ladvapi32)
diag=("$root/native/belt_diag.c" "$root/native/belt_hooks.c")
"$cc" "${flags[@]}" "$root/tests/build_identity_test.c" "$root/native/build_identity.c" "${libs[@]}" -o "$out/build-test.exe"
"$cc" "${flags[@]}" "$root/tests/control_test.c" "$root/native/client_password.c" "${diag[@]}" "${hooks[@]}" "${libs[@]}" -o "$out/control-test.exe"
"$cc" "${flags[@]}" "$root/tests/save_signature_test.c" "$root/native/build_identity.c" "$root/native/server_network.c" "$root/native/client_password.c" "$root/native/headless_graphics.c" "${diag[@]}" "${hooks[@]}" "${libs[@]}" -o "$out/save-signature-test.exe"
