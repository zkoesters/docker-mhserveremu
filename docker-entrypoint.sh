#!/usr/bin/env bash
# docker-entrypoint.sh — Generate Config.ini, then exec the CMD.
#
# Config.ini is built by mhserveremu-config from upstream's shipped Config.ini,
# the image defaults, an optional user override file, and environment
# variables (MHSE__<Section>__<Key>, plus deprecated aliases). Env wins.

set -Eeo pipefail

SHARE_DIRECTORY="/usr/share/mhserveremu"
CONFIG_DIRECTORY="${MHSERVEREMU_CONFIG_DIRECTORY:-/run/mhserveremu/config}"
RUNTIME_DIRECTORY="${MHSERVEREMU_RUNTIME_DIRECTORY:-/data/runtime}"
CONFIG_OUTPUT_PATH="${CONFIG_DIRECTORY}/Config.ini"
RUNTIME_OVERRIDE_PATH="${CONFIG_DIRECTORY}/ConfigOverride.ini"
USER_OVERRIDE_PATH="${MHSERVEREMU_CONFIG_OVERRIDE_FILE:-/data/ConfigOverride.ini}"

export MHSERVEREMU_CONFIG_DIRECTORY="$CONFIG_DIRECTORY"
export MHSERVEREMU_RUNTIME_DIRECTORY="$RUNTIME_DIRECTORY"

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

install -d -m 0700 "$CONFIG_DIRECTORY" "$RUNTIME_DIRECTORY"

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT

# ── Resolve the user override file ─────────────────────────────────────────

layers=("${SHARE_DIRECTORY}/Config.image-defaults.ini")

if [ -e "$USER_OVERRIDE_PATH" ]; then
    layers+=("$USER_OVERRIDE_PATH")
elif [ -s "$RUNTIME_OVERRIDE_PATH" ]; then
    # Older images let users edit ConfigOverride.ini in the config directory.
    # Copy it aside: it is truncated below.
    printf 'Warning: %s is deprecated; move it to %s\n' \
        "$RUNTIME_OVERRIDE_PATH" "$USER_OVERRIDE_PATH" >&2
    cp "$RUNTIME_OVERRIDE_PATH" "$work_dir/legacy-override.ini"
    layers+=("$work_dir/legacy-override.ini")
fi

# ── Generate Config.ini ────────────────────────────────────────────────────

mhserveremu-config "$CONFIG_OUTPUT_PATH" "${SHARE_DIRECTORY}/Config.upstream.ini" "${layers[@]}"
chmod 0600 "$CONFIG_OUTPUT_PATH"

# Upstream applies ConfigOverride.ini after Config.ini; keep it empty so it can
# never take precedence over environment variables. Everything is already
# merged into Config.ini above.
if [ -e "$RUNTIME_OVERRIDE_PATH" ] && [ ! -w "$RUNTIME_OVERRIDE_PATH" ]; then
    # e.g. a read-only bind mount from an older setup; its values are already
    # merged, but the server will also re-apply them after Config.ini.
    printf 'Warning: %s is read-only; its values will take precedence over environment variables\n' \
        "$RUNTIME_OVERRIDE_PATH" >&2
else
    : > "$RUNTIME_OVERRIDE_PATH"
    chmod 0600 "$RUNTIME_OVERRIDE_PATH" || die "ConfigOverride.ini must allow owner-only permissions"
fi

exec "$@"
