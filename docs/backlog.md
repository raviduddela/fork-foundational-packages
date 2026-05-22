# Backlog -- foundational-packages scripts subsystem

Identified during the Walk methodology learning track.
Each item is scoped to one PR, includes acceptance criteria, and links to specific code paths.
Items are ordered by priority (highest first).

---

## Status legend

| Status | Meaning |
|--------|---------|
| DONE | Completed in a prior exercise PR |
| OPEN | Ready to work |
| DEFERRED | Valid but low priority |

---

## BACK-1 -- Fix golden snapshot to capture unquoted pkg_name values

**Status:** DONE (exercise 20 / contract test PR)
**Type:** Bug / correctness
**Code path:** `scripts/contract-test-plan-schema.sh` line 82, `scripts/golden/plan-names.txt`

Fixed grep: `-E '^pkg_name="?[^"[:space:]]+"?'` + sed normalisation.
Golden file updated: 190 -> 197 entries. All 7 previously missing plans now included.

---

## BACK-2 -- Pin gitleaks/gitleaks-action to explicit patch tag

**Status:** DONE (exercise 22 / dependency hygiene PR)
**Type:** Security / supply-chain
**Code path:** `.github/workflows/ci-secret-scanning.yaml` line 27

Pinned: `gitleaks/gitleaks-action@v2` -> `@v2.3.9`.

---

## BACK-3 -- Auto-discover wrapper pairs instead of hardcoding them

**Status:** OPEN
**Type:** Maintainability
**Priority:** Medium
**Code paths:**
- `scripts/check-wrapper-parity.sh` lines 52-77 (hardcoded `check_pair` calls)
- `scripts/ci-soft-gate.sh` lines 68-90 (hardcoded wrapper count `7`)

### Problem

Both scripts contain hardcoded lists of wrapper pairs. When a new package adding a
`ld-wrapper.sh`, `cc-wrapper.sh`, or `rustc-wrapper.sh` is merged, the parity check
silently skips it unless the list is updated manually.

Current hardcoded pairs: 7 (1 rustc + 4 ld + 2 cc)

### Acceptance criteria

- [ ] `check-wrapper-parity.sh` discovers `*-wrapper.sh` pairs via `find` instead of hardcoded list
- [ ] Exclusion list for intentional variants documented in script header
- [ ] Adding a new `ld-wrapper.sh` anywhere in `linux/` is automatically checked
- [ ] `ci-soft-gate.sh` wrapper count derived dynamically (not hardcoded `7`)
- [ ] All existing 7 pairs still detected and checked
- [ ] `bash scripts/tests/test-refresh-arch-diagram.sh` still passes (19/19)

### Delegation patch plan

```
Agent instructions:
1. In scripts/check-wrapper-parity.sh:
   - Replace the hardcoded check_pair blocks with:
     a. find linux/ -name "*-wrapper.sh" | sort > all_wrappers.txt
     b. Group by filename (ld-wrapper.sh, cc-wrapper.sh, rustc-wrapper.sh)
     c. For each group: pick linux/development/ copy as reference; diff all others
   - Add EXCLUSION_LIST array at top of script (document intentional variants)
   - Keep same exit-code contract: 0=all identical, 1=divergence found

2. In scripts/ci-soft-gate.sh:
   - Replace hardcoded wrapper_total=7 with dynamic count from find

3. Update scripts/tests/ -- add test for auto-discovery (new wrapper detected)

4. Run: bash scripts/check-wrapper-parity.sh && bash scripts/ci-soft-gate.sh
   Expected: same output as before
```

---

## BACK-4 -- Unit tests for ci-soft-gate.sh and ci-observe.sh

**Status:** OPEN
**Type:** Test coverage
**Priority:** Medium
**Code paths:**
- `scripts/ci-soft-gate.sh` (0 unit tests; validated end-to-end by CI only)
- `scripts/ci-observe.sh` (0 unit tests; validated end-to-end by CI only)
- `scripts/tests/` (add new test files here)

### Problem

`ci-soft-gate.sh` contains threshold logic (path_pct, wrapper_pct, schema_pct,
plan_drift_pct) and two modes (advisory/strict) with no unit test coverage.
`ci-observe.sh` contains emit_log and run_check logic with no unit tests.
Both are currently validated only by running against the real repo in CI.

Risk: threshold changes or mode logic bugs go undetected until a CI run fails.

### Acceptance criteria

- [ ] `scripts/tests/test-ci-soft-gate.sh` created with >= 5 test cases:
  - advisory mode always exits 0 even when threshold breached
  - strict mode exits 1 when threshold breached
  - JSON output contains expected fields
  - `SOFT_GATE_STRICT=0` and `SOFT_GATE_STRICT=1` both tested
  - Threshold boundary (at/above/below) tested
- [ ] `scripts/tests/test-ci-observe.sh` created with >= 3 test cases:
  - `emit_log` outputs valid JSON
  - `--json` flag suppresses human output
  - run_check captures exit code correctly
- [ ] All new tests use `test-harness.sh` (source shared assertions)
- [ ] New test files added to ShellCheck list in `ci-architecture-validation.yaml`
- [ ] All existing 49 tests still pass

### Delegation patch plan

```
Agent instructions:
1. Study scripts/ci-soft-gate.sh:
   - Identify all env vars it reads: SOFT_GATE_STRICT, GITHUB_STEP_SUMMARY
   - Identify output: JSON line to stdout, Markdown to GITHUB_STEP_SUMMARY
   - Identify exit code logic: advisory=0 always, strict=0 if all thresholds met

2. Create scripts/tests/test-ci-soft-gate.sh:
   - Source test-harness.sh
   - Use SOFT_GATE_STRICT=0 to test advisory mode (should exit 0 even on failure)
   - Use SOFT_GATE_STRICT=1 to test strict mode
   - Mock the sub-scripts by setting PATH to a tmpdir with stub scripts
   - Capture stdout with: OUT=$(bash scripts/ci-soft-gate.sh 2>/dev/null)
   - Assert JSON fields with assert_contains

3. Add to ci-architecture-validation.yaml shellcheck list and test step

4. Run full suite: all 49 + new tests green
```

---

## BACK-5 -- Extend architecture diagram to cover bootstrap chain

**Status:** OPEN
**Type:** Documentation / architecture visibility
**Priority:** Low
**Code paths:**
- `docs/architecture.md` (current: 10 nodes, production linux only)
- `scripts/validate-arch-diagram.sh` (validates any number of `path:` tokens)

### Problem

The architecture diagram covers only 10 production linux nodes. The bootstrap chain
(~40 packages from stage0 through build-tools) and Windows plans (18 packages) are
entirely absent, making the diagram misleading for contributors unfamiliar with the repo.

### Acceptance criteria

- [ ] At least one new Mermaid subgraph added (bootstrap chain: 5-8 nodes)
- [ ] All new `path:` tokens point to real files (validated by `validate-arch-diagram.sh`)
- [ ] `bash scripts/validate-arch-diagram.sh` exits 0 with expanded path count
- [ ] Diagram renders correctly in GitHub Markdown preview
- [ ] No changes to validation scripts needed (additive doc change only)

---

## BACK-6 -- Add timeout-minutes to soft-gate job steps

**Status:** OPEN
**Type:** CI reliability
**Priority:** Low
**Code paths:**
- `.github/workflows/ci-architecture-validation.yaml` lines 118-125 (soft-gate steps)

### Problem

The `validate` job steps now have `timeout-minutes` caps (added in CI reliability PR).
The `soft-gate` matrix job steps still have no step-level timeouts.
A hung `ci-soft-gate.sh` run would consume a runner for the full 6-hour job limit.

### Acceptance criteria

- [ ] `timeout-minutes: 3` added to `Run soft coverage gate` step
- [ ] No other workflow changes
- [ ] CI remains green after change
- [ ] Rollback: delete the `timeout-minutes:` line

---

## BACK-7 -- Cache linux/ file scan in refresh-arch-diagram.sh

**Status:** OPEN
**Type:** Performance
**Priority:** Low
**Code paths:**
- `scripts/refresh-arch-diagram.sh` lines 75-90 (filesystem scan loop, ~5s)

### Problem

Every `--check` and `--update` invocation re-scans all `linux/*/plan.sh` files.
In the arch-drift CI job this runs on every push, taking ~5s each time.

A cache keyed on `git rev-parse HEAD` would skip the scan when HEAD has not changed.

### Acceptance criteria

- [ ] Cache file stored at `.git/refresh-arch-cache/<sha>.txt` (git-ignored by default)
- [ ] Cache hit: scan skipped, message `Using cached scan (HEAD unchanged)` emitted
- [ ] Cache miss: scan runs, result stored in cache file
- [ ] `--no-cache` flag bypasses cache
- [ ] `bash scripts/tests/test-refresh-arch-diagram.sh` still passes (19/19)
- [ ] Cache never interferes with `--update` mode (always re-scans)

---

## Priority order and dependencies

```
BACK-3 (wrapper auto-discovery)   -- no deps, medium value
BACK-4 (soft-gate/observe tests)  -- no deps, medium value, good first task
BACK-5 (arch diagram expand)      -- no deps, low effort, good first task
BACK-6 (soft-gate timeouts)       -- no deps, 2-line change, easiest first task
BACK-7 (scan cache)               -- no deps, low priority
```

### Good first tasks for agent delegation

| Item | Why it suits delegation |
|------|------------------------|
| BACK-6 | 2-line YAML change; zero risk; clear acceptance criteria |
| BACK-5 | Pure doc addition; no script changes; clear path to verify |
| BACK-4 | Well-specified test cases; follows established test-harness.sh pattern |

---

## Completed items

| Item | Fixed in | PR evidence |
|------|---------|-------------|
| BACK-1: Golden snapshot unquoted pkg_name | Exercise 20 | grep fix + 197 entries + regression test |
| BACK-2: gitleaks pin @v2 -> @v2.3.9 | Exercise 22 | ci-secret-scanning.yaml updated |

---

*Last updated: 2026-05-22. Generated during Walk track exercise 12.*
