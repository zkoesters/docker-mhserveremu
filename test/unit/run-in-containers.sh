#!/usr/bin/env bash
# run-in-containers.sh — Run the unit tests under each runtime image's awk.
#
# The Ubuntu image ships mawk and the Alpine image ships busybox awk; both
# must handle mhserveremu-config. Keep these tags on the same distro release as
# the runtime images (DOTNET_RUNTIME_TAG: -noble, -alpine3.24); Renovate
# deliberately skips them, so bump them by hand when that suffix changes.
#
# Usage: bash test/unit/run-in-containers.sh
#   DOCKER=podman        use another container CLI
#   VOLUME_OPTS=ro,Z     relabel the mount on SELinux hosts

set -Eeuo pipefail

DOCKER="${DOCKER:-docker}"
VOLUME_OPTS="${VOLUME_OPTS:-ro}"
UBUNTU_IMAGE="docker.io/library/ubuntu:24.04"
ALPINE_IMAGE="docker.io/library/alpine:3.24"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

printf '── %s ──\n' "$UBUNTU_IMAGE"
"$DOCKER" run --rm -v "$repo_root":/src:"$VOLUME_OPTS" -w /src "$UBUNTU_IMAGE" \
    bash test/unit/run.sh

printf '── %s ──\n' "$ALPINE_IMAGE"
"$DOCKER" run --rm -v "$repo_root":/src:"$VOLUME_OPTS" -w /src "$ALPINE_IMAGE" \
    sh -c 'apk add --no-cache bash >/dev/null && bash test/unit/run.sh'
