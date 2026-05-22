#!/usr/bin/env bash
# contract-test-plan-schema.sh
#
# CONTRACT: every plan.sh must declare:
#   1. pkg_name="..."          (non-empty string)
#   2. pkg_origin="..."        (non-empty string)
#   3. pkg_version="..."  OR  pkg_version() { (dynamic version function)
#
# Additionally, a golden snapshot of all known linux/ pkg_name values is kept at
# scripts/golden/plan-names.txt. If the snapshot is present, this script also
# asserts that the current set of pkg_names matches it exactly.
#
# Exit 0  → all contracts satisfied (strict mode)
# Exit 0  → always (warn-only: CONTRACT_WARN_ONLY=1)
# Exit 1  → one or more violations (strict mode only)
#
# Feature flag: CONTRACT_WARN_ONLY
#   Default:  0  (strict -- exits 1 on any violation)
#   Advisory: 1  (prints warnings but always exits 0)
#   Use during schema migrations or contributor onboarding.
#   Rollback: unset CONTRACT_WARN_ONLY (or set to 0)
#
# Telemetry: set EMIT_LOG=1 to emit a JSON line on exit including flag state.
#   {timestamp, check, status, duration_ms, items_checked, detail, warn_only}
#
# To update the golden snapshot intentionally:
#   bash scripts/contract-test-plan-schema.sh --update-golden
#
# See CONTRIBUTING.md § "Contract tests" for full update instructions.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_FILE="${REPO_ROOT}/scripts/golden/plan-names.txt"
UPDATE_GOLDEN=0

if [[ "${1:-}" == "--update-golden" ]]; then
  UPDATE_GOLDEN=1
fi

die() { echo "ERROR: $*" >&2; exit 1; }

# --- Feature flag -----------------------------------------------------------
# CONTRACT_WARN_ONLY=1  advisory mode: always exits 0, violations are warnings.
# CONTRACT_WARN_ONLY=0  strict mode (default): exits 1 on any violation.
CONTRACT_WARN_ONLY="${CONTRACT_WARN_ONLY:-0}"

# --- Structured logging helpers (activated by EMIT_LOG=1) -------------------
_T0=0
if [[ -n "${EMIT_LOG:-}" ]]; then
  # Invoked inside the EXIT trap string; ShellCheck cannot trace calls inside single-quoted trap bodies.
  # shellcheck disable=SC2329
  now_iso() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
  now_ms() {
    date +%s%3N 2>/dev/null | grep -qE '^[0-9]{13}$' && date +%s%3N && return
    python3 -c "import time; print(int(time.time()*1000))" 2>/dev/null && return
    echo $(( $(date +%s) * 1000 ))
  }
  # Invoked inside the EXIT trap string; ShellCheck cannot trace calls inside single-quoted trap bodies.
  # shellcheck disable=SC2329
  emit_log() {
    local status="$1" items="$2" detail="$3"
    local warn_only
    warn_only="$( [[ "$CONTRACT_WARN_ONLY" == "1" ]] && echo "true" || echo "false" )"
    printf '{"timestamp":"%s","check":"contract-test-plan-schema","status":"%s","duration_ms":%d,"items_checked":%d,"detail":"%s","warn_only":%s}\n' \
      "$(now_iso)" "$status" "$(( $(now_ms) - _T0 ))" "$items" "$detail" "$warn_only"
  }
  _T0=$(now_ms)
  # SC2154: _ec/_dur/_t1 assigned inside trap body; ShellCheck cannot see inside single-quoted strings.
  # shellcheck disable=SC2154
  trap '_ec=$?; _t1=$(now_ms); _dur=$(( _t1 - _T0 ))
    if [[ $_ec -eq 0 ]]; then
      emit_log "pass" "${_ITEMS_CHECKED:-0}" "All checks passed"
    else
      emit_log "fail" "${_ITEMS_CHECKED:-0}" "${TOTAL_FAILURES:-?} check(s) failed"
    fi' EXIT
fi
# ----------------------------------------------------------------------------

# ─── Schema contract ────────────────────────────────────────────────────────

SCHEMA_FAILURES=0

echo "=== plan.sh schema contract ==="

while IFS= read -r plan_file; do
  rel="${plan_file#"${REPO_ROOT}/"}"
  has_name=0
  has_origin=0
  has_version=0

  # Single grep pass reads each file once (was 4 separate greps — 808 forks → 202 forks).
  # Bash plan.sh:        pkg_name="value"  or  pkg_name=value  (with or without quotes)
  # PowerShell plan.ps1: $pkg_name="value" or  $pkg_name = "value" (spaces around =)
  matched="$(grep -E '^(\$)?(pkg_name|pkg_origin|pkg_version)\s*=\s*"?[^"[:space:]]+"?|^pkg_version\(\)' \
    "${plan_file}" 2>/dev/null || true)"

  # Pure-bash glob checks — no subprocess forks
  [[ "$matched" == *"pkg_name"*    ]] && has_name=1
  [[ "$matched" == *"pkg_origin"*  ]] && has_origin=1
  [[ "$matched" == *"pkg_version"* ]] && has_version=1

  if [[ ${has_name} -eq 1 && ${has_origin} -eq 1 && ${has_version} -eq 1 ]]; then
    echo "  ✓  ${rel}"
  else
    echo "  ✗  ${rel}" >&2
    [[ ${has_name}    -eq 0 ]] && echo "       missing: pkg_name"    >&2
    [[ ${has_origin}  -eq 0 ]] && echo "       missing: pkg_origin"  >&2
    [[ ${has_version} -eq 0 ]] && echo "       missing: pkg_version= or pkg_version()" >&2
    SCHEMA_FAILURES=$((SCHEMA_FAILURES + 1))
  fi
done < <(find "${REPO_ROOT}/linux" "${REPO_ROOT}/windows" -name "plan.sh" -o -name "plan.ps1" | sort)

echo ""
if [[ ${SCHEMA_FAILURES} -eq 0 ]]; then
  echo "Schema contract: all plans pass ✓"
else
  echo "Schema contract: ${SCHEMA_FAILURES} violation(s)" >&2
fi

# ─── Golden snapshot contract ────────────────────────────────────────────────

echo ""
echo "=== pkg_name golden snapshot ==="

# Collect current set of pkg_name values from linux/ plan.sh files only.
# Windows plans use different syntax and are excluded from the golden file.
#
# Handles both syntaxes found in the repo:
#   Quoted:   pkg_name="curl"    (majority of plans)
#   Unquoted: pkg_name=raml2html  (7 plans as of initial golden snapshot)
# The previous grep '^pkg_name="[^"]*"' missed the unquoted form, silently
# excluding those 7 packages from drift detection.
CURRENT_NAMES="$(
  grep -rh -E '^pkg_name="?[^"[:space:]]+"?' "${REPO_ROOT}/linux" \
    | sed 's/^pkg_name=//;s/^"//;s/"$//' \
    | sort -u
)"

if [[ ${UPDATE_GOLDEN} -eq 1 ]]; then
  mkdir -p "${REPO_ROOT}/scripts/golden"
  echo "${CURRENT_NAMES}" > "${GOLDEN_FILE}"
  COUNT="$(echo "${CURRENT_NAMES}" | wc -l | tr -d ' ')"
  echo "  Golden snapshot updated: ${COUNT} package names written to scripts/golden/plan-names.txt ✓"
  GOLDEN_FAILURES=0
elif [[ ! -f "${GOLDEN_FILE}" ]]; then
  echo "  SKIP: golden file not found at scripts/golden/plan-names.txt" >&2
  echo "  Run with --update-golden to create it." >&2
  GOLDEN_FAILURES=0
else
  GOLDEN_NAMES="$(cat "${GOLDEN_FILE}")"
  DIFF_OUTPUT="$(diff <(echo "${GOLDEN_NAMES}") <(echo "${CURRENT_NAMES}") || true)"

  if [[ -z "${DIFF_OUTPUT}" ]]; then
    COUNT="$(echo "${CURRENT_NAMES}" | wc -l | tr -d ' ')"
    echo "  Golden snapshot matches (${COUNT} package names) ✓"
    GOLDEN_FAILURES=0
  else
    echo "  ✗  Golden snapshot DIVERGED:" >&2
    # ${var//search/replace} cannot prefix each line; sed is the right tool here (SC2001 not applicable)
    # shellcheck disable=SC2001
    echo "${DIFF_OUTPUT}" | sed 's/^/       /' >&2
    echo "" >&2
    echo "  Lines starting with '<' are in the golden file but not in the repo (removed/renamed)." >&2
    echo "  Lines starting with '>' are in the repo but not in the golden file (newly added)." >&2
    echo "  To accept this change: bash scripts/contract-test-plan-schema.sh --update-golden" >&2
    GOLDEN_FAILURES=1
  fi
fi

# ─── Final result ────────────────────────────────────────────────────────────

echo ""
TOTAL_FAILURES=$((SCHEMA_FAILURES + GOLDEN_FAILURES))
# Export counters for EMIT_LOG EXIT trap
_ITEMS_CHECKED=$(( SCHEMA_FAILURES + GOLDEN_FAILURES ))
export _ITEMS_CHECKED TOTAL_FAILURES

if [[ ${TOTAL_FAILURES} -eq 0 ]]; then
  echo "All contract checks passed ✓"
  exit 0
elif [[ "$CONTRACT_WARN_ONLY" == "1" ]]; then
  echo "WARN: ${TOTAL_FAILURES} contract check(s) failed (CONTRACT_WARN_ONLY=1 -- advisory, exit 0)" >&2
  exit 0
else
  die "${TOTAL_FAILURES} contract check(s) failed"
fi
