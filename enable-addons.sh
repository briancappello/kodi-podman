#!/bin/bash
# Enable a Kodi addon and all its dependencies via JSON-RPC.
# Waits for Kodi to be ready, then recursively enables deps.
#
# Usage: ./enable-addons.sh <container_name> <addons_dir> [addon_id ...]

set -euo pipefail

CONTAINER="${1:?Usage: $0 <container_name> <addons_dir> [addon_id ...]}"
ADDONS_DIR="${2:?Usage: $0 <container_name> <addons_dir> [addon_id ...]}"
shift 2
ADDON_IDS=("$@")

JSONRPC="http://localhost:8080/jsonrpc"

declare -A VISITED

wait_for_kodi() {
    local attempts=0
    local max=30
    echo -n "Waiting for Kodi API"
    while [ $attempts -lt $max ]; do
        if podman exec "$CONTAINER" curl -sf -X POST -H "Content-Type: application/json" \
            -d '{"jsonrpc":"2.0","method":"JSONRPC.Ping","id":1}' \
            "$JSONRPC" >/dev/null 2>&1; then
            echo " ready"
            return 0
        fi
        echo -n "."
        sleep 1
        attempts=$((attempts + 1))
    done
    echo " timeout"
    return 1
}

enable_addon() {
    local addon_id="$1"
    podman exec "$CONTAINER" curl -sf -X POST -H "Content-Type: application/json" \
        -d "{\"jsonrpc\":\"2.0\",\"method\":\"Addons.SetAddonEnabled\",\"params\":{\"addonid\":\"$addon_id\",\"enabled\":true},\"id\":1}" \
        "$JSONRPC" >/dev/null 2>&1
}

enable_with_deps() {
    local addon_xml="$1"
    local deps
    deps=$(grep '<import addon="' "$addon_xml" \
        | sed -n 's/.*addon="\([^"]*\)".*/\1/p' \
        | grep -v '^xbmc\.' || true)

    local dep
    for dep in $deps; do
        [[ -n "${VISITED[$dep]:-}" ]] && continue

        local dep_xml="$ADDONS_DIR/$dep/addon.xml"
        if [[ -f "$dep_xml" ]]; then
            VISITED[$dep]=1
            # Recurse first so deps of deps are enabled before parents
            enable_with_deps "$dep_xml"
            enable_addon "$dep"
            echo "  Enabled $dep"
        fi
    done
}

wait_for_kodi

for addon_id in "${ADDON_IDS[@]}"; do
    addon_xml=""
    for path in "$ADDONS_DIR/$addon_id/addon.xml" "./$addon_id/addon.xml"; do
        if [[ -f "$path" ]]; then
            addon_xml="$path"
            break
        fi
    done

    if [[ -z "$addon_xml" ]]; then
        echo "WARNING: addon.xml not found for $addon_id, skipping"
        continue
    fi

    echo "Enabling $addon_id and dependencies ..."
    enable_with_deps "$addon_xml"
    enable_addon "$addon_id"
    echo "  Enabled $addon_id"
done

echo "Done."
