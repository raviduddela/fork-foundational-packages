#!/usr/bin/env bash
# check-wrapper-parity.sh
#
# Asserts that wrapper script copies which must be byte-for-byte identical
# have not silently diverged. These files are Habitat build-time templates
# (tokens like @program@ are substituted at build time), so each package
# keeps its own copy — but within a family the copies must stay in sync.
#
# Exit 0  → all pairs identical
# Exit 1  → one or more pairs have diverged

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

die() { echo "ERROR: $*" >&2; exit 1; }

# Source resilience helper. with_timeout guards diff against hung I/O.
# Tuning: TIMEOUT_DEFAULT_S (default 5s per diff); RETRY_SLEEP_CMD=: for tests.
: "${TIMEOUT_DEFAULT_S:=5}"
# shellcheck source=retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"

# --- Structured logging helpers (activated by EMIT_LOG=1) -------------------
# Set EMIT_LOG=1 to emit a JSON line: {timestamp,check,status,duration_ms,items_checked,detail}
_PAIRS_CHECKED=0
_T0=0
if [[ -n "${EMIT_LOG:-}" ]]; then
  now_iso() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
  now_ms() {
    date +%s%3N 2>/dev/null | grep -qE '^[0-9]{13}$' && date +%s%3N && return
    python3 -c "import time; print(int(time.time()*1000))" 2>/dev/null && return
    echo $(( $(date +%s) * 1000 ))
  }
  emit_log() {
    local check="$1" status="$2" duration_ms="$3" items="$4" detail="$5"
    printf '{"timestamp":"%s","check":"%s","status":"%s","duration_ms":%s,"items_checked":%s,"detail":"%s"}
'       "$(now_iso)" "$check" "$status" "$duration_ms" "$items" "$detail"
  }
  _T0=$(now_ms)
  # SC2154: _ec/_dur/_t1 are assigned inside the trap body; ShellCheck cannot see inside single-quoted strings.
  # shellcheck disable=SC2154
  trap '_ec=$?; _t1=$(now_ms); _dur=$(( _t1 - _T0 ))
    if [[ $_ec -eq 0 ]]; then
      emit_log "wrapper-parity" "pass" "$_dur" "$_PAIRS_CHECKED" "All $_PAIRS_CHECKED pairs identical"
    else
      emit_log "wrapper-parity" "fail" "$_dur" "$_PAIRS_CHECKED" "${FAILURES} pair(s) diverged"
    fi' EXIT
fi
# ----------------------------------------------------------------------------


FAILURES=0

# Compare two files; print result; increment FAILURES on mismatch.
check_pair() {
  local label="$1" file_a="$2" file_b="$3"
  local abs_a="${REPO_ROOT}/${file_a}"
  local abs_b="${REPO_ROOT}/${file_b}"
  _PAIRS_CHECKED=$(( _PAIRS_CHECKED + 1 ))

  if [[ ! -f "${abs_a}" ]]; then
    echo "  ✗  MISSING reference file: ${file_a}" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi
  if [[ ! -f "${abs_b}" ]]; then
    echo "  ✗  MISSING copy: ${file_b}" >&2
    FAILURES=$((FAILURES + 1))
    return
  fi

  # with_timeout guards against diff hanging on unavailable mounts (exit 124 = timeout).
  local diff_rc=0
  with_timeout "${TIMEOUT_DEFAULT_S}" diff -q "${abs_a}" "${abs_b}" > /dev/null 2>&1 || diff_rc=$?
  if [[ $diff_rc -eq 0 ]]; then
    echo "  ✓  ${label}"
  elif [[ $diff_rc -eq 124 ]]; then
    echo "  ✗  TIMEOUT: ${label} (diff exceeded ${TIMEOUT_DEFAULT_S}s)" >&2
    FAILURES=$((FAILURES + 1))
  else
    echo "  ✗  DIVERGED: ${label}" >&2
    echo "       reference: ${file_a}" >&2
    echo "       diverged:  ${file_b}" >&2
    with_timeout "${TIMEOUT_DEFAULT_S}" diff "${abs_a}" "${abs_b}" >&2 || true
    FAILURES=$((FAILURES + 1))
  fi
}

echo "=== rustc-wrapper.sh parity ==="
check_pair \
  "build-tools-rust vs production rust" \
  "linux/development/compilers/rust/glibc/x86_64-linux/rustc-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-tools/build-tools-rust/x86_64-linux/rustc-wrapper.sh"

echo ""
echo "=== ld-wrapper.sh parity (binutils family) ==="
REFERENCE_LD="linux/development/tools/misc/binutils/ld-wrapper.sh"
for copy in \
  "linux/bootstrap/stage0/binutils/ld-wrapper.sh" \
  "linux/bootstrap/stage1/binutils/x86_64-linux/ld-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-tools/build-tools-binutils/ld-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-compiler/native-cross-binutils/ld-wrapper.sh"
do
  check_pair "$(basename "$(dirname "${copy}")")/ld-wrapper.sh" "${REFERENCE_LD}" "${copy}"
done

echo ""
echo "=== cc-wrapper.sh parity (gcc family) ==="
REFERENCE_CC="linux/development/compilers/gcc/14/base/x86_64-linux/cc-wrapper.sh"
for copy in \
  "linux/bootstrap/stage1/gcc/x86_64-linux/cc-wrapper.sh" \
  "linux/bootstrap/build-tools/cross-tools/build-tools-gcc/x86_64-linux/cc-wrapper.sh"
do
  check_pair "$(basename "$(dirname "${copy}")")/cc-wrapper.sh" "${REFERENCE_CC}" "${copy}"
done

echo ""
if [[ ${FAILURES} -eq 0 ]]; then
  echo "All wrapper parity checks passed ✓"
else
  die "${FAILURES} wrapper parity check(s) failed"
fi
