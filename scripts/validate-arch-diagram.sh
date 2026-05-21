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

[[ -f "${ARCH_DOC}" ]] || die "architecture doc not found at ${ARCH_DOC}"

# Extract unique relative paths following the literal token "path: "
# Matches both plain-text lines and strings inside Mermaid node labels.
# Uses grep -oE + sed for portability across macOS (bash 3/BSD grep) and Linux.
PATHS=()
while IFS= read -r p; do
  PATHS+=("$p")
done < <(grep -oE 'path: [a-zA-Z0-9._/\-]+' "${ARCH_DOC}" | sed 's/path: //' | sort -u)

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
