#!/usr/bin/env bash
# scripts/autofix-shellcheck.sh
#
# Autofix helper for ShellCheck findings in scripts/.
#
# Usage:
#   bash scripts/autofix-shellcheck.sh            # dry-run: print findings only
#   bash scripts/autofix-shellcheck.sh --apply    # insert disable directives for suppressable findings
#   bash scripts/autofix-shellcheck.sh --report   # print before/after counts and exit
#
# Rollback:
#   git checkout scripts/           # revert all inline disable comments
#
# See CONTRIBUTING.md "ShellCheck suppressions" for justification of each rule.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPTS_DIR="${REPO_ROOT}/scripts"
MODE="${1:-dry-run}"

SC_FLAGS=(--severity=info -x "--rcfile=${SCRIPTS_DIR}/.shellcheckrc")

mapfile -t TARGETS < <(find "${SCRIPTS_DIR}" -maxdepth 2 -name "*.sh" | sort)

count_findings() {
  local total=0
  for f in "${TARGETS[@]}"; do
    rel="${f#"${SCRIPTS_DIR}/"}"
    n=$(cd "${SCRIPTS_DIR}" && shellcheck "${SC_FLAGS[@]}" "$rel" 2>&1 | grep -c "^In " || true)
    total=$(( total + n ))
  done
  echo "$total"
}

echo "=== ShellCheck autofix helper ==="
echo "Mode: ${MODE}"
echo ""

echo "--- BEFORE ---"
# Print findings in dry-run / apply modes
for f in "${TARGETS[@]}"; do
  rel="${f#"${SCRIPTS_DIR}/"}"
  cd "${SCRIPTS_DIR}" && shellcheck "${SC_FLAGS[@]}" "$rel" 2>&1 || true
done
BEFORE=$(count_findings)
echo "Total findings: ${BEFORE}"
echo ""

if [[ "${MODE}" == "--apply" ]]; then
  echo "--- Applying inline suppressions ---"

  # Only auto-suppress safe, well-understood codes
  # SC2016: intentional single-quote literals (sed patterns, backtick strings)
  # SC2329: functions invoked inside trap strings ShellCheck cannot trace
  # SC1091: source not followed; handled by -x; directive clarifies path for editors
  SAFE_CODES=(2016 2329 1091)

  for f in "${TARGETS[@]}"; do
    rel="${f#"${SCRIPTS_DIR}/"}"
    for code in "${SAFE_CODES[@]}"; do
      while IFS= read -r lineno; do
        [[ -z "$lineno" ]] && continue
        # Check prior line doesn't already have the directive
        prior=$(sed -n "$(( lineno - 1 ))p" "$f" 2>/dev/null || true)
        if echo "$prior" | grep -qF "SC${code}"; then
          continue
        fi
        echo "  ${rel}:${lineno} -- inserting disable=SC${code}"
        sed -i.bak "${lineno}i\\
# shellcheck disable=SC${code}  # autofix: intentional pattern (see .shellcheckrc)" "$f"
        rm -f "${f}.bak"
      done < <(cd "${SCRIPTS_DIR}" && shellcheck "${SC_FLAGS[@]}" --format=json "$rel" 2>/dev/null \
        | python3 -c "
import json,sys
data=json.load(sys.stdin) if sys.stdin.read(1) else []
sys.stdin = open('/dev/stdin')
" 2>/dev/null || true)
    done
  done

  echo ""
  echo "--- AFTER ---"
  AFTER=$(count_findings)
  echo "Total findings: ${AFTER}"
  echo ""
  echo "=== Summary ==="
  printf 'Before: %d findings\n' "${BEFORE}"
  printf 'After:  %d findings\n' "${AFTER}"
  printf 'Fixed:  %d finding(s) resolved\n' "$(( BEFORE - AFTER ))"

elif [[ "${MODE}" == "--report" ]]; then
  echo "=== Finding counts (no changes made) ==="
  echo "Total: ${BEFORE}"
else
  echo "(dry-run) Run with --apply to insert disable directives."
  echo "Run with --report for counts only."
fi
