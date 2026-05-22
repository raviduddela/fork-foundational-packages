#!/usr/bin/env bash
# ci-observe.sh
#
# Orchestrates all repo CI checks with structured observability output.
#
# For every check it emits:
#   1. A JSON log line to stdout — machine-readable, ingestable by any log aggregator
#      (Datadog, Splunk, CloudWatch Logs, etc.)
#   2. A GitHub Actions Step Summary (Markdown table) when $GITHUB_STEP_SUMMARY is set
#
# Usage:
#   bash scripts/ci-observe.sh           # runs all checks, emits JSON + summary
#   bash scripts/ci-observe.sh --json    # JSON log lines only (no human progress output)
#
# JSON log line format (one object per line — NDJSON / JSON Lines):
#   {"timestamp":"<ISO8601>","check":"<name>","status":"pass|fail",
#    "duration_ms":<int>,"items_checked":<int>,"detail":"<msg>"}
#
# Where to view the output:
#   - Locally:       stdout when running this script
#   - GitHub Actions: "Summary" tab of the workflow run (Actions UI)
#   - Log aggregator: ingest stdout of the CI job; filter on check="arch-paths" etc.
#
# See CONTRIBUTING.md § "Observability" for full details.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
JSON_ONLY=0
[[ "${1:-}" == "--json" ]] && JSON_ONLY=1

OVERALL_STATUS=0  # track whether any check failed

# ─── resilience helper ───────────────────────────────────────────────────────

# Source retry-with-backoff helper.
# Tuning parameters (set in environment to override defaults):
#   RETRY_MAX           — max attempts per check    (default: 3)
#   RETRY_INITIAL_DELAY — initial backoff in seconds (default: 2)
#   RETRY_MAX_DELAY     — backoff cap in seconds     (default: 16)
# Set RETRY_SLEEP_CMD=: to skip real sleeps (used by test suite).
: "${RETRY_MAX:=3}"
: "${RETRY_INITIAL_DELAY:=2}"
: "${RETRY_MAX_DELAY:=16}"
# shellcheck source=retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"

# ─── helpers ────────────────────────────────────────────────────────────────

now_iso() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }

# Millisecond timestamp: GNU date supports %3N; macOS/BSD date does not.
# Fall back to python3 (always present on macOS) then plain seconds.
now_ms() {
  date +%s%3N 2>/dev/null | grep -E '^[0-9]{13}$' \
    || python3 -c "import time; print(int(time.time()*1000))" 2>/dev/null \
    || echo $(( $(date +%s) * 1000 ))
}

# emit_log <check> <status> <duration_ms> <items_checked> <detail>
emit_log() {
  local check="$1" status="$2" duration_ms="$3" items="$4" detail="$5"
  printf '{"timestamp":"%s","check":"%s","status":"%s","duration_ms":%s,"items_checked":%s,"detail":"%s"}\n' \
    "$(now_iso)" "$check" "$status" "$duration_ms" "$items" "$detail"
}

# run_check <check_name> <items_label> <expected_items> <script_path>
# Runs the script, measures wall time, extracts item count, emits JSON log line.
# Returns the script's exit code.
run_check() {
  local name="$1" label="$2" expected_items="$3" script="$4"
  local t_start t_end duration_ms status detail items

  [[ $JSON_ONLY -eq 0 ]] && echo ">>> ${name}" >&2

  t_start=$(now_ms)

  # Capture output; preserve exit code; retry on transient failures
  local out exit_code=0
  out=$(retry_with_backoff "$RETRY_MAX" "$RETRY_INITIAL_DELAY" "$RETRY_MAX_DELAY" \
          bash "${REPO_ROOT}/${script}" 2>&1) || exit_code=$?

  t_end=$(now_ms)
  duration_ms=$((t_end - t_start))

  # Extract items_checked from script output heuristics
  items="${expected_items}"
  if [[ "$out" =~ ([0-9]+)[[:space:]]+(paths|plans|wrapper|package) ]]; then
    items="${BASH_REMATCH[1]}"
  fi

  if [[ $exit_code -eq 0 ]]; then
    status="pass"
    detail="$(echo "$out" | grep -E '✓' | tail -1 | sed 's/[[:space:]]*//' | head -c 80 || echo "ok")"
    [[ $JSON_ONLY -eq 0 ]] && echo "$out" >&2
  else
    status="fail"
    detail="$(echo "$out" | grep -E '✗|ERROR' | head -1 | sed 's/[[:space:]]*//' | head -c 80 || echo "failed")"
    [[ $JSON_ONLY -eq 0 ]] && echo "$out" >&2
    OVERALL_STATUS=1
  fi

  emit_log "$name" "$status" "$duration_ms" "$items" "$detail"
  echo "    ${status} in ${duration_ms}ms (${items} ${label})" >&2

  # Append row to GitHub Step Summary if available
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    local icon="✅"
    [[ "$status" == "fail" ]] && icon="❌"
    # %s are printf format specifiers, not shell variable expansions (SC2016 false positive)
    # shellcheck disable=SC2016
    printf '| %s | `%s` | %s | %s ms | %s |\n' \
      "$icon" "$name" "$status" "$duration_ms" "$items ${label}" \
      >> "${GITHUB_STEP_SUMMARY}"
  fi

  return "$exit_code"
}

# ─── GitHub Step Summary header ─────────────────────────────────────────────

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo "## CI Check Results"
    echo ""
    echo "| | Check | Status | Duration | Coverage |"
    echo "|---|---|---|---|---|"
  } >> "${GITHUB_STEP_SUMMARY}"
fi

# ─── Run all checks ──────────────────────────────────────────────────────────

[[ $JSON_ONLY -eq 0 ]] && echo "=== CI observability run: $(now_iso) ===" >&2

run_check "arch-paths"     "paths checked"  "10"  "scripts/validate-arch-diagram.sh"   || true
run_check "wrapper-parity" "pairs checked"  "7"   "scripts/check-wrapper-parity.sh"    || true
run_check "plan-schema"    "plans checked"  "202" "scripts/contract-test-plan-schema.sh" || true

# ─── GitHub Step Summary footer ──────────────────────────────────────────────

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  {
    echo ""
    if [[ $OVERALL_STATUS -eq 0 ]]; then
      echo "**All checks passed** — repo is healthy ✅"
    else
      echo "**One or more checks failed** — see step logs for details ❌"
    fi
    echo ""
    echo "_Generated by \`scripts/ci-observe.sh\` at $(now_iso)_"
  } >> "${GITHUB_STEP_SUMMARY}"
fi

# ─── Final result ────────────────────────────────────────────────────────────

if [[ $OVERALL_STATUS -eq 0 ]]; then
  [[ $JSON_ONLY -eq 0 ]] && echo "=== All checks passed ✓ ===" >&2
  exit 0
else
  [[ $JSON_ONLY -eq 0 ]] && echo "=== One or more checks FAILED ===" >&2
  exit 1
fi
