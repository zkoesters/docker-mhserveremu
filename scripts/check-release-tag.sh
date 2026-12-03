#!/usr/bin/env bash
# check-release-tag.sh — Refuse git tags that would publish unsafe image tags.
#
# Usage: check-release-tag.sh <git tag>
#
# Docker Hub still holds images tagged with upstream MHServerEmu versions
# (0.4.0 … 1.0.3). Image versions start at v2.0.0 so a release can never
# overwrite one of them. Prereleases are refused too: the release workflow
# only publishes final versions.

set -Eeuo pipefail

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

[ $# -eq 1 ] || { printf 'Usage: %s <git tag>\n' "${0##*/}" >&2; exit 2; }

tag="$1"
[[ "$tag" =~ ^v([0-9]+)\.[0-9]+\.[0-9]+$ ]] || die "'$tag' is not of the form vX.Y.Z"
if [ "${BASH_REMATCH[1]}" -lt 2 ]; then
    die "$tag would overwrite legacy upstream-version tags; image versions start at v2.0.0"
fi
