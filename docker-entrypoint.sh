#!/usr/bin/env bash
# docker-entrypoint.sh — Generate Config.ini, then exec the CMD.
#
# Config.ini is built by mhserveremu-config from upstream's shipped Config.ini,
# the image defaults, an optional user override file, and environment
# variables (MHSE__<Section>__<Key>, plus deprecated aliases). Env wins.

set -Eeo pipefail

# MHSERVEREMU_SHARE_DIRECTORY is internal: it lets test/unit/run.sh run this
# script outside the image.
SHARE_DIRECTORY="${MHSERVEREMU_SHARE_DIRECTORY:-/usr/share/mhserveremu}"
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

# ── Resolve the user override file ─────────────────────────────────────────

layers=("${SHARE_DIRECTORY}/Config.image-defaults.ini")

if [ -e "$USER_OVERRIDE_PATH" ]; then
    # A host file that doesn't exist is mounted as a directory; say so rather
    # than silently skipping the user's settings.
    [ -f "$USER_OVERRIDE_PATH" ] || die "$USER_OVERRIDE_PATH is not a regular file"
    layers+=("$USER_OVERRIDE_PATH")
elif [ -n "${MHSERVEREMU_CONFIG_OVERRIDE_FILE:-}" ]; then
    die "MHSERVEREMU_CONFIG_OVERRIDE_FILE is set, but $USER_OVERRIDE_PATH does not exist"
fi

# Older images let users edit ConfigOverride.ini in the config directory. The
# server applies that file after Config.ini, so a non-empty one is never
# modified here: it is the user's file. It is merged (when no override file
# exists in the new location) and the user is told to move it.
if [ -s "$RUNTIME_OVERRIDE_PATH" ]; then
    if [ "${#layers[@]}" -eq 1 ]; then
        layers+=("$RUNTIME_OVERRIDE_PATH")
    fi
    printf 'Warning: %s is deprecated and overrides environment variables; move it to %s\n' \
        "$RUNTIME_OVERRIDE_PATH" "$USER_OVERRIDE_PATH" >&2
fi

# ── Generate Config.ini ────────────────────────────────────────────────────

mhserveremu-config "$CONFIG_OUTPUT_PATH" "${SHARE_DIRECTORY}/Config.upstream.ini" "${layers[@]}"
chmod 0600 "$CONFIG_OUTPUT_PATH"

# Upstream reads ConfigOverride.ini after Config.ini and creates it if
# missing; create it empty here so it adds nothing on top of Config.ini.
if [ ! -e "$RUNTIME_OVERRIDE_PATH" ]; then
    install -m 0600 /dev/null "$RUNTIME_OVERRIDE_PATH"
fi

exec "$@"
