#!/usr/bin/env bash
set -euo pipefail

# Standalone TAP v13 test runner for syspulse using deterministic fixtures.

TEST_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd -- "${TEST_DIR}/.." && pwd -P)"
BIN="${REPO_ROOT}/bin/syspulse"
FIXTURES="${TEST_DIR}/fixtures"

PASS_COUNT=0
FAIL_COUNT=0
TEST_NUM=0

TMPDIR_TEST="$(mktemp -d)"
cleanup() {
    rm -rf -- "${TMPDIR_TEST}"
}
trap cleanup EXIT

tap_ok() {
    TEST_NUM=$((TEST_NUM + 1))
    PASS_COUNT=$((PASS_COUNT + 1))
    printf 'ok %d - %s\n' "${TEST_NUM}" "$1"
}

tap_fail() {
    TEST_NUM=$((TEST_NUM + 1))
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf 'not ok %d - %s\n' "${TEST_NUM}" "$1"
    if [[ -n "${2:-}" ]]; then
        printf '  # %s\n' "$2"
    fi
}

assert_eq() {
    local desc="$1" expected="$2" actual="$3"
    if [[ "${expected}" == "${actual}" ]]; then
        tap_ok "${desc}"
    else
        tap_fail "${desc}" "expected='${expected}' actual='${actual}'"
    fi
}

assert_contains() {
    local desc="$1" haystack="$2" needle="$3"
    if [[ "${haystack}" == *"${needle}"* ]]; then
        tap_ok "${desc}"
    else
        tap_fail "${desc}" "missing substring: ${needle}"
    fi
}

run_cmd() {
    local out_file="${TMPDIR_TEST}/out.txt"
    local err_file="${TMPDIR_TEST}/err.txt"
    set +e
    "$@" >"${out_file}" 2>"${err_file}"
    LAST_RC=$?
    set -e
    LAST_OUT="$(cat -- "${out_file}")"
    # shellcheck disable=SC2034
    LAST_ERR="$(cat -- "${err_file}")"
}

# 1. --version and --help
run_cmd bash "${BIN}" --version
assert_eq "version flag exits 0" "0" "${LAST_RC}"
assert_contains "version output includes syspulse" "${LAST_OUT}" "syspulse 0.1.0"

run_cmd bash "${BIN}" --help
assert_eq "help flag exits 0" "0" "${LAST_RC}"
assert_contains "help output describes exit codes" "${LAST_OUT}" "Exit codes:"

# 2. Healthy fixture (exit 0)
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --cert api.example.com:443 --no-color
assert_eq "healthy fixture exits 0" "0" "${LAST_RC}"
assert_contains "healthy text output reports OK" "${LAST_OUT}" "Overall: OK (exit=0)"
assert_contains "healthy text output has no ANSI ESC" "$(printf '%s' "${LAST_OUT}" | tr -d '\033')" "${LAST_OUT}"

# 3. Warning fixture (exit 1)
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/warning" --cert api.example.com:443 --no-color
assert_eq "warning fixture exits 1" "1" "${LAST_RC}"
assert_contains "warning text output reports WARN" "${LAST_OUT}" "Overall: WARN (exit=1)"
assert_contains "warning output mentions 2 zombies" "${LAST_OUT}" "2 zombie process(es)"

# 4. Critical fixture (exit 2) + JSON escaping
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/critical" --cert api.example.com:443 --format json
assert_eq "critical fixture exits 2 in json mode" "2" "${LAST_RC}"
assert_contains "json output escapes quotes and backslashes in hostname" "${LAST_OUT}" 'db-\"primary\"\\01'
assert_contains "json output escapes quotes and backslashes in cert detail" "${LAST_OUT}" 'CN=\"edge\"\\node-1'
assert_contains "json output lists failed systemd unit" "${LAST_OUT}" '"nginx.service"'
assert_contains "json output sets read_only true" "${LAST_OUT}" '"read_only": true'

if command -v python3 >/dev/null 2>&1; then
    if printf '%s' "${LAST_OUT}" | python3 -m json.tool >/dev/null 2>&1; then
        tap_ok "critical json output parses cleanly with python3 json.tool"
    else
        tap_fail "critical json output parses cleanly with python3 json.tool" "invalid JSON"
    fi
elif command -v jq >/dev/null 2>&1; then
    if printf '%s' "${LAST_OUT}" | jq -e . >/dev/null 2>&1; then
        tap_ok "critical json output parses cleanly with jq"
    else
        tap_fail "critical json output parses cleanly with jq" "invalid JSON"
    fi
else
    tap_ok "json validator skipped (neither python3 nor jq installed)"
fi

# 5. Missing systemd fallback (exit 0, skip status)
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/no_systemd" --format json
assert_eq "no_systemd fixture exits 0" "0" "${LAST_RC}"
assert_contains "no_systemd reports absent systemd_state" "${LAST_OUT}" '"systemd_state": "absent"'
assert_contains "no_systemd marks systemd_failed as skip" "${LAST_OUT}" '"name": "systemd_failed", "status": "skip"'

# 6. Markdown output format
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/critical" --cert api.example.com:443 --format markdown
assert_eq "markdown mode preserves exit code 2" "2" "${LAST_RC}"
assert_contains "markdown output has report heading" "${LAST_OUT}" "# syspulse Health Report"
assert_contains "markdown output has disk table" "${LAST_OUT}" "## Disk & Inode Usage"
assert_contains "markdown output has failed systemd section" "${LAST_OUT}" "## Failed systemd Units"
assert_contains "markdown output has TLS certificate section" "${LAST_OUT}" "## TLS Certificates"

# 7. Threshold overrides change exit code deterministically
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --disk-warn 30 --disk-crit 90 --no-color
assert_eq "lowered disk-warn escalates healthy fixture to exit 1" "1" "${LAST_RC}"

run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --disk-warn 20 --disk-crit 35 --no-color
assert_eq "lowered disk-crit escalates healthy fixture to exit 2" "2" "${LAST_RC}"

# 8. Invalid CLI options & out-of-range thresholds -> exit 3
run_cmd bash "${BIN}" --unknown-flag
assert_eq "unknown flag exits 3" "3" "${LAST_RC}"

run_cmd bash "${BIN}" --format xml
assert_eq "invalid format exits 3" "3" "${LAST_RC}"

run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --mem-warn 95 --mem-crit 80
assert_eq "mem-warn > mem-crit exits 3" "3" "${LAST_RC}"

run_cmd bash "${BIN}" --fixture-dir "${TMPDIR_TEST}/missing-dir"
assert_eq "missing fixture dir exits 3" "3" "${LAST_RC}"

# 9. Config file safe parsing & rejection of unknown keys
cat >"${TMPDIR_TEST}/good.conf" <<'EOF'
# Sample syspulse config
DISK_WARN=30
DISK_CRIT=85
EOF
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --config "${TMPDIR_TEST}/good.conf" --no-color
assert_eq "valid config file escalates healthy fixture via DISK_WARN=30" "1" "${LAST_RC}"

cat >"${TMPDIR_TEST}/bad.conf" <<'EOF'
UNSUPPORTED_KEY=evil
EOF
run_cmd bash "${BIN}" --fixture-dir "${FIXTURES}/healthy" --config "${TMPDIR_TEST}/bad.conf"
assert_eq "unsupported config key exits 3" "3" "${LAST_RC}"

# 10. Dry-run flag acceptance
run_cmd bash "${BIN}" --dry-run --fixture-dir "${FIXTURES}/healthy" --format json
assert_eq "dry-run with healthy fixture exits 0" "0" "${LAST_RC}"

printf '1..%d\n' "${TEST_NUM}"
printf '# passed=%d failed=%d\n' "${PASS_COUNT}" "${FAIL_COUNT}"
if (( FAIL_COUNT > 0 )); then
    exit 1
fi
exit 0
