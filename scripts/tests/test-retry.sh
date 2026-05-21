#!/usr/bin/env bash
# scripts/tests/test-retry.sh — unit tests for scripts/retry.sh
#
# Pure-bash test runner; no external test framework required.
# Run from repo root:  bash scripts/tests/test-retry.sh
#
# Exit code: 0 = all tests passed, 1 = one or more tests failed.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PASS=0
FAIL=0

# ── Test harness ──────────────────────────────────────────────────────────────

assert_eq() {
  local description="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  ✅  PASS: ${description}"
    PASS=$(( PASS + 1 ))
  else
    echo "  ❌  FAIL: ${description}"
    echo "       expected: ${expected}"
    echo "       actual:   ${actual}"
    FAIL=$(( FAIL + 1 ))
  fi
}

# ── Load helper (override sleep to keep tests instant) ───────────────────────

# set -e in retry.sh would exit the sourcing shell on function definition; unset it temporarily
set +e
# Inject no-op sleep so tests don't actually wait
RETRY_SLEEP_CMD=:
export RETRY_SLEEP_CMD
# shellcheck source=../retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"
set -e

# ── Helpers that simulate failure / success ───────────────────────────────────

# Counter file for cross-subshell state
COUNTER_FILE=$(mktemp)
trap 'rm -f "${COUNTER_FILE}"' EXIT

_reset_counter()   { echo 0 > "${COUNTER_FILE}"; }
_read_counter()    { cat "${COUNTER_FILE}"; }
_increment_counter() {
  local n
  n=$(cat "${COUNTER_FILE}")
  echo $(( n + 1 )) > "${COUNTER_FILE}"
}

# Succeeds immediately (never fails)
cmd_always_succeeds() { return 0; }

# Fails always
cmd_always_fails() { return 7; }

# Fails the first N times, then succeeds
_FAIL_TIMES=0
cmd_fail_n_times() {
  _increment_counter
  local count
  count=$(_read_counter)
  if [[ $count -le $_FAIL_TIMES ]]; then
    return 1
  fi
  return 0
}

# ── Tests ─────────────────────────────────────────────────────────────────────

echo ""
echo "=== test-retry.sh ==="
echo ""

# ─── Test 1: success on first attempt ────────────────────────────────────────
echo "Test 1: success on first attempt"
set +e
retry_with_backoff 3 2 16 cmd_always_succeeds
rc=$?
set -e
assert_eq "exit code is 0" "0" "$rc"
echo ""

# ─── Test 2: fails once, succeeds on 2nd attempt ─────────────────────────────
echo "Test 2: transient failure — succeeds on 2nd attempt"
_reset_counter
_FAIL_TIMES=1
set +e
output=$(retry_with_backoff 3 2 16 cmd_fail_n_times 2>&1)
rc=$?
set -e
assert_eq "exit code is 0"             "0"  "$rc"
assert_eq "retry message emitted"      "1"  "$(echo "$output" | grep -c 'retrying')"
assert_eq "success message on attempt" "1"  "$(echo "$output" | grep -c 'succeeded on attempt')"
echo ""

# ─── Test 3: fails twice, succeeds on 3rd attempt ────────────────────────────
echo "Test 3: fails twice, succeeds on 3rd attempt"
_reset_counter
_FAIL_TIMES=2
set +e
output=$(retry_with_backoff 3 2 16 cmd_fail_n_times 2>&1)
rc=$?
set -e
assert_eq "exit code is 0"       "0"  "$rc"
assert_eq "two retry messages"   "2"  "$(echo "$output" | grep -c 'retrying')"
echo ""

# ─── Test 4: all attempts fail — gives up ────────────────────────────────────
echo "Test 4: all 3 attempts fail — gives up with last exit code"
set +e
output=$(retry_with_backoff 3 2 16 cmd_always_fails 2>&1)
rc=$?
set -e
assert_eq "exit code is 7"         "7"  "$rc"
assert_eq "two retry messages"     "2"  "$(echo "$output" | grep -c 'retrying')"
assert_eq "giving up message"      "1"  "$(echo "$output" | grep -c 'giving up')"
echo ""

# ─── Test 5: max_retries=1 — no retries, just one attempt ────────────────────
echo "Test 5: max_retries=1 — fails immediately with no retry"
set +e
output=$(retry_with_backoff 1 2 16 cmd_always_fails 2>&1)
rc=$?
set -e
assert_eq "exit code is 7"          "7"  "$rc"
assert_eq "zero retry messages"     "0"  "$(echo "$output" | grep -c 'retrying')"
assert_eq "giving up after 1 attempt" "1" "$(echo "$output" | grep -c 'giving up')"
echo ""

# ─── Test 6: exponential backoff cap ─────────────────────────────────────────
echo "Test 6: backoff delay is capped at max_delay"
# We override RETRY_SLEEP_CMD to capture the delay argument
SLEEP_CALLS=()
_capture_sleep() { SLEEP_CALLS+=("$1"); }
RETRY_SLEEP_CMD=_capture_sleep
set +e
retry_with_backoff 4 2 6 cmd_always_fails 2>/dev/null
set -e
# delays should be: 2, 4, 6 (capped from 8)
assert_eq "first delay is 2"   "2"  "${SLEEP_CALLS[0]:-missing}"
assert_eq "second delay is 4"  "4"  "${SLEEP_CALLS[1]:-missing}"
assert_eq "third delay is 6"   "6"  "${SLEEP_CALLS[2]:-missing}"
# restore
export RETRY_SLEEP_CMD=:
echo ""

# ── Summary ───────────────────────────────────────────────────────────────────

echo "Results: ${PASS} passed, ${FAIL} failed"
echo ""
if [[ $FAIL -gt 0 ]]; then
  exit 1
fi
