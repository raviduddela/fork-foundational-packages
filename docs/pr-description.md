## Summary

Walk methodology track exercises on `foundational-packages`.
All changes are additive tooling, docs, and CI -- no existing `plan.sh`/`plan.ps1` modified.

## Review focus

1. **`ci-architecture-validation.yaml` two-job structure** -- `validate` blocks merges;
   `soft-gate` advisory uses `continue-on-error: true` + `if: always()`.
   Advisory must NOT be added to branch protection rules without explicit promotion.
   Verify: `grep "continue-on-error\|if: always" .github/workflows/ci-architecture-validation.yaml`

2. **`scripts/ci-soft-gate.sh` always exits 0** -- `set -e` is intentionally absent.
   The script uses manual exit-code tracking so advisory mode never blocks.
   Verify: `bash scripts/ci-soft-gate.sh; echo "exit: $?"`

3. **Workflow `permissions: contents: read`** -- all three workflows now restrict
   GITHUB_TOKEN to read-only. Verify: `grep -A1 "^permissions:" .github/workflows/*.yaml`

4. **Temp file hardening** -- `${ARCH_DOC}.tmp` replaced with `$(mktemp)` + EXIT trap.
   Verify: `grep "\.tmp\b" scripts/*.sh` (should return nothing)

5. **SC2154 suppressions** -- trap body variables in `validate-arch-diagram.sh` and
   `check-wrapper-parity.sh`. Verify: `grep -B1 "SC2154" scripts/*.sh`

## Verification steps

```bash
# All blocking checks (must exit 0)
bash scripts/tests/test-retry.sh
bash scripts/tests/test-refresh-arch-diagram.sh
bash scripts/tests/test-contract-test-plan-schema.sh

bash scripts/validate-arch-diagram.sh
bash scripts/check-wrapper-parity.sh
bash scripts/contract-test-plan-schema.sh

# Structured JSON output
EMIT_LOG=1 bash scripts/validate-arch-diagram.sh 2>/dev/null | grep '^{'
EMIT_LOG=1 bash scripts/check-wrapper-parity.sh  2>/dev/null | grep '^{'

# Advisory soft gate (must always exit 0)
bash scripts/ci-soft-gate.sh

# Secret scan (brew install gitleaks)
gitleaks detect --source . --no-git
```

Expected: all checks exit 0; all tests show `0 failed`.

## AI review checklist

See `docs/review-checklist.md` for the full checklist (5 categories, 20 items).

## AI review responses

| Category | Items | Status | Notes |
|----------|-------|--------|-------|
| Correctness | C1-C5 | pass | All scripts exit correctly; mktemp + trap confirmed |
| Test coverage | T1-T4 | pass | 49 tests, 0 failed; all deterministic |
| Security | S1-S5 | pass | No injection; permissions set; no hardcoded secrets; no .tmp |
| Performance | P1-P4 | pass | No new forks in loops; all timeouts present |
| Documentation | D1-D5 | pass | Suppressions documented; arch paths verified |

## Changes by exercise

| Exercise | Key files |
|----------|-----------|
| Architecture mapping | `docs/architecture.md`, `scripts/validate-arch-diagram.sh` |
| Coverage visibility | `CONTRIBUTING.md`, `scripts/measure-coverage.sh` |
| Test harness refactor | `scripts/tests/test-harness.sh` |
| Subsystem docs | `CONTRIBUTING.md` (Testing, ShellCheck sections) |
| Contract tests | `scripts/contract-test-plan-schema.sh`, `scripts/golden/plan-names.txt` |
| Performance | `scripts/refresh-arch-diagram.sh` (-27% wall clock) |
| Dependency upgrades | Action pins, `.github/dependabot.yml` |
| Security hygiene | Workflow permissions, `.tmp` hardening, `SECURITY.md` |
| Observability | `scripts/ci-observe.sh`, `EMIT_LOG` propagation |
| CI reliability | SC2154 fixes, `timeout-minutes`, ShellCheck coverage |
| PR review process | `.github/PULL_REQUEST_TEMPLATE.md`, `docs/review-checklist.md` |

## Before/after evidence

```
test-retry.sh:                     15 passed, 0 failed
test-refresh-arch-diagram.sh:      19 passed, 0 failed
test-contract-test-plan-schema.sh: 15 passed, 0 failed
validate-arch-diagram.sh:          All 10 paths verified
check-wrapper-parity.sh:           All wrapper parity checks passed
contract-test-plan-schema.sh:      All contract checks passed

EMIT_LOG=1 validate-arch-diagram.sh:
  {"check":"arch-paths","status":"pass","duration_ms":47,"items_checked":10}

EMIT_LOG=1 check-wrapper-parity.sh:
  {"check":"wrapper-parity","status":"pass","duration_ms":160,"items_checked":7}

refresh-arch-diagram.sh --check:   4.5s (was 6.2s, -27%)
ShellCheck:                        11 scripts clean
```

## Rollback

```bash
# Full rollback (all exercises)
git revert <first-commit-sha>..<last-commit-sha>

# Targeted rollbacks
git revert <sha>  # revert a single commit
git checkout HEAD~1 -- <file>  # restore one file

# Remove only permissions blocks
grep -v "^permissions:\|^  contents: read" .github/workflows/ci-secret-scanning.yaml > /tmp/f && mv /tmp/f .github/workflows/ci-secret-scanning.yaml
```

---
Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
