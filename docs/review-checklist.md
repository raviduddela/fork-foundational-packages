# Review checklist

This document defines the structured review process for PRs in this repository.
Walk through each category before approving.

---

## How to use

1. Copy the **Response** column template for your PR into the PR description
2. Walk through each item: mark pass, concern (document), or block
3. All block items must be resolved before merge
4. Concern items require a documented tradeoff decision

---

## Checklist categories

### 1. Correctness

| # | Item | How to verify |
|---|------|--------------|
| C1 | All scripts exit 0 on success, non-zero on failure | `bash <script> && echo OK` |
| C2 | Scripts use `set -euo pipefail` (or `-uo pipefail` with justification) | `grep -n "^set " scripts/*.sh` |
| C3 | No accidental `-e` removal on scripts that intentionally suppress it | `grep -n "^set " scripts/ci-soft-gate.sh scripts/measure-coverage.sh scripts/refresh-arch-diagram.sh` -- expect `-uo pipefail` (no `-e`), intentional |
| C4 | Temp files cleaned up by EXIT trap | `grep -n "mktemp\|trap.*EXIT" scripts/*.sh` |
| C5 | All `mktemp` calls have a matching `trap 'rm -f ...' EXIT` | Count mktemp vs trap lines per file |

### 2. Test coverage

| # | Item | How to verify |
|---|------|--------------|
| T1 | All 49 existing tests pass | `bash scripts/tests/test-retry.sh && bash scripts/tests/test-refresh-arch-diagram.sh && bash scripts/tests/test-contract-test-plan-schema.sh` |
| T2 | New code paths have corresponding tests | Review diff for new functions or branches without tests |
| T3 | Tests are deterministic (no sleep, network, or real filesystem side effects) | `RETRY_SLEEP_CMD=: bash scripts/tests/test-retry.sh` |
| T4 | Test harness sourced correctly | `bash scripts/tests/test-harness.sh` exits 0 silently |

### 3. Security

| # | Item | How to verify |
|---|------|--------------|
| S1 | No `inputs.*` directly interpolated into `run:` scripts | `grep -n "inputs\." .github/workflows/*.yaml` -- all matches must be inside `env:` blocks |
| S2 | All workflows have `permissions: contents: read` | `grep -A1 "^permissions:" .github/workflows/*.yaml` |
| S3 | No secrets or tokens hardcoded | `gitleaks detect --source . --no-git` |
| S4 | No predictable temp file paths | `grep "\.tmp\b" scripts/*.sh` -- should return nothing |
| S5 | ShellCheck clean at `--severity=warning` | Run the ShellCheck step from `ci-architecture-validation.yaml` |

### 4. Performance

| # | Item | How to verify |
|---|------|--------------|
| P1 | No new subprocess forks in hot loops | Review diff for `$(grep ...)` or `$(sed ...)` inside `while`/`for` loops |
| P2 | `refresh-arch-diagram.sh --check` still under 8s | `time bash scripts/refresh-arch-diagram.sh --check` |
| P3 | `contract-test-plan-schema.sh` still under 10s | `time bash scripts/contract-test-plan-schema.sh` |
| P4 | CI step timeouts present on slow steps | `grep -n "timeout-minutes" .github/workflows/ci-architecture-validation.yaml` |

### 5. Documentation

| # | Item | How to verify |
|---|------|--------------|
| D1 | All `# shellcheck disable` directives have rationale comments | `grep -B1 "shellcheck disable" scripts/*.sh` |
| D2 | New suppressions documented in CONTRIBUTING.md suppression table | `grep "SC[0-9]" CONTRIBUTING.md` |
| D3 | CONTRIBUTING.md sections updated if behavior changed | Read changed sections |
| D4 | File paths in `docs/architecture.md` still exist | `bash scripts/validate-arch-diagram.sh` |
| D5 | SECURITY.md updated if security behavior changed | Review diff |

---

## Simulated AI review -- this repo (2026-05-22)

| Category | Finding | Severity | Response |
|----------|---------|----------|----------|
| C2 | `ci-soft-gate.sh`, `measure-coverage.sh`, `refresh-arch-diagram.sh` use `-uo pipefail` not `-euo pipefail` | Info | **Accepted** -- intentional. These scripts handle partial failure via manual exit-code checks. |
| C4 | `refresh-arch-diagram.sh` had predictable `.tmp` path beside architecture doc | Fixed | Replaced with `$(mktemp)` + EXIT trap in security PR. |
| S1 | `cd-dockerized-hab-package-security-scan.yaml` uses `if: inputs.runner_os == ...` | Accepted | `if:` conditions are evaluated server-side before job launch; no shell injection risk. All script inputs already in `env:` blocks. |
| S2 | Three workflows lacked `permissions:` block (default write-all) | Fixed | `contents: read` added to all three workflows. |
| S3 | `curl \| bash` installer pattern in scan workflow | Accepted risk | Manual trigger only. No upstream checksums. Documented in SECURITY.md. |
| T2 | `ci-soft-gate.sh` and `ci-observe.sh` have no dedicated unit tests | Known gap | Validated end-to-end via CI. Tracked in backlog. |
| P1 | `refresh-arch-diagram.sh` hot loop had dual `grep|sed` forks per iteration | Fixed | Pure-bash string ops in exercise 21 (-27% wall clock, -99.8% index-parse). |
| P4 | Three CI steps had no `timeout-minutes` | Fixed | Caps added: contract=3min, observe=3min, drift=5min. |
| D1 | SC2154 on trap body variables had no disable comment | Fixed | Comment + rationale added to both scripts. |

### Findings not fixed (with reasoning)

| Finding | Reason not fixed |
|---------|-----------------|
| No unit tests for `ci-soft-gate.sh` / `ci-observe.sh` | Would require mocking `GITHUB_STEP_SUMMARY` and subprocess interactions. Tracked in `docs/backlog.md`. |
| `curl \| bash` in scan workflow | No upstream checksum. Manual-dispatch only. |

---

## Response template (copy into PR description)

```
## AI review responses

| Category | Items | Status | Notes |
|----------|-------|--------|-------|
| Correctness | C1-C5 | pass | All scripts exit correctly; mktemp + trap confirmed |
| Test coverage | T1-T4 | pass | 49 tests, 0 failed; all deterministic |
| Security | S1-S5 | pass | No injection; permissions set; no hardcoded secrets; no .tmp |
| Performance | P1-P4 | pass | No new forks in loops; all timeouts present |
| Documentation | D1-D5 | pass | Suppressions documented; arch paths verified |
```

---

## Human review checklist (for reviewer)

Before approving, please confirm:

- [ ] Verification steps in PR description run successfully on your machine
- [ ] Review focus items checked -- no hidden risks found
- [ ] No behavior change to existing `plan.sh` / `plan.ps1` files
- [ ] Rollback steps are clear and complete
- [ ] You agree with accepted-risk decisions documented above
