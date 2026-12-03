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
