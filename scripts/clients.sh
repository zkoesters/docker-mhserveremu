#!/usr/bin/env bash
# clients.sh — The game clients this image can be built for.
#
# Single source of truth for the Dockerfiles (build configuration), the
# Makefile (local tag suffix) and CI (build matrices). Add or change clients
# here only.
#
# Usage:
#   clients.sh field <client> <configuration|suffix|support>
#   clients.sh list [primary|best-effort]
#   clients.sh matrix [primary|best-effort]
#
# `matrix` prints a JSON array with one entry per client and Dockerfile:
#   {"client":…,"suffix":…,"dockerfile":…,"best-effort":true|false}

set -Eeuo pipefail

# client | upstream build configuration | image tag suffix | support
# Order matters: the primary client comes first.
CLIENTS="$(cat <<'EOF'
1.52.0.1700|Release||primary
1.48.0.1712|Release 1.48|-v48|best-effort
1.53.0.203|Release 1.53|-v53|best-effort
1.4.0.26|Release PS4|-ps4|best-effort
EOF
)"

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

usage() {
    printf 'Usage: %s field <client> <configuration|suffix|support>\n' "${0##*/}" >&2
    printf '       %s list [primary|best-effort]\n' "${0##*/}" >&2
    printf '       %s matrix [primary|best-effort]\n' "${0##*/}" >&2
    exit 2
}

# rows [SUPPORT] — table rows, optionally filtered by support level.
rows() {
    local want="${1:-}" client configuration suffix support
    if [ -n "$want" ] && [ "$want" != primary ] && [ "$want" != best-effort ]; then
        die "unknown support level '$want'; expected primary or best-effort"
    fi
    while IFS='|' read -r client configuration suffix support; do
        if [ -z "$want" ] || [ "$support" = "$want" ]; then
            printf '%s|%s|%s|%s\n' "$client" "$configuration" "$suffix" "$support"
        fi
    done <<<"$CLIENTS"
}

cmd_field() {
    [ $# -eq 2 ] || usage
    local want_client="$1" field="$2" client configuration suffix support
    case "$field" in
        configuration|suffix|support) ;;
        *) die "unknown field '$field'; expected configuration, suffix or support" ;;
    esac
    while IFS='|' read -r client configuration suffix support; do
        if [ "$client" = "$want_client" ]; then
            printf '%s\n' "${!field}"
            return 0
        fi
    done <<<"$CLIENTS"
    local known
    known="$(cmd_list | tr '\n' ' ')"
    die "unknown client '$want_client'; known clients: ${known% }"
}

cmd_list() {
    [ $# -le 1 ] || usage
    local rows_out
    rows_out="$(rows "$@")"
    [ -z "$rows_out" ] || printf '%s\n' "$rows_out" | cut -d'|' -f1
}

cmd_matrix() {
    [ $# -le 1 ] || usage
    local rows_out client configuration suffix support best_effort sep=''
    rows_out="$(rows "$@")"
    printf '['
    while IFS='|' read -r client configuration suffix support; do
        [ -n "$client" ] || continue
        best_effort=false
        [ "$support" = best-effort ] && best_effort=true
        printf '%s{"client":"%s","suffix":"%s","dockerfile":"Dockerfile","best-effort":%s}' \
            "$sep" "$client" "$suffix" "$best_effort"
        sep=','
        printf '%s{"client":"%s","suffix":"%s","dockerfile":"Dockerfile.alpine","best-effort":%s}' \
            "$sep" "$client" "$suffix-alpine" "$best_effort"
    done <<<"$rows_out"
    printf ']\n'
}

[ $# -ge 1 ] || usage
command="$1"
shift
case "$command" in
    field) cmd_field "$@" ;;
    list) cmd_list "$@" ;;
    matrix) cmd_matrix "$@" ;;
    *) usage ;;
esac
