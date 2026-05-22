#!/usr/bin/env bash
# scripts/measure-coverage.sh
#
# Measures line coverage of a bash script as exercised by a test suite.
# The target script must contain the optional DEBUG trap block:
#
#   if [[ -n "${COVERAGE_LOG:-}" ]]; then
#     trap "echo \${LINENO} >> \"${COVERAGE_LOG}\"" DEBUG
#   fi
#
# When COVERAGE_LOG is set, every executed line number is appended to the file.
# Normal operation is unaffected (COVERAGE_LOG is unset).
#
# Usage:
#   bash scripts/measure-coverage.sh <target_script> <test_script>
#
# Output:
#   target:                <basename>
#   total_non_blank_lines: N
#   covered_lines:         N
#   coverage:              N%

set -uo pipefail

TARGET="${1:?"Usage: $0 <target_script> <test_script>"}"
TEST_SCRIPT="${2:?"Usage: $0 <target_script> <test_script>"}"
TARGET_BASE="$(basename "${TARGET}")"

COVERAGE_FILE="$(mktemp)"
export COVERAGE_LOG="${COVERAGE_FILE}"
trap 'rm -f "${COVERAGE_FILE}"' EXIT

# Total lines = non-blank + non-comment lines (minus 1 for shebang)
TOTAL=$(grep -cvE '^\s*(#|$)' "${TARGET}" | tr -d ' ')
TOTAL=$(( TOTAL - 1 ))

# Run test suite with COVERAGE_LOG exported (cascades into child processes)
bash "${TEST_SCRIPT}" > /dev/null 2>&1 || true

# Count unique line numbers written by the DEBUG trap
COVERED=$(sort -n -u "${COVERAGE_FILE}" | wc -l | tr -d ' ')

PCT=0
[[ "${TOTAL}" -gt 0 ]] && PCT=$(( COVERED * 100 / TOTAL ))

printf 'target:                  %s\n'  "${TARGET_BASE}"
printf 'total_non_blank_lines:   %d\n'  "${TOTAL}"
printf 'covered_lines:           %d\n'  "${COVERED}"
printf 'coverage:                %d%%\n' "${PCT}"

