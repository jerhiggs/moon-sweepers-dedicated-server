# Moon Sweepers native server and client module

This Windows x64 `version.dll` forwards the system VERSION API and, when enabled,
adapts the owned game to an anonymous Steam GameServer host or direct-connect
client. It contains our adapter code and MinHook, without game binaries, accounts,
or copied game source. Runtime methods and fields are resolved through IL2CPP.

Current client preview: exact Moon Sweepers **1.1.1 / Steam build 27529147**,
in explicit client-join mode. Dedicated 1.1.1 mode additionally requires
`MOON_EXPERIMENTAL_BUILD=27529147`. This is experimental, not multiplayer acceptance.
The older 1.0.5/1.0.6/1.0.7/1.1 identities remain available for their existing modes;
1.1 dedicated mode still requires its own `MOON_EXPERIMENTAL_BUILD=27483193`.
The import and client installation tools reject a different GameAssembly hash.
Both players still need their own Steam accounts and game licenses. The server
uses Valve's anonymous GameServer login and consumes no playing account.

For the exact pinned client-release DLL and toolchain, use the recipe in
[CLIENT-RELEASE-1.1.1.md](../CLIENT-RELEASE-1.1.1.md). Native translation units were
copied from the isolated matching native candidate; the 60-FPS change and old-build
diagnostic modules remain. Fixed-RVA diagnostics remain disabled on 1.1/1.1.1;
both the lobby Create invoke and typed hook select the three-argument signature.

For a generic source build (not guaranteed byte-identical to the release DLL),
run from the repository root with Linux Docker:

```sh
docker build -f native/Dockerfile.build --output native/out native
```

MinHook is pinned to commit `c3fcafdc10146beb5919319d0683e44e3c30d537`.
Its license is exported beside the DLL. The image build compiles the same sources.
Never replace a different mod's `version.dll`; the client installer checks this.

Server opt-in is `MOON_DEDICATED=1` or `-moon-dedicated`. The Docker runtime also
sets `MOON_HOST=1` and uses `-batchmode -nographics -moon-headless`.
CPU progress, world simulation, and saves remain active. GPU-only progress texture
operations and menu rendering are suppressed. No GPU device is mounted.

Client opt-in is `-moon-connect SERVER_STEAM_ID` (or `MOON_CONNECT`). Launch through
Steam normally. Client graphics and normal Steam authentication remain enabled.
The adapter obtains a genuine session ticket, and the server requires successful
Steam ticket validation and a Moon Sweepers license before admitting the player.
`MOON_SERVER_PASSWORD` supplies the required shared join password; clients prompt
for it before requesting admission. Passwords stay out of logs and launch arguments.
An empty `MOON_ALLOWED_STEAM_IDS` allows licensed players with the password; a
nonempty value adds a player filter. Server and clients must use the same release
(protocol v2).

The host defaults to save slot 1; `MOON_SLOT` or `-moon-slot` selects 1-5.
The ordinary game save directory is retained within the persistent Wine prefix.
The module reports a world ready only after CPU initialization has completed and
the crew session is bound to that same world.

`MOON_HOST_LOG`, `MOON_HOST_STATE`, and `MOON_HOST_COMMAND` select the log, atomic
JSON heartbeat, and command-file paths. Default filenames beside the game are
`moon-host.log`, `moon-host-state.json`, and `moon-host-command.txt`.
A command file containing `save` invokes the game's complete-strokes save and
waits for its task. `stop` saves first, shuts down networking, and requests the
game's normal quit. Save failure/cancellation/90-second timeout is reported.
Docker's runner allows additional time for process exit before forced cleanup.

The normal game autosave remains enabled. Back up the persistent volume while
stopped. A health check verifies both ready state and a recent heartbeat; it does
not establish that a remote player has joined. See the root installation guide
for the current multiplayer verification status.

After a game update, `MOON_DUMP_METHODS=1` logs the managed signatures of
MoonSteamLobby, MoonCrewAccess, MoonCrewSession and MoonCrewBans to the host log,
which helps to find new peer checks or changed methods. `MOON_DUMP_CLASSES` replaces
that list with comma-separated class names from the `MoonCleaners` namespace.

`MOON_STEAM_TOKEN` (optional) logs the server on with a Game Server Login Token for
app 5335510 instead of anonymously, so the server Steam ID stays the same across
restarts. Player clients accept both anonymous and persistent server IDs.

1.0.6 added two peer filters, `MoonSteamLobby.CanExchangeWith` and
`MoonCrewSession.FromMember`, that drop game messages from anyone who is not a
Steam lobby member. Both are answered from the adapter's authenticated roster,
like `IsMember`; they are hooked only when present.

With no opt-in, or in processes other than MoonSweepers.exe, the DLL only forwards
VERSION exports. Removing an owned installation disables the module. This is an
unofficial experimental adapter and must be revalidated after a game update.
