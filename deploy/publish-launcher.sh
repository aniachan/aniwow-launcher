#!/usr/bin/env bash
# Refresh AniWoW launcher metadata from the already-installed release package.
# The launcher itself is built from aniachan/aniwow-launcher releases.
set -euo pipefail

readonly PANEL=/opt/wotlk/panel
readonly PACKAGE="$PANEL/downloads/AniWoW-Launcher.zip"
readonly REALM_CONFIG="$PANEL/downloads/aniwow.realm.conf"
readonly MANIFEST="$PANEL/downloads/launcher.json"

[[ -s "$PACKAGE" ]] || { echo "Missing launcher package: $PACKAGE" >&2; exit 1; }
[[ -s "$REALM_CONFIG" ]] || { echo "Missing realm configuration: $REALM_CONFIG" >&2; exit 1; }

version="$(sed -n 's/^MinimumVersion=//p' "$REALM_CONFIG" | head -n 1)"
sha256="$(sha256sum "$PACKAGE" | awk '{print $1}')"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

python3 - "$version" "$sha256" > "$work/launcher.json" <<'PY'
import json
import sys
from pathlib import Path

version, sha256 = sys.argv[1:3]
path = Path("/opt/wotlk/panel/downloads/launcher.json")
try:
    manifest = json.loads(path.read_text())
except (FileNotFoundError, json.JSONDecodeError):
    manifest = {}

manifest.update({
    "name": "AniWoW Launcher",
    "version": version,
    "sha256": sha256,
    "launcherFile": "AniWoW-Launcher.zip",
    "realm": "wow.nyania.eu:3724",
    "world": "wow.nyania.eu:8085",
    "panel": "https://wow.nyania.eu:8444",
    "realmConfig": "https://wow.nyania.eu:8444/downloads/aniwow.realm.conf",
    "client": "World of Warcraft 3.3.5a build 12340 (enUS)",
    "clientDownload": "https://wow.nyania.eu:8444/downloads/WoW-3.3.5.12340-enUS-client.zip",
})
print(json.dumps(manifest, indent=2) + "\n", end="")
PY

sudo install -m 0644 "$work/launcher.json" "$MANIFEST"
for stale in AniWoW-Launcher.exe aniwow-launcher-linux WotLK5Launcher.exe WotLK5Launcher.zip wotlk5-launcher-linux; do
    if sudo test -e "$PANEL/downloads/$stale"; then
        sudo unlink "$PANEL/downloads/$stale"
    fi
done

echo "Published AniWoW Launcher $version ($sha256)."
