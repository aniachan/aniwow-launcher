# Third-party notices

AniWoW Launcher is adapted from **Portalkeeper** by Kevin Smith:

- Upstream: https://github.com/Hisha/Portalkeeper
- Base revision: `09703e8c8ad4680bafee865312c0615d3bb51c89`
- License: MIT, reproduced in `LICENSE`

AniWoW-specific additions include the full-client download and extraction flow,
remembered game credentials, launch arguments and branded visual assets.

The upstream project includes bundled native StormLib artifacts and uses the
Avalonia UI framework. Their own license notices are retained in release
packages.

The Apple Silicon launcher under `macos/AniWoWSilicon` is derived from
**WoWSilicon**:

- Upstream: https://github.com/WoWSilicon/WoWSilicon
- Base release: `v3.2.2`
- License: GNU GPL version 3, reproduced in
  `macos/AniWoWSilicon/LICENSE`

The Mac bundle includes WoWSilicon's corresponding GPL-licensed Wine runtime,
RosettaX87 helpers, DXVK/D9VK resources and game-patching resources. The
AniWoW modifications and complete source are available in this repository.
