#!/usr/bin/env bash
# release-float-tags.sh — Decide whether a release moves the floating tags.
#
# Usage: release-float-tags.sh <git tag> [remote]
#
# A release always publishes X.Y.Z. It moves X.Y only when it is the newest
# release in X.Y, and X only when it is the newest in X, so a backport (say
# v2.0.5 after v2.1.0) never moves `2` back to an older minor. Release tags are
# read from <remote> (default: origin). Prints:
#   float-major=true|false
#   float-minor=true|false
# The git binary can be overridden with GIT.

set -Eeuo pipefail

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

[ $# -ge 1 ] && [ $# -le 2 ] || { printf 'Usage: %s <git tag> [remote]\n' "${0##*/}" >&2; exit 2; }

tag="$1"
remote="${2:-origin}"
semver='^v([0-9]+)\.([0-9]+)\.[0-9]+$'

[[ "$tag" =~ $semver ]] || die "'$tag' is not of the form vX.Y.Z"
major="${BASH_REMATCH[1]}"
minor="${BASH_REMATCH[2]}"

listing="$("${GIT:-git}" ls-remote --tags --refs "$remote")"

# Release tags in the same major line, plus this one in case the remote
# doesn't list it yet.
same_major="$(
    {
        printf '%s\n' "$tag"
        while IFS=$'\t' read -r _ ref; do
            name="${ref#refs/tags/}"
            if [[ "$name" =~ $semver ]] && [ "${BASH_REMATCH[1]}" = "$major" ]; then
                printf '%s\n' "$name"
            fi
        done <<<"$listing"
    } | sort -uV
)"
same_minor="$(grep -E "^v$major\.$minor\." <<<"$same_major")"

newest() { tail -n 1 <<<"$1"; }

if [ "$(newest "$same_major")" = "$tag" ]; then float_major=true; else float_major=false; fi
if [ "$(newest "$same_minor")" = "$tag" ]; then float_minor=true; else float_minor=false; fi

printf 'float-major=%s\nfloat-minor=%s\n' "$float_major" "$float_minor"
