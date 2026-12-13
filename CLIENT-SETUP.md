# Moon Sweepers FIXED SERVER Setup — temporary private candidate

**Private testing only; not a public release. No licensed multiplayer acceptance yet.**
Public redistribution of this modified adapter and adapted scripts is awaiting permission.
Original upstream host-to-player DLL-transfer instructions are acknowledged; they are not
being treated as a blanket modified-public-installer license. Preserve all upstream attribution
and the bundled MinHook/HDE notices. This package adds no new license to third-party code.

## Private friend candidate, after independent approval

1. Install your licensed **Moon Sweepers 1.0.7, Steam build 27085255**, using Steam on
   Windows 10/11 x64. Sign in as your normal Windows user. Close the game naturally.
2. Download the approved `MoonSweepers-FixedServer-Setup.exe` and compare its SHA256 with
   `SHA256SUMS`. This candidate is **unsigned**: a checksum detects changed bytes, not
   publisher identity. Do not disable antivirus or security policy to run it. If Windows
   or your organization's policy blocks it, stop and ask the host for an approved build.
3. Open the EXE normally — **not Run as administrator**. No SDK, compiler, runtime
   download, manual PowerShell command, restart, or logout is needed. It uses Windows'
   built-in Windows PowerShell 5.1 and .NET Framework Windows Forms automatically.
4. Click **Detect Steam** and check the registered location. The server ID is already
   set to **90299523612184587**; leave it unchanged for this temporary fixed-server build.
   There is NO automatic lookup or runtime HTTPS dependency. After a server restart,
   ask Jeremy for a new candidate or the new ID, then use **Update shortcut**.
5. Click **Install + shortcut**. Read the result. No game starts automatically.
6. When ready, use the desktop **Join Moon Sweepers** shortcut or click **Join now...**
   and explicitly confirm. The setup Join button saves the displayed ID first. Later,
   **Update shortcut** changes the target used by the desktop shortcut.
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
Private candidate delivery requires the exact source commit, tested EXE/checksum, independent
review and LAN download/readback verification. Public binary release remains deferred.
The LAN link is for Jeremy to download at home, then send the file privately to the friend;
friends outside the LAN cannot use that address. Real multiplayer remains unverified.

This fixed candidate refuses relocation of an existing owned shortcut before changing
installation files. Use the original setup to uninstall a differently located/automatic
profile first. Same-location owned upgrades, Update shortcut, Recover and Uninstall
retain their existing reversible behavior. Do not manually delete ownership records.
