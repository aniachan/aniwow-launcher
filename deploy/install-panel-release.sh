#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "usage: $0 --url WINDOWS_ZIP_URL --sha256 SHA256 --linux-url LINUX_ZIP_URL --linux-sha256 SHA256 --mac-url DMG_URL --mac-sha256 SHA256 --mac-appcast-url XML_URL --mac-appcast-sha256 SHA256 --config REALM_CONF" >&2
    exit 2
}

release_url=""
expected_sha256=""
linux_release_url=""
linux_expected_sha256=""
mac_release_url=""
mac_expected_sha256=""
mac_appcast_url=""
mac_appcast_expected_sha256=""
realm_config=""
while (($#)); do
    case "$1" in
        --url) release_url="${2:-}"; shift 2 ;;
        --sha256) expected_sha256="${2:-}"; shift 2 ;;
        --linux-url) linux_release_url="${2:-}"; shift 2 ;;
        --linux-sha256) linux_expected_sha256="${2:-}"; shift 2 ;;
        --mac-url) mac_release_url="${2:-}"; shift 2 ;;
        --mac-sha256) mac_expected_sha256="${2:-}"; shift 2 ;;
        --mac-appcast-url) mac_appcast_url="${2:-}"; shift 2 ;;
        --mac-appcast-sha256) mac_appcast_expected_sha256="${2:-}"; shift 2 ;;
        --config) realm_config="${2:-}"; shift 2 ;;
        *) usage ;;
    esac
done

[[ "$release_url" =~ ^https://github\.com/aniachan/aniwow-launcher/releases/ ]] || {
    echo "ERROR: release URL must come from the AniWoW launcher GitHub releases." >&2
    exit 1
}
[[ "$expected_sha256" =~ ^[0-9a-fA-F]{64}$ ]] || {
    echo "ERROR: a pinned Windows ZIP SHA-256 is required." >&2
    exit 1
}
[[ "$linux_release_url" =~ ^https://github\.com/aniachan/aniwow-launcher/releases/ ]] || {
    echo "ERROR: Linux release URL must come from the AniWoW launcher GitHub releases." >&2
    exit 1
}
[[ "$linux_expected_sha256" =~ ^[0-9a-fA-F]{64}$ ]] || {
    echo "ERROR: a pinned Linux ZIP SHA-256 is required." >&2
    exit 1
}
if [[ -n "$mac_release_url$mac_expected_sha256$mac_appcast_url$mac_appcast_expected_sha256" ]]; then
    [[ "$mac_release_url" =~ ^https://github\.com/aniachan/aniwow-launcher/releases/ ]] || {
        echo "ERROR: macOS DMG URL must come from the AniWoW launcher GitHub releases." >&2
        exit 1
    }
    [[ "$mac_expected_sha256" =~ ^[0-9a-fA-F]{64}$ ]] || {
        echo "ERROR: a pinned macOS DMG SHA-256 is required." >&2
        exit 1
    }
    [[ "$mac_appcast_url" =~ ^https://github\.com/aniachan/aniwow-launcher/releases/ ]] || {
        echo "ERROR: macOS appcast URL must come from the AniWoW launcher GitHub releases." >&2
        exit 1
    }
    [[ "$mac_appcast_expected_sha256" =~ ^[0-9a-fA-F]{64}$ ]] || {
        echo "ERROR: a pinned macOS appcast SHA-256 is required." >&2
        exit 1
    }
fi
[[ -f "$realm_config" ]] || {
    echo "ERROR: realm configuration not found: $realm_config" >&2
    exit 1
}
[[ -d /opt/wotlk/panel/downloads ]] || {
    echo "ERROR: AniWoW panel download path is unavailable." >&2
    exit 1
}

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
windows_archive="$work/AniWoW-Launcher-win-x64.zip"
linux_archive="$work/AniWoW-Launcher-linux-x64.zip"
archive="$work/AniWoW-Launcher.zip"
mac_archive="$work/AniWowLauncher.dmg"
mac_appcast="$work/macos-appcast.xml"

curl -fL --retry 3 --retry-delay 2 "$release_url" -o "$windows_archive"
echo "$expected_sha256  $windows_archive" | sha256sum -c -
unzip -tq "$windows_archive" >/dev/null
curl -fL --retry 3 --retry-delay 2 "$linux_release_url" -o "$linux_archive"
echo "$linux_expected_sha256  $linux_archive" | sha256sum -c -
unzip -tq "$linux_archive" >/dev/null
if [[ -n "$mac_release_url" ]]; then
    curl -fL --retry 3 --retry-delay 2 "$mac_release_url" -o "$mac_archive"
    echo "$mac_expected_sha256  $mac_archive" | sha256sum -c -
    curl -fL --retry 3 --retry-delay 2 "$mac_appcast_url" -o "$mac_appcast"
    echo "$mac_appcast_expected_sha256  $mac_appcast" | sha256sum -c -
    grep -q '<rss' "$mac_appcast" || {
        echo "ERROR: downloaded macOS appcast is not a Sparkle feed." >&2
        exit 1
    }
fi

for launcher_archive in "$windows_archive" "$linux_archive"; do
    while IFS= read -r entry; do
        case "$entry" in
            /*|*\\*|../*|*/../*|*/..) echo "ERROR: unsafe ZIP entry in $(basename "$launcher_archive"): $entry" >&2; exit 1 ;;
        esac
    done < <(unzip -Z1 "$launcher_archive")
done

# Keep one universal public download for the website and older launchers. The
# updater selects the executable for its own operating system after extraction.
python3 - "$windows_archive" "$linux_archive" "$archive" <<'PY'
import sys
import zipfile

windows_archive, linux_archive, universal_archive = sys.argv[1:4]
with zipfile.ZipFile(universal_archive, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as destination:
    for source_path in (windows_archive, linux_archive):
        with zipfile.ZipFile(source_path) as source:
            for entry in source.infolist():
                destination.writestr(entry, source.read(entry.filename))
PY
unzip -tq "$archive" >/dev/null

version="$(unzip -p "$windows_archive" '*/config/aniwow.realm.conf' |
    sed -n 's/^MinimumVersion=//p' | head -n 1)"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
    echo "ERROR: release package has no valid MinimumVersion." >&2
    exit 1
}

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
backup="/var/backups/wotlk/launcher-$stamp"
sudo install -d -m 0700 "$backup"
for file in downloads/AniWoW-Launcher.zip downloads/AniWoW-Launcher-win-x64.zip \
            downloads/AniWoW-Launcher.exe \
            downloads/AniWoW-Launcher-linux-x64.zip downloads/AniWoW-Launcher-macOS-arm64.dmg \
            "downloads/AniWowLauncher-$version.dmg" \
            downloads/macos-appcast.xml downloads/aniwow-launcher-linux downloads/launcher.json \
            downloads/aniwow.realm.conf downloads/LAUNCHER-README.txt; do
    if sudo test -e "/opt/wotlk/panel/$file"; then
        sudo cp -a "/opt/wotlk/panel/$file" "$backup/"
    fi
done

sudo install -m 0644 "$archive" /opt/wotlk/panel/downloads/AniWoW-Launcher.zip
sudo install -m 0644 "$windows_archive" /opt/wotlk/panel/downloads/AniWoW-Launcher-win-x64.zip
sudo install -m 0644 "$linux_archive" /opt/wotlk/panel/downloads/AniWoW-Launcher-linux-x64.zip
if [[ -n "$mac_release_url" ]]; then
    sudo install -m 0644 "$mac_archive" /opt/wotlk/panel/downloads/AniWoW-Launcher-macOS-arm64.dmg
    sudo install -m 0644 "$mac_archive" "/opt/wotlk/panel/downloads/AniWowLauncher-$version.dmg"
    sudo install -m 0644 "$mac_appcast" /opt/wotlk/panel/downloads/macos-appcast.xml
fi
sudo install -m 0644 "$realm_config" /opt/wotlk/panel/downloads/aniwow.realm.conf
sudo install -m 0644 /dev/null /opt/wotlk/panel/downloads/LAUNCHER-README.txt
sudo unzip -p "$windows_archive" '*/README.md' > "$work/README.md"
sudo install -m 0644 "$work/README.md" /opt/wotlk/panel/downloads/LAUNCHER-README.txt

launcher_sha256="$(sha256sum "$archive" | awk '{print $1}')"
windows_launcher_sha256="$(sha256sum "$windows_archive" | awk '{print $1}')"
linux_launcher_sha256="$(sha256sum "$linux_archive" | awk '{print $1}')"
mac_launcher_sha256=""
mac_appcast_sha256=""
if [[ -n "$mac_release_url" ]]; then
    mac_launcher_sha256="$(sha256sum "$mac_archive" | awk '{print $1}')"
    mac_appcast_sha256="$(sha256sum "$mac_appcast" | awk '{print $1}')"
fi
python3 - "$version" "$launcher_sha256" "$windows_launcher_sha256" "$linux_launcher_sha256" "$mac_launcher_sha256" "$mac_appcast_sha256" > "$work/launcher.json" <<'PY'
import json
import sys
from pathlib import Path

version, sha256, windows_sha256, linux_sha256, mac_sha256, appcast_sha256 = sys.argv[1:7]
manifest_path = Path("/opt/wotlk/panel/downloads/launcher.json")
try:
    manifest = json.loads(manifest_path.read_text())
except (FileNotFoundError, json.JSONDecodeError):
    manifest = {}

manifest.update({
    "name": "AniWoW Launcher",
    "version": version,
    "sha256": sha256,
    "launcherFile": "AniWoW-Launcher.zip",
    "launcherFiles": {
        "win-x64": {
            "file": "AniWoW-Launcher-win-x64.zip",
            "sha256": windows_sha256,
        },
        "linux-x64": {
            "file": "AniWoW-Launcher-linux-x64.zip",
            "sha256": linux_sha256,
        },
    },
    "realm": "wow.nyania.eu:3724",
    "world": "wow.nyania.eu:8085",
    "panel": "https://wow.nyania.eu:8444",
    "realmConfig": "https://wow.nyania.eu:8444/downloads/aniwow.realm.conf",
    "client": "World of Warcraft 3.3.5a build 12340 (enUS)",
    "clientDownload": "https://wow.nyania.eu:8444/downloads/WoW-3.3.5.12340-enUS-client.zip",
})
if mac_sha256:
    manifest["launcherFiles"]["macos-arm64"] = {
        "file": "AniWoW-Launcher-macOS-arm64.dmg",
        "sha256": mac_sha256,
        "kind": "dmg",
    }
    manifest["macosAppcast"] = {
        "file": "macos-appcast.xml",
        "sha256": appcast_sha256,
    }
print(json.dumps(manifest, indent=2) + "\n", end="")
PY
sudo install -m 0644 "$work/launcher.json" /opt/wotlk/panel/downloads/launcher.json

# The new launcher is a folder-based native package. Retire obsolete raw Go
# binaries after they have been copied into the recovery directory above.
for stale in AniWoW-Launcher.exe aniwow-launcher-linux; do
    if sudo test -e "/opt/wotlk/panel/downloads/$stale"; then
        sudo unlink "/opt/wotlk/panel/downloads/$stale"
    fi
done
if sudo test -e /opt/wotlk/panel/dist/AniWoW-Launcher.exe; then
    sudo unlink /opt/wotlk/panel/dist/AniWoW-Launcher.exe
fi
if sudo test -e /opt/wotlk/panel/dist/aniwow-launcher-linux; then
    sudo unlink /opt/wotlk/panel/dist/aniwow-launcher-linux
fi
if sudo test -d /opt/wotlk/panel/launcher; then
    sudo mv /opt/wotlk/panel/launcher "$backup/old-launcher-source"
fi
sudo install -m 0755 "$(dirname "$0")/publish-launcher.sh" /opt/wotlk/panel/publish-launcher.sh

echo "Installed AniWoW Launcher $version."
echo "Universal SHA-256: $launcher_sha256"
echo "Windows SHA-256: $windows_launcher_sha256"
echo "Linux SHA-256: $linux_launcher_sha256"
if [[ -n "$mac_launcher_sha256" ]]; then
    echo "macOS SHA-256: $mac_launcher_sha256"
    echo "macOS appcast SHA-256: $mac_appcast_sha256"
fi
echo "Recovery copy: $backup"
