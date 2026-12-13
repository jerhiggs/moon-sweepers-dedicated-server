# Moon Sweepers Client Setup — private release candidate

**Private testing only; not a public release. No licensed multiplayer acceptance yet.**
Public redistribution of this modified adapter and adapted scripts is awaiting permission.
Original upstream host-to-player DLL-transfer instructions are acknowledged; they are not
being treated as a blanket modified-public-installer license. Preserve all upstream attribution
and the bundled MinHook/HDE notices. This package adds no new license to third-party code.

## For friends, after permission and independent release approval

1. Install your licensed **Moon Sweepers 1.0.7, Steam build 27085255**, using Steam on
   Windows 10/11 x64. Sign in as your normal Windows user. Close the game naturally.
2. Download the approved `MoonSweepers-Client-Setup.exe` and compare its SHA256 with
   `SHA256SUMS`. This candidate is **unsigned**: a checksum detects changed bytes, not
   publisher identity. Do not disable antivirus or security policy to run it. If Windows
   or your organization's policy blocks it, stop and ask the host for an approved build.
3. Open the EXE normally — **not Run as administrator**. No SDK, compiler, runtime
   download, manual PowerShell command, restart, or logout is needed. It uses Windows'
   built-in Windows PowerShell 5.1 and .NET Framework Windows Forms automatically.
4. Click **Detect Steam** and check the registered location. The default profile is
   **Jeremy’s Moon Sweepers**, with automatic discovery at
   `https://moonsweepers.nocreepers.net/v1/server`. No numeric ID is needed.
5. Click **Install + shortcut**. Read the result. No game starts automatically.
6. When ready, use the desktop **Join Jeremy’s Moon Sweepers** shortcut or click
   **Join now...** and explicitly confirm. Both paths fetch fresh server details every
   time. The shortcut remains functional after deleting the downloaded EXE and its
   temporary extraction. A server-ID change does not require reinstalling.
   Offline, stale, invalid or unavailable discovery produces an error without launching
   an old ID. An advanced manual-ID option is explicitly opt-in, never an outage fallback.
7. Enter the server password only in the adapter's private prompt. It is not embedded in
   this installer, the shortcut, arguments, release notes, or configuration.

Setup never imports, syncs, deletes, or changes saves or Steam Cloud settings. Playing
Moon Sweepers can naturally change your local saves; keep your own normal backups.
The EXE contains no game binaries, Steam account information, saves, or private logs.

## Maintenance and safe refusal

Keep the EXE. **Recover** completes an interrupted transaction back to the exact prior
state. **Uninstall / undo** restores the immediately prior installation (or original
absence); after several upgrades repeat it to unwind older owned installs. Immutable
backups remain available. Setup preserves the existing journaled transaction engine;
it never blindly overwrites a foreign DLL or guesses ownership.

Close any Moon Sweepers process first. Unsupported/missing game files, inaccessible
process identity, a foreign/modified DLL or shortcut, ambiguous real Steam installs,
pending recovery, and a wrong Windows user all refuse safely. Case/slash variants of
the same Steam library are deduplicated. For protected game directories, move the game
using Steam to a user-writable library; do not use another administrator's account.

Windows services, session zero, elevated tokens, and a desktop owned by another user
are refused. No save operations or authentication/license bypass is provided.

## Technical validation boundaries

`--verify-only` verifies all embedded hashes, extracts to a protected temporary directory,
checks written bytes, then removes only its own files without invoking the UI.
`--extract-to <NEW local directory>` is a diagnostic for offline inspection. It refuses
existing directories, network paths, junctions/reparse ancestors, and overly long paths.
Neither mode starts the game. The eight-member payload is fixed at compile time; no
script override or test-fixture bypass is present in the executable.

Hosted Windows tests use inert filesystem/process fixtures, NOT a licensed game session.
Their results never establish player login, admission, joining, or multiplayer correctness.
The exact-EXE automatic-join fixture uses external test-only PowerShell module shims
for the inert GameAssembly identity and adapter-module observation. Real UI events,
registry discovery, desktop identity, filesystem transactions, shortcut execution, TLS,
HTTP transport and response validation are exercised without changing packaged bytes.
Disposable runner-only hosts/trust changes simulate rotation and errors at the fixed
origin; they are never installed on players' PCs or production hosts.
Publication requires the exact source commit, exact tested EXE/checksum, independent review,
redistribution permission, and download/readback verification of a GitHub prerelease.
