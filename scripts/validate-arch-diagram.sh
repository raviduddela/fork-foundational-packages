#!/usr/bin/env bash
# validate-arch-diagram.sh
#
# Extracts every "path: <relpath>" token from docs/architecture.md and asserts
# each referenced file exists relative to the repository root.
#
# Exit 0  → all paths verified
# Exit 1  → one or more paths are missing

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH_DOC="${REPO_ROOT}/docs/architecture.md"

# Print an error message to stderr and exit 1.
die() { echo "ERROR: $*" >&2; exit 1; }
# --- Structured logging helpers (activated by EMIT_LOG=1) -------------------
# Set EMIT_LOG=1 to emit a JSON line: {timestamp,check,status,duration_ms,items_checked,detail}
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
      emit_log "arch-paths" "pass" "$_dur" "${#PATHS[@]:-0}" "All ${#PATHS[@]:-0} paths verified"
    else
      emit_log "arch-paths" "fail" "$_dur" "${#PATHS[@]:-0}" "${MISSING:-?} path(s) missing"
    fi' EXIT
fi
# ----------------------------------------------------------------------------


[[ -f "${ARCH_DOC}" ]] || die "architecture doc not found at ${ARCH_DOC}"

# Source resilience helper (retry + timeout). RETRY_SLEEP_CMD=: skips sleep in tests.
: "${TIMEOUT_DEFAULT_S:=10}"
# shellcheck source=retry.sh disable=SC1091
source "${REPO_ROOT}/scripts/retry.sh"

# Extract unique relative paths following the literal token "path: "
# Matches both plain-text lines and strings inside Mermaid node labels.
# Resilience: with_timeout guards grep against hung I/O on slow/NFS filesystems.
# Tuning: TIMEOUT_DEFAULT_S (default 10s).
_extract_paths() { grep -oE 'path: [a-zA-Z0-9._/\-]+' "${ARCH_DOC}" | sed 's/path: //' | sort -u; }
PATHS=()
while IFS= read -r p; do
  PATHS+=("$p")
done < <(with_timeout "${TIMEOUT_DEFAULT_S}" _extract_paths)

[[ ${#PATHS[@]} -gt 0 ]] || die "no 'path:' tokens found in ${ARCH_DOC}"

MISSING=0
for rel_path in "${PATHS[@]}"; do
  if [[ -f "${REPO_ROOT}/${rel_path}" ]]; then
    echo "  ✓  ${rel_path}"
  else
    echo "  ✗  MISSING: ${rel_path}" >&2
    MISSING=$((MISSING + 1))
  fi
done

echo ""
if [[ ${MISSING} -eq 0 ]]; then
  echo "All ${#PATHS[@]} paths verified ✓"
else
  die "${MISSING} path(s) missing out of ${#PATHS[@]}"
fi
