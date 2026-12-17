# Client preview 0.2.0-client-preview.1 — Moon Sweepers 1.1

Proposed tag: `v0.2.0-client-preview.1`. This is an **unsigned experimental
prerelease**, not stable or licensed-multiplayer acceptance. Publication is
operator-authorized; original attribution/MinHook notices remain and no new
third-party grant is asserted.

## Exact identities and provenance

- Installer source base: `15e3aecfcca92c6ea8c3b21aa3c3ae65987671ff`.
- Native predecessor: `0cf32cf2f26d639148a79685ef55a49c334295af`, with the subsequent
  60-FPS target and opt-in belt diagnostics, then the exact 1.1 v2 repairs.
- Native source snapshot: `/work/moon11-20261217/source/native` from the isolated
  1.1 server lane. Every `.c`, `.h`, `.S`, `.def` and `Dockerfile.build` is copied
  without modification, including `belt_diag.c`, `belt_diag.h` and `belt_hooks.c`.
- Known adapter: `/work/moon11-20261217/release-v2/version.dll`, **365258 bytes**,
  SHA256 `37cc1e38164c87cb645f5e1b8689ff9dc27aafb0f207e95419079923f6f6c61c`.
- GameAssembly SHA256: `900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7`;
  Steam build `27483193`; game `1.1`; metadata `108`. Game files are not included.
- MinHook commit: `c3fcafdc10146beb5919319d0683e44e3c30d537`; archive SHA256
  `31757833475be039c16359d4e276e718db6ba2ba61a6b870053a112106015822`.

The native changes accept only the exact 1.1 hash in explicit client-join mode or
explicit experimental dedicated mode. Both the managed invocation and typed hook
of `MoonSteamLobby.Create(Privacy, Int32, String)` were updated by the server lane.
Old-build fixed-RVA diagnostic hooks remain hash-gated off for 1.1. Steam session
and license/password admission, save/render fixes and normal client graphics remain.

The three client scripts were copied from `/work/moon11-client-lookup/client/scripts`:
only the 1.1 game hashes and discovery build identity change from the installer
baseline. The GUI now uses the same 1.1 hash/build gate. Existing recovery/ownership,
transaction, shortcut and explicit-join safeguards are retained.

## Reproducible build

Build only on the approved workload container or a disposable CI builder. Do not
run `build-client-setup-ci.sh` in a shared `/work/client-setup`: it is intentionally
for the disposable hosted WSL1 distro. It installs pinned Ubuntu 24.04 packages:

- `gcc-mingw-w64-x86-64-win32=13.2.0-6ubuntu1+26.1`
- `binutils-mingw-w64-x86-64=2.41.90.20240122-1ubuntu1+11.4`

After verifying/extracting the pinned MinHook archive into `.private/native-build`
and copying `native/*.{c,h,S,def}` into its `host/`, run from that directory:

```sh
x86_64-w64-mingw32-gcc-13-win32 -shared -O2 -Wall -Wextra -Werror \
  -Iinclude -Isrc -Ihost host/*.c host/version_proxy.S host/version.def \
  src/buffer.c src/hook.c src/trampoline.c src/hde/hde64.c \
  -static-libgcc -lshell32 -luser32 -lgdi32 \
  -Wl,--no-insert-timestamp,--image-base,0x36c8e0000 \
  -o ../../native/out/version.dll
```

The explicit PE image base removes the linker's output-path-dependent default;
this recipe reproduces the known v2 DLL byte-for-byte. Never substitute a different
DLL/hash to bypass the package pin. From the repository root:

```sh
python3 -m unittest discover -s tests -p 'test_client*.py' -v
python3 scripts/build-client-setup.py
python3 scripts/test-bootstrap-policy.py
```

Outputs are `dist/MoonSweepers-Client-Setup.exe`, `dist/SHA256SUMS`, and
`.private/client-setup/payload-manifest.json`. The manifest enumerates all eight
embedded members with byte sizes and SHA256s, plus bootstrap source and toolchain
identities. The EXE is a real Windows x64 PE with embedded resources, not a ZIP or
payload downloader. Only OS-shipped runtime DLLs are imported by the bootstrap.
The historical `scripts/package.py` server ZIP is not this client release artifact;
GitHub's source archive supplies the complete tagged source.

## Windows workflow and publication handoff

`client-setup.yml` runs on pushes to `main`, `feat/client-1.1-release` and the prior
installer branch, or manual dispatch. It retains the actual Windows extraction,
GUI, discovery, shortcut and transaction fixtures, updated to the 1.1 identity.
After successful fixtures it uploads **only** the exact tested EXE, `SHA256SUMS`
and payload manifest under `moon-sweepers-client-0.2.0-preview.1-<source SHA>`.
Fixture evidence uploads separately. No workflow publishes a GitHub Release.

After the release owner pushes the exact source, dispatch with:

```sh
gh workflow run client-setup.yml --repo jerhiggs/moon-sweepers-dedicated-server --ref main
```

Verify the run's `headSha` before selecting its artifact; separately compare the
EXE SHA256 with the local candidate. Keep the release marked prerelease and verify
uploaded/downloaded asset bytes. The Pelican workflow remains guarded to
`hexonMD/moon-sweepers-dedicated-server`: main/tag pushes to this fork do **not**
publish server images. No live-server deployment or Windows workstation changes
are part of this packaging lane.

## Acceptance limits

The server lane established fresh-world readiness using this DLL, not client join
acceptance. Narrow source/packaging checks do not prove Windows execution, Steam
admission, player joining, two-player play, persistence/reload or soak behavior.
Hosted fixture evidence, when obtained, also is not gameplay evidence. No broad
gameplay suite is required for this explicitly experimental handoff.
