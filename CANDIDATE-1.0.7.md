# Moon Sweepers 1.0.7 private compatibility candidate

**Not a multiplayer-validated release.** Real licensed two-player acceptance is pending.
Based on JustPita support-1.0.6 commit `d92af4989ed8e2c16ffadc53585faf905074ec5a` (upstream PR 5); original authors and notices retained.

## Scope and root cause

Owned Steam build 27085255 (1.0.7) has GameAssembly SHA256
`f76bd4f373cce1a0cbfd9776aec62c4cc3f81db83aa64f4f889023c014744e59`.
Unknown builds fail closed in native code and import/client tools. Server import additionally requires
`MOON_EXPERIMENTAL_BUILD=27085255`, `MOON_DEDICATED=1`, no `MOON_CONNECT`.
This is deliberate experimental opt-in, not a general version bypass.

Instrumented real SaveProgress(Boolean) returned an ArgumentNullException from
MoonCleanMask.Bind -> MaterialPropertyBlock.SetTexture(null), called while GatherSave
completed pending CPU cleaning strokes. Rendering-only typed hooks skip binding/uploading nonexistent
headless GPU resources; CPU cleaning, region progress, strokes and serialization still execute.
SaveProgress must be an instance method accepting System.Boolean and returning System.Threading.Tasks.Task.
Task completion/fault/cancellation is checked. Failed final saves now exit nonzero and never create a success backup.
Anonymous-server persona display fallback avoids the unavailable client SteamFriends interface;
it does not modify ownership, admission, ticket or app-license enforcement.

Control protocol 3 includes the exact game hash in both authentication and roster messages.
Mixed adapter/game versions are refused. Steam tickets remain bound to the target server;
BeginAuthSession alone is not admission: the genuine validation callback AND app-license success are required.
The game-server advertised version follows the verified build. Server control processing is bounded.

## Reproduce without proprietary files

```
python3 -m unittest discover -s tests -p 'test_*.py' -v
bash -n container/server/entrypoint
docker build --target server -f Dockerfile.server -t moon-candidate .
```

Always select `--target server`; the legacy last stage is Pelican. The source CI compiles the native
adapter with warnings-as-errors, tests policy fixtures under Wine, and exercises filesystem client
fixtures under PowerShell plus Windows PowerShell/COM. Fixtures are NOT player/authentication evidence.
No CI upload or release publishes compiled adapters, game files or saves.
`tests/client_interruption_test.ps1 -FullMatrix` exercises fresh/upgrade abrupt child exits,
partial writes, pending launch/install fencing, exact rollback, tamper refusal, retry-safe
recovery, real Windows COM shortcut writes and retained-shortcut upgrades. Linux shortcuts
are explicitly inert filesystem fixtures.

## Private runtime validation and operations

Use only owned official files and additional disposable save copies. Preserve the immutable original.
Run CPU-only with no graphics device, no host network, no published management ports, no Docker socket,
2 CPU / 6 GiB RAM / no additional swap / 256 PIDs. Use a persistent named state volume at `/data`.
Set `MOON_SERVER_PASSWORD_FILE=/data/secrets/server-password`, with a protected printable-ASCII
8–128-character password file; do not place passwords in join shortcuts, public docs or command logs.
Use `--restart unless-stopped`, `--stop-timeout 130`, Docker log limits, and monitor Docker health via Zabbix.
The guard latches `/data/control/resource-fault` when disk/log thresholds are violated;
inspect before explicitly clearing a latch. This is not an automatic license to restart faulty worlds.

```
docker exec SERVER /opt/moon/bin/entrypoint status
docker exec SERVER /opt/moon/bin/entrypoint save
docker stop --time 130 SERVER
```

Save waits for a fresh positive completion counter, not process exit alone. Check final stopped state,
exit code, and the newly created `/data/backups` archive. Restart, save again and compare serialized
content against the stopped snapshot, not just health flags. `tests/runtime_save.py` and `tests/soak.py`
are private integration probes; they must only run inside a disposable server. Backups rotate; keep the
archival seed outside writable runtime. Anonymous Steam IDs can change every restart.

## Reversible client preparation (Windows; approved closed-game window only)

Vanilla clients cannot join. Each player needs the matching adapter and an owned authenticated 1.0.7 game.
Do not overwrite a running game, downgrade, log Steam out, or assume a copied EXE isolates LocalLow saves.
The installer validates Steam's actual registered game directory and blocks any running/unknown-path game.
It refuses foreign/changed DLLs, records/checksums prior files, and retains rollback backups.
Before changing the DLL, ownership record, helper, launcher or shortcut, the installer flushes
all prior-byte backups and publishes a validated write-ahead recovery journal. An interrupted
installation or restore fences Install, Shortcut and Launch. Use `-Action Recover` from the
same extracted package to restore exact prior bytes/absence; repeated Recover is a no-op once
finished. Uninstall also resumes a pending recovery, but repeated ordinary Uninstall deliberately
unwinds older successful installations, so use Recover for retry-safe interruption handling.
Do not delete the journal or reinstall over a partial DLL. Corrupted identity/manifest/backup
bytes fail closed without changing targets; retain the backups for operator investigation.
Abrupt-process termination is regression-tested at before/after/partial writes. Flushed files
reduce power-loss risk, but these tests do not claim physical disk/power-failure certification.
Install, uninstall and launch share an exclusive lock. This cannot prevent a user independently opening Steam;
keep the game closed throughout the coordinated operation. No installer changes save files or Steam settings.

From a privately built package, using the registered game directory:

```powershell
./scripts/install-client.ps1 -GamePath 'REGISTERED_GAME_DIRECTORY' -ServerId 'CURRENT_SERVER_ID'
# Explicitly join only when the operator confirms the current ready server:
./scripts/install-client.ps1 -Action Launch -GamePath 'REGISTERED_GAME_DIRECTORY'
# Following server restart, update existing shortcut/record without replacing the DLL:
./scripts/install-client.ps1 -Action Shortcut -GamePath 'REGISTERED_GAME_DIRECTORY' -ServerId 'NEW_CURRENT_ID'
# Safely resume an interrupted operation; repeated Recover changes nothing:
./scripts/install-client.ps1 -Action Recover -GamePath 'REGISTERED_GAME_DIRECTORY'
# Restore the exact previous successful installation (repeat to unwind upgrades):
./scripts/install-client.ps1 -Action Uninstall -GamePath 'REGISTERED_GAME_DIRECTORY'
```

Read a fresh `status` first: ready, fresh heartbeat, expected game hash and world. Obtain the password
privately from the operator, enter it in the adapter prompt; never append it to Steam arguments.
Launch verification checks the actual executable path and loaded version.dll, not merely Steam launch success.
This still does not prove world download or interactive play. Close/relaunch after disconnect or server-ID change.

## Acceptance still requiring real players

Arrange Jeremy plus a friend on distinct genuinely licensed/authenticated accounts. Obtain permission for
both reversible installs and naturally closed games. Capture privately each real successful auth/license callback,
both client-world-bound states, overlapping server authenticated_players >= 2 for at least ten minutes,
mutually visible movement and cleaning, late join, disconnect/rejoin, crew money/build/remove/vehicle/teleport
permissions, then explicit save + final backup + restart + both rejoin with each player's changes retained.
Wrong password, excluded identity, rejected license/ticket and mismatched build must not admit players.
Do not substitute mocks, two processes under one account, server readiness, or synthetic identities.
Older 1.0.5/1.0.6 allowlists are preserved but their real runtime regressions are untested here.

## Distribution

Upstream has no recognized root adapter license. Retain all original attribution/MinHook notices;
a public source fork is not a grant to redistribute modified compiled adapters. No public binary release
is authorized by this candidate. Obtain upstream permission or qualified clarification first.
The private packaging allowlist excludes proprietary game files, saves, Steam account data, secrets and logs.
Independent exact-head review and the genuine player gate remain mandatory before delivery is called complete.
