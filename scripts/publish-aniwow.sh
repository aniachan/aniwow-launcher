#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT/src/Portalkeeper/Portalkeeper.csproj"
DIST="$ROOT/dist"
MODE="${1:-all}"

command -v dotnet >/dev/null 2>&1 || {
    echo "ERROR: dotnet was not found in PATH." >&2
    exit 1
}
command -v zip >/dev/null 2>&1 || {
    echo "ERROR: zip was not found in PATH." >&2
    exit 1
}

case "$MODE" in
    win|linux|all) ;;
    *)
        echo "usage: $0 [win|linux|all]" >&2
        exit 2
        ;;
esac

VERSION="$(dotnet msbuild "$PROJECT" -getProperty:Version)"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.+-][A-Za-z0-9.-]+)?$ ]] || {
    echo "ERROR: invalid project version: $VERSION" >&2
    exit 1
}

mkdir -p "$DIST"

publish_rid() {
    local rid="$1"
    local executable="$2"
    local label="$3"
    local package="$DIST/AniWoW-Launcher-$VERSION-$rid"
    local archive="$DIST/AniWoW-Launcher-$VERSION-$rid.zip"

    rm -rf "$package" "$archive"
    mkdir -p "$package"

    echo "Publishing AniWoW Launcher $VERSION for $rid..."
    dotnet publish "$PROJECT" \
        -c Release \
        -r "$rid" \
        --self-contained true \
        -p:DebugType=None \
        -p:DebugSymbols=false \
        -o "$package"

    [[ -f "$package/$executable" ]] || {
        echo "ERROR: $executable is missing from the publish output." >&2
        exit 1
    }
    if [[ "$rid" == "linux-x64" ]]; then
        stormlib="${STORMLIB_PATH:-}"
        if [[ -z "$stormlib" ]]; then
            for candidate in \
                /usr/lib/x86_64-linux-gnu/libstorm.so.9 \
                /usr/lib/libstorm.so.9; do
                if [[ -f "$candidate" ]]; then
                    stormlib="$candidate"
                    break
                fi
            done
        fi
        [[ -f "$stormlib" ]] || {
            echo "ERROR: StormLib is missing; set STORMLIB_PATH to libstorm.so.9." >&2
            exit 1
        }
        mkdir -p "$package/native"
        cp -L "$stormlib" "$package/native/libstorm.so"
        while read -r soname arrow library rest; do
            case "$soname" in
                libz.so.*|libbz2.so.*|libtomcrypt.so.*|libtommath.so.*|libgmp.so.*)
                    [[ "$arrow" == '=>' && -f "$library" ]] || {
                        echo "ERROR: missing StormLib dependency: $soname" >&2
                        exit 1
                    }
                    cp -L "$library" "$package/native/$soname"
                    ;;
            esac
        done < <(ldd "$stormlib")
        mv "$package/AniWowLauncher" "$package/AniWowLauncher.bin"
        install -m 0755 "$ROOT/scripts/launch-linux-aniwow.sh" "$package/AniWowLauncher"
    fi
    [[ -f "$package/StormLib.dll" || -f "$package/native/libstorm.so" ]] || {
        echo "ERROR: the expected StormLib runtime was not bundled." >&2
        exit 1
    }

    install -m 0644 "$ROOT/config/aniwow.realm.conf" "$package/config/aniwow.realm.conf"
    install -m 0644 "$ROOT/README.md" "$package/README.md"
    install -m 0644 "$ROOT/LICENSE" "$package/LICENSE-PORTALKEEPER"
    install -m 0644 "$ROOT/THIRD_PARTY_NOTICES.md" "$package/THIRD_PARTY_NOTICES.md" 2>/dev/null || true
    find "$package" -type f \( -name '*.pdb' -o -name '*.Development.json' \) -delete

    (
        cd "$DIST"
        zip -qr "$(basename "$archive")" "$(basename "$package")"
    )
    sha256sum "$archive" > "$archive.sha256"
    echo "  $archive"
}

if [[ "$MODE" == "win" || "$MODE" == "all" ]]; then
    publish_rid "win-x64" "AniWowLauncher.exe" "Windows x64"
fi

if [[ "$MODE" == "linux" || "$MODE" == "all" ]]; then
    publish_rid "linux-x64" "AniWowLauncher" "Linux x64"
fi

echo "AniWoW Launcher packages are ready in $DIST."
