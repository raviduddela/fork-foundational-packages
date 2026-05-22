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
# Exit 0  → all contracts satisfied
# Exit 1  → one or more violations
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
if [[ ${TOTAL_FAILURES} -eq 0 ]]; then
  echo "All contract checks passed ✓"
  exit 0
else
  die "${TOTAL_FAILURES} contract check(s) failed"
fi
