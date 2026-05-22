#!/usr/bin/env bash
# scripts/tests/test-harness.sh
#
# Shared test harness sourced by all bash unit tests in scripts/tests/.
# Provides: PASS/FAIL counters, assert_eq, assert_contains, print_results.
#
# Usage (in a test script):
#   # shellcheck source=test-harness.sh
#   source "$(dirname "$0")/test-harness.sh"
#   ...tests...
#   print_results

PASS=0
FAIL=0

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

assert_contains() {
  local description="$1" needle="$2" haystack="$3"
  if echo "${haystack}" | grep -qF "${needle}"; then
    echo "  ✅  PASS: ${description}"
    PASS=$(( PASS + 1 ))
  else
    echo "  ❌  FAIL: ${description}"
    echo "       expected to contain: ${needle}"
    echo "       actual output: ${haystack}"
    FAIL=$(( FAIL + 1 ))
  fi
}

# Print final results and exit non-zero if any assertions failed.
print_results() {
  echo "Results: ${PASS} passed, ${FAIL} failed"
  echo ""
  if [[ $FAIL -gt 0 ]]; then
    exit 1
  fi
}
