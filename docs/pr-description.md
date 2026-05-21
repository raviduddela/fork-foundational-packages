## Summary

Walk methodology track (10 exercises) on foundational-packages.
No existing plan.sh/plan.ps1  all additions are additive tooling, docs, and CI.modified 

## Review focus

1. **`ci-architecture-validation. two-job structure**: `validate` blocks; `advisory` uses `continue-on-error: true` + `if: always()`. Advisory must NOT be added to branch protection rules without explicit promotion.yaml` 

2. **`scripts/ci-soft-gate. always exits 0**: `set -e` is intentionally absent. Verify no path exits non-zero.sh` 

3. **`cd-dockerized-hab-package-security-scan. injection fix**: All `${{ inputs.* }}` moved to `env:` blocks. `eval` and `Invoke-Expression` removed. Run: `grep -n 'inputs\.' .github/workflows/cd-dockerized-hab-package-security-scan. only `env:` lines should appear.yaml` yaml` 

 202. Combined regex must match bash-quoted, bash-unquoted, and PowerShell-spaced syntax. Spot-check Windows plans.

5. **`.gitleaks. allowlist scope**: Three entries suppress false positives. Verify `@[a-z_]+@` only matches Habitat build tokens, not real secrets.toml` 

## Verification steps

```bash
git checkout copilot/architecture-mapping-file-paths

# Blocking checks (all must exit 0)
bash scripts/validate-arch-diagram.sh
bash scripts/check-wrapper-parity.sh
bash scripts/contract-test-plan-schema.sh

# Advisory soft gate (must exit 0 always)
bash scripts/ci-soft-gate.sh

# Simulate Step Summary
GITHUB_STEP_SUMMARY=/tmp/summary.md bash scripts/ci-soft-gate.sh && cat /tmp/summary.md

# Secret scan (brew install gitleaks first)
gitleaks detect --source . --config .gitleaks.toml
```

Expected blocking checks output:
```
All 10 paths verified 
All wrapper parity checks passed 
Schema contract: all plans pass 
Golden snapshot matches (190 package names) 
All contract checks passed 
```

Expected soft gate output:
```
  Architecture path coverage 100% (10/10)  
  Wrapper parity coverage 100% (7/7 pairs)  
  Plan schema coverage 100% (214/214 plans)  
  Plan count drift 3% %%%%%%%%%%%%%%% thresholdwithin   
Soft gate: all metrics healthy (non-blocking) 
```

## Changes by exercise

| Exercise | Commit | Key files |
|----------|--------|-----------|
| 1 Architecture mapping | c4355f8 | docs/architecture.md, scripts/validate-arch-diagram.sh |
| 2 Coverage visibility | 3f28f83 | CONTRIBUTING.md, README.md |
| 3 Multi-file refactor | 9034989 | scripts/check-wrapper-parity.sh |
| 4 Walk workflow docs | a4c70b1 | docs/onboarding-walk.md |
| 5 Contract tests | d66a12a | scripts/contract-test-plan-schema.sh, scripts/golden/plan-names.txt |
1.7s) |
| 7 Dependency upgrade | d6ec2de | Action pins + .github/dependabot.yml |
| 8 Security hygiene | dd078f3 | ci-secret-scanning.yaml, .gitleaks.toml, SECURITY.md, injection fix |
| 9 Observability | 060fd03 | scripts/ci-observe.sh (NDJSON + Step Summary) |
| 10 Soft gate + PR review | 584c77e | scripts/ci-soft-gate.sh, advisory CI job |

## Rollback plan

All changes  no existing plan modified.additive 

Full rollback:
```bash
git revert c4355f8..HEAD && git push
```

Targeted:
- Security injection fix: `git revert dd078f3`
- Soft gate/advisory job: `git revert 584c77e`
- Observability: `git revert 060fd03`
- Contract tests: `git revert d66a12a`
- Performance refactor: `git revert 1ee5f1d`
- Action version pins: `git revert d6ec2de`

Remove only the advisory job: delete the `advisory:` block from ci-architecture-validation.yaml and push.

## Evidence

- Gitleaks: 221 commits scanned, no leaks found
- Contract tests: 214/214 plans pass; 190/190 golden names match
 1.7s (3x)
- Soft gate JSON: {"check":"soft-gate","status":"pass","path_pct":100,"wrapper_pct":100,"schema_pct":100,"plan_drift_pct":3,"warnings":0}

Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>
