# Moon Sweepers Client Setup v0.2.1-client-preview.1

**Experimental, unsigned prerelease for Moon Sweepers 1.1.1. Licensed multiplayer
acceptance has not been completed.** Publication is authorized by this fork's
operator; that authorization is not a new third-party license. The upstream
project and its public release/host-to-player DLL distribution remain attributed.
All existing MinHook/HDE notices are retained. No additional rights to third-party
code or game assets are asserted.

## Install and join

1. Install your licensed **Moon Sweepers 1.1.1, Steam build 27529147**, using Steam on
   Windows 10/11 x64. Sign in as your normal Windows user. Close the game naturally.
2. Download `MoonSweepers-Client-Setup.exe` from the matching prerelease at
   <https://github.com/jerhiggs/moon-sweepers-dedicated-server/releases> and compare
   its SHA256 with `SHA256SUMS`. This EXE is **unsigned**: a checksum detects changed
   bytes, not publisher identity. Do not disable antivirus or security policy to
   run it. If Windows or your organization's policy blocks it, stop and ask the host.
3. Open the EXE normally — **not Run as administrator**. The adapter DLL, scripts,
   setup/join UI and notices are embedded. No SDK, compiler, runtime download,
   manual PowerShell command, restart or logout is needed. It uses Windows' built-in
   Windows PowerShell 5.1 and .NET Framework Windows Forms automatically.
4. Click **Detect Steam** and check the registered location. The existing default
   profile is **Jeremy’s Moon Sweepers**, with automatic server discovery at
   `https://moonsweepers.nocreepers.net/v1/server`. No numeric ID is needed.
5. Click **Install + shortcut**. No game starts automatically.
6. Use the desktop **Join Jeremy’s Moon Sweepers** shortcut or click **Join now...**
   and explicitly confirm. Both paths fetch fresh server details every time.
   The shortcut remains functional after deleting the downloaded EXE and temporary
   extraction. Server-ID changes do not require reinstalling. Offline, stale,
   invalid or unavailable discovery fails without launching an old ID. Advanced
   manual-ID entry is explicitly opt-in, never an outage fallback.
7. Enter the server password only in the adapter's private prompt. It is not embedded
   in this installer, shortcut, arguments, release notes or configuration.

Setup never imports, syncs, deletes or changes saves or Steam Cloud settings.
Playing the game can naturally change local saves; keep your own normal backups.
No game files, Steam account information, saves, passwords or private logs are bundled.

## Maintenance and safe refusal

Keep the EXE. **Recover** completes an interrupted transaction back to the exact
prior state. **Uninstall / undo** restores the immediately prior installation (or
original absence); after multiple upgrades, repeat to unwind older owned installs.
Immutable backups remain. The existing journaled transaction engine is preserved;
setup never blindly overwrites a foreign DLL or guesses ownership.

Close Moon Sweepers first. Unsupported/missing game files, inaccessible process
identity, foreign/modified DLLs or shortcuts, ambiguous Steam installs, pending
recovery and the wrong Windows user refuse safely. Case/slash variants of one
Steam library are deduplicated. For protected directories, move the game with
Steam to a user-writable library; do not use another administrator's account.
Services, session zero and elevated tokens are refused. No save operations or
Steam authentication/license bypass is provided.

## Exact identity and validation boundaries

- GameAssembly SHA256: `f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00`.
- Steam build: `27529147`; game version: `1.1.1`.
- Embedded adapter SHA256: `8d6c66a43b376061d556fd66309e27c4a9e1d53cb486c2244b06c32ad7c19c59`.
- The native source retains the three-argument `MoonSteamLobby.Create` invoke
  and typed detour repair, plus the exact-1.1.1 one-argument `InviteFriends` repair.
  Existing old-build-only belt diagnostics remain disabled
  on 1.1/1.1.1. Steam tickets, license/password admission and client graphics are preserved.

`--verify-only` validates embedded hashes, extracts into a protected temporary
directory, checks the written bytes and removes only its own files without the UI.
`--extract-to <NEW local directory>` supports offline inspection; existing paths,
network paths, junction/reparse ancestors and overly long paths are rejected.
Neither mode starts the game. The eight-member payload is fixed at compile time;
no script override or fixture bypass is present in the EXE. Installation is offline;
joining still requires Steam, the game server and the existing HTTPS discovery service.

Only basic identity, parser/controller, discovery and packaging checks were requested
for this update. The full hosted Windows suite was not run for this candidate.
The retained Windows fixtures use inert game identities and external test-only OS
shims, never modified packaged bytes; they are not Steam/gameplay proof even when run.
No broad gameplay, two-player or soak tests were performed. See
`CLIENT-RELEASE-1.1.1.md` for exact provenance, the build recipe and acceptance limits.
