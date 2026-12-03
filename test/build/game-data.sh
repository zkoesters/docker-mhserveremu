#!/usr/bin/env bash
# game-data.sh — Build tests for the Dockerfiles' game-data stage.
#
# Builds `--target game-data` from a throwaway context holding fake game data
# and its own manifest, and checks that the stage accepts matching data and
# rejects tampered, missing or unlisted files.
#
# Usage: bash test/build/game-data.sh
#   DOCKER=podman  use another container CLI

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
DOCKER="${DOCKER:-docker}"
CLIENT=1.52.0.1700
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
LOG="$TMP/build.log"

# ── Helpers ────────────────────────────────────────────────────────────────

fail() {
    printf '    %s\n' "$1" >&2
    return 1
}

# make_context — fresh context with fake data for $CLIENT and a matching
# manifest; prints the context path.
make_context() {
    local ctx
    ctx="$(mktemp -d "$TMP/ctx.XXXXXX")"
    mkdir -p "$ctx/game-data/$CLIENT" "$ctx/scripts"
    cp "$REPO_ROOT/scripts/clients.sh" "$ctx/scripts/"
    head -c 1024 /dev/urandom > "$ctx/game-data/$CLIENT/Calligraphy.sip"
    head -c 1024 /dev/urandom > "$ctx/game-data/$CLIENT/mu_cdata.sip"
    (cd "$ctx/game-data" && sha256sum "$CLIENT/Calligraphy.sip" "$CLIENT/mu_cdata.sip") \
        > "$ctx/game-data.sha256"
    printf '%s\n' "$ctx"
}

# build_stage DOCKERFILE CONTEXT — returns the build's exit status.
build_stage() {
    "$DOCKER" build --target game-data --build-arg "MHSERVEREMU_CLIENT=$CLIENT" \
        -f "$REPO_ROOT/$1" "$2" >"$LOG" 2>&1
}

expect_success() {
    build_stage "$1" "$2" || { tail -20 "$LOG" >&2; fail "expected build to succeed"; }
}

# expect_failure DOCKERFILE CONTEXT PATTERN — the build must fail and its
# log must contain PATTERN, so a failure for an unrelated reason (missing
# stage, network) doesn't count.
expect_failure() {
    if build_stage "$1" "$2"; then
        fail "expected build to fail"
    fi
    grep -qF -- "$3" "$LOG" || { tail -20 "$LOG" >&2; fail "expected build log to contain: $3"; }
}

# ── Tests (each takes the Dockerfile name) ─────────────────────────────────

test_valid_data_builds() {
    expect_success "$1" "$(make_context)"
}

test_tampered_file_fails() {
    local ctx
    ctx="$(make_context)"
    printf 'x' >> "$ctx/game-data/$CLIENT/mu_cdata.sip"
    expect_failure "$1" "$ctx" 'mu_cdata.sip: FAILED'
}

test_missing_manifest_entries_fails() {
    local ctx
    ctx="$(make_context)"
    sed -i "s#  $CLIENT/#  1.48.0.1712/#" "$ctx/game-data.sha256"
    expect_failure "$1" "$ctx" "expected 2 checksums for $CLIENT in game-data.sha256"
}

test_missing_file_fails() {
    local ctx
    ctx="$(make_context)"
    rm "$ctx/game-data/$CLIENT/mu_cdata.sip"
    expect_failure "$1" "$ctx" 'mu_cdata.sip'
}

test_unknown_client_lists_known_clients() {
    local ctx
    ctx="$(make_context)"
    CLIENT=9.9.9 expect_failure "$1" "$ctx" "unknown client '9.9.9'; known clients: 1.52.0.1700 1.48.0.1712"
}

test_missing_client_directory_fails() {
    local ctx
    ctx="$(make_context)"
    rm -r "$ctx/game-data/$CLIENT"
    mkdir -p "$ctx/game-data/other"
    expect_failure "$1" "$ctx" "no game data for $CLIENT in game-data/$CLIENT"
}

test_unlisted_file_not_shipped() {
    local ctx
    ctx="$(make_context)"
    printf 'stray' > "$ctx/game-data/$CLIENT/extra.txt"
    expect_success "$1" "$ctx"
    "$DOCKER" build -q --target game-data --build-arg "MHSERVEREMU_CLIENT=$CLIENT" \
        -f "$REPO_ROOT/$1" "$ctx" > "$TMP/image-id" 2>>"$LOG" || fail "build failed"
    local listing
    listing="$("$DOCKER" run --rm --entrypoint ls "$(tail -1 "$TMP/image-id")" /verified-game-data)"
    [ "$listing" = $'Calligraphy.sip\nmu_cdata.sip' ] || fail "unexpected verified files: $listing"
}

# ── Runner ─────────────────────────────────────────────────────────────────

passed=0
failed=0
for dockerfile in Dockerfile Dockerfile.alpine; do
    while read -r test_name; do
        ( set -e; "$test_name" "$dockerfile" )
        # shellcheck disable=SC2181  # errexit is ignored inside 'if ( ... )'
        if [ $? -eq 0 ]; then
            printf 'PASS %s (%s)\n' "$test_name" "$dockerfile"
            passed=$((passed + 1))
        else
            printf 'FAIL %s (%s)\n' "$test_name" "$dockerfile"
            failed=$((failed + 1))
        fi
    done < <(declare -F | awk '$3 ~ /^test_/ { print $3 }')
done

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
