#!/usr/bin/env bash
# scripts/tests/test-resilience.sh
#
# Failure tests for the with_timeout resilience helper in scripts/retry.sh
# and its application across validate-arch-diagram.sh, check-wrapper-parity.sh,
# and ci-soft-gate.sh.
#
# Run from repo root:  bash scripts/tests/test-resilience.sh
# Exit code: 0 = all passed, 1 = one or more failed.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

# shellcheck source=tests/test-harness.sh
source "$(dirname "$0")/test-harness.sh"

echo ""
echo "=== test-resilience.sh ==="
echo ""

# Load retry.sh with no-op sleep so watchdog fires immediately in tests
RETRY_SLEEP_CMD=:
export RETRY_SLEEP_CMD
# shellcheck source=../retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"

# --- helper stubs ---

cmd_succeeds() { return 0; }
cmd_fails()    { return 7; }
# cmd_blocks: infinite busy-loop terminated by SIGTERM from the watchdog.
# SIGTERM causes bash to exit with 128+15=143, which with_timeout maps to 124.
cmd_blocks()   { while :; do :; done; }

_CALL_COUNT_FILE=$(mktemp)
trap 'rm -f "${_CALL_COUNT_FILE}"' EXIT
cmd_fail_once() {
  local n
  n=$(cat "${_CALL_COUNT_FILE}" 2>/dev/null || echo 0)
  echo $(( n + 1 )) > "${_CALL_COUNT_FILE}"
  [[ $n -eq 0 ]] && return 1
  return 0
}

# --- Test 1: success within time limit ---

echo "Test 1: with_timeout passes through a fast command (exit 0)"
set +e
with_timeout 99 cmd_succeeds
rc=$?
set -e
assert_eq "exit 0 on success" "0" "$rc"
echo ""

# --- Test 2: propagates natural failure exit code ---

echo "Test 2: with_timeout propagates non-zero exit from command"
set +e
with_timeout 99 cmd_fails
rc=$?
set -e
assert_eq "exit 7 from cmd_fails" "7" "$rc"
echo ""

# --- Test 3: returns 124 when command is killed ---

echo "Test 3: with_timeout returns 124 when command times out"
set +e
out=$(with_timeout 0 cmd_blocks 2>&1)
rc=$?
set -e
assert_eq      "exit 124 on timeout"    "124"     "$rc"
assert_contains "timeout message"       "killed"  "$out"
echo ""

# --- Test 4: retry_with_backoff retries after timeout ---

echo "Test 4: retry_with_backoff retries a cmd that initially fails"
echo 0 > "${_CALL_COUNT_FILE}"
set +e
out=$(retry_with_backoff 3 0 0 cmd_fail_once 2>&1)
rc=$?
set -e
assert_eq      "succeeds on 2nd attempt"   "0"       "$rc"
assert_contains "retry message"            "retrying" "$out"
echo ""

# --- Test 5: validate-arch-diagram.sh runs cleanly ---

echo "Test 5: validate-arch-diagram.sh runs cleanly (with_timeout wraps grep)"
set +e
out=$(RETRY_SLEEP_CMD=: bash "${REPO_ROOT}/scripts/validate-arch-diagram.sh" 2>&1)
rc=$?
set -e
assert_eq      "exit 0 on clean repo"    "0"              "$rc"
assert_contains "paths verified message" "paths verified" "$out"
echo ""

# --- Test 6: with_timeout correctly returns 124 on a hung command ---

echo "Test 6: with_timeout returns 124 for a command that hangs"
_cmd_hang() { while :; do :; done; }
set +e
out=$(with_timeout 0 _cmd_hang 2>&1)
rc=$?
set -e
assert_eq      "exit 124 for hang"   "124"    "$rc"
assert_contains "killed message"     "killed" "$out"
echo ""

# --- Test 7: ci-soft-gate.sh advisory mode exits 0 even on find timeout ---

echo "Test 7: ci-soft-gate.sh advisory mode exits 0 when find times out"
set +e
out=$(RETRY_SLEEP_CMD=: TIMEOUT_DEFAULT_S=0 bash "${REPO_ROOT}/scripts/ci-soft-gate.sh" 2>&1)
rc=$?
set -e
assert_eq      "advisory exits 0"    "0"        "$rc"
assert_contains "timeout warning"    "timed out" "$out"
echo ""

# --- Summary ---

print_results
