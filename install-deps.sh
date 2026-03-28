#!/bin/bash
# Install Kodi addon dependencies from the official repository.
# Reads <requires> from each addon's addon.xml, downloads missing
# script.module.* dependencies, and recurses into their deps.
#
# Usage: ./install-deps.sh <addons_dir> <kodi_version> [addon_id ...]

set -euo pipefail

ADDONS_DIR="${1:?Usage: $0 <addons_dir> <kodi_version> [addon_id ...]}"
KODI_VERSION="${2:?Usage: $0 <addons_dir> <kodi_version> [addon_id ...]}"
shift 2
ADDON_IDS=("$@")

MIRROR="https://mirrors.kodi.tv/addons/${KODI_VERSION,,}"

declare -A VISITED

install_deps() {
    local addon_xml="$1"
    local deps
    deps=$(grep '<import addon="' "$addon_xml" \
        | sed -n 's/.*addon="\([^"]*\)".*/\1/p' \
        | grep -v '^xbmc\.' || true)

    local dep
    for dep in $deps; do
        if [[ -d "$ADDONS_DIR/$dep" ]] || [[ -n "${VISITED[$dep]:-}" ]]; then
            continue
        fi
        VISITED[$dep]=1

        echo "Installing $dep ..."

        local zip
        zip=$(curl -sL "$MIRROR/$dep/" \
            | grep -oP 'href="\K[^"]*\.zip' \
            | sort -V | tail -1)

        if [[ -z "$zip" ]]; then
            echo "  WARNING: $dep not found on mirror, skipping"
            continue
        fi

        curl -sL "$MIRROR/$dep/$zip" -o "/tmp/$zip"
        unzip -qo "/tmp/$zip" -d "$ADDONS_DIR"
        rm -f "/tmp/$zip"
        echo "  Installed $dep"

        if [[ -f "$ADDONS_DIR/$dep/addon.xml" ]]; then
            install_deps "$ADDONS_DIR/$dep/addon.xml"
        fi
    done
}

for addon_id in "${ADDON_IDS[@]}"; do
    addon_xml=""
    for path in "$ADDONS_DIR/$addon_id/addon.xml" "./$addon_id/addon.xml"; do
        if [[ -f "$path" ]]; then
            addon_xml="$path"
            break
        fi
    done

    if [[ -z "$addon_xml" ]]; then
        echo "ERROR: addon.xml not found for $addon_id"
        exit 1
    fi

    echo "Resolving dependencies for $addon_id ..."
    install_deps "$addon_xml"
done

echo "Done."
