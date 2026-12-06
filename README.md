# AniWoW Launcher

A Battle.net-inspired navy, steel, cyan and gold Windows-first desktop launcher
for the AniWoW Wrath of the Lich King 3.3.5a realm. It is adapted from the
MIT-licensed Portalkeeper project and keeps its client validation, realm
configuration, addon management and hash-checked patch installation.

Apple Silicon Macs use a separate native app derived from the GPLv3
[WoWSilicon](https://github.com/WoWSilicon/WoWSilicon) project. WoW 3.3.5a is
a 32-bit Windows client, so the Mac app bundles WoWSilicon's Wine,
RosettaX87 and D9VK/Metal runtime rather than relying on stock Rosetta alone.
It includes AniWoW branding, resumable client download, macOS Keychain login,
Project Reforged content and the same optional addon selection. The source is
under `macos/AniWoWSilicon` and retains its GPLv3 license.

The Windows/Linux launcher uses one main card and a guided three-stage flow:
**Account**, **Client**, then **Play**. Progress, install actions and repair are
shown in context rather than spread across separate dashboard cards.

The native Mac launcher uses a compact Battle.net-style layout with integrated
macOS traffic lights and AniWoW's catgirl crest. Account entry appears inside
the launcher before the game page; Project Reforged and addon choices live on
an in-window Game Options page. Downloads show speed and estimated time
remaining. Mods and Addons remain unavailable until the client is installed,
then use the automatically selected client directory.

After sign-in, the launcher automatically synchronizes selected realm extras.
The **Extras** screen provides independent toggles for Project Reforged and the
optional DBM, Mapster, Bagnon and AtlasLoot addons. Project Reforged installs
its full current component set from the project's official distribution URLs:
resumable, SHA-256 verified MPQs plus DXVK, LuxVelum, Lexara fonts, additional
light shaders and the St0ny Reforged executable preset. A first install is
about 18.65 GiB. Launcher-managed originals are backed up before replacement
and restored when Project Reforged is switched off.

On every launch, it checks the public AniWoW manifest first. When a newer
release is available, it downloads the release ZIP, verifies its SHA-256,
starts a temporary updater, replaces the launcher directory after the current
process exits, and restarts the updated launcher. A failed check falls through
to the installed launcher, and the previous directory is retained beside it
for recovery.

Discord Rich Presence appears as **Playing AniWoW** when the realm supplies a
Discord application ID and the Discord desktop client is running. It displays
the current launcher/game stage, never the player's account name or password,
and can be disabled in Settings. `DiscordLargeImageKey` optionally points to an
asset uploaded under the Discord application.

## Player flow

1. Run `AniWowLauncher.exe`.
2. Choose **Download from AniWoW** and select an install folder.
3. The launcher resumes the archive download, verifies its configured SHA-256,
   extracts it safely and validates build 12340.
4. Enter the same account username and game password created on the website.
5. Select **Play AniWoW**. The launcher prepares the realm configuration,
   installs the selected extras and required managed content, then signs in to
   World of Warcraft.

The 17.7 GB archive is kept resumable as a `.part` file. A verified archive is
removed after successful extraction. Passwords use Windows DPAPI; Linux uses
the desktop secret service through `secret-tool`. Without a secure credential
service, the game can still sign in but the password is not saved.

## Build

Install the .NET 10 SDK, then run:

```bash
./scripts/publish-aniwow.sh win
```

Use `linux` or `all` for the native Linux build. Windows packages are
self-contained and require no separate .NET installation. The included
`config/aniwow.realm.conf` carries the public AniWoW realm and client archive
metadata.

The Apple Silicon app is built only on macOS:

```bash
cd macos/AniWoWSilicon
make dmg
```

Release CI restores the pinned WoWSilicon Wine runtime, runs the Swift test
suite and produces a signed Sparkle appcast alongside the `.dmg`.

## Security and ownership

- Client archives are accepted only from HTTP(S), size-checked when pinned and
  SHA-256 verified before extraction.
- ZIP paths and symbolic links are rejected outside the selected install root.
- Managed patches use the upstream staging, hash verification, ownership and
  backup rules.
- Account passwords are never written to launcher settings, status text or
  logs. They are passed to the game only as its supported launch arguments.
- World of Warcraft remains Blizzard Entertainment's copyright. This project
  contains no Blizzard game client files.
