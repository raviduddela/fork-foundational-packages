#!/usr/bin/env bash
# scripts/refresh-arch-diagram.sh
#
# Keeps docs/architecture.md current by managing an auto-generated package
# index section that lists every linux/ plan.sh alongside its pkg_name.
#
# Modes:
#   (default / --check)  Compares the auto-generated index against the live
#                        filesystem. Exits 1 if drift is detected and prints
#                        a change summary.
#   --update             Regenerates the auto-generated section in-place and
#                        prints a change summary of what shifted.
#   --summary-only       Print the change summary only (no file writes, exit 0).
#
# Change summary format (always printed to stdout):
#   ADDED   <pkg_name>  <path>    (in repo, not in index)
#   REMOVED <pkg_name>  <path>    (in index, not in repo)
#   TOTAL   <N_repo> repo packages / <N_index> indexed / <N_added> added / <N_removed> removed
#
# Auto-generated section delimiters (do not edit the lines between them):
#   <!-- BEGIN AUTO-GENERATED PACKAGE INDEX -->
#   <!-- END AUTO-GENERATED PACKAGE INDEX -->
#
# CI integration:
#   This script is run in --check mode by the 'arch-drift' advisory job in
#   .github/workflows/ci-architecture-validation.yaml.  A non-zero exit is
#   advisory only (continue-on-error: true); it signals that the diagram needs
#   refreshing but does not block merges.
#
# Rollback:
#   To remove the auto-generated section: delete the lines from
#   <!-- BEGIN AUTO-GENERATED PACKAGE INDEX --> to
#   <!-- END AUTO-GENERATED PACKAGE INDEX --> (inclusive) in docs/architecture.md.
#   Then delete this script.  validate-arch-diagram.sh and the curated Mermaid
#   diagrams are unaffected.
#
# See CONTRIBUTING.md § "Architecture diagram refresh" for full details.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH_DOC="${REPO_ROOT}/docs/architecture.md"
LINUX_DIR="${REPO_ROOT}/linux"

# Optional line-coverage instrumentation activated by measure-coverage.sh.
# Normal operation: COVERAGE_LOG is unset; trap is a no-op install.
# Coverage mode: COVERAGE_LOG=<file> → each executed line number is appended.
# shellcheck disable=SC2064
if [[ -n "${COVERAGE_LOG:-}" ]]; then
  set -T  # propagate DEBUG trap into function bodies (bash functrace)
  trap "echo \${LINENO} >> \"${COVERAGE_LOG}\"" DEBUG
fi

MODE="check"
if [[ "${1:-}" == "--update" ]]; then
  MODE="update"
elif [[ "${1:-}" == "--summary-only" ]]; then
  MODE="summary"
fi

die() { echo "ERROR: $*" >&2; exit 1; }

[[ -f "${ARCH_DOC}" ]] || die "architecture doc not found: ${ARCH_DOC}"
[[ -d "${LINUX_DIR}" ]] || die "linux/ directory not found: ${LINUX_DIR}"

# Temp files (bash 3 compatible — no associative arrays)
REPO_LIST=$(mktemp)   # lines: "pkg_name<TAB>rel_path" sorted by pkg_name
INDEX_LIST=$(mktemp)  # lines: "pkg_name<TAB>rel_path" sorted by pkg_name
ADDED_LIST=$(mktemp)
REMOVED_LIST=$(mktemp)
trap 'rm -f "${REPO_LIST}" "${INDEX_LIST}" "${ADDED_LIST}" "${REMOVED_LIST}"' EXIT

# ─── 1. Scan live filesystem ──────────────────────────────────────────────────
# Extract pkg_name from every linux/*/plan.sh.
# Handles both quoted (pkg_name="foo") and unquoted (pkg_name=foo) forms.

while IFS= read -r plan_path; do
  rel_path="${plan_path#"${REPO_ROOT}/"}"
  # Single grep handles both quoted (pkg_name="foo") and unquoted (pkg_name=foo) forms.
  # Pure-bash string stripping avoids a second grep+sed subprocess fork per file.
  # Perf: 2-4 forks/file → 1 fork/file (~408 forks saved across 197 plans).
  pkg_name_raw=$(grep -m1 -E '^pkg_name="?[^"[:space:]]+"?' "${plan_path}" 2>/dev/null) || true
  pkg_name="${pkg_name_raw#pkg_name=}"; pkg_name="${pkg_name#\"}"; pkg_name="${pkg_name%\"}"
  if [[ -n "${pkg_name}" ]]; then
    printf '%s\t%s\n' "${pkg_name}" "${rel_path}" >> "${REPO_LIST}"
  fi
done < <(find "${LINUX_DIR}" -name "plan.sh" | sort)

sort -t$'\t' -k1,1 "${REPO_LIST}" -o "${REPO_LIST}"

# ─── 2. Parse current auto-generated index ────────────────────────────────────
# Extract rows from the managed section: lines matching "| `name` | `path` |"

BEGIN_MARKER="<!-- BEGIN AUTO-GENERATED PACKAGE INDEX -->"
END_MARKER="<!-- END AUTO-GENERATED PACKAGE INDEX -->"

in_section=0
while IFS= read -r line; do
  [[ "${line}" == "${BEGIN_MARKER}" ]] && in_section=1 && continue
  [[ "${line}" == "${END_MARKER}" ]] && in_section=0 && continue
  if [[ $in_section -eq 1 && "${line}" == \|\ \`* ]]; then
    # Row format: | `pkg_name` | `path` |
    # Pure-bash string stripping replaces echo|sed per row (no subprocess forks).
    # Perf: 2 forks/row → 0 forks/row (~394 forks saved across 197 index rows).
    _tmp="${line#'| `'}";  idx_name="${_tmp%%'` |'*}"
    _tmp="${line##*'| `'}"; idx_path="${_tmp%'`'*}"
    if [[ -n "${idx_name}" && -n "${idx_path}" ]]; then
      printf '%s\t%s\n' "${idx_name}" "${idx_path}" >> "${INDEX_LIST}"
    fi
  fi
done < "${ARCH_DOC}"

sort -t$'\t' -k1,1 "${INDEX_LIST}" -o "${INDEX_LIST}"

# ─── 3. Compute change summary ───────────────────────────────────────────────

# ADDED: in repo, not in index
while IFS=$'\t' read -r name path; do
  if ! grep -qF "${name}"$'\t' "${INDEX_LIST}"; then
    printf '%s\t%s\n' "${name}" "${path}" >> "${ADDED_LIST}"
  fi
done < "${REPO_LIST}"

# REMOVED: in index, not in repo
while IFS=$'\t' read -r name path; do
  if ! grep -qF "${name}"$'\t' "${REPO_LIST}"; then
    printf '%s\t%s\n' "${name}" "${path}" >> "${REMOVED_LIST}"
  fi
done < "${INDEX_LIST}"

N_REPO=$(wc -l < "${REPO_LIST}" | tr -d ' ')
N_INDEX=$(wc -l < "${INDEX_LIST}" | tr -d ' ')
N_ADDED=$(wc -l < "${ADDED_LIST}" | tr -d ' ')
N_REMOVED=$(wc -l < "${REMOVED_LIST}" | tr -d ' ')

# Emit change summary
while IFS=$'\t' read -r name path; do
  printf 'ADDED   %-40s %s\n' "${name}" "${path}"
done < "${ADDED_LIST}"
while IFS=$'\t' read -r name path; do
  printf 'REMOVED %-40s %s\n' "${name}" "${path}"
done < "${REMOVED_LIST}"
printf 'TOTAL   %d repo packages / %d indexed / %d added / %d removed\n' \
  "${N_REPO}" "${N_INDEX}" "${N_ADDED}" "${N_REMOVED}"

# ─── 4. Act on mode ──────────────────────────────────────────────────────────

if [[ "${MODE}" == "summary" ]]; then
  exit 0
fi

if [[ "${MODE}" == "check" ]]; then
  if [[ $N_ADDED -gt 0 || $N_REMOVED -gt 0 ]]; then
    echo "" >&2
    echo "Architecture index drift detected. Run: bash scripts/refresh-arch-diagram.sh --update" >&2
    exit 1
  fi
  echo "Architecture index is current (${N_REPO} packages, no drift) ✓"
  exit 0
fi

# ─── 5. Update mode: regenerate the managed section ──────────────────────────

# Build the new section content in a temp file
NEW_SECTION=$(mktemp)
ARCH_DOC_TMP=$(mktemp)
trap 'rm -f "${REPO_LIST}" "${INDEX_LIST}" "${ADDED_LIST}" "${REMOVED_LIST}" "${NEW_SECTION}" "${ARCH_DOC_TMP}"' EXIT

{
  printf '\n---\n\n'
  printf '%s\n\n' "${BEGIN_MARKER}"
  # Backtick literals in printf format string — not shell expansion (SC2016 false positive)
  # shellcheck disable=SC2016
  printf '*Auto-generated by `scripts/refresh-arch-diagram.sh --update`. Do not edit manually.*\n\n'
  printf '| Package | File path |\n'
  printf '|---------|-----------|\n'
  while IFS=$'\t' read -r name path; do
    # Backtick format specifiers in markdown table — not shell expansion (SC2016 false positive)
    # shellcheck disable=SC2016
    printf '| `%s` | `%s` |\n' "${name}" "${path}"
  done < "${REPO_LIST}"
  printf '\n%s\n' "${END_MARKER}"
} > "${NEW_SECTION}"

# Remove existing managed section from the doc (if present), then append new one
if grep -qF "${BEGIN_MARKER}" "${ARCH_DOC}"; then
  awk -v begin="${BEGIN_MARKER}" -v end="${END_MARKER}" '
    $0 == begin { skip=1; next }
    $0 == end   { skip=0; next }
    skip        { next }
    { print }
  ' "${ARCH_DOC}" > "${ARCH_DOC_TMP}"
  # Strip trailing blank lines / separator before the old section
  sed -e 's/[[:space:]]*$//' "${ARCH_DOC_TMP}" | awk '
    /^---$/ { buf=$0; next }
    /^$/    { buf=buf"\n"; next }
    { if(buf!="") { print buf } buf=""; print }
    END { if(buf~/[^[:space:]]/) print buf }
  ' > "${ARCH_DOC}"
fi

cat "${NEW_SECTION}" >> "${ARCH_DOC}"

echo ""
echo "docs/architecture.md updated: ${N_REPO} packages indexed, ${N_ADDED} added, ${N_REMOVED} removed ✓"

