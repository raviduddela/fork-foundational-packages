#!/usr/bin/env bash
# ci-soft-gate.sh
#
# CI health report with configurable soft/hard gating.
#
# Default mode (SOFT_GATE_STRICT unset or 0): ADVISORY — always exits 0.
#   Warnings appear as ⚠️ in the Step Summary but never block merges.
#
# Strict mode (SOFT_GATE_STRICT=1): HARD GATE — exits 1 if any threshold is breached.
#   Use this to enforce quality gates in a required status check.
#
# ── Flag lifecycle ──────────────────────────────────────────────────────────
#   Name:        SOFT_GATE_STRICT
#   Type:        Environment variable (0 or 1)
#   Default:     0 (advisory / non-blocking)
#   Created:     2026-05-22
#   Enable:      export SOFT_GATE_STRICT=1
#   Disable:     unset SOFT_GATE_STRICT  (or set to 0)
#   Remove when: soft gate is promoted to a permanent required status check
#                (at that point, remove the flag and always exit non-zero on warnings)
#
# ── Thresholds ──────────────────────────────────────────────────────────────
#   - Architecture path coverage  < 100% → WARN / FAIL (strict)
#   - Wrapper parity coverage     < 100% → WARN / FAIL (strict)
#   - Plan metadata schema        < 100% → WARN / FAIL (strict)
#   - Plan count drift            > 5%   → WARN / FAIL (strict)
#
# Output:
#   - Human-readable report to stderr
#   - GitHub Actions Step Summary (Markdown) when $GITHUB_STEP_SUMMARY is set
#   - JSON metrics line to stdout
#
# Usage:
#   bash scripts/ci-soft-gate.sh                    # advisory (exit 0 always)
#   SOFT_GATE_STRICT=1 bash scripts/ci-soft-gate.sh # strict   (exit 1 on warnings)
#
# See CONTRIBUTING.md § "Soft coverage gating" for full details.

set -uo pipefail
# NOTE: -e is intentionally NOT set — exit code is managed explicitly at the end.

# Read flag — default 0 (advisory)
SOFT_GATE_STRICT="${SOFT_GATE_STRICT:-0}"

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GOLDEN_FILE="${REPO_ROOT}/scripts/golden/plan-names.txt"

# Source resilience helper. with_timeout guards find|wc against slow filesystems.
# Tuning: TIMEOUT_DEFAULT_S (default 30s); RETRY_SLEEP_CMD=: for tests.
: "${TIMEOUT_DEFAULT_S:=30}"
# shellcheck source=retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"

now_iso() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
now_ms() {
  date +%s%3N 2>/dev/null | grep -qE '^[0-9]{13}$' && date +%s%3N \
    || python3 -c "import time; print(int(time.time()*1000))" 2>/dev/null \
    || echo $(( $(date +%s) * 1000 ))
}

WARN_COUNT=0

warn() {
  echo "  ⚠️  ADVISORY: $*" >&2
  WARN_COUNT=$((WARN_COUNT + 1))
}

info() { echo "  ✅  $*" >&2; }

# ─── 1. Architecture path coverage ──────────────────────────────────────────

t0=$(now_ms)
ARCH_DOC="${REPO_ROOT}/docs/architecture.md"
TOTAL_PATHS=0
PASS_PATHS=0
if [[ -f "${ARCH_DOC}" ]]; then
  while IFS= read -r rel; do
    TOTAL_PATHS=$((TOTAL_PATHS + 1))
    [[ -e "${REPO_ROOT}/${rel}" ]] && PASS_PATHS=$((PASS_PATHS + 1))
  done < <(grep -oE 'path: [a-zA-Z0-9._/\-]+' "${ARCH_DOC}" | sed 's/^path: //' | sort -u)
fi
t1=$(now_ms)
PATH_DURATION=$((t1 - t0))

if [[ $TOTAL_PATHS -eq 0 ]]; then
  PATH_PCT=0
else
  PATH_PCT=$(( PASS_PATHS * 100 / TOTAL_PATHS ))
fi

PATH_STATUS="pass"
if [[ $PATH_PCT -lt 100 ]]; then
  warn "Architecture path coverage ${PATH_PCT}% (${PASS_PATHS}/${TOTAL_PATHS}) — expected 100%"
  PATH_STATUS="warn"
else
  info "Architecture path coverage 100% (${PASS_PATHS}/${TOTAL_PATHS})"
fi

# ─── 2. Wrapper parity coverage ──────────────────────────────────────────────

t0=$(now_ms)
TOTAL_PAIRS=0
PASS_PAIRS=0
# Pairs list mirrors check-wrapper-parity.sh
check_pair_soft() {
  local a="$1" b="$2"
  TOTAL_PAIRS=$((TOTAL_PAIRS + 1))
  [[ -f "${REPO_ROOT}/${a}" && -f "${REPO_ROOT}/${b}" ]] || return 0
  diff -q "${REPO_ROOT}/${a}" "${REPO_ROOT}/${b}" > /dev/null 2>&1 && PASS_PAIRS=$((PASS_PAIRS + 1))
}
check_pair_soft \
  "linux/bootstrap/build-tools/cross-tools/build-tools-rust/x86_64-linux/rustc-wrapper.sh" \
  "linux/development/compilers/rust/glibc/x86_64-linux/rustc-wrapper.sh"
check_pair_soft \
  "linux/development/tools/misc/binutils/ld-wrapper.sh" \
  "linux/bootstrap/stage0/binutils/ld-wrapper.sh"
check_pair_soft \
  "linux/development/tools/misc/binutils/ld-wrapper.sh" \
  "linux/bootstrap/stage1/binutils/x86_64-linux/ld-wrapper.sh"
check_pair_soft \
  "linux/development/tools/misc/binutils/ld-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-tools/build-tools-binutils/ld-wrapper.sh"
check_pair_soft \
  "linux/development/tools/misc/binutils/ld-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-compiler/native-cross-binutils/ld-wrapper.sh"
check_pair_soft \
  "linux/development/compilers/gcc/14/base/x86_64-linux/cc-wrapper.sh" \
  "linux/bootstrap/stage1/gcc/x86_64-linux/cc-wrapper.sh"
check_pair_soft \
  "linux/development/compilers/gcc/14/base/x86_64-linux/cc-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-tools/build-tools-gcc/x86_64-linux/cc-wrapper.sh"
t1=$(now_ms)
WRAPPER_DURATION=$((t1 - t0))

WRAPPER_STATUS="pass"
if [[ $TOTAL_PAIRS -gt 0 ]]; then
  WRAPPER_PCT=$(( PASS_PAIRS * 100 / TOTAL_PAIRS ))
else
  WRAPPER_PCT=100
fi
if [[ $WRAPPER_PCT -lt 100 ]]; then
  warn "Wrapper parity coverage ${WRAPPER_PCT}% (${PASS_PAIRS}/${TOTAL_PAIRS} pairs) — expected 100%"
  WRAPPER_STATUS="warn"
else
  info "Wrapper parity coverage 100% (${PASS_PAIRS}/${TOTAL_PAIRS} pairs)"
fi

# ─── 3. Plan schema coverage ─────────────────────────────────────────────────

t0=$(now_ms)
TOTAL_PLANS=0
PASS_PLANS=0
while IFS= read -r plan_file; do
  TOTAL_PLANS=$((TOTAL_PLANS + 1))
  matched="$(grep -E '^(\$)?(pkg_name|pkg_origin|pkg_version)\s*=\s*"?[^"[:space:]]+"?|^pkg_version\(\)' \
    "${plan_file}" 2>/dev/null || true)"
  has_name=0; has_origin=0; has_version=0
  [[ "$matched" == *"pkg_name"*    ]] && has_name=1
  [[ "$matched" == *"pkg_origin"*  ]] && has_origin=1
  [[ "$matched" == *"pkg_version"* ]] && has_version=1
  [[ $has_name -eq 1 && $has_origin -eq 1 && $has_version -eq 1 ]] && PASS_PLANS=$((PASS_PLANS + 1))
done < <(find "${REPO_ROOT}/linux" "${REPO_ROOT}/windows" -name "plan.sh" -o -name "plan.ps1" | sort)
t1=$(now_ms)
SCHEMA_DURATION=$((t1 - t0))

if [[ $TOTAL_PLANS -gt 0 ]]; then
  SCHEMA_PCT=$(( PASS_PLANS * 100 / TOTAL_PLANS ))
else
  SCHEMA_PCT=0
fi
SCHEMA_STATUS="pass"
if [[ $SCHEMA_PCT -lt 100 ]]; then
  warn "Plan schema coverage ${SCHEMA_PCT}% (${PASS_PLANS}/${TOTAL_PLANS} plans) — expected 100%"
  SCHEMA_STATUS="warn"
else
  info "Plan schema coverage 100% (${PASS_PLANS}/${TOTAL_PLANS} plans)"
fi

# ─── 4. Plan count drift ─────────────────────────────────────────────────────

GOLDEN_COUNT=0
DRIFT_PCT=0
DRIFT_STATUS="pass"

if [[ -f "${GOLDEN_FILE}" ]]; then
  GOLDEN_COUNT=$(wc -l < "${GOLDEN_FILE}" | tr -d ' ')
  # Count linux-only plans. with_timeout guards find against a hung mount (exit 124 = timeout).
  # shellcheck disable=SC2329  # called via with_timeout; ShellCheck cannot trace indirect invocation
  _count_linux_plans() { find "${REPO_ROOT}/linux" -name "plan.sh" | wc -l | tr -d ' '; }
  find_rc=0
  CURRENT_LINUX=$(with_timeout "${TIMEOUT_DEFAULT_S}" _count_linux_plans) || find_rc=$?
  if [[ $find_rc -eq 124 ]]; then
    warn "Plan count: find timed out after ${TIMEOUT_DEFAULT_S}s -- skipping drift check"
    DRIFT_STATUS="warn"
  fi
  if [[ $GOLDEN_COUNT -gt 0 && ${find_rc} -ne 124 ]]; then
    DIFF=$(( CURRENT_LINUX - GOLDEN_COUNT ))
    DRIFT_PCT=$(( DIFF * 100 / GOLDEN_COUNT ))
    ABS_DRIFT=${DRIFT_PCT#-}   # absolute value
    if [[ $ABS_DRIFT -gt 5 ]]; then
      warn "Plan count drift ${DRIFT_PCT}% (linux plans: current=${CURRENT_LINUX}, golden=${GOLDEN_COUNT}) — threshold ±5%"
      DRIFT_STATUS="warn"
    else
      info "Plan count drift ${DRIFT_PCT}% within ±5% threshold (linux: ${CURRENT_LINUX} vs golden: ${GOLDEN_COUNT})"
    fi
  fi
fi

# ─── Emit JSON metric line ────────────────────────────────────────────────────

printf '{"timestamp":"%s","check":"soft-gate","status":"%s","mode":"%s","path_pct":%s,"wrapper_pct":%s,"schema_pct":%s,"plan_drift_pct":%s,"warnings":%s}\n' \
  "$(now_iso)" \
  "$([[ $WARN_COUNT -eq 0 ]] && echo "pass" || echo "warn")" \
  "$([[ "$SOFT_GATE_STRICT" == "1" ]] && echo "strict" || echo "advisory")" \
  "$PATH_PCT" "$WRAPPER_PCT" "$SCHEMA_PCT" "$DRIFT_PCT" "$WARN_COUNT"

# ─── GitHub Step Summary ──────────────────────────────────────────────────────

if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  GATE_ICON="✅"
  GATE_LABEL="All soft gates healthy"
  [[ $WARN_COUNT -gt 0 ]] && GATE_ICON="⚠️" && GATE_LABEL="${WARN_COUNT} advisory warning(s) — merge not blocked"

  {
    echo "## 📊 Soft Coverage Gate Report"
    echo ""
    echo "> **${GATE_ICON} ${GATE_LABEL}**"
    echo "> _This job is advisory only. It does not block merges._"
    echo ""
    echo "| Metric | Coverage | Threshold | Status |"
    echo "|--------|----------|-----------|--------|"

    path_icon="✅"; [[ "$PATH_STATUS" == "warn" ]] && path_icon="⚠️"
    wrapper_icon="✅"; [[ "$WRAPPER_STATUS" == "warn" ]] && wrapper_icon="⚠️"
    schema_icon="✅"; [[ "$SCHEMA_STATUS" == "warn" ]] && schema_icon="⚠️"
    drift_icon="✅"; [[ "$DRIFT_STATUS" == "warn" ]] && drift_icon="⚠️"

    echo "| ${path_icon} Architecture path coverage | ${PASS_PATHS}/${TOTAL_PATHS} (${PATH_PCT}%) | 100% | ${PATH_STATUS} |"
    echo "| ${wrapper_icon} Wrapper script parity | ${PASS_PAIRS}/${TOTAL_PAIRS} pairs (${WRAPPER_PCT}%) | 100% | ${WRAPPER_STATUS} |"
    echo "| ${schema_icon} Plan metadata schema | ${PASS_PLANS}/${TOTAL_PLANS} plans (${SCHEMA_PCT}%) | 100% | ${SCHEMA_STATUS} |"
    echo "| ${drift_icon} Plan count drift (linux) | ${CURRENT_LINUX} vs ${GOLDEN_COUNT} baseline (${DRIFT_PCT}%) | ±5% | ${DRIFT_STATUS} |"

    echo ""
    echo "### Check durations"
    echo ""
    echo "| Check | Duration |"
    echo "|-------|----------|"
    echo "| Architecture paths | ${PATH_DURATION} ms |"
    echo "| Wrapper parity | ${WRAPPER_DURATION} ms |"
    echo "| Plan schema | ${SCHEMA_DURATION} ms |"

    if [[ $WARN_COUNT -gt 0 ]]; then
      echo ""
      if [[ "$SOFT_GATE_STRICT" == "1" ]]; then
        echo "### ❌ Hard gate failures"
        echo ""
        echo "**SOFT_GATE_STRICT=1** — the following warnings are treated as failures."
      else
        echo "### Advisory warnings"
        echo ""
        echo "The following are informational — they do not block merges."
        echo "Address them before the next release if possible."
        echo "Set \`SOFT_GATE_STRICT=1\` to treat these as failures."
      fi
    fi

    echo ""
    echo "_Generated by \`scripts/ci-soft-gate.sh\` at $(now_iso)_"
    if [[ "$SOFT_GATE_STRICT" == "1" ]]; then
      echo "_Mode: **strict** (\`SOFT_GATE_STRICT=1\`) — exits non-zero on any warning._"
    else
      echo "_Mode: **advisory** (\`SOFT_GATE_STRICT\` unset) — exits 0 always._"
    fi
    echo "_To silence a warning, fix the underlying issue or update thresholds in the script._"
  } >> "${GITHUB_STEP_SUMMARY}"
fi

# ─── Final report ────────────────────────────────────────────────────────────

echo "" >&2
if [[ $WARN_COUNT -eq 0 ]]; then
  echo "Soft gate: all metrics healthy ✅" >&2
  exit 0
else
  if [[ "$SOFT_GATE_STRICT" == "1" ]]; then
    echo "Soft gate: ${WARN_COUNT} warning(s) treated as failure(s) ❌  (SOFT_GATE_STRICT=1)" >&2
    exit 1
  else
    echo "Soft gate: ${WARN_COUNT} advisory warning(s) ⚠️  — non-blocking, merge not prevented" >&2
    echo "  (Set SOFT_GATE_STRICT=1 to treat warnings as failures)" >&2
    exit 0
  fi
fi
