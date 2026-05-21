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

FAILURES=0

# Compare two files; print result; increment FAILURES on mismatch.
check_pair() {
  local label="$1" file_a="$2" file_b="$3"
  local abs_a="${REPO_ROOT}/${file_a}"
  local abs_b="${REPO_ROOT}/${file_b}"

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

  if diff -q "${abs_a}" "${abs_b}" > /dev/null 2>&1; then
    echo "  ✓  ${label}"
  else
    echo "  ✗  DIVERGED: ${label}" >&2
    echo "       reference: ${file_a}" >&2
    echo "       diverged:  ${file_b}" >&2
    diff "${abs_a}" "${abs_b}" >&2 || true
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
