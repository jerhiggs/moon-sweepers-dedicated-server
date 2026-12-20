# Client preview 0.2.1-client-preview.1 — Moon Sweepers 1.1.1

Prerelease tag: `moon-sweepers-1.1.1-client-preview.1`. Unsigned and experimental.
Use this non-`v` tag to avoid unrelated `v*` server-image publication workflows.
Source is published on `feat/client-1.1.1-27529147`, not merged into `main`.
Publication does not imply client installation, service deployment or gameplay acceptance.

This release uses only the corrected **v2** native adapter below. The initial
candidate is superseded and must not be distributed. V2 repairs the exact-1.1.1
`InviteFriends(Privacy)` hook arity while preserving older-version behavior.
The native producer's isolated v2 smoke reached world-bound readiness and clean save;
that is not evidence of client joining or campaign/multiplayer acceptance.

## Exact identities

- Public source predecessor: `1bc9554f5d5689fd774bfed52ef3261f7f311adb`
  (`v0.2.0-client-preview.1`). Historical 1.1 provenance remains in
  `CLIENT-RELEASE-1.1.md`; its hashes are not this candidate's hashes.
- Licensed game: app `5335510`, version `1.1.1`, Steam build `27529147`.
- GameAssembly SHA256: `f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00`.
- Adapter SHA256: `8d6c66a43b376061d556fd66309e27c4a9e1d53cb486c2244b06c32ad7c19c59`,
  365816 bytes. Copied native source reproduces the frozen native candidate exactly.
- MinHook commit: `c3fcafdc10146beb5919319d0683e44e3c30d537`; archive SHA256
  `31757833475be039c16359d4e276e718db6ba2ba61a6b870053a112106015822`.

The native candidate adds an exact-hash, role-scoped experimental entry and retains
prior native identities. The 1.1 three-argument lobby invocation/detour selection
also applies to 1.1.1. Dedicated mode requires its matching build opt-in; explicit
client-join mode retains normal Steam tickets, game licenses and password admission.
The installer/launcher preserve older explicit hashes. The GUI and automatic profile
are deliberately specific to this release, not a cross-version matchmaking service.

## Reproducible packaging

Use a disposable Ubuntu 24.04 builder or the approved tools container. Required pins:

- `gcc-mingw-w64-x86-64-win32=13.2.0-6ubuntu1+26.1`
- `binutils-mingw-w64-x86-64=2.41.90.20240122-1ubuntu1+11.4`

Verify/extract the pinned MinHook archive into `.private/native-build`, then copy
`native/*.{c,h,S,def}` into its `host/` subdirectory. Create `native/out`. From
`.private/native-build` run:

```sh
x86_64-w64-mingw32-gcc-13-win32 -shared -O2 -Wall -Wextra -Werror \
  -Iinclude -Isrc -Ihost host/*.c host/version_proxy.S host/version.def \
  src/buffer.c src/hook.c src/trampoline.c src/hde/hde64.c \
  -static-libgcc -lshell32 -luser32 -lgdi32 \
  -Wl,--no-insert-timestamp,--image-base,0x23cc90000 \
  -o ../../native/out/version.dll
```

The explicit image base is read from the native candidate, not the old 1.1 DLL.
It removes output-path-dependent linker defaults. From the source root:

```sh
printf '%s  %s\n' 8d6c66a43b376061d556fd66309e27c4a9e1d53cb486c2244b06c32ad7c19c59 native/out/version.dll | sha256sum -c -
python3 -m unittest discover -s tests -p test_client_release_identity.py -v
python3 scripts/build-client-setup.py
```

Outputs: `dist/MoonSweepers-Client-Setup.exe`, `dist/SHA256SUMS`, and
`.private/client-setup/payload-manifest.json`. Only eight named payload members are
embedded; no game binaries, account data, credentials, saves or fixture hooks.
Retain attribution and MinHook notices. No new third-party license is asserted.

## Independent version pins

- Game hash/version: installer GUI; install/launch allowlists; native identity,
  lobby selector and warning; experimental importer; native/Windows fixtures.
- Discovery build: `scripts/client-transaction.ps1`, parser and HTTPS fixture.
  Stable origin remains `https://moonsweepers.nocreepers.net/v1/server`.
- Adapter digest: packaging builder, disposable Windows/WSL build script and both
  Python packaging/identity tests; documentation must match those exact bytes.
- Package version: builder, GUI, PE manifest, form/identity tests, Windows workflow
  artifact name, and current documentation. Manifest version is `0.2.1.1`.
- Windows workflow: `feat/client-1.1.1-27529147` is included; artifact name is
  `moon-sweepers-client-0.2.1-preview.1-<source SHA>`. The complete fixtures remain
  available, but were not run for this basic-check-only handoff. The CI script
  writes `/work/client-setup` and installs dependencies: never run it in the shared
  tools container. It is intended only for the disposable hosted WSL distro.

## Lookup coordination and limits

The matching lookup candidate retains the existing seven-field schema, strict
source readiness, 30-second source-derived expiry, no-store behavior and sanitized
503 failures. Deploying it and updating the producer are separate release-owner
operations. Until both are on build `27529147`, this client intentionally rejects
the old automatic-discovery response instead of using a cached ID. TLS, transport
bounds, ownership, transactions, recovery and explicit-join consent are unchanged.

The frozen EXE SHA256 is
`ec48b37e9464c8d6ef53d0fb1c008e3c28a11d3df1cdd740ef403cc85fdc7d07`
(471040 bytes). Its actual PE resources match the eight-member allowlist and
source payload byte-for-byte. The native DLL was rebuilt byte-for-byte from this tree.

Bounded Windows smoke of these exact bytes passed `--verify-only` and
`--extract-to` (both exit 0), all eight extracted member hashes/sizes, and Windows
PowerShell 5.1 parsing of the extracted scripts. This was isolated extraction,
not GUI execution, installation, game launch, joining or campaign acceptance.
The full hosted suite is deliberately skipped for this user-authorized fast
compatibility prerelease; the publication commit uses `[skip ci]`. No required
branch checks were configured. The operator elected to test gameplay separately.
No two-player, persistence or soak acceptance is claimed by this packaging lane.
