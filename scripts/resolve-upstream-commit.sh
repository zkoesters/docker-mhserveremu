#!/usr/bin/env bash
# resolve-upstream-commit.sh — Print the commit an upstream ref points to.
#
# Usage: resolve-upstream-commit.sh <repository> <ref>
#
# Tags win over branches. For annotated tags, ls-remote lists the tag object
# under refs/tags/<ref> and the commit under refs/tags/<ref>^{}; the commit
# is what image labels and build cache keys need, so the peeled entry wins.
#
# Environment:
#   GIT  git executable (default: git)

set -Eeuo pipefail

die() {
    printf 'Error: %s\n' "$1" >&2
    exit 1
}

[ $# -eq 2 ] || { printf 'Usage: %s <repository> <ref>\n' "${0##*/}" >&2; exit 2; }

repository="$1"
ref="$2"
git="${GIT:-git}"

refs="$("$git" ls-remote "$repository" "refs/tags/$ref^{}" "refs/tags/$ref" "refs/heads/$ref")" \
    || die "git ls-remote failed for $repository"

commit=''
for want in "refs/tags/$ref^{}" "refs/tags/$ref" "refs/heads/$ref"; do
    commit="$(printf '%s\n' "$refs" | while IFS=$'\t' read -r sha name; do
        if [ "$name" = "$want" ]; then printf '%s' "$sha"; break; fi
    done)"
    [ -z "$commit" ] || break
done

[[ "$commit" =~ ^[0-9a-f]{40}$ ]] || die "could not resolve $ref in $repository"
printf '%s\n' "$commit"
