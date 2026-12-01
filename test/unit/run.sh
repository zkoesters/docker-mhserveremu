#!/usr/bin/env bash
# run.sh — Unit tests for mhserveremu-config (plain bash, no test framework).
#
# Usage: bash test/unit/run.sh
# Every test_* function runs in its own errexit subshell; the script exits
# non-zero if any test fails.

set -uo pipefail

UNIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$UNIT_DIR/../.." && pwd)"
SCRIPT="$REPO_ROOT/mhserveremu-config"
BASE="$UNIT_DIR/fixtures/base.ini"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

OUT="$TMP/out.ini"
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

# run_gen [VAR=value ...] [-- LAYER_FILE ...]
# Runs the generator with a clean environment; sets STATUS, OUT, ERR.
run_gen() {
    local -a envs=()
    while [ $# -gt 0 ] && [ "$1" != "--" ]; do
        envs+=("$1")
        shift
    done
    [ $# -gt 0 ] && shift
    rm -f "$OUT" "$ERR"
    STATUS=0
    env -i PATH="$PATH" "${envs[@]}" bash "$SCRIPT" "$OUT" "$BASE" "$@" 2>"$ERR" || STATUS=$?
}

# layer NAME CONTENT — write a layer file and print its path.
layer() {
    printf '%b' "$2" > "$TMP/$1"
    printf '%s\n' "$TMP/$1"
}

assert_exit() {
    [ "$STATUS" -eq "$1" ] || fail "expected exit $1, got $STATUS"
}

# assert_line SECTION 'Key=Value' — exact line present inside [SECTION].
assert_line() {
    # Pass values via ENVIRON: awk -v would interpret backslash escapes.
    SEC="[$1]" WANT="$2" awk '
        /^\[/ { in_sec = ($0 == ENVIRON["SEC"]); next }
        in_sec && $0 == ENVIRON["WANT"] { found = 1 }
        END { exit !found }
    ' "$OUT" || fail "expected line '$2' in [$1]"
}

assert_identical_to_base() {
    cmp -s "$OUT" "$BASE" || fail "expected output identical to base"
}

assert_stderr_contains() {
    grep -qF -- "$1" "$ERR" || fail "expected stderr to contain: $1"
}

assert_stderr_empty() {
    [ ! -s "$ERR" ] || fail "expected empty stderr"
}

# ── Env: MHSE__<Section>__<Key> ────────────────────────────────────────────

test_no_overrides_output_identical() {
    run_gen
    assert_exit 0
    assert_identical_to_base
    assert_stderr_empty
}

test_env_sets_value() {
    run_gen MHSE__Frontend__Port=5000
    assert_exit 0
    assert_line Frontend 'Port=5000'
}

test_env_case_insensitive_keeps_base_case() {
    run_gen MHSE__FRONTEND__PORT=5000
    assert_exit 0
    assert_line Frontend 'Port=5000'
}

test_env_unknown_key_fatal() {
    run_gen MHSE__Frontend__Prot=1
    assert_exit 1
    assert_stderr_contains 'MHSE__Frontend__Prot does not match any setting'
}

test_env_malformed_name_fatal() {
    run_gen MHSE__Frontend=1
    assert_exit 1
    assert_stderr_contains 'MHSE__Frontend is not of the form MHSE__<Section>__<Key>'
}

test_env_bool_validation() {
    run_gen MHSE__WebFrontend__EnableLoginRateLimit=yes
    assert_exit 1
    assert_stderr_contains "MHSE__WebFrontend__EnableLoginRateLimit must be 'true' or 'false', got: 'yes'"
    run_gen MHSE__WebFrontend__EnableLoginRateLimit=True
    assert_exit 0
    assert_line WebFrontend 'EnableLoginRateLimit=True'
}

test_env_number_validation() {
    run_gen MHSE__Frontend__Port=abc
    assert_exit 1
    assert_stderr_contains "MHSE__Frontend__Port must be a number, got: 'abc'"
    run_gen MHSE__GroupingManager__ChatTipIntervalMinutes=2.5
    assert_exit 0
    assert_line GroupingManager 'ChatTipIntervalMinutes=2.5'
}

test_env_empty_string_allowed_typed_rejected() {
    run_gen MHSE__GroupingManager__MotdText=
    assert_exit 0
    assert_line GroupingManager 'MotdText='
    run_gen MHSE__Frontend__Port=
    assert_exit 1
    assert_stderr_contains "MHSE__Frontend__Port must be a number, got: ''"
}

test_reports_all_errors() {
    run_gen MHSE__Frontend__Port=abc MHSE__Frontend__Nope=1
    assert_exit 1
    assert_stderr_contains 'MHSE__Frontend__Port'
    assert_stderr_contains 'MHSE__Frontend__Nope'
}

test_value_special_chars_literal() {
    run_gen "MHSE__GroupingManager__MotdText=a & b \\ c = d *?x=1&y=2"
    assert_exit 0
    assert_line GroupingManager 'MotdText=a & b \ c = d *?x=1&y=2'
}

test_ignores_non_prefixed_vars() {
    run_gen MHSE_Frontend__Port=1 FOO=bar
    assert_exit 0
    assert_identical_to_base
}

test_env_duplicate_case_insensitive_fatal() {
    run_gen MHSE__Frontend__Port=1 MHSE__FRONTEND__PORT=2
    assert_exit 1
    assert_stderr_contains 'already set by'
}

test_env_newline_fatal() {
    run_gen "MHSE__GroupingManager__MotdText=line1
line2"
    assert_exit 1
    assert_stderr_contains 'MHSE__GroupingManager__MotdText contains a newline'
}

# ── Layer files ────────────────────────────────────────────────────────────

test_layer_applies() {
    run_gen -- "$(layer a.ini '[frontend]\n port = 6000\n')"
    assert_exit 0
    assert_line Frontend 'Port=6000'
}

test_layers_in_order() {
    run_gen -- "$(layer a.ini '[Frontend]\nPort=6000\n')" "$(layer b.ini '[Frontend]\nPort=7000\n')"
    assert_exit 0
    assert_line Frontend 'Port=7000'
}

test_layer_comments_and_blanks_skipped() {
    run_gen -- "$(layer a.ini '; comment\n# comment\n\n[Frontend]\n; Port=1\nPort=6000\n')"
    assert_exit 0
    assert_line Frontend 'Port=6000'
}

test_layer_unknown_key_warns() {
    run_gen -- "$(layer a.ini '[Frontend]\nNope=1\n')"
    assert_exit 0
    assert_stderr_contains '[Frontend] Nope does not match any setting in Config.ini; ignoring'
    assert_identical_to_base
}

test_layer_type_error_fatal() {
    run_gen -- "$(layer a.ini '[Frontend]\nPort=abc\n')"
    assert_exit 1
    assert_stderr_contains "[Frontend] Port must be a number, got: 'abc'"
}

test_layer_crlf_stripped() {
    run_gen -- "$(layer a.ini '[Frontend]\r\nPort=6000\r\n')"
    assert_exit 0
    assert_line Frontend 'Port=6000'
    [ "$(grep -c $'\r' "$OUT")" -eq 0 ] || fail "carriage return leaked into output"
}

test_env_beats_layer() {
    run_gen MHSE__Frontend__Port=7000 -- "$(layer a.ini '[Frontend]\nPort=6000\n')"
    assert_exit 0
    assert_line Frontend 'Port=7000'
}

# ── Deprecated aliases ─────────────────────────────────────────────────────

test_alias_applies_with_warning() {
    run_gen FRONTEND_PORT=5000
    assert_exit 0
    assert_line Frontend 'Port=5000'
    assert_stderr_contains 'FRONTEND_PORT is deprecated; use MHSE__Frontend__Port instead'
}

test_alias_multi_target() {
    run_gen MAX_BACKUP_NUMBER=9
    assert_exit 0
    assert_line SQLiteDBManager 'MaxBackupNumber=9'
    assert_line JsonDBManager 'MaxBackupNumber=9'
}

test_alias_empty_ignored() {
    run_gen FRONTEND_PORT=
    assert_exit 0
    assert_identical_to_base
    assert_stderr_empty
}

test_alias_type_error_fatal() {
    run_gen FRONTEND_PORT=abc
    assert_exit 1
    assert_stderr_contains "FRONTEND_PORT must be a number, got: 'abc'"
}

test_mhse_beats_alias() {
    run_gen FRONTEND_PORT=5000 MHSE__Frontend__Port=6000
    assert_exit 0
    assert_line Frontend 'Port=6000'
}

test_alias_beats_layer() {
    run_gen FRONTEND_PORT=5000 -- "$(layer a.ini '[Frontend]\nPort=6000\n')"
    assert_exit 0
    assert_line Frontend 'Port=5000'
}

test_alias_primary_beats_legacy() {
    run_gen 'WEBFRONTEND_ADDRESS=*' AUTH_ADDRESS=legacy
    assert_exit 0
    assert_line WebFrontend 'Address=*'
    run_gen DBMANAGER_MAX_BACKUP_NUMBER=9 MAX_BACKUP_NUMBER=3
    assert_exit 0
    assert_line SQLiteDBManager 'MaxBackupNumber=9'
    assert_line JsonDBManager 'MaxBackupNumber=9'
}

# ── Layer file robustness ──────────────────────────────────────────────────

test_layer_bom_stripped() {
    run_gen -- "$(layer a.ini '\xef\xbb\xbf[Frontend]\r\nPort=6000\r\n')"
    assert_exit 0
    assert_line Frontend 'Port=6000'
}

test_layer_malformed_section_header_fatal() {
    run_gen -- "$(layer a.ini '[WebFrontend]\nAddress=*\n[Frontend] ; game\nPort=6001\n')"
    assert_exit 1
    assert_stderr_contains 'malformed section header: [Frontend] ; game'
}

test_layer_key_before_section_warns_accurately() {
    run_gen -- "$(layer a.ini 'Port=6000\n')"
    assert_exit 0
    assert_stderr_contains '[] Port does not match any setting'
    assert_identical_to_base
}

test_layer_directory_fatal() {
    mkdir -p "$TMP/dir.ini"
    run_gen -- "$TMP/dir.ini"
    assert_exit 1
    assert_stderr_contains 'cannot read config layer'
}

test_layer_line_without_equals_fatal() {
    run_gen -- "$(layer a.ini '[Frontend]\nPort 6000\n')"
    assert_exit 1
    assert_stderr_contains 'not a [Section] header or Key=Value line: Port 6000'
}

test_works_without_writable_tmpdir() {
    run_gen TMPDIR=/nonexistent MHSE__Frontend__Port=5000
    assert_exit 0
    assert_line Frontend 'Port=5000'
}

# ── Entrypoint ─────────────────────────────────────────────────────────────

# run_entrypoint [VAR=value ...] — run docker-entrypoint.sh against a fake
# share directory under $TMP; CMD is `true`. Sets STATUS and ERR.
run_entrypoint() {
    local share="$TMP/share"
    mkdir -p "$share" "$TMP/data"
    cp "$BASE" "$share/Config.upstream.ini"
    printf '[Frontend]\nPublicAddress=image.default\n' > "$share/Config.image-defaults.ini"
    rm -f "$ERR"
    STATUS=0
    env -i PATH="$REPO_ROOT:$PATH" \
        MHSERVEREMU_SHARE_DIRECTORY="$share" \
        MHSERVEREMU_CONFIG_DIRECTORY="$TMP/config" \
        MHSERVEREMU_RUNTIME_DIRECTORY="$TMP/runtime" \
        "$@" bash "$REPO_ROOT/docker-entrypoint.sh" true 2>"$ERR" || STATUS=$?
    OUT="$TMP/config/Config.ini"
}

test_entrypoint_creates_empty_runtime_override() {
    run_entrypoint  # default /data/ConfigOverride.ini: absent on test hosts
    assert_exit 0
    assert_line Frontend 'PublicAddress=image.default'
    [ -f "$TMP/config/ConfigOverride.ini" ] && [ ! -s "$TMP/config/ConfigOverride.ini" ] \
        || fail "expected an empty runtime ConfigOverride.ini"
}

test_entrypoint_user_override_applied() {
    printf '[Frontend]\nPort=6000\n' > "$TMP/user.ini"
    run_entrypoint MHSERVEREMU_CONFIG_OVERRIDE_FILE="$TMP/user.ini"
    assert_exit 0
    assert_line Frontend 'Port=6000'
}

test_entrypoint_legacy_override_preserved() {
    mkdir -p "$TMP/config"
    printf '[Frontend]\nPort=6000\n' > "$TMP/config/ConfigOverride.ini"
    run_entrypoint  # default /data/ConfigOverride.ini: absent on test hosts
    assert_exit 0
    assert_line Frontend 'Port=6000'
    assert_stderr_contains 'is deprecated'
    grep -qx 'Port=6000' "$TMP/config/ConfigOverride.ini" \
        || fail "legacy ConfigOverride.ini was modified"
}

test_entrypoint_override_directory_fatal() {
    mkdir -p "$TMP/data/ConfigOverride.ini"
    run_entrypoint MHSERVEREMU_CONFIG_OVERRIDE_FILE="$TMP/data/ConfigOverride.ini"
    assert_exit 1
    assert_stderr_contains 'is not a regular file'
}

test_entrypoint_explicit_override_missing_fatal() {
    run_entrypoint MHSERVEREMU_CONFIG_OVERRIDE_FILE="$TMP/data/typo.ini"
    assert_exit 1
    assert_stderr_contains 'does not exist'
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
