#!/usr/bin/env bash
# scripts/retry.sh — lightweight retry-with-exponential-backoff + timeout helper
#
# Usage (source this file then call the function):
#   source scripts/retry.sh
#   retry_with_backoff <max_retries> <initial_delay_s> <max_delay_s> <command> [args...]
#   with_timeout        <timeout_s>   <command> [args...]  # exit 124 on timeout
#
# Tuning parameters (override via environment or direct arguments):
#
#   RETRY_MAX             Max attempts before giving up           (default: 3)
#   RETRY_INITIAL_DELAY   Seconds to wait after first failure     (default: 2)
#   RETRY_MAX_DELAY       Upper bound on inter-attempt sleep (s)  (default: 16)
#   TIMEOUT_DEFAULT_S     Default seconds before killing a command (default: 30)
#
# The delay doubles after each failure (exponential backoff) and is capped at
# RETRY_MAX_DELAY to prevent unbounded waits in CI.
#
# Exit codes:
#   0  — command eventually succeeded
#   N  — command's last non-zero exit code after all retries exhausted
#
# Rollback:
#   To remove retry behaviour, replace calls to retry_with_backoff with the
#   bare command.  No state is written outside the function; removing the
#   source line and wrapper call is sufficient.
#
# Example:
#   source scripts/retry.sh
#   retry_with_backoff 3 2 16 bash scripts/contract-test-plan-schema.sh
#
# Dry-run / test override:
#   Set RETRY_SLEEP_CMD to a no-op to skip real sleeps in unit tests:
#   RETRY_SLEEP_CMD=: source scripts/retry.sh

set -euo pipefail

# Allow tests to replace 'sleep' with a no-op to keep test runs fast.
: "${RETRY_SLEEP_CMD:=sleep}"

# retry_with_backoff <max_retries> <initial_delay_s> <max_delay_s> <command> [args...]
retry_with_backoff() {
  local max_retries="$1"
  local delay="$2"
  local max_delay="$3"
  shift 3

  local attempt=1
  local rc=0

  while true; do
    rc=0
    "$@" || rc=$?

    if [[ $rc -eq 0 ]]; then
      if [[ $attempt -gt 1 ]]; then
        echo "retry_with_backoff: succeeded on attempt ${attempt}/${max_retries}" >&2
      fi
      return 0
    fi

    if [[ $attempt -ge $max_retries ]]; then
      echo "retry_with_backoff: giving up after ${max_retries} attempt(s), last exit=${rc}" >&2
      return "$rc"
    fi

    echo "retry_with_backoff: attempt ${attempt}/${max_retries} failed (exit=${rc}), retrying in ${delay}s..." >&2
    ${RETRY_SLEEP_CMD} "$delay"

    attempt=$(( attempt + 1 ))
    delay=$(( delay * 2 ))
    [[ $delay -gt $max_delay ]] && delay=$max_delay
  done
}

# with_timeout <timeout_s> <command> [args...]
#
# Runs <command> in background. If it does not finish within <timeout_s> seconds,
# the process is terminated and exit code 124 is returned (GNU timeout(1) convention).
# Works on macOS (no GNU timeout in base) and Linux without extra packages.
#
# Tuning:
#   TIMEOUT_DEFAULT_S=30  default seconds when called without explicit timeout
#   RETRY_SLEEP_CMD=:     substitute sleep for tests (applied to watchdog sleep too)
#
# Rollback: replace with_timeout N cmd with plain cmd; remove the source line.
#
: "${TIMEOUT_DEFAULT_S:=30}"

with_timeout() {
  local timeout_s="${1:?with_timeout: timeout_s required}"
  shift

  "$@" &
  local cmd_pid=$!

  # Watchdog: sleep, then signal the command if it is still running
  (
    ${RETRY_SLEEP_CMD} "$timeout_s"
    if kill -0 "${cmd_pid}" 2>/dev/null; then
      kill "${cmd_pid}" 2>/dev/null || true
    fi
  ) &
  local watchdog_pid=$!

  local rc=0
  wait "${cmd_pid}" 2>/dev/null || rc=$?

  # Reap watchdog regardless
  kill "${watchdog_pid}" 2>/dev/null || true
  wait "${watchdog_pid}" 2>/dev/null || true

  if [[ $rc -eq 0 ]]; then
    return 0
  fi

  # SIGTERM -> 128+15=143; SIGKILL -> 128+9=137: treat both as timeout
  if [[ $rc -eq 143 || $rc -eq 137 ]]; then
    echo "with_timeout: command killed after ${timeout_s}s (exit=${rc})" >&2
    return 124
  fi

  return "$rc"
}
