#!/usr/bin/env bash
# publish-gate.sh — Decide whether one image may be published.
#
# Usage: publish-gate.sh <matrix json> <marker dir> <image id>
#
# Each image that passed its tests leaves an empty marker file named
# <client><suffix> in <marker dir>. Nothing is published unless every primary
# image passed (exit 1). Otherwise prints publish=true when <image id> passed
# and publish=false (with a warning) when it didn't, so a failed best-effort
# image keeps its previous tags. Requires jq.

set -Eeuo pipefail

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

[ $# -eq 3 ] || { printf 'Usage: %s <matrix json> <marker dir> <image id>\n' "${0##*/}" >&2; exit 2; }

matrix="$1"
markers="$2"
id="$3"

[ -d "$markers" ] || die "no test results in $markers; not publishing anything"

primaries="$(jq -r '.[] | select(.["best-effort"] | not) | .client + .suffix' <<<"$matrix")"
while IFS= read -r primary; do
    [ -n "$primary" ] || continue
    [ -f "$markers/$primary" ] || die "primary image $primary failed its tests; not publishing anything"
done <<<"$primaries"

if [ -f "$markers/$id" ]; then
    printf 'publish=true\n'
else
    printf 'Warning: %s failed its tests; its tags are not updated\n' "$id" >&2
    printf 'publish=false\n'
fi
