#!/usr/bin/env bash
# scripts.sh — Unit tests for the helper scripts in scripts/ (plain bash).
#
# Usage: bash test/unit/scripts.sh
# Every test_* function runs in its own errexit subshell; the script exits
# non-zero if any test fails. Requires jq.

set -uo pipefail

UNIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$UNIT_DIR/../.." && pwd)"
CLIENTS="$REPO_ROOT/scripts/clients.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

OUT="$TMP/stdout"
ERR="$TMP/stderr"
STATUS=0

# ── Helpers ────────────────────────────────────────────────────────────────

fail() {
    printf '    %s\n' "$1" >&2
    if [ -s "$ERR" ]; then
        printf '    stderr:\n' >&2
        sed 's/^/      /' "$ERR" >&2
    fi
    return 1
}

# run [VAR=value ...] -- SCRIPT [ARG ...] — sets STATUS, OUT, ERR.
run() {
    local -a envs=()
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do
        envs+=("$1")
        shift
    done
    shift
    STATUS=0
    env -i PATH="$PATH" "${envs[@]}" bash "$@" >"$OUT" 2>"$ERR" || STATUS=$?
}

assert_exit() {
    [ "$STATUS" -eq "$1" ] || fail "expected exit $1, got $STATUS"
}

assert_stdout() {
    local got
    got="$(cat "$OUT")"
    [ "$got" = "$1" ] || fail "expected stdout '$1', got '$got'"
}

assert_stderr_contains() {
    grep -qF -- "$1" "$ERR" || fail "expected stderr to contain: $1"
}

# ── clients.sh ─────────────────────────────────────────────────────────────

test_field_configuration_with_space() {
    run -- "$CLIENTS" field 1.48.0.1712 configuration
    assert_exit 0
    assert_stdout 'Release 1.48'
}

test_field_primary_suffix_empty() {
    run -- "$CLIENTS" field 1.52.0.1700 suffix
    assert_exit 0
    assert_stdout ''
}

test_field_ps4() {
    run -- "$CLIENTS" field 1.4.0.26 suffix
    assert_exit 0
    assert_stdout '-ps4'
    run -- "$CLIENTS" field 1.4.0.26 configuration
    assert_exit 0
    assert_stdout 'Release PS4'
}

test_unknown_client() {
    run -- "$CLIENTS" field 9.9.9 suffix
    assert_exit 1
    assert_stderr_contains "unknown client '9.9.9'; known clients: 1.52.0.1700 1.48.0.1712 1.53.0.203 1.4.0.26"
}

test_unknown_field() {
    run -- "$CLIENTS" field 1.52.0.1700 colour
    assert_exit 1
    assert_stderr_contains "unknown field 'colour'"
}

test_list_primary() {
    run -- "$CLIENTS" list primary
    assert_exit 0
    assert_stdout '1.52.0.1700'
}

test_list_all_order() {
    run -- "$CLIENTS" list
    assert_exit 0
    assert_stdout $'1.52.0.1700\n1.48.0.1712\n1.53.0.203\n1.4.0.26'
}

test_matrix_primary() {
    run -- "$CLIENTS" matrix primary
    assert_exit 0
    local got
    got="$(jq -c . "$OUT")" || fail "matrix output is not valid JSON"
    [ "$got" = '[{"client":"1.52.0.1700","suffix":"","dockerfile":"Dockerfile","best-effort":false},{"client":"1.52.0.1700","suffix":"-alpine","dockerfile":"Dockerfile.alpine","best-effort":false}]' ] \
        || fail "unexpected matrix: $got"
}

test_matrix_all_count() {
    run -- "$CLIENTS" matrix
    assert_exit 0
    [ "$(jq length "$OUT")" = 8 ] || fail "expected 8 entries"
    [ "$(jq -c '[.[] | select(.client == "1.48.0.1712" and .dockerfile == "Dockerfile.alpine")][0]' "$OUT")" \
        = '{"client":"1.48.0.1712","suffix":"-v48-alpine","dockerfile":"Dockerfile.alpine","best-effort":true}' ] \
        || fail "unexpected 1.48 alpine entry"
}

test_no_subcommand() {
    run -- "$CLIENTS"
    assert_exit 2
}

# ── resolve-upstream-commit.sh ─────────────────────────────────────────────

RESOLVE="$REPO_ROOT/scripts/resolve-upstream-commit.sh"
REPO_URL=https://example.invalid/MHServerEmu.git
SHA_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
SHA_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb

# stub_git LS_REMOTE_OUTPUT — a fake git that prints the given ls-remote
# output (tab-separated, like git) and records its arguments.
stub_git() {
    printf '%b' "$1" > "$TMP/ls-remote.out"
    cat > "$TMP/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "$TMP/git.args"
cat "$TMP/ls-remote.out"
EOF
    chmod +x "$TMP/git"
}

test_resolve_annotated_tag() {
    stub_git "$SHA_A\trefs/tags/1.0.3\n$SHA_B\trefs/tags/1.0.3^{}\n"
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" 1.0.3
    assert_exit 0
    assert_stdout "$SHA_B"
    grep -qF "ls-remote $REPO_URL refs/tags/1.0.3^{} refs/tags/1.0.3 refs/heads/1.0.3" "$TMP/git.args" \
        || fail "unexpected git args: $(cat "$TMP/git.args")"
}

test_resolve_lightweight_tag() {
    stub_git "$SHA_A\trefs/tags/1.0.3\n"
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" 1.0.3
    assert_exit 0
    assert_stdout "$SHA_A"
}

test_resolve_branch() {
    stub_git "$SHA_A\trefs/heads/dev\n"
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" dev
    assert_exit 0
    assert_stdout "$SHA_A"
}

test_resolve_tag_preferred_over_branch() {
    stub_git "$SHA_A\trefs/heads/1.0.3\n$SHA_B\trefs/tags/1.0.3\n"
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" 1.0.3
    assert_exit 0
    assert_stdout "$SHA_B"
}

test_resolve_missing() {
    stub_git ""
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" nope
    assert_exit 1
    assert_stderr_contains "could not resolve nope in $REPO_URL"
}

test_resolve_non_hex_rejected() {
    stub_git "not-a-sha\trefs/heads/dev\n"
    run GIT="$TMP/git" -- "$RESOLVE" "$REPO_URL" dev
    assert_exit 1
    assert_stderr_contains 'could not resolve dev'
}

# ── check-release-tag.sh ───────────────────────────────────────────────────

CHECK_TAG="$REPO_ROOT/scripts/check-release-tag.sh"

test_release_tag_v2_accepted() {
    run -- "$CHECK_TAG" v2.0.0
    assert_exit 0
    run -- "$CHECK_TAG" v12.3.45
    assert_exit 0
}

test_release_tag_below_v2_rejected() {
    run -- "$CHECK_TAG" v1.0.0
    assert_exit 1
    assert_stderr_contains 'v1.0.0 would overwrite legacy upstream-version tags; image versions start at v2.0.0'
    run -- "$CHECK_TAG" v0.9.0
    assert_exit 1
}

test_release_tag_malformed_rejected() {
    run -- "$CHECK_TAG" v2.0
    assert_exit 1
    assert_stderr_contains "'v2.0' is not of the form vX.Y.Z"
    run -- "$CHECK_TAG" v2.0.0-rc.1
    assert_exit 1
}

# ── release-float-tags.sh ──────────────────────────────────────────────────

FLOAT_TAGS="$REPO_ROOT/scripts/release-float-tags.sh"

# remote_tags TAG ... — fake `git ls-remote --tags` listing these tags.
remote_tags() {
    local listing="" tag
    for tag in "$@"; do listing+="$SHA_A\trefs/tags/$tag\n"; done
    stub_git "$listing"
}

test_float_newest_release_moves_both() {
    remote_tags v2.0.0 v2.0.1 v2.1.0 1.0.3
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.1.0
    assert_exit 0
    assert_stdout $'float-major=true\nfloat-minor=true'
    grep -qF -- '--tags' "$TMP/git.args" || fail "expected git ls-remote --tags"
}

test_float_backport_keeps_major() {
    remote_tags v2.0.0 v2.0.1 v2.1.0
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.0.1
    assert_exit 0
    assert_stdout $'float-major=false\nfloat-minor=true'
}

test_float_old_patch_keeps_both() {
    remote_tags v2.0.0 v2.0.1 v2.1.0
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.0.0
    assert_exit 0
    assert_stdout $'float-major=false\nfloat-minor=false'
}

test_float_compares_numerically() {
    remote_tags v2.9.0 v2.10.0 v3.0.0
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.10.0
    assert_exit 0
    assert_stdout $'float-major=true\nfloat-minor=true'
}

test_float_tag_missing_from_remote_counts() {
    remote_tags v2.0.0
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.0.1
    assert_exit 0
    assert_stdout $'float-major=true\nfloat-minor=true'
}

test_float_malformed_tag_rejected() {
    remote_tags v2.0.0
    run GIT="$TMP/git" -- "$FLOAT_TAGS" v2.0
    assert_exit 1
    assert_stderr_contains "'v2.0' is not of the form vX.Y.Z"
}

# ── publish-gate.sh ────────────────────────────────────────────────────────

GATE="$REPO_ROOT/scripts/publish-gate.sh"
GATE_MATRIX='[{"client":"1.52.0.1700","suffix":"","best-effort":false},{"client":"1.52.0.1700","suffix":"-alpine","best-effort":false},{"client":"1.48.0.1712","suffix":"-v48","best-effort":true}]'

# passed ID ... — marker directory where these images passed their tests.
passed() {
    rm -rf "$TMP/tested"
    mkdir -p "$TMP/tested"
    local id
    for id in "$@"; do : > "$TMP/tested/$id"; done
}

test_gate_publishes_passed_image() {
    passed 1.52.0.1700 1.52.0.1700-alpine 1.48.0.1712-v48
    run -- "$GATE" "$GATE_MATRIX" "$TMP/tested" 1.48.0.1712-v48
    assert_exit 0
    assert_stdout 'publish=true'
}

test_gate_skips_failed_best_effort() {
    passed 1.52.0.1700 1.52.0.1700-alpine
    run -- "$GATE" "$GATE_MATRIX" "$TMP/tested" 1.48.0.1712-v48
    assert_exit 0
    assert_stdout 'publish=false'
    assert_stderr_contains '1.48.0.1712-v48 failed its tests'
}

test_gate_blocks_everything_when_primary_failed() {
    passed 1.52.0.1700 1.48.0.1712-v48
    run -- "$GATE" "$GATE_MATRIX" "$TMP/tested" 1.48.0.1712-v48
    assert_exit 1
    assert_stderr_contains 'primary image 1.52.0.1700-alpine failed its tests'
    run -- "$GATE" "$GATE_MATRIX" "$TMP/tested" 1.52.0.1700
    assert_exit 1
}

test_gate_missing_marker_dir_blocks() {
    run -- "$GATE" "$GATE_MATRIX" "$TMP/does-not-exist" 1.52.0.1700
    assert_exit 1
}

# ── Makefile CLIENT handling (dry runs) ────────────────────────────────────

# run_make ARG ... — `make -n` in the repo root; sets STATUS, OUT, ERR.
run_make() {
    STATUS=0
    make --no-print-directory -n -C "$REPO_ROOT" "$@" >"$OUT" 2>"$ERR" || STATUS=$?
}

test_make_client_tags_and_build_arg() {
    run_make build VERSION=1.0.3 CLIENT=1.48.0.1712
    assert_exit 0
    grep -qF -- '-t zkoesters/mhserveremu:1.0.3-v48 ' "$OUT" || fail "missing 1.0.3-v48 tag"
    grep -qF -- '-t zkoesters/mhserveremu:1.0.3-v48-alpine ' "$OUT" || fail "missing 1.0.3-v48-alpine tag"
    [ "$(grep -c -- '--build-arg MHSERVEREMU_CLIENT=1.48.0.1712' "$OUT")" -eq 2 ] \
        || fail "expected MHSERVEREMU_CLIENT build arg on both builds"
}

test_make_default_client_unsuffixed() {
    run_make build VERSION=1.0.3 VARIANT=default
    assert_exit 0
    grep -qF -- '--build-arg MHSERVEREMU_CLIENT=1.52.0.1700' "$OUT" || fail "missing default client build arg"
    grep -qF -- '-t zkoesters/mhserveremu:1.0.3 ' "$OUT" || fail "missing unsuffixed tag"
}

test_make_unknown_client() {
    run_make build VERSION=1.0.3 CLIENT=bogus
    [ "$STATUS" -ne 0 ] || fail "expected make to fail"
    assert_stderr_contains "Unknown CLIENT 'bogus'"
    assert_stderr_contains 'known clients: 1.52.0.1700'
}

test_make_test_image_target() {
    run_make test-image IMAGE=zkoesters/mhserveremu:ci-test
    assert_exit 0
    grep -qF 'test/mhserveremu-config.sh zkoesters/mhserveremu:ci-test' "$OUT" || fail "test-image did not target IMAGE"
    if grep -qF 'docker build' "$OUT"; then fail "test-image must not build"; fi
}

test_make_test_image_requires_image_before_cloning() {
    run_make test-image OFFIMG_LOCAL_CLONE="$TMP/no-official-images"
    [ "$STATUS" -ne 0 ] || fail "expected make to fail"
    assert_stderr_contains 'test-image needs IMAGE=<image reference>'
    if grep -qF 'clone' "$OUT"; then fail "test-image cloned official-images before checking IMAGE"; fi
}

# ── Runner ─────────────────────────────────────────────────────────────────

passed=0
failed=0
while read -r test_name; do
    # Not 'if ( ... )': errexit is ignored inside a condition, which would
    # let a failing assertion fall through to the next line.
    ( set -e; "$test_name" )
    # shellcheck disable=SC2181  # see above
    if [ $? -eq 0 ]; then
        printf 'PASS %s\n' "$test_name"
        passed=$((passed + 1))
    else
        printf 'FAIL %s\n' "$test_name"
        failed=$((failed + 1))
    fi
done < <(declare -F | awk '$3 ~ /^test_/ { print $3 }')

printf '\n%d passed, %d failed\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
