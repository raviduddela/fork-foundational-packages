#!/usr/bin/env bash
# scripts/tests/test-contract-test-plan-schema.sh
#
# Unit tests for scripts/contract-test-plan-schema.sh.
# Uses temporary sandbox fixtures — no writes to the real repo.
#
# Run from repo root:  bash scripts/tests/test-contract-test-plan-schema.sh
# Exit code: 0 = all passed, 1 = one or more failed.
#
# Contract boundary under test:
#   1. Schema contract: pkg_name / pkg_origin / pkg_version must be present and non-empty
#   2. Golden snapshot: both quoted and unquoted pkg_name forms are collected
#   3. Golden snapshot: drift (add/remove) is detected correctly
#
# Rationale for each test is documented inline.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="${REPO_ROOT}/scripts/contract-test-plan-schema.sh"

# shellcheck source=tests/test-harness.sh
source "$(dirname "$0")/test-harness.sh"

# ── Sandbox builder ───────────────────────────────────────────────────────────

make_sandbox() {
  local sandbox
  sandbox=$(mktemp -d)
  mkdir -p "${sandbox}/linux/tools/foo"
  mkdir -p "${sandbox}/linux/tools/bar"
  mkdir -p "${sandbox}/windows/tools/win"
  mkdir -p "${sandbox}/scripts/golden"

  # foo: fully valid, quoted pkg_name
  printf 'pkg_name="foo"\npkg_origin="core"\npkg_version="1.0"\n' \
    > "${sandbox}/linux/tools/foo/plan.sh"

  # bar: fully valid, UNQUOTED pkg_name (the form the old golden grep missed)
  printf 'pkg_name=bar\npkg_origin="core"\npkg_version="2.0"\n' \
    > "${sandbox}/linux/tools/bar/plan.sh"

  # win: Windows plan — excluded from golden snapshot
  # Single quotes intentional: $ must not expand in shell; these are PowerShell-style variable names.
  # shellcheck disable=SC2016
  printf '$pkg_name="winpkg"\n$pkg_origin="core"\n$pkg_version="3.0"\n' \
    > "${sandbox}/windows/tools/win/plan.ps1"

  echo "${sandbox}"
}

# Run the script with its REPO_ROOT overridden to the sandbox.
# The script uses dirname "$0"/.. to find REPO_ROOT so we symlink it into
# sandbox/scripts/ just like test-refresh-arch-diagram.sh does.
run_script() {
  local sandbox="$1"; shift
  mkdir -p "${sandbox}/scripts"
  ln -sf "${SCRIPT}" "${sandbox}/scripts/contract-test-plan-schema.sh"
  bash "${sandbox}/scripts/contract-test-plan-schema.sh" "$@" 2>&1
}

echo ""
echo "=== test-contract-test-plan-schema.sh ==="
echo ""

# ── Test 1: valid plans all pass schema contract ──────────────────────────────
# Rationale: baseline — confirms the happy path is clean before testing failures.
echo "Test 1: valid plans pass schema contract"
sandbox=$(make_sandbox)
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq   "exit code 0 for valid plans"        "0"                         "${rc}"
assert_contains "schema all pass message"        "all plans pass"            "${out}"
rm -rf "${sandbox}"
echo ""

# ── Test 2: missing pkg_origin fails schema ───────────────────────────────────
# Rationale: verifies the schema contract rejects plans missing a required field,
# and that the error names the correct missing field.
echo "Test 2: plan missing pkg_origin fails schema"
sandbox=$(make_sandbox)
printf 'pkg_name="noorig"\npkg_version="1.0"\n' \
  > "${sandbox}/linux/tools/foo/plan.sh"
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 1 on schema failure"        "1"               "${rc}"
assert_contains "error names missing field"            "missing: pkg_origin" "${out}"
rm -rf "${sandbox}"
echo ""

# ── Test 3: pkg_name="" (empty quoted value) fails schema ────────────────────
# Rationale: edge case — the schema regex uses [^"[:space:]]+ to require at least
# one non-quote, non-space character. pkg_name="" must not pass.
echo "Test 3: pkg_name with empty quoted value fails schema"
sandbox=$(make_sandbox)
printf 'pkg_name=""\npkg_origin="core"\npkg_version="1.0"\n' \
  > "${sandbox}/linux/tools/foo/plan.sh"
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 1 for empty pkg_name"  "1"               "${rc}"
assert_contains "error names missing pkg_name"    "missing: pkg_name" "${out}"
rm -rf "${sandbox}"
echo ""

# ── Test 4: unquoted pkg_name is included in golden snapshot ─────────────────
# Rationale: this is the boundary that was broken before the fix. The old grep
# '^pkg_name="[^"]*"' silently excluded unquoted pkg_name=value plans from the
# golden file, making 7 packages invisible to drift detection.
# After the fix the grep handles both forms.
echo "Test 4: unquoted pkg_name= is captured in golden snapshot"
sandbox=$(make_sandbox)
run_script "${sandbox}" --update-golden > /dev/null
golden_content=$(cat "${sandbox}/scripts/golden/plan-names.txt")
assert_contains "quoted foo in golden"    "foo" "${golden_content}"
assert_contains "unquoted bar in golden"  "bar" "${golden_content}"
rm -rf "${sandbox}"
echo ""

# ── Test 5: golden snapshot detects a new package (drift) ────────────────────
# Rationale: confirms the drift-detection path fires after a package is added
# post-snapshot. The check must exit 1 and name the diverged package.
echo "Test 5: golden snapshot detects newly added package"
sandbox=$(make_sandbox)
# Create golden with only foo (bar missing)
printf 'foo\n' > "${sandbox}/scripts/golden/plan-names.txt"
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 1 on drift"       "1"   "${rc}"
assert_contains "drift output mentions bar"  "bar" "${out}"
rm -rf "${sandbox}"
echo ""

# ── Test 6: golden snapshot detects a removed package ────────────────────────
# Rationale: confirms the reverse drift — golden file lists a package that no
# longer exists on the filesystem. Must exit 1.
echo "Test 6: golden snapshot detects removed package"
sandbox=$(make_sandbox)
# Golden contains ghost package that doesn't exist in the filesystem
printf 'bar\nfoo\nghost\n' > "${sandbox}/scripts/golden/plan-names.txt"
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 1 on removed pkg"    "1"     "${rc}"
assert_contains "drift output mentions ghost"   "ghost" "${out}"
rm -rf "${sandbox}"
echo ""

# ── Test 7: windows plans are excluded from golden snapshot ──────────────────
# Rationale: windows plans use $pkg_name syntax and are intentionally excluded
# from the linux-only golden file. Confirms winpkg does not appear in golden.
echo "Test 7: windows plans excluded from golden snapshot"
sandbox=$(make_sandbox)
run_script "${sandbox}" --update-golden > /dev/null
golden_content=$(cat "${sandbox}/scripts/golden/plan-names.txt")
# winpkg must NOT appear
if echo "${golden_content}" | grep -qF "winpkg"; then
  echo "  ❌  FAIL: windows pkg_name leaked into golden file"
  FAIL=$(( FAIL + 1 ))
else
  echo "  ✅  PASS: windows plan correctly excluded from golden"
  PASS=$(( PASS + 1 ))
fi
rm -rf "${sandbox}"
echo ""

# ── Test 8: pkg_version() function form passes schema ────────────────────────
# Rationale: some plans use a function instead of a variable for dynamic versioning.
# The schema contract must accept pkg_version() { as satisfying the version requirement.
echo "Test 8: pkg_version() function form satisfies version requirement"
sandbox=$(make_sandbox)
printf 'pkg_name="dynver"\npkg_origin="core"\npkg_version() {\n  echo "1.0"\n}\n' \
  > "${sandbox}/linux/tools/foo/plan.sh"
set +e; out=$(run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 0 for pkg_version()"  "0"            "${rc}"
assert_contains "schema all pass"               "all plans pass" "${out}"
rm -rf "${sandbox}"
echo ""


# -- Test 9: CONTRACT_WARN_ONLY=1 exits 0 even with schema violations ----------
# Rationale: advisory mode must never block CI. Even when a plan is missing
# required fields, CONTRACT_WARN_ONLY=1 must produce exit 0.
echo "Test 9: CONTRACT_WARN_ONLY=1 exits 0 on schema violation (advisory mode)"
sandbox=$(make_sandbox)
printf 'pkg_name="foo"\npkg_version="1.0"\n' > "${sandbox}/linux/tools/foo/plan.sh"
printf 'bar\nfoo\n' > "${sandbox}/scripts/golden/plan-names.txt"
set +e; out=$(CONTRACT_WARN_ONLY=1 run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit 0 in warn-only mode"      "0"         "${rc}"
assert_contains "warn message printed"          "WARN:"     "${out}"
assert_contains "advisory note in output"       "advisory"  "${out}"
rm -rf "${sandbox}"
echo ""

# -- Test 10: CONTRACT_WARN_ONLY=0 (default) exits 1 on violations -----------
# Rationale: strict mode must still block. Unset must behave as 0.
echo "Test 10: CONTRACT_WARN_ONLY=0 (default) exits 1 on schema violation (strict mode)"
sandbox=$(make_sandbox)
printf 'pkg_name="foo"\npkg_version="1.0"\n' > "${sandbox}/linux/tools/foo/plan.sh"
printf 'bar\nfoo\n' > "${sandbox}/scripts/golden/plan-names.txt"
set +e; out=$(CONTRACT_WARN_ONLY=0 run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit code 1 in strict mode"    "1"         "${rc}"
rm -rf "${sandbox}"
echo ""

# -- Test 11: EMIT_LOG=1 emits JSON with warn_only field ----------------------
# Rationale: telemetry must surface flag state so dashboards can correlate
# advisory vs strict runs without parsing log prose.
echo "Test 11: EMIT_LOG=1 emits JSON containing warn_only field"
sandbox=$(make_sandbox)
printf 'bar\nfoo\n' > "${sandbox}/scripts/golden/plan-names.txt"
set +e; out=$(EMIT_LOG=1 run_script "${sandbox}"); rc=$?; set -e
assert_eq      "exit 0 on passing run"         "0"         "${rc}"
assert_contains "JSON emitted"                 '"check"'   "${out}"
assert_contains "warn_only field present"      '"warn_only"' "${out}"
assert_contains "warn_only is false by default" 'false'    "${out}"
rm -rf "${sandbox}"
echo ""

# ── Summary ───────────────────────────────────────────────────────────────────

print_results
