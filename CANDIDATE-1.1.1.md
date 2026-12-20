# Experimental Moon Sweepers 1.1.1 native adapter

Exact identity: Steam build `27529147`, GameAssembly SHA256
`f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00`.

This additive compatibility candidate preserves all previous exact identities.
Server acceptance requires `MOON_EXPERIMENTAL_BUILD=27529147`,
`MOON_DEDICATED=1` and unset/empty `MOON_CONNECT`. Client acceptance uses only
the existing parsed Join role (`-moon-connect` or valid `MOON_CONNECT`);
ordinary client launches do not enable the experimental adapter.

The exact 1.1.1 identity selects the same three-argument MoonSteamLobby.Create
ABI introduced in 1.1, in both managed invocation resolution and the typed
native detour. The host retains the existing full static/parameter/return-type
signature check. Older versions keep their previous ABI selection.

Bounded exact-build runtime enumeration also established
`MoonSteamLobby.InviteFriends(MoonSteamLobby.Privacy) -> System.Void` (static).
Exact 1.1.1 now resolves arity one and uses the existing typed privacy no-op;
older identities retain arity zero. The first candidate failed startup at this
method and is superseded; use only the final image/DLL handoff.

Steam ticket, app-license, password, allowlist, privacy, headless behavior,
60 FPS setting, save/stop logic and public discovery contract are not changed.
Fixed-RVA belt diagnostics remain gated to the old exact 1.0.7 hash, not 1.1.1.

## Scope and release integration

Runtime source changes relative to the deployed 1.1-v2 source:
- `native/build_identity.c`
- `native/moon_host.c`
- `native/server_network.c`
- `container/server/server-import`

Focused test changes:
- `tests/build_identity_test.c`
- `tests/test_moon111_import.py`

Use the existing `Dockerfile.server` native build with pinned MinHook commit
`c3fcafdc10146beb5919319d0683e44e3c30d537`. The runtime source snapshot includes
prior 1.1 ABI/headless corrections; when porting to an older public revision,
port those prerequisite changes too rather than applying only this delta.
Client installer/launcher/discovery changes belong to the separate release lane.

Only adapter source, DLL and dependency notices may enter the client release.
Do not include game binaries, game metadata/assets, Wine prefixes, server state,
saves, connection identifiers, raw logs, passwords or credentials.

## Operational validation

This lane prepares only an immutable candidate and performs bounded isolated
identity/startup checks when game files are available; it does not deploy,
reset a world, install a client or publish. Gameplay is reserved to the user.
The handoff receipt records exact checks actually completed.

For parent deployment, retain the existing world/save volume and slot. Replace
only staged owned game files, adapter image, and exact experimental build value.
The importer validates an existing `/data/game` rather than overwriting it; a
separate stopped/quiescent game-directory replacement is required. Preserve a
verified backup first and do not rename, clear or regenerate the save tree.
Restore the runtime UID/GID after root-owned staging. Watch native identity,
`world-bound` readiness and save errors; fail closed if the requested slot does
not load, and preserve current player progress during rollback.
